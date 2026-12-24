import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/features/vault_tools/transfer_package.dart';

void main() {
  test('الحزمة تُفتح بكلمة المرور الصحيحة فقط', () async {
    final sealed = await sealTransferPackage(
      const [TransferItem('a.txt', 'text/plain', [1, 2, 3])],
      'password-1',
    );
    final items = await openTransferPackage(sealed, 'password-1');
    expect(items.single.bytes, [1, 2, 3]);
    await expectLater(
      openTransferPackage(sealed, 'password-2'),
      throwsA(isA<IntegrityError>()),
    );
  });
}
