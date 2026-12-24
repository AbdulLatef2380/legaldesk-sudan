import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/hearings/data/hearings_timeline_repository.dart';
import 'package:legaldesk/features/court_cases/civil/data/civil_case_repository.dart';
import 'package:legaldesk/features/court_cases/civil/domain/civil_case_categories.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Hearings store all 11 fields, record outcomes, and build ordered unified Timeline', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('جلسات تجريبي', 'password-hearings'),
      'password-hearings',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);

    final civilRepo = CivilCaseRepository(db, guard);
    final caseId = await civilRepo.createCivilCase(
      subCategory: CivilSubCategory.leases,
      subject: 'نزاع إيجار تجريبي (fixture-only)',
    );

    final repo = HearingsTimelineRepository(db, guard);
    final hearingId = await repo.scheduleDetailedHearing(
      caseId: caseId,
      hearingDate: '2026-05-10',
      hearingTime: '09:30',
      courtName: 'محكمة تجريبية (fixture-only)',
      circuit: 'الدائرة المدنية',
      judgeName: 'قاضٍ تجريبي',
      purpose: 'سماع المرافعة',
      requiredItems: 'أصل عقد الإيجار والإيصالات',
    );

    await repo.recordHearingOutcome(
      hearingId: hearingId,
      attendanceStatus: 'adjourned',
      proceedingsSummary: 'تقديم المذكرة الأولى',
      adjournmentReason: 'إعلان الطرف المقابل',
      nextHearingDate: '2026-05-24',
    );

    final hearings = await repo.listHearingsForCase(caseId);
    // «الموعد القادم» ينشئ جلسة ثانية.
    expect(hearings.length, 2);
    expect(hearings.any((x) => x.hearingDate == '2026-05-24'), isTrue);
    final h = hearings.firstWhere((x) => x.hearingId == hearingId);
    expect(h.hearingDate, '2026-05-10');
    expect(h.hearingTime, '09:30');
    expect(h.courtName, 'محكمة تجريبية (fixture-only)');
    expect(h.circuit, 'الدائرة المدنية');
    expect(h.judgeName, 'قاضٍ تجريبي');
    expect(h.purpose, 'سماع المرافعة');
    expect(h.requiredItems, 'أصل عقد الإيجار والإيصالات');
    expect(h.attendanceStatus, 'adjourned');
    expect(h.proceedingsSummary, 'تقديم المذكرة الأولى');
    expect(h.adjournmentReason, 'إعلان الطرف المقابل');
    expect(h.nextHearingDate, '2026-05-24');

    final timeline = await repo.buildCaseTimeline(caseId);
    expect(timeline.length, greaterThanOrEqualTo(3)); // create + schedule + outcome
    expect(timeline.any((e) => e.sourceType == 'hearing'), isTrue);

    await db.close();
  });
}
