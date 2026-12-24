import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../database/db.dart';
import '../security/app_error.dart';
import '../security/ids.dart';
import '../storage/vault.dart';
import 'backup.dart';
import 'backup_scope.dart';

class StreamingBackupResult {
  const StreamingBackupResult({
    required this.file,
    required this.sha256,
    required this.sizeBytes,
    required this.schemaVersion,
    required this.fileCount,
    required this.recordCounts,
  });

  final File file;
  final String sha256;
  final int sizeBytes;
  final int schemaVersion;
  final int fileCount;
  final Map<String, int> recordCounts;
}

/// نسخ احتياطي متدفق للأحجام الكبيرة (.ldbc — سطر لكل دفعة جدول أو جزء ملف مشفر بـ AES-256-GCM).
/// يعالج الجداول على دفعات (200 صف) والملفات على أجزاء (512 كيلوبايت) دون تحميل الخزينة كاملة في الذاكرة.
class StreamingBackupService {
  static final _aead = AesGcm.with256bits();
  static const int _tableBatchSize = 200;
  static const int _fileChunkSize = 512 * 1024;
  static const String _encryptionProfile = 'AES-256-GCM+Argon2id-19MiB-2it';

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

  /// استعادة/تحقق متدفق لنسخة v1 (ملفات فقط) سطراً بسطر إلى خزينة جديدة.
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

