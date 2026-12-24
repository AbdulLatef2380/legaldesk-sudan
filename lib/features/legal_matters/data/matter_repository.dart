import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/matter.dart';

class MatterRepository {
  MatterRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<int> create({
    required String title,
    String? clientId,
    String domainCode = 'other',
    String? subject,
  }) async {
    _guard.require(AppPermission.matterCreate);
    final clean = title.trim();
    if (clean.isEmpty) {
      throw const ValidationError('عنوان الملف القانوني مطلوب.');
    }
    return _db.transaction(() async {
      final id = await _db.addMatter(
        clean,
        clientId: clientId,
        domainCode: domainCode,
        subject: subject?.trim(),
        actorId: actorId,
      );
      // منشئ الملف هو مسؤوله حتى يُسند لغيره.
      if (_db.schemaVersion >= 24 && _db.sessionUserId != null) {
        await _db.customUpdate(
          'UPDATE matters SET responsible_user_id = ? WHERE id = ?',
          variables: [
            Variable.withString(_db.sessionUserId!),
            Variable.withInt(id),
          ],
        );
      }
      return id;
    });
  }

  Future<List<MatterRecord>> list({String query = ''}) async {
    final q = query.trim();
    final rows = q.isEmpty
        ? await _db.customSelect('SELECT * FROM matters WHERE ${_db.matterScope('matters')} ORDER BY id DESC').get()
        : await _db
            .customSelect(
              'SELECT * FROM matters WHERE (title LIKE ? OR subject LIKE ?) '
              'AND ${_db.matterScope('matters')} '
              'ORDER BY id DESC',
              variables: [
                Variable.withString('%$q%'),
                Variable.withString('%$q%'),
              ],
            )
            .get();
    return rows.map((r) => MatterRecord.fromRow(r.data)).toList();
  }

  Future<List<({String id, String name})>> assignableUsers() async {
    final rows = await _db
        .customSelect("SELECT user_id, display_name FROM local_users "
            "WHERE status = 'active' ORDER BY display_name")
        .get();
    return [
      for (final r in rows)
        (id: r.read<String>('user_id'), name: r.read<String>('display_name'))
    ];
  }

  Future<Map<int, String>> responsibleNames() async {
    final rows = await _db
        .customSelect('SELECT m.id, u.display_name FROM matters m '
            'JOIN local_users u ON u.user_id = m.responsible_user_id')
        .get();
    return {
      for (final r in rows) r.read<int>('id'): r.read<String>('display_name')
    };
  }

  Future<void> setResponsible(int matterId, String userId) async {
    _guard.require(AppPermission.matterCreate);
    await _db.transaction(() async {
      final changed = await _db.customUpdate(
        "UPDATE matters SET responsible_user_id = ? WHERE id = ? AND EXISTS "
        "(SELECT 1 FROM local_users WHERE user_id = ? AND status = 'active')",
        variables: [
          Variable.withString(userId),
          Variable.withInt(matterId),
          Variable.withString(userId),
        ],
      );
      if (changed == 0) {
        throw const ValidationError('تعذر إسناد الملف لهذا المستخدم.');
      }
      await _db.logAudit(
        action: 'matter.assign',
        entityType: 'matter',
        entityId: '$matterId',
        actorId: actorId,
        reason: userId,
      );
    });
  }

  /// يمنح مستخدماً آخر الاطلاع على ملف (تفويض)، أو يسحبه.
  /// للمالك ولمسؤول الملف فقط.
  Future<void> setAccess(int matterId, String userId, bool granted) async {
    _guard.require(AppPermission.matterCreate);
    await _db.transaction(() async {
      if (_guard.role != AppRole.vaultOwner) {
        final own = await _db.customSelect(
          'SELECT 1 FROM matters WHERE id = ? AND responsible_user_id = ?',
          variables: [
            Variable.withInt(matterId),
            Variable.withString(_db.sessionUserId ?? actorId),
          ],
        ).get();
        if (own.isEmpty) throw PermissionDeniedError('matter.delegate');
      }
      if (granted) {
        await _db.customInsert(
          'INSERT OR IGNORE INTO matter_access(matter_id, user_id, granted_by, granted_at) '
          'VALUES (?,?,?,?)',
          variables: [
            Variable.withInt(matterId),
            Variable.withString(userId),
            Variable.withString(_db.sessionUserId ?? actorId),
            Variable.withString(nowUtcIso()),
          ],
        );
      } else {
        await _db.customUpdate(
          'DELETE FROM matter_access WHERE matter_id = ? AND user_id = ?',
          variables: [Variable.withInt(matterId), Variable.withString(userId)],
        );
      }
      await _db.logAudit(
        action: granted ? 'matter.access_grant' : 'matter.access_revoke',
        entityType: 'matter',
        entityId: '$matterId',
        actorId: actorId,
        reason: userId,
      );
    });
  }

  Future<Set<String>> accessUsers(int matterId) async => {
        for (final r in await _db.customSelect(
          'SELECT user_id FROM matter_access WHERE matter_id = ?',
          variables: [Variable.withInt(matterId)],
        ).get())
          r.read<String>('user_id')
      };

  Future<void> closeMatter(int id, {String? reason}) async {
    _guard.require(AppPermission.matterCreate);
    await _db.transaction(() async {
      await _db.customUpdate(
        "UPDATE matters SET status = 'closed', closed_at = ? WHERE id = ?",
        variables: [Variable.withString(nowUtcIso()), Variable.withInt(id)],
      );
      await _db.logAudit(
        action: 'matter.close',
        entityType: 'matter',
        entityId: '$id',
        actorId: actorId,
        reason: reason,
      );
    });
  }
}
