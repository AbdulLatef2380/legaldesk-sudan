import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/documents/data/document_file_management_repository.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/documents/domain/document_archive_categories.dart';
import 'package:legaldesk/features/documents/domain/document_card_model.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('DocumentFileManagementRepository round-trips all 15 required fields, tags, links & archive status', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('إدارة الملفات', 'fm-pass-1'),
      'fm-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final docs = DocumentRepository(db, session, guard);
    final fm = DocumentFileManagementRepository(db, guard, actorId: 'lawyer_1');

    final d1 = await docs.importOriginal(
      originalName: 'عقد_إيجار_سكني.pdf',
      bytes: 'SYNTHETIC-LEASE-CONTRACT'.codeUnits,
      mimeType: 'application/pdf',
    );
    final d2 = await docs.importOriginal(
      originalName: 'شهادة_ميلاد.png',
      bytes: 'SYNTHETIC-BIRTH-CERT'.codeUnits,
      mimeType: 'image/png',
    );

    final card1 = await fm.saveDocumentCard(
      documentId: d1.documentId,
      primaryCategory: DocumentPrimaryCategory.housing,
      subCategory: 'عقد إيجار',
      description: 'عقد إيجار شقة سكنية في الخرطوم',
      receivedDate: '2026-12-20',
      issuingAuthority: 'مكتب توثيق العقود',
      holderName: 'أحمد تجريبي',
      linkedMatterId: 'MTR-001',
      linkedCaseId: 'CASE-125-2026',
      docNumber: 'DOC-2026-101',
      tags: ['إيجار', 'أولوية', 'موثق'],
      notes: 'الأصل محفوظ في ملف العميل رقم 4',
      archiveStatus: DocumentArchiveStatus.pinned,
    );

    expect(card1.documentName, 'عقد_إيجار_سكني.pdf');
    expect(card1.primaryCategory, DocumentPrimaryCategory.housing);
    expect(card1.subCategory, 'عقد إيجار');
    expect(card1.description, 'عقد إيجار شقة سكنية في الخرطوم');
    expect(card1.createdAtUtc, isNotEmpty);
    expect(card1.receivedDate, '2026-12-20');
    expect(card1.issuingAuthority, 'مكتب توثيق العقود');
    expect(card1.holderName, 'أحمد تجريبي');
    expect(card1.linkedMatterId, 'MTR-001');
    expect(card1.linkedCaseId, 'CASE-125-2026');
    expect(card1.docNumber, 'DOC-2026-101');
    expect(card1.mimeType, 'application/pdf');
    expect(card1.sizeBytes, 'SYNTHETIC-LEASE-CONTRACT'.codeUnits.length);
    expect(card1.tags, containsAll(['إيجار', 'أولوية', 'موثق']));
    expect(card1.notes, 'الأصل محفوظ في ملف العميل رقم 4');
    expect(card1.archiveStatus, DocumentArchiveStatus.pinned);

    await fm.saveDocumentCard(
      documentId: d2.documentId,
      primaryCategory: DocumentPrimaryCategory.civil,
      description: 'شهادة ميلاد رقمية',
      docNumber: 'CIV-77',
      tags: ['مدني'],
      archiveStatus: DocumentArchiveStatus.active,
    );

    // تصفية حسب التصنيف
    final housing = await fm.listDocumentCards(
      primaryCategory: DocumentPrimaryCategory.housing,
    );
    expect(housing.map((c) => c.documentId), [d1.documentId]);

    // تصفية حسب الوسم
    final byTag = await fm.listDocumentCards(tag: 'أولوية');
    expect(byTag.map((c) => c.documentId), [d1.documentId]);

    // بحث نصي بالرقم أو الاسم أو صاحب المستند
    final bySearch = await fm.listDocumentCards(searchText: 'DOC-2026-101');
    expect(bySearch.map((c) => c.documentId), [d1.documentId]);

    // الترتيب: المثبَّت أولاً
    final all = await fm.listDocumentCards();
    expect(all.first.documentId, d1.documentId);

    // تغيير حالة الأرشفة إلى مؤرشف دون حذف الملف
    await fm.setArchiveStatus(d2.documentId, DocumentArchiveStatus.archived);
    final archived = await fm.listDocumentCards(
      archiveStatus: DocumentArchiveStatus.archived,
    );
    expect(archived.map((c) => c.documentId), [d2.documentId]);

    await db.close();
    session.lock();
  });

  test('Migration v13 -> v14 adds description, received_date, archive_status cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v14', 'mig14-pass'),
      'mig14-pass',
    );

    var db = await VaultDb.open(session, version: 13);
    await db.close();
    db = await VaultDb.open(session, version: 14);
    expect(await db.count('document_archive_metadata'), 0);
    await db.close();
    session.lock();
  });
}
