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
import '../../core/storage/vault.dart';
import '../../core/security/reauth_gate.dart';
import '../authentication/users/data/vault_users_repository.dart';
import '../../core/backup/auto_backup.dart';
import '../audit/audit_log_screen.dart';
import '../reports/presentation/csv_export_screen.dart';
import '../../core/theme/device_prefs.dart';
import '../dashboard/presentation/customizable_dashboard_screen.dart';
import '../documents/data/document_operations_repository.dart';
import 'categories.dart';
import 'more_tools_screen.dart';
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
  final pins = UserPinRepository(open.db);
  if (!await pins.hasPin(open.userId)) {
    if (!context.mounted) return null;
    final pin = await askDialog(context, 'رمز جديد (6-12 رقماً)', hide: true);
    if (pin == null || !context.mounted) return null;
    final repeat = await askDialog(context, 'أعد إدخال الرمز', hide: true);
    if (repeat == null) return null;
    if (pin != repeat) throw const ValidationError('الرمزان غير متطابقين.');
    await pins.enrolFirstOwner(open.userId, pin.trim());
    ReauthGate.lockEnabled = true;
    return 'عُيّن الرمز.';
  }
  if (!context.mounted) return null;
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

Future<String?> _chooseLock(BuildContext context, OpenVault open,
    [LockMode? preset]) async {
  final service = ProviderScope.containerOf(context).read(serviceProvider);
  final id = open.meta.id;
  final now = await service.lockMode(id);
  if (!context.mounted) return null;
  final mode = preset ?? await showDialog<LockMode>(
    context: context,
    builder: (d) => SimpleDialog(
      title: const Text('قفل الخزينة'),
      children: [
        for (final (m, label) in const [
          (LockMode.off, 'بدون قفل'),
          (LockMode.password, 'كلمة مرور (أو تغييرها)'),
          (LockMode.biometric, 'البصمة'),
        ])
          ListTile(
            title: Text(label),
            selected: m == now,
            onTap: () => Navigator.pop(d, m),
          ),
      ],
    ),
  );
  if (mode == null || !context.mounted) return null;

  String? current;
  if (now == LockMode.password) {
    current = await askDialog(context, 'كلمة المرور الحالية', hide: true);
    if (current == null) return null;
  } else if (now == LockMode.biometric &&
      !await const BiometricService().authenticate()) {
    // مستشعر معطل: كلمة المرور الاحتياطية تكفي.
    if (!context.mounted) return null;
    current = await askDialog(context, 'كلمة المرور الاحتياطية', hide: true);
    if (current == null) return null;
  }
  if (!context.mounted) return null;

  String? next;
  // إيقاف مفتاح البصمة يُبقي كلمة المرور الاحتياطية نفسها.
  final keepPassword = preset != null && now == LockMode.biometric;
  if ((mode == LockMode.password && !keepPassword) ||
      (mode == LockMode.biometric && now == LockMode.off)) {
    next = await askDialog(
        context,
        mode == LockMode.biometric
            ? 'كلمة مرور احتياطية إن تعذرت البصمة'
            : 'كلمة المرور الجديدة (6 أحرف على الأقل)',
        hide: true);
    if (next == null || !context.mounted) return null;
    final again = await askDialog(context, 'أعد إدخالها', hide: true);
    if (again == null) return null;
    if (again != next) throw const ValidationError('كلمتا المرور غير متطابقتين.');
  }
  if (mode == LockMode.biometric &&
      !await const BiometricService().authenticate()) {
    return 'البصمة غير متاحة أو أُلغيت.';
  }
  await service.setLock(id, mode, current: current, next: next);

  // مع مستخدم وحيد يُلغى رمزه أيضاً حتى لا يُطلب بعد إزالة القفل.
  final pins = UserPinRepository(open.db);
  if (mode != LockMode.password && await pins.hasPin(open.userId)) {
    final users = await VaultUsersRepository(open.db, open.guard).listUsers();
    if (users.where((u) => u.status == 'active').length == 1 && context.mounted) {
      final pin = await askDialog(context, 'أدخل رمزك لإلغائه', hide: true);
      if (pin != null) await pins.removeOwnPin(open.userId, pin.trim());
    }
  }
  ReauthGate.lockEnabled =
      mode != LockMode.off || await pins.hasPin(open.userId);
  return 'حُفظ خيار القفل.';
}

void _push(BuildContext context, Widget page) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => page));

/// قسم «حول» داخل شاشة الإعدادات.
List<Widget> aboutToolTiles(BuildContext context) => [
      ListTile(
        leading: const Icon(AppIcons.folderOpen),
        title: const Text('القانونية والمساعدة'),
        onTap: () => openPage(context, const LegalHubScreen()),
      ),
      ListTile(
        leading: const Icon(AppIcons.infoOutline),
        title: const Text('التراخيص'),
        onTap: () => showLicensePage(
            context: context, applicationName: 'LegalDesk Sudan'),
      ),
    ];

