import 'dart:math' as math;
import '../domain/image_annotation_models.dart';
import 'image_derivative_editor.dart';

/// يقترح أركان ورقة فاتحة على خلفية أغمق؛ null إن لم تكن واضحة.
PerspectiveQuad? detectPage(RawRgbaImage src) {
  final step = math.max(1, math.max(src.width, src.height) ~/ 220);
  final w = src.width ~/ step, h = src.height ~/ step;
  if (w < 8 || h < 8) return null;
  final gray = List<int>.generate(w * h, (i) {
    final p = ((i ~/ w) * step * src.width + (i % w) * step) * 4;
    return (src.pixels[p] * 3 + src.pixels[p + 1] * 6 + src.pixels[p + 2]) ~/ 10;
  });
  // عتبة Otsu
  final hist = List<int>.filled(256, 0);
  var sum = 0;
  for (final g in gray) {
    hist[g]++;
    sum += g;
  }
  var count = 0, partial = 0, threshold = 127;
  var best = 0.0;
  for (var t = 0; t < 256; t++) {
    count += hist[t];
    partial += t * hist[t];
    final rest = gray.length - count;
    if (count == 0 || rest == 0) continue;
    final d = partial / count - (sum - partial) / rest;
    if (count * rest * d * d > best) {
      best = count * rest * d * d;
      threshold = t;
    }
  }
  // أكبر منطقة فاتحة متصلة
  final seen = List<bool>.filled(gray.length, false);
  var largest = <int>[];
  for (var i = 0; i < gray.length; i++) {
    if (seen[i] || gray[i] <= threshold) continue;
    seen[i] = true;
    final region = [i];
    for (var k = 0; k < region.length; k++) {
      final c = region[k], x = c % w;
      for (final n in [if (x > 0) c - 1, if (x < w - 1) c + 1, c - w, c + w]) {
        if (n >= 0 && n < gray.length && !seen[n] && gray[n] > threshold) {
          seen[n] = true;
          region.add(n);
        }
      }
    }
    if (region.length > largest.length) largest = region;
  }
  final area = largest.length / gray.length;
  if (area < 0.2 || area > 0.97) return null;
  int corner(int Function(int x, int y) score) => largest
      .reduce((a, b) => score(a % w, a ~/ w) <= score(b % w, b ~/ w) ? a : b);
  NormalizedPoint point(int i) => NormalizedPoint((i % w) / (w - 1), (i ~/ w) / (h - 1));
  return PerspectiveQuad(
    topLeft: point(corner((x, y) => x + y)),
    topRight: point(corner((x, y) => y - x)),
    bottomRight: point(corner((x, y) => -x - y)),
    bottomLeft: point(corner((x, y) => x - y)),
  );
}
