import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/legal_glossary_catalog.dart';
import '../domain/lessons_glossary_models.dart';

/// مستودع **7.4 الإجراءات والأدلة** و**7.5 الدروس القانونية والقاموس القانوني**.
/// يتيح ربط كل مصطلح قانوني بالقسم أو القانون أو المادة القانونية ذات الصلة.
class LessonsGlossaryRepository {
  LessonsGlossaryRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  /// تهيئة المصطلحات الـ 8 الأساسية في القاموس القانوني (مع ربطها بالقوانين/الأقسام حيثما وُجدت).
  Future<void> seedCoreGlossary() async {
    await _db.transaction(() async {
      final now = nowUtcIso();
      for (final term in CoreGlossaryTerm.catalog) {
        String? instrId;
        if (term.relatedInstrumentId != null) {
          final exists = await _db
              .customSelect(
                'SELECT instrument_id FROM legal_instruments WHERE instrument_id = ?',
                variables: [Variable.withString(term.relatedInstrumentId!)],
              )
              .getSingleOrNull();
          if (exists != null) instrId = term.relatedInstrumentId;
        }
        await _db.customInsert(
          'INSERT OR IGNORE INTO lessons_glossary('
          'entry_id, entry_kind, title_or_term, body_or_definition, language, '
          'review_status, related_instrument_id, related_section_ref, created_at'
          ") VALUES (?, 'glossary', ?, ?, 'ar', 'not_reviewed', ?, ?, ?)",
          variables: [
            Variable.withString(term.entryId),
            Variable.withString(term.term),
            Variable.withString(term.definitionAr),
            Variable<String>(instrId),
            Variable<String>(term.relatedSectionRef),
            Variable.withString(now),
          ],
        );
      }
    });
  }

