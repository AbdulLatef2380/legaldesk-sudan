/// نماذج المجال لوحدة أتعاب المحاماة والمصروفات والرسوم والإيصالات (المرحلة 7 — ختام قسم المحامي).
/// جميع المبالغ تُخزَّن وتُحسَب كأعداد صحيحة بالوحدة الصغرى (minor units) لتفادي أخطاء الكسور العشرية.
library;

enum FeeBillingModel {
  fixedFee('fixed_fee', 'أتعاب مقطوعة'),
  retainer('retainer', 'مقدم أتعاب / اشتراك دوري'),
  perHearing('per_hearing', 'أتعاب بالجلسة'),
  hourly('hourly', 'أتعاب بالساعة'),
  staged('staged', 'أتعاب على دفعات/مراحل'),
  contingencyNote('contingency_note', 'نسبة مشروطة (تخضع للمراجعة القانونية)');

  const FeeBillingModel(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static FeeBillingModel fromCode(String code) =>
      FeeBillingModel.values.firstWhere(
        (e) => e.code == code,
        orElse: () => FeeBillingModel.fixedFee,
      );
}

enum PaymentPurpose {
  legalFee('legal_fee', 'سداد أتعاب محاماة'),
  retainerAdvance('retainer_advance', 'مقدم أتعاب'),
  expenseReimbursement('expense_reimbursement', 'استرداد مصروفات قضية'),
  proceduralFeeAdvance('procedural_fee_advance', 'تغطية رسوم إجراءات'),
  other('other', 'أخرى');

  const PaymentPurpose(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static PaymentPurpose fromCode(String code) =>
      PaymentPurpose.values.firstWhere(
        (e) => e.code == code,
        orElse: () => PaymentPurpose.other,
      );
}

enum PaymentMethod {
  cash('cash', 'نقداً'),
  bankTransfer('bank_transfer', 'تحويل بنكي'),
  cheque('cheque', 'شيك'),
  mobileWallet('mobile_wallet', 'محفظة/تطبيق دفع محلي'),
  other('other', 'أخرى');

  const PaymentMethod(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static PaymentMethod fromCode(String code) =>
      PaymentMethod.values.firstWhere(
        (e) => e.code == code,
        orElse: () => PaymentMethod.other,
      );
}

enum ExpenseKind {
  caseExpense('case_expense', 'مصروف قضية'),
  proceduralFee('procedural_fee', 'رسوم إجراءات');

  const ExpenseKind(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ExpenseKind fromCode(String code) => ExpenseKind.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ExpenseKind.caseExpense,
      );
}

enum ExpenseCategory {
  transport('transport', 'مواصلات وانتقال'),
  copying('copying', 'تصوير وطباعة مستندات'),
  expertFee('expert_fee', 'أتعاب خبير'),
  translation('translation', 'ترجمة معتمدة'),
  postage('postage', 'بريد ومراسلات'),
  filingFee('filing_fee', 'رسوم قيد/رفع دعوى'),
  appealFee('appeal_fee', 'رسوم طعن/استئناف'),
  serviceFee('service_fee', 'رسوم إعلان وتبليغ'),
  stampFee('stamp_fee', 'دمغات وطوابع'),
  copyCertification('copy_certification', 'رسوم صور رسمية وتصديق'),
  other('other', 'مصروفات/رسوم أخرى');

  const ExpenseCategory(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ExpenseCategory fromCode(String code) =>
      ExpenseCategory.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ExpenseCategory.other,
      );
}

enum ExpensePaidBy {
  office('office', 'مدفوع من المكتب'),
  clientDirect('client_direct', 'مدفوع من العميل مباشرة');

