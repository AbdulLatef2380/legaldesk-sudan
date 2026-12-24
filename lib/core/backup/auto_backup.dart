import 'dart:io';
import '../database/db.dart';
import '../permissions/rbac.dart';
import '../storage/vault.dart';
import '../../features/settings/data/settings_repository.dart';
import '../../features/settings/domain/settings_models.dart';
import 'backup.dart';

/// نسخ تلقائي مشفر عند فتح الخزينة، حسب المدة وعدد النسخ الذي يختاره المستخدم.
class AutoBackup {
  AutoBackup({
    required this.session,
    required this.db,
    required this.guard,
    required this.keys,
    required this.directory,
  });

  final VaultSession session;
  final VaultDb db;
  final PermissionGuard guard;
  final KeyStore keys;
  final Directory directory;

  static const note = 'auto';
  static String passwordKey(String vaultId) => '__autobackup_$vaultId';

  String get _prefix => 'legaldesk-auto-${session.id}-';

  Future<bool> hasPassword() async =>
      await keys.read(passwordKey(session.id)) != null;

  /// تُحفظ في المخزن الآمن للجهاز؛ null يحذفها.
  Future<void> setPassword(String? password) {
    guard.require(AppPermission.backupCreate);
    final key = passwordKey(session.id);
    return password == null ? keys.delete(key) : keys.write(key, password);
  }

  /// يعيد اسم الملف إذا أُنشئت نسخة، وإلا null.
  Future<String?> runIfDue(AppSettingsModel settings, {DateTime? now}) async {
    if (!settings.autoBackupEnabled ||
        !guard.can(AppPermission.backupCreate)) {
      return null;
    }
    final password = await keys.read(passwordKey(session.id));
    if (password == null) return null;

    final time = (now ?? DateTime.now()).toUtc();
    final existing = await _autoFiles();
    if (existing.isNotEmpty) {
      final name = existing.first.uri.pathSegments.last;
      final stamp = int.tryParse(
          name.substring(_prefix.length, name.length - '.ldb'.length));
      if (stamp != null &&
          time
                  .difference(DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true))
                  .inDays <
              settings.autoBackupIntervalDays) {
        return null;
      }
    }

    final result = await createBackup(session, db, password);
    await directory.create(recursive: true);
    final fileName = '$_prefix${time.millisecondsSinceEpoch}.ldb';
    final tmp = File('${directory.path}/$fileName.tmp');
    await tmp.writeAsBytes(result.bytes, flush: true);

    final hash = await sha256Hex(result.bytes);
    // تحقق من سلامة الكتابة: قراءة الملف ومطابقة بصمته (ليس اختبار استعادة).
    if (settings.backupVerifyAfterCreate &&
        await sha256Hex(await tmp.readAsBytes()) != hash) {
      await tmp.delete();
      throw const FileSystemException('backup verification failed');
    }
    await tmp.rename('${directory.path}/$fileName');

    await SettingsRepository(db, guard).recordBackupEvent(
      fileName: fileName,
      sizeBytes: result.bytes.length,
      sha256: hash,
      status: settings.backupVerifyAfterCreate
          ? BackupEntryStatus.verified
          : BackupEntryStatus.created,
      notes: note,
    );

    // الحذف يشمل النسخ التلقائية لهذه الخزينة فقط، ولا يمس النسخ اليدوية.
    for (final old
        in (await _autoFiles()).skip(settings.backupRetentionCount)) {
      await old.delete();
    }
    return fileName;
  }

  /// الأحدث أولاً.
  Future<List<File>> _autoFiles() async {
    if (!await directory.exists()) return [];
    final files = [
      await for (final f in directory.list())
        if (f is File &&
            f.uri.pathSegments.last.startsWith(_prefix) &&
            f.path.endsWith('.ldb'))
          f,
    ];
    return files..sort((a, b) => b.path.compareTo(a.path));
  }
}
