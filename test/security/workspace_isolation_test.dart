import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';

void main() {
  test('منع القاضي وموظف القيد من دخول مساحة المحامي (law_office)', () {
    expect(
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: AppRole.judge,
        vaultTypeCode: 'law_office',
      ),
      isFalse,
    );
    expect(
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: AppRole.clerk,
        vaultTypeCode: 'law_office',
      ),
      isFalse,
    );
    expect(
      () => WorkspaceAccessPolicy.requireRoleAllowedInVault(
        role: AppRole.judge,
        vaultTypeCode: 'law_office',
      ),
      throwsA(isA<PermissionDeniedError>()),
    );
  });

  test('منع المحامي والمساعد القانوني من دخول مساحة المحكمة (court_registry)', () {
    expect(
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: AppRole.lawyer,
        vaultTypeCode: 'court_registry',
      ),
      isFalse,
    );
    expect(
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: AppRole.assistant,
        vaultTypeCode: 'court_registry',
      ),
      isFalse,
    );
  });

  test('السماح بالأدوار الصحيحة داخل كل مساحة عمل مستقلة', () {
    expect(
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: AppRole.lawyer,
        vaultTypeCode: 'law_office',
      ),
      isTrue,
    );
    expect(
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: AppRole.judge,
        vaultTypeCode: 'court_registry',
      ),
      isTrue,
    );
    expect(
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: AppRole.clerk,
        vaultTypeCode: 'court_registry',
      ),
      isTrue,
    );
  });
}
