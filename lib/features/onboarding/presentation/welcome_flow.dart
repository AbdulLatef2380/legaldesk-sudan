import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app.dart';
import '../../../core/design/tokens.dart';
import '../../../core/security/app_error.dart';
import '../../../core/storage/vault.dart';
import '../../../core/theme/app_theme.dart';
import '../../legal/presentation/consent_gate.dart';
import '../../legal/presentation/legal_screens.dart';
import '../data/user_profile_store.dart';
import 'protection_step.dart';
import 'workspace_choice.dart';

/// null يعني تعطيل التجربة (الاختبارات القائمة)؛ يفعّلها main.dart.
final userProfileStoreProvider = Provider<UserProfileStore?>((_) => null);

/// يعرض الترحيب للمستخدم الجديد فقط، ثم يسلّم إلى [builder].
class WelcomeGate extends ConsumerStatefulWidget {
  const WelcomeGate({super.key, required this.builder});

  /// [openVaultId] الخزينة التي أنشأها الترحيب للتو، إن وُجدت.
  final Widget Function(String? openVaultId) builder;

  @override
  ConsumerState<WelcomeGate> createState() => _WelcomeGateState();
}

class _WelcomeGateState extends ConsumerState<WelcomeGate> {
  bool? _show;
  String? _openVaultId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var show = false;
    final profile = ref.read(userProfileStoreProvider);
    if (profile != null) {
      try {
        show = await profile.isNewUser(
            ref.read(serviceProvider), ref.read(consentStoreProvider));
        userDisplayName.value = await profile.loadName();
      } catch (_) {
        // عند الشك نعامله كمستخدم قائم فلا نحجبه عن بياناته.
        show = false;
      }
    }
    if (mounted) setState(() => _show = show);
  }

  @override
  Widget build(BuildContext context) => switch (_show) {
        null => const Scaffold(body: Center(child: CircularProgressIndicator())),
        true => WelcomeFlow(
            onFinished: (id) => setState(() {
              _openVaultId = id;
              _show = false;
            }),
          ),
        false => widget.builder(_openVaultId),
      };
}

enum _Stage { name, workspace, protection, consent, ready }

/// لا يُكتب شيء على الجهاز قبل الموافقة في المرحلة الرابعة.
class WelcomeFlow extends ConsumerStatefulWidget {
  const WelcomeFlow({super.key, required this.onFinished});
  final ValueChanged<String?> onFinished;

  @override
  ConsumerState<WelcomeFlow> createState() => _WelcomeFlowState();
}

class _WelcomeFlowState extends ConsumerState<WelcomeFlow> {
  _Stage _stage = _Stage.name;
  final _name = TextEditingController();
  VaultType _type = VaultType.lawOffice;
  ProtectionChoice _protection = (mode: LockMode.off, password: null);
  String? _vaultId;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _go(_Stage stage) {
    FocusScope.of(context).unfocus();
    setState(() => _stage = stage);
  }

  bool get _canGoBack =>
      !_busy && _stage != _Stage.name && _stage != _Stage.ready;

