import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/auto_backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/settings/domain/settings_models.dart';

class _Keys implements KeyStore {
  final map = <String, String>{};
  @override
  Future<String?> read(String k) async => map[k];
  @override
  Future<void> write(String k, String v) async => map[k] = v;
  @override
  Future<void> delete(String k) async => map.remove(k);
}

void main() {
  test('النسخ التلقائي يلتزم بالمدة وعدد النسخ', () async {
    final root = await Directory.systemTemp.createTemp('auto');
    addTearDown(() => root.delete(recursive: true));
    final keys = _Keys();
    final service = VaultService(Directory('${root.path}/vaults'), keys);
    final id = await service.create('اختبار', 'password123');
    final session = await service.unlock(id, 'password123');
    final db = VaultDb.memory();
    addTearDown(db.close);
    final out = Directory('${root.path}/backups');
    final auto = AutoBackup(
      session: session,
      db: db,
      guard: const PermissionGuard(role: AppRole.vaultOwner),
      keys: keys,
      directory: out,
    );
    const settings = AppSettingsModel(
        autoBackupEnabled: true,
        autoBackupIntervalDays: 7,
        backupRetentionCount: 2);
    final start = DateTime.utc(2027, 1, 1);

    expect(await auto.runIfDue(settings, now: start), isNull); // بلا كلمة مرور
    await auto.setPassword('backup-pass-1');
    expect(await auto.runIfDue(settings, now: start), isNotNull);
    expect(
        await auto.runIfDue(settings, now: start.add(const Duration(days: 3))),
        isNull);
    for (final d in [8, 16]) {
      expect(await auto.runIfDue(settings, now: start.add(Duration(days: d))),
          isNotNull);
    }
    expect(out.listSync().length, 2);
  });
}
