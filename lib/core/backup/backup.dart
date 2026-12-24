import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import '../database/db.dart';
import '../security/app_error.dart';
import '../security/ids.dart';
import '../storage/vault.dart';

const List<String> _v2Tables = ['matters', 'audit_events'];

const List<String> _v3Tables = [
  'local_users',
  'clients',
  'courts',
  'legal_categories',
  'matters',
  'court_cases',
  'parties',
  'case_parties',
  'case_events',
  'hearings',
  'tasks',
  'reminders',
  'documents',
  'document_links',
  'document_versions',
  'backup_manifests',
  'audit_events',
];

const List<String> _v4Tables = [
  ..._v3Tables,
  'hearing_minutes',
  'evidence_items',
  'evidence_custody_events',
];

const List<String> _v5Tables = [
  ..._v4Tables,
  'document_templates',
  'document_text',
  'legal_sources',
  'legal_instruments',
  'legal_articles',
  'legal_content_versions',
  'government_guides',
  'lessons_glossary',
];

const List<String> _v6Tables = [
  ..._v5Tables,
  'folders',
  'folder_items',
  'tags',
  'document_tags',
  'custom_field_definitions',
  'custom_field_values',
  'trash_items',
];

const List<String> _v7Tables = [
  ..._v6Tables,
  'fee_agreements',
  'fee_payments',
  'payment_receipts',
  'case_expenses',
];

const List<String> _v8Tables = [
  ..._v7Tables,
  'court_intake_receipts',
  'court_registry_entries',
  'case_representatives',
];

const List<String> _v9Tables = [
  ..._v8Tables,
  'structured_hearing_minutes',
];

const List<String> _v10Tables = [
  ..._v9Tables,
  'evidence_objections',
];

const List<String> _v11Tables = [
  ..._v10Tables,
  'court_judgments',
  'judgment_appeals',
];

const List<String> _v12Tables = [
  ..._v11Tables,
  'court_notices',
  'court_archive_records',
];

const List<String> _v13Tables = [
  ..._v12Tables,
  'document_archive_metadata',
];

const List<String> _v15Tables = [
  ..._v13Tables,
  'document_share_log',
  'trash_policies',
];

const List<String> _v20Tables = [
  ..._v15Tables,
  'reminder_presets',
];

const List<String> _v21Tables = [
  ..._v20Tables,
  'app_settings',
  'backup_history',
];

const List<String> _v22Tables = [
  ..._v21Tables,
  'user_delegated_permissions',
];

const List<String> _v23Tables = [
  ..._v22Tables,
  'user_pins',
];

const List<String> _v25Tables = [
  ..._v23Tables,
  'matter_access',
];

const List<String> _v26Tables = [
  ..._v25Tables,
  'library_meta',
];

final _aad = utf8.encode('legaldesk-backup-v2');
final _legacyAad = utf8.encode('legaldesk-backup-v1');
const String _encryptionProfile = 'AES-256-GCM+Argon2id-19MiB-2it';
const String _appVersion = '1.0.0-users-backup-v22';

List<String> _tablesForVersion(int v) {
  if (v >= 26) return _v26Tables;
  if (v >= 25) return _v25Tables;
  if (v >= 23) return _v23Tables;
  if (v >= 22) return _v22Tables;
  if (v >= 21) return _v21Tables;
  if (v >= 20) return _v20Tables;
  if (v >= 15) return _v15Tables;
  if (v >= 13) return _v13Tables;
  if (v >= 12) return _v12Tables;
  if (v >= 11) return _v11Tables;
  if (v >= 10) return _v10Tables;
  if (v >= 9) return _v9Tables;
  if (v >= 8) return _v8Tables;
  if (v >= 7) return _v7Tables;
  if (v >= 6) return _v6Tables;
  if (v >= 5) return _v5Tables;
  if (v >= 4) return _v4Tables;
  if (v >= 3) return _v3Tables;
  return _v2Tables;
}

