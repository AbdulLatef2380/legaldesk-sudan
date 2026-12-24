import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/legal_library/data/sudan_laws_repository.dart';
import 'package:legaldesk/features/legal_library/domain/sudan_laws_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Knowledge library defines 5 sections and 7 core Sudanese laws marked unverified', () {
    expect(KnowledgeLibrarySection.values.length, 5);
    expect(CoreSudanLawSpec.catalog.length, 7);
    expect(
      CoreSudanLawSpec.catalog.map((l) => l.instrumentId),
      containsAll([
        'sd_civil_procedure_1983',
        'sd_criminal_procedure_1991',
        'sd_evidence_1994',
        'sd_criminal_act_1991',
        'sd_civil_transactions_1984',
        'sd_muslim_personal_status_1991',
        'sd_advocates_1983',
      ]),
    );
  });

  test('SudanLawsRepository stores all 10 required article fields, review status & notes', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('المكتبة القانونية', 'lib-pass-1'),
      'lib-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final repo = SudanLawsRepository(db, guard, actorId: 'lawyer_1');

    await repo.seedCoreLawsCatalog();
    final instruments = await repo.listInstruments();
    expect(instruments.length, 7);
    expect(instruments.every((i) => i['legal_review_status'] == 'not_reviewed'), isTrue);

    final added = await repo.addArticle(
      instrumentId: 'sd_evidence_1994',
      sourceId: 'src_sd_core_catalog_unverified',
      articleNo: '1',
      heading: 'اسم القانون (عينة اختبارية)',
      body: 'نص تجريبي لاختبار الحفظ والبحث فقط — ليس نصاً تشريعياً رسمياً.',
      partTitle: 'الباب الأول',
      chapterTitle: 'الفصل الأول',
      reviewStatus: LegalReviewStatus.underReview,
      amended: true,
      amendmentDetails: 'يُراجع تعديل النصوص من مختص سوداني',
      researcherNotes: 'ملاحظة الباحث لاختبار الربط',
    );

    expect(added.lawTitle, 'قانون الإثبات لسنة 1994');
    expect(added.year, '1994');
    expect(added.articleNo, '1');
    expect(added.partTitle, 'الباب الأول');
    expect(added.chapterTitle, 'الفصل الأول');
    expect(added.reviewStatus, LegalReviewStatus.underReview);
    expect(added.amended, isTrue);
    expect(added.amendmentDetails, contains('مختص سوداني'));
    expect(added.researcherNotes, contains('ملاحظة الباحث'));

    final found = await repo.searchArticles(
      instrumentId: 'sd_evidence_1994',
      queryText: 'الباب الأول',
    );
    expect(found.length, 1);

    final reviewed = await repo.updateReviewAndNotes(
      articleId: added.articleId,
      reviewStatus: LegalReviewStatus.reviewedBySpecialist,
      researcherNotes: 'تمت المراجعة الاختبارية',
    );
    expect(reviewed.reviewStatus, LegalReviewStatus.reviewedBySpecialist);
    expect(reviewed.researcherNotes, 'تمت المراجعة الاختبارية');

    await db.close();
    session.lock();
  });

  test('Migration v16 -> v17 adds 7.1 legal_articles columns cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v17', 'mig17-pass'),
      'mig17-pass',
    );

    var db = await VaultDb.open(session, version: 16);
    await db.close();
    db = await VaultDb.open(session, version: 17);
    expect(await db.count('legal_articles'), 0);
    await db.close();
    session.lock();
  });

  test('importPackage keeps the source, forces not_reviewed and skips duplicates (FR-023)', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('استيراد', 'lib-pass-1'),
      'lib-pass-1',
    );
    final db = await VaultDb.open(session);
    final repo = SudanLawsRepository(db, const PermissionGuard(role: AppRole.lawyer));
    final bytes = utf8.encode(jsonEncode({
      'instrument_id': 'sd_evidence_1994',
      'source': {'official_title': 'مصدر اختبار', 'publisher': 'ناشر اختبار'},
      'articles': [
        {'no': '١', 'body': 'نص تجريبي', 'review_status': 'reviewed_by_specialist'},
      ],
    }));

    expect((await repo.importPackage(bytes)).added, 1);
    expect((await repo.importPackage(bytes)).skipped, 1);

    final article = (await repo.searchArticles()).single;
    expect(article.articleNo, '1');
    expect(article.sourceTitle, 'مصدر اختبار');
    expect(article.reviewStatus, LegalReviewStatus.notReviewed);
    expect((await repo.provenance())[article.articleId], contains('لم تُراجع'));

    await repo.updateReviewAndNotes(
        articleId: article.articleId,
        reviewStatus: LegalReviewStatus.reviewedBySpecialist);
    expect((await repo.provenance())[article.articleId], isNot(contains('لم تُراجع')));
  });
}
