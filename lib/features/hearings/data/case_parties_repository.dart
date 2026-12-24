import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/party_roles.dart';

/// مستودع إدارة أطراف الدعوى القضائية (`parties` + `case_parties`)
/// مع تكييف المسميات القانونية تلقائياً حسب `court_cases.domain_code`.
class CasePartiesRepository {
  CasePartiesRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<String> addPartyToCase({
    required String caseId,
    required String displayName,
    required CasePartyRole role,
    String personOrOrg = 'individual',
  }) async {
    _guard.require(AppPermission.caseManage);
    final cleanName = displayName.trim();
    if (cleanName.isEmpty) {
      throw const ValidationError('اسم الطرف مطلوب.');
    }

    final caseRow = await _db
        .customSelect(
          'SELECT case_id FROM court_cases WHERE case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    if (caseRow == null) {
      throw const NotFoundError('الدعوى غير موجودة.');
    }

    final partyId = newUuidV4();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO parties(party_id, person_or_org, display_name, created_at) '
        'VALUES (?,?,?,?)',
        variables: [
          Variable.withString(partyId),
          Variable.withString(personOrOrg),
          Variable.withString(cleanName),
          Variable.withString(nowUtcIso()),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
        variables: [
          Variable.withString(caseId),
          Variable.withString(partyId),
          Variable.withString(role.code),
        ],
      );
      await _db.logAudit(
        action: 'case_party.add.${role.code}',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });
    return partyId;
  }

  Future<List<CasePartyRecordView>> listPartiesForCase(String caseId) async {
    final caseRow = await _db
        .customSelect(
          'SELECT domain_code FROM court_cases WHERE case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    final domain = (caseRow?.data['domain_code'] as String?) ?? 'other';

    final rows = await _db
        .customSelect(
          'SELECT cp.case_id, cp.party_id, cp.party_role, p.display_name, p.person_or_org '
          'FROM case_parties cp '
          'INNER JOIN parties p ON p.party_id = cp.party_id '
          'WHERE cp.case_id = ? '
          'ORDER BY p.created_at ASC',
          variables: [Variable.withString(caseId)],
        )
        .get();

    return rows.map((r) {
      final roleCode = r.read<String>('party_role');
      return CasePartyRecordView(
        caseId: r.read<String>('case_id'),
        partyId: r.read<String>('party_id'),
        displayName: r.read<String>('display_name'),
        personOrOrg: r.read<String>('person_or_org'),
        roleCode: roleCode,
        localizedRoleLabel:
            PartyRoleCatalog.labelForRoleInDomain(domain, roleCode),
      );
    }).toList();
  }

  Future<List<Map<String, Object?>>> listCasesSummary() async {
    final rows = await _db
        .customSelect(
          'SELECT case_id, subject, domain_code, external_case_number '
          'FROM court_cases ORDER BY created_at DESC',
        )
        .get();
    return rows.map((r) => r.data).toList();
  }
}
