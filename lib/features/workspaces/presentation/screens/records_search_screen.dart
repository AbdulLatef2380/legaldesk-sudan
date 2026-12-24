import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import '../vault_home_screen.dart';

/// بحث محلي في القضايا (وعملاء المكتب).
class RecordsSearchScreen extends StatefulWidget {
  const RecordsSearchScreen(
      {super.key, required this.open, required this.onOpenCase, this.includeClients = true});
  final OpenVault open;
  final void Function(String caseId) onOpenCase;
  final bool includeClients;

  @override
  State<RecordsSearchScreen> createState() => _RecordsSearchScreenState();
}

class _RecordsSearchScreenState extends State<RecordsSearchScreen> {
  Future<List<(bool, String, String, String)>>? _results; // (قضية؟، المعرّف، العنوان، التفاصيل)

  Future<List<(bool, String, String, String)>> _search(String q) async {
    final like = '%$q%';
    final cases = await widget.open.db.customSelect(
      'SELECT case_id, external_case_number, subject, status_code FROM court_cases '
      'WHERE (subject LIKE ? OR external_case_number LIKE ?) '
      'AND ${widget.open.db.caseScope('court_cases')} ORDER BY updated_at DESC LIMIT 100',
      variables: [Variable.withString(like), Variable.withString(like)],
    ).get();
    final out = [
      for (final r in cases)
        (
          true,
          r.read<String>('case_id'),
          r.readNullable<String>('subject') ?? 'قضية بلا موضوع',
          '${r.readNullable<String>('external_case_number') ?? '-'} • ${r.read<String>('status_code')}',
        ),
    ];
    if (widget.includeClients) {
      final clients = await widget.open.db.customSelect(
        'SELECT client_id, full_name, phone FROM clients '
        'WHERE (full_name LIKE ? OR phone LIKE ? OR identity_ref LIKE ?) '
        'AND ${widget.open.db.clientScope('clients')} LIMIT 100',
        variables: List.generate(3, (_) => Variable.withString(like)),
      ).get();
      out.addAll([
        for (final r in clients)
          (false, r.read<String>('client_id'), r.read<String>('full_name'),
              r.readNullable<String>('phone') ?? ''),
      ]);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: TextField(
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(hintText: 'ابحث ثم اضغط بحث'),
              onSubmitted: (q) {
                if (q.trim().isNotEmpty) setState(() {
      _results = _search(q.trim());
    });
              },
            ),
          ),
          body: FutureBuilder<List<(bool, String, String, String)>>(
            future: _results,
            builder: (_, snap) {
              if (snap.hasError) return const Center(child: Text('تعذر البحث.'));
              final list = snap.data;
              if (list == null) return const SizedBox.shrink();
              if (list.isEmpty) return const Center(child: Text('لا نتائج.'));
              return ListView(children: [
                for (final (isCase, id, title, details) in list)
                  ListTile(
                    leading: Icon(isCase ? AppIcons.folderOpen : AppIcons.personOutline),
                    title: Text(title),
                    subtitle: Text(details),
                    onTap: isCase ? () => widget.onOpenCase(id) : null,
                  ),
              ]);
            },
          ),
        ),
      );
}
