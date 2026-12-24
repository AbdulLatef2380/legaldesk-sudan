import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/structured_minute_models.dart';

/// مستودع محاضر الجلسات المنظمة والمؤرخة (المرحلة 3 من قسم القاضي والمحكمة).
///
/// يضمن:
/// - محضراً مستقلاً لكل جلسة يحتوي الحقول الـ 12 كاملة.
/// - حفظ نسخة مؤرخة جديدة عند كل تعديل أو تصحيح مع منع الكتابة فوق أي نسخة سابقة
///   أو حذفها (عبر triggers على مستوى SQLite + بصمة SHA-256).
/// - العزل الكامل لخزينة courtRegistry وفرض صلاحيات المسودة/الاعتماد.
class StructuredHearingMinutesRepository {
  StructuredHearingMinutesRepository(
    this._db,
    this._session,
    this._guard, {
    this.actorId = 'local_court_user',
  });

  final VaultDb _db;
  final VaultSession _session;
  final PermissionGuard _guard;
  final String actorId;

  void _requireCourtVault() {
    if (_session.type != VaultType.courtRegistry) {
      throw const PermissionDeniedError(
        'محاضر الجلسات متاحة فقط داخل خزينة سجل محكمة مستقلة.',
      );
    }
  }

  void _validateInput(StructuredMinuteDraftInput input) {
    if (input.registryNo.trim().isEmpty) {
      throw const ValidationError('رقم القضية مطلوب.');
    }
    if (input.hearingDateUtc.trim().isEmpty) {
      throw const ValidationError('تاريخ الجلسة مطلوب.');
    }
    if (input.judgeName.trim().isEmpty) {
      throw const ValidationError('اسم القاضي مطلوب.');
    }
    if (input.proceedings.trim().isEmpty) {
      throw const ValidationError('حقل (ما جرى في الجلسة) مطلوب.');
    }
    if (input.courtDecision.trim().isEmpty) {
      throw const ValidationError('قرار المحكمة مطلوب.');
    }
  }

  Future<StructuredHearingMinute> _getUnchecked(String minuteId) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM structured_hearing_minutes WHERE minute_id = ?',
          variables: [Variable.withString(minuteId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('محضر الجلسة غير موجود.');
    }
    return StructuredHearingMinute.fromRow(row.data);
  }

  /// حفظ نسخة مسودة جديدة مؤرخة من محضر الجلسة دون الكتابة فوق أي نسخة سابقة.
  Future<StructuredHearingMinute> saveDraftVersion({
    required String hearingId,
    required String caseId,
    required StructuredMinuteDraftInput input,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.hearingMinuteDraft);
    _validateInput(input);

    final hash = await sha256Hex(utf8.encode(input.toCanonicalJson()));
    final now = nowUtcIso();
    final minuteId = newUuidV4();

    await _db.transaction(() async {
      final latest = await _db
          .customSelect(
            'SELECT COALESCE(MAX(version_no), 0) AS max_v '
            'FROM structured_hearing_minutes WHERE hearing_id = ?',
            variables: [Variable.withString(hearingId)],
          )
          .getSingle();
      final nextVersion = latest.read<int>('max_v') + 1;

      await _db.customInsert(
        'INSERT INTO structured_hearing_minutes('
        'minute_id, hearing_id, case_id, version_no, registry_no, hearing_date_utc, '
        'judge_name, attendees, absentees, party_representatives, party_requests, '
        'proceedings, submitted_documents, court_decision, postponement_reason, '
        'next_hearing_date_utc, status, content_sha256, drafted_by, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(minuteId),
          Variable.withString(hearingId),
          Variable.withString(caseId),
          Variable.withInt(nextVersion),
          Variable.withString(input.registryNo.trim()),
          Variable.withString(input.hearingDateUtc.trim()),
          Variable.withString(input.judgeName.trim()),
          Variable.withString(input.attendees.trim()),
          Variable.withString(input.absentees.trim()),
          Variable.withString(input.partyRepresentatives.trim()),
          Variable.withString(input.partyRequests.trim()),
          Variable.withString(input.proceedings.trim()),
          Variable.withString(input.submittedDocuments.trim()),
          Variable.withString(input.courtDecision.trim()),
          Variable<String>(input.postponementReason?.trim()),
          Variable<String>(input.nextHearingDateUtc?.trim()),
          Variable.withString('draft'),
          Variable.withString(hash),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'structured_minute.draft',
        entityType: 'structured_hearing_minute',
        entityId: minuteId,
        actorId: actorId,
        afterHash: hash,
        reason: 'v$nextVersion (${input.registryNo.trim()})',
      );
    });

    return _getUnchecked(minuteId);
  }