  Future<void> _confirmRestore() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (d) => rtlPage(AlertDialog(
        title: const Text('استعادة نسخة احتياطية'),
        content: const Text(
            'ستغادر الترحيب إلى قائمة الخزائن. اختر هناك «استعادة نسخة» من قائمة «المزيد» أعلى الشاشة.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('رجوع')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('متابعة')),
        ],
      )),
    );
    if (leave == true && mounted) widget.onFinished(null);
  }

  Future<void> _finish() async {
    if (_busy) return;
    setState(() => _busy = true);
    final service = ref.read(serviceProvider);
    try {
      final id = await createSecuredVault(
          service, workspaceTitle(_type), _type, _protection);
      try {
        await ref.read(consentStoreProvider)?.accept();
        await ref.read(userProfileStoreProvider)!.saveName(_name.text);
      } catch (_) {
        await service.deleteVault(id);
        rethrow;
      }
      ref.invalidate(vaultsMetaProvider);
      _vaultId = id;
      _protection = (mode: _protection.mode, password: null);
      if (mounted) setState(() => _stage = _Stage.ready);
    } on AppError catch (e) {
      if (mounted) showNote(context, e.messageAr);
    } catch (_) {
      if (mounted) {
        showNote(context, 'تعذر تجهيز مساحة العمل. أعد المحاولة.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _heading(String title, [String? subtitle]) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title,
                  style: Theme.of(context).textTheme.headlineSmall),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: AppSpace.xs),
              Text(subtitle),
            ],
          ],
        ),
      );

  List<Widget> _content() => switch (_stage) {
        _Stage.name => [
            _heading('مرحباً بك في LegalDesk',
                'نريد أن نجعل تجربتك أكثر تنظيماً وملاءمة لطبيعة عملك.'),
            Text('بماذا نُناديك؟',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpace.sm),
            TextField(
              key: const Key('welcome_name'),
              controller: _name,
              maxLength: UserProfileStore.maxNameLength,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'اسم العرض',
                hintText: 'اكتب اسمك هنا...',
                helperText:
                    'يظهر في رسائل الترحيب ومساحة عملك، ويمكن تغييره لاحقاً.',
                helperMaxLines: 2,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) _go(_Stage.workspace);
              },
            ),
            const SizedBox(height: AppSpace.md),
            FilledButton(
              key: const Key('welcome_next'),
              onPressed: _name.text.trim().isEmpty
                  ? null
                  : () => _go(_Stage.workspace),
              child: const Text('متابعة'),
            ),
            // من ينتقل إلى جهاز جديد يستعيد بياناته دون إنشاء خزينة فارغة.
            TextButton(
              key: const Key('welcome_restore'),
              onPressed: _confirmRestore,
              child: const Text('لديّ نسخة احتياطية أريد استعادتها'),
            ),
          ],
        _Stage.workspace => [
            _heading('اختر مساحة عملك', 'يمكنك إضافة أنواع أخرى لاحقاً.'),
            WorkspaceCards(onPick: (t) {
              _type = t;
              _go(_Stage.protection);
            }),
          ],
        _Stage.protection => [
            _heading('أمّن مساحة العمل'),
            ProtectionForm(initial: _protection, onDone: (choice) {
              _protection = choice;
              _go(_Stage.consent);
            }),
          ],
        _Stage.consent => [
            _heading('الشروط والخصوصية'),
            ConsentForm(onAccept: _finish, busy: _busy),
          ],
        _Stage.ready => [
            _heading(
              'مرحباً بك، ${userDisplayName.value}.',
              switch (_type) {
                VaultType.lawOffice =>
                  'تم تجهيز مساحة مكتب المحاماة الخاصة بك. لنبدأ بتنظيم عملك القانوني.',
                VaultType.courtRegistry =>
                  'تم تجهيز بيئة سجل المحكمة التجريبية الخاصة بك. لنبدأ بتنظيم الدعاوى والجلسات.',
                VaultType.personalArchive =>
                  'تم تجهيز أرشيفك الشخصي. لنبدأ بحفظ مستنداتك وملفاتك.',
              },
            ),
            FilledButton(
              key: const Key('welcome_enter'),
              onPressed: () => widget.onFinished(_vaultId),
              child: const Text('الدخول إلى مساحة العمل'),
            ),
          ],
      };

  static const _stageNames = [
    'التعارف',
    'مساحة العمل',
    'تأمين المساحة',
    'الموافقة القانونية',
  ];

  Widget _progress() {
    final i = _stage.index;
    final color = context.palette.of(Area.work);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('المرحلة ${i + 1} من ${_stageNames.length}: ${_stageNames[i]}',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: AppSpace.xs),
          ExcludeSemantics(
            child: Row(children: [
              for (var s = 0; s < _stageNames.length; s++)
                Expanded(
                  child: Container(
                    height: 4,
                    margin: const EdgeInsetsDirectional.only(
                        end: AppSpace.xxs),
                    color: s <= i ? color : context.palette.line,
                  ),
                ),
            ]),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _stage == _Stage.name,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _canGoBack) _go(_Stage.values[_stage.index - 1]);
        },
        child: rtlPage(Scaffold(
          appBar: AppBar(
            title: const Text('LEGALDESK', textDirection: TextDirection.ltr),
            leading: _canGoBack
                ? BackButton(
                    onPressed: () => _go(_Stage.values[_stage.index - 1]))
                : null,
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  key: ValueKey(_stage),
                  padding: const EdgeInsets.all(AppSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_stage != _Stage.ready) _progress(),
                      ..._content(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        )),
      );
}
