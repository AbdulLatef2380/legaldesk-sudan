import 'package:flutter/services.dart';

class PdfRenderService {
  const PdfRenderService();
  static const _channel = MethodChannel('com.legaldesk.sudan/pdf');

  Future<int> pageCount(Uint8List bytes) async =>
      (await _channel.invokeMethod<int>('pageCount', {'bytes': bytes})) ?? 0;

  Future<Uint8List> renderPage(Uint8List bytes, int page, {bool jpeg = false}) async =>
      (await _channel.invokeMethod<Uint8List>(
          'renderPage', {'bytes': bytes, 'page': page, 'jpeg': jpeg}))!;
}
