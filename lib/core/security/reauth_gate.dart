/// إعادة المصادقة قبل التصدير والحذف النهائي (PRD). مغلقة افتراضياً.
class ReauthGate {
  static Future<bool> Function()? prompt;

  /// false عندما يختار المستخدم خزينة بلا قفل: لا قفل تلقائي.
  static bool lockEnabled = true;

  static Future<bool> confirm() async => await prompt?.call() ?? false;
}
