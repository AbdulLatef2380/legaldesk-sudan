import 'dart:convert';

/// نوع القرار أو الإجراء الصادر عن المحكمة.
enum JudicialDecisionKind {
  judgment('judgment', 'حكم'),
  judicialDecision('judicial_decision', 'قرار قضائي'),
  courtOrder('court_order', 'أمر');

  const JudicialDecisionKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static JudicialDecisionKind fromCode(String code) =>
      JudicialDecisionKind.values.firstWhere(
        (e) => e.code == code,
        orElse: () => JudicialDecisionKind.judicialDecision,
      );
}

/// نتيجة القضية (وصفية فقط يحددها القاضي).
enum CaseOutcomeKind {
  allowed('allowed', 'قبول الدعوى / الحكم لصالح المدعي'),
  partiallyAllowed('partially_allowed', 'قبول جزئي'),
  dismissed('dismissed', 'رفض / شطب الدعوى'),
  settled('settled', 'صلح / تسوية'),
  suspended('suspended', 'وقف الإجراءات'),
  referred('referred', 'إحالة لجهة/دائرة أخرى'),
  other('other', 'أخرى');

  const CaseOutcomeKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static CaseOutcomeKind fromCode(String code) =>
      CaseOutcomeKind.values.firstWhere(
        (e) => e.code == code,
        orElse: () => CaseOutcomeKind.other,
      );
}

/// حالة الطعن في الحكم.
enum JudgmentAppealStatus {
  none('none', 'لا يوجد طعن'),
  filed('filed', 'مقيَّد طعن/استئناف'),
  pending('pending', 'قيد نظر محكمة الطعن'),
  upheld('upheld', 'تأييد الحكم'),
  varied('varied', 'تعديل الحكم'),
  overturned('overturned', 'إلغاء / نقض الحكم'),
  withdrawn('withdrawn', 'سحب/التنازل عن الطعن');

  const JudgmentAppealStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static JudgmentAppealStatus fromCode(String code) =>
      JudgmentAppealStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => JudgmentAppealStatus.none,
      );
}

/// حالة تنفيذ الحكم أو القرار.
enum JudgmentExecutionStatus {
  notApplicable('not_applicable', 'غير قابل للتنفيذ الجبري'),
  notStarted('not_started', 'لم يبدأ التنفيذ'),
  pending('pending', 'قيد انتظار إجراءات التنفيذ'),
  inProgress('in_progress', 'جارٍ التنفيذ'),
  executed('executed', 'تم التنفيذ'),
  stayed('stayed', 'موقوف التنفيذ');

  const JudgmentExecutionStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static JudgmentExecutionStatus fromCode(String code) =>
      JudgmentExecutionStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => JudgmentExecutionStatus.notStarted,
      );
}

/// مدخلات مسودة حكم أو قرار أو أمر.
class JudgmentDraftInput {
  const JudgmentDraftInput({
    required this.registryNo,
    required this.decisionKind,
    required this.title,
    required this.operativeText,
    required this.reasoning,
    required this.caseOutcome,
    this.pronouncedAtUtc,
  });

  final String registryNo;
  final JudicialDecisionKind decisionKind;
  final String title;
  final String operativeText;
  final String reasoning;
  final CaseOutcomeKind caseOutcome;
  final String? pronouncedAtUtc;

  String toCanonicalJson() => jsonEncode({
        'registry_no': registryNo.trim(),
        'decision_kind': decisionKind.code,
        'title': title.trim(),
        'operative_text': operativeText.trim(),
        'reasoning': reasoning.trim(),
        'case_outcome': caseOutcome.code,
        'pronounced_at_utc': pronouncedAtUtc?.trim(),
      });
}

/// سجل حكم أو قرار أو أمر قضائي (يفصل بصرامة بين المسودة والنسخة المعتمدة).
class CourtJudgmentRecord {
  const CourtJudgmentRecord({
    required this.judgmentId,
    required this.caseId,
    required this.registryNo,
    required this.decisionKind,
    required this.versionNo,
    required this.title,
    required this.operativeText,
    required this.reasoning,
    required this.caseOutcome,
    required this.status,
    required this.appealStatus,
    required this.executionStatus,
    required this.contentSha256,
    required this.draftedBy,
    required this.createdAt,
    required this.updatedAt,
    this.pronouncedAtUtc,
    this.executionNotes,
    this.issuedBy,
    this.issuedAt,
    this.supersedesId,
    this.correctionReason,
  });

