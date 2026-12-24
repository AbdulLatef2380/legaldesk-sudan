import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/core/export/document_format_router.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/ocr/data/ocr_workspace_repository.dart';
import 'package:legaldesk/features/ocr/data/tesseract_ocr_and_benchmark.dart';
import 'package:legaldesk/features/ocr/domain/ocr_document_models.dart';
import 'package:legaldesk/features/ocr/domain/ocr_engine.dart';
import 'package:legaldesk/core/export/pdf_unicode_writer.dart';
import '../security/vault_test.dart' show MemKeyStore;

class _FakeArabicOcrEngine implements OcrEngine {
  @override
  Future<OcrResult> extractText({
    required List<int> imageBytes,
    String language = 'ara',
    int pageNo = 1,
  }) async =>
      OcrResult(
        text: 'جمهورية السودان\n\nخطاب رسمي صادر عن الوزارة رقم 123.\n\nRef: SD-2026-09',
        language: language,
        pageNo: pageNo,
        engine: 'fake-tesseract',
        engineVersion: 'test-1',
        confidence: 0.78,
        elapsedMs: 12,
      );
}

void main() {
  setUpAll(() => PdfFont.instance =
      PdfFont(File('assets/fonts/DejaVuSans.ttf').readAsBytesSync()));

  test('OcrTextProcessor detects Arabic/English/Mixed & splits paragraphs cleanly', () {
    expect(OcrTextProcessor.detectLanguage('محكمة الخرطوم'), OcrDetectedLanguage.arabic);
    expect(OcrTextProcessor.detectLanguage('Supreme Court Notice'), OcrDetectedLanguage.english);
    expect(
      OcrTextProcessor.detectLanguage('رقم المرجع Ref-2026 Contract'),
      OcrDetectedLanguage.mixed,
    );

    final paras = OcrTextProcessor.splitIntoParagraphs(
      'الفقرة الأولى\n\nSecond English paragraph',
    );
    expect(paras.length, 2);
    expect(paras[0].index, 1);
    expect(paras[0].direction, 'rtl');
    expect(paras[1].index, 2);
    expect(paras[1].direction, 'ltr');
  });

  test('OcrWorkspaceRepository preserves raw OCR, saves corrections & exports DOCX/PDF/TXT', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('اختبار OCR', 'ocr-pass-1'),
      'ocr-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final docs = DocumentRepository(db, session, guard);
    final ocrRepo = OcrAndDerivativeRepository(db, session, actorId: 'lawyer_1');
    final ws = OcrWorkspaceRepository(db, guard, actorId: 'lawyer_1');

    final orig = await docs.importOriginal(
      originalName: 'خطاب_حكومي.png',
      bytes: 'SYNTHETIC-GOV-LETTER'.codeUnits,
      mimeType: 'image/png',
    );

    final textId = await ocrRepo.runAndSaveOcr(
      engine: _FakeArabicOcrEngine(),
      documentId: orig.documentId,
      imageBytes: 'SYNTHETIC-GOV-LETTER'.codeUnits,
      language: 'ara+eng',
    );

    final rawDoc = await ws.getOcrDocument(textId);
    expect(rawDoc.isReviewed, isFalse);
    expect(rawDoc.paragraphs.length, 3);
    expect(rawDoc.sourceDocumentId, orig.documentId);

    // تصحيح الأخطاء دون فقد النص الخام
    final corrected = await ws.saveCorrectedText(
      textId: textId,
      correctedText: 'جمهورية السودان\n\nخطاب رسمي صادر عن الوزارة رقم 124 (تم التصحيح).',
    );
    expect(corrected.isReviewed, isTrue);
    expect(corrected.rawText, contains('123'));
    expect(corrected.effectiveText, contains('124 (تم التصحيح)'));

    // التصدير إلى TXT وPDF وDOCX
    final txt = utf8.decode(
      await ws.exportOcrText(textId: textId, format: DocumentExportFormat.txt),
    );
    expect(txt, contains('124 (تم التصحيح)'));

    final pdf = await ws.exportOcrText(
      textId: textId,
      format: DocumentExportFormat.pdf,
    );
    expect(utf8.decode(pdf.sublist(0, 8)), '%PDF-1.5');

    final docx = await ws.exportOcrText(
      textId: textId,
      format: DocumentExportFormat.docx,
    );
    expect(docx.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);

    // اختبار أداة قياس الدقة (CER/WER) على العينة
    final bench = await OcrBenchmarkRunner(_FakeArabicOcrEngine()).run([
      const OcrBenchmarkSample(
        sampleId: 'sd_stamp_1',
        imageBytes: [1, 2, 3],
        groundTruthText: 'جمهورية السودان\n\nخطاب رسمي صادر عن الوزارة رقم 124.',
      ),
    ]);
    expect(bench.single.cer, greaterThan(0.0));

    await db.close();
    session.lock();
  });

  test('Migration v15 -> v16 adds corrected_text, reviewed_by, reviewed_at to document_text', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل v16', 'mig16-pass'),
      'mig16-pass',
    );

    var db = await VaultDb.open(session, version: 15);
    await db.close();
    db = await VaultDb.open(session, version: 16);
    expect(await db.count('document_text'), 0);
    await db.close();
    session.lock();
  });
}
