import 'package:drift/drift.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/ids.dart';
import '../domain/fees_expenses_models.dart';

/// مستودع إدارة أتعاب المحاماة، الاتفاقات المالية، المدفوعات، الإيصالات،
/// مصروفات القضية، رسوم الإجراءات، كشف حساب العميل، والتقارير المالية الشهرية.
///
/// معزول تماماً داخل الخزينة النشطة، ويعمل دون إنترنت مع فرض RBAC وسجل التدقيق append-only.
class FeesExpensesRepository {
  FeesExpensesRepository(this._db, this._guard, {this.actorId = 'local'});

  final VaultDb _db;
  final PermissionGuard _guard;
  final String actorId;

  String _normalizeCurrency(String currencyCode) {
    final code = currencyCode.trim().toUpperCase();
    if (code.length < 3 || code.length > 5) {
      throw const ValidationError('رمز العملة غير صالح (مثال: SDG أو USD).');
    }
    return code;
  }

  Future<String> _requireClientName(String clientId) async {
    final row = await _db
        .customSelect(
          'SELECT full_name FROM clients WHERE client_id = ?',
          variables: [Variable.withString(clientId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('العميل غير موجود في هذه الخزينة.');
    }
    return row.read<String>('full_name');
  }

  // ---------------------------------------------------------------------------
  // 1) الاتفاق المالي مع العميل وأتعاب المحامي (Fee Agreements)
  // ---------------------------------------------------------------------------

  Future<FeeAgreement> createAgreement({
    required String clientId,
    required String title,
    required FeeBillingModel billingModel,
    required int agreedAmountMinor,
    String currencyCode = 'SDG',
    int? matterId,
    String? caseId,
    String? agreementRef,
    String? installmentTerms,
    String? signedDateUtc,
    String? sourceDocumentId,
    String? notes,
  }) async {
    _guard.require(AppPermission.feeManage);
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw const ValidationError('عنوان الاتفاق المالي مطلوب.');
    }
    if (agreedAmountMinor < 0) {
      throw const ValidationError('قيمة الأتعاب المتفق عليها لا يمكن أن تكون سالبة.');
    }
    final currency = _normalizeCurrency(currencyCode);

    return _db.transaction(() async {
      await _requireClientName(clientId);
      final id = newUuidV4();
      final now = nowUtcIso();

      await _db.customInsert(
        'INSERT INTO fee_agreements('
        'agreement_id, client_id, matter_id, case_id, agreement_ref, title, '
        'billing_model, currency_code, agreed_amount_minor, installment_terms, '
        'signed_date, status, source_document_id, notes, created_by, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(clientId),
          Variable<int>(matterId),
          Variable<String>(caseId),
          Variable<String>(agreementRef?.trim()),
          Variable.withString(cleanTitle),
          Variable.withString(billingModel.code),
          Variable.withString(currency),
          Variable.withInt(agreedAmountMinor),
          Variable<String>(installmentTerms?.trim()),
          Variable<String>(signedDateUtc?.trim()),
          Variable.withString('active'),
          Variable<String>(sourceDocumentId),
          Variable<String>(notes?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'fee_agreement.create',
        entityType: 'fee_agreement',
        entityId: id,
        actorId: actorId,
        reason: '$cleanTitle ($agreedAmountMinor $currency)',
      );

      return _getAgreementUnchecked(id);
    });
  }

  Future<FeeAgreement> _getAgreementUnchecked(String agreementId) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM fee_agreements WHERE agreement_id = ?',
          variables: [Variable.withString(agreementId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('الاتفاق المالي غير موجود.');
    }
    return FeeAgreement.fromRow(row.data);
  }

  Future<FeeAgreement> getAgreement(String agreementId) async {
    _guard.require(AppPermission.financeView);
    return _getAgreementUnchecked(agreementId);
  }

  Future<List<FeeAgreement>> listAgreements({
    String? clientId,
    int? matterId,
    String? caseId,
    String? status,
  }) async {
    _guard.require(AppPermission.financeView);
    final clauses = <String>[_db.financeScope('fee_agreements')];
    final vars = <Variable<Object>>[];
    if (clientId != null) {
      clauses.add('client_id = ?');
      vars.add(Variable.withString(clientId));
    }
    if (matterId != null) {
      clauses.add('matter_id = ?');
      vars.add(Variable.withInt(matterId));
    }
    if (caseId != null) {
      clauses.add('case_id = ?');
      vars.add(Variable.withString(caseId));
    }
    if (status != null) {
      clauses.add('status = ?');
      vars.add(Variable.withString(status));
    }
    final where = 'WHERE ${clauses.join(' AND ')}';
    final rows = await _db
        .customSelect(
          'SELECT * FROM fee_agreements $where ORDER BY created_at DESC',
          variables: vars,
        )
        .get();
    return rows.map((r) => FeeAgreement.fromRow(r.data)).toList();
  }

  Future<void> markAgreementCompleted(String agreementId) async {
    _guard.require(AppPermission.feeManage);
    await _db.transaction(() async {
      await _getAgreementUnchecked(agreementId);
      await _db.customUpdate(
        "UPDATE fee_agreements SET status = 'completed', updated_at = ? WHERE agreement_id = ?",
        variables: [Variable.withString(nowUtcIso()), Variable.withString(agreementId)],
      );
      await _db.logAudit(
        action: 'fee_agreement.complete',
        entityType: 'fee_agreement',
        entityId: agreementId,
        actorId: actorId,
      );
    });
  }

  Future<void> cancelAgreement(
    String agreementId, {
    required String reason,
  }) async {
    _guard.require(AppPermission.feeManage);
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب إلغاء الاتفاق المالي مطلوب.');
    }
    await _db.transaction(() async {
      await _getAgreementUnchecked(agreementId);
      await _db.customUpdate(
        "UPDATE fee_agreements SET status = 'cancelled', void_reason = ?, updated_at = ? "
        'WHERE agreement_id = ?',
        variables: [
          Variable.withString(cleanReason),
          Variable.withString(nowUtcIso()),
          Variable.withString(agreementId),
        ],
      );
      await _db.logAudit(
        action: 'fee_agreement.cancel',
        entityType: 'fee_agreement',
        entityId: agreementId,
        actorId: actorId,
        reason: cleanReason,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 2) المدفوعات وسجل إيصالات الدفع (Payments & Immutable Receipts)
  // ---------------------------------------------------------------------------

  Future<String> _nextReceiptNo(int year) async {
    final prefix = 'RCP-$year-';
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) c FROM payment_receipts WHERE receipt_no LIKE ?',
          variables: [Variable.withString('$prefix%')],
        )
        .getSingle();
    final seq = row.read<int>('c') + 1;
    return '$prefix${seq.toString().padLeft(4, '0')}';
  }

  /// تسجيل دفعة وإصدار إيصال دفع متسلسل داخل معاملة قاعدة بيانات واحدة.
  Future<PaymentWithReceipt> recordPaymentWithReceipt({
    required String clientId,
    required int amountMinor,
    String currencyCode = 'SDG',
    String? agreementId,
    int? matterId,
    String? caseId,
    PaymentPurpose purpose = PaymentPurpose.legalFee,
    PaymentMethod method = PaymentMethod.cash,
    String? referenceNo,
    String? receivedFrom,
    String? description,
    String? paidAtUtc,
    String? notes,
  }) async {
    _guard.require(AppPermission.paymentRecord);
    if (amountMinor <= 0) {
      throw const ValidationError('مبلغ الدفعة يجب أن يكون أكبر من صفر.');
    }
    final currency = _normalizeCurrency(currencyCode);

    return _db.transaction(() async {
      final clientName = await _requireClientName(clientId);

      int? effectiveMatterId = matterId;
      String? effectiveCaseId = caseId;
      if (agreementId != null) {
        final agreement = await _getAgreementUnchecked(agreementId);
        if (agreement.clientId != clientId) {
          throw const ValidationError('الاتفاق المالي لا يتبع لهذا العميل.');
        }
        if (agreement.currencyCode != currency) {
          throw const ValidationError('عملة الدفعة لا تطابق عملة الاتفاق المالي.');
        }
        if (agreement.status == 'cancelled') {
          throw const ValidationError('لا يمكن تسجيل دفعة على اتفاق مالي ملغى.');
        }
        effectiveMatterId ??= agreement.matterId;
        effectiveCaseId ??= agreement.caseId;
      }

      final now = nowUtcIso();
      final effectivePaidAt = (paidAtUtc?.trim().isNotEmpty ?? false)
          ? paidAtUtc!.trim()
          : now;
      final year = DateTime.tryParse(effectivePaidAt)?.year ?? DateTime.now().toUtc().year;
      final receiptNo = await _nextReceiptNo(year);

      final paymentId = newUuidV4();
      final receiptId = newUuidV4();
      final payer = (receivedFrom?.trim().isNotEmpty ?? false)
          ? receivedFrom!.trim()
          : clientName;
      final receiptDesc = (description?.trim().isNotEmpty ?? false)
          ? description!.trim()
          : purpose.labelAr;

      await _db.customInsert(
        'INSERT INTO fee_payments('
        'payment_id, agreement_id, client_id, matter_id, case_id, currency_code, '
        'amount_minor, payment_purpose, payment_method, reference_no, paid_at, '
        'status, notes, entered_by, created_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(paymentId),
          Variable<String>(agreementId),
          Variable.withString(clientId),
          Variable<int>(effectiveMatterId),
          Variable<String>(effectiveCaseId),
          Variable.withString(currency),
          Variable.withInt(amountMinor),
          Variable.withString(purpose.code),
          Variable.withString(method.code),
          Variable<String>(referenceNo?.trim()),
          Variable.withString(effectivePaidAt),
          Variable.withString('active'),
          Variable<String>(notes?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
        ],
      );

      await _db.customInsert(
        'INSERT INTO payment_receipts('
        'receipt_id, receipt_no, payment_id, client_id, issued_at, amount_minor, '
        'currency_code, received_from, payment_method, description, issued_by, status'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(receiptId),
          Variable.withString(receiptNo),
          Variable.withString(paymentId),
          Variable.withString(clientId),
          Variable.withString(now),
          Variable.withInt(amountMinor),
          Variable.withString(currency),
          Variable.withString(payer),
          Variable.withString(method.code),
          Variable.withString(receiptDesc),
          Variable.withString(actorId),
          Variable.withString('issued'),
        ],
      );

      await _db.logAudit(
        action: 'fee_payment.create',
        entityType: 'fee_payment',
        entityId: paymentId,
        actorId: actorId,
        reason: '$amountMinor $currency ($receiptNo)',
      );
      await _db.logAudit(
        action: 'payment_receipt.issue',
        entityType: 'payment_receipt',
        entityId: receiptId,
        actorId: actorId,
        reason: receiptNo,
      );

      final payRow = await _db
          .customSelect(
            'SELECT * FROM fee_payments WHERE payment_id = ?',
            variables: [Variable.withString(paymentId)],
          )
          .getSingle();
      final rcpRow = await _db
          .customSelect(
            'SELECT * FROM payment_receipts WHERE receipt_id = ?',
            variables: [Variable.withString(receiptId)],
          )
          .getSingle();

      return PaymentWithReceipt(
        payment: FeePayment.fromRow(payRow.data),
        receipt: PaymentReceipt.fromRow(rcpRow.data),
      );
    });
  }

  /// إبطال دفعة وإيصالها مع الاحتفاظ بالسجل الكامل وسبب الإبطال (لا يوجد حذف نهائي).
  Future<void> voidPaymentAndReceipt(
    String paymentId, {
    required String reason,
  }) async {
    _guard.require(AppPermission.paymentRecord);
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب إبطال الدفعة والإيصال مطلوب.');
    }

    await _db.transaction(() async {
      final payRow = await _db
          .customSelect(
            'SELECT status FROM fee_payments WHERE payment_id = ?',
            variables: [Variable.withString(paymentId)],
          )
          .getSingleOrNull();
      if (payRow == null) {
        throw const NotFoundError('سجل الدفعة غير موجود.');
      }
      if (payRow.read<String>('status') == 'voided') {
        throw const ValidationError('الدفعة مُبطلة مسبقاً.');
      }

      final now = nowUtcIso();
      await _db.customUpdate(
        "UPDATE fee_payments SET status = 'voided', voided_at = ?, voided_by = ?, void_reason = ? "
        'WHERE payment_id = ?',
        variables: [
          Variable.withString(now),
          Variable.withString(actorId),
          Variable.withString(cleanReason),
          Variable.withString(paymentId),
        ],
      );
      await _db.customUpdate(
        "UPDATE payment_receipts SET status = 'voided', voided_at = ?, void_reason = ? "
        'WHERE payment_id = ?',
        variables: [
          Variable.withString(now),
          Variable.withString(cleanReason),
          Variable.withString(paymentId),
        ],
      );
      await _db.logAudit(
        action: 'fee_payment.void',
        entityType: 'fee_payment',
        entityId: paymentId,
        actorId: actorId,
        reason: cleanReason,
      );
    });
  }

