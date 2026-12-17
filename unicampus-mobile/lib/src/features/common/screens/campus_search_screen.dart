import 'package:material_ui/material_ui.dart';
import '../../../widgets/common/uc_loading_indicator.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';

/// Dedicated full-screen Campus Search (YouTube / WhatsApp pattern)
/// replacing the cramped search bottom sheet.
class CampusSearchScreen extends StatefulWidget {
  final ValueChanged<String>? onNavigate;

  const CampusSearchScreen({super.key, this.onNavigate});

  @override
  State<CampusSearchScreen> createState() => _CampusSearchScreenState();
}

class _CampusSearchScreenState extends State<CampusSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _isLoading = false;
  String? _loadError;
  int _searchSeq = 0;
  List<({String title, String subtitle, IconData icon, String route})>
      _results = [];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    final seq = ++_searchSeq;
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() {
        _isLoading = false;
        _loadError = null;
        _results = [];
      });
      return;
    }

    if (SupabaseService.instance.isLiveMode) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
      try {
        final currentUser = AuthController.instance.user;
        final currentRole = AuthController.instance.currentRole;
        final isDeptAdmin = currentRole == UserRole.admin &&
            currentUser.adminRole?.trim().toLowerCase() == 'dept_admin' &&
            (currentUser.departmentId ?? '').isNotEmpty;
        final scopedDeptId = currentUser.departmentId ?? '';
        final scopedDeptName = currentUser.department.trim().toLowerCase();
        final scopedDeptCode =
            (currentUser.departmentCode ?? '').trim().toLowerCase();

        final results = await Future.wait([
          SupabaseService.instance.fetchNotices(),
          SupabaseService.instance.getCampusDirectory(),
          SupabaseService.instance.fetchSubjects(
            departmentId: isDeptAdmin ? scopedDeptId : null,
          ),
        ]);
        if (!mounted || seq != _searchSeq) return;
        final notices = results[0] as List<Map<String, dynamic>>;
        final directory = results[1] as List<UserProfile>;
        final subjects = results[2] as List<Map<String, dynamic>>;

        final noticeRoute = switch (currentRole) {
          UserRole.teacher => '/teacher/notices',
          UserRole.admin => '/admin/notices',
          UserRole.student => '/notices',
        };
        final courseRoute = switch (currentRole) {
          UserRole.teacher => '/teacher/grades',
          UserRole.admin => '/admin/routine',
          UserRole.student => '/student/advising',
        };

        final matched =
            <({String title, String subtitle, IconData icon, String route})>[];
        for (final s in subjects) {
          final code = (s['code'] ?? '').toString().trim();
          final title = (s['name'] ?? s['title'] ?? code).toString().trim();
          final credits = (s['credit'] ?? s['credits'] ?? '3').toString();
          final sem = (s['semester_name'] ?? '').toString().trim();
          if (code.toLowerCase().contains(q) ||
              title.toLowerCase().contains(q)) {
            matched.add((
              title: '$code • $title',
              subtitle: sem.isNotEmpty
                  ? 'Course • $credits Cr • $sem'
                  : 'Course • $credits Cr',
              icon: Icons.menu_book_outlined,
              route: courseRoute,
            ));
          }
        }
        for (final n in notices) {
          if (!SupabaseService.isNoticeTargetedToUser(n, currentUser)) {
            continue;
          }
          if (isDeptAdmin) {
            final ndid = (n['department_id'] ?? '').toString().trim();
            if (ndid.isNotEmpty && ndid != scopedDeptId) continue;
            final ndname =
                (n['department_name'] ?? '').toString().trim().toLowerCase();
            if (ndid.isEmpty &&
                ndname.isNotEmpty &&
                ndname != 'campus wide' &&
                ndname != 'all departments' &&
                ndname != 'general' &&
                ndname != scopedDeptName &&
                ndname != scopedDeptCode) {
              continue;
            }
          }
          final title = (n['title'] ?? '').toString();
          final cat = (n['category'] ?? '').toString();
          if (title.toLowerCase().contains(q) ||
              cat.toLowerCase().contains(q)) {
            matched.add((
              title: title,
              subtitle: '$cat • ${n['author_name'] ?? 'Campus'}',
              icon: Icons.campaign_outlined,
              route: noticeRoute,
            ));
          }
        }
        for (final u in directory) {
          if (isDeptAdmin &&
              (u.role == UserRole.admin ||
                  (u.departmentId ?? '') != scopedDeptId)) {
            continue;
          }
          if (u.name.toLowerCase().contains(q) ||
              u.department.toLowerCase().contains(q) ||
              u.campusId.toLowerCase().contains(q)) {
            matched.add((
              title: u.name,
              subtitle: '${u.role.label} • ${u.department}',
              icon: Icons.person_outline,
              route: currentRole == UserRole.admin
                  ? '/admin/users'
                  : (u.role.name == 'teacher' ? '/teachers' : '/students'),
            ));
          }
        }
        setState(() {
          _isLoading = false;
          _loadError = null;
          _results = matched;
        });
        return;
      } catch (e) {
        if (!mounted || seq != _searchSeq) return;
        setState(() {
          _isLoading = false;
          _loadError = 'Unable to search campus directory: $e';
          _results = [];
        });
        return;
      }
    }

    final demoMatched =
        <({String title, String subtitle, IconData icon, String route})>[
      ...MockData.notices
          .where((n) =>
              n.title.toLowerCase().contains(q) ||
              n.category.toLowerCase().contains(q))
          .map((n) => (
                title: n.title,
                subtitle: '${n.category} • ${n.author}',
                icon: Icons.campaign_outlined,
                route: '/notices',
              )),
      ...MockData.faculty
          .where((f) =>
              f.name.toLowerCase().contains(q) ||
              f.department.toLowerCase().contains(q))
          .map((f) => (
                title: f.name,
                subtitle: '${f.designation} • ${f.officeHours}',
                icon: Icons.co_present_outlined,
                route: '/teachers',
              )),
      ...MockData.peers
          .where((s) =>
              s.name.toLowerCase().contains(q) ||
              s.roll.toLowerCase().contains(q))
          .map((s) => (
                title: s.name,
                subtitle: '${s.roll} • ${s.department}',
                icon: Icons.person_outline,
                route: '/students',
              )),
    ];

    setState(() {
      _isLoading = false;
      _results = demoMatched;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.line),
        ),
        title: Padding(
          padding: const EdgeInsets.only(right: AppSpacing.lg),
          child: TextField(
            controller: _searchCtrl,
            autofocus: true,
            onChanged: _runSearch,
            style: TextStyle(fontSize: 15, color: colors.fg),
            decoration: InputDecoration(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              hintText: 'Search notices, courses, people...',
              hintStyle: TextStyle(color: colors.fgSubtle, fontSize: 15),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.close_rounded,
                          size: 20, color: colors.fgMuted),
                      onPressed: () {
                        _searchCtrl.clear();
                        _runSearch('');
                      },
                    )
                  : null,
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: _isLoading
            ? const UcLoadingIndicator()
            : _searchCtrl.text.trim().isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 4,
                          bottom: AppSpacing.sm,
                        ),
                        child: Text(
                          'Recent Searches',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.fgMuted,
                          ),
                        ),
                      ),
                      Material(
                        color: colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          side: BorderSide(color: colors.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            _buildRecentRow(
                              colors,
                              'Search Notices & Circulars',
                              'Notice',
                            ),
                            Divider(height: 1, color: colors.line),
                            _buildRecentRow(
                              colors,
                              'Search Faculty & Office Hours',
                              'Faculty',
                            ),
                            Divider(height: 1, color: colors.line),
                            _buildRecentRow(
                              colors,
                              'Search Exam Schedules',
                              'Exam',
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : _loadError != null
                    ? UcEmptyState(
                        icon: Icons.error_outline,
                        title: 'Search Unavailable',
                        subtitle: _loadError!,
                        actionLabel: 'Retry',
                        onAction: () => _runSearch(_searchCtrl.text),
                      )
                    : _results.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.xl),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 40,
                                color: colors.fgSubtle,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                'No campus matches found',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        itemCount: _results.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (_, idx) {
                          final item = _results[idx];
                          return Material(
                            color: colors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              side: BorderSide(color: colors.line),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: colors.brandSoft,
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.sm),
                                ),
                                child: Icon(
                                  item.icon,
                                  size: 20,
                                  color: colors.brand,
                                ),
                              ),
                              title: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.fg,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                item.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.fgMuted,
                                  fontSize: 12,
                                ),
                              ),
                              trailing: Icon(
                                Icons.chevron_right_rounded,
                                color: colors.fgSubtle,
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                widget.onNavigate?.call(item.route);
                              },
                            ),
                          );
                        },
                      ),
      ),
    );
  }

  Widget _buildRecentRow(AppColors colors, String label, String query) {
    return ListTile(
      dense: true,
      leading: Icon(Icons.history_rounded, size: 20, color: colors.fgSubtle),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: colors.fg,
        ),
      ),
      trailing: Icon(
        Icons.north_west_rounded,
        size: 16,
        color: colors.fgSubtle,
      ),
      onTap: () {
        _searchCtrl.text = query;
        _runSearch(query);
      },
    );
  }
}
