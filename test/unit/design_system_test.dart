import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/design/tokens.dart';
import 'package:legaldesk/core/theme/app_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    test('الثيم يطبّق قيم نظام التصميم (${brightness.name})', () {
      final t = buildAppTheme(brightness, fontFamily: AppFonts.ui);
      BorderRadius radiusOf(ShapeBorder? s) =>
          (s! as RoundedRectangleBorder).borderRadius as BorderRadius;

      expect(radiusOf(t.cardTheme.shape), BorderRadius.circular(16));
      expect(radiusOf(t.dialogTheme.shape), BorderRadius.circular(24));
      expect(
        (t.inputDecorationTheme.enabledBorder! as OutlineInputBorder).borderRadius,
        BorderRadius.circular(12),
      );
      expect(t.textTheme.bodyMedium!.fontFamily, AppFonts.ui);
      expect(
        t.filledButtonTheme.style!.minimumSize!.resolve(<WidgetState>{})!.height,
        AppSize.control,
      );
    });
  }

  test('المسافات من مضاعفات 4', () {
    for (final v in const [
      AppSpace.xxs,
      AppSpace.xs,
      AppSpace.sm,
      AppSpace.md,
      AppSpace.lg,
      AppSpace.xl,
      AppSpace.xxl,
      AppSpace.xxxl,
    ]) {
      expect(v % 4, 0);
    }
  });

  test('لا أيقونات Material ولا رموز تعبيرية في الواجهة', () {
    final materialIcon = RegExp(r'(?<![A-Za-z])(Icons|CupertinoIcons)\.');
    final emoji = RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final source = f.readAsStringSync();
      if (materialIcon.hasMatch(source) || emoji.hasMatch(source)) offenders.add(f.path);
    }
    expect(offenders, isEmpty);
  });
}
