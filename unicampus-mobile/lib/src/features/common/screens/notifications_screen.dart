import 'package:material_ui/material_ui.dart';
import '../../../widgets/common/uc_loading_indicator.dart';

import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/shell/adaptive_portal_shell.dart';
import '../../auth/controllers/auth_controller.dart';

/// Dedicated full-screen Notifications / Campus Alerts feed
/// (YouTube / Instagram / Slack pattern), replacing the bottom sheet.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isLive = SupabaseService.instance.isLiveMode;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text('Campus Alerts'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.line),
        ),
        actions: [
          TextButton(
            onPressed: () {
              AppHaptics.light();
              AdaptivePortalShell.markAllNoticesSeen();
              final next = Map<String, int>.from(
                AdaptivePortalShell.notificationBadges.value,
              );
              next['notices'] = 0;
              next['messages'] = 0;
              next['live_attendance'] = 0;
              AdaptivePortalShell.notificationBadges.value = next;
              Navigator.pop(context);
            },
            child: Text(
              'Mark all read',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.brand,
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: isLive
            ? FutureBuilder<List<Map<String, dynamic>>>(
                future: SupabaseService.instance.fetchNotices(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const UcLoadingIndicator();
                  }
                  final u = AuthController.instance.user;
                  final isDeptAdmin =
                      u.adminRole?.trim().toLowerCase() == 'dept_admin' &&
                          (u.departmentId ?? '').isNotEmpty;
                  final scopedId = u.departmentId ?? '';
                  final scopedCode = (u.departmentCode ?? '').trim().toLowerCase();
                  final scopedName = u.department.trim().toLowerCase();
                  final rows = (snapshot.data ?? const []).where((row) {
                    if (!SupabaseService.isNoticeTargetedToUser(row, u)) {
                      return false;
                    }
                    if (!isDeptAdmin) return true;
                    final did = (row['department_id'] ?? '').toString().trim();
                    if (did.isNotEmpty) return did == scopedId;
                    final dname = (row['department_name'] ?? '').toString().trim().toLowerCase();
                    if (dname.isEmpty ||
                        dname == 'campus wide' ||
                        dname == 'all departments' ||
                        dname == 'general') {
                      return true;
                    }
                    return (scopedName.isNotEmpty && dname == scopedName) ||
                        (scopedCode.isNotEmpty && dname == scopedCode);
                  }).take(10).toList();
                  if (rows.isEmpty) {
                    return Center(
                      child: Text(
                        'No recent campus alerts.',
                        style: TextStyle(color: colors.fgMuted),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (_, i) {
                      final row = rows[i];
                      final isPinned = row['pinned'] == true;
                      return _AlertRowCard(
                        icon: isPinned
                            ? Icons.priority_high_rounded
                            : Icons.campaign_outlined,
                        iconBg: isPinned ? colors.dangerSoft : colors.brandSoft,
                        iconColor: isPinned ? colors.danger : colors.brand,
                        title: (row['title'] ?? 'Campus Notice').toString(),
                        subtitle:
                            '${row['category'] ?? 'Academics'} • ${row['author_name'] ?? 'Registrar'}',
                      );
                    },
                  );
                },
              )
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_none_rounded,
                        size: 40,
                        color: colors.fgMuted,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'No notifications yet',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _AlertRowCard extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;

  const _AlertRowCard({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 6,
        ),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: iconBg,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: colors.fgMuted),
          ),
        ),
      ),
    );
  }
}