    if (restored != expectedChunks) {
      throw const IntegrityError('عدد أجزاء النسخة المتدفقة غير مطابق.');
    }
    return restored;
  }

  /// إنشاء نسخة احتياطية متدفقة كاملة (.ldbc v2) تشمل الجداول على دفعات والملفات على أجزاء.
  static Future<StreamingBackupResult> writeFullStreamingBackup({
    required VaultSession session,
    required VaultDb db,
    required File outputFile,
    required String backupPass,
    BackupScope scope = BackupScope.full,
  }) async {
    if (backupPass.length < 8) {
      throw const ValidationError('كلمة مرور النسخة الاحتياطية يجب ألا تقل عن 8 أحرف.');
    }

    final salt = SecretKeyData.random(length: 16).bytes;
    final key = await _deriveKey(backupPass, salt);
    await outputFile.parent.create(recursive: true);
    final sink = outputFile.openWrite();
    var tableBatches = 0;
    var fileChunks = 0;
    var fileCount = 0;
    final recordCounts = <String, int>{};

    try {
      sink.writeln(jsonEncode({
        'type': 'header',
        'v': 2,
        'schema_version': db.schemaVersion,
        'vault_type': session.type.code,
        'created_at': nowUtcIso(),
        'encryption_profile': _encryptionProfile,
        'scope': scope.code,
        's': base64Encode(salt),
      }));

      if (scope != BackupScope.filesOnly) {
        final tables = backupTablesForVersion(db.schemaVersion);
        for (final table in tables) {
          var offset = 0;
          var batchIndex = 0;
          var tableCount = 0;
          while (true) {
            final rows = (await db.customSelect(
              'SELECT * FROM $table LIMIT $_tableBatchSize OFFSET $offset',
            ).get())
                .map((r) => r.data)
                .toList();
            if (rows.isEmpty) break;
            final plain = utf8.encode(jsonEncode(rows));
            final box = await _aead.encrypt(
              plain,
              secretKey: key,
              aad: utf8.encode('stream-table:$table:$batchIndex'),
            );
            sink.writeln(jsonEncode({
              'type': 'table_batch',
              'table': table,
              'batch': batchIndex,
              'count': rows.length,
              'd': base64Encode(box.concatenation()),
            }));
            tableCount += rows.length;
            offset += rows.length;
            batchIndex++;
            tableBatches++;
            if (rows.length < _tableBatchSize) break;
          }
          recordCounts[table] = tableCount;
        }
      }

      if (scope != BackupScope.dataOnly) {
        for (final fileName in await session.files()) {
          final clear = await session.get(fileName);
          final fileHash = await sha256Hex(clear);
          final totalChunks = clear.isEmpty
              ? 1
              : (clear.length + _fileChunkSize - 1) ~/ _fileChunkSize;

          for (var i = 0; i < totalChunks; i++) {
            final start = i * _fileChunkSize;
            final end = (start + _fileChunkSize).clamp(0, clear.length);
            final slice = clear.sublist(start, end);
            final box = await _aead.encrypt(
              slice,
              secretKey: key,
              aad: utf8.encode('stream-file:$fileName:$i'),
            );
            sink.writeln(jsonEncode({
              'type': 'file_chunk',
              'name': fileName,
              'index': i,
              'total': totalChunks,
              if (i == totalChunks - 1) 'sha256': fileHash,
              'd': base64Encode(box.concatenation()),
            }));
            fileChunks++;
          }
          fileCount++;
        }
      }

      final footerPayload = utf8.encode(jsonEncode({
        'table_batches': tableBatches,
        'file_chunks': fileChunks,
        'file_count': fileCount,
        'record_counts': recordCounts,
      }));
      final footerBox = await _aead.encrypt(
        footerPayload,
        secretKey: key,
        aad: utf8.encode('stream-footer'),
      );
      sink.writeln(jsonEncode({
        'type': 'footer',
        'd': base64Encode(footerBox.concatenation()),
      }));

      await sink.flush();
    } finally {
      await sink.close();
    }

    final sha = await computeFileSha256Hex(outputFile);
    final size = await outputFile.length();
    return StreamingBackupResult(
      file: outputFile,
      sha256: sha,
      sizeBytes: size,
      schemaVersion: db.schemaVersion,
      fileCount: fileCount,
      recordCounts: recordCounts,
    );
  }

  /// استعادة متدفقة لنسخة (.ldbc v2) إلى خزينة جديدة مع التراجع التلقائي عند أي فشل.
  static Future<String> restoreFullStreamingBackup({
    required VaultService service,
    required File backupFile,
    required String backupPass,
    required String name,
    required String vaultPass,
  }) async {
    SecretKey? key;
    String? vaultId;
    VaultSession? session;
    VaultDb? db;
    var targetVersion = VaultDb.currentSchemaVersion;
    var tableBatches = 0;
    var fileChunks = 0;
    var restoredFiles = 0;
    final actualCounts = <String, int>{};
    var footerVerified = false;
    var triggersDropped = false;
    var trashCleared = false;

    String? currentFileName;
    int expectedFileTotal = 0;
    int nextFileIndex = 0;
    BytesBuilder? singleFileBuffer;

    try {
      await for (final line in backupFile
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (line.trim().isEmpty) continue;
        final rec = jsonDecode(line) as Map<String, dynamic>;
        final type = rec['type'];

        if (type == 'header') {
          if (rec['v'] != 2) {
            throw const IntegrityError('إصدار النسخة المتدفقة غير مدعوم.');
          }
          key = await _deriveKey(backupPass, base64Decode(rec['s'] as String));
          targetVersion = ((rec['schema_version'] as num?)?.toInt() ??
                  VaultDb.currentSchemaVersion)
              .clamp(2, VaultDb.currentSchemaVersion);
          final vaultType = VaultType.fromCode(rec['vault_type'] as String?);
          vaultId = await service.create(name, vaultPass, type: vaultType);
          session = await service.unlock(vaultId, vaultPass);
          db = await VaultDb.open(session, version: targetVersion);
          await dropAuditAndMinutesTriggers(db, targetVersion);
          triggersDropped = true;
        } else if (type == 'table_batch') {
          if (key == null || db == null) {
            throw const IntegrityError('ترويسة النسخة المتدفقة مفقودة.');
          }
          final tableName = rec['table'] as String;
          final batchIdx = (rec['batch'] as num).toInt();
          final expectedCount = (rec['count'] as num).toInt();
          final box = SecretBox.fromConcatenation(
            base64Decode(rec['d'] as String),
            nonceLength: 12,
            macLength: 16,
          );
          final plain = await _aead.decrypt(
            box,
            secretKey: key,
            aad: utf8.encode('stream-table:$tableName:$batchIdx'),
          );
          final rows = jsonDecode(utf8.decode(plain)) as List<dynamic>;
          if (rows.length != expectedCount) {
            throw IntegrityError('عدم تطابق حجم دفعة الجدول: $tableName');
          }
          await db.transaction(() async {
            if (tableName == 'trash_policies' &&
                !trashCleared &&
                targetVersion >= 15) {
              await db!.customStatement('DELETE FROM trash_policies');
              trashCleared = true;
            }
            for (final item in rows) {
              await insertBackupRow(db!, tableName, item as Map<String, dynamic>);
            }
          });
          actualCounts[tableName] = (actualCounts[tableName] ?? 0) + rows.length;
          tableBatches++;
        } else if (type == 'file_chunk') {
          if (key == null || session == null) {
            throw const IntegrityError('ترويسة النسخة المتدفقة مفقودة.');
          }
          final fileName = rec['name'] as String;
          final idx = (rec['index'] as num).toInt();
          final total = (rec['total'] as num).toInt();
          final box = SecretBox.fromConcatenation(
            base64Decode(rec['d'] as String),
            nonceLength: 12,
            macLength: 16,
          );
          final slice = await _aead.decrypt(
            box,
            secretKey: key,
            aad: utf8.encode('stream-file:$fileName:$idx'),
          );

          if (idx == 0) {
            if (currentFileName != null) {
              throw const IntegrityError('ملف غير مكتمل في النسخة المتدفقة.');
            }
            currentFileName = fileName;
            expectedFileTotal = total;
            nextFileIndex = 0;
            singleFileBuffer = BytesBuilder(copy: false);
          }

          if (fileName != currentFileName ||
              idx != nextFileIndex ||
              total != expectedFileTotal) {
            throw IntegrityError('تسلسل أجزاء الملف غير صحيح: $fileName');
          }

          singleFileBuffer!.add(slice);
          nextFileIndex++;
          fileChunks++;

          if (nextFileIndex == expectedFileTotal) {
            final fullBytes = singleFileBuffer!.takeBytes();
            final expectedHash = rec['sha256'] as String?;
            if (expectedHash == null ||
                await sha256Hex(fullBytes) != expectedHash) {
              throw IntegrityError('فشل تحقق البصمة للملف: $fileName');
            }
            await session.put(fileName, fullBytes);
            restoredFiles++;
            currentFileName = null;
            singleFileBuffer = null;
          }
        } else if (type == 'footer') {
          if (key == null || db == null) {
            throw const IntegrityError('ترويسة النسخة المتدفقة مفقودة.');
          }
          final box = SecretBox.fromConcatenation(
            base64Decode(rec['d'] as String),
            nonceLength: 12,
            macLength: 16,
          );
          final plain = await _aead.decrypt(
            box,
            secretKey: key,
            aad: utf8.encode('stream-footer'),
          );
          final summary = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
          if (summary['table_batches'] != tableBatches ||
              summary['file_chunks'] != fileChunks ||
              summary['file_count'] != restoredFiles) {
            throw const IntegrityError('تذييل النسخة المتدفقة لا يطابق المحتوى.');
          }
          final expectedCounts =
              (summary['record_counts'] as Map<String, dynamic>)
                  .map((k, v) => MapEntry(k, (v as num).toInt()));
          for (final entry in expectedCounts.entries) {
            if (await db.count(entry.key) != entry.value) {
              throw IntegrityError('عدم تطابق عدد السجلات في الجدول: ${entry.key}');
            }
          }
          footerVerified = true;
        }
      }

      if (!footerVerified || currentFileName != null) {
        throw const IntegrityError('النسخة الاحتياطية المتدفقة مبتورة أو غير مكتملة.');
      }

      if (triggersDropped && db != null) {
        await recreateAuditAndMinutesTriggers(db, targetVersion);
      }

      await db?.close();
      session?.lock();
      return vaultId!;
    } catch (_) {
      await db?.close();
      session?.lock();
      if (vaultId != null) {
        await service.deleteVault(vaultId);
      }
      rethrow;
    }
  }
}

