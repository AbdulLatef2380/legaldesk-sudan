import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/notifications/alarm_service.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/hearings/data/case_repository.dart';
import 'package:legaldesk/features/hearings/data/reminder_repository.dart';
import 'vault_test.dart' show MemKeyStore;

class _FakeAlarmService implements AlarmService {
  _FakeAlarmService({required this.allowExact});
  final bool allowExact;
  final scheduledIds = <int>[];
  final cancelledIds = <int>[];

  @override
  Future<bool> canScheduleExactAlarms() async => allowExact;

  @override
  Future<void> openExactAlarmSettings() async {}

  @override
  Future<AlarmScheduleResult> scheduleReminder({
    required int alarmId,
    required DateTime fireAtUtc,
    required String title,
    String body = 'لديك تذكير محلي مستحق داخل التطبيق.',
    bool sound = true,
    bool vibrate = true,
  }) async {
    scheduledIds.add(alarmId);
    return AlarmScheduleResult(
      scheduled: true,
      exact: allowExact,
      permissionRequired: !allowExact,
    );
  }

  @override
  Future<void> cancelReminder(int alarmId) async {
    cancelledIds.add(alarmId);
  }
}

void main() {
  test('ReminderRepository handles exact alarm and Android 12+ inexact fallback', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('تذكيرات', 'password-rem'),
      'password-rem',
    );
    final db = await VaultDb.open(session);
    final cases = CaseRepository(db, const PermissionGuard(role: AppRole.lawyer));
    final taskId = await cases.addTask(title: 'مهمة اختبار تذكير');

    final exactFake = _FakeAlarmService(allowExact: true);
    final exactRepo = ReminderRepository(db, exactFake, guard: const PermissionGuard(role: AppRole.vaultOwner));
    final resExact = await exactRepo.schedule(
      taskId: taskId,
      fireAtUtc: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );
    expect(resExact.exact, isTrue);
    expect(exactFake.scheduledIds.length, 1);

    final fallbackFake = _FakeAlarmService(allowExact: false);
    final fallbackRepo = ReminderRepository(db, fallbackFake, guard: const PermissionGuard(role: AppRole.vaultOwner));
    final resInexact = await fallbackRepo.schedule(
      taskId: taskId,
      fireAtUtc: DateTime.now().toUtc().add(const Duration(hours: 2)),
    );
    expect(resInexact.exact, isFalse);
    expect(resInexact.permissionRequired, isTrue);

    final all = await exactRepo.listAll();
    expect(all.length, 2);
    expect(all.first.channel, 'exact_alarm');
    expect(all.last.channel, 'inexact_alarm');

    await exactRepo.cancel(all.first.reminderId);
    expect(exactFake.cancelledIds.length, 1);

    await db.close();
    session.lock();
  });
}
