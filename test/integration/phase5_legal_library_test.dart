import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/legal_library/data/legal_library_repository.dart';
import 'package:legaldesk/features/legal_library/domain/models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Phase 5: legal sources, article search, unverified government guide warning, glossary', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('مكتبة تجريبية', 'password-p5'),
      'password-p5',
    );
    final db = await VaultDb.open(session);
    final lib = LegalLibraryRepository(db);

    // مصدر ومادة تجريبية (وهمية فقط — ليست نصاً قانونياً حقيقياً).
    final sourceId = await lib.registerSource(
      officialTitle: 'مصدر تجريبي (fixture-only)',
      publisher: 'بيئة اختبار',
      consolidationStatus: 'unverified',
      legalReviewStatus: 'not_reviewed',
    );
    final instId = await lib.addInstrument(
      sourceId: sourceId,
      instrumentType: 'synthetic_law',
      officialTitle: 'قانون تجريبي للبحث المحلي',
      year: '2026',
    );
    await lib.addArticle(
      instrumentId: instId,
      articleNo: '1',
      heading: 'التعريفات',
      body: 'نص مادة تجريبية لاختبار البحث المحلي داخل قاعدة البيانات المشفرة.',
    );

    final hits = await lib.searchArticles('البحث المحلي');
    expect(hits.length, 1);
    expect(hits.first.articleNo, '1');

    // دليل معاملة حكومية بلا مصدر/تاريخ تحقق يعرض التحذير الإلزامي تلقائياً.
    await lib.addGovernmentGuide(
      agency: 'جهة تجريبية',
      serviceName: 'معاملة تجريبية',
      steps: ['تقديم الطلب', 'مراجعة المستندات'],
      requiredDocs: ['مستند تجريبي'],
      feesNote: 'غير مؤكدة',
      verificationStatus: 'verified', // يجب أن يُجبر على unverified لغياب المصدر وتاريخ التحقق.
    );
    final guides = await lib.listGovernmentGuides(query: 'تجريبية');
    expect(guides.length, 1);
    expect(guides.first.verificationStatus, 'unverified');
    expect(guides.first.displayWarning, GovernmentGuideRecord.unverifiedNotice);

    await lib.addGlossaryOrLesson(
      entryKind: 'glossary',
      titleOrTerm: 'الاختصاص',
      bodyOrDefinition: 'تعريف تعليمي تجريبي غير بديل عن النص القانوني.',
    );
    expect(await db.count('lessons_glossary'), 1);

    await db.close();
    session.lock();
  });
}
