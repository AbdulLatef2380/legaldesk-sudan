import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../templates/data/template_repository.dart';
import '../../../document_editor/domain/document_ast.dart';
import '../../../templates/domain/legal_draft_templates.dart';
import '../../../templates/presentation/ready_templates_tab.dart';
import '../vault_home_screen.dart';
import '../../../../core/widgets/pane_app_bar.dart';

class LegalDraftsEditorScreen extends StatefulWidget {
  const LegalDraftsEditorScreen({
    super.key,
    required this.open,
    this.canDraft = true,
    this.onOpenTemplate,
  });
  final OpenVault open;

  /// عند false تُعرض النماذج الجاهزة فقط.
  final bool canDraft;
  final void Function(String title, DocumentAst ast)? onOpenTemplate;

  @override
  State<LegalDraftsEditorScreen> createState() =>
      _LegalDraftsEditorScreenState();
}

class _LegalDraftsEditorScreenState extends State<LegalDraftsEditorScreen> {
  late final TemplateRepository _repo = TemplateRepository(widget.open.db, widget.open.guard);
  LegalDraftType _selectedType = LegalDraftType.statementOfClaim;

  final _titleCtrl = TextEditingController();
  final _recipientCtrl = TextEditingController();
  final _party1Ctrl = TextEditingController();
  final _party2Ctrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _factsCtrl = TextEditingController();
  final _requestsCtrl = TextEditingController();
  final _authorCtrl = TextEditingController();

  late Future<List<TemplateRecord>> _savedFuture = _repo.list();

  @override
  void initState() {
    super.initState();
    _loadStarter(_selectedType);
  }

  void _loadStarter(LegalDraftType type) {
    setState(() {
      _selectedType = type;
      _titleCtrl.text = '${type.labelAr} — مسودة جديدة';
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _saveDraft() async {
    final starter = LegalDraftCatalog.buildStarterDraft(_selectedType);
    final filled = starter.fill({
      'recipient_or_court': _recipientCtrl.text.trim(),
      'draft_date': DateTime.now().toUtc().toIso8601String().split('T').first,
      'party_first': _party1Ctrl.text.trim(),
      'party_second': _party2Ctrl.text.trim(),
      'case_or_matter_ref': _refCtrl.text.trim(),
      'facts_summary': _factsCtrl.text.trim(),
      'closing_requests': _requestsCtrl.text.trim(),
      'author_name': _authorCtrl.text.trim(),
      'legal_ground_1': 'يُضاف السند القانوني بعد مراجعة محامٍ سوداني مختص.',
      'supporting_document_1': 'يُرفق المستند المؤيد.',
    });

    try {
      await _repo.saveTemplate(
        title: _titleCtrl.text,
        category: _selectedType.code,
        ast: filled,
        disclaimer: LegalDraftCatalog.starterDisclaimerAr,
        reviewStatus: 'not_reviewed',
      );
      setState(() {
        _savedFuture = _repo.list();
      });
      _showMsg('تم حفظ المسودة الأولية (بحالة: غير مراجعة).');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: widget.canDraft ? 3 : 1,
      child: Scaffold(
        appBar: PaneAppBar(
          title: const Text('القوالب'),
          bottom: widget.canDraft
              ? const TabBar(
                  isScrollable: true,
                  tabs: [
                    Tab(text: 'نماذج جاهزة'),
                    Tab(text: 'تحرير مسودة'),
                    Tab(text: 'المسودات المحفوظة'),
                  ],
                )
              : null,
        ),
        body: TabBarView(
          children: [
            ReadyTemplatesTab(onOpen: widget.onOpenTemplate),
            if (widget.canDraft) SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(spacing: 12, 
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    LegalDraftCatalog.starterDisclaimerAr,
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<LegalDraftType>(icon: const Icon(AppIcons.expandMore), 
                    value: _selectedType,
                    decoration: const InputDecoration(labelText: 'نوع المحرر'),
                    items: [
                      for (final t in LegalDraftType.values)
                        DropdownMenuItem(value: t, child: Text(t.labelAr)),
                    ],
                    onChanged: (v) {
                      if (v != null) _loadStarter(v);
                    },
                  ),
                  TextField(
                    controller: _titleCtrl,
                    decoration: const InputDecoration(labelText: 'عنوان المسودة'),
                  ),
                  TextField(
                    controller: _recipientCtrl,
                    decoration: const InputDecoration(
                      labelText: 'المحكمة / الجهة المستلمة',
                    ),
                  ),
                  TextField(
                    controller: _party1Ctrl,
                    decoration: const InputDecoration(labelText: 'الطرف الأول'),
                  ),
                  TextField(
                    controller: _party2Ctrl,
                    decoration: const InputDecoration(labelText: 'الطرف الثاني'),
                  ),
                  TextField(
                    controller: _refCtrl,
                    decoration: const InputDecoration(
                      labelText: 'مرجع الملف أو رقم الدعوى (اختياري)',
                    ),
                  ),
                  TextField(
                    controller: _factsCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'ملخص الوقائع / الموضوع',
                    ),
                  ),
                  TextField(
                    controller: _requestsCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'الطلبات / البنود الختامية',
                    ),
                  ),
                  TextField(
                    controller: _authorCtrl,
                    decoration: const InputDecoration(
                      labelText: 'مقدم المحرر / المحامي',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _saveDraft,
                    icon: const Icon(AppIcons.saveOutlined),
                    label: const Text('حفظ كمسودة أولية'),
                  ),
                ],
              ),
            ),
            if (widget.canDraft) FutureBuilder<List<TemplateRecord>>(
              future: _savedFuture,
              builder: (_, snap) {
                final list = snap.data ?? const <TemplateRecord>[];
                if (list.isEmpty) {
                  return const EmptyState(art: Art.document, area: Area.docs, title: 'لا توجد مسودات محفوظة بعد.');
                }
                return ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final t = list[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(AppIcons.descriptionOutlined),
                        title: Text(t.title),
                        subtitle: Text(
                          'التصنيف: ${t.category} | الحالة: ${t.reviewStatus}\n${t.disclaimer}',
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
