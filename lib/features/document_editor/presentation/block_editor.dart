import 'package:legaldesk/core/design/app_expansion_tile.dart';
import 'package:legaldesk/core/design/tokens.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../core/export/rich_markup.dart';
import '../domain/document_ast.dart';

/// حقل يعرض التنسيق داخل السطر مع إظهار علاماته باهتة.
class RichMarkupController extends TextEditingController {
  RichMarkupController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final mask = RichMarkup.mask(text);
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i < text.length && mask[i] == mask[start]) continue;
      final m = mask[start];
      spans.add(TextSpan(
        text: text.substring(start, i),
        style: m < 0
            ? const TextStyle(color: kHintGrey)
            : TextStyle(
                fontWeight: m & RichMarkup.bold != 0 ? FontWeight.bold : null,
                fontStyle: m & RichMarkup.italic != 0 ? FontStyle.italic : null,
                decoration: m & RichMarkup.underline != 0
                    ? TextDecoration.underline
                    : null,
              ),
      ));
      start = i;
    }
    return TextSpan(style: style, children: spans);
  }

  /// ينسق التحديد إن وُجد؛ يعيد false عند عدم وجود تحديد.
  bool toggleSelection(String marker) {
    final s = selection;
    if (!s.isValid || s.isCollapsed) return false;
    final (next, from, to) = RichMarkup.toggle(text, s.start, s.end, marker);
    value = TextEditingValue(
      text: next,
      selection: TextSelection(baseOffset: from, extentOffset: to),
    );
    return true;
  }
}

/// كتلة قابلة للتحرير. تحفظ خصائص الكتلة الأصلية حتى لا يضيع شيء عند التصدير.
class EditableBlock {
  EditableBlock(DocumentBlock b)
      : source = b,
        kind = b.kind,
        align = b.align,
        direction = b.direction,
        style = b.style,
        text = RichMarkupController(text: _initialText(b)),
        imageData = b.imageData,
        widthPt = b.widthPt,
        authorized = b.isAuthorizedSignature,
        cells = [
          for (final r in b.rows) [for (final c in r) TextEditingController(text: c)],
        ];

  final DocumentBlock source;
  final BlockKind kind;
  TextAlignMode align;
  String direction;
  TextStyleSpec style;
  final RichMarkupController text;
  String? imageData;
  double widthPt;
  bool authorized;
  final List<List<TextEditingController>> cells;

  bool get isList =>
      kind == BlockKind.bulletList || kind == BlockKind.numberedList;

  static String _initialText(DocumentBlock b) {
    if (b.kind == BlockKind.bulletList || b.kind == BlockKind.numberedList) {
      return b.items.join('\n');
    }
    if (b.kind == BlockKind.signature) return b.caption ?? b.text;
    return b.text;
  }

  DocumentBlock toBlock() => DocumentBlock(
        kind: kind,
        text: isList || kind == BlockKind.signature ? source.text : text.text,
        level: source.level,
        items: isList
            ? text.text.split('\n').where((s) => s.trim().isNotEmpty).toList()
            : source.items,
        rows: [
          for (final r in cells) [for (final c in r) c.text],
        ],
        direction: direction,
        align: align,
        style: style,
        assetRef: source.assetRef,
        caption: kind == BlockKind.signature ? text.text : source.caption,
        isAuthorizedSignature: authorized,
        imageData: imageData,
        widthPt: widthPt,
        xPt: source.xPt,
        yPt: source.yPt,
      );

  void addRow() {
    final columns = cells.isEmpty ? 2 : cells.first.length;
    cells.add(List.generate(columns, (_) => TextEditingController()));
  }

  void addColumn() {
    for (final r in cells) {
      r.add(TextEditingController());
    }
  }

  void dispose() {
    text.dispose();
    for (final r in cells) {
      for (final c in r) {
        c.dispose();
      }
    }
  }
}

