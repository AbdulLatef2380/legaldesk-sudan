import 'package:flutter/material.dart';
import '../../core/database/db.dart';

/// عرض للقراءة فقط لآخر 500 حدث تدقيق.
class AuditLogScreen extends StatelessWidget {
  const AuditLogScreen({super.key, required this.db});
  final VaultDb db;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('سجل التدقيق')),
        body: FutureBuilder(
          future: db
              .customSelect('SELECT * FROM audit_events ORDER BY id DESC LIMIT 500')
              .get(),
          builder: (_, snap) {
            if (snap.hasError) return const Center(child: Text('تعذر تحميل السجل.'));
            final rows = snap.data;
            if (rows == null) return const Center(child: CircularProgressIndicator());
            return ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i].data;
                return ListTile(
                  title: Text('${r['action']}'),
                  subtitle: Text('${r['at']} — ${r['actor_id']}\n${r['reason'] ?? ''}'),
                );
              },
            );
          },
        ),
      );
}
