import '../../../core/backup/auto_backup.dart';
import 'package:legaldesk/core/widgets/theme_toggle.dart';
import 'package:legaldesk/core/widgets/illustrations.dart';
import 'package:legaldesk/core/widgets/empty_state.dart';
import 'package:legaldesk/core/widgets/area_icon.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../../core/backup/backup_scope.dart';
import '../../../core/platform/biometric_service.dart';
import '../../settings/domain/settings_models.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/storage/saf_service.dart';
import '../../legal/presentation/legal_screens.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/app.dart';
import '../../../core/backup/backup.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/notifications/alarm_service.dart';
import '../../authentication/session/vault_sign_in.dart';
import '../../../core/appearance/appearance.dart';
import '../../settings/data/settings_repository.dart';
import '../../hearings/data/reminder_repository.dart';
import '../../../core/storage/vault.dart';
import 'vault_home_screen.dart';
import 'vault_manage.dart';
import '../../onboarding/data/user_profile_store.dart';
import '../../onboarding/presentation/protection_step.dart';
import '../../onboarding/presentation/welcome_flow.dart';
import '../../onboarding/presentation/workspace_choice.dart';
import '../../../core/security/reauth_gate.dart';
import '../../authentication/users/data/user_pin_repository.dart';

// تأخير متصاعد بعد ثلاث محاولات خاطئة (في الذاكرة فقط، يصفر بإعادة التشغيل)
final _failures = <String, int>{};

Future<VaultSession> _throttledUnlock(
    VaultService service, String id, String pass) async {
  final n = _failures[id] ?? 0;
  if (n >= 3) {
    await Future<void>.delayed(Duration(seconds: 1 << (n - 2).clamp(1, 6)));
  }
  try {
    final session = await service.unlock(id, pass);
    _failures.remove(id);
    return session;
  } catch (_) {
    _failures[id] = n + 1;
    rethrow;
  }
}

class RegistryScreen extends ConsumerWidget {
  const RegistryScreen({super.key, this.openOnStart});

  /// خزينة تُفتح مرة واحدة فور العرض (بعد ترحيب أول تشغيل).
  final String? openOnStart;