  Future<List<FeePayment>> listPayments({
    String? clientId,
    String? agreementId,
    String? status,
  }) async {
    _guard.require(AppPermission.financeView);
    final clauses = <String>[_db.financeScope('fee_payments')];
    final vars = <Variable<Object>>[];
    if (clientId != null) {
      clauses.add('client_id = ?');
      vars.add(Variable.withString(clientId));
    }
    if (agreementId != null) {
      clauses.add('agreement_id = ?');
      vars.add(Variable.withString(agreementId));
    }
    if (status != null) {
      clauses.add('status = ?');
      vars.add(Variable.withString(status));
    }
    final where = 'WHERE ${clauses.join(' AND ')}';
    final rows = await _db
        .customSelect(
          'SELECT * FROM fee_payments $where ORDER BY paid_at DESC, created_at DESC',
          variables: vars,
        )
        .get();
    return rows.map((r) => FeePayment.fromRow(r.data)).toList();
  }

  Future<List<PaymentReceipt>> listReceipts({
    String? clientId,
    String? status,
  }) async {
    _guard.require(AppPermission.financeView);
    final clauses = <String>[_db.receiptScope('payment_receipts')];
    final vars = <Variable<Object>>[];
    if (clientId != null) {
      clauses.add('client_id = ?');
      vars.add(Variable.withString(clientId));
    }
    if (status != null) {
      clauses.add('status = ?');
      vars.add(Variable.withString(status));
    }
    final where = 'WHERE ${clauses.join(' AND ')}';
    final rows = await _db
        .customSelect(
          'SELECT * FROM payment_receipts $where ORDER BY issued_at DESC, receipt_no DESC',
          variables: vars,
        )
        .get();
    return rows.map((r) => PaymentReceipt.fromRow(r.data)).toList();
  }

