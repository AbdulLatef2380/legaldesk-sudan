import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../domain/home_dashboard_models.dart';
import '../domain/workspace_models.dart';

/// مستودع قراءة بيانات الشاشة الرئيسية الحية مباشرة من `VaultDb` (قسم 9.1).
class HomeDashboardRepository {
  HomeDashboardRepository(this._db);

  final VaultDb _db;

  Future<HomeDashboardSnapshot> loadSnapshot({
    DateTime? nowUtc,
    int listLimit = 6,
  }) async {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final dayPrefix = now.toLocal().toIso8601String().substring(0, 10); // يوم المستخدم

    final mattersCount = (await _db
            .customSelect("SELECT COUNT(*) c FROM matters WHERE ${_db.matterScope('matters')}")
            .getSingle())
        .read<int>('c');

    final activeCasesCount = (await _db
            .customSelect(
              "SELECT COUNT(*) c FROM court_cases WHERE status_code NOT IN ('closed', 'archived') "
              "AND ${_db.caseScope('court_cases')}",
            )
            .getSingle())
        .read<int>('c');

    final todayHearingsRows = await _db
        .customSelect(
          'SELECT h.hearing_id, h.case_id, h.scheduled_at, h.status '
          'FROM hearings h '
          "WHERE (CASE WHEN h.scheduled_at LIKE '%Z' THEN date(h.scheduled_at, 'localtime') "
          'ELSE substr(h.scheduled_at, 1, 10) END) = ? '
          'AND h.case_id IN (SELECT case_id FROM court_cases WHERE ${_db.caseScope('court_cases')}) '
          'ORDER BY h.scheduled_at ASC LIMIT ?',
          variables: [
            Variable.withString(dayPrefix),
            Variable.withInt(listLimit),
          ],
        )
        .get();

    final upcomingRows = await _db
        .customSelect(
          'SELECT r.reminder_id, t.title, r.fire_at, r.reminder_type '
          'FROM reminders r '
          'JOIN tasks t ON t.task_id = r.task_id '
          'WHERE r.enabled = 1 AND r.fire_at >= ? '
          "AND ${_db.taskScope('t')} "
          'ORDER BY r.fire_at ASC LIMIT ?',
          variables: [
            Variable.withString(now.toIso8601String()),
            Variable.withInt(listLimit),
          ],
        )
        .get();

    final recentDocsRows = await _db
        .customSelect(
          'SELECT document_id, original_name, mime_type, imported_at '
          'FROM documents WHERE deleted_at IS NULL AND ${_db.documentScope('documents')} '
          'ORDER BY imported_at DESC LIMIT ?',
          variables: [Variable.withInt(listLimit)],
        )
        .get();

    final pendingTasksRows = await _db
        .customSelect(
          'SELECT task_id, title, due_at, priority '
          "FROM tasks WHERE status = 'pending' AND ${_db.taskScope('tasks')} "
          'ORDER BY due_at ASC LIMIT ?',
          variables: [Variable.withInt(listLimit)],
        )
        .get();

    final recentAuditRows = await _db
        .customSelect(
          'SELECT action, entity_type, entity_id, at '
          "FROM audit_events WHERE ${_db.auditScope('audit_events')} ORDER BY at DESC LIMIT ?",
          variables: [Variable.withInt(listLimit)],
        )
        .get();

    return HomeDashboardSnapshot(
      mattersCount: mattersCount,
      activeCasesCount: activeCasesCount,
      todayHearings: todayHearingsRows
          .map(
            (r) => DashboardItemSummary(
              id: r.read<String>('hearing_id'),
              title: r.read<String>('case_id'),
              subtitle: r.read<String>('status'),
              timestampIso: r.read<String>('scheduled_at'),
            ),
          )
          .toList(),
      upcomingDeadlines: upcomingRows
          .map(
            (r) => DashboardItemSummary(
              id: r.read<String>('reminder_id'),
              title: r.read<String>('title'),
              subtitle: r.read<String>('reminder_type'),
              timestampIso: r.read<String>('fire_at'),
            ),
          )
          .toList(),
      recentDocuments: recentDocsRows
          .map(
            (r) => DashboardItemSummary(
              id: r.read<String>('document_id'),
              title: r.read<String>('original_name'),
              subtitle: r.read<String>('mime_type'),
              timestampIso: r.read<String>('imported_at'),
            ),
          )
          .toList(),
      pendingTasks: pendingTasksRows
          .map(
            (r) => DashboardItemSummary(
              id: r.read<String>('task_id'),
              title: r.read<String>('title'),
              subtitle: r.read<String>('priority'),
              timestampIso: r.readNullable<String>('due_at'),
            ),
          )
          .toList(),
      recentActivities: recentAuditRows
          .map(
            (r) => DashboardItemSummary(
              id: r.read<String>('entity_id'),
              title: r.read<String>('action'),
              subtitle: r.read<String>('entity_type'),
              timestampIso: r.read<String>('at'),
            ),
          )
          .toList(),
    );
  }

