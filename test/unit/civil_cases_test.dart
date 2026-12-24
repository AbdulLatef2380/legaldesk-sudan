import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_cases/civil/data/civil_case_repository.dart';
import 'package:legaldesk/features/court_cases/civil/domain/civil_case_categories.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('CivilCases supports all 7 sub-categories, parties, metadata, filtering, and RBAC', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('مدني تجريبي', 'password-civil'),
      'password-civil',
    );
    final db = await VaultDb.open(session);

    final viewerRepo =
        CivilCaseRepository(db, const PermissionGuard(role: AppRole.viewer));
    await expectLater(
      viewerRepo.createCivilCase(
        subCategory: CivilSubCategory.financialClaims,
        subject: 'مرفوض',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );

    final repo =
        CivilCaseRepository(db, const PermissionGuard(role: AppRole.lawyer));

    expect(CivilSubCategory.values.length, 7);
    expect(kCivilCaseExamples.length, 5);

    for (final cat in CivilSubCategory.values) {
      await repo.createCivilCase(
        subCategory: cat,
        subject: 'قضية ${cat.labelAr}',
        claimantName: 'مدعٍ تجريبي',
        defendantName: 'مدعى عليه تجريبي',
        claimAmount: cat == CivilSubCategory.financialClaims ? '500000' : null,
      );
    }

    final all = await repo.listCivilCases();
    expect(all.length, 7);

    final financial =
        await repo.listCivilCases(subCategory: CivilSubCategory.financialClaims);
    expect(financial.length, 1);
    expect(financial.first.claimAmount, '500000');
    expect(financial.first.claimantName, 'مدعٍ تجريبي');
    expect(financial.first.defendantName, 'مدعى عليه تجريبي');

    final stats = await repo.statsBySubCategory();
    expect(stats['real_estate'], 1);
    expect(stats['labor_disputes'], 1);
    expect(stats['commercial_corporate'], 1);

    expect(await db.count('case_parties'), 14);
    expect(await db.count('audit_events'), 7);

    await db.close();
    session.lock();
  });
}
