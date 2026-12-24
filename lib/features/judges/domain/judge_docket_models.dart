import '../../court_registry/domain/case_filing_models.dart';

/// النطاق الزمني لتصفية جدول القضايا المسندة للقاضي.
enum JudgeDocketTimeScope {
  all('all', 'الكل'),
  today('today', 'اليوم'),
  thisWeek('this_week', 'الأسبوع'),
  thisMonth('this_month', 'الشهر');

  const JudgeDocketTimeScope(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// تصفية حالة القضايا في جدول القاضي.
enum JudgeDocketStatusFilter {
  all('all', 'الكل'),
  postponed('postponed', 'القضايا المؤجلة'),
  awaitingAction('awaiting_action', 'تنتظر إجراءً'),
  completed('completed', 'القضايا المكتملة');

  const JudgeDocketStatusFilter(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// معايير تصفية جدول القضايا للقاضي.
class JudgeDocketFilter {
  const JudgeDocketFilter({
    this.assignedJudgeRef,
    this.timeScope = JudgeDocketTimeScope.all,
    this.statusFilter = JudgeDocketStatusFilter.all,
    this.courtId,
    this.circuitName,
    this.referenceDateUtc,
  });

  final String? assignedJudgeRef;
  final JudgeDocketTimeScope timeScope;
  final JudgeDocketStatusFilter statusFilter;
  final String? courtId;
  final String? circuitName;

  /// تاريخ المرجع بصيغة UTC ISO لاختبار وحساب "اليوم/الأسبوع/الشهر" بدقة.
  final String? referenceDateUtc;
}

/// صف واحد في جدول القضايا المعروض للقاضي.
class JudgeDocketRow {
  const JudgeDocketRow({
    required this.caseId,
    required this.registryNo,
    required this.domainCode,
    required this.fileStatus,
    required this.displayStatusAr,
    required this.pendingTaskCount,
    required this.isPostponed,
    required this.isAwaitingAction,
    required this.isCompleted,
    this.caseTypeLabel,
    this.courtId,
    this.courtName,
    this.circuitName,
    this.assignedJudgeRef,
    this.nextHearingId,
    this.nextHearingAtUtc,
    this.nextHearingStatus,
  });

  final String caseId;
  final String registryNo;
  final String domainCode;
  final String? caseTypeLabel;
  final String? courtId;
  final String? courtName;
  final String? circuitName;
  final String? assignedJudgeRef;
  final String? nextHearingId;
  final String? nextHearingAtUtc;
  final String? nextHearingStatus;
  final CourtFileStatus fileStatus;
  final String displayStatusAr;
  final int pendingTaskCount;
  final bool isPostponed;
  final bool isAwaitingAction;
  final bool isCompleted;

  /// نص نوع القضية المعروض في عمود "النوع".
  String get displayTypeAr {
    if (caseTypeLabel != null && caseTypeLabel!.trim().isNotEmpty) {
      return caseTypeLabel!.trim();
    }
    switch (domainCode) {
      case 'civil':
        return 'مدنية';
      case 'criminal':
        return 'جنائية';
      case 'personal_status':
        return 'أحوال شخصية';
      case 'administrative':
        return 'إدارية';
      case 'real_estate':
        return 'عقارية';
      case 'commercial':
        return 'تجارية';
      case 'labor':
        return 'عمالية';
      default:
        return domainCode;
    }
  }
}

/// ملخص عدادات جدول القضايا للقاضي.
class JudgeDocketCounts {
  const JudgeDocketCounts({
    required this.total,
    required this.today,
    required this.thisWeek,
    required this.thisMonth,
    required this.postponed,
    required this.awaitingAction,
    required this.completed,
  });

  final int total;
  final int today;
  final int thisWeek;
  final int thisMonth;
  final int postponed;
  final int awaitingAction;
  final int completed;
}
