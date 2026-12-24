import 'dart:convert';
import '../../../core/export/rich_markup.dart';

/// نموذج محرر المستندات الداخلي القائم على JSON/Document AST (القسم 6.1 / 10.2).
/// لا يعتمد على HTML غير مضبوط ويدعم العربية والإنجليزية واتجاه RTL/LTR داخل المستند نفسه.
enum BlockKind {
  heading,
  paragraph,
  bulletList,
  numberedList,
  table,
  image,
  signature,
  pageBreak,
}

/// محاذاة النص داخل الفقرة (يمين، يسار، وسط، ضبط كلي — كما في المذكرات القانونية).
enum TextAlignMode {
  right('right', 'يمين'),
  left('left', 'يسار'),
  center('center', 'وسط'),
  justify('justify', 'ضبط كلي');

  const TextAlignMode(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static TextAlignMode fromCode(String? code) => TextAlignMode.values.firstWhere(
        (e) => e.code == code,
        orElse: () => TextAlignMode.right,
      );
}

/// تنسيق الخطوط والأحجام والألوان والأنماط.
class TextStyleSpec {
  const TextStyleSpec({
    this.fontFamily = 'Traditional Arabic',
    this.fontSizePt = 14.0,
    this.colorHex = '#000000',
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  final String fontFamily;
  final double fontSizePt;
  final String colorHex;
  final bool bold;
  final bool italic;
  final bool underline;

  Map<String, Object?> toJson() => {
        'fontFamily': fontFamily,
        'fontSizePt': fontSizePt,
        'colorHex': colorHex,
        'bold': bold,
        'italic': italic,
        'underline': underline,
      };

  static TextStyleSpec fromJson(Map<String, dynamic>? m) {
    if (m == null) return const TextStyleSpec();
    return TextStyleSpec(
      fontFamily: (m['fontFamily'] as String?) ?? 'Traditional Arabic',
      fontSizePt: ((m['fontSizePt'] as num?) ?? 14.0).toDouble(),
      colorHex: (m['colorHex'] as String?) ?? '#000000',
      bold: (m['bold'] as bool?) ?? false,
      italic: (m['italic'] as bool?) ?? false,
      underline: (m['underline'] as bool?) ?? false,
    );
  }
}

/// هوامش الصفحة بوحدة النقطة (pt) — الافتراضي A4 قانوني.
class PageMargins {
  const PageMargins({
    this.topPt = 56.0,
    this.rightPt = 56.0,
    this.bottomPt = 56.0,
    this.leftPt = 56.0,
  });

  final double topPt;
  final double rightPt;
  final double bottomPt;
  final double leftPt;

  Map<String, Object?> toJson() => {
        'topPt': topPt,
        'rightPt': rightPt,
        'bottomPt': bottomPt,
        'leftPt': leftPt,
      };

  static PageMargins fromJson(Map<String, dynamic>? m) {
    if (m == null) return const PageMargins();
    return PageMargins(
      topPt: ((m['topPt'] as num?) ?? 56.0).toDouble(),
      rightPt: ((m['rightPt'] as num?) ?? 56.0).toDouble(),
      bottomPt: ((m['bottomPt'] as num?) ?? 56.0).toDouble(),
      leftPt: ((m['leftPt'] as num?) ?? 56.0).toDouble(),
    );
  }
}

/// إعدادات الصفحة للطباعة والمعاينة وترقيم الصفحات.
class PageSetup {
  const PageSetup({
    this.margins = const PageMargins(),
    this.showPageNumbers = true,
    this.pageNumberPrefix = 'صفحة ',
    this.pageWidthPt = 595.0,
    this.pageHeightPt = 842.0,
    this.linesPerPage = 38,
  });

  final PageMargins margins;
  final bool showPageNumbers;
  final String pageNumberPrefix;
  final double pageWidthPt;
  final double pageHeightPt;
  final int linesPerPage;

  Map<String, Object?> toJson() => {
        'margins': margins.toJson(),
        'showPageNumbers': showPageNumbers,
        'pageNumberPrefix': pageNumberPrefix,
        'pageWidthPt': pageWidthPt,
        'pageHeightPt': pageHeightPt,
        'linesPerPage': linesPerPage,
      };

  static PageSetup fromJson(Map<String, dynamic>? m) {
    if (m == null) return const PageSetup();
    return PageSetup(
      margins: PageMargins.fromJson(m['margins'] as Map<String, dynamic>?),
      showPageNumbers: (m['showPageNumbers'] as bool?) ?? true,
      pageNumberPrefix: (m['pageNumberPrefix'] as String?) ?? 'صفحة ',
      pageWidthPt: ((m['pageWidthPt'] as num?) ?? 595.0).toDouble(),
      pageHeightPt: ((m['pageHeightPt'] as num?) ?? 842.0).toDouble(),
      linesPerPage: (m['linesPerPage'] as int?) ?? 38,
    );
  }
}

class DocumentBlock {
  const DocumentBlock({
    required this.kind,
    this.text = '',
    this.level = 1,
    this.items = const [],
    this.rows = const [],
    this.direction = 'rtl',
    this.align = TextAlignMode.right,
    this.style = const TextStyleSpec(),
    this.assetRef,
    this.caption,
    this.isAuthorizedSignature = false,
    this.imageData,
    this.widthPt = 160,
    this.xPt,
    this.yPt,
  });

  final BlockKind kind;
  final String text;
  final int level;
  final List<String> items;
  final List<List<String>> rows;
  final String direction; // rtl | ltr
  final TextAlignMode align;
  final TextStyleSpec style;

  /// مرجع صورة أو توقيع محفوظ داخل الخزينة المحلية.
  final String? assetRef;
  final String? caption;

  /// تأكيد صريح بأن التوقيع أو الصورة مصرح باستخدامها.
  final bool isAuthorizedSignature;

  /// صورة JPEG بترميز Base64 محفوظة داخل المستند نفسه.
  final String? imageData;
  final double widthPt;

  /// موضع حر للصورة من الركن العلوي الأيسر للورقة؛ null يعني ضمن تدفق النص.
  final double? xPt;
  final double? yPt;
  bool get isPositioned => imageData != null && xPt != null && yPt != null;

  Map<String, Object?> toJson() => {
        'kind': kind.name,
        'text': text,
        'level': level,
        'items': items,
        'rows': rows,
        'direction': direction,
        'align': align.code,
        'style': style.toJson(),
        if (assetRef != null) 'assetRef': assetRef,
        if (caption != null) 'caption': caption,
        if (isAuthorizedSignature) 'isAuthorizedSignature': true,
        if (imageData != null) 'imageData': imageData,
        if (imageData != null) 'widthPt': widthPt,
        if (isPositioned) 'xPt': xPt,
        if (isPositioned) 'yPt': yPt,
      };

  static DocumentBlock fromJson(Map<String, dynamic> m) => DocumentBlock(
        kind: BlockKind.values.firstWhere(
          (k) => k.name == m['kind'],
          orElse: () => BlockKind.paragraph,
        ),
        text: (m['text'] as String?) ?? '',
        level: (m['level'] as int?) ?? 1,
        items: ((m['items'] as List<dynamic>?) ?? const [])
            .map((e) => '$e')
            .toList(),
        rows: ((m['rows'] as List<dynamic>?) ?? const [])
            .map((r) => (r as List<dynamic>).map((c) => '$c').toList())
            .toList(),
        direction: (m['direction'] as String?) ?? 'rtl',
        align: TextAlignMode.fromCode(m['align'] as String?),
        style: TextStyleSpec.fromJson(m['style'] as Map<String, dynamic>?),
        assetRef: m['assetRef'] as String?,
        caption: m['caption'] as String?,
        isAuthorizedSignature: (m['isAuthorizedSignature'] as bool?) ?? false,
        imageData: m['imageData'] as String?,
        widthPt: ((m['widthPt'] as num?) ?? 160).toDouble(),
        xPt: (m['xPt'] as num?)?.toDouble(),
        yPt: (m['yPt'] as num?)?.toDouble(),
      );
}

class DocumentAst {
  const DocumentAst({
    required this.title,
    this.direction = 'rtl',
    this.locale = 'ar',
    this.header,
    this.footer,
    this.pageSetup = const PageSetup(),
    required this.blocks,
  });

  final String title;
  final String direction; // rtl | ltr
  final String locale; // ar | en
  final String? header;
  final String? footer;
  final PageSetup pageSetup;
  final List<DocumentBlock> blocks;

  String toJsonString() => jsonEncode({
        'v': 2,
        'title': title,
        'direction': direction,
        'locale': locale,
        'header': header,
        'footer': footer,
        'pageSetup': pageSetup.toJson(),
        'blocks': [for (final b in blocks) b.toJson()],
      });

  /// يقرأ الإصدارين v1 و v2 بتوافق عكسي كامل.
  static DocumentAst fromJsonString(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return DocumentAst(
      title: (m['title'] as String?) ?? '',
      direction: (m['direction'] as String?) ?? 'rtl',
      locale: (m['locale'] as String?) ?? 'ar',
      header: m['header'] as String?,
      footer: m['footer'] as String?,
      pageSetup: PageSetup.fromJson(m['pageSetup'] as Map<String, dynamic>?),
      blocks: ((m['blocks'] as List<dynamic>?) ?? const [])
          .map((e) => DocumentBlock.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  /// استبدال متغيرات القالب القانوني مثل `{{client_name}}` دون تعديل الأصل.
  DocumentAst fill(Map<String, String> values) {
    String sub(String s) {
      var out = s;
      for (final e in values.entries) {
        out = out.replaceAll('{{${e.key}}}', e.value);
      }
      return out;
    }

    return DocumentAst(
      title: sub(title),
      direction: direction,
      locale: locale,
      header: header == null ? null : sub(header!),
      footer: footer == null ? null : sub(footer!),
      pageSetup: pageSetup,
      blocks: [
        for (final b in blocks)
          DocumentBlock(
            kind: b.kind,
            text: sub(b.text),
            level: b.level,
            items: [for (final item in b.items) sub(item)],
            rows: [
              for (final r in b.rows) [for (final c in r) sub(c)],
            ],
            direction: b.direction,
            align: b.align,
            style: b.style,
            assetRef: b.assetRef,
            caption: b.caption == null ? null : sub(b.caption!),
            isAuthorizedSignature: b.isAuthorizedSignature,
            imageData: b.imageData,
            widthPt: b.widthPt,
            xPt: b.xPt,
            yPt: b.yPt,
          ),
      ],
    );
  }

  /// تصدير نصي بسيط يحفظ الترتيب واتجاه الفقرات والترقيم.
  String toPlainText() {
    final buf = StringBuffer();
    if (header != null && header!.isNotEmpty) buf.writeln(header);
    if (title.isNotEmpty) buf.writeln(title);
    buf.writeln();
    for (final b in blocks) {
      switch (b.kind) {
        case BlockKind.heading:
          buf.writeln('${'#' * b.level.clamp(1, 3)} ${b.text}');
        case BlockKind.paragraph:
          buf.writeln(b.text);
        case BlockKind.bulletList:
          for (final item in b.items) {
            buf.writeln('- $item');
          }
        case BlockKind.numberedList:
          for (var i = 0; i < b.items.length; i++) {
            buf.writeln('${i + 1}- ${b.items[i]}');
          }
        case BlockKind.table:
          for (final r in b.rows) {
            buf.writeln(r.join(' | '));
          }
        case BlockKind.image:
          buf.writeln('[صورة: ${b.caption ?? b.assetRef ?? ''}]');
        case BlockKind.signature:
          buf.writeln('[توقيع${b.isAuthorizedSignature ? ' مصرح' : ''}: ${b.caption ?? b.text}]');
        case BlockKind.pageBreak:
          buf.writeln('--- فاصل صفحة ---');
      }
      buf.writeln();
    }
    if (footer != null && footer!.isNotEmpty) buf.writeln(footer);
    return RichMarkup.plain(buf.toString()).trimRight();
  }
}
