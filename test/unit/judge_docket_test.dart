import 'dart:io';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_registry/data/court_case_filing_repository.dart';
import 'package:legaldesk/features/judges/data/judge_docket_repository.dart';
import 'package:legaldesk/features/court_registry/domain/case_filing_models.dart';
import 'package:legaldesk/features/judges/domain/judge_docket_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('JudgeDocketRepository supports all 8 filters and enforces judge assignment scoping', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final vaultId = await service.create(
      'محكمة جدول القاضي',
      'docket-pass-1',
      type: VaultType.courtRegistry,
    );
    final session = await service.unlock(vaultId, 'docket-pass-1');
    final db = await VaultDb.open(session);
    const clerk = PermissionGuard(role: AppRole.clerk);
    final filing = CourtCaseFilingRepository(db, session, clerk);
    final docket = JudgeDocketRepository(db, session);

    await db.customInsert(
      "INSERT INTO courts(court_id, name, level, court_type, active, created_at) "
      "VALUES ('crt_a', 'محكمة أ', 'primary', 'civil', 1, '2026-12-01T00:00:00Z')",
    );
    await db.customInsert(
      "INSERT INTO courts(court_id, name, level, court_type, active, created_at) "
      "VALUES ('crt_b', 'محكمة ب', 'primary', 'criminal', 1, '2026-12-01T00:00:00Z')",
    );

    // 1) قضية اليوم — منظورة (مدنية)
    final c1 = await filing.registerCase(
      domainCode: 'civil',
      customRegistryNo: 'EX-101/2026',
      courtId: 'crt_a',
      circuitName: 'الدائرة المدنية',
      assignedJudgeRef: 'judge_1',
      initialStatus: CourtFileStatus.inHearing,
    );
    await db.customInsert(
      "INSERT INTO hearings(hearing_id, case_id, scheduled_at, court_id, hearing_type, status, created_at, updated_at) "
      "VALUES ('h1', ?, '2026-12-22T09:00:00Z', 'crt_a', 'جلسة سماع', 'scheduled', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z')",
      variables: [Variable.withString(c1.caseId)],
    );

    // 2) قضية هذا الأسبوع — مؤجلة (جنائية)
    final c2 = await filing.registerCase(
      domainCode: 'criminal',
      customRegistryNo: 'EX-102/2026',
      courtId: 'crt_b',
      circuitName: 'الدائرة الجنائية',
      assignedJudgeRef: 'judge_1',
      initialStatus: CourtFileStatus.inHearing,
    );
    await db.customInsert(
      "INSERT INTO hearings(hearing_id, case_id, scheduled_at, court_id, hearing_type, status, created_at, updated_at) "
      "VALUES ('h2', ?, '2026-12-25T10:00:00Z', 'crt_b', 'جلسة مرافعة', 'rescheduled', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z')",
      variables: [Variable.withString(c2.caseId)],
    );

    // 3) قضية هذا الشهر — للمداولة (أحوال شخصية)
    final c3 = await filing.registerCase(
      domainCode: 'personal_status',
      customRegistryNo: 'EX-103/2026',
      courtId: 'crt_a',
      circuitName: 'دائرة الأحوال الشخصية',
      assignedJudgeRef: 'judge_1',
      initialStatus: CourtFileStatus.reservedForDecision,
    );
    await db.customInsert(
      "INSERT INTO hearings(hearing_id, case_id, scheduled_at, court_id, hearing_type, status, created_at, updated_at) "
      "VALUES ('h3', ?, '2026-12-30T11:00:00Z', 'crt_a', 'جلسة حكم', 'scheduled', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z')",
      variables: [Variable.withString(c3.caseId)],
    );

    // 4) قضية تنتظر إجراءً (مهمة معلقة)
    final c4 = await filing.registerCase(
      domainCode: 'civil',
      customRegistryNo: 'EX-104/2026',
      courtId: 'crt_a',
      circuitName: 'الدائرة المدنية',
      assignedJudgeRef: 'judge_1',
      initialStatus: CourtFileStatus.assignedToCircuit,
    );
    await db.customInsert(
      "INSERT INTO tasks(task_id, title, status, linked_entity_type, linked_entity_id, created_at, updated_at) "
      "VALUES ('t1', 'مراجعة عريضة', 'pending', 'court_case', ?, '2026-12-20T00:00:00Z', '2026-12-20T00:00:00Z')",
      variables: [Variable.withString(c4.caseId)],
    );

    // 5) قضية مكتملة
    await filing.registerCase(
      domainCode: 'commercial',
      customRegistryNo: 'EX-105/2026',
      courtId: 'crt_a',
      circuitName: 'الدائرة المدنية',
      assignedJudgeRef: 'judge_1',
      initialStatus: CourtFileStatus.closed,
    );

    // 6) قضية مسندة لقاضٍ آخر (لا يجب أن تظهر للقاضي judge_1)
    await filing.registerCase(
      domainCode: 'civil',
      customRegistryNo: 'EX-999/2026',
      courtId: 'crt_a',
      circuitName: 'الدائرة المدنية',
      assignedJudgeRef: 'judge_2',
      initialStatus: CourtFileStatus.inHearing,
    );

    const ref = '2026-12-22T06:00:00Z';

    final all = await docket.listDocket(
      const JudgeDocketFilter(assignedJudgeRef: 'judge_1', referenceDateUtc: ref),
    );
    expect(all.length, 5);
    expect(all.any((r) => r.registryNo == 'EX-999/2026'), isFalse);

    final today = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        timeScope: JudgeDocketTimeScope.today,
        referenceDateUtc: ref,
      ),
    );
    expect(today.map((r) => r.registryNo), ['EX-101/2026']);
    expect(today.first.displayStatusAr, 'منظورة');

    final week = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        timeScope: JudgeDocketTimeScope.thisWeek,
        referenceDateUtc: ref,
      ),
    );
    expect(week.map((r) => r.registryNo).toSet(), {'EX-101/2026', 'EX-102/2026'});

    final month = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        timeScope: JudgeDocketTimeScope.thisMonth,
        referenceDateUtc: ref,
      ),
    );
    expect(
      month.map((r) => r.registryNo).toSet(),
      {'EX-101/2026', 'EX-102/2026', 'EX-103/2026'},
    );

    final byCourt = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        courtId: 'crt_b',
        referenceDateUtc: ref,
      ),
    );
    expect(byCourt.map((r) => r.registryNo), ['EX-102/2026']);

    final byCircuit = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        circuitName: 'دائرة الأحوال الشخصية',
        referenceDateUtc: ref,
      ),
    );
    expect(byCircuit.map((r) => r.registryNo), ['EX-103/2026']);
    expect(byCircuit.first.displayStatusAr, 'للمداولة');

    final postponed = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        statusFilter: JudgeDocketStatusFilter.postponed,
        referenceDateUtc: ref,
      ),
    );
    expect(postponed.map((r) => r.registryNo), ['EX-102/2026']);
    expect(postponed.first.displayStatusAr, 'مؤجلة');

    final awaiting = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        statusFilter: JudgeDocketStatusFilter.awaitingAction,
        referenceDateUtc: ref,
      ),
    );
    expect(awaiting.map((r) => r.registryNo), ['EX-104/2026']);
    expect(awaiting.first.displayStatusAr, 'تنتظر إجراءً');

    final completed = await docket.listDocket(
      const JudgeDocketFilter(
        assignedJudgeRef: 'judge_1',
        statusFilter: JudgeDocketStatusFilter.completed,
        referenceDateUtc: ref,
      ),
    );
    expect(completed.map((r) => r.registryNo), ['EX-105/2026']);

    final counts = await docket.docketCounts(
      assignedJudgeRef: 'judge_1',
      referenceDateUtc: ref,
    );
    expect(counts.total, 5);
    expect(counts.today, 1);
    expect(counts.thisWeek, 2);
    expect(counts.thisMonth, 3);
    expect(counts.postponed, 1);
    expect(counts.awaitingAction, 1);
    expect(counts.completed, 1);

    final csv = await docket.exportDocketCsv(
      const JudgeDocketFilter(assignedJudgeRef: 'judge_1', referenceDateUtc: ref),
    );
    expect(csv, contains('registry_no,type,next_hearing_utc,status,court,circuit'));
    expect(csv, contains('EX-101/2026'));

    await db.close();
    session.lock();
  });

  test('JudgeDocketRepository rejects lawOffice vault', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final lawyerVault = await service.create('خزينة محامٍ', 'law-pass-9');
    final session = await service.unlock(lawyerVault, 'law-pass-9');
    final db = await VaultDb.open(session);
    final docket = JudgeDocketRepository(db, session);

    await expectLater(
      docket.listDocket(const JudgeDocketFilter()),
      throwsA(isA<PermissionDeniedError>()),
    );
    await db.close();
    session.lock();
  });
}
