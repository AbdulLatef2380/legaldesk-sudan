class CasePartyDetail {
  const CasePartyDetail({
    required this.partyId,
    required this.displayName,
    required this.partyRole,
    this.representedBy,
    this.notes,
  });

  final String partyId;
  final String displayName;
  final String partyRole;
  final String? representedBy;
  final String? notes;
}

class CaseHearingDetail {
  const CaseHearingDetail({
    required this.hearingId,
    required this.scheduledAt,
    required this.hearingType,
    required this.status,
    this.resultCode,
    this.nextDate,
    this.notes,
  });

  final String hearingId;
  final String scheduledAt;
  final String hearingType;
  final String status;
  final String? resultCode;
  final String? nextDate;
  final String? notes;
}

class CaseDocumentDetail {
  const CaseDocumentDetail({
    required this.documentId,
    required this.originalName,
    required this.mimeType,
    required this.sizeBytes,
    required this.relationshipType,
    this.importedAt,
  });

  final String documentId;
  final String originalName;
  final String mimeType;
  final int sizeBytes;
  final String relationshipType;
  final String? importedAt;
}

class CaseReminderDetail {
  const CaseReminderDetail({
    required this.reminderId,
    required this.taskId,
    required this.taskTitle,
    required this.fireAt,
    required this.reminderType,
    required this.enabled,
  });

  final String reminderId;
  final String taskId;
  final String taskTitle;
  final String fireAt;
  final String reminderType;
  final bool enabled;
}

class CaseAuditDetail {
  const CaseAuditDetail({
    required this.id,
    required this.at,
    required this.action,
    required this.actorId,
  });

  final int id;
  final String at;
  final String action;
  final String actorId;
}

/// حزمة تفاصيل القضية الموحدة عبر التبويبات الستة (الملخص، الأطراف، الجلسات، المستندات، التذكيرات، السجل).
class CaseDetailBundle {
  const CaseDetailBundle({
    required this.caseId,
    this.matterId,
    this.caseNumber,
    required this.domainCode,
    required this.statusCode,
    this.subject,
    this.courtName,
    this.filingDate,
    this.proceduralTrack,
    this.notesRaw,
    required this.parties,
    required this.hearings,
    required this.documents,
    required this.reminders,
    required this.auditLog,
  });

  final String caseId;
  final int? matterId;
  final String? caseNumber;
  final String domainCode;
  final String statusCode;
  final String? subject;
  final String? courtName;
  final String? filingDate;
  final String? proceduralTrack;
  final String? notesRaw;

  final List<CasePartyDetail> parties; // الأطراف
  final List<CaseHearingDetail> hearings; // الجلسات
  final List<CaseDocumentDetail> documents; // المستندات
  final List<CaseReminderDetail> reminders; // التذكيرات
  final List<CaseAuditDetail> auditLog; // السجل
}