/// حالة المستند قيد التحرير. تملكها الشاشة حتى لا تضيع عند تبديل الألسنة.
class EditorDraft {
  EditorDraft(DocumentAst ast)
      : direction = ast.direction,
        showPageNumbers = ast.pageSetup.showPageNumbers,
        marginPt = ast.pageSetup.margins.topPt,
        _setup = ast.pageSetup,
        header = TextEditingController(text: ast.header ?? ''),
        footer = TextEditingController(text: ast.footer ?? ''),
        blocks = [for (final b in ast.blocks) EditableBlock(b)] {
    if (blocks.isEmpty) add(BlockKind.paragraph);
  }

  final PageSetup _setup;
  String direction;
  bool showPageNumbers;
  double marginPt;
  bool _marginChanged = false;
  final TextEditingController header;
  final TextEditingController footer;
  final List<EditableBlock> blocks;

  set margin(double value) {
    marginPt = value;
    _marginChanged = true;
  }

  void add(BlockKind kind) {
    final rtl = direction == 'rtl';
    blocks.add(EditableBlock(DocumentBlock(
      kind: kind,
      direction: direction,
      align: rtl ? TextAlignMode.right : TextAlignMode.left,
      style: kind == BlockKind.heading
          ? const TextStyleSpec(fontSizePt: 16, bold: true)
          : const TextStyleSpec(),
      rows: kind == BlockKind.table
          ? const [
              ['', ''],
              ['', ''],
            ]
          : const [],
    )));
  }

  /// صورة أو توقيع أكد المستخدم أنه مخوّل باستخدامه.
  void addImage(BlockKind kind, String imageData) {
    blocks.add(EditableBlock(DocumentBlock(
      kind: kind,
      direction: direction,
      align: TextAlignMode.center,
      imageData: imageData,
      isAuthorizedSignature: kind == BlockKind.signature,
    )));
  }

  void move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= blocks.length) return;
    final block = blocks.removeAt(index);
    blocks.insert(target, block);
  }

  DocumentAst toAst(String title) => DocumentAst(
        title: title,
        direction: direction,
        locale: direction == 'rtl' ? 'ar' : 'en',
        header: header.text.trim().isEmpty ? null : header.text.trim(),
        footer: footer.text.trim().isEmpty ? null : footer.text.trim(),
        pageSetup: PageSetup(
          margins: _marginChanged
              ? PageMargins(
                  topPt: marginPt,
                  rightPt: marginPt,
                  bottomPt: marginPt,
                  leftPt: marginPt,
                )
              : _setup.margins,
          showPageNumbers: showPageNumbers,
          pageNumberPrefix: _setup.pageNumberPrefix,
          pageWidthPt: _setup.pageWidthPt,
          pageHeightPt: _setup.pageHeightPt,
          linesPerPage: _setup.linesPerPage,
        ),
        blocks: [for (final b in blocks) b.toBlock()],
      );

  void dispose() {
    header.dispose();
    footer.dispose();
    for (final b in blocks) {
      b.dispose();
    }
  }
}

class BlockEditor extends StatefulWidget {
  const BlockEditor({
    super.key,
    required this.draft,
    required this.title,
    required this.pickImage,
  });

  /// يختار صورة ويطلب تأكيد التخويل؛ يعيدها Base64 أو null عند الإلغاء.
  final Future<String?> Function() pickImage;

  final EditorDraft draft;
  final TextEditingController title;

  @override
  State<BlockEditor> createState() => _BlockEditorState();
}

class _BlockEditorState extends State<BlockEditor> {
  static const _sizes = <double>[10, 11, 12, 14, 16, 18, 20, 24];
  static const _colors = {
    '#000000': 'أسود',
    '#1F3A93': 'أزرق',
    '#B00020': 'أحمر',
    '#1B5E20': 'أخضر',
  };
  static const _kindLabels = {
    BlockKind.heading: 'عنوان',
    BlockKind.paragraph: 'فقرة',
    BlockKind.bulletList: 'قائمة نقطية',
    BlockKind.numberedList: 'قائمة مرقمة',
    BlockKind.table: 'جدول',
    BlockKind.image: 'صورة',
    BlockKind.signature: 'توقيع',
    BlockKind.pageBreak: 'فاصل صفحة',
  };
  static const _insertable = [
    BlockKind.heading,
    BlockKind.paragraph,
    BlockKind.bulletList,
    BlockKind.numberedList,
    BlockKind.table,
    BlockKind.pageBreak,
  ];

