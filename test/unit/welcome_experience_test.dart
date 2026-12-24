import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/platform/biometric_service.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/legal/data/consent_store.dart';
import 'package:legaldesk/features/onboarding/data/user_profile_store.dart';
import 'package:legaldesk/features/onboarding/presentation/protection_step.dart';

class _Keys implements KeyStore {
  final map = <String, String>{};
  @override
  Future<String?> read(String k) async => map[k];
  @override
  Future<void> write(String k, String v) async => map[k] = v;
  @override
  Future<void> delete(String k) async => map.remove(k);
}

class _NoFinger extends BiometricService {
  const _NoFinger();
  @override
  Future<bool> authenticate() async => false;
  @override
  Future<String> status() async => 'unavailable';
}

void main() {
  late Directory dir;
  late VaultService service;
  late UserProfileStore profile;
  late ConsentStore consent;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('welcome');
    service = VaultService(Directory('${dir.path}/vaults'), _Keys());
    profile = UserProfileStore(File('${dir.path}/user_profile.json'));
    consent = ConsentStore(File('${dir.path}/consent.json'));
  });
  tearDown(() => dir.delete(recursive: true));

  testWidgets('الرجوع إلى شاشة الحماية يحفظ الاختيار', (tester) async {
    ProtectionChoice? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ProtectionForm(
            biometric: const _NoFinger(),
            initial: (mode: LockMode.password, password: 'password123'),
            onDone: (c) => result = c,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final done = find.byKey(const Key('protection_done'));
    await tester.ensureVisible(done);
    await tester.tap(done);
    expect(result, (mode: LockMode.password, password: 'password123'));
  });

  test('المستخدم الجديد وحده يرى الترحيب', () async {
    expect(await profile.isNewUser(service, consent), isTrue);
    await profile.saveName('  أنور  ');
    expect(await profile.loadName(), 'أنور');
    expect(await profile.isNewUser(service, consent), isFalse);
  });

  test('صاحب خزينة قائمة لا يرى الترحيب', () async {
    await service.create('قديمة', 'password123');
    expect(await profile.isNewUser(service, consent), isFalse);
  });

  test('من وافق سابقاً ثم حذف خزائنه لا يرى الترحيب', () async {
    await consent.accept();
    expect(await profile.isNewUser(service, consent), isFalse);
  });

  test('بدون قفل: يُحفظ السر والنوع لكل خزينة', () async {
    final id = await createSecuredVault(service, 'أرشيف',
        VaultType.personalArchive, (mode: LockMode.off, password: null));
    expect(await service.lockMode(id), LockMode.off);
    expect((await service.getMeta(id))!.type, VaultType.personalArchive);
    (await service.unlock(id, (await service.storedSecret(id))!)).lock();
  });

  test('كلمة المرور: لا يبقى سر مخزن', () async {
    final id = await createSecuredVault(service, 'مكتب', VaultType.lawOffice,
        (mode: LockMode.password, password: 'password123'));
    expect(await service.lockMode(id), LockMode.password);
    expect(await service.storedSecret(id), isNull);
    (await service.unlock(id, 'password123')).lock();
  });

  test('إلغاء البصمة لا يترك خزينة', () async {
    await expectLater(
      createSecuredVault(service, 'مكتب', VaultType.lawOffice,
          (mode: LockMode.biometric, password: 'password123'),
          biometric: const _NoFinger()),
      throwsA(isA<ValidationError>()),
    );
    expect(await service.listMeta(), isEmpty);
  });
}
