import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/storage/vault.dart';

class MemKeyStore implements KeyStore {
  final m = <String, String>{};

  @override
  Future<String?> read(String k) async => m[k];

  @override
  Future<void> write(String k, String v) async => m[k] = v;

  @override
  Future<void> delete(String k) async => m.remove(k);
}

void main() {
  late Directory dir;
  late MemKeyStore keys;
  late VaultService service;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp();
    keys = MemKeyStore();
    service = VaultService(dir, keys, maxFailedAttempts: 3, baseLockoutSeconds: 60);
  });

  tearDown(() => dir.delete(recursive: true));

  test('wrong key fails and triggers rate limit after maxFailedAttempts', () async {
    final id = await service.create('A', 'password-a', type: VaultType.lawOffice);
    await expectLater(
      service.unlock(id, 'password-b'),
      throwsA(isA<AuthenticationFailedError>()),
    );
    await expectLater(
      service.unlock(id, 'password-c'),
      throwsA(isA<AuthenticationFailedError>()),
    );
    await expectLater(
      service.unlock(id, 'password-d'),
      throwsA(isA<RateLimitedError>()),
    );
    // حتى كلمة المرور الصحيحة تحجب أثناء فترة القفل.
    await expectLater(
      service.unlock(id, 'password-a'),
      throwsA(isA<RateLimitedError>()),
    );
  });

  test('isolation, tamper, lock, encrypted at rest, vault types', () async {
    final idA = await service.create('A', 'password-a', type: VaultType.lawOffice);
    final idB = await service.create('B', 'password-b', type: VaultType.courtRegistry);
    final metas = await service.listMeta();
    expect(metas.length, 2);
    expect(metas.firstWhere((m) => m.id == idB).type, VaultType.courtRegistry);

    final a = await service.unlock(idA, 'password-a');
    final b = await service.unlock(idB, 'password-b');
    await a.put('doc', 'synthetic-secret'.codeUnits);

    final f = File('${a.dir.path}/doc.enc');
    final bytes = await f.readAsBytes();
    expect(String.fromCharCodes(bytes), isNot(contains('synthetic-secret')));

    await f.copy('${b.dir.path}/doc.enc');
    await expectLater(b.get('doc'), throwsA(anything));

    bytes[14] ^= 1;
    await f.writeAsBytes(bytes);
    await expectLater(a.get('doc'), throwsA(anything));

    a.lock();
    expect(a.isLocked, isTrue);
    await expectLater(a.put('x', [1]), throwsA(isA<VaultLockedError>()));
  });

  test('deleteVault removes directory and keystore entry', () async {
    final id = await service.create('Temp', 'password-1');
    expect(await keys.read(id), isNotNull);
    await service.deleteVault(id);
    expect(await keys.read(id), isNull);
    expect(await service.list(), isEmpty);
  });

  test('rate limit persists across VaultService restart', () async {
    final id = await service.create('Persist', 'password-ok');
    await expectLater(
      service.unlock(id, 'bad-1'),
      throwsA(isA<AuthenticationFailedError>()),
    );
    await expectLater(
      service.unlock(id, 'bad-2'),
      throwsA(isA<AuthenticationFailedError>()),
    );
    await expectLater(
      service.unlock(id, 'bad-3'),
      throwsA(isA<RateLimitedError>()),
    );
    // محاكاة إعادة تشغيل التطبيق بإنشاء مثيل جديد بنفس KeyStore.
    final restarted = VaultService(dir, keys, maxFailedAttempts: 3, baseLockoutSeconds: 60);
    await expectLater(
      restarted.unlock(id, 'password-ok'),
      throwsA(isA<RateLimitedError>()),
    );
  });
}
