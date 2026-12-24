import 'package:flutter/material.dart';

/// يعلم الشاشات بأنها معروضة داخل هيكل التنقل، الذي يملك شريط العنوان.
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, this.hasCreate = false, required super.child});

  /// هل يعرض الهيكل زر «إنشاء»؟ عندها تُخفي الشاشات أزرار الإضافة المكررة.
  final bool hasCreate;

  static bool createProvided(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>()?.hasCreate ?? false;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>() != null;

  @override
  bool updateShouldNotify(ShellScope oldWidget) => hasCreate != oldWidget.hasCreate;
}

/// شريط عنوان عادي عند فتح الشاشة منفردة، ويُختصر داخل هيكل التنقل إلى
/// أدوات الشاشة وتبويباتها فقط (بلا عنوان مكرر).
class PaneAppBar extends StatelessWidget implements PreferredSizeWidget {
  const PaneAppBar({
    super.key,
    required this.title,
    this.actions = const [],
    this.bottom,
    this.keepTitle = false,
  });

  final Widget title;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;

  /// يبقي العنوان داخل الهيكل عندما يحمل معلومة جديدة (اسم مجلد مثلاً).
  final bool keepTitle;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    if (!ShellScope.of(context) || keepTitle) {
      return AppBar(title: title, actions: actions, bottom: bottom);
    }
    final hasActions = actions.isNotEmpty;
    if (!hasActions && bottom == null) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasActions)
            SizedBox(
              height: 48,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [...actions, const SizedBox(width: 4)],
              ),
            ),
          if (bottom != null) bottom!,
          const Divider(height: 1),
        ],
      ),
    );
  }
}
