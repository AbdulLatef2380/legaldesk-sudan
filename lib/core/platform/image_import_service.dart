import 'package:flutter/services.dart';

/// يحوّل أي صورة يدعمها Android إلى JPEG مصغَّر معتدل الاتجاه للإدراج في المستندات.
class ImageImportService {
  const ImageImportService();
  static const _channel = MethodChannel('com.legaldesk.sudan/pdf');

  Future<Uint8List> toJpeg(Uint8List bytes) async =>
      (await _channel.invokeMethod<Uint8List>('toJpeg', {'bytes': bytes}))!;
}
