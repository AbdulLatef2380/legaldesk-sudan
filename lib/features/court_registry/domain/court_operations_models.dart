/// نماذج المجال لإدارة الإشعارات والتبليغات القضائية، الإغلاق والأرشفة القضائية،
/// والتقارير والإحصاءات القضائية (المرحلة 6 من قسم القاضي والمحكمة).
library;

enum CourtNoticeType {
  summons('summons', 'إعلان بالحضور / تكليف'),
  hearingNotice('hearing_notice', 'إشعار موعد جلسة'),
  judgmentNotification('judgment_notification', 'إعلان بحكم أو قرار'),
  documentService('document_service', 'تبليغ مستند/عريضة'),
  orderNotice('order_notice', 'إشعار بأمر قضائي'),
  other('other', 'أخرى');

  const CourtNoticeType(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static CourtNoticeType fromCode(String code) =>
      CourtNoticeType.values.firstWhere(
        (e) => e.code == code,
        orElse: () => CourtNoticeType.other,
      );
}

enum NoticeDeliveryMethod {
  bailiff('bailiff', 'محضر المحكمة / مأمور التبليغ'),
  registeredMail('registered_mail', 'بريد مسجل'),
  inPerson('in_person', 'تسليم يدوي بقلم المحكمة'),
  publication('publication', 'إعلان بالنشر'),
  electronicLocal('electronic_local', 'إشعار داخلي موثق'),
  other('other', 'أخرى');

  const NoticeDeliveryMethod(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static NoticeDeliveryMethod fromCode(String code) =>
      NoticeDeliveryMethod.values.firstWhere(
        (e) => e.code == code,
        orElse: () => NoticeDeliveryMethod.other,
      );
}

enum CourtNoticeStatus {
  issued('issued', 'صادر'),
  inTransit('in_transit', 'قيد التبليغ'),
  served('served', 'تم التبليغ'),
  failed('failed', 'تعذّر التبليغ'),
  returned('returned', 'مرتجع'),
  cancelled('cancelled', 'ملغى');

  const CourtNoticeStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static CourtNoticeStatus fromCode(String code) =>
      CourtNoticeStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => CourtNoticeStatus.issued,
      );
}

enum CaseClosureReason {
  finalJudgmentExecuted('final_judgment_executed', 'حكم نهائي منفَّذ'),
  appealFinal('appeal_final', 'فصل نهائي في الطعن'),
  settlement('settlement', 'صلح أو تسوية'),
  dismissal('dismissal', 'رفض أو شطب الدعوى'),
  withdrawn('withdrawn', 'تنازل/ترك الخصومة'),
  administrativeTransfer('administrative_transfer', 'إحالة إدارية لدائرة/محكمة أخرى'),
  other('other', 'أخرى');

  const CaseClosureReason(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static CaseClosureReason fromCode(String code) =>
      CaseClosureReason.values.firstWhere(
        (e) => e.code == code,
        orElse: () => CaseClosureReason.other,
      );
}

/// سجل إشعار أو تبليغ قضائي.
class CourtNoticeRecord {
  const CourtNoticeRecord({
    required this.noticeId,
    required this.noticeNo,
    required this.caseId,
    required this.recipientName,
    required this.noticeType,
    required this.deliveryMethod,
    required this.issuedAt,
    required this.status,
    required this.enteredBy,
    required this.createdAt,
    required this.updatedAt,
    this.recipientRole,
    this.scheduledDateUtc,
    this.servedAt,
    this.proofRef,
    this.failureReason,
    this.notes,
  });

  final String noticeId;
  final String noticeNo; // مثل NTC-2026-0001
  final String caseId;
  final String recipientName;
  final String? recipientRole;
  final CourtNoticeType noticeType;
  final NoticeDeliveryMethod deliveryMethod;
  final String? scheduledDateUtc;
  final String issuedAt;
  final String? servedAt;
  final CourtNoticeStatus status;
  final String? proofRef;
  final String? failureReason;
  final String? notes;
  final String enteredBy;
  final String createdAt;
  final String updatedAt;

