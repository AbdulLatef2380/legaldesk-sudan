import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/document_record.dart';

/// مستودع المستندات: يحفظ الأصل مشفراً مع بصمة SHA-256 ولا يكتب فوقه أبداً (FR-011, FR-014).
class DocumentRepository {
  DocumentRepository(
    this._db,
    this._session,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final VaultSession _session;
  final PermissionGuard _guard;
  final String actorId;

  String _sanitizeName(String raw) => raw
      .replaceAll(RegExp(r'[^\w\u0600-\u06FF.\- ]'), '_')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');

  Future<DocumentRecord> importOriginal({
    required String originalName,
    required List<int> bytes,
    String mimeType = 'application/octet-stream',
    String classification = 'general',
    String? source,
    String? linkEntityType,
    String? linkEntityId,
  }) async {
    _guard.require(AppPermission.documentImport);
    if (originalName.trim().isEmpty) {
      throw const ValidationError('اسم المستند مطلوب.');
    }
    final documentId = newUuidV4();
    final objectId = newObjectId('doc');
    final digest = await sha256Hex(bytes);
    final safeName = _sanitizeName(originalName);
    final now = nowUtcIso();

    // نحفظ الملف المشفر ذرياً قبل تسجيله في قاعدة البيانات.
    await _session.put(objectId, bytes);
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO documents(document_id, original_name, safe_name, mime_type, size_bytes, '
        'sha256, encrypted_object_id, classification, source, imported_at, created_by) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(documentId),
          Variable.withString(originalName.trim()),
          Variable.withString(safeName),
          Variable.withString(mimeType),
          Variable.withInt(bytes.length),
          Variable.withString(digest),
          Variable.withString(objectId),
          Variable.withString(classification),
          Variable<String>(source?.trim()),
          Variable.withString(now),
          Variable.withString(actorId),
        ],
      );
      if (linkEntityType != null && linkEntityId != null) {
        await _db.customInsert(
          'INSERT INTO document_links(document_id, entity_type, entity_id, relationship_type) '
          'VALUES (?,?,?,?)',
          variables: [
            Variable.withString(documentId),
            Variable.withString(linkEntityType),
            Variable.withString(linkEntityId),
            Variable.withString('attachment'),
          ],
        );
      }
      await _db.logAudit(
        action: 'document.import',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        afterHash: digest,
      );
    });

    return DocumentRecord(
      documentId: documentId,
      originalName: originalName.trim(),
      safeName: safeName,
      mimeType: mimeType,
      sizeBytes: bytes.length,
      sha256: digest,
      encryptedObjectId: objectId,
      classification: classification,
      source: source?.trim(),
      importedAt: now,
      createdBy: actorId,
    );
  }

  /// قراءة الأصل مع فحص سلامة SHA-256 قبل إرجاعه.
  Future<List<int>> readVerifiedOriginal(String documentId) async {
    _guard.require(AppPermission.documentView);
    final row = await _db
        .customSelect(
          'SELECT encrypted_object_id, sha256 FROM documents WHERE document_id = ?',
          variables: [Variable.withString(documentId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('المستند غير موجود.');
    final objectId = row.read<String>('encrypted_object_id');
    final expected = row.read<String>('sha256');
    final bytes = await _session.get(objectId);
    final actual = await sha256Hex(bytes);
    if (actual != expected) {
      throw const IntegrityError('بصمة المستند الأصلي لا تطابق السجل المحفوظ.');
    }
    return bytes;
  }

  /// صفحة من المستندات، والفلترة داخل SQL.
  Future<List<DocumentRecord>> page(
      {String? folderId, bool archived = false, required int limit}) async {
    final filter = folderId != null
        ? "document_id IN (SELECT entity_id FROM folder_items WHERE folder_id = ? AND entity_type = 'document')"
        : "document_id ${archived ? '' : 'NOT '}IN (SELECT document_id FROM document_archive_metadata WHERE archive_status = 'archived')";
    final rows = await _db.customSelect(
      "SELECT * FROM documents WHERE deleted_at IS NULL AND classification != 'signature' "
      'AND $filter '
      'AND ${_db.documentScope('documents')} '
      'ORDER BY imported_at DESC LIMIT ?',
      variables: [
        if (folderId != null) Variable.withString(folderId),
        Variable.withInt(limit),
      ],
    ).get();
    return rows.map((r) => DocumentRecord.fromRow(r.data)).toList();
  }

  Future<List<DocumentRecord>> list() async => (await _db
          .customSelect(
            "SELECT * FROM documents WHERE deleted_at IS NULL AND classification != 'signature' AND ${_db.documentScope('documents')} ORDER BY imported_at DESC",
          )
          .get())
      .map((r) => DocumentRecord.fromRow(r.data))
      .toList();
}
