import '../../../../core/theme/device_prefs.dart';
import 'package:legaldesk/core/format/display_format.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../../document_editor/domain/draft_store.dart';
import 'package:drift/drift.dart' show Variable;
import '../../../vault_tools/vault_tools.dart';
import '../../../../core/security/reauth_gate.dart';
import '../../../../core/platform/pdf_render_service.dart';
import '../../../documents/data/document_classification_repository.dart';
import '../../../documents/domain/document_classification.dart';
import '../../../documents/presentation/document_preview_screen.dart';
import '../../../documents/presentation/blank_page_dialog.dart';
import '../../../documents/presentation/my_documents_screen.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../../../image_editor/data/image_derivative_repository.dart';
import '../../../image_editor/domain/image_annotation_models.dart';
import 'package:flutter/material.dart';
import '../../../documents/data/document_operations_repository.dart';
import '../../../document_editor/presentation/unified_ocr_editor_screen.dart';
import '../../../ocr/data/ocr_workspace_repository.dart';
import '../../../ocr/data/tesseract_ocr_and_benchmark.dart';
import '../../../ocr/domain/ocr_document_models.dart';
import '../../../ocr/domain/ocr_engine.dart';
import '../../../../core/backup/backup.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/storage/saf_service.dart';
import '../../../../core/platform/image_import_service.dart';
import 'package:flutter/services.dart';
import '../../../archive/data/archive_repository.dart';
import '../../../documents/data/document_repository.dart';
import '../../../documents/domain/document_record.dart';
import '../../../image_editor/presentation/image_derivative_editor_screen.dart';
import '../vault_home_screen.dart';
import '../../../image_editor/presentation/image_merge_screen.dart';
import '../../../documents/presentation/document_extras.dart';

/// إجراء يُنفَّذ فور فتح الشاشة، من قائمة «إنشاء».
enum DocumentsAction { add, scan }

/// شاشة المستندات الأصلية + استيراد وتصدير عبر Android SAF (Document Picker).
class DocumentsSafScreen extends StatefulWidget {
  const DocumentsSafScreen({
    super.key,
    required this.open,
    this.saf = const MethodChannelSafService(),
    this.initialAction,
  });

  final OpenVault open;
  final SafService saf;
  final DocumentsAction? initialAction;

  @override
  State<DocumentsSafScreen> createState() => _DocumentsSafScreenState();
}

class _DocumentsSafScreenState extends State<DocumentsSafScreen> {
  @override
  void initState() {
    super.initState();
    _runInitialAction();
  }

  late final PermissionGuard _guard = widget.open.guard;
  late final DocumentRepository _docsRepo =
      DocumentRepository(widget.open.db, widget.open.session, _guard);
  late final ArchiveRepository _archiveRepo =
      ArchiveRepository(widget.open.db, _guard);

  late final DocumentOperationsRepository _opsRepo =
      DocumentOperationsRepository(widget.open.db, _guard,
          session: widget.open.session);
  late final OcrWorkspaceRepository _ocrRepo =
      OcrWorkspaceRepository(widget.open.db, _guard);

  bool _busy = false;
  late Future<List<DocumentRecord>> _docsFuture = _load();
  (String, String)? _folder; // المجلد المعروض
  bool _showArchived = false;
  static const _pdf = PdfRenderService();

  Future<void> _openOrShare(DocumentRecord doc, bool share) => _run(() async {
        _guard.require(AppPermission.documentExport);
        final ok = await choose(context, 'ستُنشأ نسخة مؤقتة غير مشفرة لتطبيق آخر',
            const [(true, 'متابعة'), (false, 'إلغاء')]);
        if (ok != true || !await ReauthGate.confirm()) return null;
        final bytes = Uint8List.fromList(await _docsRepo.readVerifiedOriginal(doc.documentId));
        await widget.open.db.logAudit(
            action: share ? 'document.share' : 'document.open_external',
            entityType: 'document',
            entityId: doc.documentId,
            actorId: widget.open.userId);
        await platformChannel.invokeMethod('openOrShare', {
          'fileName': doc.originalName,
          'mimeType': doc.mimeType,
          'bytes': bytes,
          'share': share,
        });
        return null;
      });

