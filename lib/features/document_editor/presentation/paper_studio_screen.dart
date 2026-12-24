import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/export/document_exporters.dart';
import '../../../core/export/pdf_unicode_writer.dart';
import '../../../core/icons/app_icons.dart';
import '../../../core/platform/pdf_render_service.dart';
import '../domain/document_ast.dart';
import '../domain/studio_document.dart';

/// استوديو الورقة: ما يُعرض هو ملف PDF الذي سيُطبع، وفوقه مناطق لمس للعناصر.
class PaperStudioScreen extends StatefulWidget {
  const PaperStudioScreen({
    super.key,
    required this.initialAst,
    required this.pickImage,
    required this.onChanged,
    required this.onExport,
    this.onSave,
  });

  final DocumentAst initialAst;
  final Future<String?> Function() pickImage;
  final ValueChanged<DocumentAst> onChanged;
  final Future<void> Function(String format) onExport;
  final Future<void> Function()? onSave;

  @override
  State<PaperStudioScreen> createState() => _PaperStudioState();
}

class _PaperStudioState extends State<PaperStudioScreen> {
  static const _desk = Color(0xFF3C4248);
  static const _ink = Color(0xFF1F3A93);

  late final _doc = StudioDocument(widget.initialAst);
  final _zoom = TransformationController();
  List<Uint8List> _sheets = const [];
  List<PdfBlockBox> _boxes = const [];
  int? _selected;
  bool _preview = false;
  String? _error;
  Timer? _debounce;
  Offset _drag = Offset.zero; // بالنقاط
  Uint8List? _ghost;
  int? _pointer;
  int? _editing;
  final _field = TextEditingController();
  double _viewWidth = 400;
  bool _focusNew = false;
  late final AppLifecycleListener _life;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // الخروج من التطبيق يثبّت النص الجاري كتابته حتى تحفظه المسودة التلقائية.
    _life = AppLifecycleListener(onInactive: () {
      _commitEdit();
      _flush();
    });
    _render();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _zoom.dispose();
    _field.dispose();
    _life.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _render() async {
    final generation = ++_generation;
    try {
      var boxes = <PdfBlockBox>[];
      final pdf = DocumentExporters.exportAstToPdfBytes(_doc.ast,
          onLayout: (b) => boxes = b);
      const renderer = PdfRenderService();
      final count = await renderer.pageCount(pdf);
      final sheets = [
        for (var i = 0; i < count; i++) await renderer.renderPage(pdf, i),
      ];
      // يُهمل الرسم الأقدم إذا تغير المستند أثناءه.
      if (!mounted || generation != _generation) return;
      setState(() {
        _sheets = sheets;
        // الصور آخراً لتبقى قابلة للمس فوق النص.
        _boxes = boxes..sort((a, b) => _isImage(a.block) - _isImage(b.block));
        _drag = Offset.zero;
        _ghost = null;
        _error = null;
      });
      if (_focusNew && _editing != null) {
        _focusNew = false;
        _startEdit(_editing!);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر رسم الورقة.');
    }
  }

  int _isImage(int i) => _doc.ast.blocks[i].imageData == null ? 0 : 1;

  void _drop(PdfBlockBox box) {
    _pointer = null;
    if (_drag.distance < 1) return;
    final setup = _doc.ast.pageSetup;
    final x = (box.left + _drag.dx).clamp(0.0, setup.pageWidthPt - box.width);
    final y = (box.top + _drag.dy)
        .clamp(0.0, setup.pageHeightPt - (box.bottom - box.top));
    _apply(() => _doc.replace(
        box.block, _doc.ast.blocks[box.block].edit(position: (x, y))));
  }

  /// منطقة لمس عنصر؛ الصورة المحددة تُسحب بإصبع واحد.
  Widget _hit(PdfBlockBox b, double scale) {
    final block = _doc.ast.blocks[b.block];
    final selected = _selected == b.block;
    final movable = selected && block.imageData != null;
    final shift = movable ? _drag : Offset.zero;
    final area = DecoratedBox(
      decoration: BoxDecoration(
        border: selected ? Border.all(color: _ink, width: 1.5) : null,
      ),
      child: movable && _ghost != null
          ? Opacity(opacity: 0.6, child: Image.memory(_ghost!, fit: BoxFit.contain))
          : null,
    );
    return Positioned(
      left: (b.left + shift.dx) * scale,
      top: (b.top + shift.dy) * scale,
      width: b.width * scale,
      height: (b.bottom - b.top) * scale,
      child: movable
          ? Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _pointer ??= e.pointer,
              onPointerMove: (e) {
                if (e.pointer != _pointer) return;
                setState(() {
                  _ghost ??= base64Decode(block.imageData!);
                  _drag += e.localDelta / scale;
                });
              },
              onPointerUp: (e) {
                if (e.pointer == _pointer) _drop(b);
              },
              onPointerCancel: (_) => setState(() {
                _pointer = null;
                _drag = Offset.zero;
              }),
              child: area,
            )
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (selected && block.imageData == null) return _startEdit(b.block);
                _commitEdit();
                setState(() => _selected =
                    b.block < _doc.ast.blocks.length ? b.block : null);
              },
              child: area,
            ),
    );
  }

  void _apply(VoidCallback change) {
    setState(() {
      change();
      if ((_selected ?? 0) >= _doc.ast.blocks.length) _selected = null;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      widget.onChanged(_doc.ast);
      _render();
    });
  }

  /// يسلّم آخر التعديلات قبل الحفظ أو التصدير أو الخروج.
  void _flush() {
    if (_debounce?.isActive ?? false) {
      _debounce!.cancel();
      widget.onChanged(_doc.ast);
      _render();
    }
  }

  Future<T?> _sheet<T>(Widget Function(BuildContext) child) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        builder: (c) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                16, 16, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
            child: child(c),
          ),
        ),
      );

  // ───── النص والترويسة والصفحات ─────

  static String _textOf(DocumentBlock b) => switch (b.kind) {
        BlockKind.bulletList || BlockKind.numberedList => b.items.join('\n'),
        BlockKind.table => b.rows.map((r) => r.join(' | ')).join('\n'),
        BlockKind.signature => b.caption ?? b.text,
        _ => b.text,
      };

  static DocumentBlock _withText(DocumentBlock b, String v) => switch (b.kind) {
        BlockKind.bulletList || BlockKind.numberedList => b.edit(
            items: v.split('\n').where((l) => l.trim().isNotEmpty).toList()),
        BlockKind.table => b.edit(rows: [
            for (final l in v.split('\n')) [for (final c in l.split('|')) c.trim()]
          ]),
        BlockKind.signature => b.edit(caption: v),
        _ => b.edit(text: v),
      };

  /// تحرير مباشر فوق الورقة، مع تقريب العنصر من أعلى الشاشة ليبقى فوق لوحة المفاتيح.
  void _startEdit(int i) {
    final at = _boxes.where((b) => b.block == i);
    if (at.isNotEmpty) {
      final setup = _doc.ast.pageSetup;
      final width = _viewWidth - 24;
      final y = at.first.page * (width * setup.pageHeightPt / setup.pageWidthPt + 12) +
          at.first.top * width / setup.pageWidthPt;
      _zoom.value = Matrix4.translationValues(0, -(y - 40).clamp(0.0, double.infinity), 0);
    }
    setState(() {
      _selected = i;
      _editing = i;
      _field.text = _textOf(_doc.ast.blocks[i]);
    });
  }

  void _newText() {
    _commitEdit();
    _apply(() => _doc.add(const DocumentBlock(kind: BlockKind.paragraph)));
    setState(() {
      _focusNew = true;
      _editing = _selected = _doc.ast.blocks.length - 1;
      _field.clear();
    });
  }

  void _commitEdit() {
    final i = _editing;
    if (i == null) return;
    _editing = null;
    final block = _doc.ast.blocks[i];
    final value = _field.text;
    if (value.trim().isEmpty && _textOf(block).isEmpty) {
      // فقرة جديدة تُركت فارغة.
      _apply(() {
        _doc.remove(i);
        _selected = null;
      });
    } else if (value != _textOf(block)) {
      _apply(() => _doc.replace(i, _withText(block, value)));
    } else {
      setState(() {});
    }
  }

  Widget _inline(PdfBlockBox b, double scale) {
    final block = _doc.ast.blocks[b.block];
    final s = block.style;
    final color = int.tryParse(s.colorHex.replaceFirst('#', ''), radix: 16) ?? 0;
    return Positioned(
      left: b.left * scale,
      width: b.width * scale,
      top: b.top * scale,
      child: Material(
        color: Colors.white,
        shape: const Border.fromBorderSide(BorderSide(color: _ink)),
        child: TextField(
          controller: _field,
          autofocus: true,
          maxLines: null,
          textDirection: block.direction == 'ltr' ? TextDirection.ltr : TextDirection.rtl,
          textAlign: switch (block.align) {
            TextAlignMode.left => TextAlign.left,
            TextAlignMode.center => TextAlign.center,
            TextAlignMode.justify => TextAlign.justify,
            TextAlignMode.right => TextAlign.right,
          },
          style: TextStyle(
            fontFamily: PdfFont.families.containsKey(s.fontFamily) ? s.fontFamily : null,
            fontSize: s.fontSizePt * scale,
            height: 1.5,
            color: Color(0xFF000000 | color),
            fontWeight: s.bold ? FontWeight.bold : null,
            fontStyle: s.italic ? FontStyle.italic : null,
          ),
          decoration: const InputDecoration.collapsed(hintText: 'اكتب هنا'),
        ),
      ),
    );
  }

  Future<void> _pickFont(int i) async {
    const fonts = [
      ('Traditional Arabic', 'الافتراضي'),
      ('NotoNaskhArabic', 'نسخ'),
      ('IBMPlexSansArabic', 'حديث'),
    ];
    final family = await _sheet<String>((c) => Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (id, label) in fonts)
            ListTile(
              title: Text('$label: بسم العدالة', style: TextStyle(fontFamily: id)),
              onTap: () => Navigator.pop(c, id),
            ),
        ]));
    if (family == null || !mounted) return;
    final b = _doc.ast.blocks[i];
    final s = b.style;
    _apply(() => _doc.replace(
        i,
        b.edit(
            style: TextStyleSpec(
          fontFamily: family,
          fontSizePt: s.fontSizePt,
          colorHex: s.colorHex,
          bold: s.bold,
          italic: s.italic,
          underline: s.underline,
        ))));
  }

  Future<void> _addImage(BlockKind kind, {bool stamp = false}) async {
    final data = await widget.pickImage();
    if (data == null || !mounted) return;
    _apply(() {
      _doc.add(DocumentBlock(
        kind: kind,
        imageData: data,
        align: TextAlignMode.center,
        widthPt: stamp ? 110 : 160,
        isAuthorizedSignature: stamp || kind == BlockKind.signature,
      ));
      _selected = _doc.ast.blocks.length - 1;
    });
  }

  Future<void> _editHeader() async {
    var header = _doc.ast.header ?? '';
    var footer = _doc.ast.footer ?? '';
    var numbers = _doc.ast.pageSetup.showPageNumbers;
    final ok = await _sheet<bool>((c) => StatefulBuilder(
          builder: (c, set) => Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
                initialValue: header,
                decoration: const InputDecoration(labelText: 'الترويسة'),
                onChanged: (v) => header = v),
            TextFormField(
                initialValue: footer,
                decoration: const InputDecoration(labelText: 'التذييل'),
                onChanged: (v) => footer = v),
            SwitchListTile(
                title: const Text('ترقيم الصفحات'),
                value: numbers,
                onChanged: (v) => set(() => numbers = v)),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تم')),
          ]),
        ));
    if (ok == true && mounted) {
      _apply(() => _doc.setHeaderFooter(header, footer, numbers));
    }
  }

  Future<void> _managePages() => _sheet<void>((c) => StatefulBuilder(
        builder: (c, set) {
          final pages = _doc.pages;
          void run(VoidCallback f) {
            _apply(() {
              f();
              _selected = null;
            });
            set(() {});
          }

          Widget button(String tip, IconData icon, VoidCallback? f) => IconButton(
              tooltip: tip,
              icon: Icon(icon),
              onPressed: f == null ? null : () => run(f));
          return SizedBox(
            height: 360,
            child: Column(children: [
              Expanded(
                child: ReorderableListView(
                  onReorder: (a, b) => run(() => _doc.movePage(a, b > a ? b - 1 : b)),
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      ListTile(
                        key: ValueKey(i),
                        title: Text('صفحة ${i + 1}'),
                        subtitle: Text(
                            pages[i].isEmpty ? 'فارغة' : pages[i].first.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          button('نسخ الصفحة', AppIcons.copy, () => _doc.duplicatePage(i)),
                          button('حذف الصفحة', AppIcons.deleteOutline,
                              pages.length > 1 ? () => _doc.removePage(i) : null),
                        ]),
                      ),
                  ],
                ),
              ),
              TextButton.icon(
                  onPressed: () => run(_doc.addPage),
                  icon: const Icon(AppIcons.add),
                  label: const Text('صفحة جديدة')),
            ]),
          );
        },
      ));

  Future<void> _copyElement(int index) async {
    final page = await _sheet<int>((c) => ListView(shrinkWrap: true, children: [
          for (var i = 0; i < _doc.pages.length; i++)
            ListTile(
                title: Text('نسخ إلى صفحة ${i + 1}'),
                onTap: () => Navigator.pop(c, i)),
        ]));
    if (page != null && mounted) {
      _apply(() {
        _doc.copyToPage(index, page);
        _selected = null;
      });
    }
  }

  // ───── البناء ─────

  Widget _tool(IconData icon, String label, VoidCallback? onTap, {bool on = false}) =>
      InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 60),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          color: on ? _ink.withValues(alpha: 0.14) : null,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 22),
            Text(label, style: Theme.of(context).textTheme.labelSmall),
          ]),
        ),
      );

  List<Widget> _properties(int i) {
    final b = _doc.ast.blocks[i];
    final s = b.style;
    void style({double? size, bool? bold, bool? italic, bool? underline, String? color}) =>
        _apply(() => _doc.replace(
            i,
            b.edit(
                style: TextStyleSpec(
              fontFamily: s.fontFamily,
              fontSizePt: size ?? s.fontSizePt,
              colorHex: color ?? s.colorHex,
              bold: bold ?? s.bold,
              italic: italic ?? s.italic,
              underline: underline ?? s.underline,
            ))));
    final picture = b.imageData != null;
    final table = b.kind == BlockKind.table;
    return [
      _tool(AppIcons.close, 'إغلاق', () => setState(() => _selected = null)),
      if (!picture) _tool(AppIcons.editOutlined, 'تحرير', () => _startEdit(i)),
      if (!picture) _tool(AppIcons.fontDownloadOutlined, 'الخط', () => _pickFont(i)),
      if (picture) ...[
        _tool(AppIcons.add, 'تكبير', () => _apply(() =>
            _doc.replace(i, b.edit(widthPt: (b.widthPt + 20).clamp(40, 480))))),
        _tool(AppIcons.crop, 'تصغير', () => _apply(() =>
            _doc.replace(i, b.edit(widthPt: (b.widthPt - 20).clamp(40, 480))))),
      ] else if (!table) ...[
        _tool(AppIcons.add, 'خط ${s.fontSizePt.round()}',
            () => style(size: (s.fontSizePt + 1).clamp(8, 36))),
        _tool(AppIcons.textFields, 'أصغر',
            () => style(size: (s.fontSizePt - 1).clamp(8, 36))),
        _tool(AppIcons.formatBold, 'عريض', () => style(bold: !s.bold), on: s.bold),
        _tool(AppIcons.formatItalic, 'مائل', () => style(italic: !s.italic), on: s.italic),
        _tool(AppIcons.formatUnderlined, 'تسطير', () => style(underline: !s.underline),
            on: s.underline),
        for (final (hex, name, color) in const [
          ('#000000', 'أسود', Colors.black),
          ('#1F3A93', 'أزرق', _ink),
          ('#B00020', 'أحمر', Color(0xFFB00020)),
        ])
          InkWell(
              onTap: () => style(color: hex),
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Semantics(
                      label: name, child: CircleAvatar(radius: 11, backgroundColor: color)))),
      ],
      if (b.isPositioned)
        _tool(AppIcons.restore, 'إلى النص',
            () => _apply(() => _doc.replace(i, b.edit(inFlow: true)))),
      if (!table && !b.isPositioned)
        for (final (mode, icon) in const [
          (TextAlignMode.right, AppIcons.formatAlignRight),
          (TextAlignMode.center, AppIcons.formatAlignCenter),
          (TextAlignMode.left, AppIcons.formatAlignLeft),
          (TextAlignMode.justify, AppIcons.formatAlignJustify),
        ])
          if (!picture || mode != TextAlignMode.justify)
            _tool(icon, mode.labelAr,
                () => _apply(() => _doc.replace(i, b.edit(align: mode))),
                on: b.align == mode),
      _tool(AppIcons.arrowUpward, 'أعلى', () => _apply(() => _selected = _doc.move(i, -1))),
      _tool(AppIcons.arrowDownward, 'أسفل', () => _apply(() => _selected = _doc.move(i, 1))),
      _tool(AppIcons.copy, 'نسخ إلى', () => _copyElement(i)),
      _tool(AppIcons.deleteOutline, 'حذف', () => _apply(() {
            _doc.remove(i);
            _selected = null;
          })),
    ];
  }

  Widget _paper(int page) {
    final setup = _doc.ast.pageSetup;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: AspectRatio(
        aspectRatio: setup.pageWidthPt / setup.pageHeightPt,
        child: LayoutBuilder(builder: (_, box) {
          final scale = box.maxWidth / setup.pageWidthPt;
          return Stack(children: [
            Positioned.fill(
                child: GestureDetector(
                    onTap: () {
                      _commitEdit();
                      setState(() => _selected = null);
                    },
                    child: ColoredBox(
                        color: Colors.white,
                        child: Image.memory(_sheets[page],
                            fit: BoxFit.fill, gaplessPlayback: true)))),
            if (!_preview)
              for (final b in _boxes)
                if (b.page == page && b.block < _doc.ast.blocks.length && b.block != _editing)
                  _hit(b, scale),
            // يظهر حقل التحرير على أول ورقة للعنصر فقط.
            for (final b in _boxes.where((b) => b.block == _editing).take(1))
              if (b.page == page) _inline(b, scale),
          ]);
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _preview ? null : _selected;
    return PopScope(
      onPopInvokedWithResult: (_, __) {
        _commitEdit();
        _flush();
      },
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: _desk,
          appBar: AppBar(
            title: Text(_preview ? 'معاينة الطباعة' : _doc.ast.title,
                overflow: TextOverflow.ellipsis),
            actions: [
              if (!_preview) ...[
                IconButton(
                    tooltip: 'تراجع',
                    onPressed: _doc.canUndo && _editing == null
                        ? () => _apply(_doc.undo)
                        : null,
                    icon: const Icon(AppIcons.undo)),
                IconButton(
                    tooltip: 'إعادة',
                    onPressed: _doc.canRedo && _editing == null
                        ? () => _apply(_doc.redo)
                        : null,
                    icon: Transform.flip(flipX: true, child: const Icon(AppIcons.undo))),
                if (widget.onSave != null)
                  IconButton(
                      tooltip: 'حفظ',
                      onPressed: () {
                        _commitEdit();
                        _flush();
                        widget.onSave!();
                      },
                      icon: const Icon(AppIcons.saveOutlined)),
              ],
              IconButton(
                  tooltip: _preview ? 'العودة للتحرير' : 'معاينة',
                  onPressed: () {
                    _commitEdit();
                    setState(() => _preview = !_preview);
                  },
                  icon: Icon(_preview ? AppIcons.editOutlined : AppIcons.previewOutlined)),
              PopupMenuButton<String>(
                tooltip: 'تصدير',
                icon: const Icon(AppIcons.downloadOutlined),
                onSelected: (f) {
                  _commitEdit();
                  _flush();
                  widget.onExport(f);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'pdf', child: Text('PDF')),
                  PopupMenuItem(value: 'docx', child: Text('Word')),
                  PopupMenuItem(value: 'print', child: Text('طباعة')),
                ],
              ),
            ],
          ),
          body: _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Colors.white)))
              : _sheets.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : LayoutBuilder(
                      builder: (_, box) {
                        // يُحفظ العرض لحساب موضع العنصر عند التحرير.
                        _viewWidth = box.maxWidth.clamp(0, 800);
                        return InteractiveViewer(
                        transformationController: _zoom,
                        constrained: false,
                        panEnabled: selected == null || _isImage(selected) == 0,
                        minScale: 0.5,
                        maxScale: 4,
                        child: SizedBox(
                          width: _viewWidth,
                          child: Column(children: [
                            for (var i = 0; i < _sheets.length; i++) _paper(i),
                            const SizedBox(height: 24),
                          ]),
                        ),
                      );
                      },
                    ),
          bottomNavigationBar: _preview
              ? null
              : Material(
                  child: SafeArea(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _editing != null
                            ? [_tool(AppIcons.check, 'تم', _commitEdit)]
                            : selected != null
                            ? _properties(selected)
                            : [
                                _tool(AppIcons.textFields, 'نص', _newText),
                                _tool(AppIcons.imageOutlined, 'صورة',
                                    () => _addImage(BlockKind.image)),
                                _tool(AppIcons.drawOutlined, 'توقيع',
                                    () => _addImage(BlockKind.signature)),
                                _tool(AppIcons.verifiedOutlined, 'ختم',
                                    () => _addImage(BlockKind.image, stamp: true)),
                                _tool(AppIcons.articleOutlined, 'ترويسة', _editHeader),
                                _tool(AppIcons.copy, 'صفحات', _managePages),
                              ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
