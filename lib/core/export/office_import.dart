import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';
import '../../features/document_editor/domain/document_ast.dart';
import '../security/app_error.dart';

/// نتيجة الاستيراد للتحرير مع ما لم يُنقل من الملف.
class ImportedDocument {
  const ImportedDocument(this.ast, this.warnings);
  final DocumentAst ast;
  final List<String> warnings;
}

/// استيراد DOCX وXLSX وCSV وTXT إلى نموذج المحرر. ينقل المحتوى لا التخطيط كله.
class OfficeImporter {
  static const _maxPartBytes = 20 * 1024 * 1024;
  static const _maxRows = 100;
  static const _maxColumns = 12;

  static ImportedDocument import(String fileName, Uint8List bytes) {
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    final title = dot < 0 ? fileName : fileName.substring(0, dot);
    try {
      switch (ext) {
        case 'legaldraft':
        case 'json':
          return ImportedDocument(
              DocumentAst.fromJsonString(utf8.decode(bytes)), const []);
        case 'docx':
          return _docx(title, bytes);
        case 'xlsx':
          return _xlsx(title, bytes);
        case 'csv':
          return _csv(title, _text(bytes));
        case 'txt':
        case 'md':
          return ImportedDocument(
            DocumentAst(title: title, blocks: [
              for (final p in _text(bytes).split(RegExp(r'\n\s*\n')))
                if (p.trim().isNotEmpty)
                  DocumentBlock(kind: BlockKind.paragraph, text: p.trim()),
            ]),
            const [],
          );
      }
    } on AppError {
      rethrow;
    } catch (_) {
      throw const ValidationError('تعذرت قراءة الملف؛ قد يكون تالفاً.');
    }
    throw const ValidationError(
        'الصيغ القابلة للفتح: legaldraft وDOCX وXLSX وCSV وTXT.');
  }

  static String _text(Uint8List bytes) => utf8
      .decode(bytes, allowMalformed: true)
      .replaceFirst('\uFEFF', '')
      .replaceAll('\r\n', '\n');

  /// يقرأ أجزاء ZIP المطلوبة عبر الدليل المركزي.
  static Map<String, String> _unzip(Uint8List b, bool Function(String) wanted) {
    final d = ByteData.sublistView(b);
    int u16(int o) => d.getUint16(o, Endian.little);
    int u32(int o) => d.getUint32(o, Endian.little);
    var end = b.length - 22;
    while (end >= 0 && u32(end) != 0x06054b50) {
      end--;
    }
    if (end < 0) throw const ValidationError('الملف ليس مستند Office صالحاً.');
    var at = u32(end + 16);
    final out = <String, String>{};
    var total = 0;
    for (var i = 0; i < u16(end + 10); i++) {
      final method = u16(at + 10);
      final packed = u32(at + 20);
      final size = u32(at + 24);
      final nameLength = u16(at + 28);
      final local = u32(at + 42);
      final name = utf8.decode(b.sublist(at + 46, at + 46 + nameLength));
      at += 46 + nameLength + u16(at + 30) + u16(at + 32);
      if (!wanted(name)) continue;
      total += size;
      if (total > _maxPartBytes) {
        throw const ValidationError('محتوى الملف أكبر من الحد المسموح.');
      }
      final start = local + 30 + u16(local + 26) + u16(local + 28);
      final raw = b.sublist(start, start + packed);
      final data = method == 0 ? raw : _inflate(raw);
      out[name] = utf8.decode(data, allowMalformed: true);
    }
    return out;
  }

  /// فك الضغط على دفعات حتى لا يتجاوز الناتج الحد مهما ادعى رأس الملف.
  static List<int> _inflate(List<int> raw) {
    final filter = ZLibCodec(raw: true).decoder;
    final sink = _LimitedSink(_maxPartBytes);
    final input = filter.startChunkedConversion(sink);
    for (var i = 0; i < raw.length; i += 4096) {
      input.add(raw.sublist(i, i + 4096 > raw.length ? raw.length : i + 4096));
    }
    input.close();
    return sink.bytes;
  }

  static final _token = RegExp(r'<(/?)([\w:]+)([^>]*?)(/?)>|([^<]+)');

