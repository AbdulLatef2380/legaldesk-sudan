import '../../../core/theme/device_prefs.dart';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../domain/reminder_models.dart';

/// مستودع **8. نظام التذكيرات والتنبيهات** المستقل.
/// يفصل صراحةً بين: إشعار داخل التطبيق (`in_app`)، وتنبيه محلي بصوت الهاتف (`local_alarm`)،
/// ورسالة SMS خارجية (`external_sms`) غير مضمونة بلا شبكة خلوية.
class RemindersRepository {
  RemindersRepository(this._db, this._guard, {this.actorId = 'local'});

  final PermissionGuard _guard;

  final VaultDb _db;
  final String actorId;

  /// إنشاء مهمة وتذكيرات متعددة الأوقات قبل الموعد (مثل: قبل يوم، قبل ساعتين، قبل نصف ساعة).
  Future<List<ReminderRecord>> scheduleTaskReminders({
    required String title,
    required DateTime dueAtUtc,
    required ReminderType type,
    ReminderChannel channel = ReminderChannel.localAlarm,
    List<int>? offsetsMinutes,
    String? details,
    String priority = 'normal',
    String? linkedEntityType,
    String? linkedEntityId,
    bool soundEnabled = true,
    bool vibrationEnabled = true,
    String? customSoundUri,
    ReminderRepeatRule repeatRule = ReminderRepeatRule.none,
    bool repeatUntilAck = false,
    String? externalRecipientPhone,
  }) async {
    _guard.require(AppPermission.taskManage);
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw const ValidationError('عنوان المهمة/التذكير مطلوب.');
    }
    if (channel == ReminderChannel.externalSms &&
        (externalRecipientPhone == null ||
            externalRecipientPhone.trim().isEmpty)) {
      throw const ValidationError(
        'رقم الهاتف المستلم مطلوب لقناة رسالة SMS الخارجية.',
      );
    }

    final taskId = newUuidV4();
    final now = nowUtcIso();
    final createdIds = <String>[];

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO tasks('
        'task_id, title, details, due_at, priority, status, linked_entity_type, linked_entity_id, created_at, updated_at'
        ") VALUES (?,?,?,?,?, 'pending', ?,?,?,?)",
        variables: [
          Variable.withString(taskId),
          Variable.withString(cleanTitle),
          Variable<String>(details?.trim()),
          Variable.withString(dueAtUtc.toUtc().toIso8601String()),
          Variable.withString(priority),
          Variable<String>(linkedEntityType),
          Variable<String>(linkedEntityId),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      final chosen = offsetsMinutes ?? DevicePrefs.deadlineOffsets;
      final effectiveOffsets = chosen.isEmpty ? const [0] : chosen;
      for (final offset in effectiveOffsets) {
        final rid = newUuidV4();
        final fireAt = dueAtUtc
            .toUtc()
            .subtract(Duration(minutes: offset < 0 ? 0 : offset))
            .toIso8601String();
        await _db.customInsert(
          'INSERT INTO reminders('
          'reminder_id, task_id, reminder_type, fire_at, channel, enabled, '
          'sound_enabled, vibration_enabled, custom_sound_uri, repeat_rule, '
          'repeat_until_ack, offset_minutes, external_recipient_phone, created_at'
          ') VALUES (?,?,?,?,?,1,?,?,?,?,?,?,?,?)',
          variables: [
            Variable.withString(rid),
            Variable.withString(taskId),
            Variable.withString(type.code),
            Variable.withString(fireAt),
            Variable.withString(channel.code),
            Variable.withInt(soundEnabled ? 1 : 0),
            Variable.withInt(vibrationEnabled ? 1 : 0),
            Variable<String>(customSoundUri?.trim()),
            Variable.withString(repeatRule.code),
            Variable.withInt(repeatUntilAck ? 1 : 0),
            Variable.withInt(offset),
            Variable<String>(externalRecipientPhone?.trim()),
            Variable.withString(now),
          ],
        );
        createdIds.add(rid);
      }

      await _db.logAudit(
        action: 'reminder.schedule.${type.code}',
        entityType: 'task',
        entityId: taskId,
        actorId: actorId,
        reason: 'channel=${channel.code};count=${createdIds.length}',
      );
    });

