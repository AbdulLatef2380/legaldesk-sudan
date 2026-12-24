import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/security/ids.dart';

/// رموز المستخدمين المحليين (Schema v23). لا يُخزَّن الرمز نفسه.
///
/// الرمز ضابط داخل التطبيق: من يملك كلمة مرور الخزينة ويقرأ القاعدة بأداة
/// خارجية لا يمنعه هذا الرمز.
class UserPinRepository {
  UserPinRepository(this._db);

  final VaultDb _db;
  static const int lockSeconds = 30;

  static void validate(String pin) {
    if (!RegExp(r'^[0-9]{6,12}$').hasMatch(pin)) {
      throw const ValidationError('الرمز يجب أن يكون من 6 إلى 12 رقماً.');
    }
  }

  Future<String> _hash(String pin, List<int> salt) async {
    final key = await Argon2id(
      memory: 19456,
      iterations: 2,
      parallelism: 1,
      hashLength: 32,
    ).deriveKeyFromPassword(password: pin, nonce: salt);
    return base64Encode(await key.extractBytes());
  }

  Future<bool> hasPin(String userId) async => (await _db.customSelect(
        'SELECT user_id FROM user_pins WHERE user_id = ?',
        variables: [Variable.withString(userId)],
      ).get())
          .isNotEmpty;

  Future<bool> anyActiveOwnerHasPin() async => (await _db.customSelect(
        'SELECT p.user_id FROM user_pins p JOIN local_users u ON u.user_id = p.user_id '
        "WHERE u.role_code = 'vault_owner' AND u.status = 'active'",
      ).get())
          .isNotEmpty;

  /// أول تعيين لرمز المالك، ولا يُسمح به إلا إذا لم يكن لأي مالك نشط رمز.
  Future<void> enrolFirstOwner(String userId, String pin) async {
    final owner = await _db.customSelect(
      'SELECT user_id FROM local_users '
      "WHERE user_id = ? AND role_code = 'vault_owner' AND status = 'active'",
      variables: [Variable.withString(userId)],
    ).get();
    if (owner.isEmpty || await anyActiveOwnerHasPin()) {
      throw const PermissionDeniedError('user.pin_enrol');
    }
    await _write(userId, pin, userId);
  }

  /// تعيين أو إعادة تعيين من مدير المستخدمين. رمز المالك لا يغيّره إلا مالك.
  Future<void> setPin(PermissionGuard guard, String userId, String pin) async {
    guard.require(AppPermission.userManage);
    final target = await _db.customSelect(
      'SELECT role_code FROM local_users WHERE user_id = ?',
      variables: [Variable.withString(userId)],
    ).getSingleOrNull();
    if (target == null) throw const NotFoundError('المستخدم غير موجود.');
    if (target.data['role_code'] == AppRole.vaultOwner.code &&
        guard.role != AppRole.vaultOwner) {
      throw const PermissionDeniedError('user.owner_manage');
    }
    await _write(userId, pin, _db.sessionUserId ?? 'local');
  }

  /// تغيير المستخدم لرمزه بعد إثبات الرمز الحالي (يخضع لقفل المحاولات).
  Future<void> changeOwnPin(String userId, String current, String next) async {
    if (_db.sessionUserId != userId) {
      throw const PermissionDeniedError('user.pin_change');
    }
    validate(next);
    await verify(userId, current);
    await _write(userId, next, userId);
  }

  /// يلغي المستخدم رمزه بعد إثباته.
  Future<void> removeOwnPin(String userId, String current) async {
    if (_db.sessionUserId != userId) {
      throw const PermissionDeniedError('user.pin_change');
    }
    await verify(userId, current);
    await _db.customStatement('DELETE FROM user_pins WHERE user_id = ?', [userId]);
    await _db.logAudit(
      action: 'user.pin_removed',
      entityType: 'local_user',
      entityId: userId,
      actorId: userId,
    );
  }

  Future<void> _write(String userId, String pin, String actorId) async {
    validate(pin);
    final salt = SecretKeyData.random(length: 16).bytes;
    final hash = await _hash(pin, salt);
    await _db.transaction(() async {
      await _db.customStatement(
        'INSERT OR REPLACE INTO user_pins'
        '(user_id, salt, pin_hash, failed_attempts, locked_until, updated_at) '
        'VALUES (?,?,?,0,NULL,?)',
        [userId, base64Encode(salt), hash, nowUtcIso()],
      );
      await _db.logAudit(
        action: 'user.pin_set',
        entityType: 'local_user',
        entityId: userId,
        actorId: actorId,
      );
    });
  }

  /// حد المحاولات من الإعدادات (failed_attempts_limit)، وإلا 5.
  Future<int> _limit() async {
    final row = await _db
        .customSelect('SELECT failed_attempts_limit AS l FROM app_settings WHERE id = 1')
        .getSingleOrNull();
    return ((row?.data['l'] as int?) ?? 5).clamp(3, 10);
  }

  /// يعيد بصمت عند النجاح، ويرمي خطأ عند الرفض أو القفل المؤقت.
  Future<void> verify(String userId, String pin) async {
    final row = await _db.customSelect(
      'SELECT * FROM user_pins WHERE user_id = ?',
      variables: [Variable.withString(userId)],
    ).getSingleOrNull();
    if (row == null) throw const AuthenticationFailedError('لا يوجد رمز لهذا المستخدم.');
    final now = DateTime.now().toUtc();
    final until = DateTime.tryParse((row.data['locked_until'] as String?) ?? '');
    if (until != null && now.isBefore(until)) {
      throw RateLimitedError(until.difference(now).inSeconds.clamp(1, 3600));
    }
    final hash = await _hash(pin, base64Decode(row.data['salt'] as String));
    if (hash == row.data['pin_hash']) {
      await _db.customStatement(
        'UPDATE user_pins SET failed_attempts = 0, locked_until = NULL WHERE user_id = ?',
        [userId],
      );
      return;
    }
    final failures = (row.data['failed_attempts'] as int) + 1;
    final limit = await _limit();
    final seconds = failures >= limit
        ? lockSeconds * (1 << (failures - limit).clamp(0, 4))
        : 0;
    await _db.customStatement(
      'UPDATE user_pins SET failed_attempts = ?, locked_until = ? WHERE user_id = ?',
      [
        failures,
        seconds == 0 ? null : now.add(Duration(seconds: seconds)).toIso8601String(),
        userId,
      ],
    );
    await _db.logAudit(
      action: 'user.pin_failed',
      entityType: 'local_user',
      entityId: userId,
      actorId: userId,
    );
    if (seconds > 0) throw RateLimitedError(seconds);
    throw const AuthenticationFailedError('رمز المستخدم غير صحيح.');
  }
}
