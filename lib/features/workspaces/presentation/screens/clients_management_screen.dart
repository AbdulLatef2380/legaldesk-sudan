import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../../clients/data/client_repository.dart';
import '../../../court_registry/presentation/dialogs.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../clients/data/client_profile_repository.dart';
import '../../../clients/domain/client_profile_models.dart';
import '../vault_home_screen.dart';

class ClientsManagementScreen extends StatefulWidget {
  const ClientsManagementScreen({super.key, required this.open, this.createOnOpen = false});
  final OpenVault open;

  /// يفتح نموذج الإضافة فور عرض الشاشة.
  final bool createOnOpen;

  @override
  State<ClientsManagementScreen> createState() =>
      _ClientsManagementScreenState();
}

class _ClientsManagementScreenState extends State<ClientsManagementScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.createOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCreateDialog();
      });
    }
  }

  late final PermissionGuard _guard = widget.open.guard;
  late final ClientProfileRepository _repo =
      ClientProfileRepository(widget.open.db, _guard);

  ClientEntityKind? _filter;
  late Future<List<ClientExtendedProfile>> _future = _repo.listProfiles();

  void _reload() {
    setState(() {
      _future = _repo.listProfiles(kindFilter: _filter);
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openConflictCheckDialog() async {
    final queryCtrl = TextEditingController();
    final decisionCtrl = TextEditingController();
    ConflictCheckReport? report;

    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('فحص تعارض المصالح (Conflict Check)'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(spacing: 12, 
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: queryCtrl,
                    decoration: const InputDecoration(
                      labelText: 'الاسم / رقم الهوية / الهاتف / البريد',
                    ),
                  ),
                  TextField(
                    controller: decisionCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة / قرار الفحص (اختياري)',
                    ),
                  ),
                  if (report != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      report!.hasPotentialConflict
                          ? 'تنبيه: وُجدت ${report!.matches.length} مطابقة محتملة (سُجلت في سجل التدقيق).'
                          : 'لم تُرصد مطابقات تعارض محتملة (سُجلت النتيجة في سجل التدقيق).',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final m in report!.matches)
                      ListTile(
                        dense: true,
                        title: Text(m.displayName),
                        subtitle: Text(
                          '${m.sourceType == 'client' ? 'عميل' : 'طرف في قضية'} — ${m.roleOrContext}'
                          '${m.relatedCaseSubject != null ? ' (${m.relatedCaseSubject})' : ''}',
                        ),
                      ),
                  ],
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
                  final res = await _repo.runConflictCheck(
                    query: queryCtrl.text,
                    decisionNote: decisionCtrl.text,
                  );
                  setInner(() => report = res);
                } on AppError catch (e) {
                  _showMsg(e.messageAr);
                }
              },
              child: const Text('تشغيل الفحص وتوثيقه'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCreateDialog() async {
    var kind = _filter ?? ClientEntityKind.individual;
    final nameCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final altCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('إضافة ملف عميل'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<ClientEntityKind>(icon: const Icon(AppIcons.expandMore), 
                  value: kind,
                  decoration: const InputDecoration(labelText: 'نوع العميل'),
                  items: [
                    for (final k in ClientEntityKind.values)
                      DropdownMenuItem(value: k, child: Text(k.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => kind = v);
                  },
                ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                ),
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهوية / الرقم الوطني (اختياري)',
                  ),
                ),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'رقم الهاتف'),
                ),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'البريد الإلكتروني'),
                ),
                TextField(
                  controller: altCtrl,
                  decoration: const InputDecoration(
                    labelText: 'بيانات اتصال بديلة (اختياري)',
                  ),
                ),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                ),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'ملاحظات أولية'),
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
      await _repo.createFullProfile(
        kind: kind,
        fullName: nameCtrl.text,
        nationalId: idCtrl.text,
        phone: phoneCtrl.text,
        address: addressCtrl.text,
        email: emailCtrl.text,
        altContact: altCtrl.text,
        generalNotes: notesCtrl.text,
      );
      _reload();
      _showMsg('تم إنشاء ملف العميل بنجاح.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  ClientRepository get _clients => ClientRepository(widget.open.db, _guard);

  Future<void> _editClient(ClientExtendedProfile p) async {
    final v = await askForm(context, 'تعديل العميل', const {
      'name': 'الاسم *',
      'id': 'رقم الهوية',
      'phone': 'الهاتف',
      'address': 'العنوان',
    }, initial: {
      'name': p.fullName,
      'id': p.nationalId ?? '',
      'phone': p.phone ?? '',
      'address': p.address ?? '',
    });
    if (v == null || !mounted) return;
    await guarded(
        context,
        () => _clients.updateContact(p.clientId,
            fullName: v['name']!,
            identityRef: v['id'],
            phone: v['phone'],
            address: v['address']));
    if (mounted) _reload();
  }

  Future<void> _openProfileDialog(ClientExtendedProfile p) async {
    final interactionCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${p.fullName} (${p.kind.labelAr})'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (p.nationalId != null && p.nationalId!.isNotEmpty)
                Text('الهوية: ${p.nationalId}'),
              if (p.phone != null && p.phone!.isNotEmpty)
                Text('الهاتف: ${p.phone}'),
              if (p.email != null && p.email!.isNotEmpty)
                Text('البريد: ${p.email}'),
              if (p.altContact != null && p.altContact!.isNotEmpty)
                Text('اتصال بديل: ${p.altContact}'),
              if (p.address != null && p.address!.isNotEmpty)
                Text('العنوان: ${p.address}'),
              Text(
                'المستندات الشخصية: ${p.personalDocCount} | التوكيلات: ${p.powerOfAttorneyCount}',
              ),
              if (p.generalNotes != null && p.generalNotes!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('ملاحظات: ${p.generalNotes}'),
              ],
              const SizedBox(height: 12),
              const Text(
                'سجل التعاملات والمراسلات',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              if (p.interactions.isEmpty)
                const Text('لا توجد تعاملات مسجلة بعد.')
              else
                for (final it in p.interactions)
                  Text('• ${it.summary} (${it.timestampIso})'),
              TextField(
                controller: interactionCtrl,
                decoration: const InputDecoration(
                  labelText: 'إضافة مراسلة / تعامل جديد',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('إغلاق'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              _editClient(p);
            },
            child: const Text('تعديل'),
          ),
          if (p.status != 'archived')
            TextButton(
              onPressed: () async {
                Navigator.pop(d);
                await guarded(context, () => _clients.archive(p.clientId));
                if (mounted) _reload();
              },
              child: const Text('أرشفة'),
            ),
          FilledButton(
            onPressed: () async {
              if (interactionCtrl.text.trim().isEmpty) return;
              try {
                await _repo.addInteraction(
                  clientId: p.clientId,
                  summary: interactionCtrl.text,
                );
                if (context.mounted) Navigator.pop(d);
                _reload();
              } on AppError catch (e) {
                _showMsg(e.messageAr);
              }
            },
            child: const Text('حفظ التعامل'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PaneAppBar(
        title: const Text('إدارة العملاء'),
        actions: [
          IconButton(
            tooltip: 'فحص تعارض المصالح',
            icon: const Icon(AppIcons.factCheckOutlined),
            onPressed: _openConflictCheckDialog,
          ),
        ],
      ),
      floatingActionButton: ShellScope.createProvided(context)
          ? null
          : FloatingActionButton.extended(
        onPressed: _openCreateDialog,
        icon: const Icon(AppIcons.personAddAlt1),
        label: const Text('عميل جديد'),
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('الكل'),
                  selected: _filter == null,
                  onSelected: (_) {
                    _filter = null;
                    _reload();
                  },
                ),
                const SizedBox(width: 8),
                for (final k in ClientEntityKind.values) ...[
                  FilterChip(
                    label: Text(k.labelAr),
                    selected: _filter == k,
                    onSelected: (_) {
                      _filter = k;
                      _reload();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<ClientExtendedProfile>>(
              future: _future,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data ?? const <ClientExtendedProfile>[];
                if (items.isEmpty) {
                  return const EmptyState(art: Art.people, area: Area.work, title: 'لا يوجد عملاء بعد.', hint: 'أضف أول عميل من زر «إنشاء».');
                }
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final p = items[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: Icon(
                          p.kind == ClientEntityKind.individual
                              ? AppIcons.personOutline
                              : AppIcons.businessOutlined,
                        ),
                        title: Text(p.fullName),
                        subtitle: Text(
                          '${p.kind.labelAr}'
                          '${p.status == 'archived' ? ' — مؤرشف' : ''}'
                          '${p.phone != null && p.phone!.isNotEmpty ? ' — ${p.phone}' : ''}'
                          '${p.email != null && p.email!.isNotEmpty ? ' — ${p.email}' : ''}',
                        ),
                        onTap: () => _openProfileDialog(p),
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
