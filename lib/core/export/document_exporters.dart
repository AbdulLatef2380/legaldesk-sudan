import 'dart:convert';
import 'dart:typed_data';
import '../../features/document_editor/domain/document_ast.dart';
import '../security/app_error.dart';
import 'pdf_unicode_writer.dart';
import 'rich_markup.dart';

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

  static String _csvCell(String source) {
    final s = RichMarkup.plain(source);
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
    final fonts = <String>{
      'Traditional Arabic',
      for (final b in ast.blocks) b.style.fontFamily.replaceAll(RegExp(r'[;{}\\]'), ''),
    }.toList();
    buf.write(r'{\rtf1\ansi\deff0{\fonttbl');
    for (var i = 0; i < fonts.length; i++) {
      buf.write('{\\f$i\\fswiss ${fonts[i]};}');
    }
    buf.write('}');

    String runs(String source) => RichMarkup.segments(source).map((s) {
          final (text, flags) = s;
          var t = _rtfEscape(text);
          if (flags & RichMarkup.bold != 0) t = '{\\b $t}';
          if (flags & RichMarkup.italic != 0) t = '{\\i $t}';
          if (flags & RichMarkup.underline != 0) t = '{\\ul $t}';
          return t;
        }).join();

    void writeImage(DocumentBlock b) {
      final data = base64Decode(b.imageData!);
      final info = UnicodePdfWriter.jpegInfo(data);
      if (info == null) return;
      final (w, h, _) = info;
      final hex = data.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
      buf.write('\\pard\\qc{\\pict\\jpegblip\\picw$w\\pich$h'
          '\\picwgoal${(b.widthPt * 20).round()}'
          '\\pichgoal${(b.widthPt * h / w * 20).round()} $hex}\\par\n');
    }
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
        '\\pard$dirCmd${_rtfAlign(align)}\\f${fonts.indexOf(style.fontFamily).clamp(0, fonts.length - 1)}\\fs$halfPts '
        '$bOpen$iOpen$uOpen${runs(text)}$uClose$iClose$bClose\\par\n',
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
              buf.write('${runs(c)}\\cell ');
            }
            buf.write('\\row\n');
          }
        case BlockKind.image:
          if (b.imageData != null) {
            writeImage(b);
          } else {
            writePara('[صورة: ${b.caption ?? b.assetRef ?? ''}]',
                dir: b.direction, align: TextAlignMode.center);
          }
        case BlockKind.signature:
          if (b.imageData != null) {
            writeImage(b);
            writePara(b.caption ?? b.text, dir: b.direction, align: b.align);
            break;
          }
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
          '<c r="$ref" t="inlineStr"><is><t>${_xmlEscape(RichMarkup.plain(rows[r][c]))}</t></is></c>',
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
  static Uint8List exportAstToPdfBytes(DocumentAst ast,
      {PdfFont? font, void Function(List<PdfBlockBox>)? onLayout}) {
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

    center(ast.title, size: 16, bold: true);
    for (var index = 0; index < ast.blocks.length; index++) {
      final b = ast.blocks[index];
      w.tag = index;
      w.useFamily(b.style.fontFamily);
      final blockRtl = b.direction.toLowerCase() == 'rtl';
      void para(String t, {bool bold = false}) => w.paragraph(t,
          size: b.style.fontSizePt.toDouble(),
          align: b.align,
          rtl: blockRtl,
          bold: bold || b.style.bold,
          underline: b.style.underline,
          italic: b.style.italic,
          color: b.style.colorHex);
      if (b.isPositioned &&
          (b.kind == BlockKind.image || b.kind == BlockKind.signature)) {
        w.image(base64Decode(b.imageData!), b.widthPt,
            at: (b.xPt!, b.yPt!),
            caption: b.kind == BlockKind.signature ? b.caption ?? b.text : b.caption,
            rtl: blockRtl);
        continue;
      }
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
          if (b.imageData != null) {
            w.image(base64Decode(b.imageData!), b.widthPt, align: b.align);
            center(b.caption, size: 10);
          } else {
            center('[صورة: ${b.caption ?? b.assetRef ?? ''}]');
          }
        case BlockKind.signature:
          if (b.imageData != null) {
            w.image(base64Decode(b.imageData!), b.widthPt, align: b.align);
            para(b.caption ?? b.text);
            break;
          }
          para('[توقيع${b.isAuthorizedSignature ? ' مصرح' : ''}: ${b.caption ?? b.text}]');
        case BlockKind.pageBreak:
          w.newPage();
      }
    }
    w.tag = -1;
    w.stampPages(header: ast.header, footer: ast.footer, rtl: rtl);
    onLayout?.call(w.boxes);
    return w.build();
  }

  /// 6) تصدير DocumentAst إلى ملف DOCX (OOXML ZIP) يدعم العربية RTL/LTR
  /// والمحاذاة (يمين/يسار/وسط/ضبط كلي) والخطوط والأحجام والألوان والهوامش.
  static Uint8List exportAstToDocxBytes(DocumentAst ast) {
    final bodyXml = StringBuffer();
    final media = <Uint8List>[];

    void addImage(DocumentBlock b) {
      final data = base64Decode(b.imageData!);
      final info = UnicodePdfWriter.jpegInfo(data);
      if (info == null) return;
      final (pw, ph, _) = info;
      media.add(data);
      final n = media.length;
      final page = ast.pageSetup;
      final content = page.pageWidthPt - page.margins.leftPt - page.margins.rightPt;
      final width = b.widthPt > content ? content : b.widthPt;
      final cx = (width * 12700).round();
      final cy = (width * ph / pw * 12700).round();
      bodyXml.write('<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:drawing>'
          '<wp:inline><wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$n" name="image$n"/>'
          '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
          '<pic:pic><pic:nvPicPr><pic:cNvPr id="$n" name="image$n.jpg"/><pic:cNvPicPr/></pic:nvPicPr>'
          '<pic:blipFill><a:blip r:embed="rIdImg$n"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
          '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
          '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>');
    }

    void addPara(
      String text, {
      required String dir,
      TextAlignMode align = TextAlignMode.right,
      TextStyleSpec style = const TextStyleSpec(),
    }) {
      final isRtl = dir.toLowerCase() == 'rtl';
      final bidiTag = isRtl ? '<w:bidi/>' : '';
      final rtlRunTag = isRtl ? '<w:rtl/>' : '';
      final boldTag = style.bold ? '<w:b/><w:bCs/>' : '';
      final italicTag = style.italic ? '<w:i/><w:iCs/>' : '';
      final uTag = style.underline ? '<w:u w:val="single"/>' : '';
      final colorHex = style.colorHex.replaceAll('#', '');
      final colorTag =
          colorHex.length == 6 ? '<w:color w:val="$colorHex"/>' : '';
      final halfPts = (style.fontSizePt * 2).round();
      final font = _xmlEscape(style.fontFamily);
      // في فقرة bidi يقرأ Word القيمة left على أنها بداية السطر (اليمين).
      var jc = _docxJc(align);
      if (isRtl && jc == 'right') {
        jc = 'left';
      } else if (isRtl && jc == 'left') {
        jc = 'right';
      }
      final pPr = '<w:pPr>$bidiTag<w:jc w:val="$jc"/></w:pPr>';
      final runXml = StringBuffer();
      for (final (segment, flags) in RichMarkup.segments(text)) {
        final b = flags & RichMarkup.bold != 0 ? '<w:b/><w:bCs/>' : boldTag;
        final i = flags & RichMarkup.italic != 0 ? '<w:i/><w:iCs/>' : italicTag;
        final u = flags & RichMarkup.underline != 0 ? '<w:u w:val="single"/>' : uTag;
        final content = segment
            .split('\n')
            .map((l) => '<w:t xml:space="preserve">${_xmlEscape(l)}</w:t>')
            .join('<w:br/>');
        runXml.write('<w:r><w:rPr><w:rFonts w:ascii="$font" w:hAnsi="$font" w:cs="$font"/>'
            '$b$i$colorTag<w:sz w:val="$halfPts"/><w:szCs w:val="$halfPts"/>$u$rtlRunTag</w:rPr>'
            '$content</w:r>');
      }
      bodyXml.write('<w:p>$pPr$runXml</w:p>');
    }

    void addTable(DocumentBlock b) {
      final columns =
          b.rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
      if (columns == 0) return;
      final bidi = b.direction.toLowerCase() == 'rtl' ? '<w:bidiVisual/>' : '';
      const edges = ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'];
      final borders = [
        for (final e in edges) '<w:$e w:val="single" w:sz="4" w:space="0" w:color="000000"/>',
      ].join();
      bodyXml.write('<w:tbl><w:tblPr>$bidi<w:tblW w:w="5000" w:type="pct"/>'
          '<w:tblBorders>$borders</w:tblBorders></w:tblPr>'
          '<w:tblGrid>${'<w:gridCol/>' * columns}</w:tblGrid>');
      for (final row in b.rows) {
        bodyXml.write('<w:tr>');
        for (var i = 0; i < columns; i++) {
          bodyXml.write('<w:tc><w:tcPr><w:tcW w:w="0" w:type="auto"/></w:tcPr>');
          addPara(
            i < row.length ? row[i] : '',
            dir: b.direction,
            align: b.direction.toLowerCase() == 'rtl'
                ? TextAlignMode.right
                : TextAlignMode.left,
            style: b.style,
          );
          bodyXml.write('</w:tc>');
        }
        bodyXml.write('</w:tr>');
      }
      // فقرة فارغة تمنع دمج جدولين متتاليين.
      bodyXml.write('</w:tbl><w:p/>');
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
              italic: b.style.italic,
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
          addTable(b);
        case BlockKind.image:
          if (b.imageData != null) {
            addImage(b);
            if (b.caption != null && b.caption!.isNotEmpty) {
              addPara(b.caption!, dir: b.direction, align: TextAlignMode.center);
            }
          } else {
            addPara('[صورة: ${b.caption ?? b.assetRef ?? ''}]',
                dir: b.direction, align: TextAlignMode.center);
          }
        case BlockKind.signature:
          if (b.imageData != null) {
            addImage(b);
            addPara(b.caption ?? b.text,
                dir: b.direction, align: b.align, style: b.style);
            break;
          }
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

    const wNs = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"';
    const xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
    final rtl = ast.direction.toLowerCase() == 'rtl';
    final bidi = rtl ? '<w:bidi/>' : '';
    final rtlRun = rtl ? '<w:rPr><w:rtl/></w:rPr>' : '';
    String centered(String content) =>
        '<w:p><w:pPr>$bidi<w:jc w:val="center"/></w:pPr>$content</w:p>';
    String run(String t) =>
        '<w:r>$rtlRun<w:t xml:space="preserve">${_xmlEscape(t)}</w:t></w:r>';

    final headerText = ast.header ?? '';
    final footerText = ast.footer ?? '';
    final headerXml =
        '$xmlHead<w:hdr $wNs>${centered(headerText.isEmpty ? '' : run(headerText))}</w:hdr>';
    final numberXml = ast.pageSetup.showPageNumbers
        ? centered('${run(ast.pageSetup.pageNumberPrefix)}'
            '<w:fldSimple w:instr=" PAGE "><w:r><w:t>1</w:t></w:r></w:fldSimple>'
            '${run('/')}'
            '<w:fldSimple w:instr=" NUMPAGES "><w:r><w:t>1</w:t></w:r></w:fldSimple>')
        : '';
    final footerXml = '$xmlHead<w:ftr $wNs>'
        '${centered(footerText.isEmpty ? '' : run(footerText))}$numberXml</w:ftr>';

    final m = ast.pageSetup.margins;
    final sectPr = '<w:sectPr>'
        '<w:headerReference w:type="default" r:id="rIdHeader"/>'
        '<w:footerReference w:type="default" r:id="rIdFooter"/>'
        '<w:pgSz w:w="${(ast.pageSetup.pageWidthPt * 20).round()}" w:h="${(ast.pageSetup.pageHeightPt * 20).round()}"/>'
        '<w:pgMar w:top="${(m.topPt * 20).round()}" w:right="${(m.rightPt * 20).round()}" '
        'w:bottom="${(m.bottomPt * 20).round()}" w:left="${(m.leftPt * 20).round()}" '
        'w:header="${(m.topPt * 8).round()}" w:footer="${(m.bottomPt * 5).round()}" w:gutter="0"/>'
        '</w:sectPr>';

    final documentXml = '$xmlHead<w:document $wNs><w:body>$bodyXml$sectPr</w:body></w:document>';

    const partType = 'application/vnd.openxmlformats-officedocument.wordprocessingml';
    const contentTypesXml = '$xmlHead'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Default Extension="jpg" ContentType="image/jpeg"/>'
        '<Override PartName="/word/document.xml" ContentType="$partType.document.main+xml"/>'
        '<Override PartName="/word/header1.xml" ContentType="$partType.header+xml"/>'
        '<Override PartName="/word/footer1.xml" ContentType="$partType.footer+xml"/>'
        '</Types>';

    const relType = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    const relsOpen =
        '$xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">';
    const relsXml = '$relsOpen'
        '<Relationship Id="rId1" Type="$relType/officeDocument" Target="word/document.xml"/>'
        '</Relationships>';
    final documentRelsXml = '$relsOpen'
        '<Relationship Id="rIdHeader" Type="$relType/header" Target="header1.xml"/>'
        '<Relationship Id="rIdFooter" Type="$relType/footer" Target="footer1.xml"/>'
        '${[for (var i = 1; i <= media.length; i++) '<Relationship Id="rIdImg$i" Type="$relType/image" Target="media/image$i.jpg"/>'].join()}'
        '</Relationships>';

    return _buildStoredZip({
      '[Content_Types].xml': utf8.encode(contentTypesXml),
      '_rels/.rels': utf8.encode(relsXml),
      'word/document.xml': utf8.encode(documentXml),
      'word/_rels/document.xml.rels': utf8.encode(documentRelsXml),
      'word/header1.xml': utf8.encode(headerXml),
      'word/footer1.xml': utf8.encode(footerXml),
      for (var i = 0; i < media.length; i++) 'word/media/image${i + 1}.jpg': media[i],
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
