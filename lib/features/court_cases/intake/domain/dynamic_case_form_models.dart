import '../../../../core/security/app_error.dart';

enum IntakeMatterType {
  litigation('litigation', 'ملف قضية/تقاضي', 'Litigation File'),
  execution('execution', 'ملف تنفيذ', 'Execution File'),
  administrative('administrative', 'تظلم/ملف إداري', 'Administrative File'),
  arbitration('arbitration', 'تحكيم أو تسوية', 'Arbitration / Settlement');

  const IntakeMatterType(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

enum IntakeCaseType {
  civil('civil', 'قضية مدنية', 'Civil Case'),
  criminal('criminal', 'قضية جنائية', 'Criminal Case'),
  personalStatus('personal_status', 'أحوال شخصية', 'Personal Status'),
  realEstate('real_estate', 'عقارية / أراضٍ', 'Real Estate / Land'),
  administrative('administrative', 'قضية إدارية', 'Administrative Case'),
  commercial('commercial', 'قضية تجارية', 'Commercial Case');

  const IntakeCaseType(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  bool get isCriminal => this == IntakeCaseType.criminal;
}

enum IntakeStage {
  firstInstance('first_instance', 'درجة أولى / ابتدائي', 'First Instance'),
  appeal('appeal', 'استئناف', 'Appeal'),
  cassation('cassation', 'طعن / نقض', 'Cassation'),
  execution('execution', 'تنفيذ', 'Execution');

  const IntakeStage(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

enum DynamicFieldInputType { text, number, date, dropdown, multiline }

class DynamicFieldDescriptor {
  const DynamicFieldDescriptor({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    this.inputType = DynamicFieldInputType.text,
    this.required = false,
    this.optionsAr = const [],
  });

  final String key;
  final String labelAr;
  final String labelEn;
  final DynamicFieldInputType inputType;
  final bool required;
  final List<String> optionsAr;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

/// مولّد الحقول الديناميكية: يعرض فقط الحقول الخاصة بنوع الدعوى والمرحلة المختارة.
class DynamicCaseFormSchemaResolver {
  const DynamicCaseFormSchemaResolver._();

  static List<DynamicFieldDescriptor> conditionalFieldsFor({
    required IntakeCaseType caseType,
    required IntakeStage stage,
  }) {
    final fields = <DynamicFieldDescriptor>[];

    switch (caseType) {
      case IntakeCaseType.civil:
      case IntakeCaseType.commercial:
        fields.addAll(const [
          DynamicFieldDescriptor(
            key: 'claim_amount',
            labelAr: 'قيمة المطالبة المالية',
            labelEn: 'Claim Amount',
            inputType: DynamicFieldInputType.number,
          ),
          DynamicFieldDescriptor(
            key: 'currency_code',
            labelAr: 'العملة',
            labelEn: 'Currency',
            inputType: DynamicFieldInputType.dropdown,
            optionsAr: ['SDG', 'USD', 'SAR', 'AED', 'EGP'],
          ),
          DynamicFieldDescriptor(
            key: 'mediation_attempted',
            labelAr: 'هل سبقت محاولة صلح أو وساطة؟',
            labelEn: 'Prior Mediation Attempted?',
            inputType: DynamicFieldInputType.dropdown,
            optionsAr: ['نعم', 'لا', 'غير معروف'],
          ),
        ]);
        break;

      case IntakeCaseType.criminal:
        fields.addAll(const [
          DynamicFieldDescriptor(
            key: 'police_report_no',
            labelAr: 'رقم البلاغ / يومية التحري',
            labelEn: 'Police Report Number',
            required: true,
          ),
          DynamicFieldDescriptor(
            key: 'police_station',
            labelAr: 'قسم الشرطة',
            labelEn: 'Police Station',
          ),
          DynamicFieldDescriptor(
            key: 'charge_articles',
            labelAr: 'التهمة والمواد القانونية',
            labelEn: 'Charges / Legal Articles',
          ),
          DynamicFieldDescriptor(
            key: 'accused_custody_status',
            labelAr: 'حالة المتهم',
            labelEn: 'Accused Status',
            inputType: DynamicFieldInputType.dropdown,
            optionsAr: ['موقوف', 'مفرج عنه بضمان', 'هارب', 'حضور طوعي'],
          ),
        ]);
        break;

      case IntakeCaseType.personalStatus:
        fields.addAll(const [
          DynamicFieldDescriptor(
            key: 'family_dispute_type',
            labelAr: 'نوع النزاع الأسري',
            labelEn: 'Family Dispute Type',
            inputType: DynamicFieldInputType.dropdown,
            optionsAr: ['طلاق / خلع', 'نفقة', 'حضانة', 'ميراث', 'إثبات نسب', 'أخرى'],
          ),
          DynamicFieldDescriptor(
            key: 'minor_children_count',
            labelAr: 'عدد الأبناء القُصّر',
            labelEn: 'Minor Children Count',
            inputType: DynamicFieldInputType.number,
          ),
          DynamicFieldDescriptor(
            key: 'marriage_contract_no',
            labelAr: 'رقم قسيمة الزواج (إن وجد)',
            labelEn: 'Marriage Contract No.',
          ),
        ]);
        break;

      case IntakeCaseType.realEstate:
        fields.addAll(const [
          DynamicFieldDescriptor(
            key: 'plot_number',
            labelAr: 'رقم القطعة / المربع',
            labelEn: 'Plot / Block Number',
            required: true,
          ),
          DynamicFieldDescriptor(
            key: 'title_deed_no',
            labelAr: 'رقم شهادة البحث / السجل العقاري',
            labelEn: 'Title Deed / Search Certificate No.',
          ),
          DynamicFieldDescriptor(
            key: 'property_dispute_type',
            labelAr: 'طبيعة النزاع العقاري',
            labelEn: 'Property Dispute Type',
            inputType: DynamicFieldInputType.dropdown,
            optionsAr: ['ملكية', 'إيجار / إخلاء', 'قسمة', 'حدود', 'رهن'],
          ),
        ]);
        break;

      case IntakeCaseType.administrative:
        fields.addAll(const [
          DynamicFieldDescriptor(
            key: 'administrative_body',
            labelAr: 'الجهة الإدارية المطعون ضدها',
            labelEn: 'Administrative Authority',
            required: true,
          ),
          DynamicFieldDescriptor(
            key: 'admin_decision_no',
            labelAr: 'رقم القرار الإداري',
            labelEn: 'Decision Number',
          ),
          DynamicFieldDescriptor(
            key: 'grievance_date',
            labelAr: 'تاريخ التظلم الإداري',
            labelEn: 'Grievance Date',
            inputType: DynamicFieldInputType.date,
          ),
        ]);
        break;
    }

    // حقول خاصة بالمرحلة الإجرائية (تظهر فقط عند الحاجة).
    if (stage == IntakeStage.appeal || stage == IntakeStage.cassation) {
      fields.addAll(const [
        DynamicFieldDescriptor(
          key: 'appealed_judgment_no',
          labelAr: 'رقم الحكم المطعون فيه',
          labelEn: 'Appealed Judgment No.',
          required: true,
        ),
        DynamicFieldDescriptor(
          key: 'lower_court_name',
          labelAr: 'المحكمة مصدرة الحكم',
          labelEn: 'Lower Court Name',
        ),
        DynamicFieldDescriptor(
          key: 'appealed_judgment_date',
          labelAr: 'تاريخ الحكم المطعون فيه',
          labelEn: 'Appealed Judgment Date',
          inputType: DynamicFieldInputType.date,
        ),
      ]);
    } else if (stage == IntakeStage.execution) {
      fields.addAll(const [
        DynamicFieldDescriptor(
          key: 'execution_writ_no',
          labelAr: 'رقم السند التنفيذي / ملف التنفيذ',
          labelEn: 'Execution Writ No.',
          required: true,
        ),
        DynamicFieldDescriptor(
          key: 'execution_amount',
          labelAr: 'المبلغ المحكوم به للتنفيذ',
          labelEn: 'Execution Amount',
          inputType: DynamicFieldInputType.number,
        ),
      ]);
    }

    return fields;
  }
}

/// نموذج مسودة إضافة قضية جديدة (يجمع الحقول الأساسية الـ 15 والحقول الديناميكية).
class NewCaseIntakeDraft {
  const NewCaseIntakeDraft({
    required this.matterType,
    required this.caseType,
    this.stage = IntakeStage.firstInstance,
    this.matterId,
    this.caseNumber,
    this.courtId,
    required this.courtName,
    this.stateName = '',
    this.localityName = '',
    required this.filingDate,
    required this.claimantOrComplainant,
    required this.defendantOrAccused,
    this.lawyerOrAgent = '',
    this.judgeOrCircuit = '',
    required this.subject,
    this.reliefSought = '',
    this.attachedDocumentIds = const [],
    this.notes = '',
    this.followUpDate,
    this.dynamicFields = const {},
  });

  final IntakeMatterType matterType; // 1. نوع الملف
  final IntakeCaseType caseType; // 2. نوع القضية
  final IntakeStage stage;
  final int? matterId;
  final String? caseNumber; // 3. رقم القضية إن وجد
  final String? courtId;
  final String courtName; // 4. المحكمة
  final String stateName; // 5. الولاية
  final String localityName; // 5. المحلية
  final String filingDate; // 6. تاريخ القيد
  final String claimantOrComplainant; // 7. المدعي أو الشاكي
  final String defendantOrAccused; // 8. المدعى عليه أو المتهم
  final String lawyerOrAgent; // 9. المحامي أو الوكيل
  final String judgeOrCircuit; // 10. القاضي أو الدائرة عند الاختصاص
  final String subject; // 11. موضوع القضية
  final String reliefSought; // 12. الطلبات
  final List<String> attachedDocumentIds; // 13. المستندات
  final String notes; // 14. الملاحظات
  final String? followUpDate; // 15. موعد المتابعة
  final Map<String, String> dynamicFields;

  void validate() {
    if (courtName.trim().isEmpty) {
      throw ValidationError('اسم المحكمة مطلوب.');
    }
    if (filingDate.trim().isEmpty) {
      throw ValidationError('تاريخ القيد مطلوب.');
    }
    if (claimantOrComplainant.trim().isEmpty) {
      throw ValidationError(
        caseType.isCriminal ? 'اسم الشاكي مطلوب.' : 'اسم المدعي مطلوب.',
      );
    }
    if (defendantOrAccused.trim().isEmpty) {
      throw ValidationError(
        caseType.isCriminal ? 'اسم المتهم مطلوب.' : 'اسم المدعى عليه مطلوب.',
      );
    }
    if (subject.trim().isEmpty) {
      throw ValidationError('موضوع القضية مطلوب.');
    }
    final conditional = DynamicCaseFormSchemaResolver.conditionalFieldsFor(
      caseType: caseType,
      stage: stage,
    );
    for (final f in conditional) {
      if (f.required && (dynamicFields[f.key] ?? '').trim().isEmpty) {
        throw ValidationError('الحقل المطلوب غير مكتمل: ${f.labelAr}.');
      }
    }
  }
}