/// خيارات الدخول الشخصية داخل قسم الأمان.
List<Widget> securityToolTiles(BuildContext context, OpenVault open) => [
      ListTile(
        leading: const Icon(AppIcons.password),
        title: const Text('رمز المستخدم (تعيين أو تغيير)'),
        onTap: () => _guarded(context, () => _changePin(context, open)),
      ),
      if (open.role == AppRole.vaultOwner) _BiometricSwitch(open),
      if (open.role == AppRole.vaultOwner)
        ListTile(
          leading: const Icon(AppIcons.lockOutline),
          title: const Text('قفل الخزينة: بدون / كلمة مرور / بصمة'),
          subtitle: const Text('بدون قفل: كل من يفتح هاتفك يرى البيانات.'),
          onTap: () => _guarded(context, () => _chooseLock(context, open)),
        ),
    ];

/// كلمة مرور النسخ التلقائي (تعيين أو حذف).
List<Widget> autoBackupTiles(BuildContext context, OpenVault open) {
  if (!open.guard.can(AppPermission.backupCreate)) return const [];
  AutoBackup auto() {
    final service = ProviderScope.containerOf(context).read(serviceProvider);
    return AutoBackup(
      session: open.session,
      db: open.db,
      guard: open.guard,
      keys: service.keys,
      directory: backupDir(service.root),
    );
  }

  return [
    ListTile(
      leading: const Icon(AppIcons.password),
      title: const Text('كلمة مرور النسخ التلقائي'),
      subtitle: const Text('لازمة لعمل النسخ التلقائي، وتحتاجها عند الاستعادة.'),
      onTap: () => _guarded(context, () async {
        final first = await askDialog(context, 'كلمة مرور النسخ (8 أحرف على الأقل)', hide: true);
        if (first == null || !context.mounted) return null;
        final again = await askDialog(context, 'أعد إدخالها', hide: true);
        if (again == null) return null;
        if (first.length < 8 || first != again) {
          throw const ValidationError('كلمتا المرور قصيرتان أو غير متطابقتين.');
        }
        await auto().setPassword(first);
        return 'حُفظت. فعّل «نسخ تلقائي» ثم اضغط حفظ.';
      }),
    ),
    ListTile(
      leading: const Icon(AppIcons.deleteOutline),
      title: const Text('حذف كلمة المرور المحفوظة'),
      onTap: () => _guarded(context, () async {
        await auto().setPassword(null);
        return 'حُذفت، وتوقف النسخ التلقائي.';
      }),
    ),
  ];
}

Future<String?> _deadlineOffsets(BuildContext context) async {
  final chosen = {...DevicePrefs.deadlineOffsets};
  const options = {
    10080: 'قبل أسبوع',
    2880: 'قبل يومين',
    1440: 'قبل يوم',
    120: 'قبل ساعتين',
    30: 'قبل نصف ساعة',
    0: 'عند الموعد',
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setLocal) => AlertDialog(
        title: const Text('تنبيهات المواعيد القانونية'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in options.entries)
              CheckboxListTile(
                title: Text(e.value),
                value: chosen.contains(e.key),
                onChanged: (v) => setLocal(
                    () => v == true ? chosen.add(e.key) : chosen.remove(e.key)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ')),
        ],
      ),
    ),
  );
  if (ok != true) return null;
  await DevicePrefs.set('offsets', chosen.toList()..sort((a, b) => b - a));
  return 'حُفظت. تسري على المواعيد الجديدة.';
}

Future<String?> _trashPolicy(BuildContext context, OpenVault open) async {
  final repo = DocumentOperationsRepository(open.db, open.guard,
      session: open.session, actorId: open.userId);
  final old = await repo.getTrashPolicy();
  if (!context.mounted) return null;
  var days = old.retentionDays;
  var twice = old.requireDoubleConfirm;
  var block = old.blockLinkedFolderDelete;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setLocal) => AlertDialog(
        title: const Text('سياسة سلة المحذوفات'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(icon: const Icon(AppIcons.expandMore), 
            value: days,
            decoration: const InputDecoration(labelText: 'مدة الاحتفاظ (أيام)'),
            items: [
              for (final v in {0, 7, 30, 90, 365, old.retentionDays})
                DropdownMenuItem(value: v, child: Text('$v')),
            ],
            onChanged: (v) => days = v ?? days,
          ),
          SwitchListTile(
            title: const Text('تأكيد مزدوج للحذف النهائي'),
            value: twice,
            onChanged: (v) => setLocal(() => twice = v),
          ),
          SwitchListTile(
            title: const Text('منع حذف مجلد فيه مستندات مرتبطة بقضايا'),
            subtitle: const Text('عند إيقافه يُحذف المجلد وتبقى المستندات وروابطها.'),
            value: block,
            onChanged: (v) => setLocal(() => block = v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ')),
        ],
      ),
    ),
  );
  if (ok != true) return null;
  await repo.updateTrashPolicy(
    retentionDays: days,
    requireDoubleConfirm: twice,
    blockLinkedFolderDelete: block,
  );
  return 'حُفظت السياسة.';
}

