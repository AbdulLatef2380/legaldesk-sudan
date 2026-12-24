import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/image_editor/data/image_derivative_editor.dart';

void main() {
  test('ImageDerivativeEditor crop, rotate, grayscale, contrast do not mutate source', () {
    final pixels = Uint8List.fromList([
      255, 0, 0, 255, 0, 255, 0, 255,
      0, 0, 255, 255, 100, 150, 200, 255,
    ]);
    final src = RawRgbaImage(width: 2, height: 2, pixels: pixels);
    final originalCopy = Uint8List.fromList(pixels);

    final cropped = ImageDerivativeEditor.crop(src, x: 1, y: 0, w: 1, h: 1);
    expect(cropped.width, 1);
    expect(cropped.height, 1);
    expect(cropped.pixels[1], 255); // green pixel

    final rotated = ImageDerivativeEditor.rotate90Clockwise(src);
    expect(rotated.width, 2);
    expect(rotated.height, 2);

    final gray = ImageDerivativeEditor.toGrayscale(src);
    expect(gray.pixels[0], gray.pixels[1]);
    expect(gray.pixels[1], gray.pixels[2]);

    final contrasted = ImageDerivativeEditor.adjustContrast(gray, 1.5);
    expect(contrasted.pixels.length, pixels.length);

    // الأصل لم يتغير.
    expect(src.pixels, originalCopy);
  });

  test('adaptive threshold keeps text under shadow', () {
    // خلفية مظللة (100) وبكسل كتابة (40) في المنتصف.
    final px = Uint8List.fromList(List.generate(
        9 * 9 * 4, (i) => i % 4 == 3 ? 255 : (i ~/ 4 == 40 ? 40 : 100)));
    final out = ImageDerivativeEditor.adaptiveBlackAndWhite(
        RawRgbaImage(width: 9, height: 9, pixels: px));
    expect(out.pixels[40 * 4], 0);
    expect(out.pixels[0], 255);
  });
}
