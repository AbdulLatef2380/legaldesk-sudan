import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/storage/vault.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  late Directory dir;
  late VaultSession session;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp();
    final s = VaultService(dir, MemKeyStore());
    session = await s.unlock(await s.create('A', 'password-a'), 'password-a');
  });

  tearDown(() => dir.delete(recursive: true));

  test('db and WAL hold no plaintext', () async {
    final db = await VaultDb.open(session);
    await db.addMatter('SYNTHETIC-MARKER');
    expect(await File('${session.dir.path}/vault.db-wal').exists(), isTrue);
    for (final n in ['vault.db', 'vault.db-wal']) {
      final text =
          String.fromCharCodes(await File('${session.dir.path}/$n').readAsBytes());
      expect(text, isNot(contains('SYNTHETIC-MARKER')));
      expect(text, isNot(contains('SQLite format 3')));
    }
    expect(await db.count('audit_events'), 1);
    await db.close();
  });

  test('rollback journal holds no plaintext', () async {
    final db = await VaultDb.open(session, journalMode: 'DELETE');
    await db.transaction(() async {
      await db.addMatter('SYNTHETIC-JOURNAL-MARKER');
      final journal = File('${session.dir.path}/vault.db-journal');
      if (await journal.exists()) {
        final text = String.fromCharCodes(await journal.readAsBytes());
        expect(text, isNot(contains('SYNTHETIC-JOURNAL-MARKER')));
      }
    });
    final dbFile =
        String.fromCharCodes(await File('${session.dir.path}/vault.db').readAsBytes());
    expect(dbFile, isNot(contains('SYNTHETIC-JOURNAL-MARKER')));
    await db.close();
  });

  test('wrong key fails', () async {
    final db = await VaultDb.open(session);
    await db.addMatter('x');
    await db.close();
    final wrong = VaultSession(session.id, session.dir, await _otherKey());
    final bad = await VaultDb.open(wrong);
    await expectLater(bad.count('matters'), throwsA(anything));
    await bad.close();
  });

  test('migration 1 to 2 to 3 keeps data and enables append-only audit', () async {
    var db = await VaultDb.open(session, version: 1);
    await db.customStatement("INSERT INTO matters(title) VALUES ('old-v1')");
    await db.close();

    db = await VaultDb.open(session, version: 2);
    expect(await db.count('matters'), 1);
    await db.addMatter('mid-v2');
    await db.close();

    db = await VaultDb.open(session, version: 3);
    expect(await db.count('matters'), 2);
    expect(await db.count('audit_events'), 1);

    // اختبار منع تعديل أو حذف سجل التدقيق (append-only).
    await expectLater(
      db.customStatement("UPDATE audit_events SET action = 'tampered'"),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM audit_events'),
      throwsA(anything),
    );

    // اختبار تفعيل Foreign Keys.
    await expectLater(
      db.customStatement(
        "INSERT INTO court_cases(case_id, matter_id, domain_code, created_at, updated_at) "
        "VALUES ('c1', 999999, 'civil', '2026-01-01', '2026-01-01')",
      ),
      throwsA(anything),
    );
    await db.close();
  });
}

Future<SecretKey> _otherKey() => AesGcm.with256bits().newSecretKey();
