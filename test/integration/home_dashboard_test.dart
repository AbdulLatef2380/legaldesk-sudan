import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/documents/data/document_repository.dart';
import 'package:legaldesk/features/dashboard/data/home_dashboard_repository.dart';
import 'package:legaldesk/features/dashboard/domain/home_dashboard_models.dart';
import 'package:legaldesk/features/reminders/data/reminders_repository.dart';
import 'package:legaldesk/features/reminders/domain/reminder_models.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('HomeDashboardRepository aggregates live matters, documents, reminders, tasks & audit', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('الرئيسية', 'home-pass-1'),
      'home-pass-1',
    );
    final db = await VaultDb.open(session);
    const guard = PermissionGuard(role: AppRole.lawyer);
    final docs = DocumentRepository(db, session, guard);
    final reminders = RemindersRepository(db, const PermissionGuard(role: AppRole.vaultOwner), actorId: 'lawyer_1');
    final home = HomeDashboardRepository(db);

    await db.addMatter('ملف عقد توريد');
    await docs.importOriginal(
      originalName: 'مرفق.txt',
      bytes: 'SYNTHETIC'.codeUnits,
      mimeType: 'text/plain',
    );
    await reminders.scheduleTaskReminders(
      title: 'مراجعة مذكرة',
      dueAtUtc: DateTime.now().toUtc().add(const Duration(days: 2)),
      type: ReminderType.task,
      offsetsMinutes: const [60],
    );

    final snap = await home.loadSnapshot();
    expect(snap.mattersCount, 1);
    expect(snap.recentDocuments.length, 1);
    expect(snap.pendingTasks.length, 1);
    expect(snap.upcomingDeadlines.length, 1);
    expect(snap.recentActivities, isNotEmpty);
    expect(QuickShortcutId.values.length, 6);

    await db.close();
    session.lock();
  });
}
