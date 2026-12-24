import 'package:flutter/material.dart';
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
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_t('لوحة التحكم — LegalDesk Sudan', 'Dashboard — LegalDesk Sudan')),
          actions: [
            TextButton.icon(
              onPressed: () => setState(() => _isArabic = !_isArabic),
              icon: const Icon(Icons.language),
              label: Text(_isArabic ? 'EN' : 'عربي'),
            ),
            IconButton(
              tooltip: _t('تحديث', 'Refresh'),
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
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
                      _buildKpiSection(data, isTablet),
                      const SizedBox(height: 16),
                      _buildShortcutsCard(),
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
                                    Icons.gavel_outlined,
                                    data.todayHearings,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildListCard(
                                    _t('المستندات المضافة حديثاً', 'Recent Documents'),
                                    Icons.description_outlined,
                                    data.recentDocuments,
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
                                    Icons.alarm_outlined,
                                    data.upcomingDeadlines,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildListCard(
                                    _t('المهام المعلقة', 'Pending Tasks'),
                                    Icons.task_alt_outlined,
                                    data.pendingTasks,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _buildListCard(
                          _t('جلسات اليوم', "Today's Hearings"),
                          Icons.gavel_outlined,
                          data.todayHearings,
                        ),
                        const SizedBox(height: 12),
                        _buildListCard(
                          _t('المواعيد القادمة', 'Upcoming Deadlines'),
                          Icons.alarm_outlined,
                          data.upcomingDeadlines,
                        ),
                        const SizedBox(height: 12),
                        _buildListCard(
                          _t('المستندات المضافة حديثاً', 'Recent Documents'),
                          Icons.description_outlined,
                          data.recentDocuments,
                        ),
                        const SizedBox(height: 12),
                        _buildListCard(
                          _t('المهام المعلقة', 'Pending Tasks'),
                          Icons.task_alt_outlined,
                          data.pendingTasks,
                        ),
                      ],
                      const SizedBox(height: 12),
                      _buildListCard(
                        _t('آخر العمليات', 'Recent Activity'),
                        Icons.history,
                        data.recentActivities,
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

  Widget _buildKpiSection(HomeDashboardSnapshot data, bool isTablet) {
    final cards = [
      _kpiCard(_t('الملفات القانونية', 'Legal Matters'), '${data.mattersCount}', Icons.folder_outlined),
      _kpiCard(_t('القضايا النشطة', 'Active Cases'), '${data.activeCasesCount}', Icons.balance_outlined),
      _kpiCard(_t('جلسات اليوم', "Today's Hearings"), '${data.todayHearings.length}', Icons.event_outlined),
      _kpiCard(_t('المهام المعلقة', 'Pending Tasks'), '${data.pendingTasks.length}', Icons.checklist_outlined),
    ];
    return GridView.count(
      crossAxisCount: isTablet ? 4 : 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: isTablet ? 1.8 : 1.5,
      children: cards,
    );
  }

  Widget _kpiCard(String label, String value, IconData icon) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon),
              const SizedBox(height: 6),
              Text(
                value,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      );

  Widget _buildShortcutsCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _t('اختصارات سريعة', 'Quick Shortcuts'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in QuickShortcutId.values)
                    ActionChip(
                      label: Text(s.label(_isArabic)),
                      onPressed: () => widget.onShortcutSelected?.call(s),
                    ),
                ],
              ),
            ],
          ),
        ),
      );

  Widget _buildListCard(
    String title,
    IconData icon,
    List<DashboardItemSummary> items,
  ) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ],
              ),
              const Divider(),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _t('لا توجد عناصر حالياً.', 'No items currently.'),
                    style: const TextStyle(color: Colors.grey),
                  ),
                )
              else
                for (final item in items)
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
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                  ),
            ],
          ),
        ),
      );
}
