import 'package:flutter/services.dart';
import '../domain/ocr_engine.dart';

/// محول محلي لمحرك **Image Text Reader** للمقارنة الميدانية مع **Tesseract OCR for Flutter**
/// على مستندات سودانية حقيقية (الأختام، الخطوط المتنوعة، وجودة التصوير) قبل اعتماد المحرك النهائي.
/// يعمل عبر MethodChannel دون أي اتصال سحابي أو API خارجي.
class MethodChannelImageTextReaderEngine implements OcrEngine {
  const MethodChannelImageTextReaderEngine();

  static const MethodChannel _channel =
      MethodChannel('com.legaldesk.sudan/ocr_image_text_reader');

  @override
  Future<OcrResult> extractText({
    required List<int> imageBytes,
    String language = 'ara',
    int pageNo = 1,
  }) async {
    final sw = Stopwatch()..start();
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'extractTextFromBytes',
      {
        'bytes': Uint8List.fromList(imageBytes),
        'language': language,
      },
    );
    sw.stop();
    return OcrResult(
      text: (res?['text'] as String?) ?? '',
      language: language,
      pageNo: pageNo,
      engine: 'image-text-reader-local',
      engineVersion: (res?['version'] as String?) ?? 'unknown',
      confidence: (res?['confidence'] as num?)?.toDouble(),
      elapsedMs: sw.elapsedMilliseconds,
    );
  }
}
