import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/hearings/data/case_parties_repository.dart';
import 'package:legaldesk/features/hearings/domain/party_roles.dart';
import 'package:legaldesk/features/court_cases/civil/data/civil_case_repository.dart';
import 'package:legaldesk/features/court_cases/civil/domain/civil_case_categories.dart';
import 'package:legaldesk/features/court_cases/criminal/data/criminal_case_repository.dart';
import 'package:legaldesk/features/court_cases/criminal/domain/criminal_case_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('CaseParties adapts legal role terminology dynamically by case domain and covers all 8 roles', () async {
    expect(CasePartyRole.values.length, 8);
    expect(
      PartyRoleCatalog.rolesForDomain('criminal')
          .any((r) => r.role == CasePartyRole.accused),
      isTrue,
    );
    expect(
      PartyRoleCatalog.rolesForDomain('criminal')
          .any((r) => r.role == CasePartyRole.victim),
      isTrue,
    );
    expect(
      PartyRoleCatalog.rolesForDomain('civil')
          .any((r) => r.role == CasePartyRole.claimant),
      isTrue,
    );
    expect(
      PartyRoleCatalog.labelForRoleInDomain('administrative', 'defendant'),
      contains('الجهة الإدارية'),
    );

    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('أطراف تجريبي', 'password-parties'),
      'password-parties',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);

    final criminalRepo = CriminalCaseRepository(db, guard);
    final criminalCaseId = await criminalRepo.createCriminalCase(
      subCategory: CriminalSubCategory.assaultThreat,
      subject: 'قضية جنائية تجريبية (fixture-only)',
    );

    final civilRepo = CivilCaseRepository(db, guard);
    final civilCaseId = await civilRepo.createCivilCase(
      subCategory: CivilSubCategory.contracts,
      subject: 'قضية مدنية تجريبية (fixture-only)',
    );

    final partiesRepo = CasePartiesRepository(db, guard);
    await partiesRepo.addPartyToCase(
      caseId: criminalCaseId,
      displayName: 'شاكي تجريبي',
      role: CasePartyRole.complainant,
    );
    await partiesRepo.addPartyToCase(
      caseId: criminalCaseId,
      displayName: 'مجني عليه تجريبي',
      role: CasePartyRole.victim,
    );
    await partiesRepo.addPartyToCase(
      caseId: criminalCaseId,
      displayName: 'متهم تجريبي',
      role: CasePartyRole.accused,
    );
    await partiesRepo.addPartyToCase(
      caseId: criminalCaseId,
      displayName: 'شاهد تجريبي',
      role: CasePartyRole.witness,
    );

    await partiesRepo.addPartyToCase(
      caseId: civilCaseId,
      displayName: 'مدعٍ تجريبي',
      role: CasePartyRole.claimant,
    );
    await partiesRepo.addPartyToCase(
      caseId: civilCaseId,
      displayName: 'خبير فني تجريبي',
      role: CasePartyRole.expert,
    );
    await partiesRepo.addPartyToCase(
      caseId: civilCaseId,
      displayName: 'وكيل تجريبي',
      role: CasePartyRole.lawyerAgent,
    );

    final crimParties = await partiesRepo.listPartiesForCase(criminalCaseId);
    expect(crimParties.length, 4);
    expect(
      crimParties.firstWhere((p) => p.roleCode == 'accused').localizedRoleLabel,
      contains('المتهم'),
    );

    final civParties = await partiesRepo.listPartiesForCase(civilCaseId);
    expect(civParties.length, 3);
    expect(
      civParties.firstWhere((p) => p.roleCode == 'expert').localizedRoleLabel,
      contains('الخبير'),
    );

    await db.close();
  });
}
