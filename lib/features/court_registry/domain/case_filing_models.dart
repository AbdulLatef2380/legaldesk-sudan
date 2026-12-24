/// نماذج المجال لقسم تسجيل وقيد القضايا في قلم المحكمة (المرحلة 1 من بيئة القاضي والمحكمة).
/// معزول كلياً عن خزينة المحامي؛ لا يعرض أي بيانات عميل أو ملاحظات مكتب أو أتعاب.
library;

enum IntakeSubmissionChannel {
  inPerson('in_person', 'تسليم يدوي بقلم المحكمة'),
  courier('courier', 'مراسل/بريد رسمي'),
  authorizedAgent('authorized_agent', 'وكيل/محامٍ مفوض'),
  electronicPackage('electronic_package', 'حزمة نقل مشفرة مستوردة'),
  other('other', 'أخرى');

  const IntakeSubmissionChannel(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static IntakeSubmissionChannel fromCode(String code) =>
      IntakeSubmissionChannel.values.firstWhere(
        (e) => e.code == code,
        orElse: () => IntakeSubmissionChannel.other,
      );
}

enum CourtFileStatus {
  received('received', 'مستلم (قبل القيد)'),
  pendingReview('pending_review', 'قيد الفحص الشكلي'),
  registeredLocal('registered_local', 'مقيَّد بالسجل المحلي'),
  assignedToCircuit('assigned_to_circuit', 'محال إلى الدائرة'),
  inHearing('in_hearing', 'متداول بالجلسات'),
  reservedForDecision('reserved_for_decision', 'محجوز للقرار/الحكم'),
  decided('decided', 'صادر فيه قرار/حكم'),
  appealed('appealed', 'محل طعن/استئناف'),
  closed('closed', 'مغلق'),
  archived('archived', 'مؤرشف');

  const CourtFileStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static CourtFileStatus fromCode(String code) =>
      CourtFileStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => CourtFileStatus.registeredLocal,
      );
}

enum RepresentativeRole {
  lawyer('lawyer', 'محامٍ'),
  agent('agent', 'وكيل'),
  legalRepresentative('legal_representative', 'ممثل قانوني'),
  prosecutor('prosecutor', 'وكيل نيابة/ادعاء'),
  other('other', 'أخرى');

  const RepresentativeRole(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static RepresentativeRole fromCode(String code) =>
      RepresentativeRole.values.firstWhere(
        (e) => e.code == code,
        orElse: () => RepresentativeRole.other,
      );
}

enum CourtPartyRole {
  claimant('claimant', 'مدٍع'),
  defendant('defendant', 'مدعى عليه'),
  complainant('complainant', 'شاٍك'),
  accused('accused', 'متهم'),
  intervenor('intervenor', 'متدخل'),
  thirdParty('third_party', 'طرف ثالث'),
  witness('witness', 'شاهد');

