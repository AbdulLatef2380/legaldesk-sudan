import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/sudan_laws_models.dart';

/// مستودع **المكتبة القانونية والحكومية السودانية — 7.1 القوانين السودانية**.
/// قسم معرفي مستقل لا يختلط بملفات القضايا أو العملاء الخاصة بالمستخدم.
class SudanLawsRepository {
  SudanLawsRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  /// تهيئة الفهرس المبدئي للتشريعات السودانية السبعة دون اختلاق نصوص مواد
  /// ومع وسم المصدر بـ `unverified` / `not_reviewed` إلى حين مراجعة مختص سوداني.
  Future<void> seedCoreLawsCatalog() async {
    await _db.transaction(() async {
      final now = nowUtcIso();
      const sourceId = 'src_sd_core_catalog_unverified';
      await _db.customInsert(
        'INSERT OR IGNORE INTO legal_sources('
        'source_id, official_title, publisher, retrieved_at, consolidation_status, legal_review_status, notes_about_amendments'
        ') VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(sourceId),
          Variable.withString('فهرس التشريعات السودانية المبدئي'),
          Variable.withString('قائمة تشغيلية — تتطلب تحقق المصدر الرسمي'),
          Variable.withString(now),
          Variable.withString('unverified'),
          Variable.withString(LegalReviewStatus.notReviewed.code),
          Variable.withString(CoreSudanLawSpec.reviewDisclaimerAr),
        ],
      );

      for (final law in CoreSudanLawSpec.catalog) {
        await _db.customInsert(
          'INSERT OR IGNORE INTO legal_instruments('
          'instrument_id, source_id, instrument_type, official_title, year, jurisdiction, status_note, created_at'
          ') VALUES (?,?,?,?,?,?,?,?)',
          variables: [
            Variable.withString(law.instrumentId),
            Variable.withString(sourceId),
            Variable.withString('statute'),
            Variable.withString(law.officialTitle),
            Variable.withString(law.year),
            Variable.withString('السودان'),
            Variable.withString(law.domainAr),
            Variable.withString(now),
          ],
        );
      }
    });
  }

  /// استعراض قائمة التشريعات المسجّلة في المكتبة.
  Future<List<(String, String)>> listSources() async => (await _db
          .customSelect('SELECT source_id, official_title FROM legal_sources ORDER BY official_title')
          .get())
      .map((r) => (r.read<String>('source_id'), r.read<String>('official_title')))
      .toList();

  Future<List<Map<String, Object?>>> listInstruments() async {
    final rows = await _db
        .customSelect(
          'SELECT i.instrument_id, i.source_id, i.official_title, i.year, i.status_note, '
          's.official_title AS source_title, s.legal_review_status, s.consolidation_status '
          'FROM legal_instruments i '
          'JOIN legal_sources s ON s.source_id = i.source_id '
          'ORDER BY i.year ASC, i.official_title ASC',
        )
        .get();
    return rows.map((r) => r.data).toList();
  }

  /// إضافة مادة تشريعية بجميع الحقول الـ 10 المطلوبة مع حفظ إصدارها في `legal_content_versions`.
  Future<LegalArticleRecord> addArticle({
    required String instrumentId,
    required String sourceId,
    required String articleNo,
    required String body,
    String? heading,
    String? partTitle,
    String? chapterTitle,
    LegalReviewStatus reviewStatus = LegalReviewStatus.notReviewed,
    bool amended = false,
    String? amendmentDetails,
    String? researcherNotes,
  }) async {
    _guard.require(AppPermission.documentImport);
    if (articleNo.trim().isEmpty || body.trim().isEmpty) {
      throw const ValidationError('رقم المادة ونص المادة مطلوبان.');
    }

    final articleId = newUuidV4();
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO legal_articles('
        'article_id, instrument_id, article_no, heading, body, part_title, chapter_title, '
        'amended_flag, effective_note, article_review_status, amendment_details, researcher_notes, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(articleId),
          Variable.withString(instrumentId),
          Variable.withString(articleNo.trim()),
          Variable<String>(heading?.trim()),
          Variable.withString(body.trim()),
          Variable<String>(partTitle?.trim()),
          Variable<String>(chapterTitle?.trim()),
          Variable.withInt(amended ? 1 : 0),
          Variable<String>(amendmentDetails?.trim()),
          Variable.withString(reviewStatus.code),
          Variable<String>(amendmentDetails?.trim()),
          Variable<String>(researcherNotes?.trim()),
          Variable.withString(now),
        ],
      );

      await _db.customInsert(
        'INSERT INTO legal_content_versions('
        'content_version_id, article_id, version_no, source_id, body'
        ') VALUES (?,?,1,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(articleId),
          Variable.withString(sourceId),
          Variable.withString(body.trim()),
        ],
      );

      await _db.logAudit(
        action: 'library.article_add',
        entityType: 'legal_article',
        entityId: articleId,
        actorId: actorId,
        reason: '$instrumentId#${articleNo.trim()}',
      );
    });

    return getArticle(articleId);
  }

  /// استرجاع مادة واحدة بالحقول الـ 10 كاملة.
  Future<LegalArticleRecord> getArticle(String articleId) async {
    final r = await _db
        .customSelect(
          'SELECT a.*, i.official_title AS law_title, i.year, s.official_title AS source_title '
          'FROM legal_articles a '
          'JOIN legal_instruments i ON i.instrument_id = a.instrument_id '
          'JOIN legal_sources s ON s.source_id = i.source_id '
          'WHERE a.article_id = ?',
          variables: [Variable.withString(articleId)],
        )
        .getSingleOrNull();
    if (r == null) throw const NotFoundError('المادة غير موجودة.');
    return _mapArticle(r.data);
  }

  /// بحث وتصفية المواد حسب القانون أو رقم المادة أو الباب/الفصل أو حالة المراجعة أو النص.
  Future<List<LegalArticleRecord>> searchArticles({
    String? instrumentId,
    String? articleNo,
    String? queryText,
    LegalReviewStatus? reviewStatus,
    int limit = -1,
  }) async {
    final clauses = <String>['1=1'];
    final vars = <Variable<Object>>[];

    if (instrumentId != null && instrumentId.trim().isNotEmpty) {
      clauses.add('a.instrument_id = ?');
      vars.add(Variable.withString(instrumentId.trim()));
    }
    if (articleNo != null && articleNo.trim().isNotEmpty) {
      clauses.add('a.article_no = ?');
      vars.add(Variable.withString(articleNo.trim()));
    }
    if (reviewStatus != null) {
      clauses.add('a.article_review_status = ?');
      vars.add(Variable.withString(reviewStatus.code));
    }
    if (queryText != null && queryText.trim().isNotEmpty) {
      final like = '%${queryText.trim()}%';
      clauses.add(
        '(a.body LIKE ? OR a.heading LIKE ? OR a.part_title LIKE ? OR a.chapter_title LIKE ? OR a.researcher_notes LIKE ?)',
      );
      vars.addAll(List.generate(5, (_) => Variable.withString(like)));
    }

    final rows = await _db
        .customSelect(
          'SELECT a.*, i.official_title AS law_title, i.year, s.official_title AS source_title '
          'FROM legal_articles a '
          'JOIN legal_instruments i ON i.instrument_id = a.instrument_id '
          'JOIN legal_sources s ON s.source_id = i.source_id '
          'WHERE ${clauses.join(' AND ')} '
          'ORDER BY i.year ASC, a.article_no ASC LIMIT ?',
          variables: [...vars, Variable.withInt(limit)],
        )
        .get();

    return rows.map((r) => _mapArticle(r.data)).toList();
  }

  /// المصدر وتاريخ المراجعة وحالة التحقق لكل مادة (FR-023).
  Future<Map<String, String>> provenance() async {
    final rows = await _db
        .customSelect('SELECT a.article_id, a.article_review_status, '
            's.official_title, s.publisher, s.reviewed_at FROM legal_articles a '
            'JOIN legal_instruments i ON i.instrument_id = a.instrument_id '
            'JOIN legal_sources s ON s.source_id = i.source_id')
        .get();
    return {
      for (final r in rows)
        r.read<String>('article_id'):
            'المصدر: ${r.read<String>('official_title')} (${r.read<String>('publisher')})\n'
            'تاريخ المراجعة: ${r.data['reviewed_at'] ?? 'لم تُراجع'}\n'
            'حالة التحقق: ${r.read<String>('article_review_status')}'
    };
  }

  /// تحديث ملاحظات المحامي/الباحث أو حالة المراجعة القانونية للمادة.
  Future<LegalArticleRecord> updateReviewAndNotes({
    required String articleId,
    LegalReviewStatus? reviewStatus,
    String? researcherNotes,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      if (reviewStatus != null) {
        await _db.customUpdate(
          'UPDATE legal_articles SET article_review_status = ? WHERE article_id = ?',
          variables: [
            Variable.withString(reviewStatus.code),
            Variable.withString(articleId),
          ],
        );
      }
      if (researcherNotes != null) {
        await _db.customUpdate(
          'UPDATE legal_articles SET researcher_notes = ? WHERE article_id = ?',
          variables: [
            Variable.withString(researcherNotes.trim()),
            Variable.withString(articleId),
          ],
        );
      }
      await _db.logAudit(
        action: 'library.article_review_update',
        entityType: 'legal_article',
        entityId: articleId,
        actorId: actorId,
        reason: reviewStatus?.code,
      );
    });
    return getArticle(articleId);
  }

  LegalArticleRecord _mapArticle(Map<String, Object?> d) => LegalArticleRecord(
        articleId: d['article_id']! as String,
        instrumentId: d['instrument_id']! as String,
        lawTitle: d['law_title']! as String,
        year: d['year'] as String?,
        articleNo: d['article_no']! as String,
        body: d['body']! as String,
        heading: d['heading'] as String?,
        partTitle: d['part_title'] as String?,
        chapterTitle: d['chapter_title'] as String?,
        sourceTitle: d['source_title']! as String,
        insertedAt: d['created_at']! as String,
        reviewStatus: LegalReviewStatus.fromCode(
          d['article_review_status'] as String?,
        ),
        amended: (d['amended_flag'] as int? ?? 0) == 1,
        amendmentDetails: d['amendment_details'] as String?,
        researcherNotes: d['researcher_notes'] as String?,
      );
}
