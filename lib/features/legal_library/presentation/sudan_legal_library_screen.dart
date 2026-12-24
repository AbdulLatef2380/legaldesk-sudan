import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'library_tools_screen.dart';
import 'library_files_tab.dart';
import '../data/library_files_repository.dart';
import 'package:flutter/material.dart';
import '../../document_editor/domain/document_ast.dart';
import '../../government_services/data/government_procedures_repository.dart';
import '../data/lessons_glossary_repository.dart';
import '../data/sudan_laws_repository.dart';
import '../../government_services/domain/government_procedures_models.dart';
import '../domain/legal_glossary_catalog.dart';
import '../domain/lessons_glossary_models.dart';
import '../domain/sudan_laws_models.dart';
import '../../templates/domain/sudan_legal_templates_catalog.dart';
import '../../government_services/presentation/procedure_detail_screen.dart';
import '../domain/legal_lessons_outline.dart';

/// واجهة المكتبة القانونية والحكومية السودانية المستقلة (5 تبويبات):
/// 1) القوانين السودانية
/// 2) المعاملات الحكومية
/// 3) نماذج قانونية جاهزة
/// 4) الدروس والإجراءات والأدلة
/// 5) القاموس القانوني
class SudanLegalLibraryScreen extends StatefulWidget {
  const SudanLegalLibraryScreen({
    super.key,
    required this.lawsRepository,
    required this.proceduresRepository,
    required this.lessonsGlossaryRepository,
    this.initialArabic = true,
    this.canSeedCatalog = false,
    this.onOpenTemplate,
    this.filesRepository,
  });

  final LibraryFilesRepository? filesRepository;

  final SudanLawsRepository lawsRepository;
  final GovernmentProceduresRepository proceduresRepository;
  final LessonsGlossaryRepository lessonsGlossaryRepository;
  final bool initialArabic;
  final bool canSeedCatalog;
  final void Function(String title, DocumentAst ast)? onOpenTemplate;

  @override
  State<SudanLegalLibraryScreen> createState() =>
      _SudanLegalLibraryScreenState();
}

class _SudanLegalLibraryScreenState extends State<SudanLegalLibraryScreen> {
  late bool _isArabic = widget.initialArabic;
  String _search = '';
  bool _loading = true;
  bool _seeding = false;

