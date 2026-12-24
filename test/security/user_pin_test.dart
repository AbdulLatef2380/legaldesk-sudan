import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/features/authentication/users/data/user_pin_repository.dart';
import 'package:legaldesk/features/authentication/users/data/vault_users_repository.dart';

void main() {
  const owner = PermissionGuard(role: AppRole.vaultOwner);

  test('التسجيل الأول للمالك فقط ثم التحقق والقفل المؤقت', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final users = VaultUsersRepository(db, owner);
    final a = await users.addUser(displayName: 'مالك', role: AppRole.vaultOwner);
    final b = await users.addUser(displayName: 'مالك ثان', role: AppRole.vaultOwner);
    final pins = UserPinRepository(db);

    await pins.enrolFirstOwner(a.userId, '123456');
    await expectLater(
      pins.enrolFirstOwner(b.userId, '654321'),
      throwsA(isA<PermissionDeniedError>()),
    );
    await pins.verify(a.userId, '123456');
    for (var i = 0; i < 4; i++) {
      await expectLater(
        pins.verify(a.userId, '000000'),
        throwsA(isA<AuthenticationFailedError>()),
      );
    }
    await expectLater(
      pins.verify(a.userId, '000000'),
      throwsA(isA<RateLimitedError>()),
    );
    await expectLater(
      pins.verify(a.userId, '123456'),
      throwsA(isA<RateLimitedError>()),
    );
  });

  test('المفوَّض بإدارة المستخدمين لا يغيّر رمز المالك', () async {
    final db = VaultDb.memory();
    addTearDown(db.close);
    final a = await VaultUsersRepository(db, owner)
        .addUser(displayName: 'مالك', role: AppRole.vaultOwner);
    const delegate = PermissionGuard(
      role: AppRole.assistant,
      delegatedPermissions: {AppPermission.userManage},
    );
    await expectLater(
      UserPinRepository(db).setPin(delegate, a.userId, '111111'),
      throwsA(isA<PermissionDeniedError>()),
    );
  });
}
