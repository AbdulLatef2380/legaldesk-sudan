/// أنواع الإدخالات المعرفية في **7.4 الإجراءات والأدلة** و**7.5 الدروس القانونية والقاموس القانوني**.
enum KnowledgeEntryKind {
  procedureGuide('procedure_guide', 'إجراءات وأدلة'),
  lesson('lesson', 'درس قانوني'),
  glossary('glossary', 'مصطلح / تعريف');

  const KnowledgeEntryKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static KnowledgeEntryKind fromCode(String? code) =>
      KnowledgeEntryKind.values.firstWhere(
        (e) => e.code == code,
        orElse: () => KnowledgeEntryKind.lesson,
      );
}

/// سجل معرفي مستقل (إجراء/دليل، أو درس قانوني، أو مصطلح قانوني مرتبط بقانون أو مادة أو قسم).
class KnowledgeEntryRecord {
  const KnowledgeEntryRecord({
    required this.entryId,
    required this.kind,
    required this.titleOrTerm,
    required this.bodyOrDefinition,
    required this.language,
    required this.reviewStatus,
    required this.createdAt,
    this.sourceId,
    this.sourceTitle,
    this.sourceReviewedAt,
    this.relatedInstrumentId,
    this.relatedInstrumentTitle,
    this.relatedArticleId,
    this.relatedArticleNo,
    this.relatedSectionRef,
  });

  final String entryId;
  final KnowledgeEntryKind kind;
  final String titleOrTerm;
  final String bodyOrDefinition;
  final String language; // ar | en
  final String reviewStatus; // not_reviewed | under_review | reviewed_by_specialist
  final String createdAt;
  final String? sourceId;
  final String? sourceTitle;
  final String? sourceReviewedAt;

  /// الربط المرجعي بالقانون أو المادة القانونية أو القسم داخل التطبيق (قسم 7.5).
  final String? relatedInstrumentId;
  final String? relatedInstrumentTitle;
  final String? relatedArticleId;
  final String? relatedArticleNo;
  final String? relatedSectionRef;
}