  const ExpensePaidBy(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ExpensePaidBy fromCode(String code) =>
      ExpensePaidBy.values.firstWhere(
        (e) => e.code == code,
        orElse: () => ExpensePaidBy.office,
      );
}

/// تنسيق المبلغ الصحيح بالوحدة الصغرى إلى نص قابل للعرض (مثال: 150050 -> "1,500.50 SDG").
String formatMinorAmount(
  int amountMinor, {
  String currencyCode = 'SDG',
  int decimals = 2,
}) {
  final isNegative = amountMinor < 0;
  final absVal = amountMinor.abs();
  if (decimals <= 0) {
    final formatted = _groupThousands(absVal.toString());
    return '${isNegative ? '-' : ''}$formatted $currencyCode';
  }
  final factor = _pow10(decimals);
  final whole = absVal ~/ factor;
  final frac = (absVal % factor).toString().padLeft(decimals, '0');
  final formatted = '${_groupThousands(whole.toString())}.$frac';
  return '${isNegative ? '-' : ''}$formatted $currencyCode';
}

int _pow10(int exp) {
  var result = 1;
  for (var i = 0; i < exp; i++) {
    result *= 10;
  }
  return result;
}

String _groupThousands(String digits) {
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromRight = digits.length - i;
    if (i > 0 && posFromRight % 3 == 0) {
      buf.write(',');
    }
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// الاتفاق المالي مع العميل وأتعاب المحامي.
class FeeAgreement {
  const FeeAgreement({
    required this.agreementId,
    required this.clientId,
    required this.title,
    required this.billingModel,
    required this.currencyCode,
    required this.agreedAmountMinor,
    required this.status,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.matterId,
    this.caseId,
    this.agreementRef,
    this.installmentTerms,
    this.signedDate,
    this.sourceDocumentId,
    this.notes,
    this.voidReason,
  });

  final String agreementId;
  final String clientId;
  final int? matterId;
  final String? caseId;
  final String? agreementRef;
  final String title;
  final FeeBillingModel billingModel;
  final String currencyCode;
  final int agreedAmountMinor;
  final String? installmentTerms;
  final String? signedDate;
  final String status;
  final String? sourceDocumentId;
  final String? notes;
  final String createdBy;
  final String createdAt;
  final String updatedAt;
  final String? voidReason;

  factory FeeAgreement.fromRow(Map<String, Object?> r) => FeeAgreement(
        agreementId: r['agreement_id'] as String,
        clientId: r['client_id'] as String,
        matterId: r['matter_id'] as int?,
        caseId: r['case_id'] as String?,
        agreementRef: r['agreement_ref'] as String?,
        title: r['title'] as String,
        billingModel: FeeBillingModel.fromCode(r['billing_model'] as String),
        currencyCode: r['currency_code'] as String,
        agreedAmountMinor: r['agreed_amount_minor'] as int,
        installmentTerms: r['installment_terms'] as String?,
        signedDate: r['signed_date'] as String?,
        status: r['status'] as String,
        sourceDocumentId: r['source_document_id'] as String?,
        notes: r['notes'] as String?,
        createdBy: r['created_by'] as String,
        createdAt: r['created_at'] as String,
        updatedAt: r['updated_at'] as String,
        voidReason: r['void_reason'] as String?,
      );
}

/// سجل مدفوعات العميل.
class FeePayment {
  const FeePayment({
    required this.paymentId,
    required this.clientId,
    required this.currencyCode,
    required this.amountMinor,
    required this.paymentPurpose,
    required this.paymentMethod,
    required this.paidAt,
    required this.status,
    required this.enteredBy,
    required this.createdAt,
    this.agreementId,
    this.matterId,
    this.caseId,
    this.referenceNo,
    this.notes,
    this.voidedAt,
    this.voidedBy,
    this.voidReason,
  });

  final String paymentId;
  final String? agreementId;
  final String clientId;
  final int? matterId;
  final String? caseId;
  final String currencyCode;
  final int amountMinor;
  final PaymentPurpose paymentPurpose;
  final PaymentMethod paymentMethod;
  final String? referenceNo;
  final String paidAt;
  final String status;
  final String? notes;
  final String enteredBy;
  final String createdAt;
  final String? voidedAt;
  final String? voidedBy;
  final String? voidReason;

  factory FeePayment.fromRow(Map<String, Object?> r) => FeePayment(
        paymentId: r['payment_id'] as String,
        agreementId: r['agreement_id'] as String?,
        clientId: r['client_id'] as String,
        matterId: r['matter_id'] as int?,
        caseId: r['case_id'] as String?,
        currencyCode: r['currency_code'] as String,
        amountMinor: r['amount_minor'] as int,
        paymentPurpose: PaymentPurpose.fromCode(r['payment_purpose'] as String),
        paymentMethod: PaymentMethod.fromCode(r['payment_method'] as String),
        referenceNo: r['reference_no'] as String?,
        paidAt: r['paid_at'] as String,
        status: r['status'] as String,
        notes: r['notes'] as String?,
        enteredBy: r['entered_by'] as String,
        createdAt: r['created_at'] as String,
        voidedAt: r['voided_at'] as String?,
        voidedBy: r['voided_by'] as String?,
        voidReason: r['void_reason'] as String?,
      );
}

/// سجل إيصال الدفع (غير قابل للحذف النهائي).
class PaymentReceipt {
  const PaymentReceipt({
    required this.receiptId,
    required this.receiptNo,
    required this.paymentId,
    required this.clientId,
    required this.issuedAt,
    required this.amountMinor,
    required this.currencyCode,
    required this.receivedFrom,
    required this.paymentMethod,
    required this.description,
    required this.issuedBy,
    required this.status,
    this.voidedAt,
    this.voidReason,
  });

  final String receiptId;
  final String receiptNo;
  final String paymentId;
  final String clientId;
  final String issuedAt;
  final int amountMinor;
  final String currencyCode;
  final String receivedFrom;
  final PaymentMethod paymentMethod;
  final String description;
  final String issuedBy;
  final String status;
  final String? voidedAt;
  final String? voidReason;

  factory PaymentReceipt.fromRow(Map<String, Object?> r) => PaymentReceipt(
        receiptId: r['receipt_id'] as String,
        receiptNo: r['receipt_no'] as String,
        paymentId: r['payment_id'] as String,
        clientId: r['client_id'] as String,
        issuedAt: r['issued_at'] as String,
        amountMinor: r['amount_minor'] as int,
        currencyCode: r['currency_code'] as String,
        receivedFrom: r['received_from'] as String,
        paymentMethod: PaymentMethod.fromCode(r['payment_method'] as String),
        description: r['description'] as String,
        issuedBy: r['issued_by'] as String,
        status: r['status'] as String,
        voidedAt: r['voided_at'] as String?,
        voidReason: r['void_reason'] as String?,
      );
}

/// مصروف قضية أو رسم إجراءات.
class CaseExpense {
  const CaseExpense({
    required this.expenseId,
    required this.clientId,
    required this.expenseKind,
    required this.category,
    required this.description,
    required this.currencyCode,
    required this.amountMinor,
    required this.billableToClient,
    required this.incurredAt,
    required this.paidBy,
    required this.verificationStatus,
    required this.status,
    required this.enteredBy,
    required this.createdAt,
    required this.updatedAt,
    this.matterId,
    this.caseId,
    this.authorityOrVendor,
    this.receiptRef,
    this.sourceDocumentId,
    this.notes,
    this.voidedAt,
    this.voidedBy,
    this.voidReason,
  });

  final String expenseId;
  final String clientId;
  final int? matterId;
  final String? caseId;
  final ExpenseKind expenseKind;
  final ExpenseCategory category;
  final String description;
  final String currencyCode;
  final int amountMinor;
  final bool billableToClient;
  final String incurredAt;
  final ExpensePaidBy paidBy;
  final String? authorityOrVendor;
  final String? receiptRef;
  final String? sourceDocumentId;
  final String verificationStatus;
  final String status;
  final String? notes;
  final String enteredBy;
  final String createdAt;
  final String updatedAt;
  final String? voidedAt;
  final String? voidedBy;
  final String? voidReason;

  factory CaseExpense.fromRow(Map<String, Object?> r) => CaseExpense(
        expenseId: r['expense_id'] as String,
        clientId: r['client_id'] as String,
        matterId: r['matter_id'] as int?,
        caseId: r['case_id'] as String?,
        expenseKind: ExpenseKind.fromCode(r['expense_kind'] as String),
        category: ExpenseCategory.fromCode(r['category'] as String),
        description: r['description'] as String,
        currencyCode: r['currency_code'] as String,
        amountMinor: r['amount_minor'] as int,
        billableToClient: (r['billable_to_client'] as int) == 1,
        incurredAt: r['incurred_at'] as String,
        paidBy: ExpensePaidBy.fromCode(r['paid_by'] as String),
        authorityOrVendor: r['authority_or_vendor'] as String?,
        receiptRef: r['receipt_ref'] as String?,
        sourceDocumentId: r['source_document_id'] as String?,
        verificationStatus: r['verification_status'] as String,
        status: r['status'] as String,
        notes: r['notes'] as String?,
        enteredBy: r['entered_by'] as String,
        createdAt: r['created_at'] as String,
        updatedAt: r['updated_at'] as String,
        voidedAt: r['voided_at'] as String?,
        voidedBy: r['voided_by'] as String?,
        voidReason: r['void_reason'] as String?,
      );
}

/// نتيجة تسجيل دفعة مع إيصالها في معاملة واحدة.
class PaymentWithReceipt {
  const PaymentWithReceipt({required this.payment, required this.receipt});
  final FeePayment payment;
  final PaymentReceipt receipt;
}

/// ملخص رصيد اتفاق مالي واحد.
class AgreementBalance {
  const AgreementBalance({
    required this.agreementId,
    required this.currencyCode,
    required this.agreedAmountMinor,
    required this.paidAmountMinor,
    required this.remainingAmountMinor,
    required this.status,
  });

  final String agreementId;
  final String currencyCode;
  final int agreedAmountMinor;
  final int paidAmountMinor;
  final int remainingAmountMinor;
  final String status;

  bool get isFullyPaid => remainingAmountMinor <= 0;
}

/// سطر حركة في كشف حساب العميل.
class ClientStatementEntry {
  const ClientStatementEntry({
    required this.dateUtc,
    required this.entryType,
    required this.refNo,
    required this.description,
    required this.debitMinor,
    required this.creditMinor,
    required this.runningBalanceMinor,
    required this.currencyCode,
    required this.linkedEntityId,
    required this.status,
  });

  final String dateUtc;
  final String entryType;
  final String refNo;
  final String description;
  final int debitMinor;
  final int creditMinor;
  final int runningBalanceMinor;
  final String currencyCode;
  final String linkedEntityId;
  final String status;
}

/// كشف حساب كامل لعميل واحد وعملة واحدة داخل الخزينة النشطة.
class ClientAccountStatement {
  const ClientAccountStatement({
    required this.clientId,
    required this.clientName,
    required this.currencyCode,
    required this.totalAgreedMinor,
    required this.totalBillableCaseExpensesMinor,
    required this.totalBillableProceduralFeesMinor,
    required this.totalPaymentsMinor,
    required this.balanceDueMinor,
    required this.entries,
    required this.generatedAtUtc,
    this.fromUtc,
    this.toUtc,
  });

  final String clientId;
  final String clientName;
  final String currencyCode;
  final int totalAgreedMinor;
  final int totalBillableCaseExpensesMinor;
  final int totalBillableProceduralFeesMinor;
  final int totalPaymentsMinor;
  final int balanceDueMinor;
  final List<ClientStatementEntry> entries;
  final String generatedAtUtc;
  final String? fromUtc;
  final String? toUtc;
}

/// تقرير مالي شهري معزول للخزينة النشطة.
class MonthlyFinancialReport {
  const MonthlyFinancialReport({
    required this.monthKey,
    required this.currencyCode,
    required this.agreementsCreatedMinor,
    required this.agreementsCreatedCount,
    required this.paymentsCollectedMinor,
    required this.paymentCount,
    required this.receiptsIssuedCount,
    required this.caseExpensesMinor,
    required this.proceduralFeesMinor,
    required this.officePaidDisbursementsMinor,
    required this.officeBorneExpensesMinor,
    required this.netCashFlowMinor,
    required this.totalOutstandingSnapshotMinor,
    required this.generatedAtUtc,
  });

  final String monthKey;
  final String currencyCode;
  final int agreementsCreatedMinor;
  final int agreementsCreatedCount;
  final int paymentsCollectedMinor;
  final int paymentCount;
  final int receiptsIssuedCount;
  final int caseExpensesMinor;
  final int proceduralFeesMinor;
  final int officePaidDisbursementsMinor;
  final int officeBorneExpensesMinor;
  final int netCashFlowMinor;
  final int totalOutstandingSnapshotMinor;
  final String generatedAtUtc;
}
