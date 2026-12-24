import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/export/document_exporters.dart';
import 'package:legaldesk/core/export/office_import.dart';
import 'package:legaldesk/core/export/pdf_unicode_writer.dart';
import 'package:legaldesk/core/export/rich_markup.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';

void main() {
  setUpAll(() => PdfFont.instance =
      PdfFont(File('assets/fonts/DejaVuSans.ttf').readAsBytesSync()));

  test('RichMarkup parses, ignores unmatched markers and toggles', () {
    expect(RichMarkup.segments('أ **ب** ج'),
        [('أ ', 0), ('ب', RichMarkup.bold), (' ج', 0)]);
    expect(RichMarkup.plain('C++ فقط'), 'C++ فقط');
    final (on, from, to) = RichMarkup.toggle('abc', 1, 2, '**');
    expect(on, 'a**b**c');
    expect(RichMarkup.toggle(on, from, to, '**').$1, 'abc');
  });

  test('DOCX export can be imported back with tables and bold', () {
    const ast = DocumentAst(title: 'ع', blocks: [
      DocumentBlock(kind: BlockKind.paragraph, text: 'نص **مهم** هنا'),
      DocumentBlock(kind: BlockKind.table, rows: [
        ['أ', 'ب'],
      ]),
    ]);
    final docx = DocumentExporters.exportAstToDocxBytes(ast);
    final back = OfficeImporter.import('x.docx', docx).ast;
    expect(back.blocks.map((b) => b.text), contains('نص **مهم** هنا'));
    expect(back.blocks.singleWhere((b) => b.kind == BlockKind.table).rows, [
      ['أ', 'ب'],
    ]);
  });

  test('XLSX and CSV import as tables', () {
    const ast = DocumentAst(title: 'ج', blocks: [
      DocumentBlock(kind: BlockKind.table, rows: [
        ['البند', '500'],
      ]),
    ]);
    final xlsx = DocumentExporters.exportAstToXlsxBytes(ast);
    final csv = DocumentExporters.exportAstToCsvBytes(ast);
    for (final (name, bytes) in [('a.xlsx', xlsx), ('a.csv', csv)]) {
      expect(OfficeImporter.import(name, bytes).ast.blocks.single.rows, [
        ['البند', '500'],
      ]);
    }
  });

  test('jpegInfo reads frame size and rejects other bytes', () {
    final header = Uint8List.fromList(
        [0xFF, 0xD8, 0xFF, 0xC0, 0, 17, 8, 0, 20, 0, 30, 3]);
    expect(UnicodePdfWriter.jpegInfo(header), (30, 20, 3));
    expect(UnicodePdfWriter.jpegInfo(Uint8List(12)), isNull);
  });
}
