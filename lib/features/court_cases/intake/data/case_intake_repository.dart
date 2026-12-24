import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../../core/database/db.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/security/ids.dart';
import '../domain/dynamic_case_form_models.dart';

/// مستودع إضافة القضية الجديدة ديناميكياً داخل معاملة ذرية متكاملة.
class CaseIntakeRepository {
  CaseIntakeRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<String> createCaseFromDraft(NewCaseIntakeDraft draft) async {
    _guard.require(AppPermission.caseManage);
    draft.validate();
    final followUp = _followUpUtc(draft.followUpDate);

    final now = nowUtcIso();
    final caseId = newUuidV4();

    // تجميع البيانات الإضافية (الطلبات، القاضي/الدائرة، والحقول الديناميكية) في بنية منظمة.
    final structuredNotes = jsonEncode({
      'matter_type': draft.matterType.code,
      'stage': draft.stage.code,
      'state_name': draft.stateName.trim(),
      'locality_name': draft.localityName.trim(),
      'judge_or_circuit': draft.judgeOrCircuit.trim(),
      'relief_sought': draft.reliefSought.trim(),
      'lawyer_or_agent': draft.lawyerOrAgent.trim(),
      'user_notes': draft.notes.trim(),
      'dynamic_fields': draft.dynamicFields,
    });

    await _db.transaction(() async {
      // 1) إنشاء أو استخدام المحكمة.
      var courtId = draft.courtId;
      if (courtId == null || courtId.trim().isEmpty) {
        courtId = newUuidV4();
        await _db.customInsert(
          'INSERT INTO courts(court_id, name, level, court_type, state_name, locality_name, active, created_at) '
          'VALUES (?,?,?,?,?,?,1,?)',
          variables: [
            Variable.withString(courtId),
            Variable.withString(draft.courtName.trim()),
            Variable.withString(draft.stage.code),
            Variable.withString(draft.caseType.code),
            Variable<String>(
              draft.stateName.trim().isEmpty ? null : draft.stateName.trim(),
            ),
            Variable<String>(
              draft.localityName.trim().isEmpty ? null : draft.localityName.trim(),
            ),
            Variable.withString(now),
          ],
        );
      }

      // 2) إدخال القضية الأساسية.
      await _db.customInsert(
        'INSERT INTO court_cases('
        'case_id, matter_id, court_id, external_case_number, filing_date, '
        'domain_code, subject, procedural_track, status_code, notes, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(caseId),
          Variable<int>(draft.matterId),
          Variable.withString(courtId),
          Variable<String>(
            draft.caseNumber?.trim().isEmpty ?? true
                ? null
                : draft.caseNumber!.trim(),
          ),
          Variable.withString(draft.filingDate.trim()),
          Variable.withString(draft.caseType.code),
          Variable.withString(draft.subject.trim()),
          Variable.withString('${draft.matterType.code}:${draft.stage.code}'),
          Variable.withString('active'),
          Variable.withString(structuredNotes),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      // 3) إدخال المدعي/الشاكي وربطه بالقضية مع المحامي/الوكيل.
      final claimantId = newUuidV4();
      await _db.customInsert(
        'INSERT INTO parties(party_id, person_or_org, display_name, created_at) VALUES (?,?,?,?)',
        variables: [
          Variable.withString(claimantId),
          Variable.withString('person'),
          Variable.withString(draft.claimantOrComplainant.trim()),
          Variable.withString(now),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_parties(case_id, party_id, party_role, represented_by) VALUES (?,?,?,?)',
        variables: [
          Variable.withString(caseId),
          Variable.withString(claimantId),
          Variable.withString(
            draft.caseType.isCriminal ? 'complainant' : 'claimant',
          ),
          Variable<String>(
            draft.lawyerOrAgent.trim().isEmpty ? null : draft.lawyerOrAgent.trim(),
          ),
        ],
      );

      // 4) إدخال المدعى عليه/المتهم وربطه بالقضية.
      final defendantId = newUuidV4();
      await _db.customInsert(
        'INSERT INTO parties(party_id, person_or_org, display_name, created_at) VALUES (?,?,?,?)',
        variables: [
          Variable.withString(defendantId),
          Variable.withString('person'),
          Variable.withString(draft.defendantOrAccused.trim()),
          Variable.withString(now),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_parties(case_id, party_id, party_role) VALUES (?,?,?)',
        variables: [
          Variable.withString(caseId),
          Variable.withString(defendantId),
          Variable.withString(
            draft.caseType.isCriminal ? 'accused' : 'defendant',
          ),
        ],
      );

      // 5) ربط المستندات المرفقة إن وجدت.
      for (final docId in draft.attachedDocumentIds) {
        if (docId.trim().isEmpty) continue;
        await _db.customInsert(
          'INSERT OR IGNORE INTO document_links(document_id, entity_type, entity_id, relationship_type) '
          "VALUES (?,?,?,'attachment')",
          variables: [
            Variable.withString(docId.trim()),
            Variable.withString('court_case'),
            Variable.withString(caseId),
          ],
        );
      }

      // 6) إنشاء مهمة وتذكير عند تحديد موعد متابعة.
      if (followUp != null) {
        final taskId = newUuidV4();
        final reminderId = newUuidV4();
        await _db.customInsert(
          'INSERT INTO tasks(task_id, title, due_at, priority, status, linked_entity_type, linked_entity_id, created_at, updated_at) '
          "VALUES (?,?,?,'medium','pending','court_case',?,?,?)",
          variables: [
            Variable.withString(taskId),
            Variable.withString('متابعة القضية: ${draft.subject.trim()}'),
            Variable.withString(followUp),
            Variable.withString(caseId),
            Variable.withString(now),
            Variable.withString(now),
          ],
        );
        await _db.customInsert(
          'INSERT INTO reminders(reminder_id, task_id, fire_at, channel, enabled, reminder_type, created_at) '
          "VALUES (?,?,?,'notification',1,'follow_up',?)",
          variables: [
            Variable.withString(reminderId),
            Variable.withString(taskId),
            Variable.withString(followUp),
            Variable.withString(now),
          ],
        );
      }

      // 7) سجل التدقيق الإلزامي.
      await _db.logAudit(
        action: 'case.create_dynamic',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });

    return caseId;
  }

  /// يحوّل YYYY-MM-DD إلى التاسعة صباحاً بالتوقيت المحلي، مخزنة بصيغة UTC.
  static String? _followUpUtc(String? input) {
    final text = input?.trim() ?? '';
    if (text.isEmpty) return null;
    final d = DateTime.tryParse(text);
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text);
    // DateTime.tryParse يقبل 2027-02-31 ويرحّلها؛ نرفض ذلك.
    if (d == null || !dateOnly || d.toIso8601String().substring(0, 10) != text) {
      throw const ValidationError('موعد المتابعة يجب أن يكون بصيغة YYYY-MM-DD.');
    }
    final at = DateTime(d.year, d.month, d.day, 9);
    if (!at.isAfter(DateTime.now())) {
      throw const ValidationError('موعد المتابعة (9 صباحاً) يجب أن يكون في المستقبل.');
    }
    return at.toUtc().toIso8601String();
  }
}
