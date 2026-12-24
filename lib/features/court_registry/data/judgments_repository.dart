import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/judgment_models.dart';

/// مستودع إدارة الأحكام والقرارات والأوامر القضائية والطعون والتنفيذ (المرحلة 5).
///
/// الضوابط الصارمة:
/// - معزول كلياً داخل خزينة courtRegistry.
/// - فصل صارم بين المسودة (للقاضي المخول فقط عبر judgmentIssue) والحكم المعتمد
///   (لأصحاب صلاحية judgmentView).
/// - إصدار/اعتماد الحكم حصري للقاضي المخول (AppPermission.judgmentIssue).
/// - لا يُعدَّل أو يُحذَف أي حكم معتمد (مُشغّلات SQLite + تصحيح عبر نسخة جديدة).
class JudgmentsRepository {
  JudgmentsRepository(
    this._db,
    this._session,
    this._guard, {
    this.actorId = 'local_judge',
  });

  final VaultDb _db;
  final VaultSession _session;
  final PermissionGuard _guard;
  final String actorId;

  void _requireCourtVault() {
    if (_session.type != VaultType.courtRegistry) {
      throw const PermissionDeniedError(
        'الأحكام والقرارات متاحة فقط داخل خزينة سجل محكمة مستقلة.',
      );
    }
  }

  void _validateDraft(JudgmentDraftInput input) {
    if (input.registryNo.trim().isEmpty) {
      throw const ValidationError('رقم القضية مطلوب.');
    }
    if (input.title.trim().isEmpty) {
      throw const ValidationError('عنوان القرار/الحكم مطلوب.');
    }
    if (input.operativeText.trim().isEmpty) {
      throw const ValidationError('منطوق الحكم أو نص القرار/الأمر مطلوب.');
    }
    if (input.reasoning.trim().isEmpty) {
      throw const ValidationError('أسباب الحكم أو القرار مطلوبة.');
    }
  }

  Future<CourtJudgmentRecord> _getUnchecked(String judgmentId) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM court_judgments WHERE judgment_id = ?',
          variables: [Variable.withString(judgmentId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('الحكم أو القرار غير موجود.');
    }
    return CourtJudgmentRecord.fromRow(row.data);
  }

  /// إنشاء مسودة حكم أو قرار أو أمر (حصرية للقاضي المخول فقط).
  Future<CourtJudgmentRecord> saveDraft({
    required String caseId,
    required JudgmentDraftInput input,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentIssue);
    _validateDraft(input);

    final hash = await sha256Hex(utf8.encode(input.toCanonicalJson()));
    final now = nowUtcIso();
    final id = newUuidV4();

    await _db.transaction(() async {
      final latest = await _db
          .customSelect(
            'SELECT COALESCE(MAX(version_no), 0) AS max_v FROM court_judgments '
            'WHERE case_id = ? AND decision_kind = ?',
            variables: [
              Variable.withString(caseId),
              Variable.withString(input.decisionKind.code),
            ],
          )
          .getSingle();
      final nextVersion = latest.read<int>('max_v') + 1;

      await _db.customInsert(
        'INSERT INTO court_judgments('
        'judgment_id, case_id, registry_no, decision_kind, version_no, title, '
        'operative_text, reasoning, case_outcome, pronounced_at_utc, status, '
        'appeal_status, execution_status, content_sha256, drafted_by, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(caseId),
          Variable.withString(input.registryNo.trim()),
          Variable.withString(input.decisionKind.code),
          Variable.withInt(nextVersion),
          Variable.withString(input.title.trim()),
          Variable.withString(input.operativeText.trim()),
          Variable.withString(input.reasoning.trim()),
          Variable.withString(input.caseOutcome.code),
          Variable<String>(input.pronouncedAtUtc?.trim()),
          Variable.withString('draft'),
          Variable.withString(JudgmentAppealStatus.none.code),
          Variable.withString(JudgmentExecutionStatus.notStarted.code),
          Variable.withString(hash),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'judgment.draft',
        entityType: input.decisionKind.code,
        entityId: id,
        actorId: actorId,
        afterHash: hash,
        reason: 'v$nextVersion (${input.registryNo.trim()})',
      );
    });

    return _getUnchecked(id);
  }

