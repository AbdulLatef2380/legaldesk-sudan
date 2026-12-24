import 'dart:io';
import 'package:legaldesk/core/export/pdf_unicode_writer.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/export/document_exporters.dart';
import 'package:legaldesk/core/export/document_format_router.dart';
import 'package:legaldesk/core/export/print_preview_builder.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';

void main() {
  setUpAll(() => PdfFont.instance =
      PdfFont(File('assets/fonts/DejaVuSans.ttf').readAsBytesSync()));

  DocumentAst samplePetition() => const DocumentAst(
        title: 'صحيفة دعوى تجارية',
        direction: 'rtl',
        locale: 'ar',
        header: 'محكمة الخرطوم الجزئية',
        footer: 'نسخة مسودة — LegalDesk Sudan',
        pageSetup: PageSetup(
          margins: PageMargins(topPt: 60, rightPt: 54, bottomPt: 60, leftPt: 54),
          showPageNumbers: true,
          pageNumberPrefix: 'صفحة ',
        ),
        blocks: [
          DocumentBlock(
            kind: BlockKind.heading,
            text: 'موضوع الدعوى:',
            level: 1,
            align: TextAlignMode.right,
            style: TextStyleSpec(
              fontFamily: 'Traditional Arabic',
              fontSizePt: 14,
              bold: true,
              underline: true,
            ),
          ),
          DocumentBlock(
            kind: BlockKind.paragraph,
            text: 'تعاقد المدعي مع المدعى عليها بموجب عقد توريد مؤرخ.',
            align: TextAlignMode.justify,
            style: TextStyleSpec(
              fontFamily: 'Traditional Arabic',
              fontSizePt: 14,
              colorHex: '#111111',
            ),
          ),
          DocumentBlock(
            kind: BlockKind.paragraph,
            text: 'Reference Clause: Section 5(1).',
            direction: 'ltr',
            align: TextAlignMode.left,
            style: TextStyleSpec(fontFamily: 'Arial', fontSizePt: 12),
          ),
          DocumentBlock(
            kind: BlockKind.numberedList,
            items: ['إلزام المدعى عليها بالسداد', 'الرسوم والأتعاب'],
            align: TextAlignMode.justify,
          ),
          DocumentBlock(
            kind: BlockKind.table,
            rows: [
              ['البند', 'المبلغ'],
              ['أصل المطالبة', '500000'],
            ],
          ),
          DocumentBlock(
            kind: BlockKind.pageBreak,
          ),
          DocumentBlock(
            kind: BlockKind.signature,
            caption: 'توقيع المحامي المصرح',
            isAuthorizedSignature: true,
            align: TextAlignMode.left,
          ),
        ],
      );

  test('DocumentAst v2 round-trips formatting, alignment, margins & page breaks', () {
    final ast = samplePetition();
    final roundTrip = DocumentAst.fromJsonString(ast.toJsonString());
    expect(roundTrip.title, ast.title);
    expect(roundTrip.pageSetup.margins.topPt, 60);
    expect(roundTrip.blocks[1].align, TextAlignMode.justify);
    expect(roundTrip.blocks[2].direction, 'ltr');
    expect(roundTrip.blocks.last.isAuthorizedSignature, isTrue);
  });

  test('DocumentAst stays backward compatible with v1 JSON payloads', () {
    const v1Json = '{"v":1,"title":"قديم","direction":"rtl","blocks":[{"kind":"paragraph","text":"فقرة"}]}';
    final ast = DocumentAst.fromJsonString(v1Json);
    expect(ast.title, 'قديم');
    expect(ast.blocks.single.align, TextAlignMode.right);
    expect(ast.blocks.single.style.fontFamily, 'Traditional Arabic');
  });

  test('DocumentExporters produces valid PDF, DOCX, TXT, RTF, CSV, XLSX & pass-through', () {
    final ast = samplePetition();

    final pdf = DocumentFormatRouter.exportAst(ast, DocumentExportFormat.pdf);
    expect(utf8.decode(pdf.sublist(0, 8)), '%PDF-1.5');

    final docx = DocumentFormatRouter.exportAst(ast, DocumentExportFormat.docx);
    expect(docx.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]); // ZIP magic

    final txt = utf8.decode(DocumentFormatRouter.exportAst(ast, DocumentExportFormat.txt));
    expect(txt, contains('1- إلزام المدعى عليها بالسداد'));

    final rtf = utf8.decode(DocumentFormatRouter.exportAst(ast, DocumentExportFormat.rtf));
    expect(rtf, contains(r'{\rtf1'));
    expect(rtf, contains(r'\rtlpar'));
    expect(rtf, contains(r'\qj'));

    final csvBytes = DocumentFormatRouter.exportAst(ast, DocumentExportFormat.csv);
    final csv = utf8.decode(csvBytes);
    expect(csvBytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    expect(csv, contains('أصل المطالبة,500000'));

    final xlsx = DocumentFormatRouter.exportAst(ast, DocumentExportFormat.xlsx);
    expect(xlsx.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]); // ZIP magic

    final original = [0xDE, 0xAD, 0xBE, 0xEF];
    expect(DocumentExporters.passThroughOriginal(original), original);
  });

  test('DocumentFormatRouter separates import/archive/preview/edit/export & preserves unknown formats', () {
    final custom = DocumentFormatRouter.profileFor('evidence.rawbin');
    expect(custom.canImport, isTrue);
    expect(custom.canArchive, isTrue);
    expect(custom.canEditInternally, isFalse);
    expect(custom.passThroughOnly, isTrue);
    expect(custom.supportedExports, [DocumentExportFormat.original]);

    final draft = DocumentFormatRouter.profileFor('memo.legaldraft');
    expect(draft.canEditInternally, isTrue);
    expect(draft.supportedExports, contains(DocumentExportFormat.docx));
    expect(draft.supportedExports, contains(DocumentExportFormat.xlsx));
  });

  test('PrintPreviewBuilder paginates with pageBreak, headers, footers & page numbers', () {
    final preview = PrintPreviewBuilder.build(samplePetition());
    expect(preview.pages.length, 2);
    expect(preview.pages[0].pageNumberLabel, 'صفحة 1 / 2');
    expect(preview.pages[1].pageNumberLabel, 'صفحة 2 / 2');
    expect(preview.pages[0].header, 'محكمة الخرطوم الجزئية');
  });
}
