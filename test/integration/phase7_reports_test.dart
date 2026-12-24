import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/clients/data/client_repository.dart';
import 'package:legaldesk/features/legal_matters/data/matter_repository.dart';
import 'package:legaldesk/features/reports/data/reports_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('Phase 7: reports match source data and never leak across vaults', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());

    final idA = await service.create('خزينة أ', 'password-a');
    final idB = await service.create('خزينة ب', 'password-b');
    final sA = await service.unlock(idA, 'password-a');
    final sB = await service.unlock(idB, 'password-b');
    final dbA = await VaultDb.open(sA);
    final dbB = await VaultDb.open(sB);

    const guard = PermissionGuard(role: AppRole.lawyer);
    final clientsA = ClientRepository(dbA, guard);
    final mattersA = MatterRepository(dbA, guard);
    final c1 = await clientsA.create(fullName: 'عميل أ-1');
    final m1 = await mattersA.create(title: 'ملف مدني', clientId: c1, domainCode: 'civil');
    await mattersA.create(title: 'ملف تجاري', clientId: c1, domainCode: 'commercial');
    await mattersA.closeMatter(m1, reason: 'إغلاق تجريبي');

    final mattersB = MatterRepository(dbB, guard);
    await mattersB.create(title: 'ملف سري في خزينة ب', domainCode: 'criminal');

    final reportA = ReportsRepository(dbA, vaultId: idA);
    final reportB = ReportsRepository(dbB, vaultId: idB);

    final sumA = await reportA.dashboardSummary();
    final sumB = await reportB.dashboardSummary();
    expect(sumA.totalClients, 1);
    expect(sumA.totalMatters, 2);
    expect(sumA.openMatters, 1);
    expect(sumA.closedMatters, 1);
    expect(sumB.totalMatters, 1);

    final byDomainA = await reportA.mattersByDomain();
    expect(byDomainA, {'civil': 1, 'commercial': 1});
    expect(byDomainA.containsKey('criminal'), isFalse);

    final byClientA = await reportA.mattersByClient();
    expect(byClientA.length, 1);
    expect(byClientA.first['matter_count'], 2);

    final csvA = await reportA.exportSummaryCsv();
    expect(csvA, contains('section,key,count'));
    expect(csvA, contains('summary,total_matters,2'));
    expect(csvA, isNot(contains('criminal')));

    await dbA.close();
    await dbB.close();
    sA.lock();
    sB.lock();
  });
}