  /// اعتماد/إصدار مسودة حكم أو قرار نهائي (حصرية للقاضي المخول فقط).
  Future<CourtJudgmentRecord> approveAndIssue(
    String judgmentId, {
    String? pronouncedAtUtc,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentIssue);

    return _db.transaction(() async {
      final current = await _getUnchecked(judgmentId);
      if (!current.isDraft) {
        throw const ValidationError('يمكن اعتماد المسودات فقط.');
      }
      final now = nowUtcIso();
      final effectivePronounced = (pronouncedAtUtc?.trim().isNotEmpty ?? false)
          ? pronouncedAtUtc!.trim()
          : (current.pronouncedAtUtc ?? now);

      await _db.customUpdate(
        "UPDATE court_judgments SET status = 'approved', issued_by = ?, issued_at = ?, "
        'pronounced_at_utc = ?, updated_at = ? WHERE judgment_id = ?',
        variables: [
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(effectivePronounced),
          Variable.withString(now),
          Variable.withString(judgmentId),
        ],
      );

      if (current.decisionKind == JudicialDecisionKind.judgment) {
        await _db.customUpdate(
          "UPDATE court_registry_entries SET file_status = 'decided', updated_at = ? "
          'WHERE case_id = ?',
          variables: [Variable.withString(now), Variable.withString(current.caseId)],
        );
        await _db.customUpdate(
          "UPDATE court_cases SET status_code = 'decided', updated_at = ? WHERE case_id = ?",
          variables: [Variable.withString(now), Variable.withString(current.caseId)],
        );
      }

      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(current.caseId),
          Variable.withString('${current.decisionKind.code}_issued'),
          Variable.withString(effectivePronounced),
          Variable.withString(
            'اعتماد ${current.decisionKind.labelAr}: ${current.title} (${current.caseOutcome.labelAr})',
          ),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'judgment.issue',
        entityType: current.decisionKind.code,
        entityId: judgmentId,
        actorId: actorId,
        afterHash: current.contentSha256,
        reason: current.registryNo,
      );

      return _getUnchecked(judgmentId);
    });
  }

  /// تصحيح حكم/قرار معتمد بإنشاء نسخة جديدة مؤرخة دون المساس بالنسخة السابقة.
  Future<CourtJudgmentRecord> issueCorrectionVersion({
    required String approvedJudgmentId,
    required JudgmentDraftInput correctedInput,
    required String correctionReason,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentIssue);
    _validateDraft(correctedInput);
    final cleanReason = correctionReason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب التصحيح مطلوب لتوثيق النسخة الجديدة.');
    }

    final newHash = await sha256Hex(utf8.encode(correctedInput.toCanonicalJson()));
    final now = nowUtcIso();
    final newId = newUuidV4();

    await _db.transaction(() async {
      final old = await _getUnchecked(approvedJudgmentId);
      if (!old.isApproved) {
        throw const ValidationError('مسار التصحيح مخصص للنسخ المعتمدة فقط.');
      }
      final latest = await _db
          .customSelect(
            'SELECT COALESCE(MAX(version_no), 0) AS max_v FROM court_judgments '
            'WHERE case_id = ? AND decision_kind = ?',
            variables: [
              Variable.withString(old.caseId),
              Variable.withString(old.decisionKind.code),
            ],
          )
          .getSingle();
      final nextVersion = latest.read<int>('max_v') + 1;

      await _db.customUpdate(
        "UPDATE court_judgments SET status = 'superseded', updated_at = ? WHERE judgment_id = ?",
        variables: [Variable.withString(now), Variable.withString(approvedJudgmentId)],
      );

      await _db.customInsert(
        'INSERT INTO court_judgments('
        'judgment_id, case_id, registry_no, decision_kind, version_no, title, '
        'operative_text, reasoning, case_outcome, pronounced_at_utc, status, '
        'appeal_status, execution_status, execution_notes, content_sha256, '
        'drafted_by, issued_by, issued_at, supersedes_id, correction_reason, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newId),
          Variable.withString(old.caseId),
          Variable.withString(correctedInput.registryNo.trim()),
          Variable.withString(correctedInput.decisionKind.code),
          Variable.withInt(nextVersion),
          Variable.withString(correctedInput.title.trim()),
          Variable.withString(correctedInput.operativeText.trim()),
          Variable.withString(correctedInput.reasoning.trim()),
          Variable.withString(correctedInput.caseOutcome.code),
          Variable<String>(correctedInput.pronouncedAtUtc?.trim() ?? old.pronouncedAtUtc),
          Variable.withString('approved'),
          Variable.withString(old.appealStatus.code),
          Variable.withString(old.executionStatus.code),
          Variable<String>(old.executionNotes),
          Variable.withString(newHash),
          Variable.withString(actorId),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(approvedJudgmentId),
          Variable.withString(cleanReason),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'judgment.correct',
        entityType: old.decisionKind.code,
        entityId: newId,
        actorId: actorId,
        beforeHash: old.contentSha256,
        afterHash: newHash,
        reason: cleanReason,
      );
    });

    return _getUnchecked(newId);
  }

  /// قراءة حكم/قرار مع فرض فصل المسودات عن النسخ المعتمدة.
  Future<CourtJudgmentRecord> getJudgment(String judgmentId) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentView);
    final record = await _getUnchecked(judgmentId);
    if (record.isDraft && !_guard.can(AppPermission.judgmentIssue)) {
      throw const PermissionDeniedError(
        'لا يمكن الاطلاع على مسودة الحكم إلا من القاضي المخول.',
      );
    }
    return record;
  }

  /// استعراض المسودات (للقاضي المخول فقط).
  Future<List<CourtJudgmentRecord>> listDrafts({String? caseId}) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentIssue);
    final sql = caseId == null
        ? "SELECT * FROM court_judgments WHERE status = 'draft' ORDER BY updated_at DESC"
        : "SELECT * FROM court_judgments WHERE status = 'draft' AND case_id = ? ORDER BY updated_at DESC";
    final vars =
        caseId == null ? <Variable<Object>>[] : [Variable.withString(caseId)];
    final rows = await _db.customSelect(sql, variables: vars).get();
    return rows.map((r) => CourtJudgmentRecord.fromRow(r.data)).toList();
  }

  /// استعراض الأحكام والقرارات المعتمدة فقط (لأصحاب صلاحية judgmentView).
  Future<List<CourtJudgmentRecord>> listApproved({
    String? caseId,
    JudicialDecisionKind? kind,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentView);
    final clauses = <String>["status = 'approved'"];
    final vars = <Variable<Object>>[];
    if (caseId != null) {
      clauses.add('case_id = ?');
      vars.add(Variable.withString(caseId));
    }
    if (kind != null) {
      clauses.add('decision_kind = ?');
      vars.add(Variable.withString(kind.code));
    }
    final rows = await _db
        .customSelect(
          'SELECT * FROM court_judgments WHERE ${clauses.join(' AND ')} '
          'ORDER BY COALESCE(pronounced_at_utc, issued_at) DESC',
          variables: vars,
        )
        .get();
    return rows.map((r) => CourtJudgmentRecord.fromRow(r.data)).toList();
  }

  // ---------------------------------------------------------------------------
  // الطعون في الحكم وحالة التنفيذ (Appeals & Execution Tracking)
  // ---------------------------------------------------------------------------

  Future<JudgmentAppealRecord> recordAppeal({
    required String judgmentId,
    required String appellant,
    required String groundsSummary,
    String? appealRef,
    String? appellateCourt,
    String? filedAtUtc,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentView);
    if (appellant.trim().isEmpty || groundsSummary.trim().isEmpty) {
      throw const ValidationError('اسم الطاعن وملخص أسباب الطعن مطلوبان.');
    }

    return _db.transaction(() async {
      final jdg = await _getUnchecked(judgmentId);
      if (!jdg.isApproved) {
        throw const ValidationError('لا يمكن تسجيل طعن إلا على حكم أو قرار معتمد.');
      }
      final now = nowUtcIso();
      final effectiveFiled = (filedAtUtc?.trim().isNotEmpty ?? false)
          ? filedAtUtc!.trim()
          : now;
      final appealId = newUuidV4();

      await _db.customInsert(
        'INSERT INTO judgment_appeals('
        'appeal_id, judgment_id, case_id, appeal_ref, appellate_court, '
        'appellant, grounds_summary, filed_at_utc, status, entered_by, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(appealId),
          Variable.withString(judgmentId),
          Variable.withString(jdg.caseId),
          Variable<String>(appealRef?.trim()),
          Variable<String>(appellateCourt?.trim()),
          Variable.withString(appellant.trim()),
          Variable.withString(groundsSummary.trim()),
          Variable.withString(effectiveFiled),
          Variable.withString(JudgmentAppealStatus.filed.code),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.customUpdate(
        "UPDATE court_judgments SET appeal_status = 'filed', updated_at = ? WHERE judgment_id = ?",
        variables: [Variable.withString(now), Variable.withString(judgmentId)],
      );
      await _db.customUpdate(
        "UPDATE court_registry_entries SET file_status = 'appealed', updated_at = ? WHERE case_id = ?",
        variables: [Variable.withString(now), Variable.withString(jdg.caseId)],
      );

      await _db.logAudit(
        action: 'judgment.appeal_record',
        entityType: 'judgment_appeal',
        entityId: appealId,
        actorId: actorId,
        reason: appealRef?.trim() ?? jdg.registryNo,
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM judgment_appeals WHERE appeal_id = ?',
            variables: [Variable.withString(appealId)],
          )
          .getSingle();
      return JudgmentAppealRecord.fromRow(row.data);
    });
  }

  Future<void> updateExecutionStatus({
    required String judgmentId,
    required JudgmentExecutionStatus status,
    String? executionNotes,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentView);

    await _db.transaction(() async {
      final jdg = await _getUnchecked(judgmentId);
      if (!jdg.isApproved) {
        throw const ValidationError('لا تُحدَّث حالة التنفيذ إلا لقرار أو حكم معتمد.');
      }
      final now = nowUtcIso();
      await _db.customUpdate(
        'UPDATE court_judgments SET execution_status = ?, '
        'execution_notes = COALESCE(?, execution_notes), updated_at = ? '
        'WHERE judgment_id = ?',
        variables: [
          Variable.withString(status.code),
          Variable<String>(executionNotes?.trim()),
          Variable.withString(now),
          Variable.withString(judgmentId),
        ],
      );
      await _db.logAudit(
        action: 'judgment.execution_status',
        entityType: jdg.decisionKind.code,
        entityId: judgmentId,
        actorId: actorId,
        reason: status.code,
      );
    });
  }

  Future<List<JudgmentAppealRecord>> listAppeals(String judgmentId) async {
    _requireCourtVault();
    _guard.require(AppPermission.judgmentView);
    final rows = await _db
        .customSelect(
          'SELECT * FROM judgment_appeals WHERE judgment_id = ? ORDER BY filed_at_utc DESC',
          variables: [Variable.withString(judgmentId)],
        )
        .get();
    return rows.map((r) => JudgmentAppealRecord.fromRow(r.data)).toList();
  }

  Future<String> exportPrintableText(String judgmentId) async {
    final record = await getJudgment(judgmentId);
    return record.renderPrintableArabic();
  }
}
