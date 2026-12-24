import 'package:legaldesk/core/design/tokens.dart';
import 'package:legaldesk/core/design/app_expansion_tile.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/theme/theme_mode_store.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import '../../workspaces/navigation/domain/navigation_models.dart';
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
    this.securityTiles = const [],
    this.dataTiles = const [],
    this.aboutTiles = const [],
    this.backupTiles = const [],
  });

  final List<Widget> securityTiles;
  final List<Widget> dataTiles;
  final List<Widget> aboutTiles;
  final List<Widget> backupTiles;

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
                icon: const Icon(AppIcons.saveOutlined, size: 20),
                label: Text(_t('حفظ', 'Save')),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null || _draft == null
                ? Center(child: Text(_error ?? _t('لا توجد بيانات.', 'No data.')))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Card(
                          child: Column(children: [
                            for (final (i, section) in _sections(_draft!).indexed) ...[
                              if (i > 0) const Divider(),
                              section,
                            ],
                          ]),
                        ),
                      ),
                    ),
                  ),
      ),
    );
  }

  Widget _section(IconData icon, String ar, String en, List<Widget> children,
          {bool open = false}) =>
      AppExpansionTile(
        leading: Icon(icon),
        title: Text(_t(ar, en), style: const TextStyle(fontWeight: FontWeight.w600)),
        initiallyExpanded: open,
        maintainState: true,
        childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      );

  Widget _info(String title, String value) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(value),
      );

  Widget _choice<V>(String title, V value, List<V> values,
          String Function(V) label, ValueChanged<V>? onChanged) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: DropdownButtonFormField<V>(icon: const Icon(AppIcons.expandMore), 
          value: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: title),
          // القيمة المحفوظة تبقى ضمن القائمة ولو لم تكن من الخيارات المعتادة.
          items: [
            for (final v in {...values, value})
              DropdownMenuItem(value: v, child: Text(label(v))),
          ],
          onChanged: onChanged == null
              ? null
              : (v) {
                  if (v != null) onChanged(v);
                },
        ),
      );

  Widget _switch(String title, bool value, ValueChanged<bool>? onChanged,
          [String? note]) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: note == null ? null : Text(note),
        value: value,
        onChanged: onChanged,
      );

  void _customColor(AppSettingsModel s, String input) {
    final hex = '#${input.trim().replaceFirst('#', '').toUpperCase()}';
    final valid = RegExp(r'^#[0-9A-F]{6}$').hasMatch(hex);
    // اللون الفاتح جداً يجعل نص الأزرار غير مقروء.
    if (!valid ||
        Color(0xFF000000 | int.parse(hex.substring(1), radix: 16))
                .computeLuminance() >
            0.35) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t('أدخل لوناً داكناً بصيغة RRGGBB.',
              'Enter a dark color as RRGGBB.'))));
      return;
    }
    _update(s.copyWith(primaryColorHex: hex));
  }

  List<Widget> _sections(AppSettingsModel s) {
    void Function(T)? when<T>(bool allowed, void Function(T) f) =>
        allowed ? f : null;
    return [
      _section(AppIcons.paletteOutlined, 'المظهر والألوان والخلفية',
          'Appearance', open: true, [
        _choice<AppThemePreference>(_t('وضع الثيم', 'Theme mode'),
            s.themePreference, AppThemePreference.values,
            (v) => v.label(_isArabic), (v) {
          setThemeChoice(switch (v) {
            AppThemePreference.light => ThemeMode.light,
            AppThemePreference.dark => ThemeMode.dark,
            AppThemePreference.system => ThemeMode.system,
          });
          _update(s.copyWith(themePreference: v));
        }),
        const SizedBox(height: 8),
        Text(_t('لون الأزرار والتحديد', 'Accent color')),
        Wrap(spacing: 8, children: [
          for (final c in ThemeColorPreset.defaults)
            ChoiceChip(
              avatar: CircleAvatar(
                  backgroundColor: Color(
                      0xFF000000 | int.parse(c.hex.substring(1), radix: 16))),
              label: Text(c.label(_isArabic)),
              selected: s.primaryColorHex == c.hex,
              onSelected: (_) => _update(s.copyWith(primaryColorHex: c.hex)),
            ),
        ]),
        TextFormField(
          key: ValueKey(s.primaryColorHex),
          initialValue: s.primaryColorHex,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
              labelText: _t('لون مخصص (ثم زر الإدخال)', 'Custom color (press enter)')),
          onFieldSubmitted: (v) => _customColor(s, v),
        ),
        const SizedBox(height: 12),
        Text(_t('خلفية الصفحات (تطبق فوراً)', 'Page background (instant)')),
        ValueListenableBuilder<AppBackground>(
          valueListenable: appBackground,
          builder: (context, current, _) => Wrap(spacing: 8, children: [
            for (final b in AppBackground.values)
              ChoiceChip(
                avatar: CircleAvatar(
                    backgroundColor:
                        Theme.of(context).brightness == Brightness.dark
                            ? b.dark
                            : b.light),
                label: Text(_t(b.labelAr, b.labelEn)),
                selected: current == b,
                onSelected: (_) => setBackground(b),
              ),
          ]),
        ),
        _choice<String>(
            _t('خط الواجهة', 'Interface font'),
            s.fontFamily == 'System' ? 'System' : AppFonts.ui,
            const [AppFonts.ui, 'System'],
            (v) => v == 'System' ? _t('خط الجهاز', 'Device font') : 'IBM Plex Sans Arabic',
            (v) => _update(s.copyWith(fontFamily: v))),
        const SizedBox(height: 8),
        Text('${_t('حجم الخط', 'Font size')}: ${s.fontScale.toStringAsFixed(1)}x'),
        Slider(
          min: 0.8,
          max: 1.6,
          divisions: 8,
          value: s.fontScale,
          onChanged: (v) => _update(s.copyWith(fontScale: v)),
        ),
        _switch(_t('قوائم مضغوطة', 'Compact lists'), s.compactMode,
            (v) => _update(s.copyWith(compactMode: v))),
      ]),
      _section(AppIcons.language, 'اللغة وبدء التشغيل', 'Language & startup', [
        _choice<AppLanguage>(_t('اللغة', 'Language'), s.language,
            AppLanguage.values, (v) => v.label(_isArabic),
            (v) => _update(s.copyWith(language: v))),
        _choice<String>(
            _t('الشاشة الأولى عند فتح الخزينة', 'Start screen'),
            s.defaultHomeSection,
            const ['dashboard', 'cases', 'documents', 'reminders'],
            (v) => NavDestinationId.values
                .firstWhere((d) => d.code == v,
                    orElse: () => NavDestinationId.dashboard)
                .label(_isArabic),
            (v) => _update(s.copyWith(defaultHomeSection: v))),
        _info(_t('الدور الحالي', 'Current role'), widget.guard.role.labelAr),
        Text(_t('تسري اللغة والشاشة الأولى عند فتح الخزينة من جديد.',
            'Language and start screen apply next time you open the vault.')),
      ]),
      _section(AppIcons.securityOutlined, 'الحماية والأمان', 'Security', [
        if (!_canEditSecurity)
          Text(_t('تعديل سياسات الأمان يتطلب صلاحية إدارة المستخدمين.',
              'Changing security policy requires user management permission.')),
        _choice<int>(_t('القفل التلقائي (دقائق)', 'Auto-lock (minutes)'),
            s.autoLockMinutes, const [1, 3, 5, 10, 15, 30, 60], (v) => '$v',
            when(_canEditSecurity, (v) => _update(s.copyWith(autoLockMinutes: v)))),
        _choice<int>(_t('حد محاولات الدخول الخاطئة', 'Failed attempts limit'),
            s.failedAttemptsLimit, const [3, 5, 7, 10], (v) => '$v',
            when(_canEditSecurity, (v) => _update(s.copyWith(failedAttemptsLimit: v)))),
        _switch(_t('منع لقطات الشاشة', 'Block screenshots'), s.screenshotProtection,
            when(_canEditSecurity, (v) => _update(s.copyWith(screenshotProtection: v)))),
        ...widget.securityTiles,
        if (widget.onOpenUsersPermissions != null)
          ListTile(
            leading: const Icon(AppIcons.manageAccountsOutlined),
            title: Text(_t('المستخدمون والصلاحيات', 'Users & permissions')),
            enabled: _canEditSecurity,
            onTap: widget.onOpenUsersPermissions,
          ),
        _info(_t('سجل التدقيق', 'Audit log'),
            _t('مفعّل دائماً ولا يمكن تعطيله.', 'Always on.')),
      ]),
      _section(AppIcons.lockOutline, 'التشفير', 'Encryption', [
        Text(_t('للعرض فقط: هذه القيم ثابتة في التطبيق.',
            'Read only: these values are fixed.')),
        _info(_t('الملفات', 'Files'), 'AES-256-GCM'),
        _info(_t('اشتقاق المفتاح من كلمة المرور', 'Password key derivation'),
            'Argon2id · 19 MiB · 2 iterations'),
        _info(_t('قاعدة البيانات', 'Database'),
            'SQLite3 Multiple Ciphers · HKDF-SHA256'),
        _info(_t('حفظ المفتاح المغلف', 'Wrapped key storage'),
            _t('المخزن الآمن للجهاز', 'Device secure storage')),
        _info(_t('النسخ الاحتياطية', 'Backups'),
            SettingsRepository.defaultEncryptionProfile),
      ]),
      _buildBackupCard(s),
      if (widget.dataTiles.isNotEmpty)
        _section(AppIcons.folderOpen, 'البيانات والأرشفة', 'Data & archive',
            widget.dataTiles),
      if (widget.aboutTiles.isNotEmpty)
        _section(AppIcons.infoOutline, 'حول التطبيق', 'About', widget.aboutTiles),
    ];
  }

  Widget _buildBackupCard(AppSettingsModel s) => _section(
          AppIcons.backupOutlined, 'النسخ الاحتياطي والاستعادة', 'Backup & restore', [
        _switch(
            _t('نسخ تلقائي', 'Auto backup'),
            s.autoBackupEnabled,
            _canManageBackup
                ? (v) => _update(s.copyWith(autoBackupEnabled: v))
                : null,
            _t('عند فتح الخزينة إذا حان الموعد. تبقى النسخة داخل التطبيق فقط.',
                'Runs on vault open when due. Stored inside the app only.')),
        Text('${_t('كل كم يوم (للنسخ والتذكير)', 'Interval in days')}: ${s.autoBackupIntervalDays}'),
        Slider(
          min: 1,
          max: 90,
          divisions: 89,
          label: '${s.autoBackupIntervalDays}',
          value: s.autoBackupIntervalDays.clamp(1, 90).toDouble(),
          onChanged: _canManageBackup
              ? (v) => _update(s.copyWith(autoBackupIntervalDays: v.round()))
              : null,
        ),
        Text('${_t('عدد النسخ التلقائية المحتفظ بها', 'Auto backups kept')}: ${s.backupRetentionCount}'),
        Slider(
          min: 1,
          max: 30,
          divisions: 29,
          label: '${s.backupRetentionCount}',
          value: s.backupRetentionCount.clamp(1, 30).toDouble(),
          onChanged: _canManageBackup
              ? (v) => _update(s.copyWith(backupRetentionCount: v.round()))
              : null,
        ),
        _switch(
            _t('فحص سلامة الملف بعد إنشائه', 'Check file integrity after creating'),
            s.backupVerifyAfterCreate,
            _canManageBackup
                ? (v) => _update(s.copyWith(backupVerifyAfterCreate: v))
                : null),
        ...widget.backupTiles,
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _canManageBackup ? widget.onCreateBackup : null,
                    icon: const Icon(AppIcons.lockOutline, size: 20),
                    label: Text(_t('إنشاء نسخة مشفرة', 'Create Encrypted Backup')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _canManageBackup ? widget.onVerifyBackup : null,
                    icon: const Icon(AppIcons.factCheckOutlined, size: 20),
                    label: Text(_t('فحص نسخة', 'Verify Backup')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _canManageBackup ? widget.onRestoreBackup : null,
                    icon: const Icon(AppIcons.restoreOutlined, size: 20),
                    label: Text(_t('استعادة', 'Restore')),
                  ),
                  if (widget.onOpenBackupRestore != null)
                    FilledButton.tonalIcon(
                      onPressed: _canManageBackup ? widget.onOpenBackupRestore : null,
                      icon: const Icon(AppIcons.verifiedOutlined, size: 20),
                      label: Text(_t('إدارة النسخ والتحقق (SHA-256)', 'Backup & SHA-256 Screen')),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _t('سجل النسخ الاحتياطية الحديثة', 'Recent Backup History'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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
                    leading: const Icon(AppIcons.archiveOutlined, size: 20),
                    title: Text(entry.fileName),
                    subtitle: Text(
                      '${entry.status.label(_isArabic)} • v${entry.schemaVersion} • ${entry.sizeBytes} B',
                    ),
                    trailing: Text(
                      entry.createdAt.length >= 10
                          ? entry.createdAt.substring(0, 10)
                          : entry.createdAt,
                      style: const TextStyle(fontSize: 12, color: kHintGrey),
                    ),
                  ),
      ]);
}
