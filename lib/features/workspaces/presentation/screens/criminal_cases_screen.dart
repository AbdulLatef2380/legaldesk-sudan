import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../court_cases/criminal/data/criminal_case_repository.dart';
import '../../../court_cases/criminal/domain/criminal_case_models.dart';
import '../vault_home_screen.dart';

class CriminalCasesScreen extends StatefulWidget {
  const CriminalCasesScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<CriminalCasesScreen> createState() => _CriminalCasesScreenState();
}

class _CriminalCasesScreenState extends State<CriminalCasesScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final CriminalCaseRepository _repo =
      CriminalCaseRepository(widget.open.db, _guard);

  CriminalSubCategory? _filter;
  late Future<List<CriminalCaseRecordView>> _future = _repo.listCriminalCases();
  late Future<Map<String, int>> _statsFuture = _repo.statsBySubCategory();

  void _reload() {
    setState(() {
      _future = _repo.listCriminalCases(subCategory: _filter);
      _statsFuture = _repo.statsBySubCategory();
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _showGlossaryDialog() async {
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('الفرق بين المصطلحات الإجرائية'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'هذه ليست مراحل شكلية متسلسلة إلزامياً؛ قانون الإجراءات الجنائية لسنة 1991 '
                  'يفصل بين إجراءات البلاغ والتحري والنيابة والمحاكمة والطعن والتنفيذ. '
                  'تُسجَّل داخل النظام كأحداث واقعية مؤرخة.',
                  style: TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 12),
                for (final term in CriminalProcedureEventType.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          term.labelAr,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(term.definitionAr),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Future<void> _openCreateDialog() async {
    var selected = _filter ?? CriminalSubCategory.criminalReports;
    final subjectCtrl = TextEditingController();
    final complainantCtrl = TextEditingController();
    final accusedCtrl = TextEditingController();
    final reportCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('إضافة قضية جنائية'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<CriminalSubCategory>(icon: const Icon(AppIcons.expandMore), 
                  value: selected,
                  decoration: const InputDecoration(labelText: 'التصنيف الفرعي'),
                  items: [
                    for (final c in CriminalSubCategory.values)
                      DropdownMenuItem(value: c, child: Text(c.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => selected = v);
                  },
                ),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'موضوع الواقعة / القضية'),
                ),
                TextField(
                  controller: complainantCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الشاكي / المبلّغ (اختياري)',
                  ),
                ),
                TextField(
                  controller: accusedCtrl,
                  decoration: const InputDecoration(
                    labelText: 'المتهم / المشتبه به (اختياري)',
                  ),
                ),
                TextField(
                  controller: reportCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رقم البلاغ (اختياري)',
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
      await _repo.createCriminalCase(
        subCategory: selected,
        subject: subjectCtrl.text,
        complainantName: complainantCtrl.text,
        accusedName: accusedCtrl.text,
        reportNumber: reportCtrl.text,
      );
      _reload();
      _showMsg('تم حفظ ملف القضية الجنائية.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  Future<void> _openTimelineDialog(CriminalCaseRecordView record) async {
    var selectedTerm = CriminalProcedureEventType.report;
    final descCtrl = TextEditingController();
    final dateCtrl = TextEditingController(
      text: DateTime.now().toUtc().toIso8601String(),
    );
    var events = await _repo.listProcedureTimeline(record.caseId);
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: Text('الخط الزمني: ${record.subject}'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(spacing: 12, 
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'يمكن تسجيل أي إجراء واقعي مؤرخ دون إجبارك على ترتيب شكلي محدد.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  if (events.isEmpty)
                    const Text('لا توجد أحداث مسجلة بعد.')
                  else
                    for (final ev in events)
                      Card(
                        child: ListTile(
                          dense: true,
                          title: Text(
                            ev.procedureTerm?.labelAr ?? ev.eventType,
                          ),
                          subtitle: Text('${ev.description}\n${ev.eventDate}'),
                        ),
                      ),
                  const SizedBox(height: 12),
                  const Text(
                    'إضافة حدث إجرائي جديد',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  DropdownButtonFormField<CriminalProcedureEventType>(icon: const Icon(AppIcons.expandMore), 
                    value: selectedTerm,
                    decoration: const InputDecoration(labelText: 'نوع الإجراء'),
                    items: [
                      for (final t in CriminalProcedureEventType.values)
                        DropdownMenuItem(value: t, child: Text(t.labelAr)),
                    ],
                    onChanged: (v) {
                      if (v != null) setInner(() => selectedTerm = v);
                    },
                  ),
                  Text(
                    selectedTerm.definitionAr,
                    style: const TextStyle(fontSize: 12),
                  ),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'وصف الإجراء / الواقعة',
                    ),
                  ),
                  TextField(
                    controller: dateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'تاريخ الحدث (ISO-8601 UTC)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('إغلاق'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await _repo.recordProcedureEvent(
                    caseId: record.caseId,
                    eventType: selectedTerm,
                    description: descCtrl.text,
                    eventDateIso: dateCtrl.text,
                  );
                  descCtrl.clear();
                  final refreshed =
                      await _repo.listProcedureTimeline(record.caseId);
                  setInner(() => events = refreshed);
                  _reload();
                } on AppError catch (e) {
                  _showMsg(e.messageAr);
                }
              },
              child: const Text('تسجيل الحدث'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('القضايا الجنائية'),
        actions: [
          IconButton(
            tooltip: 'معجم المصطلحات الإجرائية',
            icon: const Icon(AppIcons.menuBookOutlined),
            onPressed: _showGlossaryDialog,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateDialog,
        icon: const Icon(AppIcons.add),
        label: const Text('قضية جنائية'),
      ),
      body: Column(
        children: [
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
                    for (final c in CriminalSubCategory.values) ...[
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
            child: FutureBuilder<List<CriminalCaseRecordView>>(
              future: _future,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data ?? const <CriminalCaseRecordView>[];
                if (items.isEmpty) {
                  return const EmptyState(art: Art.caseFile, area: Area.work, title: 'لا توجد قضايا جنائية مطابقة بعد.');
                }
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final r = items[i];
                    final details = <String>[
                      r.subCategory.labelAr,
                      if (r.reportNumber != null && r.reportNumber!.isNotEmpty)
                        'بلاغ: ${r.reportNumber}',
                      if (r.complainantName != null &&
                          r.complainantName!.isNotEmpty)
                        'الشاكي: ${r.complainantName}',
                      if (r.accusedName != null && r.accusedName!.isNotEmpty)
                        'المتهم: ${r.accusedName}',
                    ].join(' — ');
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(AppIcons.shieldOutlined),
                        title: Text(r.subject),
                        subtitle: Text(details),
                        trailing: IconButton(
                          tooltip: 'الخط الزمني الإجرائي',
                          icon: const Icon(AppIcons.timeline),
                          onPressed: () => _openTimelineDialog(r),
                        ),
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
