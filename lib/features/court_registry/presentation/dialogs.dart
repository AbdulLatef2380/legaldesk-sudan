import 'package:flutter/material.dart';
import '../../../core/security/app_error.dart';

/// نموذج حقول نصية؛ يعيد null عند الإلغاء.
Future<Map<String, String>?> askForm(BuildContext context, String title,
    Map<String, String> fields, {Map<String, String> initial = const {}}) async {
  final values = <String, String>{for (final k in fields.keys) k: initial[k] ?? ''};
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in fields.entries)
              TextFormField(
                initialValue: values[f.key],
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(labelText: f.value),
                onChanged: (v) => values[f.key] = v,
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ')),
      ],
    ),
  );
  return ok == true ? values : null;
}

Future<void> guarded(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } on AppError catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.messageAr)));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('فشلت العملية.')));
    }
  }
}
