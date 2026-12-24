import 'dart:io';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/documents/data/document_operations_repository.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/documents/domain/document_operations_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('All 12 required operations in DocumentOperationType are present', () {
    expect(DocumentOperationType.values.length, 12);
    expect(
      DocumentOperationType.values.map((e) => e.labelAr).toList(),
      containsAll([
        'استيراد',
        'إنشاء مجلد',
        'تثبيت',
        'أرشفة',
        'تحرير',
        'نسخ',
        'نقل',
        'مشاركة',
        'تصدير',
        'حذف',
        'استعادة النسخ',
        'بحث شامل',
      ]),
    );
  });

  test('Safe folder deletion blocks case-linked docs until detached, keeping docs intact', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('عمليات 5.3', 'ops-pass-1'),
      'ops-pass-1',
    );
    final db = await VaultDb.open(session);
    const ownerGuard = PermissionGuard(role: AppRole.vaultOwner);
    const lawyerGuard = PermissionGuard(role: AppRole.lawyer);
    final docs = DocumentRepository(db, session, lawyerGuard);
    final ops = DocumentOperationsRepository(db, lawyerGuard,
        session: session, actorId: 'lawyer_1');
    final ownerOps = DocumentOperationsRepository(db, ownerGuard,
        session: session, actorId: 'owner_1');

    // استيراد + إنشاء مجلد
    final doc = await docs.importOriginal(
      originalName: 'مذكرة_دفاع.pdf',
      bytes: 'SYNTHETIC-BRIEF'.codeUnits,
      mimeType: 'application/pdf',
    );
    final folderA = await ops.createFolder(name: 'ملف القضية 125');
    final folderB = await ops.createFolder(name: 'الأرشيف الدائم');

    // نقل + تثبيت + تحرير + نسخ + مشاركة + تصدير
    await ops.moveDocumentToFolder(
      documentId: doc.documentId,
      toFolderId: folderA,
    );
    await ops.setDocumentPinned(doc.documentId, true);
    await ops.setFolderPinned(folderA, true);
    await ops.editDocumentDetails(
      documentId: doc.documentId,
      description: 'مذكرة دفاع نهائية',
      notes: 'تُراجع قبل الجلسة',
    );
    final copiedId = await ops.copyDocument(
      sourceDocumentId: doc.documentId,
      targetFolderId: folderB,
    );
    expect(copiedId, isNot(doc.documentId));
    expect(await docs.readVerifiedOriginal(copiedId), 'SYNTHETIC-BRIEF'.codeUnits);

    final shareId = await ops.recordLocalShare(
      documentId: doc.documentId,
      sharedTo: 'العميل أحمد',
      channel: DocumentShareChannel.handDelivery,
      purpose: 'اطلاع قبل الجلسة',
    );
    expect(shareId, isNotEmpty);
    final shares = await ops.listDocumentShares(doc.documentId);
    expect(shares.length, 1);

    final exportData = await ops.prepareDocumentExport(doc.documentId);
    expect(exportData['original_name'], 'مذكرة_دفاع.pdf');

    // ربط المستند بقضية
    await db.customInsert(
      "INSERT INTO document_links(document_id, entity_type, entity_id, relationship_type) VALUES (?, 'court_case', 'CASE-125-2026', 'primary_case')",
      variables: [Variable.withString(doc.documentId)],
    );

    // بحث شامل
    final hits = await ops.globalSearch('CASE-125-2026');
    expect(hits.map((h) => h.entityId), contains(doc.documentId));

    // محاولة حذف المجلد بدون معالجة الارتباطات => يُمنع مع تحذير!
    final blocked = await ops.safeDeleteFolder(
      folderId: folderA,
      reason: 'تنظيف المجلدات',
    );
    expect(blocked.deleted, isFalse);
    expect(blocked.requiresWarning, isTrue);
    expect(blocked.conflicts.length, 1);

    // حذف المجلد مع اختيار فصل المستندات والإبقاء عليها
    final detached = await ops.safeDeleteFolder(
      folderId: folderA,
      reason: 'تنظيف بعد فصل الارتباط',
      resolution: FolderLinkResolution.detachKeepDocuments,
    );
    expect(detached.deleted, isTrue);
    expect(detached.detachedDocumentCount, 1);

    // المستند ورابطه القضائي ما زالا موجودَين!
    final stillThere = await ops.globalSearch('مذكرة_دفاع');
    expect(stillThere.map((h) => h.entityId), contains(doc.documentId));

    // استعادة المجلد من السلة
    await ops.restoreFromTrash(detached.trashId!);

    // حذف منطقي لمستند ثم التحقق من سياسة الاحتفاظ والصلاحية
    final trashId = await ops.softDeleteDocument(
      documentId: copiedId,
      reason: 'نسخة مكررة',
    );
    final trashItems = await ops.listTrashItems();
    expect(trashItems.single.deletedBy, 'lawyer_1');
    expect(trashItems.single.deletionReason, 'نسخة مكررة');

    // المحامي لا يملك صلاحية الحذف النهائي
    expect(
      () => ops.permanentlyDeleteFromTrash(
        trashId: trashId,
        confirmedTwice: true,
        reason: 'اختبار صلاحية',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );

    // المالك ممنوع من الحذف النهائي قبل انتهاء المهلة بدون تجاوز صريح للسياسة
    expect(
      () => ownerOps.permanentlyDeleteFromTrash(
        trashId: trashId,
        confirmedTwice: true,
        reason: 'حذف مبكر',
      ),
      throwsA(isA<ValidationError>()),
    );

    // المالك يحذف نهائياً مع تأكيد مزدوج وتجاوز صريح موثق للسياسة
    await ownerOps.permanentlyDeleteFromTrash(
      trashId: trashId,
      confirmedTwice: true,
      reason: 'موافقة المالك الصريحة',
      overrideRetentionPolicy: true,
    );
    expect(await ops.listTrashItems(), isEmpty);

    await db.close();
    session.lock();
  });

  test('Permanent delete removes the encrypted file but keeps the copy', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('حذف نهائي', 'purge-pass-1'),
      'purge-pass-1',
    );
    final db = await VaultDb.open(session);
    const owner = PermissionGuard(role: AppRole.vaultOwner);
    final docs = DocumentRepository(db, session, owner);
    final ops = DocumentOperationsRepository(db, owner, session: session);

    final doc = await docs.importOriginal(
      originalName: 'سري.txt',
      bytes: 'TO-BE-PURGED'.codeUnits,
      mimeType: 'text/plain',
    );
    final copyId = await ops.copyDocument(sourceDocumentId: doc.documentId);
    final trashId = await ops.softDeleteDocument(
      documentId: doc.documentId,
      reason: 'اختبار',
    );
    expect(await session.exists(doc.encryptedObjectId), isTrue);

    await ops.permanentlyDeleteFromTrash(
      trashId: trashId,
      confirmedTwice: true,
      reason: 'اختبار',
      overrideRetentionPolicy: true,
    );
    expect(await session.exists(doc.encryptedObjectId), isFalse);
    expect(await docs.readVerifiedOriginal(copyId), 'TO-BE-PURGED'.codeUnits);

    await db.close();
    session.lock();
  });

  test('Migration v14 -> v15 creates document_share_log & trash_policies cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v15', 'mig15-pass'),
      'mig15-pass',
    );

    var db = await VaultDb.open(session, version: 14);
    await db.close();
    db = await VaultDb.open(session, version: 15);
    expect(await db.count('document_share_log'), 0);
    expect(await db.count('trash_policies'), 1);
    await db.close();
    session.lock();
  });
}
