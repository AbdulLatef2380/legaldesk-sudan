/// بريد المطور. يمكن تغييره عند البناء: --dart-define=LEGALDESK_SUPPORT_EMAIL=...
const String kSupportEmail = String.fromEnvironment('LEGALDESK_SUPPORT_EMAIL',
    defaultValue: 'xwenbrr@gmail.com');

enum ReportType {
  technical('مشكلة تقنية أو تعطل'),
  legalText('خطأ في نص قانوني أو مرجع'),
  brokenLink('مصدر أو رابط لا يعمل'),
  outdated('معلومة قديمة أو تعديل تشريعي غير مدرج'),
  security('مشكلة أمنية أو خصوصية'),
  suggestion('اقتراح أو طلب تحسين');

  const ReportType(this.labelAr);
  final String labelAr;
}

const _d = r'[0-9\u0660-\u0669\u06F0-\u06F9]';

/// تنقية احتياطية. لا تكشف أسماء الأشخاص ولا كل معلومة حساسة.
String sanitizeReportText(String input) {
  var s = input;
  void cut(String pattern, String label) => s = s.replaceAll(
      RegExp(pattern, caseSensitive: false, unicode: true), label);
  cut(r'(password|passwd|pin|token|secret|key|كلمة المرور|الرمز)\s*[:=]\s*\S+', '[سر محذوف]');
  cut(r'[^\s@<>]+@[^\s@<>]+\.[a-z]{2,}', '[بريد محذوف]');
  cut(r'(content|file)://\S+', '[مسار محذوف]');
  cut(r'([a-z]:\\|/(storage|data|sdcard|home|Users)/)[^\n]*', '[مسار محذوف]');
  cut(r'[^\s/\\]+\.(pdf|docx?|xlsx?|csv|jpe?g|png|txt|rtf|zip|enc|db)(?![a-z])', '[ملف محذوف]');
  cut(r'\b[0-9a-f]{24,}\b', '[معرّف محذوف]');
  cut('\\+?$_d(?:[ \\-/]?$_d){4,}', '[رقم محذوف]');
  return s;
}

String buildReport({
  required ReportType type,
  required String description,
  required String steps,
  required String appVersion,
  String log = '',
}) {
  String clean(String v) => v.trim().isEmpty ? '—' : sanitizeReportText(v.trim());
  return [
    'بلاغ LegalDesk Sudan',
    'النوع: ${type.labelAr}',
    'إصدار التطبيق: ${appVersion.trim().isEmpty ? 'غير معروف' : appVersion.trim()}',
    'الوصف:\n${clean(description)}',
    'خطوات إعادة الحدوث:\n${clean(steps)}',
    if (log.trim().isNotEmpty) 'سجل تقني (منقّى):\n${clean(log)}',
  ].join('\n\n');
}
