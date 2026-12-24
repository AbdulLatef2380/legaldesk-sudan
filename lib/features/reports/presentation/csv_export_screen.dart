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
              await saveCsv('summary.csv', await repo.exportSummaryCsv());
            }),
          ),
          ListTile(
            title: const Text('فهرس الأرشيف'),
            onTap: () => guarded(context, () async {
              final repo = DocumentArchiveRepository(open.db, open.guard);
              await saveCsv('archive-index.csv', await repo.exportArchiveIndexCsv());
            }),
          ),
        ]),
      );
}
