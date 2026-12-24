import 'package:flutter/material.dart';
import '../../court_registry/presentation/dialogs.dart';
import '../../documents/data/document_archive_repository.dart';
import '../../documents/presentation/document_extras.dart';
import '../../workspaces/presentation/vault_home_screen.dart';
import '../data/reports_repository.dart';

class CsvExportScreen extends StatelessWidget {
  const CsvExportScreen({super.key, required this.open});
  final OpenVault open;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تصدير CSV')),
        body: ListView(children: [
          ListTile(
            title: const Text('ملخص التقارير'),
            onTap: () => guarded(context, () async {
              final repo = ReportsRepository(open.db, vaultId: open.meta.id);
              await saveCsv(open.guard, 'summary.csv', await repo.exportSummaryCsv());
            }),
          ),
          ListTile(
            title: const Text('الدعاوى حسب الحالة'),
            onTap: () => guarded(context, () async {
              final repo = ReportsRepository(open.db, vaultId: open.meta.id);
              await saveCsv(open.guard, 'cases-by-status.csv', await repo.exportCasesByStatusCsv());
            }),
          ),
          ListTile(
            title: const Text('الملفات حسب العميل'),
            onTap: () => guarded(context, () async {
              final repo = ReportsRepository(open.db, vaultId: open.meta.id);
              await saveCsv(open.guard, 'matters-by-client.csv', await repo.exportMattersByClientCsv());
            }),
          ),
          ListTile(
            title: const Text('فهرس الأرشيف'),
            onTap: () => guarded(context, () async {
              final repo = DocumentArchiveRepository(open.db, open.guard);
              await saveCsv(open.guard, 'archive-index.csv', await repo.exportArchiveIndexCsv());
            }),
          ),
        ]),
      );
}
