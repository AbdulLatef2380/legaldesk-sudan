import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/models.dart';

/// مستودع بيئة المحكمة التجريبية (المرحلة 3).
/// معزول تماماً عن خزينة المحامي: يرفض العمل على أي خزينة ليست من نوع courtRegistry.
class CourtRegistryRepository {
  CourtRegistryRepository(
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
        'هذه العملية متاحة فقط داخل خزينة سجل محكمة تجريبي مستقلة.',
      );
    }
  }

  /// إنشاء قيد محلي تجريبي (لا يُسمى رقماً رسمياً).
  Future<String> registerLocalCase({
    required String localRegistryRef,
    required String domainCode,
    String? courtId,
    String? subject,
    String? notes,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);
    final ref = localRegistryRef.trim();
    if (ref.isEmpty) {
      throw const ValidationError('رقم القيد المحلي التجريبي مطلوب.');
    }
    final caseId = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO court_cases(case_id, matter_id, court_id, external_case_number, filing_date, '
        'domain_code, subject, procedural_track, status_code, notes, created_at, updated_at) '
        'VALUES (NULLIF(?, \'\'), NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(caseId),
          Variable<String>(courtId),
          Variable.withString(ref),
          Variable.withString(now),
          Variable.withString(domainCode),
          Variable<String>(subject?.trim()),
          Variable.withString('trial_registry'),
          Variable.withString('registered_local'),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'court_registry.case_register',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
      );
    });
    return caseId;
  }

  /// إنشاء مسودة محضر جلسة (موظف القيد أو القاضي).
  Future<HearingMinuteRecord> draftMinute({
    required String hearingId,
    required String body,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.hearingMinuteDraft);
    final clean = body.trim();
    if (clean.isEmpty) {
      throw const ValidationError('نص المحضر مطلوب.');
    }
    final latest = await _db
        .customSelect(
          'SELECT COALESCE(MAX(version_no), 0) AS max_v FROM hearing_minutes WHERE hearing_id = ?',
          variables: [Variable.withString(hearingId)],
        )
        .getSingle();
    final nextVersion = latest.read<int>('max_v') + 1;
    final minuteId = newUuidV4();
    final hash = await sha256Hex(utf8.encode(clean));
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO hearing_minutes(minute_id, hearing_id, version_no, body, status, '
        'content_sha256, drafted_by, created_at) VALUES (?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(minuteId),
          Variable.withString(hearingId),
          Variable.withInt(nextVersion),
          Variable.withString(clean),
          Variable.withString('draft'),
          Variable.withString(hash),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'minute.draft',
        entityType: 'hearing_minute',
        entityId: minuteId,
        actorId: actorId,
        afterHash: hash,
      );
    });

    return HearingMinuteRecord(
      minuteId: minuteId,
      hearingId: hearingId,
      versionNo: nextVersion,
      body: clean,
      status: 'draft',
      contentSha256: hash,
      draftedBy: actorId,
      createdAt: now,
    );
  }

  /// اعتماد مسودة محضر (القاضي المخول فقط).
  Future<void> approveMinute(String minuteId) async {
    _requireCourtVault();
    _guard.require(AppPermission.hearingMinuteApprove);
    final row = await _db
        .customSelect(
          'SELECT status, content_sha256 FROM hearing_minutes WHERE minute_id = ?',
          variables: [Variable.withString(minuteId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('المحضر غير موجود.');
    if (row.read<String>('status') != 'draft') {
      throw const ValidationError('يمكن اعتماد المسودات فقط.');
    }
    final hash = row.read<String>('content_sha256');
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customUpdate(
        "UPDATE hearing_minutes SET status = 'approved', approved_by = ?, approved_at = ? "
        'WHERE minute_id = ?',
        variables: [
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(minuteId),
        ],
      );
      await _db.logAudit(
        action: 'minute.approve',
        entityType: 'hearing_minute',
        entityId: minuteId,
        actorId: actorId,
        afterHash: hash,
      );
    });
  }

  /// تصحيح محضر معتمد بإنشاء نسخة جديدة مرتبطة بـ supersedes_id دون مسح النسخة السابقة.
  Future<HearingMinuteRecord> correctApprovedMinute({
    required String approvedMinuteId,
    required String correctedBody,
    required String correctionReason,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.hearingMinuteApprove);
    final cleanBody = correctedBody.trim();
    final cleanReason = correctionReason.trim();
    if (cleanBody.isEmpty || cleanReason.isEmpty) {
      throw const ValidationError('نص التصحيح وسبب التصحيح مطلوبان.');
    }

    final old = await _db
        .customSelect(
          'SELECT hearing_id, version_no, status, content_sha256 FROM hearing_minutes WHERE minute_id = ?',
          variables: [Variable.withString(approvedMinuteId)],
        )
        .getSingleOrNull();
    if (old == null) throw const NotFoundError('المحضر الأصلي غير موجود.');
    if (old.read<String>('status') != 'approved') {
      throw const ValidationError('مسار التصحيح مخصص للمحاضر المعتمدة فقط.');
    }

    final hearingId = old.read<String>('hearing_id');
    final oldHash = old.read<String>('content_sha256');
    final nextVersion = old.read<int>('version_no') + 1;
    final newMinuteId = newUuidV4();
    final newHash = await sha256Hex(utf8.encode(cleanBody));
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customUpdate(
        "UPDATE hearing_minutes SET status = 'superseded' WHERE minute_id = ?",
        variables: [Variable.withString(approvedMinuteId)],
      );
      await _db.customInsert(
        'INSERT INTO hearing_minutes(minute_id, hearing_id, version_no, body, status, '
        'content_sha256, drafted_by, approved_by, approved_at, supersedes_id, correction_reason, created_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newMinuteId),
          Variable.withString(hearingId),
          Variable.withInt(nextVersion),
          Variable.withString(cleanBody),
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
        action: 'minute.correct',
        entityType: 'hearing_minute',
        entityId: newMinuteId,
        actorId: actorId,
        beforeHash: oldHash,
        afterHash: newHash,
        reason: cleanReason,
      );
    });

    return HearingMinuteRecord(
      minuteId: newMinuteId,
      hearingId: hearingId,
      versionNo: nextVersion,
      body: cleanBody,
      status: 'approved',
      contentSha256: newHash,
      draftedBy: actorId,
      approvedBy: actorId,
      approvedAt: now,
      supersedesId: approvedMinuteId,
      correctionReason: cleanReason,
      createdAt: now,
    );
  }

  /// تسجيل بينة/دليل مع بصمة رقمية وصفية (لا يقرر القبول أو الحجية).
  Future<EvidenceItemRecord> registerEvidence({
    required String caseId,
    required String description,
    required String evidenceType,
    String? receivedFrom,
    String? originalDocumentId,
    String? sha256,
    String? notes,
  }) async {
    _requireCourtVault();
    final cleanDesc = description.trim();
    if (cleanDesc.isEmpty) {
      throw const ValidationError('وصف البينة مطلوب.');
    }
    final evidenceId = newUuidV4();
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO evidence_items(evidence_id, case_id, description, evidence_type, '
        'received_at, received_from, original_document_id, sha256, custody_status, notes, created_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(evidenceId),
          Variable.withString(caseId),
          Variable.withString(cleanDesc),
          Variable.withString(evidenceType.trim()),
          Variable.withString(now),
          Variable<String>(receivedFrom?.trim()),
          Variable<String>(originalDocumentId),
          Variable<String>(sha256),
          Variable.withString('received'),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
        ],
      );
      await _db.customInsert(
        'INSERT INTO evidence_custody_events(custody_event_id, evidence_id, from_holder, '
        'to_holder, transferred_at, purpose, notes, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(evidenceId),
          Variable<String>(receivedFrom?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString('initial_receipt'),
          Variable<String>(notes?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'evidence.register',
        entityType: 'evidence_item',
        entityId: evidenceId,
        actorId: actorId,
        afterHash: sha256,
      );
    });

    return EvidenceItemRecord(
      evidenceId: evidenceId,
      caseId: caseId,
      description: cleanDesc,
      evidenceType: evidenceType.trim(),
      receivedAt: now,
      receivedFrom: receivedFrom?.trim(),
      originalDocumentId: originalDocumentId,
      sha256: sha256,
      custodyStatus: 'received',
      notes: notes?.trim(),
      createdAt: now,
    );
  }

  /// توثيق انتقال حيازة البينة (Chain of Custody).
  Future<void> transferEvidenceCustody({
    required String evidenceId,
    required String fromHolder,
    required String toHolder,
    required String purpose,
    String? notes,
  }) async {
    _requireCourtVault();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO evidence_custody_events(custody_event_id, evidence_id, from_holder, '
        'to_holder, transferred_at, purpose, notes, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(evidenceId),
          Variable.withString(fromHolder.trim()),
          Variable.withString(toHolder.trim()),
          Variable.withString(now),
          Variable.withString(purpose.trim()),
          Variable<String>(notes?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.customUpdate(
        "UPDATE evidence_items SET custody_status = 'transferred' WHERE evidence_id = ?",
        variables: [Variable.withString(evidenceId)],
      );
      await _db.logAudit(
        action: 'evidence.transfer',
        entityType: 'evidence_item',
        entityId: evidenceId,
        actorId: actorId,
        reason: purpose.trim(),
      );
    });
  }

  Future<List<HearingMinuteRecord>> listMinutes(String hearingId) async {
    _requireCourtVault();
    return (await _db
            .customSelect(
              'SELECT * FROM hearing_minutes WHERE hearing_id = ? ORDER BY version_no ASC',
              variables: [Variable.withString(hearingId)],
            )
            .get())
        .map((r) => HearingMinuteRecord.fromRow(r.data))
        .toList();
  }

  Future<List<EvidenceItemRecord>> listEvidence() async {
    _requireCourtVault();
    return (await _db
            .customSelect('SELECT * FROM evidence_items ORDER BY created_at DESC')
            .get())
        .map((r) => EvidenceItemRecord.fromRow(r.data))
        .toList();
  }

  Future<List<EvidenceCustodyEventRecord>> listCustodyEvents(
    String evidenceId,
  ) async {
    _requireCourtVault();
    return (await _db
            .customSelect(
              'SELECT * FROM evidence_custody_events WHERE evidence_id = ? ORDER BY created_at ASC',
              variables: [Variable.withString(evidenceId)],
            )
            .get())
        .map((r) => EvidenceCustodyEventRecord.fromRow(r.data))
        .toList();
  }
}
