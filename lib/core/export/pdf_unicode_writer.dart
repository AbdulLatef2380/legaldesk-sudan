import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';
import '../../features/document_editor/domain/document_ast.dart';
import 'arabic_text.dart';
import 'rich_markup.dart';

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
  final List<(Uint8List, int, int, int)> _images = []; // بايتات، عرض، ارتفاع، قنوات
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

  void _draw(String text, List<int> styles, double left, double width, double y,
      double size, TextAlignMode align, bool rtl,
      {bool justify = false, String color = '#000000', StringBuffer? target}) {
    var offset = 0;
    final shaped = <ShapedUnit>[];
    for (final u in shapeArabic(text)) {
      shaped.add(ShapedUnit(
          u.code, u.source, offset < styles.length ? styles[offset] : 0));
      offset += u.source.length;
    }
    final units = visualOrder(shaped, rtlBase: rtl);
    if (units.isEmpty) return;
    final w = _measure(units, size);
    final spaces = units.where((u) => u.code == 0x20).length;
    final extra = justify && spaces > 0 ? (width - w) / spaces : 0.0;
    var x = extra > 0
        ? left
        : switch (align) {
            TextAlignMode.left => left,
            TextAlignMode.center => left + (width - w) / 2,
            TextAlignMode.right => left + width - w,
            TextAlignMode.justify => rtl ? left + width - w : left,
          };
    final out = target ?? _pages.last;
    final rgb = _rgb(color);
    out.writeln('q $rgb rg $rgb RG');
    var i = 0;
    while (i < units.length) {
      // مقطع بنمط واحد؛ وعند الضبط ينتهي المقطع بعد كل مسافة.
      final style = units[i].style;
      var j = i;
      while (j < units.length && units[j].style == style) {
        j++;
        if (extra > 0 && units[j - 1].code == 0x20) break;
      }
      final run = units.sublist(i, j);
      final hex = StringBuffer();
      for (final u in run) {
        final g = font.glyph(u.code);
        _used.putIfAbsent(g, () => u.source);
        hex.write(g.toRadixString(16).padLeft(4, '0'));
      }
      final runWidth = _measure(run, size);
      final bold = style & RichMarkup.bold != 0;
      // الميل يُحاكى بإمالة مصفوفة النص لأن الخط المضمَّن بلا نسخة مائلة.
      final skew = style & RichMarkup.italic != 0 ? '0.2' : '0';
      out.writeln('BT /F1 $size Tf ${bold ? '2 Tr ${size / 40} w' : '0 Tr'} '
          '1 0 $skew 1 ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Tm <$hex> Tj ET');
      if (style & RichMarkup.underline != 0) {
        out.writeln('0.5 w ${x.toStringAsFixed(2)} ${(y - 2).toStringAsFixed(2)} m '
            '${(x + runWidth).toStringAsFixed(2)} ${(y - 2).toStringAsFixed(2)} l S');
      }
      x += runWidth + (run.last.code == 0x20 ? extra : 0);
      i = j;
    }
    out.writeln('Q');
  }

  String _rgb(String hex) {
    final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0;
    return [16, 8, 0]
        .map((s) => (((v >> s) & 0xFF) / 255).toStringAsFixed(3))
        .join(' ');
  }

  /// يكرر الترويسة والتذييل ورقم الصفحة داخل هوامش كل صفحة.
  void stampPages({String? header, String? footer, required bool rtl}) {
    const size = 10.0;
    for (var i = 0; i < _pages.length; i++) {
      void line(String source, double y) {
        final (text, styles) = RichMarkup.parse(source);
        _draw(text, styles, page.margins.leftPt, _contentWidth, y, size,
            TextAlignMode.center, rtl,
            target: _pages[i]);
      }

      if (header != null && header.isNotEmpty) {
        line(header, page.pageHeightPt - page.margins.topPt * 0.6);
      }
      if (footer != null && footer.isNotEmpty) {
        line(footer, page.margins.bottomPt * 0.6);
      }
      if (page.showPageNumbers) {
        line('${page.pageNumberPrefix}${i + 1}/${_pages.length}',
            page.margins.bottomPt * 0.25);
      }
    }
  }

  /// يرسم صورة JPEG بعرض مطلوب دون تجاوز مساحة المحتوى.
  void image(Uint8List jpeg, double widthPt,
      {TextAlignMode align = TextAlignMode.center}) {
    final info = jpegInfo(jpeg);
    if (info == null) return;
    final (pw, ph, channels) = info;
    final contentHeight =
        page.pageHeightPt - page.margins.topPt - page.margins.bottomPt;
    var w = widthPt > _contentWidth ? _contentWidth : widthPt;
    var h = w * ph / pw;
    if (h > contentHeight) {
      w = w * contentHeight / h;
      h = contentHeight;
    }
    if (_y - h < page.margins.bottomPt) newPage();
    _y -= h;
    final x = switch (align) {
      TextAlignMode.left => page.margins.leftPt,
      TextAlignMode.right => page.margins.leftPt + _contentWidth - w,
      _ => page.margins.leftPt + (_contentWidth - w) / 2,
    };
    _images.add((jpeg, pw, ph, channels));
    _pages.last.writeln('q ${w.toStringAsFixed(2)} 0 0 ${h.toStringAsFixed(2)} '
        '${x.toStringAsFixed(2)} ${_y.toStringAsFixed(2)} cm '
        '/Im${_images.length - 1} Do Q');
    _y -= 6;
  }

  /// أبعاد JPEG وعدد قنواته من رأس الإطار.
  static (int, int, int)? jpegInfo(Uint8List b) {
    if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) return null;
      final marker = b[i + 1];
      if (marker == 0xFF) {
        i++;
        continue;
      }
      if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
        final h = (b[i + 5] << 8) | b[i + 6];
        final w = (b[i + 7] << 8) | b[i + 8];
        return w == 0 || h == 0 ? null : (w, h, b[i + 9]);
      }
      i += 2 + ((b[i + 2] << 8) | b[i + 3]);
    }
    return null;
  }

  void paragraph(String source,
      {double size = 12,
      TextAlignMode align = TextAlignMode.right,
      bool rtl = true,
      bool bold = false,
      bool underline = false,
      bool italic = false,
      String color = '#000000'}) {
    final (text, styles) = _styled(source,
        (bold ? RichMarkup.bold : 0) |
        (italic ? RichMarkup.italic : 0) |
        (underline ? RichMarkup.underline : 0));
    var cursor = 0;
    for (final para in text.split('\n')) {
      final lines = _wrap(para, size, _contentWidth);
      for (var i = 0; i < lines.length; i++) {
        final at = text.indexOf(lines[i], cursor);
        cursor = at + lines[i].length;
        if (_y - size * 1.5 < page.margins.bottomPt) newPage();
        _y -= size * 1.5;
        // السطر الأخير من الفقرة لا يُمدد.
        _draw(lines[i], styles.sublist(at, cursor), page.margins.leftPt,
            _contentWidth, _y, size, align, rtl,
            justify: align == TextAlignMode.justify && i < lines.length - 1,
            color: color);
      }
    }
    _y -= size * 0.3;
  }

  (String, List<int>) _styled(String source, int base) {
    final (text, styles) = RichMarkup.parse(source);
    return (text, [for (final s in styles) s | base]);
  }

  void table(List<List<String>> rows, {required bool rtl, double size = 11}) {
    for (final row in rows) {
      if (row.isEmpty) continue;
      final cw = _contentWidth / row.length;
      final styled = [for (final c in row) _styled(c, 0)];
      final cells = [for (final c in styled) _wrap(c.$1, size, cw - 8)];
      final cursors = List<int>.filled(row.length, 0);
      final n = cells.fold<int>(1, (m, c) => c.length > m ? c.length : m);
      // صف يتجاوز الصفحة يُقسم سطراً سطراً.
      for (var l = 0; l < n; l++) {
        if (_y - size * 1.5 < page.margins.bottomPt) newPage();
        _y -= size * 1.5;
        for (var i = 0; i < cells.length; i++) {
          if (l >= cells[i].length) continue;
          final col = rtl ? row.length - 1 - i : i;
          final at = styled[i].$1.indexOf(cells[i][l], cursors[i]);
          cursors[i] = at + cells[i][l].length;
          _draw(cells[i][l], styled[i].$2.sublist(at, cursors[i]),
              page.margins.leftPt + col * cw + 4, cw - 8, _y, size,
              rtl ? TextAlignMode.right : TextAlignMode.left, rtl);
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
    final firstImage = 8 + _pages.length * 2;
    final xobjects = _images.isEmpty
        ? ''
        : ' /XObject << ${[for (var i = 0; i < _images.length; i++) '/Im$i ${firstImage + i} 0 R'].join(' ')} >>';
    for (var i = 0; i < _pages.length; i++) {
      add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${page.pageWidthPt} ${page.pageHeightPt}] '
          '/Resources << /Font << /F1 3 0 R >>$xobjects >> /Contents ${9 + i * 2} 0 R >>');
      objects.add(stream(ascii.encode(_pages[i].toString())));
    }

    for (final (data, w, h, channels) in _images) {
      final space = channels == 1 ? 'DeviceGray' : 'DeviceRGB';
      objects.add([
        ...ascii.encode('<< /Type /XObject /Subtype /Image /Width $w /Height $h '
            '/ColorSpace /$space /BitsPerComponent 8 /Filter /DCTDecode '
            '/Length ${data.length} >>\nstream\n'),
        ...data,
        ...ascii.encode('\nendstream'),
      ]);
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
