import 'package:legaldesk/core/design/app_button.dart';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/security/app_error.dart';
import '../../../core/storage/vault.dart';
import '../../documents/data/document_repository.dart';
import '../../documents/domain/document_record.dart';
import '../../workspaces/presentation/vault_home_screen.dart';
import '../data/image_derivative_editor.dart';
import '../data/image_derivative_repository.dart';
import '../data/page_detector.dart';
import '../domain/image_annotation_models.dart';

Future<Uint8List> _buildPdf(List<RawRgbaImage> pages) =>
    Isolate.run(() => ImageDerivativeEditor.mergeImagesToPdfBytes(pages));

const _pdfMaxSide = 2339; // A4 بدقة 200dpi تقريباً

Future<RawRgbaImage> _decode(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final wide = desc.width >= desc.height;
  final big = (wide ? desc.width : desc.height) > _pdfMaxSide;
  final codec = await desc.instantiateCodec(
    targetWidth: big && wide ? _pdfMaxSide : null,
    targetHeight: big && !wide ? _pdfMaxSide : null,
  );
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final raw = RawRgbaImage(
      width: image.width,
      height: image.height,
      pixels: data!.buffer.asUint8List());
  image.dispose();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return raw;
}

/// يقص الورقة ويصحح منظورها إن اكتُشفت حدودها، وإلا يعيد الصورة كما هي.
RawRgbaImage _straighten(RawRgbaImage src) {
  final q = detectPage(src);
  if (q == null) return src;
  double dist(NormalizedPoint a, NormalizedPoint b) {
    final dx = (a.x - b.x) * src.width, dy = (a.y - b.y) * src.height;
    return math.sqrt(dx * dx + dy * dy);
  }

  final w = math.max(dist(q.topLeft, q.topRight), dist(q.bottomLeft, q.bottomRight)).round();
  final h = math.max(dist(q.topLeft, q.bottomLeft), dist(q.topRight, q.bottomRight)).round();
  if (w < 2 || h < 2) return src;
  return ImageDerivativeEditor.perspectiveWarp(src, q, outWidth: w, outHeight: h);
}

// دالة مستقلة حتى لا يُرسل الـ isolate شيئاً من سياق الواجهة.
Future<RawRgbaImage> _straightenInBackground(RawRgbaImage src) =>
    Isolate.run(() => _straighten(src));

/// تصوير صفحات متتالية: يُحفظ أصل كل صورة، ثم يُنشأ PDF من النسخ المعدّلة.
/// [capture] يعيد صورة JPEG، أو null إذا أُغلقت الكاميرا.
Future<String?> scanPagesToPdf(BuildContext context, OpenVault open,
    DocumentRepository repo, Future<Uint8List?> Function() capture) async {
  const maxPages = 20;
  final name = (await askDialog(context, 'اسم المستند'))?.trim();
  if (name == null || name.isEmpty) return null;
  final pages = <RawRgbaImage>[];
  final originals = <DocumentRecord>[];
  while (pages.length < maxPages) {
    final jpeg = await capture();
    if (jpeg == null) break;
    originals.add(await repo.importOriginal(
      originalName: '$name - صفحة ${pages.length + 1}.jpg',
      bytes: jpeg,
      mimeType: 'image/jpeg',
      source: 'camera',
    ));
    final raw = await _decode(jpeg);
    pages.add(await _straightenInBackground(raw));
    if (!context.mounted || pages.length == maxPages) break;
    final more = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: Text('صُوِّرت ${pages.length} صفحة'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إنهاء وإنشاء PDF')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('صفحة أخرى')),
        ],
      ),
    );
    if (more != true) break;
  }
  if (pages.isEmpty) return null;
  final merged = await repo.importOriginal(
    originalName: '$name.pdf',
    bytes: await _buildPdf(pages),
    mimeType: 'application/pdf',
    source: 'derived:merged_images;${originals.map((d) => '${d.documentId}@${d.sha256}').join(',')}',
  );
  for (final d in originals) {
    await open.db.logAudit(
      action: 'image.merge_pdf',
      entityType: 'document',
      entityId: d.documentId,
      actorId: open.userId,
      afterHash: merged.sha256,
      reason: 'merged_into:${merged.documentId}',
    );
  }
  return 'أُنشئ PDF من ${pages.length} صفحة، وحُفظت الصور الأصلية.';
}

