import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/clients/data/client_repository.dart';
import 'package:legaldesk/features/legal_matters/data/matter_case_workflow_repository.dart';
import 'package:legaldesk/features/legal_matters/data/matter_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Separates internal pre-litigation Matter from formal Court Case and links them', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ملفات تجريبي', 'password-matters'),
      'password-matters',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);

    final clientRepo = ClientRepository(db, guard);
    final matterRepo = MatterRepository(db, guard);
    final workflow = MatterCaseWorkflowRepository(db, guard);

    // مثال المستخدم: عميل جاء بسبب نزاع حول ملكية منزل
    final clientId = await clientRepo.create(fullName: 'عميل تجريبي (fixture-only)');
    final matterId = await matterRepo.create(
      title: 'نزاع حول ملكية منزل (fixture-only)',
      clientId: clientId,
      domainCode: 'real_estate',
      subject: 'مراجعة مستندات قبل رفع الدعوى',
    );

    // في البداية: ملف قانوني داخلي فقط بدون أي دعوى قضائية
    final preLit = await workflow.listMattersWithStatus(onlyPreLitigation: true);
    expect(preLit.length, 1);
    expect(preLit.single.matter.id, matterId);
    expect(preLit.single.isPreLitigation, isTrue);
    expect(preLit.single.linkedCasesCount, 0);

    // لاحقاً: عند بدء الإجراءات تُفتح دعوى قضائية مرتبطة بنفس الملف الداخلي
    final caseId = await workflow.openCourtCaseFromMatter(
      matterId: matterId,
      subject: 'دعوى إثبات ملكية منزل (fixture-only)',
      externalCaseNumber: 'FIX-CASE-900',
      filingDateIso: '2026-04-01T09:00:00Z',
    );

    expect(
      (await workflow.listMattersWithStatus(onlyPreLitigation: true)).isEmpty,
      isTrue,
    );
    final litigated = await workflow.listMattersWithStatus(onlyPreLitigation: false);
    expect(litigated.length, 1);
    expect(litigated.single.linkedCasesCount, 1);
    expect(litigated.single.isPreLitigation, isFalse);

    final linked = await workflow.listCasesForMatter(matterId);
    expect(linked.length, 1);
    expect(linked.single.caseId, caseId);
    expect(linked.single.externalCaseNumber, 'FIX-CASE-900');

    await db.close();
  });
}
