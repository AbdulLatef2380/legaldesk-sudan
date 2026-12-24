import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/app_error.dart';
import '../../../core/notifications/alarm_service.dart';
import '../../../core/security/ids.dart';

class ReminderRecord {
  const ReminderRecord({
    required this.reminderId,
    required this.taskId,
    required this.fireAt,
    required this.channel,
    required this.enabled,
    this.repeatRule,
    this.taskTitle,
  });

  final String reminderId;
  final String taskId;
  final String fireAt;
  final String channel;
  final bool enabled;
  final String? repeatRule;
  final String? taskTitle;

  static ReminderRecord fromRow(Map<String, Object?> r) => ReminderRecord(
        reminderId: r['reminder_id']! as String,
        taskId: r['task_id']! as String,
        fireAt: r['fire_at']! as String,
        channel: (r['channel'] as String?) ?? 'notification',
        enabled: (r['enabled'] as int? ?? 1) == 1,
        repeatRule: r['repeat_rule'] as String?,
        taskTitle: r['task_title'] as String?,
      );
}

/// مستودع التذكيرات المحلية: يحفظ في جدول reminders ويجدول عبر AlarmService.
class ReminderRepository {
  ReminderRepository(
    this._db,
    this._alarms, {
    required this.guard,
    this.actorId = 'local',
  });

  final PermissionGuard guard;

  final VaultDb _db;
  final AlarmService _alarms;
  final String actorId;

  /// معرف منبه ثابت بين مرات التشغيل (FNV-1a)، لأن String.hashCode غير مضمون.
  int _alarmIdFromUuid(String uuid) {
    var h = 0x811c9dc5;
    for (final c in uuid.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    final id = h & 0x7fffffff;
    return id == 0 ? 1 : id;
  }

  /// إعادة جدولة كل التذكيرات المفعلة المستقبلية.
  Future<void> rescheduleAll() async {
    final now = DateTime.now().toUtc();
    for (final r in await listAll()) {
      final at = DateTime.tryParse(r.fireAt);
      if (!r.enabled || at == null || !at.isAfter(now)) continue;
      final flags = await _db.customSelect(
        'SELECT sound_enabled, vibration_enabled FROM reminders WHERE reminder_id = ?',
        variables: [Variable.withString(r.reminderId)],
      ).getSingle();
      await _alarms.scheduleReminder(
        alarmId: _alarmIdFromUuid(r.reminderId),
        fireAtUtc: at,
        title: 'تذكير محلي',
        sound: (flags.data['sound_enabled'] as int?) != 0,
        vibrate: (flags.data['vibration_enabled'] as int?) != 0,
      );
    }
  }

  /// إلغاء التذكيرات المرتبطة بجلسة (عند تغيير موعدها).
  Future<int> cancelForHearing(String hearingId) async {
    guard.requireAny(const [
      AppPermission.taskManage,
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
      AppPermission.hearingMinuteDraft,
    ]);
    final rows = await _db.customSelect(
      'SELECT r.reminder_id FROM reminders r JOIN tasks t ON t.task_id = r.task_id '
      "WHERE t.linked_entity_type = 'hearing' AND t.linked_entity_id = ? AND r.enabled = 1",
      variables: [Variable.withString(hearingId)],
    ).get();
    for (final r in rows) {
      await _cancel(r.data['reminder_id'] as String);
    }
    return rows.length;
  }

  Future<AlarmScheduleResult> schedule({
    required String taskId,
    required DateTime fireAtUtc,
    String genericTitle = 'تذكير محلي',
    String? repeatRule,
  }) async {
    guard.require(AppPermission.taskManage);
    if (fireAtUtc.toUtc().isBefore(DateTime.now().toUtc())) {
      throw const ValidationError('وقت التذكير يجب أن يكون في المستقبل.');
    }
    final reminderId = newUuidV4();
    final now = nowUtcIso();
    final alarmId = _alarmIdFromUuid(reminderId);

    final result = await _alarms.scheduleReminder(
      alarmId: alarmId,
      fireAtUtc: fireAtUtc,
      title: genericTitle,
    );

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO reminders(reminder_id, task_id, fire_at, channel, enabled, repeat_rule, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(reminderId),
          Variable.withString(taskId),
          Variable.withString(fireAtUtc.toUtc().toIso8601String()),
          Variable.withString(result.exact ? 'exact_alarm' : 'inexact_alarm'),
          Variable.withInt(result.scheduled ? 1 : 0),
          Variable<String>(repeatRule),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'reminder.schedule',
        entityType: 'reminder',
        entityId: reminderId,
        actorId: actorId,
      );
    });
    return result;
  }

  Future<void> cancel(String reminderId) async {
    guard.require(AppPermission.taskManage);
    await _cancel(reminderId);
  }

  Future<void> _cancel(String reminderId) async {
    await _alarms.cancelReminder(_alarmIdFromUuid(reminderId));
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE reminders SET enabled = 0 WHERE reminder_id = ?',
        variables: [Variable.withString(reminderId)],
      );
      await _db.logAudit(
        action: 'reminder.cancel',
        entityType: 'reminder',
        entityId: reminderId,
        actorId: actorId,
      );
    });
  }

  /// إكمال المهمة يلغي تذكيراتها المفعلة؛ إعادة فتحها لا تعيد جدولتها.
  Future<void> setTaskDone(String taskId, {required bool done}) async {
    guard.require(AppPermission.taskManage);
    if (done) {
      final rows = await _db.customSelect(
        'SELECT reminder_id FROM reminders WHERE task_id = ? AND enabled = 1',
        variables: [Variable.withString(taskId)],
      ).get();
      for (final r in rows) {
        await _cancel(r.data['reminder_id'] as String);
      }
    }
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE tasks SET status = ?, updated_at = ? WHERE task_id = ?',
        variables: [
          Variable.withString(done ? 'done' : 'pending'),
          Variable.withString(nowUtcIso()),
          Variable.withString(taskId),
        ],
      );
      await _db.logAudit(
        action: done ? 'task.complete' : 'task.reopen',
        entityType: 'task',
        entityId: taskId,
        actorId: actorId,
      );
    });
  }

  Future<List<ReminderRecord>> listAll() async => (await _db
          .customSelect('SELECT r.*, t.title AS task_title FROM reminders r '
              'LEFT JOIN tasks t ON t.task_id = r.task_id '
              "WHERE ${_db.taskScope('t')} ORDER BY r.fire_at ASC")
          .get())
      .map((r) => ReminderRecord.fromRow(r.data))
      .toList();
}
