import 'dart:math';
import 'package:flutter/services.dart';
import '../domain/ocr_engine.dart';

/// تنفيذ Tesseract OCR محلي بالكامل عبر MethodChannel (دون أي API خارجي).
/// يتطلب وضع ملف ara.traineddata محلياً في أصول التطبيق عند البناء.
class MethodChannelTesseractOcrEngine implements OcrEngine {
  const MethodChannelTesseractOcrEngine();

  static const MethodChannel _channel =
      MethodChannel('com.legaldesk.sudan/ocr');

  @override
  Future<OcrResult> extractText({
    required List<int> imageBytes,
    String language = 'ara',
    int pageNo = 1,
  }) async {
    final sw = Stopwatch()..start();
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'recognizeBytes',
      {
        'bytes': Uint8List.fromList(imageBytes),
        'language': language,
        'trainedDataAsset': 'assets/tessdata/$language.traineddata',
      },
    );
    sw.stop();
    return OcrResult(
      text: (res?['text'] as String?) ?? '',
      language: language,
      pageNo: pageNo,
      engine: 'tesseract-local',
      engineVersion: (res?['version'] as String?) ?? 'unknown',
      confidence: (res?['confidence'] as num?)?.toDouble(),
      elapsedMs: sw.elapsedMilliseconds,
    );
  }
}

class OcrBenchmarkSample {
  const OcrBenchmarkSample({
    required this.sampleId,
    required this.imageBytes,
    required this.groundTruthText,
    this.language = 'ara',
  });

  final String sampleId;
  final List<int> imageBytes;
  final String groundTruthText;
  final String language;
}

class OcrBenchmarkResult {
  const OcrBenchmarkResult({
    required this.sampleId,
    required this.cer,
    required this.wer,
    required this.elapsedMs,
    required this.recognizedText,
  });

  final String sampleId;
  final double cer; // Character Error Rate (0.0 = perfect)
  final double wer; // Word Error Rate (0.0 = perfect)
  final int elapsedMs;
  final String recognizedText;
}

/// أداة قياس دقة OCR (CER/WER) على عينات مصرح بها قبل اعتماد المحرك (القسم 10.3).
class OcrBenchmarkRunner {
  OcrBenchmarkRunner(this.engine);
  final OcrEngine engine;

  static int _levenshtein<T>(List<T> a, List<T> b) {
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = min(min(curr[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
      }
      for (var j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[b.length];
  }

  static double computeCer(String truth, String actual) {
    final t = truth.trim().runes.toList();
    final a = actual.trim().runes.toList();
    if (t.isEmpty) return a.isEmpty ? 0.0 : 1.0;
    return _levenshtein(t, a) / t.length;
  }

  static double computeWer(String truth, String actual) {
    final t = truth.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final a = actual.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (t.isEmpty) return a.isEmpty ? 0.0 : 1.0;
    return _levenshtein(t, a) / t.length;
  }

  Future<List<OcrBenchmarkResult>> run(List<OcrBenchmarkSample> samples) async {
    final results = <OcrBenchmarkResult>[];
    for (final s in samples) {
      final sw = Stopwatch()..start();
      final out = await engine.extractText(
        imageBytes: s.imageBytes,
        language: s.language,
      );
      sw.stop();
      results.add(
        OcrBenchmarkResult(
          sampleId: s.sampleId,
          cer: computeCer(s.groundTruthText, out.text),
          wer: computeWer(s.groundTruthText, out.text),
          elapsedMs: out.elapsedMs > 0 ? out.elapsedMs : sw.elapsedMilliseconds,
          recognizedText: out.text,
        ),
      );
    }
    return results;
  }
}
