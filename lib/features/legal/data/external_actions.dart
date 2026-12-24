import 'package:flutter/services.dart';

/// فتح الروابط والمشاركة عبر تطبيقات الجهاز (دون إذن إنترنت للتطبيق).
class ExternalActions {
  const ExternalActions();
  static const _channel = MethodChannel('com.legaldesk.sudan/device');

  Future<bool> _call(String method, Map<String, Object> args) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> openUrl(String url) => _call('openUrl', {'url': url});
  Future<bool> shareText(String text) => _call('shareText', {'text': text});
  Future<bool> composeEmail(String to, String subject, String body) =>
      _call('composeEmail', {'to': to, 'subject': subject, 'body': body});

  Future<String> appVersion() async {
    try {
      return await _channel.invokeMethod<String>('appVersion') ?? '';
    } catch (_) {
      return '';
    }
  }
}
