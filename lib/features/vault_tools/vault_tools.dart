import 'package:legaldesk/core/icons/app_icons.dart';
import '../legal/presentation/legal_screens.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/permissions/rbac.dart';
import '../../app/app.dart';
import '../../core/platform/biometric_service.dart';
import '../../core/search/global_search_service.dart';
import 'search_and_archive.dart';
import '../../core/security/app_error.dart';
import '../../core/storage/saf_service.dart';
import '../authentication/users/data/user_pin_repository.dart';
import '../documents/data/document_repository.dart';
import '../documents/domain/document_record.dart';
import '../workspaces/presentation/vault_home_screen.dart';
import 'categories.dart';
import 'transfer_package.dart';

void _snack(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

Future<void> _guarded(BuildContext context, Future<String?> Function() op) async {
  try {
    final msg = await op();
    if (msg != null && context.mounted) _snack(context, msg);
  } on AppError catch (e) {
    if (context.mounted) _snack(context, e.messageAr);
  } catch (_) {
    if (context.mounted) _snack(context, 'فشلت العملية.');
  }
}

DocumentRepository _docs(OpenVault open) =>
    DocumentRepository(open.db, open.session, open.guard, actorId: open.userId);

/// حفظ مسودة المحرر أصلاً مشفراً داخل الخزينة.
Future<void> Function(String fileName, Uint8List bytes, String mimeType)
    saveDraftToVault(OpenVault open) => (fileName, bytes, mimeType) async {
          await _docs(open).importOriginal(
            originalName: fileName,
            bytes: bytes,
            mimeType: mimeType,
            source: 'editor',
          );
        };

Future<String?> _changePin(BuildContext context, OpenVault open) async {
  final current = await askDialog(context, 'الرمز الحالي', hide: true);
  if (current == null || !context.mounted) return null;
  final next = await askDialog(context, 'الرمز الجديد (6-12 رقماً)', hide: true);
  if (next == null || !context.mounted) return null;
  final again = await askDialog(context, 'أعد إدخال الرمز الجديد', hide: true);
  if (again == null) return null;
  if (next != again) throw const ValidationError('الرمزان غير متطابقين.');
  await UserPinRepository(open.db)
      .changeOwnPin(open.userId, current.trim(), next.trim());
  return 'تم تغيير الرمز.';
}

Future<String?> _export(BuildContext context, OpenVault open, SafService saf) async {
  open.guard.require(AppPermission.documentExport);
  final repo = _docs(open);
  final all = await repo.list();
  if (!context.mounted) return null;
  final chosen = <DocumentRecord>{};
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setLocal) => AlertDialog(
        title: const Text('اختر مستندات الحزمة'),
        content: SizedBox(
          width: 400,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('بعد مشاركة الملف لا يستطيع التطبيق التحكم في نسخه.'),
              for (final doc in all)
                CheckboxListTile(
                  title: Text(doc.originalName),
                  value: chosen.contains(doc),
                  onChanged: (v) => setLocal(
                    () => v == true ? chosen.add(doc) : chosen.remove(doc),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('متابعة')),
        ],
      ),
    ),
  );
  if (ok != true || chosen.isEmpty || !context.mounted) return null;
  final pass = await askDialog(context, 'كلمة مرور الحزمة (8 أحرف على الأقل)', hide: true);
  if (pass == null) return null;
  final bytes = await sealTransferPackage([
    for (final doc in chosen)
      TransferItem(
        doc.originalName,
        doc.mimeType,
        await repo.readVerifiedOriginal(doc.documentId),
      ),
  ], pass);
  final saved = await saf.saveExportFile(
    fileName: 'legaldesk-transfer.ldx',
    mimeType: 'application/octet-stream',
    bytes: Uint8List.fromList(bytes),
  );
  if (!saved) return 'أُلغي الحفظ.';
  for (final doc in chosen) {
    await open.db.logAudit(
      action: 'transfer.export',
      entityType: 'document',
      entityId: doc.documentId,
      actorId: open.userId,
    );
  }
  return 'حُفظت الحزمة.';
}

