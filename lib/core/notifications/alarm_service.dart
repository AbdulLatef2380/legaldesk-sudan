import 'package:flutter/services.dart';

/// نتيجة جدولة منبه محلي على Android.
/// يعكس قيد Android 12+ بوضوح: قد يعمل كمنبه غير دقيق عند رفض صلاحية exact alarm.
class AlarmScheduleResult {
  const AlarmScheduleResult({
    required this.scheduled,
    required this.exact,
    required this.permissionRequired,
  });

  final bool scheduled;
  final bool exact;
  final bool permissionRequired;
}

abstract class AlarmService {
  Future<bool> canScheduleExactAlarms();
  Future<void> openExactAlarmSettings();
  Future<AlarmScheduleResult> scheduleReminder({
    required int alarmId,
    required DateTime fireAtUtc,
    required String title,
    String body = 'لديك تذكير محلي مستحق داخل التطبيق.',
    bool sound = true,
    bool vibrate = true,
  });
  Future<void> cancelReminder(int alarmId);
}

class MethodChannelAlarmService implements AlarmService {
  const MethodChannelAlarmService();

  static const MethodChannel _channel =
      MethodChannel('com.legaldesk.sudan/alarms');

  @override
  Future<bool> canScheduleExactAlarms() async =>
      (await _channel.invokeMethod<bool>('canScheduleExactAlarms')) ?? false;

  @override
  Future<void> openExactAlarmSettings() async {
    await _channel.invokeMethod<void>('openExactAlarmSettings');
  }

  @override
  Future<AlarmScheduleResult> scheduleReminder({
    required int alarmId,
    required DateTime fireAtUtc,
    required String title,
    String body = 'لديك تذكير محلي مستحق داخل التطبيق.',
    bool sound = true,
    bool vibrate = true,
  }) async {
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'scheduleReminder',
      {
        'alarmId': alarmId,
        'triggerAtEpochMillis': fireAtUtc.toUtc().millisecondsSinceEpoch,
        'title': title,
        // وفق NFR-10: لا يُرسل محتوى حساس أو أسماء عملاء في نص الإشعار افتراضياً.
        'body': body,
        'sound': sound,
        'vibrate': vibrate,
      },
    );
    return AlarmScheduleResult(
      scheduled: (res?['scheduled'] as bool?) ?? false,
      exact: (res?['exact'] as bool?) ?? false,
      permissionRequired: (res?['permissionRequired'] as bool?) ?? false,
    );
  }

  @override
  Future<void> cancelReminder(int alarmId) async {
    await _channel.invokeMethod<void>('cancelReminder', {'alarmId': alarmId});
  }
}
