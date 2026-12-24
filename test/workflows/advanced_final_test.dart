import 'package:legaldesk/core/export/pdf_unicode_writer.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/streaming_backup.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/core/export/document_exporters.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';
import 'package:legaldesk/features/ocr/data/tesseract_ocr_and_benchmark.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  setUpAll(() => PdfFont.instance =
      PdfFont(File('assets/fonts/DejaVuSans.ttf').readAsBytesSync()));

  test('OCR CER/WER benchmark math', () {
    expect(OcrBenchmarkRunner.computeCer('محكمة', 'محكمة'), 0.0);
    expect(OcrBenchmarkRunner.computeCer('abcd', 'abxd'), closeTo(0.25, 0.001));
    expect(OcrBenchmarkRunner.computeWer('واحد اثنان ثلاثة', 'واحد اثنان أربعة'),
        closeTo(1 / 3, 0.001));
  });

  test('Binary PDF 1.4 and RTL DOCX exporters produce valid headers', () {
    const ast = DocumentAst(
      title: 'مذكرة تجريبية',
      direction: 'rtl',
      blocks: [
        DocumentBlock(kind: BlockKind.paragraph, text: 'فقرة عربية تجريبية'),
      ],
    );
    final pdf = DocumentExporters.exportAstToPdfBytes(ast);
    final pdfText = utf8.decode(pdf, allowMalformed: true);
    expect(pdfText.startsWith('%PDF-1.5'), isTrue);
    expect(pdfText.trim().endsWith('%%EOF'), isTrue);

    final docx = DocumentExporters.exportAstToDocxBytes(ast);
    expect(docx[0], 0x50); // P
    expect(docx[1], 0x4b); // K
    expect(docx[2], 0x03);
    expect(docx[3], 0x04);
  });

  test('StreamingBackupService encrypts and restores chunks without plaintext leak', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());

    final idA = await service.create('Source', 'password-a');
    final idB = await service.create('Target', 'password-b');
    final sA = await service.unlock(idA, 'password-a');
    final sB = await service.unlock(idB, 'password-b');
    final dbA = await VaultDb.open(sA);

    await sA.put('file_1', 'SYNTHETIC-STREAM-SECRET-1'.codeUnits);
    await sA.put('file_2', 'SYNTHETIC-STREAM-SECRET-2'.codeUnits);

    final outFile = File('${dir.path}/backup.ldbc');
    final written = await StreamingBackupService.writeStreamingBackup(
      session: sA,
      db: dbA,
      outputFile: outFile,
      backupPass: 'stream-pass-123',
    );
    expect(written, 2);

    final rawBackup = await outFile.readAsString();
    expect(rawBackup, isNot(contains('SYNTHETIC-STREAM-SECRET-1')));
    expect(rawBackup, isNot(contains('SYNTHETIC-STREAM-SECRET-2')));

    final restored = await StreamingBackupService.verifyAndRestoreFiles(
      backupFile: outFile,
      backupPass: 'stream-pass-123',
      targetSession: sB,
    );
    expect(restored, 2);
    expect(await sB.get('file_1'), 'SYNTHETIC-STREAM-SECRET-1'.codeUnits);
    expect(await sB.get('file_2'), 'SYNTHETIC-STREAM-SECRET-2'.codeUnits);

    await dbA.close();
    sA.lock();
    sB.lock();
  });
}
