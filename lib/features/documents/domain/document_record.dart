/// سجل المستند الأصلي غير القابل للاستبدال (Immutable Original - FR-014).
class DocumentRecord {
  const DocumentRecord({
    required this.documentId,
    required this.originalName,
    required this.safeName,
    required this.mimeType,
    required this.sizeBytes,
    required this.sha256,
    required this.encryptedObjectId,
    this.classification = 'general',
    this.source,
    required this.importedAt,
    required this.createdBy,
    this.deletedAt,
  });

  final String documentId;
  final String originalName;
  final String safeName;
  final String mimeType;
  final int sizeBytes;
  final String sha256;
  final String encryptedObjectId;
  final String classification;
  final String? source;
  final String importedAt;
  final String createdBy;
  final String? deletedAt;

  static DocumentRecord fromRow(Map<String, Object?> r) => DocumentRecord(
        documentId: r['document_id']! as String,
        originalName: r['original_name']! as String,
        safeName: r['safe_name']! as String,
        mimeType: r['mime_type']! as String,
        sizeBytes: r['size_bytes']! as int,
        sha256: r['sha256']! as String,
        encryptedObjectId: r['encrypted_object_id']! as String,
        classification: (r['classification'] as String?) ?? 'general',
        source: r['source'] as String?,
        importedAt: r['imported_at']! as String,
        createdBy: r['created_by']! as String,
        deletedAt: r['deleted_at'] as String?,
      );
}
