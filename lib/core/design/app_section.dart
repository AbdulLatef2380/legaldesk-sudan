import 'package:flutter/material.dart';

import 'tokens.dart';

/// قسم بعنوان. [boxed] للمحتوى الذي يستحق بطاقة (ما يحتاج انتباهاً الآن)،
/// وغير ذلك يُعرض مسطّحاً على خلفية الصفحة.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.iconColor,
    this.trailing,
    this.boxed = false,
  });

  final String title;
  final Widget child;
  final IconData? icon;
  final Color? iconColor;
  final Widget? trailing;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: boxed
          ? const EdgeInsets.all(AppSpace.md)
          : const EdgeInsets.symmetric(horizontal: AppSpace.xxs, vertical: AppSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: AppIconSize.md, color: iconColor),
                const SizedBox(width: AppSpace.xs),
              ],
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          child,
        ],
      ),
    );
    return boxed ? Card(child: body) : body;
  }
}
