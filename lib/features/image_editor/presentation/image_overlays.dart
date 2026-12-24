import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../domain/image_annotation_models.dart';

/// سحب زوايا المستند الأربع.
class QuadEditor extends StatefulWidget {
  const QuadEditor({super.key, required this.quad, required this.onChanged, required this.child});
  final PerspectiveQuad quad;
  final ValueChanged<PerspectiveQuad> onChanged;
  final Widget child;

  @override
  State<QuadEditor> createState() => _QuadEditorState();
}

class _QuadEditorState extends State<QuadEditor> {
  int? _active; // الزاوية المسحوبة حالياً

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final quad = widget.quad, onChanged = widget.onChanged, child = widget.child;
        final size = box.biggest;
        final pts = [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft];
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: child),
          Positioned.fill(child: CustomPaint(painter: _QuadPainter(pts))),
          for (var i = 0; i < 4; i++)
            Positioned(
              left: pts[i].x * size.width - 22,
              top: pts[i].y * size.height - 22,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => setState(() => _active = i),
                onPanEnd: (_) => setState(() => _active = null),
                onPanCancel: () => setState(() => _active = null),
                onPanUpdate: (d) {
                  final next = [...pts];
                  next[i] = NormalizedPoint(
                    (pts[i].x + d.delta.dx / size.width).clamp(0.0, 1.0),
                    (pts[i].y + d.delta.dy / size.height).clamp(0.0, 1.0),
                  );
                  onChanged(PerspectiveQuad(
                      topLeft: next[0], topRight: next[1], bottomRight: next[2], bottomLeft: next[3]));
                },
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(AppIcons.circle, color: kBrandGold, size: 22),
                ),
              ),
            ),
          if (_active != null) _loupe(pts[_active!], size),
        ]);
      });

  /// عدسة مكبرة في الزاوية العليا البعيدة عن الإصبع.
  Widget _loupe(NormalizedPoint p, Size size) {
    const d = 110.0;
    final left = p.x < 0.5 ? size.width - d : 0.0;
    final target = Offset(p.x * size.width, p.y * size.height);
    return Positioned(
      left: left,
      top: 0,
      child: IgnorePointer(
        child: RawMagnifier(
          size: const Size(d, d),
          magnificationScale: 2.5,
          focalPointOffset: target - Offset(left + d / 2, d / 2),
          decoration: const MagnifierDecoration(
            shape: CircleBorder(side: BorderSide(color: kBrandGold, width: 2)),
          ),
          child: const Center(child: Icon(AppIcons.circle, color: kBrandGold, size: 10)),
        ),
      ),
    );
  }
}

class _QuadPainter extends CustomPainter {
  _QuadPainter(this.pts);
  final List<NormalizedPoint> pts;

  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(
        Path()..addPolygon([for (final p in pts) Offset(p.x * s.width, p.y * s.height)], true),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = kBrandGold,
      );

  @override
  bool shouldRepaint(_QuadPainter old) => true;
}

/// طبقة التعليقات: لمس للملاحظة/التعليق، وسحب للسهم/التظليل.
class AnnotationLayer extends StatefulWidget {
  const AnnotationLayer({
    super.key,
    required this.tool,
    required this.annotations,
    required this.onAdd,
    required this.onMove,
    required this.onEdit,
    required this.onResize,
    this.images = const {},
    required this.child,
  });
  final ImageAnnotationKind? tool;
  final List<ImageAnnotation> annotations;
  final void Function(NormalizedPoint start, NormalizedPoint end) onAdd;
  final void Function(int index, NormalizedPoint to) onMove;
  final void Function(int index) onEdit;
  final void Function(int index, double size) onResize;
  final Map<String, ui.Image> images;
  final Widget child;

  @override
  State<AnnotationLayer> createState() => _AnnotationLayerState();
}

class _AnnotationLayerState extends State<AnnotationLayer> {
  NormalizedPoint? _start, _end;
  int _moving = -1;
  int _resizing = -1;
  double _baseSize = 0;

