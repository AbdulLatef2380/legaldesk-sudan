import 'dart:io';
import 'package:flutter/material.dart';

/// اختيار النهاري/الليلي على مستوى الجهاز، ليسري أيضاً على شاشة الخزائن المقفلة.
/// لا يحتوي أي بيانات حساسة.
final ValueNotifier<ThemeMode?> appThemeChoice = ValueNotifier(null);

File? _file;

Future<void> loadThemeChoice(Directory base) async {
  _file = File('${base.path}/theme_mode');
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
