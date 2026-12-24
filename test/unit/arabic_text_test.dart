import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/export/arabic_text.dart';

void main() {
  test('تشكيل: اتصال الحروف ولام-ألف', () {
    expect(shapeArabic('بيت').map((u) => u.code), [0xFE91, 0xFEF4, 0xFE96]);
    expect(shapeArabic('لا').map((u) => u.code), [0xFEFB]);
    expect(shapeArabic('بلا').map((u) => u.code), [0xFE91, 0xFEFC]);
  });

  test('ترتيب بصري: الأرقام تبقى من اليسار لليمين', () {
    final v = visualOrder(shapeArabic('رقم 2026/15'), rtlBase: true);
    expect(v.map((u) => u.source).join(), '2026/15 مقر');
  });
}
