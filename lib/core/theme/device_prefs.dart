import 'dart:convert';
import 'dart:io';

/// تفضيلات غير حساسة على مستوى الجهاز.
class DevicePrefs {
  static File? _file;
  static Map<String, dynamic> _values = {};

  static Future<void> load(Directory base) async {
    _file = File('${base.path}/device_prefs.json');
    try {
      _values = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      _values = {};
    }
  }

  static int get snoozeMinutes => (_values['snooze'] as int?) ?? 15;

  /// فارغة تعني: اسأل في كل مرة.
  static String get ocrLanguage => (_values['ocr'] as String?) ?? '';

  static String get letterhead => (_values['letterhead'] as String?) ?? '';

  static List<String> get hiddenCards =>
      ((_values['hidden_cards'] as List?) ?? const ['in_trash_items'])
          .cast<String>();

  /// دقائق التنبيه قبل المواعيد القانونية.
  static List<int> get deadlineOffsets =>
      (_values['offsets'] as List?)?.cast<int>() ?? const [1440, 120, 30];

  static int get hearingLeadMinutes => (_values['hearing_lead'] as int?) ?? 1440;

  static Future<void> set(String key, Object value) async {
    _values[key] = value;
    try {
      await _file?.writeAsString(jsonEncode(_values), flush: true);
    } catch (_) {}
  }
}
