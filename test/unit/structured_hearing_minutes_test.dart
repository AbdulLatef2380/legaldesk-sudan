import 'dart:io';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_registry/data/court_case_filing_repository.dart';
import 'package:legaldesk/features/court_registry/data/structured_hearing_minutes_repository.dart';
import 'package:legaldesk/features/court_registry/domain/structured_minute_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('StructuredHearingMinutes preserves every dated version and blocks overwrite/delete', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final vaultId = await service.create(
      'محكمة محاضر الجلسات',
      'minutes-pass-1',
      type: VaultType.courtRegistry,
    );
    final session = await service.unlock(vaultId, 'minutes-pass-1');
    final db = await VaultDb.open(session);

    const clerk = PermissionGuard(role: AppRole.clerk);
    const judge = PermissionGuard(role: AppRole.judge);

    final filing = CourtCaseFilingRepository(db, session, clerk);
    final entry = await filing.registerCase(
      domainCode: 'civil',
      customRegistryNo: 'EX-200/2026',
    );
    await db.customInsert(
      "INSERT INTO hearings(hearing_id, case_id, scheduled_at, hearing_type, status, created_at, updated_at) "
      "VALUES ('h_200', ?, '2026-12-25T09:00:00Z', 'جلسة مرافعة', 'scheduled', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z')",
      variables: [Variable.withString(entry.caseId)],
    );

    final clerkRepo = StructuredHearingMinutesRepository(
      db,
      session,
      clerk,
      actorId: 'clerk_1',
    );
    final judgeRepo = StructuredHearingMinutesRepository(
      db,
      session,
      judge,
      actorId: 'judge_1',
    );

    const v1Input = StructuredMinuteDraftInput(
      registryNo: 'EX-200/2026',
      hearingDateUtc: '2026-12-25T09:00:00Z',
      judgeName: 'مولانا التجريبي الأول',
      attendees: 'المدعي، المدعى عليه',
      absentees: 'الشاهد الثاني',
      partyRepresentatives: 'الأستاذ س، الأستاذ ص',
      partyRequests: 'طلب أجل لتقديم مستندات إضافية',
      proceedings: 'سُمعت أقوال الطرفين وأُثبت تقديم حافظة أولية.',
      submittedDocuments: 'حافظة مستندات (1) عدد 3 أوراق',
      courtDecision: 'تأجيل الجلسة لإيداع المستندات المطلوبة.',
      postponementReason: 'استكمال إيداع المستندات من وكيل المدعى عليه',
      nextHearingDateUtc: '2027-01-05T09:00:00Z',
    );

    // 1. موظف القيد يحفظ المسودة الأولى (نسخة 1)
    final v1 = await clerkRepo.saveDraftVersion(
      hearingId: 'h_200',
      caseId: entry.caseId,
      input: v1Input,
    );
    expect(v1.versionNo, 1);
    expect(v1.status, 'draft');
    expect(v1.contentSha256.length, 64);

    // موظف القيد لا يستطيع اعتماد المحضر
    await expectLater(
      clerkRepo.approveVersion(v1.minuteId),
      throwsA(isA<PermissionDeniedError>()),
    );

    // 2. القاضي يعتمد النسخة 1
    final approvedV1 = await judgeRepo.approveVersion(v1.minuteId);
    expect(approvedV1.status, 'approved');
    expect(approvedV1.approvedBy, 'judge_1');

    // 3. منع الكتابة فوق المحتوى أو الحذف على مستوى SQLite
    await expectLater(
      db.customStatement(
        "UPDATE structured_hearing_minutes SET proceedings = 'تعديل غير مشروع' WHERE minute_id = '${v1.minuteId}'",
      ),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM structured_hearing_minutes'),
      throwsA(anything),
    );

    // 4. تصحيح المحضر ينشئ نسخة 2 مؤرخة جديدة ويحفظ النسخة 1 كـ superseded
    const v2Input = StructuredMinuteDraftInput(
      registryNo: 'EX-200/2026',
      hearingDateUtc: '2026-12-25T09:00:00Z',
      judgeName: 'مولانا التجريبي الأول',
      attendees: 'المدعي، المدعى عليه، كاتب الجلسة',
      absentees: 'الشاهد الثاني',
      partyRepresentatives: 'الأستاذ س، الأستاذ ص',
      partyRequests: 'طلب أجل لتقديم مستندات إضافية',
      proceedings: 'سُمعت أقوال الطرفين وأُثبت تقديم حافظة أولية (تصحيح إملائي لأسماء الحضور).',
      submittedDocuments: 'حافظة مستندات (1) عدد 3 أوراق',
      courtDecision: 'تأجيل الجلسة لإيداع المستندات المطلوبة.',
      postponementReason: 'استكمال إيداع المستندات من وكيل المدعى عليه',
      nextHearingDateUtc: '2027-01-05T09:00:00Z',
    );

    final v2 = await judgeRepo.createCorrectionVersion(
      approvedMinuteId: approvedV1.minuteId,
      correctedInput: v2Input,
      correctionReason: 'إضافة اسم كاتب الجلسة ضمن الحاضرين',
    );
    expect(v2.versionNo, 2);
    expect(v2.status, 'approved');
    expect(v2.supersedesId, approvedV1.minuteId);
    expect(v2.contentSha256, isNot(equals(approvedV1.contentSha256)));

    final history = await judgeRepo.listVersionsForHearing('h_200');
    expect(history.length, 2);
    expect(history[0].status, 'superseded');
    expect(history[1].status, 'approved');

    final printable = await judgeRepo.exportPrintableText(v2.minuteId);
    expect(printable, contains('رقم القضية: EX-200/2026'));
    expect(printable, contains('سبب التأجيل:'));
    expect(printable, contains('تاريخ الجلسة القادمة:'));
    expect(printable, contains('البصمة الرقمية (SHA-256):'));

    await db.close();
    session.lock();
  });

  test('StructuredHearingMinutes rejects lawOffice vault and supports v8 -> v9 migration', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());

    // رفض خزينة المحامي
    final lawSession = await service.unlock(
      await service.create('مكتب محامٍ', 'law-min-pass'),
      'law-min-pass',
    );
    final lawDb = await VaultDb.open(lawSession);
    final lawRepo = StructuredHearingMinutesRepository(
      lawDb,
      lawSession,
      const PermissionGuard(role: AppRole.judge),
    );
    await expectLater(
      lawRepo.listMinutesForCase('c1'),
      throwsA(isA<PermissionDeniedError>()),
    );
    await lawDb.close();
    lawSession.lock();

    // ترحيل v8 -> v9
    final courtSession = await service.unlock(
      await service.create(
        'ترحيل v9',
        'mig9-pass',
        type: VaultType.courtRegistry,
      ),
      'mig9-pass',
    );
    var db = await VaultDb.open(courtSession, version: 8);
    await db.close();
    db = await VaultDb.open(courtSession, version: 9);
    expect(await db.count('structured_hearing_minutes'), 0);
    await db.close();
    courtSession.lock();
  });
}
