/// تصنيفات القضايا المدنية الفرعية (قابلة للتعديل وفق القسم 4.1 و4.2).
/// لا تحدد هذه القائمة وحدها المحكمة المختصة؛ تُراجع دائماً من مختص.
enum CivilSubCategory {
  financialClaims(
    'financial_claims',
    'المطالبات المالية والديون',
    ['سند دين/إقرار', 'كشف حساب', 'إيصالات تحويل/سداد', 'إنذار سابق'],
  ),
  contracts(
    'contracts',
    'العقود والاتفاقيات',
    ['أصل العقد أو نسخته', 'المراسلات والإخطارات', 'ما يثبت الإخلال', 'فواتير/ملاحق'],
  ),
  realEstate(
    'real_estate',
    'المنازعات العقارية والأراضي',
    ['شهادة بحث/ملكية', 'عقد بيع أو حيازة', 'مخطط/بيانات القطعة والمربع', 'إيصالات'],
  ),
  leases(
    'leases',
    'الإيجارات والعقارات السكنية',
    ['عقد الإيجار', 'إيصالات سداد الإيجار', 'إخطار إخلاء أو تجديد', 'صور حالة العقار'],
  ),
  damagesCompensation(
    'damages_compensation',
    'التعويضات والأضرار',
    ['تقرير فني/خبرة', 'محضر أو إفادة', 'فواتير إصلاح أو علاج', 'صور موثقة'],
  ),
  laborDisputes(
    'labor_disputes',
    'نزاعات العمل والحقوق العمالية',
    ['عقد العمل/خطاب التعيين', 'كشوف الرواتب', 'خطاب الفصل/الإنذار', 'لوائح داخلية'],
  ),
  commercialCorporate(
    'commercial_corporate',
    'المنازعات التجارية والشركات',
    ['السجل التجاري/عقد التأسيس', 'اتفاقية شراكة أو توريد', 'فواتير وكشوف', 'محاضر اجتماعات'],
  );

  const CivilSubCategory(this.code, this.labelAr, this.suggestedDocs);
  final String code;
  final String labelAr;
  final List<String> suggestedDocs;

  static CivilSubCategory fromCode(String? code) =>
      CivilSubCategory.values.firstWhere(
        (c) => c.code == code,
        orElse: () => CivilSubCategory.financialClaims,
      );
}

/// أمثلة عملية للبدء السريع بإنشاء مسودة قضية مدنية.
class CivilCaseExample {
  const CivilCaseExample({
    required this.subCategory,
    required this.title,
    required this.defaultSubject,
    required this.claimantLabel,
    required this.defendantLabel,
  });

  final CivilSubCategory subCategory;
  final String title;
  final String defaultSubject;
  final String claimantLabel;
  final String defendantLabel;
}

const List<CivilCaseExample> kCivilCaseExamples = [
  CivilCaseExample(
    subCategory: CivilSubCategory.financialClaims,
    title: 'شخص يطالب شخصاً آخر بمبلغ مالي',
    defaultSubject: 'مطالبة بمبلغ مالي/دين (مسودة)',
    claimantLabel: 'الدائن (مدعٍ)',
    defendantLabel: 'المدين (مدعى عليه)',
  ),
  CivilCaseExample(
    subCategory: CivilSubCategory.realEstate,
    title: 'نزاع حول ملكية منزل',
    defaultSubject: 'نزاع ملكية عقار سكني (مسودة)',
    claimantLabel: 'طالب إثبات الملكية (مدعٍ)',
    defendantLabel: 'الطرف المقابل (مدعى عليه)',
  ),
  CivilCaseExample(
    subCategory: CivilSubCategory.contracts,
    title: 'إخلال أحد الأطراف بعقد',
    defaultSubject: 'مطالبة ناشئة عن إخلال بعقد (مسودة)',
    claimantLabel: 'الطرف المتضرر (مدعٍ)',
    defendantLabel: 'الطرف المخل (مدعى عليه)',
  ),
  CivilCaseExample(
    subCategory: CivilSubCategory.leases,
    title: 'خلاف حول إيجار عقار',
    defaultSubject: 'نزاع إيجار عقار (مسودة)',
    claimantLabel: 'المؤجر/المستأجر (مدعٍ)',
    defendantLabel: 'الطرف المقابل (مدعى عليه)',
  ),
  CivilCaseExample(
    subCategory: CivilSubCategory.damagesCompensation,
    title: 'مطالبة بالتعويض عن ضرر',
    defaultSubject: 'مطالبة بتعويض عن ضرر (مسودة)',
    claimantLabel: 'المتضرر (مدعٍ)',
    defendantLabel: 'المسؤول المدعى عليه',
  ),
];

/// بيانات وصفية تفصيلية للدعوى المدنية (تخزن منظمة داخل حقل notes بصيغة JSON).
class CivilCaseRecordView {
  const CivilCaseRecordView({
    required this.caseId,
    this.matterId,
    this.externalCaseNumber,
    required this.subCategory,
    required this.subject,
    required this.statusCode,
    this.claimAmount,
    this.currency = 'SDG',
    this.referenceNo,
    this.claimantName,
    this.defendantName,
    required this.createdAt,
  });

  final String caseId;
  final int? matterId;
  final String? externalCaseNumber;
  final CivilSubCategory subCategory;
  final String subject;
  final String statusCode;
  final String? claimAmount;
  final String currency;
  final String? referenceNo;
  final String? claimantName;
  final String? defendantName;
  final String createdAt;
}
