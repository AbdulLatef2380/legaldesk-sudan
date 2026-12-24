import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import '../security/app_error.dart';
import '../security/ids.dart';

/// أنواع الخزائن وفق القسم 2.1 من الوثيقة (فصل إلزامي بين بيئة المحامي والمحكمة).
enum VaultType {
  lawOffice('law_office', 'مكتب محاماة'),
  courtRegistry('court_registry', 'سجل محكمة تجريبي'),
  personalArchive('personal_archive', 'أرشيف شخصي');

  const VaultType(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static VaultType fromCode(String? code) => VaultType.values.firstWhere(
        (v) => v.code == code,
        orElse: () => VaultType.lawOffice,
      );
}

/// بيانات تعريف الخزينة المحفوظة خارج قاعدة البيانات (غير سرية ولا تحوي محتوى قضايا).
class VaultMeta {
  const VaultMeta({
    required this.id,
    required this.name,
    required this.type,
    required this.createdAt,
    this.lastOpenedAt,
    this.color,
    this.order,
  });

  final int? color;
  final int? order;

  final String id;
  final String name;
  final VaultType type;
  final String createdAt;
  final String? lastOpenedAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'type': type.code,
        'created_at': createdAt,
        'last_opened_at': lastOpenedAt,
        'color': color,
        'order': order,
      };

  VaultMeta copyWith({String? name, VaultType? type, String? lastOpenedAt, int? color, int? order}) =>
      VaultMeta(
        id: id,
        name: name ?? this.name,
        type: type ?? this.type,
        createdAt: createdAt,
        lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
        color: color ?? this.color,
        order: order ?? this.order,
      );

  static VaultMeta fromJson(String fallbackId, Map<String, dynamic> m) =>
      VaultMeta(
        id: (m['id'] as String?) ?? fallbackId,
        name: (m['name'] as String?) ?? fallbackId,
        type: VaultType.fromCode(m['type'] as String?),
        createdAt: (m['created_at'] as String?) ?? nowUtcIso(),
        lastOpenedAt: m['last_opened_at'] as String?,
        color: m['color'] as int?,
        order: m['order'] as int?,
      );
}

abstract class KeyStore {
  Future<String?> read(String k);
  Future<void> write(String k, String v);
  Future<void> delete(String k);
}

