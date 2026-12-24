import 'package:flutter/animation.dart';

/// قيم نظام التصميم. لا تُكتب الحواف أو المسافات أو مدد الحركة خارج هذا الملف
/// إلا بمضاعفات 4 المطابقة له (انظر docs/DESIGN_SYSTEM_AR.md).

/// المسافات: مضاعفات 4px.
abstract final class AppSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// الحواف.
abstract final class AppRadius {
  /// الشرائح والعناصر الصغيرة.
  static const double chip = 8;

  /// حقول الإدخال والأزرار والقوائم المنبثقة.
  static const double control = 12;

  /// البطاقات.
  static const double card = 16;

  /// النوافذ الحوارية واللوحات السفلية.
  static const double popup = 24;
}

/// ارتفاع عناصر التحكم.
abstract final class AppSize {
  static const double control = 48;
  static const double textButton = 40;
}

/// أحجام الأيقونات (Phosphor Regular، سماكة واحدة).
abstract final class AppIconSize {
  static const double sm = 16;
  static const double md = 20;
  static const double lg = 24;
  static const double xl = 40;
}

/// الحركة: قصيرة وهادئة.
abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration base = Duration(milliseconds: 200);
  static const Curve enter = Curves.easeOutCubic;
}

/// الخطوط المضمّنة في التطبيق.
abstract final class AppFonts {
  static const String ui = 'IBMPlexSansArabic';
  static const String legal = 'NotoNaskhArabic';

  /// تُجرَّب بالترتيب عند غياب محرف.
  static const List<String> uiFallback = [legal, 'Noto Sans Arabic', 'Roboto'];
  static const List<String> legalFallback = [ui, 'Noto Naskh Arabic', 'serif'];
}
