import 'dart:io';
import 'dart:typed_data';

/// حارس تنظيف الملفات المؤقتة الحساسة (نسخ OCR المؤقتة، ملفات التصدير، والصور الوسيطة)
/// بحيث تُمسح محتوياتها بالأصفار قبل الحذف عند الانتهاء أو عند قفل الخزينة.
class TempFileHygiene {
  const TempFileHygiene._();

  /// استبدال محتوى الملف بالأصفار ثم حذفه محلياً.
  static Future<bool> secureWipeFile(File file) async {
    if (!await file.exists()) return false;
    try {
      final len = await file.length();
      if (len > 0) {
        final raf = await file.open(mode: FileMode.writeOnly);
        try {
          const chunkSize = 64 * 1024;
          final zeros = Uint8List(chunkSize);
          var remaining = len;
          while (remaining > 0) {
            final toWrite = remaining > chunkSize ? chunkSize : remaining;
            await raf.writeFrom(zeros, 0, toWrite);
            remaining -= toWrite;
          }
          await raf.flush();
        } finally {
          await raf.close();
        }
      }
      await file.delete();
      return true;
    } catch (_) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      return false;
    }
  }

  /// تنظيف جميع الملفات داخل مجلد مؤقت (مثل مجلد معالجة OCR أو معاينة الطباعة).
  static Future<int> wipeTempDirectory(Directory dir) async {
    if (!await dir.exists()) return 0;
    var wiped = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        if (await secureWipeFile(entity)) {
          wiped++;
        }
      }
    }
    return wiped;
  }
}
