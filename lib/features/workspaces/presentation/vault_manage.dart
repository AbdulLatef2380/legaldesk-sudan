import 'package:flutter/material.dart';
import '../../../core/icons/app_icons.dart';
import '../../../core/platform/biometric_service.dart';
import '../../../core/security/app_error.dart';
import '../../../core/storage/vault.dart';
import '../../../core/theme/app_theme.dart';
import 'vault_home_screen.dart' show askDialog;

const _colors = {Area.work: 'أزرق العمل', Area.docs: 'المستندات', Area.knowledge: 'المعرفة', Area.urgent: 'مميزة'};

/// يتحقق من صاحب الخزينة حسب طريقة قفلها ويعيد سرها، أو null عند الإلغاء.
Future<String?> _verify(BuildContext context, VaultService service, String id) async {
  final mode = await service.lockMode(id);
  var secret = await service.storedSecret(id);
  if (mode == LockMode.biometric &&
      !await const BiometricService().authenticate()) {
    return null;
  }
  if (mode == LockMode.password) {
    if (!context.mounted) return null;
    secret = await askDialog(context, 'كلمة مرور الخزينة الحالية', hide: true);
  }
  if (secret == null) return null;
  (await service.unlock(id, secret)).lock(); // يحتسب المحاولات الفاشلة.
  return secret;
}

Future<void> manageVault(BuildContext context, VaultService service,
    VaultMeta meta, List<VaultMeta> all, VoidCallback changed) async {
  final index = all.indexWhere((m) => m.id == meta.id);
  Widget item(BuildContext c, String key, IconData icon, String label) =>
      ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(c, key));
  final action = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          item(c, 'rename', AppIcons.editOutlined, 'تعديل الاسم'),
          item(c, 'password', AppIcons.lockOutline, 'تعيين أو تغيير كلمة المرور'),
          item(c, 'color', AppIcons.paletteOutlined, 'تخصيص اللون'),
          if (index > 0) item(c, 'up', AppIcons.arrowUpward, 'نقل لأعلى'),
          if (index < all.length - 1)
            item(c, 'down', AppIcons.arrowDownward, 'نقل لأسفل'),
          item(c, 'delete', AppIcons.deleteForeverOutlined, 'حذف الخزينة'),
        ]),
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  void note(String t) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(t)));
  try {
    switch (action) {
      case 'up' || 'down':
        final ids = [for (final m in all) m.id];
        final other = action == 'up' ? index - 1 : index + 1;
        ids.insert(other, ids.removeAt(index));
        await service.reorder(ids);
      case 'color':
        final picked = await showDialog<Area>(
          context: context,
          builder: (c) => SimpleDialog(title: const Text('لون البطاقة'), children: [
            for (final e in _colors.entries)
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, e.key), child: Text(e.value)),
          ]),
        );
        if (picked == null) return;
        await service.updateMeta(meta.id, (m) => m.copyWith(color: picked.index));
      case 'rename':
        if (await _verify(context, service, meta.id) == null || !context.mounted) return;
        final name = (await askDialog(context, 'الاسم الجديد'))?.trim();
        if (name == null || name.isEmpty) return;
        await service.updateMeta(meta.id, (m) => m.copyWith(name: name));
      case 'password':
        final current = await _verify(context, service, meta.id);
        if (current == null || !context.mounted) return;
        final next = await askDialog(context, 'كلمة المرور الجديدة (8 أحرف على الأقل)', hide: true);
        if (next == null || !context.mounted) return;
        if (next.length < 8) return note('كلمة المرور قصيرة.');
        final again = await askDialog(context, 'أعد كتابة كلمة المرور', hide: true);
        if (again != next) {
          if (context.mounted) note('كلمتا المرور غير متطابقتين.');
          return;
        }
        await service.setLock(meta.id, LockMode.password, current: current, next: next);
        if (context.mounted) note('تم الحفظ. احتفظ بكلمة المرور في مكان آمن.');
      case 'delete':
        final sure = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('حذف «${meta.name}» نهائياً؟'),
            content: const Text(
                'ستُحذف كل القضايا والعملاء والمستندات داخل هذه الخزينة، ولا يمكن التراجع. '
                'أنشئ نسخة احتياطية أولاً إن كنت قد تحتاج البيانات.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('متابعة')),
            ],
          ),
        );
        if (sure != true || !context.mounted) return;
        final typed = await askDialog(context, 'للتأكيد اكتب اسم الخزينة: ${meta.name}');
        if (typed == null || !context.mounted) return;
        if (typed.trim() != meta.name.trim()) return note('الاسم غير مطابق؛ لم يُحذف شيء.');
        if (await _verify(context, service, meta.id) == null) return;
        await service.deleteVault(meta.id);
        if (context.mounted) note('حُذفت الخزينة.');
    }
    changed();
  } on AppError catch (e) {
    if (context.mounted) note(e.messageAr);
  }
}
