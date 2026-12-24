/// نماذج المكتبة القانونية والحكومية (القسم 12).
/// لا تدرج أي نصوص قانونية أو رسوم رسمية دون مصدر وتاريخ تحقق وحالة مراجعة.
class LegalSourceRecord {
  const LegalSourceRecord({
    required this.sourceId,
    required this.officialTitle,
    required this.publisher,
    this.sourceUrl,
    this.publicationDate,
    required this.retrievedAt,
    this.sourceFileSha256,
    this.consolidationStatus = 'unverified',
    this.legalReviewStatus = 'not_reviewed',
    this.reviewerNameOrRole,
    this.reviewedAt,
    this.notesAboutAmendments,
  });

  final String sourceId;
  final String officialTitle;
  final String publisher;
  final String? sourceUrl;
  final String? publicationDate;
  final String retrievedAt;
  final String? sourceFileSha256;
  final String consolidationStatus; // official | partial | unverified
  final String legalReviewStatus; // not_reviewed | reviewed | needs_update
  final String? reviewerNameOrRole;
  final String? reviewedAt;
  final String? notesAboutAmendments;
}

class LegalArticleRecord {
  const LegalArticleRecord({
    required this.articleId,
    required this.instrumentId,
    required this.articleNo,
    this.heading,
    required this.body,
    required this.amendedFlag,
    this.effectiveNote,
  });

  final String articleId;
  final String instrumentId;
  final String articleNo;
  final String? heading;
  final String body;
  final bool amendedFlag;
  final String? effectiveNote;

  static LegalArticleRecord fromRow(Map<String, Object?> r) =>
      LegalArticleRecord(
        articleId: r['article_id']! as String,
        instrumentId: r['instrument_id']! as String,
        articleNo: r['article_no']! as String,
        heading: r['heading'] as String?,
        body: r['body']! as String,
        amendedFlag: (r['amended_flag'] as int? ?? 0) == 1,
        effectiveNote: r['effective_note'] as String?,
      );
}

class GovernmentGuideRecord {
  const GovernmentGuideRecord({
    required this.guideId,
    required this.agency,
    required this.serviceName,
    required this.stepsJson,
    required this.requiredDocsJson,
    this.feesNote,
    this.lastVerifiedAt,
    this.sourceId,
    this.verificationStatus = 'unverified',
  });

  static const String unverifiedNotice =
      'معلومة مرجعية غير مؤكدة — يرجى التحقق من الجهة المختصة';

  final String guideId;
  final String agency;
  final String serviceName;
  final String stepsJson;
  final String requiredDocsJson;
  final String? feesNote;
  final String? lastVerifiedAt;
  final String? sourceId;
  final String verificationStatus; // verified | unverified | needs_update

  String get displayWarning =>
      verificationStatus == 'verified' && sourceId != null && lastVerifiedAt != null
          ? ''
          : unverifiedNotice;

  static GovernmentGuideRecord fromRow(Map<String, Object?> r) =>
      GovernmentGuideRecord(
        guideId: r['guide_id']! as String,
        agency: r['agency']! as String,
        serviceName: r['service_name']! as String,
        stepsJson: r['steps_json']! as String,
        requiredDocsJson: r['required_docs_json']! as String,
        feesNote: r['fees_note'] as String?,
        lastVerifiedAt: r['last_verified_at'] as String?,
        sourceId: r['source_id'] as String?,
        verificationStatus:
            (r['verification_status'] as String?) ?? 'unverified',
      );
}
