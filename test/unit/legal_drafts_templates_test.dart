import 'package:legaldesk/core/permissions/rbac.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/templates/data/template_repository.dart';
import 'package:legaldesk/features/templates/domain/legal_draft_templates.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('LegalDraftCatalog provides all 13 editable starter drafts marked not_reviewed with Sudanese lawyer disclaimer', () async {
    expect(LegalDraftType.values.length, 13);

    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('مذكرات تجريبي', 'password-drafts'),
      'password-drafts',
    );
    final db = await VaultDb.open(session);
    final repo = TemplateRepository(db, const PermissionGuard(role: AppRole.vaultOwner, delegatedPermissions: {AppPermission.courtRegistryCreate, AppPermission.judgmentIssue, AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove}));

    for (final t in LegalDraftType.values) {
      final ast = LegalDraftCatalog.buildStarterDraft(t);
      expect(ast.direction, 'rtl');
      expect(ast.footer, contains('محامٍ سوداني'));
      await repo.saveTemplate(
        title: 'مسودة تجريبية: ${t.labelAr}',
        category: t.code,
        ast: ast,
        disclaimer: LegalDraftCatalog.starterDisclaimerAr,
        reviewStatus: 'not_reviewed',
      );
    }

    final saved = await repo.list();
    expect(saved.length, 13);
    for (final item in saved) {
      expect(item.reviewStatus, 'not_reviewed');
      expect(item.disclaimer, contains('قالب أولي قابل للتحرير'));
    }

    await db.close();
  });
}
