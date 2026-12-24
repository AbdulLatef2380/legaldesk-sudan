import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/client_profile_models.dart';

/// مستودع ملفات العملاء الكاملة (أفراد، شركات، جهات اعتبارية) + فحص تعارض المصالح Conflict Check.
/// يعمل مباشرةً فوق جداول `clients` و`parties` و`case_parties` و`court_cases` و`document_links`
/// و`audit_events` دون كسر مخطط v6.
class ClientProfileRepository {
  ClientProfileRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Map<String, dynamic> _parseNotes(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <String, dynamic>{};
    if (raw.trimLeft().startsWith('{')) {
      try {
        return Map<String, dynamic>.from(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {}
    }
    return <String, dynamic>{'general_notes': raw.trim()};
  }

  Future<String> createFullProfile({
    required ClientEntityKind kind,
    required String fullName,
    String? nationalId,
    String? phone,
    String? address,
    String? email,
    String? altContact,
    String? generalNotes,
  }) async {
    _guard.require(AppPermission.clientCreate);
    final cleanName = fullName.trim();
    if (cleanName.isEmpty) {
      throw const ValidationError('الاسم الكامل للعميل مطلوب.');
    }

    final clientId = newUuidV4();
    final now = nowUtcIso();
    final metaJson = jsonEncode({
      'entity_kind': kind.code,
      'email': email?.trim(),
      'alt_contact': altContact?.trim(),
      'general_notes': generalNotes?.trim(),
      'interactions': <Map<String, dynamic>>[],
    });

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO clients(client_id, client_kind, full_name, legal_name, '
        'identity_ref, phone, address, notes, status, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(clientId),
          Variable.withString(kind.code),
          Variable.withString(cleanName),
          Variable<String>(kind == ClientEntityKind.individual ? null : cleanName),
          Variable<String>(nationalId?.trim()),
          Variable<String>(phone?.trim()),
          Variable<String>(address?.trim()),
          Variable.withString(metaJson),
          Variable.withString('active'),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'client.profile.create',
        entityType: 'client',
        entityId: clientId,
        actorId: actorId,
      );
    });
    return clientId;
  }

  Future<void> addInteraction({
    required String clientId,
    required String summary,
  }) async {
    _guard.require(AppPermission.clientCreate);
    final clean = summary.trim();
    if (clean.isEmpty) {
      throw const ValidationError('ملخص التعامل أو المراسلة مطلوب.');
    }
    final row = await _db
        .customSelect(
          'SELECT notes FROM clients WHERE client_id = ?',
          variables: [Variable.withString(clientId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('ملف العميل غير موجود.');

    final meta = _parseNotes(row.data['notes'] as String?);
    final existingList = (meta['interactions'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final now = nowUtcIso();
    existingList.add(
      ClientInteractionEntry(
        timestampIso: now,
        summary: clean,
        actorId: actorId,
      ).toJson(),
    );
    meta['interactions'] = existingList;

    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE clients SET notes = ?, updated_at = ? WHERE client_id = ?',
        variables: [
          Variable.withString(jsonEncode(meta)),
          Variable.withString(now),
          Variable.withString(clientId),
        ],
      );
      await _db.logAudit(
        action: 'client.interaction.add',
        entityType: 'client',
        entityId: clientId,
        actorId: actorId,
      );
    });
  }

  /// ربط مستند شخصي (`identity_doc`) أو توكيل (`power_of_attorney`) بملف العميل.
  Future<void> linkClientDocument({
    required String clientId,
    required String documentId,
    required String relationshipType, // identity_doc | power_of_attorney
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT OR IGNORE INTO document_links(document_id, entity_type, entity_id, relationship_type) '
        'VALUES (?, ?, ?, ?)',
        variables: [
          Variable.withString(documentId),
          Variable.withString('client'),
          Variable.withString(clientId),
          Variable.withString(relationshipType),
        ],
      );
      await _db.logAudit(
        action: 'client.document.$relationshipType',
        entityType: 'client',
        entityId: clientId,
        actorId: actorId,
      );
    });
  }