/// فحص ترويسة ملف نسخة احتياطية (.ldbc أو .ldb) دون فك تشفير المحتوى.
Future<Map<String, Object?>> inspectBackupFile(File file) async {
  final firstLine = await file
      .openRead()
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .first;
  final trimmed = firstLine.trim();
  if (trimmed.startsWith('{') && trimmed.contains('"type":"header"')) {
    final header = jsonDecode(trimmed) as Map<String, dynamic>;
    return {
      'version': header['v'],
      'created_at': header['created_at'],
      'schema_version': header['schema_version'],
      'vault_type': header['vault_type'],
      'encryption_profile':
          header['encryption_profile'] ?? 'AES-256-GCM+Argon2id-19MiB-2it',
      'format': 'ldbc',
    };
  }
  return inspectBackupEnvelope(await file.readAsBytes());
}

/// استعادة تلقائية تدعم صيغة البث (.ldbc v2) والصيغة الكلاسيكية (.ldb v1/v2).
Future<String> restoreBackupFromFile(
  VaultService service,
  File file,
  String backupPass,
  String name,
  String vaultPass,
) async {
  final firstLine = await file
      .openRead()
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .first;
  final trimmed = firstLine.trim();
  if (trimmed.startsWith('{') && trimmed.contains('"type":"header"')) {
    return StreamingBackupService.restoreFullStreamingBackup(
      service: service,
      backupFile: file,
      backupPass: backupPass,
      name: name,
      vaultPass: vaultPass,
    );
  }
  return restoreBackup(
    service,
    await file.readAsBytes(),
    backupPass,
    name,
    vaultPass,
  );
}
