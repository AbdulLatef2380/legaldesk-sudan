import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/security/app_error.dart';
import '../domain/case_detail_models.dart';

/// مستودع تحميل تفاصيل القضية الموحدة من الجداول الحقيقية داخل الخزينة الحالية.
class CaseDetailRepository {
  CaseDetailRepository(this._db);

  final VaultDb _db;

  Future<CaseDetailBundle> loadCaseDetail(String caseId) async {
    final caseRows = await _db.customSelect(
      '''
SELECT cc.case_id, cc.matter_id, cc.external_case_number, cc.domain_code,
       cc.status_code, cc.subject, cc.filing_date, cc.procedural_track,
       cc.notes, c.name AS court_name
FROM court_cases cc
LEFT JOIN courts c ON c.court_id = cc.court_id
WHERE cc.case_id = ?
LIMIT 1
''',
      variables: [Variable.withString(caseId)],
    ).get();

    if (caseRows.isEmpty) {
      throw NotFoundError('القضية غير موجودة: $caseId');
    }
    final r = caseRows.first.data;

    final partyRows = await _db.customSelect(
      '''
SELECT p.party_id, p.display_name, cp.party_role, cp.represented_by, cp.notes
FROM case_parties cp
JOIN parties p ON p.party_id = cp.party_id
WHERE cp.case_id = ?
ORDER BY cp.party_role ASC
''',
      variables: [Variable.withString(caseId)],
    ).get();

    final hearingRows = await _db.customSelect(
      '''
SELECT hearing_id, scheduled_at, hearing_type, status, result_code, next_date, notes
FROM hearings
WHERE case_id = ?
ORDER BY scheduled_at DESC
''',
      variables: [Variable.withString(caseId)],
    ).get();

    final docRows = await _db.customSelect(
      '''
SELECT d.document_id, d.original_name, d.mime_type, d.size_bytes,
       d.imported_at, dl.relationship_type
FROM document_links dl
JOIN documents d ON d.document_id = dl.document_id
WHERE dl.entity_type = 'court_case'
  AND dl.entity_id = ?
  AND d.deleted_at IS NULL
ORDER BY d.imported_at DESC
''',
      variables: [Variable.withString(caseId)],
    ).get();

    final remRows = await _db.customSelect(
      '''
SELECT r.reminder_id, r.task_id, t.title AS task_title,
       r.fire_at, r.reminder_type, r.enabled
FROM reminders r
JOIN tasks t ON t.task_id = r.task_id
WHERE t.linked_entity_type = 'court_case'
  AND t.linked_entity_id = ?
ORDER BY r.fire_at ASC
''',
      variables: [Variable.withString(caseId)],
    ).get();

    final auditRows = await _db.customSelect(
      '''
SELECT id, at, action, actor_id
FROM audit_events
WHERE entity_id = ?
ORDER BY id DESC
LIMIT 50
''',
      variables: [Variable.withString(caseId)],
    ).get();

    return CaseDetailBundle(
      caseId: r['case_id'] as String,
      matterId: r['matter_id'] as int?,
      caseNumber: r['external_case_number'] as String?,
      domainCode: r['domain_code'] as String,
      statusCode: r['status_code'] as String,
      subject: r['subject'] as String?,
      courtName: r['court_name'] as String?,
      filingDate: r['filing_date'] as String?,
      proceduralTrack: r['procedural_track'] as String?,
      notesRaw: r['notes'] as String?,
      parties: partyRows
          .map(
            (e) => CasePartyDetail(
              partyId: e.data['party_id'] as String,
              displayName: e.data['display_name'] as String,
              partyRole: e.data['party_role'] as String,
              representedBy: e.data['represented_by'] as String?,
              notes: e.data['notes'] as String?,
            ),
          )
          .toList(),
      hearings: hearingRows
          .map(
            (e) => CaseHearingDetail(
              hearingId: e.data['hearing_id'] as String,
              scheduledAt: e.data['scheduled_at'] as String,
              hearingType: e.data['hearing_type'] as String,
              status: e.data['status'] as String,
              resultCode: e.data['result_code'] as String?,
              nextDate: e.data['next_date'] as String?,
              notes: e.data['notes'] as String?,
            ),
          )
          .toList(),
      documents: docRows
          .map(
            (e) => CaseDocumentDetail(
              documentId: e.data['document_id'] as String,
              originalName: e.data['original_name'] as String,
              mimeType: e.data['mime_type'] as String,
              sizeBytes: e.data['size_bytes'] as int,
              relationshipType: e.data['relationship_type'] as String,
              importedAt: e.data['imported_at'] as String?,
            ),
          )
          .toList(),
      reminders: remRows
          .map(
            (e) => CaseReminderDetail(
              reminderId: e.data['reminder_id'] as String,
              taskId: e.data['task_id'] as String,
              taskTitle: e.data['task_title'] as String,
              fireAt: e.data['fire_at'] as String,
              reminderType: (e.data['reminder_type'] as String?) ?? 'task',
              enabled: ((e.data['enabled'] as int?) ?? 1) == 1,
            ),
          )
          .toList(),
      auditLog: auditRows
          .map(
            (e) => CaseAuditDetail(
              id: e.data['id'] as int,
              at: e.data['at'] as String,
              action: e.data['action'] as String,
              actorId: (e.data['actor_id'] as String?) ?? 'local',
            ),
          )
          .toList(),
    );
  }
}
