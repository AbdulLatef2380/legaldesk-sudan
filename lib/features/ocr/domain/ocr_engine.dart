import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';

/// نتيجة OCR محلي بلا إنترنت — كل نص مستخرج يوسم بأنه غير مراجع.
class OcrResult {
  const OcrResult({
    required this.text,
    required this.language,
    this.pageNo = 1,
    required this.engine,
    required this.engineVersion,
    this.confidence,
    this.elapsedMs = 0,
  });

  final String text;
  final String language; // ara | eng | ara+eng
  final int pageNo;
  final String engine;
  final String engineVersion;
  final double? confidence; // 0.0..1.0
  final int elapsedMs;
}

/// واجهة محرك OCR قابلة للاستبدال (مثلاً Tesseract محلياً دون أي API).
abstract class OcrEngine {
  Future<OcrResult> extractText({
    required List<int> imageBytes,
    String language = 'ara',
    int pageNo = 1,
  });
}

/// مستودع OCR والنسخ المشتقة: لا يمس الأصل أبداً (FR-014, FR-017, FR-018).
class OcrAndDerivativeRepository {
  OcrAndDerivativeRepository(this._db, this._session, {this.actorId = 'local'});

  final VaultDb _db;
  final VaultSession _session;
  final String actorId;

  /// تشغيل OCR محلي وحفظ الناتج مرتبطاً بالمستند مع وسم ocr_unreviewed.
  Future<String> runAndSaveOcr({
    required OcrEngine engine,
    required String documentId,
    required List<int> imageBytes,
    String language = 'ara',
    int pageNo = 1,
    String? versionId,
  }) async {
    final result = await engine.extractText(
      imageBytes: imageBytes,
      language: language,
      pageNo: pageNo,
    );
    final textId = newUuidV4();
    final now = nowUtcIso();
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO document_text(text_id, document_id, version_id, page_no, language, '
        'extracted_text, engine, engine_version, confidence, review_status, created_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(textId),
          Variable.withString(documentId),
          Variable<String>(versionId),
          Variable.withInt(result.pageNo),
          Variable.withString(result.language),
          Variable.withString(result.text),
          Variable.withString(result.engine),
          Variable.withString(result.engineVersion),
          Variable<double>(result.confidence),
          Variable.withString('ocr_unreviewed'),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'ocr.extract',
        entityType: 'document_text',
        entityId: textId,
        actorId: actorId,
      );
    });
    return textId;
  }

  /// إنشاء نسخة مشتقة (قص/تدوير/تحسين/تعليق) دون تعديل الأصل.
  Future<String> saveDerivative({
    required String documentId,
    required List<int> derivativeBytes,
    required String versionKind, // crop | rotate | enhanced | annotated | export
    String? parentVersionId,
    String? changeNote,
  }) async {
    if (versionKind.trim().isEmpty) {
      throw const ValidationError('نوع النسخة المشتقة مطلوب.');
    }
    final versionId = newUuidV4();
    final objectId = newObjectId('drv');
    final digest = await sha256Hex(derivativeBytes);
    final now = nowUtcIso();

    await _session.put(objectId, derivativeBytes);
    await _db.transaction(() async {
      await _db.customInsert(
        'INSERT INTO document_versions(version_id, document_id, parent_version_id, '
        'version_kind, sha256, encrypted_object_id, change_note, created_at) '
        'VALUES (?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(versionId),
          Variable.withString(documentId),
          Variable<String>(parentVersionId),
          Variable.withString(versionKind.trim()),
          Variable.withString(digest),
          Variable.withString(objectId),
          Variable<String>(changeNote?.trim()),
          Variable.withString(now),
        ],
      );
      await _db.logAudit(
        action: 'document.derivative_create',
        entityType: 'document_version',
        entityId: versionId,
        actorId: actorId,
        afterHash: digest,
      );
    });
    return versionId;
  }
}
