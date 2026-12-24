import 'package:legaldesk/core/theme/theme_mode_store.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/appearance/appearance.dart';
import '../core/design/tokens.dart';
import '../core/storage/vault.dart';
import '../features/settings/domain/settings_models.dart';
import 'router.dart';

final serviceProvider = Provider<VaultService>((_) => throw UnimplementedError());

final vaultsMetaProvider =
    FutureProvider<List<VaultMeta>>((ref) => ref.watch(serviceProvider).listMeta());

class LegalDeskApp extends StatelessWidget {
  const LegalDeskApp({super.key, required this.delegates});
  final List<LocalizationsDelegate<dynamic>> delegates;

  ThemeData _theme(AppSettingsModel? s, Brightness brightness) {
    final font = s?.fontFamily;
    final base = buildAppTheme(
      brightness,
      accentHex: s?.primaryColorHex ?? kGraphiteHex,
      // خط الواجهة المضمَّن، إلا إذا اختار المستخدم خط الجهاز. القيم القديمة
      // المحفوظة (مثل Traditional Arabic) تُقرأ على أنها الخط المضمَّن.
      fontFamily: font == 'System' ? null : AppFonts.ui,
      compact: s?.compactMode ?? false,
      background: appBackground.value,
    );
    return base.copyWith(
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const Icon(AppIcons.back),
        closeButtonIconBuilder: (_) => const Icon(AppIcons.close),
        drawerButtonIconBuilder: (_) => const Icon(AppIcons.menu),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([appAppearance, appThemeChoice, appBackground]),
        builder: (_, __) {
          final s = appAppearance.value;
          return MaterialApp.router(
            title: 'LegalDesk Sudan',
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: delegates,
            theme: _theme(s, Brightness.light),
            darkTheme: _theme(s, Brightness.dark),
            themeMode: appThemeChoice.value ??
                switch (s?.themePreference) {
                  AppThemePreference.light => ThemeMode.light,
                  AppThemePreference.dark => ThemeMode.dark,
                  _ => ThemeMode.system,
                },
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: s == null ? null : TextScaler.linear(s.fontScale),
              ),
              child: child!,
            ),
            routerConfig: appRouter,
          );
        },
      );
}
