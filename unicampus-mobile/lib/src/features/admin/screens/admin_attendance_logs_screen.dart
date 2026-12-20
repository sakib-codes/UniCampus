import 'package:material_ui/material_ui.dart';

import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';

class _NormalizedAttendanceLog {
  final String id;
  final String courseCode;
  final String courseTitle;
  final String section;
  final String departmentId;
  final String departmentCode;
  final String dateLabel;
  final String timeLabel;
  final String studentProfileId;
  final String studentId;
  final String studentName;
  final String avatarUrl;
  final String status; // present | late | absent | excused
  final String method; // QR | PIN | MANUAL | --
  final DateTime? sortTimestamp;

  const _NormalizedAttendanceLog({
    required this.id,
    required this.courseCode,
    required this.courseTitle,
    required this.section,
    required this.departmentId,
    required this.departmentCode,
    required this.dateLabel,
    required this.timeLabel,
    required this.studentProfileId,
    required this.studentId,
    required this.studentName,
    required this.avatarUrl,
    required this.status,
    required this.method,
    required this.sortTimestamp,
  });

  bool get isAttended =>
      status == 'present' || status == 'late' || status == 'excused';
}

class _StudentSubjectGroup {
  final String studentKey;
  final String studentName;
  final String studentId;
  final String avatarUrl;
  final List<_NormalizedAttendanceLog> logs = [];
  int present = 0;
  int late = 0;
  int excused = 0;
  int absent = 0;

  _StudentSubjectGroup({
    required this.studentKey,
    required this.studentName,
    required this.studentId,
    required this.avatarUrl,
  });

  int get total => logs.length;
  int get attended => present + late + excused;
  double get pct => total > 0 ? (attended / total) * 100 : 0.0;
}

class _SubjectGroup {
  final String key;
  final String courseCode;
  final String courseTitle;
  final String section;
  final String departmentCode;
  final List<_NormalizedAttendanceLog> logs = [];
  final Map<String, _StudentSubjectGroup> studentsByKey = {};

  _SubjectGroup({
    required this.key,
    required this.courseCode,
    required this.courseTitle,
    required this.section,
    required this.departmentCode,
  });

  int get totalLogs => logs.length;
  int get attendedLogs => logs.where((l) => l.isAttended).length;
  double get pct => totalLogs > 0 ? (attendedLogs / totalLogs) * 100 : 0.0;
  int get distinctSessions =>
      logs.map((l) => '${l.dateLabel}::${l.section}').toSet().length;
  int get atRiskCount =>
      studentsByKey.values.where((s) => s.total > 0 && s.pct < 75.0).length;
}

class AdminAttendanceLogsScreen extends StatefulWidget {
  final String? initialDepartmentId;
  final String? initialDepartmentName;

  const AdminAttendanceLogsScreen({
    super.key,
    this.initialDepartmentId,
    this.initialDepartmentName,
  });

  @override
  State<AdminAttendanceLogsScreen> createState() =>
      _AdminAttendanceLogsScreenState();
}

