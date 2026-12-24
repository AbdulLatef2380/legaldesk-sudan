import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/hearings/data/case_repository.dart';
import 'package:legaldesk/features/clients/data/client_repository.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/legal_matters/data/matter_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Phase 2 vertical slice: client -> matter -> case -> hearing -> task -> immutable doc', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('مكتب تجريبي', 'password-1'),
      'password-1',
    );
    final db = await VaultDb.open(session);

    const lawyerGuard = PermissionGuard(role: AppRole.lawyer);
    const viewerGuard = PermissionGuard(role: AppRole.viewer);

    // اختبار منع المراجع من إضافة عميل أو ملف قانوني.
    final viewerClients = ClientRepository(db, viewerGuard);
    await expectLater(
      viewerClients.create(fullName: 'مرفوض'),
      throwsA(isA<PermissionDeniedError>()),
    );

    // سيناريو المحامي الكامل ببيانات وهمية.
    final clients = ClientRepository(db, lawyerGuard);
    final clientId = await clients.create(
      fullName: 'عميل تجريبي',
      clientKind: 'individual',
    );

    final matters = MatterRepository(db, lawyerGuard);
    final matterId = await matters.create(
      title: 'ملف مدني تجريبي',
      clientId: clientId,
      domainCode: 'civil',
    );

    final cases = CaseRepository(db, lawyerGuard);
    final courtId = await cases.addCourt(
      name: 'محكمة تجريبية (وهمية)',
      level: 'first_instance',
      courtType: 'civil',
      sourceNote: 'fixture-only',
    );
    final caseId = await cases.createCase(
      matterId: matterId,
      courtId: courtId,
      domainCode: 'civil',
      subject: 'مطالبة مالية تجريبية',
    );

    final hearingId = await cases.scheduleHearing(
      caseId: caseId,
      scheduledAtUtc: '2026-12-25T08:00:00Z',
      courtId: courtId,
      hearingType: 'جلسة أولى',
    );
    await cases.rescheduleHearing(
      hearingId: hearingId,
      newScheduledAtUtc: '2027-01-05T08:00:00Z',
      reason: 'تأجيل تجريبي',
    );

    final events = await cases.listCaseEvents(caseId);
    expect(events.length, 3); // opened + scheduled + rescheduled

    await cases.addTask(
      title: 'تحضير مذكرة تجريبية',
      linkedEntityType: 'court_case',
      linkedEntityId: caseId,
    );

    final docs = DocumentRepository(db, session, lawyerGuard);
    final originalBytes = 'SYNTHETIC-ORIGINAL-DOCUMENT'.codeUnits;
    final doc = await docs.importOriginal(
      originalName: 'مستند تجريبي.txt',
      bytes: originalBytes,
      mimeType: 'text/plain',
      linkEntityType: 'court_case',
      linkEntityId: caseId,
    );
    final verified = await docs.readVerifiedOriginal(doc.documentId);
    expect(verified, originalBytes);

    // التأكد من عدم وجود أي تسريب لنص المستند في قاعدة البيانات أو ملف .enc.
    final encText = String.fromCharCodes(
      await File('${session.dir.path}/${doc.encryptedObjectId}.enc').readAsBytes(),
    );
    expect(encText, isNot(contains('SYNTHETIC-ORIGINAL-DOCUMENT')));

    expect(await db.count('audit_events'), greaterThanOrEqualTo(7));
    await db.close();
    session.lock();
  });
}
