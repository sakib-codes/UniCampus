import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/models/user_role.dart';
import '../../core/theme.dart';
import '../../features/auth/controllers/auth_controller.dart';
import 'adaptive_portal_shell.dart';

class _NavTabSpec {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final String? badgeKey;
  final bool isLiveDot;
  final bool isDangerBadge;

  const _NavTabSpec({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badgeKey,
    this.isLiveDot = false,
    this.isDangerBadge = false,
  });
}

/// Modern Messenger-style icon-only floating capsule navigation bar.
///
/// Features large rounded icons (26dp), animated brandSoft pill highlight,
/// subtle scale micro-interaction, frosted glass capsule, and live unread
/// badges. Pair with [AdaptivePortalShell] scroll-hide / reveal animation.
class BottomNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  const BottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onTabSelected,
  });

  List<_NavTabSpec> _itemsForRole(UserRole role) {
    switch (role) {
      case UserRole.student:
        return [
          _NavTabSpec(
            icon: Icons.home_outlined,
            activeIcon: Icons.home_rounded,
            label: AppLocale.pick('Home', 'হোম'),
          ),
          _NavTabSpec(
            icon: Icons.calendar_today_outlined,
            activeIcon: Icons.calendar_today_rounded,
            label: AppLocale.tr('nav.routine'),
          ),
          _NavTabSpec(
            icon: Icons.leaderboard_outlined,
            activeIcon: Icons.leaderboard_rounded,
            label: AppLocale.tr('nav.progress'),
          ),
          _NavTabSpec(
            icon: Icons.campaign_outlined,
            activeIcon: Icons.campaign_rounded,
            label: AppLocale.tr('nav.notices'),
            badgeKey: 'notices',
          ),
          _NavTabSpec(
            icon: Icons.widgets_outlined,
            activeIcon: Icons.widgets_rounded,
            label: AppLocale.tr('nav.more'),
            badgeKey: 'messages',
          ),
        ];

      case UserRole.teacher:
        return [
          _NavTabSpec(
            icon: Icons.home_outlined,
            activeIcon: Icons.home_rounded,
            label: AppLocale.pick('Home', 'হোম'),
          ),
          _NavTabSpec(
            icon: Icons.qr_code_scanner_rounded,
            activeIcon: Icons.qr_code_scanner_rounded,
            label: AppLocale.tr('nav.attendance'),
            badgeKey: 'live_attendance',
            isLiveDot: true,
          ),
          _NavTabSpec(
            icon: Icons.fact_check_outlined,
            activeIcon: Icons.fact_check_rounded,
            label: AppLocale.tr('nav.grades'),
          ),
          _NavTabSpec(
            icon: Icons.calendar_today_outlined,
            activeIcon: Icons.calendar_today_rounded,
            label: AppLocale.tr('nav.routine'),
          ),
          _NavTabSpec(
            icon: Icons.widgets_outlined,
            activeIcon: Icons.widgets_rounded,
            label: AppLocale.tr('nav.more'),
            badgeKey: 'messages',
          ),
        ];

      case UserRole.admin:
        return [
          _NavTabSpec(
            icon: Icons.space_dashboard_outlined,
            activeIcon: Icons.space_dashboard_rounded,
            label: AppLocale.pick('Overview', 'সারসংক্ষেপ'),
          ),
          _NavTabSpec(
            icon: Icons.group_outlined,
            activeIcon: Icons.group_rounded,
            label: AppLocale.tr('nav.users'),
            badgeKey: 'pending_users',
            isDangerBadge: true,
          ),
          _NavTabSpec(
            icon: Icons.calendar_today_outlined,
            activeIcon: Icons.calendar_today_rounded,
            label: AppLocale.tr('nav.routine'),
          ),
          _NavTabSpec(
            icon: Icons.campaign_outlined,
            activeIcon: Icons.campaign_rounded,
            label: AppLocale.pick('Broadcasts', 'ঘোষণা'),
          ),
          _NavTabSpec(
            icon: Icons.widgets_outlined,
            activeIcon: Icons.widgets_rounded,
            label: AppLocale.tr('nav.more'),
            badgeKey: 'messages',
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final role = AuthController.instance.currentRole;

    return ListenableBuilder(
      listenable: Listenable.merge([
        AdaptivePortalShell.notificationBadges,
        AppLocale.localeNotifier,
      ]),
      builder: (context, _) {
        final badges = AdaptivePortalShell.notificationBadges.value;
        final items = _itemsForRole(role);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                height: 62,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(31),
                  boxShadow: AppShadows.floating(context),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(31),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: (Theme.of(context).brightness == Brightness.dark
                                ? colors.surfaceElevated
                                : colors.surface)
                            .withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(31),
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? (Color.lerp(colors.line, colors.fg, 0.08) ??
                                  colors.line)
                              : colors.line.withValues(alpha: 0.9),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        children: List.generate(items.length, (index) {
                          final item = items[index];
                          final isSelected = index == selectedIndex;
                          final count = item.badgeKey != null
                              ? (badges[item.badgeKey!] ?? 0)
                              : 0;

                          return Expanded(
                            child: _FloatingIconTab(
                              spec: item,
                              isSelected: isSelected,
                              badgeCount: count,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                onTabSelected(index);
                              },
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FloatingIconTab extends StatelessWidget {
  final _NavTabSpec spec;
  final bool isSelected;
  final int badgeCount;
  final VoidCallback onTap;

  const _FloatingIconTab({
    required this.spec,
    required this.isSelected,
    required this.badgeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final iconColor = isSelected ? colors.brand : colors.fgMuted;

    return Tooltip(
      message: spec.label,
      child: Semantics(
        button: true,
        selected: isSelected,
        label: spec.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            splashColor: colors.brandSoft,
            highlightColor: Colors.transparent,
            child: SizedBox(
              height: 54,
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      width: isSelected ? 52 : 46,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? colors.brandSoft
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: AnimatedScale(
                        scale: isSelected ? 1.08 : 1.0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutBack,
                        child: Icon(
                          isSelected ? spec.activeIcon : spec.icon,
                          size: 26,
                          color: iconColor,
                        ),
                      ),
                    ),
                    if (badgeCount > 0 && spec.isLiveDot)
                      Positioned(
                        top: 5,
                        right: 6,
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: colors.success,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.surface,
                              width: 1.5,
                            ),
                          ),
                        ),
                      )
                    else if (badgeCount > 0)
                      Positioned(
                        top: 2,
                        right: 2,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 18,
                            minHeight: 18,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: spec.isDangerBadge
                                ? colors.danger
                                : colors.brand,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            border: Border.all(
                              color: colors.surface,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            badgeCount > 9 ? '9+' : '$badgeCount',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.0,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
