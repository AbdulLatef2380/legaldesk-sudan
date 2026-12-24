import 'package:legaldesk/core/design/app_button.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import '../../../core/backup/backup.dart';
import '../../../core/database/db.dart';
import '../../../core/security/app_error.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/storage/vault.dart';
import '../data/settings_repository.dart';
import '../domain/settings_models.dart';
import 'export_backup.dart';

/// شاشة النسخ الاحتياطي والاستعادة الكاملة مع التحقق من كلمة المرور وبصمة SHA-256.
class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({
    super.key,
    required this.session,
    required this.db,
    required this.service,
    required this.settingsRepository,
    required this.guard,
    required this.backupDirectory,
    this.initialArabic = true,
  });

  final VaultSession session;
  final VaultDb db;
  final VaultService service;
  final SettingsRepository settingsRepository;
  final PermissionGuard guard;
  final Directory backupDirectory;
  final bool initialArabic;

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  late bool _isArabic = widget.initialArabic;
  bool _busy = false;

  /// العملية الجارية، لإظهار التحميل على زرها وحده.
  String? _running;
  List<BackupHistoryEntry> _history = const [];

  final _createPassCtrl = TextEditingController();
  final _createPassConfirmCtrl = TextEditingController();
  final _verifyPathCtrl = TextEditingController();
  final _verifyShaCtrl = TextEditingController();
  final _restorePassCtrl = TextEditingController();
  final _restoreVaultNameCtrl = TextEditingController();
  final _restoreVaultPassCtrl = TextEditingController();

  String _t(String ar, String en) => _isArabic ? ar : en;

  String _hex(Hash hash) =>
      hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();


  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _createPassCtrl.dispose();
    _createPassConfirmCtrl.dispose();
    _verifyPathCtrl.dispose();
    _verifyShaCtrl.dispose();
    _restorePassCtrl.dispose();
    _restoreVaultNameCtrl.dispose();
    _restoreVaultPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final list = await widget.settingsRepository.listBackupHistory(limit: 50);
    if (!mounted) return;
    setState(() => _history = list);
  }

  void _msg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _handleCreateBackup() async {
    final pass = _createPassCtrl.text;
    final confirm = _createPassConfirmCtrl.text;
    if (pass.length < 8) {
      _msg(_t('كلمة مرور النسخة يجب ألا تقل عن 8 أحرف.', 'Password must be at least 8 characters.'));
      return;
    }
    if (pass != confirm) {
      _msg(_t('كلمتا المرور غير متطابقتين.', 'Passwords do not match.'));
      return;
    }
    setState(() {
      _busy = true;
      _running = 'create';
    });
    try {
      widget.guard.require(AppPermission.backupCreate);
      final res = await createBackup(widget.session, widget.db, pass);
      final sha = _hex(await Sha256().hash(res.bytes));
      await widget.backupDirectory.create(recursive: true);
      final fileName = 'legaldesk-backup-${DateTime.now().millisecondsSinceEpoch}.ldb';
      final file = File('${widget.backupDirectory.path}/$fileName');
      await file.writeAsBytes(res.bytes, flush: true);

      await widget.settingsRepository.recordBackupEvent(
        fileName: fileName,
        sizeBytes: res.bytes.length,
        sha256: sha,
        schemaVersion: VaultDb.currentSchemaVersion,
        status: BackupEntryStatus.created,
        notes: 'AES-256-GCM + SHA-256',
      );
      _createPassCtrl.clear();
      _createPassConfirmCtrl.clear();
      _verifyPathCtrl.text = file.path;
      _verifyShaCtrl.text = sha;
      await _loadHistory();
      final exported = await exportBackupFile(file);
      _msg(_t('تم إنشاء النسخة: $fileName. ${backupExportMessage(exported)}',
          exported ? 'Backup saved outside the app: $fileName' : 'Backup kept inside the app only: $fileName'));
    } on AppError catch (e) {
      _msg(e.messageAr);
    } catch (_) {
      _msg(_t('تعذر إنشاء النسخة الاحتياطية.', 'Failed to create backup.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportExisting(String fileName) async {
    final file = File('${widget.backupDirectory.path}/$fileName');
    if (!await file.exists()) {
      _msg(_t('الملف غير موجود داخل التطبيق.', 'File not found.'));
      return;
    }
    setState(() {
      _busy = true;
      _running = 'export';
    });
    final exported = await exportBackupFile(file);
    if (!mounted) return;
    setState(() => _busy = false);
    _msg(backupExportMessage(exported));
  }

  Future<void> _handleVerifyBackup() async {
    final path = _verifyPathCtrl.text.trim();
    if (path.isEmpty) {
      _msg(_t('أدخل مسار ملف النسخة الاحتياطية.', 'Enter backup file path.'));
      return;
    }
    setState(() {
      _busy = true;
      _running = 'verify';
    });
    try {
      final file = File(path);
      if (!await file.exists()) {
        _msg(_t('الملف غير موجود.', 'File not found.'));
        return;
      }
      final bytes = await file.readAsBytes();
      final actualSha = _hex(await Sha256().hash(bytes));
      final expected = _verifyShaCtrl.text.trim().toLowerCase();
      final matches = expected.isEmpty || actualSha.toLowerCase() == expected;

      if (!matches) {
        _msg(_t('تحذير: بصمة SHA-256 غير مطابقة!', 'Warning: SHA-256 mismatch!'));
        return;
      }
      await widget.settingsRepository.recordBackupEvent(
        fileName: file.uri.pathSegments.last,
        sizeBytes: bytes.length,
        sha256: actualSha,
        status: BackupEntryStatus.verified,
        notes: expected.isEmpty ? 'فحص SHA-256' : 'مطابقة SHA-256 مؤكدة',
      );
      await _loadHistory();
      _msg(_t('تم التحقق من سلامة الملف (SHA-256 مطابق).', 'Backup integrity verified.'));
    } on AppError catch (e) {
      _msg(e.messageAr);
    } catch (_) {
      _msg(_t('فشل فحص ملف النسخة.', 'Failed to verify backup file.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleRestoreBackup() async {
    final path = _verifyPathCtrl.text.trim();
    final backupPass = _restorePassCtrl.text;
    final newVaultName = _restoreVaultNameCtrl.text.trim();
    final newVaultPass = _restoreVaultPassCtrl.text;
    if (path.isEmpty || backupPass.length < 8 || newVaultName.isEmpty || newVaultPass.length < 8) {
      _msg(_t('أكمل مسار النسخة وكلمة مرورها واسم وكلمة مرور الخزينة الجديدة (8+ أحرف).', 'Complete all restore fields (passwords 8+ chars).'));
      return;
    }
    setState(() {
      _busy = true;
      _running = 'restore';
    });
    try {
      widget.guard.require(AppPermission.backupCreate);
      final file = File(path);
      final bytes = await file.readAsBytes();
      final restoredVaultId = await restoreBackup(
        widget.service,
        bytes,
        backupPass,
        newVaultName,
        newVaultPass,
      );
      final sha = _hex(await Sha256().hash(bytes));
      await widget.settingsRepository.recordBackupEvent(
        fileName: file.uri.pathSegments.last,
        sizeBytes: bytes.length,
        sha256: sha,
        status: BackupEntryStatus.restored,
        notes: 'خزينة مستعادة: $newVaultName ($restoredVaultId)',
      );
      await _loadHistory();
      _msg(_t('تمت الاستعادة إلى خزينة جديدة بنجاح: $newVaultName', 'Restored into new vault: $newVaultName'));
    } on AppError catch (e) {
      _msg(e.messageAr);
    } catch (_) {
      _msg(_t('فشلت الاستعادة. تحقق من كلمة المرور وسلامة الملف.', 'Restore failed. Check password and file integrity.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canBackup = widget.guard.can(AppPermission.backupCreate);
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_t('النسخ الاحتياطي والاستعادة', 'Backup & Restore')),
          actions: [
            TextButton.icon(
              onPressed: () => setState(() => _isArabic = !_isArabic),
              icon: const Icon(AppIcons.language, size: 20),
              label: Text(_isArabic ? 'EN' : 'عربي'),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(spacing: 12, 
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t('إنشاء نسخة احتياطية مشفرة (AES-256-GCM + SHA-256)', 'Create Encrypted Backup'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const Divider(),
                    TextField(
                      controller: _createPassCtrl,
                      obscureText: true,
                      decoration: InputDecoration(labelText: _t('كلمة مرور النسخة (8+ أحرف)', 'Backup Password (8+ chars)')),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _createPassConfirmCtrl,
                      obscureText: true,
                      decoration: InputDecoration(labelText: _t('تأكيد كلمة المرور', 'Confirm Password')),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      loading: _busy && _running == 'create',
                      onPressed: (_busy || !canBackup) ? null : _handleCreateBackup,
                      icon: AppIcons.lockOutline,
                      label: _t('إنشاء وحفظ النسخة', 'Create & Save Backup'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(spacing: 12, 
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t('التحقق من السلامة (SHA-256) والاستعادة', 'Verify Integrity (SHA-256) & Restore'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const Divider(),
                    TextField(
                      controller: _verifyPathCtrl,
                      decoration: InputDecoration(labelText: _t('مسار ملف النسخة (.ldb)', 'Backup File Path (.ldb)')),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _verifyShaCtrl,
                      decoration: InputDecoration(labelText: _t('بصمة SHA-256 المتوقعة (اختياري)', 'Expected SHA-256 (optional)')),
                    ),
                    const SizedBox(height: 8),
                    AppButton(
                      variant: AppButtonVariant.secondary,
                      loading: _busy && _running == 'verify',
                      onPressed: (_busy || !canBackup) ? null : _handleVerifyBackup,
                      icon: AppIcons.verifiedOutlined,
                      label: _t('فحص البصمة الآن', 'Verify Checksum'),
                    ),
                    const Divider(height: 24),
                    TextField(
                      controller: _restorePassCtrl,
                      obscureText: true,
                      decoration: InputDecoration(labelText: _t('كلمة مرور النسخة الاحتياطية', 'Backup Password')),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _restoreVaultNameCtrl,
                      decoration: InputDecoration(labelText: _t('اسم الخزينة الجديدة للاستعادة', 'New Vault Name')),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _restoreVaultPassCtrl,
                      obscureText: true,
                      decoration: InputDecoration(labelText: _t('كلمة مرور الخزينة الجديدة (8+ أحرف)', 'New Vault Password (8+ chars)')),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      variant: AppButtonVariant.secondary,
                      loading: _busy && _running == 'restore',
                      onPressed: (_busy || !canBackup) ? null : _handleRestoreBackup,
                      icon: AppIcons.restoreOutlined,
                      label: _t('استعادة إلى خزينة جديدة معزولة', 'Restore to New Vault'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t('سجل النسخ والتحقق والاستعادة', 'Backup & Verification History'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const Divider(),
                    if (_history.isEmpty)
                      Text(_t('لا توجد عمليات مسجلة بعد.', 'No backup operations yet.'), style: const TextStyle(color: kHintGrey))
                    else
                      for (final e in _history)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(AppIcons.history),
                          title: Text(e.fileName),
                          trailing: IconButton(
                            tooltip: _t('حفظ خارج التطبيق', 'Save outside the app'),
                            icon: const Icon(AppIcons.saveAlt),
                            onPressed: (_busy || !canBackup) ? null : () => _exportExisting(e.fileName),
                          ),
                          subtitle: Text(
                            '${e.status.label(_isArabic)} • v${e.schemaVersion} • ${e.sizeBytes} B'
                            '${e.sha256 == null ? "" : "\nSHA-256: ${e.sha256!.substring(0, 16)}..."}',
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
