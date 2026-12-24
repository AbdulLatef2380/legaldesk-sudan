import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/document_archive_categories.dart';

/// مستودع الأرشيف الرقمي الشامل للمستندات والأوراق المدنية والحكومية (5.1).
/// يتيح تصنيف المستندات ضمن الفئات الـ 11 التشغيلية وتخزين البيانات الوصفية الغنية
/// والبحث المتعدد المعايير ومتابعة انتهاء صلاحية الوثائق دون إنترنت.
class DocumentArchiveRepository {
  DocumentArchiveRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  Future<DocumentArchiveMetadata> upsertMetadata({
    required String documentId,
    required DocumentPrimaryCategory primaryCategory,
    String? subCategory,
    String? docNumber,
    String? issuingAuthority,
    String? holderName,
    String? issuedDate,
    String? expiryDate,
    String? propertyRef,
    String? letterSubject,
    int? amountMinor,
    String? currencyCode,
    String? courtRef,
    String? caseNumberRef,
    String? senderOrRecipient,
    String? extraFieldsJson,
    bool isOriginal = true,
    String? notes,
  }) async {
    _guard.require(AppPermission.documentImport);
    final exists = await _db
        .customSelect(
          'SELECT document_id FROM documents WHERE document_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(documentId)],
        )
        .getSingleOrNull();
    if (exists == null) {
      throw const NotFoundError('المستند غير موجود في الأرشيف.');
    }

    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO document_archive_metadata('
        'document_id, primary_category, sub_category, doc_number, issuing_authority, '
        'holder_name, issued_date, expiry_date, property_ref, letter_subject, '
        'amount_minor, currency_code, court_ref, case_number_ref, sender_or_recipient, '
        'extra_fields_json, is_original, notes, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) '
        'ON CONFLICT(document_id) DO UPDATE SET '
        'primary_category = excluded.primary_category, '
        'sub_category = excluded.sub_category, '
        'doc_number = excluded.doc_number, '
        'issuing_authority = excluded.issuing_authority, '
        'holder_name = excluded.holder_name, '
        'issued_date = excluded.issued_date, '
        'expiry_date = excluded.expiry_date, '
        'property_ref = excluded.property_ref, '
        'letter_subject = excluded.letter_subject, '
        'amount_minor = excluded.amount_minor, '
        'currency_code = excluded.currency_code, '
        'court_ref = excluded.court_ref, '
        'case_number_ref = excluded.case_number_ref, '
        'sender_or_recipient = excluded.sender_or_recipient, '
        'extra_fields_json = excluded.extra_fields_json, '
        'is_original = excluded.is_original, '
        'notes = excluded.notes, '
        'updated_at = excluded.updated_at',
        variables: [
          Variable.withString(documentId),
          Variable.withString(primaryCategory.code),
          Variable<String>(subCategory?.trim()),
          Variable<String>(docNumber?.trim()),
          Variable<String>(issuingAuthority?.trim()),
          Variable<String>(holderName?.trim()),
          Variable<String>(issuedDate?.trim()),
          Variable<String>(expiryDate?.trim()),
          Variable<String>(propertyRef?.trim()),
          Variable<String>(letterSubject?.trim()),
          Variable<int>(amountMinor),
          Variable<String>(currencyCode?.trim().toUpperCase()),
          Variable<String>(courtRef?.trim()),
          Variable<String>(caseNumberRef?.trim()),
          Variable<String>(senderOrRecipient?.trim()),
          Variable<String>(extraFieldsJson),
          Variable.withInt(isOriginal ? 1 : 0),
          Variable<String>(notes?.trim()),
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

      await _db.logAudit(
        action: 'document.archive_classify',
        entityType: 'document',
        entityId: documentId,
        actorId: actorId,
        reason: primaryCategory.code,
      );
    });

    final meta = await getMetadata(documentId);
    return meta!;
  }

