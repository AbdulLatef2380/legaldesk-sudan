import 'package:flutter/material.dart';

import '../icons/app_icons.dart';
import 'tokens.dart';

/// [ExpansionTile] بسهم من عائلة أيقونات التطبيق بدلاً من سهم Material.
class AppExpansionTile extends StatefulWidget {
  const AppExpansionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.children = const <Widget>[],
    this.initiallyExpanded = false,
    this.maintainState = false,
    this.childrenPadding,
    this.expandedCrossAxisAlignment,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final List<Widget> children;
  final bool initiallyExpanded;
  final bool maintainState;
  final EdgeInsetsGeometry? childrenPadding;
  final CrossAxisAlignment? expandedCrossAxisAlignment;

  @override
  State<AppExpansionTile> createState() => _AppExpansionTileState();
}

class _AppExpansionTileState extends State<AppExpansionTile> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        title: widget.title,
        subtitle: widget.subtitle,
        leading: widget.leading,
        initiallyExpanded: widget.initiallyExpanded,
        maintainState: widget.maintainState,
        childrenPadding: widget.childrenPadding,
        expandedCrossAxisAlignment: widget.expandedCrossAxisAlignment,
        onExpansionChanged: (v) => setState(() => _open = v),
        trailing: AnimatedRotation(
          turns: _open ? 0.5 : 0,
          duration: AppMotion.base,
          child: const Icon(AppIcons.expandMore, size: AppIconSize.md),
        ),
        children: widget.children,
      );
}
