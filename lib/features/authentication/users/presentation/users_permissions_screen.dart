import 'package:legaldesk/core/design/app_expansion_tile.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/security/app_error.dart';
import '../../../../core/permissions/rbac.dart';
import '../data/user_pin_repository.dart';
import '../data/vault_users_repository.dart';
import '../domain/vault_user_models.dart';

/// شاشة إدارة المستخدمين والأدوار وتفويض الصلاحيات الدقيقة داخل الخزينة.
class UsersPermissionsScreen extends StatefulWidget {
  const UsersPermissionsScreen({
    super.key,
    required this.repository,
    required this.guard,
    this.initialArabic = true,
  });

  final VaultUsersRepository repository;
  final PermissionGuard guard;
  final bool initialArabic;

  @override
  State<UsersPermissionsScreen> createState() => _UsersPermissionsScreenState();
}

class _UsersPermissionsScreenState extends State<UsersPermissionsScreen> {
  late bool _isArabic = widget.initialArabic;
  bool _loading = true;
  List<VaultUserRecord> _users = const [];

  bool get _canManage => widget.guard.can(AppPermission.userManage);
  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await widget.repository.listUsers();
      if (!mounted) return;
      setState(() {
        _users = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _addUserDialog() async {
    final nameCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    var selectedRole = AppRole.assistant;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(_t('إضافة مستخدم محلي', 'Add Local User')),
          content: Column(spacing: 12, 
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: _t('الاسم الكامل', 'Full Name')),
              ),
              const SizedBox(height: 12),
              _pinField(pinCtrl),
              const SizedBox(height: 12),
              DropdownButtonFormField<AppRole>(icon: const Icon(AppIcons.expandMore), 
                value: selectedRole,
                decoration: InputDecoration(labelText: _t('الدور', 'Role')),
                items: [
                  for (final r in AppRole.values)
                    DropdownMenuItem(value: r, child: Text(r.labelAr)),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => selectedRole = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(_t('إضافة', 'Add'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final pin = pinCtrl.text.trim();
      UserPinRepository.validate(pin);
      final user = await widget.repository
          .addUser(displayName: nameCtrl.text, role: selectedRole);
      await widget.repository.setUserPin(user.userId, pin);
      await _load();
      _snack(_t('تمت إضافة المستخدم بنجاح.', 'User added.'));
    } on AppError catch (e) {
      _snack(e.messageAr);
    }
  }

  Widget _pinField(TextEditingController c) => TextField(
        controller: c,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 12,
        decoration: InputDecoration(labelText: _t('الرمز (6-12 رقماً)', 'PIN (6-12 digits)')),
      );

  Future<void> _resetPinDialog(VaultUserRecord u) async {
    final pinCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('رمز ${u.displayName}', 'PIN for ${u.displayName}')),
        content: _pinField(pinCtrl),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(_t('حفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.repository.setUserPin(u.userId, pinCtrl.text.trim()));
  }

  Future<void> _run(Future<void> Function() op) async {
    try {
      await op();
      await _load();
    } on AppError catch (e) {
      _snack(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_t('إدارة المستخدمين والصلاحيات', 'Users & Permissions')),
          actions: [
            TextButton.icon(
              onPressed: () => setState(() => _isArabic = !_isArabic),
              icon: const Icon(AppIcons.language, size: 20),
              label: Text(_isArabic ? 'EN' : 'عربي'),
            ),
          ],
        ),
        floatingActionButton: _canManage
            ? FloatingActionButton.extended(
                onPressed: _addUserDialog,
                icon: const Icon(AppIcons.personAddOutlined),
                label: Text(_t('مستخدم جديد', 'New User')),
              )
            : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _users.isEmpty
                ? Center(
                    child: Text(
                      _t('لا يوجد مستخدمون مسجلون بعد.', 'No local users recorded yet.'),
                      style: const TextStyle(color: kHintGrey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _users.length,
                    itemBuilder: (_, i) {
                      final u = _users[i];
                      return Card(
                        child: AppExpansionTile(
                          leading: Icon(
                            u.isActive ? AppIcons.personOutline : AppIcons.personOffOutlined,
                          ),
                          title: Text(u.displayName),
                          subtitle: Text(
                            '${u.role.labelAr} • ${u.isActive ? _t('نشط', 'Active') : _t('معطّل', 'Inactive')}',
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: DropdownButtonFormField<AppRole>(icon: const Icon(AppIcons.expandMore), 
                                          value: u.role,
                                          decoration: InputDecoration(labelText: _t('تغيير الدور', 'Change Role')),
                                          items: [
                                            for (final r in AppRole.values)
                                              DropdownMenuItem(value: r, child: Text(r.labelAr)),
                                          ],
                                          onChanged: !_canManage
                                              ? null
                                              : (v) {
                                                  if (v != null) {
                                                    _run(() => widget.repository.updateUserRole(userId: u.userId, newRole: v));
                                                  }
                                                },
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      OutlinedButton(
                                        onPressed: !_canManage
                                            ? null
                                            : () => _run(() => widget.repository.setUserActive(userId: u.userId, active: !u.isActive)),
                                        child: Text(
                                          u.isActive ? _t('تعطيل', 'Deactivate') : _t('تفعيل', 'Activate'),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_canManage)
                                    TextButton.icon(
                                      onPressed: () => _resetPinDialog(u),
                                      icon: const Icon(AppIcons.password, size: 20),
                                      label: Text(_t('تعيين الرمز', 'Set PIN')),
                                    ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _t('الصلاحيات المفوضة الإضافية:', 'Delegated Permissions:'),
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final perm in AppPermission.values)
                                        FilterChip(
                                          label: Text(perm.code, style: const TextStyle(fontSize: 12)),
                                          selected: u.delegatedPermissions.contains(perm),
                                          onSelected: !_canManage
                                              ? null
                                              : (val) => _run(
                                                    () => widget.repository.setDelegatedPermission(
                                                      userId: u.userId,
                                                      permission: perm,
                                                      granted: val,
                                                    ),
                                                  ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}
