import 'core/theme/device_prefs.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'core/export/pdf_unicode_writer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'app/app.dart';
import 'app/bootstrap.dart';
import 'core/storage/vault.dart';
import 'core/theme/theme_mode_store.dart';
import 'core/security/temp_file_hygiene.dart';
import 'features/legal/data/consent_store.dart';
import 'features/legal/presentation/consent_gate.dart';
import 'features/onboarding/data/user_profile_store.dart';
import 'features/onboarding/presentation/welcome_flow.dart';

class SecureKeyStore implements KeyStore {
  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<String?> read(String k) => _storage.read(key: k);

  @override
  Future<void> write(String k, String v) => _storage.write(key: k, value: v);

  @override
  Future<void> delete(String k) => _storage.delete(key: k);
}

Future<void> main() async {
  bootstrapAppBindings();
  final fontData = await rootBundle.load('assets/fonts/DejaVuSans.ttf');
  PdfFont.instance = PdfFont(Uint8List.sublistView(fontData));
  for (final family in const ['NotoNaskhArabic', 'IBMPlexSansArabic']) {
    final data = await rootBundle.load('assets/fonts/$family-Regular.ttf');
    PdfFont.families[family] = PdfFont(Uint8List.sublistView(data));
  }
  try {
    // بقايا مؤقتة من جلسة سابقة (طباعة، OCR).
    await TempFileHygiene.wipeTempDirectory(await getTemporaryDirectory());
  } catch (_) {}
  final base = await getApplicationSupportDirectory();
  await loadThemeChoice(base);
  await DevicePrefs.load(base);
  runApp(
    ProviderScope(
      overrides: [
        consentStoreProvider.overrideWithValue(
          ConsentStore(File('${base.path}/legal_consent.json')),
        ),
        userProfileStoreProvider.overrideWithValue(
          UserProfileStore(File('${base.path}/user_profile.json')),
        ),
        serviceProvider.overrideWithValue(
          VaultService(Directory('${base.path}/vaults'), SecureKeyStore()),
        ),
      ],
      child: LegalDeskApp(delegates: GlobalMaterialLocalizations.delegates),
    ),
  );
}
