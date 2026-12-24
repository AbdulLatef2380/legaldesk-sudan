import 'package:flutter/services.dart';

class BiometricService {
  const BiometricService();

  static const _channel = MethodChannel('com.legaldesk.sudan/biometric');

  /// ok أو none_enrolled أو unavailable.
  Future<String> status() async {
    try {
      return await _channel.invokeMethod<String>('status') ?? 'unavailable';
    } on PlatformException {
      return 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    }
  }

  /// false عند الإلغاء أو الفشل أو عدم توفر البصمة.
  Future<bool> authenticate() async {
    try {
      return await _channel.invokeMethod<bool>('authenticate') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