  List<Map<String, Object?>> _instruments = const [];
  List<GovernmentProcedureRecord> _procedures = const [];
  List<KnowledgeEntryRecord> _lessonsAndGuides = const [];
  List<KnowledgeEntryRecord> _glossaryEntries = const [];

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    try {
      final q = _search.trim().isEmpty ? null : _search.trim();
      final instruments = await widget.lawsRepository.listInstruments();
      final procedures =
          await widget.proceduresRepository.searchProcedures(queryText: q);
      final lessons = await widget.lessonsGlossaryRepository.searchEntries(
        kind: KnowledgeEntryKind.lesson,
        queryText: q,
      );
      final guides = await widget.lessonsGlossaryRepository.searchEntries(
        kind: KnowledgeEntryKind.procedureGuide,
        queryText: q,
      );
      final glossary = await widget.lessonsGlossaryRepository.searchEntries(
        kind: KnowledgeEntryKind.glossary,
        queryText: q,
      );

      if (!mounted) return;
      setState(() {
        _instruments = instruments;
        _procedures = procedures;
        _lessonsAndGuides = [...lessons, ...guides];
        _glossaryEntries = glossary;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _seedDefaults() async {
    setState(() => _seeding = true);
    try {
      await widget.lawsRepository.seedCoreLawsCatalog();
      await widget.lessonsGlossaryRepository.seedCoreGlossary();
      await _loadAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'تمت تهيئة فهرس التشريعات والقاموس التمهيدي (غير معتمد رسمياً).',
              'Seeded starter laws index and glossary (unverified).',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: DefaultTabController(
        length: widget.filesRepository == null ? 5 : 6,
        child: Scaffold(
          appBar: PaneAppBar(
            title: Text(
              _t(
                'المكتبة القانونية والحكومية السودانية',
                'Sudanese Legal & Government Library',
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'المواد والمعاملات',
                icon: const Icon(AppIcons.editNote),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => LibraryToolsScreen(
                    laws: widget.lawsRepository,
                    procedures: widget.proceduresRepository,
                  ),
                )),
              ),
              if (widget.canSeedCatalog)
                TextButton.icon(
                  onPressed: _seeding ? null : _seedDefaults,
                  icon: const Icon(AppIcons.playlistAddOutlined, size: 18),
                  label: Text(_t('تهيئة الفهرس', 'Seed Index')),
                ),
              TextButton.icon(
                onPressed: () => setState(() => _isArabic = !_isArabic),
                icon: const Icon(AppIcons.language, size: 18),
                label: Text(_isArabic ? 'EN' : 'عربي'),
              ),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabs: [
                Tab(text: _t('القوانين السودانية', 'Sudanese Laws')),
                Tab(text: _t('المعاملات الحكومية', 'Gov Procedures')),
                Tab(text: _t('نماذج قانونية', 'Legal Templates')),
                Tab(text: _t('الدروس والأدلة', 'Lessons & Guides')),
                Tab(text: _t('القاموس القانوني', 'Legal Glossary')),
                if (widget.filesRepository != null)
                  Tab(text: _t('ملفات للدراسة', 'Study Files')),
              ],
            ),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(AppIcons.search),
                    hintText: _t(
                      'ابحث في المكتبة المعرفية المستقلة...',
                      'Search independent knowledge library...',
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) {
                    _search = v;
                    _loadAll();
                  },
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(
                        children: [
                          _buildLawsTab(),
                          _buildProceduresTab(),
                          _buildTemplatesTab(),
                          _buildLessonsTab(),
                          _buildGlossaryTab(),
                          if (widget.filesRepository != null)
                            LibraryFilesTab(
                              repository: widget.filesRepository!,
                              query: _search,
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLawsTab() {
    final q = _search.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _instruments
        : _instruments.where((row) {
            final t = '${row['official_title'] ?? ''} ${row['status_note'] ?? ''}';
            return t.toLowerCase().contains(q);
          }).toList();

    if (filtered.isEmpty) {
      return _empty(
        _t(
          'لا توجد تشريعات مدرجة بعد. يمكنك تهيئة الفهرس التمهيدي لإضافة القوانين السبعة الأساسية دون اختلاق نصوص مواد.',
          'No laws indexed yet. Seed the starter catalog without fabricated article texts.',
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: filtered.length,
      itemBuilder: (_, i) {
        final law = filtered[i];
        final title = (law['official_title'] as String?) ?? '-';
        final year = law['year'];
        final status = LegalReviewStatus.fromCode(law['legal_review_status'] as String?);
        return Card(
          child: ListTile(
            leading: const Icon(AppIcons.balanceOutlined),
            title: Text(year == null || title.contains('$year') ? title : '$title ($year)'),
            subtitle: Text(
              '${law['status_note'] ?? ''}\n'
              '${_t('المصدر:', 'Source:')} ${law['source_title'] ?? '-'}\n'
              '${_t('تاريخ المراجعة:', 'Reviewed:')} '
              '${(law['reviewed_at'] as String?)?.split('T').first ?? _t('لم تُراجع', 'never')}\n'
              '${_t('حالة التحقق:', 'Status:')} ${status.labelAr}',
            ),
            trailing: Icon(
                status == LegalReviewStatus.reviewedBySpecialist
                    ? AppIcons.verifiedOutlined
                    : AppIcons.warningAmberOutlined,
                size: 18),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => LibraryToolsScreen(
                  laws: widget.lawsRepository,
                  procedures: widget.proceduresRepository,
                  instrumentId: law['instrument_id'] as String?,
                ),
              ));
              if (mounted) _loadAll();
            },
          ),
        );
      },
    );
  }

  Widget _buildProceduresTab() {
    if (_procedures.isEmpty) {
      return _empty(
        _t(
          'لا توجد معاملات حكومية مسجلة بعد. أي متطلب أو رسوم غير مؤكدة تُوسم بأنها تحتاج إلى تأكيد.',
          'No government procedures recorded yet. Unverified requirements are flagged as needs confirmation.',
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _procedures.length,
      itemBuilder: (_, i) {
        final p = _procedures[i];
        return Card(
          child: ListTile(
            leading: const Icon(AppIcons.accountBalanceOutlined),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ProcedureDetailScreen(procedure: p),
              ),
            ),
            title: Text(p.procedureName),
            subtitle: Text(
              '${p.competentAuthority} • ${p.verificationStatus.labelAr}\n'
              '${_t('المصدر:', 'Source:')} ${p.sourceTitle ?? _t('غير محدد', 'none')}\n'
              '${_t('تاريخ المراجعة:', 'Reviewed:')} '
              '${p.lastVerifiedAt?.split('T').first ?? _t('لم تُراجع', 'never')}',
            ),
            trailing: Text(
              '${p.requiredDocuments.length} ${_t('مستند', 'docs')}',
              style: const TextStyle(fontSize: 12, color: kHintGrey),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTemplatesTab() {
    final q = _search.trim().toLowerCase();
    final templates = SudanLegalTemplatesCatalog.templates.where((tpl) {
      if (q.isEmpty) return true;
      return tpl.titleAr.toLowerCase().contains(q) ||
          tpl.kind.code.toLowerCase().contains(q);
    }).toList();

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: templates.length,
      itemBuilder: (_, i) {
        final tpl = templates[i];
        return Card(
          child: ListTile(
            leading: const Icon(AppIcons.articleOutlined),
            title: Text(tpl.titleAr),
            subtitle: Text(tpl.disclaimerAr),
            trailing: widget.onOpenTemplate == null
                ? null
                : TextButton.icon(
                    onPressed: () =>
                        widget.onOpenTemplate!(tpl.titleAr, tpl.ast),
                    icon: const Icon(AppIcons.editOutlined, size: 16),
                    label: Text(_t('فتح في المحرر', 'Edit')),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildLessonsTab() {
    final q = _search.trim();
    final outline = LegalLessonsOutline.topics
        .where((t) => q.isEmpty || t.$1.contains(q) || t.$2.contains(q))
        .toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final entry in _lessonsAndGuides)
          Card(
            child: ListTile(
              leading: const Icon(AppIcons.schoolOutlined),
              title: Text(entry.titleOrTerm),
              subtitle: Text(
                  '${entry.bodyOrDefinition}\n${_provenanceLine(entry)}'),
              trailing: Text(
                entry.kind.labelAr,
                style: const TextStyle(fontSize: 11, color: kHintGrey),
              ),
            ),
          ),
        if (outline.isNotEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(LegalLessonsOutline.noteAr,
                style: TextStyle(color: kHintGrey)),
          ),
        for (final t in outline)
          Card(
            child: ListTile(
              leading: const Icon(AppIcons.listAltOutlined),
              title: Text(t.$1),
              subtitle: Text(t.$2),
            ),
          ),
      ],
    );
  }

  Widget _buildGlossaryTab() {
    if (_glossaryEntries.isNotEmpty) {
      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _glossaryEntries.length,
        itemBuilder: (_, i) {
          final term = _glossaryEntries[i];
          return Card(
            child: ListTile(
              leading: const Icon(AppIcons.menuBookOutlined),
              title: Text(term.titleOrTerm),
              subtitle: Text(
                '${term.bodyOrDefinition}'
                '${term.relatedSectionRef == null ? "" : "\n${_t('المرجع:', 'Ref:')} ${_refLabel(term.relatedSectionRef!)}"}\n'
                '${_provenanceLine(term)}',
              ),
            ),
          );
        },
      );
    }

    // عرض تعريفي للقاموس التمهيدي (8 مصطلحات) عند عدم تهيئة الجدول بعد.
    final q = _search.trim().toLowerCase();
    final fallback = CoreGlossaryTerm.catalog.where((e) {
      if (q.isEmpty) return true;
      return e.term.toLowerCase().contains(q) ||
          e.definitionAr.toLowerCase().contains(q);
    }).toList();

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: fallback.length,
      itemBuilder: (_, i) {
        final term = fallback[i];
        return Card(
          child: ListTile(
            leading: const Icon(AppIcons.menuBookOutlined),
            title: Text(term.term),
            subtitle: Text(
              '${term.definitionAr}${term.relatedSectionRef == null ? "" : "\n${_t('المرجع:', 'Ref:')} ${_refLabel(term.relatedSectionRef!)}"}\n'
              '${_t('المصدر: محتوى تمهيدي داخل التطبيق • لم تُراجع', 'Built-in starter content • not reviewed')}',
            ),
          ),
        );
      },
    );
  }

  static String _refLabel(String ref) =>
      const {
        'court_registry': 'سجل المحاكم',
        'court_case_filing': 'رفع الدعوى',
        'evidence_provenance': 'البينات',
        'judgments': 'الأحكام',
        'judgment_appeals': 'استئناف الأحكام',
        'ready_templates_poa': 'نموذج التوكيل',
        'judgment_execution': 'تنفيذ الأحكام',
      }[ref] ??
      ref;

  String _provenanceLine(KnowledgeEntryRecord e) =>
      '${_t('المصدر:', 'Source:')} ${e.sourceTitle ?? _t('غير محدد', 'none')}\n'
      '${_t('تاريخ مراجعة المصدر:', 'Source reviewed:')} '
      '${e.sourceReviewedAt?.split('T').first ?? _t('لم تُراجع', 'never')}\n'
      '${_t('حالة التحقق:', 'Status:')} ${LegalReviewStatus.fromCode(e.reviewStatus).labelAr}';

  Widget _empty(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: kHintGrey),
          ),
        ),
      );
}
