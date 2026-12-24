import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// رسوم خطية من أدوات المكتب القانوني، تُرسم محلياً وتتبع ألوان الوضع الحالي.
enum Art { caseFile, calendar, document, people, bell, books, vault, ledger }

class Illustration extends StatelessWidget {
  const Illustration(this.art, {super.key, this.area = Area.work, this.size = 132});
  final Art art;
  final Area area;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size(size, size * 0.75),
          painter: _ArtPainter(art, context.palette, context.palette.of(area)),
        ),
      );
}

class _ArtPainter extends CustomPainter {
  const _ArtPainter(this.art, this.p, this.accent);
  final Art art;
  final AppPalette p;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // لوحة التصميم 160×120.
    canvas.scale(size.width / 160, size.height / 120);

    Paint stroke(Color c, [double w = 2]) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Paint fill(Color c) => Paint()..color = c;

    void box(double l, double t, double w, double h, {Color? color, double r = 5}) {
      final rr = RRect.fromLTRBR(l, t, l + w, t + h, Radius.circular(r));
      canvas.drawRRect(rr, fill(color ?? p.surface));
      canvas.drawRRect(rr, stroke(p.inkMuted));
    }

    void line(double x1, double y1, double x2, double y2, [Color? c, double w = 2]) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), stroke(c ?? p.line, w));

    canvas.drawOval(const Rect.fromLTWH(18, 100, 124, 14), fill(p.muted));

    switch (art) {
      case Art.caseFile:
        box(36, 20, 86, 80, color: p.muted);
        box(48, 30, 62, 66);
        line(58, 44, 100, 44);
        line(58, 54, 100, 54);
        box(28, 58, 104, 50);
        line(34, 66, 34, 100, accent, 6);
        line(56, 80, 108, 80, accent, 4);
        line(56, 92, 90, 92);
      case Art.calendar:
        box(32, 22, 96, 86);
        canvas.drawRect(const Rect.fromLTWH(33, 23, 94, 20), fill(p.muted));
        line(32, 43, 128, 43, p.inkMuted);
        line(56, 14, 56, 30, p.inkMuted, 4);
        line(104, 14, 104, 30, p.inkMuted, 4);
        for (var row = 0; row < 3; row++) {
          for (var col = 0; col < 4; col++) {
            final o = Offset(50 + col * 20, 57 + row * 17);
            final marked = row == 1 && col == 2;
            canvas.drawCircle(o, marked ? 8 : 3, fill(marked ? accent : p.line));
          }
        }
      case Art.document:
        box(52, 12, 72, 90, color: p.muted);
        box(38, 20, 72, 90);
        line(50, 38, 98, 38, accent, 4);
        for (var y = 52.0; y <= 80; y += 10) {
          line(50, y, 98, y);
        }
        line(50, 96, 74, 96, p.inkMuted);
      case Art.people:
        box(24, 30, 112, 74);
        canvas.drawCircle(const Offset(56, 56), 12, fill(p.muted));
        canvas.drawCircle(const Offset(56, 56), 12, stroke(p.inkMuted));
        canvas.drawArc(const Rect.fromLTWH(36, 72, 40, 36), 3.14159, 3.14159, false,
            stroke(p.inkMuted));
        line(90, 52, 122, 52, accent, 4);
        line(90, 66, 122, 66);
        line(90, 80, 110, 80);
      case Art.bell:
        final bell = Path()
          ..moveTo(46, 88)
          ..quadraticBezierTo(58, 76, 56, 54)
          ..cubicTo(56, 16, 104, 16, 104, 54)
          ..quadraticBezierTo(102, 76, 114, 88)
          ..close();
        canvas.drawPath(bell, fill(p.surface));
        canvas.drawPath(bell, stroke(p.inkMuted));
        canvas.drawArc(const Rect.fromLTWH(70, 82, 20, 20), 0, 3.14159, false,
            stroke(p.inkMuted));
        line(80, 16, 80, 25, p.inkMuted, 4);
        canvas.drawCircle(const Offset(107, 34), 11, fill(accent));
      case Art.books:
        box(34, 80, 96, 22);
        box(42, 58, 84, 22, color: p.muted);
        box(30, 36, 90, 22);
        line(48, 37, 48, 57, accent, 7);
        line(62, 47, 104, 47);
        line(60, 91, 112, 91);
      case Art.vault:
        box(36, 18, 88, 86, r: 10);
        box(46, 28, 68, 66, color: p.muted, r: 6);
        canvas.drawCircle(const Offset(80, 61), 18, fill(p.surface));
        canvas.drawCircle(const Offset(80, 61), 18, stroke(accent, 4));
        line(80, 61, 80, 49, accent, 4);
        line(50, 104, 50, 111, p.inkMuted, 5);
        line(110, 104, 110, 111, p.inkMuted, 5);
      case Art.ledger:
        box(30, 24, 100, 80);
        line(80, 26, 80, 102, p.inkMuted);
        for (var y = 42.0; y <= 88; y += 15) {
          line(40, y, 70, y);
          line(90, y, 120, y, y == 87 ? accent : null, y == 87 ? 4 : 2);
        }
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.art != art || old.p != p || old.accent != accent;
}
