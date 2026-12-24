import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup.dart';
import 'package:legaldesk/core/backup/streaming_backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'vault_test.dart' show MemKeyStore;

void main() {
  test('Full streaming backup (.ldbc v2) restores DB + multi-chunk files & rolls back on error', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final keys = MemKeyStore();
    final service = VaultService(dir, keys);

    final idA = await service.create('SourceVault', 'password-a', type: VaultType.lawOffice);
    final sA = await service.unlock(idA, 'password-a');
    final dbA = await VaultDb.open(sA);
    await dbA.addMatter('قضية بث متدفق');

    // > 1 MiB file to exercise multi-chunk streaming (chunk size = 512 KiB).
    final largeBytes = Uint8List.fromList(
      List<int>.generate(1200 * 1024, (i) => (i * 31 + 7) & 0xff),
    );
    await sA.put('large_doc', largeBytes);
    await sA.put('small_doc', 'hello-stream'.codeUnits);

    final ldbcFile = File('${dir.path}/full.ldbc');
    final res = await StreamingBackupService.writeFullStreamingBackup(
      session: sA,
      db: dbA,
      outputFile: ldbcFile,
      backupPass: 'backup-pass-123',
    );
    expect(res.fileCount, 2);
    expect(res.recordCounts['matters'], 1);
    expect(res.sha256, await computeFileSha256Hex(ldbcFile));

    final info = await inspectBackupFile(ldbcFile);
    expect(info['version'], 2);
    expect(info['format'], 'ldbc');
    expect(info['vault_type'], 'law_office');

    // Wrong password must fail and leave no orphan vault/key.
    await expectLater(
      restoreBackupFromFile(service, ldbcFile, 'wrong-pass-123', 'Bad', 'password-b'),
      throwsA(anything),
    );
    expect((await service.list()).length, 1);
    expect(keys.m.length, 1);

    // Truncated backup (missing footer) must fail and leave no orphan vault/key.
    final lines = await ldbcFile.readAsLines();
    final truncatedFile = File('${dir.path}/truncated.ldbc');
    await truncatedFile.writeAsString('${lines.take(lines.length - 1).join('\n')}\n');
    await expectLater(
      restoreBackupFromFile(service, truncatedFile, 'backup-pass-123', 'Trunc', 'password-b'),
      throwsA(anything),
    );
    expect((await service.list()).length, 1);
    expect(keys.m.length, 1);

    // Valid restore into new vault via auto-detecting restoreBackupFromFile.
    final idB = await restoreBackupFromFile(
      service,
      ldbcFile,
      'backup-pass-123',
      'RestoredVault',
      'password-b',
    );
    final sB = await service.unlock(idB, 'password-b');
    final dbB = await VaultDb.open(sB);
    expect(await dbB.count('matters'), 1);
    expect(await dbB.count('audit_events'), 1);
    expect(await sB.get('small_doc'), 'hello-stream'.codeUnits);
    expect(await sB.get('large_doc'), largeBytes);

    // Also verify legacy .ldb still restores via restoreBackupFromFile.
    final legacy = await createBackup(sA, dbA, 'legacy-pass-123');
    final ldbFile = File('${dir.path}/legacy.ldb');
    await ldbFile.writeAsBytes(legacy.bytes);
    final idC = await restoreBackupFromFile(
      service,
      ldbFile,
      'legacy-pass-123',
      'LegacyRestored',
      'password-c',
    );
    final sC = await service.unlock(idC, 'password-c');
    final dbC = await VaultDb.open(sC);
    expect(await dbC.count('matters'), 1);

    await dbA.close();
    await dbB.close();
    await dbC.close();
    sA.lock();
    sB.lock();
    sC.lock();
  });
}
