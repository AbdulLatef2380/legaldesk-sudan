/// تفاصيل الجلسة الكاملة (11 حقلاً وفق متطلبات إدارة الجلسات والمواعيد).
class DetailedHearingRecord {
  const DetailedHearingRecord({
    required this.hearingId,
    required this.caseId,
    required this.hearingDate,
    this.hearingTime,
    this.courtName,
    this.circuit,
    this.judgeName,
    this.purpose,
    this.requiredItems,
    this.attendanceStatus = 'pending',
    this.proceedingsSummary,
    this.adjournmentReason,
    this.nextHearingDate,
    required this.status,
  });

  final String hearingId;
  final String caseId;
  final String hearingDate;
  final String? hearingTime;
  final String? courtName;
  final String? circuit;
  final String? judgeName;
  final String? purpose;
  final String? requiredItems;
  final String attendanceStatus; // pending | attended | absent | adjourned
  final String? proceedingsSummary;
  final String? adjournmentReason;
  final String? nextHearingDate;
  final String status;

  static String attendanceLabelAr(String code) {
    switch (code) {
      case 'attended':
        return 'تم الحضور';
      case 'absent':
        return 'غياب';
      case 'adjourned':
        return 'مؤجلة';
      default:
        return 'مجدولة / قيد الانتظار';
    }
  }
}

/// عنصر في السجل الزمني الموحّد للقضية (`Timeline`) يجمع الجلسات وجميع الأحداث بالترتيب.
class UnifiedCaseTimelineEntry {
  const UnifiedCaseTimelineEntry({
    required this.id,
    required this.sourceType, // hearing | event
    required this.occurredAt,
    required this.title,
    required this.details,
  });

  final String id;
  final String sourceType;
  final String occurredAt;
  final String title;
  final String details;
}
