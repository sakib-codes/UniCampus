import 'package:material_ui/material_ui.dart';
import '../../core/theme.dart';

enum UcBadgeVariant { neutral, brand, success, warning, danger }

class UcBadge extends StatelessWidget {
  final String label;
  final UcBadgeVariant variant;
  final IconData? icon;

  const UcBadge({
    super.key,
    required this.label,
    this.variant = UcBadgeVariant.neutral,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    Color bg;
    Color fg;
    Color border;

    switch (variant) {
      case UcBadgeVariant.neutral:
        bg = colors.surface2;
        fg = colors.fgMuted;
        border = colors.line;
        break;
      case UcBadgeVariant.brand:
        bg = colors.brandSoft;
        fg = colors.brand;
        border = colors.brand.withValues(alpha: 0.22);
        break;
      case UcBadgeVariant.success:
        bg = colors.successSoft;
        fg = colors.success;
        border = colors.success.withValues(alpha: 0.22);
        break;
      case UcBadgeVariant.warning:
        bg = colors.warningSoft;
        fg = colors.warning;
        border = colors.warning.withValues(alpha: 0.22);
        break;
      case UcBadgeVariant.danger:
        bg = colors.dangerSoft;
        fg = colors.danger;
        border = colors.danger.withValues(alpha: 0.22);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 3.0,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.xs),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: fg,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
