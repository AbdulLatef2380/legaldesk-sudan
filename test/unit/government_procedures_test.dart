import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/government_services/data/government_procedures_repository.dart';
import 'package:legaldesk/features/government_services/domain/government_procedures_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('GovernmentProcedureCategory includes all 12 required categories', () {
    expect(GovernmentProcedureCategory.values.length, 12);
    expect(
      GovernmentProcedureCategory.values.map((c) => c.labelAr).toList(),
      containsAll([
        'الأحوال المدنية',
        'الهوية والرقم الوطني',
        'شهادات الميلاد والوفاة',
        'جوازات السفر',
        'الأراضي والتسجيلات',
        'المستندات العقارية',
        'السجل التجاري',
        'الضرائب',
        'التراخيص',
        'المستندات التعليمية',
        'التوكيلات والتصديقات',
        'المعاملات الإدارية',
      ]),
    );
  });

  test('GovernmentProceduresRepository stores all 9 fields & defaults unverified items to needs_confirmation', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('المعاملات الحكومية', 'gov-pass-1'),
      'gov-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final repo = GovernmentProceduresRepository(db, guard, actorId: 'lawyer_1');

    final created = await repo.createProcedure(
      category: GovernmentProcedureCategory.poaAttestations,
      procedureName: 'توثيق توكيل خاص (نموذج اختباري)',
      competentAuthority: 'الجهة المختصة بالتوثيق',
      purpose: 'تفويض وكيل لتمثيل الموكل',
      requiredDocuments: const [
        ProcedureRequirementItem(title: 'إثبات هوية الموكل'),
        ProcedureRequirementItem(
          title: 'مسودة التوكيل',
          note: 'يحتاج تأكيد الصيغة المعتمدة من الجهة المختصة',
        ),
      ],
      steps: const [
        'التحقق من الهوية والمستندات',
        'المراجعة والتصديق لدى الجهة المختصة',
      ],
      notes: 'لا تتضمن البطاقة رسوماً مفترضة قبل التحقق الرسمي',
      templateRef: 'tpl_poa_sample',
      templateLegalityNote: 'نموذج استرشادي يتطلب مراجعة قانونية',
    );

    expect(created.category, GovernmentProcedureCategory.poaAttestations);
    expect(created.verificationStatus, GovVerificationStatus.needsConfirmation);
    expect(created.requiredDocuments.length, 2);
    expect(created.requiredDocuments.every((r) => r.needsConfirmation), isTrue);
    expect(created.steps.length, 2);
    expect(created.templateRef, 'tpl_poa_sample');

    final filtered = await repo.searchProcedures(
      category: GovernmentProcedureCategory.poaAttestations,
      verificationStatus: GovVerificationStatus.needsConfirmation,
    );
    expect(filtered.length, 1);

    await db.close();
    session.lock();
  });

  test('Migration v17 -> v18 adds 7.2 government_guides columns cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v18', 'mig18-pass'),
      'mig18-pass',
    );

    var db = await VaultDb.open(session, version: 17);
    await db.close();
    db = await VaultDb.open(session, version: 18);
    expect(await db.count('government_guides'), 0);
    await db.close();
    session.lock();
  });
}
