import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/documents/data/document_archive_repository.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/documents/domain/document_archive_categories.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('DocumentArchiveRepository supports all 11 operational categories, rich metadata, search & expiry tracking', () async {
    expect(DocumentPrimaryCategory.values.length, 11);

    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('أرشيف المستندات', 'arch-pass-1'),
      'arch-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final docs = DocumentRepository(db, session, guard);
    final archive = DocumentArchiveRepository(db, guard, actorId: 'lawyer_1');

    final d1 = await docs.importOriginal(
      originalName: 'جواز_سفر.txt',
      bytes: 'SYNTHETIC-PASSPORT'.codeUnits,
      mimeType: 'text/plain',
    );
    final d2 = await docs.importOriginal(
      originalName: 'شهادة_بحث.txt',
      bytes: 'SYNTHETIC-TITLE-DEED'.codeUnits,
      mimeType: 'text/plain',
    );
    final d3 = await docs.importOriginal(
      originalName: 'محضر_تحري.txt',
      bytes: 'SYNTHETIC-INVESTIGATION'.codeUnits,
      mimeType: 'text/plain',
    );

    await archive.upsertMetadata(
      documentId: d1.documentId,
      primaryCategory: DocumentPrimaryCategory.personal,
      subCategory: 'جواز السفر',
      docNumber: 'P-998877',
      issuingAuthority: 'الإدارة العامة للجوازات',
      holderName: 'محمد تجريبي',
      issuedDate: '2022-01-01',
      expiryDate: '2027-01-01',
      isOriginal: true,
    );
    await archive.upsertMetadata(
      documentId: d2.documentId,
      primaryCategory: DocumentPrimaryCategory.realEstate,
      subCategory: 'شهادة ملكية/بحث',
      docNumber: 'RE-4455',
      issuingAuthority: 'تسجيلات الأراضي',
      propertyRef: 'قطعة 14 - مربع 3',
      isOriginal: true,
    );
    await archive.upsertMetadata(
      documentId: d3.documentId,
      primaryCategory: DocumentPrimaryCategory.criminal,
      subCategory: 'محضر تحري',
      caseNumberRef: 'CR-12/2026',
      isOriginal: false,
    );

    // بحث بالفئة
    final personal = await archive.searchArchive(
      primaryCategory: DocumentPrimaryCategory.personal,
    );
    expect(personal.length, 1);
    expect(personal.first.metadata.docNumber, 'P-998877');

    // بحث بالوثائق التي تنتهي صلاحيتها
    final expiring = await archive.listExpiringDocuments(
      beforeDateUtc: '2027-03-01',
    );
    expect(expiring.map((e) => e.documentId), [d1.documentId]);

    // البحث بالأصول فقط
    final originals = await archive.searchArchive(onlyOriginals: true);
    expect(originals.length, 2);

    // عدادات الفئات الـ 11
    final counts = await archive.categoryCounts();
    expect(counts[DocumentPrimaryCategory.personal], 1);
    expect(counts[DocumentPrimaryCategory.realEstate], 1);
    expect(counts[DocumentPrimaryCategory.criminal], 1);
    expect(counts[DocumentPrimaryCategory.financial], 0);

    // تصدير فهرس CSV
    final csv = await archive.exportArchiveIndexCsv();
    expect(csv, contains('document_id,primary_category,sub_category'));
    expect(csv, contains('الأوراق الشخصية'));
    expect(csv, contains('P-998877'));

    await db.close();
    session.lock();
  });

  test('Migration v12 -> v13 creates document_archive_metadata cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v13', 'mig13-pass'),
      'mig13-pass',
    );

    var db = await VaultDb.open(session, version: 12);
    await db.close();
    db = await VaultDb.open(session, version: 13);
    expect(await db.count('document_archive_metadata'), 0);
    await db.close();
    session.lock();
  });
}
