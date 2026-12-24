class CourtRecord {
  const CourtRecord({
    required this.courtId,
    required this.name,
    required this.level,
    required this.courtType,
    this.stateName,
    this.localityName,
    this.sourceNote,
  });

  final String courtId;
  final String name;
  final String level;
  final String courtType;
  final String? stateName;
  final String? localityName;
  final String? sourceNote;

  static CourtRecord fromRow(Map<String, Object?> r) => CourtRecord(
        courtId: r['court_id']! as String,
        name: r['name']! as String,
        level: r['level']! as String,
        courtType: r['court_type']! as String,
        stateName: r['state_name'] as String?,
        localityName: r['locality_name'] as String?,
        sourceNote: r['source_note'] as String?,
      );
}

class CourtCaseRecord {
  const CourtCaseRecord({
    required this.caseId,
    this.matterId,
    this.courtId,
    this.externalCaseNumber,
    this.filingDate,
    required this.domainCode,
    this.subject,
    this.proceduralTrack,
    this.statusCode = 'active',
  });

  final String caseId;
  final int? matterId;
  final String? courtId;
  final String? externalCaseNumber;
  final String? filingDate;
  final String domainCode;
  final String? subject;
  final String? proceduralTrack;
  final String statusCode;

  static CourtCaseRecord fromRow(Map<String, Object?> r) => CourtCaseRecord(
        caseId: r['case_id']! as String,
        matterId: r['matter_id'] as int?,
        courtId: r['court_id'] as String?,
        externalCaseNumber: r['external_case_number'] as String?,
        filingDate: r['filing_date'] as String?,
        domainCode: r['domain_code']! as String,
        subject: r['subject'] as String?,
        proceduralTrack: r['procedural_track'] as String?,
        statusCode: (r['status_code'] as String?) ?? 'active',
      );
}

class HearingRecord {
  const HearingRecord({
    required this.hearingId,
    required this.caseId,
    required this.scheduledAt,
    this.courtId,
    required this.hearingType,
    this.resultCode,
    this.nextDate,
    this.status = 'scheduled',
    this.notes,
  });

  final String hearingId;
  final String caseId;
  final String scheduledAt;
  final String? courtId;
  final String hearingType;
  final String? resultCode;
  final String? nextDate;
  final String status;
  final String? notes;

  static HearingRecord fromRow(Map<String, Object?> r) => HearingRecord(
        hearingId: r['hearing_id']! as String,
        caseId: r['case_id']! as String,
        scheduledAt: r['scheduled_at']! as String,
        courtId: r['court_id'] as String?,
        hearingType: r['hearing_type']! as String,
        resultCode: r['result_code'] as String?,
        nextDate: r['next_date'] as String?,
        status: (r['status'] as String?) ?? 'scheduled',
        notes: r['notes'] as String?,
      );
}

class TaskRecord {
  const TaskRecord({
    required this.taskId,
    required this.title,
    this.details,
    this.dueAt,
    this.priority = 'normal',
    this.status = 'pending',
    this.linkedEntityType,
    this.linkedEntityId,
  });

  final String taskId;
  final String title;
  final String? details;
  final String? dueAt;
  final String priority;
  final String status;
  final String? linkedEntityType;
  final String? linkedEntityId;

  static TaskRecord fromRow(Map<String, Object?> r) => TaskRecord(
        taskId: r['task_id']! as String,
        title: r['title']! as String,
        details: r['details'] as String?,
        dueAt: r['due_at'] as String?,
        priority: (r['priority'] as String?) ?? 'normal',
        status: (r['status'] as String?) ?? 'pending',
        linkedEntityType: r['linked_entity_type'] as String?,
        linkedEntityId: r['linked_entity_id'] as String?,
      );
}