  Future<PaymentReceipt> getReceiptByNo(String receiptNo) async {
    _guard.require(AppPermission.financeView);
    final row = await _db
        .customSelect(
          'SELECT * FROM payment_receipts WHERE receipt_no = ?',
          variables: [Variable.withString(receiptNo.trim())],
        )
        .getSingleOrNull();
    if (row == null) {
      throw const NotFoundError('إيصال الدفع غير موجود.');
    }
    return PaymentReceipt.fromRow(row.data);
  }

  // ---------------------------------------------------------------------------
  // 3) المبالغ المتبقية (Balances)
  // ---------------------------------------------------------------------------

  Future<AgreementBalance> agreementBalance(String agreementId) async {
    _guard.require(AppPermission.financeView);
    final agreement = await _getAgreementUnchecked(agreementId);
    final paidRow = await _db
        .customSelect(
          "SELECT COALESCE(SUM(amount_minor), 0) AS total "
          "FROM fee_payments WHERE agreement_id = ? AND ${_db.financeScope('fee_payments')} AND "
          "status = 'active'",
          variables: [Variable.withString(agreementId)],
        )
        .getSingle();
    final paid = paidRow.read<int>('total');
    final remaining = agreement.status == 'cancelled'
        ? 0
        : (agreement.agreedAmountMinor - paid);

    return AgreementBalance(
      agreementId: agreement.agreementId,
      currencyCode: agreement.currencyCode,
      agreedAmountMinor: agreement.agreedAmountMinor,
      paidAmountMinor: paid,
      remainingAmountMinor: remaining,
      status: agreement.status,
    );
  }

