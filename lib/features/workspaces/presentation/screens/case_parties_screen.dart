import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../hearings/data/case_parties_repository.dart';
import '../../../hearings/domain/party_roles.dart';
import '../vault_home_screen.dart';

class CasePartiesScreen extends StatefulWidget {
  const CasePartiesScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<CasePartiesScreen> createState() => _CasePartiesScreenState();
}

class _CasePartiesScreenState extends State<CasePartiesScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final CasePartiesRepository _repo =
      CasePartiesRepository(widget.open.db, _guard);

  String? _selectedCaseId;
  String _selectedDomain = 'civil';
  late Future<List<Map<String, Object?>>> _casesFuture =
      _repo.listCasesSummary();
  Future<List<CasePartyRecordView>>? _partiesFuture;

  void _selectCase(String caseId, String domainCode) {
    setState(() {
      _selectedCaseId = caseId;
      _selectedDomain = domainCode;
      _partiesFuture = _repo.listPartiesForCase(caseId);
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openAddPartyDialog() async {
    final cid = _selectedCaseId;
    if (cid == null) return;
    final options = PartyRoleCatalog.rolesForDomain(_selectedDomain);
    var selectedRole = options.first.role;
    final nameCtrl = TextEditingController();
    var kind = 'individual';

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('إضافة طرف إلى الدعوى'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<CasePartyRole>(icon: const Icon(AppIcons.expandMore), 
                  value: selectedRole,
                  decoration: const InputDecoration(
                    labelText: 'الصفة القانونية (حسب نوع الدعوى)',
                  ),
                  items: [
                    for (final o in options)
                      DropdownMenuItem(
                        value: o.role,
                        child: Text(o.displayLabelAr),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => selectedRole = v);
                  },
                ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الطرف'),
                ),
                DropdownButtonFormField<String>(icon: const Icon(AppIcons.expandMore), 
                  value: kind,
                  decoration: const InputDecoration(labelText: 'نوع الكيان'),
                  items: const [
                    DropdownMenuItem(value: 'individual', child: Text('فرد')),
                    DropdownMenuItem(value: 'company', child: Text('شركة')),
                    DropdownMenuItem(
                      value: 'government_entity',
                      child: Text('جهة عامة/اعتبارية'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => kind = v);
                  },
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
              child: const Text('حفظ الطرف'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    try {
      await _repo.addPartyToCase(
        caseId: cid,
        displayName: nameCtrl.text,
        role: selectedRole,
        personOrOrg: kind,
      );
      _selectCase(cid, _selectedDomain);
      _showMsg('تمت إضافة الطرف.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('أطراف القضية')),
      floatingActionButton: _selectedCaseId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _openAddPartyDialog,
              icon: const Icon(AppIcons.personAddOutlined),
              label: const Text('إضافة طرف'),
            ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _casesFuture,
        builder: (_, snap) {
          final cases = snap.data ?? const <Map<String, Object?>>[];
          if (cases.isEmpty) {
            return const Center(
              child: Text('أنشئ دعوى قضائية أولاً لإدارة أطرافها.'),
            );
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: DropdownButtonFormField<String>(icon: const Icon(AppIcons.expandMore), 
                  value: _selectedCaseId,
                  decoration: const InputDecoration(
                    labelText: 'اختر الدعوى (تتغير المسميات تلقائياً حسب نوعها)',
                  ),
                  items: [
                    for (final c in cases)
                      DropdownMenuItem(
                        value: c['case_id']! as String,
                        child: Text(
                          '${(c['subject'] as String?) ?? ''} (${(c['domain_code'] as String?) ?? 'other'})',
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    final row = cases.firstWhere((c) => c['case_id'] == v);
                    _selectCase(
                      v,
                      (row['domain_code'] as String?) ?? 'other',
                    );
                  },
                ),
              ),
              Expanded(
                child: _partiesFuture == null
                    ? const Center(child: Text('اختر دعوى لعرض أطرافها.'))
                    : FutureBuilder<List<CasePartyRecordView>>(
                        future: _partiesFuture,
                        builder: (_, pSnap) {
                          final list =
                              pSnap.data ?? const <CasePartyRecordView>[];
                          if (list.isEmpty) {
                            return const EmptyState(art: Art.people, area: Area.work, title: 'لا يوجد أطراف مسجلون لهذه الدعوى بعد.');
                          }
                          return ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final p = list[i];
                              return Card(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                child: ListTile(
                                  leading: const Icon(AppIcons.badgeOutlined),
                                  title: Text(p.displayName),
                                  subtitle: Text(p.localizedRoleLabel),
                                ),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
