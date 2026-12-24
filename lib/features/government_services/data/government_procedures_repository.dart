import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/government_procedures_models.dart';

/// مستودع **7.2 المعاملات الحكومية** ضمن المكتبة القانونية والحكومية السودانية.
/// يلتزم بعدم اختلاق أي رسوم أو متطلبات حكومية، ويسم كل متطلب غير متحقق منه بعبارة «يحتاج إلى تأكيد».
class GovernmentProceduresRepository {
  GovernmentProceduresRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  /// إنشاء أو حفظ صفحة معاملة حكومية كاملة بجميع الحقول الـ 9.
  Future<GovernmentProcedureRecord> createProcedure({
    required GovernmentProcedureCategory category,
    required String procedureName,
    required String competentAuthority,
    String? purpose,
    List<ProcedureRequirementItem> requiredDocuments = const [],
    List<String> steps = const [],
    String? notes,
    String? feesNote,
    String? templateRef,
    String? templateLegalityNote,
    String? lastVerifiedAt,
    String? sourceId,
    GovVerificationStatus verificationStatus =
        GovVerificationStatus.needsConfirmation,
  }) async {
    _guard.require(AppPermission.documentImport);
    if (procedureName.trim().isEmpty || competentAuthority.trim().isEmpty) {
      throw const ValidationError('اسم المعاملة والجهة المختصة مطلوبان.');
    }

    final guideId = newUuidV4();
    final now = nowUtcIso();

    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO government_guides('
        'guide_id, category_code, agency, service_name, purpose, steps_json, '
        'required_docs_json, fees_note, notes, template_ref, template_legality_note, '
        'last_verified_at, source_id, verification_status, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(guideId),
          Variable.withString(category.code),
          Variable.withString(competentAuthority.trim()),
          Variable.withString(procedureName.trim()),
          Variable<String>(purpose?.trim()),
          Variable.withString(GovernmentProcedureRecord.encodeSteps(steps)),
          Variable.withString(
            GovernmentProcedureRecord.encodeRequirements(requiredDocuments),
          ),
          Variable<String>(feesNote?.trim()),
          Variable<String>(notes?.trim()),
          Variable<String>(templateRef?.trim()),
          Variable<String>(templateLegalityNote?.trim()),
          Variable<String>(lastVerifiedAt?.trim()),
          Variable<String>(sourceId?.trim()),
          Variable.withString(verificationStatus.code),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'library.gov_procedure_create',
        entityType: 'government_guide',
        entityId: guideId,
        actorId: actorId,
        reason: '${category.code}:${verificationStatus.code}',
      );
    });

    return getProcedure(guideId);
  }

  /// استرجاع صفحة معاملة حكومية واحدة بجميع الحقول الـ 9.
  Future<GovernmentProcedureRecord> getProcedure(String guideId) async {
    final row = await _db
        .customSelect(
          'SELECT g.*, s.official_title AS source_title '
          'FROM government_guides g '
          'LEFT JOIN legal_sources s ON s.source_id = g.source_id '
          'WHERE g.guide_id = ?',
          variables: [Variable.withString(guideId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('المعاملة الحكومية غير موجودة.');
    return _mapRow(row.data);
  }

  /// بحث وتصفية المعاملات حسب التصنيف أو حالة التحقق أو النص.
  Future<List<GovernmentProcedureRecord>> searchProcedures({
    GovernmentProcedureCategory? category,
    GovVerificationStatus? verificationStatus,
    String? queryText,
  }) async {
    final clauses = <String>['1=1'];
    final vars = <Variable<Object>>[];

    if (category != null) {
      clauses.add('g.category_code = ?');
      vars.add(Variable.withString(category.code));
    }
    if (verificationStatus != null) {
      clauses.add('g.verification_status = ?');
      vars.add(Variable.withString(verificationStatus.code));
    }
    if (queryText != null && queryText.trim().isNotEmpty) {
      final like = '%${queryText.trim()}%';
      clauses.add(
        '(g.service_name LIKE ? OR g.agency LIKE ? OR g.purpose LIKE ? OR g.notes LIKE ?)',
      );
      vars.addAll(List.generate(4, (_) => Variable.withString(like)));
    }

    final rows = await _db
        .customSelect(
          'SELECT g.*, s.official_title AS source_title '
          'FROM government_guides g '
          'LEFT JOIN legal_sources s ON s.source_id = g.source_id '
          'WHERE ${clauses.join(' AND ')} '
          'ORDER BY g.category_code ASC, g.service_name ASC',
          variables: vars,
        )
        .get();

    return rows.map((r) => _mapRow(r.data)).toList();
  }

  /// تحديث حالة التحقق وتاريخ آخر تحقق ومصدر المعلومات.
  Future<GovernmentProcedureRecord> markVerified({
    required String guideId,
    required String sourceId,
    required String verifiedAtIso,
    GovVerificationStatus status = GovVerificationStatus.verified,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE government_guides SET verification_status = ?, last_verified_at = ?, source_id = ? '
        'WHERE guide_id = ?',
        variables: [
          Variable.withString(status.code),
          Variable.withString(verifiedAtIso.trim()),
          Variable.withString(sourceId.trim()),
          Variable.withString(guideId),
        ],
      );
      await _db.logAudit(
        action: 'library.gov_procedure_verify',
        entityType: 'government_guide',
        entityId: guideId,
        actorId: actorId,
        reason: status.code,
      );
    });
    return getProcedure(guideId);
  }

  GovernmentProcedureRecord _mapRow(Map<String, Object?> d) =>
      GovernmentProcedureRecord(
        guideId: d['guide_id']! as String,
        category: GovernmentProcedureCategory.fromCode(
          d['category_code'] as String?,
        ),
        procedureName: d['service_name']! as String,
        competentAuthority: d['agency']! as String,
        purpose: d['purpose'] as String?,
        requiredDocuments: GovernmentProcedureRecord.decodeRequirements(
          (d['required_docs_json'] as String?) ?? '[]',
        ),
        steps: GovernmentProcedureRecord.decodeSteps(
          (d['steps_json'] as String?) ?? '[]',
        ),
        notes: d['notes'] as String?,
        feesNote: d['fees_note'] as String?,
        templateRef: d['template_ref'] as String?,
        templateLegalityNote: d['template_legality_note'] as String?,
        lastVerifiedAt: d['last_verified_at'] as String?,
        sourceId: d['source_id'] as String?,
        sourceTitle: d['source_title'] as String?,
        verificationStatus: GovVerificationStatus.fromCode(
          d['verification_status'] as String?,
        ),
        createdAt: d['created_at']! as String,
      );
}
