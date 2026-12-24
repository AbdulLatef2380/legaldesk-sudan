import 'dart:io';
import 'package:flutter/material.dart';
import 'app_theme.dart';

/// خلفية الصفحات على مستوى الجهاز (مثل وضع الثيم).
final ValueNotifier<AppBackground> appBackground =
    ValueNotifier(AppBackground.standard);
File? _backgroundFile;

/// اختيار النهاري/الليلي على مستوى الجهاز، ليسري أيضاً على شاشة الخزائن المقفلة.
/// لا يحتوي أي بيانات حساسة.
final ValueNotifier<ThemeMode?> appThemeChoice = ValueNotifier(null);

File? _file;

Future<void> loadThemeChoice(Directory base) async {
  _file = File('${base.path}/theme_mode');
  _backgroundFile = File('${base.path}/background');
  try {
    if (await _backgroundFile!.exists()) {
      final name = (await _backgroundFile!.readAsString()).trim();
      appBackground.value =
          AppBackground.values.asNameMap()[name] ?? AppBackground.standard;
    }
  } catch (_) {}
  try {
    if (await _file!.exists()) {
      final name = (await _file!.readAsString()).trim();
      appThemeChoice.value = ThemeMode.values.asNameMap()[name];
    }
  } catch (_) {
    // تعذر القراءة: يُتبع النظام.
  }
}

Future<void> setThemeChoice(ThemeMode mode) async {
  appThemeChoice.value = mode;
  try {
    await _file?.writeAsString(mode.name, flush: true);
  } catch (_) {
    // يبقى الاختيار سارياً لهذه الجلسة.
  }
}

Future<void> setBackground(AppBackground value) async {
  appBackground.value = value;
  try {
    await _backgroundFile?.writeAsString(value.name, flush: true);
  } catch (_) {}
}