class _AdminAttendanceLogsScreenState extends State<AdminAttendanceLogsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _loadError;

  List<_NormalizedAttendanceLog> _allLogs = const [];
  List<Map<String, dynamic>> _departments = const [];

  String _selectedDeptId = 'all';
  String _selectedStatus = 'all'; // all | present | late | absent | excused
  int _viewMode = 0; // 0 = By Subject, 1 = All Logs
  final Set<String> _expandedSubjectKeys = {};
  bool _autoExpandedInitial = false;

  bool get _isDeptAdmin {
    final u = AuthController.instance.user;
    return u.adminRole?.trim().toLowerCase() == 'dept_admin';
  }

  String get _lockedDeptId => AuthController.instance.user.departmentId ?? '';

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDepartmentId?.trim() ?? '';
    if (_isDeptAdmin) {
      _selectedDeptId = _lockedDeptId;
    } else if (initial.isNotEmpty) {
      _selectedDeptId = initial;
    }

    if (SupabaseService.instance.isLiveMode) {
      _loadLiveLogs();
    } else {
      _hasLoadedOnce = true;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLiveLogs() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      if (mounted) setState(() => _hasLoadedOnce = true);
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final results = await Future.wait([
        supabase.fetchAttendanceRecords(),
        supabase.fetchAllProfiles(),
        supabase.fetchDepartments(),
        supabase.fetchSubjects(),
      ]);
      if (!mounted) return;

      final rawRecords = results[0];
      final profiles = results[1];
      final departments = results[2];
      final subjects = results[3];

      final deptById = <String, Map<String, dynamic>>{
        for (final d in departments)
          if (d['id'] != null) d['id'].toString(): d,
      };
      final profileById = <String, Map<String, dynamic>>{
        for (final p in profiles)
          if (p['id'] != null) p['id'].toString(): p,
      };
      final subjectByCode = <String, Map<String, dynamic>>{
        for (final s in subjects)
          if ((s['code'] ?? '').toString().trim().isNotEmpty)
            (s['code'] ?? '').toString().trim().toUpperCase(): s,
      };

      final isDeptAdmin = _isDeptAdmin;
      final lockedDeptId = _lockedDeptId;

      final normalized = <_NormalizedAttendanceLog>[];
      for (final rec in rawRecords) {
        final rawStatus = (rec['status'] ?? '').toString().trim().toLowerCase();
        if (rawStatus.isEmpty || rawStatus == 'unscanned') continue;

        final courseCode =
            (rec['course_code'] ?? '').toString().trim().toUpperCase();
        if (courseCode.isEmpty) continue;

        final studentProfileId = (rec['student_profile_id'] ?? '').toString();
        final profile = profileById[studentProfileId];
        final subject = subjectByCode[courseCode];

        final recDeptId = (rec['department_id'] ?? '').toString().trim();
        final profDeptId = (profile?['department_id'] ?? '').toString().trim();
        final subjDeptId = (subject?['department_id'] ?? '').toString().trim();
        final resolvedDeptId = recDeptId.isNotEmpty
            ? recDeptId
            : (profDeptId.isNotEmpty ? profDeptId : subjDeptId);

        // Role scoping: Dept Admin fails closed if departmentId is missing
        if (isDeptAdmin) {
          if (lockedDeptId.isEmpty || resolvedDeptId != lockedDeptId) {
            continue;
          }
        }

        final deptMap = deptById[resolvedDeptId];
        final deptCode = (deptMap?['code'] ?? '').toString().trim();
        final courseTitle = (rec['course_title'] ?? '').toString().trim().isNotEmpty
            ? (rec['course_title'] ?? '').toString().trim()
            : ((subject?['title'] ?? subject?['name'] ?? courseCode)
                .toString()
                .trim());
        final section = (rec['section'] ?? 'Section A').toString().trim().isEmpty
            ? 'Section A'
            : (rec['section'] ?? 'Section A').toString().trim();

        final studentName = (rec['student_name'] ?? '').toString().trim().isNotEmpty
            ? (rec['student_name'] ?? '').toString().trim()
            : ((profile?['full_name'] ?? 'Student').toString().trim());
        final studentId = (rec['student_id'] ?? '').toString().trim().isNotEmpty
            ? (rec['student_id'] ?? '').toString().trim()
            : ((profile?['student_id'] ??
                    (studentProfileId.length >= 8
                        ? studentProfileId.substring(0, 8)
                        : '--'))
                .toString()
                .trim());
        final avatarUrl = (profile?['avatar_url'] ?? '').toString().trim();

        final rawDate = (rec['date_str'] ?? rec['attendance_date'] ?? '')
            .toString()
            .trim();
        final rawTime = (rec['check_in_time'] ?? '').toString().trim();
        final timeLabel =
            rawTime.isEmpty || rawTime == '--:--:--' ? '—' : rawTime;
        final method = (rec['check_in_method'] ?? '--')
            .toString()
            .trim()
            .toUpperCase();
        final checkedInAt = DateTime.tryParse(
          (rec['checked_in_at'] ?? rec['attendance_date'] ?? '').toString(),
        );

        normalized.add(
          _NormalizedAttendanceLog(
            id: (rec['id'] ?? '$courseCode:$studentProfileId:$rawDate')
                .toString(),
            courseCode: courseCode,
            courseTitle: courseTitle.isEmpty ? courseCode : courseTitle,
            section: section,
            departmentId: resolvedDeptId,
            departmentCode: deptCode.isEmpty ? 'GEN' : deptCode,
            dateLabel: rawDate.isEmpty ? '—' : rawDate,
            timeLabel: timeLabel,
            studentProfileId: studentProfileId,
            studentId: studentId,
            studentName: studentName.isEmpty ? 'Student' : studentName,
            avatarUrl: avatarUrl,
            status: rawStatus,
            method: method,
            sortTimestamp: checkedInAt,
          ),
        );
      }

      normalized.sort((a, b) {
        final ta = a.sortTimestamp;
        final tb = b.sortTimestamp;
        if (ta != null && tb != null) return tb.compareTo(ta);
        if (ta != null) return -1;
        if (tb != null) return 1;
        return b.dateLabel.compareTo(a.dateLabel);
      });

      final scopedDepts = isDeptAdmin
          ? departments
              .where((d) => (d['id'] ?? '').toString() == lockedDeptId)
              .toList()
          : departments;

      setState(() {
        _allLogs = normalized;
        _departments = scopedDepts;
        _hasLoadedOnce = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadError =
            'Unable to load attendance logs right now. Pull down to retry.';
        _hasLoadedOnce = true;
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<_NormalizedAttendanceLog> get _filteredLogs {
    final query = _searchCtrl.text.trim().toLowerCase();
    return _allLogs.where((log) {
      if (!_isDeptAdmin &&
          _selectedDeptId != 'all' &&
          log.departmentId != _selectedDeptId) {
        return false;
      }
      if (_selectedStatus != 'all' && log.status != _selectedStatus) {
        return false;
      }
      if (query.isNotEmpty) {
        final hay =
            '${log.courseCode} ${log.courseTitle} ${log.section} ${log.studentName} ${log.studentId} ${log.departmentCode}'
                .toLowerCase();
        if (!hay.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  List<_SubjectGroup> _buildSubjectGroups(List<_NormalizedAttendanceLog> logs) {
    final map = <String, _SubjectGroup>{};
    for (final log in logs) {
      final key = '${log.courseCode}::${log.section}';
      final group = map.putIfAbsent(
        key,
        () => _SubjectGroup(
          key: key,
          courseCode: log.courseCode,
          courseTitle: log.courseTitle,
          section: log.section,
          departmentCode: log.departmentCode,
        ),
      );
      group.logs.add(log);

      final skey = log.studentProfileId.isNotEmpty
          ? log.studentProfileId
          : log.studentId;
      final student = group.studentsByKey.putIfAbsent(
        skey,
        () => _StudentSubjectGroup(
          studentKey: skey,
          studentName: log.studentName,
          studentId: log.studentId,
          avatarUrl: log.avatarUrl,
        ),
      );
      student.logs.add(log);
      switch (log.status) {
        case 'present':
          student.present++;
          break;
        case 'late':
          student.late++;
          break;
        case 'excused':
          student.excused++;
          break;
        case 'absent':
          student.absent++;
          break;
      }
    }

    final list = map.values.toList()
      ..sort((a, b) => a.courseCode.compareTo(b.courseCode));
    if (!_autoExpandedInitial && list.isNotEmpty) {
      _autoExpandedInitial = true;
      if (list.length <= 5) {
        _expandedSubjectKeys.addAll(list.map((e) => e.key));
      } else {
        _expandedSubjectKeys.add(list.first.key);
      }
    }
    return list;
  }

  bool get _hasActiveFilters =>
      _searchCtrl.text.trim().isNotEmpty ||
      _selectedStatus != 'all' ||
      (!_isDeptAdmin && _selectedDeptId != 'all');

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _selectedStatus = 'all';
      if (!_isDeptAdmin) {
        _selectedDeptId = 'all';
      }
    });
  }

  UcBadgeVariant _statusVariant(String status) {
    switch (status) {
      case 'present':
      case 'excused':
        return UcBadgeVariant.success;
      case 'late':
        return UcBadgeVariant.warning;
      case 'absent':
        return UcBadgeVariant.danger;
      default:
        return UcBadgeVariant.neutral;
    }
  }

  Color _rateColor(double pct, AppColors colors) {
    if (pct >= 75) return colors.success;
    if (pct >= 60) return colors.warning;
    return colors.danger;
  }

  UcBadgeVariant _rateVariant(double pct) {
    if (pct >= 75) return UcBadgeVariant.success;
    if (pct >= 60) return UcBadgeVariant.warning;
    return UcBadgeVariant.danger;
  }

  void _openStudentHistorySheet(
    BuildContext context,
    _SubjectGroup subject,
    _StudentSubjectGroup student,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final colors = sheetCtx.appColors;
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.78,
          ),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.xl),
            ),
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(top: AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Row(
                    children: [
                      _StudentAvatar(
                        name: student.studentName,
                        avatarUrl: student.avatarUrl,
                        colors: colors,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              student.studentName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${student.studentId} • ${subject.courseCode} (${subject.section})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      UcBadge(
                        label: '${student.pct.round()}%',
                        variant: _rateVariant(student.pct),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      UcBadge(
                        label: 'Present: ${student.present}',
                        variant: UcBadgeVariant.success,
                      ),
                      UcBadge(
                        label: 'Late: ${student.late}',
                        variant: UcBadgeVariant.warning,
                      ),
                      UcBadge(
                        label: 'Excused: ${student.excused}',
                        variant: UcBadgeVariant.brand,
                      ),
                      UcBadge(
                        label: 'Absent: ${student.absent}',
                        variant: UcBadgeVariant.danger,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.line),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: student.logs.length,
                    separatorBuilder: (context, index) =>
                        Divider(height: 1, color: colors.line),
                    itemBuilder: (ctx, i) {
                      final log = student.logs[i];
                      return Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    log.dateLabel,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: colors.fg,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Check-in: ${log.timeLabel} • Method: ${log.method}',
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
                            const SizedBox(width: AppSpacing.sm),
                            UcBadge(
                              label: log.status.toUpperCase(),
                              variant: _statusVariant(log.status),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final filtered = _filteredLogs;
    final subjects = _buildSubjectGroups(filtered);

    final totalLogs = filtered.length;
    final attendedLogs = filtered.where((l) => l.isAttended).length;
    final avgPct = totalLogs > 0 ? (attendedLogs / totalLogs) * 100 : null;
    final atRiskTotal = subjects.fold<int>(0, (sum, s) => sum + s.atRiskCount);

    final lockedDeptName = widget.initialDepartmentName?.trim().isNotEmpty == true
        ? widget.initialDepartmentName!.trim()
        : (_departments.isNotEmpty
            ? (_departments.first['name'] ?? '').toString()
            : '');

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Attendance Logs'),
            if (_isDeptAdmin && lockedDeptName.isNotEmpty)
              Text(
                lockedDeptName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh attendance logs',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _loadLiveLogs,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: colors.brand,
          onRefresh: _loadLiveLogs,
          child: _isLoading && !_hasLoadedOnce
              ? const Center(child: UcLoadingIndicator())
              : ListView(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    if (_isLoading) ...[
                      const LinearProgressIndicator(minHeight: 2),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (_loadError != null) ...[
                      UcCard(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        backgroundColor: colors.dangerSoft,
                        borderColor: colors.danger.withValues(alpha: 0.3),
                        child: Text(
                          _loadError!,
                          style: TextStyle(fontSize: 13, color: colors.danger),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _buildSummaryStrip(
                      colors: colors,
                      avgPct: avgPct,
                      totalLogs: totalLogs,
                      atRiskTotal: atRiskTotal,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    UcSearchInput(
                      controller: _searchCtrl,
                      hintText: 'Search student, ID, or subject...',
                      onChanged: (_) => setState(() {}),
                      onClear: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_isDeptAdmin && lockedDeptName.isNotEmpty) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: UcBadge(
                          label: 'Scoped: $lockedDeptName',
                          variant: UcBadgeVariant.brand,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ] else if (!_isDeptAdmin && _departments.isNotEmpty) ...[
                      _buildDeptFilterChips(colors),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    _buildStatusFilterChips(colors),
                    const SizedBox(height: AppSpacing.md),
                    _buildViewModeToggle(colors, subjects.length, filtered.length),
                    const SizedBox(height: AppSpacing.md),
                    if (filtered.isEmpty)
                      _buildEmptyState(colors)
                    else if (_viewMode == 0)
                      ...subjects.map(
                        (s) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: _buildSubjectCard(context, colors, s),
                        ),
                      )
                    else
                      ...filtered.map(
                        (log) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _buildChronologicalRow(colors, log),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildSummaryStrip({
    required AppColors colors,
    required double? avgPct,
    required int totalLogs,
    required int atRiskTotal,
  }) {
    final pctLabel = avgPct != null ? '${avgPct.toStringAsFixed(1)}%' : '—';
    final pctColor = avgPct != null ? _rateColor(avgPct, colors) : colors.fg;
    return UcCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: _SummaryCell(
              label: 'Attendance',
              value: pctLabel,
              valueColor: pctColor,
              colors: colors,
            ),
          ),
          Container(width: 1, height: 34, color: colors.line),
          Expanded(
            child: _SummaryCell(
              label: 'Total Logs',
              value: '$totalLogs',
              valueColor: colors.fg,
              colors: colors,
            ),
          ),
          Container(width: 1, height: 34, color: colors.line),
          Expanded(
            child: _SummaryCell(
              label: 'At-Risk (<75%)',
              value: '$atRiskTotal',
              valueColor: atRiskTotal > 0 ? colors.danger : colors.success,
              colors: colors,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeptFilterChips(AppColors colors) {
    final items = <({String id, String label})>[
      (id: 'all', label: 'All Depts'),
      ..._departments.map(
        (d) => (
          id: (d['id'] ?? '').toString(),
          label: (d['code'] ?? d['name'] ?? 'DEPT').toString(),
        ),
      ),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: items.map((item) {
          final selected = _selectedDeptId == item.id;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(item.label),
              selected: selected,
              selectedColor: colors.brandSoft,
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.brand : colors.fgMuted,
              ),
              side: BorderSide(
                color: selected ? colors.brand : colors.line,
              ),
              backgroundColor: colors.surface,
              onSelected: (_) => setState(() => _selectedDeptId = item.id),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildStatusFilterChips(AppColors colors) {
    const statuses = [
      ('all', 'All'),
      ('present', 'Present'),
      ('late', 'Late'),
      ('absent', 'Absent'),
      ('excused', 'Excused'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: statuses.map((pair) {
          final selected = _selectedStatus == pair.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(pair.$2),
              selected: selected,
              selectedColor: colors.fg,
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.canvas : colors.fgMuted,
              ),
              side: BorderSide(
                color: selected ? colors.fg : colors.line,
              ),
              backgroundColor: colors.surface,
              onSelected: (_) => setState(() => _selectedStatus = pair.$1),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildViewModeToggle(
    AppColors colors,
    int subjectCount,
    int logCount,
  ) {
    final labels = ['By Subject ($subjectCount)', 'All Logs ($logCount)'];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: AppRadius.roundedMd,
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: List.generate(labels.length, (idx) {
          final isActive = _viewMode == idx;
          return Expanded(
            child: Material(
              color: isActive ? colors.surface : Colors.transparent,
              borderRadius: AppRadius.roundedSm,
              child: InkWell(
                borderRadius: AppRadius.roundedSm,
                onTap: () => setState(() => _viewMode = idx),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: isActive
                      ? BoxDecoration(
                          borderRadius: AppRadius.roundedSm,
                          border: Border.all(color: colors.line),
                        )
                      : null,
                  child: Text(
                    labels[idx],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      color: isActive ? colors.brand : colors.fgMuted,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildSubjectCard(
    BuildContext context,
    AppColors colors,
    _SubjectGroup subject,
  ) {
    final expanded = _expandedSubjectKeys.contains(subject.key);
    final students = subject.studentsByKey.values.toList()
      ..sort((a, b) => a.pct.compareTo(b.pct));
    final rateColor = _rateColor(subject.pct, colors);

    return UcCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedSubjectKeys.remove(subject.key);
                } else {
                  _expandedSubjectKeys.add(subject.key);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.brandSoft,
                          borderRadius: AppRadius.roundedSm,
                          border: Border.all(
                            color: colors.brand.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          subject.courseCode,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.brand,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          subject.departmentCode,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.fgMuted,
                          ),
                        ),
                      ),
                      UcBadge(
                        label: '${subject.pct.round()}%',
                        variant: _rateVariant(subject.pct),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: colors.fgMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    subject.courseTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${subject.section} • ${students.length} ${students.length == 1 ? 'student' : 'students'} • ${subject.distinctSessions} ${subject.distinctSessions == 1 ? 'session' : 'sessions'} • ${subject.totalLogs} logs',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (subject.pct / 100).clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: colors.surface2,
                      valueColor: AlwaysStoppedAnimation<Color>(rateColor),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, color: colors.line),
            ...List.generate(students.length, (i) {
              final st = students[i];
              return Column(
                children: [
                  InkWell(
                    onTap: () => _openStudentHistorySheet(context, subject, st),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 60),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          _StudentAvatar(
                            name: st.studentName,
                            avatarUrl: st.avatarUrl,
                            colors: colors,
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  st.studentName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: colors.fg,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${st.studentId} • ${st.attended}/${st.total} attended',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          UcBadge(
                            label: '${st.pct.round()}%',
                            variant: _rateVariant(st.pct),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: colors.fgMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (i < students.length - 1)
                    Divider(height: 1, indent: 68, color: colors.line),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildChronologicalRow(AppColors colors, _NormalizedAttendanceLog log) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StudentAvatar(
            name: log.studentName,
            avatarUrl: log.avatarUrl,
            colors: colors,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  log.studentName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${log.courseCode} • ${log.section} • ${log.departmentCode}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: colors.brand,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${log.dateLabel} at ${log.timeLabel} • ${log.method}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          UcBadge(
            label: log.status.toUpperCase(),
            variant: _statusVariant(log.status),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(AppColors colors) {
    final filteredOut = _allLogs.isNotEmpty && _hasActiveFilters;
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colors.surface2,
              shape: BoxShape.circle,
              border: Border.all(color: colors.line),
            ),
            child: Icon(
              filteredOut ? Icons.filter_list_off : Icons.fact_check_outlined,
              size: 26,
              color: colors.fgMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            filteredOut
                ? 'No attendance logs match your filters'
                : 'No attendance logs recorded yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            filteredOut
                ? 'Try clearing your search or switching department/status filters.'
                : 'Verified check-ins from faculty attendance sessions will appear here automatically.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: colors.fgMuted),
          ),
          if (filteredOut) ...[
            const SizedBox(height: AppSpacing.md),
            UcButton(
              label: 'Clear filters',
              variant: UcButtonVariant.primary,
              height: 44,
              onPressed: _clearFilters,
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryCell extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final AppColors colors;

  const _SummaryCell({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: colors.fgMuted),
        ),
      ],
    );
  }
}

class _StudentAvatar extends StatelessWidget {
  final String name;
  final String avatarUrl;
  final AppColors colors;

  const _StudentAvatar({
    required this.name,
    required this.avatarUrl,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'S';
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colors.surface2,
        shape: BoxShape.circle,
        border: Border.all(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: avatarUrl.isNotEmpty
          ? Image.network(
              avatarUrl,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: colors.brand,
                  ),
                ),
              ),
            )
          : Center(
              child: Text(
                initial,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: colors.brand,
                ),
              ),
            ),
    );
  }
}
