import '../../../core/permissions/rbac.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../data/judge_docket_repository.dart';
import '../../documents/presentation/document_extras.dart';
import '../../court_registry/presentation/dialogs.dart';
import '../domain/judge_docket_models.dart';

/// شاشة جدول القضايا المسندة للقاضي (واجهة عربية RTL مستقلة عن واجهة المحامي).
/// تعرض الأعمدة: رقم القضية | النوع | الجلسة | الحالة،
/// مع التصفية حسب: اليوم، الأسبوع، الشهر، المحكمة، الدائرة،
/// القضايا المؤجلة، القضايا التي تنتظر إجراءً، والقضايا المكتملة.
class JudgeDocketScreen extends StatefulWidget {
  const JudgeDocketScreen({
    super.key,
    required this.repository,
    required this.guard,
    this.assignedJudgeRef,
    this.onOpenCase,
  });

  final JudgeDocketRepository repository;
  final PermissionGuard guard;
  final String? assignedJudgeRef;
  final ValueChanged<String>? onOpenCase;

  @override
  State<JudgeDocketScreen> createState() => _JudgeDocketScreenState();
}

class _JudgeDocketScreenState extends State<JudgeDocketScreen> {
  static const List<String> _arabicMonths = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  JudgeDocketTimeScope _timeScope = JudgeDocketTimeScope.all;
  JudgeDocketStatusFilter _statusFilter = JudgeDocketStatusFilter.all;
  String? _selectedCourtId;
  String? _selectedCircuit;

  bool _loading = true;
  String? _error;
  List<JudgeDocketRow> _rows = const [];
  JudgeDocketCounts? _counts;
  List<Map<String, Object?>> _courts = const [];
  List<String> _circuits = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final filter = JudgeDocketFilter(
        assignedJudgeRef: widget.assignedJudgeRef,
        timeScope: _timeScope,
        statusFilter: _statusFilter,
        courtId: _selectedCourtId,
        circuitName: _selectedCircuit,
      );
      _lastFilter = filter;
      final rows = await widget.repository.listDocket(filter);
      final counts = await widget.repository.docketCounts(
        assignedJudgeRef: widget.assignedJudgeRef,
        courtId: _selectedCourtId,
        circuitName: _selectedCircuit,
      );
      final courts = await widget.repository.availableCourts();
      final circuits =
          await widget.repository.availableCircuits(courtId: _selectedCourtId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _counts = counts;
        _courts = courts;
        _circuits = circuits;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  String _formatHearingDate(String? isoUtc) {
    if (isoUtc == null || isoUtc.trim().isEmpty) return 'غير محددة';
    final dt = DateTime.tryParse(isoUtc.trim())?.toLocal();
    if (dt == null) return isoUtc;
    return '${dt.day} ${_arabicMonths[dt.month - 1]}';
  }

  JudgeDocketFilter? _lastFilter;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: PaneAppBar(
          title: const Text('جدول القضايا المسندة للقاضي'),
          actions: [
            IconButton(
              tooltip: 'تصدير CSV',
              icon: const Icon(AppIcons.saveAlt),
              onPressed: () => guarded(context, () async {
                final filter = _lastFilter;
                if (filter == null) return;
                await saveCsv(widget.guard, 'judge-docket.csv', await widget.repository.exportDocketCsv(filter));
              }),
            ),
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(AppIcons.refresh),
              onPressed: _load,
            ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // تصفية زمنية: الكل / اليوم / الأسبوع / الشهر
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final scope in JudgeDocketTimeScope.values)
                    ChoiceChip(
                      label: Text(_labelWithTimeCount(scope)),
                      selected: _timeScope == scope,
                      onSelected: (_) {
                        setState(() => _timeScope = scope);
                        _load();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              // تصفية الحالة: الكل / المؤجلة / تنتظر إجراءً / المكتملة
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final st in JudgeDocketStatusFilter.values)
                    ChoiceChip(
                      label: Text(_labelWithStatusCount(st)),
                      selected: _statusFilter == st,
                      onSelected: (_) {
                        setState(() => _statusFilter = st);
                        _load();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // تصفية المحكمة والدائرة
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(icon: const Icon(AppIcons.expandMore), 
                      initialValue: _selectedCourtId,
                      decoration: const InputDecoration(
                        labelText: 'المحكمة',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('جميع المحاكم'),
                        ),
                        for (final c in _courts)
                          DropdownMenuItem<String?>(
                            value: c['court_id'] as String?,
                            child: Text(
                              (c['court_name'] as String?) ??
                                  (c['court_id'] as String? ?? ''),
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        setState(() {
                          _selectedCourtId = val;
                          _selectedCircuit = null;
                        });
                        _load();
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String?>(icon: const Icon(AppIcons.expandMore), 
                      initialValue: _selectedCircuit,
                      decoration: const InputDecoration(
                        labelText: 'الدائرة',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('جميع الدوائر'),
                        ),
                        for (final circ in _circuits)
                          DropdownMenuItem<String?>(
                            value: circ,
                            child: Text(circ),
                          ),
                      ],
                      onChanged: (val) {
                        setState(() => _selectedCircuit = val);
                        _load();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // محتوى الجدول: تحميل / خطأ / فراغ / بيانات
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  String _labelWithTimeCount(JudgeDocketTimeScope scope) {
    final c = _counts;
    if (c == null) return scope.labelAr;
    switch (scope) {
      case JudgeDocketTimeScope.all:
        return '${scope.labelAr} (${c.total})';
      case JudgeDocketTimeScope.today:
        return '${scope.labelAr} (${c.today})';
      case JudgeDocketTimeScope.thisWeek:
        return '${scope.labelAr} (${c.thisWeek})';
      case JudgeDocketTimeScope.thisMonth:
        return '${scope.labelAr} (${c.thisMonth})';
    }
  }

  String _labelWithStatusCount(JudgeDocketStatusFilter filter) {
    final c = _counts;
    if (c == null) return filter.labelAr;
    switch (filter) {
      case JudgeDocketStatusFilter.all:
        return filter.labelAr;
      case JudgeDocketStatusFilter.postponed:
        return '${filter.labelAr} (${c.postponed})';
      case JudgeDocketStatusFilter.awaitingAction:
        return '${filter.labelAr} (${c.awaitingAction})';
      case JudgeDocketStatusFilter.completed:
        return '${filter.labelAr} (${c.completed})';
    }
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Text(
          'تعذر تحميل جدول القضايا: $_error',
          textAlign: TextAlign.center,
        ),
      );
    }
    if (_rows.isEmpty) {
      return const EmptyState(art: Art.caseFile, area: Area.work, title: 'لا توجد قضايا مطابقة لمعايير التصفية الحالية.', hint: 'غيّر معايير التصفية لعرض قضايا أخرى.');
    }
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('رقم القضية')),
            DataColumn(label: Text('النوع')),
            DataColumn(label: Text('الجلسة')),
            DataColumn(label: Text('الحالة')),
          ],
          rows: [
            for (final r in _rows)
              DataRow(
                onSelectChanged: widget.onOpenCase == null
                    ? null
                    : (_) => widget.onOpenCase!(r.caseId),
                cells: [
                  DataCell(Text(r.registryNo)),
                  DataCell(Text(r.displayTypeAr)),
                  DataCell(Text(_formatHearingDate(r.nextHearingAtUtc))),
                  DataCell(Text(r.displayStatusAr)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
