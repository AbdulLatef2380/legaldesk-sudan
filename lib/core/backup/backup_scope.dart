/// نطاقات النسخ الاحتياطي المدعومة وفق القسم 11.
enum BackupScope {
  full('full', 'نسخة احتياطية كاملة (البيانات + الملفات)', 'Full Backup'),
  dataOnly('data_only', 'نسخ البيانات فقط (قاعدة البيانات)', 'Data Only'),
  filesOnly('files_only', 'نسخ الملفات والمرفقات المشفرة فقط', 'Files Only');

  const BackupScope(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

/// فحص استحقاق تذكير النسخ الاحتياطي الدوري لتفادي فقدان البيانات المحلية عند تلف الجهاز أو حذف التطبيق.
class BackupReminderPolicy {
  const BackupReminderPolicy._();

  static bool isBackupOverdue({
    required DateTime? lastBackupUtc,
    required int intervalDays,
    DateTime? nowUtc,
  }) {
    if (lastBackupUtc == null) return true;
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final safeInterval = intervalDays < 1 ? 1 : intervalDays;
    return now.difference(lastBackupUtc.toUtc()).inDays >= safeInterval;
  }

  static String warningMessageAr({
    required DateTime? lastBackupUtc,
    required int intervalDays,
  }) {
    if (lastBackupUtc == null) {
      return 'تنبيه: لم يتم إنشاء أي نسخة احتياطية مشفرة بعد. قد تضيع البيانات المحلية عند تلف الجهاز أو حذف التطبيق.';
    }
    return 'تنبيه: مرّت $intervalDays يوماً أو أكثر منذ آخر نسخة احتياطية. يُنصح بإنشاء نسخة جديدة واختبار استعادتها (على ذاكرة الهاتف أو USB OTG).';
  }
}
