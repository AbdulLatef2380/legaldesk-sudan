import '../security/app_error.dart';

/// الأدوار الأساسية وفق القسم 3 و3.1 من الوثيقة.
enum AppRole {
  vaultOwner('vault_owner', 'مالك الخزينة'),
  lawyer('lawyer', 'محام'),
  assistant('assistant', 'مساعد قانوني'),
  judge('judge', 'قاض'),
  clerk('clerk', 'موظف قيد'),
  archivist('archivist', 'موظف أرشيف'),
  viewer('viewer', 'مراجع/قارئ');

  const AppRole(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// الصلاحيات الدقيقة المفروضة في طبقة Use Cases / Repository.
enum AppPermission {
  clientCreate('client.create'),
  matterCreate('matter.create'),
  caseManage('case.manage'),
  courtRegistryCreate('court_registry.create'),
  hearingMinuteDraft('hearing_minute.draft'),
  hearingMinuteApprove('hearing_minute.approve'),
  judgmentIssue('judgment.issue'),
  judgmentView('judgment.view'),
  documentView('document.view'),
  documentImport('document.import'),
  documentExport('document.export'),
  feeManage('fee.manage'),
  paymentRecord('payment.record'),
  financeView('finance.view'),
  backupCreate('backup.create'),
  permanentDelete('item.permanent_delete'),
  userManage('user.manage'),
  taskManage('task.manage');

  const AppPermission(this.code);
  final String code;
}

/// حارس الصلاحيات (RBAC) مستقل عن الواجهة.
class PermissionGuard {
  const PermissionGuard({
    required this.role,
    this.delegatedPermissions = const {},
  });

  final AppRole role;
  final Set<AppPermission> delegatedPermissions;

  static const Map<AppRole, Set<AppPermission>> _matrix = {
    AppRole.vaultOwner: {
      AppPermission.documentView,
      AppPermission.taskManage,
      AppPermission.clientCreate,
      AppPermission.matterCreate,
      AppPermission.caseManage,
      AppPermission.documentImport,
      AppPermission.documentExport,
      AppPermission.judgmentView,
      AppPermission.feeManage,
      AppPermission.paymentRecord,
      AppPermission.financeView,
      AppPermission.backupCreate,
      AppPermission.permanentDelete,
      AppPermission.userManage,
    },
    AppRole.lawyer: {
      AppPermission.documentView,
      AppPermission.taskManage,
      AppPermission.clientCreate,
      AppPermission.matterCreate,
      AppPermission.caseManage,
      AppPermission.documentImport,
      AppPermission.documentExport,
      AppPermission.feeManage,
      AppPermission.paymentRecord,
      AppPermission.financeView,
      AppPermission.backupCreate,
    },
    AppRole.assistant: {
      AppPermission.documentView,
      AppPermission.taskManage,
      AppPermission.documentImport,
    },
    AppRole.judge: {
      AppPermission.documentView,
      AppPermission.taskManage,
      AppPermission.hearingMinuteDraft,
      AppPermission.hearingMinuteApprove,
      AppPermission.judgmentIssue,
      AppPermission.judgmentView,
      AppPermission.documentExport,
    },
    AppRole.clerk: {
      AppPermission.documentView,
      AppPermission.taskManage,
      AppPermission.courtRegistryCreate,
      AppPermission.hearingMinuteDraft,
      AppPermission.judgmentView,
      AppPermission.documentImport,
    },
    AppRole.archivist: {
      AppPermission.documentImport,
    },
    AppRole.viewer: {},
  };

  bool can(AppPermission permission) {
    final base = _matrix[role] ?? const <AppPermission>{};
    return base.contains(permission) || delegatedPermissions.contains(permission);
  }

  /// يكفي امتلاك إحدى الصلاحيات؛ يُبلَّغ عن الأولى عند الرفض.
  void requireAny(List<AppPermission> permissions) {
    if (!permissions.any(can)) require(permissions.first);
  }

  void require(AppPermission permission) {
    if (!can(permission)) {
      throw PermissionDeniedError(permission.code);
    }
  }
}

/// سياسة عزل مساحات العمل (القسم 10.3):
/// تمنع دخول القاضي/موظف القيد إلى مساحة المحامي أو دخول المحامي إلى مساحة المحكمة
/// بمجرد تبديل الدور، بينما تبقى المكتبة المرجعية المشتركة متاحة للقراءة للجميع.
class WorkspaceAccessPolicy {
  const WorkspaceAccessPolicy._();

  static const Set<String> lawyerWorkspaceRoles = {
    'vault_owner',
    'lawyer',
    'assistant',
    'archivist',
    'viewer',
  };

  static const Set<String> courtWorkspaceRoles = {
    'vault_owner',
    'judge',
    'clerk',
    'archivist',
    'viewer',
  };

  static const Set<String> sharedLibraryReadRoles = {
    'vault_owner',
    'lawyer',
    'assistant',
    'judge',
    'clerk',
    'archivist',
    'viewer',
  };

  static bool isRoleAllowedInVault({
    required AppRole role,
    required String vaultTypeCode,
  }) =>
      switch (vaultTypeCode) {
        'law_office' => lawyerWorkspaceRoles.contains(role.code),
        'court_registry' => courtWorkspaceRoles.contains(role.code),
        'personal_archive' => role == AppRole.vaultOwner || role == AppRole.viewer,
        _ => false,
      };

  static void requireRoleAllowedInVault({
    required AppRole role,
    required String vaultTypeCode,
  }) {
    if (!isRoleAllowedInVault(role: role, vaultTypeCode: vaultTypeCode)) {
      throw PermissionDeniedError(
        'workspace_isolation:${role.code}->$vaultTypeCode',
      );
    }
  }
}
