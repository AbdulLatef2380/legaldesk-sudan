import 'package:flutter/material.dart';

import '../../../core/design/tokens.dart';
import '../../../core/icons/app_icons.dart';
import '../../../core/platform/biometric_service.dart';
import '../../../core/security/app_error.dart';
import '../../../core/storage/vault.dart';
import '../../../core/theme/app_theme.dart';

typedef ProtectionChoice = ({LockMode mode, String? password});

/// ينشئ خزينة ويطبّق القفل المختار بآلية [VaultService] القائمة.
/// أي فشل بعد الإنشاء يحذف الخزينة الناقصة.
Future<String> createSecuredVault(
  VaultService service,
  String name,
  VaultType type,
  ProtectionChoice protection, {
  BiometricService biometric = const BiometricService(),
}) async {
  if (protection.mode == LockMode.biometric &&
      !await biometric.authenticate()) {
    throw const ValidationError('البصمة غير متاحة أو أُلغيت. لم تُنشأ الخزينة.');
  }
  final secret = service.newSecret();
  final id = await service.create(name, secret, type: type);
  try {
    await service.rememberSecret(id, secret, LockMode.off);
    if (protection.mode != LockMode.off) {
      await service.setLock(id, protection.mode, next: protection.password);
    }
  } catch (_) {
    await service.deleteVault(id);
    rethrow;
  }
  return id;
}

/// شرح الحماية والاسترداد ثم الاختيار. القفل اختياري.
class ProtectionForm extends StatefulWidget {
  const ProtectionForm({
    super.key,
    required this.onDone,
    this.actionLabel = 'متابعة',
    this.biometric = const BiometricService(),
    this.initial,
  });

  final ProtectionChoice? initial;
  final ValueChanged<ProtectionChoice> onDone;
  final String actionLabel;
  final BiometricService biometric;

  @override
  State<ProtectionForm> createState() => _ProtectionFormState();
}

class _ProtectionFormState extends State<ProtectionForm> {
  static const _minPassword = 8;

  LockMode _mode = LockMode.off;
  String _status = 'unavailable';
  final _password = TextEditingController();
  final _again = TextEditingController();
  bool _show = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.initial?.mode ?? LockMode.off;
    _password.text = _again.text = widget.initial?.password ?? '';
    widget.biometric.status().then((s) {
      if (mounted) setState(() => _status = s);
    });
  }

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  void _submit() {
    if (_mode == LockMode.off) {
      widget.onDone((mode: _mode, password: null));
      return;
    }
    final error = _password.text.length < _minPassword
        ? 'كلمة المرور يجب ألا تقل عن $_minPassword أحرف.'
        : _password.text != _again.text
            ? 'كلمتا المرور غير متطابقتين.'
            : null;
    setState(() => _error = error);
    if (error == null) {
      widget.onDone((mode: _mode, password: _password.text));
    }
  }

  Widget _option(LockMode mode, IconData icon, String title, String text,
      {bool enabled = true}) {
    final selected = _mode == mode;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xs),
      child: Card(
        child: ListTile(
          key: Key('lock_${mode.name}'),
          enabled: enabled,
          selected: selected,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(text),
          trailing: selected
              ? Icon(AppIcons.checkCircleOutline,
                  color: context.palette.of(Area.work))
              : null,
          onTap: () => setState(() {
            _mode = mode;
            _error = null;
          }),
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label, Key key) => TextField(
        key: key,
        controller: c,
        obscureText: !_show,
        enableSuggestions: false,
        autocorrect: false,
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'بيانات الخزينة مشفرة على هذا الجهاز. لا يملك التطبيق وسيلة لاسترجاع '
            'كلمة مرور منسية. للعودة إلى بياناتك تحتاج نسخة احتياطية أنشأتها '
            'مسبقاً، مع كلمة مرور تلك النسخة.',
          ),
          const SizedBox(height: AppSpace.md),
          _option(LockMode.off, AppIcons.folderOpen, 'بدون قفل الآن',
              'يفتحها كل من يستطيع فتح التطبيق على هذا الجهاز.'),
          _option(LockMode.password, AppIcons.lockOutline, 'كلمة مرور',
              'تُطلب عند فتح الخزينة.'),
          _option(
            LockMode.biometric,
            AppIcons.fingerprint,
            'البصمة',
            switch (_status) {
              'ok' => 'فتح بالبصمة، مع كلمة مرور احتياطية.',
              'none_enrolled' => 'سجّل بصمة في إعدادات الجهاز أولاً.',
              _ => 'غير متاحة على هذا الجهاز.',
            },
            enabled: _status == 'ok',
          ),
          if (_mode != LockMode.off) ...[
            const SizedBox(height: AppSpace.sm),
            _field(
                _password,
                _mode == LockMode.biometric
                    ? 'كلمة مرور احتياطية'
                    : 'كلمة المرور',
                const Key('lock_password')),
            const SizedBox(height: AppSpace.sm),
            _field(_again, 'أعد كتابتها', const Key('lock_password_again')),
            CheckboxListTile(
              value: _show,
              onChanged: (v) => setState(() => _show = v ?? false),
              title: const Text('إظهار كلمة المرور'),
            ),
          ],
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: AppSpace.md),
          FilledButton(
            key: const Key('protection_done'),
            onPressed: _submit,
            child: Text(widget.actionLabel),
          ),
        ],
      );
}