  /// بيانات مساحة العمل: المواعيد القادمة، المهام المستحقة، آخر المستندات والقضايا.
  Future<WorkspaceSnapshot> loadWorkspace({DateTime? nowUtc}) async {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final today = now.toLocal().toIso8601String().substring(0, 10);
    final tomorrow = DateTime(now.toLocal().year, now.toLocal().month, now.toLocal().day + 1);

    final hearings = await _db
        .customSelect(
          'SELECT h.case_id, h.scheduled_at, '
          'COALESCE(c.subject, c.external_case_number, c.case_id) AS title '
          'FROM hearings h JOIN court_cases c ON c.case_id = h.case_id '
          "WHERE (CASE WHEN h.scheduled_at LIKE '%Z' THEN date(h.scheduled_at, 'localtime') "
          'ELSE substr(h.scheduled_at, 1, 10) END) >= ? '
          "AND h.status != 'completed' AND ${_db.caseScope('c')} "
          'ORDER BY h.scheduled_at ASC LIMIT 5',
          variables: [Variable.withString(today)],
        )
        .get();

    // تذكيرات الجلسات مكررة مع الجلسات نفسها، وتذكيرات المهام تظهر مع المهام.
    final deadlines = await _db
        .customSelect(
          'SELECT t.title, r.fire_at FROM reminders r '
          'JOIN tasks t ON t.task_id = r.task_id '
          'WHERE r.enabled = 1 AND r.fire_at >= ? '
          "AND r.reminder_type NOT IN ('court_hearing', 'task') "
          "AND ${_db.taskScope('t')} "
          'ORDER BY r.fire_at ASC LIMIT 5',
          variables: [Variable.withString(now.toIso8601String())],
        )
        .get();

    final appointments = [
      for (final r in hearings)
        WorkspaceAppointment(
          title: r.read<String>('title'),
          at: r.read<String>('scheduled_at'),
          caseId: r.read<String>('case_id'),
        ),
      for (final r in deadlines)
        WorkspaceAppointment(title: r.read<String>('title'), at: r.read<String>('fire_at')),
    ]..sort((a, b) => _localTime(a.at).compareTo(_localTime(b.at)));

    final taskRows = await _db
        .customSelect(
          "SELECT title, due_at FROM tasks WHERE status = 'pending' "
          "AND due_at IS NOT NULL AND due_at != '' AND ${_db.taskScope('tasks')}",
        )
        .get();
    final dueTasks = [
      for (final r in taskRows)
        if (_localTime(r.read<String>('due_at')).isBefore(tomorrow))
          WorkspaceTask(
            title: r.read<String>('title'),
            dueAt: r.read<String>('due_at'),
            overdue: _localTime(r.read<String>('due_at'))
                .isBefore(DateTime(tomorrow.year, tomorrow.month, tomorrow.day - 1)),
          ),
    ]..sort((a, b) => _localTime(a.dueAt).compareTo(_localTime(b.dueAt)));

    final documents = await _db
        .customSelect(
          'SELECT document_id, original_name, imported_at FROM documents '
          "WHERE deleted_at IS NULL AND classification != 'signature' "
          "AND ${_db.documentScope('documents')} "
          'ORDER BY imported_at DESC LIMIT 4',
        )
        .get();

    // «آخر ما عُمل عليه»: أحدث تعديل على القضية أو على إحدى جلساتها.
    final cases = await _db
        .customSelect(
          'SELECT c.case_id, c.domain_code, c.status_code, '
          'COALESCE(c.subject, c.external_case_number, c.case_id) AS title, '
          'MAX(c.updated_at, COALESCE((SELECT MAX(h.updated_at) FROM hearings h '
          'WHERE h.case_id = c.case_id), c.updated_at)) AS touched '
          'FROM court_cases c '
          "WHERE c.status_code != 'archived' AND ${_db.caseScope('c')} "
          'ORDER BY touched DESC LIMIT 4',
        )
        .get();

    return WorkspaceSnapshot(
      appointments: appointments.take(5).toList(),
      dueTasks: dueTasks.take(6).toList(),
      recentDocuments: [
        for (final r in documents)
          DashboardItemSummary(
            id: r.read<String>('document_id'),
            title: r.read<String>('original_name'),
            timestampIso: r.read<String>('imported_at'),
          ),
      ],
      recentCases: [
        for (final r in cases)
          WorkspaceCase(
            caseId: r.read<String>('case_id'),
            title: r.read<String>('title'),
            domainCode: r.read<String>('domain_code'),
            statusCode: r.read<String>('status_code'),
          ),
      ],
    );
  }

  static DateTime _localTime(String iso) =>
      DateTime.tryParse(iso)?.toLocal() ?? DateTime(9999);
}
