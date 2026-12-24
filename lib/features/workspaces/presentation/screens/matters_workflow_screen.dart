import 'package:legaldesk/core/design/tokens.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../../legal_matters/application/create_matter.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../legal_matters/data/matter_case_workflow_repository.dart';
import '../../../legal_matters/data/matter_repository.dart';
import '../vault_home_screen.dart';

class MattersWorkflowScreen extends StatefulWidget {
  const MattersWorkflowScreen({super.key, required this.open, this.createOnOpen = false});
  final OpenVault open;

  /// يفتح نموذج الإضافة فور عرض الشاشة.
  final bool createOnOpen;

  @override
  State<MattersWorkflowScreen> createState() => _MattersWorkflowScreenState();
}

class _MattersWorkflowScreenState extends State<MattersWorkflowScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final MatterRepository _matterRepo =
      MatterRepository(widget.open.db, _guard);
  late final MatterCaseWorkflowRepository _workflowRepo =
      MatterCaseWorkflowRepository(widget.open.db, _guard);

  static const _pageSize = 50;
  int _limit = _pageSize;
  bool? _onlyPreLitigation;
  late Future<List<MatterCaseSummary>> _future =
      _workflowRepo.listMattersWithStatus(limit: _limit);

  Map<int, String> _responsible = {};

  @override
  void initState() {
    super.initState();
    if (widget.createOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCreateMatterDialog();
      });
    }
    _loadResponsible();
  }

  Future<void> _loadResponsible() async {
    final names = await _matterRepo.responsibleNames();
    if (mounted) setState(() => _responsible = names);
  }

  Future<String?> _pickUser() async {
    final users = await _matterRepo.assignableUsers();
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(title: const Text('المحامي المسؤول'), children: [
        for (final u in users)
          SimpleDialogOption(
              onPressed: () => Navigator.pop(d, u.id), child: Text(u.name)),
      ]),
    );
  }

  Future<void> _assign(int matterId) async {
    final userId = await _pickUser();
    if (userId == null) return;
    try {
      await _matterRepo.setResponsible(matterId, userId);
      await _loadResponsible();
    } catch (_) {
      _showMsg('تعذر إسناد المسؤول.');
    }
  }

  void _reload() {
    setState(() {
      _future = _workflowRepo.listMattersWithStatus(
        onlyPreLitigation: _onlyPreLitigation,
        limit: _limit,
      );
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openCreateMatterDialog() async {
    final titleCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    var domain = 'real_estate';

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('فتح ملف قانوني داخلي (Matter)'),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'لا يتطلب رقم دعوى أو محكمة؛ يمكن فتحه قبل رفع أي إجراء قضائي.',
                  style: TextStyle(fontSize: 12),
                ),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'عنوان الملف الداخلي'),
                ),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'ملخص المشكلة (اختياري)'),
                ),
                DropdownButtonFormField<String>(icon: const Icon(AppIcons.expandMore), 
                  value: domain,
                  decoration: const InputDecoration(labelText: 'المجال'),
                  items: const [
                    DropdownMenuItem(value: 'civil', child: Text('مدني')),
                    DropdownMenuItem(value: 'criminal', child: Text('جنائي')),
                    DropdownMenuItem(value: 'personal_status', child: Text('أحوال شخصية')),
                    DropdownMenuItem(value: 'real_estate', child: Text('عقاري وسكني')),
                    DropdownMenuItem(value: 'administrative', child: Text('إداري وحكومي')),
                    DropdownMenuItem(value: 'other', child: Text('أخرى')),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => domain = v);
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
              child: const Text('حفظ الملف الداخلي'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    try {
      // إغلاق قائمة المحامين يترك الملف دون مسؤول.
      final responsible = await _pickUser();
      await CreateMatter(widget.open.db, _matterRepo)(
        title: titleCtrl.text,
        domainCode: domain,
        subject: subjectCtrl.text,
        responsibleUserId: responsible,
      );
      await _loadResponsible();
      _reload();
      _showMsg('تم فتح الملف القانوني الداخلي.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  /// اختيار مستخدم ثم منحه الاطلاع على الملف أو سحبه منه.
  Future<void> _access(int matterId) async {
    final users = await _matterRepo.assignableUsers();
    final granted = await _matterRepo.accessUsers(matterId);
    if (!mounted) return;
    final id = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        title: const Text('تفويض الاطلاع (اضغط للمنح أو السحب)'),
        children: [
          for (final u in users)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, u.id),
              child: Row(
                children: [
                  Expanded(child: Text(u.name)),
                  if (granted.contains(u.id))
                    const Icon(AppIcons.check, size: AppIconSize.md, semanticLabel: 'مفوَّض'),
                ],
              ),
            ),
        ],
      ),
    );
    if (id == null) return;
    try {
      await _matterRepo.setAccess(matterId, id, !granted.contains(id));
      _showMsg(granted.contains(id) ? 'سُحب التفويض.' : 'مُنح الاطلاع.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  Future<void> _openCreateCourtCaseDialog(MatterCaseSummary summary) async {
    final subjectCtrl = TextEditingController(text: summary.matter.title);
    final caseNoCtrl = TextEditingController();
    final dateCtrl = TextEditingController(
      text: DateTime.now().toUtc().toIso8601String(),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('إنشاء دعوى قضائية لملف: ${summary.matter.title}'),
        content: SingleChildScrollView(
          child: Column(spacing: 12, 
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: subjectCtrl,
                decoration: const InputDecoration(labelText: 'موضوع الدعوى القضائية'),
              ),
              TextField(
                controller: caseNoCtrl,
                decoration: const InputDecoration(labelText: 'رقم القيد الرسمي'),
              ),
              TextField(
                controller: dateCtrl,
                decoration: const InputDecoration(labelText: 'تاريخ القيد (ISO UTC)'),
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
            child: const Text('إنشاء الدعوى وربطها'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    try {
      await _workflowRepo.openCourtCaseFromMatter(
        matterId: summary.matter.id,
        subject: subjectCtrl.text,
        externalCaseNumber: caseNoCtrl.text,
        filingDateIso: dateCtrl.text,
      );
      _reload();
      _showMsg('تم إنشاء الدعوى القضائية وربطها بالملف القانوني.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  Future<void> _closeMatter(MatterCaseSummary summary) async {
    final reason = await askDialog(context, 'سبب إغلاق الملف');
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await _matterRepo.closeMatter(summary.matter.id, reason: reason.trim());
      _reload();
      _showMsg('أُغلق الملف القانوني.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PaneAppBar(title: const Text('الملفات القانونية والدعاوى')),
      floatingActionButton: ShellScope.createProvided(context)
          ? null
          : FloatingActionButton.extended(
        onPressed: _openCreateMatterDialog,
        icon: const Icon(AppIcons.createNewFolderOutlined),
        label: const Text('ملف قانوني داخلي'),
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
                  selected: _onlyPreLitigation == null,
                  onSelected: (_) {
                    _onlyPreLitigation = null;
                    _reload();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('قبل التقاضي (بدون دعوى)'),
                  selected: _onlyPreLitigation == true,
                  onSelected: (_) {
                    _onlyPreLitigation = true;
                    _reload();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('مرتبطة بدعاوى قضائية'),
                  selected: _onlyPreLitigation == false,
                  onSelected: (_) {
                    _onlyPreLitigation = false;
                    _reload();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<MatterCaseSummary>>(
              future: _future,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data ?? const <MatterCaseSummary>[];
                if (items.isEmpty) {
                  return const EmptyState(art: Art.caseFile, area: Area.work, title: 'لا توجد ملفات قانونية مطابقة بعد.', hint: 'أنشئ ملفاً من زر «ملف قانوني داخلي»، أو غيّر التصفية.');
                }
                return ListView.builder(
                  itemCount: items.length + (items.length >= _limit ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == items.length) {
                      return TextButton(
                        onPressed: () {
                          _limit += _pageSize;
                          _reload();
                        },
                        child: const Text('عرض المزيد'),
                      );
                    }
                    final s = items[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: Icon(
                          s.isPreLitigation
                              ? AppIcons.folderOpenOutlined
                              : AppIcons.accountBalanceOutlined,
                        ),
                        title: Text(s.matter.title),
                        onTap: () => _assign(s.matter.id),
                        subtitle: Text(
                          '${s.isPreLitigation ? 'ملف داخلي (قبل التقاضي) — لم تُرفع دعوى بعد' : 'مرتبط بعدد ${s.linkedCasesCount} دعوى قضائية رسمية'}\n'
                          'المسؤول: ${_responsible[s.matter.id] ?? 'غير محدد (اضغط للإسناد)'}',
                        ),
                        trailing: s.matter.status == 'closed'
                            ? const Text('مغلق')
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    onPressed: () => _openCreateCourtCaseDialog(s),
                                    child: const Text('فتح دعوى'),
                                  ),
                                  IconButton(
                                    tooltip: 'تفويض الاطلاع',
                                    icon: const Icon(AppIcons.personOutline),
                                    onPressed: () => _access(s.matter.id),
                                  ),
                                  IconButton(
                                    tooltip: 'إغلاق الملف',
                                    icon: const Icon(AppIcons.taskAlt),
                                    onPressed: () => _closeMatter(s),
                                  ),
                                ],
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
