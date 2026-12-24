/// محضر جلسة وفق دورة: draft -> approved -> superseded (لا يُمحى أو يُستبدل بصمت).
class HearingMinuteRecord {
  const HearingMinuteRecord({
    required this.minuteId,
    required this.hearingId,
    required this.versionNo,
    required this.body,
    required this.status,
    required this.contentSha256,
    required this.draftedBy,
    this.approvedBy,
    this.approvedAt,
    this.supersedesId,
    this.correctionReason,
    required this.createdAt,
  });

  final String minuteId;
  final String hearingId;
  final int versionNo;
  final String body;
  final String status; // draft | approved | superseded
  final String contentSha256;
  final String draftedBy;
  final String? approvedBy;
  final String? approvedAt;
  final String? supersedesId;
  final String? correctionReason;
  final String createdAt;

  static HearingMinuteRecord fromRow(Map<String, Object?> r) =>
      HearingMinuteRecord(
        minuteId: r['minute_id']! as String,
        hearingId: r['hearing_id']! as String,
        versionNo: r['version_no']! as int,
        body: r['body']! as String,
        status: r['status']! as String,
        contentSha256: r['content_sha256']! as String,
        draftedBy: r['drafted_by']! as String,
        approvedBy: r['approved_by'] as String?,
        approvedAt: r['approved_at'] as String?,
        supersedesId: r['supersedes_id'] as String?,
        correctionReason: r['correction_reason'] as String?,
        createdAt: r['created_at']! as String,
      );
}

/// سجل البينة/الدليل (وصفي وإداري فقط؛ لا يقرر القبول أو الحجية القانونية).
class EvidenceItemRecord {
  const EvidenceItemRecord({
    required this.evidenceId,
    required this.caseId,
    required this.description,
    required this.evidenceType,
    required this.receivedAt,
    this.receivedFrom,
    this.originalDocumentId,
    this.sha256,
    this.custodyStatus = 'received',
    this.notes,
    required this.createdAt,
  });

  final String evidenceId;
  final String caseId;
  final String description;
  final String evidenceType;
  final String receivedAt;
  final String? receivedFrom;
  final String? originalDocumentId;
  final String? sha256;
  final String custodyStatus;
  final String? notes;
  final String createdAt;

  static EvidenceItemRecord fromRow(Map<String, Object?> r) =>
      EvidenceItemRecord(
        evidenceId: r['evidence_id']! as String,
        caseId: r['case_id']! as String,
        description: r['description']! as String,
        evidenceType: r['evidence_type']! as String,
        receivedAt: r['received_at']! as String,
        receivedFrom: r['received_from'] as String?,
        originalDocumentId: r['original_document_id'] as String?,
        sha256: r['sha256'] as String?,
        custodyStatus: (r['custody_status'] as String?) ?? 'received',
        notes: r['notes'] as String?,
        createdAt: r['created_at']! as String,
      );
}

class EvidenceCustodyEventRecord {
  const EvidenceCustodyEventRecord({
    required this.custodyEventId,
    required this.evidenceId,
    this.fromHolder,
    required this.toHolder,
    required this.transferredAt,
    required this.purpose,
    this.notes,
    required this.enteredBy,
    required this.createdAt,
  });

  final String custodyEventId;
  final String evidenceId;
  final String? fromHolder;
  final String toHolder;
  final String transferredAt;
  final String purpose;
  final String? notes;
  final String enteredBy;
  final String createdAt;

  static EvidenceCustodyEventRecord fromRow(Map<String, Object?> r) =>
      EvidenceCustodyEventRecord(
        custodyEventId: r['custody_event_id']! as String,
        evidenceId: r['evidence_id']! as String,
        fromHolder: r['from_holder'] as String?,
        toHolder: r['to_holder']! as String,
        transferredAt: r['transferred_at']! as String,
        purpose: r['purpose']! as String,
        notes: r['notes'] as String?,
        enteredBy: r['entered_by']! as String,
        createdAt: r['created_at']! as String,
      );
}
