import 'dart:math';

final _rng = Random.secure();

/// مولد معرفات UUID v4 عشوائية آمنة دون إضافة تبعيات خارجية.
String newUuidV4() {
  final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) => bytes
      .sublist(start, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

/// مولد معرف آمن للأسماء الداخلية للملفات (يقبل أحرف وأرقام وشرطة فقط).
String newObjectId([String prefix = 'obj']) {
  final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
  final token = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${prefix}_$token';
}

/// طابع زمني UTC موحد للتخزين في قاعدة البيانات.
String nowUtcIso() => DateTime.now().toUtc().toIso8601String();
