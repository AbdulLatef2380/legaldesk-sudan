import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/appearance/appearance.dart';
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
    final hex = s?.primaryColorHex ?? '#14532D';
    final font = s?.fontFamily;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorSchemeSeed: Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
      // الخط غير المضمَّن أو غير المتوفر على الجهاز يرجع إلى خط النظام.
      fontFamily: font == 'System' ? null : font,
      visualDensity: (s?.compactMode ?? false)
          ? VisualDensity.compact
          : VisualDensity.standard,
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppSettingsModel?>(
        valueListenable: appAppearance,
        builder: (_, s, __) => MaterialApp.router(
          title: 'LegalDesk Sudan',
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: delegates,
          theme: _theme(s, Brightness.light),
          darkTheme: _theme(s, Brightness.dark),
          themeMode: switch (s?.themePreference) {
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
        ),
      );
}
