/// تشكيل الحروف العربية (Presentation Forms-B) وترتيب ثنائي الاتجاه مبسّط.
/// المبسّط: لا يدعم علامات التحكم الصريحة (RLE/LRI...) ولا التداخل العميق.
class ShapedUnit {
  const ShapedUnit(this.code, this.source, [this.style = 0]);
  final int style; // أعلام التنسيق (RichMarkup)
  final int code; // المحرف المرسوم
  final String source; // النص المنطقي الأصلي (للنسخ والبحث)
}

// الحرف: (شكل منفصل، عدد الأشكال)
const Map<int, (int, int)> _forms = {
  0x621: (0xFE80, 1), 0x622: (0xFE81, 2), 0x623: (0xFE83, 2), 0x624: (0xFE85, 2),
  0x625: (0xFE87, 2), 0x626: (0xFE89, 4), 0x627: (0xFE8D, 2), 0x628: (0xFE8F, 4),
  0x629: (0xFE93, 2), 0x62A: (0xFE95, 4), 0x62B: (0xFE99, 4), 0x62C: (0xFE9D, 4),
  0x62D: (0xFEA1, 4), 0x62E: (0xFEA5, 4), 0x62F: (0xFEA9, 2), 0x630: (0xFEAB, 2),
  0x631: (0xFEAD, 2), 0x632: (0xFEAF, 2), 0x633: (0xFEB1, 4), 0x634: (0xFEB5, 4),
  0x635: (0xFEB9, 4), 0x636: (0xFEBD, 4), 0x637: (0xFEC1, 4), 0x638: (0xFEC5, 4),
  0x639: (0xFEC9, 4), 0x63A: (0xFECD, 4), 0x641: (0xFED1, 4), 0x642: (0xFED5, 4),
  0x643: (0xFED9, 4), 0x644: (0xFEDD, 4), 0x645: (0xFEE1, 4), 0x646: (0xFEE5, 4),
  0x647: (0xFEE9, 4), 0x648: (0xFEED, 2), 0x649: (0xFEEF, 2), 0x64A: (0xFEF1, 4),
};
const Map<int, int> _lamAlef = {0x622: 0xFEF5, 0x623: 0xFEF7, 0x625: 0xFEF9, 0x627: 0xFEFB};

bool _isMark(int c) =>
    (c >= 0x64B && c <= 0x65F) || c == 0x670 || (c >= 0x6D6 && c <= 0x6ED);
bool _joinsNext(int c) => c == 0x640 || _forms[c]?.$2 == 4;
bool _joinsPrev(int c) => c == 0x640 || (_forms[c]?.$2 ?? 0) >= 2;

List<ShapedUnit> shapeArabic(String text) {
  final cp = text.runes.where((c) => c < 0x200B || c > 0x200F).toList();
  int neighbour(int i, int step) {
    var j = i + step;
    while (j >= 0 && j < cp.length && _isMark(cp[j])) {
      j += step;
    }
    return j;
  }

  int at(int j) => j >= 0 && j < cp.length ? cp[j] : 0;

  final out = <ShapedUnit>[];
  for (var i = 0; i < cp.length; i++) {
    final c = cp[i];
    final f = _forms[c];
    if (f == null) {
      out.add(ShapedUnit(c, String.fromCharCode(c)));
      continue;
    }
    final prev = _joinsPrev(c) && _joinsNext(at(neighbour(i, -1)));
    final n = neighbour(i, 1);
    if (c == 0x644 && _lamAlef.containsKey(at(n))) {
      out.add(ShapedUnit(_lamAlef[at(n)]! + (prev ? 1 : 0),
          String.fromCharCodes([c, cp[n]])));
      // حركات بين اللام والألف تُرسم بعد الدمج.
      for (var m = i + 1; m < n; m++) {
        out.add(ShapedUnit(cp[m], String.fromCharCode(cp[m])));
      }
      i = n;
      continue;
    }
    final next = _joinsNext(c) && _joinsPrev(at(n));
    final offset = prev && next ? 3 : next ? 2 : prev ? 1 : 0;
    out.add(ShapedUnit(f.$1 + offset, String.fromCharCode(c)));
  }
  return out;
}

enum _Cls { rtl, ltr, digit, neutral, mark }

_Cls _classify(int c) {
  if (_isMark(c)) return _Cls.mark;
  if ((c >= 0x30 && c <= 0x39) || (c >= 0x660 && c <= 0x669) || (c >= 0x6F0 && c <= 0x6F9)) {
    return _Cls.digit;
  }
  if (c == 0x60C || c == 0x61B || c == 0x61F) return _Cls.neutral;
  if ((c >= 0x590 && c <= 0x8FF) || (c >= 0xFB1D && c <= 0xFEFC)) return _Cls.rtl;
  if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0xC0 && c <= 0x24F)) {
    return _Cls.ltr;
  }
  return _Cls.neutral;
}

const Map<int, int> _mirror = {
  0x28: 0x29, 0x29: 0x28, 0x5B: 0x5D, 0x5D: 0x5B, 0x7B: 0x7D, 0x7D: 0x7B,
  0x3C: 0x3E, 0x3E: 0x3C, 0xAB: 0xBB, 0xBB: 0xAB,
};

/// يعيد وحدات السطر بالترتيب البصري (من اليسار إلى اليمين).
List<ShapedUnit> visualOrder(List<ShapedUnit> line, {required bool rtlBase}) {
  final cls = [for (final u in line) _classify(u.source.runes.first)];
  for (var i = 0; i < cls.length; i++) {
    if (cls[i] == _Cls.mark) cls[i] = i == 0 ? _Cls.neutral : cls[i - 1];
  }
  // فواصل داخل الأرقام (2026/12/24) والنسبة المئوية تتبع الرقم.
  for (var i = 0; i < cls.length; i++) {
    if (cls[i] != _Cls.neutral) continue;
    final s = line[i].source;
    final before = i > 0 && cls[i - 1] == _Cls.digit;
    final after = i + 1 < cls.length && cls[i + 1] == _Cls.digit;
    if ((before && after && '.,/:-'.contains(s)) || (before && s == '%')) {
      cls[i] = _Cls.digit;
    }
  }
  final ltr = List<bool>.filled(line.length, !rtlBase);
  var i = 0;
  while (i < line.length) {
    if (cls[i] != _Cls.neutral) {
      ltr[i] = cls[i] != _Cls.rtl;
      i++;
      continue;
    }
    var j = i;
    while (j < line.length && cls[j] == _Cls.neutral) {
      j++;
    }
    final a = i > 0 ? cls[i - 1] : null;
    final b = j < line.length ? cls[j] : null;
    var dir = !rtlBase;
    final leftLtr = a == _Cls.ltr || a == _Cls.digit;
    final rightLtr = b == _Cls.ltr || b == _Cls.digit;
    if (leftLtr && rightLtr && (a == _Cls.ltr || b == _Cls.ltr)) dir = true;
    if (a == _Cls.rtl && b == _Cls.rtl) dir = false;
    for (var k = i; k < j; k++) {
      ltr[k] = dir;
    }
    i = j;
  }

  final runs = <List<ShapedUnit>>[];
  var start = 0;
  for (var k = 1; k <= line.length; k++) {
    if (k == line.length || ltr[k] != ltr[start]) {
      final run = line.sublist(start, k);
      runs.add(ltr[start]
          ? run
          : [
              for (final u in run.reversed)
                _mirror.containsKey(u.code) ? ShapedUnit(_mirror[u.code]!, u.source, u.style) : u,
            ]);
      start = k;
    }
  }
  return [for (final r in rtlBase ? runs.reversed : runs) ...r];
}
