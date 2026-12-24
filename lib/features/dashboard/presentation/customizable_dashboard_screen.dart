import '../../../core/theme/device_prefs.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../reports/data/reports_repository.dart';
import '../../workspaces/presentation/vault_home_screen.dart';

/// لوحة تقارير مرئية قابلة للتخصيص (إظهار/إخفاء البطاقات ومخططات شريطية نسبية).
class CustomizableDashboardScreen extends StatefulWidget {
  const CustomizableDashboardScreen({super.key, required this.open});
  final OpenVault open;

  @override
  State<CustomizableDashboardScreen> createState() =>
      _CustomizableDashboardScreenState();
}

class _CustomizableDashboardScreenState
    extends State<CustomizableDashboardScreen> {
  late final ReportsRepository _reports =
      ReportsRepository(widget.open.db, vaultId: widget.open.meta.id);

  final Map<String, bool> _visible = {
    'total_clients': true,
    'total_matters': true,
    'open_matters': true,
    'total_cases': true,
    'scheduled_hearings': true,
    'pending_tasks': true,
    'active_documents': true,
    'in_trash_items': false,
  };

  static const _labels = {
    'total_clients': 'العملاء',
    'total_matters': 'إجمالي الملفات',
    'open_matters': 'الملفات المفتوحة',
    'total_cases': 'الدعاوى',
    'scheduled_hearings': 'الجلسات المجدولة',
    'pending_tasks': 'المهام المعلقة',
    'active_documents': 'المستندات النشطة',
    'in_trash_items': 'عناصر السلة',
  };

  @override
  void initState() {
    super.initState();
    for (final key in _visible.keys.toList()) {
      _visible[key] = !DevicePrefs.hiddenCards.contains(key);
    }
  }

  Future<void> _customize() async {
    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (_, setModalState) => AlertDialog(
          title: const Text('تخصيص بطاقات اللوحة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final key in _labels.keys)
                  CheckboxListTile(
                    title: Text(_labels[key]!),
                    value: _visible[key] ?? true,
                    onChanged: (v) {
                      setModalState(() => _visible[key] = v ?? true);
                      setState(() {});
                      DevicePrefs.set('hidden_cards', [
                        for (final e in _visible.entries)
                          if (!e.value) e.key
                      ]);
                    },
                  ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('تم'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('لوحة التقارير المرئية'),
          actions: [
            IconButton(
              tooltip: 'تخصيص اللوحة',
              icon: const Icon(AppIcons.tune),
              onPressed: _customize,
            ),
          ],
        ),
        body: FutureBuilder<VaultDashboardSummary>(
          future: _reports.dashboardSummary(),
          builder: (_, snap) {
            final summary = snap.data;
            if (summary == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final metrics = summary.toMetricMap();
            final maxVal = metrics.values
                .fold<int>(1, (prev, el) => el > prev ? el : prev);

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final key in _labels.keys)
                  if (_visible[key] == true)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_labels[key]!),
                                Text(
                                  '${metrics[key] ?? 0}',
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: (metrics[key] ?? 0) / maxVal,
                              minHeight: 8,
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            );
          },
        ),
      );
}