/// ترتيب صفحات مصوّرة ودمجها في مستند PDF جديد. الأصول تُقرأ فقط.
class ImageMergeScreen extends StatefulWidget {
  const ImageMergeScreen({super.key, required this.open, required this.images});

  final OpenVault open;
  final List<DocumentRecord> images;

  @override
  State<ImageMergeScreen> createState() => _ImageMergeScreenState();
}

class _ImageMergeScreenState extends State<ImageMergeScreen> {
  static const _maxPages = 20; // حدّ للذاكرة

  late final DocumentRepository _repo = DocumentRepository(
      widget.open.db, widget.open.session, widget.open.guard,
      actorId: widget.open.userId);
  late final List<DocumentRecord> _order = [...widget.images];
  final Set<String> _selected = {};
  late final ImageDerivativeRepository _versions = ImageDerivativeRepository(
      widget.open.db, widget.open.guard,
      actorId: widget.open.userId);
  bool _busy = false;
  bool _useLatest = true;

  Future<void> _merge() async {
    final docs =
        _order.where((d) => _selected.contains(d.documentId)).toList();
    final name = await askDialog(context, 'اسم المستند المدمج');
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final pages = <RawRgbaImage>[];
      final sources = <String>[];
      for (final d in docs) {
        final list = _useLatest
            ? await _versions.listDerivatives(d.documentId)
            : const <ImageDerivativeRecord>[];
        final List<int> bytes;
        if (list.isEmpty) {
          bytes = await _repo.readVerifiedOriginal(d.documentId);
          sources.add('${d.documentId}@${d.sha256}');
        } else {
          final v = list.first;
          bytes = await _versions.readVerifiedVersion(
              widget.open.session, v.versionId);
          sources.add('${d.documentId}/${v.versionId}@${v.sha256}');
        }
        pages.add(await _decode(Uint8List.fromList(bytes)));
      }
      final pdf = await _buildPdf(pages);
      // المصدر يسجّل كل أصل وبصمته بترتيب الصفحات.
      final merged = await _repo.importOriginal(
        originalName: 'نسخة مدمجة - ${name.trim()}.pdf',
        bytes: pdf,
        mimeType: 'application/pdf',
        source: 'derived:merged_images;${sources.join(',')}',
      );
      for (final d in docs) {
        await widget.open.db.logAudit(
          action: 'image.merge_pdf',
          entityType: 'document',
          entityId: d.documentId,
          actorId: widget.open.userId,
          afterHash: merged.sha256,
          reason: 'merged_into:${merged.documentId}',
        );
      }
      if (mounted) {
        Navigator.pop(context, 'أُنشئ PDF من ${docs.length} صفحة، والأصول دون تغيير.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is AppError ? e.messageAr : 'تعذّر دمج الصور.')));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: AppBar(title: const Text('دمج صور في PDF')),
          body: ReorderableListView(
            header: SwitchListTile(
              title: const Text('استخدام أحدث نسخة معدلة إن وُجدت'),
              subtitle: const Text(
                  'حدّد حتى $_maxPages صورة، واضغط مطولاً واسحب للترتيب.'),
              value: _useLatest,
              onChanged: _busy ? null : (v) => setState(() => _useLatest = v),
            ),
            onReorder: (from, to) => setState(() {
              if (_busy) return;
              final item = _order.removeAt(from);
              _order.insert(to > from ? to - 1 : to, item);
            }),
            children: [
              for (final d in _order)
                CheckboxListTile(
                  key: ValueKey(d.documentId),
                  title: Text(d.originalName),
                  subtitle: Text(d.importedAt.split('T').first),
                  value: _selected.contains(d.documentId),
                  onChanged: _busy ||
                          (!_selected.contains(d.documentId) &&
                              _selected.length >= _maxPages)
                      ? null
                      : (on) => setState(() => on!
                          ? _selected.add(d.documentId)
                          : _selected.remove(d.documentId)),
                ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: AppButton(
                loading: _busy,
                onPressed: _selected.isEmpty ? null : _merge,
                label: 'إنشاء PDF (${_selected.length})',
              ),
            ),
          ),
        ),
      );
}
