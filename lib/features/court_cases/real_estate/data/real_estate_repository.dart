import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/ids.dart';
import '../domain/real_estate_models.dart';

/// مستودع المنازعات العقارية والسكنية.
/// يُخزَّن كقسم موضوعي مستقل (`domain_code = 'real_estate'`) داخل `court_cases`
/// مع إبقاء `court_id` اختيارياً لأنه ليس بالضرورة نوع محكمة مستقل.
class RealEstateRepository {
  RealEstateRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<String> _addParty(String name, String personOrOrg) async {
    final id = newUuidV4();
    await _db.customInsert(
      'INSERT INTO parties(party_id, person_or_org, display_name, created_at) '
      'VALUES (?,?,?,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(personOrOrg),
        Variable.withString(name.trim()),
        Variable.withString(nowUtcIso()),
      ],
    );
    return id;
  }

  Future<String> createRealEstateDispute({
    required RealEstateSubCategory subCategory,
    required String subject,
    int? matterId,
    String? plotNumber,
    String? blockSquare,
    String? areaText,
    String? registrationRef,
    String? firstPartyName,
    String? secondPartyName,
    String? externalCaseNumber,
  }) async {
    _guard.require(AppPermission.caseManage);
    final cleanSubject = subject.trim();
    if (cleanSubject.isEmpty) {
      throw const ValidationError('موضوع النزاع العقاري أو السكني مطلوب.');
    }

    final caseId = newUuidV4();
    final now = nowUtcIso();
    final metadataJson = jsonEncode({
      'sub_category': subCategory.code,
      'plot_number': plotNumber?.trim(),
      'block_square': blockSquare?.trim(),
      'area_text': areaText?.trim(),
      'registration_ref': registrationRef?.trim(),
      'first_party_name': firstPartyName?.trim(),
      'second_party_name': secondPartyName?.trim(),
    });

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO court_cases(case_id, matter_id, court_id, external_case_number, filing_date, '
        'domain_code, subject, procedural_track, status_code, notes, created_at, updated_at) '
        'VALUES (?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(caseId),
          Variable<int>(matterId),
          Variable<String>(externalCaseNumber?.trim()),
          Variable.withString(now),
          Variable.withString('real_estate'),
          Variable.withString(cleanSubject),
          Variable.withString(subCategory.code),
          Variable.withString('active'),
          Variable.withString(metadataJson),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      if (firstPartyName != null && firstPartyName.trim().isNotEmpty) {
        final pid = await _addParty(firstPartyName, 'individual');
        await _db.customInsert(
          'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(pid),
            Variable.withString('claimant'),
          ],
        );
      }

      if (secondPartyName != null && secondPartyName.trim().isNotEmpty) {
        final pid = await _addParty(secondPartyName, 'individual');
        await _db.customInsert(
          'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(pid),
            Variable.withString('defendant'),
          ],
        );
      }

      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('real_estate.created'),
          Variable.withString(now),
          Variable.withString('فتح ملف نزاع عقاري/سكني: ${subCategory.labelAr}'),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'real_estate.create',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });

    return caseId;
  }

  Future<List<RealEstateRecordView>> listDisputes({
    RealEstateSubCategory? subCategory,
    String query = '',
  }) async {
    final clauses = <String>["domain_code = 'real_estate'"];
    final vars = <Variable<Object>>[];
    if (subCategory != null) {
      clauses.add('procedural_track = ?');
      vars.add(Variable.withString(subCategory.code));
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      clauses.add(
        '(subject LIKE ? OR external_case_number LIKE ? OR notes LIKE ?)',
      );
      vars.add(Variable.withString('%$q%'));
      vars.add(Variable.withString('%$q%'));
      vars.add(Variable.withString('%$q%'));
    }

    final rows = await _db
        .customSelect(
          "SELECT * FROM court_cases WHERE ${clauses.join(' AND ')} AND ${_db.caseScope('court_cases')} ORDER BY created_at DESC",
          variables: vars,
        )
        .get();

    final out = <RealEstateRecordView>[];
    for (final row in rows) {
      final r = row.data;
      Map<String, dynamic> meta = const {};
      final rawNotes = r['notes'] as String?;
      if (rawNotes != null && rawNotes.startsWith('{')) {
        try {
          meta = jsonDecode(rawNotes) as Map<String, dynamic>;
        } catch (_) {}
      }
      out.add(
        RealEstateRecordView(
          caseId: r['case_id']! as String,
          matterId: r['matter_id'] as int?,
          externalCaseNumber: r['external_case_number'] as String?,
          subCategory: RealEstateSubCategory.fromCode(
            r['procedural_track'] as String?,
          ),
          subject: (r['subject'] as String?) ?? '',
          statusCode: (r['status_code'] as String?) ?? 'active',
          plotNumber: meta['plot_number'] as String?,
          blockSquare: meta['block_square'] as String?,
          areaText: meta['area_text'] as String?,
          registrationRef: meta['registration_ref'] as String?,
          firstPartyName: meta['first_party_name'] as String?,
          secondPartyName: meta['second_party_name'] as String?,
          createdAt: r['created_at']! as String,
        ),
      );
    }
    return out;
  }

  Future<Map<String, int>> statsBySubCategory() async {
    final rows = await _db
        .customSelect(
          "SELECT COALESCE(procedural_track, 'land_ownership') AS track, COUNT(*) c "
          "FROM court_cases WHERE domain_code = 'real_estate' GROUP BY track",
        )
        .get();
    return {for (final r in rows) r.read<String>('track'): r.read<int>('c')};
  }
}
