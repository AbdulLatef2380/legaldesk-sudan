import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../domain/document_classification.dart';

/// مستودع تصنيف الوثائق المستقل فوق حقلي `documents.classification` و`documents.source`
/// وجدول `document_links` — لا يغيّر أبداً `court_cases.domain_code` عند تصنيف الوثيقة
/// أو ربط وثيقة حكومية بقضية مدنية أو جنائية أو غيرها.
class DocumentClassificationRepository {
  DocumentClassificationRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<void> classifyDocument({
    required String documentId,
    required DocumentClassification classification,
    String? issuingSource,
  }) async {
    _guard.require(AppPermission.documentImport);
    final exists = await _db
        .customSelect(
          'SELECT document_id FROM documents WHERE document_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(documentId)],
        )
        .getSingleOrNull();
    if (exists == null) {
      throw const NotFoundError('الوثيقة غير موجودة.');
    }

    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE documents SET classification = ?, source = COALESCE(?, source) '
        'WHERE document_id = ?',
        variables: [
          Variable.withString(classification.code),
          Variable<String>(issuingSource?.trim()),
          Variable.withString(documentId),
        ],
      );
      await _db.logAudit(
        action: 'document.classify.${classification.code}',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
      );
    });
  }

  Future<void> linkDocumentToCase({
    required String documentId,
    required String caseId,
    DocumentLinkRole role = DocumentLinkRole.evidence,
  }) async {
    _guard.require(AppPermission.documentImport);
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT OR IGNORE INTO document_links(document_id, entity_type, entity_id, relationship_type) '
        'VALUES (?, ?, ?, ?)',
        variables: [
          Variable.withString(documentId),
          Variable.withString('court_case'),
          Variable.withString(caseId),
          Variable.withString(role.code),
        ],
      );
      await _db.logAudit(
        action: 'document.link_case.${role.code}',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
      );
    });
  }

  Future<List<ClassifiedDocumentView>> listByClassification({
    DocumentClassification? classification,
  }) async {
    final clauses = <String>['deleted_at IS NULL'];
    final vars = <Variable<Object>>[];
    if (classification != null) {
      clauses.add('classification = ?');
      vars.add(Variable.withString(classification.code));
    }

    final rows = await _db
        .customSelect(
          'SELECT document_id, safe_name, classification, source, imported_at '
          'FROM documents WHERE ${clauses.join(' AND ')} ORDER BY imported_at DESC',
          variables: vars,
        )
        .get();

    return rows
        .map(
          (r) => ClassifiedDocumentView(
            documentId: r.read<String>('document_id'),
            safeName: r.read<String>('safe_name'),
            classification: DocumentClassification.fromCode(
              r.read<String>('classification'),
            ),
            source: r.data['source'] as String?,
            importedAt: r.read<String>('imported_at'),
          ),
        )
        .toList();
  }
}
