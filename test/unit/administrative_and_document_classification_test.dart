import 'dart:io';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_cases/administrative/data/administrative_case_repository.dart';
import 'package:legaldesk/features/court_cases/administrative/domain/administrative_case_models.dart';
import 'package:legaldesk/features/court_cases/civil/data/civil_case_repository.dart';
import 'package:legaldesk/features/court_cases/civil/domain/civil_case_categories.dart';
import 'package:legaldesk/features/documents/data/document_classification_repository.dart';
import 'package:legaldesk/features/documents/domain/document_classification.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('AdministrativeCases and independent document classification work cleanly without cross-contaminating case domains', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('إداري وتصنيف وثائق', 'password-admin'),
      'password-admin',
    );
    final db = await VaultDb.open(session);
    const lawyerGuard = PermissionGuard(role: AppRole.lawyer);
    const viewerGuard = PermissionGuard(role: AppRole.viewer);

    // RBAC
    final viewerAdmin = AdministrativeCaseRepository(db, viewerGuard);
    await expectLater(
      viewerAdmin.createAdministrativeCase(
        subCategory: AdministrativeSubCategory.licensingDisputes,
        subject: 'مرفوض',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );

    final adminRepo = AdministrativeCaseRepository(db, lawyerGuard);
    expect(AdministrativeSubCategory.values.length, 5);
    for (final cat in AdministrativeSubCategory.values) {
      await adminRepo.createAdministrativeCase(
        subCategory: cat,
        subject: 'ملف إداري تجريبي (fixture-only): ${cat.labelAr}',
        publicEntityName: 'جهة عامة تجريبية',
        decisionReference: 'FIX-DEC-${cat.code}',
        applicantName: 'طاعن تجريبي',
      );
    }

    expect((await adminRepo.listCases()).length, 5);
    final stats = await adminRepo.statsBySubCategory();
    for (final cat in AdministrativeSubCategory.values) {
      expect(stats[cat.code], 1);
    }

    // إنشاء قضية مدنية + وثيقة صادرة من جهة حكومية كدليل إثبات
    final civilRepo = CivilCaseRepository(db, lawyerGuard);
    final civilCaseId = await civilRepo.createCivilCase(
      subCategory: CivilSubCategory.realEstate,
      subject: 'نزاع ملكية مدني تجريبي (fixture-only)',
    );

    final docId = 'doc-gov-fixture-001';
    await db.customInsert(
      'INSERT INTO documents(document_id, original_name, safe_name, mime_type, size_bytes, '
      'sha256, encrypted_object_id, classification, source, imported_at, created_by) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      variables: [
        Variable.withString(docId),
        Variable.withString('cert.pdf'),
        Variable.withString('cert.pdf'),
        Variable.withString('application/pdf'),
        Variable.withInt(1024),
        Variable.withString('0' * 64),
        Variable.withString('enc-obj-001'),
        Variable.withString('general'),
        Variable.withString(''),
        Variable.withString('2026-01-01T00:00:00Z'),
        Variable.withString('local'),
      ],
    );

    final docClassRepo = DocumentClassificationRepository(db, lawyerGuard);
    await docClassRepo.classifyDocument(
      documentId: docId,
      classification: DocumentClassification.governmentIssued,
      issuingSource: 'مكتب سجل أراضٍ تجريبي',
    );
    await docClassRepo.linkDocumentToCase(
      documentId: docId,
      caseId: civilCaseId,
      role: DocumentLinkRole.evidence,
    );

    final govDocs = await docClassRepo.listByClassification(
      classification: DocumentClassification.governmentIssued,
    );
    expect(govDocs.length, 1);
    expect(govDocs.single.documentId, docId);

    // التأكد أن ربط الوثيقة الحكومية لم يحوّل القضية المدنية إلى قضية إدارية
    final domainRow = await db
        .customSelect(
          'SELECT domain_code FROM court_cases WHERE case_id = ?',
          variables: [Variable.withString(civilCaseId)],
        )
        .getSingle();
    expect(domainRow.read<String>('domain_code'), 'civil');
    expect((await adminRepo.listCases()).length, 5);

    await db.close();
  });
}
