import 'dart:convert';

/// أنواع التذكيرات السبعة المستقلة (قسم 8).
enum ReminderType {
  courtHearing('court_hearing', 'جلسة قضائية', 'موعد جلسة القضية'),
  legalDeadline('legal_deadline', 'موعد قانوني', 'موعد إجراء أو تقديم مستند'),
  task('task', 'مهمة', 'إعداد مذكرة'),
  client('client', 'عميل', 'التواصل مع العميل'),
  documentExpiry('document_expiry', 'مستند', 'انتهاء صلاحية مستند'),
  followUp('follow_up', 'متابعة', 'مراجعة ملف'),
  administrative('administrative', 'إداري', 'موعد تسديد رسوم أو مستحق');

  const ReminderType(this.code, this.labelAr, this.exampleAr);
  final String code;
  final String labelAr;
  final String exampleAr;

  static ReminderType fromCode(String? code) =>
      ReminderType.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ReminderType.task,
      );
}

/// قنوات التسليم الثلاث منفصلة صراحةً:
/// 1) إشعار داخل التطبيق.
/// 2) تنبيه محلي بصوت الهاتف (يعمل بلا إنترنت، مع مراعاة صلاحيات Android للمنبهات الدقيقة).
/// 3) رسالة SMS خارجية (تتطلب شبكة خلوية وخدمة الرسائل ولا يمكن ضمانها بلا شبكة).
enum ReminderChannel {
  inApp('in_app', 'إشعار داخل التطبيق', true),
  localAlarm('local_alarm', 'تنبيه محلي بصوت الهاتف', true),
  externalSms('external_sms', 'رسالة SMS خارجية', false);

  const ReminderChannel(this.code, this.labelAr, this.worksOfflineGuaranteed);
  final String code;
  final String labelAr;
  final bool worksOfflineGuaranteed;

  static ReminderChannel fromCode(String? code) =>
      ReminderChannel.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ReminderChannel.localAlarm,
      );
}

/// قواعد التكرار المدعومة للتنبيه.
enum ReminderRepeatRule {
  none('none', 'بدون تكرار'),
  daily('daily', 'يومياً'),
  weekly('weekly', 'أسبوعياً'),
  untilAcknowledged('until_ack', 'متكرر حتى تأكيد الاطلاع');

  const ReminderRepeatRule(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ReminderRepeatRule fromCode(String? code) =>
      ReminderRepeatRule.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ReminderRepeatRule.none,
      );
}

/// أوقات التنبيه الافتراضية قبل الموعد (بالدقائق).
class ReminderOffsets {
  static const int oneDayBefore = 1440;
  static const int twoHoursBefore = 120;
  static const int thirtyMinutesBefore = 30;
  static const List<int> defaultOffsets = [
    oneDayBefore,
    twoHoursBefore,
    thirtyMinutesBefore,
  ];
}

/// سجل تذكير واحد مرتبط بمهمة داخل `tasks`.
class ReminderRecord {
  const ReminderRecord({
    required this.reminderId,
    required this.taskId,
    required this.type,
    required this.channel,
    required this.fireAtUtc,
    required this.enabled,
    required this.soundEnabled,
    required this.vibrationEnabled,
    required this.repeatRule,
    required this.repeatUntilAck,
    required this.offsetMinutes,
    required this.createdAt,
    this.taskTitle,
    this.customSoundUri,
    this.snoozedUntilUtc,
    this.acknowledgedAtUtc,
    this.acknowledgedBy,
    this.externalRecipientPhone,
  });

  final String reminderId;
  final String taskId;
  final String? taskTitle;
  final ReminderType type;
  final ReminderChannel channel;
  final String fireAtUtc;
  final bool enabled;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final String? customSoundUri;
  final ReminderRepeatRule repeatRule;
  final bool repeatUntilAck;
  final int offsetMinutes;
  final String? snoozedUntilUtc;
  final String? acknowledgedAtUtc;
  final String? acknowledgedBy;
  final String? externalRecipientPhone;
  final String createdAt;

  bool get isAcknowledged => acknowledgedAtUtc != null;
}

/// إعداد تنبيه مخصّص يحفظه المستخدم ويعيد استخدامه.
class ReminderPreset {
  const ReminderPreset({
    required this.presetId,
    required this.nameAr,
    required this.channel,
    required this.offsetMinutesList,
    required this.soundEnabled,
    required this.vibrationEnabled,
    required this.repeatRule,
    required this.repeatUntilAck,
    required this.createdAt,
    this.customSoundUri,
  });

  final String presetId;
  final String nameAr;
  final ReminderChannel channel;
  final List<int> offsetMinutesList;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final String? customSoundUri;
  final ReminderRepeatRule repeatRule;
  final bool repeatUntilAck;
  final String createdAt;

  static String encodeOffsets(List<int> list) => jsonEncode(list);

  static List<int> decodeOffsets(String raw) {
    try {
      final d = jsonDecode(raw);
      if (d is List<dynamic>) {
        return d.map((e) => (e as num).toInt()).toList();
      }
    } catch (_) {}
    return ReminderOffsets.defaultOffsets;
  }
}

/// حالة صلاحيات Android للمنبهات الدقيقة والإشعارات مع إرشادات عربية واضحة للمستخدم.
class AlarmPermissionStatus {
  const AlarmPermissionStatus({
    required this.notificationsGranted,
    required this.exactAlarmGranted,
    required this.batteryOptimizationExempt,
    required this.smsNetworkAvailable,
  });

  final bool notificationsGranted;
  final bool exactAlarmGranted;
  final bool batteryOptimizationExempt;
  final bool smsNetworkAvailable;

  bool get readyForLocalExactAlarms =>
      notificationsGranted && exactAlarmGranted;

  List<String> get guidanceMessagesAr {
    final out = <String>[];
    if (!notificationsGranted) {
      out.add('يرجى تفعيل صلاحية الإشعارات للتطبيق حتى تظهر التنبيهات المحلية.');
    }
    if (!exactAlarmGranted) {
      out.add(
        'يفرض Android الحديث صلاحية خاصة للمنبهات الدقيقة (SCHEDULE_EXACT_ALARM)؛ يرجى السماح بالتنبيهات الدقيقة من إعدادات النظام.',
      );
    }
    if (!batteryOptimizationExempt) {
      out.add(
        'يُنصح باستثناء التطبيق من تحسين البطارية لتجنب تأخر تنبيهات الجلسات.',
      );
    }
    if (!smsNetworkAvailable) {
      out.add(
        'لا تتوفر شبكة خلوية حالياً؛ تعمل التنبيهات المحلية بلا إنترنت، بينما لا يمكن ضمان إرسال رسائل SMS خارجية دون شبكة وخدمة رسائل.',
      );
    }
    return out;
  }
}
