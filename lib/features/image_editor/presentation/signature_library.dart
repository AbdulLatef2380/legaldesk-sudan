import 'package:legaldesk/core/design/app_button.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';

import '../../documents/data/document_repository.dart';
import '../../documents/domain/document_record.dart';
import '../../workspaces/presentation/vault_home_screen.dart';

/// مكتبة التواقيع والأختام: تُحفظ مشفرة داخل الخزينة كمستندات بتصنيف 'signature'.
DocumentRepository _repo(OpenVault open) =>
    DocumentRepository(open.db, open.session, open.guard, actorId: open.userId);

/// يعرض المحفوظات. يعيد (null, false) للإلغاء، و(null, true) لإنشاء جديد،
/// و(صورة, false) عند اختيار محفوظ.
Future<(ui.Image?, bool)> pickSavedStamp(
    BuildContext context, OpenVault open, String kind) async {
  final rows = await open.db
      .customSelect(
        "SELECT * FROM documents WHERE deleted_at IS NULL AND classification = 'signature' "
        "AND original_name LIKE ? AND ${open.db.documentScope('documents')} "
        'ORDER BY imported_at DESC',
        variables: [Variable.withString('$kind - %')],
      )
      .get();
  final items = [for (final r in rows) DocumentRecord.fromRow(r.data)];
  if (items.isEmpty) return (null, true);
  if (!context.mounted) return (null, false);
  // العنصر المختار، أو 'new' لإنشاء جديد.
  final choice = await showModalBottomSheet<Object>(
    context: context,
    builder: (c) => SafeArea(
      child: StatefulBuilder(
        builder: (c, set) => ListView(shrinkWrap: true, children: [
          ListTile(title: Text('$kind جديد'), onTap: () => Navigator.pop<Object>(c, 'new')),
          for (final item in items)
            ListTile(
              title: Text(item.originalName),
              onTap: () => Navigator.pop<Object>(c, item),
              trailing: TextButton(
                style: AppButtonStyles.dangerText(c),
                child: const Text('حذف'),
                onPressed: () async {
                  final sure = await showDialog<bool>(
                    context: c,
                    builder: (x) => AlertDialog(
                      title: Text('حذف «${item.originalName}»؟'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(x), child: const Text('إلغاء')),
                        FilledButton(
                            style: AppButtonStyles.danger(x),
                            onPressed: () => Navigator.pop(x, true),
                            child: const Text('حذف')),
                      ],
                    ),
                  );
                  if (sure != true) return;
                  await open.db.customUpdate(
                    'UPDATE documents SET deleted_at = ? WHERE document_id = ?',
                    variables: [
                      Variable.withString(DateTime.now().toUtc().toIso8601String()),
                      Variable.withString(item.documentId),
                    ],
                  );
                  await open.db.logAudit(
                      action: 'signature.delete',
                      entityType: 'document',
                      entityId: item.documentId,
                      actorId: open.userId);
                  if (c.mounted) set(() => items.remove(item));
                },
              ),
            ),
        ]),
      ),
    ),
  );
  if (choice == 'new') return (null, true);
  if (choice is! DocumentRecord) return (null, false);
  final bytes = await _repo(open).readVerifiedOriginal(choice.documentId);
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
  return ((await codec.getNextFrame()).image, false);
}

/// يعرض حفظ التوقيع أو الختم للاستخدام المتكرر؛ ترك الاسم فارغاً يعني عدم الحفظ.
Future<void> offerToSaveStamp(
    BuildContext context, OpenVault open, String kind, ui.Image picture) async {
  final name = (await askDialog(context, 'اسم ال$kind لحفظه (اختياري)'))?.trim();
  if (name == null || name.isEmpty) return;
  final png = await picture.toByteData(format: ui.ImageByteFormat.png);
  await _repo(open).importOriginal(
    originalName: '$kind - $name',
    bytes: png!.buffer.asUint8List(),
    mimeType: 'image/png',
    classification: 'signature',
    source: 'signature_library',
  );
}
