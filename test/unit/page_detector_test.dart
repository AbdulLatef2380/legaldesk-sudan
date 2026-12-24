import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/image_editor/data/image_derivative_editor.dart';
import 'package:legaldesk/features/image_editor/data/page_detector.dart';

void main() {
  test('finds a white page on a dark table', () {
    final px = Uint8List(100 * 100 * 4);
    for (var y = 20; y < 80; y++) {
      for (var x = 10; x < 90; x++) {
        px.fillRange((y * 100 + x) * 4, (y * 100 + x) * 4 + 4, 255);
      }
    }
    final q = detectPage(RawRgbaImage(width: 100, height: 100, pixels: px))!;
    expect(q.topLeft.x, closeTo(0.1, 0.02));
    expect(q.bottomRight.y, closeTo(0.8, 0.02));
  });
}
