import 'package:flutter/material.dart';
import '../icons/app_icons.dart';
import '../theme/theme_mode_store.dart';

/// زر التبديل بين الوضع النهاري والليلي.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key, this.isArabic = true});
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: dark
          ? (isArabic ? 'الوضع النهاري' : 'Light mode')
          : (isArabic ? 'الوضع الليلي' : 'Dark mode'),
      // شمس في الليلي، وتباين في النهاري.
      icon: Icon(dark ? AppIcons.brightness6Outlined : AppIcons.contrast),
      onPressed: () => setThemeChoice(dark ? ThemeMode.light : ThemeMode.dark),
    );
  }
}
