import 'home_dashboard_models.dart';

/// جلسة أو موعد قانوني قادم.
class WorkspaceAppointment {
  const WorkspaceAppointment({
    required this.title,
    required this.at,
    this.caseId,
  });

  final String title;
  final String at;

  /// معرف القضية للجلسات، وnull لمواعيد التذكيرات.
  final String? caseId;

  bool get isHearing => caseId != null;
}

/// مهمة معلقة حلّ موعدها أو فات.
class WorkspaceTask {
  const WorkspaceTask({required this.title, required this.dueAt, required this.overdue});

  final String title;
  final String dueAt;
  final bool overdue;
}

class WorkspaceCase {
  const WorkspaceCase({
    required this.caseId,
    required this.title,
    required this.domainCode,
    required this.statusCode,
  });

  final String caseId;
  final String title;
  final String domainCode;
  final String statusCode;
}

class WorkspaceSnapshot {
  const WorkspaceSnapshot({
    required this.appointments,
    required this.dueTasks,
    required this.recentDocuments,
    required this.recentCases,
  });

  final List<WorkspaceAppointment> appointments;
  final List<WorkspaceTask> dueTasks;
  final List<DashboardItemSummary> recentDocuments;
  final List<WorkspaceCase> recentCases;
}
