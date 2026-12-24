/// عنصر تأسيسي في **القاموس القانوني** (7.5) موجه للمستخدم غير المتخصص.
/// كل مصطلح يرتبط بالقسم أو القانون ذي الصلة حيث تتوافر مرجعية مناسبة.
class CoreGlossaryTerm {
  const CoreGlossaryTerm({
    required this.entryId,
    required this.term,
    required this.definitionAr,
    this.relatedInstrumentId,
    this.relatedSectionRef,
  });

  final String entryId;
  final String term;
  final String definitionAr;
  final String? relatedInstrumentId;
  final String? relatedSectionRef;

  /// المصطلحات الـ 8 الأساسية الواردة في القسم 7.5.
  static const List<CoreGlossaryTerm> catalog = [
    CoreGlossaryTerm(
      entryId: 'gls_jurisdiction',
      term: 'الاختصاص',
      definitionAr: 'سلطة المحكمة في نظر مسألة معينة',
      relatedInstrumentId: 'sd_civil_procedure_1983',
      relatedSectionRef: 'court_registry',
    ),
    CoreGlossaryTerm(
      entryId: 'gls_plaintiff',
      term: 'المدعي',
      definitionAr: 'الشخص الذي يرفع الدعوى',
      relatedInstrumentId: 'sd_civil_procedure_1983',
      relatedSectionRef: 'court_case_filing',
    ),
    CoreGlossaryTerm(
      entryId: 'gls_defendant',
      term: 'المدعى عليه',
      definitionAr: 'الطرف الذي تُرفع الدعوى ضده',
      relatedInstrumentId: 'sd_civil_procedure_1983',
      relatedSectionRef: 'court_case_filing',
    ),
    CoreGlossaryTerm(
      entryId: 'gls_evidence',
      term: 'البينة',
      definitionAr: 'ما يقدم لإثبات الوقائع',
      relatedInstrumentId: 'sd_evidence_1994',
      relatedSectionRef: 'evidence_provenance',
    ),
    CoreGlossaryTerm(
      entryId: 'gls_judgment',
      term: 'الحكم',
      definitionAr: 'ما تصدره المحكمة للفصل في المسألة',
      relatedInstrumentId: 'sd_civil_procedure_1983',
      relatedSectionRef: 'judgments',
    ),
    CoreGlossaryTerm(
      entryId: 'gls_appeal',
      term: 'الاستئناف',
      definitionAr: 'وسيلة للطعن وفق القانون',
      relatedInstrumentId: 'sd_civil_procedure_1983',
      relatedSectionRef: 'judgment_appeals',
    ),
    CoreGlossaryTerm(
      entryId: 'gls_poa',
      term: 'التوكيل',
      definitionAr: 'تفويض شخص للقيام بعمل قانوني',
      relatedInstrumentId: 'sd_advocates_1983',
      relatedSectionRef: 'ready_templates_poa',
    ),
    CoreGlossaryTerm(
      entryId: 'gls_execution',
      term: 'التنفيذ',
      definitionAr: 'إجراءات تنفيذ الحكم أو القرار',
      relatedInstrumentId: 'sd_civil_procedure_1983',
      relatedSectionRef: 'judgment_execution',
    ),
  ];

  static const String noteAr =
      'تعريفات مبسطة لأغراض التوضيح العام وليست بديلاً عن النص التشريعي الرسمي أو الرأي القانوني المتخصص.';
}
