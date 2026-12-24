import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../hearings/data/hearings_timeline_repository.dart';
import '../../../hearings/domain/hearing_timeline_models.dart';
import '../../../../core/notifications/alarm_service.dart';
import '../../../hearings/data/case_repository.dart';
import '../../../hearings/data/reminder_repository.dart';
import '../vault_home_screen.dart';

class HearingsTimelineScreen extends StatefulWidget {
  const HearingsTimelineScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<HearingsTimelineScreen> createState() => _HearingsTimelineScreenState();
}

class _HearingsTimelineScreenState extends State<HearingsTimelineScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final HearingsTimelineRepository _repo =
      HearingsTimelineRepository(widget.open.db, _guard);
  late final ReminderRepository _reminders =
      ReminderRepository(widget.open.db, const MethodChannelAlarmService(),
          guard: widget.open.guard);

  String? _selectedCaseId;
  late Future<List<Map<String, Object?>>> _casesFuture =
      _repo.listCasesSummary();
  Future<List<DetailedHearingRecord>>? _hearingsFuture;
  Future<List<UnifiedCaseTimelineEntry>>? _timelineFuture;

  void _selectCase(String caseId) {
    setState(() {
      _selectedCaseId = caseId;
      _hearingsFuture = _repo.listHearingsForCase(caseId);
      _timelineFuture = _repo.buildCaseTimeline(caseId);
    });
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openScheduleDialog() async {
    final cid = _selectedCaseId;
    if (cid == null) return;
    final dateCtrl = TextEditingController();
    final timeCtrl = TextEditingController();
    final courtCtrl = TextEditingController();
    final circuitCtrl = TextEditingController();
    final judgeCtrl = TextEditingController();
    final purposeCtrl = TextEditingController();
    final requiredCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('جدولة جلسة جديدة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: dateCtrl,
                decoration: const InputDecoration(
                  labelText: 'تاريخ الجلسة (YYYY-MM-DD)',
                ),
              ),
              TextField(
                controller: timeCtrl,
                decoration: const InputDecoration(
                  labelText: 'وقت الجلسة (HH:MM)',
                ),
              ),
              TextField(
                controller: courtCtrl,
                decoration: const InputDecoration(labelText: 'المحكمة'),
              ),
              TextField(
                controller: circuitCtrl,
                decoration: const InputDecoration(labelText: 'الدائرة'),
              ),
              TextField(
                controller: judgeCtrl,
                decoration: const InputDecoration(labelText: 'القاضي'),
              ),
              TextField(
                controller: purposeCtrl,
                decoration: const InputDecoration(labelText: 'سبب الجلسة'),
              ),
              TextField(
                controller: requiredCtrl,
                decoration: const InputDecoration(labelText: 'المطلوب إحضاره'),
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
            child: const Text('حفظ الجلسة'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    try {
      await _repo.scheduleDetailedHearing(
        caseId: cid,
        hearingDate: dateCtrl.text,
        hearingTime: timeCtrl.text,
        courtName: courtCtrl.text,
        circuit: circuitCtrl.text,
        judgeName: judgeCtrl.text,
        purpose: purposeCtrl.text,
        requiredItems: requiredCtrl.text,
      );
      _selectCase(cid);
      _showMsg('تمت جدولة الجلسة وإضافتها إلى السجل الزمني.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  Future<void> _openOutcomeDialog(DetailedHearingRecord h) async {
    var status = h.attendanceStatus;
    final summaryCtrl = TextEditingController(text: h.proceedingsSummary ?? '');
    final adjournCtrl = TextEditingController(text: h.adjournmentReason ?? '');
    final nextDateCtrl = TextEditingController(text: h.nextHearingDate ?? '');

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (dCtx, setInner) => AlertDialog(
          title: const Text('تحديث نتيجة الجلسة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(labelText: 'حالة الحضور'),
                  items: const [
                    DropdownMenuItem(value: 'pending', child: Text('مجدولة')),
                    DropdownMenuItem(value: 'attended', child: Text('تم الحضور')),
                    DropdownMenuItem(value: 'absent', child: Text('غياب')),
                    DropdownMenuItem(value: 'adjourned', child: Text('مؤجلة')),
                  ],
                  onChanged: (v) {
                    if (v != null) setInner(() => status = v);
                  },
                ),
                TextField(
                  controller: summaryCtrl,
                  decoration: const InputDecoration(labelText: 'ما تم في الجلسة'),
                ),
                TextField(
                  controller: adjournCtrl,
                  decoration: const InputDecoration(
                    labelText: 'التأجيل وسببه (إن وُجد)',
                  ),
                ),
                TextField(
                  controller: nextDateCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الموعد القادم (اختياري)',
                  ),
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
              child: const Text('حفظ النتيجة'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    try {
      await _repo.recordHearingOutcome(
        hearingId: h.hearingId,
        attendanceStatus: status,
        proceedingsSummary: summaryCtrl.text,
        adjournmentReason: adjournCtrl.text,
        nextHearingDate: nextDateCtrl.text,
      );
      _selectCase(h.caseId);
      _showMsg('تم تحديث نتيجة الجلسة والسجل الزمني.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  Future<void> _openRescheduleDialog(DetailedHearingRecord h) async {
    final date = await askDialog(context, 'التاريخ الجديد (YYYY-MM-DD)');
    if (date == null || !mounted) return;
    final time = await askDialog(context, 'الوقت الجديد (HH:MM) — اختياري');
    if (time == null || !mounted) return;
    final reason = await askDialog(context, 'سبب تغيير الموعد');
    if (reason == null) return;
    try {
      await _repo.rescheduleDetailedHearing(
        hearingId: h.hearingId,
        newDate: date,
        newTime: time,
        reason: reason,
      );
      final cancelled = await _reminders.cancelForHearing(h.hearingId);
      _selectCase(h.caseId);
      _showMsg(cancelled > 0
          ? 'تغير الموعد وأُلغي تذكيره القديم. أضف تذكيراً جديداً.'
          : 'تغير موعد الجلسة وحُفظ الموعد السابق في السجل.');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    }
  }

  Future<void> _addHearingReminder(DetailedHearingRecord h) async {
    final time = h.hearingTime?.trim() ?? '';
    final at = DateTime.tryParse(
      '${h.hearingDate.split('T').first} ${time.isEmpty ? '08:00' : time}',
    );
    if (at == null) {
      _showMsg('تاريخ الجلسة أو وقتها بصيغة غير صالحة.');
      return;
    }
    final hours = int.tryParse(
      (await askDialog(context, 'التنبيه قبل الجلسة بكم ساعة؟ (مثال: 24)') ?? '').trim(),
    );
    if (hours == null || hours < 0) return;
    final fireAt = at.subtract(Duration(hours: hours)).toUtc();
    try {
      if (!fireAt.isAfter(DateTime.now().toUtc())) {
        throw const ValidationError('وقت التذكير يجب أن يكون في المستقبل.');
      }
      final taskId = await CaseRepository(widget.open.db, _guard).addTask(
        title: 'تذكير بجلسة ${h.hearingDate}',
        dueAtUtc: fireAt.toIso8601String(),
        linkedEntityType: 'hearing',
        linkedEntityId: h.hearingId,
      );
      final res = await _reminders.schedule(taskId: taskId, fireAtUtc: fireAt);
      _showMsg(res.exact ? 'جُدول تذكير الجلسة.' : 'جُدول تذكير تقريبي (إذن المنبه الدقيق غير مفعل).');
    } on AppError catch (e) {
      _showMsg(e.messageAr);
    } catch (_) {
      _showMsg('تعذرت جدولة التذكير.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الجلسات والسجل الزمني'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'جدول الجلسات'),
              Tab(text: 'السجل الزمني (Timeline)'),
            ],
          ),
        ),
        floatingActionButton: _selectedCaseId == null
            ? null
            : FloatingActionButton.extended(
                onPressed: _openScheduleDialog,
                icon: const Icon(Icons.event_available),
                label: const Text('جلسة جديدة'),
              ),
        body: FutureBuilder<List<Map<String, Object?>>>(
          future: _casesFuture,
          builder: (_, snap) {
            final cases = snap.data ?? const <Map<String, Object?>>[];
            if (cases.isEmpty) {
              return const Center(
                child: Text('أنشئ قضية أولاً لجدولة الجلسات وعرض السجل الزمني.'),
              );
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: DropdownButtonFormField<String>(
                    value: _selectedCaseId,
                    decoration: const InputDecoration(labelText: 'اختر القضية'),
                    items: [
                      for (final c in cases)
                        DropdownMenuItem(
                          value: c['case_id']! as String,
                          child: Text((c['subject'] as String?) ?? ''),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) _selectCase(v);
                    },
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _hearingsFuture == null
                          ? const Center(child: Text('اختر قضية لعرض الجلسات.'))
                          : FutureBuilder<List<DetailedHearingRecord>>(
                              future: _hearingsFuture,
                              builder: (_, hSnap) {
                                final list = hSnap.data ??
                                    const <DetailedHearingRecord>[];
                                if (list.isEmpty) {
                                  return const Center(
                                    child: Text('لا توجد جلسات مجدولة بعد.'),
                                  );
                                }
                                return ListView.builder(
                                  itemCount: list.length,
                                  itemBuilder: (_, i) {
                                    final h = list[i];
                                    return Card(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 4,
                                      ),
                                      child: ListTile(
                                        leading: const Icon(Icons.event_note),
                                        title: Text(
                                          '${h.hearingDate} ${h.hearingTime ?? ''} — ${h.purpose ?? 'جلسة'}',
                                        ),
                                        subtitle: Text(
                                          '${h.courtName ?? ''} ${h.circuit ?? ''} ${h.judgeName ?? ''}\n'
                                          'الحالة: ${DetailedHearingRecord.attendanceLabelAr(h.attendanceStatus)}'
                                          '${h.nextHearingDate != null && h.nextHearingDate!.isNotEmpty ? ' | القادم: ${h.nextHearingDate}' : ''}',
                                        ),
                                        onTap: () => _openOutcomeDialog(h),
                                        trailing: PopupMenuButton<String>(
                                          onSelected: (v) {
                                            if (v == 'move') _openRescheduleDialog(h);
                                            if (v == 'remind') _addHearingReminder(h);
                                          },
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(value: 'move', child: Text('تغيير الموعد')),
                                            PopupMenuItem(value: 'remind', child: Text('إضافة تذكير')),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                      _timelineFuture == null
                          ? const Center(
                              child: Text('اختر قضية لعرض السجل الزمني.'),
                            )
                          : FutureBuilder<List<UnifiedCaseTimelineEntry>>(
                              future: _timelineFuture,
                              builder: (_, tSnap) {
                                final list = tSnap.data ??
                                    const <UnifiedCaseTimelineEntry>[];
                                if (list.isEmpty) {
                                  return const Center(
                                    child: Text('السجل الزمني فارغ بعد.'),
                                  );
                                }
                                return ListView.builder(
                                  itemCount: list.length,
                                  itemBuilder: (_, i) {
                                    final e = list[i];
                                    return ListTile(
                                      leading: Icon(
                                        e.sourceType == 'hearing'
                                            ? Icons.event
                                            : Icons.history,
                                      ),
                                      title: Text(e.details),
                                      subtitle: Text(e.occurredAt),
                                    );
                                  },
                                );
                              },
                            ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
