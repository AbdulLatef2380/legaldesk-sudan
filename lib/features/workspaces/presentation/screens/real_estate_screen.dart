import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../court_cases/real_estate/data/real_estate_repository.dart';
import '../../../court_cases/real_estate/domain/real_estate_models.dart';
import '../vault_home_screen.dart';

class RealEstateScreen extends StatefulWidget {
  const RealEstateScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<RealEstateScreen> createState() => _RealEstateScreenState();
}

class _RealEstateScreenState extends State<RealEstateScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final RealEstateRepository _repo =
      RealEstateRepository(widget.open.db, _guard);

  RealEstateSubCategory? _filter;
  late Future<List<RealEstateRecordView>> _future = _repo.listDisputes();
  late Future<Map<String, int>> _statsFuture = _repo.statsBySubCategory();

  void _reload() {
    setState(() {
      _future = _repo.listDisputes(subCategory: _filter);
      _statsFuture = _repo.statsBySubCategory();
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openCreateDialog() async {
    var selected = _filter ?? RealEstateSubCategory.landOwnership;
    final subjectCtrl = TextEditingController();
    final plotCtrl = TextEditingController();
    final blockCtrl = TextEditingController();
    final areaCtrl = TextEditingController();
    final regCtrl = TextEditingController();
    final p1Ctrl = TextEditingController();
    final p2Ctrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('إضافة منازعة عقارية / سكنية'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<RealEstateSubCategory>(icon: const Icon(AppIcons.expandMore), 
                  value: selected,
                  decoration: const InputDecoration(labelText: 'التصنيف الفرعي'),
                  items: [
                    for (final c in RealEstateSubCategory.values)
                      DropdownMenuItem(value: c, child: Text(c.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => selected = v);
                  },
                ),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'موضوع النزاع'),
                ),
                TextField(
                  controller: plotCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رقم القطعة (اختياري)',
                  ),
                ),
                TextField(
                  controller: blockCtrl,
                  decoration: const InputDecoration(
                    labelText: 'المربع / الحي (اختياري)',
                  ),
                ),
                TextField(
                  controller: areaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'المساحة (اختياري)',
                  ),
                ),
                TextField(
                  controller: regCtrl,
                  decoration: const InputDecoration(
                    labelText: 'مرجع التسجيل / شهادة البحث (اختياري)',
                  ),
                ),
                TextField(
                  controller: p1Ctrl,
                  decoration: const InputDecoration(
                    labelText: 'الطرف الأول (اختياري)',
                  ),
                ),
                TextField(
                  controller: p2Ctrl,
                  decoration: const InputDecoration(
                    labelText: 'الطرف الثاني (اختياري)',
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
      await _repo.createRealEstateDispute(
        subCategory: selected,
        subject: subjectCtrl.text,
        plotNumber: plotCtrl.text,
        blockSquare: blockCtrl.text,
        areaText: areaCtrl.text,
        registrationRef: regCtrl.text,
        firstPartyName: p1Ctrl.text,
        secondPartyName: p2Ctrl.text,
      );
      _reload();
      _showMsg('تم حفظ ملف النزاع العقاري/السكني.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المنازعات العقارية والسكنية')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateDialog,
        icon: const Icon(AppIcons.add),
        label: const Text('نزاع عقاري/سكني'),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              'قسم موضوعي مستقل لتنظيم ملفات الأراضي والعقارات والسكن، وليس بالضرورة نوع محكمة مستقل.',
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
                    for (final c in RealEstateSubCategory.values) ...[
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
            child: FutureBuilder<List<RealEstateRecordView>>(
              future: _future,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data ?? const <RealEstateRecordView>[];
                if (items.isEmpty) {
                  return const EmptyState(art: Art.caseFile, area: Area.work, title: 'لا توجد منازعات عقارية أو سكنية مطابقة بعد.');
                }
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final r = items[i];
                    final details = <String>[
                      r.subCategory.labelAr,
                      if (r.plotNumber != null && r.plotNumber!.isNotEmpty)
                        'قطعة: ${r.plotNumber}',
                      if (r.blockSquare != null && r.blockSquare!.isNotEmpty)
                        'مربع: ${r.blockSquare}',
                      if (r.areaText != null && r.areaText!.isNotEmpty)
                        'مساحة: ${r.areaText}',
                      if (r.registrationRef != null &&
                          r.registrationRef!.isNotEmpty)
                        'تسجيل: ${r.registrationRef}',
                    ].join(' — ');
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(AppIcons.homeWorkOutlined),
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
