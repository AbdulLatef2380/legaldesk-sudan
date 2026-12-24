import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/client.dart';

class ClientRepository {
  ClientRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<String> create({
    required String fullName,
    String clientKind = 'individual',
    String? legalName,
    String? identityRef,
    String? phone,
    String? address,
    String? notes,
  }) async {
    _guard.require(AppPermission.clientCreate);
    final clean = fullName.trim();
    if (clean.isEmpty) {
      throw const ValidationError('اسم العميل مطلوب.');
    }
    if (clientKind != 'individual' && clientKind != 'organization') {
      throw const ValidationError('نوع العميل غير صالح.');
    }
    final id = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO clients(client_id, client_kind, full_name, legal_name, '
        'identity_ref, phone, address, notes, status, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(clientKind),
          Variable.withString(clean),
          Variable<String>(legalName?.trim()),
          Variable<String>(identityRef?.trim()),
          Variable<String>(phone?.trim()),
          Variable<String>(address?.trim()),
          Variable<String>(notes?.trim()),
          Variable.withString('active'),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'client.create',
        entityType: 'client',
        entityId: id,
        actorId: actorId,
      );
    });
    return id;
  }

  Future<List<ClientRecord>> list({String query = ''}) async {
    final q = query.trim();
    final rows = q.isEmpty
        ? await _db
            .customSelect("SELECT * FROM clients WHERE ${_db.clientScope('clients')} ORDER BY created_at DESC")
            .get()
        : await _db
            .customSelect(
              'SELECT * FROM clients WHERE (full_name LIKE ? OR legal_name LIKE ?) '
              'AND ${_db.clientScope('clients')} '
              'ORDER BY created_at DESC',
              variables: [
                Variable.withString('%$q%'),
                Variable.withString('%$q%'),
              ],
            )
            .get();
    return rows.map((r) => ClientRecord.fromRow(r.data)).toList();
  }

  /// تعديل البيانات الأساسية فقط؛ عمود notes يحمل سجل التعاملات فلا يُمس.
  Future<void> updateContact(
    String clientId, {
    required String fullName,
    String? identityRef,
    String? phone,
    String? address,
  }) async {
    _guard.require(AppPermission.clientCreate);
    if (fullName.trim().isEmpty) {
      throw const ValidationError('اسم العميل مطلوب.');
    }
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE clients SET full_name = ?, identity_ref = ?, phone = ?, address = ?, '
        'updated_at = ? WHERE client_id = ?',
        variables: [
          Variable.withString(fullName.trim()),
          Variable<String>(identityRef?.trim()),
          Variable<String>(phone?.trim()),
          Variable<String>(address?.trim()),
          Variable.withString(nowUtcIso()),
          Variable.withString(clientId),
        ],
      );
      await _db.logAudit(
        action: 'client.update',
        entityType: 'client',
        entityId: clientId,
        actorId: actorId,
      );
    });
  }

  Future<void> archive(String clientId, {String? reason}) async {
    _guard.require(AppPermission.clientCreate);
    await _db.transaction(() async {
      await _db.customUpdate(
        "UPDATE clients SET status = 'archived', updated_at = ? WHERE client_id = ?",
        variables: [Variable.withString(nowUtcIso()), Variable.withString(clientId)],
      );
      await _db.logAudit(
        action: 'client.archive',
        entityType: 'client',
        entityId: clientId,
        actorId: actorId,
        reason: reason,
      );
    });
  }
}
