import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../court_cases/personal_status/data/personal_status_repository.dart';
import '../../../court_cases/personal_status/domain/personal_status_models.dart';
import '../vault_home_screen.dart';

class PersonalStatusScreen extends StatefulWidget {
  const PersonalStatusScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<PersonalStatusScreen> createState() => _PersonalStatusScreenState();
}

class _PersonalStatusScreenState extends State<PersonalStatusScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final PersonalStatusRepository _repo =
      PersonalStatusRepository(widget.open.db, _guard);

  PersonalStatusSubCategory? _filter;
  late Future<List<PersonalStatusRecordView>> _future = _repo.listCases();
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
    var selected = _filter ?? PersonalStatusSubCategory.marriageProof;
    var ruleContext = ApplicableRuleContext.unspecified;
    final subjectCtrl = TextEditingController();
    final applicantCtrl = TextEditingController();
    final respondentCtrl = TextEditingController();
    final ruleNoteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('إضافة قضية أحوال شخصية'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<PersonalStatusSubCategory>(icon: const Icon(AppIcons.expandMore), 
                  value: selected,
                  decoration: const InputDecoration(labelText: 'التصنيف الفرعي'),
                  items: [
                    for (final c in PersonalStatusSubCategory.values)
                      DropdownMenuItem(value: c, child: Text(c.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => selected = v);
                  },
                ),
                DropdownButtonFormField<ApplicableRuleContext>(icon: const Icon(AppIcons.expandMore), 
                  value: ruleContext,
                  decoration: const InputDecoration(
                    labelText: 'القواعد المرجعية (بحسب الحالة والأطراف)',
                  ),
                  items: [
                    for (final r in ApplicableRuleContext.values)
                      DropdownMenuItem(value: r, child: Text(r.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => ruleContext = v);
                  },
                ),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'موضوع الطلب / الدعوى'),
                ),
                TextField(
                  controller: applicantCtrl,
                  decoration: const InputDecoration(
                    labelText: 'مقدم الطلب / المدعي (اختياري)',
                  ),
                ),
                TextField(
                  controller: respondentCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الطرف المقابل (اختياري)',
                  ),
                ),
                TextField(
                  controller: ruleNoteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظة حول القواعد واجبة التطبيق (اختياري)',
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
      await _repo.createPersonalStatusCase(
        subCategory: selected,
        subject: subjectCtrl.text,
        ruleContext: ruleContext,
        ruleNote: ruleNoteCtrl.text,
        applicantName: applicantCtrl.text,
        respondentName: respondentCtrl.text,
      );
      _reload();
      _showMsg('تم حفظ ملف الأحوال الشخصية.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('قضايا الأحوال الشخصية')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateDialog,
        icon: const Icon(AppIcons.add),
        label: const Text('قضية أحوال شخصية'),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              'قانون الأحوال الشخصية للمسلمين لسنة 1991 مرجع أساسي في نطاق تطبيقه، مع مراعاة اختلاف القواعد واجبة التطبيق بحسب الحالة القانونية والأطراف.',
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
                    for (final c in PersonalStatusSubCategory.values) ...[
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
            child: FutureBuilder<List<PersonalStatusRecordView>>(
              future: _future,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data ?? const <PersonalStatusRecordView>[];
                if (items.isEmpty) {
                  return const EmptyState(art: Art.caseFile, area: Area.work, title: 'لا توجد قضايا أحوال شخصية مطابقة بعد.');
                }
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final r = items[i];
                    final details = <String>[
                      r.subCategory.labelAr,
                      r.ruleContext.labelAr,
                      if (r.applicantName != null &&
                          r.applicantName!.isNotEmpty)
                        'الطرف الأول: ${r.applicantName}',
                      if (r.respondentName != null &&
                          r.respondentName!.isNotEmpty)
                        'الطرف الثاني: ${r.respondentName}',
                    ].join(' — ');
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(AppIcons.familyRestroom),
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
