import 'dart:typed_data';
import 'package:flutter/services.dart';

/// وظائف الجهاز: منع لقطة الشاشة والطباعة.
class DeviceService {
  const DeviceService();

  static const _channel = MethodChannel('com.legaldesk.sudan/device');

  Future<void> setSecure(bool secure) async {
    await _channel.invokeMethod<void>('setSecure', {'secure': secure});
  }

  Future<void> printPdf(Uint8List bytes, String name) async {
    await _channel.invokeMethod<void>('printPdf', {'bytes': bytes, 'name': name});
  }
}
