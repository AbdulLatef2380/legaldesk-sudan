import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_registry/data/court_case_filing_repository.dart';
import 'package:legaldesk/features/court_registry/data/court_operations_repository.dart';
import 'package:legaldesk/features/court_registry/domain/case_filing_models.dart';
import 'package:legaldesk/features/court_registry/domain/court_operations_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('CourtOperationsRepository covers notices, closure/archiving, reopening, and judicial stats', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final vaultId = await service.create(
      'محكمة عمليات كاملة',
      'ops-pass-1',
      type: VaultType.courtRegistry,
    );
    final session = await service.unlock(vaultId, 'ops-pass-1');
    final db = await VaultDb.open(session);
    const clerk = PermissionGuard(role: AppRole.clerk);

    final filing = CourtCaseFilingRepository(db, session, clerk);
    final e1 = await filing.registerCase(
      domainCode: 'civil',
      customRegistryNo: 'EX-601/2026',
      assignedJudgeRef: 'judge_1',
      initialStatus: CourtFileStatus.inHearing,
    );
    final e2 = await filing.registerCase(
      domainCode: 'criminal',
      customRegistryNo: 'EX-602/2026',
      assignedJudgeRef: 'judge_1',
      initialStatus: CourtFileStatus.decided,
    );

    final ops = CourtOperationsRepository(db, session, const PermissionGuard(role: AppRole.vaultOwner, delegatedPermissions: {AppPermission.courtRegistryCreate, AppPermission.judgmentIssue, AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove}), actorId: 'clerk_ops');

    // 1. الإشعارات والتبليغات
    final n1 = await ops.issueNotice(
      caseId: e1.caseId,
      recipientName: 'المدعى عليه',
      recipientRole: 'defendant',
      noticeType: CourtNoticeType.summons,
      deliveryMethod: NoticeDeliveryMethod.bailiff,
      scheduledDateUtc: '2026-12-30T09:00:00Z',
    );
    expect(n1.noticeNo, startsWith('NTC-'));
    expect(n1.status, CourtNoticeStatus.issued);

    final n2 = await ops.issueNotice(
      caseId: e1.caseId,
      recipientName: 'الشاهد الأول',
      recipientRole: 'witness',
      noticeType: CourtNoticeType.hearingNotice,
      deliveryMethod: NoticeDeliveryMethod.inPerson,
    );

    await ops.markNoticeServed(
      noticeId: n1.noticeId,
      proofRef: 'SRV-9901',
    );
    await ops.markNoticeFailed(
      noticeId: n2.noticeId,
      failureReason: 'العنوان غير مكتمل',
    );
    expect(await ops.listPendingNotices(), isEmpty);

    // 2. الإغلاق والأرشفة القضائية مع بصمة SHA-256
    final archive = await ops.closeAndArchiveCase(
      caseId: e2.caseId,
      closureReason: CaseClosureReason.finalJudgmentExecuted,
      storageLocation: 'أرشيف المحكمة - صندوق 12',
      retentionNote: 'تُحدَّد مدة الحفظ وفق لائحة المحكمة',
    );
    expect(archive.archiveNo, startsWith('ARC-'));
    expect(archive.snapshotSha256.length, 64);
    expect(archive.status, 'archived');

    // 3. الإحصاءات القضائية + CSV
    final stats = await ops.judicialStatsSummary(assignedJudgeRef: 'judge_1');
    expect(stats.totalRegisteredCases, 2);
    expect(stats.inHearingCases, 1);
    expect(stats.archivedCases, 1);
    expect(stats.activeCases, 1);
    expect(stats.servedNoticesCount, 1);
    expect(stats.failedNoticesCount, 1);
    expect(stats.casesByDomain['civil'], 1);
    expect(stats.casesByDomain['criminal'], 1);

    final csv = await ops.exportJudicialStatsCsv(assignedJudgeRef: 'judge_1');
    expect(csv, contains('summary,total_registered_cases,2'));
    expect(csv, contains('notices,served,1'));
    expect(csv, contains('notices,failed,1'));

    // 4. إعادة فتح الملف المؤرشف بسبب موثق
    await ops.reopenArchivedCase(
      caseId: e2.caseId,
      reason: 'صدور أمر من محكمة الطعن بإعادة السير',
    );
    final reopened = await ops.listArchivedCases(status: 'reopened');
    expect(reopened.length, 1);

    await db.close();
    session.lock();
  });

  test('CourtOperationsRepository rejects lawOffice vault and supports v11 -> v12 migration', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());

    final lawSession = await service.unlock(
      await service.create('مكتب محامٍ', 'law-ops-pass'),
      'law-ops-pass',
    );
    final lawDb = await VaultDb.open(lawSession);
    final lawOps = CourtOperationsRepository(lawDb, lawSession, const PermissionGuard(role: AppRole.vaultOwner, delegatedPermissions: {AppPermission.courtRegistryCreate, AppPermission.judgmentIssue, AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove}));
    await expectLater(
      lawOps.listPendingNotices(),
      throwsA(isA<PermissionDeniedError>()),
    );
    await lawDb.close();
    lawSession.lock();

    final courtSession = await service.unlock(
      await service.create(
        'ترحيل v12',
        'mig12-pass',
        type: VaultType.courtRegistry,
      ),
      'mig12-pass',
    );
    var db = await VaultDb.open(courtSession, version: 11);
    await db.close();
    db = await VaultDb.open(courtSession, version: 12);
    expect(await db.count('court_notices'), 0);
    expect(await db.count('court_archive_records'), 0);
    await db.close();
    courtSession.lock();
  });
}
