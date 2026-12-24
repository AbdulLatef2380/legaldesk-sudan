import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../court_cases/administrative/data/administrative_case_repository.dart';
import '../../../court_cases/administrative/domain/administrative_case_models.dart';
import '../vault_home_screen.dart';

class AdministrativeCasesScreen extends StatefulWidget {
  const AdministrativeCasesScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<AdministrativeCasesScreen> createState() =>
      _AdministrativeCasesScreenState();
}

class _AdministrativeCasesScreenState extends State<AdministrativeCasesScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final AdministrativeCaseRepository _repo =
      AdministrativeCaseRepository(widget.open.db, _guard);

  AdministrativeSubCategory? _filter;
  late Future<List<AdministrativeCaseRecordView>> _future = _repo.listCases();
  late Future<Map<String, int>> _statsFuture = _repo.statsBySubCategory();

  void _reload() {
    setState(() {
      _future = _repo.listCases(subCategory: _filter);
      _statsFuture = _repo.statsBySubCategory();
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openCreateDialog() async {
    var selected = _filter ?? AdministrativeSubCategory.administrativeDecisionAppeal;
    final subjectCtrl = TextEditingController();
    final applicantCtrl = TextEditingController();
    final entityCtrl = TextEditingController();
    final decisionCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('إضافة قضية إدارية / حكومية'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<AdministrativeSubCategory>(icon: const Icon(AppIcons.expandMore), 
                  value: selected,
                  decoration: const InputDecoration(labelText: 'التصنيف الفرعي'),
                  items: [
                    for (final c in AdministrativeSubCategory.values)
                      DropdownMenuItem(value: c, child: Text(c.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => selected = v);
                  },
                ),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'موضوع النزاع / الطعن'),
                ),
                TextField(
                  controller: entityCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الجهة العامة (اختياري)',
                  ),
                ),
                TextField(
                  controller: decisionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'مرجع القرار / العقد / الترخيص (اختياري)',
                  ),
                ),
                TextField(
                  controller: applicantCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الطاعن / مقدم المطالبة (اختياري)',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    'مستندات مقترحة: ${selected.suggestedDocs.join(' • ')}',
                    style: const TextStyle(fontSize: 12),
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

    if (ok != true) return;
    try {
      await _repo.createAdministrativeCase(
        subCategory: selected,
        subject: subjectCtrl.text,
        applicantName: applicantCtrl.text,
        publicEntityName: entityCtrl.text,
        decisionReference: decisionCtrl.text,
      );
      _reload();
      _showMsg('تم حفظ ملف القضية الإدارية.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('القضايا الإدارية والحكومية')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateDialog,
        icon: const Icon(AppIcons.add),
        label: const Text('قضية إدارية'),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              'لا تُصنَّف كل ورقة صادرة من الحكومة كقضية إدارية؛ قد تكون مستند إثبات في قضية مدنية أو جنائية أو غيرها عبر تصنيف الوثائق المستقل.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          FutureBuilder<Map<String, int>>(
            future: _statsFuture,
            builder: (_, snap) {
              final stats = snap.data ?? const <String, int>{};
              final total = stats.values.fold<int>(0, (a, b) => a + b);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    FilterChip(
                      label: Text('الكل ($total)'),
                      selected: _filter == null,
                      onSelected: (_) {
                        _filter = null;
                        _reload();
                      },
                    ),
                    const SizedBox(width: 8),
                    for (final c in AdministrativeSubCategory.values) ...[
                      FilterChip(
                        label: Text('${c.labelAr} (${stats[c.code] ?? 0})'),
                        selected: _filter == c,
                        onSelected: (_) {
                          _filter = c;
                          _reload();
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: FutureBuilder<List<AdministrativeCaseRecordView>>(
              future: _future,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items =
                    snap.data ?? const <AdministrativeCaseRecordView>[];
                if (items.isEmpty) {
                  return const EmptyState(art: Art.caseFile, area: Area.work, title: 'لا توجد قضايا إدارية مطابقة بعد.');
                }
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final r = items[i];
                    final details = <String>[
                      r.subCategory.labelAr,
                      if (r.publicEntityName != null &&
                          r.publicEntityName!.isNotEmpty)
                        'الجهة: ${r.publicEntityName}',
                      if (r.decisionReference != null &&
                          r.decisionReference!.isNotEmpty)
                        'المرجع: ${r.decisionReference}',
                    ].join(' — ');
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(AppIcons.accountBalanceOutlined),
                        title: Text(r.subject),
                        subtitle: Text(details),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
