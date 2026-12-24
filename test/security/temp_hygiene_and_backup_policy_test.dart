import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/backup/backup_scope.dart';
import 'package:legaldesk/core/security/temp_file_hygiene.dart';

void main() {
  test('حذف آمن للملفات المؤقتة الحساسة (OCR / التصدير)', () async {
    final dir = await Directory.systemTemp.createTemp('ld_hygiene_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final f = File('${dir.path}/ocr_temp.txt');
    await f.writeAsString('محتوى حساس مؤقت');
    final wiped = await TempFileHygiene.wipeTempDirectory(dir);
    expect(wiped, 1);
    expect(await f.exists(), isFalse);
  });

  test('التذكير الدوري بالنسخ الاحتياطي عند التأخر أو عدم وجود نسخة', () {
    expect(
      BackupReminderPolicy.isBackupOverdue(lastBackupUtc: null, intervalDays: 7),
      isTrue,
    );
    final now = DateTime.utc(2026, 12, 23);
    expect(
      BackupReminderPolicy.isBackupOverdue(
        lastBackupUtc: DateTime.utc(2026, 12, 10),
        intervalDays: 7,
        nowUtc: now,
      ),
      isTrue,
    );
    expect(
      BackupReminderPolicy.isBackupOverdue(
        lastBackupUtc: DateTime.utc(2026, 12, 21),
        intervalDays: 7,
        nowUtc: now,
      ),
      isFalse,
    );
  });
}
