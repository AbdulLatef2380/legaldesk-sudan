import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/dashboard/domain/home_dashboard_models.dart';
import 'package:legaldesk/features/workspaces/navigation/domain/navigation_models.dart';

void main() {
  test('مالك الخزينة في مكتب المحاماة يرى جميع العناصر الـ 13', () {
    const guard = PermissionGuard(role: AppRole.vaultOwner);
    final items = RoleBasedNavigationResolver.resolve(
      guard: guard,
      vaultType: VaultType.lawOffice,
    );
    expect(items.length, 13);
    expect(
      items.map((e) => e.id).toSet(),
      NavDestinationId.values.toSet(),
    );
  });

  test('القارئ (viewer) لا يرى سلة المحذوفات ولا الإعدادات ولا المحرر ولا OCR', () {
    const guard = PermissionGuard(role: AppRole.viewer);
    final ids = RoleBasedNavigationResolver.resolve(
      guard: guard,
      vaultType: VaultType.lawOffice,
    ).map((e) => e.id).toSet();

    expect(ids.contains(NavDestinationId.dashboard), isTrue);
    expect(ids.contains(NavDestinationId.legalLibrary), isTrue);
    expect(ids.contains(NavDestinationId.trash), isFalse);
    expect(ids.contains(NavDestinationId.settings), isFalse);
    expect(ids.contains(NavDestinationId.editor), isFalse);
    expect(ids.contains(NavDestinationId.ocr), isFalse);
    expect(ids.contains(NavDestinationId.reminders), isFalse);
  });

  test('القاضي في سجل المحكمة لا يرى العملاء أو الملفات القانونية (عزل الخزائن)', () {
    const guard = PermissionGuard(role: AppRole.judge);
    final ids = RoleBasedNavigationResolver.resolve(
      guard: guard,
      vaultType: VaultType.courtRegistry,
    ).map((e) => e.id).toSet();

    expect(ids.contains(NavDestinationId.clients), isFalse);
    expect(ids.contains(NavDestinationId.matters), isFalse);
    expect(ids.contains(NavDestinationId.cases), isTrue);
    expect(ids.contains(NavDestinationId.hearings), isTrue);
    expect(ids.contains(NavDestinationId.trash), isFalse);
  });

  test('تفويض صلاحية permanentDelete يفتح سلة المحذوفات للمساعد القانوني', () {
    const guard = PermissionGuard(
      role: AppRole.assistant,
      delegatedPermissions: {AppPermission.permanentDelete},
    );
    expect(
      RoleBasedNavigationResolver.canAccess(
        NavDestinationId.trash,
        guard: guard,
        vaultType: VaultType.lawOffice,
      ),
      isTrue,
    );
    expect(
      RoleBasedNavigationResolver.canAccess(
        NavDestinationId.settings,
        guard: guard,
        vaultType: VaultType.lawOffice,
      ),
      isFalse,
    );
  });

  test('اختصارات الشاشة الرئيسية ترتبط بوجهات التنقل الصحيحة', () {
    expect(
      RoleBasedNavigationResolver.mapShortcut(QuickShortcutId.importDocument),
      NavDestinationId.documents,
    );
    expect(
      RoleBasedNavigationResolver.mapShortcut(QuickShortcutId.recycleBin),
      NavDestinationId.trash,
    );
  });
}