  Future<void> _warnIfBackupOverdue(
    BuildContext context,
    VaultDb db,
    PermissionGuard guard,
    AppSettingsModel settings,
  ) async {
    final history = await SettingsRepository(db, guard).listBackupHistory(limit: 1);
    final last =
        history.isEmpty ? null : DateTime.tryParse(history.first.createdAt);
    if (!context.mounted ||
        !BackupReminderPolicy.isBackupOverdue(
          lastBackupUtc: last,
          intervalDays: settings.autoBackupIntervalDays,
        )) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(BackupReminderPolicy.warningMessageAr(
        lastBackupUtc: last,
        intervalDays: settings.autoBackupIntervalDays,
      )),
    ));
  }

  Future<void> _guard(
    BuildContext context,
    String fallbackError,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(fallbackError)));
      }
    }
  }

  Future<VaultType?> _pickVaultType(BuildContext context) =>
      showModalBottomSheet<VaultType>(
        context: context,
        isScrollControlled: true,
        builder: (d) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: WorkspaceCards(onPick: (t) => Navigator.pop(d, t)),
          ),
        ),
      );

  Future<void> _addVault(BuildContext context, WidgetRef ref) async {
    final type = await _pickVaultType(context);
    if (type == null || !context.mounted) return;
    final name = await askDialog(context, 'اسم الخزينة');
    if (name == null || !context.mounted) return;
    if (name.trim().isEmpty) {
      showNote(context, 'اسم الخزينة مطلوب.');
      return;
    }
    final protection = await Navigator.of(context).push<ProtectionChoice>(
      MaterialPageRoute(
        builder: (page) => rtlPage(Scaffold(
          appBar: AppBar(title: const Text('تأمين الخزينة')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            ProtectionForm(
              actionLabel: 'إنشاء الخزينة',
              onDone: (choice) => Navigator.pop(page, choice),
            ),
          ]),
        )),
      ),
    );
    if (protection == null || !context.mounted) return;
    await _guard(context, 'تعذر إنشاء الخزينة', () async {
      await createSecuredVault(
          ref.read(serviceProvider), name, type, protection);
      ref.invalidate(vaultsMetaProvider);
    });
  }

  Future<void> _rename(BuildContext context, UserProfileStore profile) async {
    final name = (await askDialog(context, 'اسم العرض'))?.trim();
    if (name == null || name.isEmpty || !context.mounted) return;
    await _guard(context, 'تعذر حفظ الاسم', () => profile.saveName(name));
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final service = ref.read(serviceProvider);
    final dir = backupDir(service.root);
    final files = await dir.exists()
        ? dir.listSync().whereType<File>().toList()
        : <File>[];
    if (!context.mounted) return;
    final choice = await showDialog<Object>(
      context: context,
      builder: (d) => SimpleDialog(
        title: Text(files.isEmpty ? 'لا توجد نسخ احتياطية' : 'اختر نسخة للاستعادة'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(d, 'external'),
            child: const Text('اختيار ملف من الجهاز'),
          ),
          for (final f in files)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, f),
              child: Text(f.uri.pathSegments.last),
            ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;

    await _guard(context, 'تعذر قراءة ملف النسخة', () async {
      final bytes = choice is File
          ? await choice.readAsBytes()
          : (await const MethodChannelSafService().pickDocument())?.bytes;
      if (bytes == null) return;
      final info = inspectBackupEnvelope(bytes);
      if (!context.mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('معاينة النسخة الاحتياطية'),
          content: Text(
            'الإصدار: ${info['version']}\n'
            'مخطط البيانات: ${info['schema_version'] ?? 'v2'}\n'
            'النوع: ${VaultType.fromCode(info['vault_type'] as String?).labelAr}\n'
            'التاريخ: ${info['created_at'] ?? 'غير مسجل'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('متابعة الاستعادة'),
            ),
          ],
        ),
      );
      if (confirm != true || !context.mounted) return;
      final bp = await askDialog(context, 'كلمة مرور النسخة', hide: true);
      if (bp == null || !context.mounted) return;
      final name = await askDialog(context, 'اسم الخزينة الجديدة');
      if (name == null || !context.mounted) return;
      final vp = service.newSecret();
      final id = await restoreBackup(service, bytes, bp, name, vp);
      await service.rememberSecret(id, vp, LockMode.off);
      ref.invalidate(vaultsMetaProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت الاستعادة بنجاح إلى خزينة جديدة.')),
        );
      }
    });
  }

  Future<void> _openVault(
      BuildContext context, WidgetRef ref, VaultMeta meta) async {
    final service = ref.read(serviceProvider);
    await _guard(context, 'تعذر فتح الخزينة', () async {
      final mode = await service.lockMode(meta.id);
      var secret = await service.storedSecret(meta.id);
      final byFinger = mode == LockMode.biometric &&
          await const BiometricService().authenticate();
      if (mode == LockMode.password ||
          (mode == LockMode.biometric && !byFinger)) {
        secret = null;
      }
      VaultSession? opened;
      if (secret != null) {
        try {
          opened = await _throttledUnlock(service, meta.id, secret);
        } on AuthenticationFailedError {
          // تغيير قفل لم يكتمل: نطلب كلمة المرور.
        }
      }
      if (opened == null) {
        if (!context.mounted) return;
        final pass = await askDialog(
            context, 'كلمة مرور ${meta.name}', hide: true);
        if (pass == null) return;
        opened = await _throttledUnlock(service, meta.id, pass);
      }
      final session = opened;
      VaultDb? db;
      try {
        db = await VaultDb.open(session);
        await db.count('matters'); // يفرض الفتح والتحقق من المفتاح الآن.
        if (!context.mounted) return;
        final user = await signInToVault(
          context,
          db,
          meta.type,
          ask: (title, {bool hide = false}) =>
              askDialog(context, title, hide: hide),
          biometric: (userId) async =>
              byFinger ||
              (await service.biometricUser(meta.id) == userId &&
                  await const BiometricService().authenticate()),
        );
        if (user == null || !context.mounted) return;
        final vaultDb = db;
        final hasPin = await UserPinRepository(vaultDb)
            .hasPin(user.userId);
        ReauthGate.lockEnabled = mode != LockMode.off || hasPin;
        ReauthGate.prompt = () async {
          if (!context.mounted) return false;
          final current = await service.lockMode(meta.id);
          if (current == LockMode.biometric &&
              await const BiometricService().authenticate()) {
            return true;
          }
          if (!await UserPinRepository(vaultDb)
              .hasPin(user.userId)) {
            return current != LockMode.biometric;
          }
          if (!context.mounted) return false;
          final pin = await askDialog(
              context, 'أعد إدخال رمزك للمتابعة', hide: true);
          if (pin == null) return false;
          try {
            await UserPinRepository(vaultDb)
                .verify(user.userId, pin.trim());
            return true;
          } on AppError catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(e.messageAr)));
            }
            return false;
          }
        };
        final settings = await SettingsRepository(db, user.guard)
            .loadSettings();
        await service.setAttemptLimit(
            meta.id, settings.failedAttemptsLimit);
        appAppearance.value = settings;
        try {
          final made = await AutoBackup(
            session: session,
            db: db,
            guard: user.guard,
            keys: service.keys,
            directory: backupDir(service.root),
          ).runIfDue(settings);
          if (made != null && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('أُنشئت نسخة احتياطية تلقائية.')));
          }
        } catch (_) {
          // فشل النسخ لا يمنع فتح الخزينة.
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('تعذر النسخ الاحتياطي التلقائي.')));
          }
        }
        if (context.mounted &&
            user.guard.can(AppPermission.backupCreate)) {
          await _warnIfBackupOverdue(
              context, db, user.guard, settings);
        }
        try {
          // يستعيد المنبهات المفقودة (استعادة نسخة، تحديث التطبيق).
          await ReminderRepository(db, const MethodChannelAlarmService(),
                  guard: user.guard)
              .rescheduleAll();
        } catch (_) {
          // تعذر الجدولة لا يمنع فتح الخزينة.
        }
        if (!context.mounted) return;
        await context.push(
          '/vault',
          extra: OpenVault(
            meta: meta,
            session: session,
            db: db,
            guard: user.guard,
            userId: user.userId,
          ),
        );
      } finally {
        // الحد قد يكون تغيّر من الإعدادات أثناء الجلسة.
        final latest = appAppearance.value;
        if (latest != null) {
          await service.setAttemptLimit(
              meta.id, latest.failedAttemptsLimit);
          appAppearance.value = null;
        }
        ReauthGate.lockEnabled = true;
        await db?.close();
        session.lock();
        ref.invalidate(vaultsMetaProvider);
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vaults = ref.watch(vaultsMetaProvider);
    final service = ref.read(serviceProvider);
    final profile = ref.read(userProfileStoreProvider);

    final screen = Scaffold(
      appBar: AppBar(
        title: const Text('الخزائن المحلية'),
        actions: [
          const ThemeToggleButton(),
          PopupMenuButton<String>(
            tooltip: 'المزيد',
            icon: const Icon(AppIcons.moreVert),
            onSelected: (v) {
              switch (v) {
                case 'restore':
                  _restore(context, ref);
                case 'legal':
                  openPage(context, const LegalHubScreen());
                case 'licenses':
                  showLicensePage(
                      context: context, applicationName: 'LegalDesk Sudan');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'restore', child: Text('استعادة نسخة')),
              PopupMenuItem(value: 'legal', child: Text('القانونية والمساعدة')),
              PopupMenuItem(value: 'licenses', child: Text('التراخيص')),
            ],
          ),
        ],
      ),
      body: vaults.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(child: Text('تعذر قراءة الخزائن')),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              art: Art.vault,
              area: Area.overview,
              title: 'لا توجد خزائن بعد. أنشئ خزينة محلية للبدء.',
              hint: 'الخزينة مساحة مشفرة على هذا الجهاز، لها كلمة مرور خاصة بها.',
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
            children: [
              if (profile != null)
                ValueListenableBuilder<String>(
                  valueListenable: userDisplayName,
                  builder: (context, name, _) => name.isEmpty
                      ? const SizedBox.shrink()
                      : Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: () => _rename(context, profile),
                            icon: const Icon(AppIcons.editOutlined),
                            label: Text('مرحباً، $name'),
                          ),
                        ),
                ),
              Text('اختر خزينة لفتحها', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'بيانات كل خزينة مشفرة ومعزولة على هذا الجهاز.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final meta in items)
                SpineCard(
                  area: meta.color != null
                      ? Area.values[meta.color!]
                      : vaultArea(meta.type),
                  child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  leading: AreaIcon(vaultIcon(meta.type), area: vaultArea(meta.type)),
                  title: Text(meta.name),
                  subtitle: Text(meta.type.labelAr),
                  trailing: IconButton(
                    tooltip: 'إدارة الخزينة',
                    icon: const Icon(AppIcons.editOutlined),
                    onPressed: () => manageVault(context, service, meta, items,
                        () => ref.invalidate(vaultsMetaProvider)),
                  ),
                  onTap: () => _openVault(context, ref, meta),
                ),
                ),
            ],
          ),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(AppIcons.add),
        label: const Text('خزينة جديدة'),
        onPressed: () => _addVault(context, ref),
      ),
    );
    final id = openOnStart;
    if (id == null) return screen;
    return _OpenOnce(
      open: () async {
        final meta = await service.getMeta(id);
        if (meta != null && context.mounted) {
          await _openVault(context, ref, meta);
        }
      },
      child: screen,
    );
  }
}

class _OpenOnce extends StatefulWidget {
  const _OpenOnce({required this.open, required this.child});
  final Future<void> Function() open;
  final Widget child;

  @override
  State<_OpenOnce> createState() => _OpenOnceState();
}

class _OpenOnceState extends State<_OpenOnce> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.open());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
