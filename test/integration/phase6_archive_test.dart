import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/archive/data/archive_repository.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Phase 6: folders, tags, custom fields, dedup hint, soft delete/restore, double-confirm purge', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('أرشيف تجريبي', 'password-p6'),
      'password-p6',
    );
    final db = await VaultDb.open(session);

    final ownerArchive = ArchiveRepository(
      db,
      const PermissionGuard(role: AppRole.vaultOwner),
    );
    final lawyerArchive = ArchiveRepository(
      db,
      const PermissionGuard(role: AppRole.lawyer),
    );
    final docs = DocumentRepository(
      db,
      session,
      const PermissionGuard(role: AppRole.lawyer),
    );

    // 1) مجلد + تثبيت + نقل + أرشفة دون ضياع الروابط.
    final rootFolder = await ownerArchive.createFolder(name: 'مجلد رئيسي');
    final subFolder = await ownerArchive.createFolder(name: 'مجلد فرعي');
    await ownerArchive.setFolderPinned(rootFolder, true);
    await ownerArchive.moveFolder(folderId: subFolder, newParentId: rootFolder);

    final doc = await docs.importOriginal(
      originalName: 'عقد تجريبي.txt',
      bytes: 'DUP-TEST-BYTES'.codeUnits,
      mimeType: 'text/plain',
    );
    await ownerArchive.addEntityToFolder(
      folderId: subFolder,
      entityType: 'document',
      entityId: doc.documentId,
    );
    await ownerArchive.archiveFolder(subFolder);
    expect(await db.count('folder_items'), 1);

    // 2) الوسوم والحقول المخصصة وتلميح التكرار.
    await ownerArchive.tagDocument(doc.documentId, 'عقد');
    await ownerArchive.tagDocument(doc.documentId, 'تجريبي');
    expect(await ownerArchive.listTagsForDocument(doc.documentId), ['تجريبي', 'عقد']);

    final fieldId = await ownerArchive.defineCustomField(
      entityType: 'document',
      fieldKey: 'shelf_code',
      labelAr: 'رمز الرف',
    );
    await ownerArchive.setCustomFieldValue(
      entityType: 'document',
      entityId: doc.documentId,
      fieldId: fieldId,
      value: 'A-12',
    );

    final dups = await ownerArchive.findDuplicateDocumentsBySha256(doc.sha256);
    expect(dups.length, 1);

    // 3) سلة المحذوفات والاستعادة تحفظ الوسوم والروابط.
    final trashId = await lawyerArchive.softDeleteDocument(
      documentId: doc.documentId,
      reason: 'حذف مؤقت للاختبار',
    );
    expect((await docs.list()).length, 0);

    await ownerArchive.restoreFromTrash(trashId);
    expect((await docs.list()).length, 1);
    expect(await ownerArchive.listTagsForDocument(doc.documentId), ['تجريبي', 'عقد']);

    // 4) الحذف النهائي يتطلب صلاحية vaultOwner وتأكيداً مزدوجاً.
    final trashId2 = await lawyerArchive.softDeleteDocument(
      documentId: doc.documentId,
      reason: 'اختبار حذف نهائي',
    );
    await expectLater(
      lawyerArchive.permanentlyDeleteFromTrash(
        trashId: trashId2,
        confirmedTwice: true,
        reason: 'غير مخول',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );
    await expectLater(
      ownerArchive.permanentlyDeleteFromTrash(
        trashId: trashId2,
        confirmedTwice: false,
        reason: 'دون تأكيد مزدوج',
      ),
      throwsA(isA<ValidationError>()),
    );
    await ownerArchive.permanentlyDeleteFromTrash(
      trashId: trashId2,
      confirmedTwice: true,
      reason: 'معتمد للاختبار',
    );
    expect(await db.count('documents'), 0);

    // 5) النسخة الاحتياطية v6 تشمل جداول المرحلة 6.
    final backup = await createBackup(session, db, 'backup-pass-p6');
    expect(backup.manifest.schemaVersion, VaultDb.currentSchemaVersion);
    expect(backup.manifest.recordCounts['folders'], 2);
    expect(backup.manifest.recordCounts['custom_field_definitions'], 1);

    await db.close();
    session.lock();
  });
}