  Future<List<ClientExtendedProfile>> listProfiles({
    ClientEntityKind? kindFilter,
  }) async {
    final rows = await _db
        .customSelect("SELECT * FROM clients WHERE ${_db.clientScope('clients')} ORDER BY created_at DESC")
        .get();
    final out = <ClientExtendedProfile>[];
    for (final row in rows) {
      final r = row.data;
      final kind = ClientEntityKind.fromCode(r['client_kind'] as String?);
      if (kindFilter != null && kind != kindFilter) continue;
      final cid = r['client_id']! as String;
      final meta = _parseNotes(r['notes'] as String?);
      final interactions = (meta['interactions'] as List<dynamic>? ?? [])
          .map(
            (e) => ClientInteractionEntry.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList();

      final docCounts = await _db
          .customSelect(
            "SELECT relationship_type, COUNT(*) c FROM document_links "
            "WHERE entity_type = 'client' AND entity_id = ? GROUP BY relationship_type",
            variables: [Variable.withString(cid)],
          )
          .get();
      var identityCount = 0;
      var poaCount = 0;
      for (final dc in docCounts) {
        final rt = dc.read<String>('relationship_type');
        final c = dc.read<int>('c');
        if (rt == 'identity_doc') identityCount = c;
        if (rt == 'power_of_attorney') poaCount = c;
      }

      out.add(
        ClientExtendedProfile(
          clientId: cid,
          kind: kind,
          fullName: (r['full_name'] as String?) ?? '',
          nationalId: r['identity_ref'] as String?,
          phone: r['phone'] as String?,
          address: r['address'] as String?,
          email: meta['email'] as String?,
          altContact: meta['alt_contact'] as String?,
          generalNotes: meta['general_notes'] as String?,
          interactions: interactions,
          personalDocCount: identityCount,
          powerOfAttorneyCount: poaCount,
          status: (r['status'] as String?) ?? 'active',
        ),
      );
    }
    return out;
  }

  /// فحص تعارض المصالح (Conflict Check) عبر العملاء والأطراف السابقة والقضايا المرتبطة،
  /// مع توثيق نتيجة الفحص بشكل دائم في سجل التدقيق `audit_events`.
  Future<ConflictCheckReport> runConflictCheck({
    required String query,
    String? decisionNote,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      throw const ValidationError('أدخل اسماً أو رقم هوية أو هاتفاً للفحص.');
    }

    final like = '%$q%';
    final matches = <ConflictMatch>[];

    final clientRows = await _db
        .customSelect(
          'SELECT client_id, full_name, client_kind FROM clients '
          'WHERE full_name LIKE ? OR legal_name LIKE ? OR identity_ref LIKE ? '
          'OR phone LIKE ? OR notes LIKE ?',
          variables: [
            Variable.withString(like),
            Variable.withString(like),
            Variable.withString(like),
            Variable.withString(like),
            Variable.withString(like),
          ],
        )
        .get();
    for (final r in clientRows) {
      matches.add(
        ConflictMatch(
          sourceType: 'client',
          entityId: r.read<String>('client_id'),
          displayName: r.read<String>('full_name'),
          roleOrContext:
              ClientEntityKind.fromCode(r.read<String>('client_kind')).labelAr,
        ),
      );
    }

    final partyRows = await _db
        .customSelect(
          'SELECT p.party_id, p.display_name, cp.party_role, c.subject '
          'FROM parties p '
          'LEFT JOIN case_parties cp ON cp.party_id = p.party_id '
          'LEFT JOIN court_cases c ON c.case_id = cp.case_id '
          'WHERE p.display_name LIKE ?',
          variables: [Variable.withString(like)],
        )
        .get();
    for (final r in partyRows) {
      matches.add(
        ConflictMatch(
          sourceType: 'case_party',
          entityId: r.read<String>('party_id'),
          displayName: r.read<String>('display_name'),
          roleOrContext: (r.data['party_role'] as String?) ?? 'party',
          relatedCaseSubject: r.data['subject'] as String?,
        ),
      );
    }

    final checkedAt = nowUtcIso();
    final note =
        'query="$q"; matches=${matches.length}; decision=${decisionNote?.trim() ?? 'pending_review'}';
    await _db.logAudit(
      action: matches.isEmpty
          ? 'conflict_check.clear'
          : 'conflict_check.potential_conflict',
      entityType: 'conflict_check',
      entityId: newUuidV4(),
      actorId: actorId,
      reason: note,
    );

    return ConflictCheckReport(
      query: q,
      matches: matches,
      checkedAtIso: checkedAt,
      decisionNote: decisionNote?.trim(),
    );
  }
}
