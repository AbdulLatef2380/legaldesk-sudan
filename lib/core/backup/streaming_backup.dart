import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import '../database/db.dart';
import '../security/app_error.dart';
import '../security/ids.dart';
import '../storage/vault.dart';

/// نسخ احتياطي متدفق للأحجام الكبيرة (.ldbc — سطر لكل جزء مشفر بـ AES-256-GCM).
/// لا يحمل ملفات الخزينة كلها في الذاكرة دفعة واحدة: يعالج كل ملف مستقلاً.
class StreamingBackupService {
  static final _aead = AesGcm.with256bits();

  static Future<SecretKey> _deriveKey(String pass, List<int> salt) =>
      Argon2id(memory: 19456, iterations: 2, parallelism: 1, hashLength: 32)
          .deriveKeyFromPassword(password: pass, nonce: salt);

  static Future<int> writeStreamingBackup({
    required VaultSession session,
    required VaultDb db,
    required File outputFile,
    required String backupPass,
  }) async {
    if (backupPass.length < 8) {
      throw const ValidationError('كلمة مرور النسخة الاحتياطية يجب ألا تقل عن 8 أحرف.');
    }
    final salt = SecretKeyData.random(length: 16).bytes;
    final key = await _deriveKey(backupPass, salt);
    final sink = outputFile.openWrite();
    var chunkCount = 0;

    try {
      sink.writeln(jsonEncode({
        'type': 'header',
        'v': 1,
        'schema_version': db.schemaVersion,
        'vault_type': session.type.code,
        'created_at': nowUtcIso(),
        's': base64Encode(salt),
      }));

      // تشفير وبث كل ملف في الخزينة مستقلاً لتقليل استهلاك الذاكرة.
      for (final fileName in await session.files()) {
        final clear = await session.get(fileName);
        final hash = await sha256Hex(clear);
        final box = await _aead.encrypt(
          clear,
          secretKey: key,
          aad: utf8.encode('stream-file:$fileName'),
        );
        sink.writeln(jsonEncode({
          'type': 'file',
          'name': fileName,
          'sha256': hash,
          'd': base64Encode(box.concatenation()),
        }));
        chunkCount++;
      }

      sink.writeln(jsonEncode({
        'type': 'footer',
        'file_chunks': chunkCount,
      }));
      await sink.flush();
      return chunkCount;
    } finally {
      await sink.close();
    }
  }

  /// استعادة/تحقق متدفق من جميع أجزاء الملفات سطراً بسطر إلى خزينة جديدة.
  static Future<int> verifyAndRestoreFiles({
    required File backupFile,
    required String backupPass,
    required VaultSession targetSession,
  }) async {
    SecretKey? key;
    var restored = 0;
    var expectedChunks = -1;

    await for (final line in backupFile
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      final rec = jsonDecode(line) as Map<String, dynamic>;
      final type = rec['type'];
      if (type == 'header') {
        if (rec['v'] != 1) {
          throw const IntegrityError('إصدار النسخة المتدفقة غير مدعوم.');
        }
        key = await _deriveKey(backupPass, base64Decode(rec['s'] as String));
      } else if (type == 'file') {
        if (key == null) {
          throw const IntegrityError('ترويسة النسخة المتدفقة مفقودة.');
        }
        final name = rec['name'] as String;
        final expectedHash = rec['sha256'] as String;
        final box = SecretBox.fromConcatenation(
          base64Decode(rec['d'] as String),
          nonceLength: 12,
          macLength: 16,
        );
        final clear = await _aead.decrypt(
          box,
          secretKey: key,
          aad: utf8.encode('stream-file:$name'),
        );
        if (await sha256Hex(clear) != expectedHash) {
          throw IntegrityError('فشل تحقق البصمة للملف: $name');
        }
        await targetSession.put(name, clear);
        restored++;
      } else if (type == 'footer') {
        expectedChunks = rec['file_chunks'] as int;
      }
    }

    // غياب التذييل يعني ملفاً مبتوراً.
    if (restored != expectedChunks) {
      throw const IntegrityError('عدد أجزاء النسخة المتدفقة غير مطابق.');
    }
    return restored;
  }
}