  Future<KnowledgeEntryRecord> addEntry({
    required KnowledgeEntryKind kind,
    required String titleOrTerm,
    required String bodyOrDefinition,
    String language = 'ar',
    String? sourceId,
    String? relatedInstrumentId,
    String? relatedArticleId,
    String? relatedSectionRef,
    String reviewStatus = 'not_reviewed',
  }) async {
    _guard.require(AppPermission.documentImport);
    if (titleOrTerm.trim().isEmpty || bodyOrDefinition.trim().isEmpty) {
      throw const ValidationError('العنوان/المصطلح والمحتوى/التعريف مطلوبان.');
    }

    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO lessons_glossary('
        'entry_id, entry_kind, title_or_term, body_or_definition, language, '
        'source_id, review_status, related_instrument_id, related_article_id, '
        'related_section_ref, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(kind.code),
          Variable.withString(titleOrTerm.trim()),
          Variable.withString(bodyOrDefinition.trim()),
          Variable.withString(language.trim()),
          Variable<String>(sourceId?.trim()),
          Variable.withString(reviewStatus.trim()),
          Variable<String>(relatedInstrumentId?.trim()),
          Variable<String>(relatedArticleId?.trim()),
          Variable<String>(relatedSectionRef?.trim()),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'library.entry_add.${kind.code}',
        entityType: 'lessons_glossary',
        entityId: id,
        actorId: actorId,
      );
    });
    return getEntry(id);
  }

  /// ربط مصطلح قائم بقانون أو مادة قانونية أو قسم محدد.
  Future<KnowledgeEntryRecord> linkEntryReference({
    required String entryId,
    String? relatedInstrumentId,
    String? relatedArticleId,
    String? relatedSectionRef,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE lessons_glossary SET '
        'related_instrument_id = COALESCE(?, related_instrument_id), '
        'related_article_id = COALESCE(?, related_article_id), '
        'related_section_ref = COALESCE(?, related_section_ref) '
        'WHERE entry_id = ?',
        variables: [
          Variable<String>(relatedInstrumentId?.trim()),
          Variable<String>(relatedArticleId?.trim()),
          Variable<String>(relatedSectionRef?.trim()),
          Variable.withString(entryId),
        ],
      );
      await _db.logAudit(
        action: 'library.entry_link_ref',
        entityType: 'lessons_glossary',
        entityId: entryId,
        actorId: actorId,
      );
    });
    return getEntry(entryId);
  }

  Future<KnowledgeEntryRecord> getEntry(String entryId) async {
    final row = await _db
        .customSelect(
          'SELECT lg.*, s.official_title AS source_title, s.reviewed_at AS source_reviewed_at, '
          'i.official_title AS related_instrument_title, '
          'a.article_no AS related_article_no '
          'FROM lessons_glossary lg '
          'LEFT JOIN legal_sources s ON s.source_id = lg.source_id '
          'LEFT JOIN legal_instruments i ON i.instrument_id = lg.related_instrument_id '
          'LEFT JOIN legal_articles a ON a.article_id = lg.related_article_id '
          'WHERE lg.entry_id = ?',
          variables: [Variable.withString(entryId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('الإدخال المعرفي غير موجود.');
    return _mapRow(row.data);
  }

  Future<List<KnowledgeEntryRecord>> searchEntries({
    KnowledgeEntryKind? kind,
    String? language,
    String? relatedInstrumentId,
    String? queryText,
  }) async {
    final clauses = <String>['1=1'];
    final vars = <Variable<Object>>[];

    if (kind != null) {
      clauses.add('lg.entry_kind = ?');
      vars.add(Variable.withString(kind.code));
    }
    if (language != null && language.trim().isNotEmpty) {
      clauses.add('lg.language = ?');
      vars.add(Variable.withString(language.trim()));
    }
    if (relatedInstrumentId != null && relatedInstrumentId.trim().isNotEmpty) {
      clauses.add('lg.related_instrument_id = ?');
      vars.add(Variable.withString(relatedInstrumentId.trim()));
    }
    if (queryText != null && queryText.trim().isNotEmpty) {
      final like = '%${queryText.trim()}%';
      clauses.add('(lg.title_or_term LIKE ? OR lg.body_or_definition LIKE ?)');
      vars.addAll([Variable.withString(like), Variable.withString(like)]);
    }

    final rows = await _db
        .customSelect(
          'SELECT lg.*, s.official_title AS source_title, s.reviewed_at AS source_reviewed_at, '
          'i.official_title AS related_instrument_title, '
          'a.article_no AS related_article_no '
          'FROM lessons_glossary lg '
          'LEFT JOIN legal_sources s ON s.source_id = lg.source_id '
          'LEFT JOIN legal_instruments i ON i.instrument_id = lg.related_instrument_id '
          'LEFT JOIN legal_articles a ON a.article_id = lg.related_article_id '
          'WHERE ${clauses.join(' AND ')} '
          'ORDER BY lg.title_or_term ASC',
          variables: vars,
        )
        .get();
    return rows.map((r) => _mapRow(r.data)).toList();
  }

  Future<KnowledgeEntryRecord> updateReviewStatus({
    required String entryId,
    required String reviewStatus,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE lessons_glossary SET review_status = ? WHERE entry_id = ?',
        variables: [
          Variable.withString(reviewStatus.trim()),
          Variable.withString(entryId),
        ],
      );
      await _db.logAudit(
        action: 'library.entry_review',
        entityType: 'lessons_glossary',
        entityId: entryId,
        actorId: actorId,
        reason: reviewStatus,
      );
    });
    return getEntry(entryId);
  }

  KnowledgeEntryRecord _mapRow(Map<String, Object?> d) => KnowledgeEntryRecord(
        entryId: d['entry_id']! as String,
        kind: KnowledgeEntryKind.fromCode(d['entry_kind'] as String?),
        titleOrTerm: d['title_or_term']! as String,
        bodyOrDefinition: d['body_or_definition']! as String,
        language: (d['language'] as String?) ?? 'ar',
        reviewStatus: (d['review_status'] as String?) ?? 'not_reviewed',
        createdAt: d['created_at']! as String,
        sourceId: d['source_id'] as String?,
        sourceTitle: d['source_title'] as String?,
        sourceReviewedAt: d['source_reviewed_at'] as String?,
        relatedInstrumentId: d['related_instrument_id'] as String?,
        relatedInstrumentTitle: d['related_instrument_title'] as String?,
        relatedArticleId: d['related_article_id'] as String?,
        relatedArticleNo: d['related_article_no'] as String?,
        relatedSectionRef: d['related_section_ref'] as String?,
      );
}
