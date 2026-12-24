import 'package:flutter/material.dart';

import 'tokens.dart';

enum AppButtonVariant { primary, secondary, text, danger }

/// أنماط الأزرار الخطيرة للاستخدام مع أزرار Flutter مباشرة.
abstract final class AppButtonStyles {
  static ButtonStyle danger(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return FilledButton.styleFrom(backgroundColor: c.error, foregroundColor: c.onError);
  }

  static ButtonStyle dangerText(BuildContext context) =>
      TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error);
}

/// زر بأربعة أنواع مع حالة تحميل. أثناء التحميل يتعطل الزر ويبقى عرضه ثابتاً.
/// حالتا التعطيل والضغط يحددهما الثيم.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonVariant variant;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final handler = loading ? null : onPressed;
    final child = Stack(
      alignment: Alignment.center,
      children: [
        Visibility(
          visible: !loading,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: AppIconSize.md),
                const SizedBox(width: AppSpace.xs),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
        if (loading)
          SizedBox.square(
            dimension: AppIconSize.md,
            child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: label),
          ),
      ],
    );
    return switch (variant) {
      AppButtonVariant.primary => FilledButton(onPressed: handler, child: child),
      AppButtonVariant.secondary => OutlinedButton(onPressed: handler, child: child),
      AppButtonVariant.text => TextButton(onPressed: handler, child: child),
      AppButtonVariant.danger => FilledButton(
          onPressed: handler,
          style: AppButtonStyles.danger(context),
          child: child,
        ),
    };
  }
}
