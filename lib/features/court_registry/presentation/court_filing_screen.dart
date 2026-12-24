import 'package:legaldesk/core/icons/app_icons.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/storage/saf_service.dart';
import '../data/court_case_filing_repository.dart';
import '../data/court_operations_repository.dart';
import '../domain/case_filing_models.dart';
import '../domain/court_operations_models.dart';
import 'dialogs.dart';

/// استلام العرائض وقيدها، والإحصاءات القضائية.
class CourtFilingScreen extends StatefulWidget {
  const CourtFilingScreen({
    super.key,
    required this.filing,
    required this.operations,
    required this.canRegister,
    required this.onSearch,
    required this.loadDocuments,
    required this.loadCourts,
    this.onOpenCourts,
    this.onOpenAudit,
  });
  final CourtCaseFilingRepository filing;
  final CourtOperationsRepository operations;
  final bool canRegister;
  final VoidCallback onSearch;
  final Future<List<(String, String)>> Function() loadDocuments;
  final Future<List<(String, String)>> Function() loadCourts;
  final VoidCallback? onOpenCourts;
  final VoidCallback? onOpenAudit;

  @override
  State<CourtFilingScreen> createState() => _CourtFilingScreenState();
}

class _CourtFilingScreenState extends State<CourtFilingScreen> {
  late Future<List<CourtIntakeReceipt>> _intakes = widget.filing.listIntakes();
  late Future<JudicialStatsSummary> _stats = widget.operations.judicialStatsSummary();

  late Future<List<CourtRegistryEntry>> _entries = widget.filing.listRegistryEntries();

  Future<T?> _choose<T>(String title, Iterable<(T, String)> options) => showDialog<T>(
        context: context,
        builder: (d) => SimpleDialog(title: Text(title), children: [
          for (final (value, label) in options)
            SimpleDialogOption(onPressed: () => Navigator.pop(d, value), child: Text(label)),
        ]),
      );

  Future<void> _caseAction(String action, CourtRegistryEntry e) async {
    await guarded(context, () async {
      final id = e.caseId;
      switch (action) {
        case 'assign':
          final v = await askForm(context, 'إسناد الدائرة',
              const {'circuit': 'الدائرة *', 'judge': 'القاضي', 'reason': 'السبب'},
              initial: {'circuit': e.circuitName ?? '', 'judge': e.assignedJudgeRef ?? ''});
          if (v == null) return;
          var courtId = e.courtId;
          final courts = await widget.loadCourts();
          if (!mounted) return;
          if (courts.isNotEmpty) {
            final picked = await _choose('المحكمة', [('', 'بدون تغيير'), ...courts]);
            if (picked == null) return;
            if (picked.isNotEmpty) courtId = picked;
          }
          await widget.filing.assignCourtAndCircuit(
              caseId: id,
              courtId: courtId,
              circuitName: v['circuit']!,
              assignedJudgeRef: v['judge'],
              reason: v['reason']);
        case 'party':
          final v = await askForm(context, 'تسجيل طرف',
              const {'name': 'الاسم *', 'role': 'الصفة (مدعي، مدعى عليه…) *', 'contact': 'الاتصال'});
          if (v == null) return;
          await widget.filing.registerParty(
              caseId: id,
              displayName: v['name']!,
              partyRoleCode: v['role']!,
              contact: v['contact']);
        case 'representative':
          final role = await _choose('صفة الممثل',
              [for (final r in RepresentativeRole.values) (r, r.labelAr)]);
          if (role == null || !mounted) return;
          final v = await askForm(context, 'تسجيل ممثل',
              const {'name': 'الاسم *', 'poa': 'مرجع التوكيل', 'license': 'رقم القيد'});
          if (v == null) return;
          await widget.filing.registerRepresentative(
              caseId: id,
              displayName: v['name']!,
              role: role,
              poaRef: v['poa'],
              licenseOrBarRef: v['license']);
        case 'document':
          final docs = await widget.loadDocuments();
          if (!mounted) return;
          final doc = await _choose(docs.isEmpty ? 'لا توجد مستندات' : 'ربط مستند', docs);
          if (doc == null) return;
          await widget.filing.linkSubmittedDocument(caseId: id, documentId: doc);
        case 'status':
          final status = await _choose(
              'حالة الملف', [for (final s in CourtFileStatus.values) (s, s.labelAr)]);
          if (status == null || !mounted) return;
          final v = await askForm(context, 'تغيير الحالة', const {'reason': 'السبب *'});
          if (v == null) return;
          await widget.filing
              .updateFileStatus(caseId: id, newStatus: status, reason: v['reason']!);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم الحفظ.')));
    });
    if (mounted) _reload();
  }

  void _reload() => setState(() {
        _entries = widget.filing.listRegistryEntries();
        _intakes = widget.filing.listIntakes();
        _stats = widget.operations.judicialStatsSummary();
      });

  Future<void> _receive() async {
    final v = await askForm(context, 'استلام عريضة',
        const {'by': 'مقدم المستندات *', 'summary': 'الملخص *', 'count': 'عدد المستندات *'});
    if (v == null || !mounted) return;
    await guarded(context, () async {
      await widget.filing.receiveDocuments(
        submittedBy: v['by']!,
        summary: v['summary']!,
        documentCount: int.tryParse(v['count']!.trim()) ?? -1,
      );
    });
    if (mounted) _reload();
  }

  Future<void> _register(CourtIntakeReceipt r) async {
    const domains = {
      'civil': 'مدنية',
      'criminal': 'جنائية',
      'personal_status': 'أحوال شخصية',
      'administrative': 'إدارية',
      'real_estate': 'عقارات',
      'other': 'أخرى',
    };
    final domain = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(title: const Text('نوع الدعوى'), children: [
        for (final e in domains.entries)
          SimpleDialogOption(onPressed: () => Navigator.pop(d, e.key), child: Text(e.value)),
      ]),
    );
    if (domain == null || !mounted) return;
    final v = await askForm(context, 'قيد الدعوى', const {'subject': 'الموضوع', 'circuit': 'الدائرة'},
        initial: {'subject': r.summary});
    if (v == null || !mounted) return;
    await guarded(context, () async {
      await widget.filing.registerCase(
        domainCode: domain,
        intakeId: r.intakeId,
        subject: v['subject'],
        circuitName: v['circuit'],
      );
    });
    if (mounted) _reload();
  }

