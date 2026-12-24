import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/hearings/data/case_repository.dart';
import 'package:legaldesk/features/court_registry/data/court_registry_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Phase 3 court registry enforces vault isolation, minute workflow, and evidence custody', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());

    // 1) التأكد من منع استخدام مستودع المحكمة داخل خزينة محام.
    final lawId = await service.create('مكتب محاماة', 'password-law',
        type: VaultType.lawOffice);
    final lawSession = await service.unlock(lawId, 'password-law');
    final lawDb = await VaultDb.open(lawSession);
    final blockedRepo = CourtRegistryRepository(
      lawDb,
      lawSession,
      const PermissionGuard(role: AppRole.judge),
    );
    await expectLater(
      blockedRepo.registerLocalCase(
        localRegistryRef: 'TRIAL-001',
        domainCode: 'civil',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );
    await lawDb.close();
    lawSession.lock();

    // 2) خزينة محكمة تجريبية مستقلة بالكامل.
    final courtId = await service.create('سجل محكمة تجريبي', 'password-court',
        type: VaultType.courtRegistry);
    final courtSession = await service.unlock(courtId, 'password-court');
    final db = await VaultDb.open(courtSession);

    const clerkGuard = PermissionGuard(role: AppRole.clerk);
    const judgeGuard = PermissionGuard(role: AppRole.judge);

    final clerkRepo = CourtRegistryRepository(
      db,
      courtSession,
      clerkGuard,
      actorId: 'clerk_1',
    );
    final judgeRepo = CourtRegistryRepository(
      db,
      courtSession,
      judgeGuard,
      actorId: 'judge_1',
    );
    final caseRepo = CaseRepository(db, const PermissionGuard(role: AppRole.lawyer));

    // قيد محلي تجريبي عبر موظف القيد.
    final caseId = await clerkRepo.registerLocalCase(
      localRegistryRef: 'LOCAL-TRIAL-101',
      domainCode: 'civil',
      subject: 'قضية تجريبية',
    );
    final hearingId = await caseRepo.scheduleHearing(
      caseId: caseId,
      scheduledAtUtc: '2027-01-10T09:00:00Z',
      hearingType: 'جلسة سماع',
    );

    // موظف القيد يعد مسودة ولا يستطيع اعتمادها.
    final draft = await clerkRepo.draftMinute(
      hearingId: hearingId,
      body: 'مسودة محضر الجلسة الأولى (بيانات وهمية).',
    );
    expect(draft.status, 'draft');
    expect(draft.versionNo, 1);

    await expectLater(
      clerkRepo.approveMinute(draft.minuteId),
      throwsA(isA<PermissionDeniedError>()),
    );

    // القاضي يعتمد المسودة ثم يصححها بإنشاء نسخة جديدة مرتبطة بـ supersedes_id.
    await judgeRepo.approveMinute(draft.minuteId);
    final corrected = await judgeRepo.correctApprovedMinute(
      approvedMinuteId: draft.minuteId,
      correctedBody: 'نسخة مصححة من محضر الجلسة الأولى.',
      correctionReason: 'تصحيح خطأ إملائي في السجل التجريبي',
    );
    expect(corrected.versionNo, 2);
    expect(corrected.status, 'approved');
    expect(corrected.supersedesId, draft.minuteId);

    final versions = await judgeRepo.listMinutes(hearingId);
    expect(versions.length, 2);
    expect(versions.first.status, 'superseded');
    expect(versions.last.status, 'approved');

    // منع حذف المحاضر على مستوى قاعدة البيانات.
    await expectLater(
      db.customStatement('DELETE FROM hearing_minutes'),
      throwsA(anything),
    );

    // سجل بينة وانتقال حيازة وصفي.
    final evidence = await clerkRepo.registerEvidence(
      caseId: caseId,
      description: 'صورة مستند تجريبي (وهمي)',
      evidenceType: 'document_copy',
      receivedFrom: 'طرف تجريبي',
      sha256: 'abc123synthetic',
    );
    await judgeRepo.transferEvidenceCustody(
      evidenceId: evidence.evidenceId,
      fromHolder: 'clerk_1',
      toHolder: 'archive_room',
      purpose: 'حفظ في أرشيف المحكمة التجريبي',
    );
    final custody = await judgeRepo.listCustodyEvents(evidence.evidenceId);
    expect(custody.length, 2);

    // التأكد من شمول جداول المرحلة 3 في النسخة الاحتياطية v4.
    final backup = await createBackup(courtSession, db, 'backup-pass-v4');
    expect(backup.manifest.schemaVersion, VaultDb.currentSchemaVersion);
    expect(backup.manifest.recordCounts['hearing_minutes'], 2);
    expect(backup.manifest.recordCounts['evidence_items'], 1);
    expect(backup.manifest.recordCounts['evidence_custody_events'], 2);

    await db.close();
    courtSession.lock();
  });
}
