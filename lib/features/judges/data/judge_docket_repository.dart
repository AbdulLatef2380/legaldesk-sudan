import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/storage/vault.dart';
import '../../court_registry/domain/case_filing_models.dart';
import '../domain/judge_docket_models.dart';

/// مستودع جدول القضايا المسندة للقاضي (معزول كلياً داخل خزينة courtRegistry).
///
/// يدعم التصفية حسب:
/// اليوم، الأسبوع، الشهر، المحكمة، الدائرة، القضايا المؤجلة،
/// القضايا التي تنتظر إجراءً، والقضايا المكتملة.
class JudgeDocketRepository {
  JudgeDocketRepository(this._db, this._session);

  final VaultDb _db;
  final VaultSession _session;

  void _requireCourtVault() {
    if (_session.type != VaultType.courtRegistry) {
      throw const PermissionDeniedError(
        'جدول القضايا متاح فقط داخل خزينة سجل محكمة مستقلة.',
      );
    }
  }

  static String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _monthKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  static bool _isInTimeScope(
    String? nextHearingAtUtc,
    JudgeDocketTimeScope scope,
    DateTime refUtc,
  ) {
    if (scope == JudgeDocketTimeScope.all) return true;
    if (nextHearingAtUtc == null || nextHearingAtUtc.trim().isEmpty) {
      return false;
    }
    final parsed = DateTime.tryParse(nextHearingAtUtc.trim())?.toUtc();
    if (parsed == null) return false;

    final dayStart = DateTime.utc(refUtc.year, refUtc.month, refUtc.day);
    switch (scope) {
      case JudgeDocketTimeScope.all:
        return true;
      case JudgeDocketTimeScope.today:
        return _dateKey(parsed) == _dateKey(dayStart);
      case JudgeDocketTimeScope.thisWeek:
        final weekEnd = dayStart.add(const Duration(days: 7));
        return !parsed.isBefore(dayStart) && parsed.isBefore(weekEnd);
      case JudgeDocketTimeScope.thisMonth:
        return _monthKey(parsed) == _monthKey(dayStart);
    }
  }

  static String _computeDisplayStatus({
    required CourtFileStatus fileStatus,
    required bool isCompleted,
    required bool isPostponed,
    required bool isAwaitingAction,
  }) {
    if (isCompleted) return fileStatus.labelAr;
    if (isPostponed) return 'مؤجلة';
    if (fileStatus == CourtFileStatus.reservedForDecision) return 'للمداولة';
    if (fileStatus == CourtFileStatus.inHearing) return 'منظورة';
    if (isAwaitingAction) return 'تنتظر إجراءً';
    return fileStatus.labelAr;
  }

