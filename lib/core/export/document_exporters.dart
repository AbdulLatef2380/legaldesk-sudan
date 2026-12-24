import 'dart:convert';
import 'dart:typed_data';
import '../../features/document_editor/domain/document_ast.dart';
import '../security/app_error.dart';
import 'pdf_unicode_writer.dart';

/// مصدر نقي بـ Dart بصفر تبعيات خارجية يدعم الصيغ:
/// PDF، DOCX، TXT، RTF، XLSX، CSV، بالإضافة إلى تمرير الملفات الأصلية كما هي.
class DocumentExporters {
  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _rtfEscape(String s) {
    final buf = StringBuffer();
    for (final code in s.runes) {
      if (code == 0x5c) {
        buf.write(r'\\');
      } else if (code == 0x7b) {
        buf.write(r'\{');
      } else if (code == 0x7d) {
        buf.write(r'\}');
      } else if (code == 0x0a) {
        buf.write(r'\line ');
      } else if (code >= 0x20 && code <= 0x7e) {
        buf.writeCharCode(code);
      } else {
        // RTF signed 16-bit unicode escape
        final signed = code > 32767 ? code - 65536 : code;
        buf.write('\\u$signed?');
      }
    }
    return buf.toString();
  }

  static String _csvCell(String s) {
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  static String _docxJc(TextAlignMode align) => switch (align) {
        TextAlignMode.right => 'right',
        TextAlignMode.left => 'left',
        TextAlignMode.center => 'center',
        TextAlignMode.justify => 'both',
      };

  static String _rtfAlign(TextAlignMode align) => switch (align) {
        TextAlignMode.right => r'\qr',
        TextAlignMode.left => r'\ql',
        TextAlignMode.center => r'\qc',
        TextAlignMode.justify => r'\qj',
      };

  /// تمرير أي ملف بامتداد غير مدعوم بتحرير داخلي كما هو دون تغيير البايتات الأصلية.
  static Uint8List passThroughOriginal(List<int> originalBytes) =>
      Uint8List.fromList(originalBytes);

  /// 1) تصدير DocumentAst إلى نص بسيط TXT بترميز UTF-8.
  static Uint8List exportAstToTxtBytes(DocumentAst ast) =>
      Uint8List.fromList(utf8.encode(ast.toPlainText()));

  /// 2) تصدير DocumentAst إلى RTF منسق يدعم العربية RTL/LTR والمحاذاة والخطوط والجداول.
  static Uint8List exportAstToRtfBytes(DocumentAst ast) {
    final buf = StringBuffer();
    buf.write(r'{\rtf1\ansi\deff0{\fonttbl{\f0\fswiss Traditional Arabic;}{\f1\fswiss Arial;}}');
    final m = ast.pageSetup.margins;
    final topTwips = (m.topPt * 20).round();
    final rightTwips = (m.rightPt * 20).round();
    final bottomTwips = (m.bottomPt * 20).round();
    final leftTwips = (m.leftPt * 20).round();
    buf.write('\\margt$topTwips\\margr$rightTwips\\margb$bottomTwips\\margl$leftTwips ');

    void writePara(
      String text, {
      required String dir,
      TextAlignMode align = TextAlignMode.right,
      TextStyleSpec style = const TextStyleSpec(),
    }) {
      final dirCmd = dir.toLowerCase() == 'rtl' ? r'\rtlpar' : r'\ltrpar';
      final halfPts = (style.fontSizePt * 2).round();
      final bOpen = style.bold ? r'\b ' : '';
      final bClose = style.bold ? r'\b0 ' : '';
      final iOpen = style.italic ? r'\i ' : '';
      final iClose = style.italic ? r'\i0 ' : '';
      final uOpen = style.underline ? r'\ul ' : '';
      final uClose = style.underline ? r'\ulnone ' : '';
      buf.write(
        '\\pard$dirCmd${_rtfAlign(align)}\\fs$halfPts '
        '$bOpen$iOpen$uOpen${_rtfEscape(text)}$uClose$iClose$bClose\\par\n',
      );
    }

    if (ast.header != null && ast.header!.isNotEmpty) {
      writePara(ast.header!, dir: ast.direction, align: TextAlignMode.center);
    }
    if (ast.title.isNotEmpty) {
      writePara(
        ast.title,
        dir: ast.direction,
        align: TextAlignMode.center,
        style: const TextStyleSpec(fontSizePt: 16, bold: true),
      );
    }
    for (final b in ast.blocks) {
      switch (b.kind) {
        case BlockKind.heading:
          writePara(
            b.text,
            dir: b.direction,
            align: b.align,
            style: TextStyleSpec(
              fontFamily: b.style.fontFamily,
              fontSizePt: b.style.fontSizePt,
              bold: true,
              underline: b.style.underline,
            ),
          );
        case BlockKind.paragraph:
          writePara(b.text, dir: b.direction, align: b.align, style: b.style);
        case BlockKind.bulletList:
          for (final item in b.items) {
            writePara('• $item', dir: b.direction, align: b.align, style: b.style);
          }
        case BlockKind.numberedList:
          for (var i = 0; i < b.items.length; i++) {
            writePara('${i + 1}- ${b.items[i]}',
                dir: b.direction, align: b.align, style: b.style);
          }
        case BlockKind.table:
          for (final r in b.rows) {
            buf.write(r'\trowd ');
            for (var i = 0; i < r.length; i++) {
              buf.write('\\cellx${(i + 1) * 2800} ');
            }
            for (final c in r) {
              buf.write('${_rtfEscape(c)}\\cell ');
            }
            buf.write('\\row\n');
          }
        case BlockKind.image:
          writePara('[صورة: ${b.caption ?? b.assetRef ?? ''}]',
              dir: b.direction, align: TextAlignMode.center);
        case BlockKind.signature:
          writePara(
              '[توقيع${b.isAuthorizedSignature ? ' مصرح' : ''}: ${b.caption ?? b.text}]',
              dir: b.direction,
              align: b.align);
        case BlockKind.pageBreak:
          buf.write('\\page\n');
      }
    }
    if (ast.footer != null && ast.footer!.isNotEmpty) {
      writePara(ast.footer!, dir: ast.direction, align: TextAlignMode.center);
    }
    buf.write('}');
    return Uint8List.fromList(utf8.encode(buf.toString()));
  }

  /// 3) تصدير الجداول (أو بنية المستند) إلى CSV متوافق مع Excel عبر UTF-8 BOM.
  static Uint8List exportAstToCsvBytes(DocumentAst ast) {
    final buf = StringBuffer('\uFEFF');
    final tables = ast.blocks.where((b) => b.kind == BlockKind.table).toList();
    if (tables.isNotEmpty) {
      for (var t = 0; t < tables.length; t++) {
        if (t > 0) buf.writeln();
        for (final row in tables[t].rows) {
          buf.writeln(row.map(_csvCell).join(','));
        }
      }
    } else {
      buf.writeln('kind,direction,text');
      for (final b in ast.blocks) {
        buf.writeln(
          '${_csvCell(b.kind.name)},${_csvCell(b.direction)},${_csvCell(b.text.isNotEmpty ? b.text : b.items.join(' | '))}',
        );
      }
    }
    return Uint8List.fromList(utf8.encode(buf.toString()));
  }

  /// 4) تصدير الجداول إلى XLSX (OOXML ZIP قياسي مع اتجاه ورقة RTL).
  static Uint8List exportAstToXlsxBytes(DocumentAst ast) {
    final rows = <List<String>>[];
    final tables = ast.blocks.where((b) => b.kind == BlockKind.table).toList();
    if (tables.isNotEmpty) {
      for (var t = 0; t < tables.length; t++) {
        if (t > 0) rows.add(['']);
        rows.addAll(tables[t].rows);
      }
    } else {
      rows.add(['النوع', 'الاتجاه', 'النص']);
      for (final b in ast.blocks) {
        rows.add([
          b.kind.name,
          b.direction,
          b.text.isNotEmpty ? b.text : b.items.join(' | '),
        ]);
      }
    }

    String colName(int idx) {
      var n = idx + 1;
      final out = StringBuffer();
      while (n > 0) {
        n--;
        out.writeCharCode(65 + (n % 26));
        n ~/= 26;
      }
      return out.toString().split('').reversed.join();
    }

    final sheetData = StringBuffer();
    for (var r = 0; r < rows.length; r++) {
      sheetData.write('<row r="${r + 1}">');
      for (var c = 0; c < rows[r].length; c++) {
        final ref = '${colName(c)}${r + 1}';
        sheetData.write(
          '<c r="$ref" t="inlineStr"><is><t>${_xmlEscape(rows[r][c])}</t></is></c>',
        );
      }
      sheetData.write('</row>');
    }

    final rtlAttr = ast.direction.toLowerCase() == 'rtl' ? ' rightToLeft="1"' : '';
    final sheetXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetViews><sheetView workbookViewId="0"$rtlAttr/></sheetViews>'
        '<sheetData>$sheetData</sheetData></worksheet>';

    const workbookXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="البيانات" sheetId="1" r:id="rId1"/></sheets></workbook>';

    const wbRelsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>';

    const contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>';

    const relsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';

    return _buildStoredZip({
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(relsXml),
      'xl/workbook.xml': utf8.encode(workbookXml),
      'xl/_rels/workbook.xml.rels': utf8.encode(wbRelsXml),
      'xl/worksheets/sheet1.xml': utf8.encode(sheetXml),
    });
  }

  /// 5) تصدير DocumentAst إلى PDF بخط Unicode مضمَّن وتشكيل عربي.
  static Uint8List exportAstToPdfBytes(DocumentAst ast, {PdfFont? font}) {
    final f = font ?? PdfFont.instance;
    if (f == null) {
      throw const ValidationError('خط تصدير PDF غير محمَّل.');
    }
    final rtl = ast.direction.toLowerCase() == 'rtl';
    final w = UnicodePdfWriter(f, ast.pageSetup)..newPage();
    void center(String? t, {double size = 12, bool bold = false}) {
      if (t != null && t.isNotEmpty) {
        w.paragraph(t, size: size, bold: bold, rtl: rtl, align: TextAlignMode.center);
      }
    }

    center(ast.header, size: 10);
    center(ast.title, size: 16, bold: true);
    for (final b in ast.blocks) {
      final blockRtl = b.direction.toLowerCase() == 'rtl';
      void para(String t, {bool bold = false}) => w.paragraph(t,
          size: b.style.fontSizePt.toDouble(),
          align: b.align,
          rtl: blockRtl,
          bold: bold || b.style.bold,
          underline: b.style.underline);
      switch (b.kind) {
        case BlockKind.heading:
          para(b.text, bold: true);
        case BlockKind.paragraph:
          para(b.text);
        case BlockKind.bulletList:
          for (final item in b.items) {
            para('• $item');
          }
        case BlockKind.numberedList:
          for (var i = 0; i < b.items.length; i++) {
            para('${i + 1}- ${b.items[i]}');
          }
        case BlockKind.table:
          w.table(b.rows, rtl: blockRtl);
        case BlockKind.image:
          center('[صورة: ${b.caption ?? b.assetRef ?? ''}]');
        case BlockKind.signature:
          para('[توقيع${b.isAuthorizedSignature ? ' مصرح' : ''}: ${b.caption ?? b.text}]');
        case BlockKind.pageBreak:
          w.newPage();
      }
    }
    // التذييل في نهاية المستند (لا يتكرر في كل صفحة).
    center(ast.footer, size: 10);
    return w.build();
  }

  /// 6) تصدير DocumentAst إلى ملف DOCX (OOXML ZIP) يدعم العربية RTL/LTR
  /// والمحاذاة (يمين/يسار/وسط/ضبط كلي) والخطوط والأحجام والألوان والهوامش.
  static Uint8List exportAstToDocxBytes(DocumentAst ast) {
    final bodyXml = StringBuffer();

    void addPara(
      String text, {
      required String dir,
      TextAlignMode align = TextAlignMode.right,
      TextStyleSpec style = const TextStyleSpec(),
    }) {
      final isRtl = dir.toLowerCase() == 'rtl';
      final bidiTag = isRtl ? '<w:bidi/>' : '';
      final rtlRunTag = isRtl ? '<w:rtl/>' : '';
      final boldTag = style.bold ? '<w:b/>' : '';
      final italicTag = style.italic ? '<w:i/>' : '';
      final uTag = style.underline ? '<w:u w:val="single"/>' : '';
      final colorHex = style.colorHex.replaceAll('#', '');
      final colorTag =
          colorHex.length == 6 ? '<w:color w:val="$colorHex"/>' : '';
      final halfPts = (style.fontSizePt * 2).round();
      final font = _xmlEscape(style.fontFamily);
      final pPr = '<w:pPr>$bidiTag<w:jc w:val="${_docxJc(align)}"/></w:pPr>';
      final rPr =
          '<w:rPr>$rtlRunTag<w:rFonts w:ascii="$font" w:hAnsi="$font" w:cs="$font"/>'
          '$boldTag$italicTag$uTag$colorTag<w:sz w:val="$halfPts"/><w:szCs w:val="$halfPts"/></w:rPr>';
      bodyXml.write(
        '<w:p>$pPr<w:r>$rPr<w:t xml:space="preserve">${_xmlEscape(text)}</w:t></w:r></w:p>',
      );
    }

    if (ast.title.isNotEmpty) {
      addPara(
        ast.title,
        dir: ast.direction,
        align: TextAlignMode.center,
        style: const TextStyleSpec(fontSizePt: 16, bold: true),
      );
    }
    for (final b in ast.blocks) {
      switch (b.kind) {
        case BlockKind.heading:
          addPara(
            b.text,
            dir: b.direction,
            align: b.align,
            style: TextStyleSpec(
              fontFamily: b.style.fontFamily,
              fontSizePt: b.style.fontSizePt,
              colorHex: b.style.colorHex,
              bold: true,
              underline: b.style.underline,
            ),
          );
        case BlockKind.paragraph:
          addPara(b.text, dir: b.direction, align: b.align, style: b.style);
        case BlockKind.bulletList:
          for (final item in b.items) {
            addPara('• $item', dir: b.direction, align: b.align, style: b.style);
          }
        case BlockKind.numberedList:
          for (var i = 0; i < b.items.length; i++) {
            addPara('${i + 1}- ${b.items[i]}',
                dir: b.direction, align: b.align, style: b.style);
          }
        case BlockKind.table:
          for (final r in b.rows) {
            addPara(r.join(' | '), dir: b.direction, align: b.align, style: b.style);
          }
        case BlockKind.image:
          addPara('[صورة: ${b.caption ?? b.assetRef ?? ''}]',
              dir: b.direction, align: TextAlignMode.center);
        case BlockKind.signature:
          addPara(
            '[توقيع${b.isAuthorizedSignature ? ' مصرح' : ''}: ${b.caption ?? b.text}]',
            dir: b.direction,
            align: b.align,
            style: b.style,
          );
        case BlockKind.pageBreak:
          bodyXml.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      }
    }

    final m = ast.pageSetup.margins;
    final sectPr =
        '<w:sectPr><w:pgSz w:w="${(ast.pageSetup.pageWidthPt * 20).round()}" w:h="${(ast.pageSetup.pageHeightPt * 20).round()}"/>'
        '<w:pgMar w:top="${(m.topPt * 20).round()}" w:right="${(m.rightPt * 20).round()}" '
        'w:bottom="${(m.bottomPt * 20).round()}" w:left="${(m.leftPt * 20).round()}"/></w:sectPr>';

    final documentXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>$bodyXml$sectPr</w:body></w:document>';

    const contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '</Types>';

    const relsXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
        'Target="word/document.xml"/>'
        '</Relationships>';

    return _buildStoredZip({
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(relsXml),
      'word/document.xml': utf8.encode(documentXml),
    });
  }

  /// منشئ ZIP (Store / method 0) متوافق مع Word و Excel و LibreOffice دون تبعيات خارجية.
  static Uint8List _buildStoredZip(Map<String, List<int>> entries) {
    final local = BytesBuilder(copy: false);
    final central = BytesBuilder(copy: false);
    var offset = 0;

    void u16(BytesBuilder b, int v) => b.add([v & 0xff, (v >> 8) & 0xff]);
    void u32(BytesBuilder b, int v) => b.add([
          v & 0xff,
          (v >> 8) & 0xff,
          (v >> 16) & 0xff,
          (v >> 24) & 0xff,
        ]);

    for (final e in entries.entries) {
      final nameBytes = utf8.encode(e.key);
      final data = e.value;
      final crc = _crc32(data);

      u32(local, 0x04034b50);
      u16(local, 20);
      u16(local, 0);
      u16(local, 0); // store
      u16(local, 0);
      u16(local, 0);
      u32(local, crc);
      u32(local, data.length);
      u32(local, data.length);
      u16(local, nameBytes.length);
      u16(local, 0);
      local.add(nameBytes);
      local.add(data);

      u32(central, 0x02014b50);
      u16(central, 20);
      u16(central, 20);
      u16(central, 0);
      u16(central, 0);
      u16(central, 0);
      u16(central, 0);
      u32(central, crc);
      u32(central, data.length);
      u32(central, data.length);
      u16(central, nameBytes.length);
      u16(central, 0);
      u16(central, 0);
      u16(central, 0);
      u16(central, 0);
      u32(central, 0);
      u32(central, offset);
      central.add(nameBytes);

      offset = local.length;
    }

    final cdBytes = central.toBytes();
    final cdOffset = local.length;
    local.add(cdBytes);

    u32(local, 0x06054b50);
    u16(local, 0);
    u16(local, 0);
    u16(local, entries.length);
    u16(local, entries.length);
    u32(local, cdBytes.length);
    u32(local, cdOffset);
    u16(local, 0);
    return local.toBytes();
  }

  static int _crc32(List<int> bytes) {
    var crc = 0xffffffff;
    for (final b in bytes) {
      crc ^= b;
      for (var i = 0; i < 8; i++) {
        if ((crc & 1) != 0) {
          crc = (crc >> 1) ^ 0xedb88320;
        } else {
          crc >>= 1;
        }
      }
    }
    return crc ^ 0xffffffff;
  }
}
