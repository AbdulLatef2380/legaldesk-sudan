import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legaldesk/core/database/db.dart';
import 'package:legaldesk/core/security/app_error.dart';
import 'package:legaldesk/core/permissions/rbac.dart';
import 'package:legaldesk/core/storage/vault.dart';
import 'package:legaldesk/features/hearings/data/case_repository.dart';
import 'package:legaldesk/features/clients/data/client_repository.dart';
import 'package:legaldesk/features/finance/data/fees_expenses_repository.dart';
import 'package:legaldesk/features/finance/domain/fees_expenses_models.dart';
import 'package:legaldesk/features/legal_matters/data/matter_repository.dart';
import '../security/vault_test.dart' show MemKeyStore;

void main() {
  test('FeesExpenses full workflow: agreement, payments, immutable receipts, expenses, procedural fees, statement & monthly report', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('مكتب محاماة - مالية', 'password-fin-1'),
      'password-fin-1',
    );
    final db = await VaultDb.open(session);
    const lawyer = PermissionGuard(role: AppRole.lawyer);
    final clients = ClientRepository(db, lawyer);
    final matters = MatterRepository(db, lawyer);
    final cases = CaseRepository(db, lawyer);
    final fees = FeesExpensesRepository(db, lawyer, actorId: 'lawyer_1');

    final clientId = await clients.create(fullName: 'شركة النيل للتجارة');
    final matterId = await matters.create(title: 'مطالبة مالية تجارية', clientId: clientId);
    final caseId = await cases.createCase(matterId: matterId, domainCode: 'commercial');

    // 1. الاتفاق المالي مع العميل
    final agreement = await fees.createAgreement(
      clientId: clientId,
      matterId: matterId,
      caseId: caseId,
      agreementRef: 'AG-2026-01',
      title: 'عقد تمثيل في دعوى مطالبة مالية',
      billingModel: FeeBillingModel.fixedFee,
      agreedAmountMinor: 500000, // 5,000.00 SDG
      currencyCode: 'SDG',
      signedDateUtc: '2026-12-01T09:00:00Z',
    );
    expect(agreement.status, 'active');

    // 2. تسجيل دفعة أولى مع إيصال متسلسل
    final p1 = await fees.recordPaymentWithReceipt(
      clientId: clientId,
      agreementId: agreement.agreementId,
      amountMinor: 200000, // 2,000.00 SDG
      currencyCode: 'SDG',
      purpose: PaymentPurpose.retainerAdvance,
      method: PaymentMethod.bankTransfer,
      referenceNo: 'TRX-1001',
      paidAtUtc: '2026-12-05T10:00:00Z',
    );
    expect(p1.receipt.receiptNo, 'RCP-2026-0001');
    expect(p1.receipt.status, 'issued');

    // 3. تسجيل دفعة ثانية
    final p2 = await fees.recordPaymentWithReceipt(
      clientId: clientId,
      agreementId: agreement.agreementId,
      amountMinor: 100000, // 1,000.00 SDG
      currencyCode: 'SDG',
      purpose: PaymentPurpose.legalFee,
      method: PaymentMethod.cash,
      paidAtUtc: '2026-12-10T12:00:00Z',
    );
    expect(p2.receipt.receiptNo, 'RCP-2026-0002');

    // 4. منع حذف الإيصال نهائياً عبر trigger
    await expectLater(
      db.customStatement('DELETE FROM payment_receipts'),
      throwsA(anything),
    );

    // 5. الرصيد المتبقي على الاتفاق
    final bal1 = await fees.agreementBalance(agreement.agreementId);
    expect(bal1.agreedAmountMinor, 500000);
    expect(bal1.paidAmountMinor, 300000);
    expect(bal1.remainingAmountMinor, 200000);
    expect(bal1.isFullyPaid, isFalse);

    // 6. إبطال الدفعة الثانية وإيصالها مع سبب (يبقى السجل ويعود الرصيد)
    await fees.voidPaymentAndReceipt(
      p2.payment.paymentId,
      reason: 'خطأ في مبلغ الإيصال',
    );
    final balAfterVoid = await fees.agreementBalance(agreement.agreementId);
    expect(balAfterVoid.paidAmountMinor, 200000);
    expect(balAfterVoid.remainingAmountMinor, 300000);
    final voidedReceipt = await fees.getReceiptByNo('RCP-2026-0002');
    expect(voidedReceipt.status, 'voided');

    // 7. مصروف قضية (قابل للتحميل على العميل - مدفوع من المكتب)
    await fees.recordExpense(
      clientId: clientId,
      matterId: matterId,
      caseId: caseId,
      expenseKind: ExpenseKind.caseExpense,
      category: ExpenseCategory.copying,
      description: 'تصوير وطباعة حافظة المستندات',
      amountMinor: 25000,
      currencyCode: 'SDG',
      billableToClient: true,
      paidBy: ExpensePaidBy.office,
      incurredAtUtc: '2026-12-08T08:00:00Z',
    );

    // 8. رسم إجراءات (محمَّل على العميل - مدفوع من المكتب)
    await fees.recordExpense(
      clientId: clientId,
      matterId: matterId,
      caseId: caseId,
      expenseKind: ExpenseKind.proceduralFee,
      category: ExpenseCategory.filingFee,
      description: 'رسم قيد دعوى',
      amountMinor: 50000,
      currencyCode: 'SDG',
      billableToClient: true,
      paidBy: ExpensePaidBy.office,
      receiptRef: 'COURT-FEE-77',
      incurredAtUtc: '2026-12-09T09:00:00Z',
    );

    // 9. مصروف يتحمله المكتب (لا يظهر كمستحق على العميل)
    await fees.recordExpense(
      clientId: clientId,
      matterId: matterId,
      caseId: caseId,
      expenseKind: ExpenseKind.caseExpense,
      category: ExpenseCategory.transport,
      description: 'مواصلات داخلية للمكتب',
      amountMinor: 15000,
      currencyCode: 'SDG',
      billableToClient: false,
      paidBy: ExpensePaidBy.office,
      incurredAtUtc: '2026-12-11T09:00:00Z',
    );

    // 10. رسم إجراءات دفعه العميل مباشرة (يظهر للشفافية دون زيادة مديونية العميل)
    await fees.recordExpense(
      clientId: clientId,
      matterId: matterId,
      caseId: caseId,
      expenseKind: ExpenseKind.proceduralFee,
      category: ExpenseCategory.stampFee,
      description: 'دمغات سددها العميل مباشرة',
      amountMinor: 10000,
      currencyCode: 'SDG',
      billableToClient: true,
      paidBy: ExpensePaidBy.clientDirect,
      incurredAtUtc: '2026-12-12T09:00:00Z',
    );

    // 11. إجمالي المستحق على العميل: 500,000 + 25,000 + 50,000 - 200,000 = 375,000
    final outstanding = await fees.clientOutstandingByCurrency(clientId);
    expect(outstanding['SDG'], 375000);

    // 12. كشف حساب العميل + CSV
    final statement = await fees.buildClientStatement(clientId, currencyCode: 'SDG');
    expect(statement.totalAgreedMinor, 500000);
    expect(statement.totalBillableCaseExpensesMinor, 25000);
    expect(statement.totalBillableProceduralFeesMinor, 50000);
    expect(statement.totalPaymentsMinor, 200000);
    expect(statement.balanceDueMinor, 375000);
    expect(statement.entries.last.runningBalanceMinor, 375000);

    final statementCsv = await fees.exportClientStatementCsv(clientId, currencyCode: 'SDG');
    expect(statementCsv, contains('date_utc,entry_type,ref_no'));
    expect(statementCsv, contains('RCP-2026-0001'));
    expect(statementCsv, contains('SUMMARY,totals'));

    // 13. التقرير المالي الشهري + CSV
    final report = await fees.monthlyReport(2026, 12, currencyCode: 'SDG');
    expect(report.monthKey, '2026-12');
    expect(report.agreementsCreatedMinor, 500000);
    expect(report.agreementsCreatedCount, 1);
    expect(report.paymentsCollectedMinor, 200000);
    expect(report.paymentCount, 1);
    expect(report.caseExpensesMinor, 40000); // 25k + 15k
    expect(report.proceduralFeesMinor, 60000); // 50k + 10k
    expect(report.officePaidDisbursementsMinor, 90000); // 25k + 50k + 15k
    expect(report.officeBorneExpensesMinor, 15000);
    expect(report.netCashFlowMinor, 110000); // 200k - 90k
    expect(report.totalOutstandingSnapshotMinor, 375000);

    final reportCsv = await fees.exportMonthlyReportCsv(2026, 12, currencyCode: 'SDG');
    expect(reportCsv, contains('2026-12,SDG,net_cash_flow_minor,110000'));

    // 14. تنسيق المبالغ الصحيحة
    expect(formatMinorAmount(375000), '3,750.00 SDG');
    expect(formatMinorAmount(-15050, currencyCode: 'USD'), '-150.50 USD');

    await db.close();
    session.lock();
  });

  test('RBAC blocks judge, clerk, archivist, and viewer from fees/expenses operations', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('اختبار صلاحيات مالية', 'password-rbac'),
      'password-rbac',
    );
    final db = await VaultDb.open(session);

    for (final role in [AppRole.judge, AppRole.clerk, AppRole.archivist, AppRole.viewer, AppRole.assistant]) {
      final repo = FeesExpensesRepository(db, PermissionGuard(role: role));
      await expectLater(
        repo.listAgreements(),
        throwsA(isA<PermissionDeniedError>()),
      );
      await expectLater(
        repo.createAgreement(
          clientId: 'c1',
          title: 'اختبار',
          billingModel: FeeBillingModel.fixedFee,
          agreedAmountMinor: 1000,
        ),
        throwsA(isA<PermissionDeniedError>()),
      );
      await expectLater(
        repo.recordPaymentWithReceipt(clientId: 'c1', amountMinor: 1000),
        throwsA(isA<PermissionDeniedError>()),
      );
    }

    await db.close();
    session.lock();
  });

  test('Validation rejects currency mismatch and cross-client payment, and vaults remain isolated', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final keys = MemKeyStore();
    final service = VaultService(dir, keys);

    final idA = await service.create('خزينة أ', 'pass-a-123');
    final idB = await service.create('خزينة ب', 'pass-b-123');
    final sA = await service.unlock(idA, 'pass-a-123');
    final dbA = await VaultDb.open(sA);
    const guard = PermissionGuard(role: AppRole.vaultOwner);
    final clientsA = ClientRepository(dbA, guard);
    final c1 = await clientsA.create(fullName: 'عميل 1');
    final c2 = await clientsA.create(fullName: 'عميل 2');
    final feesA = FeesExpensesRepository(dbA, guard);

    final ag = await feesA.createAgreement(
      clientId: c1,
      title: 'اتفاق USD',
      billingModel: FeeBillingModel.retainer,
      agreedAmountMinor: 10000,
      currencyCode: 'USD',
    );

    // عملة مختلفة
    await expectLater(
      feesA.recordPaymentWithReceipt(
        clientId: c1,
        agreementId: ag.agreementId,
        amountMinor: 5000,
        currencyCode: 'SDG',
      ),
      throwsA(isA<ValidationError>()),
    );

    // عميل مختلف
    await expectLater(
      feesA.recordPaymentWithReceipt(
        clientId: c2,
        agreementId: ag.agreementId,
        amountMinor: 5000,
        currencyCode: 'USD',
      ),
      throwsA(isA<ValidationError>()),
    );

    // شهر غير صالح
    await expectLater(
      feesA.monthlyReport(2026, 13),
      throwsA(isA<ValidationError>()),
    );
    await dbA.close();
    sA.lock();

    // التحقق من عزل الخزينة الثانية
    final sB = await service.unlock(idB, 'pass-b-123');
    final dbB = await VaultDb.open(sB);
    final feesB = FeesExpensesRepository(dbB, guard);
    expect(await feesB.listAgreements(), isEmpty);
    expect(await feesB.listPayments(), isEmpty);
    expect(await feesB.listReceipts(), isEmpty);
    await dbB.close();
    sB.lock();
  });

  test('Migration v6 -> v7 creates financial tables and preserves existing data', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final service = VaultService(dir, MemKeyStore());
    final session = await service.unlock(
      await service.create('ترحيل مالية', 'password-mig7'),
      'password-mig7',
    );

    var db = await VaultDb.open(session, version: 6);
    await db.addMatter('ملف قبل الترقية');
    await db.close();

    db = await VaultDb.open(session, version: 7);
    expect(await db.count('matters'), 1);
    expect(await db.count('fee_agreements'), 0);
    expect(await db.count('fee_payments'), 0);
    expect(await db.count('payment_receipts'), 0);
    expect(await db.count('case_expenses'), 0);
    await db.close();
    session.lock();
  });
}