class BackupManifest {
  const BackupManifest({
    required this.backupId,
    required this.schemaVersion,
    required this.vaultType,
    required this.createdAt,
    required this.fileCount,
    required this.recordCounts,
    required this.archiveHash,
    required this.encryptionProfile,
    required this.appVersion,
  });

  final String backupId;
  final int schemaVersion;
  final String vaultType;
  final String createdAt;
  final int fileCount;
  final Map<String, int> recordCounts;
  final String archiveHash;
  final String encryptionProfile;
  final String appVersion;

  Map<String, Object?> toJson() => {
        'backup_id': backupId,
        'schema_version': schemaVersion,
        'vault_type': vaultType,
        'created_at': createdAt,
        'file_count': fileCount,
        'record_counts': recordCounts,
        'archive_hash': archiveHash,
        'encryption_profile': encryptionProfile,
        'app_version': appVersion,
      };

  static BackupManifest fromJson(Map<String, dynamic> m) => BackupManifest(
        backupId: m['backup_id'] as String,
        schemaVersion: m['schema_version'] as int,
        vaultType: m['vault_type'] as String,
        createdAt: m['created_at'] as String,
        fileCount: m['file_count'] as int,
        recordCounts: (m['record_counts'] as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toInt())),
        archiveHash: m['archive_hash'] as String,
        encryptionProfile: m['encryption_profile'] as String,
        appVersion: (m['app_version'] as String?) ?? 'unknown',
      );
}

class BackupResult {
  const BackupResult({required this.bytes, required this.manifest});
  final List<int> bytes;
  final BackupManifest manifest;
}

Future<SecretKey> _deriveKey(String pass, List<int> salt) =>
    Argon2id(memory: 19456, iterations: 2, parallelism: 1, hashLength: 32)
        .deriveKeyFromPassword(password: pass, nonce: salt);

Future<List<Map<String, Object?>>> _readAllRows(VaultDb db, String table) async =>
    (await db.customSelect('SELECT * FROM $table').get())
        .map((r) => r.data)
        .toList();

/// حساب بصمة SHA-256 لملف على القرص بالتدفق دون تحميله في الذاكرة.
Future<String> computeFileSha256Hex(File file) async {
  final sink = Sha256().newHashSink();
  await for (final chunk in file.openRead()) {
    sink.add(chunk);
  }
  sink.close();
  final digest = await sink.hash();
  return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

List<String> backupTablesForVersion(int version) => _tablesForVersion(version);

Future<void> dropAuditAndMinutesTriggers(VaultDb target, int targetVersion) async {
  if (targetVersion >= 3) {
    await target.customStatement('DROP TRIGGER IF EXISTS trg_audit_no_update');
    await target.customStatement('DROP TRIGGER IF EXISTS trg_audit_no_delete');
  }
  if (targetVersion >= 4) {
    await target.customStatement('DROP TRIGGER IF EXISTS trg_minutes_no_delete');
  }
}

Future<void> recreateAuditAndMinutesTriggers(
    VaultDb target, int targetVersion) async {
  if (targetVersion >= 3) {
    await target.customStatement('''
CREATE TRIGGER IF NOT EXISTS trg_audit_no_update
BEFORE UPDATE ON audit_events
BEGIN
  SELECT RAISE(ABORT, 'audit_events is append-only');
END''');
    await target.customStatement('''
CREATE TRIGGER IF NOT EXISTS trg_audit_no_delete
BEFORE DELETE ON audit_events
BEGIN
  SELECT RAISE(ABORT, 'audit_events is append-only');
END''');
  }
  if (targetVersion >= 4) {
    await target.customStatement('''
CREATE TRIGGER IF NOT EXISTS trg_minutes_no_delete
BEFORE DELETE ON hearing_minutes
BEGIN
  SELECT RAISE(ABORT, 'hearing_minutes cannot be deleted');
END''');
  }
}

Future<void> insertBackupRow(
  VaultDb target,
  String tableName,
  Map<String, dynamic> r,
) async {
  final cols = r.keys.toList();
  if (cols.isEmpty) return;
  for (final c in cols) {
    if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(c)) {
      throw const IntegrityError('اسم عمود غير صالح في النسخة الاحتياطية.');
    }
  }
  await target.customStatement(
    'INSERT INTO $tableName(${cols.join(',')}) '
    'VALUES (${cols.map((_) => '?').join(',')})',
    [for (final c in cols) r[c]],
  );
}

