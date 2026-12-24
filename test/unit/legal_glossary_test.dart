import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/legal_library/data/lessons_glossary_repository.dart';
import 'package:legaldesk/features/legal_library/data/sudan_laws_repository.dart';
import 'package:legaldesk/features/legal_library/domain/legal_glossary_catalog.dart';
import 'package:legaldesk/features/legal_library/domain/lessons_glossary_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('CoreGlossaryTerm catalog contains all 8 required Arabic legal terms', () {
    expect(CoreGlossaryTerm.catalog.length, 8);
    expect(
      CoreGlossaryTerm.catalog.map((t) => t.term).toList(),
      containsAll([
        'الاختصاص',
        'المدعي',
        'المدعى عليه',
        'البينة',
        'الحكم',
        'الاستئناف',
        'التوكيل',
        'التنفيذ',
      ]),
    );
  });

  test('LessonsGlossaryRepository seeds glossary & links terms to laws/articles/sections', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('القاموس القانوني', 'gls-pass-1'),
      'gls-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final laws = SudanLawsRepository(db, guard, actorId: 'lawyer_1');
    final repo = LessonsGlossaryRepository(db, guard, actorId: 'lawyer_1');

    await laws.seedCoreLawsCatalog();
    await repo.seedCoreGlossary();

    final terms = await repo.searchEntries(kind: KnowledgeEntryKind.glossary);
    expect(terms.length, 8);

    final evidenceTerm = terms.firstWhere((t) => t.titleOrTerm == 'البينة');
    expect(evidenceTerm.bodyOrDefinition, 'ما يقدم لإثبات الوقائع');
    expect(evidenceTerm.relatedInstrumentId, 'sd_evidence_1994');
    expect(evidenceTerm.relatedInstrumentTitle, 'قانون الإثبات لسنة 1994');
    expect(evidenceTerm.relatedSectionRef, 'evidence_provenance');

    // ربط المصطلح بمادة محددة
    final article = await laws.addArticle(
      instrumentId: 'sd_evidence_1994',
      sourceId: 'src_sd_core_catalog_unverified',
      articleNo: '5',
      body: 'نص تجريبي لربط القاموس بالمادة.',
    );
    final linked = await repo.linkEntryReference(
      entryId: evidenceTerm.entryId,
      relatedArticleId: article.articleId,
    );
    expect(linked.relatedArticleNo, '5');

    // تصفية المصطلحات حسب القانون المرتبط
    final evTerms = await repo.searchEntries(
      kind: KnowledgeEntryKind.glossary,
      relatedInstrumentId: 'sd_evidence_1994',
    );
    expect(evTerms.map((t) => t.titleOrTerm), ['البينة']);

    await db.close();
    session.lock();
  });

  test('Migration v18 -> v19 adds glossary reference columns cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v19', 'mig19-pass'),
      'mig19-pass',
    );

    var db = await VaultDb.open(session, version: 18);
    await db.close();
    db = await VaultDb.open(session, version: 19);
    expect(await db.count('lessons_glossary'), 0);
    await db.close();
    session.lock();
  });
}
