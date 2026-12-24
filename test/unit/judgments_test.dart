import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_registry/data/court_case_filing_repository.dart';
import 'package:legaldesk/features/court_registry/data/judgments_repository.dart';
import 'package:legaldesk/features/court_registry/domain/judgment_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('JudgmentsRepository enforces draft/approved separation, judge-only issuance, immutability, appeals & execution', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final vaultId = await service.create(
      'محكمة الأحكام والقرارات',
      'jdg-pass-1',
      type: VaultType.courtRegistry,
    );
    final session = await service.unlock(vaultId, 'jdg-pass-1');
    final db = await VaultDb.open(session);

    const clerk = PermissionGuard(role: AppRole.clerk);
    const judge = PermissionGuard(role: AppRole.judge);
    const owner = PermissionGuard(role: AppRole.vaultOwner);
    const viewer = PermissionGuard(role: AppRole.viewer);

    final filing = CourtCaseFilingRepository(db, session, clerk);
    final entry = await filing.registerCase(
      domainCode: 'civil',
      customRegistryNo: 'EX-500/2026',
    );

    final judgeRepo = JudgmentsRepository(db, session, judge, actorId: 'judge_1');
    final clerkRepo = JudgmentsRepository(db, session, clerk, actorId: 'clerk_1');
    final ownerRepo = JudgmentsRepository(db, session, owner, actorId: 'owner_1');
    final viewerRepo = JudgmentsRepository(db, session, viewer, actorId: 'viewer_1');

    const draftInput = JudgmentDraftInput(
      registryNo: 'EX-500/2026',
      decisionKind: JudicialDecisionKind.judgment,
      title: 'حكم في دعوى مطالبة مالية',
      operativeText: 'إلزام المدعى عليه بسداد المبلغ الثابت.',
      reasoning: 'ثبوت المديونية من البينات المستندية وعدم إنكارها.',
      caseOutcome: CaseOutcomeKind.allowed,
      pronouncedAtUtc: '2026-12-28T10:00:00Z',
    );

    // 1. غير القاضي لا يستطيع إنشاء أو إصدار حكم
    await expectLater(
      clerkRepo.saveDraft(caseId: entry.caseId, input: draftInput),
      throwsA(isA<PermissionDeniedError>()),
    );
    await expectLater(
      ownerRepo.saveDraft(caseId: entry.caseId, input: draftInput),
      throwsA(isA<PermissionDeniedError>()),
    );

    // 2. القاضي يحفظ مسودة الحكم
    final draft = await judgeRepo.saveDraft(
      caseId: entry.caseId,
      input: draftInput,
    );
    expect(draft.isDraft, isTrue);
    expect(draft.versionNo, 1);

    // 3. فصل المسودة عن المعتمد: موظف القيد والقارئ لا يستطيعان قراءة المسودة
    await expectLater(
      clerkRepo.getJudgment(draft.judgmentId),
      throwsA(isA<PermissionDeniedError>()),
    );
    await expectLater(
      clerkRepo.listDrafts(),
      throwsA(isA<PermissionDeniedError>()),
    );
    await expectLater(
      viewerRepo.listApproved(),
      throwsA(isA<PermissionDeniedError>()),
    );
    expect(await clerkRepo.listApproved(), isEmpty);
    expect((await judgeRepo.listDrafts()).length, 1);

    // 4. اعتماد وإصدار الحكم (القاضي فقط)
    final approved = await judgeRepo.approveAndIssue(draft.judgmentId);
    expect(approved.isApproved, isTrue);
    expect(approved.issuedBy, 'judge_1');

    // الآن يرى موظف القيد الحكم المعتمد فقط
    expect((await clerkRepo.listApproved()).length, 1);
    expect((await clerkRepo.getJudgment(approved.judgmentId)).isApproved, isTrue);

    // 5. منع تعديل أو حذف الحكم المعتمد على مستوى SQLite
    await expectLater(
      db.customStatement(
        "UPDATE court_judgments SET operative_text = 'عبث' WHERE judgment_id = '${approved.judgmentId}'",
      ),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM court_judgments'),
      throwsA(anything),
    );

    // 6. تصحيح حكم معتمد عبر نسخة جديدة
    const correctedInput = JudgmentDraftInput(
      registryNo: 'EX-500/2026',
      decisionKind: JudicialDecisionKind.judgment,
      title: 'حكم في دعوى مطالبة مالية (نسخة مصححة)',
      operativeText: 'إلزام المدعى عليه بسداد المبلغ الثابت مع الرسوم.',
      reasoning: 'ثبوت المديونية من البينات المستندية (تدارك خطأ مادي في منطوق الرسوم).',
      caseOutcome: CaseOutcomeKind.allowed,
      pronouncedAtUtc: '2026-12-28T10:00:00Z',
    );
    final v2 = await judgeRepo.issueCorrectionVersion(
      approvedJudgmentId: approved.judgmentId,
      correctedInput: correctedInput,
      correctionReason: 'تدارك خطأ مادي',
    );
    expect(v2.versionNo, 2);
    expect(v2.supersedesId, approved.judgmentId);

    // 7. تسجيل الطعن وحالة التنفيذ
    final appeal = await clerkRepo.recordAppeal(
      judgmentId: v2.judgmentId,
      appealRef: 'APL-2027-01',
      appellateCourt: 'محكمة الاستئناف',
      appellant: 'المدعى عليه',
      groundsSummary: 'الخطأ في تطبيق القانون وتقدير البينات.',
    );
    expect(appeal.status, JudgmentAppealStatus.filed);

    await clerkRepo.updateExecutionStatus(
      judgmentId: v2.judgmentId,
      status: JudgmentExecutionStatus.stayed,
      executionNotes: 'وقف مؤقت لحين الفصل في الاستئناف.',
    );

    final reloaded = await judgeRepo.getJudgment(v2.judgmentId);
    expect(reloaded.appealStatus, JudgmentAppealStatus.filed);
    expect(reloaded.executionStatus, JudgmentExecutionStatus.stayed);

    final printable = await judgeRepo.exportPrintableText(v2.judgmentId);
    expect(printable, contains('EX-500/2026'));
    expect(printable, contains('معتمد'));
    expect(printable, contains('موقوف التنفيذ'));
    expect(printable, contains('البصمة الرقمية (SHA-256):'));

    await db.close();
    session.lock();
  });

  test('JudgmentsRepository rejects lawOffice vault and supports v10 -> v11 migration', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());

    final lawSession = await service.unlock(
      await service.create('مكتب محامٍ', 'law-jdg-pass'),
      'law-jdg-pass',
    );
    final lawDb = await VaultDb.open(lawSession);
    final lawRepo = JudgmentsRepository(
      lawDb,
      lawSession,
      const PermissionGuard(role: AppRole.judge),
    );
    await expectLater(
      lawRepo.listApproved(),
      throwsA(isA<PermissionDeniedError>()),
    );
    await lawDb.close();
    lawSession.lock();

    final courtSession = await service.unlock(
      await service.create(
        'ترحيل v11',
        'mig11-pass',
        type: VaultType.courtRegistry,
      ),
      'mig11-pass',
    );
    var db = await VaultDb.open(courtSession, version: 10);
    await db.close();
    db = await VaultDb.open(courtSession, version: 11);
    expect(await db.count('court_judgments'), 0);
    expect(await db.count('judgment_appeals'), 0);
    await db.close();
    courtSession.lock();
  });
}
