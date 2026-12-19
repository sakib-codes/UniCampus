import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/models/presence_status.dart';
import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';
import '../../features/auth/controllers/auth_controller.dart';
import '../../features/auth/login_screen.dart';
import '../../features/common/screens/campus_search_screen.dart';
import '../../features/messages/screens/messages_screen.dart';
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

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: (isDark ? colors.surfaceElevated : colors.surface)
                .withValues(alpha: 0.94),
            border: Border(
              bottom: BorderSide(
                color: colors.line.withValues(alpha: 0.8),
                width: 1.0,
              ),
            ),
            boxShadow: isDark ? const [] : AppShadows.subtle(context),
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
        message: AppLocale.tr('common.search'),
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
      // Messaging circular action with live unread count badge (Facebook/Instagram pattern)
      ValueListenableBuilder<Map<String, int>>(
        valueListenable: AdaptivePortalShell.notificationBadges,
        builder: (context, badges, _) {
          final unreadMessages = badges['messages'] ?? 0;
          return Tooltip(
            message: AppLocale.pick('Messages', 'মেসেজ'),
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
                        () {
                          AppHaptics.selection();
                          if (onNavigate != null) {
                            onNavigate('/messages');
                          } else {
                            _openMessages(context);
                          }
                        },
                    child: SizedBox(
                      width: btnSize,
                      height: btnSize,
                      child: Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: iconSize - 1,
                        color: colors.fg,
                      ),
                    ),
                  ),
                ),
                if (unreadMessages > 0)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 18,
                        minHeight: 18,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.danger,
                        borderRadius: AppRadius.roundedPill,
                        border: Border.all(
                          color: colors.surface,
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        unreadMessages > 99 ? '99+' : '$unreadMessages',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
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
              presenceStatus: controller.presenceStatus,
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

  static void _showPresenceStatusPicker(
    BuildContext context,
    AuthController controller,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.appColors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        final sheetColors = sheetCtx.appColors;
        return ListenableBuilder(
          listenable: controller,
          builder: (ctx, _) {
            final active = controller.presenceStatus;
            final options =
                PresenceStatus.optionsForRole(controller.currentRole);
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.lg + MediaQuery.paddingOf(ctx).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: sheetColors.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            AppLocale.pick('Set Status', 'স্ট্যাটাস নির্বাচন করুন'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: sheetColors.fg,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: sheetColors.fgMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Container(
                      decoration: BoxDecoration(
                        color: sheetColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: sheetColors.line, width: 1.0),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < options.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: sheetColors.line,
                              ),
                            Builder(
                              builder: (itemCtx) {
                                final status = options[i];
                                final isSelected = status == active;
                                return Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () async {
                                      AppHaptics.selection();
                                      await controller.setPresenceStatus(status);
                                      if (ctx.mounted) Navigator.pop(ctx);
                                    },
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(minHeight: 56),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: AppSpacing.md,
                                          vertical: AppSpacing.sm,
                                        ),
                                        child: Row(
                                          children: [
                                            PresenceDot(
                                              status: status,
                                              size: 12,
                                              borderColor: sheetColors.surface,
                                              borderWidth: 1.5,
                                            ),
                                            const SizedBox(width: AppSpacing.md),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    status.label,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: sheetColors.fg,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Text(
                                                    status.description,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color:
                                                          sheetColors.fgMuted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (isSelected) ...[
                                              const SizedBox(
                                                width: AppSpacing.sm,
                                              ),
                                              Icon(
                                                Icons.check_rounded,
                                                size: 20,
                                                color: sheetColors.brand,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  static void _openMessages(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const MessagesScreen(),
      ),
    );
  }

  static void _showAccountQuickSheet(
    BuildContext context, {
    ValueChanged<String>? onNavigate,
  }) {
    final controller = AuthController.instance;
    final user = controller.user;
    final roleLabel = controller.currentRole == UserRole.student
        ? 'Student'
        : controller.currentRole == UserRole.teacher
            ? 'Faculty'
            : 'Admin';
    final idBadgeTitle = controller.currentRole == UserRole.student
        ? 'Digital Student ID'
        : controller.currentRole == UserRole.teacher
            ? 'Digital Faculty ID'
            : 'Digital Admin ID';
    final institutionName = SupabaseService.instance.institutionName.trim().isNotEmpty
        ? SupabaseService.instance.institutionName.trim()
        : 'UniCampus';

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss account menu',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (ctx, animation, secondaryAnimation) {
        final sheetColors = ctx.appColors;
        return SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.lg,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Material(
                  color: sheetColors.canvas,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                    side: BorderSide(color: sheetColors.line, width: 1.0),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.sm,
                      AppSpacing.sm,
                      AppSpacing.sm,
                      AppSpacing.md,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Gmail / Google-style centered brand header
                        Row(
                          children: [
                            SizedBox(
                              width: 44,
                              height: 44,
                              child: IconButton(
                                tooltip: 'Close',
                                onPressed: () => Navigator.pop(ctx),
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 20,
                                  color: sheetColors.fgMuted,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                institutionName,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: sheetColors.fg,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 44),
                          ],
                        ),

                        const SizedBox(height: AppSpacing.xs),

                        // Single elevated account card (Google / YouTube pattern)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              color: sheetColors.surface,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: sheetColors.line,
                                width: 1.0,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Identity Header
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    AppSpacing.md,
                                    AppSpacing.md,
                                    AppSpacing.md,
                                    AppSpacing.sm,
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      UcAvatar(
                                        name: user.name,
                                        imageUrl: user.avatarUrl,
                                        size: 46,
                                        presenceStatus: controller.presenceStatus,
                                      ),
                                      const SizedBox(width: AppSpacing.md),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text.rich(
                                              TextSpan(
                                                children: [
                                                  TextSpan(
                                                    text: user.name,
                                                    style: TextStyle(
                                                      fontSize: 15,
                                                      fontWeight: FontWeight.w600,
                                                      color: sheetColors.fg,
                                                    ),
                                                  ),
                                                  TextSpan(
                                                    text: ' · $roleLabel',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w500,
                                                      color: sheetColors.fgMuted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              user.email,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: sheetColors.fgMuted,
                                              ),
                                            ),
                                            if (user.campusId.trim().isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                user.campusId.trim(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily: 'monospace',
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                  color: sheetColors.fgSubtle,
                                                ),
                                              ),
                                            ],
                                            if (user.department.trim().isNotEmpty) ...[
                                              const SizedBox(height: 1),
                                              Text(
                                                user.department.trim(),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: sheetColors.fgSubtle,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // Outlined pill CTA ("Manage your Account")
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    AppSpacing.md,
                                    AppSpacing.xs,
                                    AppSpacing.md,
                                    AppSpacing.md,
                                  ),
                                  child: Center(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 20,
                                        ),
                                        foregroundColor: sheetColors.fg,
                                        side: BorderSide(
                                          color: sheetColors.line,
                                          width: 1.0,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            AppRadius.pill,
                                          ),
                                        ),
                                      ),
                                      onPressed: () {
                                        AppHaptics.light();
                                        Navigator.pop(ctx);
                                        onNavigate?.call('/profile');
                                      },
                                      child: Text(
                                        AppLocale.pick(
                                          'Manage your Account',
                                          'অ্যাকাউন্ট পরিচালনা করুন',
                                        ),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: sheetColors.line,
                                ),

                                // Teams-style Presence Status row
                                ListenableBuilder(
                                  listenable: controller,
                                  builder: (rowCtx, _) {
                                    final current = controller.presenceStatus;
                                    return _AccountSheetRow(
                                      leadingWidget: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: Center(
                                          child: PresenceDot(
                                            status: current,
                                            size: 11,
                                            borderColor: sheetColors.surface,
                                            borderWidth: 1.5,
                                          ),
                                        ),
                                      ),
                                      icon: Icons.circle,
                                      title: current.label,
                                      onTap: () {
                                        AppHaptics.light();
                                        _showPresenceStatusPicker(
                                          ctx,
                                          controller,
                                        );
                                      },
                                    );
                                  },
                                ),

                                // Bare-icon action rows
                                _AccountSheetRow(
                                  icon: Icons.badge_outlined,
                                  title: idBadgeTitle,
                                  onTap: () {
                                    AppHaptics.light();
                                    Navigator.pop(ctx);
                                    onNavigate?.call('/profile');
                                  },
                                ),
                                _AccountSheetRow(
                                  icon: Icons.settings_outlined,
                                  title: AppLocale.pick(
                                    'Settings & Appearance',
                                    'সেটিংস ও থিম',
                                  ),
                                  onTap: () {
                                    AppHaptics.light();
                                    Navigator.pop(ctx);
                                    onNavigate?.call('/settings');
                                  },
                                ),
                                ValueListenableBuilder<ThemeMode>(
                                  valueListenable: AppTheme.themeModeNotifier,
                                  builder: (context, mode, _) {
                                    final isDark = mode == ThemeMode.dark ||
                                        (mode == ThemeMode.system &&
                                            Theme.of(context).brightness ==
                                                Brightness.dark);
                                    return _AccountSheetRow(
                                      icon: isDark
                                          ? Icons.dark_mode_outlined
                                          : Icons.light_mode_outlined,
                                      title: AppLocale.pick(
                                        'Dark Mode',
                                        'ডার্ক মোড',
                                      ),
                                      trailing: Switch.adaptive(
                                        value: isDark,
                                        activeThumbColor: Colors.white,
                                        activeTrackColor: sheetColors.brandFill,
                                        onChanged: (val) {
                                          AppHaptics.selection();
                                          AppTheme.currentThemeMode = val
                                              ? ThemeMode.dark
                                              : ThemeMode.light;
                                        },
                                      ),
                                      onTap: () {
                                        AppHaptics.selection();
                                        AppTheme.currentThemeMode = isDark
                                            ? ThemeMode.light
                                            : ThemeMode.dark;
                                      },
                                    );
                                  },
                                ),

                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: sheetColors.line,
                                ),

                                // Calm destructive Sign-Out row
                                _AccountSheetRow(
                                  icon: Icons.logout_rounded,
                                  title: AppLocale.tr('settings.signOut'),
                                  iconColor: sheetColors.danger,
                                  titleColor: sheetColors.danger,
                                  showChevron: false,
                                  onTap: () async {
                                    AppHaptics.medium();
                                    final rootNavigator = Navigator.of(
                                      context,
                                      rootNavigator: true,
                                    );
                                    final hasLoginRoute = context
                                            .findAncestorWidgetOfExactType<
                                                MaterialApp>()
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
                                        MaterialPageRoute(
                                          builder: (_) => const LoginScreen(),
                                        ),
                                        (_) => false,
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: AppSpacing.md),

                        // Minimal footer caption
                        Text(
                          '$institutionName • Academic Year ${DateTime.now().year}',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: sheetColors.fgSubtle,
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

class _AccountSheetRow extends StatelessWidget {
  final IconData icon;
  final Widget? leadingWidget;
  final String title;
  final Color? iconColor;
  final Color? titleColor;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback onTap;

  const _AccountSheetRow({
    required this.icon,
    this.leadingWidget,
    required this.title,
    this.iconColor,
    this.titleColor,
    this.trailing,
    this.showChevron = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                leadingWidget ??
                    Icon(
                      icon,
                      size: 20,
                      color: iconColor ?? colors.fgMuted,
                    ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: titleColor ?? colors.fg,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  trailing!,
                ] else if (showChevron) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.fgSubtle,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

