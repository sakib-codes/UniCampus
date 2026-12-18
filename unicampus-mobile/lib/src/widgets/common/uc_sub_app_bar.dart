import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// Cohesive sub-screen AppBar matching UniCampus Mobile's [TopAppBar] aesthetic
/// (circular `surface2` back & action controls, crisp `17px` w600 title, 1px hairline divider).
class UcSubAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final VoidCallback? onBack;

  const UcSubAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.onBack,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 1);

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final canPop = Navigator.of(context).canPop();

    return AppBar(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      automaticallyImplyLeading: false,
      titleSpacing: canPop ? 4 : AppSpacing.lg,
      leadingWidth: canPop ? 56 : 0,
      leading: canPop
          ? Center(
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: UcAppBarAction(
                  icon: Icons.arrow_back_ios_new_rounded,
                  iconSize: 16,
                  tooltip: 'Back',
                  onTap: onBack ?? () => Navigator.of(context).maybePop(),
                ),
              ),
            )
          : null,
      title: subtitle == null
          ? Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: colors.fg,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: colors.fg,
                  ),
                ),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.fgMuted,
                  ),
                ),
              ],
            ),
      actions: actions == null
          ? null
          : [
              ...actions!,
              const SizedBox(width: 12),
            ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: colors.line),
      ),
    );
  }
}

/// Circular `surface2` AppBar action button matching [TopAppBar]'s action buttons.
class UcAppBarAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double iconSize;

  const UcAppBarAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconSize = 19,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surface2,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          splashColor: colors.brandSoft,
          onTap: () {
            AppHaptics.light();
            onTap();
          },
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: iconSize, color: colors.fg),
          ),
        ),
      ),
    );
  }
}
