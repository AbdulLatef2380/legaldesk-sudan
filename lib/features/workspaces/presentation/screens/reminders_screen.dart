import '../../../../core/theme/device_prefs.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/notifications/alarm_service.dart';
import '../../../hearings/data/case_repository.dart';
import '../../../hearings/data/reminder_repository.dart';
import '../vault_home_screen.dart';
import 'tasks_screen.dart';
import '../../../documents/presentation/document_extras.dart';
import '../../../reminders/data/reminders_repository.dart' as adv;
import '../../../reminders/domain/reminder_models.dart' as model;

/// شاشة التذكيرات المحلية والمنبه الدقيق (Android 12+ exact alarm).
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({
    super.key,
    required this.open,
    this.alarms = const MethodChannelAlarmService(),
  });

  final OpenVault open;
  final AlarmService alarms;

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final CaseRepository _caseRepo = CaseRepository(widget.open.db, _guard);
  late final ReminderRepository _remindersRepo =
      ReminderRepository(widget.open.db, widget.alarms, guard: _guard);

  bool _busy = false;
  bool _exactAllowed = false;
  late Future<List<ReminderRecord>> _remindersFuture = _remindersRepo.listAll();

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final allowed = await widget.alarms.canScheduleExactAlarms();
    if (mounted) setState(() => _exactAllowed = allowed);
  }

  void _refresh() {
    _remindersFuture = _remindersRepo.listAll();
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    String? msg;
    try {
      msg = await action();
    } on AppError catch (e) {
      msg = e.messageAr;
    } catch (_) {
      msg = 'فشلت العملية';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refresh();
    });
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  late final adv.RemindersRepository _advanced =
      adv.RemindersRepository(widget.open.db, _guard, actorId: widget.open.userId);

  Future<void> _scheduleDeadline() async {
    final title = await askDialog(context, 'عنوان الموعد');
    if (title == null || title.trim().isEmpty || !mounted) return;
    final day = await showDatePicker(
        context: context,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 730)));
    if (day == null || !mounted) return;
    final time =
        await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (time == null) return;
    await _run(() async {
      final due = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      if (!due.isAfter(DateTime.now())) return 'الموعد يجب أن يكون في المستقبل.';
      await _advanced.scheduleTaskReminders(
          title: title, dueAtUtc: due.toUtc(), type: model.ReminderType.legalDeadline);
      await _remindersRepo.rescheduleAll();
      return 'حُفظ الموعد مع تنبيهاته المسبقة.';
    });
  }

  Future<void> _snooze(String reminderId) => _run(() async {
        final minutes = DevicePrefs.snoozeMinutes;
        await _advanced.snoozeReminder(reminderId, minutes: minutes);
        await _remindersRepo.rescheduleAll();
        return 'أُجل التذكير $minutes دقيقة.';
      });

  /// التكرار يُنشأ كتذكيرات منفصلة بعدد محدود، فيعمل دون فتح التطبيق.
  Future<void> _scheduleRepeating() async {
    final title = await askDialog(context, 'عنوان التذكير المتكرر');
    if (title == null || title.trim().isEmpty || !mounted) return;
    final rule = await choose(context, 'التكرار',
        const [('daily', 'يومياً (30 مرة)'), ('weekly', 'أسبوعياً (12 مرة)'), ('monthly', 'شهرياً (12 مرة)')]);
    if (rule == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (time == null) return;
    await _run(() async {
      final now = DateTime.now();
      final taskId = await _caseRepo.addTask(title: title.trim());
      // يبدأ من الغد؛ الشهري يُقيد بآخر يوم في الشهر القصير.
      for (var i = 1; i <= (rule == 'daily' ? 30 : 12); i++) {
        var day = now.day + i * (rule == 'weekly' ? 7 : 1);
        var month = now.month;
        if (rule == 'monthly') {
          month = now.month + i;
          final last = DateTime(now.year, month + 1, 0).day;
          day = now.day > last ? last : now.day;
        }
        await _remindersRepo.schedule(
          taskId: taskId,
          fireAtUtc: DateTime(now.year, month, day, time.hour, time.minute).toUtc(),
          repeatRule: rule,
        );
      }
      return 'جُدول التذكير المتكرر.';
    });
  }

  Future<void> _scheduleQuickReminder() async {
    final title = await askDialog(context, 'عنوان المهمة المرتبطة بالتذكير');
    if (title == null || title.trim().isEmpty) return;
    final minsRaw = await askDialog(context, 'التنبيه بعد كم دقيقة؟ (مثال: 60)');
    final mins = int.tryParse((minsRaw ?? '').trim());
    if (mins == null || mins <= 0) return;

    await _run(() async {
      final taskId = await _caseRepo.addTask(title: title.trim());
      final fireAt = DateTime.now().toUtc().add(Duration(minutes: mins));
      final res = await _remindersRepo.schedule(
        taskId: taskId,
        fireAtUtc: fireAt,
      );
      if (res.exact) return 'جُدول منبه دقيق بعد $mins دقيقة.';
      return 'جُدول منبه غير دقيق (يلزم تفعيل إذن المنبه الدقيق من الإعدادات).';
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PaneAppBar(
          title: const Text('التذكيرات المحلية'),
          actions: [
            IconButton(
              tooltip: 'المهام',
              icon: const Icon(AppIcons.checklist),
              onPressed: _busy
                  ? null
                  : () async {
                      await Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => TasksScreen(open: widget.open, alarms: widget.alarms),
                      ));
                      if (mounted) setState(_refresh);
                    },
            ),
            IconButton(
              tooltip: 'تذكير متكرر',
              icon: const Icon(AppIcons.repeat),
              onPressed: _busy ? null : _scheduleRepeating,
            ),
            IconButton(
              tooltip: 'الصوت والاهتزاز',
              icon: const Icon(AppIcons.volumeUp),
              onPressed: () => platformChannel.invokeMethod('notificationSettings'),
            ),
            IconButton(
              tooltip: 'موعد بتنبيهات مسبقة',
              icon: const Icon(AppIcons.event),
              onPressed: _busy ? null : _scheduleDeadline,
            ),
            IconButton(
              tooltip: 'إعدادات المنبه الدقيق',
              icon: Icon(_exactAllowed ? AppIcons.alarmOn : AppIcons.alarmOff),
              onPressed: () async {
                await widget.alarms.openExactAlarmSettings();
                await _checkPermission();
              },
            ),
          ],
        ),
        body: _busy
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (!_exactAllowed)
                    MaterialBanner(
                      content: const Text(
                        'صلاحية المنبه الدقيق (exact alarm) غير مفعلة؛ ستعمل التذكيرات كمنبهات تقريبية.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () async {
                            await widget.alarms.openExactAlarmSettings();
                            await _checkPermission();
                          },
                          child: const Text('فتح الإعدادات'),
                        ),
                      ],
                    ),
                  Expanded(
                    child: FutureBuilder<List<ReminderRecord>>(
                      future: _remindersFuture,
                      builder: (_, snap) {
                        final list = snap.data ?? const <ReminderRecord>[];
                        if (list.isEmpty) {
                          return const EmptyState(art: Art.bell, area: Area.work, title: 'لا توجد تذكيرات مجدولة بعد.', hint: 'أنشئ تذكيراً ليصلك التنبيه في وقته.');
                        }
                        return ListView(
                          children: [
                            for (final r in list)
                              ListTile(
                                leading: Icon(
                                  r.enabled ? AppIcons.alarm : AppIcons.alarmOff,
                                ),
                                title: Text(r.taskTitle ?? 'تذكير'),
                                subtitle: Text(
                                  '${formatLocalTime(r.fireAt)} — '
                                  '${r.channel == 'exact_alarm' ? 'منبه دقيق' : 'منبه تقريبي'} — '
                                  '${r.enabled ? 'مفعل' : 'ملغى'}',
                                ),
                                trailing: r.enabled
                                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                                        IconButton(
                                          tooltip: 'تم الاطلاع',
                                          icon: const Icon(AppIcons.checkCircleOutline),
                                          onPressed: () => _run(() async {
                                            // يلغي المنبه في Android ثم يسجل من اطّلع.
                                            await _remindersRepo.cancel(r.reminderId);
                                            await _advanced.acknowledgeReminder(r.reminderId);
                                            return 'سُجل الاطلاع على التنبيه.';
                                          }),
                                        ),
                                        IconButton(
                                          tooltip: 'تأجيل 15 دقيقة',
                                          icon: const Icon(AppIcons.snooze),
                                          onPressed: () => _snooze(r.reminderId),
                                        ),
                                        IconButton(
                                          tooltip: 'إلغاء',
                                          icon: const Icon(AppIcons.cancelOutlined),
                                          onPressed: () => _run(() async {
                                            await _remindersRepo.cancel(r.reminderId);
                                            return 'تم إلغاء التذكير.';
                                          }),
                                        ),
                                      ])
                                    : null,
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _busy ? null : _scheduleQuickReminder,
          icon: const Icon(AppIcons.addAlarm),
          label: const Text('تذكير جديد'),
        ),
      );
}
