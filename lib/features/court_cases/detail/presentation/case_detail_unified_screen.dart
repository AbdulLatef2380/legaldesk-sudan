import 'package:legaldesk/features/reminders/domain/reminder_models.dart';
import 'package:legaldesk/features/court_cases/detail/presentation/case_detail_parts.dart';
import 'package:legaldesk/features/court_cases/case_labels.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/format/display_format.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../../court_registry/presentation/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/storage/saf_service.dart';
import '../../../documents/data/document_classification_repository.dart';
import '../../../documents/data/document_repository.dart';
import '../../../court_registry/data/judgments_repository.dart';
import '../../../court_registry/domain/judgment_models.dart';
import '../../../evidence/data/evidence_provenance_repository.dart';
import '../../../evidence/domain/evidence_provenance_models.dart';
import '../data/case_detail_repository.dart';
import '../domain/case_detail_models.dart';

/// شاشة تفاصيل القضية/الملف الموحدة.
///
/// التبويبات الأساسية (كل الخزائن): الملخص | الأطراف | الجلسات | المستندات |
/// التذكيرات | السجل.
/// تبويبا "الأدلة" و"الأحكام والقرارات" يظهران فقط عند تمرير المستودعين
/// المقابلين — وهما غير متاحين إلا داخل خزينة سجل محكمة مستقلة
/// (`EvidenceProvenanceRepository`/`JudgmentsRepository` يرفضان العمل خارجها)،
/// لذا لا تمرّرهما شاشة خزينة مكتب المحاماة إطلاقاً.
typedef CaseMenuAction = ({String label, IconData icon, VoidCallback onTap});

class CaseDetailUnifiedScreen extends StatefulWidget {
  const CaseDetailUnifiedScreen({
    super.key,
    required this.repository,
    required this.caseId,
    this.initialArabic = true,
    this.evidenceRepository,
    this.judgmentsRepository,
    this.canIssueJudgments = false,
    this.courtActions,
    this.documentRepository,
    this.documentLinks,
    this.saf = const MethodChannelSafService(),
  });

  /// غير null فقط لمن يملك صلاحية documentImport.
  final DocumentRepository? documentRepository;
  final DocumentClassificationRepository? documentLinks;
  final SafService saf;

  final CaseDetailRepository repository;
  final String caseId;
  final bool initialArabic;

  /// غير null فقط عند الفتح من داخل خزينة سجل محكمة مستقلة.
  final EvidenceProvenanceRepository? evidenceRepository;

  /// غير null فقط عند الفتح من داخل خزينة سجل محكمة مستقلة.
  final JudgmentsRepository? judgmentsRepository;

  /// هل يملك المستخدم الحالي صلاحية AppPermission.judgmentIssue (القاضي المخوَّل)؟
  /// يُحدَّد من قِبل الشاشة الفاتحة عبر PermissionGuard الخاص بها.
  final bool canIssueJudgments;

  /// أزرار إضافية تمررها خزينة سجل المحكمة (المحاضر، الإعلانات).
  final List<CaseMenuAction> Function(
      BuildContext context, CaseDetailBundle bundle)? courtActions;

  @override
  State<CaseDetailUnifiedScreen> createState() =>
      _CaseDetailUnifiedScreenState();
}

class _CaseDetailUnifiedScreenState extends State<CaseDetailUnifiedScreen> {
  late bool _isArabic = widget.initialArabic;
  late Future<CaseDetailBundle> _future =
      widget.repository.loadCaseDetail(widget.caseId);

