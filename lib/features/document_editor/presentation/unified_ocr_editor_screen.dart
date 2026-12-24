import '../../../core/platform/device_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/security/app_error.dart';
import '../../ocr/data/ocr_workspace_repository.dart';
import '../../ocr/domain/ocr_document_models.dart';
import '../../../core/export/document_format_router.dart';
import '../../../core/export/print_preview_builder.dart';
import '../domain/document_ast.dart';
import '../../../core/storage/saf_service.dart';

/// واجهة العرض الموحدة لـ **المحرر القانوني + مساحة عمل OCR + فلاتر الصور المشتقة** (العربية RTL).
/// تفصل بصرياً بين: الاستيراد والأرشفة والمعاينة والتحرير والتصدير، ولا تعدّل الأصل المصور.
class UnifiedOcrEditorScreen extends StatefulWidget {
  const UnifiedOcrEditorScreen({
    super.key,
    required this.initialDocumentTitle,
    required this.initialAst,
    this.ocrTextId,
    this.ocrWorkspace,
    this.onExported,
    this.onSaveToVault,
    this.saf = const MethodChannelSafService(),
  });

  final SafService saf;

  final String initialDocumentTitle;
  final DocumentAst initialAst;
  final String? ocrTextId;
  final OcrWorkspaceRepository? ocrWorkspace;
  final void Function(DocumentExportFormat format, Uint8List bytes)? onExported;
  final Future<void> Function(String fileName, Uint8List bytes, String mimeType)?
      onSaveToVault;

  @override
  State<UnifiedOcrEditorScreen> createState() => _UnifiedOcrEditorScreenState();
}