  Future<DocumentArchiveMetadata?> getMetadata(String documentId) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM document_archive_metadata WHERE document_id = ?',
          variables: [Variable.withString(documentId)],
        )
        .getSingleOrNull();
    return row == null ? null : DocumentArchiveMetadata.fromRow(row.data);
  }

  Future<List<DocumentArchiveSearchEntry>> searchArchive({
    DocumentPrimaryCategory? primaryCategory,
    String? subCategory,
    String? docNumber,
    String? holderName,
    String? issuingAuthority,
    bool? onlyOriginals,
    String? expiringBeforeDate,
  }) async {
    final clauses = <String>['d.deleted_at IS NULL', _db.documentScope('d')];
    final vars = <Variable<Object>>[];

    if (primaryCategory != null) {
      clauses.add('m.primary_category = ?');
      vars.add(Variable.withString(primaryCategory.code));
    }
    if (subCategory != null && subCategory.trim().isNotEmpty) {
      clauses.add('m.sub_category LIKE ?');
      vars.add(Variable.withString('%${subCategory.trim()}%'));
    }
    if (docNumber != null && docNumber.trim().isNotEmpty) {
      clauses.add('m.doc_number = ?');
      vars.add(Variable.withString(docNumber.trim()));
    }
    if (holderName != null && holderName.trim().isNotEmpty) {
      clauses.add('m.holder_name LIKE ?');
      vars.add(Variable.withString('%${holderName.trim()}%'));
    }
    if (issuingAuthority != null && issuingAuthority.trim().isNotEmpty) {
      clauses.add('m.issuing_authority LIKE ?');
      vars.add(Variable.withString('%${issuingAuthority.trim()}%'));
    }
    if (onlyOriginals == true) {
      clauses.add('m.is_original = 1');
    }
    if (expiringBeforeDate != null && expiringBeforeDate.trim().isNotEmpty) {
      clauses.add('m.expiry_date IS NOT NULL AND m.expiry_date <= ?');
      vars.add(Variable.withString(expiringBeforeDate.trim()));
    }

    final rows = await _db
        .customSelect(
          'SELECT d.document_id, d.original_name, d.safe_name, d.mime_type, '
          'd.sha256, d.imported_at, m.* '
          'FROM document_archive_metadata m '
          'JOIN documents d ON d.document_id = m.document_id '
          'WHERE ${clauses.join(' AND ')} '
          'ORDER BY d.imported_at DESC',
          variables: vars,
        )
        .get();

    return rows.map((r) {
      final d = r.data;
      return DocumentArchiveSearchEntry(
        documentId: d['document_id']! as String,
        originalName: d['original_name']! as String,
        safeName: d['safe_name']! as String,
        mimeType: d['mime_type']! as String,
        sha256: d['sha256']! as String,
        importedAt: d['imported_at']! as String,
        metadata: DocumentArchiveMetadata.fromRow(d),
      );
    }).toList();
  }

  Future<Map<DocumentPrimaryCategory, int>> categoryCounts() async {
    final rows = await _db
        .customSelect(
          'SELECT m.primary_category, COUNT(*) AS c '
          'FROM document_archive_metadata m '
          'JOIN documents d ON d.document_id = m.document_id '
          "WHERE d.deleted_at IS NULL AND ${_db.documentScope('d')} "
          'GROUP BY m.primary_category',
        )
        .get();
    final result = <DocumentPrimaryCategory, int>{
      for (final cat in DocumentPrimaryCategory.values) cat: 0,
    };
    for (final r in rows) {
      final cat =
          DocumentPrimaryCategory.fromCode(r.read<String>('primary_category'));
      result[cat] = r.read<int>('c');
    }
    return result;
  }

  Future<List<DocumentArchiveSearchEntry>> listExpiringDocuments({
    required String beforeDateUtc,
  }) =>
      searchArchive(expiringBeforeDate: beforeDateUtc);

  static String _csvEscape(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  Future<String> exportArchiveIndexCsv({
    DocumentPrimaryCategory? primaryCategory,
  }) async {
    final items = await searchArchive(primaryCategory: primaryCategory);
    final buf = StringBuffer()
      ..writeln(
        'document_id,primary_category,sub_category,doc_number,holder_name,issuing_authority,issued_date,expiry_date,is_original,sha256',
      );
    for (final e in items) {
      final m = e.metadata;
      buf.writeln(
        '${_csvEscape(e.documentId)},${_csvEscape(m.primaryCategory.labelAr)},'
        '${_csvEscape(m.subCategory ?? '')},${_csvEscape(m.docNumber ?? '')},'
        '${_csvEscape(m.holderName ?? '')},${_csvEscape(m.issuingAuthority ?? '')},'
        '${_csvEscape(m.issuedDate ?? '')},${_csvEscape(m.expiryDate ?? '')},'
        '${m.isOriginal ? 'original' : 'copy'},${_csvEscape(e.sha256)}',
      );
    }
    return buf.toString().trimRight();
  }
}
