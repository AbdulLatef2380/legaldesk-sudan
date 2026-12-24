/// تصنيفات القضايا الإدارية والحكومية.
/// تنبيه معماري: لا يصح تصنيف كل ورقة صادرة من الحكومة باعتبارها قضية حكومية؛
/// فقد تكون الورقة مستند إثبات في قضية مدنية أو جنائية أو غيرها عبر تصنيف الوثائق المستقل.
enum AdministrativeSubCategory {
  administrativeDecisionAppeal(
    'administrative_decision_appeal',
    'الطعن في قرار إداري',
    ['نسخة القرار الإداري محل الطعن', 'إثبات تاريخ الإخطار/العلم', 'تظلم سابق ورد الجهة (إن وُجد)', 'المستندات المساندة'],
  ),
  publicServiceDisputes(
    'public_service_disputes',
    'المنازعات المتعلقة بالخدمة العامة',
    ['قرار التعيين أو النقل أو الفصل', 'كشوف الخدمة والمستحقات', 'مخاطبات إدارية', 'لوائح داخلية مرجعية'],
  ),
  governmentFinancialClaims(
    'government_financial_claims',
    'المطالبات المالية تجاه جهة حكومية',
    ['سند المطالبة أو الفواتير', 'إخطار رسمي بالمطالبة', 'أمر تكليف أو توريد', 'كشوف سداد جزئي (إن وُجدت)'],
  ),
  governmentContractsProcurement(
    'government_contracts_procurement',
    'العقود والمشتريات الحكومية',
    ['نسخة العقد/العطاء', 'خطاب الترسية', 'أوامر التغيير أو محاضر الاستلام', 'ضمانات ومراسلات'],
  ),
  licensingDisputes(
    'licensing_disputes',
    'النزاعات المتعلقة بالتراخيص',
    ['طلب الترخيص وإيصالاته', 'قرار المنح أو الرفض أو السحب', 'مراسلات الجهة المانحة', 'مستندات استيفاء الشروط'],
  );

  const AdministrativeSubCategory(this.code, this.labelAr, this.suggestedDocs);
  final String code;
  final String labelAr;
  final List<String> suggestedDocs;

  static AdministrativeSubCategory fromCode(String? code) =>
      AdministrativeSubCategory.values.firstWhere(
        (c) => c.code == code,
        orElse: () => AdministrativeSubCategory.administrativeDecisionAppeal,
      );
}

/// عرض سجل القضية الإدارية/الحكومية.
class AdministrativeCaseRecordView {
  const AdministrativeCaseRecordView({
    required this.caseId,
    this.matterId,
    this.externalCaseNumber,
    required this.subCategory,
    required this.subject,
    required this.statusCode,
    this.publicEntityName,
    this.decisionReference,
    this.applicantName,
    required this.createdAt,
  });

  final String caseId;
  final int? matterId;
  final String? externalCaseNumber;
  final AdministrativeSubCategory subCategory;
  final String subject;
  final String statusCode;
  final String? publicEntityName;
  final String? decisionReference;
  final String? applicantName;
  final String createdAt;
}
