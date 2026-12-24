import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import '../../core/security/app_error.dart';
import '../../core/storage/vault.dart';

/// حزمة نقل مستندات مختارة بين الخزائن: AES-256-GCM + Argon2id وبصمة لكل ملف.
class TransferItem {
  const TransferItem(this.name, this.mimeType, this.bytes);
  final String name;
  final String mimeType;
  final List<int> bytes;
}

final _aad = utf8.encode('legaldesk-transfer-v1');

Future<SecretKey> _key(String pass, List<int> salt) =>
    Argon2id(memory: 19456, iterations: 2, parallelism: 1, hashLength: 32)
        .deriveKeyFromPassword(password: pass, nonce: salt);

Future<List<int>> sealTransferPackage(List<TransferItem> items, String pass) async {
  if (pass.length < 8) {
    throw const ValidationError('كلمة مرور الحزمة يجب ألا تقل عن 8 أحرف.');
  }
  if (items.isEmpty) throw const ValidationError('اختر مستنداً واحداً على الأقل.');
  final body = utf8.encode(jsonEncode([
    for (final i in items)
      {
        'n': i.name,
        'm': i.mimeType,
        'd': base64Encode(i.bytes),
        'h': await sha256Hex(i.bytes),
      },
  ]));
  final salt = SecretKeyData.random(length: 16).bytes;
  final box = await AesGcm.with256bits()
      .encrypt(body, secretKey: await _key(pass, salt), aad: _aad);
  return utf8.encode(jsonEncode({
    'type': 'legaldesk-transfer',
    'v': 1,
    's': base64Encode(salt),
    'd': base64Encode(box.concatenation()),
  }));
}

/// يتحقق من الحزمة كلها قبل إرجاع أي عنصر.
Future<List<TransferItem>> openTransferPackage(List<int> bytes, String pass) async {
  try {
    final outer = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (outer['type'] != 'legaldesk-transfer' || outer['v'] != 1) {
      throw const IntegrityError('الملف ليس حزمة نقل مدعومة.');
    }
    final clear = await AesGcm.with256bits().decrypt(
      SecretBox.fromConcatenation(
        base64Decode(outer['d'] as String),
        nonceLength: 12,
        macLength: 16,
      ),
      secretKey: await _key(pass, base64Decode(outer['s'] as String)),
      aad: _aad,
    );
    final out = <TransferItem>[];
    for (final e in jsonDecode(utf8.decode(clear)) as List<dynamic>) {
      final m = e as Map<String, dynamic>;
      final data = base64Decode(m['d'] as String);
      if (await sha256Hex(data) != m['h']) {
        throw const IntegrityError('بصمة أحد ملفات الحزمة لا تطابق.');
      }
      out.add(TransferItem(m['n'] as String, m['m'] as String, data));
    }
    return out;
  } on AppError {
    rethrow;
  } catch (_) {
    throw const IntegrityError('كلمة المرور خاطئة أو الحزمة تالفة.');
  }
}
