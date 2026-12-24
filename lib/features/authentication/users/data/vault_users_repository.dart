import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/ids.dart';
import '../domain/vault_user_models.dart';
import 'user_pin_repository.dart';

/// مستودع إدارة المستخدمين والأدوار وتفويض الصلاحيات داخل الخزينة (Schema v22).
class VaultUsersRepository {
  VaultUsersRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<List<VaultUserRecord>> listUsers() async {
    final userRows = await _db
        .customSelect('SELECT * FROM local_users ORDER BY created_at ASC')
        .get();
    final permRows = await _db
        .customSelect('SELECT user_id, permission_code FROM user_delegated_permissions')
        .get();

    final permsByUser = <String, Set<AppPermission>>{};
    for (final r in permRows) {
      final uid = r.data['user_id'] as String;
      final code = r.data['permission_code'] as String;
      final perm = VaultUserRecord.permissionFromCode(code);
      if (perm != null) {
        permsByUser.putIfAbsent(uid, () => <AppPermission>{}).add(perm);
      }
    }

    return userRows.map((r) {
      final d = r.data;
      final uid = d['user_id'] as String;
      return VaultUserRecord(
        userId: uid,
        displayName: d['display_name'] as String,
        role: VaultUserRecord.roleFromCode(d['role_code'] as String),
        status: (d['status'] as String?) ?? 'active',
        createdAt: d['created_at'] as String,
        lastLoginAt: d['last_login_at'] as String?,
        delegatedPermissions: permsByUser[uid] ?? const {},
      );
    }).toList();
  }

  Future<void> setUserPin(String userId, String pin) =>
      UserPinRepository(_db).setPin(_guard, userId, pin);

  /// منح دور المالك أو تعديل مالك قائم محصور في المالك، لا في من فُوِّض بإدارة المستخدمين.
  Future<void> _requireOwnerFor(String? userId, [AppRole? newRole]) async {
    if (_guard.role == AppRole.vaultOwner) return;
    final isOwner = userId != null &&
        (await listUsers()).any(
          (u) => u.userId == userId && u.role == AppRole.vaultOwner,
        );
    if (isOwner || newRole == AppRole.vaultOwner) {
      throw const PermissionDeniedError('user.owner_manage');
    }
  }

  Future<VaultUserRecord> addUser({
    required String displayName,
    required AppRole role,
  }) async {
    _guard.require(AppPermission.userManage);
    await _requireOwnerFor(null, role);
    if (displayName.trim().isEmpty) {
      throw const ValidationError('اسم المستخدم مطلوب.');
    }
    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO local_users(user_id, display_name, role_code, status, created_at) '
        "VALUES (?,?,?,'active',?)",
        variables: [
          Variable.withString(id),
          Variable.withString(displayName.trim()),
          Variable.withString(role.code),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'user.create',
        entityType: 'local_user',
        entityId: id,
        actorId: actorId,
      );
    });
    return VaultUserRecord(
      userId: id,
      displayName: displayName.trim(),
      role: role,
      status: 'active',
      createdAt: now,
    );
  }

  Future<void> updateUserRole({
    required String userId,
    required AppRole newRole,
  }) async {
    _guard.require(AppPermission.userManage);
    await _requireOwnerFor(userId, newRole);
    await _db.transaction(() async {
      if (newRole != AppRole.vaultOwner) {
        await _ensureNotLastActiveOwner(userId);
      }
      await _db.customUpdate(
        'UPDATE local_users SET role_code = ? WHERE user_id = ?',
        variables: [Variable.withString(newRole.code), Variable.withString(userId)],
      );
      await _db.logAudit(
        action: 'user.role_update',
        entityType: 'local_user',
        entityId: userId,
        actorId: actorId,
      );
    });
  }

  Future<void> setUserActive({
    required String userId,
    required bool active,
  }) async {
    _guard.require(AppPermission.userManage);
    await _requireOwnerFor(userId);
    await _db.transaction(() async {
      if (!active) {
        await _ensureNotLastActiveOwner(userId);
      }
      await _db.customUpdate(
        'UPDATE local_users SET status = ? WHERE user_id = ?',
        variables: [
          Variable.withString(active ? 'active' : 'inactive'),
          Variable.withString(userId),
        ],
      );
      await _db.logAudit(
        action: active ? 'user.activate' : 'user.deactivate',
        entityType: 'local_user',
        entityId: userId,
        actorId: actorId,
      );
    });
  }

  Future<void> setDelegatedPermission({
    required String userId,
    required AppPermission permission,
    required bool granted,
  }) async {
    _guard.require(AppPermission.userManage);
    final now = nowUtcIso();
    await _db.transaction(() async {
      if (granted) {
        await _db.customStatement(
          'INSERT OR REPLACE INTO user_delegated_permissions(user_id, permission_code, granted_by, granted_at) '
          'VALUES (?,?,?,?)',
          [userId, permission.code, actorId, now],
        );
      } else {
        await _db.customStatement(
          'DELETE FROM user_delegated_permissions WHERE user_id = ? AND permission_code = ?',
          [userId, permission.code],
        );
      }
      await _db.logAudit(
        action: granted ? 'permission.delegate' : 'permission.revoke',
        entityType: 'local_user',
        entityId: userId,
        actorId: actorId,
      );
    });
  }

  Future<PermissionGuard> effectiveGuardFor(String userId) async {
    final users = await listUsers();
    final match = users.where((u) => u.userId == userId).toList();
    if (match.isEmpty) {
      throw NotFoundError('المستخدم غير موجود: $userId');
    }
    return PermissionGuard(
      role: match.first.role,
      delegatedPermissions: match.first.delegatedPermissions,
    );
  }

  Future<void> _ensureNotLastActiveOwner(String targetUserId) async {
    final owners = await _db.customSelect(
      "SELECT user_id FROM local_users WHERE role_code = 'vault_owner' AND status = 'active'",
    ).get();
    final isTargetOwner = owners.any((r) => r.data['user_id'] == targetUserId);
    if (isTargetOwner && owners.length <= 1) {
      throw const ValidationError(
        'لا يمكن إزالة أو تعطيل آخر مالك نشط للخزينة.',
      );
    }
  }
}
