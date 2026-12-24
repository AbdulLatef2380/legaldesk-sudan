import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/features/court_cases/detail/data/case_detail_repository.dart';
import 'package:legaldesk/features/court_cases/intake/data/case_intake_repository.dart';
import 'package:legaldesk/features/court_cases/intake/domain/dynamic_case_form_models.dart';

void main() {
  test('تحميل تفاصيل القضية الموحدة عبر التبويبات الستة', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final intake = CaseIntakeRepository(
      db,
      const PermissionGuard(role: AppRole.lawyer),
    );
    final caseId = await intake.createCaseFromDraft(
      const NewCaseIntakeDraft(
        matterType: IntakeMatterType.litigation,
        caseType: IntakeCaseType.civil,
        caseNumber: 'م/2026/101',
        courtName: 'محكمة الخرطوم المدنية',
        filingDate: '2026-12-23',
        claimantOrComplainant: 'أحمد عمر',
        defendantOrAccused: 'شركة النيل',
        subject: 'مطالبة بعقد توريد',
        followUpDate: '2027-01-10',
      ),
    );

    final detailRepo = CaseDetailRepository(db);
    final bundle = await detailRepo.loadCaseDetail(caseId);
    expect(bundle.caseNumber, 'م/2026/101');
    expect(bundle.courtName, 'محكمة الخرطوم المدنية');
    expect(bundle.parties.length, 2);
    expect(bundle.reminders.length, 1);
    expect(bundle.auditLog, isNotEmpty);
  });

  test('يرمي NotFoundError عند طلب قضية غير موجودة', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final detailRepo = CaseDetailRepository(db);
    expect(
      () => detailRepo.loadCaseDetail('missing-id'),
      throwsA(isA<NotFoundError>()),
    );
  });
}
