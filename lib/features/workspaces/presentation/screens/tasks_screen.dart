import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/notifications/alarm_service.dart';
import '../../../../core/permissions/rbac.dart';
import '../../../../core/security/app_error.dart';
import '../../../hearings/data/case_repository.dart';
import '../../../hearings/data/reminder_repository.dart';
import '../../../hearings/domain/models.dart';
import '../vault_home_screen.dart';

/// عرض وقت مخزن بصيغة UTC بالتوقيت المحلي للجهاز.
String formatLocalTime(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

/// قائمة المهام: إضافة وإكمال وإعادة فتح (FR-010).
class TasksScreen extends StatefulWidget {
  const TasksScreen({
    super.key,
    required this.open,
    this.alarms = const MethodChannelAlarmService(),
  });

  final OpenVault open;
  final AlarmService alarms;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  late final PermissionGuard _guard = widget.open.guard;
  late final CaseRepository _tasks = CaseRepository(widget.open.db, _guard);
  late final ReminderRepository _reminders =
      ReminderRepository(widget.open.db, widget.alarms, guard: _guard);
  late Future<List<TaskRecord>> _future = _tasks.listTasks();
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    String? error;
    try {
      await action();
    } on AppError catch (e) {
      error = e.messageAr;
    } catch (_) {
      error = 'فشلت العملية';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _future = _tasks.listTasks();
    });
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _add() async {
    final title = await askDialog(context, 'عنوان المهمة');
    if (title == null || title.trim().isEmpty || !mounted) return;
    await _run(() async {
      await _tasks.addTask(title: title);
    });
  }

  @override
  Widget build(BuildContext context) {
    final canManage = _guard.can(AppPermission.taskManage);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('المهام')),
        floatingActionButton: canManage
            ? FloatingActionButton.extended(
                onPressed: _busy ? null : _add,
                icon: const Icon(AppIcons.addTask),
                label: const Text('مهمة جديدة'),
              )
            : null,
        body: FutureBuilder<List<TaskRecord>>(
          future: _future,
          builder: (_, snap) {
            if (snap.hasError) return const Center(child: Text('تعذر تحميل المهام.'));
            final tasks = snap.data;
            if (tasks == null) return const Center(child: CircularProgressIndicator());
            if (tasks.isEmpty) return const EmptyState(art: Art.bell, area: Area.work, title: 'لا توجد مهام بعد.');
            return ListView(
              children: [
                for (final t in tasks)
                  CheckboxListTile(
                    value: t.status == 'done',
                    title: Text(t.title),
                    subtitle: t.dueAt == null ? null : Text(formatLocalTime(t.dueAt!)),
                    onChanged: (!canManage || _busy)
                        ? null
                        : (v) => _run(() => _reminders.setTaskDone(t.taskId, done: v ?? false)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
