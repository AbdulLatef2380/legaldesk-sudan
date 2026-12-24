import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/document_operations_models.dart';

/// مستودع العمليات الـ 12 المطلوبة في قسم 5.3 وسلة المحذوفات وسياسة الحذف الآمن للمجلدات:
/// (استيراد، إنشاء مجلد، تثبيت، أرشفة، تحرير، نسخ، نقل، مشاركة، تصدير، حذف، استعادة النسخ، بحث شامل).
class DocumentOperationsRepository {
  DocumentOperationsRepository(
    this._db,
    this._guard, {
    required VaultSession session,
    this.actorId = 'local',
  }) : _session = session;

  final VaultSession _session;

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  // ---- 2) إنشاء مجلد ----
  Future<String> createFolder({
    required String name,
    String? parentId,
    String folderType = 'general',
  }) async {
    _guard.require(AppPermission.documentImport);
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const ValidationError('اسم المجلد مطلوب.');
    }
    final id = newUuidV4();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO folders(folder_id, parent_id, name, folder_type, pinned, created_at) '
        'VALUES (?,?,?,?,0,?)',
        variables: [
          Variable.withString(id),
          Variable<String>(parentId),
          Variable.withString(clean),
          Variable.withString(folderType),
          Variable.withString(nowUtcIso()),
        ],
      );
      await _db.logAudit(
        action: 'folder.create',
        entityType: 'folder',
        entityId: id,
        actorId: actorId,
        reason: clean,
      );
    });
    return id;
  }

  // ---- 3) تثبيت (مستند أو مجلد) ----
  /// المجلدات غير المحذوفة (المعرّف، الاسم).
  Future<List<(String, String)>> listFolders() async => (await _db
          .customSelect('SELECT folder_id, name FROM folders WHERE deleted_at IS NULL ORDER BY name')
          .get())
      .map((r) => (r.read<String>('folder_id'), r.read<String>('name')))
      .toList();

  Future<Set<String>> _ids(String sql, [List<Variable<Object>> vars = const []]) async =>
      (await _db.customSelect(sql, variables: vars).get())
          .map((r) => r.read<String>('id'))
          .toSet();

  Future<Set<String>> archivedDocumentIds() => _ids(
      "SELECT document_id AS id FROM document_archive_metadata WHERE archive_status = 'archived'");

  Future<Set<String>> documentIdsInFolder(String folderId) => _ids(
      "SELECT entity_id AS id FROM folder_items WHERE folder_id = ? AND entity_type = 'document'",
      [Variable.withString(folderId)]);

  Future<void> setDocumentPinned(String documentId, bool pinned) async {
    _guard.require(AppPermission.documentImport);
    final status = pinned ? 'pinned' : 'active';
    await _db.transaction(() async {
      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT INTO document_archive_metadata(document_id, primary_category, archive_status, is_original, updated_at) '
        "VALUES (?, 'government', ?, 1, ?) "
        'ON CONFLICT(document_id) DO UPDATE SET archive_status = excluded.archive_status, updated_at = excluded.updated_at',
        variables: [
          Variable.withString(documentId),
          Variable.withString(status),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: pinned ? 'document.pin' : 'document.unpin',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
      );
    });
  }

  Future<void> setFolderPinned(String folderId, bool pinned) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE folders SET pinned = ? WHERE folder_id = ? AND deleted_at IS NULL',
        variables: [
          Variable.withInt(pinned ? 1 : 0),
          Variable.withString(folderId),
        ],
      );
      await _db.logAudit(
        action: pinned ? 'folder.pin' : 'folder.unpin',
        entityType: 'folder',
        entityId: folderId,
        actorId: actorId,
      );
    });
  }

  // ---- 4) أرشفة (مستند أو مجلد) ----
  Future<void> archiveDocument(String documentId) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT INTO document_archive_metadata(document_id, primary_category, archive_status, is_original, updated_at) '
        "VALUES (?, 'government', 'archived', 1, ?) "
        'ON CONFLICT(document_id) DO UPDATE SET archive_status = excluded.archive_status, updated_at = excluded.updated_at',
        variables: [
          Variable.withString(documentId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'document.archive',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
      );
    });
  }

  Future<void> archiveFolder(String folderId) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE folders SET archived_at = ? WHERE folder_id = ? AND deleted_at IS NULL',
        variables: [
          Variable.withString(nowUtcIso()),
          Variable.withString(folderId),
        ],
      );
      await _db.logAudit(
        action: 'folder.archive',
        entityType: 'folder',
        entityId: folderId,
        actorId: actorId,
      );
    });
  }

  // ---- 5) تحرير (بيانات المستند أو اسم المجلد) ----
  Future<void> editDocumentDetails({
    required String documentId,
    String? newName,
    String? description,
    String? notes,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      final existing = await _db
          .customSelect(
            'SELECT document_id FROM documents WHERE document_id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(documentId)],
          )
          .getSingleOrNull();
      if (existing == null) {
        throw const NotFoundError('المستند غير موجود.');
      }

      if (newName != null && newName.trim().isNotEmpty) {
        await _db.customUpdate(
          'UPDATE documents SET original_name = ? WHERE document_id = ?',
          variables: [
            Variable.withString(newName.trim()),
            Variable.withString(documentId),
          ],
        );
      }

      if (description != null || notes != null) {
        final now = nowUtcIso();
        await _db.customInsert(
          'INSERT INTO document_archive_metadata(document_id, primary_category, description, notes, is_original, updated_at) '
          "VALUES (?, 'government', ?, ?, 1, ?) "
          'ON CONFLICT(document_id) DO UPDATE SET '
          'description = COALESCE(excluded.description, document_archive_metadata.description), '
          'notes = COALESCE(excluded.notes, document_archive_metadata.notes), '
          'updated_at = excluded.updated_at',
          variables: [
            Variable.withString(documentId),
            Variable<String>(description?.trim()),
            Variable<String>(notes?.trim()),
            Variable.withString(now),
          ],
        );
      }

      await _db.logAudit(
        action: 'document.edit',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
      );
    });
  }

  Future<void> renameFolder(String folderId, String newName) async {
    _guard.require(AppPermission.documentImport);
    final clean = newName.trim();
    if (clean.isEmpty) throw const ValidationError('اسم المجلد مطلوب.');
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE folders SET name = ? WHERE folder_id = ? AND deleted_at IS NULL',
        variables: [Variable.withString(clean), Variable.withString(folderId)],
      );
      await _db.logAudit(
        action: 'folder.rename',
        entityType: 'folder',
        entityId: folderId,
        actorId: actorId,
        reason: clean,
      );
    });
  }

  // ---- 6) نسخ (إنشاء نسخة مستقلة من المستند دون المساس بالأصل) ----
  Future<String> copyDocument({
    required String sourceDocumentId,
    String? targetFolderId,
    String? copyName,
    bool copyLinks = false,
  }) async {
    _guard.require(AppPermission.documentImport);
    final newDocId = newUuidV4();
    final newEncObjId = newObjectId('doc');
    final origin = await _db
        .customSelect(
          'SELECT encrypted_object_id FROM documents WHERE document_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(sourceDocumentId)],
        )
        .getSingleOrNull();
    if (origin == null) throw const NotFoundError('المستند الأصلي غير موجود.');
    await _writeObjectCopy(
        origin.read<String>('encrypted_object_id'), newEncObjId, () => _db.transaction(() async {
      final src = await _db
          .customSelect(
            'SELECT * FROM documents WHERE document_id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(sourceDocumentId)],
          )
          .getSingleOrNull();
      if (src == null) throw const NotFoundError('المستند الأصلي غير موجود.');

      final d = src.data;
      final now = nowUtcIso();
      final name = (copyName != null && copyName.trim().isNotEmpty)
          ? copyName.trim()
          : 'نسخة - ${d['original_name']! as String}';
      await _db.customInsert(
        'INSERT INTO documents('
        'document_id, original_name, safe_name, mime_type, size_bytes, sha256, '
        'encrypted_object_id, classification, source, imported_at, created_by'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(newDocId),
          Variable.withString(name),
          Variable.withString('copy_${d['safe_name']! as String}'),
          Variable.withString(d['mime_type']! as String),
          Variable.withInt(d['size_bytes']! as int),
          Variable.withString(d['sha256']! as String),
          Variable.withString(newEncObjId),
          Variable<String>(d['classification'] as String?),
          Variable<String>(d['source'] as String?),
          Variable.withString(now),
          Variable.withString(actorId),
        ],
      );

      // نسخ البيانات الوصفية للأرشيف إن وُجدت
      final meta = await _db
          .customSelect(
            'SELECT * FROM document_archive_metadata WHERE document_id = ?',
            variables: [Variable.withString(sourceDocumentId)],
          )
          .getSingleOrNull();
      if (meta != null) {
        final m = meta.data;
        await _db.customInsert(
          'INSERT INTO document_archive_metadata('
          'document_id, primary_category, sub_category, description, received_date, '
          'doc_number, issuing_authority, holder_name, issued_date, expiry_date, '
          'property_ref, letter_subject, amount_minor, currency_code, court_ref, '
          'case_number_ref, sender_or_recipient, extra_fields_json, is_original, notes, archive_status, updated_at'
          ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          variables: [
            Variable.withString(newDocId),
            Variable.withString(m['primary_category']! as String),
            Variable<String>(m['sub_category'] as String?),
            Variable<String>(m['description'] as String?),
            Variable<String>(m['received_date'] as String?),
            Variable<String>(m['doc_number'] as String?),
            Variable<String>(m['issuing_authority'] as String?),
            Variable<String>(m['holder_name'] as String?),
            Variable<String>(m['issued_date'] as String?),
            Variable<String>(m['expiry_date'] as String?),
            Variable<String>(m['property_ref'] as String?),
            Variable<String>(m['letter_subject'] as String?),
            Variable<int>(m['amount_minor'] as int?),
            Variable<String>(m['currency_code'] as String?),
            Variable<String>(m['court_ref'] as String?),
            Variable<String>(m['case_number_ref'] as String?),
            Variable<String>(m['sender_or_recipient'] as String?),
            Variable<String>(m['extra_fields_json'] as String?),
            Variable.withInt(0), // نسخة وليست الأصل
            Variable<String>(m['notes'] as String?),
            Variable.withString('active'),
            Variable.withString(now),
          ],
        );
      }

      // نسخ الوسوم
      final tags = await _db
          .customSelect(
            'SELECT tag_id FROM document_tags WHERE document_id = ?',
            variables: [Variable.withString(sourceDocumentId)],
          )
          .get();
      for (final t in tags) {
        await _db.customInsert(
          'INSERT OR IGNORE INTO document_tags(document_id, tag_id) VALUES (?,?)',
          variables: [
            Variable.withString(newDocId),
            Variable.withString(t.read<String>('tag_id')),
          ],
        );
      }

      if (copyLinks) {
        final links = await _db
            .customSelect(
              'SELECT entity_type, entity_id, relationship_type FROM document_links WHERE document_id = ?',
              variables: [Variable.withString(sourceDocumentId)],
            )
            .get();
        for (final l in links) {
          await _db.customInsert(
            'INSERT OR IGNORE INTO document_links(document_id, entity_type, entity_id, relationship_type) VALUES (?,?,?,?)',
            variables: [
              Variable.withString(newDocId),
              Variable.withString(l.read<String>('entity_type')),
              Variable.withString(l.read<String>('entity_id')),
              Variable.withString(l.read<String>('relationship_type')),
            ],
          );
        }
      }

      if (targetFolderId != null) {
        await _db.customInsert(
          "INSERT OR IGNORE INTO folder_items(folder_id, entity_type, entity_id, added_at) VALUES (?, 'document', ?, ?)",
          variables: [
            Variable.withString(targetFolderId),
            Variable.withString(newDocId),
            Variable.withString(now),
          ],
        );
      }

      await _db.logAudit(
        action: 'document.copy',
        entityType: 'document',
        entityId: newDocId,
        actorId: actorId,
        reason: 'copied_from:$sourceDocumentId',
      );
    }));
    return newDocId;
  }

  // ---- 7) نقل (مستند بين مجلدات دون كسر روابط القضايا) ----
  Future<void> moveDocumentToFolder({
    required String documentId,
    String? fromFolderId,
    required String toFolderId,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      if (fromFolderId != null) {
        await _db.customUpdate(
          "DELETE FROM folder_items WHERE folder_id = ? AND entity_type = 'document' AND entity_id = ?",
          variables: [
            Variable.withString(fromFolderId),
            Variable.withString(documentId),
          ],
        );
      }
      await _db.customInsert(
        "INSERT OR IGNORE INTO folder_items(folder_id, entity_type, entity_id, added_at) VALUES (?, 'document', ?, ?)",
        variables: [
          Variable.withString(toFolderId),
          Variable.withString(documentId),
          Variable.withString(nowUtcIso()),
        ],
      );
      await _db.logAudit(
        action: 'document.move',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        reason: 'to_folder:$toFolderId',
      );
    });
  }

  // ---- 8) مشاركة محلية (توثيق دون رفع سحابي) ----
  Future<String> recordLocalShare({
    required String documentId,
    required String sharedTo,
    required DocumentShareChannel channel,
    String? purpose,
    String? notes,
  }) async {
    _guard.require(AppPermission.documentExport);
    final recipient = sharedTo.trim();
    if (recipient.isEmpty) {
      throw const ValidationError('الجهة المستلمة للمشاركة مطلوبة.');
    }
    final shareId = newUuidV4();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO document_share_log(share_id, document_id, shared_to, share_channel, purpose, shared_by, shared_at, notes) '
        'VALUES (?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(shareId),
          Variable.withString(documentId),
          Variable.withString(recipient),
          Variable.withString(channel.code),
          Variable<String>(purpose?.trim()),
          Variable.withString(actorId),
          Variable.withString(nowUtcIso()),
          Variable<String>(notes?.trim()),
        ],
      );
      await _db.logAudit(
        action: 'document.share',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        reason: '${channel.code}:$recipient',
      );
    });
    return shareId;
  }

  Future<List<DocumentShareRecord>> listDocumentShares(String documentId) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM document_share_log WHERE document_id = ? ORDER BY shared_at DESC',
          variables: [Variable.withString(documentId)],
        )
        .get();
    return rows
        .map(
          (r) => DocumentShareRecord(
            shareId: r.read<String>('share_id'),
            documentId: r.read<String>('document_id'),
            sharedTo: r.read<String>('shared_to'),
            shareChannel: DocumentShareChannel.fromCode(
              r.read<String>('share_channel'),
            ),
            purpose: r.readNullable<String>('purpose'),
            sharedBy: r.read<String>('shared_by'),
            sharedAt: r.read<String>('shared_at'),
            notes: r.readNullable<String>('notes'),
          ),
        )
        .toList();
  }

  // ---- 9) تصدير (يتطلب صلاحية document.export ويسجّل الأثر) ----
  Future<Map<String, Object?>> prepareDocumentExport(String documentId) async {
    _guard.require(AppPermission.documentExport);
    final row = await _db
        .customSelect(
          'SELECT d.document_id, d.original_name, d.mime_type, d.size_bytes, d.sha256, d.imported_at, '
          'm.primary_category, m.doc_number, m.holder_name, m.issuing_authority '
          'FROM documents d LEFT JOIN document_archive_metadata m ON m.document_id = d.document_id '
          'WHERE d.document_id = ? AND d.deleted_at IS NULL',
          variables: [Variable.withString(documentId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('المستند غير موجود.');
    await _db.logAudit(
      action: 'document.export',
      entityType: 'document',
      entityId: documentId,
      actorId: actorId,
    );
    return row.data;
  }

  // ---- سياسة سلة المحذوفات ----
  Future<TrashRetentionPolicy> getTrashPolicy() async {
    final row = await _db
        .customSelect(
          "SELECT * FROM trash_policies WHERE policy_key = 'default'",
        )
        .getSingleOrNull();
    if (row == null) {
      return TrashRetentionPolicy(
        policyKey: 'default',
        retentionDays: 30,
        requireDoubleConfirm: true,
        blockLinkedFolderDelete: true,
        updatedBy: 'system',
        updatedAt: nowUtcIso(),
      );
    }
    return TrashRetentionPolicy(
      policyKey: row.read<String>('policy_key'),
      retentionDays: row.read<int>('retention_days'),
      requireDoubleConfirm: row.read<int>('require_double_confirm') == 1,
      blockLinkedFolderDelete: row.read<int>('block_linked_folder_delete') == 1,
      updatedBy: row.read<String>('updated_by'),
      updatedAt: row.read<String>('updated_at'),
    );
  }

  Future<void> updateTrashPolicy({
    required int retentionDays,
    bool requireDoubleConfirm = true,
    bool blockLinkedFolderDelete = true,
  }) async {
    _guard.require(AppPermission.permanentDelete);
    if (retentionDays < 0) {
      throw const ValidationError('مدة الاحتفاظ يجب أن تكون صفراً أو أكثر.');
    }
    await _db.transaction(() async {
      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT INTO trash_policies(policy_key, retention_days, require_double_confirm, block_linked_folder_delete, updated_by, updated_at) '
        "VALUES ('default', ?, ?, ?, ?, ?) "
        'ON CONFLICT(policy_key) DO UPDATE SET '
        'retention_days = excluded.retention_days, '
        'require_double_confirm = excluded.require_double_confirm, '
        'block_linked_folder_delete = excluded.block_linked_folder_delete, '
        'updated_by = excluded.updated_by, '
        'updated_at = excluded.updated_at',
        variables: [
          Variable.withInt(retentionDays),
          Variable.withInt(requireDoubleConfirm ? 1 : 0),
          Variable.withInt(blockLinkedFolderDelete ? 1 : 0),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'trash.policy_update',
        entityType: 'trash_policy',
        entityId: 'default',
        actorId: actorId,
        reason: 'retention_days=$retentionDays',
      );
    });
  }

  // ---- 10) حذف منطقي أولاً للمستندات والمجلدات ----
  Future<String> softDeleteDocument({
    required String documentId,
    required String reason,
  }) async {
    _guard.require(AppPermission.documentImport);
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب الحذف مطلوب.');
    }
    final policy = await getTrashPolicy();
    final nowDt = DateTime.now().toUtc();
    final now = nowDt.toIso8601String();
    final restoreUntil =
        nowDt.add(Duration(days: policy.retentionDays)).toIso8601String();
    final trashId = newUuidV4();

    await _db.transaction(() async {
      final doc = await _db
          .customSelect(
            'SELECT document_id FROM documents WHERE document_id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(documentId)],
          )
          .getSingleOrNull();
      if (doc == null) throw const NotFoundError('المستند غير موجود.');

      await _db.customUpdate(
        'UPDATE documents SET deleted_at = ? WHERE document_id = ?',
        variables: [Variable.withString(now), Variable.withString(documentId)],
      );
      await _db.customInsert(
        'INSERT INTO trash_items(trash_id, entity_type, entity_id, deleted_at, deleted_by, restore_until, deletion_reason, status) '
        "VALUES (?, 'document', ?, ?, ?, ?, ?, 'in_trash')",
        variables: [
          Variable.withString(trashId),
          Variable.withString(documentId),
          Variable.withString(now),
          Variable.withString(actorId),
          Variable.withString(restoreUntil),
          Variable.withString(cleanReason),
        ],
      );
      await _db.logAudit(
        action: 'document.soft_delete',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        reason: cleanReason,
      );
    });
    return trashId;
  }

  /// فحص تعارضات حذف مجلد: يمنع حذف أي مجلد يحتوي (أو مجلداته الفرعية)
  /// على مستندات مرتبطة بقضايا أو ملفات قانونية دون تنبيه صريح ومعالجة الارتباطات.
  Future<List<FolderDeleteConflict>> findFolderLinkedConflicts(
    String rootFolderId,
  ) async {
    final rows = await _db
        .customSelect(
          'WITH RECURSIVE folder_tree(fid) AS ('
          '  SELECT ? '
          '  UNION ALL '
          '  SELECT f.folder_id FROM folders f '
          '  JOIN folder_tree ft ON f.parent_id = ft.fid '
          '  WHERE f.deleted_at IS NULL'
          ') '
          'SELECT fi.folder_id, d.document_id, d.original_name, dl.entity_type, dl.entity_id '
          'FROM folder_tree ft '
          "JOIN folder_items fi ON fi.folder_id = ft.fid AND fi.entity_type = 'document' "
          'JOIN documents d ON d.document_id = fi.entity_id AND d.deleted_at IS NULL '
          'JOIN document_links dl ON dl.document_id = d.document_id '
          "WHERE dl.entity_type IN ('court_case', 'matter') "
          'ORDER BY d.original_name ASC',
          variables: [Variable.withString(rootFolderId)],
        )
        .get();

    return rows
        .map(
          (r) => FolderDeleteConflict(
            folderId: r.read<String>('folder_id'),
            documentId: r.read<String>('document_id'),
            documentName: r.read<String>('original_name'),
            linkedEntityType: r.read<String>('entity_type'),
            linkedEntityId: r.read<String>('entity_id'),
          ),
        )
        .toList();
  }

  /// حذف مجلد بأمان:
  /// - لا يحذف أي مستند مرتبط بقضية/ملف دون تنبيه ومعالجة صريحة للارتباطات.
  /// - عند اختيار `detachKeepDocuments` تُفصل عناصر المجلد وتبقى جميع المستندات وروابطها سليمة تماماً.
  Future<FolderDeleteResult> safeDeleteFolder({
    required String folderId,
    required String reason,
    FolderLinkResolution resolution = FolderLinkResolution.blockIfLinked,
  }) async {
    _guard.require(AppPermission.documentImport);
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب حذف المجلد مطلوب.');
    }

    final conflicts = await findFolderLinkedConflicts(folderId);
    if (conflicts.isNotEmpty &&
        resolution == FolderLinkResolution.blockIfLinked &&
        (await getTrashPolicy()).blockLinkedFolderDelete) {
      await _db.logAudit(
        action: 'folder.delete_blocked_linked_docs',
        entityType: 'folder',
        entityId: folderId,
        actorId: actorId,
        reason: 'conflicts=${conflicts.length}',
      );
      return FolderDeleteResult(
        deleted: false,
        requiresWarning: true,
        conflicts: conflicts,
        warningMessageAr:
            'لا يمكن حذف المجلد مباشرة لأنه يحتوي على ${conflicts.length} ارتباط بمستندات مرتبطة بقضايا أو ملفات قانونية. يجب فصل المستندات أولاً مع الإبقاء عليها.',
      );
    }

    final policy = await getTrashPolicy();
    final nowDt = DateTime.now().toUtc();
    final now = nowDt.toIso8601String();
    final restoreUntil =
        nowDt.add(Duration(days: policy.retentionDays)).toIso8601String();
    final trashId = newUuidV4();
    var detachedCount = 0;

    await _db.transaction(() async {
      final folder = await _db
          .customSelect(
            'SELECT folder_id FROM folders WHERE folder_id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(folderId)],
          )
          .getSingleOrNull();
      if (folder == null) throw const NotFoundError('المجلد غير موجود.');

      // جمع المجلد وكل مجلداته الفرعية
      final treeRows = await _db
          .customSelect(
            'WITH RECURSIVE folder_tree(fid) AS ('
            '  SELECT ? '
            '  UNION ALL '
            '  SELECT f.folder_id FROM folders f '
            '  JOIN folder_tree ft ON f.parent_id = ft.fid '
            '  WHERE f.deleted_at IS NULL'
            ') SELECT fid FROM folder_tree',
            variables: [Variable.withString(folderId)],
          )
          .get();
      final folderIds = treeRows.map((r) => r.read<String>('fid')).toList();

      for (final fid in folderIds) {
        final cntRow = await _db
            .customSelect(
              "SELECT COUNT(*) c FROM folder_items WHERE folder_id = ? AND entity_type = 'document'",
              variables: [Variable.withString(fid)],
            )
            .getSingle();
        detachedCount += cntRow.read<int>('c');

        // فصل المستندات عن المجلد دون حذف أي مستند أو رابط قضائي
        await _db.customUpdate(
          "DELETE FROM folder_items WHERE folder_id = ? AND entity_type = 'document'",
          variables: [Variable.withString(fid)],
        );
        await _db.customUpdate(
          'UPDATE folders SET deleted_at = ? WHERE folder_id = ?',
          variables: [Variable.withString(now), Variable.withString(fid)],
        );
      }

      await _db.customInsert(
        'INSERT INTO trash_items(trash_id, entity_type, entity_id, deleted_at, deleted_by, restore_until, deletion_reason, status) '
        "VALUES (?, 'folder', ?, ?, ?, ?, ?, 'in_trash')",
        variables: [
          Variable.withString(trashId),
          Variable.withString(folderId),
          Variable.withString(now),
          Variable.withString(actorId),
          Variable.withString(restoreUntil),
          Variable.withString(cleanReason),
        ],
      );
      await _db.logAudit(
        action: 'folder.soft_delete',
        entityType: 'folder',
        entityId: folderId,
        actorId: actorId,
        reason: '$cleanReason;detached=$detachedCount',
      );
    });

    return FolderDeleteResult(
      deleted: true,
      requiresWarning: conflicts.isNotEmpty,
      trashId: trashId,
      detachedDocumentCount: detachedCount,
      conflicts: conflicts,
    );
  }

  /// استعراض عناصر سلة المحذوفات مع هوية الحاذف وموعد الحذف وتاريخ انتهاء مهلة الاستعادة.
  Future<List<TrashEntry>> listTrashItems({
    String status = 'in_trash',
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT t.*, '
          "CASE t.entity_type WHEN 'document' THEN (SELECT d.original_name FROM documents d WHERE d.document_id = t.entity_id) "
          "WHEN 'folder' THEN (SELECT f.name FROM folders f WHERE f.folder_id = t.entity_id) "
          'ELSE NULL END AS display_name '
          'FROM trash_items t '
          'WHERE t.status = ? '
          'ORDER BY t.deleted_at DESC',
          variables: [Variable.withString(status)],
        )
        .get();

    return rows
        .map(
          (r) => TrashEntry(
            trashId: r.read<String>('trash_id'),
            entityType: r.read<String>('entity_type'),
            entityId: r.read<String>('entity_id'),
            deletedAt: r.read<String>('deleted_at'),
            deletedBy: r.read<String>('deleted_by'),
            restoreUntil: r.readNullable<String>('restore_until'),
            deletionReason: r.read<String>('deletion_reason'),
            status: r.read<String>('status'),
            displayName: r.readNullable<String>('display_name'),
          ),
        )
        .toList();
  }

  // ---- 11) استعادة الملفات أو المجلدات من السلة / استعادة النسخ ----
  Future<void> restoreFromTrash(String trashId) async {
    _guard.require(AppPermission.documentImport);
    final row = await _db
        .customSelect(
          'SELECT entity_type, entity_id, status FROM trash_items WHERE trash_id = ?',
          variables: [Variable.withString(trashId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('العنصر غير موجود في السلة.');
    if (row.read<String>('status') != 'in_trash') {
      throw const ValidationError('هذا العنصر ليس في سلة المحذوفات.');
    }
    final entityType = row.read<String>('entity_type');
    final entityId = row.read<String>('entity_id');

    await _db.transaction(() async {
      if (entityType == 'document') {
        await _db.customUpdate(
          'UPDATE documents SET deleted_at = NULL WHERE document_id = ?',
          variables: [Variable.withString(entityId)],
        );
      } else if (entityType == 'folder') {
        await _db.customUpdate(
          'UPDATE folders SET deleted_at = NULL WHERE folder_id = ?',
          variables: [Variable.withString(entityId)],
        );
      }
      await _db.customUpdate(
        "UPDATE trash_items SET status = 'restored' WHERE trash_id = ?",
        variables: [Variable.withString(trashId)],
      );
      await _db.logAudit(
        action: 'trash.restore',
        entityType: entityType,
        entityId: entityId,
        actorId: actorId,
      );
    });
  }

  /// استعادة إصدار سابق من مستند كإصدار حالي جديد دون الكتابة فوق السجل التاريخي.
  Future<String> restoreDocumentVersion({
    required String documentId,
    required String sourceVersionId,
    String? note,
  }) async {
    _guard.require(AppPermission.documentImport);
    final newVersionId = newUuidV4();
    final newObjId = newObjectId('ver');
    final origin = await _db
        .customSelect(
          'SELECT encrypted_object_id FROM document_versions WHERE version_id = ? AND document_id = ?',
          variables: [
            Variable.withString(sourceVersionId),
            Variable.withString(documentId),
          ],
        )
        .getSingleOrNull();
    if (origin == null) throw const NotFoundError('الإصدار المطلوب غير موجود.');
    await _writeObjectCopy(
        origin.read<String>('encrypted_object_id'), newObjId, () => _db.transaction(() async {
      final srcVer = await _db
          .customSelect(
            'SELECT * FROM document_versions WHERE version_id = ? AND document_id = ?',
            variables: [
              Variable.withString(sourceVersionId),
              Variable.withString(documentId),
            ],
          )
          .getSingleOrNull();
      if (srcVer == null) {
        throw const NotFoundError('الإصدار المطلوب غير موجود.');
      }

      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT INTO document_versions('
        'version_id, document_id, parent_version_id, version_kind, sha256, encrypted_object_id, change_note, created_at'
        ") VALUES (?, ?, ?, 'restored_copy', ?, ?, ?, ?)",
        variables: [
          Variable.withString(newVersionId),
          Variable.withString(documentId),
          Variable.withString(sourceVersionId),
          Variable.withString(srcVer.read<String>('sha256')),
          Variable.withString(newObjId),
          Variable.withString(
            note?.trim().isNotEmpty == true
                ? note!.trim()
                : 'استعادة من الإصدار $sourceVersionId',
          ),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'document.version_restore',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        reason: 'from_version:$sourceVersionId',
      );
    }));
    return newVersionId;
  }

  /// الحذف النهائي وفق سياسة الاحتفاظ وبصلاحية خاصة (`AppPermission.permanentDelete`)
  /// وتأكيد مزدوج صريح.
  Future<void> permanentlyDeleteFromTrash({
    required String trashId,
    required bool confirmedTwice,
    required String reason,
    bool overrideRetentionPolicy = false,
  }) async {
    _guard.require(AppPermission.permanentDelete);
    final policy = await getTrashPolicy();
    if (policy.requireDoubleConfirm && !confirmedTwice) {
      throw const ValidationError('الحذف النهائي يتطلب تأكيداً مزدوجاً صريحاً.');
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب الحذف النهائي مطلوب.');
    }

    final row = await _db
        .customSelect(
          'SELECT entity_type, entity_id, restore_until, status FROM trash_items WHERE trash_id = ?',
          variables: [Variable.withString(trashId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('العنصر غير موجود في السلة.');
    if (row.read<String>('status') != 'in_trash') {
      throw const ValidationError('العنصر ليس قيد الانتظار في السلة.');
    }

    final restoreUntil = row.readNullable<String>('restore_until');
    if (restoreUntil != null && !overrideRetentionPolicy) {
      final untilDt = DateTime.tryParse(restoreUntil);
      if (untilDt != null && DateTime.now().toUtc().isBefore(untilDt)) {
        throw ValidationError(
          'لا يمكن الحذف النهائي قبل انتهاء مهلة الاحتفاظ ($restoreUntil) إلا بتجاوز صريح للسياسة.',
        );
      }
    }

    final entityType = row.read<String>('entity_type');
    final entityId = row.read<String>('entity_id');

    // تُجمع معرفات الملفات قبل حذف السجلات (الإصدارات تُحذف تتابعياً).
    final objectIds = entityType == 'document'
        ? (await _db.customSelect(
            'SELECT encrypted_object_id AS o FROM documents WHERE document_id = ? '
            'UNION SELECT encrypted_object_id AS o FROM document_versions WHERE document_id = ?',
            variables: [Variable.withString(entityId), Variable.withString(entityId)],
          ).get())
            .map((r) => r.read<String>('o'))
            .toList()
        : const <String>[];

    await _db.transaction(() async {
      if (entityType == 'document') {
        await _db.customUpdate(
          'DELETE FROM documents WHERE document_id = ?',
          variables: [Variable.withString(entityId)],
        );
      } else if (entityType == 'folder') {
        await _db.customUpdate(
          'DELETE FROM folders WHERE folder_id = ?',
          variables: [Variable.withString(entityId)],
        );
      }
      await _db.customUpdate(
        "UPDATE trash_items SET status = 'purged' WHERE trash_id = ?",
        variables: [Variable.withString(trashId)],
      );
      await _db.logAudit(
        action: 'trash.permanent_delete',
        entityType: entityType,
        entityId: entityId,
        actorId: actorId,
        reason: overrideRetentionPolicy
            ? '$cleanReason;policy_override=true'
            : cleanReason,
      );
    });

    // بعد نجاح المعاملة فقط، ولا يُحذف ملف ما زال سجل آخر يشير إليه.
    for (final id in objectIds) {
      final used = await _db.customSelect(
        'SELECT 1 AS x FROM documents WHERE encrypted_object_id = ? '
        'UNION ALL SELECT 1 AS x FROM document_versions WHERE encrypted_object_id = ?',
        variables: [Variable.withString(id), Variable.withString(id)],
      ).get();
      if (used.isEmpty) await _session.remove(id);
    }
  }

  /// يكتب نسخة مشفرة مستقلة ثم ينفذ [record]؛ ويزيل الملف إن فشل التسجيل.
  Future<void> _writeObjectCopy(
    String sourceId,
    String targetId,
    Future<void> Function() record,
  ) async {
    await _session.put(targetId, await _session.get(sourceId));
    try {
      await record();
    } catch (_) {
      await _session.remove(targetId);
      rethrow;
    }
  }

  // ---- 12) بحث شامل (مستندات + بيانات الأرشيف + مجلدات + وسوم + روابط قضايا) ----
  Future<List<GlobalSearchHit>> globalSearch(
    String query, {
    bool includeTrashed = false,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final like = '%$clean%';
    final hits = <GlobalSearchHit>[];

    final docRows = await _db
        .customSelect(
          'SELECT DISTINCT d.document_id, d.original_name, d.deleted_at, '
          'm.doc_number, m.holder_name, m.description '
          'FROM documents d '
          'LEFT JOIN document_archive_metadata m ON m.document_id = d.document_id '
          'LEFT JOIN document_tags dt ON dt.document_id = d.document_id '
          'LEFT JOIN tags t ON t.tag_id = dt.tag_id '
          'LEFT JOIN document_links dl ON dl.document_id = d.document_id '
          'WHERE (${includeTrashed ? '1=1' : 'd.deleted_at IS NULL'}) AND ('
          '  d.original_name LIKE ? OR d.source LIKE ? OR '
          '  m.description LIKE ? OR m.doc_number LIKE ? OR m.holder_name LIKE ? OR '
          '  m.issuing_authority LIKE ? OR m.notes LIKE ? OR '
          '  t.name LIKE ? OR dl.entity_id LIKE ?'
          ') ORDER BY d.imported_at DESC',
          variables: List.generate(9, (_) => Variable.withString(like)),
        )
        .get();

    for (final r in docRows) {
      hits.add(
        GlobalSearchHit(
          entityType: 'document',
          entityId: r.read<String>('document_id'),
          title: r.read<String>('original_name'),
          matchedIn: 'document',
          subtitle: r.readNullable<String>('doc_number') ??
              r.readNullable<String>('holder_name'),
          isTrashed: r.readNullable<String>('deleted_at') != null,
        ),
      );
    }

    final folderRows = await _db
        .customSelect(
          'SELECT folder_id, name, folder_type, deleted_at FROM folders '
          'WHERE (${includeTrashed ? '1=1' : 'deleted_at IS NULL'}) AND name LIKE ? '
          'ORDER BY pinned DESC, created_at DESC',
          variables: [Variable.withString(like)],
        )
        .get();

    for (final r in folderRows) {
      hits.add(
        GlobalSearchHit(
          entityType: 'folder',
          entityId: r.read<String>('folder_id'),
          title: r.read<String>('name'),
          matchedIn: 'folder',
          subtitle: r.read<String>('folder_type'),
          isTrashed: r.readNullable<String>('deleted_at') != null,
        ),
      );
    }

    return hits;
  }
}
