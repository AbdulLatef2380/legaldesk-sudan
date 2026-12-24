import '../security/reauth_gate.dart';
import 'package:flutter/services.dart';

/// نتيجة اختيار ملف عبر Android Storage Access Framework (SAF).
class PickedDocument {
  const PickedDocument({
    required this.name,
    required this.mimeType,
    required this.bytes,
  });

  final String name;
  final String mimeType;
  final Uint8List bytes;
}

/// واجهة SAF مستقلة عن المنصة لتسهيل الاختبار دون Android فعلي.
abstract class SafService {
  Future<PickedDocument?> pickDocument();
  Future<bool> saveExportFile({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  });
}

/// تنفيذ Android SAF عبر MethodChannel دون إضافة أي حزمة خارجية.
class MethodChannelSafService implements SafService {
  const MethodChannelSafService();

  /// صحيح أثناء ظهور منتقي النظام، حتى لا يقفل الانتقال للخلفية الخزينة.
  static bool busy = false;

  static const MethodChannel _channel = MethodChannel('com.legaldesk.sudan/saf');

  @override
  Future<PickedDocument?> pickDocument() async {
    busy = true;
    try {
    final res = await _channel.invokeMapMethod<String, dynamic>('pickDocument');
    if (res == null) return null;
    final bytes = res['bytes'];
    if (bytes is! Uint8List) return null;
    return PickedDocument(
      name: (res['name'] as String?) ?? 'document.bin',
      mimeType: (res['mimeType'] as String?) ?? 'application/octet-stream',
      bytes: bytes,
    );
      } finally {
      busy = false;
    }
  }

  @override
  Future<bool> saveExportFile({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (!await ReauthGate.confirm()) return false;
    busy = true;
    try {
    final ok = await _channel.invokeMethod<bool>('saveExportFile', {
      'fileName': fileName,
      'mimeType': mimeType,
      'bytes': bytes,
    });
    return ok ?? false;
      } finally {
      busy = false;
    }
  }

  /// تصدير ملف من القرص دون تحميله في ذاكرة Dart.
  Future<bool> saveExportPath(String fileName, String path) async {
    if (!await ReauthGate.confirm()) return false;
    busy = true;
    try {
      return await _channel.invokeMethod<bool>('saveExportFile', {
            'fileName': fileName,
            'mimeType': 'application/octet-stream',
            'path': path,
          }) ??
          false;
    } finally {
      busy = false;
    }
  }
}
