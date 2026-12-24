/// اختصارات الشاشة الرئيسية السريعة (قسم 9.1).
enum QuickShortcutId {
  importDocument('import_document', 'استيراد مستند', 'Import Document'),
  newLegalDraft('new_legal_draft', 'محرّر المستندات وOCR', 'Editor & OCR'),
  courtDocket('court_docket', 'جدول القضايا', 'Case Docket'),
  reminders('reminders', 'التذكيرات والمهام', 'Reminders & Tasks'),
  knowledgeLibrary('knowledge_library', 'المكتبة القانونية', 'Legal Library'),
  recycleBin('recycle_bin', 'سلة المحذوفات', 'Recycle Bin');

  const QuickShortcutId(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

class DashboardItemSummary {
  const DashboardItemSummary({
    required this.id,
    required this.title,
    this.subtitle,
    this.timestampIso,
  });

  final String id;
  final String title;
  final String? subtitle;
  final String? timestampIso;
}

/// لقطة بيانات الشاشة الرئيسية الحية من قاعدة البيانات (دون أي أرقام ثابتة/مختلقة).
class HomeDashboardSnapshot {
  const HomeDashboardSnapshot({
    required this.mattersCount,
    required this.activeCasesCount,
    required this.todayHearings,
    required this.upcomingDeadlines,
    required this.recentDocuments,
    required this.pendingTasks,
    required this.recentActivities,
  });

  final int mattersCount; // 1) عدد الملفات القانونية
  final int activeCasesCount; // 2) عدد القضايا النشطة
  final List<DashboardItemSummary> todayHearings; // 3) جلسات اليوم
  final List<DashboardItemSummary> upcomingDeadlines; // 4) المواعيد القادمة
  final List<DashboardItemSummary> recentDocuments; // 5) المستندات المضافة حديثاً
  final List<DashboardItemSummary> pendingTasks; // 6) المهام المعلقة
  final List<DashboardItemSummary> recentActivities; // 7) آخر العمليات
}
