import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import '../../../core/database/db.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../users/data/user_pin_repository.dart';
import '../users/data/vault_users_repository.dart';
import '../users/domain/vault_user_models.dart';

typedef SignedInUser = ({String userId, PermissionGuard guard});

/// يحدد المستخدم المحلي الذي يعمل داخل الخزينة بعد فتحها بكلمة المرور.
///
/// يُطلب رمز المستخدم الخاص بعد اختياره. المالك الأول يعيّن رمزه هنا،
/// وبقية المستخدمين يعيّن لهم المالك رموزهم من شاشة المستخدمين.
Future<SignedInUser?> signInToVault(
  BuildContext context,
  VaultDb db,
  VaultType type, {
  required Future<String?> Function(String title, {bool hide}) ask,
  Future<bool> Function(String userId)? biometric,
}) async {
  final repo = VaultUsersRepository(
    db,
    const PermissionGuard(role: AppRole.vaultOwner),
  );
  bool allowed(VaultUserRecord u) =>
      u.status == 'active' &&
      WorkspaceAccessPolicy.isRoleAllowedInVault(
        role: u.role,
        vaultTypeCode: type.code,
      );

  var users = await repo.listUsers();
  if (!users.any((u) => u.status == 'active' && u.role == AppRole.vaultOwner)) {
    await repo.addUser(displayName: 'المالك', role: AppRole.vaultOwner);
    users = await repo.listUsers();
    if (type == VaultType.courtRegistry && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('إعداد سجل المحكمة'),
          content: const Text(
            'أضف من «الإعدادات ← المستخدمون والصلاحيات» موظف قيد (لقيد القضايا) '
            'وقاضياً (للمحاضر والأحكام)، ثم اقفل الخزينة وافتحها لاختيار المستخدم.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('فهمت'),
            ),
          ],
        ),
      );
    }
  }

  final choices = users.where(allowed).toList();
  if (choices.isEmpty || !context.mounted) return null;
  var chosen = choices.first;
  if (choices.length > 1) {
    final picked = await showDialog<VaultUserRecord>(
      context: context,
      builder: (d) => SimpleDialog(
        title: const Text('اختر المستخدم'),
        children: [
          for (final u in choices)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, u),
              child: Text('${u.displayName} — ${u.role.labelAr}'),
            ),
        ],
      ),
    );
    if (picked == null) return null;
    chosen = picked;
  }

  final pins = UserPinRepository(db);
  final hasPin = await pins.hasPin(chosen.userId);
  // البصمة بديل عن رمز المالك فقط، وبعد أن يفعّلها بنفسه على هذا الجهاز.
  final byBiometric = hasPin &&
      chosen.role == AppRole.vaultOwner &&
      biometric != null &&
      await biometric(chosen.userId);
  if (byBiometric) {
    await db.logAudit(
      action: 'user.biometric_sign_in',
      entityType: 'local_user',
      entityId: chosen.userId,
      actorId: chosen.userId,
    );
  } else if (hasPin) {
    final pin = await ask('رمز ${chosen.displayName}', hide: true);
    if (pin == null) return null;
    await pins.verify(chosen.userId, pin.trim());
  } else if (chosen.role == AppRole.vaultOwner && choices.length == 1) {
    // مستخدم وحيد بلا رمز: الرمز اختياري.
  } else if (chosen.role == AppRole.vaultOwner &&
      !await pins.anyActiveOwnerHasPin()) {
    final pin = await ask('عيّن رمزاً لـ ${chosen.displayName} (6-12 رقماً)', hide: true);
    if (pin == null) return null;
    final again = await ask('أعد إدخال الرمز', hide: true);
    if (again == null) return null;
    if (pin != again) throw const ValidationError('الرمزان غير متطابقين.');
    await pins.enrolFirstOwner(chosen.userId, pin.trim());
  } else {
    throw const AuthenticationFailedError(
      'لم يُعيَّن رمز لهذا المستخدم. يعيّنه المالك من «المستخدمون والصلاحيات».',
    );
  }
  db.sessionUserId = chosen.userId;
  db.sessionRole = chosen.role.code;

  await db.customUpdate(
    'UPDATE local_users SET last_login_at = ? WHERE user_id = ?',
    variables: [
      Variable.withString(nowUtcIso()),
      Variable.withString(chosen.userId),
    ],
  );
  return (userId: chosen.userId, guard: await repo.effectiveGuardFor(chosen.userId));
}
