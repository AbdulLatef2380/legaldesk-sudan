import 'dart:io';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_cases/personal_status/data/personal_status_repository.dart';
import 'package:legaldesk/features/court_cases/personal_status/domain/personal_status_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('PersonalStatus covers 9 sub-categories, rule context, parties, and RBAC', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('أحوال شخصية تجريبي', 'password-personal'),
      'password-personal',
    );
    final db = await VaultDb.open(session);

    final viewerRepo = PersonalStatusRepository(
      db,
      const PermissionGuard(role: AppRole.viewer),
    );
    await expectLater(
      viewerRepo.createPersonalStatusCase(
        subCategory: PersonalStatusSubCategory.divorce,
        subject: 'مرفوض',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );

    final repo = PersonalStatusRepository(
      db,
      const PermissionGuard(role: AppRole.lawyer),
    );

    expect(PersonalStatusSubCategory.values.length, 9);
    for (final cat in PersonalStatusSubCategory.values) {
      await repo.createPersonalStatusCase(
        subCategory: cat,
        subject: 'ملف تجريبي (fixture-only): ${cat.labelAr}',
        ruleContext: cat == PersonalStatusSubCategory.inheritanceEstates
            ? ApplicableRuleContext.muslimPersonalStatus1991
            : ApplicableRuleContext.unspecified,
        applicantName: 'الطرف الأول تجريبي',
        respondentName: 'الطرف الثاني تجريبي',
      );
    }

    final all = await repo.listCases();
    expect(all.length, 9);

    final inh = await repo.listCases(
      subCategory: PersonalStatusSubCategory.inheritanceEstates,
    );
    expect(inh.length, 1);
    expect(
      inh.single.ruleContext,
      ApplicableRuleContext.muslimPersonalStatus1991,
    );

    final stats = await repo.statsBySubCategory();
    for (final cat in PersonalStatusSubCategory.values) {
      expect(stats[cat.code], 1);
    }

    final roles = await db
        .customSelect(
          'SELECT party_role FROM case_parties WHERE case_id = ? ORDER BY party_role',
          variables: [Variable.withString(inh.single.caseId)],
        )
        .get();
    expect(
      roles.map((r) => r.read<String>('party_role')).toList(),
      ['applicant', 'respondent'],
    );

    await db.close();
  });
}
