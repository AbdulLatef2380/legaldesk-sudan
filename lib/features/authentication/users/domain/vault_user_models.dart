import '../../../../core/permissions/rbac.dart';

/// سجل مستخدم محلي داخل الخزينة مع الصلاحيات المفوضة الخاصة به.
class VaultUserRecord {
  const VaultUserRecord({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.status,
    required this.createdAt,
    this.lastLoginAt,
    this.delegatedPermissions = const {},
  });

  final String userId;
  final String displayName;
  final AppRole role;
  final String status; // 'active' | 'inactive'
  final String createdAt;
  final String? lastLoginAt;
  final Set<AppPermission> delegatedPermissions;

  bool get isActive => status == 'active';

  static AppRole roleFromCode(String code) => AppRole.values.firstWhere(
        (r) => r.code == code,
        orElse: () => AppRole.viewer,
      );

  static AppPermission? permissionFromCode(String code) {
    for (final p in AppPermission.values) {
      if (p.code == code) return p;
    }
    return null;
  }
}
