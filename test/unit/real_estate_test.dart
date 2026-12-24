import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/court_cases/real_estate/data/real_estate_repository.dart';
import 'package:legaldesk/features/court_cases/real_estate/domain/real_estate_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('RealEstate covers 8 sub-categories, property metadata, filtering, and RBAC', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('عقارات تجريبي', 'password-realestate'),
      'password-realestate',
    );
    final db = await VaultDb.open(session);

    final viewerRepo = RealEstateRepository(
      db,
      const PermissionGuard(role: AppRole.viewer),
    );
    await expectLater(
      viewerRepo.createRealEstateDispute(
        subCategory: RealEstateSubCategory.landOwnership,
        subject: 'مرفوض',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );

    final repo = RealEstateRepository(
      db,
      const PermissionGuard(role: AppRole.lawyer),
    );

    expect(RealEstateSubCategory.values.length, 8);
    for (final cat in RealEstateSubCategory.values) {
      await repo.createRealEstateDispute(
        subCategory: cat,
        subject: 'ملف تجريبي (fixture-only): ${cat.labelAr}',
        plotNumber: '123',
        blockSquare: 'مربع تجريبي',
        areaText: '400 م²',
        registrationRef: 'FIX-REG-${cat.code}',
        firstPartyName: 'الطرف الأول',
        secondPartyName: 'الطرف الثاني',
      );
    }

    final all = await repo.listDisputes();
    expect(all.length, 8);

    final boundaries = await repo.listDisputes(
      subCategory: RealEstateSubCategory.boundariesAreas,
    );
    expect(boundaries.length, 1);
    expect(boundaries.single.plotNumber, '123');
    expect(boundaries.single.areaText, '400 م²');

    final stats = await repo.statsBySubCategory();
    for (final cat in RealEstateSubCategory.values) {
      expect(stats[cat.code], 1);
    }

    await db.close();
  });
}