  Future<List<JudgeDocketRow>> _fetchBaseRows({
    String? assignedJudgeRef,
    String? courtId,
    String? circuitName,
  }) async {
    _requireCourtVault();
    final clauses = <String>[];
    final vars = <Variable<Object>>[];

    if (assignedJudgeRef != null && assignedJudgeRef.trim().isNotEmpty) {
      clauses.add('e.assigned_judge_ref = ?');
      vars.add(Variable.withString(assignedJudgeRef.trim()));
    }
    if (courtId != null && courtId.trim().isNotEmpty) {
      clauses.add('e.court_id = ?');
      vars.add(Variable.withString(courtId.trim()));
    }
    if (circuitName != null && circuitName.trim().isNotEmpty) {
      clauses.add('e.circuit_name = ?');
      vars.add(Variable.withString(circuitName.trim()));
    }

    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';

    final rows = await _db
        .customSelect(
          '''
SELECT
  e.case_id,
  e.registry_no,
  c.domain_code,
  e.case_type_label,
  e.court_id,
  crt.name AS court_name,
  e.circuit_name,
  e.assigned_judge_ref,
  e.file_status,
  (
    SELECT h.hearing_id FROM hearings h
    WHERE h.case_id = e.case_id AND h.status IN ('scheduled', 'rescheduled', 'postponed')
    ORDER BY h.scheduled_at ASC LIMIT 1
  ) AS next_hearing_id,
  (
    SELECT h.scheduled_at FROM hearings h
    WHERE h.case_id = e.case_id AND h.status IN ('scheduled', 'rescheduled', 'postponed')
    ORDER BY h.scheduled_at ASC LIMIT 1
  ) AS next_hearing_at,
  (
    SELECT h.status FROM hearings h
    WHERE h.case_id = e.case_id AND h.status IN ('scheduled', 'rescheduled', 'postponed')
    ORDER BY h.scheduled_at ASC LIMIT 1
  ) AS next_hearing_status,
  (
    SELECT COUNT(*) FROM tasks t
    WHERE t.linked_entity_type = 'court_case'
      AND t.linked_entity_id = e.case_id
      AND t.status = 'pending'
  ) AS pending_task_count
FROM court_registry_entries e
JOIN court_cases c ON c.case_id = e.case_id
LEFT JOIN courts crt ON crt.court_id = e.court_id
$where
ORDER BY
  CASE WHEN next_hearing_at IS NULL THEN 1 ELSE 0 END,
  next_hearing_at ASC,
  e.registered_at DESC
''',
          variables: vars,
        )
        .get();

    return rows.map((r) {
      final d = r.data;
      final fileStatus = CourtFileStatus.fromCode(d['file_status']! as String);
      final nextHearingStatus = d['next_hearing_status'] as String?;
      final pendingTasks = (d['pending_task_count'] as int?) ?? 0;

      final isCompleted = fileStatus == CourtFileStatus.decided ||
          fileStatus == CourtFileStatus.closed ||
          fileStatus == CourtFileStatus.archived;

      final isPostponed = !isCompleted &&
          (nextHearingStatus == 'rescheduled' ||
              nextHearingStatus == 'postponed');

      final isAwaitingAction = !isCompleted &&
          (pendingTasks > 0 ||
              fileStatus == CourtFileStatus.received ||
              fileStatus == CourtFileStatus.pendingReview ||
              fileStatus == CourtFileStatus.registeredLocal ||
              fileStatus == CourtFileStatus.assignedToCircuit);

      return JudgeDocketRow(
        caseId: d['case_id']! as String,
        registryNo: d['registry_no']! as String,
        domainCode: d['domain_code']! as String,
        caseTypeLabel: d['case_type_label'] as String?,
        courtId: d['court_id'] as String?,
        courtName: d['court_name'] as String?,
        circuitName: d['circuit_name'] as String?,
        assignedJudgeRef: d['assigned_judge_ref'] as String?,
        nextHearingId: d['next_hearing_id'] as String?,
        nextHearingAtUtc: d['next_hearing_at'] as String?,
        nextHearingStatus: nextHearingStatus,
        fileStatus: fileStatus,
        displayStatusAr: _computeDisplayStatus(
          fileStatus: fileStatus,
          isCompleted: isCompleted,
          isPostponed: isPostponed,
          isAwaitingAction: isAwaitingAction,
        ),
        pendingTaskCount: pendingTasks,
        isPostponed: isPostponed,
        isAwaitingAction: isAwaitingAction,
        isCompleted: isCompleted,
      );
    }).toList();
  }

  /// جلب جدول القضايا المصفى للقاضي.
  Future<List<JudgeDocketRow>> listDocket(JudgeDocketFilter filter) async {
    final refUtc = DateTime.tryParse(filter.referenceDateUtc ?? '')?.toUtc() ??
        DateTime.now().toUtc();
    final base = await _fetchBaseRows(
      assignedJudgeRef: filter.assignedJudgeRef,
      courtId: filter.courtId,
      circuitName: filter.circuitName,
    );

    return base.where((row) {
      if (!_isInTimeScope(row.nextHearingAtUtc, filter.timeScope, refUtc)) {
        return false;
      }
      switch (filter.statusFilter) {
        case JudgeDocketStatusFilter.all:
          return true;
        case JudgeDocketStatusFilter.postponed:
          return row.isPostponed;
        case JudgeDocketStatusFilter.awaitingAction:
          return row.isAwaitingAction;
        case JudgeDocketStatusFilter.completed:
          return row.isCompleted;
      }
    }).toList();
  }

