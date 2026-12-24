import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_cases/civil/data/civil_case_repository.dart';
import 'package:legaldesk/features/court_cases/civil/domain/civil_case_categories.dart';
import 'package:legaldesk/features/court_cases/courts_jurisdiction/data/courts_jurisdiction_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Courts & Jurisdiction manages dynamic courts, taxonomy, and preserves case metadata', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('محاكم تجريبي', 'password-courts'),
      'password-courts',
    );
    final db = await VaultDb.open(session);
    const lawyerGuard = PermissionGuard(role: AppRole.lawyer);
    const viewerGuard = PermissionGuard(role: AppRole.viewer);

    final viewerRepo = CourtsJurisdictionRepository(db, viewerGuard);
    await expectLater(
      viewerRepo.createCourt(
        name: 'محكمة تجريبية (fixture-only)',
        level: 'عامة',
        courtType: 'مدنية',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );

    final repo = CourtsJurisdictionRepository(db, lawyerGuard);

    // تصنيف ديناميكي يديره المستخدم
    await repo.addTaxonomyItem(
      categoryType: 'court_level',
      labelAr: 'درجة تجريبية (fixture-only)',
    );
    final taxonomy = await repo.listTaxonomy('court_level');
    expect(taxonomy.length, 1);

    final courtId = await repo.createCourt(
      name: 'محكمة اختبارية (fixture-only)',
      level: 'عامة',
      courtType: 'مدنية',
      stateName: 'ولاية تجريبية',
      localityName: 'محلية تجريبية',
      sourceNote: 'fixture-only',
    );
    expect((await repo.listCourts()).length, 1);

    // ربط الاختصاص بقضية مدنية مع التحقق من بقاء بيانات القضية الأصلية
    final civilRepo = CivilCaseRepository(db, lawyerGuard);
    final caseId = await civilRepo.createCivilCase(
      subCategory: CivilSubCategory.financialClaims,
      subject: 'مطالبة مالية تجريبية (fixture-only)',
      claimAmount: '750000',
    );

    await repo.assignCaseJurisdiction(
      caseId: caseId,
      courtId: courtId,
      stateName: 'ولاية تجريبية',
      localityName: 'محلية تجريبية',
      courtLevel: 'عامة',
      subjectJurisdiction: 'منازعات مالية ومدنية',
      territorialJurisdiction: 'مقر المدعى عليه (تجريبي)',
      pecuniaryJurisdiction: '750000 SDG',
      judicialCircuit: 'الدائرة المدنية الأولى (تجريبي)',
      assignedJudge: 'قاضٍ تجريبي (fixture-only)',
      externalCaseNumber: 'FIX-2026-001',
      filingDate: '2026-02-01T00:00:00Z',
    );

    final profile = await repo.getCaseJurisdiction(caseId);
    expect(profile, isNotNull);
    expect(profile!.courtId, courtId);
    expect(profile.stateName, 'ولاية تجريبية');
    expect(profile.localityName, 'محلية تجريبية');
    expect(profile.courtLevel, 'عامة');
    expect(profile.subjectJurisdiction, 'منازعات مالية ومدنية');
    expect(profile.territorialJurisdiction, 'مقر المدعى عليه (تجريبي)');
    expect(profile.pecuniaryJurisdiction, '750000 SDG');
    expect(profile.judicialCircuit, 'الدائرة المدنية الأولى (تجريبي)');
    expect(profile.assignedJudge, 'قاضٍ تجريبي (fixture-only)');
    expect(profile.externalCaseNumber, 'FIX-2026-001');
    expect(profile.filingDate, '2026-02-01T00:00:00Z');

    // التأكد من بقاء metadata القضية المدنية كما هي
    final civilList = await civilRepo.listCivilCases();
    expect(civilList.single.claimAmount, '750000');

    await db.close();
  });
}
