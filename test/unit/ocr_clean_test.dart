import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/features/ocr/domain/ocr_document_models.dart';

void main() {
  test('cleans OCR noise but keeps hijri mark', () {
    expect(OcrTextProcessor.cleanArabic('العقــد  صحيح , هـ 174ـ ؟'),
        'العقد صحيح، هـ 174ـ؟');
  });
}
