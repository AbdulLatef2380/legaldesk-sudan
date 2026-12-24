import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../court_cases/courts_jurisdiction/data/courts_jurisdiction_repository.dart';
import '../../../court_cases/courts_jurisdiction/domain/court_jurisdiction_models.dart';
import '../vault_home_screen.dart';

class CourtsJurisdictionScreen extends StatefulWidget {
  const CourtsJurisdictionScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<CourtsJurisdictionScreen> createState() =>
      _CourtsJurisdictionScreenState();
}

class _CourtsJurisdictionScreenState extends State<CourtsJurisdictionScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final CourtsJurisdictionRepository _repo =
      CourtsJurisdictionRepository(widget.open.db, _guard);

  late Future<List<CourtEntry>> _courtsFuture = _repo.listCourts(includeArchived: true);

  void _reload() {
    setState(() {
      _courtsFuture = _repo.listCourts(includeArchived: true);
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openCreateCourtDialog() async {
    final nameCtrl = TextEditingController();
    final levelCtrl = TextEditingController();
    final typeCtrl = TextEditingController();
    final stateCtrl = TextEditingController();
    final localityCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('إضافة محكمة (حسب الهيكل المعتمد)'),
        content: SingleChildScrollView(
          child: Column(spacing: 12, 
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'اسم المحكمة'),
              ),
              TextField(
                controller: levelCtrl,
                decoration: const InputDecoration(labelText: 'درجة المحكمة'),
              ),
              TextField(
                controller: typeCtrl,
                decoration: const InputDecoration(labelText: 'نوع المحكمة'),
              ),
              TextField(
                controller: stateCtrl,
                decoration: const InputDecoration(labelText: 'الولاية (اختياري)'),
              ),
              TextField(
                controller: localityCtrl,
                decoration: const InputDecoration(labelText: 'المحلية (اختياري)'),
              ),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'مصدر/ملاحظة مرجعية (اختياري)',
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
    );

    if (ok != true) return;
    try {
      await _repo.createCourt(
        name: nameCtrl.text,
        level: levelCtrl.text,
        courtType: typeCtrl.text,
        stateName: stateCtrl.text,
        localityName: localityCtrl.text,
        sourceNote: noteCtrl.text,
      );
      _reload();
      _showMsg('تمت إضافة المحكمة إلى الدليل المحلي.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('أنواع المحاكم والاختصاص')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateCourtDialog,
        icon: const Icon(AppIcons.add),
        label: const Text('إضافة محكمة'),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text(
              'لا يتم تثبيت أسماء المحاكم داخل الكود بصورة جامدة؛ يمكنك إدارة المحاكم ودرجاتها وبيانات الاختصاص النوعي والمكاني والقيمي والدائرة والقاضي وفق الهيكل الذي تعتمده مؤسستك.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<CourtEntry>>(
              future: _courtsFuture,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data ?? const <CourtEntry>[];
                if (items.isEmpty) {
                  return const Center(
                    child: Text('دليل المحاكم فارغ حالياً. أضف المحاكم التي يعتمدها مكتبك أو مؤسستك.'),
                  );
                }
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final c = items[i];
                    final details = <String>[
                      'الدرجة: ${c.level}',
                      'النوع: ${c.courtType}',
                      if (c.stateName != null && c.stateName!.isNotEmpty)
                        'الولاية: ${c.stateName}',
                      if (c.localityName != null && c.localityName!.isNotEmpty)
                        'المحلية: ${c.localityName}',
                    ].join(' — ');
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(AppIcons.folderOpen),
                        title: Text(c.name),
                        subtitle: Text(details),
                        trailing: Switch(
                          value: c.active,
                          onChanged: (v) async {
                            try {
                              await _repo.setCourtActive(c.courtId, active: v);
                              _reload();
                            } on AppError catch (e) {
                              _showMsg(e.messageAr);
                            }
                          },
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
