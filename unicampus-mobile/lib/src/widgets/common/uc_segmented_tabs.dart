import 'package:material_ui/material_ui.dart';
import '../../core/theme.dart';

/// Reusable Calm Campus segmented tab switcher with a smooth sliding pill indicator.
///
/// Respects `MediaQuery.disableAnimationsOf(context)` (snaps instantly when
/// reduced motion is enabled) and enforces a 44dp minimum touch target height.
class UcSegmentedTabs extends StatelessWidget {
  final List<String> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final double height;

  const UcSegmentedTabs({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    this.height = 44,
  });

  @override
  Widget build(BuildContext context) {
    assert(tabs.isNotEmpty, 'UcSegmentedTabs requires at least one tab.');
    final colors = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 180);
    final clampedIndex = selectedIndex.clamp(0, tabs.length - 1);

    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark ? colors.surface : colors.surface2,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.line, width: 1.0),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth = constraints.maxWidth / tabs.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: duration,
                curve: Curves.easeOutCubic,
                left: segmentWidth * clampedIndex,
                top: 0,
                bottom: 0,
                width: segmentWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark ? colors.surface2 : colors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: isDark
                          ? (Color.lerp(colors.line, colors.fg, 0.08) ??
                              colors.line)
                          : colors.line,
                      width: 1.0,
                    ),
                  ),
                ),
              ),
              Row(
                children: List.generate(tabs.length, (idx) {
                  final isSelected = idx == clampedIndex;
                  return Expanded(
                    child: Semantics(
                      button: true,
                      selected: isSelected,
                      label: tabs[idx],
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (idx != clampedIndex) {
                            AppHaptics.selection();
                            onSelected(idx);
                          }
                        },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: AnimatedDefaultTextStyle(
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected ? colors.fg : colors.fgMuted,
                              ),
                              child: Text(
                                tabs[idx],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}
