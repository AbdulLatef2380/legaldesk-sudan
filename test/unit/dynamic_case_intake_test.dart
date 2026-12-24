import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/features/court_cases/intake/data/case_intake_repository.dart';
import 'package:legaldesk/features/court_cases/intake/domain/dynamic_case_form_models.dart';

void main() {
  test('الحقول الديناميكية تتغير حسب نوع القضية والمرحلة', () {
    final civilFirst = DynamicCaseFormSchemaResolver.conditionalFieldsFor(
      caseType: IntakeCaseType.civil,
      stage: IntakeStage.firstInstance,
    ).map((e) => e.key).toSet();
    expect(civilFirst.contains('claim_amount'), isTrue);
    expect(civilFirst.contains('police_report_no'), isFalse);
    expect(civilFirst.contains('appealed_judgment_no'), isFalse);

    final criminalAppeal = DynamicCaseFormSchemaResolver.conditionalFieldsFor(
      caseType: IntakeCaseType.criminal,
      stage: IntakeStage.appeal,
    ).map((e) => e.key).toSet();
    expect(criminalAppeal.contains('police_report_no'), isTrue);
    expect(criminalAppeal.contains('appealed_judgment_no'), isTrue);
    expect(criminalAppeal.contains('plot_number'), isFalse);
  });

  test('التحقق من الحقول الشرطية الإلزامية في الدعوى الجنائية', () {
    const draft = NewCaseIntakeDraft(
      matterType: IntakeMatterType.litigation,
      caseType: IntakeCaseType.criminal,
      courtName: 'محكمة الجنايات',
      filingDate: '2026-12-23',
      claimantOrComplainant: 'أحمد علي',
      defendantOrAccused: 'متهم س',
      subject: 'بلاغ احتيال',
    );
    expect(() => draft.validate(), throwsA(isA<ValidationError>()));
  });

  test('إنشاء قضية متكاملة مع الأطراف والمحكمة وموعد المتابعة وسجل التدقيق', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final repo = CaseIntakeRepository(
      db,
      const PermissionGuard(role: AppRole.lawyer),
    );

    final caseId = await repo.createCaseFromDraft(
      const NewCaseIntakeDraft(
        matterType: IntakeMatterType.litigation,
        caseType: IntakeCaseType.realEstate,
        stage: IntakeStage.firstInstance,
        caseNumber: 'ع/2026/14',
        courtName: 'محكمة بورتسودان المدنية',
        stateName: 'البحر الأحمر',
        localityName: 'بورتسودان',
        filingDate: '2026-12-23',
        claimantOrComplainant: 'سارة محمد',
        defendantOrAccused: 'خالد حسن',
        lawyerOrAgent: 'الأستاذ عمر',
        judgeOrCircuit: 'الدائرة العقارية الأولى',
        subject: 'نزاع ملكية قطعة سكنية',
        reliefSought: 'إثبات ملكية وإخلاء',
        notes: 'توجد شهادة بحث أصلية',
        followUpDate: '2027-01-05',
        dynamicFields: {'plot_number': 'مربع 12 / قطعة 88'},
      ),
    );

    expect(caseId, isNotEmpty);
    expect(await db.count('court_cases'), 1);
    expect(await db.count('parties'), 2);
    expect(await db.count('case_parties'), 2);
    expect(await db.count('tasks'), 1);
    expect(await db.count('reminders'), 1);
    expect(await db.count('audit_events'), greaterThanOrEqualTo(1));
  });

  test('منع المراجع (viewer) من إنشاء قضية جديدة', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final repo = CaseIntakeRepository(
      db,
      const PermissionGuard(role: AppRole.viewer),
    );
    expect(
      () => repo.createCaseFromDraft(
        const NewCaseIntakeDraft(
          matterType: IntakeMatterType.litigation,
          caseType: IntakeCaseType.civil,
          courtName: 'محكمة مدنية',
          filingDate: '2026-12-23',
          claimantOrComplainant: 'أ',
          defendantOrAccused: 'ب',
          subject: 'مطالبة',
        ),
      ),
      throwsA(isA<PermissionDeniedError>()),
    );
  });
}
