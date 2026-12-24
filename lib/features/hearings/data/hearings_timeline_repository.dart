import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/hearing_slot.dart';
import '../domain/hearing_timeline_models.dart';

/// مستودع الجلسات والمواعيد والسجل الزمني الموحد (`Timeline`) لكل قضية.
/// يغطي الحقول الـ 11 كاملةً فوق جدول `hearings` مع توثيق تلقائي في `case_events` و`audit_events`.
class HearingsTimelineRepository {
  HearingsTimelineRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Map<String, dynamic> _parseMeta(String? raw) {
    if (raw == null || !raw.trimLeft().startsWith('{')) {
      return <String, dynamic>{};
    }
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<String> scheduleDetailedHearing({
    required String caseId,
    required String hearingDate,
    String? hearingTime,
    String? courtId,
    String? courtName,
    String? circuit,
    String? judgeName,
    String? purpose,
    String? requiredItems,
    String attendanceStatus = 'pending',
    String? proceedingsSummary,
    String? adjournmentReason,
    String? nextHearingDate,
  }) async {
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
      AppPermission.hearingMinuteApprove,
    ]);
    if (hearingDate.trim().isEmpty) {
      throw const ValidationError('تاريخ الجلسة مطلوب.');
    }

    final exists = await _db
        .customSelect(
          'SELECT case_id FROM court_cases WHERE case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    if (exists == null) {
      throw const NotFoundError('القضية غير موجودة.');
    }

    final hearingId = newUuidV4();
    final now = nowUtcIso();
    final cleanDate = hearingDate.trim();
    final cleanTime = hearingTime?.trim();
    final scheduledAt = cleanDate.contains('T')
        ? cleanDate
        : hearingSlotUtc(cleanDate, cleanTime);
    if (nextHearingDate?.trim().isNotEmpty == true) {
      requireHearingDate(nextHearingDate!);
    }

