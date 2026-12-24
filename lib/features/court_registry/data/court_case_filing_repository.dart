import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/case_filing_models.dart';

/// مستودع تسجيل وقيد القضايا في قلم المحكمة (المرحلة 1 من بيئة القاضي والمحكمة).
///
/// يغطي:
/// 1) استلام المستندات (إيصال استلام متسلسل INT-YYYY-NNNN).
/// 2) تسجيل الدعوى وإعطاء رقم القيد الفريد (REG-YYYY-NNNN أو رقم معتمد).
/// 3) تسجيل أطراف الدعوى.
/// 4) تسجيل المحامين والوكلاء والممثلين القانونيين.
/// 5) تحديد نوع الدعوى والمحكمة والدائرة وتاريخ التسجيل.
/// 6) حفظ وربط المستندات المقدمة (submitted_filing).
/// 7) تسجيل وتتبع حالة الملف القضائي.
///
/// معزول كلياً عن خزينة المحامي: يرفض العمل على أي خزينة ليست من نوع courtRegistry.
class CourtCaseFilingRepository {
  CourtCaseFilingRepository(
    this._db,
    this._session,
    this._guard, {
    this.actorId = 'local_court_clerk',
  });

  final VaultDb _db;
  final VaultSession _session;
  final PermissionGuard _guard;
  final String actorId;

  void _requireCourtVault() {
    if (_session.type != VaultType.courtRegistry) {
      throw const PermissionDeniedError(
        'هذه العملية متاحة فقط داخل خزينة سجل محكمة مستقلة.',
      );
    }
  }