  Future<void> _fields(DocumentRecord doc) => _run(() async {
        await editCustomFields(
          context,
          widget.open,
          doc.documentId,
          (key, label) => _archiveRepo.defineCustomField(
              entityType: 'document', fieldKey: key, labelAr: label),
          (fieldId, value) => _archiveRepo.setCustomFieldValue(
              entityType: 'document',
              entityId: doc.documentId,
              fieldId: fieldId,
              value: value),
        );
        return null;
      });

  Future<void> _versions(DocumentRecord doc) => _run(() async {
        final rows = await widget.open.db.customSelect(
          'SELECT version_id, version_kind, created_at FROM document_versions '
          'WHERE document_id = ? ORDER BY created_at DESC',
          variables: [Variable.withString(doc.documentId)],
        ).get();
        if (rows.isEmpty) return 'لا توجد إصدارات سابقة.';
        if (!mounted) return null;
        final id = await choose(context, 'استعادة إصدار', [
          for (final r in rows)
            (r.data['version_id'] as String, '${r.data['version_kind']} — ${r.data['created_at']}'),
        ]);
        if (id == null) return null;
        await _opsRepo.restoreDocumentVersion(documentId: doc.documentId, sourceVersionId: id);
        return 'استُعيد الإصدار.';
      });

  Future<void> _folderAction(String action) async {
    final folder = _folder!;
    final input = await askDialog(
        context, action == 'rename' ? 'الاسم الجديد للمجلد' : 'سبب حذف المجلد');
    if (input == null || input.trim().isEmpty) return;
    await _run(() async {
      if (action == 'rename') {
        await _opsRepo.renameFolder(folder.$1, input);
        _folder = (folder.$1, input.trim());
        return 'تغير اسم المجلد.';
      }
      final result = await _opsRepo.safeDeleteFolder(folderId: folder.$1, reason: input);
      if (!result.deleted) return 'لم يُحذف: المجلد يحوي مستندات مرتبطة.';
      _folder = null;
      return 'حُذف المجلد.';
    });
  }

  int _limit = 50;

  Future<List<DocumentRecord>> _load() => _docsRepo.page(
      folderId: _folder?.$1, archived: _showArchived, limit: _limit);

  void _refresh() {
    _docsFuture = _load();
  }

  Future<void> _browse() async {
    final folders = await _opsRepo.listFolders();
    if (!mounted) return;
    final chosen = await _pick<(String, String)>('عرض',
        [('', 'كل المستندات'), ('@', 'الأرشيف'), ...folders], (f) => f.$2);
    if (chosen == null || !mounted) return;
    setState(() {
      _showArchived = chosen.$1 == '@';
      _folder = chosen.$1.isEmpty || chosen.$1 == '@' ? null : chosen;
      _refresh();
    });
  }

