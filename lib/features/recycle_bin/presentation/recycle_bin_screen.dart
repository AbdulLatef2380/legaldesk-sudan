import 'package:legaldesk/core/design/app_button.dart';
import 'package:legaldesk/core/theme/app_theme.dart';
import 'package:legaldesk/core/widgets/pane_app_bar.dart';
import 'package:legaldesk/core/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../core/permissions/rbac.dart';
import '../../../core/security/app_error.dart';
import '../../../core/security/reauth_gate.dart';
import '../application/permanently_delete.dart';
import '../../documents/data/document_operations_repository.dart';
import '../../documents/domain/document_operations_models.dart';

/// شاشة سلة المحذوفات المخصصة:
/// استعادة الملفات، عرض هوية من حذفها وموعد الحذف، والحذف النهائي وفق السياسة وصلاحية `permanentDelete`.
class RecycleBinScreen extends StatefulWidget {
  const RecycleBinScreen({
    super.key,
    required this.repository,
    required this.guard,
    this.initialArabic = true,
  });

  final DocumentOperationsRepository repository;
  final PermissionGuard guard;
  final bool initialArabic;

  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  late bool _isArabic = widget.initialArabic;
  bool _loading = true;
  TrashRetentionPolicy? _policy;
  List<TrashEntry> _items = const [];

  bool get _canPermanentDelete => widget.guard.can(AppPermission.permanentDelete);
  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  void didUpdateWidget(covariant RecycleBinScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialArabic != widget.initialArabic) {
      _isArabic = widget.initialArabic;
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final policy = await widget.repository.getTrashPolicy();
      final items = await widget.repository.listTrashItems();
      if (!mounted) return;
      setState(() {
        _policy = policy;
        _items = items;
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

  Future<void> _restore(String trashId) async {
    try {
      await widget.repository.restoreFromTrash(trashId);
      await _load();
      _snack(_t('تمت استعادة العنصر بنجاح.', 'Item restored successfully.'));
    } on AppError catch (e) {
      _snack(e.messageAr);
    }
  }

  Future<void> _permanentDeleteDialog(TrashEntry item) async {
    final reasonCtrl = TextEditingController();
    final confirm1 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('تأكيد أول للحذف النهائي', 'First Delete Confirmation')),
        content: TextField(
          controller: reasonCtrl,
          decoration: InputDecoration(
            labelText: _t('سبب الحذف النهائي (إلزامي)', 'Reason (required)'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('متابعة', 'Continue')),
          ),
        ],
      ),
    );
    if (confirm1 != true || !mounted) return;

    final confirm2 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('تأكيد نهائي لا رجعة فيه', 'Final Permanent Confirmation')),
        content: Text(
          _t(
            'سيتم حذف العنصر نهائياً وتسجيل العملية في سجل التدقيق.',
            'This item will be permanently deleted and logged in audit history.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('إلغاء', 'Cancel')),
          ),
          FilledButton(
            style: AppButtonStyles.danger(ctx),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('حذف نهائي', 'Delete Permanently')),
          ),
        ],
      ),
    );
    if (confirm2 != true) return;

    try {
      final deleted = await PermanentlyDelete(
          widget.repository, ReauthGate.confirm)(
        trashId: item.trashId,
        reason: reasonCtrl.text,
      );
      if (!deleted) return;
      await _load();
      _snack(_t('تم الحذف النهائي وتسجيل السبب.', 'Permanently deleted.'));
    } on AppError catch (e) {
      _snack(e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: PaneAppBar(
          title: Text(_t('سلة المحذوفات', 'Recycle Bin')),
          actions: [
            if (!ShellScope.of(context))
            TextButton.icon(
              onPressed: () => setState(() => _isArabic = !_isArabic),
              icon: const Icon(AppIcons.language, size: 20),
              label: Text(_isArabic ? 'EN' : 'عربي'),
            ),
            IconButton(
              onPressed: _load,
              icon: const Icon(AppIcons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_policy != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Card(
                        child: ListTile(
                          leading: const Icon(AppIcons.policyOutlined),
                          title: Text(
                            _t(
                              'سياسة الاحتفاظ: ${_policy!.retentionDays} يوماً',
                              'Retention Policy: ${_policy!.retentionDays} days',
                            ),
                          ),
                          subtitle: Text(
                            _t(
                              'تأكيد مزدوج للحذف النهائي: ${_policy!.requireDoubleConfirm ? "مفعّل" : "معطّل"}',
                              'Double confirmation required: ${_policy!.requireDoubleConfirm ? "Yes" : "No"}',
                            ),
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: _items.isEmpty
                        ? Center(
                            child: Text(
                              _t('سلة المحذوفات فارغة.', 'Recycle bin is empty.'),
                              style: const TextStyle(color: kHintGrey),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: _items.length,
                            itemBuilder: (_, i) {
                              final item = _items[i];
                              return Card(
                                child: ListTile(
                                  leading: const Icon(AppIcons.deleteOutline),
                                  title: Text('${item.entityType}: ${item.entityId}'),
                                  subtitle: Text(
                                    '${_t("حُذف بواسطة:", "Deleted by:")} ${item.deletedBy}'
                                    ' • ${item.deletedAt.length >= 10 ? item.deletedAt.substring(0, 10) : item.deletedAt}',
                                  ),
                                  trailing: Wrap(
                                    spacing: 4,
                                    children: [
                                      IconButton(
                                        tooltip: _t('استعادة', 'Restore'),
                                        icon: const Icon(AppIcons.restoreFromTrashOutlined),
                                        onPressed: () => _restore(item.trashId),
                                      ),
                                      IconButton(
                                        tooltip: _t('حذف نهائي', 'Permanent Delete'),
                                        icon: const Icon(AppIcons.deleteForeverOutlined),
                                        onPressed: _canPermanentDelete
                                            ? () => _permanentDeleteDialog(item)
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}
