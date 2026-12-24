import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/theme/theme_mode_store.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../core/permissions/rbac.dart';
import '../data/settings_repository.dart';
import '../domain/settings_models.dart';

/// شاشة الإعدادات والأمان والنسخ الاحتياطي والتخصيص واللغة والثيم (هاتف / تابلت، RTL/LTR).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.repository,
    required this.guard,
    this.actorId = 'local',
    this.onSettingsChanged,
    this.onCreateBackup,
    this.onVerifyBackup,
    this.onRestoreBackup,
    this.onOpenBackupRestore,
    this.onOpenUsersPermissions,
    this.extraTiles = const [],
  });

  final List<Widget> extraTiles;

  final SettingsRepository repository;
  final PermissionGuard guard;
  final String actorId;
  final void Function(AppSettingsModel updated)? onSettingsChanged;
  final Future<void> Function()? onCreateBackup;
  final Future<void> Function()? onVerifyBackup;
  final Future<void> Function()? onRestoreBackup;
  final VoidCallback? onOpenBackupRestore;
  final VoidCallback? onOpenUsersPermissions;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppSettingsModel? _draft;
  List<BackupHistoryEntry> _history = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _isArabic => (_draft?.language ?? AppLanguage.arabic) == AppLanguage.arabic;

  bool get _canEditSecurity =>
      widget.guard.can(AppPermission.userManage) ||
      widget.guard.role == AppRole.vaultOwner ||
      widget.guard.role == AppRole.lawyer;

  bool get _canManageBackup => widget.guard.can(AppPermission.backupCreate);

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final settings = await widget.repository.loadSettings();
      final history = await widget.repository.listBackupHistory();
      if (!mounted) return;
      setState(() {
        _draft = settings;
        _history = history;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل الإعدادات.';
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    final current = _draft;
    if (current == null) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.repository.saveSettings(
        current,
        actorId: widget.actorId,
      );
      if (!mounted) return;
      setState(() {
        _draft = saved;
        _saving = false;
      });
      widget.onSettingsChanged?.call(saved);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_t('تم حفظ الإعدادات بنجاح.', 'Settings saved.')),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  void _update(AppSettingsModel next) => setState(() => _draft = next);

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: PaneAppBar(
          title: Text(_t('الإعدادات والأمان', 'Settings & Security')),
          actions: [
            if (!_loading && _draft != null)
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(AppIcons.saveOutlined, size: 18),
                label: Text(_t('حفظ', 'Save')),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null || _draft == null
                ? Center(child: Text(_error ?? _t('لا توجد بيانات.', 'No data.')))
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 800;
                      final cards = [
                        _buildLanguageAndThemeCard(_draft!),
                        _buildCustomizationCard(_draft!),
                        _buildSecurityCard(_draft!),
                        if (widget.extraTiles.isNotEmpty) Card(child: Column(children: widget.extraTiles)),
                        _buildBackupCard(_draft!),
                      ];
                      if (isWide) {
                        return SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  children: [
                                    cards[0],
                                    const SizedBox(height: 12),
                                    cards[1],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  children: [
                                    cards[2],
                                    const SizedBox(height: 12),
                                    cards[3],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          for (final c in cards) ...[
                            c,
                            const SizedBox(height: 12),
                          ],
                        ],
                      );
                    },
                  ),
      ),
    );
  }

  Widget _buildLanguageAndThemeCard(AppSettingsModel s) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cardHeader(
                AppIcons.paletteOutlined,
                _t('اللغة والمظهر والثيم', 'Language, Appearance & Theme'),
              ),
              const Divider(),
              DropdownButtonFormField<AppLanguage>(
                value: s.language,
                decoration: InputDecoration(
                  labelText: _t('لغة الواجهة', 'Interface Language'),
                ),
                items: [
                  for (final lang in AppLanguage.values)
                    DropdownMenuItem(
                      value: lang,
                      child: Text(lang.label(_isArabic)),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) _update(s.copyWith(language: v));
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<AppThemePreference>(
                value: s.themePreference,
                decoration: InputDecoration(
                  labelText: _t('وضع الثيم', 'Theme Mode'),
                ),
                items: [
                  for (final mode in AppThemePreference.values)
                    DropdownMenuItem(
                      value: mode,
                      child: Text(mode.label(_isArabic)),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setThemeChoice(switch (v) {
                    AppThemePreference.light => ThemeMode.light,
                    AppThemePreference.dark => ThemeMode.dark,
                    AppThemePreference.system => ThemeMode.system,
                  });
                  _update(s.copyWith(themePreference: v));
                },
              ),
              const SizedBox(height: 12),
              Text(_t('لون الأزرار والتحديد', 'Accent Color')),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in ThemeColorPreset.defaults)
                    ChoiceChip(
                      label: Text(preset.label(_isArabic)),
                      selected: s.primaryColorHex == preset.hex,
                      onSelected: (_) =>
                          _update(s.copyWith(primaryColorHex: preset.hex)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: AppSettingsModel.supportedFonts.contains(s.fontFamily)
                    ? s.fontFamily
                    : 'Traditional Arabic',
                decoration: InputDecoration(
                  labelText: _t('نوع الخط', 'Font Family'),
                ),
                items: [
                  for (final f in AppSettingsModel.supportedFonts)
                    DropdownMenuItem(value: f, child: Text(f)),
                ],
                onChanged: (v) {
                  if (v != null) _update(s.copyWith(fontFamily: v));
                },
              ),
              const SizedBox(height: 12),
              Text(
                '${_t('حجم الخط النسبي', 'Font Scale')}: ${s.fontScale.toStringAsFixed(1)}x',
              ),
              Slider(
                min: 0.8,
                max: 1.6,
                divisions: 8,
                value: s.fontScale,
                onChanged: (v) => _update(s.copyWith(fontScale: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('الوضع المضغوط للقوائم', 'Compact List Layout')),
                value: s.compactMode,
                onChanged: (v) => _update(s.copyWith(compactMode: v)),
              ),
            ],
          ),
        ),
      );

  Widget _buildCustomizationCard(AppSettingsModel s) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cardHeader(
                AppIcons.tuneOutlined,
                _t('التخصيص وسلوك البداية', 'Customization & Startup'),
              ),
              const Divider(),
              DropdownButtonFormField<String>(
                value: s.defaultHomeSection,
                decoration: InputDecoration(
                  labelText: _t('الشاشة الافتراضية عند الفتح', 'Default Landing Screen'),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'dashboard',
                    child: Text(_t('لوحة التحكم', 'Dashboard')),
                  ),
                  DropdownMenuItem(
                    value: 'cases',
                    child: Text(_t('القضايا', 'Cases')),
                  ),
                  DropdownMenuItem(
                    value: 'documents',
                    child: Text(_t('المستندات', 'Documents')),
                  ),
                  DropdownMenuItem(
                    value: 'reminders',
                    child: Text(_t('التذكيرات', 'Reminders')),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) _update(s.copyWith(defaultHomeSection: v));
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(AppIcons.badgeOutlined),
                title: Text(_t('الدور الحالي', 'Current Role')),
                subtitle: Text(widget.guard.role.labelAr),
              ),
            ],
          ),
        ),
      );

  Widget _buildSecurityCard(AppSettingsModel s) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cardHeader(
                AppIcons.securityOutlined,
                _t('الأمان والخصوصية', 'Security & Privacy'),
              ),
              const Divider(),
              if (!_canEditSecurity)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _t(
                      'تعديل سياسات الأمان يتطلب صلاحية إدارة المستخدمين أو مالك الخزينة.',
                      'Security policy changes require user management permission.',
                    ),
                    style: const TextStyle(color: kHintGrey, fontSize: 12),
                  ),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('القفل التلقائي (دقائق)', 'Auto-Lock Timeout (min)')),
                trailing: DropdownButton<int>(
                  value: s.autoLockMinutes,
                  items: const [1, 3, 5, 10, 15, 30, 60]
                      .map((m) => DropdownMenuItem(value: m, child: Text('$m')))
                      .toList(),
                  onChanged: !_canEditSecurity
                      ? null
                      : (v) {
                          if (v != null) _update(s.copyWith(autoLockMinutes: v));
                        },
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('حد محاولات الدخول الخاطئة', 'Failed Attempts Limit')),
                trailing: DropdownButton<int>(
                  value: s.failedAttemptsLimit,
                  items: const [3, 5, 7, 10]
                      .map((c) => DropdownMenuItem(value: c, child: Text('$c')))
                      .toList(),
                  onChanged: !_canEditSecurity
                      ? null
                      : (v) {
                          if (v != null) {
                            _update(s.copyWith(failedAttemptsLimit: v));
                          }
                        },
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('منع لقطات الشاشة (FLAG_SECURE)', 'Screenshot Protection')),
                value: s.screenshotProtection,
                onChanged: !_canEditSecurity
                    ? null
                    : (v) => _update(s.copyWith(screenshotProtection: v)),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(AppIcons.verifiedUserOutlined),
                title: Text(_t('سجل التدقيق غير القابل للتعديل', 'Immutable Audit Log')),
                subtitle: Text(
                  _t('مفعّل دائماً ولا يمكن تعطيله.', 'Always enabled (append-only).'),
                ),
              ),
              if (widget.onOpenUsersPermissions != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _canEditSecurity ? widget.onOpenUsersPermissions : null,
                  icon: const Icon(AppIcons.manageAccountsOutlined, size: 18),
                  label: Text(
                    _t('إدارة المستخدمين والصلاحيات والتفويض', 'Manage Users & Permissions'),
                  ),
                ),
              ],
            ],
          ),
        ),
      );

  Widget _buildBackupCard(AppSettingsModel s) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cardHeader(
                AppIcons.backupOutlined,
                _t('النسخ الاحتياطي والاستعادة', 'Backup & Restore'),
              ),
              const Divider(),
              Text(
                '${_t('ملف التشفير', 'Encryption Profile')}: ${SettingsRepository.defaultEncryptionProfile}',
                style: const TextStyle(fontSize: 12, color: kHintGrey),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('نسخ احتياطي محلي تلقائي', 'Auto Local Backup')),
                value: s.autoBackupEnabled,
                onChanged: !_canManageBackup
                    ? null
                    : (v) => _update(s.copyWith(autoBackupEnabled: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('التحقق التلقائي بعد الإنشاء', 'Verify After Create')),
                value: s.backupVerifyAfterCreate,
                onChanged: !_canManageBackup
                    ? null
                    : (v) => _update(s.copyWith(backupVerifyAfterCreate: v)),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('الاحتفاظ بآخر (نسخ)', 'Retention Count')),
                trailing: DropdownButton<int>(
                  value: s.backupRetentionCount,
                  items: const [3, 5, 10, 15, 30]
                      .map((c) => DropdownMenuItem(value: c, child: Text('$c')))
                      .toList(),
                  onChanged: !_canManageBackup
                      ? null
                      : (v) {
                          if (v != null) {
                            _update(s.copyWith(backupRetentionCount: v));
                          }
                        },
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _canManageBackup ? widget.onCreateBackup : null,
                    icon: const Icon(AppIcons.lockOutline, size: 18),
                    label: Text(_t('إنشاء نسخة مشفرة', 'Create Encrypted Backup')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _canManageBackup ? widget.onVerifyBackup : null,
                    icon: const Icon(AppIcons.factCheckOutlined, size: 18),
                    label: Text(_t('فحص نسخة', 'Verify Backup')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _canManageBackup ? widget.onRestoreBackup : null,
                    icon: const Icon(AppIcons.restoreOutlined, size: 18),
                    label: Text(_t('استعادة', 'Restore')),
                  ),
                  if (widget.onOpenBackupRestore != null)
                    FilledButton.tonalIcon(
                      onPressed: _canManageBackup ? widget.onOpenBackupRestore : null,
                      icon: const Icon(AppIcons.verifiedOutlined, size: 18),
                      label: Text(_t('إدارة النسخ والتحقق (SHA-256)', 'Backup & SHA-256 Screen')),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _t('سجل النسخ الاحتياطية الحديثة', 'Recent Backup History'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              if (_history.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _t('لا توجد نسخ مسجلة بعد.', 'No backups recorded yet.'),
                    style: const TextStyle(color: kHintGrey),
                  ),
                )
              else
                for (final entry in _history.take(5))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(AppIcons.archiveOutlined, size: 18),
                    title: Text(entry.fileName),
                    subtitle: Text(
                      '${entry.status.label(_isArabic)} • v${entry.schemaVersion} • ${entry.sizeBytes} B',
                    ),
                    trailing: Text(
                      entry.createdAt.length >= 10
                          ? entry.createdAt.substring(0, 10)
                          : entry.createdAt,
                      style: const TextStyle(fontSize: 11, color: kHintGrey),
                    ),
                  ),
            ],
          ),
        ),
      );

  Widget _cardHeader(IconData icon, String title) => Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
          ),
        ],
      );
}
