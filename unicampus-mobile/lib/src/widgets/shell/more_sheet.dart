import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';
import '../../features/auth/controllers/auth_controller.dart';
import '../../features/auth/login_screen.dart';
import '../common/uc_avatar.dart';
import 'adaptive_portal_shell.dart';

/// Dedicated full-screen grouped-list Menu / Hub screen (Facebook / iOS Settings
/// pattern) embedded as the 5th tab of [AdaptivePortalShell], replacing the
/// cramped Bento bottom sheet.
class MoreSheet extends StatefulWidget {
  final ValueChanged<String>? onNavigate;
  final bool embedded;

  const MoreSheet({
    super.key,
    this.onNavigate,
    this.embedded = false,
  });

  @visibleForTesting
  static String resolveTeacherRosterSubtitle(UserProfile user) {
    final code = (user.departmentCode ?? '').trim();
    final dept = user.department.trim();
    final label = code.isNotEmpty
        ? code
        : (dept.isNotEmpty && dept.toLowerCase() != 'general'
            ? dept
            : 'Department');
    return AppLocale.pick(
      '$label faculty & staff',
      '$label শিক্ষক ও কর্মকর্তা',
    );
  }

  @override
  State<MoreSheet> createState() => _MoreSheetState();
}

class _MoreSheetState extends State<MoreSheet> {
  void _handleItemTap(String route) {
    AppHaptics.light();
    if (!widget.embedded && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
    widget.onNavigate?.call(route);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final role = AuthController.instance.currentRole;
    final user = AuthController.instance.user;
    final currentThemeMode = AppTheme.currentThemeMode;
    final isLive = SupabaseService.instance.isLiveMode;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => ValueListenableBuilder<Map<String, int>>(
        valueListenable: AdaptivePortalShell.notificationBadges,
        builder: (context, badges, _) {
          final msgCount = badges['messages'] ?? 0;
          final pendingUsers = badges['pending_users'] ?? 0;
          final msgBadge = msgCount > 0 ? '$msgCount' : null;
          final pendingBadge = pendingUsers > 0 ? '$pendingUsers' : null;

          final List<_MenuSection> sections = _buildSections(
            role: role,
            user: user,
            msgBadge: msgBadge,
            pendingBadge: pendingBadge,
          );

        final listBody = ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            widget.embedded ? AppSpacing.md : AppSpacing.lg,
            AppSpacing.lg,
            widget.embedded
                ? MediaQuery.paddingOf(context).bottom + 112
                : AppSpacing.xxl,
          ),
          children: [
            if (!widget.embedded) ...[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],

            // Compact Profile Summary Row (Facebook / WhatsApp Settings pattern)
            Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                side: BorderSide(color: colors.line, width: 1.0),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _handleItemTap(
                  role == UserRole.teacher ? '/teacher/profile' : '/profile',
                ),
                splashColor: colors.brandSoft,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      UcAvatar(
                        name: user.name,
                        imageUrl: user.avatarUrl,
                        size: 46,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: colors.fg,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text.rich(
                              TextSpan(
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.fgMuted,
                                ),
                                children: [
                                  TextSpan(text: '${role.label} • '),
                                  TextSpan(
                                    text: user.campusId,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colors.fgSubtle,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: AppSpacing.lg),

            // Demo Role Switcher (Demo Mode only)
            if (!isLive) ...[
              _SectionLabel(label: 'Workspace Role'),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.line, width: 1.0),
                ),
                child: Row(
                  children: UserRole.values.map((r) {
                    final isSelected = r == role;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () {
                          AppHaptics.selection();
                          AuthController.instance.switchRole(r);
                          setState(() {});
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? colors.brandSoft
                                : Colors.transparent,
                            borderRadius:
                                BorderRadius.circular(AppRadius.sm + 2),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            r.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected ? colors.brand : colors.fgMuted,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
            ],

            // Grouped Inset List Sections (Human-made iOS / WhatsApp pattern)
            for (final section in sections) ...[
              _SectionLabel(label: section.title),
              Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  side: BorderSide(color: colors.line, width: 1.0),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < section.items.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          indent: 56,
                          color: colors.line,
                        ),
                      _MenuListRow(
                        item: section.items[i],
                        accent: section.accent,
                        onTap: () => _handleItemTap(section.items[i].route),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
            ],

            // Appearance Segmented Control
            const _SectionLabel(label: 'Appearance'),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: colors.line, width: 1.0),
              ),
              child: Row(
                children: [
                  _ThemeToggleOption(
                    label: 'System',
                    icon: Icons.brightness_auto_rounded,
                    isSelected: currentThemeMode == ThemeMode.system,
                    onTap: () {
                      AppHaptics.selection();
                      AppTheme.currentThemeMode = ThemeMode.system;
                      setState(() {});
                    },
                  ),
                  _ThemeToggleOption(
                    label: 'Light',
                    icon: Icons.light_mode_rounded,
                    isSelected: currentThemeMode == ThemeMode.light,
                    onTap: () {
                      AppHaptics.selection();
                      AppTheme.currentThemeMode = ThemeMode.light;
                      setState(() {});
                    },
                  ),
                  _ThemeToggleOption(
                    label: 'Dark',
                    icon: Icons.dark_mode_rounded,
                    isSelected: currentThemeMode == ThemeMode.dark,
                    onTap: () {
                      AppHaptics.selection();
                      AppTheme.currentThemeMode = ThemeMode.dark;
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),

            if (isLive) ...[
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    AppHaptics.light();
                    await AuthController.instance.logout();
                    if (!context.mounted) return;
                    if (!widget.embedded && Navigator.canPop(context)) {
                      Navigator.pop(context);
                    }
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(
                        builder: (_) => const LoginScreen(),
                      ),
                      (_) => false,
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.danger,
                    side: BorderSide(
                      color: colors.danger.withValues(alpha: 0.4),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text(
                    'Sign Out',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ],
        );

        if (widget.embedded) {
          return Scaffold(
            backgroundColor: colors.canvas,
            body: listBody,
          );
        }

        final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.86;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxSheetHeight),
          child: Container(
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.sheet),
              ),
            ),
            child: SafeArea(top: false, child: listBody),
          ),
        );
      },
    ),
    );
  }

  List<_MenuSection> _buildSections({
    required UserRole role,
    required UserProfile user,
    required String? msgBadge,
    required String? pendingBadge,
  }) {
    if (role == UserRole.student) {
      return [
        _MenuSection(
          title: AppLocale.pick('Academics', 'একাডেমিক্স'),
          items: [
            _MoreItem(
              icon: Icons.menu_book_outlined,
              title: AppLocale.pick('Course Materials', 'পাঠ্যসামগ্রী'),
              subtitle: AppLocale.pick('Lecture notes & PDFs', 'লেকচার নোট ও পিডিএফ'),
              route: '/materials',
            ),
            _MoreItem(
              icon: Icons.assignment_outlined,
              title: AppLocale.pick('Assignments', 'অ্যাসাইনমেন্ট'),
              subtitle: AppLocale.pick('Labs & submissions', 'ল্যাব ও জমা'),
              route: '/student/assignments',
            ),
            _MoreItem(
              icon: Icons.playlist_add_check_outlined,
              title: AppLocale.pick('Course Advising', 'কোর্স অ্যাডভাইজিং'),
              subtitle: AppLocale.pick('Registration & credit limits', 'নিবন্ধন ও ক্রেডিট সীমা'),
              route: '/student/advising',
            ),
            _MoreItem(
              icon: Icons.qr_code_2_outlined,
              title: AppLocale.pick('Exam Admit Card', 'পরীক্ষার প্রবেশপত্র'),
              subtitle: AppLocale.pick('Clearance & QR pass', 'ছাড়পত্র ও কিউআর পাস'),
              route: '/student/admit-card',
            ),
          ],
        ),
        _MenuSection(
          title: 'People & Messaging',
          accent: _MenuAccent.info,
          items: [
            _MoreItem(
              icon: Icons.chat_bubble_outline_rounded,
              title: 'Campus Chat',
              subtitle: 'Peer & study groups',
              route: '/messages',
              badge: msgBadge,
            ),
            const _MoreItem(
              icon: Icons.people_outline_rounded,
              title: 'Classmates',
              subtitle: 'Student directory',
              route: '/students',
            ),
            const _MoreItem(
              icon: Icons.co_present_outlined,
              title: 'Faculty Directory',
              subtitle: 'Teacher office hours',
              route: '/teachers',
            ),
          ],
        ),
        const _MenuSection(
          title: 'Finance & ID',
          accent: _MenuAccent.success,
          items: [
            _MoreItem(
              icon: Icons.payments_outlined,
              title: 'Tuition & Payments',
              subtitle: 'Invoices & receipts',
              route: '/student/payments',
            ),
            _MoreItem(
              icon: Icons.badge_outlined,
              title: 'Digital ID Badge',
              subtitle: 'RFID & QR identity',
              route: '/profile',
            ),
            _MoreItem(
              icon: Icons.credit_card_outlined,
              title: 'Print / Reissue ID',
              subtitle: 'Physical RFID tracker',
              route: '/student/id-card',
            ),
          ],
        ),
        const _MenuSection(
          title: 'Preferences',
          accent: _MenuAccent.neutral,
          items: [
            _MoreItem(
              icon: Icons.settings_outlined,
              title: 'Portal Settings',
              subtitle: 'Notifications & security',
              route: '/settings',
            ),
          ],
        ),
      ];
    }

    if (role == UserRole.teacher) {
      return [
        const _MenuSection(
          title: 'Teaching',
          items: [
            _MoreItem(
              icon: Icons.assignment_outlined,
              title: 'Assignments',
              subtitle: 'Create & grade',
              route: '/teacher/assignments',
            ),
            _MoreItem(
              icon: Icons.playlist_add_check_outlined,
              title: 'Advising Queue',
              subtitle: 'Review course plans',
              route: '/teacher/advising',
            ),
            _MoreItem(
              icon: Icons.upload_file_outlined,
              title: 'Upload Materials',
              subtitle: 'Manage slides & labs',
              route: '/teacher/materials',
            ),
            _MoreItem(
              icon: Icons.campaign_outlined,
              title: 'Faculty Notices',
              subtitle: 'Publish circulars',
              route: '/teacher/notices',
            ),
          ],
        ),
        _MenuSection(
          title: 'Communication & Roster',
          items: [
            _MoreItem(
              icon: Icons.chat_bubble_outline_rounded,
              title: 'Faculty Messaging',
              subtitle: 'Student consultations',
              route: '/messages',
              badge: msgBadge,
            ),
            _MoreItem(
              icon: Icons.people_outline_rounded,
              title: AppLocale.pick('Department Roster', 'বিভাগীয় তালিকা'),
              subtitle: MoreSheet.resolveTeacherRosterSubtitle(user),
              route: '/teachers',
            ),
          ],
        ),
        const _MenuSection(
          title: 'Payroll & Account',
          items: [
            _MoreItem(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Payroll & Payslips',
              subtitle: 'Salary & payout account',
              route: '/teacher/payroll',
            ),
            _MoreItem(
              icon: Icons.badge_outlined,
              title: 'Faculty Profile',
              subtitle: 'Designation & room',
              route: '/teacher/profile',
            ),
            _MoreItem(
              icon: Icons.settings_outlined,
              title: 'Portal Settings',
              subtitle: 'Preferences & theme',
              route: '/settings',
            ),
          ],
        ),
      ];
    }

    return [
      _MenuSection(
        title: 'Users & Academics',
        items: [
          _MoreItem(
            icon: Icons.manage_accounts_outlined,
            title: 'Role Approvals',
            subtitle: 'User provisioning',
            route: '/admin/users',
            badge: pendingBadge,
          ),
          const _MoreItem(
            icon: Icons.domain_outlined,
            title: 'Departments',
            subtitle: 'Faculties & curriculum',
            route: '/admin/departments',
          ),
          const _MoreItem(
            icon: Icons.layers_outlined,
            title: 'Academic Programs',
            subtitle: 'Tiers & grading scales',
            route: '/admin/programs',
          ),
          const _MoreItem(
            icon: Icons.grading_outlined,
            title: 'BD Results & Terms',
            subtitle: 'Tabulation & GPA-5/4',
            route: '/admin/results',
          ),
          const _MoreItem(
            icon: Icons.trending_up_outlined,
            title: 'Class Promotion',
            subtitle: 'Merit roll & advancement',
            route: '/admin/promotion',
          ),
        ],
      ),
      const _MenuSection(
        title: 'Operations & Documents',
        items: [
          _MoreItem(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Treasury & Finance',
            subtitle: 'Fees & payroll audits',
            route: '/admin/finance',
          ),
          _MoreItem(
            icon: Icons.analytics_outlined,
            title: 'Campus Analytics',
            subtitle: 'Attendance & metrics',
            route: '/admin/analytics',
          ),
          _MoreItem(
            icon: Icons.workspace_premium_outlined,
            title: 'Certificates & Board',
            subtitle: 'TC, Testimonial & SSC/HSC',
            route: '/admin/certificates',
          ),
          _MoreItem(
            icon: Icons.badge_outlined,
            title: 'ID Card Print Queue',
            subtitle: 'Physical RFID fulfillment',
            route: '/admin/id-cards',
          ),
        ],
      ),
      _MenuSection(
        title: 'Communication & System',
        items: [
          _MoreItem(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Direct Messages',
            subtitle: 'Administrative inbox',
            route: '/messages',
            badge: msgBadge,
          ),
          const _MoreItem(
            icon: Icons.security_outlined,
            title: 'System Settings',
            subtitle: 'Branding & campus config',
            route: '/admin/settings',
          ),
        ],
      ),
    ];
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;

  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
          color: colors.fgMuted,
        ),
      ),
    );
  }
}

