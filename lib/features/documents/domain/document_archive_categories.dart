/// التصنيف التشغيلي الشامل لقسم المستندات والأوراق المدنية والحكومية (5.1).
/// هذه تصنيفات تشغيلية مقترحة وقابلة للتوسيع وليست قائمة قانونية حصرية.
library;

enum DocumentPrimaryCategory {
  personal(
    'personal',
    'الأوراق الشخصية',
    ['الهوية', 'الرقم الوطني', 'جواز السفر', 'الإقامة'],
  ),
  civil(
    'civil',
    'الأوراق المدنية',
    ['شهادة الميلاد', 'شهادة الوفاة', 'الحالة المدنية', 'إفادة مدنية'],
  ),
  family(
    'family',
    'الأوراق الأسرية',
    ['عقد الزواج', 'الطلاق', 'الحضانة', 'الوصايا', 'النسب'],
  ),
  realEstate(
    'real_estate',
    'الأوراق العقارية',
    ['شهادة الملكية/البحث', 'تسجيل الأراضي', 'عقود العقار', 'المخطط'],
  ),
  housing(
    'housing',
    'الأوراق السكنية',
    ['عقد الإيجار', 'إثبات السكن', 'عقود العقارات السكنية', 'فواتير المرافق'],
  ),
  government(
    'government',
    'الأوراق الحكومية',
    ['التراخيص', 'التصاريح', 'الخطابات الرسمية', 'القرارات الإدارية'],
  ),
  commercial(
    'commercial',
    'الأوراق التجارية',
    ['السجل التجاري', 'العقود التجارية', 'عقود الشراكة', 'مستندات التأسيس'],
  ),
  educational(
    'educational',
    'الأوراق التعليمية',
    ['الشهادات', 'الإفادات', 'التراخيص المهنية'],
  ),
  financial(
    'financial',
    'الأوراق المالية',
    ['الإيصالات', 'الفواتير', 'المستحقات', 'كشوف الحساب'],
  ),
  judicial(
    'judicial',
    'المستندات القضائية',
    ['الأحكام', 'العرائض', 'المحاضر', 'المذكرات', 'الأوامر القضائية'],
  ),
  criminal(
    'criminal',
    'المستندات الجنائية',
    ['البلاغات', 'التقارير', 'محاضر التحري', 'مستندات التحقيق'],
  );

  const DocumentPrimaryCategory(this.code, this.labelAr, this.examplesAr);
  final String code;
  final String labelAr;
  final List<String> examplesAr;

  static const String nonExclusiveDisclaimerAr =
      'تصنيفات تشغيلية مقترحة لتنظيم الأرشيف الرقمي وليست قائمة قانونية حصرية.';

  static DocumentPrimaryCategory fromCode(String code) =>
      DocumentPrimaryCategory.values.firstWhere(
        (e) => e.code == code,
        orElse: () => DocumentPrimaryCategory.government,
      );
}

/// بيانات وصفية غنية للمستند داخل الأرشيف الرقمي الشامل.
class DocumentArchiveMetadata {
  const DocumentArchiveMetadata({
    required this.documentId,
    required this.primaryCategory,
    required this.isOriginal,
    required this.updatedAt,
    this.subCategory,
    this.docNumber,
    this.issuingAuthority,
    this.holderName,
    this.issuedDate,
    this.expiryDate,
    this.propertyRef,
    this.letterSubject,
    this.amountMinor,
    this.currencyCode,
    this.courtRef,
    this.caseNumberRef,
    this.senderOrRecipient,
    this.extraFieldsJson,
    this.notes,
  });

  final String documentId;
  final DocumentPrimaryCategory primaryCategory;
  final String? subCategory;
  final String? docNumber;
  final String? issuingAuthority;
  final String? holderName;
  final String? issuedDate;
  final String? expiryDate;
  final String? propertyRef;
  final String? letterSubject;
  final int? amountMinor;
  final String? currencyCode;
  final String? courtRef;
  final String? caseNumberRef;
  final String? senderOrRecipient;
  final String? extraFieldsJson;
  final bool isOriginal;
  final String? notes;
  final String updatedAt;

  factory DocumentArchiveMetadata.fromRow(Map<String, Object?> r) =>
      DocumentArchiveMetadata(
        documentId: r['document_id']! as String,
        primaryCategory:
            DocumentPrimaryCategory.fromCode(r['primary_category']! as String),
        subCategory: r['sub_category'] as String?,
        docNumber: r['doc_number'] as String?,
        issuingAuthority: r['issuing_authority'] as String?,
        holderName: r['holder_name'] as String?,
        issuedDate: r['issued_date'] as String?,
        expiryDate: r['expiry_date'] as String?,
        propertyRef: r['property_ref'] as String?,
        letterSubject: r['letter_subject'] as String?,
        amountMinor: r['amount_minor'] as int?,
        currencyCode: r['currency_code'] as String?,
        courtRef: r['court_ref'] as String?,
        caseNumberRef: r['case_number_ref'] as String?,
        senderOrRecipient: r['sender_or_recipient'] as String?,
        extraFieldsJson: r['extra_fields_json'] as String?,
        isOriginal: (r['is_original'] as int? ?? 1) == 1,
        notes: r['notes'] as String?,
        updatedAt: r['updated_at']! as String,
      );
}

/// نتيجة بحث في الأرشيف الرقمي تجمع بيانات الملف والبيانات الوصفية.
class DocumentArchiveSearchEntry {
  const DocumentArchiveSearchEntry({
    required this.documentId,
    required this.originalName,
    required this.safeName,
    required this.mimeType,
    required this.sha256,
    required this.importedAt,
    required this.metadata,
  });

  final String documentId;
  final String originalName;
  final String safeName;
  final String mimeType;
  final String sha256;
  final String importedAt;
  final DocumentArchiveMetadata metadata;
}