  Future<String> _nextIntakeNo(int year) async {
    final prefix = 'INT-$year-';
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM court_intake_receipts WHERE intake_no LIKE ?',
          variables: [Variable.withString('$prefix%')],
        )
        .getSingle();
    final seq = row.read<int>('c') + 1;
    return '$prefix${seq.toString().padLeft(4, '0')}';
  }

  Future<String> _nextRegistryNo(int year) async {
    final prefix = 'REG-$year-';
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM court_registry_entries WHERE registry_no LIKE ?',
          variables: [Variable.withString('$prefix%')],
        )
        .getSingle();
    final seq = row.read<int>('c') + 1;
    return '$prefix${seq.toString().padLeft(4, '0')}';
  }

  Future<void> _requireCaseExists(String caseId) async {
    final row = await _db
        .customSelect(
          'SELECT case_id FROM court_cases WHERE case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('سجل الدعوى غير موجود في خزينة المحكمة.');
    }
  }

  Future<void> _recordCaseEvent(
    String caseId, {
    required String eventType,
    required String description,
    String? eventDateUtc,
  }) async {
    await _db.customInsert(
      'INSERT INTO case_events(event_id, case_id, event_type, event_date, description, entered_by, created_at) '
      'VALUES (?,?,?,?,?,?,?)',
      variables: [
        Variable.withString(newUuidV4()),
        Variable.withString(caseId),
        Variable.withString(eventType),
        Variable.withString(eventDateUtc ?? nowUtcIso()),
        Variable.withString(description),
        Variable.withString(actorId),
        Variable.withString(nowUtcIso()),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 1) استلام المستندات (Document Intake)
  // ---------------------------------------------------------------------------

  Future<CourtIntakeReceipt> receiveDocuments({
    required String submittedBy,
    required String summary,
    required int documentCount,
    IntakeSubmissionChannel channel = IntakeSubmissionChannel.inPerson,
    String? receivedAtUtc,
    String? notes,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);
    final cleanSubmitter = submittedBy.trim();
    final cleanSummary = summary.trim();
    if (cleanSubmitter.isEmpty) {
      throw const ValidationError('اسم مقدم المستندات مطلوب.');
    }
    if (cleanSummary.isEmpty) {
      throw const ValidationError('ملخص المستندات المستلمة مطلوب.');
    }
    if (documentCount < 0) {
      throw const ValidationError('عدد المستندات لا يمكن أن يكون سالباً.');
    }

    return _db.transaction(() async {
      final now = nowUtcIso();
      final effectiveReceivedAt = (receivedAtUtc?.trim().isNotEmpty ?? false)
          ? receivedAtUtc!.trim()
          : now;
      final year = DateTime.tryParse(effectiveReceivedAt)?.year ??
          DateTime.now().toUtc().year;
      final intakeNo = await _nextIntakeNo(year);
      final intakeId = newUuidV4();

      await _db.customInsert(
        'INSERT INTO court_intake_receipts('
        'intake_id, intake_no, submitted_by, submission_channel, summary, '
        'document_count, received_at, received_by, status, notes, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(intakeId),
          Variable.withString(intakeNo),
          Variable.withString(cleanSubmitter),
          Variable.withString(channel.code),
          Variable.withString(cleanSummary),
          Variable.withInt(documentCount),
          Variable.withString(effectiveReceivedAt),
          Variable.withString(actorId),
          Variable.withString('received'),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'court_intake.receive',
        entityType: 'court_intake_receipt',
        entityId: intakeId,
        actorId: actorId,
        reason: '$intakeNo ($documentCount مستند)',
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM court_intake_receipts WHERE intake_id = ?',
            variables: [Variable.withString(intakeId)],
          )
          .getSingle();
      return CourtIntakeReceipt.fromRow(row.data);
    });
  }

  Future<List<CourtIntakeReceipt>> listIntakes({String? status}) async {
    _requireCourtVault();
    final sql = status == null
        ? 'SELECT * FROM court_intake_receipts ORDER BY received_at DESC'
        : 'SELECT * FROM court_intake_receipts WHERE status = ? ORDER BY received_at DESC';
    final vars =
        status == null ? <Variable<Object>>[] : [Variable.withString(status)];
    final rows = await _db.customSelect(sql, variables: vars).get();
    return rows.map((r) => CourtIntakeReceipt.fromRow(r.data)).toList();
  }

  // ---------------------------------------------------------------------------
  // 2) تسجيل الدعوى وإعطاء رقم القيد وتحديد المحكمة والدائرة والتاريخ
  // ---------------------------------------------------------------------------

  Future<CourtRegistryEntry> registerCase({
    required String domainCode,
    String? customRegistryNo,
    bool isOfficialExternal = false,
    String? intakeId,
    String? courtId,
    String? circuitName,
    String? assignedJudgeRef,
    String? caseTypeLabel,
    String? subject,
    String? filingDateUtc,
    String? registeredAtUtc,
    CourtFileStatus initialStatus = CourtFileStatus.registeredLocal,
    String? notes,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);
    final cleanDomain = domainCode.trim();
    if (cleanDomain.isEmpty) {
      throw const ValidationError('مجال/نوع الدعوى مطلوب.');
    }

    return _db.transaction(() async {
      final now = nowUtcIso();
      final effectiveRegisteredAt = (registeredAtUtc?.trim().isNotEmpty ?? false)
          ? registeredAtUtc!.trim()
          : now;
      final effectiveFilingDate = (filingDateUtc?.trim().isNotEmpty ?? false)
          ? filingDateUtc!.trim()
          : effectiveRegisteredAt;
      final year = DateTime.tryParse(effectiveRegisteredAt)?.year ??
          DateTime.now().toUtc().year;

      final registryNo = (customRegistryNo?.trim().isNotEmpty ?? false)
          ? customRegistryNo!.trim()
          : await _nextRegistryNo(year);

      // التحقق من عدم تكرار رقم القيد
      final dup = await _db
          .customSelect(
            'SELECT entry_id FROM court_registry_entries WHERE registry_no = ?',
            variables: [Variable.withString(registryNo)],
          )
          .getSingleOrNull();
      if (dup != null) {
        throw ValidationError('رقم القيد مستخدم مسبقاً: $registryNo');
      }

      if (intakeId != null) {
        final intake = await _db
            .customSelect(
              'SELECT intake_id FROM court_intake_receipts WHERE intake_id = ?',
              variables: [Variable.withString(intakeId)],
            )
            .getSingleOrNull();
        if (intake == null) {
          throw const NotFoundError('إيصال استلام المستندات غير موجود.');
        }
      }

      final caseId = newUuidV4();
      final entryId = newUuidV4();

      // إدخال سجل الدعوى المعزول (matter_id = NULL دائماً داخل خزينة المحكمة)
      await _db.customInsert(
        'INSERT INTO court_cases('
        'case_id, matter_id, court_id, external_case_number, filing_date, '
        'domain_code, subject, procedural_track, status_code, notes, created_at, updated_at'
        ') VALUES (?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: [
          Variable.withString(caseId),
          Variable<String>(courtId),
          Variable.withString(registryNo),
          Variable.withString(effectiveFilingDate),
          Variable.withString(cleanDomain),
          Variable<String>(subject?.trim()),
          Variable.withString(caseTypeLabel?.trim() ?? 'court_registry'),
          Variable.withString(initialStatus.code),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.customInsert(
        'INSERT INTO court_registry_entries('
        'entry_id, case_id, registry_no, is_official_external, intake_id, '
        'court_id, circuit_name, assigned_judge_ref, case_type_label, '
        'registered_at, file_status, registered_by, notes, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(entryId),
          Variable.withString(caseId),
          Variable.withString(registryNo),
          Variable.withInt(isOfficialExternal ? 1 : 0),
          Variable<String>(intakeId),
          Variable<String>(courtId),
          Variable<String>(circuitName?.trim()),
          Variable<String>(assignedJudgeRef?.trim()),
          Variable<String>(caseTypeLabel?.trim()),
          Variable.withString(effectiveRegisteredAt),
          Variable.withString(initialStatus.code),
          Variable.withString(actorId),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      if (intakeId != null) {
        await _db.customUpdate(
          "UPDATE court_intake_receipts SET case_id = ?, status = 'linked' WHERE intake_id = ?",
          variables: [Variable.withString(caseId), Variable.withString(intakeId)],
        );
      }

      await _recordCaseEvent(
        caseId,
        eventType: 'case_registered',
        description:
            'قيد الدعوى برقم $registryNo'
            '${circuitName != null && circuitName.trim().isNotEmpty ? ' — الدائرة: ${circuitName.trim()}' : ''}',
        eventDateUtc: effectiveRegisteredAt,
      );

      await _db.logAudit(
        action: 'court_registry.case_register',
        entityType: 'court_registry_entry',
        entityId: entryId,
        actorId: actorId,
        reason: registryNo,
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM court_registry_entries WHERE entry_id = ?',
            variables: [Variable.withString(entryId)],
          )
          .getSingle();
      return CourtRegistryEntry.fromRow(row.data);
    });
  }

  /// إحالة أو تحديث المحكمة والدائرة والقاضي المسند.
  Future<void> assignCourtAndCircuit({
    required String caseId,
    String? courtId,
    required String circuitName,
    String? assignedJudgeRef,
    String? reason,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);
    final cleanCircuit = circuitName.trim();
    if (cleanCircuit.isEmpty) {
      throw const ValidationError('اسم الدائرة أو الشعبة مطلوب.');
    }

    await _db.transaction(() async {
      await _requireCaseExists(caseId);
      final now = nowUtcIso();
      await _db.customUpdate(
        'UPDATE court_registry_entries SET court_id = COALESCE(?, court_id), '
        'circuit_name = ?, assigned_judge_ref = ?, '
        "file_status = CASE WHEN file_status = 'registered_local' THEN 'assigned_to_circuit' ELSE file_status END, "
        'updated_at = ? WHERE case_id = ?',
        variables: [
          Variable<String>(courtId),
          Variable.withString(cleanCircuit),
          Variable<String>(assignedJudgeRef?.trim()),
          Variable.withString(now),
          Variable.withString(caseId),
        ],
      );
      if (courtId != null) {
        await _db.customUpdate(
          'UPDATE court_cases SET court_id = ?, updated_at = ? WHERE case_id = ?',
          variables: [
            Variable.withString(courtId),
            Variable.withString(now),
            Variable.withString(caseId),
          ],
        );
      }
      await _recordCaseEvent(
        caseId,
        eventType: 'circuit_assigned',
        description:
            'إحالة الملف إلى الدائرة: $cleanCircuit'
            '${reason != null && reason.trim().isNotEmpty ? ' (${reason.trim()})' : ''}',
      );
      await _db.logAudit(
        action: 'court_registry.assign_circuit',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
        reason: cleanCircuit,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 3) تسجيل أطراف الدعوى (Parties)
  // ---------------------------------------------------------------------------

  Future<String> registerParty({
    required String caseId,
    required String displayName,
    required String partyRoleCode,
    String personOrOrg = 'person',
    String? identityRef,
    String? contact,
    String? representedBy,
    String? notes,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);
    final cleanName = displayName.trim();
    final cleanRole = partyRoleCode.trim();
    if (cleanName.isEmpty || cleanRole.isEmpty) {
      throw const ValidationError('اسم الطرف وصفته في الدعوى مطلوبان.');
    }

    return _db.transaction(() async {
      await _requireCaseExists(caseId);
      final partyId = newUuidV4();
      final now = nowUtcIso();

      await _db.customInsert(
        'INSERT INTO parties(party_id, person_or_org, display_name, identity_ref, contact, created_at) '
        'VALUES (?,?,?,?,?,?)',
        variables: [
          Variable.withString(partyId),
          Variable.withString(personOrOrg),
          Variable.withString(cleanName),
          Variable<String>(identityRef?.trim()),
          Variable<String>(contact?.trim()),
          Variable.withString(now),
        ],
      );
      await _db.customInsert(
        'INSERT INTO case_parties(case_id, party_id, party_role, represented_by, notes) '
        'VALUES (?,?,?,?,?)',
        variables: [
          Variable.withString(caseId),
          Variable.withString(partyId),
          Variable.withString(cleanRole),
          Variable<String>(representedBy?.trim()),
          Variable<String>(notes?.trim()),
        ],
      );
      await _recordCaseEvent(
        caseId,
        eventType: 'party_registered',
        description: 'تسجيل طرف: $cleanName ($cleanRole)',
      );
      await _db.logAudit(
        action: 'court_registry.party_add',
        entityType: 'party',
        entityId: partyId,
        actorId: actorId,
        reason: '$caseId:$cleanRole',
      );
      return partyId;
    });
  }

  // ---------------------------------------------------------------------------
  // 4) تسجيل المحامين والوكلاء (Counsel & Representatives)
  // ---------------------------------------------------------------------------

  Future<CaseRepresentative> registerRepresentative({
    required String caseId,
    required String displayName,
    required RepresentativeRole role,
    String? partyId,
    String? licenseOrBarRef,
    String? poaRef,
    String? contact,
    String? notes,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);
    final cleanName = displayName.trim();
    if (cleanName.isEmpty) {
      throw const ValidationError('اسم المحامي أو الوكيل مطلوب.');
    }

    return _db.transaction(() async {
      await _requireCaseExists(caseId);
      final repId = newUuidV4();
      final now = nowUtcIso();

      await _db.customInsert(
        'INSERT INTO case_representatives('
        'representative_id, case_id, party_id, display_name, rep_role, '
        'license_or_bar_ref, poa_ref, contact, status, notes, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(repId),
          Variable.withString(caseId),
          Variable<String>(partyId),
          Variable.withString(cleanName),
          Variable.withString(role.code),
          Variable<String>(licenseOrBarRef?.trim()),
          Variable<String>(poaRef?.trim()),
          Variable<String>(contact?.trim()),
          Variable.withString('active'),
          Variable<String>(notes?.trim()),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );
      await _recordCaseEvent(
        caseId,
        eventType: 'representative_registered',
        description: 'تسجيل ${role.labelAr}: $cleanName'
            '${poaRef != null && poaRef.trim().isNotEmpty ? ' (توكيل: ${poaRef.trim()})' : ''}',
      );
      await _db.logAudit(
        action: 'court_registry.representative_add',
        entityType: 'case_representative',
        entityId: repId,
        actorId: actorId,
        reason: role.code,
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM case_representatives WHERE representative_id = ?',
            variables: [Variable.withString(repId)],
          )
          .getSingle();
      return CaseRepresentative.fromRow(row.data);
    });
  }

  // ---------------------------------------------------------------------------
  // 5) ربط وحفظ المستندات المقدمة مع الدعوى (Submitted Documents)
  // ---------------------------------------------------------------------------

  Future<void> linkSubmittedDocument({
    required String caseId,
    required String documentId,
    String relationshipType = 'submitted_filing',
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);

    await _db.transaction(() async {
      await _requireCaseExists(caseId);
      final doc = await _db
          .customSelect(
            'SELECT document_id, original_name, sha256 FROM documents WHERE document_id = ?',
            variables: [Variable.withString(documentId)],
          )
          .getSingleOrNull();
      if (doc == null) {
        throw const NotFoundError('المستند غير موجود في خزينة المحكمة.');
      }

      await _db.customInsert(
        'INSERT OR IGNORE INTO document_links(document_id, entity_type, entity_id, relationship_type) '
        'VALUES (?, ?, ?, ?)',
        variables: [
          Variable.withString(documentId),
          Variable.withString('court_case'),
          Variable.withString(caseId),
          Variable.withString(relationshipType),
        ],
      );
      await _recordCaseEvent(
        caseId,
        eventType: 'document_submitted',
        description: 'إرفاق مستند مقدم: ${doc.read<String>('original_name')}',
      );
      await _db.logAudit(
        action: 'court_registry.document_link',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        afterHash: doc.read<String>('sha256'),
        reason: caseId,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 6) تسجيل وتحديث حالة الملف القضائي (File Status Lifecycle)
  // ---------------------------------------------------------------------------

  Future<void> updateFileStatus({
    required String caseId,
    required CourtFileStatus newStatus,
    required String reason,
  }) async {
    _requireCourtVault();
    _guard.require(AppPermission.courtRegistryCreate);
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب تغيير حالة الملف مطلوب.');
    }

    await _db.transaction(() async {
      await _requireCaseExists(caseId);
      final now = nowUtcIso();
      await _db.customUpdate(
        'UPDATE court_registry_entries SET file_status = ?, updated_at = ? WHERE case_id = ?',
        variables: [
          Variable.withString(newStatus.code),
          Variable.withString(now),
          Variable.withString(caseId),
        ],
      );
      await _db.customUpdate(
        'UPDATE court_cases SET status_code = ?, updated_at = ? WHERE case_id = ?',
        variables: [
          Variable.withString(newStatus.code),
          Variable.withString(now),
          Variable.withString(caseId),
        ],
      );
      await _recordCaseEvent(
        caseId,
        eventType: 'file_status_changed',
        description: 'تحديث حالة الملف إلى: ${newStatus.labelAr} — السبب: $cleanReason',
      );
      await _db.logAudit(
        action: 'court_registry.status_update',
        entityType: 'court_case',
        entityId: caseId,
        actorId: actorId,
        reason: '${newStatus.code}: $cleanReason',
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 7) الاستعلام والعرض الكامل لقلم المحكمة والقاضي (Queries)
  // ---------------------------------------------------------------------------

  Future<List<CourtRegistryEntry>> listRegistryEntries({
    String? courtId,
    String? circuitName,
    CourtFileStatus? fileStatus,
  }) async {
    _requireCourtVault();
    final clauses = <String>[];
    final vars = <Variable<Object>>[];
    if (courtId != null) {
      clauses.add('court_id = ?');
      vars.add(Variable.withString(courtId));
    }
    if (circuitName != null) {
      clauses.add('circuit_name = ?');
      vars.add(Variable.withString(circuitName));
    }
    if (fileStatus != null) {
      clauses.add('file_status = ?');
      vars.add(Variable.withString(fileStatus.code));
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    final rows = await _db
        .customSelect(
          'SELECT * FROM court_registry_entries $where ORDER BY registered_at DESC',
          variables: vars,
        )
        .get();
    return rows.map((r) => CourtRegistryEntry.fromRow(r.data)).toList();
  }

  Future<CourtCaseFilingSummary> getCaseFilingSummary(String caseId) async {
    _requireCourtVault();
    final entryRow = await _db
        .customSelect(
          'SELECT * FROM court_registry_entries WHERE case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingleOrNull();
    if (entryRow == null) {
      throw const NotFoundError('سجل قيد الدعوى غير موجود.');
    }
    final entry = CourtRegistryEntry.fromRow(entryRow.data);

    final caseRow = await _db
        .customSelect(
          'SELECT domain_code, subject, filing_date FROM court_cases WHERE case_id = ?',
          variables: [Variable.withString(caseId)],
        )
        .getSingle();

    CourtIntakeReceipt? intake;
    if (entry.intakeId != null) {
      final ir = await _db
          .customSelect(
            'SELECT * FROM court_intake_receipts WHERE intake_id = ?',
            variables: [Variable.withString(entry.intakeId!)],
          )
          .getSingleOrNull();
      if (ir != null) intake = CourtIntakeReceipt.fromRow(ir.data);
    }

    String? courtName;
    if (entry.courtId != null) {
      final cr = await _db
          .customSelect(
            'SELECT name FROM courts WHERE court_id = ?',
            variables: [Variable.withString(entry.courtId!)],
          )
          .getSingleOrNull();
      courtName = cr?.read<String>('name');
    }

    final partyRows = await _db
        .customSelect(
          'SELECT p.party_id, p.display_name, p.person_or_org, cp.party_role, cp.represented_by, cp.notes '
          'FROM case_parties cp JOIN parties p ON p.party_id = cp.party_id '
          'WHERE cp.case_id = ? ORDER BY cp.party_role, p.display_name',
          variables: [Variable.withString(caseId)],
        )
        .get();

    final repRows = await _db
        .customSelect(
          'SELECT * FROM case_representatives WHERE case_id = ? ORDER BY created_at ASC',
          variables: [Variable.withString(caseId)],
        )
        .get();

    final docRows = await _db
        .customSelect(
          "SELECT document_id FROM document_links WHERE entity_type = 'court_case' AND entity_id = ?",
          variables: [Variable.withString(caseId)],
        )
        .get();

    return CourtCaseFilingSummary(
      entry: entry,
      domainCode: caseRow.read<String>('domain_code'),
      subject: caseRow.read<String?>('subject'),
      filingDate: caseRow.read<String?>('filing_date'),
      intake: intake,
      courtName: courtName,
      parties: partyRows.map((r) => r.data).toList(),
      representatives: repRows.map((r) => CaseRepresentative.fromRow(r.data)).toList(),
      submittedDocumentIds: docRows.map((r) => r.read<String>('document_id')).toList(),
    );
  }
}