    final result = <ReminderRecord>[];
    for (final id in createdIds) {
      result.add(await getReminder(id));
    }
    return result;
  }

  /// استرجاع تذكير واحد مع عنوان المهمة المرتبطة.
  Future<ReminderRecord> getReminder(String reminderId) async {
    final row = await _db
        .customSelect(
          'SELECT r.*, t.title AS task_title FROM reminders r '
          'JOIN tasks t ON t.task_id = r.task_id '
          'WHERE r.reminder_id = ?',
          variables: [Variable.withString(reminderId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('التذكير غير موجود.');
    return _mapReminder(row.data);
  }

  /// تأجيل التنبيه لمدة محددة بالدقائق (Snooze).
  Future<ReminderRecord> snoozeReminder(
    String reminderId, {
    required int minutes,
  }) async {
    _guard.require(AppPermission.taskManage);
    if (minutes <= 0) {
      throw const ValidationError('مدة التأجيل يجب أن تكون أكبر من صفر.');
    }
    final until =
        DateTime.now().toUtc().add(Duration(minutes: minutes)).toIso8601String();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE reminders SET snoozed_until = ?, fire_at = ? WHERE reminder_id = ?',
        variables: [
          Variable.withString(until),
          Variable.withString(until),
          Variable.withString(reminderId),
        ],
      );
      await _db.logAudit(
        action: 'reminder.snooze',
        entityType: 'reminder',
        entityId: reminderId,
        actorId: actorId,
        reason: 'minutes=$minutes',
      );
    });
    return getReminder(reminderId);
  }

  /// تأكيد الاطلاع على التنبيه (يوقف التكرار عند تفعيل `repeat_until_ack`).
  Future<ReminderRecord> acknowledgeReminder(String reminderId) async {
    _guard.require(AppPermission.taskManage);
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE reminders SET acknowledged_at = ?, acknowledged_by = ?, enabled = 0 '
        'WHERE reminder_id = ?',
        variables: [
          Variable.withString(now),
          Variable.withString(actorId),
          Variable.withString(reminderId),
        ],
      );
      await _db.logAudit(
        action: 'reminder.acknowledge',
        entityType: 'reminder',
        entityId: reminderId,
        actorId: actorId,
      );
    });
    return getReminder(reminderId);
  }

  /// استعراض التذكيرات النشطة أو تصفية حسب النوع والقناة.
  Future<List<ReminderRecord>> listReminders({
    ReminderType? type,
    ReminderChannel? channel,
    bool onlyActive = true,
  }) async {
    final clauses = <String>['1=1'];
    final vars = <Variable<Object>>[];
    if (onlyActive) clauses.add('r.enabled = 1');
    if (type != null) {
      clauses.add('r.reminder_type = ?');
      vars.add(Variable.withString(type.code));
    }
    if (channel != null) {
      clauses.add('r.channel = ?');
      vars.add(Variable.withString(channel.code));
    }

    final rows = await _db
        .customSelect(
          'SELECT r.*, t.title AS task_title FROM reminders r '
          'JOIN tasks t ON t.task_id = r.task_id '
          'WHERE ${clauses.join(' AND ')} '
          "AND ${_db.taskScope('t')} "
          'ORDER BY r.fire_at ASC',
          variables: vars,
        )
        .get();
    return rows.map((r) => _mapReminder(r.data)).toList();
  }

  /// حفظ إعداد تنبيه خاص يعيد المستخدم استخدامه.
  Future<ReminderPreset> savePreset({
    required String nameAr,
    required ReminderChannel channel,
    required List<int> offsetMinutesList,
    bool soundEnabled = true,
    bool vibrationEnabled = true,
    String? customSoundUri,
    ReminderRepeatRule repeatRule = ReminderRepeatRule.none,
    bool repeatUntilAck = false,
  }) async {
    _guard.require(AppPermission.taskManage);
    final clean = nameAr.trim();
    if (clean.isEmpty) {
      throw const ValidationError('اسم إعداد التنبيه مطلوب.');
    }
    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.customInsert(
      'INSERT INTO reminder_presets('
      'preset_id, name_ar, channel, offsets_json, sound_enabled, vibration_enabled, '
      'custom_sound_uri, repeat_rule, repeat_until_ack, created_at, updated_at'
      ') VALUES (?,?,?,?,?,?,?,?,?,?,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(clean),
        Variable.withString(channel.code),
        Variable.withString(ReminderPreset.encodeOffsets(offsetMinutesList)),
        Variable.withInt(soundEnabled ? 1 : 0),
        Variable.withInt(vibrationEnabled ? 1 : 0),
        Variable<String>(customSoundUri?.trim()),
        Variable.withString(repeatRule.code),
        Variable.withInt(repeatUntilAck ? 1 : 0),
        Variable.withString(now),
        Variable.withString(now),
      ],
    );
    return ReminderPreset(
      presetId: id,
      nameAr: clean,
      channel: channel,
      offsetMinutesList: offsetMinutesList,
      soundEnabled: soundEnabled,
      vibrationEnabled: vibrationEnabled,
      customSoundUri: customSoundUri?.trim(),
      repeatRule: repeatRule,
      repeatUntilAck: repeatUntilAck,
      createdAt: now,
    );
  }

  Future<List<ReminderPreset>> listPresets() async {
    final rows = await _db
        .customSelect('SELECT * FROM reminder_presets ORDER BY created_at DESC')
        .get();
    return rows
        .map(
          (r) => ReminderPreset(
            presetId: r.read<String>('preset_id'),
            nameAr: r.read<String>('name_ar'),
            channel: ReminderChannel.fromCode(r.read<String>('channel')),
            offsetMinutesList:
                ReminderPreset.decodeOffsets(r.read<String>('offsets_json')),
            soundEnabled: r.read<int>('sound_enabled') == 1,
            vibrationEnabled: r.read<int>('vibration_enabled') == 1,
            customSoundUri: r.readNullable<String>('custom_sound_uri'),
            repeatRule:
                ReminderRepeatRule.fromCode(r.read<String>('repeat_rule')),
            repeatUntilAck: r.read<int>('repeat_until_ack') == 1,
            createdAt: r.read<String>('created_at'),
          ),
        )
        .toList();
  }

  ReminderRecord _mapReminder(Map<String, Object?> d) => ReminderRecord(
        reminderId: d['reminder_id']! as String,
        taskId: d['task_id']! as String,
        taskTitle: d['task_title'] as String?,
        type: ReminderType.fromCode(d['reminder_type'] as String?),
        channel: ReminderChannel.fromCode(d['channel'] as String?),
        fireAtUtc: d['fire_at']! as String,
        enabled: (d['enabled'] as int? ?? 1) == 1,
        soundEnabled: (d['sound_enabled'] as int? ?? 1) == 1,
        vibrationEnabled: (d['vibration_enabled'] as int? ?? 1) == 1,
        customSoundUri: d['custom_sound_uri'] as String?,
        repeatRule: ReminderRepeatRule.fromCode(d['repeat_rule'] as String?),
        repeatUntilAck: (d['repeat_until_ack'] as int? ?? 0) == 1,
        offsetMinutes: (d['offset_minutes'] as int?) ?? 0,
        snoozedUntilUtc: d['snoozed_until'] as String?,
        acknowledgedAtUtc: d['acknowledged_at'] as String?,
        acknowledgedBy: d['acknowledged_by'] as String?,
        externalRecipientPhone: d['external_recipient_phone'] as String?,
        createdAt: d['created_at']! as String,
      );
}
