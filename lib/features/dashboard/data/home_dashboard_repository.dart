import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../domain/home_dashboard_models.dart';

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
}
