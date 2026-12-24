import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';
import '../../features/document_editor/domain/document_ast.dart';
import 'arabic_text.dart';

/// قارئ الحد الأدنى من جداول TrueType اللازمة لتضمين الخط.
class PdfFont {
  PdfFont(this.bytes) {
    final d = ByteData.sublistView(bytes);
    final tables = <String, int>{};
    for (var i = 0; i < d.getUint16(4); i++) {
      final r = 12 + i * 16;
      tables[String.fromCharCodes(bytes, r, r + 4)] = d.getUint32(r + 8);
    }
    final head = tables['head']!, hhea = tables['hhea']!, hmtx = tables['hmtx']!;
    unitsPerEm = d.getUint16(head + 18);
    bbox = [for (var i = 0; i < 4; i++) _scale(d.getInt16(head + 36 + i * 2))];
    ascent = _scale(d.getInt16(hhea + 4));
    descent = _scale(d.getInt16(hhea + 6));
    final count = d.getUint16(hhea + 34);
    _widths = [for (var i = 0; i < count; i++) _scale(d.getUint16(hmtx + i * 4))];
    final cmap = tables['cmap']!;
    for (var i = 0; i < d.getUint16(cmap + 2); i++) {
      final sub = cmap + d.getUint32(cmap + 8 + i * 8);
      if (d.getUint16(sub) != 4) continue;
      final seg = d.getUint16(sub + 6) ~/ 2;
      for (var s = 0; s < seg; s++) {
        final end = d.getUint16(sub + 14 + s * 2);
        final start = d.getUint16(sub + 16 + seg * 2 + s * 2);
        final delta = d.getUint16(sub + 16 + seg * 4 + s * 2);
        final roAt = sub + 16 + seg * 6 + s * 2;
        final ro = d.getUint16(roAt);
        for (var c = start; c <= end && c != 0xFFFF; c++) {
          var g = ro == 0 ? c : d.getUint16(roAt + ro + (c - start) * 2);
          if (ro == 0 || g != 0) g = (g + delta) & 0xFFFF;
          _cmap[c] = g;
        }
      }
      break;
    }
  }

  /// يُسجَّل عند إقلاع التطبيق من الأصل assets/fonts.
  static PdfFont? instance;

  final Uint8List bytes;
  late final int unitsPerEm, ascent, descent;
  late final List<int> bbox;
  late final List<int> _widths;
  final Map<int, int> _cmap = {};

  int _scale(int v) => (v * 1000 / unitsPerEm).round();
  int glyph(int code) => _cmap[code] ?? 0;
  int width(int gid) => _widths[gid < _widths.length ? gid : _widths.length - 1];
}

class UnicodePdfWriter {
  UnicodePdfWriter(this.font, this.page);
  final PdfFont font;
  final PageSetup page;

  final List<StringBuffer> _pages = [];
  final Map<int, String> _used = {};
  double _y = 0;

  double get _contentWidth =>
      page.pageWidthPt - page.margins.leftPt - page.margins.rightPt;

  void newPage() {
    _pages.add(StringBuffer());
    _y = page.pageHeightPt - page.margins.topPt;
  }

  double _measure(List<ShapedUnit> units, double size) =>
      units.fold<int>(0, (s, u) => s + font.width(font.glyph(u.code))) * size / 1000;

  List<String> _wrap(String text, double size, double maxWidth) {
    final lines = <String>[];
    for (final para in text.split('\n')) {
      var line = '';
      for (var word in para.split(' ')) {
        final joined = line.isEmpty ? word : '$line $word';
        if (_measure(shapeArabic(joined), size) <= maxWidth) {
          line = joined;
          continue;
        }
        if (line.isNotEmpty) lines.add(line);
        // كلمة أطول من السطر تُقسم.
        while (word.runes.length > 1 && _measure(shapeArabic(word), size) > maxWidth) {
          var n = word.runes.length - 1;
          while (n > 1 && _measure(shapeArabic(String.fromCharCodes(word.runes.take(n))), size) > maxWidth) {
            n--;
          }
          lines.add(String.fromCharCodes(word.runes.take(n)));
          word = String.fromCharCodes(word.runes.skip(n));
        }
        line = word;
      }
      lines.add(line);
    }
    return lines;
  }

  void _draw(String text, double left, double width, double y, double size,
      TextAlignMode align, bool rtl, bool bold, bool underline) {
    final units = visualOrder(shapeArabic(text), rtlBase: rtl);
    if (units.isEmpty) return;
    final w = _measure(units, size);
    final x = switch (align) {
      TextAlignMode.left => left,
      TextAlignMode.center => left + (width - w) / 2,
      TextAlignMode.right => left + width - w,
      TextAlignMode.justify => rtl ? left + width - w : left,
    };
    final hex = StringBuffer();
    for (final u in units) {
      final g = font.glyph(u.code);
      _used.putIfAbsent(g, () => u.source);
      hex.write(g.toRadixString(16).padLeft(4, '0'));
    }
    final out = _pages.last;
    out.writeln('BT /F1 $size Tf ${bold ? '2 Tr ${size / 40} w' : '0 Tr'} '
        '${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Td <$hex> Tj ET');
    if (underline) {
      out.writeln('0.5 w ${x.toStringAsFixed(2)} ${(y - 2).toStringAsFixed(2)} m '
          '${(x + w).toStringAsFixed(2)} ${(y - 2).toStringAsFixed(2)} l S');
    }
  }

