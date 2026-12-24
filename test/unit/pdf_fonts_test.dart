import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/export/document_exporters.dart';
import 'package:legaldesk/core/export/pdf_unicode_writer.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';

PdfFont load(String name) =>
    PdfFont(File('assets/fonts/$name.ttf').readAsBytesSync());

void main() {
  test('خط الفقرة المختار يُضمَّن في PDF', () {
    PdfFont.families['NotoNaskhArabic'] = load('NotoNaskhArabic-Regular');
    addTearDown(PdfFont.families.clear);
    final pdf = DocumentExporters.exportAstToPdfBytes(
      const DocumentAst(title: 't', blocks: [
        DocumentBlock(
            kind: BlockKind.paragraph,
            text: 'العدالة',
            style: TextStyleSpec(fontFamily: 'NotoNaskhArabic')),
      ]),
      font: load('DejaVuSans'),
    );
    expect(latin1.decode(pdf), contains('/BaseFont /LegalFont1'));
  });
}
