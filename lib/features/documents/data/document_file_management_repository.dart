import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/document_archive_categories.dart';
import '../domain/document_card_model.dart';

/// مستودع إدارة الملفات الكامل (5.2) — يتعامل مع جميع الحقول الـ 15 لكل مستند
/// عبر تكامل `documents` و`document_archive_metadata` و`document_links` و`tags` / `document_tags`.
class DocumentFileManagementRepository {
  DocumentFileManagementRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  /// حفظ أو تحديث بطاقة المستند الكاملة (التصنيف، الوصف، تواريخ الاستلام،
  /// الجهة المصدرة، صاحب المستند، الربط بملف/قضية، رقم المستند، الوسوم، الملاحظات، حالة الأرشفة).
  Future<DocumentFileCard> saveDocumentCard({
    required String documentId,
    required DocumentPrimaryCategory primaryCategory,
    String? subCategory,
    String? description,
    String? receivedDate,
    String? issuingAuthority,
    String? holderName,
    String? linkedMatterId,
    String? linkedCaseId,
    String? docNumber,
    List<String>? tags,
    String? notes,
    DocumentArchiveStatus archiveStatus = DocumentArchiveStatus.active,
  }) async {
    _guard.require(AppPermission.documentImport);

    await _db.transaction(() async {
      final doc = await _db
          .customSelect(
            'SELECT document_id FROM documents WHERE document_id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(documentId)],
          )
          .getSingleOrNull();
      if (doc == null) {
        throw const NotFoundError('المستند غير موجود.');
      }

      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT INTO document_archive_metadata('
        'document_id, primary_category, sub_category, description, received_date, '
        'issuing_authority, holder_name, doc_number, notes, archive_status, is_original, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,1,?) '
        'ON CONFLICT(document_id) DO UPDATE SET '
        'primary_category = excluded.primary_category, '
        'sub_category = excluded.sub_category, '
        'description = excluded.description, '
        'received_date = excluded.received_date, '
        'issuing_authority = excluded.issuing_authority, '
        'holder_name = excluded.holder_name, '
        'doc_number = excluded.doc_number, '
        'notes = excluded.notes, '
        'archive_status = excluded.archive_status, '
        'updated_at = excluded.updated_at',
        variables: [
          Variable.withString(documentId),
          Variable.withString(primaryCategory.code),
          Variable<String>(subCategory?.trim()),
          Variable<String>(description?.trim()),
          Variable<String>(receivedDate?.trim()),
          Variable<String>(issuingAuthority?.trim()),
          Variable<String>(holderName?.trim()),
          Variable<String>(docNumber?.trim()),
          Variable<String>(notes?.trim()),
          Variable.withString(archiveStatus.code),
          Variable.withString(now),
        ],
      );

      if (issuingAuthority != null && issuingAuthority.trim().isNotEmpty) {
        await _db.customUpdate(
          'UPDATE documents SET source = ? WHERE document_id = ?',
          variables: [
            Variable.withString(issuingAuthority.trim()),
            Variable.withString(documentId),
          ],
        );
      }

      // ربط الملف القانوني (إن وُجد)
      if (linkedMatterId != null && linkedMatterId.trim().isNotEmpty) {
        await _db.customUpdate(
          "DELETE FROM document_links WHERE document_id = ? AND entity_type = 'matter' AND relationship_type = 'primary_matter'",
          variables: [Variable.withString(documentId)],
        );
        await _db.customInsert(
          "INSERT OR IGNORE INTO document_links(document_id, entity_type, entity_id, relationship_type) "
          "VALUES (?, 'matter', ?, 'primary_matter')",
          variables: [
            Variable.withString(documentId),
            Variable.withString(linkedMatterId.trim()),
          ],
        );
      }

      // ربط القضية (إن وُجدت)
      if (linkedCaseId != null && linkedCaseId.trim().isNotEmpty) {
        await _db.customUpdate(
          "DELETE FROM document_links WHERE document_id = ? AND entity_type = 'court_case' AND relationship_type = 'primary_case'",
          variables: [Variable.withString(documentId)],
        );
        await _db.customInsert(
          "INSERT OR IGNORE INTO document_links(document_id, entity_type, entity_id, relationship_type) "
          "VALUES (?, 'court_case', ?, 'primary_case')",
          variables: [
            Variable.withString(documentId),
            Variable.withString(linkedCaseId.trim()),
          ],
        );
      }

      // مزامنة الوسوم (tags)
      if (tags != null) {
        await _db.customUpdate(
          'DELETE FROM document_tags WHERE document_id = ?',
          variables: [Variable.withString(documentId)],
        );
        for (final rawTag in tags) {
          final cleanTag = rawTag.trim();
          if (cleanTag.isEmpty) continue;
          final existingTag = await _db
              .customSelect(
                'SELECT tag_id FROM tags WHERE name = ?',
                variables: [Variable.withString(cleanTag)],
              )
              .getSingleOrNull();
          final tagId = existingTag?.read<String>('tag_id') ?? newUuidV4();
          if (existingTag == null) {
            await _db.customInsert(
              'INSERT INTO tags(tag_id, name, created_at) VALUES (?,?,?)',
              variables: [
                Variable.withString(tagId),
                Variable.withString(cleanTag),
                Variable.withString(now),
              ],
            );
          }
          await _db.customInsert(
            'INSERT OR IGNORE INTO document_tags(document_id, tag_id) VALUES (?,?)',
            variables: [
              Variable.withString(documentId),
              Variable.withString(tagId),
            ],
          );
        }
      }

      await _db.logAudit(
        action: 'document.card_save',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        reason: '${primaryCategory.code}/${archiveStatus.code}',
      );
    });

    return getDocumentCard(documentId);
  }