    final meta = jsonEncode({
      'hearing_date': cleanDate,
      'hearing_time': cleanTime,
      'court_name': courtName?.trim(),
      'circuit': circuit?.trim(),
      'judge_name': judgeName?.trim(),
      'purpose': purpose?.trim(),
      'required_items': requiredItems?.trim(),
      'attendance_status': attendanceStatus,
      'proceedings_summary': proceedingsSummary?.trim(),
      'adjournment_reason': adjournmentReason?.trim(),
    });

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO hearings(hearing_id, case_id, scheduled_at, court_id, hearing_type, '
        'result_code, next_date, status, notes, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(hearingId),
          Variable.withString(caseId),
          Variable.withString(scheduledAt),
          Variable<String>(courtId?.trim().isEmpty == true ? null : courtId?.trim()),
          Variable.withString((purpose?.trim().isNotEmpty == true)
              ? purpose!.trim()
              : 'جلسة قضائية'),
          Variable<String>(attendanceStatus),
          Variable<String>(nextHearingDate?.trim()),
          Variable.withString(attendanceStatus == 'adjourned' ? 'adjourned' : 'scheduled'),
          Variable.withString(meta),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('hearing.scheduled'),
          Variable.withString(scheduledAt),
          Variable.withString(
            'جدولة جلسة: ${purpose?.trim() ?? 'جلسة قضائية'}'
            '${courtName?.trim().isNotEmpty == true ? ' — ${courtName!.trim()}' : ''}',
          ),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'hearing.schedule_detailed',
        entityType: 'hearing',
        entityId: hearingId,
        actorId: actorId,
      );
    });
    return hearingId;
  }

  /// يعيد معرف الجلسة التالية إن أُنشئت من [nextHearingDate].
  Future<String?> recordHearingOutcome({
    required String hearingId,
    required String attendanceStatus,
    String? proceedingsSummary,
    String? adjournmentReason,
    String? nextHearingDate,
  }) async {
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
      AppPermission.hearingMinuteApprove,
    ]);
    final row = await _db
        .customSelect(
          'SELECT case_id, scheduled_at, notes, next_date, court_id FROM hearings WHERE hearing_id = ?',
          variables: [Variable.withString(hearingId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('الجلسة غير موجودة.');

    final next = nextHearingDate?.trim() ?? '';
    if (next.isNotEmpty) requireHearingDate(next);
    final meta = _parseMeta(row.data['notes'] as String?);
    meta['attendance_status'] = attendanceStatus;
    if (proceedingsSummary != null) {
      meta['proceedings_summary'] = proceedingsSummary.trim();
    }
    if (adjournmentReason != null) {
      meta['adjournment_reason'] = adjournmentReason.trim();
    }
    final now = nowUtcIso();
    final caseId = row.read<String>('case_id');
    final newStatus =
        attendanceStatus == 'adjourned' ? 'adjourned' : 'completed';

    String? createdId;
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE hearings SET result_code = ?, next_date = COALESCE(?, next_date), '
        'status = ?, notes = ?, updated_at = ? WHERE hearing_id = ?',
        variables: [
          Variable.withString(attendanceStatus),
          Variable<String>(next.isEmpty ? null : next),
          Variable.withString(newStatus),
          Variable.withString(jsonEncode(meta)),
          Variable.withString(now),
          Variable.withString(hearingId),
        ],
      );

      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(caseId),
          Variable.withString('hearing.outcome'),
          Variable.withString(row.read<String>('scheduled_at')),
          Variable.withString(
            'نتيجة الجلسة (${DetailedHearingRecord.attendanceLabelAr(attendanceStatus)})'
            '${proceedingsSummary?.trim().isNotEmpty == true ? ': ${proceedingsSummary!.trim()}' : ''}'
            '${adjournmentReason?.trim().isNotEmpty == true ? ' — سبب التأجيل: ${adjournmentReason!.trim()}' : ''}',
          ),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'hearing.outcome.$attendanceStatus',
        entityType: 'hearing',
        entityId: hearingId,
        actorId: actorId,
      );

      // «الموعد القادم» ينشئ جلسة فعلية ما لم توجد جلسة للقضية في ذلك اليوم.
      if (next.isNotEmpty) {
        final dup = await _db.customSelect(
          'SELECT 1 FROM hearings WHERE case_id = ? AND hearing_id <> ? '
          'AND (scheduled_at = ? OR notes LIKE ?)',
          variables: [
            Variable.withString(caseId),
            Variable.withString(hearingId),
            Variable.withString(next),
            Variable.withString('%"hearing_date":"$next"%'),
          ],
        ).get();
        if (dup.isEmpty) {
          createdId = await scheduleDetailedHearing(
            caseId: caseId,
            hearingDate: next,
            courtId: row.data['court_id'] as String?,
            courtName: meta['court_name'] as String?,
            circuit: meta['circuit'] as String?,
            judgeName: meta['judge_name'] as String?,
          );
        }
      }
    });
    return createdId;
  }

  /// تغيير موعد الجلسة مع إبقاء الموعد السابق في السجل الزمني (FR-009).
  Future<void> rescheduleDetailedHearing({
    required String hearingId,
    required String newDate,
    String? newTime,
    required String reason,
  }) async {
    _guard.requireAny(const [
      AppPermission.caseManage,
      AppPermission.courtRegistryCreate,
      AppPermission.hearingMinuteApprove,
    ]);
    final date = newDate.trim();
    final time = newTime?.trim() ?? '';
    final scheduledAt = hearingSlotUtc(date, time);
    if (reason.trim().isEmpty) {
      throw const ValidationError('سبب تغيير الموعد مطلوب.');
    }
    final row = await _db
        .customSelect(
          'SELECT case_id, scheduled_at, notes FROM hearings WHERE hearing_id = ?',
          variables: [Variable.withString(hearingId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('الجلسة غير موجودة.');

    final oldAt = row.read<String>('scheduled_at');
    final meta = _parseMeta(row.data['notes'] as String?);
    meta['hearing_date'] = date;
    meta['hearing_time'] = time;
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customUpdate(
        "UPDATE hearings SET scheduled_at = ?, status = 'rescheduled', notes = ?, "
        'updated_at = ? WHERE hearing_id = ?',
        variables: [
          Variable.withString(scheduledAt),
          Variable.withString(jsonEncode(meta)),
          Variable.withString(now),
          Variable.withString(hearingId),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(row.read<String>('case_id')),
          Variable.withString('hearing.rescheduled'),
          Variable.withString(scheduledAt),
          Variable.withString(
            'تغيير موعد الجلسة من $oldAt إلى $scheduledAt — السبب: ${reason.trim()}',
          ),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'hearing.reschedule',
        entityType: 'hearing',
        entityId: hearingId,
        actorId: actorId,
        reason: reason.trim(),
      );
    });
  }

  Future<List<DetailedHearingRecord>> listHearingsForCase(String caseId) async {
    final rows = await _db
        .customSelect(
          'SELECT h.*, ct.name AS ct_name FROM hearings h '
          'LEFT JOIN courts ct ON ct.court_id = h.court_id '
          'WHERE h.case_id = ? ORDER BY h.scheduled_at ASC',
          variables: [Variable.withString(caseId)],
        )
        .get();

    return rows.map((r) {
      final meta = _parseMeta(r.data['notes'] as String?);
      return DetailedHearingRecord(
        hearingId: r.read<String>('hearing_id'),
        caseId: r.read<String>('case_id'),
        hearingDate: (meta['hearing_date'] as String?) ??
            r.read<String>('scheduled_at'),
        hearingTime: meta['hearing_time'] as String?,
        courtName: (meta['court_name'] as String?) ?? (r.data['ct_name'] as String?),
        circuit: meta['circuit'] as String?,
        judgeName: meta['judge_name'] as String?,
        purpose: (meta['purpose'] as String?) ?? (r.data['hearing_type'] as String?),
        requiredItems: meta['required_items'] as String?,
        attendanceStatus: (meta['attendance_status'] as String?) ??
            (r.data['result_code'] as String?) ??
            'pending',
        proceedingsSummary: meta['proceedings_summary'] as String?,
        adjournmentReason: meta['adjournment_reason'] as String?,
        nextHearingDate: r.data['next_date'] as String?,
        status: (r.data['status'] as String?) ?? 'scheduled',
      );
    }).toList();
  }

  /// السجل الزمني الموحد لكل قضية مرتباً زمنياً من الأقدم إلى الأحدث.
  Future<List<UnifiedCaseTimelineEntry>> buildCaseTimeline(
    String caseId,
  ) async {
    final events = await _db
        .customSelect(
          'SELECT event_id, event_type, event_date, description FROM case_events '
          'WHERE case_id = ? ORDER BY event_date ASC, created_at ASC',
          variables: [Variable.withString(caseId)],
        )
        .get();

    final entries = <UnifiedCaseTimelineEntry>[
      for (final e in events)
        UnifiedCaseTimelineEntry(
          id: e.read<String>('event_id'),
          sourceType: e.read<String>('event_type').startsWith('hearing.')
              ? 'hearing'
              : 'event',
          occurredAt: e.read<String>('event_date'),
          title: e.read<String>('event_type'),
          details: (e.data['description'] as String?) ?? '',
        ),
    ];
    entries.sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    return entries;
  }

  Future<List<Map<String, Object?>>> listCasesSummary() async {
    final rows = await _db
        .customSelect(
          "SELECT case_id, subject, domain_code FROM court_cases WHERE ${_db.caseScope('court_cases')} ORDER BY created_at DESC",
        )
        .get();
    return rows.map((r) => r.data).toList();
  }
}
