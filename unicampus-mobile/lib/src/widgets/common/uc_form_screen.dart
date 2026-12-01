import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// Pushes a dedicated full-screen form [Scaffold] instead of cramming
/// multi-field inputs into a modal bottom sheet (per /production-app-ui-design).
Future<T?> pushFormScreen<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) {
  ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
  return Navigator.push<T>(
    context,
    PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, animation, secondaryAnimation) {
        final colors = ctx.appColors;
        return Scaffold(
          backgroundColor: colors.canvas,
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            title: Text(title),
          ),
          body: SafeArea(
            top: false,
            child: Builder(builder: builder),
          ),
        );
      },
      transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.05),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}