  /// استرجاع بطاقة المستند الكاملة بحقولها الـ 15.
  Future<DocumentFileCard> getDocumentCard(String documentId) async {
    final row = await _db
        .customSelect(
          'SELECT d.document_id, d.original_name, d.safe_name, d.mime_type, '
          'd.size_bytes, d.sha256, d.source, d.imported_at, '
          'm.primary_category, m.sub_category, m.description, m.received_date, '
          'm.issuing_authority, m.holder_name, m.doc_number, m.notes, m.archive_status '
          'FROM documents d '
          'LEFT JOIN document_archive_metadata m ON m.document_id = d.document_id '
          'WHERE d.document_id = ? AND d.deleted_at IS NULL',
          variables: [Variable.withString(documentId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('المستند غير موجود.');
    }
    return _hydrateCard(row.data);
  }

  Future<DocumentFileCard> _hydrateCard(Map<String, Object?> d) async {
    final docId = d['document_id']! as String;

    final matterRow = await _db
        .customSelect(
          "SELECT entity_id FROM document_links "
          "WHERE document_id = ? AND entity_type = 'matter' LIMIT 1",
          variables: [Variable.withString(docId)],
        )
        .getSingleOrNull();
    final caseRow = await _db
        .customSelect(
          "SELECT entity_id FROM document_links "
          "WHERE document_id = ? AND entity_type = 'court_case' LIMIT 1",
          variables: [Variable.withString(docId)],
        )
        .getSingleOrNull();
    final tagRows = await _db
        .customSelect(
          'SELECT t.name FROM document_tags dt JOIN tags t ON t.tag_id = dt.tag_id '
          'WHERE dt.document_id = ? ORDER BY t.name ASC',
          variables: [Variable.withString(docId)],
        )
        .get();

    return DocumentFileCard(
      documentId: docId,
      documentName: d['original_name']! as String,
      safeName: d['safe_name']! as String,
      primaryCategory: DocumentPrimaryCategory.fromCode(
        (d['primary_category'] as String?) ?? 'government',
      ),
      subCategory: d['sub_category'] as String?,
      description: d['description'] as String?,
      createdAtUtc: d['imported_at']! as String,
      receivedDate: d['received_date'] as String?,
      issuingAuthority: (d['issuing_authority'] as String?) ?? (d['source'] as String?),
      holderName: d['holder_name'] as String?,
      linkedMatterId: matterRow?.read<String>('entity_id'),
      linkedCaseId: caseRow?.read<String>('entity_id'),
      docNumber: d['doc_number'] as String?,
      mimeType: d['mime_type']! as String,
      sizeBytes: d['size_bytes']! as int,
      tags: tagRows.map((r) => r.read<String>('name')).toList(),
      notes: d['notes'] as String?,
      archiveStatus: DocumentArchiveStatus.fromCode(
        d['archive_status'] as String?,
      ),
      sha256: d['sha256']! as String,
    );
  }

  /// استعراض وتصفية بطاقات المستندات داخل الخزينة النشطة.
  Future<List<DocumentFileCard>> listDocumentCards({
    DocumentPrimaryCategory? primaryCategory,
    DocumentArchiveStatus? archiveStatus,
    String? tag,
    String? searchText,
  }) async {
    final clauses = <String>['d.deleted_at IS NULL'];
    final vars = <Variable<Object>>[];

    if (primaryCategory != null) {
      clauses.add('m.primary_category = ?');
      vars.add(Variable.withString(primaryCategory.code));
    }
    if (archiveStatus != null) {
      clauses.add("COALESCE(m.archive_status, 'active') = ?");
      vars.add(Variable.withString(archiveStatus.code));
    }
    if (searchText != null && searchText.trim().isNotEmpty) {
      final like = '%${searchText.trim()}%';
      clauses.add(
        '(d.original_name LIKE ? OR m.description LIKE ? OR m.doc_number LIKE ? OR m.holder_name LIKE ?)',
      );
      vars.addAll([
        Variable.withString(like),
        Variable.withString(like),
        Variable.withString(like),
        Variable.withString(like),
      ]);
    }
    if (tag != null && tag.trim().isNotEmpty) {
      clauses.add(
        'EXISTS (SELECT 1 FROM document_tags dt JOIN tags t ON t.tag_id = dt.tag_id '
        'WHERE dt.document_id = d.document_id AND t.name = ?)',
      );
      vars.add(Variable.withString(tag.trim()));
    }

    final rows = await _db
        .customSelect(
          'SELECT d.document_id, d.original_name, d.safe_name, d.mime_type, '
          'd.size_bytes, d.sha256, d.source, d.imported_at, '
          'm.primary_category, m.sub_category, m.description, m.received_date, '
          'm.issuing_authority, m.holder_name, m.doc_number, m.notes, m.archive_status '
          'FROM documents d '
          'LEFT JOIN document_archive_metadata m ON m.document_id = d.document_id '
          'WHERE ${clauses.join(' AND ')} '
          "ORDER BY CASE COALESCE(m.archive_status, 'active') WHEN 'pinned' THEN 0 ELSE 1 END, d.imported_at DESC",
          variables: vars,
        )
        .get();

    final result = <DocumentFileCard>[];
    for (final r in rows) {
      result.add(await _hydrateCard(r.data));
    }
    return result;
  }

  /// تحديث حالة الأرشفة (نشط / مثبَّت / مؤرشف) دون حذف الملف.
  Future<void> setArchiveStatus(
    String documentId,
    DocumentArchiveStatus status,
  ) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      final now = nowUtcIso();
      await _db.customInsert(
        'INSERT INTO document_archive_metadata(document_id, primary_category, archive_status, is_original, updated_at) '
        "VALUES (?, 'government', ?, 1, ?) "
        'ON CONFLICT(document_id) DO UPDATE SET archive_status = excluded.archive_status, updated_at = excluded.updated_at',
        variables: [
          Variable.withString(documentId),
          Variable.withString(status.code),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'document.archive_status.${status.code}',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
      );
    });
  }
}