  EditorDraft get _draft => widget.draft;

  static const _fonts = [
    'Traditional Arabic',
    'Simplified Arabic',
    'Arial',
    'Times New Roman',
  ];

  Future<void> _insertImage(BlockKind kind) async {
    final data = await widget.pickImage();
    if (data != null && mounted) setState(() => _draft.addImage(kind, data));
  }

  Future<void> _attachImage(EditableBlock b) async {
    final data = await widget.pickImage();
    if (data == null || !mounted) return;
    setState(() {
      b.imageData = data;
      b.authorized = true;
    });
  }

  Widget _picture(EditableBlock b) {
    final widths = <double>{80, 160, 240, 360, 480, b.widthPt}.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (b.imageData != null) ...[
          Image.memory(base64Decode(b.imageData!),
              height: 120, gaplessPlayback: true),
          DropdownButton<double>(icon: const Icon(AppIcons.expandMore), 
            value: b.widthPt,
            items: [
              for (final w in widths)
                DropdownMenuItem(value: w, child: Text('العرض ${w.round()} pt')),
            ],
            onChanged: (w) {
              if (w != null) setState(() => b.widthPt = w);
            },
          ),
        ],
        TextButton.icon(
          onPressed: () => _attachImage(b),
          icon: const Icon(AppIcons.imageOutlined),
          label: Text(b.imageData == null ? 'إرفاق صورة' : 'تغيير الصورة'),
        ),
      ],
    );
  }

  void _remove(int index) {
    final block = _draft.blocks[index];
    setState(() => _draft.blocks.removeAt(index));
    // التخلص بعد إعادة البناء حتى لا يبقى حقل مرتبطاً بمتحكم متخلَّص منه.
    WidgetsBinding.instance.addPostFrameCallback((_) => block.dispose());
  }

  Iterable<TextEditingController> get _texts sync* {
    for (final b in _draft.blocks) {
      yield b.text;
      for (final row in b.cells) {
        yield* row;
      }
    }
  }

  Future<void> _findReplace() async {
    final words = _texts
        .expand((c) => c.text.split(RegExp(r'\s+')))
        .where((w) => w.isNotEmpty)
        .length;
    var find = '', replace = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('بحث واستبدال (عدد الكلمات: $words)'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              decoration: const InputDecoration(labelText: 'ابحث عن'),
              onChanged: (v) => find = v),
          TextField(
              decoration: const InputDecoration(labelText: 'استبدل بـ'),
              onChanged: (v) => replace = v),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('استبدال الكل')),
        ],
      ),
    );
    if (ok != true || find.isEmpty || !mounted) return;
    final before = <TextEditingController, String>{};
    var count = 0;
    for (final c in _texts) {
      final n = find.allMatches(c.text).length;
      if (n == 0) continue;
      count += n;
      before[c] = c.text;
      c.text = c.text.replaceAll(find, replace);
    }
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(count == 0 ? 'لا توجد نتائج.' : 'استُبدل $count موضع.'),
      action: count == 0
          ? null
          : SnackBarAction(
              label: 'تراجع',
              onPressed: () {
                if (!mounted) return;
                before.forEach((c, t) => c.text = t);
                setState(() {});
              }),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          controller: widget.title,
          decoration: const InputDecoration(
            labelText: 'عنوان المستند القانوني',
            border: OutlineInputBorder(),
          ),
        ),
        OutlinedButton(
          onPressed: _findReplace,
          child: const Text('بحث واستبدال وعدد الكلمات'),
        ),
        _pageSettings(),
        for (var i = 0; i < _draft.blocks.length; i++) _card(i),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final kind in _insertable)
              ActionChip(
                avatar: const Icon(AppIcons.add, size: 20),
                label: Text(_kindLabels[kind]!),
                onPressed: () => setState(() => _draft.add(kind)),
              ),
            ActionChip(
              avatar: const Icon(AppIcons.imageOutlined, size: 20),
              label: const Text('صورة'),
              onPressed: () => _insertImage(BlockKind.image),
            ),
            ActionChip(
              avatar: const Icon(AppIcons.drawOutlined, size: 20),
              label: const Text('توقيع'),
              onPressed: () => _insertImage(BlockKind.signature),
            ),
          ],
        ),
      ],
    );
  }

  Widget _pageSettings() {
    final margins = <double>{36, 56, 72, _draft.marginPt}.toList()..sort();
    return AppExpansionTile(
      title: const Text('إعداد الصفحة'),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: [
        TextField(
          controller: _draft.header,
          decoration: const InputDecoration(labelText: 'ترويسة الصفحة'),
        ),
        TextField(
          controller: _draft.footer,
          decoration: const InputDecoration(labelText: 'تذييل الصفحة'),
        ),
        SwitchListTile(
          title: const Text('ترقيم الصفحات'),
          value: _draft.showPageNumbers,
          onChanged: (v) => setState(() => _draft.showPageNumbers = v),
        ),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('الهوامش'),
            DropdownButton<double>(icon: const Icon(AppIcons.expandMore), 
              value: _draft.marginPt,
              items: [
                for (final m in margins)
                  DropdownMenuItem(value: m, child: Text('${m.round()} pt')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _draft.margin = v);
              },
            ),
            ActionChip(
              label: Text(_draft.direction == 'rtl' ? 'المستند RTL' : 'المستند LTR'),
              onPressed: () => setState(() =>
                  _draft.direction = _draft.direction == 'rtl' ? 'ltr' : 'rtl'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _card(int index) {
    final b = _draft.blocks[index];
    final textless = b.kind == BlockKind.image || b.kind == BlockKind.pageBreak;
    return Card(
      key: ObjectKey(b),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(_kindLabels[b.kind]!)),
                IconButton(
                  tooltip: 'لأعلى',
                  icon: const Icon(AppIcons.arrowUpward),
                  onPressed: index == 0
                      ? null
                      : () => setState(() => _draft.move(index, -1)),
                ),
                IconButton(
                  tooltip: 'لأسفل',
                  icon: const Icon(AppIcons.arrowDownward),
                  onPressed: index == _draft.blocks.length - 1
                      ? null
                      : () => setState(() => _draft.move(index, 1)),
                ),
                IconButton(
                  tooltip: 'حذف الكتلة',
                  icon: const Icon(AppIcons.deleteOutline),
                  onPressed: () => _remove(index),
                ),
              ],
            ),
            if (!textless) _toolbar(b),
            if (b.kind == BlockKind.table)
              _table(b)
            else if (b.kind == BlockKind.image)
              _picture(b)
            else if (b.kind == BlockKind.signature) ...[
              _picture(b),
              _textField(b),
            ] else if (b.kind != BlockKind.pageBreak)
              _textField(b),
          ],
        ),
      ),
    );
  }

  Widget _textField(EditableBlock b) => TextField(
        controller: b.text,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        textDirection:
            b.direction == 'rtl' ? TextDirection.rtl : TextDirection.ltr,
        textAlign: switch (b.align) {
          TextAlignMode.right => TextAlign.right,
          TextAlignMode.left => TextAlign.left,
          TextAlignMode.center => TextAlign.center,
          TextAlignMode.justify => TextAlign.justify,
        },
        style: TextStyle(
          fontFamilyFallback: AppFonts.legalFallback,
          fontSize: b.style.fontSizePt,
          color: _color(b.style.colorHex),
          fontWeight: b.style.bold || b.kind == BlockKind.heading
              ? FontWeight.bold
              : FontWeight.normal,
          fontStyle: b.style.italic ? FontStyle.italic : FontStyle.normal,
          decoration:
              b.style.underline ? TextDecoration.underline : TextDecoration.none,
        ),
        decoration: InputDecoration(
          hintText: b.isList
              ? 'كل سطر عنصر مستقل'
              : b.kind == BlockKind.signature
                  ? 'اسم الموقّع وصفته'
                  : null,
          border: const OutlineInputBorder(),
        ),
      );

  /// اللون الأسود يتبع لون السمة حتى يبقى مقروءاً في الوضع الداكن.
  Color? _color(String hex) {
    if (hex == '#000000') return null;
    final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }

  Widget _toolbar(EditableBlock b) {
    final s = b.style;
    TextStyleSpec copy({
      String? family,
      double? size,
      String? color,
      bool? bold,
      bool? italic,
      bool? underline,
    }) =>
        TextStyleSpec(
          fontFamily: family ?? s.fontFamily,
          fontSizePt: size ?? s.fontSizePt,
          colorHex: color ?? s.colorHex,
          bold: bold ?? s.bold,
          italic: italic ?? s.italic,
          underline: underline ?? s.underline,
        );
    Widget toggle(IconData icon, String tip, bool on, VoidCallback tap) =>
        IconButton(
          tooltip: tip,
          isSelected: on,
          color: on ? Theme.of(context).colorScheme.primary : null,
          icon: Icon(icon),
          onPressed: () => setState(tap),
        );
    final sizes = <double>{..._sizes, s.fontSizePt}.toList()..sort();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // مع تحديد نص يُنسَّق المحدد وحده، وإلا فالكتلة كلها.
          toggle(AppIcons.formatBold, 'غامق', s.bold, () {
            if (!b.text.toggleSelection('**')) b.style = copy(bold: !s.bold);
          }),
          toggle(AppIcons.formatItalic, 'مائل', s.italic, () {
            if (!b.text.toggleSelection('~~')) b.style = copy(italic: !s.italic);
          }),
          toggle(AppIcons.formatUnderlined, 'تسطير', s.underline, () {
            if (!b.text.toggleSelection('++')) {
              b.style = copy(underline: !s.underline);
            }
          }),
          PopupMenuButton<String>(
            tooltip: 'نوع الخط (يظهر في Word، وPDF بخط واحد)',
            icon: const Icon(AppIcons.fontDownloadOutlined),
            onSelected: (v) => setState(() => b.style = copy(family: v)),
            itemBuilder: (_) => [
              for (final f in _fonts)
                CheckedPopupMenuItem(
                    value: f, checked: f == s.fontFamily, child: Text(f)),
            ],
          ),
          toggle(AppIcons.formatAlignRight, 'يمين', b.align == TextAlignMode.right,
              () => b.align = TextAlignMode.right),
          toggle(AppIcons.formatAlignCenter, 'وسط',
              b.align == TextAlignMode.center,
              () => b.align = TextAlignMode.center),
          toggle(AppIcons.formatAlignLeft, 'يسار', b.align == TextAlignMode.left,
              () => b.align = TextAlignMode.left),
          toggle(AppIcons.formatAlignJustify, 'ضبط كلي',
              b.align == TextAlignMode.justify,
              () => b.align = TextAlignMode.justify),
          ActionChip(
            label: Text(b.direction == 'rtl' ? 'RTL' : 'LTR'),
            onPressed: () => setState(
                () => b.direction = b.direction == 'rtl' ? 'ltr' : 'rtl'),
          ),
          const SizedBox(width: 8),
          DropdownButton<double>(icon: const Icon(AppIcons.expandMore), 
            value: s.fontSizePt,
            items: [
              for (final v in sizes)
                DropdownMenuItem(value: v, child: Text('${v.round()} pt')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => b.style = copy(size: v));
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'لون الخط',
            icon: Icon(AppIcons.formatColorText, color: _color(s.colorHex)),
            onSelected: (v) => setState(() => b.style = copy(color: v)),
            itemBuilder: (_) => [
              for (final e in _colors.entries)
                PopupMenuItem(value: e.key, child: Text(e.value)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _table(EditableBlock b) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Directionality(
          textDirection:
              b.direction == 'rtl' ? TextDirection.rtl : TextDirection.ltr,
          child: Column(
            children: [
              for (final row in b.cells)
                Row(
                  children: [
                    for (final cell in row)
                      Expanded(
                        child: TextField(
                          controller: cell,
                          maxLines: null,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => setState(b.addRow),
              child: const Text('+ صف'),
            ),
            TextButton(
              onPressed: b.cells.isEmpty || b.cells.first.length >= 6
                  ? null
                  : () => setState(b.addColumn),
              child: const Text('+ عمود'),
            ),
          ],
        ),
      ],
    );
  }
}
