import 'dart:convert';
import 'package:cryptography/cryptography.dart';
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
          's.official_title AS source_title, s.legal_review_status, s.consolidation_status, s.reviewed_at '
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
          'LEFT JOIN legal_content_versions v ON v.article_id = a.article_id '
          'AND v.version_no = (SELECT MAX(version_no) FROM legal_content_versions WHERE article_id = a.article_id) '
          'JOIN legal_sources s ON s.source_id = COALESCE(v.source_id, i.source_id) '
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
          'LEFT JOIN legal_content_versions v ON v.article_id = a.article_id '
          'AND v.version_no = (SELECT MAX(version_no) FROM legal_content_versions WHERE article_id = a.article_id) '
          'JOIN legal_sources s ON s.source_id = COALESCE(v.source_id, i.source_id) '
          'WHERE ${clauses.join(' AND ')} '
          'ORDER BY i.year ASC, CAST(a.article_no AS INTEGER), a.article_no LIMIT ?',
          variables: [...vars, Variable.withInt(limit)],
        )
        .get();

    return rows.map((r) => _mapArticle(r.data)).toList();
  }

  /// المصدر وتاريخ المراجعة وحالة التحقق لكل مادة (FR-023).
  Future<Map<String, String>> provenance() async {
    final rows = await _db
        .customSelect('SELECT a.article_id, a.article_review_status, '
            's.official_title, s.publisher, s.source_url, v.reviewed_at '
            'FROM legal_articles a '
            'JOIN legal_instruments i ON i.instrument_id = a.instrument_id '
            'LEFT JOIN legal_content_versions v ON v.article_id = a.article_id '
          'AND v.version_no = (SELECT MAX(version_no) FROM legal_content_versions WHERE article_id = a.article_id) '
          'JOIN legal_sources s ON s.source_id = COALESCE(v.source_id, i.source_id) ')
        .get();
    return {
      for (final r in rows)
        r.read<String>('article_id'):
            'المصدر: ${r.read<String>('official_title')} (${r.read<String>('publisher')})\n'
            '${r.data['source_url'] == null ? '' : 'الرابط: ${r.data['source_url']}\n'}'
            'تاريخ المراجعة: ${_date(r.data['reviewed_at'] as String?)}\n'
            'حالة التحقق: ${LegalReviewStatus.fromCode(r.read<String>('article_review_status')).labelAr}'
    };
  }

  static String _date(String? iso) =>
      iso == null || iso.length < 10 ? 'لم تُراجع' : iso.substring(0, 10);

  /// استيراد نصوص مواد قانون واحد من حزمة JSON. تدخل كل المواد «غير مراجعة»
  /// مهما ورد في الملف، وتُتخطى أرقام المواد الموجودة مسبقاً دون تعديلها.
  Future<({int added, int skipped})> importPackage(List<int> bytes) async {
    _guard.require(AppPermission.documentImport);

    String text(Map<dynamic, dynamic> m, String key) {
      final v = m[key];
      return v == null ? '' : '$v'.trim();
    }

    String digits(String v) => v.replaceAllMapped(
        RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}');

    final Object? data;
    try {
      var raw = utf8.decode(bytes);
      if (raw.startsWith('\uFEFF')) raw = raw.substring(1);
      data = jsonDecode(raw);
    } on FormatException {
      throw const ValidationError('الملف ليس JSON صالحاً بترميز UTF-8.');
    }
    if (data is Map && data['packages'] is List) {
      var added = 0;
      var skipped = 0;
      for (final p in data['packages'] as List) {
        final r = await importPackage(utf8.encode(jsonEncode(p)));
        added += r.added;
        skipped += r.skipped;
      }
      return (added: added, skipped: skipped);
    }
    if (data is! Map || data['source'] is! Map || data['articles'] is! List) {
      throw const ValidationError('بنية الحزمة غير صحيحة.');
    }
    final source = data['source'] as Map;
    final instrumentId = text(data, 'instrument_id');
    final title = text(source, 'official_title');
    final publisher = text(source, 'publisher');
    if (title.isEmpty || publisher.isEmpty) {
      throw const ValidationError('عنوان المصدر والناشر مطلوبان.');
    }

    // التحقق من الملف كاملاً قبل أي كتابة.
    final articles = <Map<dynamic, dynamic>>[];
    for (final item in data['articles'] as List) {
      if (item is! Map || text(item, 'no').isEmpty || text(item, 'body').isEmpty) {
        throw ValidationError('المادة رقم ${articles.length + 1} في الملف ناقصة.');
      }
      articles.add(item);
    }
    if (articles.isEmpty) throw const ValidationError('لا توجد مواد في الملف.');

    final hash = (await Sha256().hash(bytes))
        .bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

    await seedCoreLawsCatalog();
    var added = 0;
    var skipped = 0;
    await _db.transaction(() async {
      final instrument = await _db.customSelect(
        'SELECT instrument_id FROM legal_instruments WHERE instrument_id = ?',
        variables: [Variable.withString(instrumentId)],
      ).getSingleOrNull();
      

      final sourceId = newUuidV4();
      await _db.customInsert(
        'INSERT INTO legal_sources(source_id, official_title, publisher, source_url, '
        'publication_date, retrieved_at, source_file_sha256) VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(sourceId),
          Variable.withString(title),
          Variable.withString(publisher),
          Variable<String>(text(source, 'source_url').isEmpty ? null : text(source, 'source_url')),
          Variable<String>(text(source, 'publication_date').isEmpty ? null : text(source, 'publication_date')),
          Variable.withString(nowUtcIso()),
          Variable.withString(hash),
        ],
      );

      if (instrument == null) {
        final info = data is Map ? data['instrument'] : null;
        if (info is! Map || text(info, 'title').isEmpty) {
          throw const ValidationError('معرّف القانون غير معروف.');
        }
        await _db.customInsert(
          'INSERT INTO legal_instruments(instrument_id, source_id, instrument_type, '
          'official_title, year, jurisdiction, status_note, created_at) '
          'VALUES (?,?,?,?,?,?,?,?)',
          variables: [
            Variable.withString(instrumentId),
            Variable.withString(sourceId),
            Variable.withString('statute'),
            Variable.withString(text(info, 'title')),
            Variable.withString(text(info, 'year')),
            Variable.withString('السودان'),
            Variable.withString('مستورد — تحقق من التعديلات'),
            Variable.withString(nowUtcIso()),
          ],
        );
      }

      for (final item in articles) {
        final no = digits(text(item, 'no'));
        final exists = await _db.customSelect(
          'SELECT article_id FROM legal_articles WHERE instrument_id = ? AND article_no = ?',
          variables: [Variable.withString(instrumentId), Variable.withString(no)],
        ).get();
        if (exists.isNotEmpty) {
          skipped++;
          continue;
        }
        await addArticle(
          instrumentId: instrumentId,
          sourceId: sourceId,
          articleNo: no,
          body: text(item, 'body'),
          heading: text(item, 'heading'),
          partTitle: text(item, 'part'),
          chapterTitle: text(item, 'chapter'),
          amended: item['amended'] == true,
          amendmentDetails: text(item, 'amendment_details'),
        );
        added++;
      }
    });
    return (added: added, skipped: skipped);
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
        // تاريخ المراجعة يُسجَّل فقط عند اعتماد مختص، ويُمسح عند تغيير الحالة.
        await _db.customUpdate(
          'UPDATE legal_content_versions SET reviewed_at = ? WHERE article_id = ?',
          variables: [
            Variable<String>(reviewStatus == LegalReviewStatus.reviewedBySpecialist ? nowUtcIso() : null),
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