  factory CourtNoticeRecord.fromRow(Map<String, Object?> r) =>
      CourtNoticeRecord(
        noticeId: r['notice_id']! as String,
        noticeNo: r['notice_no']! as String,
        caseId: r['case_id']! as String,
        recipientName: r['recipient_name']! as String,
        recipientRole: r['recipient_role'] as String?,
        noticeType: CourtNoticeType.fromCode(r['notice_type']! as String),
        deliveryMethod:
            NoticeDeliveryMethod.fromCode(r['delivery_method']! as String),
        scheduledDateUtc: r['scheduled_date_utc'] as String?,
        issuedAt: r['issued_at']! as String,
        servedAt: r['served_at'] as String?,
        status: CourtNoticeStatus.fromCode(r['status']! as String),
        proofRef: r['proof_ref'] as String?,
        failureReason: r['failure_reason'] as String?,
        notes: r['notes'] as String?,
        enteredBy: r['entered_by']! as String,
        createdAt: r['created_at']! as String,
        updatedAt: r['updated_at']! as String,
      );
}

/// سجل إغلاق وأرشفة قضائية (لا يحذف ملف الدعوى أو مستنداتها).
class CourtArchiveRecord {
  const CourtArchiveRecord({
    required this.archiveId,
    required this.archiveNo,
    required this.caseId,
    required this.registryNo,
    required this.closureReason,
    required this.archivedAt,
    required this.snapshotSha256,
    required this.archivedBy,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.storageLocation,
    this.retentionNote,
    this.reopenedAt,
    this.reopenedBy,
    this.reopenReason,
  });

  final String archiveId;
  final String archiveNo; // مثل ARC-2026-0001
  final String caseId;
  final String registryNo;
  final CaseClosureReason closureReason;
  final String archivedAt;
  final String? storageLocation;
  final String? retentionNote;
  final String snapshotSha256;
  final String archivedBy;
  final String? reopenedAt;
  final String? reopenedBy;
  final String? reopenReason;
  final String status; // archived | reopened
  final String createdAt;
  final String updatedAt;

  factory CourtArchiveRecord.fromRow(Map<String, Object?> r) =>
      CourtArchiveRecord(
        archiveId: r['archive_id']! as String,
        archiveNo: r['archive_no']! as String,
        caseId: r['case_id']! as String,
        registryNo: r['registry_no']! as String,
        closureReason: CaseClosureReason.fromCode(r['closure_reason']! as String),
        archivedAt: r['archived_at']! as String,
        storageLocation: r['storage_location'] as String?,
        retentionNote: r['retention_note'] as String?,
        snapshotSha256: r['snapshot_sha256']! as String,
        archivedBy: r['archived_by']! as String,
        reopenedAt: r['reopened_at'] as String?,
        reopenedBy: r['reopened_by'] as String?,
        reopenReason: r['reopen_reason'] as String?,
        status: r['status']! as String,
        createdAt: r['created_at']! as String,
        updatedAt: r['updated_at']! as String,
      );
}

/// ملخص التقارير والإحصاءات القضائية المعزولة داخل خزينة المحكمة فقط.
class JudicialStatsSummary {
  const JudicialStatsSummary({
    required this.totalRegisteredCases,
    required this.activeCases,
    required this.inHearingCases,
    required this.reservedForDecisionCases,
    required this.decidedCases,
    required this.appealedCases,
    required this.archivedCases,
    required this.approvedMinutesCount,
    required this.evidenceItemsCount,
    required this.approvedJudgmentsCount,
    required this.pendingNoticesCount,
    required this.servedNoticesCount,
    required this.failedNoticesCount,
    required this.casesByDomain,
    required this.generatedAtUtc,
  });

  final int totalRegisteredCases;
  final int activeCases;
  final int inHearingCases;
  final int reservedForDecisionCases;
  final int decidedCases;
  final int appealedCases;
  final int archivedCases;
  final int approvedMinutesCount;
  final int evidenceItemsCount;
  final int approvedJudgmentsCount;
  final int pendingNoticesCount;
  final int servedNoticesCount;
  final int failedNoticesCount;
  final Map<String, int> casesByDomain;
  final String generatedAtUtc;
}
