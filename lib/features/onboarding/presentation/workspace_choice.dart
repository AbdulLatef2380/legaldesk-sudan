import 'package:flutter/material.dart';

import '../../../core/design/tokens.dart';
import '../../../core/icons/app_icons.dart';
import '../../../core/storage/vault.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/area_icon.dart';

IconData vaultIcon(VaultType t) => switch (t) {
      VaultType.lawOffice => AppIcons.accountBalanceOutlined,
      VaultType.courtRegistry => AppIcons.accountBalance,
      VaultType.personalArchive => AppIcons.folderOutlined,
    };

Area vaultArea(VaultType t) => switch (t) {
      VaultType.lawOffice => Area.work,
      VaultType.courtRegistry => Area.knowledge,
      VaultType.personalArchive => Area.docs,
    };

String workspaceTitle(VaultType t) => switch (t) {
      VaultType.lawOffice => 'مكتب محاماة',
      VaultType.courtRegistry => 'سجل المحكمة',
      VaultType.personalArchive => 'الأرشيف الشخصي',
    };

String workspaceHint(VaultType t) => switch (t) {
      VaultType.lawOffice => 'إدارة العملاء والقضايا والجلسات والمذكرات.',
      VaultType.courtRegistry =>
        'بيئة تجريبية لتنظيم الدعاوى والجلسات، وليست نظاماً قضائياً رسمياً.',
      VaultType.personalArchive => 'حفظ المستندات والملفات والملاحظات الخاصة.',
    };

/// ثلاث بطاقات كبيرة لاختيار نوع الخزينة (أول تشغيل، وإضافة خزينة لاحقاً).
class WorkspaceCards extends StatelessWidget {
  const WorkspaceCards({super.key, required this.onPick});
  final ValueChanged<VaultType> onPick;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in VaultType.values)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.sm),
              child: SpineCard(
                key: Key('workspace_${t.code}'),
                area: vaultArea(t),
                onTap: () => onPick(t),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.md),
                  child: Row(
                    children: [
                      AreaIcon(vaultIcon(t), area: vaultArea(t), size: 56),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(workspaceTitle(t),
                                style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: AppSpace.xxs),
                            Text(workspaceHint(t),
                                style: Theme.of(context).textTheme.bodyMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
}
