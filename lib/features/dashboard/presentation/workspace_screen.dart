import 'package:flutter/material.dart';

import '../../../core/design/app_section.dart';
import '../../../core/design/tokens.dart';
import '../../../core/format/display_format.dart';
import '../../../core/icons/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../court_cases/case_labels.dart';
import '../../onboarding/data/user_profile_store.dart';
import '../data/home_dashboard_repository.dart';
import '../domain/workspace_models.dart';

/// مساحة العمل: ما يحتاجه المحامي الآن فقط، بلا عدادات ولا رسوم.
class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    super.key,
    required this.repository,
    required this.isArabic,
    required this.showCases,
    required this.onOpenCase,
    required this.onOpenReminders,
    required this.onOpenDocuments,
    required this.onOpenTasks,
  });

  final HomeDashboardRepository repository;
  final bool isArabic;

  /// يُخفى قسم القضايا لمن لا يملك الوصول إليها.
  final bool showCases;
  final Future<void> Function(String caseId) onOpenCase;
  final VoidCallback onOpenReminders;
  final VoidCallback onOpenDocuments;

  /// null لمن لا يملك صلاحية المهام.
  final Future<void> Function()? onOpenTasks;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  late Future<WorkspaceSnapshot> _future = widget.repository.loadWorkspace();

  String _t(String ar, String en) => widget.isArabic ? ar : en;

  Future<void> _reload() async {
    final next = widget.repository.loadWorkspace();
    setState(() {
      _future = next;
    });
    await next;
  }

  Future<void> _openCase(String caseId) async {
    await widget.onOpenCase(caseId);
    if (mounted) await _reload();
  }

  Future<void> _openTasks() async {
    await widget.onOpenTasks!();
    if (mounted) await _reload();
  }

  String _today() {
    final d = DateTime.now();
    const ad = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const am = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
    const ed = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const em = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return _t('${ad[d.weekday - 1]}، ${d.day} ${am[d.month - 1]}',
        '${ed[d.weekday - 1]}, ${d.day} ${em[d.month - 1]}');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<WorkspaceSnapshot>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: TextButton(
                onPressed: _reload,
                child: Text(_t('تعذر التحميل. أعد المحاولة.', 'Failed to load. Retry.')),
              ),
            );
          }
          final data = snap.data;
          if (data == null) return const Center(child: CircularProgressIndicator());

          final appointments = _appointments(context, data);
          final tasks = _tasks(context, data);
          final documents = _documents(context, data);
          final cases = widget.showCases ? _cases(context, data) : null;

          return RefreshIndicator(
            onRefresh: _reload,
            child: LayoutBuilder(
              builder: (context, box) => ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                // مسافة سفلية كي لا يغطي زر «إنشاء» آخر سطر.
                padding: const EdgeInsets.fromLTRB(
                    AppSpace.md, AppSpace.md, AppSpace.md, 96),
                children: [
                  if (userDisplayName.value.isNotEmpty)
                    Text(_t('مرحباً، ${userDisplayName.value}', 'Welcome, ${userDisplayName.value}')),
                  Text(_today(), style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: AppSpace.md),
                  if (box.maxWidth >= 700)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Column(children: [appointments, tasks])),
                        const SizedBox(width: AppSpace.md),
                        Expanded(
                          child: Column(children: [documents, if (cases != null) cases]),
                        ),
                      ],
                    )
                  else ...[
                    appointments,
                    const SizedBox(height: AppSpace.sm),
                    tasks,
                    const SizedBox(height: AppSpace.sm),
                    documents,
                    if (cases != null) ...[
                      const SizedBox(height: AppSpace.sm),
                      cases,
                    ],
                  ],
                ],
              ),
            ),
          );
        },
      );

  Widget _list(BuildContext context, String empty, List<Widget> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
              child: Text(empty, style: Theme.of(context).textTheme.bodySmall),
            )
          else
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const Divider(),
              row,
            ],
        ],
      );

  Widget _row({
    required String title,
    String? subtitle,
    Color? subtitleColor,
    VoidCallback? onTap,
  }) =>
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: subtitle == null
            ? null
            : Text(subtitle,
                style: subtitleColor == null ? null : TextStyle(color: subtitleColor)),
        onTap: onTap,
      );

  Widget _appointments(BuildContext context, WorkspaceSnapshot data) => AppSection(
        title: _t('المواعيد القادمة', 'Upcoming'),
        icon: AppIcons.eventOutlined,
        iconColor: context.palette.work,
        boxed: true,
        child: _list(
          context,
          _t('لا مواعيد قادمة.', 'Nothing scheduled.'),
          [
            for (final a in data.appointments.where((a) => widget.showCases || !a.isHearing))
              _row(
                title: a.title,
                subtitle: [
                  a.isHearing ? _t('جلسة', 'Hearing') : _t('موعد', 'Deadline'),
                  formatWhen(a.at),
                ].join(' · '),
                onTap: a.caseId != null
                    ? () => _openCase(a.caseId!)
                    : widget.onOpenReminders,
              ),
          ],
        ),
      );

  Widget _tasks(BuildContext context, WorkspaceSnapshot data) => AppSection(
        title: _t('المهام المستحقة', 'Due tasks'),
        icon: AppIcons.taskAltOutlined,
        iconColor: context.palette.work,
        trailing: widget.onOpenTasks == null
            ? null
            : TextButton(onPressed: _openTasks, child: Text(_t('كل المهام', 'All tasks'))),
        child: _list(
          context,
          _t('لا مهام مستحقة اليوم.', 'No tasks due today.'),
          [
            for (final t in data.dueTasks)
              _row(
                title: t.title,
                subtitle: t.overdue
                    ? '${_t('متأخرة', 'Overdue')} · ${formatWhen(t.dueAt)}'
                    : '${_t('اليوم', 'Today')} · ${formatWhen(t.dueAt)}',
                subtitleColor: t.overdue ? context.palette.urgent : null,
                onTap: widget.onOpenTasks == null ? null : _openTasks,
              ),
          ],
        ),
      );

  Widget _documents(BuildContext context, WorkspaceSnapshot data) => AppSection(
        title: _t('آخر المستندات', 'Recent documents'),
        icon: AppIcons.descriptionOutlined,
        iconColor: context.palette.docs,
        child: _list(
          context,
          _t('لا مستندات بعد.', 'No documents yet.'),
          [
            for (final d in data.recentDocuments)
              _row(
                title: d.title,
                subtitle: formatWhen(d.timestampIso!),
                onTap: widget.onOpenDocuments,
              ),
          ],
        ),
      );

  Widget _cases(BuildContext context, WorkspaceSnapshot data) => AppSection(
        title: _t('آخر القضايا', 'Recent cases'),
        icon: AppIcons.folderOpen,
        iconColor: context.palette.work,
        child: _list(
          context,
          _t('لا قضايا بعد.', 'No cases yet.'),
          [
            for (final c in data.recentCases)
              _row(
                title: c.title,
                subtitle: [
                  caseDomainLabel(c.domainCode, widget.isArabic),
                  caseStatusLabel(c.statusCode, widget.isArabic),
                ].join(' · '),
                onTap: () => _openCase(c.caseId),
              ),
          ],
        ),
      );
}
