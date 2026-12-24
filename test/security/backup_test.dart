import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'vault_test.dart' show MemKeyStore;

void main() {
  test('restore into new vault with manifest check; failed restore leaves no orphan key', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final keys = MemKeyStore();
    final service = VaultService(dir, keys);
    final idA = await service.create('A', 'password-a', type: VaultType.lawOffice);
    final a = await service.unlock(idA, 'password-a');
    final db = await VaultDb.open(a);
    await db.addMatter('synthetic');
    await a.put('doc', [1, 2, 3]);

    final backup = await createBackup(a, db, 'backup-pass');
    expect(backup.manifest.schemaVersion, VaultDb.currentSchemaVersion);
    expect(backup.manifest.fileCount, 1);
    expect(backup.manifest.recordCounts['matters'], 1);
    expect(backup.manifest.recordCounts['audit_events'], 1);
    await db.close();

    final info = inspectBackupEnvelope(backup.bytes);
    expect(info['version'], 2);
    expect(info['vault_type'], 'law_office');

    await expectLater(
      restoreBackup(service, backup.bytes, 'wrong-pass', 'B', 'password-b'),
      throwsA(anything),
    );
    expect((await service.list()).length, 1);
    expect(keys.m.length, 1);

    final broken = [...backup.bytes];
    broken[broken.length ~/ 2] ^= 1;
    await expectLater(
      restoreBackup(service, broken, 'backup-pass', 'C', 'password-c'),
      throwsA(anything),
    );
    expect((await service.list()).length, 1);
    expect(keys.m.length, 1);

    final idB = await restoreBackup(
      service,
      backup.bytes,
      'backup-pass',
      'B',
      'password-b',
    );
    final b = await service.unlock(idB, 'password-b');
    final db2 = await VaultDb.open(b);
    expect(await db2.count('matters'), 1);
    expect(await db2.count('audit_events'), 1);
    expect(await b.get('doc'), [1, 2, 3]);
    await db2.close();
  });
}
