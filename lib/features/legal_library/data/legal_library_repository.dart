import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../domain/models.dart';

/// مستودع المكتبة القانونية والمعاملات الحكومية المحلية (المرحلة 5 / FR-023, FR-024).
class LegalLibraryRepository {
  LegalLibraryRepository(this._db, {this.actorId = 'local'});

  final VaultDb _db;
  final String actorId;

  Future<String> registerSource({
    required String officialTitle,
    required String publisher,
    String? sourceUrl,
    String? publicationDate,
    String? sourceFileSha256,
    String consolidationStatus = 'unverified',
    String legalReviewStatus = 'not_reviewed',
    String? reviewerNameOrRole,
    String? reviewedAt,
    String? notesAboutAmendments,
  }) async {
    if (officialTitle.trim().isEmpty || publisher.trim().isEmpty) {
      throw const ValidationError('عنوان المصدر والناشر مطلوبان.');
    }
    final id = newUuidV4();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO legal_sources(source_id, official_title, publisher, source_url, '
        'publication_date, retrieved_at, source_file_sha256, consolidation_status, '
        'legal_review_status, reviewer_name_or_role, reviewed_at, notes_about_amendments) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(officialTitle.trim()),
          Variable.withString(publisher.trim()),
          Variable<String>(sourceUrl?.trim()),
          Variable<String>(publicationDate),
          Variable.withString(nowUtcIso()),
          Variable<String>(sourceFileSha256),
          Variable.withString(consolidationStatus),
          Variable.withString(legalReviewStatus),
          Variable<String>(reviewerNameOrRole?.trim()),
          Variable<String>(reviewedAt),
          Variable<String>(notesAboutAmendments?.trim()),
        ],
      );
      await _db.logAudit(
        action: 'legal_source.register',
        entityType: 'legal_source',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  Future<String> addInstrument({
    required String sourceId,
    required String instrumentType,
    required String officialTitle,
    String? year,
    String? jurisdiction,
    String? statusNote,
  }) async {
    final id = newUuidV4();
    await _db.customInsert(
      'INSERT INTO legal_instruments(instrument_id, source_id, instrument_type, '
      'official_title, year, jurisdiction, status_note, created_at) '
      'VALUES (?,?,?,?,?,?,?,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(sourceId),
        Variable.withString(instrumentType.trim()),
        Variable.withString(officialTitle.trim()),
        Variable<String>(year),
        Variable<String>(jurisdiction),
        Variable<String>(statusNote),
        Variable.withString(nowUtcIso()),
      ],
    );
    return id;
  }

  Future<String> addArticle({
    required String instrumentId,
    required String articleNo,
    String? heading,
    required String body,
    bool amendedFlag = false,
    String? effectiveNote,
  }) async {
    final id = newUuidV4();
    await _db.customInsert(
      'INSERT INTO legal_articles(article_id, instrument_id, article_no, heading, '
      'body, amended_flag, effective_note, created_at) VALUES (?,?,?,?,?,?,?,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(instrumentId),
        Variable.withString(articleNo.trim()),
        Variable<String>(heading?.trim()),
        Variable.withString(body),
        Variable.withInt(amendedFlag ? 1 : 0),
        Variable<String>(effectiveNote),
        Variable.withString(nowUtcIso()),
      ],
    );
    return id;
  }

  Future<List<LegalArticleRecord>> searchArticles(String query) async {
    final q = '%${query.trim()}%';
    final rows = await _db
        .customSelect(
          'SELECT * FROM legal_articles WHERE body LIKE ? OR heading LIKE ? OR article_no LIKE ? '
          'ORDER BY article_no ASC',
          variables: [
            Variable.withString(q),
            Variable.withString(q),
            Variable.withString(q),
          ],
        )
        .get();
    return rows.map((r) => LegalArticleRecord.fromRow(r.data)).toList();
  }

  Future<String> addGovernmentGuide({
    required String agency,
    required String serviceName,
    required List<String> steps,
    required List<String> requiredDocs,
    String? feesNote,
    String? lastVerifiedAt,
    String? sourceId,
    String verificationStatus = 'unverified',
  }) async {
    final id = newUuidV4();
    final effectiveStatus =
        (sourceId == null || lastVerifiedAt == null) ? 'unverified' : verificationStatus;
    await _db.customInsert(
      'INSERT INTO government_guides(guide_id, agency, service_name, steps_json, '
      'required_docs_json, fees_note, last_verified_at, source_id, verification_status, created_at) '
      'VALUES (?,?,?,?,?,?,?,?,?,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(agency.trim()),
        Variable.withString(serviceName.trim()),
        Variable.withString(jsonEncode(steps)),
        Variable.withString(jsonEncode(requiredDocs)),
        Variable<String>(feesNote?.trim()),
        Variable<String>(lastVerifiedAt),
        Variable<String>(sourceId),
        Variable.withString(effectiveStatus),
        Variable.withString(nowUtcIso()),
      ],
    );
    return id;
  }

  Future<List<GovernmentGuideRecord>> listGovernmentGuides({
    String query = '',
  }) async {
    final q = query.trim();
    final rows = q.isEmpty
        ? await _db
            .customSelect('SELECT * FROM government_guides ORDER BY agency ASC')
            .get()
        : await _db
            .customSelect(
              'SELECT * FROM government_guides WHERE agency LIKE ? OR service_name LIKE ? '
              'ORDER BY agency ASC',
              variables: [
                Variable.withString('%$q%'),
                Variable.withString('%$q%'),
              ],
            )
            .get();
    return rows.map((r) => GovernmentGuideRecord.fromRow(r.data)).toList();
  }

  Future<String> addGlossaryOrLesson({
    required String entryKind, // lesson | glossary
    required String titleOrTerm,
    required String bodyOrDefinition,
    String language = 'ar',
    String? sourceId,
    String reviewStatus = 'not_reviewed',
  }) async {
    final id = newUuidV4();
    await _db.customInsert(
      'INSERT INTO lessons_glossary(entry_id, entry_kind, title_or_term, '
      'body_or_definition, language, source_id, review_status, created_at) '
      'VALUES (?,?,?,?,?,?,?,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(entryKind),
        Variable.withString(titleOrTerm.trim()),
        Variable.withString(bodyOrDefinition.trim()),
        Variable.withString(language),
        Variable<String>(sourceId),
        Variable.withString(reviewStatus),
        Variable.withString(nowUtcIso()),
      ],
    );
    return id;
  }
}
