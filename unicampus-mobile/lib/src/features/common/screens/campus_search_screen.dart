import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';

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
  List<({String title, String subtitle, IconData icon, String route})>
      _results = [];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() {
        _isLoading = false;
        _results = [];
      });
      return;
    }

    if (SupabaseService.instance.isLiveMode) {
      setState(() => _isLoading = true);
      try {
        final notices = await SupabaseService.instance.fetchNotices();
        final directory = await SupabaseService.instance.getCampusDirectory();
        if (!mounted) return;
        final matched =
            <({String title, String subtitle, IconData icon, String route})>[];
        for (final n in notices) {
          final title = (n['title'] ?? '').toString();
          final cat = (n['category'] ?? '').toString();
          if (title.toLowerCase().contains(q) ||
              cat.toLowerCase().contains(q)) {
            matched.add((
              title: title,
              subtitle: '$cat • ${n['author_name'] ?? 'Campus'}',
              icon: Icons.campaign_outlined,
              route: '/notices',
            ));
          }
        }
        for (final u in directory) {
          if (u.name.toLowerCase().contains(q) ||
              u.department.toLowerCase().contains(q) ||
              u.campusId.toLowerCase().contains(q)) {
            matched.add((
              title: u.name,
              subtitle: '${u.role.label} • ${u.department}',
              icon: Icons.person_outline,
              route: u.role.name == 'teacher' ? '/teachers' : '/students',
            ));
          }
        }
        setState(() {
          _isLoading = false;
          _results = matched;
        });
        return;
      } catch (_) {
        if (!mounted) return;
        setState(() => _isLoading = false);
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
            ? const Center(child: CircularProgressIndicator())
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
                              'CSE-3101 Distributed Systems',
                              'CSE',
                            ),
                            Divider(height: 1, color: colors.line),
                            _buildRecentRow(
                              colors,
                              'Dr. Rafiqul Islam Office Hours',
                              'Rafiqul',
                            ),
                            Divider(height: 1, color: colors.line),
                            _buildRecentRow(
                              colors,
                              'Fall 2026 Examination Schedule',
                              'Exam',
                            ),
                          ],
                        ),
                      ),
                    ],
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
