/// صيغ عرض مقروءة للتواريخ وأحجام الملفات.
String formatWhen(String iso) {
  if (iso.length <= 10) return iso;
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final t = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}، ${two(t.hour)}:${two(t.minute)}';
}

String formatBytes(int bytes, {bool arabic = true}) {
  if (bytes < 1024) return '$bytes ${arabic ? 'بايت' : 'B'}';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} ${arabic ? 'ك.ب' : 'KB'}';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} ${arabic ? 'م.ب' : 'MB'}';
}

String fileKindLabel(String mime, {bool arabic = true}) {
  if (mime == 'application/pdf') return 'PDF';
  if (mime.startsWith('image/')) return arabic ? 'صورة' : 'Image';
  if (mime.startsWith('text/')) return arabic ? 'ملف نصي' : 'Text';
  if (mime.contains('wordprocessingml')) return 'Word';
  if (mime.contains('spreadsheetml')) return 'Excel';
  return arabic ? 'ملف' : 'File';
}
