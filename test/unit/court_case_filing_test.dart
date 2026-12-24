import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_registry/data/court_case_filing_repository.dart';
import 'package:legaldesk/features/court_registry/domain/case_filing_models.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Court Case Filing full workflow inside isolated courtRegistry vault', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final vaultId = await service.create(
      'قلم محكمة تجريبية',
      'court-pass-1',
      type: VaultType.courtRegistry,
    );
    final session = await service.unlock(vaultId, 'court-pass-1');
    final db = await VaultDb.open(session);
    const clerk = PermissionGuard(role: AppRole.clerk);
    const judge = PermissionGuard(role: AppRole.judge);

    final filing = CourtCaseFilingRepository(db, session, clerk, actorId: 'clerk_1');
    final docs = DocumentRepository(db, session, clerk);

    // 1. استلام المستندات
    final intake = await filing.receiveDocuments(
      submittedBy: 'مكتب وكيل المدعي',
      summary: 'عريضة دعوى + صورة توكيل + 3 مرفقات',
      documentCount: 5,
      channel: IntakeSubmissionChannel.authorizedAgent,
      receivedAtUtc: '2026-12-20T08:00:00Z',
    );
    expect(intake.intakeNo, 'INT-2026-0001');
    expect(intake.status, 'received');

    // 2. تسجيل محكمة في الدليل
    await db.customInsert(
      "INSERT INTO courts(court_id, name, level, court_type, active, created_at) "
      "VALUES ('crt_1', 'محكمة بورتسودان الجزئية (تجريبية)', 'primary', 'civil', 1, '2026-12-01T00:00:00Z')",
    );

    // 3. تسجيل الدعوى وإعطاء رقم القيد وتحديد المحكمة والدائرة وتاريخ التسجيل
    final entry = await filing.registerCase(
      domainCode: 'civil',
      caseTypeLabel: 'مطالبة مالية',
      subject: 'مطالبة بقيمة عقد توريد',
      intakeId: intake.intakeId,
      courtId: 'crt_1',
      circuitName: 'الدائرة المدنية الأولى',
      assignedJudgeRef: 'judge_01',
      filingDateUtc: '2026-12-20T08:00:00Z',
      registeredAtUtc: '2026-12-20T09:30:00Z',
    );
    expect(entry.registryNo, 'REG-2026-0001');
    expect(entry.isOfficialExternal, isFalse);
    expect(entry.fileStatus, CourtFileStatus.registeredLocal);

    // رفض رقم قيد مكرر
    await expectLater(
      filing.registerCase(
        domainCode: 'civil',
        customRegistryNo: 'REG-2026-0001',
      ),
      throwsA(isA<ValidationError>()),
    );

    // 4. تسجيل أطراف الدعوى
    final plaintiffId = await filing.registerParty(
      caseId: entry.caseId,
      displayName: 'مؤسسة الشرق التجارية',
      partyRoleCode: CourtPartyRole.claimant.code,
      personOrOrg: 'org',
    );
    await filing.registerParty(
      caseId: entry.caseId,
      displayName: 'شركة البحر للتوريدات',
      partyRoleCode: CourtPartyRole.defendant.code,
      personOrOrg: 'org',
    );

    // 5. تسجيل المحامين والوكلاء
    final rep = await filing.registerRepresentative(
      caseId: entry.caseId,
      partyId: plaintiffId,
      displayName: 'الأستاذ أحمد علي',
      role: RepresentativeRole.lawyer,
      licenseOrBarRef: 'BAR-1234',
      poaRef: 'POA-2026-55',
    );
    expect(rep.repRole, RepresentativeRole.lawyer);

    // 6. حفظ وربط المستندات المقدمة
    final doc = await docs.importOriginal(
      originalName: 'عريضة_دعوى.txt',
      bytes: 'SYNTHETIC-FILING-BODY'.codeUnits,
      mimeType: 'text/plain',
    );
    await filing.linkSubmittedDocument(
      caseId: entry.caseId,
      documentId: doc.documentId,
    );

    // 7. إحالة للدائرة وتحديث حالة الملف
    await filing.assignCourtAndCircuit(
      caseId: entry.caseId,
      circuitName: 'الدائرة المدنية الثانية',
      assignedJudgeRef: 'judge_02',
      reason: 'توزيع العمل الشهري',
    );
    await filing.updateFileStatus(
      caseId: entry.caseId,
      newStatus: CourtFileStatus.inHearing,
      reason: 'تحديد أول جلسة لنظر الدعوى',
    );

    // 8. التحقق من قراءة القاضي للملخص الكامل (مع منع القاضي من القيد نيابة عن قلم المحكمة)
    final judgeRepo = CourtCaseFilingRepository(db, session, judge, actorId: 'judge_02');
    final summary = await judgeRepo.getCaseFilingSummary(entry.caseId);
    expect(summary.entry.registryNo, 'REG-2026-0001');
    expect(summary.entry.circuitName, 'الدائرة المدنية الثانية');
    expect(summary.entry.fileStatus, CourtFileStatus.inHearing);
    expect(summary.courtName, 'محكمة بورتسودان الجزئية (تجريبية)');
    expect(summary.intake?.intakeNo, 'INT-2026-0001');
    expect(summary.intake?.status, 'linked');
    expect(summary.parties.length, 2);
    expect(summary.representatives.length, 1);
    expect(summary.submittedDocumentIds, contains(doc.documentId));

    await expectLater(
      judgeRepo.registerCase(domainCode: 'civil'),
      throwsA(isA<PermissionDeniedError>()),
    );

    await db.close();
    session.lock();
  });

  test('Judicial separation: CourtCaseFilingRepository refuses lawOffice vault', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final lawyerVault = await service.create('مكتب محاماة', 'lawyer-pass-1');
    final session = await service.unlock(lawyerVault, 'lawyer-pass-1');
    final db = await VaultDb.open(session);
    const clerk = PermissionGuard(role: AppRole.clerk);
    final filing = CourtCaseFilingRepository(db, session, clerk);

    await expectLater(
      filing.receiveDocuments(
        submittedBy: 'مقدم',
        summary: 'محاولة خرق العزل',
        documentCount: 1,
      ),
      throwsA(isA<PermissionDeniedError>()),
    );
    await expectLater(
      filing.listRegistryEntries(),
      throwsA(isA<PermissionDeniedError>()),
    );

    await db.close();
    session.lock();
  });

  test('Migration v7 -> v8 creates court filing tables without data loss', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create(
        'ترحيل محكمة',
        'mig8-pass',
        type: VaultType.courtRegistry,
      ),
      'mig8-pass',
    );

    var db = await VaultDb.open(session, version: 7);
    await db.close();

    db = await VaultDb.open(session, version: 8);
    expect(await db.count('court_intake_receipts'), 0);
    expect(await db.count('court_registry_entries'), 0);
    expect(await db.count('case_representatives'), 0);
    await db.close();
    session.lock();
  });
}
