import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';
import '../domain/image_annotation_models.dart';

/// صورة خام (RGBA) لتحرير النسخ المشتقة دون المساس بالأصل غير القابل للتعديل (6.2 / FR-017).
class RawRgbaImage {
  const RawRgbaImage({
    required this.width,
    required this.height,
    required this.pixels,
  });

  final int width;
  final int height;
  final Uint8List pixels; // length == width * height * 4
}

/// عمليات معالجة صور نقية بـ Dart (بصفر تبعيات خارجية):
/// قص، تدوير، تصحيح الميل والمنظور، إضاءة، تباين، تحسين وضوح الكتابة،
/// أبيض وأسود، رمادي، إزالة التشويش، ترتيب الصفحات، ودمج عدة صور في PDF متعدد الصفحات.
class ImageDerivativeEditor {
  /// 1) قص مستطيل داخل حدود الصورة، ينتج نسخة جديدة تماماً.
  static RawRgbaImage crop(
    RawRgbaImage src, {
    required int x,
    required int y,
    required int w,
    required int h,
  }) {
    final sx = x.clamp(0, src.width - 1);
    final sy = y.clamp(0, src.height - 1);
    final cw = w.clamp(1, src.width - sx);
    final ch = h.clamp(1, src.height - sy);
    final out = Uint8List(cw * ch * 4);
    for (var row = 0; row < ch; row++) {
      for (var col = 0; col < cw; col++) {
        final si = ((sy + row) * src.width + (sx + col)) * 4;
        final di = (row * cw + col) * 4;
        out[di] = src.pixels[si];
        out[di + 1] = src.pixels[si + 1];
        out[di + 2] = src.pixels[si + 2];
        out[di + 3] = src.pixels[si + 3];
      }
    }
    return RawRgbaImage(width: cw, height: ch, pixels: out);
  }

