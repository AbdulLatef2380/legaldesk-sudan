import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/templates/data/template_repository.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/ocr/domain/ocr_engine.dart';
import '../security/vault_test.dart' show MemKeyStore;

class _FakeOfflineOcr implements OcrEngine {
  @override
  Future<OcrResult> extractText({
    required List<int> imageBytes,
    String language = 'ara',
    int pageNo = 1,
  }) async =>
      OcrResult(
        text: 'نص مستخرج تجريبي (وهمي)',
        language: language,
        pageNo: pageNo,
        engine: 'fake-tesseract-offline',
        engineVersion: '0.0.1',
        confidence: 0.72,
      );
}

void main() {
  test('Phase 4: JSON AST template, TXT export, offline OCR unreviewed flag, immutable derivative', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('مكتب تجريبي', 'password-p4'),
      'password-p4',
    );
    final db = await VaultDb.open(session);

    // 1) نموذج JSON/AST وحشو المتغيرات والتصدير النصي RTL.
    const templateAst = DocumentAst(
      title: 'مذكرة تجريبية - {{client_name}}',
      direction: 'rtl',
      blocks: [
        DocumentBlock(kind: BlockKind.heading, level: 1, text: 'الوقائع'),
        DocumentBlock(kind: BlockKind.paragraph, text: 'الموكل: {{client_name}}'),
        DocumentBlock(kind: BlockKind.bulletList, items: ['بند أول', 'بند ثانٍ']),
        DocumentBlock(
          kind: BlockKind.table,
          rows: [
            ['البيان', 'القيمة'],
            ['مرجع', '{{ref}}'],
          ],
        ),
      ],
    );

    final templates = TemplateRepository(db, const PermissionGuard(role: AppRole.vaultOwner, delegatedPermissions: {AppPermission.courtRegistryCreate, AppPermission.judgmentIssue, AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove}));
    final templateId = await templates.saveTemplate(
      title: 'قالب مذكرة تجريبي',
      category: 'memos',
      ast: templateAst,
    );
    final saved = (await templates.list()).firstWhere((t) => t.templateId == templateId);
    expect(saved.reviewStatus, 'not_reviewed');
    expect(saved.disclaimer, contains('غير معتمد'));

    final filled = saved.ast.fill({'client_name': 'عميل تجريبي', 'ref': 'SYN-1'});
    final txt = filled.toPlainText();
    expect(txt, contains('مذكرة تجريبية - عميل تجريبي'));
    expect(txt, contains('البيان | القيمة'));
    expect(txt, contains('مرجع | SYN-1'));

    // 2) الأصل يبقى ثابتاً، ونسخة مشتقة + OCR تحفظ بشكل منفصل وموسومة غير مراجعة.
    final docRepo = DocumentRepository(db, session, const PermissionGuard(role: AppRole.lawyer));
    final originalBytes = 'ORIGINAL-IMAGE-BYTES'.codeUnits;
    final doc = await docRepo.importOriginal(
      originalName: 'scan.png',
      bytes: originalBytes,
      mimeType: 'image/png',
    );

    final ocrRepo = OcrAndDerivativeRepository(db, session);
    final textId = await ocrRepo.runAndSaveOcr(
      engine: _FakeOfflineOcr(),
      documentId: doc.documentId,
      imageBytes: originalBytes,
      language: 'ara',
    );
    final ocrRow = (await db.customSelect('SELECT * FROM document_text WHERE text_id = \'$textId\'').getSingle()).data;
    expect(ocrRow['review_status'], 'ocr_unreviewed');
    expect(ocrRow['engine'], 'fake-tesseract-offline');

    final versionId = await ocrRepo.saveDerivative(
      documentId: doc.documentId,
      derivativeBytes: 'CROPPED-DERIVATIVE-BYTES'.codeUnits,
      versionKind: 'crop',
      changeNote: 'قص تجريبي',
    );
    expect(versionId, isNotEmpty);
    expect(await db.count('document_versions'), 1);

    // الأصل لم يتغير.
    expect(await docRepo.readVerifiedOriginal(doc.documentId), originalBytes);

    // النسخة الاحتياطية v5 تشمل document_templates و document_text.
    final backup = await createBackup(session, db, 'backup-pass-p4');
    expect(backup.manifest.schemaVersion, VaultDb.currentSchemaVersion);
    expect(backup.manifest.recordCounts['document_templates'], 1);
    expect(backup.manifest.recordCounts['document_text'], 1);

    await db.close();
    session.lock();
  });
}
