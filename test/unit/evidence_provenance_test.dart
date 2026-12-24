import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_registry/data/court_case_filing_repository.dart';
import 'package:legaldesk/features/evidence/data/evidence_provenance_repository.dart';
import 'package:legaldesk/features/evidence/domain/evidence_provenance_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('EvidenceProvenanceRepository covers EVD sequence, provenance, custody chain, and objections', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final vaultId = await service.create(
      'محكمة الأدلة والبينات',
      'evd-pass-1',
      type: VaultType.courtRegistry,
    );
    final session = await service.unlock(vaultId, 'evd-pass-1');
    final db = await VaultDb.open(session);
    const clerk = PermissionGuard(role: AppRole.clerk);

    final filing = CourtCaseFilingRepository(db, session, clerk);
    final entry = await filing.registerCase(
      domainCode: 'civil',
      customRegistryNo: 'EX-300/2026',
    );
    final evd = EvidenceProvenanceRepository(db, session, const PermissionGuard(role: AppRole.vaultOwner, delegatedPermissions: {AppPermission.courtRegistryCreate, AppPermission.judgmentIssue, AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove}), actorId: 'clerk_evd');

    // 1. تسجيل EVD-001 (مستند رسمي - أصل)
    final e1 = await evd.registerEvidenceWithProvenance(
      caseId: entry.caseId,
      category: EvidenceCategory.officialDocument,
      documentSubtype: 'شهادة بحث ملكية',
      description: 'أصل شهادة البحث الصادرة عن التسجيلات',
      submittedByEntity: 'وكيل المدعي',
      receivedFrom: 'الأستاذ أحمد',
      originalOrCopy: OriginalOrCopyKind.original,
      pageCount: 2,
      storageLocation: 'خزنة المحفوظات - رف أ1',
      receivedAtUtc: '2026-12-20T09:00:00Z',
    );
    expect(e1.evidenceCode, 'EVD-001');
    expect(e1.originalOrCopy, OriginalOrCopyKind.original);
    expect(e1.pageCount, 2);

    // 2. تسجيل EVD-002 (مستند عادي - صورة عادية)
    final e2 = await evd.registerEvidenceWithProvenance(
      caseId: entry.caseId,
      category: EvidenceCategory.ordinaryDocument,
      documentSubtype: 'عقد بيع عرفي',
      description: 'صورة ضوئية من عقد البيع محل النزاع',
      submittedByEntity: 'المدعى عليه',
      receivedFrom: 'ممثل المدعى عليه',
      originalOrCopy: OriginalOrCopyKind.ordinaryCopy,
      pageCount: 4,
      storageLocation: 'ملف الدعوى الورقي - القسم ب',
      receivedAtUtc: '2026-12-20T10:00:00Z',
    );
    expect(e2.evidenceCode, 'EVD-002');

    // رفض رقم دليل مكرر
    await expectLater(
      evd.registerEvidenceWithProvenance(
        caseId: entry.caseId,
        category: EvidenceCategory.photograph,
        description: 'مكرر',
        customEvidenceCode: 'EVD-002',
      ),
      throwsA(isA<ValidationError>()),
    );

    // 3. نقل حيازة EVD-002 إلى الخبير مع تحديث مكان الحفظ
    await evd.transferCustody(
      evidenceId: e2.evidenceId,
      fromHolder: 'clerk_evd',
      toHolder: 'expert_01',
      purpose: 'فحص ومطابقة المستند',
      newStorageLocation: 'بحوزة الخبير المنتدب',
    );

    // 4. تسجيل اعتراض/طعن في المستند EVD-002
    final obj = await evd.recordObjection(
      evidenceId: e2.evidenceId,
      raisedBy: 'وكيل المدعي',
      objectionType: 'عدم مطابقة الأصل / إنكار توقيع',
      summary: 'طلب إبراز الأصل للمضاهاة وفق الإجراءات.',
      raisedAtUtc: '2026-12-21T08:30:00Z',
    );
    await evd.updateObjectionStatus(
      objectionId: obj.objectionId,
      status: EvidenceObjectionStatus.noted,
      courtNote: 'أُثبت في محضر الجلسة وأُحيل للفصل عند نظر الدعوى.',
    );

    // 5. التحقق من ملف الدليل الكامل والتنبيه القانوني
    final dossier = await evd.getDossier(e2.evidenceId);
    expect(dossier.item.storageLocation, 'بحوزة الخبير المنتدب');
    expect(dossier.custodyChain.length, 2);
    expect(dossier.objections.length, 1);
    expect(dossier.objections.first.status, EvidenceObjectionStatus.noted);

    final printable = dossier.renderPrintableArabic();
    expect(printable, contains('EVD-002'));
    expect(printable, contains('لا يقرر قبول الدليل أو حجيته'));
    expect(printable, contains('عدم مطابقة الأصل'));

    await db.close();
    session.lock();
  });

  test('EvidenceProvenanceRepository rejects lawOffice vault and supports v9 -> v10 migration', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());

    final lawSession = await service.unlock(
      await service.create('مكتب محامٍ', 'law-evd-pass'),
      'law-evd-pass',
    );
    final lawDb = await VaultDb.open(lawSession);
    final lawRepo = EvidenceProvenanceRepository(lawDb, lawSession, const PermissionGuard(role: AppRole.vaultOwner, delegatedPermissions: {AppPermission.courtRegistryCreate, AppPermission.judgmentIssue, AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove}));
    await expectLater(
      lawRepo.listByCase('c1'),
      throwsA(isA<PermissionDeniedError>()),
    );
    await lawDb.close();
    lawSession.lock();

    final courtSession = await service.unlock(
      await service.create(
        'ترحيل v10',
        'mig10-pass',
        type: VaultType.courtRegistry,
      ),
      'mig10-pass',
    );
    var db = await VaultDb.open(courtSession, version: 9);
    await db.close();
    db = await VaultDb.open(courtSession, version: 10);
    expect(await db.count('evidence_objections'), 0);
    await db.close();
    courtSession.lock();
  });
}
