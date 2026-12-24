/// تصنيفات المنازعات العقارية والسكنية.
/// قسم موضوعي مستقل داخل البرنامج لتنظيم ملفات الأراضي والعقارات والسكن،
/// وليس بالضرورة نوع محكمة مستقل؛ يُحدَّد الاختصاص القضائي من المختص حسب كل واقعة.
enum RealEstateSubCategory {
  landOwnership(
    'land_ownership',
    'ملكية الأراضي',
    ['شهادة بحث/ملكية', 'بيانات القطعة والمربع', 'سلسلة انتقال الملكية', 'إيصالات رسوم'],
  ),
  ownershipProof(
    'ownership_proof',
    'إثبات الملكية',
    ['عقد بيع أو هبة أو إرث', 'إفادات شهود', 'مستندات حيازة قديمة', 'شهادة بحث مبدئية'],
  ),
  boundariesAreas(
    'boundaries_areas',
    'النزاع حول الحدود والمساحات',
    ['خريطة مساحية/مخطط', 'تقرير مساحة فني', 'شهادة بحث بالمساحة', 'صور ميدانية'],
  ),
  propertySalePurchase(
    'property_sale_purchase',
    'بيع وشراء العقارات',
    ['عقد البيع الابتدائي/النهائي', 'إيصالات السداد أو التحويل', 'توكيلات ذات صلة', 'مراسلات الطرفين'],
  ),
  residentialCommercialLeases(
    'residential_commercial_leases',
    'الإيجارات السكنية والتجارية',
    ['عقد الإيجار', 'إيصالات الأجرة', 'إخطار إخلاء أو تجديد', 'توصيف حالة العين'],
  ),
  housingPossession(
    'housing_possession',
    'نزاعات السكن والحيازة',
    ['مستندات الحيازة/السكن', 'محاضر أو بلاغات سابقة', 'إيصالات خدمات ومرافق', 'صور موثقة'],
  ),
  saleContracts(
    'sale_contracts',
    'عقود البيع',
    ['أصل عقد البيع أو نسخته', 'ملاحق أو تعديلات العقد', 'إثبات تنفيذ الالتزامات', 'إخطارات التقصير'],
  ),
  landRegistrationDocs(
    'land_registration_docs',
    'مستندات تسجيل الأراضي',
    ['شهادة بحث حديثة', 'طلبات التسجيل وإيصالاتها', 'مستندات فك أو قيد رهن', 'قرارات إدارية ذات صلة'],
  );

  const RealEstateSubCategory(this.code, this.labelAr, this.suggestedDocs);
  final String code;
  final String labelAr;
  final List<String> suggestedDocs;

  static RealEstateSubCategory fromCode(String? code) =>
      RealEstateSubCategory.values.firstWhere(
        (c) => c.code == code,
        orElse: () => RealEstateSubCategory.landOwnership,
      );
}

/// عرض سجل المنازعة العقارية أو السكنية مع البيانات الوصفية للعقار.
class RealEstateRecordView {
  const RealEstateRecordView({
    required this.caseId,
    this.matterId,
    this.externalCaseNumber,
    required this.subCategory,
    required this.subject,
    required this.statusCode,
    this.plotNumber,
    this.blockSquare,
    this.areaText,
    this.registrationRef,
    this.firstPartyName,
    this.secondPartyName,
    required this.createdAt,
  });

  final String caseId;
  final int? matterId;
  final String? externalCaseNumber;
  final RealEstateSubCategory subCategory;
  final String subject;
  final String statusCode;
  final String? plotNumber;
  final String? blockSquare;
  final String? areaText;
  final String? registrationRef;
  final String? firstPartyName;
  final String? secondPartyName;
  final String createdAt;
}
