import 'package:material_ui/material_ui.dart';
import '../../core/theme.dart';

class UcCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;
  final bool border;
  final bool elevated;

  const UcCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.onTap,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = AppRadius.lg,
    this.border = true,
    this.elevated = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = backgroundColor ?? colors.surface;
    final defaultBorderColor =
        Color.lerp(colors.line, colors.fg, isDark ? 0.08 : 0.07) ?? colors.line;
    final borderSide = border
        ? BorderSide(color: borderColor ?? defaultBorderColor, width: 1.0)
        : BorderSide.none;

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      side: borderSide,
    );

    final content = Container(
      padding: padding,
      child: child,
    );

    return Container(
      margin: margin,
      decoration: elevated
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(borderRadius),
              boxShadow: AppShadows.subtle(context),
            )
          : null,
      child: Material(
        color: bg,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: onTap != null
            ? InkWell(
                onTap: onTap,
                splashColor: colors.brandSoft,
                highlightColor: colors.surface2,
                child: content,
              )
            : content,
      ),
    );
  }
}
