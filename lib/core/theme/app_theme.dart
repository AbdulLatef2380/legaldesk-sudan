import 'package:flutter/material.dart';

import '../design/motion.dart';
import '../design/tokens.dart';
import '../design/typography.dart';

/// لون وظيفي لكل منطقة من التطبيق. الأساس رمادي وأبيض، واللون لا يظهر إلا ليدل
/// على معنى: أين أنت، وما نوع السجل، وما الذي يستعجل.
enum Area { overview, work, docs, knowledge, system, urgent }

/// خلفية الصفحات: لون للوضع النهاري وآخر لليلي.
enum AppBackground {
  standard('كريمي (الهوية)', 'Ivory (brand)', Color(0xFFF5F3ED), Color(0xFF0D1928)),
  plain('أبيض / أسود', 'White / Black', Color(0xFFFFFFFF), Color(0xFF000000)),
  warm('دافئ', 'Warm', Color(0xFFF6F2EA), Color(0xFF1C1915)),
  blue('أزرق هادئ', 'Soft blue', Color(0xFFEDF2F8), Color(0xFF131A23)),
  green('أخضر هادئ', 'Soft green', Color(0xFFEDF4F0), Color(0xFF131C18));

  const AppBackground(this.labelAr, this.labelEn, this.light, this.dark);
  final String labelAr, labelEn;
  final Color light, dark;
}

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
    page: Color(0xFFF5F3ED),
    surface: Color(0xFFFFFFFF),
    muted: Color(0xFFECE9E1),
    line: Color(0xFFE5E1D8),
    ink: Color(0xFF202B36),
    inkMuted: Color(0xFF697581),
    overview: Color(0xFF14263D),
    work: Color(0xFF14263D),
    docs: Color(0xFF176B67),
    knowledge: Color(0xFF856134),
    system: Color(0xFF697581),
    urgent: Color(0xFFA63F36),
  );

  static const dark = AppPalette(
    page: Color(0xFF0D1928),
    surface: Color(0xFF14263D),
    muted: Color(0xFF1D334F),
    line: Color(0xFF2B425F),
    ink: Color(0xFFF5F3ED),
    inkMuted: Color(0xFFA9B4C0),
    overview: Color(0xFFC5D0DE),
    work: Color(0xFF9DB8DC),
    docs: Color(0xFF6FC2BC),
    knowledge: Color(0xFFD2AD7A),
    system: Color(0xFFA9B4C0),
    urgent: Color(0xFFEE978E),
  );

  AppPalette withPage(Color color) => AppPalette(
        page: color, surface: surface, muted: muted, line: line,
        ink: ink, inkMuted: inkMuted, overview: overview, work: work,
        docs: docs, knowledge: knowledge, system: system, urgent: urgent,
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

/// ألوان الهوية. الذهبي للتفاصيل المهمة فقط.
const Color kBrandNavy = Color(0xFF14263D);
const Color kBrandDeep = Color(0xFF0D1928);
const Color kBrandTeal = Color(0xFF176B67);
const Color kBrandGold = Color(0xFFB58A54);

/// اللون الافتراضي: كحلي الهوية.
const String kGraphiteHex = '#334155';

/// ثيم التطبيق المبني يدوياً (دون توليد ألوان من بذرة).
ThemeData buildAppTheme(
  Brightness brightness, {
  String accentHex = kGraphiteHex,
  String? fontFamily,
  bool compact = false,
  AppBackground background = AppBackground.standard,
}) {
  final isDark = brightness == Brightness.dark;
  final p = (isDark ? AppPalette.dark : AppPalette.light)
      .withPage(isDark ? background.dark : background.light);

  final Color accent;
  if (accentHex == kGraphiteHex) {
    accent = isDark ? const Color(0xFFC9D6E8) : kBrandNavy;
  } else {
    final chosen = Color(0xFF000000 | int.parse(accentHex.substring(1), radix: 16));
    accent = isDark ? Color.lerp(chosen, Colors.white, 0.58)! : chosen;
  }
  final onAccent = isDark ? kBrandDeep : Colors.white;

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
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: c, width: w),
      );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: fontFamily,
    fontFamilyFallback: AppFonts.uiFallback,
    visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
  );

  final text = AppType.scale(base.textTheme, p.inkMuted);

  return base.copyWith(
    extensions: [p],
    textTheme: text,
    splashFactory: InkRipple.splashFactory,
    splashColor: p.ink.withValues(alpha: 0.08),
    highlightColor: p.ink.withValues(alpha: 0.04),
    iconTheme: base.iconTheme.copyWith(size: AppIconSize.lg),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: AppPageTransitionsBuilder()},
    ),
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
      margin: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
      clipBehavior: Clip.antiAlias,
      shape: shape(AppRadius.card, p.line),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      shape: Border(),
      collapsedShape: Border(),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.inkMuted,
      subtitleTextStyle: text.bodySmall,
      minVerticalPadding: AppSpace.sm,
    ),
    // الأساسي: FilledButton. الثانوي: OutlinedButton. النصي: TextButton.
    // الخطير: AppButtonStyles. التحميل: AppButton.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, AppSize.control),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.xs),
        iconSize: AppIconSize.md,
        shape: shape(AppRadius.control),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, AppSize.control),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.xs),
        iconSize: AppIconSize.md,
        shape: shape(AppRadius.control),
        side: BorderSide(color: p.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, AppSize.textButton),
        iconSize: AppIconSize.md,
        shape: shape(AppRadius.control),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accent,
      foregroundColor: onAccent,
      elevation: 0,
      highlightElevation: 0,
      shape: shape(AppRadius.card),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: p.surface,
      selectedColor: p.muted,
      side: BorderSide(color: p.line),
      shape: shape(AppRadius.chip),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      border: field(p.line),
      enabledBorder: field(p.line),
      focusedBorder: field(accent, 2),
      errorBorder: field(p.urgent),
      focusedErrorBorder: field(p.urgent, 2),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      elevation: 3,
      shape: shape(AppRadius.popup, p.line),
      titleTextStyle: text.titleLarge?.copyWith(color: p.ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      showDragHandle: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.popup)),
      ),
    ),
    datePickerTheme: DatePickerThemeData(shape: shape(AppRadius.popup)),
    timePickerTheme: TimePickerThemeData(shape: shape(AppRadius.popup)),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      shape: shape(AppRadius.control, p.line),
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
      indicatorColor: kBrandGold,
      dividerColor: p.line,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.surface),
      shape: shape(AppRadius.control),
    ),
  );
}
