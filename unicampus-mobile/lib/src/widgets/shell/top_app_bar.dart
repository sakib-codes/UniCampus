import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/models/user_role.dart';
import '../../core/theme.dart';
import '../../features/auth/controllers/auth_controller.dart';
import '../../features/auth/login_screen.dart';
import '../../features/common/screens/campus_search_screen.dart';
import '../../features/common/screens/notifications_screen.dart';
import '../brand_logo.dart';
import '../common/uc_avatar.dart';
import 'adaptive_portal_shell.dart';

/// Production YouTube-style responsive TopAppBar for UniCampus Mobile.
///
/// Implements [PreferredSizeWidget] for standard [Scaffold.appBar] usage
/// and provides [TopAppBar.sliver] and [TopSliverAppBar] for collapsible
/// scrolling in [CustomScrollView].
class TopAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final VoidCallback? onSearchTap;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onAvatarTap;
  final ValueChanged<String>? onNavigate;
  final bool showBrandLogo;
  final bool showAvatar;
  final bool includeSafeArea;

  const TopAppBar({
    super.key,
    required this.title,
    this.onSearchTap,
    this.onNotificationTap,
    this.onAvatarTap,
    this.onNavigate,
    this.showBrandLogo = true,
    this.showAvatar = true,
    this.includeSafeArea = true,
  });

  @override
  Size get preferredSize => const Size.fromHeight(62.0);

  /// Factory helper to instantiate a collapsible [TopSliverAppBar].
  static Widget sliver({
    Key? key,
    required String title,
    VoidCallback? onSearchTap,
    VoidCallback? onNotificationTap,
    VoidCallback? onAvatarTap,
    ValueChanged<String>? onNavigate,
    bool showBrandLogo = true,
    bool floating = true,
    bool snap = true,
    bool pinned = false,
  }) {
    return TopSliverAppBar(
      key: key,
      title: title,
      onSearchTap: onSearchTap,
      onNotificationTap: onNotificationTap,
      onAvatarTap: onAvatarTap,
      onNavigate: onNavigate,
      showBrandLogo: showBrandLogo,
      floating: floating,
      snap: snap,
      pinned: pinned,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isNarrow = screenWidth < 350;

    final barContent = SizedBox(
      height: 60,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isNarrow ? 12 : 16,
          0,
          isNarrow ? 10 : 14,
          0,
        ),
        child: Row(
          children: [
            Expanded(
              child: _TopBarTitleContent(
                title: title,
                showBrandLogo: showBrandLogo,
              ),
            ),
            SizedBox(width: isNarrow ? 4 : 6),
            ..._buildActions(
              context,
              colors,
              onSearchTap: onSearchTap,
              onNotificationTap: onNotificationTap,
              onAvatarTap: onAvatarTap,
              onNavigate: onNavigate,
              isNarrow: isNarrow,
              showAvatar: showAvatar,
            ),
          ],
        ),
      ),
    );

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface.withValues(alpha: 0.94),
            border: Border(
              bottom: BorderSide(
                color: colors.line.withValues(alpha: 0.8),
                width: 1.0,
              ),
            ),
            boxShadow: AppShadows.subtle(context),
          ),
          child: includeSafeArea
              ? SafeArea(bottom: false, child: barContent)
              : barContent,
        ),
      ),
    );
  }

  static List<Widget> _buildActions(
    BuildContext context,
    AppColors colors, {
    VoidCallback? onSearchTap,
    VoidCallback? onNotificationTap,
    VoidCallback? onAvatarTap,
    ValueChanged<String>? onNavigate,
    bool isNarrow = false,
    bool showAvatar = true,
  }) {
    final controller = AuthController.instance;
    final btnSize = isNarrow ? 34.0 : 38.0;
    final iconSize = isNarrow ? 19.0 : 20.0;
    final gap = isNarrow ? 4.0 : 6.0;

    return [
      // Search circular action
      Tooltip(
        message: 'Search',
        child: Material(
          color: colors.surface2,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            splashColor: colors.brandSoft,
            onTap: onSearchTap ??
                () => _showSearchModal(context, onNavigate: onNavigate),
            child: SizedBox(
              width: btnSize,
              height: btnSize,
              child: Icon(Icons.search_rounded, size: iconSize, color: colors.fg),
            ),
          ),
        ),
      ),
      SizedBox(width: gap),
      // Notifications circular action with animated unread badge
      ValueListenableBuilder<Map<String, int>>(
        valueListenable: AdaptivePortalShell.notificationBadges,
        builder: (context, badges, _) {
          final hasUnread = (badges['notices'] ?? 0) > 0 ||
              (badges['messages'] ?? 0) > 0;
          return Tooltip(
            message: 'Notifications',
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Material(
                  color: colors.surface2,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    splashColor: colors.brandSoft,
                    onTap: onNotificationTap ??
                        () => _showNotificationsModal(context),
                    child: SizedBox(
                      width: btnSize,
                      height: btnSize,
                      child: Icon(
                        Icons.notifications_none_rounded,
                        size: iconSize,
                        color: colors.fg,
                      ),
                    ),
                  ),
                ),
                if (hasUnread)
                  Positioned(
                    top: 3,
                    right: 3,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.5, end: 1.0),
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutBack,
                      builder: (context, scale, child) {
                        return Transform.scale(
                          scale: scale,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: colors.danger,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.surface,
                                width: 1.5,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
      if (showAvatar) ...[
        SizedBox(width: gap),
        // Avatar with brand ring
        GestureDetector(
          onTap: onAvatarTap ??
              () => _showAccountQuickSheet(context, onNavigate: onNavigate),
          child: Container(
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.brand, width: 1.5),
            ),
            child: UcAvatar(
              name: controller.user.name,
              imageUrl: controller.user.avatarUrl,
              size: isNarrow ? 28 : 32,
            ),
          ),
        ),
      ],
    ];
  }

  static void _showSearchModal(
    BuildContext context, {
    ValueChanged<String>? onNavigate,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CampusSearchScreen(onNavigate: onNavigate),
      ),
    );
  }

  static void _showNotificationsModal(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const NotificationsScreen(),
      ),
    );
  }

  static void _showAccountQuickSheet(
    BuildContext context, {
    ValueChanged<String>? onNavigate,
  }) {
    final colors = context.appColors;
    final controller = AuthController.instance;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                UcAvatar(
                  name: controller.user.name,
                  imageUrl: controller.user.avatarUrl,
                  size: 64,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  controller.user.name,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
                Text(
                  controller.user.email,
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: colors.brandSoft,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    'ID: ${controller.user.campusId}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.brand,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                ListTile(
                  leading: Icon(Icons.badge_outlined, color: colors.fg),
                  title: Text(
                    controller.currentRole == UserRole.student
                        ? 'Digital Student ID Badge'
                        : controller.currentRole == UserRole.teacher
                            ? 'Digital Faculty ID Badge'
                            : 'Digital Admin ID Badge',
                    style: TextStyle(
                      color: colors.fg,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  trailing: Icon(Icons.chevron_right, color: colors.fgMuted),
                  onTap: () {
                    Navigator.pop(ctx);
                    onNavigate?.call('/profile');
                  },
                ),
                ListTile(
                  leading: Icon(Icons.settings_outlined, color: colors.fg),
                  title: Text(
                    'Portal Settings & Appearance',
                    style: TextStyle(
                      color: colors.fg,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  trailing: Icon(Icons.chevron_right, color: colors.fgMuted),
                  onTap: () {
                    Navigator.pop(ctx);
                    onNavigate?.call('/settings');
                  },
                ),
                ListTile(
                  leading: Icon(Icons.logout, color: colors.danger),
                  title: Text(
                    'Log Out',
                    style: TextStyle(
                      color: colors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () async {
                    AppHaptics.medium();
                    final rootNavigator =
                        Navigator.of(context, rootNavigator: true);
                    final hasLoginRoute = context
                            .findAncestorWidgetOfExactType<MaterialApp>()
                            ?.routes
                            ?.containsKey('/login') ??
                        false;
                    Navigator.pop(ctx);
                    await controller.logout();
                    if (!rootNavigator.mounted) return;
                    if (hasLoginRoute) {
                      rootNavigator.pushNamedAndRemoveUntil(
                        '/login',
                        (_) => false,
                      );
                    } else {
                      rootNavigator.pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                        (_) => false,
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Collapsible SliverAppBar mode for YouTube-style responsive headers.
class TopSliverAppBar extends StatelessWidget {
  final String title;
  final VoidCallback? onSearchTap;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onAvatarTap;
  final ValueChanged<String>? onNavigate;
  final bool showBrandLogo;
  final bool floating;
  final bool snap;
  final bool pinned;

  const TopSliverAppBar({
    super.key,
    required this.title,
    this.onSearchTap,
    this.onNotificationTap,
    this.onAvatarTap,
    this.onNavigate,
    this.showBrandLogo = true,
    this.floating = true,
    this.snap = true,
    this.pinned = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return SliverAppBar(
      automaticallyImplyLeading: false,
      floating: floating,
      snap: snap,
      pinned: pinned,
      elevation: 0,
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      titleSpacing: AppSpacing.lg,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1.0),
        child: Container(color: colors.line, height: 1.0),
      ),
      title: _TopBarTitleContent(
        title: title,
        showBrandLogo: showBrandLogo,
      ),
      actions: TopAppBar._buildActions(
        context,
        colors,
        onSearchTap: onSearchTap,
        onNotificationTap: onNotificationTap,
        onAvatarTap: onAvatarTap,
        onNavigate: onNavigate,
      ),
    );
  }
}

class _TopBarTitleContent extends StatelessWidget {
  final String title;
  final bool showBrandLogo;

  const _TopBarTitleContent({
    required this.title,
    required this.showBrandLogo,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            constraints.hasBoundedWidth && constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 360.0;
        final isUltraCompact = availableWidth < 130;
        final displayLogo = showBrandLogo && !isUltraCompact;

        return Row(
          children: [
            if (displayLogo) ...[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.surface2,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.line, width: 1.0),
                ),
                alignment: Alignment.center,
                child: const ClipOval(
                  child: BrandLogo(size: 22),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                  letterSpacing: -0.4,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