  /// 2) تدوير 90 درجة باتجاه عقارب الساعة.
  static RawRgbaImage rotate90Clockwise(RawRgbaImage src) {
    final out = Uint8List(src.width * src.height * 4);
    final nw = src.height;
    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < src.width; x++) {
        final si = (y * src.width + x) * 4;
        final nx = src.height - 1 - y;
        final ny = x;
        final di = (ny * nw + nx) * 4;
        out[di] = src.pixels[si];
        out[di + 1] = src.pixels[si + 1];
        out[di + 2] = src.pixels[si + 2];
        out[di + 3] = src.pixels[si + 3];
      }
    }
    return RawRgbaImage(width: src.height, height: src.width, pixels: out);
  }

  static RawRgbaImage rotate180(RawRgbaImage src) =>
      rotate90Clockwise(rotate90Clockwise(src));

  static RawRgbaImage rotate270Clockwise(RawRgbaImage src) =>
      rotate90Clockwise(rotate180(src));

  /// 3) تصحيح الميل والمنظور بتحويل إسقاطي (Homography) من المربع إلى الرباعي.
  static RawRgbaImage perspectiveWarp(
    RawRgbaImage src,
    PerspectiveQuad quad, {
    int? outWidth,
    int? outHeight,
  }) {
    final dw = (outWidth ?? src.width).clamp(1, 4096);
    final dh = (outHeight ?? src.height).clamp(1, 4096);
    final out = Uint8List(dw * dh * 4);

    final p0 = quad.topLeft, p1 = quad.topRight;
    final p2 = quad.bottomRight, p3 = quad.bottomLeft;
    final dx1 = p1.x - p2.x, dx2 = p3.x - p2.x, sx3 = p0.x - p1.x + p2.x - p3.x;
    final dy1 = p1.y - p2.y, dy2 = p3.y - p2.y, sy3 = p0.y - p1.y + p2.y - p3.y;
    final den = dx1 * dy2 - dx2 * dy1;
    if (den.abs() < 1e-9) {
      throw ArgumentError('زوايا المستند غير صالحة.');
    }
    final g = (sx3 * dy2 - dx2 * sy3) / den;
    final h = (dx1 * sy3 - sx3 * dy1) / den;
    final a = p1.x - p0.x + g * p1.x, b = p3.x - p0.x + h * p3.x;
    final d = p1.y - p0.y + g * p1.y, e = p3.y - p0.y + h * p3.y;

    for (var y = 0; y < dh; y++) {
      final v = dh == 1 ? 0.0 : y / (dh - 1);
      for (var x = 0; x < dw; x++) {
        final u = dw == 1 ? 0.0 : x / (dw - 1);
        final w = g * u + h * v + 1;
        final sx = ((a * u + b * v + p0.x) / w * (src.width - 1))
            .clamp(0.0, src.width - 1.0);
        final sy = ((d * u + e * v + p0.y) / w * (src.height - 1))
            .clamp(0.0, src.height - 1.0);
        // استيفاء ثنائي الخطية: يمزج البكسلات الأربعة المجاورة فتبقى حواف الحروف ناعمة.
        final x0 = sx.floor(), y0 = sy.floor();
        final x1 = math.min(x0 + 1, src.width - 1);
        final y1 = math.min(y0 + 1, src.height - 1);
        final fx = sx - x0, fy = sy - y0;
        final i00 = (y0 * src.width + x0) * 4, i10 = (y0 * src.width + x1) * 4;
        final i01 = (y1 * src.width + x0) * 4, i11 = (y1 * src.width + x1) * 4;
        final di = (y * dw + x) * 4;
        for (var c = 0; c < 4; c++) {
          final top = src.pixels[i00 + c] * (1 - fx) + src.pixels[i10 + c] * fx;
          final bottom = src.pixels[i01 + c] * (1 - fx) + src.pixels[i11 + c] * fx;
          out[di + c] = (top * (1 - fy) + bottom * fy).round();
        }
      }
    }
    return RawRgbaImage(width: dw, height: dh, pixels: out);
  }

  /// 4) ضبط الإضاءة (delta بين -255 و +255).
  static RawRgbaImage adjustBrightness(RawRgbaImage src, int delta) {
    final out = Uint8List.fromList(src.pixels);
    for (var i = 0; i < out.length; i += 4) {
      out[i] = (out[i] + delta).clamp(0, 255);
      out[i + 1] = (out[i + 1] + delta).clamp(0, 255);
      out[i + 2] = (out[i + 2] + delta).clamp(0, 255);
    }
    return RawRgbaImage(width: src.width, height: src.height, pixels: out);
  }

  /// 5) تعديل التباين (factor > 1 يزيد التباين).
  static RawRgbaImage adjustContrast(RawRgbaImage src, double factor) {
    final out = Uint8List.fromList(src.pixels);
    for (var i = 0; i < out.length; i += 4) {
      out[i] = (((out[i] - 128) * factor) + 128).round().clamp(0, 255);
      out[i + 1] = (((out[i + 1] - 128) * factor) + 128).round().clamp(0, 255);
      out[i + 2] = (((out[i + 2] - 128) * factor) + 128).round().clamp(0, 255);
    }
    return RawRgbaImage(width: src.width, height: src.height, pixels: out);
  }

  /// 6) تحويل إلى تدرج رمادي لتحسين دقة OCR المحلي.
  static RawRgbaImage toGrayscale(RawRgbaImage src) {
    final out = Uint8List.fromList(src.pixels);
    for (var i = 0; i < out.length; i += 4) {
      final luma = (0.299 * out[i] + 0.587 * out[i + 1] + 0.114 * out[i + 2])
          .round()
          .clamp(0, 255);
      out[i] = luma;
      out[i + 1] = luma;
      out[i + 2] = luma;
    }
    return RawRgbaImage(width: src.width, height: src.height, pixels: out);
  }

  /// 7) تحويل إلى أبيض وأسود ثنائي لتوضيح صفحات المستندات المطبوعة.
  static RawRgbaImage toBlackAndWhite(RawRgbaImage src, {int threshold = 128}) {
    final gray = toGrayscale(src);
    final out = Uint8List.fromList(gray.pixels);
    for (var i = 0; i < out.length; i += 4) {
      final v = out[i] >= threshold ? 255 : 0;
      out[i] = v;
      out[i + 1] = v;
      out[i + 2] = v;
    }
    return RawRgbaImage(width: src.width, height: src.height, pixels: out);
  }

  /// عتبة متكيفة: تقارن كل بكسل بمتوسط محيطه، فتحتمل الظلال.
  static RawRgbaImage adaptiveBlackAndWhite(RawRgbaImage src) {
    final gray = toGrayscale(src);
    final w = src.width, h = src.height, s = w + 1;
    final sum = List<int>.filled(s * (h + 1), 0);
    for (var y = 0; y < h; y++) {
      var row = 0;
      for (var x = 0; x < w; x++) {
        row += gray.pixels[(y * w + x) * 4];
        sum[(y + 1) * s + x + 1] = sum[y * s + x + 1] + row;
      }
    }
    final r = (w > h ? w : h) ~/ 32 + 1;
    final out = Uint8List.fromList(gray.pixels);
    for (var y = 0; y < h; y++) {
      final y0 = y - r < 0 ? 0 : y - r, y1 = y + r >= h ? h : y + r + 1;
      for (var x = 0; x < w; x++) {
        final x0 = x - r < 0 ? 0 : x - r, x1 = x + r >= w ? w : x + r + 1;
        final total =
            sum[y1 * s + x1] - sum[y0 * s + x1] - sum[y1 * s + x0] + sum[y0 * s + x0];
        final i = (y * w + x) * 4;
        final area = (x1 - x0) * (y1 - y0);
        final v = out[i] * area < total * 0.85 || out[i] < 40 ? 0 : 255;
        out[i] = out[i + 1] = out[i + 2] = v;
      }
    }
    return RawRgbaImage(width: w, height: h, pixels: out);
  }

  /// 8) تحسين وضوح الكتابة عبر نواة حدة 3×3 (Sharpen Kernel).
  static RawRgbaImage enhanceTextClarity(RawRgbaImage src) {
    final out = Uint8List.fromList(src.pixels);
    for (var y = 1; y < src.height - 1; y++) {
      for (var x = 1; x < src.width - 1; x++) {
        for (var c = 0; c < 3; c++) {
          final center = src.pixels[(y * src.width + x) * 4 + c];
          final up = src.pixels[((y - 1) * src.width + x) * 4 + c];
          final down = src.pixels[((y + 1) * src.width + x) * 4 + c];
          final left = src.pixels[(y * src.width + (x - 1)) * 4 + c];
          final right = src.pixels[(y * src.width + (x + 1)) * 4 + c];
          final sharpened = (5 * center - up - down - left - right).clamp(0, 255);
          out[(y * src.width + x) * 4 + c] = sharpened;
        }
      }
    }
    return RawRgbaImage(width: src.width, height: src.height, pixels: out);
  }

  /// 9) إزالة بعض التشويش عبر مرشح تنعيم لطيف 3×3 (Box Denoise).
  static RawRgbaImage denoiseBox3x3(RawRgbaImage src) {
    final out = Uint8List.fromList(src.pixels);
    for (var y = 1; y < src.height - 1; y++) {
      for (var x = 1; x < src.width - 1; x++) {
        for (var c = 0; c < 3; c++) {
          var sum = 0;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              sum += src.pixels[((y + dy) * src.width + (x + dx)) * 4 + c];
            }
          }
          out[(y * src.width + x) * 4 + c] = (sum / 9).round().clamp(0, 255);
        }
      }
    }
    return RawRgbaImage(width: src.width, height: src.height, pixels: out);
  }

  /// إزالة الظلال: يقدّر لون خلفية الورقة في كل منطقة ثم يقسم عليه،
  /// فتبيضّ المناطق المظللة ويبقى الحبر داكناً.
  static RawRgbaImage removeShadows(RawRgbaImage src) {
    final w = src.width, h = src.height;
    final tile = math.max(8, math.max(w, h) ~/ 32);
    final cols = (w / tile).ceil(), rows = (h / tile).ceil();
    final bg = List<double>.filled(cols * rows, 255);
    for (var ty = 0; ty < rows; ty++) {
      for (var tx = 0; tx < cols; tx++) {
        final hist = List<int>.filled(256, 0);
        var n = 0;
        for (var y = ty * tile; y < math.min((ty + 1) * tile, h); y++) {
          for (var x = tx * tile; x < math.min((tx + 1) * tile, w); x++) {
            final i = (y * w + x) * 4;
            hist[(src.pixels[i] * 3 + src.pixels[i + 1] * 6 + src.pixels[i + 2]) ~/ 10]++;
            n++;
          }
        }
        // المئين 90 يمثل الورق لا الحبر؛ الحد الأدنى 64 يمنع تضخيم المساحات السوداء.
        var seen = 0, level = 255;
        while (level > 0 && (seen += hist[level]) < n * 0.1) {
          level--;
        }
        bg[ty * cols + tx] = math.max(64, level).toDouble();
      }
    }
    final out = Uint8List.fromList(src.pixels);
    for (var y = 0; y < h; y++) {
      final gy = (y / tile - 0.5).clamp(0.0, rows - 1.0);
      final y0 = gy.floor(), y1 = math.min(y0 + 1, rows - 1);
      for (var x = 0; x < w; x++) {
        final gx = (x / tile - 0.5).clamp(0.0, cols - 1.0);
        final x0 = gx.floor(), x1 = math.min(x0 + 1, cols - 1);
        final fx = gx - x0, fy = gy - y0;
        final top = bg[y0 * cols + x0] * (1 - fx) + bg[y0 * cols + x1] * fx;
        final bottom = bg[y1 * cols + x0] * (1 - fx) + bg[y1 * cols + x1] * fx;
        final gain = 255 / (top * (1 - fy) + bottom * fy);
        final i = (y * w + x) * 4;
        for (var c = 0; c < 3; c++) {
          out[i + c] = (src.pixels[i + c] * gain).round().clamp(0, 255);
        }
      }
    }
    return RawRgbaImage(width: w, height: h, pixels: out);
  }

  /// تطبيق أحد الفلاتر السريعة (مطابق لواجهة الماسح: بدون / تلقائي / ألوان / رمادي / ظلال / أبيض وأسود).
  static RawRgbaImage applyFilterPreset(
    RawRgbaImage src,
    ImageFilterPreset preset,
  ) {
    switch (preset) {
      case ImageFilterPreset.none:
        return RawRgbaImage(
          width: src.width,
          height: src.height,
          pixels: Uint8List.fromList(src.pixels),
        );
      case ImageFilterPreset.auto:
        return enhanceTextClarity(adjustContrast(adjustBrightness(src, 12), 1.2));
      case ImageFilterPreset.color:
        return adjustContrast(src, 1.15);
      case ImageFilterPreset.greyscale:
        return toGrayscale(src);
      case ImageFilterPreset.shadows:
        return removeShadows(src);
      case ImageFilterPreset.blackAndWhite:
        return adaptiveBlackAndWhite(src);
    }
  }

  /// تدوير بزاوية حرة (موجبة = مع عقارب الساعة) مع خلفية بيضاء دون قص الأطراف.
  static RawRgbaImage rotateByDegrees(RawRgbaImage src, double degrees) {
    final a = degrees * math.pi / 180, c = math.cos(a), s = math.sin(a);
    final w = src.width, h = src.height;
    final nw = (w * c.abs() + h * s.abs()).round();
    final nh = (w * s.abs() + h * c.abs()).round();
    final out = Uint8List(nw * nh * 4)..fillRange(0, nw * nh * 4, 255);
    for (var y = 0; y < nh; y++) {
      final dy = y + 0.5 - nh / 2;
      for (var x = 0; x < nw; x++) {
        final dx = x + 0.5 - nw / 2;
        final sx = (c * dx + s * dy + w / 2).floor();
        final sy = (-s * dx + c * dy + h / 2).floor();
        if (sx < 0 || sy < 0 || sx >= w || sy >= h) continue;
        final di = (y * nw + x) * 4;
        out.setRange(di, di + 4, src.pixels, (sy * w + sx) * 4);
      }
    }
    return RawRgbaImage(width: nw, height: nh, pixels: out);
  }

  /// تقدير ميل أسطر الكتابة (±10°) بإسقاط البكسلات الداكنة على الأسطر.
  static double estimateSkewDegrees(RawRgbaImage src) {
    final w = src.width, h = src.height;
    final step = math.max(1, math.max(w, h) ~/ 800);
    int lum(int x, int y) {
      final i = (y * w + x) * 4;
      return (src.pixels[i] + src.pixels[i + 1] + src.pixels[i + 2]) ~/ 3;
    }

    // الوسط فقط (80%) لتجاهل خلفية التصوير عند الحواف.
    final points = <math.Point<int>>[];
    var total = 0, count = 0;
    for (var y = h ~/ 10; y < h - h ~/ 10; y += step) {
      for (var x = w ~/ 10; x < w - w ~/ 10; x += step) {
        total += lum(x, y);
        count++;
      }
    }
    if (count == 0) return 0;
    final limit = total / count * 0.7;
    for (var y = h ~/ 10; y < h - h ~/ 10; y += step) {
      for (var x = w ~/ 10; x < w - w ~/ 10; x += step) {
        if (lum(x, y) < limit) points.add(math.Point(x ~/ step, y ~/ step));
      }
    }
    if (points.length < 50) return 0;

    var best = 0.0, bestScore = 0.0;
    for (var k = -20; k <= 20; k++) {
      final angle = k * 0.5;
      final t = math.tan(angle * math.pi / 180);
      final bins = <int, int>{};
      for (final p in points) {
        final b = (p.y - p.x * t).round();
        bins[b] = (bins[b] ?? 0) + 1;
      }
      var score = 0.0;
      for (final n in bins.values) {
        score += n * n;
      }
      if (score > bestScore) {
        bestScore = score;
        best = angle;
      }
    }
    return best;
  }

  static RawRgbaImage deskew(RawRgbaImage src) {
    final angle = estimateSkewDegrees(src);
    return angle == 0 ? src : rotateByDegrees(src, -angle);
  }

  /// 10) إعادة ترتيب صفحات الصور قبل التصدير أو الدمج.
  static List<RawRgbaImage> reorderPages(
    List<RawRgbaImage> pages,
    List<int> newOrderIndices,
  ) {
    final result = <RawRgbaImage>[];
    for (final idx in newOrderIndices) {
      if (idx >= 0 && idx < pages.length) {
        result.add(pages[idx]);
      }
    }
    return result;
  }

  /// 11) دمج عدة صور خام في مستند PDF 1.4 متعدد الصفحات (DeviceRGB) دون تبعيات خارجية.
  static Uint8List mergeImagesToPdfBytes(
    List<RawRgbaImage> pages, {
    List<int>? pageOrder,
  }) {
    final ordered = pageOrder == null ? pages : reorderPages(pages, pageOrder);
    if (ordered.isEmpty) {
      throw ArgumentError('يجب توفير صفحة صورة واحدة على الأقل.');
    }

    final objects = <List<int>>[];
    int addObj(List<int> body) {
      objects.add(body);
      return objects.length; // 1-based PDF object id
    }

    // Reserve catalog (1) and pages (2)
    objects.add(const []);
    objects.add(const []);

    final pageIds = <int>[];
    for (final img in ordered) {
      final rgb = Uint8List(img.width * img.height * 3);
      var k = 0;
      for (var i = 0; i < img.pixels.length; i += 4) {
        rgb[k++] = img.pixels[i];
        rgb[k++] = img.pixels[i + 1];
        rgb[k++] = img.pixels[i + 2];
      }

      final data = zlib.encode(rgb);
      // صفحة A4 طولية أو عرضية حسب الصورة، مع حفظ نسبة الأبعاد دون تمطيط.
      final landscape = img.width > img.height;
      final pw = landscape ? 842.0 : 595.0, ph = landscape ? 595.0 : 842.0;
      final scale = pw / img.width < ph / img.height ? pw / img.width : ph / img.height;
      final dw = img.width * scale, dh = img.height * scale;

      final imgId = objects.length + 1;
      addObj([
        ...utf8.encode(
          '$imgId 0 obj\n<< /Type /XObject /Subtype /Image /Width ${img.width} '
          '/Height ${img.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 '
          '/Filter /FlateDecode /Length ${data.length} >>\nstream\n',
        ),
        ...data,
        ...utf8.encode('\nendstream\nendobj\n'),
      ]);

      final drawCmd = utf8.encode(
          'q ${dw.toStringAsFixed(2)} 0 0 ${dh.toStringAsFixed(2)} '
          '${((pw - dw) / 2).toStringAsFixed(2)} ${((ph - dh) / 2).toStringAsFixed(2)} cm /Im0 Do Q\n');
      final contentId = objects.length + 1;
      addObj([
        ...utf8.encode(
          '$contentId 0 obj\n<< /Length ${drawCmd.length} >>\nstream\n',
        ),
        ...drawCmd,
        ...utf8.encode('endstream\nendobj\n'),
      ]);

      final pageId = objects.length + 1;
      addObj(
        utf8.encode(
          '$pageId 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pw.toInt()} ${ph.toInt()}] '
          '/Resources << /XObject << /Im0 $imgId 0 R >> >> /Contents $contentId 0 R >>\nendobj\n',
        ),
      );
      pageIds.add(pageId);
    }

    objects[0] = utf8.encode('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
    objects[1] = utf8.encode(
      '2 0 obj\n<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] '
      '/Count ${pageIds.length} >>\nendobj\n',
    );

    final out = BytesBuilder(copy: false);
    out.add(utf8.encode('%PDF-1.4\n'));
    final offsets = <int>[0];
    for (final obj in objects) {
      offsets.add(out.length);
      out.add(obj);
    }
    final xrefStart = out.length;
    out.add(utf8.encode('xref\n0 ${objects.length + 1}\n'));
    out.add(utf8.encode('0000000000 65535 f \n'));
    for (var i = 1; i <= objects.length; i++) {
      final padded = offsets[i].toString().padLeft(10, '0');
      out.add(utf8.encode('$padded 00000 n \n'));
    }
    out.add(
      utf8.encode(
        'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
        'startxref\n$xrefStart\n%%EOF\n',
      ),
    );
    return out.toBytes();
  }
}
