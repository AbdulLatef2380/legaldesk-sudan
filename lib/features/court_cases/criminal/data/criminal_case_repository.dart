import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/ids.dart';
import '../domain/criminal_case_models.dart';

/// مستودع القضايا الجنائية المبني فوق جداول court_cases و parties و case_parties و case_events.
/// يُسجَّل domain_code='criminal' و procedural_track=subCategory.code دون فرض تسلسل إجرائي صارم؛
/// فالأحداث الثمانية (البلاغ، الشكوى، التحري، الاتهام، المحاكمة، الحكم، الاستئناف، التنفيذ)
/// تُحفَظ كوقائع مؤرخة مستقلة في case_events.
class CriminalCaseRepository {
  CriminalCaseRepository(this._db, this._guard, {this.actorId = 'local'});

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

  Future<String> createCriminalCase({
    required CriminalSubCategory subCategory,
    required String subject,
    int? matterId,
    String? complainantName,
    String complainantKind = 'individual',
    String? accusedName,
    String accusedKind = 'individual',
    String? reportNumber,
    String? externalCaseNumber,
  }) async {
    _guard.require(AppPermission.caseManage);
    final cleanSubject = subject.trim();
    if (cleanSubject.isEmpty) {
      throw const ValidationError('موضوع القضية الجنائية مطلوب.');
    }

    final caseId = newUuidV4();
    final now = nowUtcIso();
    final metadataJson = jsonEncode({
      'sub_category': subCategory.code,
      'report_number': reportNumber?.trim(),
      'complainant_name': complainantName?.trim(),
      'accused_name': accusedName?.trim(),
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
          Variable.withString('criminal'),
          Variable.withString(cleanSubject),
          Variable.withString(subCategory.code),
          Variable.withString('active'),
          Variable.withString(metadataJson),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      if (complainantName != null && complainantName.trim().isNotEmpty) {
        final pid = await _addParty(complainantName, complainantKind);
        await _db.customInsert(
          'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(pid),
            Variable.withString('complainant'),
          ],
        );
      }

      if (accusedName != null && accusedName.trim().isNotEmpty) {
        final pid = await _addParty(accusedName, accusedKind);
        await _db.customInsert(
          'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(pid),
            Variable.withString('accused'),
          ],
        );
      }

      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('criminal_case.created'),
          Variable.withString(now),
          Variable.withString('فتح ملف قضية جنائية: ${subCategory.labelAr}'),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'criminal_case.create',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });

    return caseId;
  }

  /// تسجيل حدث إجرائي واقعي مؤرخ (بأي ترتيب دون فرض آلة حالة جامدة أو الكتابة فوق الأحداث السابقة).
  Future<String> recordProcedureEvent({
    required String caseId,
    required CriminalProcedureEventType eventType,
    required String description,
    String? eventDateIso,
  }) async {
    _guard.require(AppPermission.caseManage);
    final cleanDescription = description.trim();
    if (cleanDescription.isEmpty) {
      throw const ValidationError('وصف الحدث الإجرائي مطلوب.');
    }

    final existing = await _db
        .customSelect(
          "SELECT case_id FROM court_cases WHERE case_id = ? AND domain_code = 'criminal'",
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    if (existing == null) {
      throw const NotFoundError('القضية الجنائية غير موجودة.');
    }

    final eventId = newUuidV4();
    final now = nowUtcIso();
    final effectiveDate =
        (eventDateIso == null || eventDateIso.trim().isEmpty)
            ? now
            : eventDateIso.trim();

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(eventId),
          Variable.withString(caseId),
          Variable.withString('criminal.${eventType.code}'),
          Variable.withString(effectiveDate),
          Variable.withString(cleanDescription),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.customUpdate(
        'UPDATE court_cases SET updated_at = ? WHERE case_id = ?',
        variables: [
          Variable.withString(now),
          Variable.withString(caseId),
        ],
      );

      await _db.logAudit(
        action: 'criminal_case.event.${eventType.code}',
        entityType: 'case_event',
        entityId: eventId,
        actorId: actorId,
      );
    });

    return eventId;
  }

  Future<List<CriminalTimelineEvent>> listProcedureTimeline(
    String caseId,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT event_id, case_id, event_type, event_date, description, entered_by, created_at '
          'FROM case_events WHERE case_id = ? ORDER BY event_date ASC, created_at ASC',
          variables: [Variable.withString(caseId)],
        )
        .get();

    return rows.map((row) {
      final r = row.data;
      final typeCode = (r['event_type'] as String?) ?? '';
      return CriminalTimelineEvent(
        eventId: r['event_id']! as String,
        caseId: r['case_id']! as String,
        eventType: typeCode,
        eventDate: (r['event_date'] as String?) ?? '',
        description: (r['description'] as String?) ?? '',
        enteredBy: (r['entered_by'] as String?) ?? 'local',
        createdAt: (r['created_at'] as String?) ?? '',
        procedureTerm: CriminalProcedureEventType.tryFromEventCode(typeCode),
      );
    }).toList();
  }

  Future<List<CriminalCaseRecordView>> listCriminalCases({
    CriminalSubCategory? subCategory,
    String query = '',
  }) async {
    final clauses = <String>["domain_code = 'criminal'"];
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

    final out = <CriminalCaseRecordView>[];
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
        CriminalCaseRecordView(
          caseId: r['case_id']! as String,
          matterId: r['matter_id'] as int?,
          externalCaseNumber: r['external_case_number'] as String?,
          subCategory:
              CriminalSubCategory.fromCode(r['procedural_track'] as String?),
          subject: (r['subject'] as String?) ?? '',
          statusCode: (r['status_code'] as String?) ?? 'active',
          reportNumber: meta['report_number'] as String?,
          complainantName: meta['complainant_name'] as String?,
          accusedName: meta['accused_name'] as String?,
          createdAt: r['created_at']! as String,
        ),
      );
    }
    return out;
  }

  Future<Map<String, int>> statsBySubCategory() async {
    final rows = await _db
        .customSelect(
          "SELECT COALESCE(procedural_track, 'criminal_reports') AS track, COUNT(*) c "
          "FROM court_cases WHERE domain_code = 'criminal' GROUP BY track",
        )
        .get();
    return {for (final r in rows) r.read<String>('track'): r.read<int>('c')};
  }
}