  void paragraph(String text,
      {double size = 12,
      TextAlignMode align = TextAlignMode.right,
      bool rtl = true,
      bool bold = false,
      bool underline = false}) {
    for (final line in _wrap(text, size, _contentWidth)) {
      if (_y - size * 1.5 < page.margins.bottomPt) newPage();
      _y -= size * 1.5;
      _draw(line, page.margins.leftPt, _contentWidth, _y, size, align, rtl, bold, underline);
    }
    _y -= size * 0.3;
  }

  void table(List<List<String>> rows, {required bool rtl, double size = 11}) {
    for (final row in rows) {
      if (row.isEmpty) continue;
      final cw = _contentWidth / row.length;
      final cells = [for (final c in row) _wrap(c, size, cw - 8)];
      final n = cells.fold<int>(1, (m, c) => c.length > m ? c.length : m);
      // صف يتجاوز الصفحة يُقسم سطراً سطراً.
      for (var l = 0; l < n; l++) {
        if (_y - size * 1.5 < page.margins.bottomPt) newPage();
        _y -= size * 1.5;
        for (var i = 0; i < cells.length; i++) {
          if (l >= cells[i].length) continue;
          final col = rtl ? row.length - 1 - i : i;
          _draw(cells[i][l], page.margins.leftPt + col * cw + 4, cw - 8, _y, size,
              rtl ? TextAlignMode.right : TextAlignMode.left, rtl, false, false);
        }
      }
      _pages.last.writeln('0.3 w ${page.margins.leftPt} ${(_y - 4).toStringAsFixed(2)} m '
          '${page.margins.leftPt + _contentWidth} ${(_y - 4).toStringAsFixed(2)} l S');
      _y -= 4;
    }
  }

  Uint8List build() {
    final objects = <List<int>>[];
    List<int> stream(List<int> data, [String extra = '']) {
      final z = zlib.encode(data);
      return [
        ...ascii.encode('<< /Length ${z.length} /Filter /FlateDecode $extra>>\nstream\n'),
        ...z,
        ...ascii.encode('\nendstream'),
      ];
    }

    void add(String s) => objects.add(ascii.encode(s));

    // 1 catalog, 2 pages, 3..7 font, then page/content pairs.
    add('<< /Type /Catalog /Pages 2 0 R >>');
    final kids = [for (var i = 0; i < _pages.length; i++) '${8 + i * 2} 0 R'].join(' ');
    add('<< /Type /Pages /Kids [$kids] /Count ${_pages.length} >>');
    add('<< /Type /Font /Subtype /Type0 /BaseFont /DejaVuSans /Encoding /Identity-H '
        '/DescendantFonts [4 0 R] /ToUnicode 7 0 R >>');
    final widths = [for (final g in _used.keys) '$g [${font.width(g)}]'].join(' ');
    add('<< /Type /Font /Subtype /CIDFontType2 /BaseFont /DejaVuSans '
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> '
        '/FontDescriptor 5 0 R /CIDToGIDMap /Identity /W [$widths] >>');
    add('<< /Type /FontDescriptor /FontName /DejaVuSans /Flags 4 /FontBBox [${font.bbox.join(' ')}] '
        '/ItalicAngle 0 /Ascent ${font.ascent} /Descent ${font.descent} '
        '/CapHeight ${font.ascent} /StemV 80 /FontFile2 6 0 R >>');
    objects.add(stream(font.bytes, '/Length1 ${font.bytes.length} '));
    final map = StringBuffer(
        '/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n'
        '/CMapName /U def /CMapType 2 def\n'
        '1 begincodespacerange <0000> <FFFF> endcodespacerange\n');
    String h(int v) => v.toRadixString(16).padLeft(4, '0');
    final entries = _used.entries.toList();
    for (var i = 0; i < entries.length; i += 100) {
      final chunk = entries.skip(i).take(100).toList();
      map.writeln('${chunk.length} beginbfchar');
      for (final e in chunk) {
        map.writeln('<${h(e.key)}> <${e.value.codeUnits.map(h).join()}>');
      }
      map.writeln('endbfchar');
    }
    map.write('endcmap CMapName currentdict /CMap defineresource pop end end');
    objects.add(stream(ascii.encode(map.toString())));
    for (var i = 0; i < _pages.length; i++) {
      add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${page.pageWidthPt} ${page.pageHeightPt}] '
          '/Resources << /Font << /F1 3 0 R >> >> /Contents ${9 + i * 2} 0 R >>');
      objects.add(stream(ascii.encode(_pages[i].toString())));
    }

    final out = BytesBuilder();
    out.add(ascii.encode('%PDF-1.5\n'));
    final offsets = <int>[];
    for (var i = 0; i < objects.length; i++) {
      offsets.add(out.length);
      out.add(ascii.encode('${i + 1} 0 obj\n'));
      out.add(objects[i]);
      out.add(ascii.encode('\nendobj\n'));
    }
    final xref = out.length;
    out.add(ascii.encode('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n'));
    for (final o in offsets) {
      out.add(ascii.encode('${o.toString().padLeft(10, '0')} 00000 n \n'));
    }
    out.add(ascii.encode('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
        'startxref\n$xref\n%%EOF\n'));
    return out.toBytes();
  }
}
