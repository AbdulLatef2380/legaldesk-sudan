import 'package:legaldesk/core/design/app_button.dart';
import '../data/page_detector.dart';
import '../../../core/theme/device_prefs.dart';
import '../../ocr/domain/ocr_engine.dart';
import '../../ocr/data/tesseract_ocr_and_benchmark.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/permissions/rbac.dart';
import '../../../core/export/pdf_unicode_writer.dart';
import '../../../core/platform/device_service.dart';
import '../../../core/platform/image_import_service.dart';
import '../../../core/security/reauth_gate.dart';
import '../../document_editor/domain/document_ast.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/saf_service.dart';
import '../../../core/storage/vault.dart';
import '../../workspaces/presentation/vault_home_screen.dart';
import '../data/image_derivative_editor.dart';
import '../data/image_derivative_repository.dart';
import '../domain/image_annotation_models.dart';
import 'image_overlays.dart';
import 'signature_tools.dart';
import 'signature_library.dart';

typedef _Op = RawRgbaImage Function(RawRgbaImage src);

// دوال على المستوى الأعلى كي لا تلتقط الـisolate كائن الشاشة.
Future<RawRgbaImage> _inBackground(_Op op, RawRgbaImage src) =>
    Isolate.run(() => op(src));
_Op _brightness(int d) => (s) => ImageDerivativeEditor.adjustBrightness(s, d);
_Op _tilt(double d) => (s) => ImageDerivativeEditor.rotateByDegrees(s, d);
_Op _contrast(double f) => (s) => ImageDerivativeEditor.adjustContrast(s, f);
_Op _filter(ImageFilterPreset p) =>
    (s) => ImageDerivativeEditor.applyFilterPreset(s, p);
_Op _cropOp(int x, int y, int w, int h) =>
    (s) => ImageDerivativeEditor.crop(s, x: x, y: y, w: w, h: h);
_Op _warp(PerspectiveQuad q, int w, int h) => (s) =>
    ImageDerivativeEditor.perspectiveWarp(s, q, outWidth: w, outHeight: h);

/// شاشة تحرير الصور الحقيقية: تربط محرّك `ImageDerivativeEditor` (الذي كان
/// بلا أي واجهة مستخدم) بمستودع `ImageDerivativeRepository` لحفظ نسخ عمل
/// مشتقة جديدة — دون أي مساس بالأصل المصوَّر المشفَّر (6.2 / FR-017).
///
/// العمليات: تدوير، إضاءة، تباين، فلاتر، قص، تصحيح منظور بسحب الزوايا،
/// وتعليقات (ملاحظة/سهم/تعليق/تظليل) تُدمج في النسخة المشروحة فقط.
class ImageDerivativeEditorScreen extends StatefulWidget {
  const ImageDerivativeEditorScreen({
    super.key,
    required this.open,
    required this.documentId,
    required this.originalName,
    required this.initialBytes,
  });

  final OpenVault open;
  final String documentId;
  final String originalName;
  final Uint8List initialBytes;

  @override
  State<ImageDerivativeEditorScreen> createState() =>
      _ImageDerivativeEditorScreenState();
}

