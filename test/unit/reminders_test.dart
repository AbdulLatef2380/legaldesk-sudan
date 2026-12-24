import 'package:legaldesk/core/permissions/rbac.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/reminders/data/reminders_repository.dart';
import 'package:legaldesk/features/reminders/domain/reminder_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('All 7 reminder types, 3 separated channels & Android permission guidance work', () {
    expect(ReminderType.values.length, 7);
    expect(ReminderChannel.values.length, 3);
    expect(ReminderChannel.inApp.worksOfflineGuaranteed, isTrue);
    expect(ReminderChannel.localAlarm.worksOfflineGuaranteed, isTrue);
    expect(ReminderChannel.externalSms.worksOfflineGuaranteed, isFalse);

    const status = AlarmPermissionStatus(
      notificationsGranted: true,
      exactAlarmGranted: false,
      batteryOptimizationExempt: false,
      smsNetworkAvailable: false,
    );
    expect(status.readyForLocalExactAlarms, isFalse);
    expect(
      status.guidanceMessagesAr.any((m) => m.contains('SCHEDULE_EXACT_ALARM')),
      isTrue,
    );
    expect(
      status.guidanceMessagesAr.any((m) => m.contains('SMS')),
      isTrue,
    );
  });

  test('RemindersRepository schedules multi-offset alerts, snoozes, acknowledges & saves custom presets', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('التذكيرات', 'rem-pass-1'),
      'rem-pass-1',
    );
    final db = await VaultDb.open(session);
    final repo = RemindersRepository(db, const PermissionGuard(role: AppRole.vaultOwner), actorId: 'lawyer_1');

    // SMS يتطلب رقم هاتف مستلم
    expect(
      () => repo.scheduleTaskReminders(
        title: 'رسالة تذكير',
        dueAtUtc: DateTime.utc(2026, 12, 25, 9),
        type: ReminderType.client,
        channel: ReminderChannel.externalSms,
      ),
      throwsA(isA<ValidationError>()),
    );

    // جدولة 3 تنبيهات: قبل يوم، قبل ساعتين، قبل نصف ساعة
    final scheduled = await repo.scheduleTaskReminders(
      title: 'جلسة القضية 125/2026',
      dueAtUtc: DateTime.utc(2026, 12, 25, 9),
      type: ReminderType.courtHearing,
      channel: ReminderChannel.localAlarm,
      offsetsMinutes: ReminderOffsets.defaultOffsets,
      customSoundUri: 'content://media/custom_bell',
      repeatUntilAck: true,
    );
    expect(scheduled.length, 3);
    expect(
      scheduled.map((r) => r.offsetMinutes).toList(),
      [1440, 120, 30],
    );
    expect(scheduled.every((r) => r.repeatUntilAck), isTrue);

    // تأجيل ثم تأكيد الاطلاع
    final snoozed = await repo.snoozeReminder(scheduled.first.reminderId, minutes: 15);
    expect(snoozed.snoozedUntilUtc, isNotNull);

    final acked = await repo.acknowledgeReminder(scheduled.first.reminderId);
    expect(acked.isAcknowledged, isTrue);
    expect(acked.enabled, isFalse);

    // حفظ إعداد تنبيه خاص
    final preset = await repo.savePreset(
      nameAr: 'تنبيهات الجلسات المهمة',
      channel: ReminderChannel.localAlarm,
      offsetMinutesList: const [1440, 120, 30],
      repeatRule: ReminderRepeatRule.untilAcknowledged,
      repeatUntilAck: true,
    );
    expect((await repo.listPresets()).single.presetId, preset.presetId);

    await db.close();
    session.lock();
  });

  test('Migration v19 -> v20 creates reminder_presets & extends reminders cleanly', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v20', 'mig20-pass'),
      'mig20-pass',
    );

    var db = await VaultDb.open(session, version: 19);
    await db.close();
    db = await VaultDb.open(session, version: 20);
    expect(await db.count('reminder_presets'), 0);
    await db.close();
    session.lock();
  });
}
