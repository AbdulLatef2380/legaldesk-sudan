import '../../../../core/permissions/rbac.dart';
import '../../../../core/storage/vault.dart';
import '../../../dashboard/domain/home_dashboard_models.dart';

/// معرفات عناصر القائمة الرئيسية الـ 13 لهيكل التنقل الرئيسي.
enum NavDestinationId {
  dashboard('dashboard', 'مساحة العمل', 'Workspace'),
  clients('clients', 'العملاء', 'Clients'),
  matters('matters', 'الملفات القانونية', 'Legal Files'),
  cases('cases', 'القضايا', 'Cases'),
  hearings('hearings', 'الجلسات', 'Hearings'),
  documents('documents', 'المستندات', 'Documents'),
  reminders('reminders', 'التذكيرات', 'Reminders'),
  editor('editor', 'محرر النصوص', 'Text Editor'),
  ocr('ocr', 'استخراج النصوص', 'OCR'),
  legalLibrary('legal_library', 'المكتبة القانونية', 'Legal Library'),
  archive('archive', 'الأرشيف', 'Archive'),
  trash('trash', 'سلة المحذوفات', 'Recycle Bin'),
  settings('settings', 'الإعدادات', 'Settings');

  const NavDestinationId(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

/// مجموعات القائمة الرئيسية لتنظيم العرض الجانبي.
enum NavGroup {
  overview('overview', 'الرئيسية', 'Overview'),
  work('work', 'إدارة العمل', 'Practice'),
  docs('docs', 'المستندات والتحرير', 'Documents & Editing'),
  knowledge('knowledge', 'المعرفة والأرشفة', 'Knowledge & Archive'),
  system('system', 'النظام', 'System');

  const NavGroup(this.code, this.labelAr, this.labelEn);
  final String code;
  final String labelAr;
  final String labelEn;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

/// تعريف عنصر تنقل مع قواعد الصلاحية والدور ونوع الخزينة.
class NavMenuItem {
  const NavMenuItem({
    required this.id,
    required this.group,
    required this.allowedVaults,
    this.allowedRoles,
    this.requiredAnyPermissions = const {},
  });

  final NavDestinationId id;
  final NavGroup group;
  final Set<VaultType> allowedVaults;

  /// الأدوار المسموح لها مباشرة (إذا كانت null فجميع الأدوار مسموحة ما لم تفرض صلاحية).
  final Set<AppRole>? allowedRoles;

  /// إذا حقق المستخدم أي صلاحية من هذه الصلاحيات (بما في ذلك المفوضة) يُفتح له العنصر.
  final Set<AppPermission> requiredAnyPermissions;

  String label(bool isArabic) => id.label(isArabic);
}

/// محلّل القائمة الديناميكية حسب الدور والصلاحيات ونوع الخزينة.
class RoleBasedNavigationResolver {
  const RoleBasedNavigationResolver._();

  static const Set<VaultType> _allVaults = {
    VaultType.lawOffice,
    VaultType.courtRegistry,
    VaultType.personalArchive,
  };

  static const Set<VaultType> _lawAndCourt = {
    VaultType.lawOffice,
    VaultType.courtRegistry,
  };

  static const Set<VaultType> _lawOnly = {
    VaultType.lawOffice,
  };

  /// القائمة الرئيسية الكاملة بالترتيب المعتمد (13 عنصراً).
  static const List<NavMenuItem> allItems = [
    NavMenuItem(
      id: NavDestinationId.dashboard,
      group: NavGroup.overview,
      allowedVaults: _allVaults,
    ),
    NavMenuItem(
      id: NavDestinationId.clients,
      group: NavGroup.work,
      allowedVaults: _lawOnly,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.assistant,
        AppRole.viewer,
      },
      requiredAnyPermissions: {AppPermission.clientCreate},
    ),
    NavMenuItem(
      id: NavDestinationId.matters,
      group: NavGroup.work,
      allowedVaults: _lawOnly,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.assistant,
        AppRole.viewer,
      },
      requiredAnyPermissions: {AppPermission.matterCreate},
    ),
    NavMenuItem(
      id: NavDestinationId.cases,
      group: NavGroup.work,
      allowedVaults: _lawAndCourt,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.assistant,
        AppRole.judge,
        AppRole.clerk,
        AppRole.viewer,
      },
      requiredAnyPermissions: {
        AppPermission.caseManage,
        AppPermission.courtRegistryCreate,
        AppPermission.judgmentView,
      },
    ),
    NavMenuItem(
      id: NavDestinationId.hearings,
      group: NavGroup.work,
      allowedVaults: _lawAndCourt,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.assistant,
        AppRole.judge,
        AppRole.clerk,
        AppRole.viewer,
      },
      requiredAnyPermissions: {
        AppPermission.caseManage,
        AppPermission.hearingMinuteDraft,
        AppPermission.hearingMinuteApprove,
      },
    ),
    NavMenuItem(
      id: NavDestinationId.documents,
      group: NavGroup.docs,
      allowedVaults: _allVaults,
    ),
    NavMenuItem(
      id: NavDestinationId.reminders,
      group: NavGroup.work,
      allowedVaults: _allVaults,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.assistant,
        AppRole.judge,
        AppRole.clerk,
        AppRole.archivist,
      },
    ),
    NavMenuItem(
      id: NavDestinationId.editor,
      group: NavGroup.docs,
      allowedVaults: _allVaults,
      requiredAnyPermissions: {
        AppPermission.caseManage,
        AppPermission.hearingMinuteDraft,
        AppPermission.judgmentIssue,
        AppPermission.documentExport,
      },
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.assistant,
        AppRole.judge,
        AppRole.clerk,
      },
    ),
    NavMenuItem(
      id: NavDestinationId.ocr,
      group: NavGroup.docs,
      allowedVaults: _allVaults,
      requiredAnyPermissions: {
        AppPermission.documentImport,
        AppPermission.caseManage,
      },
    ),
    NavMenuItem(
      id: NavDestinationId.legalLibrary,
      group: NavGroup.knowledge,
      allowedVaults: _allVaults,
    ),
    NavMenuItem(
      id: NavDestinationId.archive,
      group: NavGroup.knowledge,
      allowedVaults: _allVaults,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.archivist,
        AppRole.judge,
        AppRole.clerk,
        AppRole.viewer,
      },
    ),
    NavMenuItem(
      id: NavDestinationId.trash,
      group: NavGroup.system,
      allowedVaults: _allVaults,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
        AppRole.archivist,
      },
      requiredAnyPermissions: {AppPermission.permanentDelete},
    ),
    NavMenuItem(
      id: NavDestinationId.settings,
      group: NavGroup.system,
      allowedVaults: _allVaults,
      allowedRoles: {
        AppRole.vaultOwner,
        AppRole.lawyer,
      },
      requiredAnyPermissions: {
        AppPermission.userManage,
        AppPermission.backupCreate,
      },
    ),
  ];

  /// إرجاع العناصر المسموح بها للمستخدم الحالي داخل نوع الخزينة المحدد.
  static List<NavMenuItem> resolve({
    required PermissionGuard guard,
    required VaultType vaultType,
  }) {
    return allItems.where((item) => _isAllowed(item, guard, vaultType)).toList();
  }

  /// التحقق من إمكانية الوصول إلى وجهة محددة.
  static bool canAccess(
    NavDestinationId id, {
    required PermissionGuard guard,
    required VaultType vaultType,
  }) {
    final item = allItems.firstWhere((e) => e.id == id);
    return _isAllowed(item, guard, vaultType);
  }

  /// الوجهة الافتراضية الآمنة عند فتح الخزينة أو تغيير الدور.
  static NavDestinationId defaultDestination({
    required PermissionGuard guard,
    required VaultType vaultType,
  }) {
    final allowed = resolve(guard: guard, vaultType: vaultType);
    if (allowed.any((e) => e.id == NavDestinationId.dashboard)) {
      return NavDestinationId.dashboard;
    }
    return allowed.isNotEmpty ? allowed.first.id : NavDestinationId.dashboard;
  }

  /// تحويل اختصارات الشاشة الرئيسية إلى وجهات التنقل الرئيسية.
  static NavDestinationId mapShortcut(QuickShortcutId shortcut) =>
      switch (shortcut) {
        QuickShortcutId.importDocument => NavDestinationId.documents,
        QuickShortcutId.newLegalDraft => NavDestinationId.editor,
        QuickShortcutId.courtDocket => NavDestinationId.cases,
        QuickShortcutId.reminders => NavDestinationId.reminders,
        QuickShortcutId.knowledgeLibrary => NavDestinationId.legalLibrary,
        QuickShortcutId.recycleBin => NavDestinationId.trash,
      };

  static bool _isAllowed(
    NavMenuItem item,
    PermissionGuard guard,
    VaultType vaultType,
  ) {
    // عزل صارم بين الخزائن (مثلاً: العملاء والملفات القانونية لا تظهر في سجل المحكمة).
    if (!item.allowedVaults.contains(vaultType)) {
      return false;
    }
    final hasRoleList = item.allowedRoles != null;
    final hasPermList = item.requiredAnyPermissions.isNotEmpty;

    if (!hasRoleList && !hasPermList) {
      return true;
    }
    if (hasRoleList && item.allowedRoles!.contains(guard.role)) {
      return true;
    }
    if (hasPermList &&
        item.requiredAnyPermissions.any((p) => guard.can(p))) {
      return true;
    }
    return false;
  }
}
