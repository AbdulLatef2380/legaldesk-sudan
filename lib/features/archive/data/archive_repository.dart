import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';

/// مستودع الأرشفة والمجلدات والوسوم وسلة المحذوفات والحقول المخصصة (المرحلة 6).
/// يغطي FR-019 و FR-020 و FR-021 وتلميحات إزالة التكرار (deduplication hints).
class ArchiveRepository {
  ArchiveRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  // ---- المجلدات والتثبيت والأرشفة ----
  Future<String> createFolder({
    required String name,
    String? parentId,
    String folderType = 'general',
  }) async {
    _guard.require(AppPermission.documentImport);
    final clean = name.trim();
    if (clean.isEmpty) throw const ValidationError('اسم المجلد مطلوب.');
    final id = newUuidV4();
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
    return id;
  }

  /// نقل مجلد دون فقدان أي روابط مستندات أو عناصر داخله.
  Future<void> moveFolder({
    required String folderId,
    String? newParentId,
  }) async {
    _guard.require(AppPermission.documentImport);
    if (folderId == newParentId) {
      throw const ValidationError('لا يمكن نقل المجلد داخل نفسه.');
    }
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE folders SET parent_id = ? WHERE folder_id = ?',
        variables: [Variable<String>(newParentId), Variable.withString(folderId)],
      );
      await _db.logAudit(
        action: 'folder.move',
        entityType: 'folder',
        entityId: folderId,
        actorId: actorId,
      );
    });
  }

  Future<void> addEntityToFolder({
    required String folderId,
    required String entityType,
    required String entityId,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.customInsert(
      'INSERT OR IGNORE INTO folder_items(folder_id, entity_type, entity_id, added_at) '
      'VALUES (?,?,?,?)',
      variables: [
        Variable.withString(folderId),
        Variable.withString(entityType),
        Variable.withString(entityId),
        Variable.withString(nowUtcIso()),
      ],
    );
  }

  Future<void> setFolderPinned(String folderId, bool pinned) async {
    _guard.require(AppPermission.documentImport);
    await _db.customUpdate(
      'UPDATE folders SET pinned = ? WHERE folder_id = ?',
      variables: [
        Variable.withInt(pinned ? 1 : 0),
        Variable.withString(folderId),
      ],
    );
  }

  Future<void> archiveFolder(String folderId) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE folders SET archived_at = ? WHERE folder_id = ?',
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

  // ---- الوسوم ----
  Future<String> ensureTag(String name) async {
    _guard.require(AppPermission.documentImport);
    final clean = name.trim();
    if (clean.isEmpty) throw const ValidationError('اسم الوسم مطلوب.');
    final existing = await _db
        .customSelect(
          'SELECT tag_id FROM tags WHERE name = ?',
          variables: [Variable.withString(clean)],
        )
        .getSingleOrNull();
    if (existing != null) return existing.read<String>('tag_id');
    final id = newUuidV4();
    await _db.customInsert(
      'INSERT INTO tags(tag_id, name, created_at) VALUES (?,?,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(clean),
        Variable.withString(nowUtcIso()),
      ],
    );
    return id;
  }

  Future<void> tagDocument(String documentId, String tagName) async {
    _guard.require(AppPermission.documentImport);
    final tagId = await ensureTag(tagName);
    await _db.customInsert(
      'INSERT OR IGNORE INTO document_tags(document_id, tag_id) VALUES (?,?)',
      variables: [Variable.withString(documentId), Variable.withString(tagId)],
    );
  }

  Future<List<String>> listTagsForDocument(String documentId) async => (await _db
          .customSelect(
            'SELECT t.name FROM tags t INNER JOIN document_tags dt ON t.tag_id = dt.tag_id '
            'WHERE dt.document_id = ? ORDER BY t.name ASC',
            variables: [Variable.withString(documentId)],
          )
          .get())
      .map((r) => r.read<String>('name'))
      .toList();

  // ---- الحقول المخصصة ----
  Future<String> defineCustomField({
    required String entityType,
    required String fieldKey,
    required String labelAr,
    String fieldType = 'text',
  }) async {
    _guard.require(AppPermission.documentImport);
    final id = newUuidV4();
    await _db.customInsert(
      'INSERT INTO custom_field_definitions(field_id, entity_type, field_key, label_ar, field_type, active, created_at) '
      'VALUES (?,?,?,?,?,1,?)',
      variables: [
        Variable.withString(id),
        Variable.withString(entityType),
        Variable.withString(fieldKey.trim()),
        Variable.withString(labelAr.trim()),
        Variable.withString(fieldType),
        Variable.withString(nowUtcIso()),
      ],
    );
    return id;
  }

  Future<void> setCustomFieldValue({
    required String entityType,
    required String entityId,
    required String fieldId,
    required String value,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.customInsert(
      'INSERT INTO custom_field_values(entity_type, entity_id, field_id, value_text, updated_at) '
      'VALUES (?,?,?,?,?) '
      'ON CONFLICT(entity_type, entity_id, field_id) DO UPDATE SET value_text = excluded.value_text, updated_at = excluded.updated_at',
      variables: [
        Variable.withString(entityType),
        Variable.withString(entityId),
        Variable.withString(fieldId),
        Variable.withString(value),
        Variable.withString(nowUtcIso()),
      ],
    );
  }

  // ---- سلة المحذوفات والاستعادة والحذف النهائي المزدوج (FR-021) ----
  Future<String> softDeleteDocument({
    required String documentId,
    required String reason,
    String? restoreUntilUtc,
  }) async {
    _guard.require(AppPermission.documentImport);
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب الحذف مطلوب.');
    }
    final trashId = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE documents SET deleted_at = ? WHERE document_id = ?',
        variables: [Variable.withString(now), Variable.withString(documentId)],
      );
      await _db.customInsert(
        'INSERT INTO trash_items(trash_id, entity_type, entity_id, deleted_at, deleted_by, restore_until, deletion_reason, status) '
        'VALUES (?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(trashId),
          Variable.withString('document'),
          Variable.withString(documentId),
          Variable.withString(now),
          Variable.withString(actorId),
          Variable<String>(restoreUntilUtc),
          Variable.withString(cleanReason),
          Variable.withString('in_trash'),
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

  /// الاستعادة تعيد المستند بجميع روابطه ووسومه دون أي فقد.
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

  /// حذف نهائي يتطلب صلاحية منفصلة + تأكيداً مزدوجاً (FR-021).
  Future<void> permanentlyDeleteFromTrash({
    required String trashId,
    required bool confirmedTwice,
    required String reason,
  }) async {
    _guard.require(AppPermission.permanentDelete);
    if (!confirmedTwice) {
      throw const ValidationError('الحذف النهائي يتطلب تأكيداً مزدوجاً صريحاً.');
    }
    final row = await _db
        .customSelect(
          'SELECT entity_type, entity_id FROM trash_items WHERE trash_id = ?',
          variables: [Variable.withString(trashId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('العنصر غير موجود في السلة.');
    final entityType = row.read<String>('entity_type');
    final entityId = row.read<String>('entity_id');

    await _db.transaction(() async {
      if (entityType == 'document') {
        await _db.customUpdate(
          'DELETE FROM documents WHERE document_id = ?',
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
        reason: reason.trim(),
      );
    });
  }

  // ---- تلميحات التكرار (Deduplication Hints) ----
  Future<List<Map<String, Object?>>> findDuplicateDocumentsBySha256(
    String sha256,
  ) async =>
      (await _db
              .customSelect(
                'SELECT document_id, original_name, imported_at FROM documents '
                'WHERE sha256 = ? AND deleted_at IS NULL',
                variables: [Variable.withString(sha256)],
              )
              .get())
          .map((r) => r.data)
          .toList();

  // ---- منع حذف تصنيف مرتبط بسجلات (FR-019) ----
  Future<void> archiveCategorySafely(String categoryId) async {
    _guard.require(AppPermission.documentImport);
    await _db.customUpdate(
      'UPDATE legal_categories SET active = 0 WHERE category_id = ?',
      variables: [Variable.withString(categoryId)],
    );
  }
}
