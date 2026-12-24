import 'dart:io';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_cases/criminal/data/criminal_case_repository.dart';
import 'package:legaldesk/features/court_cases/criminal/domain/criminal_case_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('CriminalCases covers 7 sub-categories, 8 procedural terms, timeline, parties, and RBAC', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('جنائي تجريبي', 'password-criminal'),
      'password-criminal',
    );
    final db = await VaultDb.open(session);

    final viewerRepo =
        CriminalCaseRepository(db, const PermissionGuard(role: AppRole.viewer));
    await expectLater(
      viewerRepo.createCriminalCase(
        subCategory: CriminalSubCategory.assaultThreat,
        subject: 'محاولة غير مصرح بها',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );
    await expectLater(
      viewerRepo.recordProcedureEvent(
        caseId: 'any-id',
        eventType: CriminalProcedureEventType.report,
        description: 'محاولة غير مصرح بها',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );

    final repo =
        CriminalCaseRepository(db, const PermissionGuard(role: AppRole.lawyer));

    expect(CriminalSubCategory.values.length, 7);
    for (final cat in CriminalSubCategory.values) {
      await repo.createCriminalCase(
        subCategory: cat,
        subject: 'ملف تجريبي (fixture-only): ${cat.labelAr}',
        complainantName: 'طرف شاكي تجريبي',
        accusedName: 'طرف متهم تجريبي',
        reportNumber: 'FIX-${cat.code}',
      );
    }

    final all = await repo.listCriminalCases();
    expect(all.length, 7);

    final cyberOnly = await repo.listCriminalCases(
      subCategory: CriminalSubCategory.cyberCrimes,
    );
    expect(cyberOnly.length, 1);
    expect(cyberOnly.single.subCategory, CriminalSubCategory.cyberCrimes);

    final stats = await repo.statsBySubCategory();
    for (final cat in CriminalSubCategory.values) {
      expect(stats[cat.code], 1);
    }

    // التحقق من المصطلحات الإجرائية الثمانية وتعريفاتها
    expect(CriminalProcedureEventType.values.length, 8);
    expect(
      CriminalProcedureEventType.report.definitionAr,
      'إخطار الجهات المختصة بواقعة يُشتبه بأنها جريمة',
    );
    expect(
      CriminalProcedureEventType.complaint.definitionAr,
      'طلب من المتضرر أو من يمثله وفق الأحوال القانونية',
    );
    expect(
      CriminalProcedureEventType.investigation.definitionAr,
      'إجراءات جمع المعلومات والبينات الأولية',
    );
    expect(
      CriminalProcedureEventType.charge.definitionAr,
      'توجيه اتهام وفق الإجراءات القانونية',
    );
    expect(
      CriminalProcedureEventType.trial.definitionAr,
      'نظر الدعوى أمام المحكمة',
    );
    expect(
      CriminalProcedureEventType.judgment.definitionAr,
      'القرار القضائي في الدعوى',
    );
    expect(
      CriminalProcedureEventType.appeal.definitionAr,
      'الطعن أمام جهة قضائية أعلى وفق شروطه',
    );
    expect(
      CriminalProcedureEventType.execution.definitionAr,
      'تنفيذ الحكم أو القرار بحسب طبيعته',
    );

    // إدخال أحداث بغير الترتيب الشكلي للتأكد من عدم فرض آلة حالة جامدة
    final caseId = await repo.createCriminalCase(
      subCategory: CriminalSubCategory.theftFraud,
      subject: 'بلاغ تجريبي غير متسلسل (fixture-only)',
      complainantName: 'الشاكي أ',
      accusedName: 'المتهم ب',
    );
    await repo.recordProcedureEvent(
      caseId: caseId,
      eventType: CriminalProcedureEventType.trial,
      description: 'جلسة محاكمة أولى (تجريبي)',
      eventDateIso: '2026-03-10T09:00:00Z',
    );
    await repo.recordProcedureEvent(
      caseId: caseId,
      eventType: CriminalProcedureEventType.report,
      description: 'قيد البلاغ الأولي (تجريبي)',
      eventDateIso: '2026-01-05T08:00:00Z',
    );
    await repo.recordProcedureEvent(
      caseId: caseId,
      eventType: CriminalProcedureEventType.investigation,
      description: 'جمع البينات الأولية (تجريبي)',
      eventDateIso: '2026-01-20T10:30:00Z',
    );

    final timeline = await repo.listProcedureTimeline(caseId);
    final recordedTerms = timeline
        .where((e) => e.procedureTerm != null)
        .map((e) => e.procedureTerm!)
        .toList();
    expect(recordedTerms, [
      CriminalProcedureEventType.report,
      CriminalProcedureEventType.investigation,
      CriminalProcedureEventType.trial,
    ]);

    // التحقق من أدوار الأطراف في case_parties
    final roles = await db
        .customSelect(
          'SELECT party_role FROM case_parties WHERE case_id = ? ORDER BY party_role',
          variables: [Variable.withString(caseId)],
        )
        .get();
    expect(
      roles.map((r) => r.read<String>('party_role')).toList(),
      ['accused', 'complainant'],
    );

    await db.close();
  });
}
