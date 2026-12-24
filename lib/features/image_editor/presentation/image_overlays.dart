import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../domain/image_annotation_models.dart';

/// سحب زوايا المستند الأربع.
class QuadEditor extends StatelessWidget {
  const QuadEditor({super.key, required this.quad, required this.onChanged, required this.child});
  final PerspectiveQuad quad;
  final ValueChanged<PerspectiveQuad> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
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
                  child: Icon(Icons.circle, color: Colors.blue, size: 22),
                ),
              ),
            ),
        ]);
      });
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
          ..color = Colors.blue,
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
    required this.child,
  });
  final ImageAnnotationKind? tool;
  final List<ImageAnnotation> annotations;
  final void Function(NormalizedPoint start, NormalizedPoint end) onAdd;
  final Widget child;

  @override
  State<AnnotationLayer> createState() => _AnnotationLayerState();
}

class _AnnotationLayerState extends State<AnnotationLayer> {
  NormalizedPoint? _start, _end;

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
                  if (widget.tool == ImageAnnotationKind.note ||
                      widget.tool == ImageAnnotationKind.comment) {
                    widget.onAdd(p, p);
                  }
                },
          onPanStart: widget.tool == null ? null : (d) => _start = _end = norm(d.localPosition),
          onPanUpdate: widget.tool == null ? null : (d) => _end = norm(d.localPosition),
          onPanEnd: widget.tool == null
              ? null
              : (_) {
                  if (_start != null) widget.onAdd(_start!, _end!);
                  _start = null;
                },
          child: CustomPaint(
            foregroundPainter: AnnotationPainter(widget.annotations),
            child: SizedBox.expand(child: widget.child),
          ),
        );
      });
}

class AnnotationPainter extends CustomPainter {
  AnnotationPainter(this.items);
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
Future<Uint8List> burnAnnotations(Uint8List png, List<ImageAnnotation> items) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImage(image, Offset.zero, Paint());
  AnnotationPainter(items).paint(canvas, Size(image.width.toDouble(), image.height.toDouble()));
  final out = await recorder.endRecording().toImage(image.width, image.height);
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