  Future<List<EvidenceProvenanceRecord>>? _evidenceFuture;
  Future<List<CourtJudgmentRecord>>? _approvedJudgmentsFuture;
  Future<List<CourtJudgmentRecord>>? _draftJudgmentsFuture;

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _evidenceFuture = widget.evidenceRepository?.listByCase(widget.caseId);
    _reloadJudgments();
  }

  void _reloadJudgments() {
    final repo = widget.judgmentsRepository;
    if (repo == null) return;
    _approvedJudgmentsFuture = repo.listApproved(caseId: widget.caseId);
    _draftJudgmentsFuture =
        widget.canIssueJudgments ? repo.listDrafts(caseId: widget.caseId) : null;
  }

  void _reload() {
    setState(() {
      _future = widget.repository.loadCaseDetail(widget.caseId);
      _evidenceFuture = widget.evidenceRepository?.listByCase(widget.caseId);
      _reloadJudgments();
    });
  }

  Future<void> _runSnack(Future<String?> Function() action) async {
    String? msg;
    try {
      msg = await action();
    } on AppError catch (e) {
      msg = e.messageAr;
    } catch (_) {
      msg = _t('فشلت العملية', 'Operation failed');
    }
    if (!mounted) return;
    setState(() {}); // رفرش بسيط بعد أي عملية
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// الإجراءات الأقل استعمالاً في قائمة واحدة.
  Widget _menu(BuildContext context, CaseDetailBundle? bundle) {
    final actions = <CaseMenuAction>[
      if (bundle != null) ...[
        ...?widget.courtActions?.call(context, bundle),
        (
          label: _t('سجل القضية', 'Audit log'),
          icon: AppIcons.history,
          onTap: () => _openAudit(bundle),
        ),
      ],
      (label: _t('تحديث', 'Refresh'), icon: AppIcons.refresh, onTap: _reload),
      (
        label: _isArabic ? 'English' : 'عربي',
        icon: AppIcons.language,
        onTap: () => setState(() => _isArabic = !_isArabic),
      ),
    ];
    return PopupMenuButton<VoidCallback>(
      tooltip: _t('المزيد', 'More'),
      icon: const Icon(AppIcons.moreVert),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        for (final a in actions)
          PopupMenuItem(
            value: a.onTap,
            child: Row(children: [
              Icon(a.icon),
              const SizedBox(width: 12),
              Flexible(child: Text(a.label)),
            ]),
          ),
      ],
    );
  }

  void _openAudit(CaseDetailBundle bundle) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Directionality(
          textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            appBar: AppBar(title: Text(_t('سجل القضية', 'Audit log'))),
            body: _buildAuditTab(bundle.auditLog),
          ),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final hasEvidence = widget.evidenceRepository != null;
    final hasJudgments = widget.judgmentsRepository != null;
    final tabCount = 5 + (hasEvidence ? 1 : 0) + (hasJudgments ? 1 : 0);

    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: DefaultTabController(
        length: tabCount,
        child: Scaffold(
          appBar: AppBar(
            title: Text(_t('تفاصيل القضية', 'Case Details')),
            actions: [
              FutureBuilder<CaseDetailBundle>(
                future: _future,
                builder: (context, s) => _menu(context, s.data),
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(kTextTabBarHeight),
              child: FutureBuilder<CaseDetailBundle>(
                future: _future,
                builder: (context, s) {
                  String n(String label, int? count) =>
                      count == null || count == 0 ? label : '$label ($count)';
                  final d = s.data;
                  return TabBar(
                    isScrollable: true,
                    tabs: [
                      Tab(text: _t('الملخص', 'Summary')),
                      Tab(text: n(_t('الأطراف', 'Parties'), d?.parties.length)),
                      Tab(text: n(_t('الجلسات', 'Hearings'), d?.hearings.length)),
                      Tab(text: n(_t('المستندات', 'Documents'), d?.documents.length)),
                      if (hasEvidence) Tab(text: _t('الأدلة', 'Evidence')),
                      if (hasJudgments) Tab(text: _t('الأحكام والقرارات', 'Judgments')),
                      Tab(text: n(_t('التذكيرات', 'Reminders'), d?.reminders.length)),
                    ],
                  );
                },
              ),
            ),
          ),
          body: FutureBuilder<CaseDetailBundle>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError || !snap.hasData) {
                return Center(
                  child: Text(
                    _t('تعذر تحميل تفاصيل القضية.', 'Failed to load case details.'),
                  ),
                );
              }
              final d = snap.data!;
              final tabs = TabBarView(
                children: [
                  _buildSummaryTab(d),
                  _buildPartiesTab(d.parties),
                  _buildHearingsTab(d.hearings),
                  _buildDocumentsSection(d.documents),
                  if (hasEvidence) _buildEvidenceTab(),
                  if (hasJudgments) _buildJudgmentsTab(),
                  _buildRemindersTab(d.reminders),
                ],
              );
              return LayoutBuilder(
                builder: (context, box) => Column(
                  children: [
                    // يُطوى الرأس عندما لا يتسع الارتفاع (الوضع الأفقي).
                    if (box.maxHeight >= 460) CaseHeader(bundle: d, arabic: _isArabic),
                    Expanded(child: tabs),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryTab(CaseDetailBundle d) {
    final extra = caseNoteFields(d.notesRaw, _isArabic);
    Widget section(String title, List<(String, String)> fields) => Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                for (final (label, value) in fields) DetailField(label, value),
              ],
            ),
          ),
        );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        section(_t('القيد', 'Filing'), [
          (_t('المحكمة', 'Court'), d.courtName ?? _t('غير محددة', 'Not set')),
          (
            _t('تاريخ القيد', 'Filing date'),
            d.filingDate == null ? _t('غير محدد', 'Not set') : formatWhen(d.filingDate!),
          ),
          if (d.proceduralTrack != null)
            (_t('المسار الإجرائي', 'Track'), d.proceduralTrack!),
        ]),
        if (extra.isNotEmpty) section(_t('تفاصيل الدعوى', 'Case details'), extra),
      ],
    );
  }

  Widget _buildPartiesTab(List<CasePartyDetail> items) {
    if (items.isEmpty) {
      return _empty(_t('لا توجد أطراف مسجلة.', 'No parties recorded.'), art: Art.people);
    }
    return ListView.separated(
      separatorBuilder: (_, __) => const Divider(),
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final p = items[i];
        return ListTile(
            leading: const Icon(AppIcons.personOutline),
            title: Text(p.displayName),
            subtitle: Text(
              [
                partyRoleLabel(p.partyRole, _isArabic),
                if (p.representedBy != null)
                  '${_t('يمثله', 'Represented by')} ${p.representedBy}',
              ].join(_t('، ', ', ')),
            ),
          );
      },
    );
  }

  Widget _buildHearingsTab(List<CaseHearingDetail> items) {
    if (items.isEmpty) {
      return _empty(_t('لا توجد جلسات مجدولة.', 'No hearings scheduled.'), art: Art.calendar);
    }
    return ListView.separated(
      separatorBuilder: (_, __) => const Divider(),
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final h = items[i];
        return ListTile(
            leading: const Icon(AppIcons.folderOpen),
            title: Text(formatWhen(h.scheduledAt)),
            subtitle: Text([
              h.hearingType,
              hearingStatusLabel(h.status, _isArabic),
              if (h.resultCode != null) h.resultCode!,
            ].join(_t('، ', ', '))),
          );
      },
    );
  }

  Widget _buildDocumentsSection(List<CaseDocumentDetail> items) {
    final docs = widget.documentRepository;
    final links = widget.documentLinks;
    if (docs == null || links == null) return _buildDocumentsTab(items);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _importToCase(docs),
                icon: const Icon(AppIcons.uploadFile),
                label: Text(_t('استيراد وإرفاق', 'Import & attach')),
              ),
              OutlinedButton.icon(
                onPressed: () => _linkExisting(docs, links, items),
                icon: const Icon(AppIcons.link),
                label: Text(_t('ربط مستند موجود', 'Link existing')),
              ),
            ],
          ),
        ),
        Expanded(child: _buildDocumentsTab(items)),
      ],
    );
  }

  Future<void> _importToCase(DocumentRepository docs) => _runSnack(() async {
        final picked = await widget.saf.pickDocument();
        if (picked == null) return null;
        await docs.importOriginal(
          originalName: picked.name,
          bytes: picked.bytes,
          mimeType: picked.mimeType,
          source: 'android_saf',
          linkEntityType: 'court_case',
          linkEntityId: widget.caseId,
        );
        _reload();
        return _t('تم الاستيراد والإرفاق بالقضية.', 'Imported and attached.');
      });

  Future<void> _linkExisting(
    DocumentRepository docs,
    DocumentClassificationRepository links,
    List<CaseDocumentDetail> linked,
  ) =>
      _runSnack(() async {
        final ids = linked.map((e) => e.documentId).toSet();
        final free =
            (await docs.list()).where((e) => !ids.contains(e.documentId)).toList();
        if (free.isEmpty) {
          return _t('لا توجد مستندات غير مرتبطة.', 'No unlinked documents.');
        }
        if (!mounted) return null;
        final id = await showDialog<String>(
          context: context,
          builder: (d) => SimpleDialog(
            title: Text(_t('اختر مستنداً', 'Select a document')),
            children: [
              for (final doc in free)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(d, doc.documentId),
                  child: Text(doc.originalName),
                ),
            ],
          ),
        );
        if (id == null) return null;
        await links.linkDocumentToCase(documentId: id, caseId: widget.caseId);
        _reload();
        return _t('تم ربط المستند.', 'Document linked.');
      });

  Widget _buildDocumentsTab(List<CaseDocumentDetail> items) {
    if (items.isEmpty) {
      return _empty(_t('لا توجد مستندات مرتبطة.', 'No linked documents.'), art: Art.document, area: Area.docs);
    }
    return ListView.separated(
      separatorBuilder: (_, __) => const Divider(),
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final doc = items[i];
        return ListTile(
            leading: const Icon(AppIcons.descriptionOutlined),
            title: Text(doc.originalName),
            subtitle: Text(
              '${fileKindLabel(doc.mimeType, arabic: _isArabic)}${_t('، ', ', ')}'
              '${formatBytes(doc.sizeBytes, arabic: _isArabic)}',
            ),
          );
      },
    );
  }

  Widget _buildRemindersTab(List<CaseReminderDetail> items) {
    if (items.isEmpty) {
      return _empty(_t('لا توجد تذكيرات مرتبطة.', 'No linked reminders.'), art: Art.bell);
    }
    return ListView.separated(
      separatorBuilder: (_, __) => const Divider(),
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final r = items[i];
        return ListTile(
            leading: const Icon(AppIcons.alarmOutlined),
            title: Text(r.taskTitle),
            subtitle: Text([
              if (_isArabic) ReminderType.fromCode(r.reminderType).labelAr,
              formatWhen(r.fireAt),
              if (!r.enabled) _t('موقوف', 'Off'),
            ].join(_t('، ', ', '))),
          );
      },
    );
  }

  Widget _buildAuditTab(List<CaseAuditDetail> items) {
    if (items.isEmpty) {
      return _empty(_t('لا توجد عمليات مسجلة.', 'No audit entries yet.'), art: Art.ledger, area: Area.system);
    }
    return ListView.separated(
      separatorBuilder: (_, __) => const Divider(),
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final a = items[i];
        return ListTile(
            leading: const Icon(AppIcons.history),
            title: Text(auditActionLabel(a.action, _isArabic)),
            subtitle: Text('${formatWhen(a.at)}${_t('، ', ', ')}${a.actorId}'),
          );
      },
    );
  }

  // ---------------------------------------------------------------------
  // الأدلة والبينات (Court Registry فقط)
  // ---------------------------------------------------------------------

  Future<void> _registerEvidenceDialog() async {
    final repo = widget.evidenceRepository;
    if (repo == null) return;
    final descCtrl = TextEditingController();
    final subtypeCtrl = TextEditingController();
    final submittedByCtrl = TextEditingController();
    final receivedFromCtrl = TextEditingController();
    final storageCtrl = TextEditingController();
    final pagesCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var category = EvidenceCategory.documentary;
    var kind = OriginalOrCopyKind.unknown;

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: Text(_t('تسجيل دليل جديد', 'Register new evidence')),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<EvidenceCategory>(icon: const Icon(AppIcons.expandMore), 
                  value: category,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: _t('تصنيف الدليل', 'Category')),
                  items: [
                    for (final c in EvidenceCategory.values)
                      DropdownMenuItem(value: c, child: Text(c.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => category = v);
                  },
                ),
                TextField(
                  controller: descCtrl,
                  decoration: InputDecoration(labelText: _t('الوصف', 'Description')),
                ),
                TextField(
                  controller: subtypeCtrl,
                  decoration: InputDecoration(labelText: _t('نوع فرعي (اختياري)', 'Subtype')),
                ),
                DropdownButtonFormField<OriginalOrCopyKind>(icon: const Icon(AppIcons.expandMore), 
                  value: kind,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: _t('أصل أم صورة', 'Original/Copy')),
                  items: [
                    for (final k in OriginalOrCopyKind.values)
                      DropdownMenuItem(value: k, child: Text(k.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => kind = v);
                  },
                ),
                TextField(
                  controller: submittedByCtrl,
                  decoration: InputDecoration(labelText: _t('الجهة المقدمة (اختياري)', 'Submitted by')),
                ),
                TextField(
                  controller: receivedFromCtrl,
                  decoration: InputDecoration(labelText: _t('استُلم من (اختياري)', 'Received from')),
                ),
                TextField(
                  controller: pagesCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: _t('عدد الصفحات (اختياري)', 'Page count')),
                ),
                TextField(
                  controller: storageCtrl,
                  decoration: InputDecoration(labelText: _t('مكان حفظ الأصل (اختياري)', 'Storage location')),
                ),
                TextField(
                  controller: notesCtrl,
                  decoration: InputDecoration(labelText: _t('ملاحظات (اختياري)', 'Notes')),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('حفظ', 'Save'))),
          ],
        ),
      ),
    );

    if (ok == true) {
      await _runSnack(() async {
        await repo.registerEvidenceWithProvenance(
          caseId: widget.caseId,
          category: category,
          description: descCtrl.text,
          documentSubtype: subtypeCtrl.text.trim().isEmpty ? null : subtypeCtrl.text.trim(),
          submittedByEntity: submittedByCtrl.text.trim().isEmpty ? null : submittedByCtrl.text.trim(),
          receivedFrom: receivedFromCtrl.text.trim().isEmpty ? null : receivedFromCtrl.text.trim(),
          originalOrCopy: kind,
          pageCount: int.tryParse(pagesCtrl.text.trim()),
          storageLocation: storageCtrl.text.trim().isEmpty ? null : storageCtrl.text.trim(),
          notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        );
        setState(() {
 _evidenceFuture = repo.listByCase(widget.caseId);
 });
        return _t('تم تسجيل الدليل.', 'Evidence registered.');
      });
    }
    descCtrl.dispose();
    subtypeCtrl.dispose();
    submittedByCtrl.dispose();
    receivedFromCtrl.dispose();
    storageCtrl.dispose();
    pagesCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _showEvidenceDossier(EvidenceProvenanceRecord item) async {
    final repo = widget.evidenceRepository;
    if (repo == null) return;
    try {
      final dossier = await repo.getDossier(item.evidenceId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(item.evidenceCode ?? item.evidenceId),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Text(dossier.renderPrintableArabic()),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: dossier.renderPrintableArabic()));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_t('تم النسخ إلى الحافظة.', 'Copied to clipboard.'))),
                  );
                }
              },
              child: Text(_t('نسخ', 'Copy')),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(d);
                await _transferCustodyDialog(item);
              },
              child: Text(_t('نقل الحيازة', 'Transfer custody')),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(d);
                await _recordObjectionDialog(item);
              },
              child: Text(_t('تسجيل اعتراض', 'Record objection')),
            ),
            FilledButton(onPressed: () => Navigator.pop(d), child: Text(_t('إغلاق', 'Close'))),
          ],
        ),
      );
    } on AppError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
  }

  Future<void> _transferCustodyDialog(EvidenceProvenanceRecord item) async {
    final repo = widget.evidenceRepository;
    if (repo == null) return;
    final fromCtrl = TextEditingController(text: item.receivedFrom ?? '');
    final toCtrl = TextEditingController();
    final purposeCtrl = TextEditingController();
    final locationCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(_t('نقل حيازة الدليل', 'Transfer evidence custody')),
        content: SingleChildScrollView(
          child: Column(spacing: 12, 
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: fromCtrl, decoration: InputDecoration(labelText: _t('من', 'From'))),
              TextField(controller: toCtrl, decoration: InputDecoration(labelText: _t('إلى', 'To'))),
              TextField(controller: purposeCtrl, decoration: InputDecoration(labelText: _t('الغرض', 'Purpose'))),
              TextField(
                controller: locationCtrl,
                decoration: InputDecoration(labelText: _t('مكان الحفظ الجديد (اختياري)', 'New storage location')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('حفظ', 'Save'))),
        ],
      ),
    );

    if (ok == true) {
      await _runSnack(() async {
        await repo.transferCustody(
          evidenceId: item.evidenceId,
          fromHolder: fromCtrl.text,
          toHolder: toCtrl.text,
          purpose: purposeCtrl.text,
          newStorageLocation: locationCtrl.text.trim().isEmpty ? null : locationCtrl.text.trim(),
        );
        setState(() {
 _evidenceFuture = repo.listByCase(widget.caseId);
 });
        return _t('تم توثيق نقل الحيازة.', 'Custody transfer recorded.');
      });
    }
    fromCtrl.dispose();
    toCtrl.dispose();
    purposeCtrl.dispose();
    locationCtrl.dispose();
  }

  Future<void> _recordObjectionDialog(EvidenceProvenanceRecord item) async {
    final repo = widget.evidenceRepository;
    if (repo == null) return;
    final raisedByCtrl = TextEditingController();
    final typeCtrl = TextEditingController();
    final summaryCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(_t('تسجيل اعتراض على الدليل', 'Record objection')),
        content: SingleChildScrollView(
          child: Column(spacing: 12, 
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: raisedByCtrl, decoration: InputDecoration(labelText: _t('مقدم الاعتراض', 'Raised by'))),
              TextField(controller: typeCtrl, decoration: InputDecoration(labelText: _t('نوع الاعتراض', 'Objection type'))),
              TextField(
                controller: summaryCtrl,
                decoration: InputDecoration(labelText: _t('الملخص', 'Summary')),
                maxLines: 3,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('حفظ', 'Save'))),
        ],
      ),
    );

    if (ok == true) {
      await _runSnack(() async {
        await repo.recordObjection(
          evidenceId: item.evidenceId,
          raisedBy: raisedByCtrl.text,
          objectionType: typeCtrl.text,
          summary: summaryCtrl.text,
        );
        return _t('تم تسجيل الاعتراض.', 'Objection recorded.');
      });
    }
    raisedByCtrl.dispose();
    typeCtrl.dispose();
    summaryCtrl.dispose();
  }

  Widget _buildEvidenceTab() {
    return Stack(
      children: [
        FutureBuilder<List<EvidenceProvenanceRecord>>(
          future: _evidenceFuture,
          builder: (_, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              final err = snap.error;
              return Center(
                child: Text(
                  err is AppError ? err.messageAr : _t('تعذر تحميل الأدلة.', 'Failed to load evidence.'),
                ),
              );
            }
            final list = snap.data ?? const <EvidenceProvenanceRecord>[];
            if (list.isEmpty) {
              return _empty(_t('لا توجد أدلة مسجلة بعد لهذه الدعوى.', 'No evidence registered yet.'), art: Art.caseFile);
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final e = list[i];
                return Card(
                  child: ListTile(
                    leading: const Icon(AppIcons.factCheckOutlined),
                    title: Text('${e.evidenceCode ?? e.evidenceId} — ${e.category.labelAr}'),
                    subtitle: Text(
                      '${e.description}\n${e.originalOrCopy.labelAr} • ${e.custodyStatus}',
                    ),
                    isThreeLine: true,
                    onTap: () => _showEvidenceDossier(e),
                  ),
                );
              },
            );
          },
        ),
        Positioned(
          left: 12,
          bottom: 12,
          child: FloatingActionButton.extended(
            heroTag: 'add_evidence',
            onPressed: _registerEvidenceDialog,
            icon: const Icon(AppIcons.add),
            label: Text(_t('دليل جديد', 'New evidence')),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // الأحكام والقرارات (Court Registry فقط)
  // ---------------------------------------------------------------------

  Future<void> _draftJudgmentDialog() async {
    final repo = widget.judgmentsRepository;
    if (repo == null) return;
    final registryCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final operativeCtrl = TextEditingController();
    final reasoningCtrl = TextEditingController();
    var decisionKind = JudicialDecisionKind.judgment;
    var outcome = CaseOutcomeKind.other;

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: Text(_t('مسودة حكم/قرار/أمر جديدة', 'New draft decision')),
          content: SingleChildScrollView(
            child: Column(spacing: 12, 
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<JudicialDecisionKind>(icon: const Icon(AppIcons.expandMore), 
                  value: decisionKind,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: _t('نوع القرار', 'Decision kind')),
                  items: [
                    for (final k in JudicialDecisionKind.values)
                      DropdownMenuItem(value: k, child: Text(k.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => decisionKind = v);
                  },
                ),
                TextField(
                  controller: registryCtrl,
                  decoration: InputDecoration(labelText: _t('رقم القضية في السجل', 'Registry no.')),
                ),
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(labelText: _t('العنوان', 'Title')),
                ),
                DropdownButtonFormField<CaseOutcomeKind>(icon: const Icon(AppIcons.expandMore), 
                  value: outcome,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: _t('نتيجة القضية', 'Case outcome')),
                  items: [
                    for (final o in CaseOutcomeKind.values)
                      DropdownMenuItem(value: o, child: Text(o.labelAr)),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => outcome = v);
                  },
                ),
                TextField(
                  controller: operativeCtrl,
                  decoration: InputDecoration(labelText: _t('المنطوق / نص القرار', 'Operative text')),
                  maxLines: 3,
                ),
                TextField(
                  controller: reasoningCtrl,
                  decoration: InputDecoration(labelText: _t('الأسباب', 'Reasoning')),
                  maxLines: 3,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('حفظ المسودة', 'Save draft'))),
          ],
        ),
      ),
    );

    if (ok == true) {
      await _runSnack(() async {
        await repo.saveDraft(
          caseId: widget.caseId,
          input: JudgmentDraftInput(
            registryNo: registryCtrl.text,
            decisionKind: decisionKind,
            title: titleCtrl.text,
            operativeText: operativeCtrl.text,
            reasoning: reasoningCtrl.text,
            caseOutcome: outcome,
          ),
        );
        setState(() {
          _draftJudgmentsFuture = repo.listDrafts(caseId: widget.caseId);
        });
        return _t('تم حفظ المسودة.', 'Draft saved.');
      });
    }
    registryCtrl.dispose();
    titleCtrl.dispose();
    operativeCtrl.dispose();
    reasoningCtrl.dispose();
  }

  Future<void> _approveDraftDialog(CourtJudgmentRecord jdg) async {
    final repo = widget.judgmentsRepository;
    if (repo == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(_t('اعتماد وإصدار', 'Approve & issue')),
        content: Text(
          _t(
            'سيتم اعتماد هذه المسودة كحكم/قرار نهائي لا يمكن تعديله إلا عبر نسخة تصحيح جديدة مؤرخة. هل تريد المتابعة؟',
            'This draft will be approved as final; it can only be corrected via a new dated version. Continue?',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('تراجع', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('اعتماد', 'Approve'))),
        ],
      ),
    );
    if (confirm != true) return;
    await _runSnack(() async {
      await repo.approveAndIssue(jdg.judgmentId);
      setState(() {
        _draftJudgmentsFuture = repo.listDrafts(caseId: widget.caseId);
        _approvedJudgmentsFuture = repo.listApproved(caseId: widget.caseId);
      });
      return _t('تم اعتماد الحكم/القرار.', 'Decision approved.');
    });
  }

  Future<void> _recordAppealDialog(CourtJudgmentRecord jdg) async {
    final repo = widget.judgmentsRepository;
    if (repo == null) return;
    final appellantCtrl = TextEditingController();
    final groundsCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final courtCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(_t('تسجيل طعن/استئناف', 'Record appeal')),
        content: SingleChildScrollView(
          child: Column(spacing: 12, 
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: appellantCtrl, decoration: InputDecoration(labelText: _t('الطاعن', 'Appellant'))),
              TextField(
                controller: groundsCtrl,
                decoration: InputDecoration(labelText: _t('ملخص أسباب الطعن', 'Grounds summary')),
                maxLines: 3,
              ),
              TextField(controller: refCtrl, decoration: InputDecoration(labelText: _t('رقم الطعن (اختياري)', 'Appeal ref'))),
              TextField(controller: courtCtrl, decoration: InputDecoration(labelText: _t('محكمة الطعن (اختياري)', 'Appellate court'))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('حفظ', 'Save'))),
        ],
      ),
    );

    if (ok == true) {
      await _runSnack(() async {
        await repo.recordAppeal(
          judgmentId: jdg.judgmentId,
          appellant: appellantCtrl.text,
          groundsSummary: groundsCtrl.text,
          appealRef: refCtrl.text.trim().isEmpty ? null : refCtrl.text.trim(),
          appellateCourt: courtCtrl.text.trim().isEmpty ? null : courtCtrl.text.trim(),
        );
        setState(() {
 _approvedJudgmentsFuture = repo.listApproved(caseId: widget.caseId);
 });
        return _t('تم تسجيل الطعن.', 'Appeal recorded.');
      });
    }
    appellantCtrl.dispose();
    groundsCtrl.dispose();
    refCtrl.dispose();
    courtCtrl.dispose();
  }

  Future<void> _updateExecutionStatusDialog(CourtJudgmentRecord jdg) async {
    final repo = widget.judgmentsRepository;
    if (repo == null) return;
    var status = jdg.executionStatus;
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: Text(_t('تحديث حالة التنفيذ', 'Update execution status')),
          content: Column(spacing: 12, 
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<JudgmentExecutionStatus>(icon: const Icon(AppIcons.expandMore), 
                value: status,
                isExpanded: true,
                items: [
                  for (final s in JudgmentExecutionStatus.values)
                    DropdownMenuItem(value: s, child: Text(s.labelAr)),
                ],
                onChanged: (v) {
                  if (v != null) setModalState(() => status = v);
                },
              ),
              TextField(
                controller: notesCtrl,
                decoration: InputDecoration(labelText: _t('ملاحظات (اختياري)', 'Notes')),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('حفظ', 'Save'))),
          ],
        ),
      ),
    );

    if (ok == true) {
      await _runSnack(() async {
        await repo.updateExecutionStatus(
          judgmentId: jdg.judgmentId,
          status: status,
          executionNotes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        );
        setState(() {
 _approvedJudgmentsFuture = repo.listApproved(caseId: widget.caseId);
 });
        return _t('تم تحديث حالة التنفيذ.', 'Execution status updated.');
      });
    }
    notesCtrl.dispose();
  }

  Future<void> _showApprovedJudgmentDialog(CourtJudgmentRecord jdg) async {
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(jdg.title),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(child: Text(jdg.renderPrintableArabic())),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: jdg.renderPrintableArabic()));
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(_t('تم النسخ إلى الحافظة.', 'Copied to clipboard.'))),
                );
              }
            },
            child: Text(_t('نسخ', 'Copy')),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              _recordAppealDialog(jdg);
            },
            child: Text(_t('تسجيل طعن', 'Record appeal')),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              _updateExecutionStatusDialog(jdg);
            },
            child: Text(_t('حالة التنفيذ', 'Execution status')),
          ),
          if (widget.canIssueJudgments)
            TextButton(
              onPressed: () {
                Navigator.pop(d);
                _correctJudgment(jdg);
              },
              child: Text(_t('تصحيح', 'Correct')),
            ),
          FilledButton(onPressed: () => Navigator.pop(d), child: Text(_t('إغلاق', 'Close'))),
        ],
      ),
    );
  }

  Future<void> _correctJudgment(CourtJudgmentRecord j) async {
    final v = await askForm(context, 'تصحيح الحكم', const {
      'title': 'العنوان *',
      'operative': 'المنطوق *',
      'reasoning': 'الأسباب *',
      'reason': 'سبب التصحيح *',
    }, initial: {
      'title': j.title,
      'operative': j.operativeText,
      'reasoning': j.reasoning,
    });
    if (v == null || !mounted) return;
    await guarded(context, () async {
      await widget.judgmentsRepository!.issueCorrectionVersion(
        approvedJudgmentId: j.judgmentId,
        correctionReason: v['reason']!,
        correctedInput: JudgmentDraftInput(
          registryNo: j.registryNo,
          decisionKind: j.decisionKind,
          title: v['title']!,
          operativeText: v['operative']!,
          reasoning: v['reasoning']!,
          caseOutcome: j.caseOutcome,
          pronouncedAtUtc: j.pronouncedAtUtc,
        ),
      );
    });
    if (mounted) _reload();
  }

  Widget _buildJudgmentsTab() {
    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(12, 12, 12, widget.canIssueJudgments ? 88 : 12),
          children: [
            if (widget.canIssueJudgments) ...[
              Text(_t('المسودات (خاصة بالقاضي)', 'Drafts (judge only)'),
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              FutureBuilder<List<CourtJudgmentRecord>>(
                future: _draftJudgmentsFuture,
                builder: (_, snap) {
                  final list = snap.data ?? const <CourtJudgmentRecord>[];
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(8),
                      child: LinearProgressIndicator(),
                    );
                  }
                  if (list.isEmpty) {
                    return _note(_t('لا توجد مسودات حالياً.', 'No drafts.'));
                  }
                  return Column(
                    children: [
                      for (final j in list)
                        Card(
                          child: ListTile(
                            leading: const Icon(AppIcons.editNoteOutlined),
                            title: Text('${j.decisionKind.labelAr} — ${j.title}'),
                            subtitle: Text('${j.registryNo} • v${j.versionNo}'),
                            trailing: FilledButton(
                              onPressed: () => _approveDraftDialog(j),
                              child: Text(_t('اعتماد', 'Approve')),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const Divider(height: 24),
            ],
            Text(_t('المعتمدة', 'Approved'), style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            FutureBuilder<List<CourtJudgmentRecord>>(
              future: _approvedJudgmentsFuture,
              builder: (_, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(8),
                    child: LinearProgressIndicator(),
                  );
                }
                if (snap.hasError) {
                  final err = snap.error;
                  return _note(
                    err is AppError ? err.messageAr : _t('تعذر التحميل.', 'Failed to load.'),
                  );
                }
                final list = snap.data ?? const <CourtJudgmentRecord>[];
                if (list.isEmpty) {
                  return _note(_t('لا توجد أحكام أو قرارات معتمدة بعد.', 'No approved decisions yet.'));
                }
                return Column(
                  children: [
                    for (final j in list)
                      Card(
                        child: ListTile(
                          leading: const Icon(AppIcons.verifiedOutlined),
                          title: Text('${j.decisionKind.labelAr} — ${j.title}'),
                          subtitle: Text(
                            '${j.caseOutcome.labelAr} • ${j.appealStatus.labelAr} • ${j.executionStatus.labelAr}',
                          ),
                          onTap: () => _showApprovedJudgmentDialog(j),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
        if (widget.canIssueJudgments)
          Positioned(
            left: 12,
            bottom: 12,
            child: FloatingActionButton.extended(
              heroTag: 'add_judgment_draft',
              onPressed: _draftJudgmentDialog,
              icon: const Icon(AppIcons.add),
              label: Text(_t('مسودة جديدة', 'New draft')),
            ),
          ),
      ],
    );
  }

  Widget _empty(String msg, {required Art art, Area area = Area.work}) =>
      EmptyState(art: art, area: area, title: msg);

  Widget _note(String msg) => Padding(
        padding: const EdgeInsets.all(12),
        child: Text(msg, style: Theme.of(context).textTheme.bodySmall),
      );
}
