import 'package:material_ui/material_ui.dart';

import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/shell/adaptive_portal_shell.dart';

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
                    return const Center(child: CircularProgressIndicator());
                  }
                  final rows = (snapshot.data ?? const []).take(10).toList();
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
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  _AlertRowCard(
                    icon: Icons.priority_high_rounded,
                    iconBg: colors.dangerSoft,
                    iconColor: colors.danger,
                    title: 'Fall 2026 Exam Routine Published',
                    subtitle: 'Admit cards available from Dec 05 • 10m ago',
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _AlertRowCard(
                    icon: Icons.assignment_outlined,
                    iconBg: colors.brandSoft,
                    iconColor: colors.brand,
                    title: 'Lab 04 Deadline Extended',
                    subtitle: 'Dr. Rafiqul extended to Friday • 2h ago',
                  ),
                ],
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