  const CourtPartyRole(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// إيصال استلام المستندات في قلم المحكمة (الخطوة 1 قبل أو مع القيد).
class CourtIntakeReceipt {
  const CourtIntakeReceipt({
    required this.intakeId,
    required this.intakeNo,
    required this.submittedBy,
    required this.submissionChannel,
    required this.summary,
    required this.documentCount,
    required this.receivedAt,
    required this.receivedBy,
    required this.status,
    required this.createdAt,
    this.caseId,
    this.notes,
  });

  final String intakeId;
  final String intakeNo;
  final String submittedBy;
  final IntakeSubmissionChannel submissionChannel;
  final String summary;
  final int documentCount;
  final String receivedAt;
  final String receivedBy;
  final String? caseId;
  final String status; // received | linked | returned
  final String? notes;
  final String createdAt;

  factory CourtIntakeReceipt.fromRow(Map<String, Object?> r) =>
      CourtIntakeReceipt(
        intakeId: r['intake_id']! as String,
        intakeNo: r['intake_no']! as String,
        submittedBy: r['submitted_by']! as String,
        submissionChannel:
            IntakeSubmissionChannel.fromCode(r['submission_channel']! as String),
        summary: r['summary']! as String,
        documentCount: r['document_count']! as int,
        receivedAt: r['received_at']! as String,
        receivedBy: r['received_by']! as String,
        caseId: r['case_id'] as String?,
        status: r['status']! as String,
        notes: r['notes'] as String?,
        createdAt: r['created_at']! as String,
      );
}

/// سجل قيد الدعوى في قلم المحكمة.
class CourtRegistryEntry {
  const CourtRegistryEntry({
    required this.entryId,
    required this.caseId,
    required this.registryNo,
    required this.isOfficialExternal,
    required this.registeredAt,
    required this.fileStatus,
    required this.registeredBy,
    required this.createdAt,
    required this.updatedAt,
    this.intakeId,
    this.courtId,
    this.circuitName,
    this.assignedJudgeRef,
    this.caseTypeLabel,
    this.notes,
  });

  final String entryId;
  final String caseId;
  final String registryNo;
  final bool isOfficialExternal;
  final String? intakeId;
  final String? courtId;
  final String? circuitName;
  final String? assignedJudgeRef;
  final String? caseTypeLabel;
  final String registeredAt;
  final CourtFileStatus fileStatus;
  final String registeredBy;
  final String? notes;
  final String createdAt;
  final String updatedAt;

  factory CourtRegistryEntry.fromRow(Map<String, Object?> r) =>
      CourtRegistryEntry(
        entryId: r['entry_id']! as String,
        caseId: r['case_id']! as String,
        registryNo: r['registry_no']! as String,
        isOfficialExternal: (r['is_official_external'] as int? ?? 0) == 1,
        intakeId: r['intake_id'] as String?,
        courtId: r['court_id'] as String?,
        circuitName: r['circuit_name'] as String?,
        assignedJudgeRef: r['assigned_judge_ref'] as String?,
        caseTypeLabel: r['case_type_label'] as String?,
        registeredAt: r['registered_at']! as String,
        fileStatus: CourtFileStatus.fromCode(r['file_status']! as String),
        registeredBy: r['registered_by']! as String,
        notes: r['notes'] as String?,
        createdAt: r['created_at']! as String,
        updatedAt: r['updated_at']! as String,
      );
}

/// محامي أو وكيل أو ممثل قانوني مسجل على الدعوى.
class CaseRepresentative {
  const CaseRepresentative({
    required this.representativeId,
    required this.caseId,
    required this.displayName,
    required this.repRole,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.partyId,
    this.licenseOrBarRef,
    this.poaRef,
    this.contact,
    this.notes,
  });

  final String representativeId;
  final String caseId;
  final String? partyId;
  final String displayName;
  final RepresentativeRole repRole;
  final String? licenseOrBarRef;
  final String? poaRef;
  final String? contact;
  final String status; // active | withdrawn | replaced
  final String? notes;
  final String createdAt;
  final String updatedAt;

  factory CaseRepresentative.fromRow(Map<String, Object?> r) =>
      CaseRepresentative(
        representativeId: r['representative_id']! as String,
        caseId: r['case_id']! as String,
        partyId: r['party_id'] as String?,
        displayName: r['display_name']! as String,
        repRole: RepresentativeRole.fromCode(r['rep_role']! as String),
        licenseOrBarRef: r['license_or_bar_ref'] as String?,
        poaRef: r['poa_ref'] as String?,
        contact: r['contact'] as String?,
        status: r['status']! as String,
        notes: r['notes'] as String?,
        createdAt: r['created_at']! as String,
        updatedAt: r['updated_at']! as String,
      );
}

/// بطاقة ملف الدعوى الكاملة في قلم المحكمة (معزولة تماماً عن بيانات مكتب المحامي).
class CourtCaseFilingSummary {
  const CourtCaseFilingSummary({
    required this.entry,
    required this.domainCode,
    required this.subject,
    required this.filingDate,
    required this.parties,
    required this.representatives,
    required this.submittedDocumentIds,
    this.intake,
    this.courtName,
  });

  final CourtRegistryEntry entry;
  final String domainCode;
  final String? subject;
  final String? filingDate;
  final CourtIntakeReceipt? intake;
  final String? courtName;
  final List<Map<String, Object?>> parties;
  final List<CaseRepresentative> representatives;
  final List<String> submittedDocumentIds;
}
