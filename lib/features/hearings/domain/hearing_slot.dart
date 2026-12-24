import '../../../core/security/app_error.dart';

/// يتحقق من تاريخ `YYYY-MM-DD` حقيقي (يرفض 2026-02-30) ويعيده كما هو.
String requireHearingDate(String raw) {
  final s = raw.trim();
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m != null) {
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    final dt = DateTime.utc(y, mo, d);
    if (dt.year == y && dt.month == mo && dt.day == d) return s;
  }
  throw const ValidationError('تاريخ الجلسة غير صالح. الصيغة YYYY-MM-DD.');
}

/// القيمة المخزنة في `hearings.scheduled_at`: وقت UTC عند تحديد الساعة،
/// والتاريخ وحده (دون إزاحة) عند عدم تحديدها. [time] بالتوقيت المحلي.
String hearingSlotUtc(String date, String? time) {
  final d = requireHearingDate(date);
  final t = time?.trim() ?? '';
  if (t.isEmpty) return d;
  final m = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$').firstMatch(t);
  if (m == null) throw const ValidationError('وقت الجلسة غير صالح. الصيغة HH:MM.');
  final day = DateTime.parse(d);
  return DateTime(day.year, day.month, day.day, int.parse(m[1]!), int.parse(m[2]!))
      .toUtc()
      .toIso8601String();
}
