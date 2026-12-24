import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'vault_test.dart' show MemKeyStore;

void main() {
  test('restore keeps the backed-up trash policy instead of the seeded row', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final a = await service.unlock(await service.create('A', 'password-a'), 'password-a');
    final db = await VaultDb.open(a);
    await db.customStatement(
        "UPDATE trash_policies SET retention_days = 77 WHERE policy_key = 'default'");
    final backup = await createBackup(a, db, 'backup-pass');
    await db.close();

    final id = await restoreBackup(service, backup.bytes, 'backup-pass', 'B', 'password-b');
    final b = await service.unlock(id, 'password-b');
    final restored = await VaultDb.open(b);
    final row = await restored
        .customSelect('SELECT retention_days FROM trash_policies')
        .getSingle();
    expect(row.read<int>('retention_days'), 77);
    await restored.close();
  });

  test('archivist and viewer cannot read document content without delegation', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final s = await service.unlock(await service.create('A', 'password-a'), 'password-a');
    final db = await VaultDb.open(s);
    final doc = await DocumentRepository(db, s, const PermissionGuard(role: AppRole.lawyer))
        .importOriginal(originalName: 'x.txt', bytes: [1, 2, 3]);
    for (final role in [AppRole.archivist, AppRole.viewer]) {
      await expectLater(
        DocumentRepository(db, s, PermissionGuard(role: role))
            .readVerifiedOriginal(doc.documentId),
        throwsA(isA<PermissionDeniedError>()),
      );
    }
    final delegated = DocumentRepository(
        db,
        s,
        const PermissionGuard(
            role: AppRole.viewer,
            delegatedPermissions: {AppPermission.documentView}));
    expect(await delegated.readVerifiedOriginal(doc.documentId), [1, 2, 3]);
    await db.close();
  });
}
