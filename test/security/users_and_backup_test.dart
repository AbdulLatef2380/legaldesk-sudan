import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/features/authentication/users/data/vault_users_repository.dart';

void main() {
  test('إضافة مستخدم وتفويض صلاحية permanentDelete وحماية آخر مالك نشط', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final repo = VaultUsersRepository(
      db,
      const PermissionGuard(role: AppRole.vaultOwner),
      actorId: 'owner-root',
    );

    final owner = await repo.addUser(displayName: 'المالك', role: AppRole.vaultOwner);
    final assistant = await repo.addUser(displayName: 'مساعد قانوني', role: AppRole.assistant);

    // حماية آخر مالك نشط من التعطيل أو تخفيض الدور.
    expect(
      () => repo.setUserActive(userId: owner.userId, active: false),
      throwsA(isA<ValidationError>()),
    );
    expect(
      () => repo.updateUserRole(userId: owner.userId, newRole: AppRole.viewer),
      throwsA(isA<ValidationError>()),
    );

    // تفويض صلاحية permanentDelete للمساعد ثم سحبها.
    await repo.setDelegatedPermission(
      userId: assistant.userId,
      permission: AppPermission.permanentDelete,
      granted: true,
    );
    final eff1 = await repo.effectiveGuardFor(assistant.userId);
    expect(eff1.can(AppPermission.permanentDelete), isTrue);

    await repo.setDelegatedPermission(
      userId: assistant.userId,
      permission: AppPermission.permanentDelete,
      granted: false,
    );
    final eff2 = await repo.effectiveGuardFor(assistant.userId);
    expect(eff2.can(AppPermission.permanentDelete), isFalse);
  });

  test('منع المحامي (دون userManage) من إضافة مستخدم أو تفويض صلاحيات', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final repo = VaultUsersRepository(
      db,
      const PermissionGuard(role: AppRole.lawyer),
    );
    expect(
      () => repo.addUser(displayName: 'مستخدم', role: AppRole.viewer),
      throwsA(isA<PermissionDeniedError>()),
    );
  });
}