class _ImageDerivativeEditorScreenState
    extends State<ImageDerivativeEditorScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final ImageDerivativeRepository _repo =
      ImageDerivativeRepository(widget.open.db, _guard);
  VaultSession get _session => widget.open.session;

  RawRgbaImage? _original;
  RawRgbaImage? _working;
  final List<String> _opsApplied = [];
  final List<RawRgbaImage> _undo = []; // آخر 5 خطوات
  Uint8List? _previewPng;
  ImageFilterPreset _preset = ImageFilterPreset.none;

  double _cropLeft = 0, _cropTop = 0, _cropRight = 1, _cropBottom = 1;
  final _zoom = TransformationController();
  final Map<String, ui.Image> _stamps = {};
  int _group = 0; // 0 قص وتدوير، 1 تحسين، 2 تعليقات ومنظور
  String _savedMark = '|';
  String get _mark => '${_opsApplied.join(',')}|${_annotations.map((a) => '${a.id}:${a.start.x}:${a.start.y}').join()}';
  bool get _dirty => _mark != '|' && _mark != _savedMark;

  PerspectiveQuad? _quad; // غير null أثناء تصحيح المنظور
  ImageAnnotationKind? _tool; // غير null أثناء إضافة تعليق
  final List<ImageAnnotation> _annotations = [];

  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _decodeInitial();
  }

  Future<RawRgbaImage> _decodeToRaw(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) {
      throw const ValidationError('تعذّر فك ترميز الصورة.');
    }
    return RawRgbaImage(
      width: image.width,
      height: image.height,
      pixels: byteData.buffer.asUint8List(),
    );
  }

  Future<Uint8List> _rawToPng(RawRgbaImage img) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      img.pixels,
      img.width,
      img.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final uiImage = await completer.future;
    final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  Future<void> _decodeInitial() async {
    try {
      final raw = await _decodeToRaw(widget.initialBytes);
      final png = await _rawToPng(raw);
      if (!mounted) return;
      setState(() {
        _original = raw;
        _working = raw;
        _previewPng = png;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذّر فتح هذه الصورة للتحرير. قد تكون بصيغة غير مدعومة.';
        _loading = false;
      });
    }
  }

  Future<void> _apply(RawRgbaImage Function(RawRgbaImage src) op, String opName) async {
    if (_working == null || _busy) return;
    if (_annotations.isNotEmpty) {
      // تغيير الصورة بعد التعليق يزيح مواضع التعليقات.
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('احذف التعليقات أولاً ثم عدّل الصورة.')));
      return;
    }
    setState(() => _busy = true);
    try {
      final previous = _working!;
      final next = await _inBackground(op, previous);
      final png = await _rawToPng(next);
      if (!mounted) return;
      setState(() {
        _undo.add(previous);
        if (_undo.length > 5) _undo.removeAt(0);
        _working = next;
        _zoom.value = Matrix4.identity();
        _previewPng = png;
        _opsApplied.add(opName);
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر تطبيق العملية.')),
      );
    }
  }

  Future<void> _reset() async {
    if (_original == null) return;
    setState(() => _busy = true);
    final png = await _rawToPng(_original!);
    if (!mounted) return;
    setState(() {
      _working = _original;
      _previewPng = png;
      _opsApplied.clear();
      _undo.clear();
      _annotations.clear();
      _quad = null;
      _tool = null;
      _preset = ImageFilterPreset.none;
      _busy = false;
    });
  }

  Future<void> _undoLast() async {
    if (_undo.isEmpty || _busy || _annotations.isNotEmpty) return;
    setState(() => _busy = true);
    final previous = _undo.removeLast();
    final png = await _rawToPng(previous);
    if (!mounted) return;
    setState(() {
      _working = previous;
      _previewPng = png;
      _opsApplied.removeLast();
      _preset = ImageFilterPreset.none;
      _quad = null;
      _busy = false;
    });
  }

  Future<void> _openVersion(ImageDerivativeRecord v) async {
    try {
      final bytes = Uint8List.fromList(
          await _repo.readVerifiedVersion(_session, v.versionId));
      if (!mounted) return;
      final export = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(v.derivativeKind.labelAr),
          content: SizedBox(
              width: 360,
              height: 420,
              child: InteractiveViewer(child: Image.memory(bytes))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('تصدير')),
            FilledButton(
                onPressed: () => Navigator.pop(d),
                child: const Text('إغلاق')),
          ],
        ),
      );
      if (export != true) return;
      _guard.require(AppPermission.documentExport);
      final ok = await const MethodChannelSafService().saveExportFile(
        fileName: 'نسخة-${v.versionId.substring(0, 8)}.png',
        mimeType: 'image/png',
        bytes: bytes,
      );
      if (ok) {
        await widget.open.db.logAudit(
            action: 'image.derivative_export',
            entityType: 'document',
            entityId: widget.documentId,
            actorId: widget.open.userId,
            afterHash: v.sha256);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is AppError ? e.messageAr : 'تعذّر فتح النسخة.')));
    }
  }

  Future<void> _applyCrop() async {
    final src = _working;
    if (src == null) return;
    final x = (_cropLeft * src.width).round();
    final y = (_cropTop * src.height).round();
    final w = ((_cropRight - _cropLeft) * src.width).round();
    final h = ((_cropBottom - _cropTop) * src.height).round();
    if (w <= 0 || h <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('حدود القص غير صالحة.')),
      );
      return;
    }
    await _apply(
      _cropOp(x, y, w, h),
      'crop(${(_cropLeft * 100).round()}%,${(_cropTop * 100).round()}%,'
      '${(_cropRight * 100).round()}%,${(_cropBottom * 100).round()}%)',
    );
    if (mounted) {
      setState(() {
        _cropLeft = 0;
        _cropTop = 0;
        _cropRight = 1;
        _cropBottom = 1;
      });
    }
  }

  Future<void> _applyPerspective() async {
    final q = _quad, src = _working;
    if (q == null || src == null) return;
    double dist(NormalizedPoint a, NormalizedPoint b) => math.sqrt(
        math.pow((a.x - b.x) * src.width, 2) + math.pow((a.y - b.y) * src.height, 2));
    final w = math.max(dist(q.topLeft, q.topRight), dist(q.bottomLeft, q.bottomRight)).round();
    final h = math.max(dist(q.topLeft, q.bottomLeft), dist(q.topRight, q.bottomRight)).round();
    await _apply(
      _warp(q, w, h),
      'perspectiveWarp',
    );
    if (mounted) setState(() => _quad = null);
  }

  Future<void> _addAnnotation(NormalizedPoint start, NormalizedPoint end) async {
    final kind = _tool!;
    var text = '';
    var size = 0.03;
    var color = kind == ImageAnnotationKind.highlight ? '#FFEB3B' : '#E53935';
    if (kind == ImageAnnotationKind.text) {
      final written = await _askText();
      if (written == null || !mounted) return;
      (text, size, color) = written;
    } else if (kind != ImageAnnotationKind.highlight && kind != ImageAnnotationKind.erase) {
      final value = await askDialog(context, 'نص ${kind.labelAr}');
      if (value == null || !mounted) return;
      text = value.trim();
    }
    setState(() => _annotations.add(ImageAnnotation(
          id: newUuidV4(),
          kind: kind,
          start: start,
          end: end,
          text: text,
          colorHex: color,
          size: size,
          createdBy: 'local',
          createdAt: nowUtcIso(),
        )));
  }

  ImageAnnotation _with(ImageAnnotation a, {NormalizedPoint? at, String? text, double? size, String? color}) =>
      ImageAnnotation(
          id: a.id, kind: a.kind, start: at ?? a.start, end: at ?? a.end, text: text ?? a.text,
          size: size ?? a.size, colorHex: color ?? a.colorHex, createdBy: a.createdBy, createdAt: a.createdAt);

  Future<void> _editAnnotation(int i) async {
    final a = _annotations[i];
    if (a.kind == ImageAnnotationKind.stamp) {
      // لمسة تبدّل الحجم.
      setState(() => _annotations[i] = _with(a, size: a.size >= 0.4 ? 0.15 : a.size + 0.08));
      return;
    }
    final edited = await _askText(a);
    if (edited == null || !mounted) return;
    if (edited.$1.isEmpty) {
      setState(() => _annotations.removeAt(i));
      return;
    }
    setState(() => _annotations[i] = _with(a, text: edited.$1, size: edited.$2, color: edited.$3));
  }

  Future<void> _addStamp({required bool signature}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('تأكيد التخويل'),
        content: const Text('أقرّ بأنني مخوَّل باستخدام هذا التوقيع أو الختم على هذه الورقة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('أقرّ')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final kind = signature ? 'توقيع' : 'ختم';
      var (picture, createNew) = await pickSavedStamp(context, widget.open, kind);
      if (createNew && mounted) {
        if (signature) {
          picture = await drawSignature(context);
        } else {
          final picked = await const MethodChannelSafService().pickDocument();
          if (picked != null) picture = await stampFromBytes(picked.bytes);
        }
        if (picture != null && mounted) {
          await offerToSaveStamp(context, widget.open, kind, picture);
        }
      }
      if (picture == null || !mounted) return;
      final id = newUuidV4();
      const at = NormalizedPoint(0.3, 0.8);
      setState(() {
        _stamps[id] = picture!;
        _tool = ImageAnnotationKind.stamp;
        _annotations.add(ImageAnnotation(
            id: id, kind: ImageAnnotationKind.stamp, start: at, end: at, text: '',
            size: 0.23, createdBy: 'local', createdAt: nowUtcIso()));
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذّرت إضافة الصورة.')));
      }
    }
  }

  // حافظة داخلية لنقل النص بين الأوراق؛ لا تخرج من التطبيق ولا تنتقل بين الخزائن.
  static (Object, String)? _clip;

  Future<(String, double, String)?> _askText([ImageAnnotation? old]) {
    final input = TextEditingController(text: old?.text);
    var size = old?.size ?? 0.03;
    var color = old?.colorHex ?? '#111111';
    return showDialog<(String, double, String)>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('اكتب على الورقة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: input, autofocus: true, minLines: 2, maxLines: 6),
                const SizedBox(height: 12),
                SegmentedButton<double>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0.022, label: Text('صغير')),
                    ButtonSegment(value: 0.03, label: Text('متوسط')),
                    ButtonSegment(value: 0.045, label: Text('كبير')),
                  ],
                  selected: {size},
                  onSelectionChanged: (v) => set(() => size = v.first),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (hex, name) in const [('#111111', 'أسود'), ('#14387F', 'أزرق'), ('#B3261E', 'أحمر')])
                      ChoiceChip(label: Text(name), selected: color == hex, onSelected: (_) => set(() => color = hex)),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            if (_clip != null && identical(_clip!.$1, widget.open.db))
              TextButton(
                  onPressed: () => input.text = '${input.text}${_clip!.$2}',
                  child: const Text('لصق')),
            TextButton(
                onPressed: () {
                  if (input.text.trim().isNotEmpty) {
                    set(() => _clip = (widget.open.db, input.text.trim()));
                  }
                },
                child: const Text('نسخ')),
            if (old != null) ...[
              TextButton(
                  onPressed: () {
                    if (input.text.trim().isNotEmpty) _clip = (widget.open.db, input.text.trim());
                    Navigator.pop(d, ('', size, color));
                  },
                  child: const Text('قص')),
              TextButton(
                  style: AppButtonStyles.dangerText(d),
                  onPressed: () => Navigator.pop(d, ('', size, color)),
                  child: const Text('حذف')),
            ],
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final t = input.text.trim();
                Navigator.pop(d, t.isEmpty ? null : (t, size, color));
              },
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
  }

  /// يطبع الورقة كما تظهر، محتواة داخل صفحة A4.
  Future<void> _printPaper() async {
    if (_previewPng == null || _busy) return;
    try {
      _guard.require(AppPermission.documentExport);
      if (!await ReauthGate.confirm() || !mounted) return;
      setState(() => _busy = true);
      final png = await burnAnnotations(_previewPng!, _annotations, _stamps);
      final jpeg = await const ImageImportService().toJpeg(png);
      final font = PdfFont.instance;
      if (font == null) throw const ValidationError('خط الطباعة غير محمَّل.');
      // الورقة الفارغة تُطبع بمقاسها المسجل في اسمها، وغيرها على A4.
      final mm = RegExp(r'^ورقة-(\d+)x(\d+)mm-').firstMatch(widget.originalName);
      final page = mm == null
          ? const PageSetup(margins: PageMargins(topPt: 18, rightPt: 18, bottomPt: 18, leftPt: 18))
          : PageSetup(
              pageWidthPt: int.parse(mm[1]!) * 72 / 25.4,
              pageHeightPt: int.parse(mm[2]!) * 72 / 25.4,
              showPageNumbers: false,
              margins: const PageMargins(topPt: 0, rightPt: 0, bottomPt: 0, leftPt: 0));
      final pdf = UnicodePdfWriter(font, page)
        ..newPage()
        ..image(jpeg, page.pageWidthPt);
      await const DeviceService().printPdf(pdf.build(), widget.originalName);
      await widget.open.db.logAudit(
          action: 'image.print',
          entityType: 'document',
          entityId: widget.documentId,
          actorId: widget.open.userId);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e is AppError ? e.messageAr : 'تعذّرت الطباعة.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _canvas() {
    final src = _working!;
    final image = Image.memory(_previewPng!, fit: BoxFit.fill, gaplessPlayback: true);
    final cropping = _group == 0 && _annotations.isEmpty;
    if (!cropping && _quad == null && _tool == null && _annotations.isEmpty) {
      return InteractiveViewer(
          transformationController: _zoom, maxScale: 5, child: Image.memory(_previewPng!, gaplessPlayback: true));
    }
    final free = _tool == null && _quad == null;
    return InteractiveViewer(
      transformationController: _zoom,
      maxScale: 5,
      panEnabled: free,
      scaleEnabled: free,
      child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        // إحداثيات مطبَّعة: يجب أن يطابق المربع أبعاد الصورة تماماً.
        child: AspectRatio(
          aspectRatio: src.width / src.height,
          child: cropping
              ? CustomPaint(
                  foregroundPainter:
                      _CropShade(Rect.fromLTRB(_cropLeft, _cropTop, _cropRight, _cropBottom)),
                  child: image,
                )
              : _quad != null
              ? QuadEditor(quad: _quad!, onChanged: (q) => setState(() => _quad = q), child: image)
              : AnnotationLayer(
                  tool: _tool,
                  annotations: _annotations,
                  onAdd: _addAnnotation,
                  onMove: (i, to) => setState(() => _annotations[i] = _with(_annotations[i], at: to)),
                  onEdit: _editAnnotation,
                  onResize: (i, v) => setState(() => _annotations[i] = _with(_annotations[i], size: v)),
                  images: _stamps,
                  child: image,
                ),
        ),
      ),
    ),
    );
  }

  Widget _overlayTools() => Wrap(
        spacing: 8,
        children: [
          if (_quad == null)
            OutlinedButton.icon(
              onPressed: _busy || _annotations.isNotEmpty
                  ? null
                  : () => setState(() {
                        _tool = null;
                        _quad = detectPage(_working!) ?? PerspectiveQuad.fullImage;
                      }),
              icon: const Icon(AppIcons.transform),
              label: const Text('تصحيح المنظور'),
            )
          else ...[
            FilledButton(onPressed: _busy ? null : _applyPerspective, child: const Text('تطبيق المنظور')),
            TextButton(onPressed: () => setState(() => _quad = null), child: const Text('إلغاء')),
          ],
          if (_quad == null) ...[
            ChoiceChip(
              label: const Text('تكبير وتحريك'),
              selected: _tool == null,
              onSelected: (_) => setState(() => _tool = null),
            ),
            ActionChip(label: const Text('توقيع'), onPressed: () => _addStamp(signature: true)),
            ActionChip(label: const Text('ختم من صورة'), onPressed: () => _addStamp(signature: false)),
          ],
          if (_quad == null)
            for (final k in ImageAnnotationKind.values)
              ChoiceChip(
                label: Text(k.labelAr),
                selected: _tool == k,
                onSelected: (on) => setState(() => _tool = on ? k : null),
              ),
          if (_annotations.isNotEmpty)
            TextButton.icon(
              onPressed: () => setState(() => _annotations.removeLast()),
              icon: const Icon(AppIcons.undo),
              label: const Text('تراجع عن تعليق'),
            ),
        ],
      );

  Future<void> _saveAsDerivative() async {
    final working = _working;
    if (working == null || _busy) return;
    setState(() => _busy = true);
    try {
      final annotated = _annotations.isNotEmpty;
      final base = _previewPng ?? await _rawToPng(working);
      final pngBytes = annotated ? await burnAnnotations(base, _annotations, _stamps) : base;
      final objectId = newObjectId('imgderiv');
      final digest = await sha256Hex(pngBytes);
      await _session.put(objectId, pngBytes);
      final record = await _repo.createDerivativeVersion(
        sourceDocumentId: widget.documentId,
        derivativeKind:
            annotated ? ImageDerivativeKind.annotatedCopy : ImageDerivativeKind.workingCopy,
        annotations: List.of(_annotations),
        derivativeSha256: digest,
        derivativeEncryptedObjectId: objectId,
        operationsApplied: List.of(_opsApplied),
        note: _opsApplied.isEmpty ? 'نسخة بدون تعديلات' : null,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _savedMark = _mark;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم حفظ نسخة العمل المشتقة (${record.versionId.substring(0, 8)}…) دون المساس بالأصل.'),
        ),
      );
    } on AppError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('فشل حفظ النسخة المشتقة.')),
      );
    }
  }

  /// يقرأ الصورة كما تظهر (دون التعليقات) ويعيد معرّف النص للشاشة السابقة.
  Future<void> _extractText() async {
    final working = _working;
    if (working == null || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    if (_annotations.isNotEmpty && _dirty) {
      messenger.showSnackBar(const SnackBar(content: Text('احفظ نسخة التعليقات أولاً.')));
      return;
    }
    final preferred = DevicePrefs.ocrLanguage;
    final lang = preferred.isNotEmpty ? preferred : await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(title: const Text('لغة المستند'), children: [
        for (final e in const {'ara': 'العربية', 'eng': 'الإنجليزية', 'ara+eng': 'عربي وإنجليزي'}.entries)
          SimpleDialogOption(onPressed: () => Navigator.pop(d, e.key), child: Text(e.value)),
      ]),
    );
    if (lang == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final png = _previewPng ?? await _rawToPng(working);
      String? versionId;
      if (_opsApplied.isNotEmpty) {
        // حفظ النسخة المقروءة كي يبقى النص مرتبطاً بمصدره.
        final objectId = newObjectId('imgderiv');
        await _session.put(objectId, png);
        final record = await _repo.createDerivativeVersion(
          sourceDocumentId: widget.documentId,
          derivativeKind: ImageDerivativeKind.workingCopy,
          annotations: const [],
          derivativeSha256: await sha256Hex(png),
          derivativeEncryptedObjectId: objectId,
          operationsApplied: List.of(_opsApplied),
        );
        versionId = record.versionId;
      }
      final textId = await OcrAndDerivativeRepository(widget.open.db, _session).runAndSaveOcr(
        engine: const MethodChannelTesseractOcrEngine(),
        documentId: widget.documentId,
        imageBytes: png,
        language: lang,
        pageNo: 1,
        versionId: versionId,
      );
      if (mounted) Navigator.of(context).pop(textId);
    } on AppError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.messageAr)));
      if (mounted) setState(() => _busy = false);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذّر استخراج النص.')));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showHistory() async {
    try {
      final list = await _repo.listDerivatives(widget.documentId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('سجل النسخ المشتقة'),
          content: SizedBox(
            width: 360,
            child: list.isEmpty
                ? const Text('لا توجد نسخ مشتقة محفوظة بعد لهذا المستند.')
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final v in list)
                          ListTile(
                            leading: const Icon(AppIcons.history),
                            onTap: () => _openVersion(v),
                            title: Text(v.derivativeKind.labelAr),
                            subtitle: Text(
                              '${v.createdAt.substring(0, 16).replaceFirst('T', ' ')} • '
                              '${v.operationsApplied.isEmpty ? "بدون عمليات" : v.operationsApplied.join(' ← ')}',
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
          ],
        ),
      );
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
  }

  Widget _tile(IconData icon, String label, VoidCallback onTap) => SizedBox(
        width: 84,
        child: TextButton(
          onPressed: _busy ? null : onTap,
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon),
              const SizedBox(height: 8),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, height: 1.3)),
            ],
          ),
        ),
      );

  Widget _strip(List<Widget> children) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: children),
      );

  Widget _groupPanel() => switch (_group) {
        0 => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _strip([
                _tile(AppIcons.rotateRight, 'تدوير 90°',
                    () => _apply(ImageDerivativeEditor.rotate90Clockwise, 'rotate90cw')),
                _tile(AppIcons.flipCameraAndroidOutlined, 'تدوير 180°',
                    () => _apply(ImageDerivativeEditor.rotate180, 'rotate180')),
              ]),
              if (_annotations.isEmpty) _cropPanel(),
            ],
          ),
        1 => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _strip([
                _tile(AppIcons.textFields, 'مسح مستند بضغطة',
                    () => _apply(
                        (s) => ImageDerivativeEditor.adaptiveBlackAndWhite(
                            ImageDerivativeEditor.deskew(s)),
                        'scan')),
                _tile(AppIcons.textFields, 'تصحيح الميل تلقائياً',
                    () => _apply(ImageDerivativeEditor.deskew, 'deskew')),
                _tile(AppIcons.textFields, 'ميل 1° يميناً', () => _apply(_tilt(1), 'tilt+1')),
                _tile(AppIcons.textFields, 'ميل 1° يساراً', () => _apply(_tilt(-1), 'tilt-1')),
                _tile(AppIcons.textFields, 'وضوح الكتابة',
                    () => _apply(ImageDerivativeEditor.enhanceTextClarity, 'sharpen')),
                _tile(AppIcons.blurOn, 'إزالة التشويش',
                    () => _apply(ImageDerivativeEditor.denoiseBox3x3, 'denoise')),
                _tile(AppIcons.brightness6Outlined, 'إضاءة أكثر', () => _apply(_brightness(20), 'brightness+20')),
                _tile(AppIcons.brightness4Outlined, 'إضاءة أقل', () => _apply(_brightness(-20), 'brightness-20')),
                _tile(AppIcons.contrast, 'تباين أكثر', () => _apply(_contrast(1.2), 'contrast+')),
                _tile(AppIcons.contrast, 'تباين أقل', () => _apply(_contrast(0.8), 'contrast-')),
              ]),
              const SizedBox(height: 4),
              _strip([
                for (final preset in ImageFilterPreset.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(preset.labelAr),
                      selected: _preset == preset,
                      onSelected: _busy
                          ? null
                          : (_) async {
                              setState(() => _preset = preset);
                              await _apply(_filter(preset), 'filter:${preset.code}');
                            },
                    ),
                  ),
              ]),
            ],
          ),
        _ => _overlayTools(),
      };

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('الخروج دون حفظ؟'),
        content: const Text('ستفقد التعديلات التي لم تحفظها. الأصل لن يتأثر.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('الخروج دون حفظ')),
          FilledButton(onPressed: () => Navigator.pop(d), child: const Text('متابعة التحرير')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  Widget _cropPanel() {
    void updateRange(void Function() f) => setState(f);
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('قص بنسبة من أبعاد الصورة الحالية', style: Theme.of(context).textTheme.titleSmall),
            Row(
              children: [
                const SizedBox(width: 70, child: Text('يسار/يمين')),
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: RangeSlider(
                    values: RangeValues(_cropLeft, _cropRight),
                    onChanged: (v) => updateRange(() {
                      _cropLeft = v.start;
                      _cropRight = v.end;
                    }),
                  ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                const SizedBox(width: 70, child: Text('أعلى/أسفل')),
                Expanded(
                  child: RangeSlider(
                    values: RangeValues(_cropTop, _cropBottom),
                    onChanged: (v) => updateRange(() {
                      _cropTop = v.start;
                      _cropBottom = v.end;
                    }),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _busy ? null : _applyCrop,
                icon: const Icon(AppIcons.crop),
                label: const Text('تطبيق القص'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text('تحرير صورة: ${widget.originalName}'),
        actions: [
          IconButton(
            tooltip: 'طباعة',
            icon: const Icon(AppIcons.printOutlined),
            onPressed: _loading || _busy ? null : _printPaper,
          ),
          IconButton(
            tooltip: 'سجل النسخ السابقة',
            icon: const Icon(AppIcons.history),
            onPressed: _loading ? null : _showHistory,
          ),
          IconButton(
            tooltip: 'تراجع خطوة',
            icon: const Icon(AppIcons.undo),
            onPressed: (_busy || _undo.isEmpty || _annotations.isNotEmpty)
                ? null
                : _undoLast,
          ),
          IconButton(
            tooltip: 'إعادة للأصل',
            icon: const Icon(AppIcons.restore),
            onPressed: (_loading || _busy || (_opsApplied.isEmpty && _annotations.isEmpty)) ? null : _reset,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : Column(
                  children: [
                    Expanded(
                      child: ColoredBox(
                        color: const Color(0xFF0D1928),
                        child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (_previewPng != null) _canvas(),
                          if (_busy)
                            const ColoredBox(
                              color: Color(0x33000000),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                        ],
                      ),
                    ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SegmentedButton<int>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(value: 0, label: Text('قص وتدوير')),
                                ButtonSegment(value: 1, label: Text('تحسين')),
                                ButtonSegment(value: 2, label: Text('كتابة')),
                              ],
                              selected: {_group},
                              onSelectionChanged: (v) => setState(() {
                                _group = v.first;
                              _zoom.value = Matrix4.identity();
                                _tool = _group == 2 ? ImageAnnotationKind.text : null;
                                _quad = null;
                                _cropLeft = _cropTop = 0;
                                _cropRight = _cropBottom = 1;
                              }),
                            ),
                            const SizedBox(height: 8),
                            _groupPanel(),
                          ],
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        child: Wrap(spacing: 8, children: [
                          OutlinedButton(
                            onPressed: _busy ? null : _extractText,
                            child: const Text('استخراج النص من الصورة'),
                          ),
                          FilledButton.icon(
                          onPressed: _busy ? null : _saveAsDerivative,
                          icon: const Icon(AppIcons.saveOutlined),
                          label: const Text('حفظ نسخة جديدة'),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ),
      ),
    );
  }
}

/// يعتّم ما سيُحذف بالقص ويرسم حدود الجزء الباقي.
class _CropShade extends CustomPainter {
  const _CropShade(this.keep);
  final Rect keep; // نسب من 0 إلى 1

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(keep.left * size.width, keep.top * size.height,
        keep.right * size.width, keep.bottom * size.height);
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(r)),
      Paint()..color = const Color(0xA6000000),
    );
    canvas.drawRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFFB58A54),
    );
  }

  @override
  bool shouldRepaint(_CropShade old) => old.keep != keep;
}
