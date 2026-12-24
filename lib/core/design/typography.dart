import 'package:flutter/material.dart';

import 'tokens.dart';

abstract final class AppType {
  /// سلم أحجام الواجهة. ارتفاع السطر أوسع من الافتراضي ليناسب العربية.
  static TextTheme scale(TextTheme t, Color muted) {
    TextStyle? s(TextStyle? base, double size, FontWeight weight, double height) =>
        base?.copyWith(
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: 0,
        );
    return t.copyWith(
      headlineSmall: s(t.headlineSmall, 22, FontWeight.w700, 1.4),
      titleLarge: s(t.titleLarge, 20, FontWeight.w700, 1.4),
      titleMedium: s(t.titleMedium, 16, FontWeight.w600, 1.4),
      titleSmall: s(t.titleSmall, 14, FontWeight.w600, 1.4),
      bodyLarge: s(t.bodyLarge, 16, FontWeight.w400, 1.6),
      bodyMedium: s(t.bodyMedium, 14, FontWeight.w400, 1.6),
      bodySmall: s(t.bodySmall, 12, FontWeight.w400, 1.5)?.copyWith(color: muted),
      labelLarge: s(t.labelLarge, 14, FontWeight.w600, 1.4),
      labelMedium: s(t.labelMedium, 12, FontWeight.w500, 1.4),
      labelSmall: s(t.labelSmall, 12, FontWeight.w500, 1.4),
    );
  }

  /// للمتون القانونية الطويلة: مواد، نماذج، شروط، إجراءات.
  static TextStyle legal(BuildContext context) =>
      (Theme.of(context).textTheme.bodyLarge ?? const TextStyle()).copyWith(
        fontFamily: AppFonts.legal,
        fontFamilyFallback: AppFonts.legalFallback,
        fontSize: 17,
        height: 1.9,
      );
}