  /// اعتماد نسخة مسودة (صلاحية القاضي المخول فقط).
  Future<StructuredHearingMinute> approveVersion(String minuteId) async {
    _requireCourtVault();
    _guard.require(AppPermission.hearingMinuteApprove);

    return _db.transaction(() async {
      final current = await _getUnchecked(minuteId);
      if (current.status != 'draft') {
        throw const ValidationError('يمكن اعتماد المسودات فقط.');
      }
      final now = nowUtcIso();
      await _db.customUpdate(
        "UPDATE structured_hearing_minutes SET status = 'approved', approved_by = ?, approved_at = ? "
        'WHERE minute_id = ?',
        variables: [
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(minuteId),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(current.caseId),
          Variable.withString('hearing_minute_approved'),
          Variable.withString(now),
          Variable.withString(
            'اعتماد محضر جلسة (${current.hearingDateUtc}) — نسخة ${current.versionNo}',
          ),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'structured_minute.approve',
        entityType: 'structured_hearing_minute',
        entityId: minuteId,
        actorId: actorId,
        afterHash: current.contentSha256,
      );
      return _getUnchecked(minuteId);
    });
  }

  /// تصحيح محضر معتمد بإنشاء نسخة مؤرخة جديدة مرتبطة بـ supersedes_id
  /// مع إبقاء النسخة السابقة محفوظة كما هي دون كتابة فوقها.
  Future<StructuredHearingMinute> createCorrectionVersion({
    required String approvedMinuteId,
    required StructuredMinuteDraftInput correctedInput,
    required String correctionReason,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.hearingMinuteApprove);
    _validateInput(correctedInput);
    final cleanReason = correctionReason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب التصحيح مطلوب لتوثيق النسخة الجديدة.');
    }

    final newHash = await sha256Hex(utf8.encode(correctedInput.toCanonicalJson()));
    final now = nowUtcIso();
    final newMinuteId = newUuidV4();

    await _db.transaction(() async {
      final old = await _getUnchecked(approvedMinuteId);
      if (old.status != 'approved') {
        throw const ValidationError('مسار التصحيح مخصص للمحاضر المعتمدة فقط.');
      }
      final latest = await _db
          .customSelect(
            'SELECT COALESCE(MAX(version_no), 0) AS max_v '
            'FROM structured_hearing_minutes WHERE hearing_id = ?',
            variables: [Variable.withString(old.hearingId)],
          )
          .getSingle();
      final nextVersion = latest.read<int>('max_v') + 1;

      await _db.customUpdate(
        "UPDATE structured_hearing_minutes SET status = 'superseded' WHERE minute_id = ?",
        variables: [Variable.withString(approvedMinuteId)],
      );

      await _db.customInsert(
        'INSERT INTO structured_hearing_minutes('
        'minute_id, hearing_id, case_id, version_no, registry_no, hearing_date_utc, '
        'judge_name, attendees, absentees, party_representatives, party_requests, '
        'proceedings, submitted_documents, court_decision, postponement_reason, '
        'next_hearing_date_utc, status, content_sha256, drafted_by, approved_by, '
        'approved_at, supersedes_id, correction_reason, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newMinuteId),
          Variable.withString(old.hearingId),
          Variable.withString(old.caseId),
          Variable.withInt(nextVersion),
          Variable.withString(correctedInput.registryNo.trim()),
          Variable.withString(correctedInput.hearingDateUtc.trim()),
          Variable.withString(correctedInput.judgeName.trim()),
          Variable.withString(correctedInput.attendees.trim()),
          Variable.withString(correctedInput.absentees.trim()),
          Variable.withString(correctedInput.partyRepresentatives.trim()),
          Variable.withString(correctedInput.partyRequests.trim()),
          Variable.withString(correctedInput.proceedings.trim()),
          Variable.withString(correctedInput.submittedDocuments.trim()),
          Variable.withString(correctedInput.courtDecision.trim()),
          Variable<String>(correctedInput.postponementReason?.trim()),
          Variable<String>(correctedInput.nextHearingDateUtc?.trim()),
          Variable.withString('approved'),
          Variable.withString(newHash),
          Variable.withString(actorId),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(approvedMinuteId),
          Variable.withString(cleanReason),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'structured_minute.correct',
        entityType: 'structured_hearing_minute',
        entityId: newMinuteId,
        actorId: actorId,
        beforeHash: old.contentSha256,
        afterHash: newHash,
        reason: cleanReason,
      );
    });

    return _getUnchecked(newMinuteId);
  }

  /// استعراض كامل التاريخ المؤرخ لنسخ محضر جلسة واحدة (الأقدم للأحدث).
  Future<List<StructuredHearingMinute>> listVersionsForHearing(
    String hearingId,
  ) async {
    _requireCourtVault();
    final rows = await _db
        .customSelect(
          'SELECT * FROM structured_hearing_minutes '
          'WHERE hearing_id = ? ORDER BY version_no ASC',
          variables: [Variable.withString(hearingId)],
        )
        .get();
    return rows.map((r) => StructuredHearingMinute.fromRow(r.data)).toList();
  }

  /// استعراض جميع محاضر جلسات قضية واحدة.
  Future<List<StructuredHearingMinute>> listMinutesForCase(String caseId) async {
    _requireCourtVault();
    final rows = await _db
        .customSelect(
          'SELECT * FROM structured_hearing_minutes '
          'WHERE case_id = ? ORDER BY hearing_date_utc DESC, version_no DESC',
          variables: [Variable.withString(caseId)],
        )
        .get();
    return rows.map((r) => StructuredHearingMinute.fromRow(r.data)).toList();
  }

  /// أحدث نسخة معتمدة لجلسة معينة (إن وجدت).
  Future<StructuredHearingMinute?> getLatestApproved(String hearingId) async {
    _requireCourtVault();
    final row = await _db
        .customSelect(
          "SELECT * FROM structured_hearing_minutes "
          "WHERE hearing_id = ? AND status = 'approved' "
          'ORDER BY version_no DESC LIMIT 1',
          variables: [Variable.withString(hearingId)],
        )
        .getSingleOrNull();
    return row == null ? null : StructuredHearingMinute.fromRow(row.data);
  }

  /// تصدير نص محضر جاهز للطباعة والأرشفة مع البصمة الرقمية وبيانات الإصدار.
  Future<String> exportPrintableText(String minuteId) async {
    _requireCourtVault();
    final minute = await _getUnchecked(minuteId);
    return minute.renderPrintableArabic();
  }
}