class _UnifiedOcrEditorScreenState extends State<UnifiedOcrEditorScreen> {
  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.initialDocumentTitle);
  late final TextEditingController _bodyCtrl = TextEditingController(
    text: widget.initialAst.blocks
        .where((b) => b.text.isNotEmpty)
        .map((b) => b.text)
        .join('\n\n'),
  );
  late final TextEditingController _ocrCorrectionCtrl = TextEditingController();

  TextAlignMode _align = TextAlignMode.justify;
  String _direction = 'rtl';
  double _fontSizePt = 14;
  bool _bold = false;
  bool _underline = false;

  OcrTextDocument? _ocrDoc;
  bool _loadingOcr = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (widget.ocrTextId != null && widget.ocrWorkspace != null) {
      _loadOcr();
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _ocrCorrectionCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOcr() async {
    setState(() => _loadingOcr = true);
    try {
      final doc = await widget.ocrWorkspace!.getOcrDocument(widget.ocrTextId!);
      setState(() {
        _ocrDoc = doc;
        _ocrCorrectionCtrl.text = doc.effectiveText;
      });
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } finally {
      if (mounted) setState(() => _loadingOcr = false);
    }
  }

  void _setStatus(String msg) {
    if (!mounted) return;
    setState(() => _statusMsg = msg);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  DocumentAst _buildCurrentAst() {
    final paras = _bodyCtrl.text
        .split(RegExp(r'\n\s*\n+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return DocumentAst(
      title: _titleCtrl.text.trim(),
      direction: _direction,
      locale: _direction == 'rtl' ? 'ar' : 'en',
      header: widget.initialAst.header,
      footer: widget.initialAst.footer,
      pageSetup: widget.initialAst.pageSetup,
      blocks: [
        for (final p in paras)
          DocumentBlock(
            kind: BlockKind.paragraph,
            text: p,
            direction: _direction,
            align: _align,
            style: TextStyleSpec(
              fontFamily: 'Traditional Arabic',
              fontSizePt: _fontSizePt,
              bold: _bold,
              underline: _underline,
            ),
          ),
      ],
    );
  }

  static const _mimeTypes = {
    'pdf': 'application/pdf',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'txt': 'text/plain',
    'rtf': 'application/rtf',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'csv': 'text/csv',
  };

  Future<void> _export(DocumentExportFormat format) async {
    try {
      final bytes = DocumentFormatRouter.exportAst(_buildCurrentAst(), format);
      final name = _titleCtrl.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '_');
      final saved = await widget.saf.saveExportFile(
        fileName: '${name.isEmpty ? 'document' : name}.${format.extension}',
        mimeType: _mimeTypes[format.extension] ?? 'application/octet-stream',
        bytes: bytes,
      );
      if (saved) widget.onExported?.call(format, bytes);
      _setStatus(saved ? 'تم حفظ الملف.' : 'أُلغي الحفظ.');
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (e) {
      _setStatus('تعذر التصدير: $e');
    }
  }

  Future<void> _saveToVault() async {
    try {
      const format = DocumentExportFormat.docx;
      final bytes = DocumentFormatRouter.exportAst(_buildCurrentAst(), format);
      final name = _titleCtrl.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '_');
      await widget.onSaveToVault!(
        '${name.isEmpty ? 'document' : name}.${format.extension}',
        bytes,
        _mimeTypes[format.extension]!,
      );
      _setStatus('حُفظت نسخة في مستندات الخزينة.');
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (e) {
      _setStatus('تعذر الحفظ: $e');
    }
  }

  Future<void> _print() async {
    try {
      final bytes = DocumentFormatRouter.exportAst(
        _buildCurrentAst(),
        DocumentExportFormat.pdf,
      );
      final title = _titleCtrl.text.trim();
      await const DeviceService().printPdf(bytes, title.isEmpty ? 'document' : title);
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (e) {
      _setStatus('تعذرت الطباعة: $e');
    }
  }

  Future<void> _saveOcrCorrection() async {
    if (_ocrDoc == null || widget.ocrWorkspace == null) return;
    try {
      final updated = await widget.ocrWorkspace!.saveCorrectedText(
        textId: _ocrDoc!.textId,
        correctedText: _ocrCorrectionCtrl.text,
      );
      setState(() => _ocrDoc = updated);
      _setStatus('تم حفظ النص المصحَّح مع بقاء النص الخام محفوظاً.');
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    }
  }

  void _showPrintPreview() {
    final preview = PrintPreviewBuilder.build(_buildCurrentAst());
    showDialog<void>(
      context: context,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('معاينة قبل الطباعة (${preview.pages.length} صفحة)'),
          content: SizedBox(
            width: 480,
            height: 360,
            child: ListView.builder(
              itemCount: preview.pages.length,
              itemBuilder: (_, i) {
                final pg = preview.pages[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (pg.header != null)
                          Text(
                            pg.header!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                        const Divider(),
                        for (final b in pg.blocks)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(b.text),
                          ),
                        const Divider(),
                        if (pg.pageNumberLabel != null)
                          Text(
                            pg.pageNumberLabel!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('المحرّر القانوني وOCR والصور'),
            bottom: const TabBar(
              tabs: [
                Tab(icon: Icon(Icons.edit_document), text: 'المحرّر'),
                Tab(icon: Icon(Icons.document_scanner_outlined), text: 'استخراج OCR'),
                Tab(icon: Icon(Icons.tune), text: 'مشتقات الصور'),
              ],
            ),
            actions: [
              if (widget.onSaveToVault != null)
                IconButton(
                  tooltip: 'حفظ في الخزينة',
                  onPressed: _saveToVault,
                  icon: const Icon(Icons.save_outlined),
                ),
              IconButton(
                tooltip: 'معاينة قبل الطباعة',
                onPressed: _showPrintPreview,
                icon: const Icon(Icons.preview_outlined),
              ),
              IconButton(
                tooltip: 'طباعة',
                onPressed: _print,
                icon: const Icon(Icons.print_outlined),
              ),
              PopupMenuButton<DocumentExportFormat>(
                tooltip: 'تصدير المستند',
                icon: const Icon(Icons.download_outlined),
                onSelected: _export,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: DocumentExportFormat.pdf, child: Text('PDF — طباعة')),
                  PopupMenuItem(value: DocumentExportFormat.docx, child: Text('DOCX — Word')),
                  PopupMenuItem(value: DocumentExportFormat.txt, child: Text('TXT — نص بسيط')),
                  PopupMenuItem(value: DocumentExportFormat.rtf, child: Text('RTF — منسق')),
                  PopupMenuItem(value: DocumentExportFormat.xlsx, child: Text('XLSX — جداول')),
                  PopupMenuItem(value: DocumentExportFormat.csv, child: Text('CSV — بيانات')),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              if (_statusMsg != null)
                MaterialBanner(
                  content: Text(_statusMsg!),
                  actions: [
                    TextButton(
                      onPressed: () => setState(() => _statusMsg = null),
                      child: const Text('حسناً'),
                    ),
                  ],
                ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildEditorTab(),
                    _buildOcrTab(),
                    _buildImageFilterTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditorTab() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(
              labelText: 'عنوان المستند القانوني',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('يمين'),
                  selected: _align == TextAlignMode.right,
                  onSelected: (_) => setState(() => _align = TextAlignMode.right),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('وسط'),
                  selected: _align == TextAlignMode.center,
                  onSelected: (_) => setState(() => _align = TextAlignMode.center),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('ضبط كلي'),
                  selected: _align == TextAlignMode.justify,
                  onSelected: (_) => setState(() => _align = TextAlignMode.justify),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('يسار'),
                  selected: _align == TextAlignMode.left,
                  onSelected: (_) => setState(() => _align = TextAlignMode.left),
                ),
                const SizedBox(width: 10),
                FilterChip(
                  label: const Text('غامق'),
                  selected: _bold,
                  onSelected: (v) => setState(() => _bold = v),
                ),
                const SizedBox(width: 6),
                FilterChip(
                  label: const Text('تسطير'),
                  selected: _underline,
                  onSelected: (v) => setState(() => _underline = v),
                ),
                const SizedBox(width: 10),
                ActionChip(
                  label: Text(_direction == 'rtl' ? 'RTL' : 'LTR'),
                  onPressed: () =>
                      setState(() => _direction = _direction == 'rtl' ? 'ltr' : 'rtl'),
                ),
                const SizedBox(width: 10),
                DropdownButton<double>(
                  value: _fontSizePt,
                  items: const [
                    DropdownMenuItem(value: 12, child: Text('12 pt')),
                    DropdownMenuItem(value: 14, child: Text('14 pt')),
                    DropdownMenuItem(value: 16, child: Text('16 pt')),
                    DropdownMenuItem(value: 18, child: Text('18 pt')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _fontSizePt = v);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TextField(
              controller: _bodyCtrl,
              maxLines: null,
              expands: true,
              textDirection:
                  _direction == 'rtl' ? TextDirection.rtl : TextDirection.ltr,
              textAlign: switch (_align) {
                TextAlignMode.right => TextAlign.right,
                TextAlignMode.left => TextAlign.left,
                TextAlignMode.center => TextAlign.center,
                TextAlignMode.justify => TextAlign.justify,
              },
              style: TextStyle(
                fontSize: _fontSizePt,
                fontWeight: _bold ? FontWeight.bold : FontWeight.normal,
                decoration:
                    _underline ? TextDecoration.underline : TextDecoration.none,
              ),
              decoration: const InputDecoration(
                hintText: 'اكتب نص المذكرة أو العقد هنا... (افصل الفقرات بسطر فارغ)',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOcrTab() {
    if (_loadingOcr) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_ocrDoc == null) {
      return const Center(
        child: Text(
          'اربط سجل OCR لعرض النص المستخرج بجانب المستند الأصلي وتصحيحه وتصديره.',
        ),
      );
    }

    final doc = _ocrDoc!;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // اللوحة اليمنى: الفقرات المرقمة المكتشفة واللغة
          Expanded(
            flex: 2,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'المستند الأصلي: ${doc.sourceDocumentId}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'اللغة: ${doc.detectedLanguage.labelAr} • المحرك: ${doc.engine} • الحالة: ${doc.isReviewed ? "تمت المراجعة" : "غير مراجع"}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const Divider(),
                    Expanded(
                      child: ListView.builder(
                        itemCount: doc.paragraphs.length,
                        itemBuilder: (_, i) {
                          final p = doc.paragraphs[i];
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 12,
                              child: Text('${p.index}', style: const TextStyle(fontSize: 11)),
                            ),
                            title: Text(p.text),
                            subtitle: Text(p.detectedLanguage.labelAr),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // اللوحة اليسرى: تصحيح النص ونسخه وتصديره دون فقد النص الخام
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: TextField(
                    controller: _ocrCorrectionCtrl,
                    maxLines: null,
                    expands: true,
                    decoration: const InputDecoration(
                      labelText: 'تصحيح وتحرير النص المستخرج (الأصل الخام محفوظ)',
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _saveOcrCorrection,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('حفظ التصحيح'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: _ocrCorrectionCtrl.text),
                        );
                        _setStatus('تم نسخ النص إلى الحافظة.');
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('نسخ النص'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// هذه اللسان كان في السابق مجرد رقائق اختيار بلا أثر فعلي (لا يقرأ صورة ولا
  /// يحفظ شيئاً) لأن هذا المحرر مبني حول نص `DocumentAst` ولا يملك بايتات
  /// صورة ليحررها. التحرير الحقيقي للصور (قص/تدوير/إضاءة/تباين/فلاتر/حفظ نسخة
  /// عمل مشتقة دون المساس بالأصل) منقول إلى شاشة مستقلة قابلة للفتح من قائمة
  /// كل مستند صورة في شاشة "المستندات (SAF)" ← قائمة المستند ← "تحرير الصورة".
  Widget _buildImageFilterTab() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'مبدأ حماية الأصل الرسمي: تُحفظ كل تحسينات الصور والتعليقات كنسخة عمل أو نسخة مشروحة مستقلة دون الكتابة فوق الأصل المصوَّر.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'تحرير الصور الفعلي غير متاح من داخل محرر النصوص هذا',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'لتطبيق القص والتدوير والإضاءة والتباين وفلاتر التحسين فعلياً على '
                    'صورة مستند أصلي وحفظ نسخة عمل مشتقة دون أي تعديل على الأصل:\n'
                    '١) افتح شاشة "المستندات (SAF)" داخل هذه الخزينة.\n'
                    '٢) اختر من قائمة أي مستند صورة الخيار "تحرير الصورة".',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
