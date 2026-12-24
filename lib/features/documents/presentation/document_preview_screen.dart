import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/platform/pdf_render_service.dart';

/// معاينة داخلية: صور ونصوص وPDF. غير ذلك يُصدَّر لفتحه خارجياً.
class DocumentPreviewScreen extends StatefulWidget {
  const DocumentPreviewScreen(
      {super.key, required this.name, required this.mimeType, required this.bytes, this.actions});
  final List<Widget>? actions;
  final String name;
  final String mimeType;
  final Uint8List bytes;

  @override
  State<DocumentPreviewScreen> createState() => _DocumentPreviewScreenState();
}

class _DocumentPreviewScreenState extends State<DocumentPreviewScreen> {
  static const _pdf = PdfRenderService();
  late final bool _isPdf = widget.mimeType == 'application/pdf';
  late final Future<int> _count = _isPdf ? _pdf.pageCount(widget.bytes) : Future.value(0);
  int _page = 0;
  Future<Uint8List>? _image;

  Widget _zoom(Uint8List b) => InteractiveViewer(maxScale: 5, child: Center(child: Image.memory(b)));

  Widget _body() {
    if (widget.mimeType.startsWith('image/')) return _zoom(widget.bytes);
    if (widget.mimeType.startsWith('text/')) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(utf8.decode(widget.bytes, allowMalformed: true)),
      );
    }
    if (!_isPdf) {
      return const Center(child: Text('لا توجد معاينة لهذا النوع. استخدم «تحقق وتصدير» لفتحه.'));
    }
    return FutureBuilder<int>(
      future: _count,
      builder: (_, count) {
        if (count.hasError) return const Center(child: Text('تعذر فتح ملف PDF.'));
        final n = count.data;
        if (n == null) return const Center(child: CircularProgressIndicator());
        _image ??= _pdf.renderPage(widget.bytes, _page);
        void go(int p) => setState(() {
              _page = p;
              _image = null;
            });
        return Column(children: [
          Expanded(
            child: FutureBuilder<Uint8List>(
              key: ValueKey(_page),
              future: _image,
              builder: (_, img) => img.hasData
                  ? _zoom(img.data!)
                  : Center(
                      child: img.hasError
                          ? const Text('تعذر عرض الصفحة.')
                          : const CircularProgressIndicator()),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(onPressed: _page > 0 ? () => go(_page - 1) : null, child: const Text('السابق')),
            TextButton(
              onPressed: () async {
                final text = await showDialog<String>(
                  context: context,
                  builder: (d) => SimpleDialog(title: const Text('انتقل إلى صفحة'), children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: TextField(
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        onSubmitted: (v) => Navigator.pop(d, v),
                      ),
                    ),
                  ]),
                );
                final p = int.tryParse(text ?? '');
                if (mounted && p != null && p >= 1 && p <= n) go(p - 1);
              },
              child: Text('${_page + 1} / $n'),
            ),
            TextButton(
                onPressed: _page + 1 < n ? () => go(_page + 1) : null, child: const Text('التالي')),
          ]),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: AppBar(title: Text(widget.name), actions: widget.actions), body: SafeArea(child: _body()));
}
