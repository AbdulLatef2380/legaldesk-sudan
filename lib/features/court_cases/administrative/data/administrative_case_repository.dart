import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/ids.dart';
import '../domain/administrative_case_models.dart';

/// مستودع القضايا الإدارية والحكومية فوق جداول court_cases و parties و case_parties.
/// يقتصر على القضايا التي يكون للجهة العامة دور موضوعي فيها (`domain_code = 'administrative'`).
class AdministrativeCaseRepository {
  AdministrativeCaseRepository(this._db, this._guard, {this.actorId = 'local'});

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

  Future<String> createAdministrativeCase({
    required AdministrativeSubCategory subCategory,
    required String subject,
    int? matterId,
    String? applicantName,
    String? publicEntityName,
    String? decisionReference,
    String? externalCaseNumber,
  }) async {
    _guard.require(AppPermission.caseManage);
    final cleanSubject = subject.trim();
    if (cleanSubject.isEmpty) {
      throw const ValidationError('موضوع القضية الإدارية مطلوب.');
    }

    final caseId = newUuidV4();
    final now = nowUtcIso();
    final metadataJson = jsonEncode({
      'sub_category': subCategory.code,
      'public_entity_name': publicEntityName?.trim(),
      'decision_reference': decisionReference?.trim(),
      'applicant_name': applicantName?.trim(),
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
          Variable.withString('administrative'),
          Variable.withString(cleanSubject),
          Variable.withString(subCategory.code),
          Variable.withString('active'),
          Variable.withString(metadataJson),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      if (applicantName != null && applicantName.trim().isNotEmpty) {
        final pid = await _addParty(applicantName, 'individual');
        await _db.customInsert(
          'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(pid),
            Variable.withString('applicant'),
          ],
        );
      }

      if (publicEntityName != null && publicEntityName.trim().isNotEmpty) {
        final pid = await _addParty(publicEntityName, 'government_entity');
        await _db.customInsert(
          'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(pid),
            Variable.withString('public_entity'),
          ],
        );
      }

      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('administrative.created'),
          Variable.withString(now),
          Variable.withString('فتح ملف قضية إدارية/حكومية: ${subCategory.labelAr}'),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'administrative.create',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });

    return caseId;
  }

  Future<List<AdministrativeCaseRecordView>> listCases({
    AdministrativeSubCategory? subCategory,
    String query = '',
  }) async {
    final clauses = <String>["domain_code = 'administrative'"];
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

    final out = <AdministrativeCaseRecordView>[];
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
        AdministrativeCaseRecordView(
          caseId: r['case_id']! as String,
          matterId: r['matter_id'] as int?,
          externalCaseNumber: r['external_case_number'] as String?,
          subCategory: AdministrativeSubCategory.fromCode(
            r['procedural_track'] as String?,
          ),
          subject: (r['subject'] as String?) ?? '',
          statusCode: (r['status_code'] as String?) ?? 'active',
          publicEntityName: meta['public_entity_name'] as String?,
          decisionReference: meta['decision_reference'] as String?,
          applicantName: meta['applicant_name'] as String?,
          createdAt: r['created_at']! as String,
        ),
      );
    }
    return out;
  }

  Future<Map<String, int>> statsBySubCategory() async {
    final rows = await _db
        .customSelect(
          "SELECT COALESCE(procedural_track, 'administrative_decision_appeal') AS track, COUNT(*) c "
          "FROM court_cases WHERE domain_code = 'administrative' GROUP BY track",
        )
        .get();
    return {for (final r in rows) r.read<String>('track'): r.read<int>('c')};
  }
}
