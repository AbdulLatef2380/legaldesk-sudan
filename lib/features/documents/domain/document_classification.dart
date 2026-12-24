/// تصنيف مستقل للوثائق والمستندات — منفصل تماماً عن مجال القضية (`domain_code`).
/// يضمن ذلك أن الورقة الصادرة من جهة حكومية (شهادة/تصريح/قرار/إيصال)
/// يمكن ربطها كمستند إثبات في قضية مدنية أو جنائية أو عقارية أو أحوال شخصية
/// دون تحويل القضية تلقائياً إلى قضية إدارية أو حكومية.
enum DocumentClassification {
  general('general', 'وثيقة عامة'),
  governmentIssued('government_issued', 'وثيقة صادرة من جهة حكومية'),
  judicialOrder('judicial_order', 'حكم أو قرار أو محضر قضائي'),
  contractAgreement('contract_agreement', 'عقد أو اتفاقية'),
  financialReceipt('financial_receipt', 'إيصال أو مستند مالي'),
  medicalTechnicalReport('medical_technical_report', 'تقرير طبي أو فني'),
  privateCorrespondence('private_correspondence', 'مراسلة أو إخطار خاص'),
  evidenceMedia('evidence_media', 'دليل / صورة / تسجيل'),
  personalIdentity('personal_identity', 'إثبات هوية أو حالة شخصية');

  const DocumentClassification(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static DocumentClassification fromCode(String? code) =>
      DocumentClassification.values.firstWhere(
        (c) => c.code == code,
        orElse: () => DocumentClassification.general,
      );
}

/// دور الوثيقة عند ربطها بقضية أو ملف (مستقل عن جهة إصدار الوثيقة).
enum DocumentLinkRole {
  evidence('evidence', 'مستند إثبات'),
  attachment('attachment', 'مرفق'),
  challengedDecision('challenged_decision', 'قرار محل طعن'),
  contractBasis('contract_basis', 'سند تعاقدي'),
  reference('reference', 'مرجع');

  const DocumentLinkRole(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

class ClassifiedDocumentView {
  const ClassifiedDocumentView({
    required this.documentId,
    required this.safeName,
    required this.classification,
    this.source,
    required this.importedAt,
  });

  final String documentId;
  final String safeName;
  final DocumentClassification classification;
  final String? source;
  final String importedAt;
}
