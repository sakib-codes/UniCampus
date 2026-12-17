import 'package:material_ui/material_ui.dart';
import '../../core/theme.dart';

/// Reusable Calm Campus loading indicator for full-screen, section, and inline states.
///
/// Use:
/// - `const UcLoadingIndicator()` inside `body:` or `Expanded` for centered loading.
/// - `const UcSliverLoadingIndicator()` inside `CustomScrollView.slivers` so the
///   spinner fills and centers vertically in the remaining viewport.
/// - `const UcLoadingIndicator.inline(...)` inside buttons, avatars, or compact rows.
class UcLoadingIndicator extends StatelessWidget {
  final double size;
  final double strokeWidth;
  final Color? color;
  final String? label;
  final double? minHeight;
  final bool _inline;

  const UcLoadingIndicator({
    super.key,
    this.size = 32,
    this.strokeWidth = 2.8,
    this.color,
    this.label,
    this.minHeight,
  }) : _inline = false;

  const UcLoadingIndicator.inline({
    super.key,
    this.size = 18,
    this.strokeWidth = 2.2,
    this.color,
  })  : label = null,
        minHeight = null,
        _inline = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final spinner = SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        color: color ?? colors.brand,
      ),
    );

    if (_inline) return spinner;

    final content = label == null
        ? spinner
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              spinner,
              const SizedBox(height: AppSpacing.sm),
              Text(
                label!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.fgMuted,
                    ),
                textAlign: TextAlign.center,
              ),
            ],
          );

    if (minHeight != null) {
      return SizedBox(
        height: minHeight,
        width: double.infinity,
        child: Center(child: content),
      );
    }

    return Center(child: content);
  }
}

/// Sliver wrapper around [UcLoadingIndicator] that vertically & horizontally centers
/// the loader in the remaining viewport of a [CustomScrollView].
class UcSliverLoadingIndicator extends StatelessWidget {
  final double size;
  final double strokeWidth;
  final Color? color;
  final String? label;

  const UcSliverLoadingIndicator({
    super.key,
    this.size = 32,
    this.strokeWidth = 2.8,
    this.color,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    return SliverFillRemaining(
      hasScrollBody: false,
      child: UcLoadingIndicator(
        size: size,
        strokeWidth: strokeWidth,
        color: color,
        label: label,
      ),
    );
  }
}
