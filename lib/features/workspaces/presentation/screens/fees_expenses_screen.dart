import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../clients/data/client_repository.dart';
import '../../../clients/domain/client.dart';
import '../../../finance/data/fees_expenses_repository.dart';
import '../../../finance/domain/fees_expenses_models.dart';
import '../vault_home_screen.dart';

/// شاشة الأتعاب والمصروفات: الاتفاقات المالية، المدفوعات والإيصالات،
/// مصروفات القضية ورسوم الإجراءات، كشف حساب العميل، والتقرير المالي الشهري.
///
/// تربط `FeesExpensesRepository` (كانت بلا أي واجهة مستخدم) بخزينة مكتب المحاماة.
class FeesExpensesScreen extends StatefulWidget {
  const FeesExpensesScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<FeesExpensesScreen> createState() => _FeesExpensesScreenState();
}

class _FeesExpensesScreenState extends State<FeesExpensesScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final FeesExpensesRepository _repo =
      FeesExpensesRepository(widget.open.db, _guard);
  late final ClientRepository _clientRepo =
      ClientRepository(widget.open.db, _guard);

  late Future<List<ClientRecord>> _clientsFuture = _clientRepo.list();
  late Future<List<FeeAgreement>> _agreementsFuture = _repo.listAgreements();
  late Future<List<FeePayment>> _paymentsFuture = _repo.listPayments();
  late Future<List<CaseExpense>> _expensesFuture = _repo.listExpenses();

  bool _busy = false;

  void _reloadAgreements() => setState(() {
 _agreementsFuture = _repo.listAgreements();
 });
  void _reloadPayments() => setState(() {
 _paymentsFuture = _repo.listPayments();
 });
  void _reloadExpenses() => setState(() {
 _expensesFuture = _repo.listExpenses();
 });

  Future<void> _run(Future<String?> Function() action, VoidCallback onDone) async {
    setState(() => _busy = true);
    String? msg;
    try {
      msg = await action();
    } on AppError catch (e) {
      msg = e.messageAr;
    } catch (_) {
      msg = 'فشلت العملية';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    onDone();
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// يحوّل نصاً مثل "1500.50" إلى 150050 (وحدة صغرى بخانتين عشريتين).
  static int? _toMinor(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    final v = double.tryParse(t.replaceAll(',', ''));
    if (v == null) return null;
    return (v * 100).round();
  }

  Future<String?> _pickClientId({String? title}) async {
    final clients = await _clientsFuture;
    if (clients.isEmpty) {
      return Future.error(const ValidationError('لا يوجد عملاء مسجلون في هذه الخزينة بعد.'));
    }
    return showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        title: Text(title ?? 'اختر العميل'),
        children: [
          for (final c in clients)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, c.clientId),
              child: Text(c.fullName),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // الاتفاقات المالية
  // ---------------------------------------------------------------------

  Future<void> _createAgreementDialog() async {
    String? clientId;
    try {
      clientId = await _pickClientId(title: 'اتفاق مالي لأي عميل؟');
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
      return;
    }
    if (clientId == null || !mounted) return;

    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var model = FeeBillingModel.fixedFee;

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: const Text('اتفاق مالي جديد'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'عنوان الاتفاق'),
                ),
                DropdownButtonFormField<FeeBillingModel>(icon: const Icon(AppIcons.expandMore), 
                  value: model,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'نموذج الأتعاب'),
                  items: [
                    for (final m in FeeBillingModel.values)
                      DropdownMenuItem(value: m, child: Text(m.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => model = v);
                  },
                ),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'قيمة الأتعاب المتفق عليها (SDG)',
                  ),
                ),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(labelText: 'مرجع الاتفاق (اختياري)'),
                ),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );

    if (ok == true) {
      await _run(() async {
        final minor = _toMinor(amountCtrl.text);
        if (minor == null) {
          throw const ValidationError('قيمة الأتعاب غير صالحة.');
        }
        await _repo.createAgreement(
          clientId: clientId!,
          title: titleCtrl.text,
          billingModel: model,
          agreedAmountMinor: minor,
          agreementRef: refCtrl.text.trim().isEmpty ? null : refCtrl.text.trim(),
          notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        );
        return 'تم حفظ الاتفاق المالي.';
      }, _reloadAgreements);
    }
    titleCtrl.dispose();
    amountCtrl.dispose();
    refCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _showAgreementBalance(FeeAgreement a) async {
    try {
      final bal = await _repo.agreementBalance(a.agreementId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(a.title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('المتفق عليه: ${formatMinorAmount(bal.agreedAmountMinor, currencyCode: bal.currencyCode)}'),
              Text('المدفوع: ${formatMinorAmount(bal.paidAmountMinor, currencyCode: bal.currencyCode)}'),
              Text('المتبقي: ${formatMinorAmount(bal.remainingAmountMinor, currencyCode: bal.currencyCode)}'),
              const SizedBox(height: 8),
              Text(bal.isFullyPaid ? 'تم السداد بالكامل.' : 'يوجد رصيد مستحق.'),
            ],
          ),
          actions: [
            if (a.status == 'active')
              TextButton(
                onPressed: () async {
                  Navigator.pop(d);
                  await _run(() async {
                    await _repo.markAgreementCompleted(a.agreementId);
                    return 'تم تحديد الاتفاق كمكتمل.';
                  }, _reloadAgreements);
                },
                child: const Text('تحديد كمكتمل'),
              ),
            if (a.status == 'active')
              TextButton(
                onPressed: () async {
                  Navigator.pop(d);
                  final reason = await askDialog(context, 'سبب إلغاء الاتفاق المالي');
                  if (reason == null || reason.trim().isEmpty) return;
                  await _run(() async {
                    await _repo.cancelAgreement(a.agreementId, reason: reason);
                    return 'تم إلغاء الاتفاق المالي.';
                  }, _reloadAgreements);
                },
                child: const Text('إلغاء الاتفاق'),
              ),
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
          ],
        ),
      );
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
  }

  Widget _agreementsTab() => FutureBuilder<List<FeeAgreement>>(
        future: _agreementsFuture,
        builder: (_, snap) {
          final list = snap.data ?? const <FeeAgreement>[];
          if (list.isEmpty) {
            return const EmptyState(art: Art.ledger, area: Area.work, title: 'لا توجد اتفاقات مالية مسجلة بعد.');
          }
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final a in list)
                Card(
                  child: ListTile(
                    leading: Icon(
                      a.status == 'active'
                          ? AppIcons.handshakeOutlined
                          : a.status == 'completed'
                              ? AppIcons.checkCircleOutline
                              : AppIcons.cancelOutlined,
                    ),
                    title: Text(a.title),
                    subtitle: Text(
                      '${a.billingModel.labelAr} • ${formatMinorAmount(a.agreedAmountMinor, currencyCode: a.currencyCode)} • ${a.status}',
                    ),
                    onTap: () => _showAgreementBalance(a),
                  ),
                ),
            ],
          );
        },
      );

  // ---------------------------------------------------------------------
  // المدفوعات والإيصالات
  // ---------------------------------------------------------------------

  Future<void> _recordPaymentDialog() async {
    String? clientId;
    try {
      clientId = await _pickClientId(title: 'تسجيل دفعة لأي عميل؟');
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
      return;
    }
    if (clientId == null || !mounted) return;

    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var purpose = PaymentPurpose.legalFee;
    var method = PaymentMethod.cash;

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: const Text('تسجيل دفعة جديدة'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المبلغ المدفوع (SDG)'),
                ),
                DropdownButtonFormField<PaymentPurpose>(icon: const Icon(AppIcons.expandMore), 
                  value: purpose,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'الغرض من الدفعة'),
                  items: [
                    for (final p in PaymentPurpose.values)
                      DropdownMenuItem(value: p, child: Text(p.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => purpose = v);
                  },
                ),
                DropdownButtonFormField<PaymentMethod>(icon: const Icon(AppIcons.expandMore), 
                  value: method,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                  items: [
                    for (final m in PaymentMethod.values)
                      DropdownMenuItem(value: m, child: Text(m.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => method = v);
                  },
                ),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(labelText: 'رقم مرجعي (اختياري)'),
                ),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ وإصدار إيصال')),
          ],
        ),
      ),
    );

    if (ok == true) {
      await _run(() async {
        final minor = _toMinor(amountCtrl.text);
        if (minor == null) {
          throw const ValidationError('قيمة الدفعة غير صالحة.');
        }
        final res = await _repo.recordPaymentWithReceipt(
          clientId: clientId!,
          amountMinor: minor,
          purpose: purpose,
          method: method,
          referenceNo: refCtrl.text.trim().isEmpty ? null : refCtrl.text.trim(),
          notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        );
        return 'تم تسجيل الدفعة وإصدار الإيصال رقم ${res.receipt.receiptNo}.';
      }, _reloadPayments);
    }
    amountCtrl.dispose();
    refCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _voidPaymentDialog(FeePayment p) async {
    final reason = await askDialog(context, 'سبب إبطال هذه الدفعة والإيصال المرتبط بها');
    if (reason == null || reason.trim().isEmpty) return;
    await _run(() async {
      await _repo.voidPaymentAndReceipt(p.paymentId, reason: reason);
      return 'تم إبطال الدفعة والإيصال.';
    }, _reloadPayments);
  }

  Widget _paymentsTab() => FutureBuilder<List<FeePayment>>(
        future: _paymentsFuture,
        builder: (_, snap) {
          final list = snap.data ?? const <FeePayment>[];
          if (list.isEmpty) {
            return const EmptyState(art: Art.ledger, area: Area.work, title: 'لا توجد مدفوعات مسجلة بعد.');
          }
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final p in list)
                Card(
                  child: ListTile(
                    leading: Icon(
                      p.status == 'voided' ? AppIcons.block : AppIcons.paymentsOutlined,
                    ),
                    title: Text(formatMinorAmount(p.amountMinor, currencyCode: p.currencyCode)),
                    subtitle: Text(
                      '${p.paymentPurpose.labelAr} • ${p.paymentMethod.labelAr} • ${p.paidAt.substring(0, 10)} • ${p.status}',
                    ),
                    trailing: p.status == 'active'
                        ? IconButton(
                            tooltip: 'إبطال',
                            icon: const Icon(AppIcons.undo),
                            onPressed: () => _voidPaymentDialog(p),
                          )
                        : null,
                  ),
                ),
            ],
          );
        },
      );

  // ---------------------------------------------------------------------
  // مصروفات القضية ورسوم الإجراءات
  // ---------------------------------------------------------------------

  Future<void> _recordExpenseDialog() async {
    String? clientId;
    try {
      clientId = await _pickClientId(title: 'مصروف/رسم لأي عميل؟');
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
      return;
    }
    if (clientId == null || !mounted) return;

    final descCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final vendorCtrl = TextEditingController();
    var kind = ExpenseKind.caseExpense;
    var category = ExpenseCategory.transport;
    var paidBy = ExpensePaidBy.office;
    var billable = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: const Text('تسجيل مصروف أو رسم إجراءات'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<ExpenseKind>(icon: const Icon(AppIcons.expandMore), 
                  value: kind,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'النوع'),
                  items: [
                    for (final k in ExpenseKind.values)
                      DropdownMenuItem(value: k, child: Text(k.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => kind = v);
                  },
                ),
                DropdownButtonFormField<ExpenseCategory>(icon: const Icon(AppIcons.expandMore), 
                  value: category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'التصنيف'),
                  items: [
                    for (final c in ExpenseCategory.values)
                      DropdownMenuItem(value: c, child: Text(c.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => category = v);
                  },
                ),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'الوصف'),
                ),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'القيمة (SDG)'),
                ),
                TextField(
                  controller: vendorCtrl,
                  decoration: const InputDecoration(labelText: 'الجهة/المورد (اختياري)'),
                ),
                DropdownButtonFormField<ExpensePaidBy>(icon: const Icon(AppIcons.expandMore), 
                  value: paidBy,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'جهة الدفع'),
                  items: [
                    for (final p in ExpensePaidBy.values)
                      DropdownMenuItem(value: p, child: Text(p.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => paidBy = v);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('قابل لتحميله على العميل'),
                  value: billable,
                  onChanged: (v) => setModalState(() => billable = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );

    if (ok == true) {
      await _run(() async {
        final minor = _toMinor(amountCtrl.text);
        if (minor == null) {
          throw const ValidationError('قيمة المصروف غير صالحة.');
        }
        await _repo.recordExpense(
          clientId: clientId!,
          expenseKind: kind,
          category: category,
          description: descCtrl.text,
          amountMinor: minor,
          billableToClient: billable,
          paidBy: paidBy,
          authorityOrVendor: vendorCtrl.text.trim().isEmpty ? null : vendorCtrl.text.trim(),
        );
        return 'تم تسجيل المصروف/الرسم.';
      }, _reloadExpenses);
    }
    descCtrl.dispose();
    amountCtrl.dispose();
    vendorCtrl.dispose();
  }

  Future<void> _voidExpenseDialog(CaseExpense e) async {
    final reason = await askDialog(context, 'سبب إبطال هذا المصروف/الرسم');
    if (reason == null || reason.trim().isEmpty) return;
    await _run(() async {
      await _repo.voidExpense(e.expenseId, reason: reason);
      return 'تم إبطال السجل.';
    }, _reloadExpenses);
  }

  Widget _expensesTab() => FutureBuilder<List<CaseExpense>>(
        future: _expensesFuture,
        builder: (_, snap) {
          final list = snap.data ?? const <CaseExpense>[];
          if (list.isEmpty) {
            return const EmptyState(art: Art.ledger, area: Area.work, title: 'لا توجد مصروفات أو رسوم مسجلة بعد.');
          }
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final e in list)
                Card(
                  child: ListTile(
                    leading: Icon(
                      e.status == 'voided' ? AppIcons.block : AppIcons.receiptLongOutlined,
                    ),
                    title: Text(e.description),
                    subtitle: Text(
                      '${e.category.labelAr} • ${formatMinorAmount(e.amountMinor, currencyCode: e.currencyCode)}'
                      ' • ${e.paidBy.labelAr}${e.billableToClient ? ' • قابل للتحميل' : ''} • ${e.status}',
                    ),
                    isThreeLine: true,
                    trailing: e.status == 'active'
                        ? IconButton(
                            tooltip: 'إبطال',
                            icon: const Icon(AppIcons.undo),
                            onPressed: () => _voidExpenseDialog(e),
                          )
                        : null,
                  ),
                ),
            ],
          );
        },
      );

  // ---------------------------------------------------------------------
  // كشف حساب العميل والتقرير الشهري
  // ---------------------------------------------------------------------

  Future<void> _openClientStatement() async {
    String? clientId;
    String? clientLabel;
    try {
      final clients = await _clientsFuture;
      if (clients.isEmpty) {
        throw const ValidationError('لا يوجد عملاء مسجلون في هذه الخزينة بعد.');
      }
      final chosen = await showDialog<ClientRecord>(
        context: context,
        builder: (d) => SimpleDialog(
          title: const Text('كشف حساب أي عميل؟'),
          children: [
            for (final c in clients)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(d, c),
                child: Text(c.fullName),
              ),
          ],
        ),
      );
      if (chosen == null) return;
      clientId = chosen.clientId;
      clientLabel = chosen.fullName;
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
      return;
    }
    if (!mounted) return;

    try {
      final statement = await _repo.buildClientStatement(clientId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('كشف حساب: $clientLabel'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('إجمالي المتفق عليه: '
                      '${formatMinorAmount(statement.totalAgreedMinor, currencyCode: statement.currencyCode)}'),
                  Text('مصروفات قابلة للتحميل: '
                      '${formatMinorAmount(statement.totalBillableCaseExpensesMinor, currencyCode: statement.currencyCode)}'),
                  Text('رسوم إجراءات قابلة للتحميل: '
                      '${formatMinorAmount(statement.totalBillableProceduralFeesMinor, currencyCode: statement.currencyCode)}'),
                  Text('إجمالي المدفوعات: '
                      '${formatMinorAmount(statement.totalPaymentsMinor, currencyCode: statement.currencyCode)}'),
                  const Divider(),
                  Text(
                    'الرصيد المستحق: '
                    '${formatMinorAmount(statement.balanceDueMinor, currencyCode: statement.currencyCode)}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text('عدد الحركات: ${statement.entries.length}'),
                  const SizedBox(height: 8),
                  for (final entry in statement.entries.take(20))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '${entry.dateUtc.substring(0, 10)} — ${entry.description} '
                        '(مدين: ${entry.debitMinor} / دائن: ${entry.creditMinor})',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  if (statement.entries.length > 20)
                    Text('... و${statement.entries.length - 20} حركة إضافية (انظر تصدير CSV)'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final csv = await _repo.exportClientStatementCsv(clientId!);
                await Clipboard.setData(ClipboardData(text: csv));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم نسخ كشف الحساب بصيغة CSV إلى الحافظة.')),
                  );
                }
              },
              child: const Text('نسخ CSV'),
            ),
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
          ],
        ),
      );
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
  }

  Future<void> _openMonthlyReport() async {
    final now = DateTime.now();
    var year = now.year;
    var month = now.month;

    final picked = await showDialog<(int, int)>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: const Text('التقرير المالي الشهري'),
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(icon: const Icon(AppIcons.expandMore), 
                  value: month,
                  decoration: const InputDecoration(labelText: 'الشهر'),
                  items: [
                    for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text('$m')),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => month = v);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(icon: const Icon(AppIcons.expandMore), 
                  value: year,
                  decoration: const InputDecoration(labelText: 'السنة'),
                  items: [
                    for (var y = now.year - 3; y <= now.year; y++)
                      DropdownMenuItem(value: y, child: Text('$y')),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => year = v);
                  },
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(d, (year, month)),
              child: const Text('عرض'),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;

    try {
      final report = await _repo.monthlyReport(picked.$1, picked.$2);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('تقرير ${report.monthKey}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('اتفاقات جديدة: ${report.agreementsCreatedCount} '
                    '(${formatMinorAmount(report.agreementsCreatedMinor, currencyCode: report.currencyCode)})'),
                Text('مدفوعات محصّلة: ${report.paymentCount} '
                    '(${formatMinorAmount(report.paymentsCollectedMinor, currencyCode: report.currencyCode)})'),
                Text('إيصالات صادرة: ${report.receiptsIssuedCount}'),
                Text('مصروفات قضايا: ${formatMinorAmount(report.caseExpensesMinor, currencyCode: report.currencyCode)}'),
                Text('رسوم إجراءات: ${formatMinorAmount(report.proceduralFeesMinor, currencyCode: report.currencyCode)}'),
                Text('مدفوع من المكتب: ${formatMinorAmount(report.officePaidDisbursementsMinor, currencyCode: report.currencyCode)}'),
                const Divider(),
                Text(
                  'صافي التدفق النقدي: ${formatMinorAmount(report.netCashFlowMinor, currencyCode: report.currencyCode)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text('إجمالي المستحق (لحظي): ${formatMinorAmount(report.totalOutstandingSnapshotMinor, currencyCode: report.currencyCode)}'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final csv = await _repo.exportMonthlyReportCsv(picked.$1, picked.$2);
                await Clipboard.setData(ClipboardData(text: csv));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم نسخ التقرير بصيغة CSV إلى الحافظة.')),
                  );
                }
              },
              child: const Text('نسخ CSV'),
            ),
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
          ],
        ),
      );
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأتعاب والمصروفات'),
          bottom: const TabBar(tabs: [
            Tab(text: 'الاتفاقات المالية'),
            Tab(text: 'المدفوعات والإيصالات'),
            Tab(text: 'المصروفات والرسوم'),
          ]),
          actions: [
            IconButton(
              tooltip: 'كشف حساب عميل',
              icon: const Icon(AppIcons.summarizeOutlined),
              onPressed: _busy ? null : _openClientStatement,
            ),
            IconButton(
              tooltip: 'تقرير مالي شهري',
              icon: const Icon(AppIcons.calendarMonthOutlined),
              onPressed: _busy ? null : _openMonthlyReport,
            ),
          ],
        ),
        body: _busy
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(children: [
                _agreementsTab(),
                _paymentsTab(),
                _expensesTab(),
              ]),
        floatingActionButton: Builder(
          builder: (context) {
            final controller = DefaultTabController.of(context);
            return AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final idx = controller.index;
                return FloatingActionButton.extended(
                  onPressed: _busy
                      ? null
                      : () {
                          switch (idx) {
                            case 0:
                              _createAgreementDialog();
                              break;
                            case 1:
                              _recordPaymentDialog();
                              break;
                            case 2:
                              _recordExpenseDialog();
                              break;
                          }
                        },
                  icon: const Icon(AppIcons.add),
                  label: Text(switch (idx) {
                    0 => 'اتفاق جديد',
                    1 => 'دفعة جديدة',
                    _ => 'مصروف جديد',
                  }),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