Future<BackupResult> createBackup(
  VaultSession s,
  VaultDb db,
  String pass,
) async {
  if (pass.length < 8) {
    throw const ValidationError('كلمة مرور النسخة الاحتياطية يجب ألا تقل عن 8 أحرف.');
  }
  final tableNames = _tablesForVersion(db.schemaVersion);
  final tables = <String, List<Map<String, Object?>>>{};
  final counts = <String, int>{};

  await db.transaction(() async {
    for (final t in tableNames) {
      final data = await _readAllRows(db, t);
      tables[t] = data;
      counts[t] = data.length;
    }
  });

  final files = <String, Object>{};
  for (final n in await s.files()) {
    final data = await s.get(n);
    files[n] = {'d': base64Encode(data), 'h': await sha256Hex(data)};
  }

  final bodyBytes = utf8.encode(jsonEncode({'tables': tables, 'files': files}));
  final archiveHash = await sha256Hex(bodyBytes);

  final manifest = BackupManifest(
    backupId: newUuidV4(),
    schemaVersion: db.schemaVersion,
    vaultType: s.type.code,
    createdAt: nowUtcIso(),
    fileCount: files.length,
    recordCounts: counts,
    archiveHash: archiveHash,
    encryptionProfile: _encryptionProfile,
    appVersion: _appVersion,
  );

  final payload = utf8.encode(jsonEncode({
    'manifest': manifest.toJson(),
    'tables': tables,
    'files': files,
  }));

  final salt = SecretKeyData.random(length: 16).bytes;
  final box = await AesGcm.with256bits().encrypt(
    payload,
    secretKey: await _deriveKey(pass, salt),
    aad: _aad,
  );

  final envelope = utf8.encode(jsonEncode({
    'v': 2,
    'created_at': manifest.createdAt,
    'schema_version': manifest.schemaVersion,
    'vault_type': manifest.vaultType,
    'encryption_profile': _encryptionProfile,
    's': base64Encode(salt),
    'd': base64Encode(box.concatenation()),
  }));

  return BackupResult(bytes: envelope, manifest: manifest);
}

Map<String, Object?> inspectBackupEnvelope(List<int> bytes) {
  final outer = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  return {
    'version': outer['v'],
    'created_at': outer['created_at'],
    'schema_version': outer['schema_version'],
    'vault_type': outer['vault_type'],
    'encryption_profile': outer['encryption_profile'],
  };
}

