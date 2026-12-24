import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/features/clients/data/client_repository.dart';
import 'package:legaldesk/features/hearings/data/case_repository.dart';
import 'package:legaldesk/features/reports/data/reports_repository.dart';
import 'package:legaldesk/features/legal_matters/data/matter_repository.dart';

void main() {
  test('عزل الملفات والعملاء بين المستخدمين مع التفويض', () async {
    final db = VaultDb(NativeDatabase.memory(), VaultDb.currentSchemaVersion);
    for (final (id, role) in [('a', 'lawyer'), ('b', 'lawyer'), ('v', 'viewer')]) {
      await db.customStatement(
          'INSERT INTO local_users(user_id, display_name, role_code, status, created_at) '
          "VALUES ('$id', '$id', '$role', 'active', '2026-01-01')");
    }
    void signIn(String id, String role) => db
      ..sessionUserId = id
      ..sessionRole = role;
    const lawyer = PermissionGuard(role: AppRole.lawyer);
    final matters = MatterRepository(db, lawyer);
    final clients = ClientRepository(db, lawyer);

    signIn('a', 'lawyer');
    final client = await clients.create(fullName: 'عميل تجريبي');
    final id = await matters.create(title: 'ملف أ', clientId: client);
    expect((await matters.list()).length, 1);

    signIn('b', 'lawyer');
    expect(await matters.list(), isEmpty);
    expect(await matters.list(query: 'ملف'), isEmpty);
    await expectLater(matters.setAccess(id, 'b', true), throwsA(anything));

    signIn('v', 'viewer');
    expect(await matters.list(), isEmpty);
    expect(await clients.list(), isEmpty);

    signIn('a', 'lawyer');
    await matters.setAccess(id, 'v', true);
    signIn('v', 'viewer');
    expect((await matters.list()).length, 1);
    expect((await clients.list()).length, 1);

    // المهام المرتبطة بملف وأعداد التقارير تتبع العزل نفسه.
    signIn('a', 'lawyer');
    await CaseRepository(db, lawyer, actorId: 'a')
        .addTask(title: 'مهمة أ', linkedEntityType: 'matter', linkedEntityId: '$id');
    final reports = ReportsRepository(db, vaultId: 'x');
    expect((await reports.dashboardSummary()).pendingTasks, 1);
    signIn('b', 'lawyer');
    expect(await CaseRepository(db, lawyer, actorId: 'b').listTasks(), isEmpty);
    final other = await reports.dashboardSummary();
    expect(other.pendingTasks, 0);
    expect(other.totalMatters, 0);
    await db.close();
  });
}