/// أدوات البيانات والأرشفة.
List<Widget> dataToolTiles(
  BuildContext context,
  OpenVault open, {
  SafService saf = const MethodChannelSafService(),
}) =>
    [
      for (final (icon, title, key, options) in [
        (AppIcons.snooze, 'مدة تأجيل التذكير', 'snooze', <(Object, String)>[
          for (final m in [5, 15, 30, 60, 1440]) (m, '$m دقيقة'),
        ]),
        (AppIcons.alarmOutlined, 'تنبيه الجلسة قبل موعدها', 'hearing_lead', <(Object, String)>[
          (60, 'ساعة'),
          (120, 'ساعتان'),
          (1440, 'يوم'),
          (2880, 'يومان'),
          (10080, 'أسبوع'),
        ]),
        (AppIcons.documentScannerOutlined, 'لغة استخراج النص', 'ocr', <(Object, String)>[
          ('', 'اسأل كل مرة'),
          ('ara', 'العربية'),
          ('eng', 'الإنجليزية'),
          ('ara+eng', 'عربي وإنجليزي'),
        ]),
      ])
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          onTap: () => _guarded(context, () async {
            final Object current = switch (key) {
              'snooze' => DevicePrefs.snoozeMinutes,
              'hearing_lead' => DevicePrefs.hearingLeadMinutes,
              _ => DevicePrefs.ocrLanguage,
            };
            final value = await showDialog<Object>(
              context: context,
              builder: (d) => SimpleDialog(title: Text(title), children: [
                for (final (v, label) in options)
                  ListTile(
                    title: Text(label),
                    selected: v == current,
                    onTap: () => Navigator.pop(d, v),
                  ),
              ]),
            );
            if (value == null) return null;
            await DevicePrefs.set(key, value);
            return 'حُفظ.';
          }),
        ),
      ListTile(
        leading: const Icon(AppIcons.addAlarm),
        title: const Text('تنبيهات المواعيد القانونية'),
        onTap: () => _guarded(context, () => _deadlineOffsets(context)),
      ),
      if (open.guard.can(AppPermission.permanentDelete))
        ListTile(
          leading: const Icon(AppIcons.deleteOutline),
          title: const Text('سياسة سلة المحذوفات'),
          onTap: () => _guarded(context, () => _trashPolicy(context, open)),
        ),
      if (open.meta.type != VaultType.courtRegistry)
        ListTile(
          leading: const Icon(AppIcons.dashboardOutlined),
          title: const Text('بطاقات لوحة التقارير'),
          onTap: () => _push(context, CustomizableDashboardScreen(open: open)),
        ),
      if (open.role == AppRole.vaultOwner ||
          open.role == AppRole.judge ||
          open.guard.can(AppPermission.userManage))
        ListTile(
          leading: const Icon(AppIcons.history),
          title: const Text('سجل التدقيق'),
          onTap: () => _push(context, AuditLogScreen(db: open.db)),
        ),
      ListTile(
        leading: const Icon(AppIcons.listAltOutlined),
        title: const Text('قوالب التنبيه وأدوات أخرى'),
        onTap: () => _push(context, MoreToolsScreen(open: open)),
      ),
      if (open.meta.type != VaultType.courtRegistry)
        ListTile(
          leading: const Icon(AppIcons.summarizeOutlined),
          title: const Text('تصدير التقارير (CSV)'),
          onTap: () => _push(context, CsvExportScreen(open: open)),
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

/// تشغيل الدخول بالبصمة أو إيقافه بلمسة، مع توضيح سبب عدم توفرها.
class _BiometricSwitch extends StatefulWidget {
  const _BiometricSwitch(this.open);
  final OpenVault open;

  @override
  State<_BiometricSwitch> createState() => _BiometricSwitchState();
}

class _BiometricSwitchState extends State<_BiometricSwitch>
    with WidgetsBindingObserver {
  bool _on = false;
  String _status = 'unavailable';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // بعد إضافة بصمة من إعدادات الهاتف والعودة.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final service = ProviderScope.containerOf(context, listen: false)
        .read(serviceProvider);
    final mode = await service.lockMode(widget.open.meta.id);
    final status = await const BiometricService().status();
    if (!mounted) return;
    setState(() {
      _on = mode == LockMode.biometric;
      _status = status;
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
        secondary: const Icon(AppIcons.fingerprint),
        title: const Text('الدخول بالبصمة'),
        subtitle: Text(switch (_status) {
          'ok' => 'أي بصمة مسجلة في هذا الهاتف تفتح الخزينة.',
          'none_enrolled' => 'أضف بصمة من إعدادات الهاتف أولاً.',
          _ => 'البصمة غير متاحة على هذا الجهاز.',
        }),
        value: _on,
        // الإيقاف متاح دائماً حتى لو تعطل المستشعر.
        onChanged: !_on && _status != 'ok'
            ? null
            : (v) async {
                await _guarded(
                    context,
                    () => _chooseLock(context, widget.open,
                        v ? LockMode.biometric : LockMode.password));
                if (mounted) await _load();
              },
      );
}
