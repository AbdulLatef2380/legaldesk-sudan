import 'package:drift/drift.dart';
import '../../../core/database/db.dart';

class VaultDashboardSummary {
  const VaultDashboardSummary({
    required this.vaultId,
    required this.totalClients,
    required this.totalMatters,
    required this.openMatters,
    required this.closedMatters,
    required this.totalCases,
    required this.scheduledHearings,
    required this.pendingTasks,
    required this.activeDocuments,
    required this.inTrashItems,
  });

  final String vaultId;
  final int totalClients;
  final int totalMatters;
  final int openMatters;
  final int closedMatters;
  final int totalCases;
  final int scheduledHearings;
  final int pendingTasks;
  final int activeDocuments;
  final int inTrashItems;

  Map<String, int> toMetricMap() => {
        'total_clients': totalClients,
        'total_matters': totalMatters,
        'open_matters': openMatters,
        'closed_matters': closedMatters,
        'total_cases': totalCases,
        'scheduled_hearings': scheduledHearings,
        'pending_tasks': pendingTasks,
        'active_documents': activeDocuments,
        'in_trash_items': inTrashItems,
      };
}

/// مستودع التقارير والإحصاءات المحلية المعزولة للخزينة النشطة فقط (المرحلة 7 / FR-028).
class ReportsRepository {
  ReportsRepository(this._db, {required this.vaultId});

  final VaultDb _db;
  final String vaultId;

  Future<int> _scalar(String sql, [List<Variable<Object>> vars = const []]) async =>
      (await _db.customSelect(sql, variables: vars).getSingle()).read<int>('c');

  Future<VaultDashboardSummary> dashboardSummary() async => VaultDashboardSummary(
        vaultId: vaultId,
        totalClients: await _scalar("SELECT COUNT(*) c FROM clients WHERE ${_db.clientScope('clients')}"),
        totalMatters: await _scalar("SELECT COUNT(*) c FROM matters WHERE ${_db.matterScope('matters')}"),
        openMatters: await _scalar(
          "SELECT COUNT(*) c FROM matters WHERE status = 'open' AND ${_db.matterScope('matters')}",
        ),
        closedMatters: await _scalar(
          "SELECT COUNT(*) c FROM matters WHERE status = 'closed' AND ${_db.matterScope('matters')}",
        ),
        totalCases: await _scalar("SELECT COUNT(*) c FROM court_cases WHERE ${_db.caseScope('court_cases')}"),
        scheduledHearings: await _scalar(
          "SELECT COUNT(*) c FROM hearings WHERE status IN ('scheduled', 'rescheduled') "
          "AND case_id IN (SELECT case_id FROM court_cases WHERE ${_db.caseScope('court_cases')})",
        ),
        pendingTasks: await _scalar(
          "SELECT COUNT(*) c FROM tasks WHERE status = 'pending' AND ${_db.taskScope('tasks')}",
        ),
        activeDocuments: await _scalar(
          "SELECT COUNT(*) c FROM documents WHERE deleted_at IS NULL AND ${_db.documentScope('documents')}",
        ),
        inTrashItems: await _scalar(
          "SELECT COUNT(*) c FROM trash_items WHERE status = 'in_trash'",
        ),
      );

  /// إحصاء الملفات القانونية حسب المجال مع تصفية اختيارية بالفترة الزمنية UTC.
  Future<Map<String, int>> mattersByDomain({
    String? fromUtc,
    String? toUtc,
  }) async {
    final clauses = <String>[_db.matterScope('matters')];
    final vars = <Variable<Object>>[];
    if (fromUtc != null) {
      clauses.add('opened_at >= ?');
      vars.add(Variable.withString(fromUtc));
    }
    if (toUtc != null) {
      clauses.add('opened_at <= ?');
      vars.add(Variable.withString(toUtc));
    }
    final where = 'WHERE ${clauses.join(' AND ')}';
    final rows = await _db
        .customSelect(
          'SELECT domain_code, COUNT(*) c FROM matters $where GROUP BY domain_code ORDER BY domain_code',
          variables: vars,
        )
        .get();
    return {
      for (final r in rows) r.read<String>('domain_code'): r.read<int>('c'),
    };
  }

  /// إحصاء الدعاوى حسب الحالة الإدارية.
  Future<Map<String, int>> casesByStatus() async {
    final rows = await _db
        .customSelect(
          "SELECT status_code, COUNT(*) c FROM court_cases WHERE ${_db.caseScope('court_cases')} "
          'GROUP BY status_code ORDER BY status_code',
        )
        .get();
    return {
      for (final r in rows) r.read<String>('status_code'): r.read<int>('c'),
    };
  }

  /// عدد الملفات لكل عميل داخل الخزينة النشطة فقط.
  Future<List<Map<String, Object?>>> mattersByClient() async => (await _db
          .customSelect(
            'SELECT c.client_id, c.full_name, COUNT(m.id) AS matter_count '
            "FROM clients c LEFT JOIN matters m ON c.client_id = m.client_id AND ${_db.matterScope('m')} "
            "WHERE ${_db.clientScope('c')} "
            'GROUP BY c.client_id, c.full_name ORDER BY matter_count DESC, c.full_name ASC',
          )
          .get())
      .map((r) => r.data)
      .toList();

  /// تصدير CSV متوافق مع RFC-4180 دون أي اتصال خارجي.
  static String _csvEscape(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuotes) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  Future<String> exportCasesByStatusCsv() async {
    final buf = StringBuffer()..writeln('status,count');
    for (final e in (await casesByStatus()).entries) {
      buf.writeln('${_csvEscape(e.key)},${e.value}');
    }
    return buf.toString().trimRight();
  }

  Future<String> exportMattersByClientCsv() async {
    final buf = StringBuffer()..writeln('client,matters');
    for (final r in await mattersByClient()) {
      buf.writeln('${_csvEscape('${r['full_name']}')},${r['matter_count']}');
    }
    return buf.toString().trimRight();
  }

  Future<String> exportSummaryCsv() async {
    final summary = await dashboardSummary();
    final byDomain = await mattersByDomain();
    final buf = StringBuffer();
    buf.writeln('section,key,count');
    for (final e in summary.toMetricMap().entries) {
      buf.writeln('summary,${_csvEscape(e.key)},${e.value}');
    }
    for (final e in byDomain.entries) {
      buf.writeln('matters_by_domain,${_csvEscape(e.key)},${e.value}');
    }
    return buf.toString().trimRight();
  }
}