  /// العنصر القابل للتحريك تحت الإصبع، أو -1.
  int _hit(NormalizedPoint p) => widget.annotations.lastIndexWhere((a) {
        if (a.kind != widget.tool) return false;
        final dx = a.start.x - p.x, dy = (a.start.y - p.y).abs();
        return switch (a.kind) {
          ImageAnnotationKind.text => dx > -0.05 && dx < 0.4 && dy < 0.05,
          ImageAnnotationKind.stamp => dx.abs() < a.size / 2 && dy < a.size / 2,
          _ => false,
        };
      });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        NormalizedPoint norm(Offset o) => NormalizedPoint(
              (o.dx / box.maxWidth).clamp(0.0, 1.0),
              (o.dy / box.maxHeight).clamp(0.0, 1.0),
            );
        return GestureDetector(
          onTapUp: widget.tool == null
              ? null
              : (d) {
                  final p = norm(d.localPosition);
                  final hit = _hit(p);
                  if (hit >= 0) {
                    widget.onEdit(hit);
                    return;
                  }
                  if (widget.tool == ImageAnnotationKind.text ||
                      widget.tool == ImageAnnotationKind.note ||
                      widget.tool == ImageAnnotationKind.comment) {
                    widget.onAdd(p, p);
                  }
                },
          // إصبع واحد: رسم أو تحريك. إصبعان: تكبير الختم أو التوقيع.
          onScaleStart: widget.tool == null
              ? null
              : (d) {
                  final p = norm(d.localFocalPoint);
                  if (d.pointerCount >= 2) {
                    if (widget.tool != ImageAnnotationKind.stamp) return;
                    final hit = _hit(p);
                    _resizing = hit >= 0
                        ? hit
                        : widget.annotations.lastIndexWhere((a) => a.kind == ImageAnnotationKind.stamp);
                    if (_resizing >= 0) _baseSize = widget.annotations[_resizing].size;
                    return;
                  }
                  _start = _end = p;
                  _moving = _hit(p);
                },
          onScaleUpdate: widget.tool == null
              ? null
              : (d) {
                  if (_resizing >= 0) {
                    widget.onResize(_resizing, (_baseSize * d.scale).clamp(0.05, 0.9));
                    return;
                  }
                  if (_start == null) return;
                  _end = norm(d.localFocalPoint);
                  if (_moving >= 0) widget.onMove(_moving, _end!);
                },
          onScaleEnd: widget.tool == null
              ? null
              : (d) {
                  // pointerCount > 0 يعني أن إصبعاً ثانياً لمس الشاشة: لا تُنشئ عنصراً.
                  if (d.pointerCount == 0 &&
                      _start != null &&
                      widget.tool != ImageAnnotationKind.text &&
                      widget.tool != ImageAnnotationKind.stamp) {
                    widget.onAdd(_start!, _end!);
                  }
                  _start = null;
                  _moving = -1;
                  _resizing = -1;
                },
          child: CustomPaint(
            foregroundPainter: AnnotationPainter(widget.annotations, widget.images),
            child: SizedBox.expand(child: widget.child),
          ),
        );
      });
}

class AnnotationPainter extends CustomPainter {
  AnnotationPainter(this.items, [this.images = const {}]);
  final Map<String, ui.Image> images;
  final List<ImageAnnotation> items;

  @override
  void paint(Canvas canvas, Size s) {
    final unit = s.width / 100;
    for (final a in items) {
      final color = Color(0xFF000000 | int.parse(a.colorHex.substring(1), radix: 16));
      final from = Offset(a.start.x * s.width, a.start.y * s.height);
      final end = a.end ?? a.start;
      final to = Offset(end.x * s.width, end.y * s.height);
      final line = Paint()
        ..color = color
        ..strokeWidth = unit * 0.5;
      if (a.kind == ImageAnnotationKind.stamp) {
        final img = images[a.id];
        if (img == null) continue;
        final w = s.width * a.size, h = w * img.height / img.width;
        canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
            Rect.fromCenter(center: from, width: w, height: h), Paint()..filterQuality = FilterQuality.high);
        continue;
      }
      if (a.kind == ImageAnnotationKind.erase) {
        canvas.drawRect(Rect.fromPoints(from, to), Paint()..color = const Color(0xFFFFFFFF));
        continue;
      }
      if (a.kind == ImageAnnotationKind.text) {
        // نقطة اللمس هي بداية السطر من اليمين.
        final written = TextPainter(
          text: TextSpan(text: a.text, style: TextStyle(color: color, fontSize: s.width * a.size, height: 1.5)),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.right,
        )..layout(maxWidth: math.max(from.dx, s.width * 0.2));
        written.paint(canvas, Offset(math.max(0.0, from.dx - written.width), from.dy - written.preferredLineHeight / 2));
        continue;
      }
      if (a.kind == ImageAnnotationKind.highlight) {
        canvas.drawRect(Rect.fromPoints(from, to), Paint()..color = color.withOpacity(0.35));
        continue;
      }
      if (a.kind == ImageAnnotationKind.arrow) {
        canvas.drawLine(from, to, line);
        final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
        for (final side in const [2.6, -2.6]) {
          canvas.drawLine(to, to + Offset.fromDirection(angle + side, unit * 3), line);
        }
      } else {
        canvas.drawCircle(from, unit, line);
      }
      final tp = TextPainter(
        text: TextSpan(
          text: a.text,
          style: TextStyle(color: color, fontSize: unit * 3, backgroundColor: const Color(0xDDFFFFFF)),
        ),
        textDirection: TextDirection.rtl,
      )..layout(maxWidth: s.width * 0.5);
      tp.paint(
        canvas,
        Offset((from.dx - tp.width / 2).clamp(0.0, s.width - tp.width),
            (from.dy + unit).clamp(0.0, math.max(0.0, s.height - tp.height))),
      );
    }
  }

  @override
  bool shouldRepaint(AnnotationPainter old) => true;
}

/// يرسم التعليقات فوق نسخة جديدة من الصورة (الأصل لا يُمس).
Future<Uint8List> burnAnnotations(Uint8List png, List<ImageAnnotation> items,
    [Map<String, ui.Image> images = const {}]) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImage(image, Offset.zero, Paint());
  AnnotationPainter(items, images).paint(canvas, Size(image.width.toDouble(), image.height.toDouble()));
  final out = await recorder.endRecording().toImage(image.width, image.height);
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
