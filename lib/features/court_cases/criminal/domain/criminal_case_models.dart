/// تصنيفات القضايا الجنائية الفرعية (قابلة للتعديل وفق القسم 4.1 و4.2).
/// لا تحدد هذه القائمة وحدها المحكمة المختصة أو التكييف القانوني؛ تُراجع دائماً من مختص.
enum CriminalSubCategory {
  criminalReports(
    'criminal_reports',
    'البلاغات الجنائية',
    ['نسخة/رقم البلاغ', 'إفادة المبلّغ', 'مرفقات أولية أو صور', 'بيانات الجهة المستلمة'],
  ),
  assaultThreat(
    'assault_threat',
    'قضايا الاعتداء والتهديد',
    ['تقرير طبي أولي (إن وُجد)', 'إفادة المتضرر والشهود', 'رسائل/تسجيلات التهديد', 'رقم البلاغ'],
  ),
  theftFraud(
    'theft_fraud',
    'السرقة والاحتيال',
    ['قائمة المسروقات/المبالغ', 'إيصالات أو مستندات إثبات', 'مراسلات أو تحويلات', 'رقم البلاغ'],
  ),
  forgery(
    'forgery',
    'التزوير',
    ['صورة المستند محل الادعاء', 'نسخة أصلية للمقارنة (إن توفرت)', 'تقرير فحص/خبرة', 'مذكرة توضيحية'],
  ),
  financialCrimes(
    'financial_crimes',
    'الجرائم المالية',
    ['كشوف حساب وتحويلات', 'عقود أو شيكات/سندات', 'تقارير مراجعة داخلية', 'مراسلات ذات صلة'],
  ),
  cyberCrimes(
    'cyber_crimes',
    'الجرائم المعلوماتية',
    ['لقطات شاشة موثقة بالوقت', 'روابط/معرّفات الحسابات', 'سجل الرسائل/البريد', 'محضر تحري أولي'],
  ),
  otherCriminal(
    'other_criminal',
    'قضايا أخرى وفق القانون الجنائي',
    ['ملخص الواقعة', 'المستندات والبينات الأولية', 'بيانات الأطراف', 'رقم البلاغ (إن وُجد)'],
  );

  const CriminalSubCategory(this.code, this.labelAr, this.suggestedDocs);
  final String code;
  final String labelAr;
  final List<String> suggestedDocs;

  static CriminalSubCategory fromCode(String? code) =>
      CriminalSubCategory.values.firstWhere(
        (c) => c.code == code,
        orElse: () => CriminalSubCategory.criminalReports,
      );
}

/// المصطلحات الإجرائية في القضايا الجنائية.
/// تُسجَّل كأحداث واقعية مؤرخة داخل الخط الزمني (case_events) وليست مراحل شكلية متسلسلة إلزامياً؛
/// إذ يفصل قانون الإجراءات الجنائية لسنة 1991 بين إجراءات البلاغ والتحري والنيابة والمحاكمة والطعن والتنفيذ.
enum CriminalProcedureEventType {
  report(
    'report',
    'البلاغ',
    'إخطار الجهات المختصة بواقعة يُشتبه بأنها جريمة',
  ),
  complaint(
    'complaint',
    'الشكوى',
    'طلب من المتضرر أو من يمثله وفق الأحوال القانونية',
  ),
  investigation(
    'investigation',
    'التحري',
    'إجراءات جمع المعلومات والبينات الأولية',
  ),
  charge(
    'charge',
    'الاتهام',
    'توجيه اتهام وفق الإجراءات القانونية',
  ),
  trial(
    'trial',
    'المحاكمة',
    'نظر الدعوى أمام المحكمة',
  ),
  judgment(
    'judgment',
    'الحكم',
    'القرار القضائي في الدعوى',
  ),
  appeal(
    'appeal',
    'الاستئناف',
    'الطعن أمام جهة قضائية أعلى وفق شروطه',
  ),
  execution(
    'execution',
    'التنفيذ',
    'تنفيذ الحكم أو القرار بحسب طبيعته',
  );

  const CriminalProcedureEventType(this.code, this.labelAr, this.definitionAr);
  final String code;
  final String labelAr;
  final String definitionAr;

  static CriminalProcedureEventType? tryFromEventCode(String? raw) {
    if (raw == null) return null;
    final clean = raw.startsWith('criminal.') ? raw.substring(9) : raw;
    for (final t in CriminalProcedureEventType.values) {
      if (t.code == clean) return t;
    }
    return null;
  }
}

/// عرض سجل القضية الجنائية (تُخزَّن البيانات الوصفية المنظمة داخل notes بصيغة JSON).
class CriminalCaseRecordView {
  const CriminalCaseRecordView({
    required this.caseId,
    this.matterId,
    this.externalCaseNumber,
    required this.subCategory,
    required this.subject,
    required this.statusCode,
    this.reportNumber,
    this.complainantName,
    this.accusedName,
    required this.createdAt,
  });

  final String caseId;
  final int? matterId;
  final String? externalCaseNumber;
  final CriminalSubCategory subCategory;
  final String subject;
  final String statusCode;
  final String? reportNumber;
  final String? complainantName;
  final String? accusedName;
  final String createdAt;
}

/// حدث إجرائي واقعي مؤرخ في الخط الزمني للقضية الجنائية.
class CriminalTimelineEvent {
  const CriminalTimelineEvent({
    required this.eventId,
    required this.caseId,
    required this.eventType,
    required this.eventDate,
    required this.description,
    required this.enteredBy,
    required this.createdAt,
    this.procedureTerm,
  });

  final String eventId;
  final String caseId;
  final String eventType;
  final String eventDate;
  final String description;
  final String enteredBy;
  final String createdAt;
  final CriminalProcedureEventType? procedureTerm;
}
