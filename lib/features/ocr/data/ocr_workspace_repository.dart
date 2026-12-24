import 'dart:typed_data';
import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../../../core/export/document_format_router.dart';
import '../domain/ocr_document_models.dart';

/// مستودع مساحة عمل OCR (6.3):
/// - يعرض النص المستخرج مقسَّماً إلى فقرات ومربوطاً بالمستند الأصلي.
/// - يسمح بتصحيح الأخطاء وتحرير النص مع **الإبقاء على النص الخام `extracted_text` دون مسح**.
/// - يدعم نسخ النص وتصديره إلى DOCX أو PDF أو TXT.
class OcrWorkspaceRepository {
  OcrWorkspaceRepository(
    this._db,
    this._guard, {
    this.actorId = 'local',
  });

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  OcrTextDocument _fromRow(Map<String, Object?> r) {
    final raw = (r['extracted_text'] as String?) ?? '';
    final corrected = r['corrected_text'] as String?;
    final effective =
        (corrected != null && corrected.trim().isNotEmpty) ? corrected : raw;
    return OcrTextDocument(
      textId: r['text_id']! as String,
      sourceDocumentId: r['document_id']! as String,
      sourceVersionId: r['version_id'] as String?,
      pageNo: (r['page_no'] as int?) ?? 1,
      languageCode: (r['language'] as String?) ?? 'ara',
      detectedLanguage: OcrTextProcessor.detectLanguage(effective),
      rawText: raw,
      correctedText: corrected,
      engine: (r['engine'] as String?) ?? 'unknown',
      engineVersion: (r['engine_version'] as String?) ?? 'unknown',
      confidence: (r['confidence'] as num?)?.toDouble(),
      reviewStatus: (r['review_status'] as String?) ?? 'ocr_unreviewed',
      createdAt: (r['created_at'] as String?) ?? '',
      reviewedBy: r['reviewed_by'] as String?,
      reviewedAt: r['reviewed_at'] as String?,
      paragraphs: OcrTextProcessor.splitIntoParagraphs(effective),
    );
  }

  /// استرجاع سجل OCR واحد مع فقراته ولغته المكتشفة.
  Future<OcrTextDocument> getOcrDocument(String textId) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM document_text WHERE text_id = ?',
          variables: [Variable.withString(textId)],
        )
        .getSingleOrNull();
    if (row == null) throw const NotFoundError('النص المستخرج غير موجود.');
    return _fromRow(row.data);
  }

  /// استعراض جميع نصوص OCR المرتبطة بمستند أصلي.
  Future<List<OcrTextDocument>> listOcrForDocument(String documentId) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM document_text WHERE document_id = ? ORDER BY page_no ASC, created_at DESC',
          variables: [Variable.withString(documentId)],
        )
        .get();
    return rows.map((r) => _fromRow(r.data)).toList();
  }

  /// حفظ النص المصحَّح والمحرَّر مع إبقاء `extracted_text` الخام محفوظاً كما هو.
  Future<OcrTextDocument> saveCorrectedText({
    required String textId,
    required String correctedText,
  }) async {
    _guard.require(AppPermission.documentImport);
    final clean = correctedText.trim();
    if (clean.isEmpty) {
      throw const ValidationError('النص المصحح لا يمكن أن يكون فارغاً.');
    }
    final now = nowUtcIso();
    await _db.transaction(() async {
      final exists = await _db
          .customSelect(
            'SELECT text_id FROM document_text WHERE text_id = ?',
            variables: [Variable.withString(textId)],
          )
          .getSingleOrNull();
      if (exists == null) {
        throw const NotFoundError('النص المستخرج غير موجود.');
      }

      await _db.customUpdate(
        'UPDATE document_text SET corrected_text = ?, review_status = ?, reviewed_by = ?, reviewed_at = ? '
        'WHERE text_id = ?',
        variables: [
          Variable.withString(clean),
          Variable.withString('reviewed_corrected'),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(textId),
        ],
      );
      await _db.logAudit(
        action: 'ocr.correct_text',
        entityType: 'document_text',
        entityId: textId,
        actorId: actorId,
      );
    });
    return getOcrDocument(textId);
  }

  /// تصدير النص المستخرج (المصحح إن وُجد) إلى DOCX أو PDF أو TXT.
  Future<Uint8List> exportOcrText({
    required String textId,
    required DocumentExportFormat format,
    String? title,
  }) async {
    _guard.require(AppPermission.documentExport);
    if (format != DocumentExportFormat.docx &&
        format != DocumentExportFormat.pdf &&
        format != DocumentExportFormat.txt) {
      throw const ValidationError(
        'تصدير OCR يدعم صيغ DOCX وPDF وTXT فقط.',
      );
    }
    final doc = await getOcrDocument(textId);
    final ast = OcrTextProcessor.toDocumentAst(doc, title: title);
    final bytes = DocumentFormatRouter.exportAst(ast, format);
    await _db.logAudit(
      action: 'ocr.export.${format.extension}',
      entityType: 'document_text',
      entityId: textId,
      actorId: actorId,
    );
    return bytes;
  }
}
