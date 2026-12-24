/// الأقسام الخمسة للمكتبة القانونية والحكومية السودانية (قسم معرفي مستقل لا يختلط بملفات المستخدم).
enum KnowledgeLibrarySection {
  sudanLaws('sudan_laws', 'القوانين السودانية'),
  governmentItems('government_items', 'البنود الحكومية'),
  proceduresAndGuides('procedures', 'الإجراءات والأدلة'),
  legalLessons('lessons', 'الدروس القانونية'),
  glossary('glossary', 'المصطلحات والتعريفات');

  const KnowledgeLibrarySection(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// حالة المراجعة القانونية للنص التشريعي.
enum LegalReviewStatus {
  notReviewed('not_reviewed', 'غير مراجع'),
  underReview('under_review', 'قيد المراجعة'),
  reviewedBySpecialist('reviewed_by_specialist', 'مراجع من مختص سوداني'),
  needsAmendmentCheck('needs_amendment_check', 'يتطلب التحقق من التعديلات');

  const LegalReviewStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static LegalReviewStatus fromCode(String? code) =>
      LegalReviewStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => LegalReviewStatus.notReviewed,
      );
}

/// تعريف مرجعي مبدئي لأحد القوانين السودانية السبعة الأساسية (فهرس فقط دون اختلاق نصوص مواد).
class CoreSudanLawSpec {
  const CoreSudanLawSpec({
    required this.instrumentId,
    required this.officialTitle,
    required this.year,
    required this.domainAr,
  });

  final String instrumentId;
  final String officialTitle;
  final String year;
  final String domainAr;

  /// القائمة المبدئية المعتمدة في قسم 7.1 (لا تُعد تجميعاً كاملاً للتعديلات النافذة).
  static const List<CoreSudanLawSpec> catalog = [
    CoreSudanLawSpec(
      instrumentId: 'sd_civil_procedure_1983',
      officialTitle: 'قانون الإجراءات المدنية لسنة 1983',
      year: '1983',
      domainAr: 'الدعاوى والإجراءات المدنية',
    ),
    CoreSudanLawSpec(
      instrumentId: 'sd_criminal_procedure_1991',
      officialTitle: 'قانون الإجراءات الجنائية لسنة 1991',
      year: '1991',
      domainAr: 'البلاغ والتحري والمحاكمة',
    ),
    CoreSudanLawSpec(
      instrumentId: 'sd_evidence_1994',
      officialTitle: 'قانون الإثبات لسنة 1994',
      year: '1994',
      domainAr: 'البينات والمستندات والشهود',
    ),
    CoreSudanLawSpec(
      instrumentId: 'sd_criminal_act_1991',
      officialTitle: 'القانون الجنائي لسنة 1991',
      year: '1991',
      domainAr: 'الأحكام المتعلقة بالجرائم',
    ),
    CoreSudanLawSpec(
      instrumentId: 'sd_civil_transactions_1984',
      officialTitle: 'قانون المعاملات المدنية لسنة 1984',
      year: '1984',
      domainAr: 'الحقوق والالتزامات والمعاملات',
    ),
    CoreSudanLawSpec(
      instrumentId: 'sd_muslim_personal_status_1991',
      officialTitle: 'قانون الأحوال الشخصية للمسلمين لسنة 1991',
      year: '1991',
      domainAr: 'مسائل الأسرة والأحوال الشخصية',
    ),
    CoreSudanLawSpec(
      instrumentId: 'sd_advocates_1983',
      officialTitle: 'قانون المحاماة لسنة 1983',
      year: '1983',
      domainAr: 'مهنة المحاماة وواجبات المحامي',
    ),
  ];

  static const String reviewDisclaimerAr =
      'تنبيه: لا تُعامل النصوص المنشورة باعتبارها بالضرورة تجميعاً كاملاً لكل التعديلات النافذة؛ يجب مراجعة التعديلات والتشريعات ذات الصلة من مختص قانوني سوداني قبل اعتماد المكتبة.';
}

/// سجل مادة قانونية كاملة بالحقول الـ 10 المطلوبة في قسم 7.1:
/// 1) اسم القانون. 2) سنة الإصدار. 3) رقم المادة. 4) نص المادة. 5) الباب والفصل.
/// 6) المصدر. 7) تاريخ إدخال النص. 8) حالة المراجعة القانونية.
/// 9) بيانات التعديل إن وجدت. 10) ملاحظات المحامي أو الباحث.
class LegalArticleRecord {
  const LegalArticleRecord({
    required this.articleId,
    required this.instrumentId,
    required this.lawTitle,
    required this.year,
    required this.articleNo,
    required this.body,
    required this.sourceTitle,
    required this.insertedAt,
    required this.reviewStatus,
    this.heading,
    this.partTitle,
    this.chapterTitle,
    this.amended = false,
    this.amendmentDetails,
    this.researcherNotes,
  });

  final String articleId;
  final String instrumentId;
  final String lawTitle; // 1) اسم القانون
  final String? year; // 2) سنة الإصدار
  final String articleNo; // 3) رقم المادة
  final String body; // 4) نص المادة
  final String? heading;
  final String? partTitle; // 5) الباب
  final String? chapterTitle; // 5) الفصل
  final String sourceTitle; // 6) المصدر
  final String insertedAt; // 7) تاريخ إدخال النص
  final LegalReviewStatus reviewStatus; // 8) حالة المراجعة القانونية
  final bool amended; // 9) هل عُدِّلت المادة
  final String? amendmentDetails; // 9) بيانات التعديل
  final String? researcherNotes; // 10) ملاحظات المحامي أو الباحث
}
