import 'dart:io';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_cases/civil/data/civil_case_repository.dart';
import 'package:legaldesk/features/court_cases/civil/domain/civil_case_categories.dart';
import 'package:legaldesk/features/clients/data/client_profile_repository.dart';
import 'package:legaldesk/features/clients/domain/client_profile_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Clients supports individuals/companies/legal entities, interactions, docs, and Conflict Check audit', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('عملاء تجريبي', 'password-clients'),
      'password-clients',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);

    final repo = ClientProfileRepository(db, guard);
    final indId = await repo.createFullProfile(
      kind: ClientEntityKind.individual,
      fullName: 'أحمد تجريبي (fixture-only)',
      nationalId: 'FIX-ID-100',
      phone: '0900000001',
      email: 'ahmad@fixture.local',
      altContact: '0900000002',
      address: 'عنوان تجريبي',
      generalNotes: 'ملاحظة أولية',
    );
    await repo.createFullProfile(
      kind: ClientEntityKind.company,
      fullName: 'شركة النيل التجريبية (fixture-only)',
    );
    await repo.createFullProfile(
      kind: ClientEntityKind.legalEntity,
      fullName: 'هيئة اختبارية (fixture-only)',
    );

    expect((await repo.listProfiles()).length, 3);
    expect(
      (await repo.listProfiles(kindFilter: ClientEntityKind.company)).length,
      1,
    );

    await repo.addInteraction(
      clientId: indId,
      summary: 'اتصال أولي ومراجعة المستندات (تجريبي)',
    );

    // ربط مستند شخصي وتوكيل
    for (final id in ['doc-id-1', 'doc-poa-1']) {
      await db.customInsert(
        'INSERT INTO documents(document_id, original_name, safe_name, mime_type, size_bytes, '
        'sha256, encrypted_object_id, classification, source, imported_at, created_by) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(id),
          Variable.withString('$id.pdf'),
          Variable.withString('$id.pdf'),
          Variable.withString('application/pdf'),
          Variable.withInt(512),
          Variable.withString((id == 'doc-id-1' ? 'a' : 'b') * 64),
          Variable.withString('enc-$id'),
          Variable.withString('personal_identity'),
          Variable.withString('fixture-only'),
          Variable.withString('2026-01-01T00:00:00Z'),
          Variable.withString('local'),
        ],
      );
    }
    await repo.linkClientDocument(
      clientId: indId,
      documentId: 'doc-id-1',
      relationshipType: 'identity_doc',
    );
    await repo.linkClientDocument(
      clientId: indId,
      documentId: 'doc-poa-1',
      relationshipType: 'power_of_attorney',
    );

    final prof = (await repo.listProfiles(
      kindFilter: ClientEntityKind.individual,
    ))
        .single;
    expect(prof.interactions.length, 1);
    expect(prof.personalDocCount, 1);
    expect(prof.powerOfAttorneyCount, 1);
    expect(prof.email, 'ahmad@fixture.local');

    // إنشاء قضية فيها طرف خصم ثم تشغيل فحص تعارض المصالح
    final civilRepo = CivilCaseRepository(db, guard);
    await civilRepo.createCivilCase(
      subCategory: CivilSubCategory.contracts,
      subject: 'نزاع عقد تجريبي (fixture-only)',
      claimantName: 'طرف أول تجريبي',
      defendantName: 'شركة النيل التجريبية (fixture-only)',
    );

    final conflict = await repo.runConflictCheck(
      query: 'شركة النيل التجريبية',
      decisionNote: 'مراجعة قبل القبول',
    );
    expect(conflict.hasPotentialConflict, isTrue);
    expect(conflict.matches.length, greaterThanOrEqualTo(2));

    final clear = await repo.runConflictCheck(
      query: 'اسم غير موجود إطلاقاً',
      decisionNote: 'لا يوجد تعارض',
    );
    expect(clear.hasPotentialConflict, isFalse);

    final auditRows = await db
        .customSelect(
          "SELECT action FROM audit_events WHERE entity_type = 'conflict_check' ORDER BY id ASC",
        )
        .get();
    expect(
      auditRows.map((r) => r.read<String>('action')).toList(),
      ['conflict_check.potential_conflict', 'conflict_check.clear'],
    );

    await db.close();
  });
}
