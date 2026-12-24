/// تنسيق داخل السطر بعلامات خفيفة: ‎**غامق**‎ و‎~~مائل~~‎ و‎++تسطير++‎.
class RichMarkup {
  static const bold = 1;
  static const italic = 2;
  static const underline = 4;

  static const markers = {'**': bold, '~~': italic, '++': underline};

  static final RegExp _marker = RegExp(r'\*\*|~~|\+\+');

  /// لكل وحدة نصية في النص الأصلي: نمطها، أو -1 إن كانت جزءاً من علامة.
  /// العلامة بلا قرين في السطر نفسه تبقى نصاً عادياً.
  static List<int> mask(String source) {
    final mask = List<int>.filled(source.length, 0);
    var lineStart = 0;
    for (final line in source.split('\n')) {
      final open = <String, int>{};
      for (final m in _marker.allMatches(line)) {
        final token = m[0]!;
        final from = open.remove(token);
        final at = lineStart + m.start;
        if (from == null) {
          open[token] = at;
          continue;
        }
        for (var i = from + 2; i < at; i++) {
          if (mask[i] >= 0) mask[i] |= markers[token]!;
        }
        for (final p in [from, from + 1, at, at + 1]) {
          mask[p] = -1;
        }
      }
      lineStart += line.length + 1;
    }
    return mask;
  }

  /// النص دون علامات، مع نمط لكل وحدة منه. تُحذف علامات الاتجاه الخفية.
  static (String, List<int>) parse(String source) {
    final m = mask(source);
    final text = StringBuffer();
    final styles = <int>[];
    for (var i = 0; i < source.length; i++) {
      final c = source.codeUnitAt(i);
      if (m[i] < 0 || (c >= 0x200B && c <= 0x200F)) continue;
      text.writeCharCode(c);
      styles.add(m[i]);
    }
    return (text.toString(), styles);
  }

  static String plain(String source) => parse(source).$1;

  /// مقاطع متتالية متماثلة النمط.
  static List<(String, int)> segments(String source) {
    final (text, styles) = parse(source);
    final out = <(String, int)>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || styles[i] != styles[start]) {
        out.add((text.substring(start, i), styles[start]));
        start = i;
      }
    }
    return out;
  }

  /// يضيف العلامة حول التحديد أو يزيلها إن كانت موجودة. يعيد النص وحدود التحديد.
  static (String, int, int) toggle(
      String source, int start, int end, String marker) {
    final selected = source.substring(start, end);
    if (start >= 2 &&
        source.substring(start - 2, start) == marker &&
        source.startsWith(marker, end)) {
      return (
        source.replaceRange(end, end + 2, '').replaceRange(start - 2, start, ''),
        start - 2,
        end - 2,
      );
    }
    // كل سطر يُغلَّف وحده لأن العلامة لا تعبر الأسطر.
    final wrapped = selected
        .split('\n')
        .map((l) => l.trim().isEmpty ? l : '$marker$l$marker')
        .join('\n');
    final single = !selected.contains('\n') && selected.trim().isNotEmpty;
    return (
      source.replaceRange(start, end, wrapped),
      single ? start + 2 : start,
      single ? end + 2 : start + wrapped.length,
    );
  }
}
