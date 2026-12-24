/// إعادة المصادقة قبل التصدير والحذف النهائي (PRD). مغلقة افتراضياً.
class ReauthGate {
  static Future<bool> Function()? prompt;

  static Future<bool> confirm() async => await prompt?.call() ?? false;
}
