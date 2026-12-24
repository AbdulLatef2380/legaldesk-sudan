import 'package:legaldesk/core/design/typography.dart';
import 'package:legaldesk/core/design/app_expansion_tile.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../core/storage/saf_service.dart';
import '../../court_registry/presentation/dialogs.dart';
import '../../government_services/data/government_procedures_repository.dart';
import '../../government_services/domain/government_procedures_models.dart';
import '../data/sudan_laws_repository.dart';
import '../domain/sudan_laws_models.dart';

/// إضافة المواد والبحث فيها، وإنشاء المعاملات والتحقق منها.
class LibraryToolsScreen extends StatefulWidget {
  const LibraryToolsScreen({super.key, required this.laws, required this.procedures, this.instrumentId});
  final String? instrumentId;
  final SudanLawsRepository laws;
  final GovernmentProceduresRepository procedures;

  @override
  State<LibraryToolsScreen> createState() => _LibraryToolsScreenState();
}

class _LibraryToolsScreenState extends State<LibraryToolsScreen> {
  String _query = '';
  int _limit = 50;
  Map<String, String> _provenance = {};
  late Future<List<LegalArticleRecord>> _articles = _loadArticles();

  Future<List<LegalArticleRecord>> _loadArticles() async {
    _provenance = await widget.laws.provenance();
    return widget.laws.searchArticles(
        instrumentId: widget.instrumentId, queryText: _query, limit: _limit);
  }
  late Future<List<GovernmentProcedureRecord>> _procs = widget.procedures.searchProcedures();

  void _reload() => setState(() {
        _articles = _loadArticles();
        _procs = widget.procedures.searchProcedures(queryText: _query);
      });

  Future<T?> _pick<T>(String title, List<T> values, String Function(T) label) => showDialog<T>(
        context: context,
        builder: (d) => SimpleDialog(title: Text(title), children: [
          for (final v in values)
            SimpleDialogOption(onPressed: () => Navigator.pop(d, v), child: Text(label(v))),
        ]),
      );

  Future<void> _addArticle() async {
    final list = await widget.laws.listInstruments();
    if (!mounted) return;
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حمّل فهرس القوانين من المكتبة أولاً.')));
      return;
    }
    final law = await _pick('القانون', list, (m) => '${m['official_title']}');
    if (law == null || !mounted) return;
    final v = await askForm(context, 'مادة جديدة',
        const {'no': 'رقم المادة *', 'heading': 'العنوان', 'body': 'النص *'});
    if (v == null || !mounted) return;
    await guarded(context, () async {
      await widget.laws.addArticle(
        instrumentId: law['instrument_id']! as String,
        sourceId: law['source_id']! as String,
        articleNo: v['no']!,
        heading: v['heading'],
        body: v['body']!,
      );
    });
    if (mounted) _reload();
  }

  Future<void> _import() async {
    await guarded(context, () async {
      final file = await const MethodChannelSafService().pickDocument();
      if (file == null) return;
      final r = await widget.laws.importPackage(file.bytes);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('أُضيفت ${r.added} مادة، وتُخطيت ${r.skipped} موجودة.')));
      }
    });
    if (mounted) _reload();
  }

  Future<void> _review(LegalArticleRecord a) async {
    final status = await _pick('حالة المراجعة', LegalReviewStatus.values, (s) => s.labelAr);
    if (status == null || !mounted) return;
    await guarded(context, () async {
      await widget.laws.updateReviewAndNotes(articleId: a.articleId, reviewStatus: status);
    });
    if (mounted) _reload();
  }

  Future<void> _addProcedure() async {
    final cat = await _pick('الفئة', GovernmentProcedureCategory.values, (c) => c.labelAr);
    if (cat == null || !mounted) return;
    final v = await askForm(context, 'معاملة جديدة', const {
      'name': 'اسم المعاملة *',
      'authority': 'الجهة المختصة *',
      'purpose': 'الغرض',
      'steps': 'الخطوات (سطر لكل خطوة)',
    });
    if (v == null || !mounted) return;
    await guarded(context, () async {
      await widget.procedures.createProcedure(
        category: cat,
        procedureName: v['name']!,
        competentAuthority: v['authority']!,
        purpose: v['purpose'],
        steps: v['steps']!.split('\n').where((s) => s.trim().isNotEmpty).toList(),
      );
    });
    if (mounted) _reload();
  }

  Future<void> _verify(GovernmentProcedureRecord p) async {
    final sources = await widget.laws.listSources();
    if (!mounted) return;
    final source = await _pick('المصدر الذي تم التحقق منه', sources, (s) => s.$2);
    if (source == null || !mounted) return;
    await guarded(context, () async {
      await widget.procedures.markVerified(
        guideId: p.guideId,
        sourceId: source.$1,
        verifiedAtIso: DateTime.now().toUtc().toIso8601String(),
      );
    });
    if (mounted) _reload();
  }

  Widget _list<T>(Future<List<T>> future, Widget Function(T) tile, VoidCallback onAdd) =>
      FutureBuilder<List<T>>(
        future: future,
        builder: (_, snap) => ListView(children: [
          TextButton.icon(onPressed: onAdd, icon: const Icon(AppIcons.add), label: const Text('إضافة')),
          if (snap.hasError) const ListTile(title: Text('تعذر التحميل.')),
          for (final x in snap.data ?? <T>[]) tile(x),
          if (T == LegalArticleRecord && (snap.data?.length ?? 0) >= _limit)
            TextButton(
              onPressed: () {
                _limit += 50;
                _reload();
              },
              child: const Text('عرض المزيد'),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: TextField(
                decoration: const InputDecoration(hintText: 'بحث'),
                onSubmitted: (q) {
                  _query = q.trim();
                  _limit = 50;
                  _reload();
                },
              ),
              actions: [
                IconButton(
                  tooltip: 'استيراد مواد (JSON)',
                  icon: const Icon(AppIcons.uploadFile),
                  onPressed: _import,
                ),
              ],
              bottom: const TabBar(tabs: [Tab(text: 'المواد'), Tab(text: 'المعاملات')]),
            ),
            body: TabBarView(children: [
              _list<LegalArticleRecord>(
                _articles,
                (a) => AppExpansionTile(
                  title: Text('${a.lawTitle} — مادة ${a.articleNo}'),
                  subtitle: Text(_provenance[a.articleId] ?? a.sourceTitle),
                  children: [
                    Padding(padding: const EdgeInsets.all(12), child: SelectableText(a.body, style: AppType.legal(context))),
                    TextButton(onPressed: () => _review(a), child: const Text('حالة المراجعة')),
                  ],
                ),
                _addArticle,
              ),
              _list<GovernmentProcedureRecord>(
                _procs,
                (p) => ListTile(
                  title: Text(p.procedureName),
                  subtitle: Text('${p.competentAuthority} • ${p.verificationStatus.labelAr}\n'
                      'المصدر: ${p.sourceTitle ?? 'غير محدد'}\n'
                      'تاريخ المراجعة: ${p.lastVerifiedAt?.split('T').first ?? 'لم تُراجع'}'),
                  trailing: TextButton(onPressed: () => _verify(p), child: const Text('تحقق')),
                ),
                _addProcedure,
              ),
            ]),
          ),
        ),
      );
}
