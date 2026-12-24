import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/legal_library/data/library_files_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('library file is stored encrypted, listed, verified and not duplicated', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
        await service.create('ملفات', 'lib-pass-1'), 'lib-pass-1');
    final db = await VaultDb.open(session);
    final repo = LibraryFilesRepository(db, session, const PermissionGuard(role: AppRole.lawyer));
    final bytes = Uint8List.fromList(utf8.encode('نص اختبار'));

    Future<String> add() => repo.add(
        category: 'law', fileName: 'a.txt', bytes: bytes, title: 'ملف', publisher: 'مصدر');
    final id = await add();
    await expectLater(add(), throwsA(anything));

    await repo.saveNotes(id, 'ملاحظة');
    final file = (await repo.list()).single;
    expect(file.category, 'تشريعات');
    expect(file.notes, 'ملاحظة');
    expect(await repo.read(id), bytes);
    expect(await session.files(), contains(id));

    // المحامي لا يملك صلاحية الحذف النهائي، والمالك يملكها.
    await expectLater(repo.delete(id), throwsA(anything));
    final owner = LibraryFilesRepository(db, session, const PermissionGuard(role: AppRole.vaultOwner));
    await owner.delete(id);
    expect(await owner.list(), isEmpty);
    expect(await session.files(), isNot(contains(id)));
  });
}
