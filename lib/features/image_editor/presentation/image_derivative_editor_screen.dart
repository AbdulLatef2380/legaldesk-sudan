import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/permissions/rbac.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/ids.dart';
import '../../../core/storage/vault.dart';
import '../../workspaces/presentation/vault_home_screen.dart';
import '../data/image_derivative_editor.dart';
import '../data/image_derivative_repository.dart';
import '../domain/image_annotation_models.dart';
import 'image_overlays.dart';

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
  Uint8List? _previewPng;
  ImageFilterPreset _preset = ImageFilterPreset.none;

  double _cropLeft = 0, _cropTop = 0, _cropRight = 1, _cropBottom = 1;
  bool _cropPanelOpen = false;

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
      final next = op(_working!);
      final png = await _rawToPng(next);
      if (!mounted) return;
      setState(() {
        _working = next;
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
      _annotations.clear();
      _quad = null;
      _tool = null;
      _preset = ImageFilterPreset.none;
      _busy = false;
    });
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
      (s) => ImageDerivativeEditor.crop(s, x: x, y: y, w: w, h: h),
      'crop(${(_cropLeft * 100).round()}%,${(_cropTop * 100).round()}%,'
      '${(_cropRight * 100).round()}%,${(_cropBottom * 100).round()}%)',
    );
    if (mounted) {
      setState(() {
        _cropLeft = 0;
        _cropTop = 0;
        _cropRight = 1;
        _cropBottom = 1;
        _cropPanelOpen = false;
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
      (s) => ImageDerivativeEditor.perspectiveWarp(s, q, outWidth: w, outHeight: h),
      'perspectiveWarp',
    );
    if (mounted) setState(() => _quad = null);
  }

  Future<void> _addAnnotation(NormalizedPoint start, NormalizedPoint end) async {
    final kind = _tool!;
    var text = '';
    if (kind != ImageAnnotationKind.highlight) {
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
          colorHex: kind == ImageAnnotationKind.highlight ? '#FFEB3B' : '#E53935',
          createdBy: 'local',
          createdAt: nowUtcIso(),
        )));
  }

  Widget _canvas() {
    final src = _working!;
    final image = Image.memory(_previewPng!, fit: BoxFit.fill, gaplessPlayback: true);
    if (_quad == null && _tool == null && _annotations.isEmpty) {
      return InteractiveViewer(minScale: 0.5, maxScale: 4, child: Image.memory(_previewPng!, gaplessPlayback: true));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        // إحداثيات مطبَّعة: يجب أن يطابق المربع أبعاد الصورة تماماً.
        child: AspectRatio(
          aspectRatio: src.width / src.height,
          child: _quad != null
              ? QuadEditor(quad: _quad!, onChanged: (q) => setState(() => _quad = q), child: image)
              : AnnotationLayer(
                  tool: _tool,
                  annotations: _annotations,
                  onAdd: _addAnnotation,
                  child: image,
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
                        _quad = PerspectiveQuad.fullImage;
                      }),
              icon: const Icon(Icons.transform),
              label: const Text('تصحيح المنظور'),
            )
          else ...[
            FilledButton(onPressed: _busy ? null : _applyPerspective, child: const Text('تطبيق المنظور')),
            TextButton(onPressed: () => setState(() => _quad = null), child: const Text('إلغاء')),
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
              icon: const Icon(Icons.undo),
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
      final pngBytes = annotated ? await burnAnnotations(base, _annotations) : base;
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
      setState(() => _busy = false);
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
                            leading: const Icon(Icons.history),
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

  Widget _filterChips() => Wrap(
        spacing: 8,
        children: [
          for (final preset in ImageFilterPreset.values)
            ChoiceChip(
              label: Text(preset.labelAr),
              selected: _preset == preset,
              onSelected: _busy
                  ? null
                  : (_) async {
                      setState(() => _preset = preset);
                      await _apply(
                        (s) => ImageDerivativeEditor.applyFilterPreset(s, preset),
                        'filter:${preset.code}',
                      );
                    },
            ),
        ],
      );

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
                  child: RangeSlider(
                    values: RangeValues(_cropLeft, _cropRight),
                    onChanged: (v) => updateRange(() {
                      _cropLeft = v.start;
                      _cropRight = v.end;
                    }),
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
                icon: const Icon(Icons.crop),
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
    return Scaffold(
      appBar: AppBar(
        title: Text('تحرير صورة: ${widget.originalName}'),
        actions: [
          IconButton(
            tooltip: 'سجل النسخ السابقة',
            icon: const Icon(Icons.history),
            onPressed: _loading ? null : _showHistory,
          ),
          IconButton(
            tooltip: 'إعادة للأصل',
            icon: const Icon(Icons.restore),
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
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
                      child: SafeArea(
                      top: false,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _overlayTools(),
                            const SizedBox(height: 8),
                            _filterChips(),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _apply(ImageDerivativeEditor.rotate90Clockwise, 'rotate90cw'),
                                  icon: const Icon(Icons.rotate_right),
                                  label: const Text('تدوير 90°'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _apply(ImageDerivativeEditor.rotate180, 'rotate180'),
                                  icon: const Icon(Icons.flip_camera_android_outlined),
                                  label: const Text('تدوير 180°'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _apply((s) => ImageDerivativeEditor.adjustBrightness(s, 20), 'brightness+20'),
                                  icon: const Icon(Icons.brightness_6_outlined),
                                  label: const Text('زيادة الإضاءة'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _apply((s) => ImageDerivativeEditor.adjustBrightness(s, -20), 'brightness-20'),
                                  icon: const Icon(Icons.brightness_4_outlined),
                                  label: const Text('تخفيض الإضاءة'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _apply((s) => ImageDerivativeEditor.adjustContrast(s, 1.2), 'contrast+'),
                                  icon: const Icon(Icons.contrast),
                                  label: const Text('زيادة التباين'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _apply(ImageDerivativeEditor.enhanceTextClarity, 'sharpen'),
                                  icon: const Icon(Icons.text_fields),
                                  label: const Text('تحسين وضوح الكتابة'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _apply(ImageDerivativeEditor.denoiseBox3x3, 'denoise'),
                                  icon: const Icon(Icons.blur_on),
                                  label: const Text('إزالة التشويش'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy ? null : () => setState(() => _cropPanelOpen = !_cropPanelOpen),
                                  icon: const Icon(Icons.crop),
                                  label: const Text('قص'),
                                ),
                              ],
                            ),
                            if (_cropPanelOpen) _cropPanel(),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              onPressed: _busy ? null : _saveAsDerivative,
                              icon: const Icon(Icons.save_outlined),
                              label: Text(
                                _opsApplied.isEmpty
                                    ? 'حفظ نسخة (دون تعديلات)'
                                    : 'حفظ كنسخة عمل مشتقة (${_opsApplied.length} عملية)',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ),
                  ],
                ),
    );
  }
}
