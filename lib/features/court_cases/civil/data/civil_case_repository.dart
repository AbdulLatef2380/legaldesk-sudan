import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/ids.dart';
import '../domain/civil_case_categories.dart';

/// مستودع القضايا المدنية المبني فوق جداول court_cases و parties و case_parties.
/// يطبق الفصل بين الحقول (domain_code='civil', procedural_track=subCategory.code)
/// وفق القسم 4.2 دون كسر مخطط v6.
class CivilCaseRepository {
  CivilCaseRepository(this._db, this._guard, {this.actorId = 'local'});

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

  Future<String> createCivilCase({
    required CivilSubCategory subCategory,
    required String subject,
    int? matterId,
    String? claimantName,
    String claimantKind = 'individual',
    String? defendantName,
    String defendantKind = 'individual',
    String? claimAmount,
    String currency = 'SDG',
    String? referenceNo,
    String? externalCaseNumber,
  }) async {
    _guard.require(AppPermission.caseManage);
    final cleanSubject = subject.trim();
    if (cleanSubject.isEmpty) {
      throw const ValidationError('موضوع الدعوى المدنية مطلوب.');
    }

    final caseId = newUuidV4();
    final now = nowUtcIso();
    final metadataJson = jsonEncode({
      'sub_category': subCategory.code,
      'claim_amount': claimAmount?.trim(),
      'currency': currency.trim().isEmpty ? 'SDG' : currency.trim(),
      'reference_no': referenceNo?.trim(),
      'claimant_name': claimantName?.trim(),
      'defendant_name': defendantName?.trim(),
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
          Variable.withString('civil'),
          Variable.withString(cleanSubject),
          Variable.withString(subCategory.code),
          Variable.withString('active'),
          Variable.withString(metadataJson),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      if (claimantName != null && claimantName.trim().isNotEmpty) {
        final pid = await _addParty(claimantName, claimantKind);
        await _db.customInsert(
          'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(pid),
            Variable.withString('claimant'),
          ],
        );
      }

      if (defendantName != null && defendantName.trim().isNotEmpty) {
        final pid = await _addParty(defendantName, defendantKind);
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
          Variable.withString('civil_case.created'),
          Variable.withString(now),
          Variable.withString('فتح قضية مدنية: ${subCategory.labelAr}'),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'civil_case.create',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });

    return caseId;
  }

  Future<List<CivilCaseRecordView>> listCivilCases({
    CivilSubCategory? subCategory,
    String query = '',
  }) async {
    final clauses = <String>["domain_code = 'civil'"];
    final vars = <Variable<Object>>[];
    if (subCategory != null) {
      clauses.add('procedural_track = ?');
      vars.add(Variable.withString(subCategory.code));
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      clauses.add('(subject LIKE ? OR external_case_number LIKE ? OR notes LIKE ?)');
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

    final out = <CivilCaseRecordView>[];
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
        CivilCaseRecordView(
          caseId: r['case_id']! as String,
          matterId: r['matter_id'] as int?,
          externalCaseNumber: r['external_case_number'] as String?,
          subCategory:
              CivilSubCategory.fromCode(r['procedural_track'] as String?),
          subject: (r['subject'] as String?) ?? '',
          statusCode: (r['status_code'] as String?) ?? 'active',
          claimAmount: meta['claim_amount'] as String?,
          currency: (meta['currency'] as String?) ?? 'SDG',
          referenceNo: meta['reference_no'] as String?,
          claimantName: meta['claimant_name'] as String?,
          defendantName: meta['defendant_name'] as String?,
          createdAt: r['created_at']! as String,
        ),
      );
    }
    return out;
  }

  Future<Map<String, int>> statsBySubCategory() async {
    final rows = await _db
        .customSelect(
          "SELECT COALESCE(procedural_track, 'financial_claims') AS track, COUNT(*) c "
          "FROM court_cases WHERE domain_code = 'civil' GROUP BY track",
        )
        .get();
    return {for (final r in rows) r.read<String>('track'): r.read<int>('c')};
  }
}