  /// إجمالي المبالغ المتبقية المستحقة على العميل مجمعة حسب العملة.
  Future<Map<String, int>> clientOutstandingByCurrency(String clientId) async {
    _guard.require(AppPermission.financeView);
    await _requireClientName(clientId);

    final agreedRows = await _db
        .customSelect(
          "SELECT currency_code, COALESCE(SUM(agreed_amount_minor), 0) AS total "
          "FROM fee_agreements WHERE client_id = ? AND ${_db.financeScope('fee_agreements')} AND "
          "status IN ('active', 'completed') "
          'GROUP BY currency_code',
          variables: [Variable.withString(clientId)],
        )
        .get();

    final expRows = await _db
        .customSelect(
          "SELECT currency_code, COALESCE(SUM(amount_minor), 0) AS total "
          "FROM case_expenses WHERE client_id = ? AND ${_db.financeScope('case_expenses')} AND "
          "status = 'active' "
          "AND billable_to_client = 1 AND paid_by = 'office' "
          'GROUP BY currency_code',
          variables: [Variable.withString(clientId)],
        )
        .get();

    final payRows = await _db
        .customSelect(
          "SELECT currency_code, COALESCE(SUM(amount_minor), 0) AS total "
          "FROM fee_payments WHERE client_id = ? AND ${_db.financeScope('fee_payments')} AND "
          "status = 'active' "
          'GROUP BY currency_code',
          variables: [Variable.withString(clientId)],
        )
        .get();

    final result = <String, int>{};
    for (final r in agreedRows) {
      final cur = r.read<String>('currency_code');
      result[cur] = (result[cur] ?? 0) + r.read<int>('total');
    }
    for (final r in expRows) {
      final cur = r.read<String>('currency_code');
      result[cur] = (result[cur] ?? 0) + r.read<int>('total');
    }
    for (final r in payRows) {
      final cur = r.read<String>('currency_code');
      result[cur] = (result[cur] ?? 0) - r.read<int>('total');
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // 4) مصروفات القضية ورسوم الإجراءات (Case Expenses & Procedural Fees)
  // ---------------------------------------------------------------------------

  Future<CaseExpense> recordExpense({
    required String clientId,
    required ExpenseKind expenseKind,
    required ExpenseCategory category,
    required String description,
    required int amountMinor,
    String currencyCode = 'SDG',
    int? matterId,
    String? caseId,
    bool billableToClient = true,
    ExpensePaidBy paidBy = ExpensePaidBy.office,
    String? incurredAtUtc,
    String? authorityOrVendor,
    String? receiptRef,
    String? sourceDocumentId,
    String verificationStatus = 'unverified',
    String? notes,
  }) async {
    _guard.require(AppPermission.feeManage);
    final cleanDesc = description.trim();
    if (cleanDesc.isEmpty) {
      throw const ValidationError('وصف المصروف أو رسم الإجراء مطلوب.');
    }
    if (amountMinor <= 0) {
      throw const ValidationError('قيمة المصروف أو الرسم يجب أن تكون أكبر من صفر.');
    }
    final currency = _normalizeCurrency(currencyCode);

    return _db.transaction(() async {
      await _requireClientName(clientId);
      final id = newUuidV4();
      final now = nowUtcIso();
      final incurred = (incurredAtUtc?.trim().isNotEmpty ?? false)
          ? incurredAtUtc!.trim()
          : now;

      await _db.customInsert(
        'INSERT INTO case_expenses('
        'expense_id, client_id, matter_id, case_id, expense_kind, category, '
        'description, currency_code, amount_minor, billable_to_client, incurred_at, '
        'paid_by, authority_or_vendor, receipt_ref, source_document_id, '
        'verification_status, status, notes, entered_by, created_at, updated_at'
        ') VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          Variable.withString(id),
          Variable.withString(clientId),
          Variable<int>(matterId),
          Variable<String>(caseId),
          Variable.withString(expenseKind.code),
          Variable.withString(category.code),
          Variable.withString(cleanDesc),
          Variable.withString(currency),
          Variable.withInt(amountMinor),
          Variable.withInt(billableToClient ? 1 : 0),
          Variable.withString(incurred),
          Variable.withString(paidBy.code),
          Variable<String>(authorityOrVendor?.trim()),
          Variable<String>(receiptRef?.trim()),
          Variable<String>(sourceDocumentId),
          Variable.withString(verificationStatus),
          Variable.withString('active'),
          Variable<String>(notes?.trim()),
          Variable.withString(actorId),
          Variable.withString(now),
          Variable.withString(now),
        ],
      );

      await _db.logAudit(
        action: 'case_expense.create',
        entityType: expenseKind.code,
        entityId: id,
        actorId: actorId,
        reason: '$cleanDesc ($amountMinor $currency)',
      );

      final row = await _db
          .customSelect(
            'SELECT * FROM case_expenses WHERE expense_id = ?',
            variables: [Variable.withString(id)],
          )
          .getSingle();
      return CaseExpense.fromRow(row.data);
    });
  }

  Future<List<CaseExpense>> listExpenses({
    String? clientId,
    int? matterId,
    String? caseId,
    ExpenseKind? expenseKind,
    String? status,
  }) async {
    _guard.require(AppPermission.financeView);
    final clauses = <String>[_db.financeScope('case_expenses')];
    final vars = <Variable<Object>>[];
    if (clientId != null) {
      clauses.add('client_id = ?');
      vars.add(Variable.withString(clientId));
    }
    if (matterId != null) {
      clauses.add('matter_id = ?');
      vars.add(Variable.withInt(matterId));
    }
    if (caseId != null) {
      clauses.add('case_id = ?');
      vars.add(Variable.withString(caseId));
    }
    if (expenseKind != null) {
      clauses.add('expense_kind = ?');
      vars.add(Variable.withString(expenseKind.code));
    }
    if (status != null) {
      clauses.add('status = ?');
      vars.add(Variable.withString(status));
    }
    final where = 'WHERE ${clauses.join(' AND ')}';
    final rows = await _db
        .customSelect(
          'SELECT * FROM case_expenses $where ORDER BY incurred_at DESC, created_at DESC',
          variables: vars,
        )
        .get();
    return rows.map((r) => CaseExpense.fromRow(r.data)).toList();
  }

  Future<void> voidExpense(
    String expenseId, {
    required String reason,
  }) async {
    _guard.require(AppPermission.feeManage);
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationError('سبب إبطال المصروف أو الرسم مطلوب.');
    }

    await _db.transaction(() async {
      final row = await _db
          .customSelect(
            'SELECT status FROM case_expenses WHERE expense_id = ?',
            variables: [Variable.withString(expenseId)],
          )
          .getSingleOrNull();
      if (row == null) {
        throw const NotFoundError('سجل المصروف غير موجود.');
      }
      if (row.read<String>('status') == 'voided') {
        throw const ValidationError('سجل المصروف مُبطل مسبقاً.');
      }
      final now = nowUtcIso();
      await _db.customUpdate(
        "UPDATE case_expenses SET status = 'voided', voided_at = ?, voided_by = ?, "
        'void_reason = ?, updated_at = ? WHERE expense_id = ?',
        variables: [
          Variable.withString(now),
          Variable.withString(actorId),
          Variable.withString(cleanReason),
          Variable.withString(now),
          Variable.withString(expenseId),
        ],
      );
      await _db.logAudit(
        action: 'case_expense.void',
        entityType: 'case_expense',
        entityId: expenseId,
        actorId: actorId,
        reason: cleanReason,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 5) كشف حساب لكل عميل (Client Account Statement)
  // ---------------------------------------------------------------------------

  Future<ClientAccountStatement> buildClientStatement(
    String clientId, {
    String currencyCode = 'SDG',
    String? fromUtc,
    String? toUtc,
    bool includeVoided = false,
  }) async {
    _guard.require(AppPermission.financeView);
    final currency = _normalizeCurrency(currencyCode);
    final clientName = await _requireClientName(clientId);

    final agreementRows = await _db
        .customSelect(
          "SELECT * FROM fee_agreements WHERE client_id = ? AND currency_code = ? AND ${_db.financeScope('fee_agreements')}",
          variables: [Variable.withString(clientId), Variable.withString(currency)],
        )
        .get();
    final expenseRows = await _db
        .customSelect(
          "SELECT * FROM case_expenses WHERE client_id = ? AND currency_code = ? AND ${_db.financeScope('case_expenses')}",
          variables: [Variable.withString(clientId), Variable.withString(currency)],
        )
        .get();
    final paymentRows = await _db
        .customSelect(
          'SELECT p.*, r.receipt_no FROM fee_payments p '
          'LEFT JOIN payment_receipts r ON r.payment_id = p.payment_id '
          "WHERE p.client_id = ? AND p.currency_code = ? AND ${_db.financeScope('p')}",
          variables: [Variable.withString(clientId), Variable.withString(currency)],
        )
        .get();

    bool inRange(String dateUtc) {
      if (fromUtc != null && dateUtc.compareTo(fromUtc) < 0) return false;
      if (toUtc != null && dateUtc.compareTo(toUtc) > 0) return false;
      return true;
    }

    final raw = <({
      String dateUtc,
      int sortOrder,
      String entryType,
      String refNo,
      String description,
      int debit,
      int credit,
      String entityId,
      String status,
    })>[];

    var totalAgreed = 0;
    var totalBillableCaseExp = 0;
    var totalBillableProcFees = 0;
    var totalPayments = 0;

    for (final r in agreementRows) {
      final a = FeeAgreement.fromRow(r.data);
      final date = a.signedDate ?? a.createdAt;
      if (!inRange(date)) continue;
      if (a.status == 'cancelled' && !includeVoided) continue;

      final debit = a.status == 'cancelled' ? 0 : a.agreedAmountMinor;
      totalAgreed += debit;
      raw.add((
        dateUtc: date,
        sortOrder: 0,
        entryType: 'fee_agreement',
        refNo: a.agreementRef ?? a.agreementId.substring(0, 8),
        description: '${a.title} (${a.billingModel.labelAr})',
        debit: debit,
        credit: 0,
        entityId: a.agreementId,
        status: a.status,
      ));
    }

    for (final r in expenseRows) {
      final e = CaseExpense.fromRow(r.data);
      if (!inRange(e.incurredAt)) continue;
      if (e.status == 'voided' && !includeVoided) continue;

      final chargeClient = e.status == 'active' &&
          e.billableToClient &&
          e.paidBy == ExpensePaidBy.office;
      final debit = chargeClient ? e.amountMinor : 0;
      if (chargeClient) {
        if (e.expenseKind == ExpenseKind.proceduralFee) {
          totalBillableProcFees += e.amountMinor;
        } else {
          totalBillableCaseExp += e.amountMinor;
        }
      }
      final noteSuffix = e.paidBy == ExpensePaidBy.clientDirect
          ? ' [مدفوع من العميل مباشرة]'
          : (!e.billableToClient ? ' [يتحمله المكتب]' : '');
      raw.add((
        dateUtc: e.incurredAt,
        sortOrder: 1,
        entryType: e.expenseKind.code,
        refNo: e.receiptRef ?? e.expenseId.substring(0, 8),
        description: '${e.category.labelAr}: ${e.description}$noteSuffix',
        debit: debit,
        credit: 0,
        entityId: e.expenseId,
        status: e.status,
      ));
    }

    for (final r in paymentRows) {
      final p = FeePayment.fromRow(r.data);
      final receiptNo = r.data['receipt_no'] as String?;
      if (!inRange(p.paidAt)) continue;
      if (p.status == 'voided' && !includeVoided) continue;

      final credit = p.status == 'active' ? p.amountMinor : 0;
      totalPayments += credit;
      raw.add((
        dateUtc: p.paidAt,
        sortOrder: 2,
        entryType: 'payment',
        refNo: receiptNo ?? p.referenceNo ?? p.paymentId.substring(0, 8),
        description: '${p.paymentPurpose.labelAr} (${p.paymentMethod.labelAr})',
        debit: 0,
        credit: credit,
        entityId: p.paymentId,
        status: p.status,
      ));
    }

    raw.sort((a, b) {
      final cmp = a.dateUtc.compareTo(b.dateUtc);
      if (cmp != 0) return cmp;
      return a.sortOrder.compareTo(b.sortOrder);
    });

    var running = 0;
    final entries = <ClientStatementEntry>[];
    for (final item in raw) {
      running += item.debit - item.credit;
      entries.add(ClientStatementEntry(
        dateUtc: item.dateUtc,
        entryType: item.entryType,
        refNo: item.refNo,
        description: item.description,
        debitMinor: item.debit,
        creditMinor: item.credit,
        runningBalanceMinor: running,
        currencyCode: currency,
        linkedEntityId: item.entityId,
        status: item.status,
      ));
    }

    return ClientAccountStatement(
      clientId: clientId,
      clientName: clientName,
      currencyCode: currency,
      totalAgreedMinor: totalAgreed,
      totalBillableCaseExpensesMinor: totalBillableCaseExp,
      totalBillableProceduralFeesMinor: totalBillableProcFees,
      totalPaymentsMinor: totalPayments,
      balanceDueMinor: running,
      entries: entries,
      generatedAtUtc: nowUtcIso(),
      fromUtc: fromUtc,
      toUtc: toUtc,
    );
  }

  // ---------------------------------------------------------------------------
  // 6) تقارير مالية شهرية (Monthly Financial Reports)
  // ---------------------------------------------------------------------------

  Future<MonthlyFinancialReport> monthlyReport(
    int year,
    int month, {
    String currencyCode = 'SDG',
  }) async {
    _guard.require(AppPermission.financeView);
    if (month < 1 || month > 12) {
      throw const ValidationError('الشهر يجب أن يكون بين 1 و 12.');
    }
    final currency = _normalizeCurrency(currencyCode);
    final monthKey = '$year-${month.toString().padLeft(2, '0')}';

    final agRow = await _db
        .customSelect(
          'SELECT COUNT(*) AS cnt, COALESCE(SUM(agreed_amount_minor), 0) AS total '
          'FROM fee_agreements '
          "WHERE ${_db.financeScope('fee_agreements')} AND currency_code = ? AND status IN ('active', 'completed') "
          'AND substr(COALESCE(signed_date, created_at), 1, 7) = ?',
          variables: [Variable.withString(currency), Variable.withString(monthKey)],
        )
        .getSingle();

    final payRow = await _db
        .customSelect(
          'SELECT COUNT(*) AS cnt, COALESCE(SUM(amount_minor), 0) AS total '
          'FROM fee_payments '
          "WHERE ${_db.financeScope('fee_payments')} AND currency_code = ? AND status = 'active' "
          'AND substr(paid_at, 1, 7) = ?',
          variables: [Variable.withString(currency), Variable.withString(monthKey)],
        )
        .getSingle();

    final rcpRow = await _db
        .customSelect(
          'SELECT COUNT(*) AS cnt FROM payment_receipts '
          "WHERE ${_db.receiptScope('payment_receipts')} AND currency_code = ? AND status = 'issued' "
          'AND substr(issued_at, 1, 7) = ?',
          variables: [Variable.withString(currency), Variable.withString(monthKey)],
        )
        .getSingle();

    final expRow = await _db
        .customSelect(
          'SELECT '
          "COALESCE(SUM(CASE WHEN expense_kind = 'case_expense' THEN amount_minor ELSE 0 END), 0) AS case_exp, "
          "COALESCE(SUM(CASE WHEN expense_kind = 'procedural_fee' THEN amount_minor ELSE 0 END), 0) AS proc_fee, "
          "COALESCE(SUM(CASE WHEN paid_by = 'office' THEN amount_minor ELSE 0 END), 0) AS office_paid, "
          'COALESCE(SUM(CASE WHEN billable_to_client = 0 THEN amount_minor ELSE 0 END), 0) AS office_borne '
          'FROM case_expenses '
          "WHERE ${_db.financeScope('case_expenses')} AND currency_code = ? AND status = 'active' "
          'AND substr(incurred_at, 1, 7) = ?',
          variables: [Variable.withString(currency), Variable.withString(monthKey)],
        )
        .getSingle();

    final snapAgreed = (await _db
            .customSelect(
              'SELECT COALESCE(SUM(agreed_amount_minor), 0) AS total '
              "FROM fee_agreements WHERE currency_code = ? AND ${_db.financeScope('fee_agreements')} AND "
          "status IN ('active', 'completed')",
              variables: [Variable.withString(currency)],
            )
            .getSingle())
        .read<int>('total');
    final snapBillableExp = (await _db
            .customSelect(
              'SELECT COALESCE(SUM(amount_minor), 0) AS total '
              "FROM case_expenses WHERE currency_code = ? AND ${_db.financeScope('case_expenses')} AND "
          "status = 'active' "
              "AND billable_to_client = 1 AND paid_by = 'office'",
              variables: [Variable.withString(currency)],
            )
            .getSingle())
        .read<int>('total');
    final snapPaid = (await _db
            .customSelect(
              'SELECT COALESCE(SUM(amount_minor), 0) AS total '
              "FROM fee_payments WHERE currency_code = ? AND ${_db.financeScope('fee_payments')} AND "
          "status = 'active'",
              variables: [Variable.withString(currency)],
            )
            .getSingle())
        .read<int>('total');

    final collected = payRow.read<int>('total');
    final officePaid = expRow.read<int>('office_paid');

    return MonthlyFinancialReport(
      monthKey: monthKey,
      currencyCode: currency,
      agreementsCreatedMinor: agRow.read<int>('total'),
      agreementsCreatedCount: agRow.read<int>('cnt'),
      paymentsCollectedMinor: collected,
      paymentCount: payRow.read<int>('cnt'),
      receiptsIssuedCount: rcpRow.read<int>('cnt'),
      caseExpensesMinor: expRow.read<int>('case_exp'),
      proceduralFeesMinor: expRow.read<int>('proc_fee'),
      officePaidDisbursementsMinor: officePaid,
      officeBorneExpensesMinor: expRow.read<int>('office_borne'),
      netCashFlowMinor: collected - officePaid,
      totalOutstandingSnapshotMinor: snapAgreed + snapBillableExp - snapPaid,
      generatedAtUtc: nowUtcIso(),
    );
  }

  Future<List<MonthlyFinancialReport>> yearlyMonthlyBreakdown(
    int year, {
    String currencyCode = 'SDG',
  }) async {
    _guard.require(AppPermission.financeView);
    final reports = <MonthlyFinancialReport>[];
    for (var m = 1; m <= 12; m++) {
      reports.add(await monthlyReport(year, m, currencyCode: currencyCode));
    }
    return reports;
  }

  // ---------------------------------------------------------------------------
  // 7) تصدير CSV (RFC-4180 دون أي اتصال خارجي)
  // ---------------------------------------------------------------------------

  static String _csvEscape(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuotes) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  Future<String> exportClientStatementCsv(
    String clientId, {
    String currencyCode = 'SDG',
    String? fromUtc,
    String? toUtc,
  }) async {
    final st = await buildClientStatement(
      clientId,
      currencyCode: currencyCode,
      fromUtc: fromUtc,
      toUtc: toUtc,
    );
    final buf = StringBuffer();
    buf.writeln(
      'date_utc,entry_type,ref_no,description,debit_minor,credit_minor,running_balance_minor,currency,status',
    );
    for (final e in st.entries) {
      buf.writeln(
        '${_csvEscape(e.dateUtc)},${_csvEscape(e.entryType)},${_csvEscape(e.refNo)},'
        '${_csvEscape(e.description)},${e.debitMinor},${e.creditMinor},'
        '${e.runningBalanceMinor},${_csvEscape(e.currencyCode)},${_csvEscape(e.status)}',
      );
    }
    buf.writeln(
      'SUMMARY,totals,,${_csvEscape(st.clientName)},'
      '${st.totalAgreedMinor + st.totalBillableCaseExpensesMinor + st.totalBillableProceduralFeesMinor},'
      '${st.totalPaymentsMinor},${st.balanceDueMinor},${_csvEscape(st.currencyCode)},snapshot',
    );
    return buf.toString().trimRight();
  }

  Future<String> exportMonthlyReportCsv(
    int year,
    int month, {
    String currencyCode = 'SDG',
  }) async {
    final r = await monthlyReport(year, month, currencyCode: currencyCode);
    final buf = StringBuffer();
    buf.writeln('month,currency,metric,value_minor_or_count');
    final rows = <(String, int)>[
      ('agreements_created_minor', r.agreementsCreatedMinor),
      ('agreements_created_count', r.agreementsCreatedCount),
      ('payments_collected_minor', r.paymentsCollectedMinor),
      ('payment_count', r.paymentCount),
      ('receipts_issued_count', r.receiptsIssuedCount),
      ('case_expenses_minor', r.caseExpensesMinor),
      ('procedural_fees_minor', r.proceduralFeesMinor),
      ('office_paid_disbursements_minor', r.officePaidDisbursementsMinor),
      ('office_borne_expenses_minor', r.officeBorneExpensesMinor),
      ('net_cash_flow_minor', r.netCashFlowMinor),
      ('total_outstanding_snapshot_minor', r.totalOutstandingSnapshotMinor),
    ];
    for (final item in rows) {
      buf.writeln('${_csvEscape(r.monthKey)},${_csvEscape(r.currencyCode)},${item.$1},${item.$2}');
    }
    return buf.toString().trimRight();
  }
}
