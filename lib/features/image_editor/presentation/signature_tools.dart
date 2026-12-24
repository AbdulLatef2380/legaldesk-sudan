import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// لوحة توقيع بالإصبع؛ تعيد صورة بخلفية شفافة.
Future<ui.Image?> drawSignature(BuildContext context) async {
  const size = Size(300, 160);
  final strokes = <List<Offset>>[];
  void paint(Canvas c) {
    final pen = Paint()
      ..color = const Color(0xFF14387F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (final s in strokes) {
      c.drawPath(Path()..addPolygon(s, false), pen);
    }
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: const Text('وقّع داخل الإطار'),
        content: Container(
          width: size.width,
          height: size.height,
          color: Colors.white,
          child: ClipRect(
            child: GestureDetector(
              onPanStart: (e) => set(() => strokes.add([e.localPosition])),
              onPanUpdate: (e) => set(() => strokes.last.add(e.localPosition)),
              child: CustomPaint(size: size, painter: _Ink(paint)),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => set(strokes.clear), child: const Text('مسح')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('إضافة')),
        ],
      ),
    ),
  );
  if (ok != true || strokes.isEmpty) return null;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(3);
  paint(canvas);
  return recorder.endRecording().toImage(900, 480);
}

class _Ink extends CustomPainter {
  _Ink(this.draw);
  final void Function(Canvas) draw;
  @override
  void paint(Canvas canvas, Size size) => draw(canvas);
  @override
  bool shouldRepaint(_Ink old) => true;
}

/// يفتح صورة ختم ويجعل خلفيتها البيضاء شفافة.
Future<ui.Image> stampFromBytes(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 600);
  final source = (await codec.getNextFrame()).image;
  final data = await source.toByteData(format: ui.ImageByteFormat.rawRgba);
  final px = data!.buffer.asUint8List();
  for (var i = 0; i < px.length; i += 4) {
    if (px[i] > 215 && px[i + 1] > 215 && px[i + 2] > 215) {
      px[i] = px[i + 1] = px[i + 2] = px[i + 3] = 0;
    }
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(px);
  final out = await ui.ImageDescriptor.raw(buffer,
          width: source.width, height: source.height, pixelFormat: ui.PixelFormat.rgba8888)
      .instantiateCodec();
  return (await out.getNextFrame()).image;
}
