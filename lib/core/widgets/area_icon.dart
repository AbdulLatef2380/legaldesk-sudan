import 'package:legaldesk/core/design/tokens.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// مربع أيقونة بلون المنطقة.
class AreaIcon extends StatelessWidget {
  const AreaIcon(this.icon, {super.key, required this.area, this.size = 40});
  final IconData icon;
  final Area area;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: context.palette.tint(area),
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
        child: Icon(icon, size: size * 0.55, color: context.palette.of(area)),
      );
}

/// بطاقة بحافة ملوّنة في بدايتها، كلسان ملف القضية.
class SpineCard extends StatelessWidget {
  const SpineCard({super.key, required this.area, required this.child, this.onTap, this.onLongPress});
  final Area area;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: context.palette.of(area), width: 4),
              ),
            ),
            child: child,
          ),
        ),
      );
}
