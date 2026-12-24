import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../court_cases/civil/data/civil_case_repository.dart';
import '../../../court_cases/civil/domain/civil_case_categories.dart';
import '../vault_home_screen.dart';

/// شاشة قسم القضايا المدنية (Civil Cases) بتصنيفاتها السبعة وأمثلتها العملية.
class CivilCasesScreen extends StatefulWidget {
  const CivilCasesScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<CivilCasesScreen> createState() => _CivilCasesScreenState();
}

class _CivilCasesScreenState extends State<CivilCasesScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final CivilCaseRepository _repo =
      CivilCaseRepository(widget.open.db, _guard);

  CivilSubCategory? _selected;
  bool _busy = false;
  late Future<List<CivilCaseRecordView>> _casesFuture = _repo.listCivilCases();

  void _refresh() {
    _casesFuture = _repo.listCivilCases(subCategory: _selected);
  }

  Future<void> _run(Future<String?> Function() action) async {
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
    setState(() {
      _busy = false;
      _refresh();
    });
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _createDialog({CivilCaseExample? example}) async {
    var sub = example?.subCategory ?? _selected ?? CivilSubCategory.financialClaims;
    final subjectCtrl = TextEditingController(text: example?.defaultSubject ?? '');
    final claimantCtrl = TextEditingController();
    final defendantCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: const Text('قضية مدنية جديدة'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<CivilSubCategory>(icon: const Icon(AppIcons.expandMore), 
                  value: sub,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'التصنيف الفرعي'),
                  items: [
                    for (final c in CivilSubCategory.values)
                      DropdownMenuItem(value: c, child: Text(c.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => sub = v);
                  },
                ),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'موضوع النزاع'),
                ),
                TextField(
                  controller: claimantCtrl,
                  decoration: InputDecoration(
                    labelText: example?.claimantLabel ?? 'المدعي',
                  ),
                ),
                TextField(
                  controller: defendantCtrl,
                  decoration: InputDecoration(
                    labelText: example?.defendantLabel ?? 'المدعى عليه',
                  ),
                ),
                TextField(
                  controller: amountCtrl,
                  decoration: const InputDecoration(
                    labelText: 'قيمة المطالبة (اختياري)',
                  ),
                ),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(
                    labelText: 'مرجع العقد/العقار/الدين (اختياري)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      await _run(() async {
        await _repo.createCivilCase(
          subCategory: sub,
          subject: subjectCtrl.text,
          claimantName: claimantCtrl.text,
          defendantName: defendantCtrl.text,
          claimAmount: amountCtrl.text.trim().isEmpty ? null : amountCtrl.text,
          referenceNo: refCtrl.text.trim().isEmpty ? null : refCtrl.text,
        );
        return 'تم حفظ القضية المدنية (${sub.labelAr}).';
      });
    }
    subjectCtrl.dispose();
    claimantCtrl.dispose();
    defendantCtrl.dispose();
    amountCtrl.dispose();
    refCtrl.dispose();
  }

  Future<void> _showExamplesSheet() async {
    final chosen = await showDialog<CivilCaseExample>(
      context: context,
      builder: (d) => SimpleDialog(
        title: const Text('أمثلة عملية للقضايا المدنية'),
        children: [
          for (final ex in kCivilCaseExamples)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, ex),
              child: Text('${ex.title}\n(${ex.subCategory.labelAr})'),
            ),
        ],
      ),
    );
    if (chosen != null && mounted) {
      await _createDialog(example: chosen);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('القضايا المدنية'),
          actions: [
            IconButton(
              tooltip: 'أمثلة عملية',
              icon: const Icon(AppIcons.lightbulbOutline),
              onPressed: _busy ? null : _showExamplesSheet,
            ),
          ],
        ),
        body: _busy
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  SizedBox(
                    height: 52,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                            label: const Text('الكل'),
                            selected: _selected == null,
                            onSelected: (_) => setState(() {
                              _selected = null;
                              _refresh();
                            }),
                          ),
                        ),
                        for (final c in CivilSubCategory.values)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ChoiceChip(
                              label: Text(c.labelAr),
                              selected: _selected == c,
                              onSelected: (_) => setState(() {
                                _selected = c;
                                _refresh();
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: FutureBuilder<List<CivilCaseRecordView>>(
                      future: _casesFuture,
                      builder: (_, snap) {
                        final list =
                            snap.data ?? const <CivilCaseRecordView>[];
                        if (list.isEmpty) {
                          return const Center(
                            child: Text(
                              'لا توجد قضايا مدنية في هذا التصنيف بعد.',
                            ),
                          );
                        }
                        return ListView(
                          children: [
                            for (final item in list)
                              Card(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: ListTile(
                                  leading: const Icon(AppIcons.accountBalanceOutlined),
                                  title: Text(item.subject),
                                  subtitle: Text(
                                    '${item.subCategory.labelAr}'
                                    '${item.claimAmount != null ? ' — المطالبة: ${item.claimAmount} ${item.currency}' : ''}'
                                    '${item.claimantName != null && item.claimantName!.isNotEmpty ? '\nالمدعي: ${item.claimantName}' : ''}'
                                    '${item.defendantName != null && item.defendantName!.isNotEmpty ? ' | المدعى عليه: ${item.defendantName}' : ''}',
                                  ),
                                  isThreeLine: true,
                                  trailing: IconButton(
                                    tooltip: 'المستندات المقترحة',
                                    icon: const Icon(AppIcons.checklist),
                                    onPressed: () => showDialog<void>(
                                      context: context,
                                      builder: (d) => AlertDialog(
                                        title: Text(
                                          'مستندات مقترحة — ${item.subCategory.labelAr}',
                                        ),
                                        content: Text(
                                          item.subCategory.suggestedDocs
                                              .map((s) => '• $s')
                                              .join('\n'),
                                        ),
                                        actions: [
                                          FilledButton(
                                            onPressed: () => Navigator.pop(d),
                                            child: const Text('إغلاق'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _busy ? null : () => _createDialog(),
          icon: const Icon(AppIcons.add),
          label: const Text('قضية مدنية'),
        ),
      );
}