  final String judgmentId;
  final String caseId;
  final String registryNo;
  final JudicialDecisionKind decisionKind;
  final int versionNo;
  final String title;
  final String operativeText;
  final String reasoning;
  final CaseOutcomeKind caseOutcome;
  final String? pronouncedAtUtc;
  final String status; // draft | approved | superseded
  final JudgmentAppealStatus appealStatus;
  final JudgmentExecutionStatus executionStatus;
  final String? executionNotes;
  final String contentSha256;
  final String draftedBy;
  final String? issuedBy;
  final String? issuedAt;
  final String? supersedesId;
  final String? correctionReason;
  final String createdAt;
  final String updatedAt;

  bool get isDraft => status == 'draft';
  bool get isApproved => status == 'approved';

  factory CourtJudgmentRecord.fromRow(Map<String, Object?> r) =>
      CourtJudgmentRecord(
        judgmentId: r['judgment_id']! as String,
        caseId: r['case_id']! as String,
        registryNo: r['registry_no']! as String,
        decisionKind: JudicialDecisionKind.fromCode(r['decision_kind']! as String),
        versionNo: r['version_no']! as int,
        title: r['title']! as String,
        operativeText: r['operative_text']! as String,
        reasoning: r['reasoning']! as String,
        caseOutcome: CaseOutcomeKind.fromCode(r['case_outcome']! as String),
        pronouncedAtUtc: r['pronounced_at_utc'] as String?,
        status: r['status']! as String,
        appealStatus: JudgmentAppealStatus.fromCode(r['appeal_status']! as String),
        executionStatus:
            JudgmentExecutionStatus.fromCode(r['execution_status']! as String),
        executionNotes: r['execution_notes'] as String?,
        contentSha256: r['content_sha256']! as String,
        draftedBy: r['drafted_by']! as String,
        issuedBy: r['issued_by'] as String?,
        issuedAt: r['issued_at'] as String?,
        supersedesId: r['supersedes_id'] as String?,
        correctionReason: r['correction_reason'] as String?,
        createdAt: r['created_at']! as String,
        updatedAt: r['updated_at']! as String,
      );

  String renderPrintableArabic() {
    final statusLabel = isDraft
        ? 'مسودة داخلية — غير معتمدة'
        : (isApproved ? 'معتمد (سجل محلي/تجريبي)' : 'نسخة مستبدَلة (سابقة)');
    final buf = StringBuffer()
      ..writeln('${decisionKind.labelAr} — $title ($statusLabel)')
      ..writeln('رقم القضية: $registryNo | النسخة: $versionNo')
      ..writeln('تاريخ النطق: ${pronouncedAtUtc ?? 'غير محدد'}')
      ..writeln('نتيجة القضية: ${caseOutcome.labelAr}')
      ..writeln('الأسباب: $reasoning')
      ..writeln('المنطوق/القرار: $operativeText')
      ..writeln('حالة الطعن: ${appealStatus.labelAr}')
      ..writeln('حالة التنفيذ: ${executionStatus.labelAr}');
    if (executionNotes != null && executionNotes!.isNotEmpty) {
      buf.writeln('ملاحظات التنفيذ: $executionNotes');
    }
    if (issuedBy != null) {
      buf.writeln('اعتماد القاضي: $issuedBy بتأريخ ${issuedAt ?? ''}');
    }
    buf.writeln('البصمة الرقمية (SHA-256): $contentSha256');
    return buf.toString().trimRight();
  }
}

/// سجل طعن أو استئناف على حكم.
class JudgmentAppealRecord {
  const JudgmentAppealRecord({
    required this.appealId,
    required this.judgmentId,
    required this.caseId,
    required this.appellant,
    required this.groundsSummary,
    required this.filedAtUtc,
    required this.status,
    required this.enteredBy,
    required this.createdAt,
    required this.updatedAt,
    this.appealRef,
    this.appellateCourt,
    this.outcomeNote,
  });

  final String appealId;
  final String judgmentId;
  final String caseId;
  final String? appealRef;
  final String? appellateCourt;
  final String appellant;
  final String groundsSummary;
  final String filedAtUtc;
  final JudgmentAppealStatus status;
  final String? outcomeNote;
  final String enteredBy;
  final String createdAt;
  final String updatedAt;

  factory JudgmentAppealRecord.fromRow(Map<String, Object?> r) =>
      JudgmentAppealRecord(
        appealId: r['appeal_id']! as String,
        judgmentId: r['judgment_id']! as String,
        caseId: r['case_id']! as String,
        appealRef: r['appeal_ref'] as String?,
        appellateCourt: r['appellate_court'] as String?,
        appellant: r['appellant']! as String,
        groundsSummary: r['grounds_summary']! as String,
        filedAtUtc: r['filed_at_utc']! as String,
        status: JudgmentAppealStatus.fromCode(r['status']! as String),
        outcomeNote: r['outcome_note'] as String?,
        enteredBy: r['entered_by']! as String,
        createdAt: r['created_at']! as String,
        updatedAt: r['updated_at']! as String,
      );
}
