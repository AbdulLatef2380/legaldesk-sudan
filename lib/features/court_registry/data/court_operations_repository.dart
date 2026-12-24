import '../../../core/permissions/rbac.dart';
import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/court_operations_models.dart';

/// مستودع العمليات التشغيلية لقسم القاضي والمحكمة (المرحلة 6):
/// 1) إدارة الإشعارات والتبليغات والإعلانات القضائية (`court_notices`).
/// 2) إجراءات الإغلاق والأرشفة القضائية (`court_archive_records`).
/// 3) التقارير والإحصاءات القضائية وتصدير CSV دون إنترنت.
///
/// معزول كلياً داخل خزينة courtRegistry.
class CourtOperationsRepository {
  CourtOperationsRepository(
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
        'العمليات القضائية متاحة فقط داخل خزينة سجل محكمة مستقلة.',
      );
    }
  }

  Future<String> _nextSeqNo(String table, String column, String prefix) async {
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM $table WHERE $column LIKE ?',
          variables: [Variable.withString('$prefix%')],
        )
        .getSingle();
    final seq = row.read<int>('c') + 1;
    return '$prefix${seq.toString().padLeft(4, '0')}';
  }

  // ---------------------------------------------------------------------------
  // 1) الإشعارات والتبليغات القضائية (Court Notices & Service)
  // ---------------------------------------------------------------------------

  Future<CourtNoticeRecord> issueNotice({
    required String caseId,
    required String recipientName,
    required CourtNoticeType noticeType,
    required NoticeDeliveryMethod deliveryMethod,
    String? recipientRole,
    String? scheduledDateUtc,
    String? notes,
  }) async {
    _guard.requireAny(const [AppPermission.courtRegistryCreate]);
    _requireCourtVault();
    if (recipientName.trim().isEmpty) {
      throw const ValidationError('اسم المُعلَن/المبلَّغ مطلوب.');
    }

    return _db.transaction(() async {
      final exists = await _db
          .customSelect(
            'SELECT case_id FROM court_cases WHERE case_id = ?',
            variables: [Variable.withString(caseId)],
          )
          .getSingleOrNull();
      if (exists == null) {
        throw const NotFoundError('سجل الدعوى غير موجود.');
      }

      final now = nowUtcIso();
      final year = DateTime.now().toUtc().year;
      final noticeNo =
          await _nextSeqNo('court_notices', 'notice_no', 'NTC-$year-');
      final noticeId = newUuidV4();

      await _db.customInsert(
        'INSERT INTO court_notices('
        'notice_id, notice_no, case_id, recipient_name, recipient_role, notice_type, '
        'delivery_method, scheduled_date_utc, issued_at, status, notes, entered_by, '
        'created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(noticeId),
          Variable.withString(noticeNo),
          Variable.withString(caseId),
          Variable.withString(recipientName.trim()),
          Variable<String>(recipientRole?.trim()),
          Variable.withString(noticeType.code),
          Variable.withString(deliveryMethod.code),
          Variable<String>(scheduledDateUtc?.trim()),
          Variable.withString(now),
          Variable.withString(CourtNoticeStatus.issued.code),
          Variable<String>(notes?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'court_notice.issue',
        entityType: 'court_notice',
        entityId: noticeId,
        actorId: actorId,
        reason: '$noticeNo -> ${recipientName.trim()}',
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM court_notices WHERE notice_id = ?',
            variables: [Variable.withString(noticeId)],
          )
          .getSingle();
      return CourtNoticeRecord.fromRow(row.data);
    });
  }

  Future<void> markNoticeServed({
    required String noticeId,
    required String proofRef,
    String? servedAtUtc,
    String? notes,
  }) async {
    _guard.requireAny(const [AppPermission.courtRegistryCreate]);
    _requireCourtVault();
    if (proofRef.trim().isEmpty) {
      throw const ValidationError('رقم محضر التبليغ أو إثبات التسليم مطلوب.');
    }

    await _db.transaction(() async {
      final row = await _db
          .customSelect(
            'SELECT case_id, notice_no FROM court_notices WHERE notice_id = ?',
            variables: [Variable.withString(noticeId)],
          )
          .getSingleOrNull();
      if (row == null) throw const NotFoundError('الإشعار غير موجود.');

      final now = nowUtcIso();
      final effectiveServed = (servedAtUtc?.trim().isNotEmpty ?? false)
          ? servedAtUtc!.trim()
          : now;

      await _db.customUpdate(
        "UPDATE court_notices SET status = 'served', served_at = ?, proof_ref = ?, "
        'notes = COALESCE(?, notes), updated_at = ? WHERE notice_id = ?',
        variables: [
          Variable.withString(effectiveServed),
          Variable.withString(proofRef.trim()),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
          Variable.withString(noticeId),
        ],
      );

      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(row.read<String>('case_id')),
          Variable.withString('notice_served'),
          Variable.withString(effectiveServed),
          Variable.withString(
            'إتمام التبليغ ${row.read<String>('notice_no')} — إثبات: ${proofRef.trim()}',
          ),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'court_notice.served',
        entityType: 'court_notice',
        entityId: noticeId,
        actorId: actorId,
        reason: proofRef.trim(),
      );
    });
  }

  Future<void> markNoticeFailed({
    required String noticeId,
    required String failureReason,
  }) async {
    _guard.requireAny(const [AppPermission.courtRegistryCreate]);
    _requireCourtVault();
    if (failureReason.trim().isEmpty) {
      throw const ValidationError('سبب تعذر التبليغ مطلوب.');
    }

    await _db.transaction(() async {
      final row = await _db
          .customSelect(
            'SELECT notice_no FROM court_notices WHERE notice_id = ?',
            variables: [Variable.withString(noticeId)],
          )
          .getSingleOrNull();
      if (row == null) throw const NotFoundError('الإشعار غير موجود.');

      final now = nowUtcIso();
      await _db.customUpdate(
        "UPDATE court_notices SET status = 'failed', failure_reason = ?, updated_at = ? "
        'WHERE notice_id = ?',
        variables: [
          Variable.withString(failureReason.trim()),
          Variable.withString(now),
          Variable.withString(noticeId),
        ],
      );
      await _db.logAudit(
        action: 'court_notice.failed',
        entityType: 'court_notice',
        entityId: noticeId,
        actorId: actorId,
        reason: failureReason.trim(),
      );
    });
  }

  Future<List<CourtNoticeRecord>> listNoticesForCase(String caseId) async {
    _requireCourtVault();
    final rows = await _db
        .customSelect(
          'SELECT * FROM court_notices WHERE case_id = ? ORDER BY issued_at DESC',
          variables: [Variable.withString(caseId)],
        )
        .get();
    return rows.map((r) => CourtNoticeRecord.fromRow(r.data)).toList();
  }

  Future<List<CourtNoticeRecord>> listPendingNotices() async {
    _requireCourtVault();
    final rows = await _db
        .customSelect(
          "SELECT * FROM court_notices WHERE status IN ('issued', 'in_transit') "
          'ORDER BY issued_at ASC',
        )
        .get();
    return rows.map((r) => CourtNoticeRecord.fromRow(r.data)).toList();
  }

  // ---------------------------------------------------------------------------
  // 2) الإغلاق والأرشفة القضائية (Judicial Closure & Archiving)
  // ---------------------------------------------------------------------------

  Future<CourtArchiveRecord> closeAndArchiveCase({
    required String caseId,
    required CaseClosureReason closureReason,
    String? storageLocation,
    String? retentionNote,
  }) async {
    _guard.requireAny(const [AppPermission.courtRegistryCreate, AppPermission.judgmentIssue]);
    _requireCourtVault();

    return _db.transaction(() async {
      final entryRow = await _db
          .customSelect(
            'SELECT registry_no, file_status FROM court_registry_entries WHERE case_id = ?',
            variables: [Variable.withString(caseId)],
          )
          .getSingleOrNull();
      if (entryRow == null) {
        throw const NotFoundError('سجل قيد الدعوى غير موجود.');
      }
      final registryNo = entryRow.read<String>('registry_no');

      final existingArchive = await _db
          .customSelect(
            'SELECT archive_id FROM court_archive_records WHERE case_id = ?',
            variables: [Variable.withString(caseId)],
          )
          .getSingleOrNull();
      if (existingArchive != null) {
        throw const ValidationError('ملف الدعوى مؤرشف مسبقاً.');
      }

      final now = nowUtcIso();
      final year = DateTime.now().toUtc().year;
      final archiveNo =
          await _nextSeqNo('court_archive_records', 'archive_no', 'ARC-$year-');
      final archiveId = newUuidV4();

      // بصمة ملخص حالة الملف عند الإغلاق والأرشفة
      final snapshotPayload = jsonEncode({
        'case_id': caseId,
        'registry_no': registryNo,
        'closure_reason': closureReason.code,
        'archived_at': now,
        'minutes_count': (await _db
                .customSelect(
                  'SELECT COUNT(*) c FROM structured_hearing_minutes WHERE case_id = ?',
                  variables: [Variable.withString(caseId)],
                )
                .getSingle())
            .read<int>('c'),
        'evidence_count': (await _db
                .customSelect(
                  'SELECT COUNT(*) c FROM evidence_items WHERE case_id = ?',
                  variables: [Variable.withString(caseId)],
                )
                .getSingle())
            .read<int>('c'),
        'judgments_count': (await _db
                .customSelect(
                  "SELECT COUNT(*) c FROM court_judgments WHERE case_id = ? AND status = 'approved'",
                  variables: [Variable.withString(caseId)],
                )
                .getSingle())
            .read<int>('c'),
      });
      final snapshotHash = await sha256Hex(utf8.encode(snapshotPayload));

      await _db.customInsert(
        'INSERT INTO court_archive_records('
        'archive_id, archive_no, case_id, registry_no, closure_reason, archived_at, '
        'storage_location, retention_note, snapshot_sha256, archived_by, status, '
        'created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(archiveId),
          Variable.withString(archiveNo),
          Variable.withString(caseId),
          Variable.withString(registryNo),
          Variable.withString(closureReason.code),
          Variable.withString(now),
          Variable<String>(storageLocation?.trim()),
          Variable<String>(retentionNote?.trim()),
          Variable.withString(snapshotHash),
          Variable.withString(actorId),
          Variable.withString('archived'),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.customUpdate(
        "UPDATE court_registry_entries SET file_status = 'archived', updated_at = ? WHERE case_id = ?",
        variables: [Variable.withString(now), Variable.withString(caseId)],
      );
      await _db.customUpdate(
        "UPDATE court_cases SET status_code = 'archived', updated_at = ? WHERE case_id = ?",
        variables: [Variable.withString(now), Variable.withString(caseId)],
      );
      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('case_archived'),
          Variable.withString(now),
          Variable.withString(
            'إغلاق وأرشفة الملف برقم $archiveNo — السبب: ${closureReason.labelAr}',
          ),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'court_archive.close',
        entityType: 'court_archive_record',
        entityId: archiveId,
        actorId: actorId,
        afterHash: snapshotHash,
        reason: '$archiveNo (${closureReason.code})',
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM court_archive_records WHERE archive_id = ?',
            variables: [Variable.withString(archiveId)],
          )
          .getSingle();
      return CourtArchiveRecord.fromRow(row.data);
    });
  }

  Future<void> reopenArchivedCase({
    required String caseId,
    required String reason,
  }) async {
    _guard.requireAny(const [AppPermission.courtRegistryCreate, AppPermission.judgmentIssue]);
    _requireCourtVault();
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب إعادة فتح الملف المؤرشف مطلوب.');
    }

    await _db.transaction(() async {
      final row = await _db
          .customSelect(
            'SELECT archive_id, status FROM court_archive_records WHERE case_id = ?',
            variables: [Variable.withString(caseId)],
          )
          .getSingleOrNull();
      if (row == null) throw const NotFoundError('سجل الأرشفة غير موجود.');
      if (row.read<String>('status') == 'reopened') {
        throw const ValidationError('الملف أُعيد فتحه مسبقاً.');
      }

      final now = nowUtcIso();
      await _db.customUpdate(
        "UPDATE court_archive_records SET status = 'reopened', reopened_at = ?, "
        'reopened_by = ?, reopen_reason = ?, updated_at = ? WHERE case_id = ?',
        variables: [
          Variable.withString(now),
          Variable.withString(actorId),
          Variable.withString(cleanReason),
          Variable.withString(now),
          Variable.withString(caseId),
        ],
      );
      await _db.customUpdate(
        "UPDATE court_registry_entries SET file_status = 'in_hearing', updated_at = ? WHERE case_id = ?",
        variables: [Variable.withString(now), Variable.withString(caseId)],
      );
      await _db.customUpdate(
        "UPDATE court_cases SET status_code = 'in_hearing', updated_at = ? WHERE case_id = ?",
        variables: [Variable.withString(now), Variable.withString(caseId)],
      );
      await _db.logAudit(
        action: 'court_archive.reopen',
        entityType: 'court_archive_record',
        entityId: row.read<String>('archive_id'),
        actorId: actorId,
        reason: cleanReason,
      );
    });
  }

  Future<List<CourtArchiveRecord>> listArchivedCases({String? status}) async {
    _requireCourtVault();
    final sql = status == null
        ? 'SELECT * FROM court_archive_records ORDER BY archived_at DESC'
        : 'SELECT * FROM court_archive_records WHERE status = ? ORDER BY archived_at DESC';
    final vars =
        status == null ? <Variable<Object>>[] : [Variable.withString(status)];
    final rows = await _db.customSelect(sql, variables: vars).get();
    return rows.map((r) => CourtArchiveRecord.fromRow(r.data)).toList();
  }

  // ---------------------------------------------------------------------------
  // 3) التقارير والإحصاءات القضائية (Judicial Reports & Statistics)
  // ---------------------------------------------------------------------------

  Future<int> _scalar(String sql, [List<Variable<Object>> vars = const []]) async =>
      (await _db.customSelect(sql, variables: vars).getSingle()).read<int>('c');

  Future<JudicialStatsSummary> judicialStatsSummary({
    String? assignedJudgeRef,
    String? courtId,
    String? circuitName,
  }) async {
    _requireCourtVault();
    final clauses = <String>[];
    final vars = <Variable<Object>>[];
    if (assignedJudgeRef != null && assignedJudgeRef.trim().isNotEmpty) {
      clauses.add('e.assigned_judge_ref = ?');
      vars.add(Variable.withString(assignedJudgeRef.trim()));
    }
    if (courtId != null && courtId.trim().isNotEmpty) {
      clauses.add('e.court_id = ?');
      vars.add(Variable.withString(courtId.trim()));
    }
    if (circuitName != null && circuitName.trim().isNotEmpty) {
      clauses.add('e.circuit_name = ?');
      vars.add(Variable.withString(circuitName.trim()));
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    final andWhere = clauses.isEmpty ? 'WHERE' : '$where AND';

    final total = await _scalar(
      'SELECT COUNT(*) c FROM court_registry_entries e $where',
      vars,
    );
    final inHearing = await _scalar(
      "SELECT COUNT(*) c FROM court_registry_entries e $andWhere e.file_status = 'in_hearing'",
      vars,
    );
    final reserved = await _scalar(
      "SELECT COUNT(*) c FROM court_registry_entries e $andWhere e.file_status = 'reserved_for_decision'",
      vars,
    );
    final decided = await _scalar(
      "SELECT COUNT(*) c FROM court_registry_entries e $andWhere e.file_status = 'decided'",
      vars,
    );
    final appealed = await _scalar(
      "SELECT COUNT(*) c FROM court_registry_entries e $andWhere e.file_status = 'appealed'",
      vars,
    );
    final archived = await _scalar(
      "SELECT COUNT(*) c FROM court_registry_entries e $andWhere e.file_status = 'archived'",
      vars,
    );

    final domainRows = await _db
        .customSelect(
          'SELECT c.domain_code, COUNT(*) c FROM court_registry_entries e '
          'JOIN court_cases c ON c.case_id = e.case_id $where '
          'GROUP BY c.domain_code ORDER BY c.domain_code',
          variables: vars,
        )
        .get();

    return JudicialStatsSummary(
      totalRegisteredCases: total,
      activeCases: total - archived,
      inHearingCases: inHearing,
      reservedForDecisionCases: reserved,
      decidedCases: decided,
      appealedCases: appealed,
      archivedCases: archived,
      approvedMinutesCount: await _scalar(
        "SELECT COUNT(*) c FROM structured_hearing_minutes WHERE status = 'approved'",
      ),
      evidenceItemsCount: await _scalar('SELECT COUNT(*) c FROM evidence_items'),
      approvedJudgmentsCount: await _scalar(
        "SELECT COUNT(*) c FROM court_judgments WHERE status = 'approved'",
      ),
      pendingNoticesCount: await _scalar(
        "SELECT COUNT(*) c FROM court_notices WHERE status IN ('issued', 'in_transit')",
      ),
      servedNoticesCount: await _scalar(
        "SELECT COUNT(*) c FROM court_notices WHERE status = 'served'",
      ),
      failedNoticesCount: await _scalar(
        "SELECT COUNT(*) c FROM court_notices WHERE status = 'failed'",
      ),
      casesByDomain: {
        for (final r in domainRows) r.read<String>('domain_code'): r.read<int>('c'),
      },
      generatedAtUtc: nowUtcIso(),
    );
  }

  static String _csvEscape(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  Future<String> exportJudicialStatsCsv({
    String? assignedJudgeRef,
    String? courtId,
    String? circuitName,
  }) async {
    final s = await judicialStatsSummary(
      assignedJudgeRef: assignedJudgeRef,
      courtId: courtId,
      circuitName: circuitName,
    );
    final buf = StringBuffer()
      ..writeln('section,metric,count')
      ..writeln('summary,total_registered_cases,${s.totalRegisteredCases}')
      ..writeln('summary,active_cases,${s.activeCases}')
      ..writeln('summary,in_hearing_cases,${s.inHearingCases}')
      ..writeln('summary,reserved_for_decision_cases,${s.reservedForDecisionCases}')
      ..writeln('summary,decided_cases,${s.decidedCases}')
      ..writeln('summary,appealed_cases,${s.appealedCases}')
      ..writeln('summary,archived_cases,${s.archivedCases}')
      ..writeln('summary,approved_minutes,${s.approvedMinutesCount}')
      ..writeln('summary,evidence_items,${s.evidenceItemsCount}')
      ..writeln('summary,approved_judgments,${s.approvedJudgmentsCount}')
      ..writeln('notices,pending,${s.pendingNoticesCount}')
      ..writeln('notices,served,${s.servedNoticesCount}')
      ..writeln('notices,failed,${s.failedNoticesCount}');
    for (final e in s.casesByDomain.entries) {
      buf.writeln('by_domain,${_csvEscape(e.key)},${e.value}');
    }
    return buf.toString().trimRight();
  }
}
