// لقطات المكتبة على عرض 360px:
// flutter test --update-goldens tool/library_screenshots_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/features/library/library_screen.dart';
import 'package:legaldesk/features/workspaces/presentation/vault_home_screen.dart';

// لا تحتاج القائمة إلى ملفات الخزينة، فقط قاعدة البيانات.
class _Session implements VaultSession {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Meta implements VaultMeta {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _font('IBMPlexSansArabic', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
        'assets/fonts/IBMPlexSansArabic-$w.ttf'
    ]);
    await _font('AppPhosphor', ['assets/icons/AppPhosphor.ttf']);
  });

  for (final brightness in Brightness.values) {
    for (final filled in [false, true]) {
      final name = '${brightness.name}_${filled ? 'items' : 'empty'}';
      testWidgets('library $name', (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final db = VaultDb.memory();
        await tester.runAsync(() async {
          await db.customSelect('SELECT 1').get();
          if (!filled) return;
          for (var n = 1; n <= 3; n++) {
            await db.customStatement(
                'INSERT INTO documents(document_id, original_name, safe_name, mime_type, '
                'size_bytes, sha256, encrypted_object_id, imported_at, created_by) VALUES '
                "('d$n', 'مذكرة دفاع في الدعوى المدنية المتعلقة بالنزاع على العقار رقم $n', "
                "'f$n', 'application/pdf', 1, 'x', 'o$n', '2026-12-01T10:00:00Z', 'u')");
          }
        });
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(brightness, fontFamily: 'IBMPlexSansArabic'),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: LibraryScreen(
                kind: LibraryKind.documents,
                open: OpenVault(
                  meta: _Meta(),
                  session: _Session(),
                  db: db,
                  guard: const PermissionGuard(role: AppRole.vaultOwner),
                  userId: 'u',
                ),
              ),
            ),
          ),
        ));
        for (var n = 0; n < 5; n++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 300));
        }
        await expectLater(
            find.byType(MaterialApp), matchesGoldenFile('screenshots/$name.png'));
        await tester.runAsync(db.close);
      });
    }
  }
}
