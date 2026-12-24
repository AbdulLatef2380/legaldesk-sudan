import 'dart:convert';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/storage/saf_service.dart';
import '../../../core/permissions/rbac.dart';
import '../../court_registry/presentation/dialogs.dart';
import '../../workspaces/presentation/vault_home_screen.dart';

const platformChannel = MethodChannel('com.legaldesk.sudan/saf');

Future<T?> choose<T>(BuildContext context, String title, Iterable<(T, String)> options) =>
    showDialog<T>(
      context: context,
      builder: (d) => SimpleDialog(title: Text(title), children: [
        for (final (value, label) in options)
          SimpleDialogOption(onPressed: () => Navigator.pop(d, value), child: Text(label)),
      ]),
    );

/// يحفظ CSV مع BOM ليظهر العربي صحيحاً في Excel.
Future<void> saveCsv(PermissionGuard guard, String name, String csv) async {
  guard.require(AppPermission.documentExport);
  await const MethodChannelSafService().saveExportFile(
    fileName: name,
    mimeType: 'text/csv',
    bytes: Uint8List.fromList(utf8.encode('\uFEFF$csv')),
  );
}

Future<void> editCustomFields(BuildContext context, OpenVault open, String documentId,
    Future<String> Function(String key, String label) define,
    Future<void> Function(String fieldId, String value) save) async {
  final rows = await open.db.customSelect(
    'SELECT d.field_id, d.label_ar, v.value_text FROM custom_field_definitions d '
    'LEFT JOIN custom_field_values v ON v.field_id = d.field_id '
    "AND v.entity_type = 'document' AND v.entity_id = ? "
    "WHERE d.entity_type = 'document' AND d.active = 1",
    variables: [Variable.withString(documentId)],
  ).get();
  if (!context.mounted) return;
  var id = await choose(context, 'الحقول المخصصة', [
    for (final r in rows)
      (r.data['field_id'] as String, '${r.data['label_ar']}: ${r.data['value_text'] ?? '—'}'),
    ('', '+ حقل جديد'),
  ]);
  if (id == null || !context.mounted) return;
  if (id.isEmpty) {
    final v = await askForm(context, 'حقل جديد', const {'label': 'اسم الحقل *'});
    final label = v?['label']?.trim() ?? '';
    if (label.isEmpty) return;
    id = await define('f_${DateTime.now().microsecondsSinceEpoch}', label);
    if (!context.mounted) return;
  }
  final v = await askForm(context, 'قيمة الحقل', const {'value': 'القيمة'});
  if (v != null) await save(id, v['value']!);
}
