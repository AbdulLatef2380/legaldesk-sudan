import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/export/document_exporters.dart';
import 'package:legaldesk/core/export/pdf_unicode_writer.dart';
import 'package:legaldesk/features/document_editor/domain/document_ast.dart';

void main() {
  test('الصورة الحرة تحفظ موضعها وتُرسم فيه', () {
    // رأس JPEG بأبعاد 32×16 يكفي لحساب التخطيط.
    final jpeg = base64Encode([255, 216, 255, 192, 0, 17, 8, 0, 16, 0, 32, 3, 0, 0]);
    final ast = DocumentAst(title: 't', blocks: [
      DocumentBlock(
          kind: BlockKind.image, imageData: jpeg, widthPt: 100, xPt: 200, yPt: 300),
    ]);
    final read = DocumentAst.fromJsonString(ast.toJsonString());
    expect((read.blocks.single.xPt, read.blocks.single.yPt), (200.0, 300.0));

    var boxes = <PdfBlockBox>[];
    DocumentExporters.exportAstToPdfBytes(read,
        font: PdfFont(File('assets/fonts/DejaVuSans.ttf').readAsBytesSync()),
        onLayout: (b) => boxes = b);
    final box = boxes.single;
    expect(box.left, closeTo(200, 0.01));
    expect(box.top, closeTo(300, 0.01));
    expect(box.width, 100);
    expect(box.bottom - box.top, closeTo(50, 0.01));
  });
}
