import 'package:flutter/material.dart';

/// لون وظيفي لكل منطقة من التطبيق. الأساس رمادي وأبيض، واللون لا يظهر إلا ليدل
/// على معنى: أين أنت، وما نوع السجل، وما الذي يستعجل.
enum Area { overview, work, docs, knowledge, system, urgent }

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.page,
    required this.surface,
    required this.muted,
    required this.line,
    required this.ink,
    required this.inkMuted,
    required this.overview,
    required this.work,
    required this.docs,
    required this.knowledge,
    required this.system,
    required this.urgent,
  });

  final Color page, surface, muted, line, ink, inkMuted;
  final Color overview, work, docs, knowledge, system, urgent;

  static const light = AppPalette(
    page: Color(0xFFF4F5F7),
    surface: Color(0xFFFFFFFF),
    muted: Color(0xFFE9EBEE),
    line: Color(0xFFE0E3E8),
    ink: Color(0xFF1D2024),
    inkMuted: Color(0xFF585F68),
    overview: Color(0xFF454D57),
    work: Color(0xFF2D5F8F),
    docs: Color(0xFF1F6E66),
    knowledge: Color(0xFF855D14),
    system: Color(0xFF636A73),
    urgent: Color(0xFFA63F36),
  );

  static const dark = AppPalette(
    page: Color(0xFF17191C),
    surface: Color(0xFF202327),
    muted: Color(0xFF2B2F34),
    line: Color(0xFF383D44),
    ink: Color(0xFFECEEF0),
    inkMuted: Color(0xFFA6AEB7),
    overview: Color(0xFFBAC2CC),
    work: Color(0xFF8DB8E3),
    docs: Color(0xFF7DC6BD),
    knowledge: Color(0xFFDDB666),
    system: Color(0xFF9FA7B1),
    urgent: Color(0xFFEE978E),
  );

  Color of(Area area) => switch (area) {
        Area.overview => overview,
        Area.work => work,
        Area.docs => docs,
        Area.knowledge => knowledge,
        Area.system => system,
        Area.urgent => urgent,
      };

  /// خلفية خفيفة بلون المنطقة لمربعات الأيقونات.
  Color tint(Area area) => Color.alphaBlend(of(area).withValues(alpha: 0.12), surface);

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

extension AppPaletteX on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? AppPalette.dark
          : AppPalette.light);
}

/// رمادي النصوص الثانوية المقروء على السطحين الفاتح والداكن.
const Color kHintGrey = Color(0xFF777E87);

/// اللون الافتراضي: جرافيت محايد.
const String kGraphiteHex = '#334155';

/// ثيم التطبيق المبني يدوياً (دون توليد ألوان من بذرة).
ThemeData buildAppTheme(
  Brightness brightness, {
  String accentHex = kGraphiteHex,
  String? fontFamily,
  bool compact = false,
}) {
  final isDark = brightness == Brightness.dark;
  final p = isDark ? AppPalette.dark : AppPalette.light;

  final Color accent;
  if (accentHex == kGraphiteHex) {
    accent = isDark ? const Color(0xFFCBD5E6) : const Color(0xFF1B2A41);
  } else {
    final chosen = Color(0xFF000000 | int.parse(accentHex.substring(1), radix: 16));
    accent = isDark ? Color.lerp(chosen, Colors.white, 0.58)! : chosen;
  }
  final onAccent = isDark ? const Color(0xFF17191C) : Colors.white;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: accent,
    onPrimary: onAccent,
    primaryContainer: p.muted,
    onPrimaryContainer: p.ink,
    secondary: p.work,
    onSecondary: onAccent,
    secondaryContainer: p.muted,
    onSecondaryContainer: p.ink,
    tertiary: p.docs,
    onTertiary: onAccent,
    tertiaryContainer: p.muted,
    onTertiaryContainer: p.ink,
    error: p.urgent,
    onError: onAccent,
    errorContainer: p.tint(Area.urgent),
    onErrorContainer: p.ink,
    surface: p.surface,
    onSurface: p.ink,
    onSurfaceVariant: p.inkMuted,
    surfaceDim: p.page,
    surfaceBright: p.surface,
    surfaceContainerLowest: p.surface,
    surfaceContainerLow: p.surface,
    surfaceContainer: p.surface,
    surfaceContainerHigh: p.surface,
    surfaceContainerHighest: p.muted,
    outline: isDark ? const Color(0xFF6B737D) : const Color(0xFF8A919A),
    outlineVariant: p.line,
    inverseSurface: p.ink,
    onInverseSurface: p.surface,
    inversePrimary: isDark ? const Color(0xFF30363E) : const Color(0xFFDADEE3),
    surfaceTint: Colors.transparent,
  );

  RoundedRectangleBorder shape(double r, [Color? side]) => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(r),
        side: side == null ? BorderSide.none : BorderSide(color: side),
      );
  OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: c, width: w),
      );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: fontFamily,
    visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
  );

  TextStyle? strong(TextStyle? s, double size) =>
      s?.copyWith(fontSize: size, fontWeight: FontWeight.w700, letterSpacing: 0, height: 1.35);
  TextStyle? body(TextStyle? s) => s?.copyWith(letterSpacing: 0, height: 1.5);
  final t = base.textTheme;
  final text = t.copyWith(
    headlineSmall: strong(t.headlineSmall, 22),
    titleLarge: strong(t.titleLarge, 19),
    titleMedium: strong(t.titleMedium, 16),
    titleSmall: strong(t.titleSmall, 14),
    bodyLarge: body(t.bodyLarge),
    bodyMedium: body(t.bodyMedium),
    bodySmall: body(t.bodySmall)?.copyWith(color: p.inkMuted),
  );

  return base.copyWith(
    extensions: [p],
    textTheme: text,
    scaffoldBackgroundColor: p.page,
    dividerTheme: DividerThemeData(color: p.line, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: p.page,
      foregroundColor: p.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(color: p.ink),
      shape: Border(bottom: BorderSide(color: p.line)),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
      clipBehavior: Clip.antiAlias,
      shape: shape(12, p.line),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.inkMuted,
      subtitleTextStyle: text.bodySmall,
      minVerticalPadding: 10,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48), shape: shape(8)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: shape(8),
        side: BorderSide(color: p.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: shape(8)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accent,
      foregroundColor: onAccent,
      elevation: 1,
      highlightElevation: 2,
      shape: shape(10),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: p.surface,
      selectedColor: p.muted,
      side: BorderSide(color: p.line),
      shape: shape(8),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      border: field(p.line),
      enabledBorder: field(p.line),
      focusedBorder: field(accent, 2),
      errorBorder: field(p.urgent),
      focusedErrorBorder: field(p.urgent, 2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      elevation: 3,
      shape: shape(12, p.line),
      titleTextStyle: text.titleLarge?.copyWith(color: p.ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      showDragHandle: true,
    ),
    drawerTheme: DrawerThemeData(backgroundColor: p.surface),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      elevation: 0,
      height: 72,
      indicatorColor: p.muted,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => text.labelMedium?.copyWith(
            letterSpacing: 0,
            color: states.contains(WidgetState.selected) ? p.ink : p.inkMuted,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          )),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: p.surface,
      indicatorColor: p.muted,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: p.ink,
      unselectedLabelColor: p.inkMuted,
      indicatorColor: accent,
      dividerColor: p.line,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.surface),
      shape: shape(8),
    ),
  );
}
