import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/matter.dart';

/// ملخص الملف القانوني الداخلي (Matter) مع حالة ارتباطه بالدعاوى القضائية (Court Cases).
class MatterCaseSummary {
  const MatterCaseSummary({
    required this.matter,
    required this.linkedCasesCount,
    this.clientName,
  });

  final MatterRecord matter;
  final int linkedCasesCount;
  final String? clientName;

  /// هل ما زال الملف في مرحلة ما قبل التقاضي (دون رفع دعوى قضائية رسمية)؟
  bool get isPreLitigation => linkedCasesCount == 0;
}

class LinkedCourtCaseView {
  const LinkedCourtCaseView({
    required this.caseId,
    required this.matterId,
    this.courtId,
    this.courtName,
    this.externalCaseNumber,
    this.filingDate,
    required this.domainCode,
    required this.subject,
    required this.statusCode,
  });

  final String caseId;
  final int matterId;
  final String? courtId;
  final String? courtName;
  final String? externalCaseNumber;
  final String? filingDate;
  final String domainCode;
  final String subject;
  final String statusCode;
}

/// مستودع سير العمل الذي يفصل بين:
/// 1) الملف القانوني الداخلي (`matters`) حتى لو لم تُرفع دعوى بعد.
/// 2) الدعوى القضائية الرسمية (`court_cases`) ذات رقم قيد ومحكمة وإجراءات قضائية.
class MatterCaseWorkflowRepository {
  MatterCaseWorkflowRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<List<MatterCaseSummary>> listMattersWithStatus({
    bool? onlyPreLitigation,
    int? limit,
    int offset = 0,
  }) async {
    // الفلترة داخل SQL كي لا تُنقص صفحةً بعد اقتطاعها.
    final where = 'WHERE ${_db.matterScope('m')} ${onlyPreLitigation == null ? '' : 'AND ${onlyPreLitigation ? 'NOT ' : ''}EXISTS '
            '(SELECT 1 FROM court_cases x WHERE x.matter_id = m.id) '}';
    final rows = await _db
        .customSelect(
          'SELECT m.*, cl.full_name AS client_name, '
          '(SELECT COUNT(*) FROM court_cases c WHERE c.matter_id = m.id) AS linked_count '
          'FROM matters m '
          'LEFT JOIN clients cl ON cl.client_id = m.client_id '
          '$where'
          'ORDER BY m.id DESC LIMIT ? OFFSET ?',
          variables: [
            Variable.withInt(limit ?? -1),
            Variable.withInt(offset),
          ],
        )
        .get();

    final out = <MatterCaseSummary>[];
    for (final r in rows) {
      final count = r.read<int>('linked_count');
      out.add(
        MatterCaseSummary(
          matter: MatterRecord.fromRow(r.data),
          linkedCasesCount: count,
          clientName: r.data['client_name'] as String?,
        ),
      );
    }
    return out;
  }

  /// إنشاء دعوى قضائية رسمية مرتبطة بملف قانوني داخلي قائم (`Matter`).
  Future<String> openCourtCaseFromMatter({
    required int matterId,
    required String subject,
    String? externalCaseNumber,
    String? courtId,
    String? filingDateIso,
    String? domainCodeOverride,
  }) async {
    _guard.require(AppPermission.caseManage);
    final cleanSubject = subject.trim();
    if (cleanSubject.isEmpty) {
      throw const ValidationError('موضوع الدعوى القضائية مطلوب.');
    }

    final matterRow = await _db
        .customSelect(
          'SELECT id, domain_code FROM matters WHERE id = ?',
          variables: [Variable.withInt(matterId)],
        )
        .getSingleOrNull();
    if (matterRow == null) {
      throw const NotFoundError('الملف القانوني الداخلي غير موجود.');
    }

    final effectiveDomain =
        (domainCodeOverride == null || domainCodeOverride.trim().isEmpty)
            ? (matterRow.data['domain_code'] as String?) ?? 'other'
            : domainCodeOverride.trim();
    final caseId = newUuidV4();
    final now = nowUtcIso();
    final filingDate = (filingDateIso == null || filingDateIso.trim().isEmpty)
        ? now
        : filingDateIso.trim();

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO court_cases(case_id, matter_id, court_id, external_case_number, filing_date, '
        'domain_code, subject, status_code, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(caseId),
          Variable.withInt(matterId),
          Variable<String>(courtId?.trim().isEmpty == true ? null : courtId?.trim()),
          Variable<String>(externalCaseNumber?.trim().isEmpty == true
              ? null
              : externalCaseNumber?.trim()),
          Variable.withString(filingDate),
          Variable.withString(effectiveDomain),
          Variable.withString(cleanSubject),
          Variable.withString('active'),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'matter.open_court_case',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
        reason: 'matter_id=$matterId',
      );
    });
    return caseId;
  }

  Future<List<LinkedCourtCaseView>> listCasesForMatter(int matterId) async {
    final rows = await _db
        .customSelect(
          'SELECT c.*, ct.name AS court_name '
          'FROM court_cases c LEFT JOIN courts ct ON ct.court_id = c.court_id '
          'WHERE c.matter_id = ? ORDER BY c.created_at DESC',
          variables: [Variable.withInt(matterId)],
        )
        .get();

    return rows
        .map(
          (r) => LinkedCourtCaseView(
            caseId: r.read<String>('case_id'),
            matterId: r.read<int>('matter_id'),
            courtId: r.data['court_id'] as String?,
            courtName: r.data['court_name'] as String?,
            externalCaseNumber: r.data['external_case_number'] as String?,
            filingDate: r.data['filing_date'] as String?,
            domainCode: (r.data['domain_code'] as String?) ?? 'other',
            subject: (r.data['subject'] as String?) ?? '',
            statusCode: (r.data['status_code'] as String?) ?? 'active',
          ),
        )
        .toList();
  }
}
