import 'paper_studio_screen.dart';
import 'package:legaldesk/core/design/app_button.dart';
import '../../documents/data/document_repository.dart';
import '../../documents/domain/document_record.dart';
import '../../image_editor/presentation/image_derivative_editor_screen.dart';
import '../../workspaces/presentation/vault_home_screen.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../../core/platform/device_service.dart';
import '../../../core/platform/pdf_render_service.dart';
import 'dart:convert';
import 'block_editor.dart';
import 'dart:async';
import '../../../core/platform/image_import_service.dart';
import '../../../core/export/office_import.dart';
import '../domain/draft_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/reauth_gate.dart';
import '../../../core/permissions/rbac.dart';
import '../../ocr/data/ocr_workspace_repository.dart';
import '../../ocr/domain/ocr_document_models.dart';
import '../../../core/export/document_format_router.dart';
import '../domain/document_ast.dart';
import '../../../core/storage/saf_service.dart';

/// واجهة العرض الموحدة لـ **المحرر القانوني + مساحة عمل OCR + فلاتر الصور المشتقة** (العربية RTL).
/// تفصل بصرياً بين: الاستيراد والأرشفة والمعاينة والتحرير والتصدير، ولا تعدّل الأصل المصور.
class UnifiedOcrEditorScreen extends StatefulWidget {
  const UnifiedOcrEditorScreen({
    super.key,
    required this.initialDocumentTitle,
    required this.initialAst,
    required this.guard,
    this.ocrTextId,
    this.ocrWorkspace,
    this.open,
    this.onExported,
    this.onSaveToVault,
    this.saf = const MethodChannelSafService(),
    this.draftStore,
  });

  final DraftStore? draftStore;

  /// صلاحيات المستخدم: كل إخراج للمستند خارج الخزينة يتطلب document.export.
  final PermissionGuard guard;

  final SafService saf;

  final String initialDocumentTitle;
  final DocumentAst initialAst;
  final String? ocrTextId;
  final OcrWorkspaceRepository? ocrWorkspace;

  /// الخزينة المفتوحة: تتيح فتح محرر الصور من داخل المحرر.
  final OpenVault? open;
  final void Function(DocumentExportFormat format, Uint8List bytes)? onExported;
  final Future<void> Function(String fileName, Uint8List bytes, String mimeType)?
      onSaveToVault;

  @override
  State<UnifiedOcrEditorScreen> createState() => _UnifiedOcrEditorScreenState();
}