Future<String> restoreBackup(
  VaultService service,
  List<int> bytes,
  String backupPass,
  String name,
  String vaultPass,
) async {
  final outer = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final version = outer['v'];
  if (version != 1 && version != 2) {
    throw const IntegrityError('إصدار النسخة الاحتياطية غير مدعوم.');
  }
  final aad = version == 2 ? _aad : _legacyAad;
  final clear = await AesGcm.with256bits().decrypt(
    SecretBox.fromConcatenation(
      base64Decode(outer['d'] as String),
      nonceLength: 12,
      macLength: 16,
    ),
    secretKey: await _deriveKey(backupPass, base64Decode(outer['s'] as String)),
    aad: aad,
  );

  final p = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
  final tables = p['tables'] as Map<String, dynamic>;
  final rawFiles = p['files'] as Map<String, dynamic>;

  BackupManifest? manifest;
  if (version == 2) {
    manifest = BackupManifest.fromJson(p['manifest'] as Map<String, dynamic>);
    final recomputed = await sha256Hex(
      utf8.encode(jsonEncode({'tables': tables, 'files': rawFiles})),
    );
    if (recomputed != manifest.archiveHash) {
      throw const IntegrityError('فشل التحقق من بصمة الأرشيف الداخلية.');
    }
    if (rawFiles.length != manifest.fileCount) {
      throw const IntegrityError('عدد الملفات في النسخة لا يطابق البيان.');
    }
  }

  final files = <String, List<int>>{};
  for (final e in rawFiles.entries) {
    final entry = e.value as Map<String, dynamic>;
    final data = base64Decode(entry['d'] as String);
    final storedHash = entry['h'] as String;
    final actualHashHex = await sha256Hex(data);
    final actualHashB64 = base64Encode((await Sha256().hash(data)).bytes);
    if (storedHash != actualHashHex && storedHash != actualHashB64) {
      throw const IntegrityError('تلف أحد الملفات داخل النسخة الاحتياطية.');
    }
    files[e.key] = data;
  }

  final targetVersion =
      (manifest?.schemaVersion ?? 2).clamp(2, VaultDb.currentSchemaVersion);
  final vaultType = VaultType.fromCode(manifest?.vaultType);
  final id = await service.create(name, vaultPass, type: vaultType);
  VaultDb? db;
  VaultSession? session;
  try {
    session = await service.unlock(id, vaultPass);
    final target = db = await VaultDb.open(session, version: targetVersion);
    final allowedOrder = _tablesForVersion(targetVersion);

    await target.transaction(() async {
      if (targetVersion >= 3) {
        await target.customStatement('DROP TRIGGER IF EXISTS trg_audit_no_update');
        await target.customStatement('DROP TRIGGER IF EXISTS trg_audit_no_delete');
      }
      if (targetVersion >= 4) {
        await target.customStatement('DROP TRIGGER IF EXISTS trg_minutes_no_delete');
      }
      // القاعدة الجديدة تحوي صف السياسة الافتراضي من الترحيل؛ نحذفه حتى يحل محله
      // صف النسخة دون تعارض مفتاح أساسي.
      if (tables['trash_policies'] != null && targetVersion >= 15) {
        await target.customStatement('DELETE FROM trash_policies');
      }
      for (final tableName in allowedOrder) {
        final rawRows = tables[tableName];
        if (rawRows == null) continue;
        final rowList = rawRows as List<dynamic>;
        for (final item in rowList) {
          final r = item as Map<String, dynamic>;
          final cols = r.keys.toList();
          if (cols.isEmpty) continue;
          for (final c in cols) {
            if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(c)) {
              throw const IntegrityError('اسم عمود غير صالح في النسخة الاحتياطية.');
            }
          }
          await target.customStatement(
            'INSERT INTO $tableName(${cols.join(',')}) '
            'VALUES (${cols.map((_) => '?').join(',')})',
            [for (final c in cols) r[c]],
          );
        }
        final expected = manifest?.recordCounts[tableName] ?? rowList.length;
        if (await target.count(tableName) != expected) {
          throw IntegrityError('عدم تطابق عدد السجلات في الجدول: $tableName');
        }
      }
      if (targetVersion >= 3) {
        await target.customStatement('''
CREATE TRIGGER IF NOT EXISTS trg_audit_no_update
BEFORE UPDATE ON audit_events
BEGIN
  SELECT RAISE(ABORT, 'audit_events is append-only');
END''');
        await target.customStatement('''
CREATE TRIGGER IF NOT EXISTS trg_audit_no_delete
BEFORE DELETE ON audit_events
BEGIN
  SELECT RAISE(ABORT, 'audit_events is append-only');
END''');
      }
      if (targetVersion >= 4) {
        await target.customStatement('''
CREATE TRIGGER IF NOT EXISTS trg_minutes_no_delete
BEFORE DELETE ON hearing_minutes
BEGIN
  SELECT RAISE(ABORT, 'hearing_minutes cannot be deleted');
END''');
      }
    });

    for (final f in files.entries) {
      await session.put(f.key, f.value);
      if (await sha256Hex(await session.get(f.key)) !=
          await sha256Hex(f.value)) {
        throw const IntegrityError('عدم تطابق بصمة الملف بعد الاستعادة.');
      }
    }

    await db.close();
    session.lock();
    return id;
  } catch (_) {
    await db?.close();
    session?.lock();
    await service.deleteVault(id);
    rethrow;
  }
}
