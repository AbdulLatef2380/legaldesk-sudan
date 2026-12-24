import '../../../core/permissions/rbac.dart';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/evidence_provenance_models.dart';
import '../../court_registry/domain/models.dart';

/// مستودع إدارة الأدلة والبينات وسجل مصدر الدليل وسلسلة الحيازة والاعتراضات.
///
/// معزول تماماً داخل خزينة courtRegistry. سجل وصفي وإداري فقط؛
/// لا يقرر قبول الدليل أو حجيته ولا يحل محل قانون الإثبات أو تقدير المحكمة.
class EvidenceProvenanceRepository {
  EvidenceProvenanceRepository(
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
        'سجل الأدلة والبينات متاح فقط داخل خزينة سجل محكمة مستقلة.',
      );
    }
  }

  Future<String> _nextEvidenceCode() async {
    final row = await _db
        .customSelect(
          "SELECT COUNT(*) AS c FROM evidence_items WHERE evidence_code LIKE 'EVD-%'",
        )
        .getSingle();
    final seq = row.read<int>('c') + 1;
    return 'EVD-${seq.toString().padLeft(3, '0')}';
  }

  Future<EvidenceProvenanceRecord> _getItemUnchecked(String evidenceId) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM evidence_items WHERE evidence_id = ?',
          variables: [Variable.withString(evidenceId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('سجل الدليل غير موجود.');
    }
    return EvidenceProvenanceRecord.fromRow(row.data);
  }

  /// تسجيل دليل أو بينة مع كامل بيانات سجل المصدر وحدث الاستلام الأولي في معاملة واحدة.
  Future<EvidenceProvenanceRecord> registerEvidenceWithProvenance({
    required String caseId,
    required EvidenceCategory category,
    required String description,
    String? customEvidenceCode,
    String? documentSubtype,
    String? submittedByEntity,
    String? receivedFrom,
    OriginalOrCopyKind originalOrCopy = OriginalOrCopyKind.unknown,
    int? pageCount,
    String? storageLocation,
    String? originalDocumentId,
    String? sha256,
    String? receivedAtUtc,
    String? notes,
  }) async {
    _guard.requireAny(const [AppPermission.courtRegistryCreate, AppPermission.hearingMinuteDraft]);
    _requireCourtVault();
    final cleanDesc = description.trim();
    if (cleanDesc.isEmpty) {
      throw const ValidationError('وصف الدليل أو البينة مطلوب.');
    }
    if (pageCount != null && pageCount < 0) {
      throw const ValidationError('عدد الصفحات لا يمكن أن يكون سالباً.');
    }

    return _db.transaction(() async {
      final caseRow = await _db
          .customSelect(
            'SELECT case_id FROM court_cases WHERE case_id = ?',
            variables: [Variable.withString(caseId)],
          )
          .getSingleOrNull();
      if (caseRow == null) {
        throw const NotFoundError('الدعوى المرتبطة غير موجودة في خزينة المحكمة.');
      }

      final evidenceCode = (customEvidenceCode?.trim().isNotEmpty ?? false)
          ? customEvidenceCode!.trim()
          : await _nextEvidenceCode();

      final dup = await _db
          .customSelect(
            'SELECT evidence_id FROM evidence_items WHERE evidence_code = ?',
            variables: [Variable.withString(evidenceCode)],
          )
          .getSingleOrNull();
      if (dup != null) {
        throw ValidationError('رقم الدليل مستخدم مسبقاً: $evidenceCode');
      }

      final now = nowUtcIso();
      final effectiveReceivedAt = (receivedAtUtc?.trim().isNotEmpty ?? false)
          ? receivedAtUtc!.trim()
          : now;
      final evidenceId = newUuidV4();

      await _db.customInsert(
        'INSERT INTO evidence_items('
        'evidence_id, evidence_code, case_id, description, evidence_type, document_subtype, '
        'received_at, submitted_by_entity, received_from, original_or_copy, page_count, '
        'storage_location, original_document_id, sha256, custody_status, notes, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(evidenceId),
          Variable.withString(evidenceCode),
          Variable.withString(caseId),
          Variable.withString(cleanDesc),
          Variable.withString(category.code),
          Variable<String>(documentSubtype?.trim()),
          Variable.withString(effectiveReceivedAt),
          Variable<String>(submittedByEntity?.trim()),
          Variable<String>(receivedFrom?.trim()),
          Variable.withString(originalOrCopy.code),
          Variable<int>(pageCount),
          Variable<String>(storageLocation?.trim()),
          Variable<String>(originalDocumentId),
          Variable<String>(sha256),
          Variable.withString('received'),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
        ],
      );

      await _db.customInsert(
        'INSERT INTO evidence_custody_events('
        'custody_event_id, evidence_id, from_holder, to_holder, transferred_at, purpose, notes, entered_by, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newUuidV4()),
          Variable.withString(evidenceId),
          Variable<String>(receivedFrom?.trim() ?? submittedByEntity?.trim()),
          Variable.withString(actorId),
          Variable.withString(effectiveReceivedAt),
          Variable.withString('initial_receipt'),
          Variable<String>(storageLocation?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'evidence.provenance_register',
        entityType: 'evidence_item',
        entityId: evidenceId,
        actorId: actorId,
        afterHash: sha256,
        reason: '$evidenceCode (${category.code})',
      );

      return _getItemUnchecked(evidenceId);
    });
  }

  /// توثيق انتقال حيازة الدليل بين المسؤولين (Chain of Custody).
  Future<void> transferCustody({
    required String evidenceId,
    required String fromHolder,
    required String toHolder,
    required String purpose,
    String? newStorageLocation,
    String? notes,
  }) async {
    _guard.requireAny(const [AppPermission.courtRegistryCreate, AppPermission.hearingMinuteDraft]);
    _requireCourtVault();
    if (toHolder.trim().isEmpty || purpose.trim().isEmpty) {
      throw const ValidationError('الجهة المستلمة وغرض النقل مطلوبان.');
    }

    await _db.transaction(() async {
      await _getItemUnchecked(evidenceId);
      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT INTO evidence_custody_events('
        'custody_event_id, evidence_id, from_holder, to_holder, transferred_at, purpose, notes, entered_by, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?)',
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

      if (newStorageLocation != null && newStorageLocation.trim().isNotEmpty) {
        await _db.customUpdate(
          "UPDATE evidence_items SET custody_status = 'transferred', storage_location = ? "
          'WHERE evidence_id = ?',
          variables: [
            Variable.withString(newStorageLocation.trim()),
            Variable.withString(evidenceId),
          ],
        );
      } else {
        await _db.customUpdate(
          "UPDATE evidence_items SET custody_status = 'transferred' WHERE evidence_id = ?",
          variables: [Variable.withString(evidenceId)],
        );
      }

      await _db.logAudit(
        action: 'evidence.custody_transfer',
        entityType: 'evidence_item',
        entityId: evidenceId,
        actorId: actorId,
        reason: '${fromHolder.trim()} -> ${toHolder.trim()} (${purpose.trim()})',
      );
    });
  }

  /// تسجيل اعتراض أو طعن في مستند أو دليل (وصفي فقط دون البت الآلي).
  Future<EvidenceObjectionRecord> recordObjection({
    required String evidenceId,
    required String raisedBy,
    required String objectionType,
    required String summary,
    String? raisedAtUtc,
    String? courtNote,
  }) async {
    _guard.requireAny(const [AppPermission.hearingMinuteDraft, AppPermission.hearingMinuteApprove]);
    _requireCourtVault();
    if (raisedBy.trim().isEmpty ||
        objectionType.trim().isEmpty ||
        summary.trim().isEmpty) {
      throw const ValidationError('مقدم الاعتراض ونوعه وملخصه مطلوبة.');
    }

    return _db.transaction(() async {
      final item = await _getItemUnchecked(evidenceId);
      final id = newUuidV4();
      final now = nowUtcIso();
      final effectiveRaisedAt = (raisedAtUtc?.trim().isNotEmpty ?? false)
          ? raisedAtUtc!.trim()
          : now;

      await _db.customInsert(
        'INSERT INTO evidence_objections('
        'objection_id, evidence_id, case_id, raised_by, objection_type, summary, '
        'raised_at, status, court_note, entered_by, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(evidenceId),
          Variable.withString(item.caseId),
          Variable.withString(raisedBy.trim()),
          Variable.withString(objectionType.trim()),
          Variable.withString(summary.trim()),
          Variable.withString(effectiveRaisedAt),
          Variable.withString(EvidenceObjectionStatus.raised.code),
          Variable<String>(courtNote?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'evidence.objection_record',
        entityType: 'evidence_objection',
        entityId: id,
        actorId: actorId,
        reason: '${item.evidenceCode ?? evidenceId}: ${objectionType.trim()}',
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM evidence_objections WHERE objection_id = ?',
            variables: [Variable.withString(id)],
          )
          .getSingle();
      return EvidenceObjectionRecord.fromRow(row.data);
    });
  }

  Future<void> updateObjectionStatus({
    required String objectionId,
    required EvidenceObjectionStatus status,
    String? courtNote,
  }) async {
    _guard.requireAny(const [AppPermission.hearingMinuteApprove]);
    _requireCourtVault();
    await _db.transaction(() async {
      final exists = await _db
          .customSelect(
            'SELECT objection_id FROM evidence_objections WHERE objection_id = ?',
            variables: [Variable.withString(objectionId)],
          )
          .getSingleOrNull();
      if (exists == null) {
        throw const NotFoundError('سجل الاعتراض غير موجود.');
      }
      await _db.customUpdate(
        'UPDATE evidence_objections SET status = ?, court_note = COALESCE(?, court_note) '
        'WHERE objection_id = ?',
        variables: [
          Variable.withString(status.code),
          Variable<String>(courtNote?.trim()),
          Variable.withString(objectionId),
        ],
      );
      await _db.logAudit(
        action: 'evidence.objection_status',
        entityType: 'evidence_objection',
        entityId: objectionId,
        actorId: actorId,
        reason: status.code,
      );
    });
  }

  Future<List<EvidenceProvenanceRecord>> listByCase(
    String caseId, {
    EvidenceCategory? category,
  }) async {
    _requireCourtVault();
    final sql = category == null
        ? 'SELECT * FROM evidence_items WHERE case_id = ? ORDER BY created_at ASC'
        : 'SELECT * FROM evidence_items WHERE case_id = ? AND evidence_type = ? ORDER BY created_at ASC';
    final vars = category == null
        ? [Variable.withString(caseId)]
        : [Variable.withString(caseId), Variable.withString(category.code)];
    final rows = await _db.customSelect(sql, variables: vars).get();
    return rows.map((r) => EvidenceProvenanceRecord.fromRow(r.data)).toList();
  }

  Future<EvidenceFullDossier> getDossier(String evidenceId) async {
    _requireCourtVault();
    final item = await _getItemUnchecked(evidenceId);
    final custodyRows = await _db
        .customSelect(
          'SELECT * FROM evidence_custody_events WHERE evidence_id = ? ORDER BY created_at ASC',
          variables: [Variable.withString(evidenceId)],
        )
        .get();
    final objRows = await _db
        .customSelect(
          'SELECT * FROM evidence_objections WHERE evidence_id = ? ORDER BY raised_at ASC',
          variables: [Variable.withString(evidenceId)],
        )
        .get();
    return EvidenceFullDossier(
      item: item,
      custodyChain:
          custodyRows.map((r) => EvidenceCustodyEventRecord.fromRow(r.data)).toList(),
      objections:
          objRows.map((r) => EvidenceObjectionRecord.fromRow(r.data)).toList(),
    );
  }

  Future<String> exportDossierText(String evidenceId) async {
    final dossier = await getDossier(evidenceId);
    return dossier.renderPrintableArabic();
  }
}