class _UnifiedOcrEditorScreenState extends State<UnifiedOcrEditorScreen>
    with WidgetsBindingObserver {
  late final OcrWorkspaceRepository? _ocrRepo = widget.ocrWorkspace ??
      (widget.open == null
          ? null
          : OcrWorkspaceRepository(widget.open!.db, widget.guard));

  Timer? _autosave;
  String _savedJson = '';
  String? _recovery; // مسودة سابقة بانتظار قرار المستخدم
  bool _autosaveReady = false;

  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.initialDocumentTitle);
  late EditorDraft _draft = EditorDraft(widget.initialAst);
  late final TextEditingController _ocrCorrectionCtrl = TextEditingController();

  OcrTextDocument? _ocrDoc;
  bool _loadingOcr = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initAutosave();
    if (widget.ocrTextId != null && widget.ocrWorkspace != null) {
      _loadOcr();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autosave?.cancel();
    // آخر حفظ قبل التخلص من الحقول.
    unawaited(_saveRecovery());
    _titleCtrl.dispose();
    _draft.dispose();
    _ocrCorrectionCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) unawaited(_saveRecovery());
  }

  Future<void> _initAutosave() async {
    final store = widget.draftStore;
    if (store == null) return;
    _savedJson = _buildCurrentAst().toJsonString();
    try {
      final old = await store.load();
      if (!mounted) return;
      if (old != null) setState(() => _recovery = old);
    } catch (_) {
      _setStatus('تعذرت قراءة مسودة الاسترجاع.');
    }
    if (!mounted) return;
    _autosaveReady = true;
    _autosave = Timer.periodic(
        const Duration(seconds: 10), (_) => unawaited(_saveRecovery()));
  }

  /// لا يكتب فوق مسودة سابقة قبل أن يقرر المستخدم مصيرها.
  Future<void> _saveRecovery() async {
    final store = widget.draftStore;
    if (store == null || !_autosaveReady || _recovery != null) return;
    final json = _buildCurrentAst().toJsonString();
    if (json == _savedJson) return;
    try {
      await store.save(json);
      _savedJson = json;
    } catch (_) {
      // الخزينة أُقفلت أو امتلأ التخزين؛ تُعاد المحاولة في الدورة التالية.
    }
  }

  /// بعد حفظ صريح ناجح لا حاجة لمسودة الاسترجاع.
  Future<void> _clearRecovery() async {
    if (_recovery != null) return;
    _savedJson = _buildCurrentAst().toJsonString();
    try {
      await widget.draftStore?.clear();
    } catch (_) {}
  }

  void _restoreRecovery() {
    try {
      _replaceDraft(DocumentAst.fromJsonString(_recovery!));
    } catch (_) {
      _setStatus('مسودة الاسترجاع تالفة.');
    }
    setState(() => _recovery = null);
  }

  Future<void> _discardRecovery() async {
    setState(() => _recovery = null);
    try {
      await widget.draftStore?.clear();
    } catch (_) {}
  }

  void _replaceDraft(DocumentAst ast) {
    final old = _draft;
    setState(() {
      _draft = EditorDraft(ast);
      _titleCtrl.text = ast.title;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Future<String?> _pickImage() async {
    try {
      final picked = await widget.saf.pickDocument();
      if (picked == null || !mounted) return null;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (d) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تأكيد التخويل'),
            content: const Text(
                'أؤكد أنني مخوّل باستخدام هذه الصورة أو هذا التوقيع في المستند.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('إلغاء'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('أؤكد'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return null;
      return base64Encode(await const ImageImportService().toJpeg(picked.bytes));
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (_) {
      _setStatus('تعذر إدراج الصورة.');
    }
    return null;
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

  DocumentAst _buildCurrentAst() => _draft.toAst(_titleCtrl.text.trim());

  String get _fileBaseName {
    final name =
        _titleCtrl.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '_');
    return name.isEmpty ? 'document' : name;
  }

  static const _mimeTypes = {
    'pdf': 'application/pdf',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'txt': 'text/plain',
    'rtf': 'application/rtf',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'csv': 'text/csv',
    'png': 'image/png',
    'jpg': 'image/jpeg',
  };

  bool _mayExport() {
    if (widget.guard.can(AppPermission.documentExport)) return true;
    _setStatus('لا تملك صلاحية تصدير المستندات أو طباعتها.');
    return false;
  }

  Future<void> _export(DocumentExportFormat format) async {
    if (!_mayExport()) return;
    if (format == DocumentExportFormat.png ||
        format == DocumentExportFormat.jpg) {
      await _exportImage(format);
      return;
    }
    try {
      final bytes = DocumentFormatRouter.exportAst(_buildCurrentAst(), format);
      final saved = await widget.saf.saveExportFile(
        fileName: '$_fileBaseName.${format.extension}',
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
      await _clearRecovery();
      _setStatus('حُفظت نسخة في مستندات الخزينة.');
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (e) {
      _setStatus('تعذر الحفظ: $e');
    }
  }

  Future<void> _print() async {
    if (!_mayExport()) return;
    if (!await ReauthGate.confirm()) return;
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

  /// يصدّر صفحة واحدة كصورة برسم ملف PDF نفسه محلياً.
  Future<void> _exportImage(DocumentExportFormat format) async {
    if (!_mayExport()) return;
    try {
      final pdf = DocumentFormatRouter.exportAst(
        _buildCurrentAst(),
        DocumentExportFormat.pdf,
      );
      const renderer = PdfRenderService();
      final count = await renderer.pageCount(pdf);
      var page = 0;
      if (count > 1) {
        if (!mounted) return;
        final chosen = await showDialog<int>(
          context: context,
          builder: (d) => SimpleDialog(
            title: const Text('اختر الصفحة'),
            children: [
              for (var i = 0; i < count; i++)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(d, i),
                  child: Text('صفحة ${i + 1}'),
                ),
            ],
          ),
        );
        if (chosen == null) return;
        page = chosen;
      }
      final image = await renderer.renderPage(
        pdf,
        page,
        jpeg: format == DocumentExportFormat.jpg,
      );
      final saved = await widget.saf.saveExportFile(
        fileName: '$_fileBaseName-${page + 1}.${format.extension}',
        mimeType: _mimeTypes[format.extension]!,
        bytes: image,
      );
      if (saved) widget.onExported?.call(format, image);
      _setStatus(saved ? 'تم حفظ الصورة.' : 'أُلغي الحفظ.');
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (e) {
      _setStatus('تعذر تصدير الصورة: $e');
    }
  }

  /// يحفظ المستند بصيغته الداخلية ليُعاد فتحه أو استخدامه كقالب.
  Future<void> _saveDraftFile() async {
    if (!_mayExport()) return;
    try {
      final saved = await widget.saf.saveExportFile(
        fileName: '$_fileBaseName.legaldraft',
        mimeType: 'application/octet-stream',
        bytes: Uint8List.fromList(
          utf8.encode(_buildCurrentAst().toJsonString()),
        ),
      );
      if (saved) await _clearRecovery();
      _setStatus(saved ? 'حُفظ القالب.' : 'أُلغي الحفظ.');
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (e) {
      _setStatus('تعذر الحفظ: $e');
    }
  }

  Future<void> _openDraftFile() async {
    try {
      final picked = await widget.saf.pickDocument();
      if (picked == null) return;
      final imported = OfficeImporter.import(picked.name, picked.bytes);
      if (!mounted) return;
      // المحتوى الحالي يُحفظ للاسترجاع قبل استبداله.
      await _saveRecovery();
      if (!mounted) return;
      _replaceDraft(imported.ast);
      if (imported.warnings.isNotEmpty) {
        _setStatus(imported.warnings.join('\n'));
      }
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (_) {
      _setStatus('تعذر فتح الملف.');
    }
  }

  Future<void> _saveOcrCorrection() async {
    if (_ocrDoc == null || _ocrRepo == null) return;
    try {
      final updated = await _ocrRepo!.saveCorrectedText(
        textId: _ocrDoc!.textId,
        correctedText: _ocrCorrectionCtrl.text,
      );
      setState(() => _ocrDoc = updated);
      _setStatus('تم حفظ النص المصحَّح مع بقاء النص الخام محفوظاً.');
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    }
  }

  /// المعاينة ترسم ملف PDF الفعلي، فما يظهر هو ما يُطبع.
  Future<void> _showPrintPreview() async {
    try {
      final pdf = DocumentFormatRouter.exportAst(
        _buildCurrentAst(),
        DocumentExportFormat.pdf,
      );
      const renderer = PdfRenderService();
      final count = await renderer.pageCount(pdf);
      if (!mounted) return;
      // تُرسم كل صفحة مرة واحدة عند ظهورها.
      final pages = <int, Future<Uint8List>>{};
      await showDialog<void>(
        context: context,
        builder: (d) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('معاينة قبل الطباعة ($count صفحة)'),
            content: SizedBox(
              width: 480,
              height: 520,
              child: ListView.builder(
                itemCount: count,
                itemBuilder: (_, i) => FutureBuilder<Uint8List>(
                  future: pages.putIfAbsent(i, () => renderer.renderPage(pdf, i)),
                  builder: (_, snap) => Card(
                    child: snap.hasData
                        ? Image.memory(snap.data!)
                        : SizedBox(
                            height: 200,
                            child: Center(
                              child: snap.hasError
                                  ? const Text('تعذر رسم الصفحة')
                                  : const CircularProgressIndicator(),
                            ),
                          ),
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(d).pop(),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ),
      );
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (e) {
      _setStatus('تعذرت المعاينة: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: PaneAppBar(
            title: const Text('محرّر المستندات'),
            bottom: const TabBar(
              tabs: [
                Tab(text: 'المحرّر'),
                Tab(text: 'استخراج OCR'),
                Tab(text: 'مشتقات الصور'),
              ],
            ),
            actions: [
              TextButton.icon(
                onPressed: _openStudio,
                icon: const Icon(AppIcons.editDocument),
                label: const Text('استوديو الورقة'),
              ),
              if (widget.onSaveToVault != null)
                IconButton(
                  tooltip: 'حفظ في الخزينة',
                  onPressed: _saveToVault,
                  icon: const Icon(AppIcons.saveOutlined),
                ),
              PopupMenuButton<DocumentExportFormat>(
                tooltip: 'تصدير المستند',
                icon: const Icon(AppIcons.downloadOutlined),
                onSelected: _export,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: DocumentExportFormat.pdf, child: Text('PDF — طباعة')),
                  PopupMenuItem(value: DocumentExportFormat.docx, child: Text('DOCX — Word')),
                  PopupMenuItem(value: DocumentExportFormat.txt, child: Text('TXT — نص بسيط')),
                  PopupMenuItem(value: DocumentExportFormat.rtf, child: Text('RTF — منسق')),
                  PopupMenuItem(value: DocumentExportFormat.xlsx, child: Text('XLSX — جداول')),
                  PopupMenuItem(value: DocumentExportFormat.csv, child: Text('CSV — بيانات')),
                  PopupMenuItem(value: DocumentExportFormat.png, child: Text('PNG — صفحة كصورة')),
                  PopupMenuItem(value: DocumentExportFormat.jpg, child: Text('JPG — صفحة كصورة')),
                ],
              ),
              PopupMenuButton<VoidCallback>(icon: const Icon(AppIcons.moreVert), 
                tooltip: 'المزيد',
                onSelected: (run) => run(),
                itemBuilder: (_) => [
                  PopupMenuItem(value: _openDraftFile, child: const Text('فتح قالب أو DOCX أو XLSX')),
                  PopupMenuItem(value: _saveDraftFile, child: const Text('حفظ كقالب')),
                  PopupMenuItem(value: _showPrintPreview, child: const Text('معاينة قبل الطباعة')),
                  PopupMenuItem(value: _print, child: const Text('طباعة')),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              if (_recovery != null)
                MaterialBanner(
                  content: const Text('توجد مسودة محفوظة تلقائياً.'),
                  actions: [
                    TextButton(
                      onPressed: _restoreRecovery,
                      child: const Text('استعادة'),
                    ),
                    TextButton(
                      style: AppButtonStyles.dangerText(context),
                      onPressed: _discardRecovery,
                      child: const Text('حذفها'),
                    ),
                  ],
                ),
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

  /// يفتح استوديو الورقة فوق كل عناصر التنقل.
  void _openStudio() {
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => PaperStudioScreen(
        initialAst: _buildCurrentAst(),
        pickImage: _pickImage,
        onChanged: (ast) {
          if (mounted) _replaceDraft(ast);
        },
        onSave: widget.onSaveToVault == null ? null : _saveToVault,
        onExport: (f) => switch (f) {
          'print' => _print(),
          'docx' => _export(DocumentExportFormat.docx),
          _ => _export(DocumentExportFormat.pdf),
        },
      ),
    ));
  }

  Widget _buildEditorTab() => BlockEditor(
        key: ObjectKey(_draft),
        draft: _draft,
        title: _titleCtrl,
        pickImage: _pickImage,
      );

  /// يضيف النص المصحح كفقرات في آخر المستند دون حذف ما فيه.
  void _appendOcrToEditor() {
    setState(() {
      for (final p in OcrTextProcessor.splitIntoParagraphs(_ocrCorrectionCtrl.text)) {
        final dir = p.detectedLanguage.direction;
        _draft.blocks.add(EditableBlock(DocumentBlock(
          kind: BlockKind.paragraph,
          text: p.text,
          direction: dir,
          align: dir == 'rtl' ? TextAlignMode.right : TextAlignMode.left,
        )));
      }
    });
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
      child: Flex(
        direction: MediaQuery.sizeOf(context).width < 700
            ? Axis.vertical
            : Axis.horizontal,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // اللوحة اليمنى: الفقرات المرقمة المكتشفة واللغة
          Expanded(
            flex: 2,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'المستند الأصلي: ${doc.sourceDocumentId}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'اللغة: ${doc.detectedLanguage.labelAr} • المحرك: ${doc.engine} • الحالة: ${doc.isReviewed ? "تمت المراجعة" : "غير مراجع"}',
                      style: const TextStyle(fontSize: 12, color: kHintGrey),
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
                              child: Text('${p.index}', style: const TextStyle(fontSize: 12)),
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
          const SizedBox(width: 8, height: 8),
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
                      icon: const Icon(AppIcons.saveOutlined),
                      label: const Text('حفظ التصحيح'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: _ocrCorrectionCtrl.text),
                        );
                        _setStatus('تم نسخ النص إلى الحافظة.');
                      },
                      icon: const Icon(AppIcons.copy),
                      label: const Text('نسخ النص'),
                    ),
                    OutlinedButton(
                      onPressed: () => _ocrCorrectionCtrl.text =
                          OcrTextProcessor.cleanArabic(_ocrCorrectionCtrl.text),
                      child: const Text('تنظيف النص'),
                    ),
                    OutlinedButton(
                      onPressed: () => _ocrCorrectionCtrl.text =
                          OcrTextProcessor.reflowLines(_ocrCorrectionCtrl.text),
                      child: const Text('دمج الأسطر إلى فقرات'),
                    ),
                    Builder(
                      builder: (tabContext) => OutlinedButton(
                        onPressed: () {
                          _appendOcrToEditor();
                          DefaultTabController.of(tabContext).animateTo(0);
                        },
                        child: const Text('إضافة إلى المحرر'),
                      ),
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
  Future<void> _editVaultImage(BuildContext tabContext, {bool fromDevice = false}) async {
    final open = widget.open!;
    final tabs = DefaultTabController.of(tabContext);
    try {
      final repo = DocumentRepository(open.db, open.session, widget.guard);
      DocumentRecord? doc;
      if (fromDevice) {
        final picked = await widget.saf.pickDocument();
        if (picked == null) return;
        if (!picked.mimeType.startsWith('image/')) {
          _setStatus('اختر ملف صورة.');
          return;
        }
        // يُحفظ الأصل مشفراً في الخزينة قبل أي تعديل.
        doc = await repo.importOriginal(
          originalName: picked.name,
          bytes: picked.bytes,
          mimeType: picked.mimeType,
          source: 'android_saf',
        );
      } else {
      final images = (await repo.list())
          .where((d) => d.mimeType.startsWith('image/'))
          .toList();
      if (!mounted) return;
      if (images.isEmpty) {
        _setStatus('لا توجد صور. استورد صورة من شاشة المستندات أولاً.');
        return;
      }
      doc = await showDialog<DocumentRecord>(
        context: context,
        builder: (d) => SimpleDialog(title: const Text('اختر صورة'), children: [
          for (final image in images)
            SimpleDialogOption(
                onPressed: () => Navigator.pop(d, image),
                child: Text(image.originalName)),
        ]),
      );
      }
      final target = doc; // final كي تصح داخل الدالة المجهولة
      if (target == null) return;
      final bytes = Uint8List.fromList(await repo.readVerifiedOriginal(target.documentId));
      if (!mounted) return;
      final textId = await Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => ImageDerivativeEditorScreen(
          open: open,
          documentId: target.documentId,
          originalName: target.originalName,
          initialBytes: bytes,
        ),
      ));
      if (textId == null) return;
      final result = await _ocrRepo!.getOcrDocument(textId);
      if (!mounted) return;
      setState(() {
        _ocrDoc = result;
        _ocrCorrectionCtrl.text = result.effectiveText;
      });
      tabs.animateTo(1);
    } on AppError catch (e) {
      _setStatus(e.messageAr);
    } catch (_) {
      _setStatus('تعذّر فتح الصورة.');
    }
  }

  Widget _buildImageFilterTab() {
    if (widget.open == null) {
      return const Center(child: Text('افتح الخزينة لتحرير الصور.'));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            'عدّل صورة من الخزينة ثم استخرج نصها إلى هذا المستند. الأصل لا يتغير.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Builder(
            builder: (tabContext) => FilledButton(
              onPressed: () => _editVaultImage(tabContext),
              child: const Text('اختيار صورة من الخزينة'),
            ),
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (tabContext) => OutlinedButton(
              onPressed: () => _editVaultImage(tabContext, fromDevice: true),
              child: const Text('استيراد صورة من الجهاز'),
            ),
          ),
        ]),
      ),
    );
  }
}
