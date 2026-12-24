import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/archive/data/archive_repository.dart';
import 'package:legaldesk/features/hearings/data/case_repository.dart';
import 'package:legaldesk/features/clients/data/client_repository.dart';
import 'package:legaldesk/features/templates/data/template_repository.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/legal_library/data/legal_library_repository.dart';
import 'package:legaldesk/features/legal_matters/data/matter_repository.dart';
import 'vault_test.dart' show MemKeyStore;

void main() {
  test('Phase 8 drill 1: full v1->v6 stepwise migration keeps data and triggers', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل كامل', 'password-mig'),
      'password-mig',
    );

    var db = await VaultDb.open(session, version: 1);
    await db.customStatement("INSERT INTO matters(title) VALUES ('v1-row')");
    await db.close();

    for (final v in [2, 3, 4, 5, 6]) {
      db = await VaultDb.open(session, version: v);
      expect(await db.count('matters'), 1);
      await db.close();
    }

    db = await VaultDb.open(session, version: 6);
    await db.addMatter('v6-row');
    expect(await db.count('matters'), 2);
    expect(await db.count('audit_events'), 1);
    await expectLater(
      db.customStatement('DELETE FROM audit_events'),
      throwsA(anything),
    );
    await db.close();
    session.lock();
  });

  test('Phase 8 drill 2: full populated v6 backup/restore drill & corrupt input rejection', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final keys = MemKeyStore();
    final service = VaultService(dir, keys);

    // رفض أسماء ملفات خبيثة (path traversal).
    final idA = await service.create('أصلية', 'password-drill-a');
    final sA = await service.unlock(idA, 'password-drill-a');
    await expectLater(
      sA.put('../escape', [1, 2, 3]),
      throwsA(isA<ValidationError>()),
    );

    final dbA = await VaultDb.open(sA);
    const guard = PermissionGuard(role: AppRole.vaultOwner);
    final clientId = await ClientRepository(dbA, guard).create(fullName: 'عميل تدريب');
    final matterId = await MatterRepository(dbA, guard).create(title: 'ملف تدريب', clientId: clientId);
    final cases = CaseRepository(dbA, guard);
    final caseId = await cases.createCase(matterId: matterId, domainCode: 'civil');
    await cases.scheduleHearing(
      caseId: caseId,
      scheduledAtUtc: '2027-02-01T08:00:00Z',
      hearingType: 'جلسة أولى',
    );
    await cases.addTask(title: 'مهمة تدريب');
    final docs = DocumentRepository(dbA, sA, guard);
    final originalBytes = 'SYNTHETIC-DRILL-ORIGINAL'.codeUnits;
    final doc = await docs.importOriginal(
      originalName: 'مستند.txt',
      bytes: originalBytes,
      mimeType: 'text/plain',
    );
    await TemplateRepository(dbA, const PermissionGuard(role: AppRole.vaultOwner, delegatedPermissions: {AppPermission.courtRegistryCreate, AppPermission.judgmentIssue, AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove})).saveTemplate(
      title: 'قالب تدريب',
      category: 'memos',
      ast: const DocumentAst(title: 'عنوان', blocks: []),
    );
    await LegalLibraryRepository(dbA).registerSource(
      officialTitle: 'مصدر تدريب',
      publisher: 'اختبار',
    );
    final archive = ArchiveRepository(dbA, guard);
    await archive.createFolder(name: 'مجلد تدريب');
    await archive.tagDocument(doc.documentId, 'تدريب');

    final backup = await createBackup(sA, dbA, 'backup-drill-pass');
    await dbA.close();
    sA.lock();

    // رفض نسخة بإصدار مزيف.
    final badVersion = utf8.encode(jsonEncode({'v': 99, 's': '', 'd': ''}));
    await expectLater(
      restoreBackup(service, badVersion, 'backup-drill-pass', 'Bad', 'password-bad'),
      throwsA(isA<IntegrityError>()),
    );
    expect(keys.m.length, 1);

    // رفض نسخة مقطوعة.
    await expectLater(
      restoreBackup(
        service,
        backup.bytes.sublist(0, backup.bytes.length ~/ 2),
        'backup-drill-pass',
        'Trunc',
        'password-trunc',
      ),
      throwsA(anything),
    );
    expect(keys.m.length, 1);

    // استعادة كاملة إلى خزينة جديدة والتحقق من البصمة وTrigger التدقيق.
    final idB = await restoreBackup(
      service,
      backup.bytes,
      'backup-drill-pass',
      'مستعادة',
      'password-drill-b',
    );
    final sB = await service.unlock(idB, 'password-drill-b');
    final dbB = await VaultDb.open(sB);
    expect(await dbB.count('clients'), 1);
    expect(await dbB.count('matters'), 1);
    expect(await dbB.count('court_cases'), 1);
    expect(await dbB.count('hearings'), 1);
    expect(await dbB.count('tasks'), 1);
    expect(await dbB.count('documents'), 1);
    expect(await dbB.count('document_templates'), 1);
    expect(await dbB.count('legal_sources'), 1);
    expect(await dbB.count('folders'), 1);
    expect(await dbB.count('document_tags'), 1);

    final docsB = DocumentRepository(dbB, sB, guard);
    expect(await docsB.readVerifiedOriginal(doc.documentId), originalBytes);
    await expectLater(
      dbB.customStatement("UPDATE audit_events SET action = 'hacked'"),
      throwsA(anything),
    );

    await dbB.close();
    sB.lock();
  });
}