  static String _unescape(String s) =>
      s.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|\w+);'), (m) {
        final e = m[1]!;
        const named = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"};
        if (named.containsKey(e)) return named[e]!;
        final code = e.startsWith('#x')
            ? int.tryParse(e.substring(2), radix: 16)
            : int.tryParse(e.replaceFirst('#', ''));
        return code == null ? m[0]! : String.fromCharCode(code);
      });

  static String? _attr(String attrs, String name) =>
      RegExp('(?:^|\\s)$name="([^"]*)"').firstMatch(attrs)?.group(1);

  static ImportedDocument _docx(String title, Uint8List bytes) {
    final xml = _unzip(bytes, (n) => n == 'word/document.xml')['word/document.xml'];
    if (xml == null) throw const ValidationError('ملف DOCX بلا محتوى.');

    final blocks = <DocumentBlock>[];
    final warnings = <String>{};
    final paragraph = StringBuffer();
    final run = StringBuffer();
    final items = <String>[];
    var rows = <List<String>>[];
    var cell = <String>[];
    var tableDepth = 0;
    var skip = 0;
    var inText = false, inRunProps = false;
    var bold = false, italic = false, underline = false;
    var rtl = false, heading = false, listItem = false;
    String? jc;

    void flushList() {
      if (items.isEmpty) return;
      blocks.add(DocumentBlock(kind: BlockKind.bulletList, items: List.of(items)));
      items.clear();
    }

    void flushRun() {
      var t = run.toString();
      run.clear();
      if (t.trim().isNotEmpty && !t.contains('\n')) {
        if (bold) t = '**$t**';
        if (italic) t = '~~$t~~';
        if (underline) t = '++$t++';
      }
      paragraph.write(t);
    }

    for (final m in _token.allMatches(xml)) {
      if (m[5] != null) {
        if (inText && skip == 0) run.write(_unescape(m[5]!));
        continue;
      }
      final closing = m[1] == '/';
      final tag = m[2]!;
      final attrs = m[3]!;
      final selfClosing = m[4] == '/';
      // المحتوى البديل يكرر النص نفسه.
      if (tag == 'mc:Fallback') {
        if (!selfClosing) skip += closing ? -1 : 1;
        continue;
      }
      if (skip > 0) continue;
      final on = !const ['0', 'false', 'none'].contains(_attr(attrs, 'w:val'));
      switch (tag) {
        case 'w:t':
          inText = !closing && !selfClosing;
        case 'w:br':
          if (_attr(attrs, 'w:type') != 'page') run.write('\n');
        case 'w:tab':
          if (!inRunProps) run.write(' ');
        case 'w:rPr':
          inRunProps = !closing && !selfClosing;
        case 'w:b':
          if (inRunProps) bold = on;
        case 'w:i':
          if (inRunProps) italic = on;
        case 'w:u':
          if (inRunProps) underline = on;
        case 'w:r':
          if (closing) flushRun();
          // يُصفَّر عند الفتح أيضاً حتى لا يتسرب تنسيق علامة الفقرة.
          bold = italic = underline = false;
        case 'w:bidi':
          rtl = on;
        case 'w:jc':
          jc = _attr(attrs, 'w:val');
        case 'w:pStyle':
          heading = (_attr(attrs, 'w:val') ?? '').startsWith('Heading');
        case 'w:numPr':
          if (!closing) listItem = true;
        case 'w:drawing':
        case 'w:pict':
          if (!closing) warnings.add('الصور والرسومات لم تُستورد.');
        case 'w:footnoteReference':
          warnings.add('الحواشي لم تُستورد.');
        case 'w:tbl':
          if (closing) {
            tableDepth--;
            if (tableDepth == 0 && rows.isNotEmpty) {
              blocks.add(DocumentBlock(kind: BlockKind.table, rows: rows));
              rows = <List<String>>[];
            }
          } else {
            if (tableDepth == 0) flushList();
            if (tableDepth == 1) warnings.add('الجداول المتداخلة دُمجت.');
            tableDepth++;
          }
        case 'w:tr':
          if (tableDepth == 1 && !closing && !selfClosing) rows.add([]);
        case 'w:tc':
          if (tableDepth == 1 && closing && rows.isNotEmpty) {
            rows.last.add(cell.join('\n'));
            cell = <String>[];
          }
        case 'w:p':
          if (!closing && !selfClosing) break;
          final text = paragraph.toString();
          paragraph.clear();
          if (tableDepth > 0) {
            if (text.isNotEmpty) cell.add(text);
          } else if (listItem) {
            if (text.isNotEmpty) items.add(text.replaceAll('\n', ' '));
          } else {
            flushList();
            if (text.trim().isNotEmpty) {
              final end = rtl ? TextAlignMode.left : TextAlignMode.right;
              final start = rtl ? TextAlignMode.right : TextAlignMode.left;
              blocks.add(DocumentBlock(
                kind: heading ? BlockKind.heading : BlockKind.paragraph,
                text: text,
                direction: rtl ? 'rtl' : 'ltr',
                align: switch (jc) {
                  'center' => TextAlignMode.center,
                  'both' => TextAlignMode.justify,
                  'right' || 'end' => end,
                  _ => start,
                },
              ));
            }
          }
          rtl = heading = listItem = false;
          jc = null;
      }
    }
    flushList();
    warnings.add('الترويسة والتذييل وأنواع الخطوط وأحجامها لم تُستورد؛ الأصل لم يتغير.');
    return ImportedDocument(
        DocumentAst(title: title, blocks: blocks), warnings.toList());
  }

  static ImportedDocument _xlsx(String title, Uint8List bytes) {
    final parts = _unzip(
        bytes,
        (n) =>
            n == 'xl/sharedStrings.xml' ||
            (n.startsWith('xl/worksheets/') && n.endsWith('.xml')));
    String joined(String xml) => RegExp(r'<t(?:\s[^>]*)?>([^<]*)</t>')
        .allMatches(xml)
        .map((m) => _unescape(m[1]!))
        .join();
    final shared = [
      for (final m in RegExp(r'<si>(.*?)</si>', dotAll: true)
          .allMatches(parts['xl/sharedStrings.xml'] ?? ''))
        joined(m[1]!),
    ];
    final names = parts.keys.where((n) => n.startsWith('xl/worksheets/')).toList()
      ..sort();
    final blocks = <DocumentBlock>[];
    var truncated = false;
    for (final name in names) {
      final rows = <List<String>>[];
      for (final row in RegExp(r'<row[\s>].*?</row>', dotAll: true)
          .allMatches(parts[name]!)) {
        if (rows.length >= _maxRows) {
          truncated = true;
          break;
        }
        final cells = <int, String>{};
        for (final c in RegExp(r'<c\s([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true)
            .allMatches(row[0]!)) {
          final ref = _attr(c[1]!, 'r') ?? '';
          var column = 0;
          for (final u in ref.codeUnits) {
            if (u < 65 || u > 90) break;
            column = column * 26 + u - 64;
          }
          column = column == 0 ? cells.length : column - 1;
          if (column >= _maxColumns) {
            truncated = true;
            continue;
          }
          final body = c[2] ?? '';
          final v = RegExp(r'<v>([^<]*)</v>').firstMatch(body)?.group(1) ?? '';
          final type = _attr(c[1]!, 't');
          cells[column] = switch (type) {
            's' => shared.elementAtOrNull(int.tryParse(v) ?? -1) ?? '',
            'inlineStr' => joined(body),
            _ => _unescape(v),
          };
        }
        final width = cells.keys.fold<int>(0, (w, k) => k + 1 > w ? k + 1 : w);
        rows.add([for (var i = 0; i < width; i++) cells[i] ?? '']);
      }
      if (rows.isNotEmpty) blocks.add(_table(rows));
    }
    return ImportedDocument(DocumentAst(title: title, blocks: blocks), [
      'استُوردت القيم دون المعادلات والتنسيق؛ التواريخ قد تظهر أرقاماً.',
      if (truncated) 'اقتُطع الجدول إلى $_maxRows صف و$_maxColumns عموداً.',
    ]);
  }

  static ImportedDocument _csv(String title, String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    void endCell() {
      row.add(cell.toString());
      cell.clear();
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c != '"') {
          cell.write(c);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        endCell();
      } else if (c == '\n') {
        endCell();
        rows.add(row);
        row = <String>[];
      } else {
        cell.write(c);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      endCell();
      rows.add(row);
    }
    final truncated =
        rows.length > _maxRows || rows.any((r) => r.length > _maxColumns);
    final kept = [for (final r in rows.take(_maxRows)) r.take(_maxColumns).toList()];
    return ImportedDocument(
      DocumentAst(title: title, blocks: [if (kept.isNotEmpty) _table(kept)]),
      [if (truncated) 'اقتُطع الجدول إلى $_maxRows صف و$_maxColumns عموداً.'],
    );
  }

  /// يسوّي أطوال الصفوف لأن محرر الجداول يفترض شبكة منتظمة.
  static DocumentBlock _table(List<List<String>> rows) {
    final width = rows.fold<int>(1, (w, r) => r.length > w ? r.length : w);
    return DocumentBlock(kind: BlockKind.table, rows: [
      for (final r in rows)
        [for (var i = 0; i < width; i++) i < r.length ? r[i] : ''],
    ]);
  }
}

class _LimitedSink implements Sink<List<int>> {
  _LimitedSink(this.limit);
  final int limit;
  final bytes = <int>[];

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > limit) {
      throw const ValidationError('محتوى الملف أكبر من الحد المسموح.');
    }
    bytes.addAll(data);
  }

  @override
  void close() {}
}