enum _MenuAccent { brand, info, success, neutral }

class _MenuListRow extends StatelessWidget {
  final _MoreItem item;
  final _MenuAccent accent;
  final VoidCallback onTap;

  const _MenuListRow({
    required this.item,
    this.accent = _MenuAccent.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final (Color iconBg, Color iconFg) = switch (accent) {
      _MenuAccent.brand => (colors.brandSoft, colors.brand),
      _MenuAccent.info => (
        const Color(0xFF0EA5E9).withValues(alpha: 0.12),
        const Color(0xFF0284C7),
      ),
      _MenuAccent.success => (colors.successSoft, colors.success),
      _MenuAccent.neutral => (colors.surface2, colors.fgMuted),
    };

    return InkWell(
      onTap: onTap,
      splashColor: iconBg,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 11,
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(item.icon, size: 19, color: iconFg),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.fgMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (item.badge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.brand,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  item.badge!,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: colors.fgSubtle,
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeToggleOption extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _ThemeToggleOption({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? colors.brandSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm + 2),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? colors.brand : colors.fgMuted,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? colors.brand : colors.fgMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuSection {
  final String title;
  final _MenuAccent accent;
  final List<_MoreItem> items;

  const _MenuSection({
    required this.title,
    this.accent = _MenuAccent.brand,
    required this.items,
  });
}

class _MoreItem {
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  final String? badge;

  const _MoreItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
    this.badge,
  });
}