/// بصمة SHA-256 بصيغة hex قياسية لفحص سلامة الملفات وسجلات التدقيق.
Future<String> sha256Hex(List<int> data) async {
  final digest = await Sha256().hash(data);
  return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class VaultSession {
  VaultSession(
    this.id,
    this.dir,
    this._key, {
    this.type = VaultType.lawOffice,
    this.displayName = '',
  });

  final String id;
  final Directory dir;
  final VaultType type;
  final String displayName;
  SecretKey? _key;
  final _aead = AesGcm.with256bits();

  bool get isLocked => _key == null;

  // AAD يربط الملف بالخزينة واسمه، فلا ينفع نقله أو إعادة تسميته.
  List<int> _aad(String name) => utf8.encode('$id/$name');

  File _file(String name) {
    if (!RegExp(r'^[\w-]+$').hasMatch(name)) {
      throw const ValidationError('اسم الملف الداخلي غير صالح.');
    }
    return File('${dir.path}/$name.enc');
  }

  SecretKey get _open => _key ?? (throw const VaultLockedError());

  /// كتابة ذرية عبر ملف مؤقت ثم استبدال لتفادي تلف الملف عند انقطاع الطاقة.
  Future<void> put(String name, List<int> data) async {
    final target = _file(name);
    final tmp = File('${target.path}.tmp');
    final box = await _aead.encrypt(data, secretKey: _open, aad: _aad(name));
    await tmp.writeAsBytes(box.concatenation(), flush: true);
    try {
      await tmp.rename(target.path);
    } catch (_) {
      // في بعض أنظمة الملفات لا يستبدل rename ملفاً قائماً تلقائياً.
      if (await target.exists()) await target.delete();
      await tmp.rename(target.path);
    }
  }

  Future<List<int>> get(String name) async {
    final box = SecretBox.fromConcatenation(
      await _file(name).readAsBytes(),
      nonceLength: 12,
      macLength: 16,
    );
    return _aead.decrypt(box, secretKey: _open, aad: _aad(name));
  }

  Future<bool> exists(String name) => _file(name).exists();

  /// حذف ملف مشفر؛ لا خطأ إن كان محذوفاً مسبقاً.
  Future<void> remove(String name) async {
    if (isLocked) throw const VaultLockedError();
    final f = _file(name);
    if (await f.exists()) await f.delete();
  }

  /// مفتاح قاعدة البيانات مشتق من مفتاح الخزينة، ومنفصل عن مفتاح الملفات.
  Future<String> dbKeyHex() async {
    final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: _open,
      nonce: utf8.encode(id),
      info: utf8.encode('db-v1'),
    );
    return (await k.extractBytes())
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<List<String>> files() async => [
        await for (final f in dir.list())
          if (f.path.endsWith('.enc'))
            f.uri.pathSegments.last.replaceFirst('.enc', ''),
      ];

  void lock() => _key = null;
}

class _AttemptState {
  int failures = 0;
  DateTime? lockedUntilUtc;
}

/// قفل الخزينة اختيار المستخدم.
enum LockMode { off, password, biometric }

class VaultService {
  VaultService(
    this.root,
    this.keys, {
    this.maxFailedAttempts = 5,
    this.baseLockoutSeconds = 30,
  });

  final Directory root;
  final KeyStore keys;
  final int maxFailedAttempts;
  final int baseLockoutSeconds;
  final _aead = AesGcm.with256bits();
  final _attempts = <String, _AttemptState>{};

  String _attemptKey(String id) => '__attempts_$id';
  String _limitKey(String id) => '__limit_$id';

  /// يُحفظ خارج القاعدة المشفرة لأنه يلزم قبل فتحها.
  Future<void> setAttemptLimit(String id, int limit) =>
      keys.write(_limitKey(id), '${limit.clamp(3, 10)}');

  Future<_AttemptState> _loadAttemptState(String id) async {
    final mem = _attempts[id];
    if (mem != null) return mem;
    final raw = await keys.read(_attemptKey(id));
    final state = _AttemptState();
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        state.failures = (m['f'] as int?) ?? 0;
        final until = m['u'] as String?;
        if (until != null) state.lockedUntilUtc = DateTime.tryParse(until)?.toUtc();
      } catch (_) {}
    }
    _attempts[id] = state;
    return state;
  }

  Future<void> _saveAttemptState(String id, _AttemptState state) async {
    _attempts[id] = state;
    await keys.write(
      _attemptKey(id),
      jsonEncode({
        'f': state.failures,
        'u': state.lockedUntilUtc?.toIso8601String(),
      }),
    );
  }

  // ربط البصمة خاص بهذا الجهاز، فلا يدخل في النسخ الاحتياطية.
  String _bioKey(String id) => '__bio_$id';

  Future<String?> biometricUser(String id) => keys.read(_bioKey(id));

  Future<void> setBiometricUser(String id, String? userId) => userId == null
      ? keys.delete(_bioKey(id))
      : keys.write(_bioKey(id), userId);

  String _modeKey(String id) => '__lock_$id';
  String _secretKey(String id) => '__secret_$id';

  String newSecret() => base64Encode(SecretKeyData.random(length: 32).bytes);

  /// الخزائن القديمة بلا قيمة محفوظة تبقى مقفلة بكلمة مرور.
  Future<LockMode> lockMode(String id) async =>
      LockMode.values.asNameMap()[await keys.read(_modeKey(id))] ??
      LockMode.password;

  /// null عندما يكون القفل بكلمة مرور.
  Future<String?> storedSecret(String id) => keys.read(_secretKey(id));

  Future<void> rememberSecret(String id, String secret, LockMode mode) async {
    await keys.write(_secretKey(id), secret);
    await keys.write(_modeKey(id), mode.name);
  }

  /// يغيّر القفل بإعادة تغليف مفتاح الخزينة؛ البيانات نفسها لا يعاد تشفيرها.
  /// [current] كلمة المرور الحالية، وتُترك null إن لم تكن مطلوبة.
  Future<void> setLock(String id, LockMode mode,
      {String? current, String? next}) async {
    final old = current ?? await storedSecret(id);
    if (old == null) throw const AuthenticationFailedError();
    final secret = mode == LockMode.off ? newSecret() : next ?? old;
    if (mode != LockMode.off && secret.length < 6) {
      throw const ValidationError('كلمة المرور يجب ألا تقل عن 6 أحرف.');
    }
    (await unlock(id, old)).lock(); // يتحقق مع احتساب المحاولات.
    final m = jsonDecode((await keys.read(id))!) as Map<String, dynamic>;
    final dek = await _aead.decrypt(
      SecretBox.fromConcatenation(base64Decode(m['k'] as String),
          nonceLength: 12, macLength: 16),
      secretKey: await _kek(old, base64Decode(m['s'] as String)),
      aad: utf8.encode(id),
    );
    final salt = SecretKeyData.random(length: 16).bytes;
    final box = await _aead.encrypt(dek,
        secretKey: await _kek(secret, salt), aad: utf8.encode(id));
    final wrapped = jsonEncode(
        {'v': 1, 's': base64Encode(salt), 'k': base64Encode(box.concatenation())});
    // الترتيب يضمن بقاء طريقة للفتح لو انقطعت العملية.
    if (mode != LockMode.password) await rememberSecret(id, secret, mode);
    await keys.write(id, wrapped);
    if (mode == LockMode.password) {
      await keys.write(_modeKey(id), mode.name);
      await keys.delete(_secretKey(id));
    }
  }

  Future<SecretKey> _kek(String pass, List<int> salt) =>
      Argon2id(memory: 19456, iterations: 2, parallelism: 1, hashLength: 32)
          .deriveKeyFromPassword(password: pass, nonce: salt);

  /// قائمة متوافقة مع الدفعة الثالثة (id -> name).
  Future<Map<String, String>> list() async {
    final metas = await listMeta();
    return {for (final m in metas) m.id: m.name};
  }

  /// قائمة بيانات الخزائن الكاملة (id, name, type, createdAt, lastOpenedAt).
  Future<List<VaultMeta>> listMeta() async {
    if (!await root.exists()) return const [];
    final out = <VaultMeta>[];
    await for (final d in root.list()) {
      if (d is! Directory) continue;
      final id = d.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      final metaFile = File('${d.path}/meta.json');
      if (await metaFile.exists()) {
        final raw = jsonDecode(await metaFile.readAsString())
            as Map<String, dynamic>;
        out.add(VaultMeta.fromJson(id, raw));
        continue;
      }
      // توافق رجعي مع الخزائن المنشأة في الدفعات 1–3 عبر ملف name النصي.
      final legacyNameFile = File('${d.path}/name');
      if (await legacyNameFile.exists()) {
        out.add(VaultMeta(
          id: id,
          name: (await legacyNameFile.readAsString()).trim(),
          type: VaultType.lawOffice,
          createdAt: nowUtcIso(),
        ));
      }
    }
    out.sort((a, b) {
      final byOrder = (a.order ?? 1 << 30).compareTo(b.order ?? 1 << 30);
      return byOrder != 0 ? byOrder : a.createdAt.compareTo(b.createdAt);
    });
    return out;
  }

  Future<VaultMeta?> getMeta(String id) async {
    for (final m in await listMeta()) {
      if (m.id == id) return m;
    }
    return null;
  }

  Future<void> _writeMeta(Directory dir, VaultMeta meta) async {
    final metaFile = File('${dir.path}/meta.json');
    final tmp = File('${dir.path}/meta.json.tmp');
    await tmp.writeAsString(jsonEncode(meta.toJson()), flush: true);
    try {
      await tmp.rename(metaFile.path);
    } catch (_) {
      if (await metaFile.exists()) await metaFile.delete();
      await tmp.rename(metaFile.path);
    }
    // نبقي ملف name متزامناً لأي أداة تفحص البنية السابقة.
    await File('${dir.path}/name').writeAsString(meta.name, flush: true);
  }

  Future<void> updateMeta(String id, VaultMeta Function(VaultMeta) change) async {
    final meta = await getMeta(id);
    if (meta != null) await _writeMeta(Directory('${root.path}/$id'), change(meta));
  }

  Future<void> reorder(List<String> ids) async {
    for (var i = 0; i < ids.length; i++) {
      await updateMeta(ids[i], (m) => m.copyWith(order: i));
    }
  }

  Future<String> create(
    String name,
    String pass, {
    VaultType type = VaultType.lawOffice,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const ValidationError('اسم الخزينة مطلوب.');
    }
    if (pass.length < 8) {
      throw const ValidationError('كلمة المرور يجب ألا تقل عن 8 أحرف.');
    }
    final id = 'v_${newUuidV4().replaceAll('-', '')}';
    final salt = SecretKeyData.random(length: 16).bytes;
    final dek = await _aead.newSecretKey();
    final box = await _aead.encrypt(
      await dek.extractBytes(),
      secretKey: await _kek(pass, salt),
      aad: utf8.encode(id),
    );
    await keys.write(
      id,
      jsonEncode({
        'v': 1,
        's': base64Encode(salt),
        'k': base64Encode(box.concatenation()),
      }),
    );
    final dir = await Directory('${root.path}/$id').create(recursive: true);
    try {
      await _writeMeta(
        dir,
        VaultMeta(
          id: id,
          name: cleanName,
          type: type,
          createdAt: nowUtcIso(),
        ),
      );
      return id;
    } catch (_) {
      await deleteVault(id);
      rethrow;
    }
  }

  /// يتحقق من حد المحاولات الفاشلة قبل اشتقاق Argon2id ثم يفتح الخزينة.
  Future<VaultSession> unlock(String id, String pass) async {
    final now = DateTime.now().toUtc();
    final state = await _loadAttemptState(id);
    final lockedUntil = state.lockedUntilUtc;
    if (lockedUntil != null && now.isBefore(lockedUntil)) {
      final remaining = lockedUntil.difference(now).inSeconds.clamp(1, 3600);
      throw RateLimitedError(remaining);
    }

    final limit =
        int.tryParse(await keys.read(_limitKey(id)) ?? '') ?? maxFailedAttempts;
    final raw = await keys.read(id);
    if (raw == null) {
      throw const AuthenticationFailedError('مفتاح الخزينة غير موجود في المخزن الآمن.');
    }
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final box = SecretBox.fromConcatenation(
        base64Decode(m['k'] as String),
        nonceLength: 12,
        macLength: 16,
      );
      final dek = await _aead.decrypt(
        box,
        secretKey: await _kek(pass, base64Decode(m['s'] as String)),
        aad: utf8.encode(id),
      );
      state.failures = 0;
      state.lockedUntilUtc = null;
      await keys.delete(_attemptKey(id));

      final dir = Directory('${root.path}/$id');
      final meta = await getMeta(id);
      if (meta != null && await dir.exists()) {
        await _writeMeta(dir, meta.copyWith(lastOpenedAt: nowUtcIso()));
      }
      return VaultSession(
        id,
        dir,
        SecretKey(dek),
        type: meta?.type ?? VaultType.lawOffice,
        displayName: meta?.name ?? id,
      );
    } catch (e) {
      if (e is AppError) rethrow;
      state.failures += 1;
      if (state.failures >= limit) {
        final factor = 1 << (state.failures - limit).clamp(0, 4);
        final seconds = baseLockoutSeconds * factor;
        state.lockedUntilUtc = now.add(Duration(seconds: seconds));
        await _saveAttemptState(id, state);
        throw RateLimitedError(seconds);
      }
      await _saveAttemptState(id, state);
      throw const AuthenticationFailedError();
    }
  }

  /// حذف كامل لبيانات الخزينة ومفتاحها (يستخدم للتراجع عند فشل الاستعادة).
  Future<void> deleteVault(String id) async {
    _attempts.remove(id);
    await keys.delete(_attemptKey(id));
    await keys.delete(_limitKey(id));
    await keys.delete(_bioKey(id));
    await keys.delete('__autobackup_$id');
    await keys.delete(_modeKey(id));
    await keys.delete(_secretKey(id));
    await keys.delete(id);
    final dir = Directory('${root.path}/$id');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}
