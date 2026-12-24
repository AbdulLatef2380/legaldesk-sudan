import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/storage/vault.dart';

class _Keys implements KeyStore {
  final map = <String, String>{};
  @override
  Future<String?> read(String k) async => map[k];
  @override
  Future<void> write(String k, String v) async => map[k] = v;
  @override
  Future<void> delete(String k) async => map.remove(k);
}

void main() {
  test('إضافة القفل وإزالته لا تفقد البيانات', () async {
    final root = await Directory.systemTemp.createTemp('lock');
    addTearDown(() => root.delete(recursive: true));
    final service = VaultService(root, _Keys());
    final first = service.newSecret();
    final id = await service.create('اختبار', first);
    await service.rememberSecret(id, first, LockMode.off);
    await (await service.unlock(id, first)).put('a', [1, 2, 3]);

    await service.setLock(id, LockMode.password, next: 'secret1');
    expect(await service.storedSecret(id), isNull);
    await expectLater(
        service.unlock(id, first), throwsA(isA<AuthenticationFailedError>()));

    await service.setLock(id, LockMode.off, current: 'secret1');
    final session = await service.unlock(id, (await service.storedSecret(id))!);
    expect(await session.get('a'), [1, 2, 3]);
  });
}
