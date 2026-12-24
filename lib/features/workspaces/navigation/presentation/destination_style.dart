import 'package:flutter/material.dart';
import '../../../../core/icons/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../domain/navigation_models.dart';

/// أيقونة كل وجهة ولون منطقتها وسطر يشرحها.
extension DestinationStyle on NavDestinationId {
  IconData get icon => switch (this) {
        NavDestinationId.dashboard => AppIcons.dashboardOutlined,
        NavDestinationId.clients => AppIcons.peopleOutline,
        NavDestinationId.matters => AppIcons.folderCopyOutlined,
        NavDestinationId.cases => AppIcons.gavelOutlined,
        NavDestinationId.hearings => AppIcons.eventNoteOutlined,
        NavDestinationId.documents => AppIcons.descriptionOutlined,
        NavDestinationId.reminders => AppIcons.alarmOutlined,
        NavDestinationId.editor => AppIcons.editDocument,
        NavDestinationId.ocr => AppIcons.documentScannerOutlined,
        NavDestinationId.legalLibrary => AppIcons.menuBookOutlined,
        NavDestinationId.archive => AppIcons.archiveOutlined,
        NavDestinationId.trash => AppIcons.deleteOutline,
        NavDestinationId.settings => AppIcons.settingsOutlined,
      };

  Area get area => switch (this) {
        NavDestinationId.dashboard => Area.overview,
        NavDestinationId.clients ||
        NavDestinationId.matters ||
        NavDestinationId.cases ||
        NavDestinationId.hearings ||
        NavDestinationId.reminders =>
          Area.work,
        NavDestinationId.documents ||
        NavDestinationId.editor ||
        NavDestinationId.ocr =>
          Area.docs,
        NavDestinationId.legalLibrary || NavDestinationId.archive => Area.knowledge,
        NavDestinationId.trash || NavDestinationId.settings => Area.system,
      };

  String description(bool ar) => switch (this) {
        NavDestinationId.dashboard => ar
            ? 'ما يحتاج انتباهك اليوم: الجلسات والمواعيد والمهام.'
            : 'What needs attention today: hearings, deadlines and tasks.',
        NavDestinationId.clients => ar
            ? 'بيانات العملاء وتعاملاتهم وفحص تعارض المصالح.'
            : 'Client records, dealings and conflict checks.',
        NavDestinationId.matters => ar
            ? 'ملفات العمل الداخلية وما يتبعها من قضايا.'
            : 'Internal matter files and their cases.',
        NavDestinationId.cases => ar
            ? 'سجل القضايا حسب نوعها وحالتها.'
            : 'Cases by type and status.',
        NavDestinationId.hearings => ar
            ? 'جدول الجلسات والتسلسل الزمني لكل قضية.'
            : 'Hearing schedule and case timelines.',
        NavDestinationId.documents => ar
            ? 'المستندات المحفوظة مشفرة داخل هذه الخزينة.'
            : 'Documents stored encrypted in this vault.',
        NavDestinationId.reminders => ar
            ? 'منبهات محلية تعمل دون اتصال بالإنترنت.'
            : 'Local alarms that work offline.',
        NavDestinationId.editor => ar
            ? 'صياغة المذكرات والعقود وتصديرها.'
            : 'Draft memos and contracts, then export them.',
        NavDestinationId.ocr => ar
            ? 'استخراج النص من الصور ومراجعته في المحرر.'
            : 'Extract text from images and review it in the editor.',
        NavDestinationId.legalLibrary => ar
            ? 'التشريعات والمعاملات والمصطلحات. راجع النص الرسمي قبل الاعتماد.'
            : 'Laws, procedures and terms. Verify against official texts.',
        NavDestinationId.archive => ar
            ? 'المجلدات المحفوظة للرجوع إليها.'
            : 'Folders kept for later reference.',
        NavDestinationId.trash => ar
            ? 'المحذوفات يمكن استعادتها قبل حذفها نهائياً.'
            : 'Deleted items can be restored before permanent removal.',
        NavDestinationId.settings => ar
            ? 'المظهر والأمان والنسخ الاحتياطي.'
            : 'Appearance, security and backups.',
      };
}
