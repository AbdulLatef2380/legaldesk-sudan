import '../../../core/format/display_format.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../core/permissions/rbac.dart';
import '../../court_cases/detail/domain/case_detail_models.dart';
import '../data/structured_hearing_minutes_repository.dart';
import '../domain/structured_minute_models.dart';
import 'dialogs.dart';

/// محاضر الجلسات: مسودة ← اعتماد ← تصحيح بنسخة جديدة.
class HearingMinutesScreen extends StatefulWidget {
  const HearingMinutesScreen({
    super.key,
    required this.repository,
    required this.guard,
    required this.caseId,
    required this.caseNumber,
    required this.hearings,
  });
  final StructuredHearingMinutesRepository repository;
  final PermissionGuard guard;
  final String caseId;
  final String caseNumber;
  final List<CaseHearingDetail> hearings;

  @override
  State<HearingMinutesScreen> createState() => _HearingMinutesScreenState();
}

const _fields = {
  'registry': 'رقم القضية *',
  'date': 'تاريخ الجلسة *',
  'judge': 'اسم القاضي *',
  'attendees': 'الحاضرون',
  'absentees': 'الغائبون',
  'reps': 'ممثلو الأطراف',
  'requests': 'طلبات الأطراف',
  'proceedings': 'ما جرى في الجلسة *',
  'documents': 'المستندات المقدمة',
  'decision': 'قرار المحكمة *',
  'postpone': 'سبب التأجيل',
  'next': 'تاريخ الجلسة القادمة',
};

StructuredMinuteDraftInput _input(Map<String, String> v) => StructuredMinuteDraftInput(
      registryNo: v['registry']!,
      hearingDateUtc: v['date']!,
      judgeName: v['judge']!,
      attendees: v['attendees']!,
      absentees: v['absentees']!,
      partyRepresentatives: v['reps']!,
      partyRequests: v['requests']!,
      proceedings: v['proceedings']!,
      submittedDocuments: v['documents']!,
      courtDecision: v['decision']!,
      postponementReason: v['postpone'],
      nextHearingDateUtc: v['next'],
    );

Map<String, String> _values(StructuredHearingMinute m) => {
      'registry': m.registryNo,
      'date': m.hearingDateUtc,
      'judge': m.judgeName,
      'attendees': m.attendees,
      'absentees': m.absentees,
      'reps': m.partyRepresentatives,
      'requests': m.partyRequests,
      'proceedings': m.proceedings,
      'documents': m.submittedDocuments,
      'decision': m.courtDecision,
      'postpone': m.postponementReason ?? '',
      'next': m.nextHearingDateUtc ?? '',
    };

const _statusAr = {'draft': 'مسودة', 'approved': 'معتمد', 'superseded': 'مستبدَل'};

class _HearingMinutesScreenState extends State<HearingMinutesScreen> {
  late Future<List<StructuredHearingMinute>> _future = _load();
  Future<List<StructuredHearingMinute>> _load() =>
      widget.repository.listMinutesForCase(widget.caseId);

  Future<void> _run(Future<void> Function() action) async {
    await guarded(context, action);
    if (mounted) setState(() {
      _future = _load();
    });
  }

  Future<void> _draft(CaseHearingDetail h) async {
    final v = await askForm(context, 'مسودة محضر', _fields,
        initial: {'registry': widget.caseNumber, 'date': formatWhen(h.scheduledAt)});
    if (v == null) return;
    await _run(() => widget.repository
        .saveDraftVersion(hearingId: h.hearingId, caseId: widget.caseId, input: _input(v)));
  }

  Future<void> _approve(StructuredHearingMinute m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('اعتماد المحضر'),
        content: SingleChildScrollView(child: Text(m.renderPrintableArabic())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('اعتماد')),
        ],
      ),
    );
    if (ok == true) await _run(() => widget.repository.approveVersion(m.minuteId));
  }

  Future<void> _correct(StructuredHearingMinute m) async {
    final v = await askForm(
        context, 'تصحيح محضر معتمد', {..._fields, 'reason': 'سبب التصحيح *'},
        initial: _values(m));
    if (v == null) return;
    await _run(() => widget.repository.createCorrectionVersion(
        approvedMinuteId: m.minuteId,
        correctedInput: _input(v),
        correctionReason: v['reason']!));
  }

  void _view(StructuredHearingMinute m) => showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          content: SingleChildScrollView(child: SelectableText(m.renderPrintableArabic())),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final canDraft = widget.guard.can(AppPermission.hearingMinuteDraft);
    final canApprove = widget.guard.can(AppPermission.hearingMinuteApprove);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('محاضر الجلسات')),
        body: FutureBuilder<List<StructuredHearingMinute>>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) return const Center(child: Text('تعذر تحميل المحاضر.'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            if (widget.hearings.isEmpty) {
              return const Center(child: Text('أضف جلسة للقضية أولاً.'));
            }
            return ListView(children: [
              for (final h in widget.hearings) ...[
                ListTile(
                  title: Text('${h.hearingType} — ${formatWhen(h.scheduledAt)}'),
                  trailing: canDraft
                      ? IconButton(
                          tooltip: 'مسودة جديدة',
                          icon: const Icon(AppIcons.noteAddOutlined),
                          onPressed: () => _draft(h))
                      : null,
                ),
                for (final m in snap.data!.where((m) => m.hearingId == h.hearingId))
                  Card(
                    child: ListTile(
                      title: Text('نسخة ${m.versionNo} — ${_statusAr[m.status] ?? m.status}'),
                      subtitle: Text(m.courtDecision, maxLines: 2, overflow: TextOverflow.ellipsis),
                      onTap: () => _view(m),
                      trailing: !canApprove || m.status == 'superseded'
                          ? null
                          : TextButton(
                              onPressed: () => m.status == 'draft' ? _approve(m) : _correct(m),
                              child: Text(m.status == 'draft' ? 'اعتماد' : 'تصحيح'),
                            ),
                    ),
                  ),
              ],
            ]);
          },
        ),
      ),
    );
  }
}
