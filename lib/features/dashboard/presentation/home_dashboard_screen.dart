import 'package:legaldesk/core/design/tokens.dart';
import 'package:legaldesk/core/design/app_section.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../onboarding/data/user_profile_store.dart';
import '../data/home_dashboard_repository.dart';
import '../domain/home_dashboard_models.dart';

/// الشاشة الرئيسية المتجاوبة (هاتف / جهاز لوحي) بالعربية RTL مع دعم الإنجليزية LTR (قسم 9.1).
class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({
    super.key,
    required this.repository,
    this.initialArabic = true,
    this.onShortcutSelected,
  });

  final HomeDashboardRepository repository;
  final bool initialArabic;
  final void Function(QuickShortcutId shortcut)? onShortcutSelected;

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  late bool _isArabic = widget.initialArabic;
  late Future<HomeDashboardSnapshot> _snapshotFuture =
      widget.repository.loadSnapshot();

  void _reload() {
    setState(() {
      _snapshotFuture = widget.repository.loadSnapshot();
    });
  }

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void didUpdateWidget(covariant HomeDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialArabic != widget.initialArabic) {
      _isArabic = widget.initialArabic;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: PaneAppBar(
          title: Text(_t('مكتبي', 'My office')),
          actions: [
            if (!ShellScope.of(context))
            TextButton.icon(
              onPressed: () => setState(() => _isArabic = !_isArabic),
              icon: const Icon(AppIcons.language),
              label: Text(_isArabic ? 'EN' : 'عربي'),
            ),
            IconButton(
              tooltip: _t('تحديث', 'Refresh'),
              onPressed: _reload,
              icon: const Icon(AppIcons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<HomeDashboardSnapshot>(
          future: _snapshotFuture,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError || !snap.hasData) {
              return Center(
                child: Text(
                  _t('تعذر تحميل بيانات الشاشة الرئيسية.', 'Failed to load dashboard data.'),
                ),
              );
            }
            final data = snap.data!;
            return LayoutBuilder(
              builder: (context, constraints) {
                final isTablet = constraints.maxWidth >= 700;
                return RefreshIndicator(
                  onRefresh: () async => _reload(),
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildMasthead(data),
                      const SizedBox(height: 16),
                      _buildShortcuts(),
                      const SizedBox(height: 16),
                      if (isTablet)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                children: [
                                  _buildListCard(
                                    _t('جلسات اليوم', "Today's Hearings"),
                                    AppIcons.folderOpen,
                                    data.todayHearings,
                                    area: Area.urgent,
                                    boxed: true,
                                    empty: _t('لا جلسات اليوم.', 'No hearings today.'),
                                  ),
                                  const SizedBox(height: 12),
                                  _buildListCard(
                                    _t('المستندات المضافة حديثاً', 'Recent Documents'),
                                    AppIcons.descriptionOutlined,
                                    data.recentDocuments,
                                    area: Area.docs,
                                    empty: _t('ستظهر هنا المستندات بعد استيرادها.', 'Imported documents will appear here.'),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                children: [
                                  _buildListCard(
                                    _t('المواعيد القادمة', 'Upcoming Deadlines'),
                                    AppIcons.alarmOutlined,
                                    data.upcomingDeadlines,
                                    area: Area.work,
                                    empty: _t('أضف تذكيراً ليظهر موعده هنا.', 'Add a reminder to see its date here.'),
                                  ),
                                  const SizedBox(height: 12),
                                  _buildListCard(
                                    _t('المهام المعلقة', 'Pending Tasks'),
                                    AppIcons.taskAltOutlined,
                                    data.pendingTasks,
                                    area: Area.knowledge,
                                    empty: _t('لا مهام معلقة.', 'No pending tasks.'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _buildListCard(
                          _t('جلسات اليوم', "Today's Hearings"),
                          AppIcons.folderOpen,
                          data.todayHearings,
                          area: Area.urgent,
                          boxed: true,
                          empty: _t('لا جلسات اليوم.', 'No hearings today.'),
                        ),
                        const SizedBox(height: 12),
                        _buildListCard(
                          _t('المواعيد القادمة', 'Upcoming Deadlines'),
                          AppIcons.alarmOutlined,
                          data.upcomingDeadlines,
                          area: Area.work,
                          empty: _t('أضف تذكيراً ليظهر موعده هنا.', 'Add a reminder to see its date here.'),
                        ),
                        const SizedBox(height: 12),
                        _buildListCard(
                          _t('المستندات المضافة حديثاً', 'Recent Documents'),
                          AppIcons.descriptionOutlined,
                          data.recentDocuments,
                          area: Area.docs,
                          empty: _t('ستظهر هنا المستندات بعد استيرادها.', 'Imported documents will appear here.'),
                        ),
                        const SizedBox(height: 12),
                        _buildListCard(
                          _t('المهام المعلقة', 'Pending Tasks'),
                          AppIcons.taskAltOutlined,
                          data.pendingTasks,
                          area: Area.knowledge,
                          empty: _t('لا مهام معلقة.', 'No pending tasks.'),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _buildListCard(
                        _t('آخر العمليات', 'Recent Activity'),
                        AppIcons.history,
                        data.recentActivities,
                        area: Area.system,
                        empty: _t('لم تُسجل عمليات بعد.', 'No activity yet.'),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  static const _ink = kBrandNavy;
  static const _paper = Color(0xFFF5F3ED);
  static const _brass = kBrandGold;

  String _today() {
    final d = DateTime.now();
    const ad = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const am = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
    const ed = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const em = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return _t('${ad[d.weekday - 1]}، ${d.day} ${am[d.month - 1]} ${d.year}',
        '${ed[d.weekday - 1]}, ${d.day} ${em[d.month - 1]} ${d.year}');
  }

  /// ترويسة اليوم: التاريخ وأرقام المكتب في لوح حبري واحد.
  Widget _buildMasthead(HomeDashboardSnapshot data) {
    final figures = [
      (_t('جلسات اليوم', "Today's hearings"), data.todayHearings.length),
      (_t('المهام المعلقة', 'Pending tasks'), data.pendingTasks.length),
      (_t('القضايا النشطة', 'Active cases'), data.activeCasesCount),
      (_t('الملفات القانونية', 'Legal matters'), data.mattersCount),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(AppRadius.card)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (userDisplayName.value.isNotEmpty)
            Text(_t('مرحباً، ${userDisplayName.value}', 'Welcome, ${userDisplayName.value}'),
                style: const TextStyle(color: _paper)),
          Text(_today(),
              style: const TextStyle(color: _paper, fontSize: 21, fontWeight: FontWeight.w700, height: 1.4)),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(width: 40, height: 2, color: _brass),
          ),
          const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, f) in figures.indexed)
                  Expanded(
                    child: Container(
                      padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 12, end: 8),
                      decoration: BoxDecoration(
                        border: i == 0
                            ? null
                            : BorderDirectional(start: BorderSide(color: _paper.withValues(alpha: 0.14))),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${f.$2}',
                              style: const TextStyle(
                                  color: _paper,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w300,
                                  height: 1.2,
                                  fontFeatures: [FontFeature.tabularFigures()])),
                          Text(f.$1,
                              style: TextStyle(color: _paper.withValues(alpha: 0.72), fontSize: 12, height: 1.4)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static (IconData, Area) _shortcutStyle(QuickShortcutId id) => switch (id) {
        QuickShortcutId.importDocument => (AppIcons.uploadFile, Area.docs),
        QuickShortcutId.newLegalDraft => (AppIcons.editDocument, Area.docs),
        QuickShortcutId.courtDocket => (AppIcons.folderOpen, Area.work),
        QuickShortcutId.reminders => (AppIcons.alarmOutlined, Area.work),
        QuickShortcutId.knowledgeLibrary => (AppIcons.menuBookOutlined, Area.knowledge),
        QuickShortcutId.recycleBin => (AppIcons.deleteOutline, Area.system),
      };

  Widget _buildShortcuts() => Builder(
        builder: (context) => AppSection(
          title: _t('ابدأ من هنا', 'Start here'),
          child: Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            children: [
              for (final s in QuickShortcutId.values)
                OutlinedButton.icon(
                  onPressed: () => widget.onShortcutSelected?.call(s),
                  style: OutlinedButton.styleFrom(foregroundColor: context.palette.ink),
                  icon: Icon(
                    _shortcutStyle(s).$1,
                    size: AppIconSize.md,
                    color: context.palette.of(_shortcutStyle(s).$2),
                  ),
                  label: Text(s.label(_isArabic)),
                ),
            ],
          ),
        ),
      );

  Widget _buildListCard(
    String title,
    IconData icon,
    List<DashboardItemSummary> items, {
    required Area area,
    required String empty,
    bool boxed = false,
  }) =>
      Builder(
        builder: (context) => AppSection(
          title: title,
          icon: icon,
          iconColor: context.palette.of(area),
          boxed: boxed,
          trailing: items.isEmpty
              ? null
              : Text('${items.length}', style: Theme.of(context).textTheme.bodySmall),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Divider(),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                  child: Text(empty, style: Theme.of(context).textTheme.bodySmall),
                )
              else
                for (final (i, item) in items.indexed) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.title),
                    subtitle: item.subtitle == null ? null : Text(item.subtitle!),
                    trailing: item.timestampIso == null
                        ? null
                        : Text(
                            item.timestampIso!.length >= 10
                                ? item.timestampIso!.substring(0, 10)
                                : item.timestampIso!,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                  ),
                ],
            ],
          ),
        ),
      );
}
