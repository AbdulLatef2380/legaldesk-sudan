import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../domain/image_annotation_models.dart';

/// مستودع النسخ المشتقة للصور (6.2):
/// - يحافظ على **الأصل المصور دون أي تعديل أو كتابة فوقه** باعتباره مستنداً رسمياً أصلياً.
/// - يُنشئ كل نسخة عمل (`working_copy`) أو نسخة مشروحة (`annotated_copy`) كسجل مستقل
///   في `document_versions` مع سلسلة العمليات والملاحظات في `change_note` وأثر كامل في `audit_events`.
class ImageDerivativeRepository {
  ImageDerivativeRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  /// حفظ نسخة مشتقة جديدة (نسخة عمل محسَّنة أو نسخة مشروحة) دون تعديل صف `documents` الأصلي.
  Future<ImageDerivativeRecord> createDerivativeVersion({
    required String sourceDocumentId,
    required ImageDerivativeKind derivativeKind,
    required String derivativeSha256,
    required String derivativeEncryptedObjectId,
    List<String> operationsApplied = const [],
    List<ImageAnnotation> annotations = const [],
    String? parentVersionId,
    String? note,
  }) async {
    _guard.require(AppPermission.documentImport);

    final versionId = newUuidV4();
    final now = nowUtcIso();
    final record = ImageDerivativeRecord(
      versionId: versionId,
      sourceDocumentId: sourceDocumentId,
      derivativeKind: derivativeKind,
      sha256: derivativeSha256,
      operationsApplied: operationsApplied,
      annotations: annotations,
      createdAt: now,
      parentVersionId: parentVersionId,
      note: note,
    );

    await _db.transaction(() async {
      final doc = await _db
          .customSelect(
            'SELECT document_id, encrypted_object_id FROM documents WHERE document_id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(sourceDocumentId)],
          )
          .getSingleOrNull();
      if (doc == null) {
        throw const NotFoundError('المستند الأصلي غير موجود.');
      }

      // ضمان عدم استخدام معرّف كائن الأصل للكتابة فوقه.
      if (derivativeEncryptedObjectId == doc.read<String>('encrypted_object_id')) {
        throw const ValidationError(
          'لا يُسمح بالكتابة فوق الأصل المصور؛ يجب حفظ النسخة المشتقة بمعرّف كائن مستقل.',
        );
      }

      await _db.customInsert(
        'INSERT INTO document_versions('
        'version_id, document_id, parent_version_id, version_kind, sha256, encrypted_object_id, change_note, created_at'
        ') VALUES (?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(versionId),
          Variable.withString(sourceDocumentId),
          Variable<String>(parentVersionId),
          Variable.withString(derivativeKind.code),
          Variable.withString(derivativeSha256),
          Variable.withString(derivativeEncryptedObjectId),
          Variable.withString(record.encodeMetadataJson()),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'image.derivative_create.${derivativeKind.code}',
        entityType: 'document',
        entityId: sourceDocumentId,
        actorId: actorId,
        afterHash: derivativeSha256,
        reason: 'ops=${operationsApplied.length};annotations=${annotations.length}',
      );
    });

    return record;
  }

  /// قراءة نسخة مشتقة بعد التحقق من بصمتها.
  Future<List<int>> readVerifiedVersion(
      VaultSession session, String versionId) async {
    _guard.require(AppPermission.documentView);
    final row = await _db.customSelect(
      'SELECT encrypted_object_id, sha256 FROM document_versions WHERE version_id = ?',
      variables: [Variable.withString(versionId)],
    ).getSingleOrNull();
    if (row == null) throw const NotFoundError('النسخة غير موجودة.');
    final bytes = await session.get(row.read<String>('encrypted_object_id'));
    if (await sha256Hex(bytes) != row.read<String>('sha256')) {
      throw const IntegrityError('بصمة النسخة لا تطابق السجل المحفوظ.');
    }
    return bytes;
  }

  /// استعراض سلسلة النسخ المشتقة لمستند مصوّر مع بقاء الأصل منفصلاً ومحمياً.
  Future<List<ImageDerivativeRecord>> listDerivatives(
    String sourceDocumentId,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM document_versions WHERE document_id = ? ORDER BY created_at DESC',
          variables: [Variable.withString(sourceDocumentId)],
        )
        .get();

    final out = <ImageDerivativeRecord>[];
    for (final r in rows) {
      final rawNote = r.readNullable<String>('change_note') ?? '{}';
      Map<String, dynamic> meta = {};
      try {
        final decoded = jsonDecode(rawNote);
        if (decoded is Map<String, dynamic>) meta = decoded;
      } catch (_) {}

      final ops = ((meta['operations'] as List<dynamic>?) ?? const [])
          .map((e) => '$e')
          .toList();
      final anns = ((meta['annotations'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ImageAnnotation.fromJson)
          .toList();

      out.add(
        ImageDerivativeRecord(
          versionId: r.read<String>('version_id'),
          sourceDocumentId: sourceDocumentId,
          derivativeKind: ImageDerivativeKind.fromCode(
            r.read<String>('version_kind'),
          ),
          sha256: r.read<String>('sha256'),
          operationsApplied: ops,
          annotations: anns,
          createdAt: r.read<String>('created_at'),
          parentVersionId: r.readNullable<String>('parent_version_id'),
          note: meta['note'] as String?,
        ),
      );
    }
    return out;
  }
}
