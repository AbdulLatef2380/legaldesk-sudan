import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'illustrations.dart';

/// حالة فارغة: رسم، وما الذي لا يوجد، وما الخطوة التالية.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.art,
    required this.title,
    this.hint,
    this.area = Area.work,
  });

  final Art art;
  final String title;
  final String? hint;
  final Area area;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Illustration(art, area: area),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
              if (hint != null) ...[
                const SizedBox(height: 8),
                Text(
                  hint!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: context.palette.inkMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
