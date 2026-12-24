import 'dart:isolate';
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
import '../domain/image_annotation_models.dart';

Future<Uint8List> _buildPdf(List<RawRgbaImage> pages) =>
    Isolate.run(() => ImageDerivativeEditor.mergeImagesToPdfBytes(pages));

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
  static const _maxSide = 2339; // A4 بدقة 200dpi تقريباً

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

  Future<RawRgbaImage> _decode(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final desc = await ui.ImageDescriptor.encoded(buffer);
    final wide = desc.width >= desc.height;
    final big = (wide ? desc.width : desc.height) > _maxSide;
    final codec = await desc.instantiateCodec(
      targetWidth: big && wide ? _maxSide : null,
      targetHeight: big && !wide ? _maxSide : null,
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
              child: FilledButton(
                onPressed: _busy || _selected.isEmpty ? null : _merge,
                child: Text(_busy
                    ? 'جارٍ الدمج…'
                    : 'إنشاء PDF (${_selected.length})'),
              ),
            ),
          ),
        ),
      );
}
