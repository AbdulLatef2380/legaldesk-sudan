/// تصنيفات قضايا الأحوال الشخصية (قابلة للتعديل وفق القسم 4.1 و4.2).
/// تنبيه مهم: قانون الأحوال الشخصية للمسلمين لسنة 1991 يمثل مرجعاً أساسياً في نطاق تطبيقه،
/// مع مراعاة اختلاف القواعد واجبة التطبيق بحسب الحالة القانونية والأطراف.
enum PersonalStatusSubCategory {
  marriageProof(
    'marriage_proof',
    'الزواج وإثباته',
    ['وثيقة/عقد الزواج أو إشهاد', 'إثبات هوية الزوجين', 'بيانات الشهود (إن وُجدت)', 'مستندات مساندة'],
  ),
  divorce(
    'divorce',
    'الطلاق',
    ['وثيقة الزواج', 'إشهاد أو مستند الطلاق (إن وُجد)', 'بيانات الأبناء (إن وُجدوا)', 'مراسلات أو محاضر'],
  ),
  alimonyMaintenance(
    'alimony_maintenance',
    'النفقة',
    ['إثبات العلاقة الأسرية/الأبناء', 'بيانات الدخل والمصروفات المتاحة', 'مستندات الدراسة أو العلاج', 'أحكام سابقة إن وُجدت'],
  ),
  custody(
    'custody',
    'الحضانة',
    ['شهادات ميلاد الأبناء', 'بيانات السكن والرعاية', 'مستندات تعليمية أو طبية', 'إفادات أو اتفاقات سابقة'],
  ),
  guardianship(
    'guardianship',
    'الولاية',
    ['إثبات القرابة/الصفة', 'شهادات الميلاد أو الوفاة', 'مستندات المال أو الشأن محل الولاية', 'قرارات سابقة'],
  ),
  lineagePaternity(
    'lineage_paternity',
    'النسب',
    ['وثيقة الزواج أو ما يتعلق بالواقعة', 'شهادات/إشعارات الميلاد', 'مستندات ثبوتية أو طبية', 'إفادات شهود'],
  ),
  inheritanceEstates(
    'inheritance_estates',
    'المواريث والتركات',
    ['شهادة الوفاة', 'حصر الورثة/الإعلام الشرعي (إن وُجد)', 'حصر الأعيان والديون', 'مستندات ملكية التركة'],
  ),
  wills(
    'wills',
    'الوصايا',
    ['نص الوصية أو مسودتها', 'بيانات الموصي والموصى له', 'مستندات المال محل الوصية', 'إشهادات مرفقة'],
  ),
  otherFamily(
    'other_family',
    'مسائل الأسرة الأخرى',
    ['ملخص المسألة', 'بيانات الأطراف', 'المستندات الثبوتية ذات الصلة', 'مراسلات سابقة'],
  );

  const PersonalStatusSubCategory(this.code, this.labelAr, this.suggestedDocs);
  final String code;
  final String labelAr;
  final List<String> suggestedDocs;

  static PersonalStatusSubCategory fromCode(String? code) =>
      PersonalStatusSubCategory.values.firstWhere(
        (c) => c.code == code,
        orElse: () => PersonalStatusSubCategory.otherFamily,
      );
}

/// إطار مرجعي غير حاسم؛ يحدد من قبل المختص بحسب الحالة القانونية والأطراف.
enum ApplicableRuleContext {
  unspecified(
    'unspecified',
    'غير محدد — يُراجع من مختص',
  ),
  muslimPersonalStatus1991(
    'muslim_personal_status_1991',
    'قانون الأحوال الشخصية للمسلمين لسنة 1991 (في نطاق تطبيقه)',
  ),
  otherApplicableRules(
    'other_applicable_rules',
    'قواعد أخرى واجبة التطبيق بحسب الحالة والأطراف',
  );

  const ApplicableRuleContext(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ApplicableRuleContext fromCode(String? code) =>
      ApplicableRuleContext.values.firstWhere(
        (c) => c.code == code,
        orElse: () => ApplicableRuleContext.unspecified,
      );
}

/// عرض سجل قضية الأحوال الشخصية.
class PersonalStatusRecordView {
  const PersonalStatusRecordView({
    required this.caseId,
    this.matterId,
    this.externalCaseNumber,
    required this.subCategory,
    required this.subject,
    required this.statusCode,
    required this.ruleContext,
    this.ruleNote,
    this.applicantName,
    this.respondentName,
    required this.createdAt,
  });

  final String caseId;
  final int? matterId;
  final String? externalCaseNumber;
  final PersonalStatusSubCategory subCategory;
  final String subject;
  final String statusCode;
  final ApplicableRuleContext ruleContext;
  final String? ruleNote;
  final String? applicantName;
  final String? respondentName;
  final String createdAt;
}