  Future<void> _exportStats() => guarded(context, () async {
        final csv = await widget.operations.exportJudicialStatsCsv();
        await const MethodChannelSafService().saveExportFile(
          fileName: 'judicial-stats.csv',
          mimeType: 'text/csv',
          bytes: Uint8List.fromList(utf8.encode(csv)),
        );
      });

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('القيد والإحصاءات'), actions: [
            if (widget.onOpenCourts != null)
              IconButton(
                  tooltip: 'دليل المحاكم',
                  icon: const Icon(AppIcons.accountBalance),
                  onPressed: widget.onOpenCourts),
            if (widget.onOpenAudit != null)
              IconButton(
                  tooltip: 'سجل التدقيق',
                  icon: const Icon(AppIcons.factCheckOutlined),
                  onPressed: widget.onOpenAudit),
            IconButton(tooltip: 'بحث', icon: const Icon(AppIcons.search), onPressed: widget.onSearch),
            IconButton(tooltip: 'تصدير CSV', icon: const Icon(AppIcons.saveAlt), onPressed: _exportStats),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            FutureBuilder<JudicialStatsSummary>(
              future: _stats,
              builder: (_, snap) {
                final s = snap.data;
                if (s == null) {
                  return Text(snap.hasError ? 'تعذر تحميل الإحصاءات.' : 'جارٍ التحميل…');
                }
                return Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final (label, n) in [
                    ('المقيدة', s.totalRegisteredCases),
                    ('النشطة', s.activeCases),
                    ('المفصول فيها', s.decidedCases),
                    ('المستأنفة', s.appealedCases),
                    ('المؤرشفة', s.archivedCases),
                    ('إعلانات معلقة', s.pendingNoticesCount),
                  ])
                    Chip(label: Text('$label: $n')),
                ]);
              },
            ),
            const Divider(),
            if (widget.canRegister)
              FilledButton.icon(
                  onPressed: _receive, icon: const Icon(AppIcons.add), label: const Text('استلام عريضة')),
            FutureBuilder<List<CourtIntakeReceipt>>(
              future: _intakes,
              builder: (_, snap) => Column(children: [
                if (snap.hasError) const Text('تعذر تحميل الاستلامات.'),
                for (final r in snap.data ?? const <CourtIntakeReceipt>[])
                  ListTile(
                    title: Text('${r.intakeNo} — ${r.submittedBy}'),
                    subtitle: Text(r.summary),
                    trailing: widget.canRegister && r.status == 'received'
                        ? TextButton(onPressed: () => _register(r), child: const Text('قيد'))
                        : null,
                  ),
              ]),
            ),
            const Divider(),
            const Text('الدعاوى المقيدة'),
            FutureBuilder<List<CourtRegistryEntry>>(
              future: _entries,
              builder: (_, snap) => Column(children: [
                if (snap.hasError) const Text('تعذر تحميل السجل.'),
                for (final e in snap.data ?? const <CourtRegistryEntry>[])
                  ListTile(
                    title: Text(e.registryNo),
                    subtitle: Text('${e.fileStatus.labelAr} — ${e.circuitName ?? 'بلا دائرة'}'),
                    trailing: widget.canRegister
                        ? PopupMenuButton<String>(icon: const Icon(AppIcons.moreVert), 
                            onSelected: (a) => _caseAction(a, e),
                            itemBuilder: (_) => [
                              for (final (k, label) in const [
                                ('assign', 'إسناد الدائرة'),
                                ('party', 'تسجيل طرف'),
                                ('representative', 'تسجيل ممثل'),
                                ('document', 'ربط مستند'),
                                ('status', 'تغيير الحالة'),
                              ])
                                PopupMenuItem(value: k, child: Text(label)),
                            ],
                          )
                        : null,
                  ),
              ]),
            ),
          ]),
        ),
      );
}