  /// عدادات سريعة للواجهة (اليوم، الأسبوع، الشهر، مؤجلة، تنتظر إجراءً، مكتملة).
  Future<JudgeDocketCounts> docketCounts({
    String? assignedJudgeRef,
    String? courtId,
    String? circuitName,
    String? referenceDateUtc,
  }) async {
    final refUtc = DateTime.tryParse(referenceDateUtc ?? '')?.toUtc() ??
        DateTime.now().toUtc();
    final base = await _fetchBaseRows(
      assignedJudgeRef: assignedJudgeRef,
      courtId: courtId,
      circuitName: circuitName,
    );

    var today = 0;
    var week = 0;
    var month = 0;
    var postponed = 0;
    var awaiting = 0;
    var completed = 0;

    for (final r in base) {
      if (_isInTimeScope(r.nextHearingAtUtc, JudgeDocketTimeScope.today, refUtc)) {
        today++;
      }
      if (_isInTimeScope(r.nextHearingAtUtc, JudgeDocketTimeScope.thisWeek, refUtc)) {
        week++;
      }
      if (_isInTimeScope(r.nextHearingAtUtc, JudgeDocketTimeScope.thisMonth, refUtc)) {
        month++;
      }
      if (r.isPostponed) postponed++;
      if (r.isAwaitingAction) awaiting++;
      if (r.isCompleted) completed++;
    }

    return JudgeDocketCounts(
      total: base.length,
      today: today,
      thisWeek: week,
      thisMonth: month,
      postponed: postponed,
      awaitingAction: awaiting,
      completed: completed,
    );
  }

  /// قوائم المحاكم والدوائر المتاحة لملء قوائم التصفية في الواجهة.
  Future<List<Map<String, Object?>>> availableCourts() async {
    _requireCourtVault();
    return (await _db
            .customSelect(
              'SELECT DISTINCT e.court_id, crt.name AS court_name '
              'FROM court_registry_entries e '
              'LEFT JOIN courts crt ON crt.court_id = e.court_id '
              'WHERE e.court_id IS NOT NULL ORDER BY crt.name',
            )
            .get())
        .map((r) => r.data)
        .toList();
  }

  Future<List<String>> availableCircuits({String? courtId}) async {
    _requireCourtVault();
    final sql = (courtId == null || courtId.trim().isEmpty)
        ? 'SELECT DISTINCT circuit_name FROM court_registry_entries '
            'WHERE circuit_name IS NOT NULL ORDER BY circuit_name'
        : 'SELECT DISTINCT circuit_name FROM court_registry_entries '
            'WHERE court_id = ? AND circuit_name IS NOT NULL ORDER BY circuit_name';
    final vars = (courtId == null || courtId.trim().isEmpty)
        ? <Variable<Object>>[]
        : [Variable.withString(courtId.trim())];
    final rows = await _db.customSelect(sql, variables: vars).get();
    return rows.map((r) => r.read<String>('circuit_name')).toList();
  }

  static String _csvEscape(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuotes) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// تصدير جدول القضايا المصفى بصيغة CSV دون إنترنت للطباعة أو المراجعة.
  Future<String> exportDocketCsv(JudgeDocketFilter filter) async {
    final rows = await listDocket(filter);
    final buf = StringBuffer();
    buf.writeln('registry_no,type,next_hearing_utc,status,court,circuit');
    for (final r in rows) {
      buf.writeln(
        '${_csvEscape(r.registryNo)},${_csvEscape(r.displayTypeAr)},'
        '${_csvEscape(r.nextHearingAtUtc ?? '')},${_csvEscape(r.displayStatusAr)},'
        '${_csvEscape(r.courtName ?? '')},${_csvEscape(r.circuitName ?? '')}',
      );
    }
    return buf.toString().trimRight();
  }
}
