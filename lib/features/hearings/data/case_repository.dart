import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/models.dart';

/// مستودع الدليل القضائي والدعاوى والجلسات والمهام (FR-006..FR-010).
class CaseRepository {
  CaseRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<String> addCourt({
    required String name,
    required String level,
    required String courtType,
    String? stateName,
    String? localityName,
    String? sourceNote,
  }) async {
    _guard.require(AppPermission.caseManage);
    final id = newUuidV4();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO courts(court_id, name, level, court_type, state_name, locality_name, active, source_note, created_at) '
        'VALUES (?,?,?,?,?,?,1,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(name.trim()),
          Variable.withString(level.trim()),
          Variable.withString(courtType.trim()),
          Variable<String>(stateName?.trim()),
          Variable<String>(localityName?.trim()),
          Variable<String>(sourceNote?.trim()),
          Variable.withString(nowUtcIso()),
        ],
      );
      await _db.logAudit(
        action: 'court.create',
        entityType: 'court',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  Future<String> createCase({
    int? matterId,
    String? courtId,
    String? externalCaseNumber,
    String? filingDate,
    required String domainCode,
    String? subject,
    String? proceduralTrack,
    String? notes,
  }) async {
    _guard.require(AppPermission.caseManage);
    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO court_cases(case_id, matter_id, court_id, external_case_number, filing_date, '
        'domain_code, subject, procedural_track, status_code, notes, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable<int>(matterId),
          Variable<String>(courtId),
          Variable<String>(externalCaseNumber?.trim()),
          Variable<String>(filingDate),
          Variable.withString(domainCode),
          Variable<String>(subject?.trim()),
          Variable<String>(proceduralTrack?.trim()),
          Variable.withString('active'),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(id),
          Variable.withString('case.opened'),
          Variable.withString(filingDate ?? now),
          Variable.withString('فتح سجل الدعوى'),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'case.create',
        entityType: 'court_case',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  Future<String> scheduleHearing({
    required String caseId,
    required String scheduledAtUtc,
    String? courtId,
    required String hearingType,
    String? notes,
  }) async {
    if (DateTime.tryParse(scheduledAtUtc.trim()) == null) {
      throw const ValidationError('تاريخ الجلسة غير صالح.');
    }
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
      AppPermission.hearingMinuteApprove,
    ]);
    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO hearings(hearing_id, case_id, scheduled_at, court_id, hearing_type, status, notes, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(caseId),
          Variable.withString(scheduledAtUtc),
          Variable<String>(courtId),
          Variable.withString(hearingType.trim()),
          Variable.withString('scheduled'),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('hearing.scheduled'),
          Variable.withString(scheduledAtUtc),
          Variable.withString('جدولة جلسة: ${hearingType.trim()}'),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'hearing.schedule',
        entityType: 'hearing',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  /// تأجيل جلسة دون محو الموعد السابق من الخط الزمني case_events (FR-009).
  Future<void> rescheduleHearing({
    required String hearingId,
    required String newScheduledAtUtc,
    required String reason,
  }) async {
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
      AppPermission.hearingMinuteApprove,
    ]);
    final existing = await _db
        .customSelect(
          'SELECT case_id, scheduled_at FROM hearings WHERE hearing_id = ?',
          variables: [Variable.withString(hearingId)],
        )
        .getSingleOrNull();
    if (existing == null) {
      throw const NotFoundError('الجلسة غير موجودة.');
    }
    final caseId = existing.read<String>('case_id');
    final oldAt = existing.read<String>('scheduled_at');
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customUpdate(
        "UPDATE hearings SET scheduled_at = ?, next_date = ?, status = 'rescheduled', updated_at = ? "
        'WHERE hearing_id = ?',
        variables: [
          Variable.withString(newScheduledAtUtc),
          Variable.withString(newScheduledAtUtc),
          Variable.withString(now),
          Variable.withString(hearingId),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('hearing.rescheduled'),
          Variable.withString(newScheduledAtUtc),
          Variable.withString('تغيير موعد الجلسة من $oldAt إلى $newScheduledAtUtc — السبب: ${reason.trim()}'),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'hearing.reschedule',
        entityType: 'hearing',
        entityId: hearingId,
        actorId: actorId,
        reason: reason.trim(),
      );
    });
  }

  Future<String> addTask({
    required String title,
    String? details,
    String? dueAtUtc,
    String priority = 'normal',
    String? linkedEntityType,
    String? linkedEntityId,
  }) async {
    _guard.require(AppPermission.taskManage);
    final clean = title.trim();
    if (clean.isEmpty) throw const ValidationError('عنوان المهمة مطلوب.');
    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO tasks(task_id, title, details, due_at, priority, status, '
        'linked_entity_type, linked_entity_id, assigned_to, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(clean),
          Variable<String>(details?.trim()),
          Variable<String>(dueAtUtc),
          Variable.withString(priority),
          Variable.withString('pending'),
          Variable<String>(linkedEntityType),
          Variable<String>(linkedEntityId),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'task.create',
        entityType: 'task',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  Future<List<HearingRecord>> listHearings() async => (await _db
          .customSelect("SELECT * FROM hearings WHERE case_id IN (SELECT case_id FROM court_cases WHERE ${_db.caseScope('court_cases')}) ORDER BY scheduled_at ASC")
          .get())
      .map((r) => HearingRecord.fromRow(r.data))
      .toList();

  Future<List<TaskRecord>> listTasks() async => (await _db
          .customSelect("SELECT * FROM tasks WHERE ${_db.taskScope('tasks')} ORDER BY created_at DESC")
          .get())
      .map((r) => TaskRecord.fromRow(r.data))
      .toList();

  Future<List<CourtCaseRecord>> listCases() async => (await _db
          .customSelect("SELECT * FROM court_cases WHERE ${_db.caseScope('court_cases')} ORDER BY created_at DESC")
          .get())
      .map((r) => CourtCaseRecord.fromRow(r.data))
      .toList();

  Future<List<Map<String, Object?>>> listCaseEvents(String caseId) async =>
      (await _db
              .customSelect(
                'SELECT * FROM case_events WHERE case_id = ? ORDER BY created_at ASC',
                variables: [Variable.withString(caseId)],
              )
              .get())
          .map((r) => r.data)
          .toList();
}
