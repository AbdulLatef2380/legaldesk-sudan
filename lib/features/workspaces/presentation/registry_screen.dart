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
  const RegistryScreen({super.key});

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
      showDialog<VaultType>(
        context: context,
        builder: (d) => SimpleDialog(
          title: const Text('اختر نوع الخزينة'),
          children: [
            for (final t in VaultType.values)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(d, t),
                child: Text(t.labelAr),
              ),
          ],
        ),
      );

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
      final vp =
          await askDialog(context, 'كلمة مرور الخزينة الجديدة', hide: true);
      if (vp == null || !context.mounted) return;

      await restoreBackup(service, bytes, bp, name, vp);
      ref.invalidate(vaultsMetaProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت الاستعادة بنجاح إلى خزينة جديدة.')),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vaults = ref.watch(vaultsMetaProvider);
    final service = ref.read(serviceProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('الخزائن المحلية'),
        actions: [
          IconButton(
            tooltip: 'القانونية والمساعدة',
            icon: const Icon(Icons.gavel_outlined),
            onPressed: () => openPage(context, const LegalHubScreen()),
          ),
          IconButton(
            tooltip: 'التراخيص',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showLicensePage(
                context: context, applicationName: 'LegalDesk Sudan'),
          ),
          IconButton(
            tooltip: 'استعادة نسخة',
            icon: const Icon(Icons.restore),
            onPressed: () => _restore(context, ref),
          ),
        ],
      ),
      body: vaults.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(child: Text('تعذر قراءة الخزائن')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Text('لا توجد خزائن بعد. أنشئ خزينة محلية للبدء.'),
            );
          }
          return ListView(
            children: [
              for (final meta in items)
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: Text(meta.name),
                  subtitle: Text(meta.type.labelAr),
                  onTap: () async {
                    final pass = await askDialog(
                      context,
                      'كلمة مرور ${meta.name}',
                      hide: true,
                    );
                    if (pass == null || !context.mounted) return;
                    await _guard(context, 'تعذر فتح الخزينة', () async {
                      final session = await _throttledUnlock(service, meta.id, pass);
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
                              await service.biometricUser(meta.id) == userId &&
                              await const BiometricService().authenticate(),
                        );
                        if (user == null || !context.mounted) return;
                        final vaultDb = db;
                        ReauthGate.prompt = () async {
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
                        await db?.close();
                        session.lock();
                        ref.invalidate(vaultsMetaProvider);
                      }
                    });
                  },
                ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('خزينة جديدة'),
        onPressed: () async {
          final type = await _pickVaultType(context);
          if (type == null || !context.mounted) return;
          final name = await askDialog(context, 'اسم الخزينة');
          if (name == null || !context.mounted) return;
          final pass = await askDialog(
            context,
            'كلمة المرور (8 أحرف على الأقل)',
            hide: true,
          );
          if (pass == null || !context.mounted) return;
          await _guard(context, 'تعذر إنشاء الخزينة', () async {
            await service.create(name, pass, type: type);
            ref.invalidate(vaultsMetaProvider);
          });
        },
      ),
    );
  }
}
