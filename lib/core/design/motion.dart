import 'package:flutter/material.dart';

import 'tokens.dart';

/// انتقال الصفحات: ظهور مع إزاحة قصيرة من جهة بداية القراءة.
/// يتوقف إذا عطّل المستخدم الحركة من إعدادات الجهاز.
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final dx = Directionality.of(context) == TextDirection.rtl ? -0.04 : 0.04;
    final curve = CurveTween(curve: AppMotion.enter);
    return FadeTransition(
      opacity: animation.drive(curve),
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero).chain(curve),
        ),
        child: child,
      ),
    );
  }
}