Future<String?> _import(BuildContext context, OpenVault open, SafService saf) async {
  open.guard.require(AppPermission.documentImport);
  final picked = await saf.pickDocument();
  if (picked == null || !context.mounted) return null;
  final pass = await askDialog(context, 'كلمة مرور الحزمة', hide: true);
  if (pass == null) return null;
  final items = await openTransferPackage(picked.bytes, pass);
  if (!context.mounted) return null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('استيراد ${items.length} مستند؟'),
      content: SingleChildScrollView(child: Text(items.map((i) => i.name).join('\n'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('استيراد')),
      ],
    ),
  );
  if (ok != true) return null;
  final repo = _docs(open);
  for (final i in items) {
    await repo.importOriginal(
      originalName: i.name,
      bytes: i.bytes,
      mimeType: i.mimeType,
      source: 'transfer_package',
    );
  }
  return 'استُورد ${items.length} مستند.';
}

/// زر في الشريط العلوي لكل الأدوار، حتى من لا يرى شاشة الإعدادات.
Widget changePinButton(BuildContext context, OpenVault open) => IconButton(
      tooltip: 'تغيير رمزي',
      icon: const Icon(AppIcons.password),
      onPressed: () => _guarded(context, () => _changePin(context, open)),
    );

Widget searchButton(BuildContext context, OpenVault open) => IconButton(
      tooltip: 'بحث شامل',
      icon: const Icon(AppIcons.search),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => GlobalSearchScreen(service: GlobalSearchService(open.db)),
        ),
      ),
    );

Future<String?> _toggleBiometric(BuildContext context, OpenVault open) async {
  final service = ProviderScope.containerOf(context).read(serviceProvider);
  if (await service.biometricUser(open.meta.id) == open.userId) {
    await service.setBiometricUser(open.meta.id, null);
    return 'أُلغي الدخول بالبصمة.';
  }
  if (!context.mounted) return null;
  final pin = await askDialog(context, 'أدخل رمزك لتفعيل البصمة', hide: true);
  if (pin == null) return null;
  await UserPinRepository(open.db).verify(open.userId, pin.trim());
  if (!await const BiometricService().authenticate()) {
    return 'لم تُفعَّل: البصمة غير متاحة أو أُلغيت.';
  }
  await service.setBiometricUser(open.meta.id, open.userId);
  return 'فُعّل الدخول بالبصمة لك على هذا الجهاز.';
}

/// أدوات الخزينة داخل شاشة الإعدادات.
List<Widget> vaultToolTiles(
  BuildContext context,
  OpenVault open, {
  SafService saf = const MethodChannelSafService(),
}) =>
    [
      ListTile(
        leading: const Icon(AppIcons.gavelOutlined),
        title: const Text('القانونية والمساعدة'),
        onTap: () => openPage(context, const LegalHubScreen()),
      ),
      ListTile(
        leading: const Icon(AppIcons.password),
        title: const Text('تغيير رمزي'),
        onTap: () => _guarded(context, () => _changePin(context, open)),
      ),
      if (open.role == AppRole.vaultOwner)
        ListTile(
          leading: const Icon(AppIcons.fingerprint),
          title: const Text('الدخول بالبصمة (تفعيل/إلغاء)'),
          subtitle: const Text('أي بصمة مسجلة على هذا الجهاز ستدخل بحساب المالك.'),
          onTap: () => _guarded(context, () => _toggleBiometric(context, open)),
        ),
      if (open.guard.can(AppPermission.documentImport))
        ListTile(
          leading: const Icon(AppIcons.inventory2Outlined),
          title: const Text('أرشيف المستندات المصنف'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => DocumentArchiveScreen(open: open)),
          ),
        ),
      if (open.guard.can(AppPermission.userManage) ||
          open.guard.can(AppPermission.caseManage))
        ListTile(
          leading: const Icon(AppIcons.categoryOutlined),
          title: const Text('التصنيفات'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CategoriesScreen(
                repository: CategoriesRepository(open.db, open.guard),
                ask: (title) => askDialog(context, title),
              ),
            ),
          ),
        ),
      if (open.guard.can(AppPermission.documentExport))
        ListTile(
          leading: const Icon(AppIcons.outboxOutlined),
          title: const Text('تصدير حزمة نقل'),
          onTap: () => _guarded(context, () => _export(context, open, saf)),
        ),
      if (open.guard.can(AppPermission.documentImport))
        ListTile(
          leading: const Icon(AppIcons.moveToInboxOutlined),
          title: const Text('استيراد حزمة نقل'),
          onTap: () => _guarded(context, () => _import(context, open, saf)),
        ),
    ];