  Future<void> _preview(DocumentRecord doc) async {
    await _run(() async {
      final bytes = Uint8List.fromList(await _docsRepo.readVerifiedOriginal(doc.documentId));
      if (!mounted) return null;
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            DocumentPreviewScreen(name: doc.originalName, mimeType: doc.mimeType, bytes: bytes),
      ));
      return null;
    });
  }

  Future<void> _archiveOrRestore(DocumentRecord doc) => _run(() async {
        if (_showArchived) {
          await _opsRepo.setDocumentPinned(doc.documentId, false); // يعيد الحالة إلى active
          return 'أعيد المستند من الأرشيف.';
        }
        await _opsRepo.archiveDocument(doc.documentId);
        return 'أُرشف المستند.';
      });

  Future<void> _copy(DocumentRecord doc) => _run(() async {
        await _opsRepo.copyDocument(sourceDocumentId: doc.documentId);
        return 'أُنشئت نسخة.';
      });

  Future<void> _classify(DocumentRecord doc) async {
    final c = await _pick('تصنيف المستند', DocumentClassification.values, (e) => e.labelAr);
    if (c == null) return;
    await _run(() async {
      await DocumentClassificationRepository(widget.open.db, _guard)
          .classifyDocument(documentId: doc.documentId, classification: c);
      return 'حُفظ التصنيف.';
    });
  }

  Future<void> _tag(DocumentRecord doc) async {
    final current = await _archiveRepo.listTagsForDocument(doc.documentId);
    if (!mounted) return;
    final tag = await askDialog(context,
        current.isEmpty ? 'وسم جديد' : 'وسم جديد (الحالية: ${current.join('، ')})');
    if (tag == null || tag.trim().isEmpty) return;
    await _run(() async {
      await _archiveRepo.tagDocument(doc.documentId, tag.trim());
      return 'أضيف الوسم.';
    });
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    String? msg;
    try {
      msg = await action();
    } on AppError catch (e) {
      msg = e.messageAr;
    } on PlatformException catch (e) {
      msg = e.message ?? 'فشلت العملية';
    } catch (_) {
      msg = 'فشلت العملية';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refresh();
    });
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// ينشئ ورقة بالمقاس المختار في الخزينة ويفتحها في المحرر.
  Future<void> _newBlankPage() async {
    final spec = await askBlankPage(context);
    if (spec == null || !mounted) return;
    DocumentRecord? created;
    await _run(() async {
      final png = await renderBlankPage(spec);
      created = await _docsRepo.importOriginal(
        // المقاس في الاسم ليُطبع بحجمه الصحيح.
        originalName:
            'ورقة-${spec.widthMm.round()}x${spec.heightMm.round()}mm-${DateTime.now().millisecondsSinceEpoch}.png',
        bytes: png,
        mimeType: 'image/png',
        source: 'blank_page',
      );
      return 'أُنشئت ورقة جديدة.';
    });
    if (created != null && mounted) await _editImage(created!);
  }

  void _runInitialAction() {
    final action = widget.initialAction;
    if (action == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (action) {
        case DocumentsAction.add:
          _showAddSheet();
        case DocumentsAction.scan:
          _scanPages();
      }
    });
  }

  Future<void> _showAddSheet() async {
    final choice = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (icon, label, hint, run) in [
              (AppIcons.imageOutlined, 'تصوير ورقة بالكاميرا', 'صفحة واحدة تعدّلها لاحقاً', _capture),
              (AppIcons.pictureAsPdfOutlined, 'تصوير عدة صفحات إلى PDF', 'قص وتصحيح تلقائي', _scanPages),
              (AppIcons.uploadFile, 'استيراد ملف من الهاتف', 'صورة أو PDF أو أي ملف', _importViaSaf),
              (AppIcons.editDocument, 'ورقة فارغة', 'A4 أو A5 مع ترويستك', _newBlankPage),
              (AppIcons.pictureAsPdfOutlined, 'دمج صور في PDF', 'من الصور المحفوظة', _mergeImages),
            ])
              ListTile(
                  leading: Icon(icon),
                  title: Text(label),
                  subtitle: Text(hint),
                  onTap: () => Navigator.pop<VoidCallback>(c, () => run())),
          ]),
        ),
      ),
    );
    choice?.call();
  }

  Future<Uint8List?> _takePhoto() async {
    MethodChannelSafService.busy = true;
    Uint8List? raw;
    try {
      raw = await const MethodChannel('com.legaldesk.sudan/saf')
          .invokeMethod<Uint8List>('captureImage');
    } finally {
      MethodChannelSafService.busy = false;
    }
    if (raw == null) return null;
    return const ImageImportService().toJpeg(raw);
  }

  Future<void> _scanPages() =>
      _run(() => scanPagesToPdf(context, widget.open, _docsRepo, _takePhoto));

  Future<void> _capture() async {
    await _run(() async {
      final jpeg = await _takePhoto();
      if (jpeg == null || !mounted) return null;
      final name = (await askDialog(context, 'اسم الورقة ووصفها'))?.trim();
      final stamp = DateTime.now().toIso8601String().substring(0, 16);
      await _docsRepo.importOriginal(
        originalName: '${name == null || name.isEmpty ? 'ورقة $stamp' : name}.jpg',
        bytes: jpeg,
        mimeType: 'image/jpeg',
        source: 'camera',
      );
      return 'حُفظت الورقة مشفرة. افتحها لتعديل المنظور.';
    });
  }

  Future<void> _importViaSaf() async {
    await _run(() async {
      final picked = await widget.saf.pickDocument();
      if (picked == null) return null;
      final doc = await _docsRepo.importOriginal(
        originalName: picked.name,
        bytes: picked.bytes,
        mimeType: picked.mimeType,
        source: 'android_saf',
      );
      final dups = await _archiveRepo.findDuplicateDocumentsBySha256(doc.sha256);
      if (dups.length > 1) {
        return 'تم الاستيراد (تنبيه: توجد نسخة مطابقة رقمياً في الخزينة).';
      }
      return 'تم استيراد الأصل وحفظه مشفراً ببصمة SHA-256.';
    });
  }

  Future<void> _exportBackupViaSaf() async {
    final pass = await askDialog(
      context,
      'كلمة مرور النسخة للتصدير الخارجي (8 أحرف على الأقل)',
      hide: true,
    );
    if (pass == null) return;
    await _run(() async {
      _guard.require(AppPermission.backupCreate);
      final res = await createBackup(widget.open.session, widget.open.db, pass);
      final ok = await widget.saf.saveExportFile(
        fileName: 'legaldesk-backup-${DateTime.now().millisecondsSinceEpoch}.ldb',
        mimeType: 'application/octet-stream',
        bytes: Uint8List.fromList(res.bytes),
      );
      return ok ? 'تم تصدير النسخة المشفرة عبر SAF.' : 'أُلغي التصدير.';
    });
  }

  Future<void> _verifyAndExportDoc(DocumentRecord doc) async {
    await _run(() async {
      _guard.require(AppPermission.documentExport);
      final clear = await _docsRepo.readVerifiedOriginal(doc.documentId);
      final ok = await widget.saf.saveExportFile(
        fileName: doc.originalName,
        mimeType: doc.mimeType,
        bytes: Uint8List.fromList(clear),
      );
      return ok
          ? 'تم التحقق من البصمة وتصدير النسخة.'
          : 'البصمة سليمة (أُلغي التصدير).';
    });
  }

  Future<void> _mergeImages() => _run(() async {
        final images = (await _docsRepo.list())
            .where((d) => d.mimeType.startsWith('image/'))
            .toList()
            .reversed
            .toList();
        if (images.isEmpty) return 'لا توجد صور في الخزينة.';
        if (!mounted) return null;
        return Navigator.of(context).push<String>(MaterialPageRoute(
          builder: (_) => ImageMergeScreen(open: widget.open, images: images),
        ));
      });

  Future<void> _editImage(DocumentRecord doc) async {
    try {
      final bytes = await _docsRepo.readVerifiedOriginal(doc.documentId);
      if (!mounted) return;
      final textId = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => ImageDerivativeEditorScreen(
            open: widget.open,
            documentId: doc.documentId,
            originalName: doc.originalName,
            initialBytes: Uint8List.fromList(bytes),
          ),
        ),
      );
      if (textId != null) {
        final result = await _ocrRepo.getOcrDocument(textId);
        if (mounted) await _openText(result);
      }
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّرت قراءة الصورة الأصلية.')),
        );
      }
    }
  }

  Future<void> _softDelete(DocumentRecord doc) async {
    final reason = await askDialog(context, 'سبب نقل المستند إلى السلة');
    if (reason == null || reason.trim().isEmpty) return;
    await _run(() async {
      await _archiveRepo.softDeleteDocument(
        documentId: doc.documentId,
        reason: reason,
      );
      return 'نُقل المستند إلى سلة المحذوفات.';
    });
  }

  Future<T?> _pick<T>(String title, List<T> values, String Function(T) label) => showDialog<T>(
        context: context,
        builder: (d) => SimpleDialog(title: Text(title), children: [
          for (final v in values)
            SimpleDialogOption(onPressed: () => Navigator.pop(d, v), child: Text(label(v))),
        ]),
      );

  Future<void> _openText(OcrTextDocument doc) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => UnifiedOcrEditorScreen(
        guard: widget.open.guard,
        onSaveToVault: saveDraftToVault(widget.open),
        open: widget.open,
 draftStore: VaultDraftStore(widget.open.session, widget.open.userId),
        initialDocumentTitle: 'نص مستخرج',
        initialAst: OcrTextProcessor.toDocumentAst(doc, title: 'نص مستخرج'),
        ocrTextId: doc.textId,
        ocrWorkspace: _ocrRepo,
      ),
    ));
  }

  Future<void> _runOcr(DocumentRecord doc) async {
    final preferred = DevicePrefs.ocrLanguage;
    final lang = preferred.isNotEmpty ? preferred : await _pick(
        'لغة المستند',
        const ['ara', 'eng', 'ara+eng'],
        (l) => l == 'ara'
            ? 'العربية'
            : l == 'eng'
                ? 'الإنجليزية'
                : 'عربي وإنجليزي معاً');
    if (lang == null) return;
    // النسخ المشروحة مستبعدة كي لا تُقرأ الملاحظات كأنها من المستند.
    final versions = ImageDerivativeRepository(widget.open.db, _guard);
    ImageDerivativeRecord? enhanced;
    if (doc.mimeType.startsWith('image/')) {
      final copies = (await versions.listDerivatives(doc.documentId))
          .where((v) => v.derivativeKind == ImageDerivativeKind.workingCopy);
      if (copies.isNotEmpty && mounted) {
        final use = await _pick('مصدر القراءة', const [true, false],
            (v) => v ? 'أحدث نسخة محسّنة' : 'الصورة الأصلية');
        if (use == null) return;
        if (use) enhanced = copies.first;
      }
    }
    final source = enhanced; // final كي تصح ترقية النوع داخل الدالة
    String? textId;
    await _run(() async {
      final bytes = Uint8List.fromList(await _docsRepo.readVerifiedOriginal(doc.documentId));
      final repo = OcrAndDerivativeRepository(widget.open.db, widget.open.session);
      final isPdf = doc.mimeType == 'application/pdf';
      final pages = isPdf ? await _pdf.pageCount(bytes) : 1;
      var image = bytes;
      if (!isPdf) {
        image = source == null
            ? await _upright(bytes)
            : Uint8List.fromList(await versions.readVerifiedVersion(
                widget.open.session, source.versionId));
      }
      for (var i = 0; i < pages; i++) {
        final id = await repo.runAndSaveOcr(
          engine: const MethodChannelTesseractOcrEngine(),
          documentId: doc.documentId,
          imageBytes: isPdf ? await _pdf.renderPage(bytes, i) : image,
          language: lang,
          pageNo: i + 1,
          versionId: source?.versionId,
        );
        textId ??= id;
      }
      return pages > 1 ? 'استُخرج نص $pages صفحة؛ بقية الصفحات في «النصوص المستخرجة».' : null;
    });
    if (textId == null || !mounted) return;
    final result = await _ocrRepo.getOcrDocument(textId!);
    if (mounted) await _openText(result);
  }

  /// Tesseract يتجاهل دوران EXIF، ففك Flutter يطبقه قبل القراءة.
  Future<Uint8List> _upright(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    return data!.buffer.asUint8List();
  }

  Future<void> _showTexts(DocumentRecord doc) async {
    final texts = await _ocrRepo.listOcrForDocument(doc.documentId);
    if (!mounted) return;
    if (texts.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('لا توجد نصوص مستخرجة.')));
      return;
    }
    final chosen = await _pick('النصوص المستخرجة', texts, (t) {
      final cer = t.isReviewed
          ? ' — خطأ الأحرف ${(OcrBenchmarkRunner.computeCer(t.effectiveText, t.rawText) * 100).toStringAsFixed(1)}%'
          : '';
      return 'صفحة ${t.pageNo} — ${t.createdAt}$cer';
    });
    if (chosen != null && mounted) await _openText(chosen);
  }

  Future<void> _rename(DocumentRecord doc) async {
    final name = await askDialog(context, 'الاسم الجديد (مع الامتداد)');
    if (name == null || name.trim().isEmpty) return;
    await _run(() async {
      await _opsRepo.editDocumentDetails(documentId: doc.documentId, newName: name);
      return 'تمت إعادة التسمية.';
    });
  }

  Future<void> _move(DocumentRecord doc) async {
    final folders = await _opsRepo.listFolders();
    if (!mounted) return;
    final chosen = await _pick<(String, String)>(
        'إضافة إلى مجلد', [...folders, ('', '+ مجلد جديد')], (f) => f.$2);
    if (chosen == null || !mounted) return;
    var folderId = chosen.$1;
    String? name;
    if (folderId.isEmpty) {
      name = await askDialog(context, 'اسم المجلد');
      if (name == null || name.trim().isEmpty) return;
    }
    await _run(() async {
      if (name != null) folderId = await _opsRepo.createFolder(name: name);
      await _opsRepo.moveDocumentToFolder(documentId: doc.documentId, toFolderId: folderId);
      return 'أضيف المستند إلى المجلد.';
    });
  }

  Future<void> _search() async {
    final query = await askDialog(context, 'بحث في المستندات والمجلدات');
    if (query == null || query.trim().isEmpty) return;
    final hits = await _opsRepo.globalSearch(query);
    final docs = await _docsRepo.list();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => SimpleDialog(title: Text('النتائج (${hits.length})'), children: [
        for (final h in hits)
          ListTile(
            leading: Icon(h.entityType == 'folder' ? AppIcons.folderOutlined : AppIcons.descriptionOutlined),
            title: Text(h.title),
            subtitle: h.subtitle == null ? null : Text(h.subtitle!),
            onTap: h.entityType != 'document'
                ? null
                : () {
                    Navigator.pop(d);
                    final match = docs.where((x) => x.documentId == h.entityId);
                    if (match.isNotEmpty) _verifyAndExportDoc(match.first);
                  },
          ),
      ]),
    );
  }

  Future<void> _showFingerprint(DocumentRecord d) => showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(d.originalName),
          content: SelectableText(d.sha256, textDirection: TextDirection.ltr),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PaneAppBar(
          keepTitle: _folder != null || _showArchived,
          title: Text(_folder?.$2 ?? (_showArchived ? 'الأرشيف' : 'المستندات')),
          actions: [
            if (_folder != null)
              PopupMenuButton<String>(
                icon: const Icon(AppIcons.editNote),
                onSelected: _folderAction,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('إعادة تسمية المجلد')),
                  PopupMenuItem(value: 'delete', child: Text('حذف المجلد')),
                ],
              ),
            IconButton(
              tooltip: 'المجلدات والأرشيف',
              icon: const Icon(AppIcons.folderOpen),
              onPressed: _busy ? null : _browse,
            ),
            IconButton(
              tooltip: 'مستنداتي',
              icon: const Icon(AppIcons.editDocument),
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => MyDocumentsScreen(open: widget.open))),
            ),
            IconButton(
              tooltip: 'بحث',
              icon: const Icon(AppIcons.search),
              onPressed: _busy ? null : _search,
            ),
            IconButton(
              tooltip: 'تصدير نسخة احتياطية خارجياً',
              icon: const Icon(AppIcons.saveAlt),
              onPressed: _busy ? null : _exportBackupViaSaf,
            ),
          ],
        ),
        body: _busy
            ? const Center(child: CircularProgressIndicator())
            : FutureBuilder<List<DocumentRecord>>(
                future: _docsFuture,
                builder: (_, snap) {
                  final list = snap.data ?? const <DocumentRecord>[];
                  if (list.isEmpty) {
                    return const EmptyState(art: Art.document, area: Area.docs, title: 'لا توجد مستندات هنا.', hint: 'استورد ملفاً من جهازك ليُحفظ مشفراً داخل الخزينة.');
                  }
                  return ListView(
                    children: [
                      for (final d in list)
                        ListTile(
                          leading: const Icon(AppIcons.insertDriveFileOutlined),
                          title: Text(d.originalName),
                          subtitle: Text(
                            '${fileKindLabel(d.mimeType)}، ${formatBytes(d.sizeBytes)}',
                          ),
                          onTap: () => _preview(d),
                          trailing: PopupMenuButton<String>(icon: const Icon(AppIcons.moreVert), 
                            onSelected: (v) {
                              if (v == 'hash') _showFingerprint(d);
                              if (v == 'export') _verifyAndExportDoc(d);
                              if (v == 'edit_image') _editImage(d);
                              if (v == 'trash') _softDelete(d);
                              if (v == 'ocr') _runOcr(d);
                              if (v == 'texts') _showTexts(d);
                              if (v == 'rename') _rename(d);
                              if (v == 'move') _move(d);
                              if (v == 'archive') _archiveOrRestore(d);
                              if (v == 'copy') _copy(d);
                              if (v == 'classify') _classify(d);
                              if (v == 'tag') _tag(d);
                              if (v == 'open') _openOrShare(d, false);
                              if (v == 'share') _openOrShare(d, true);
                              if (v == 'fields') _fields(d);
                              if (v == 'versions') _versions(d);
                            },
                            itemBuilder: (_) => [
                              for (final (k, label) in const [
                                ('open', 'فتح بتطبيق آخر'),
                                ('share', 'مشاركة'),
                                ('fields', 'الحقول المخصصة'),
                                ('versions', 'الإصدارات'),
                              ])
                                PopupMenuItem(value: k, child: Text(label)),
                              const PopupMenuItem(
                                value: 'export',
                                child: Text('تحقق وتصدير'),
                              ),
                              if (d.mimeType.startsWith('image/'))
                                const PopupMenuItem(
                                  value: 'edit_image',
                                  child: Text('تحرير الصورة'),
                                ),
                              if (d.mimeType.startsWith('image/') || d.mimeType == 'application/pdf') ...const [
                                PopupMenuItem(value: 'ocr', child: Text('استخراج النص (OCR)')),
                                PopupMenuItem(value: 'texts', child: Text('النصوص المستخرجة')),
                              ],
                              const PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
                              const PopupMenuItem(value: 'move', child: Text('إضافة إلى مجلد')),
                              const PopupMenuItem(value: 'copy', child: Text('إنشاء نسخة')),
                              const PopupMenuItem(value: 'classify', child: Text('تصنيف')),
                              const PopupMenuItem(value: 'tag', child: Text('إضافة وسم')),
                              const PopupMenuItem(value: 'hash', child: Text('بصمة الملف (SHA-256)')),
                              PopupMenuItem(
                                  value: 'archive',
                                  child: Text(_showArchived ? 'إلغاء الأرشفة' : 'أرشفة')),
                              const PopupMenuItem(
                                value: 'trash',
                                child: Text('نقل إلى السلة'),
                              ),
                            ],
                          ),
                        ),
                      if (list.length >= _limit)
                        TextButton(
                          onPressed: () => setState(() {
                            _limit += 50;
                            _refresh();
                          }),
                          child: const Text('عرض المزيد'),
                        ),
                    ],
                  );
                },
              ),
        floatingActionButton: ShellScope.createProvided(context)
            ? null
            : FloatingActionButton.extended(
          onPressed: _busy ? null : _showAddSheet,
          icon: const Icon(AppIcons.add),
          label: const Text('إضافة ورقة'),
        ),
      );
}
