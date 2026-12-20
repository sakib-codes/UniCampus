import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_animated_counter.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../auth/controllers/auth_controller.dart';
import 'admin_users_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  final ValueChanged<String>? onNavigate;

  const AdminDashboardScreen({super.key, this.onNavigate});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  int _pendingTotal = 0;
  int _pendingStudents = 0;
  int _pendingFaculty = 0;
  String _totalStudentsLabel = '0';
  String _studentsSubLabel = 'Live campus roster';
  String _activeFacultyLabel = '0';
  String _departmentsLabel = '0 Departments';
  String _feeRateLabel = '0.0%';
  String _feeSubLabel = '৳0 / ৳0 Pending';
  double _feeRateProgress = 0.0;
  String _activeNoticesLabel = '0 Active';
  String _pinnedNoticesLabel = '0 Pinned Globally';

  List<Map<String, String>> _depts = const [];
  List<Map<String, dynamic>> _recentLogs = const [];
  bool _isLoading = false;
  bool _isFetchingDashboard = false;
  StreamSubscription<List<Map<String, dynamic>>>? _profilesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _initLiveSubscriptions();
    }
  }

  Future<void> _initLiveSubscriptions() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    await _loadLiveDashboard();
    if (!mounted) return;

    var skippedInitialProfiles = false;
    _profilesSub?.cancel();
    _profilesSub = supabase.streamAllProfiles().listen((_) {
      if (!skippedInitialProfiles) {
        skippedInitialProfiles = true;
        return;
      }
      if (mounted) _loadLiveDashboard();
    }, onError: (_) {});

    var skippedInitialNotices = false;
    _noticesSub?.cancel();
    _noticesSub = supabase.streamNotices().listen((_) {
      if (!skippedInitialNotices) {
        skippedInitialNotices = true;
        return;
      }
      if (mounted) _loadLiveDashboard();
    }, onError: (_) {});
  }

  Future<void> _loadLiveDashboard() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (_isFetchingDashboard) return;
    _isFetchingDashboard = true;
    if (mounted) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        supabase.fetchAllProfiles(),
        supabase.fetchDepartments(),
        supabase.fetchPayments(),
        supabase.fetchStudentInvoices(),
        supabase.fetchNotices(),
        supabase.fetchAttendanceRecords(),
        supabase.fetchAuditLogs(limit: 5),
      ]);
      if (!mounted) return;

      final currentUser = AuthController.instance.user;
      final isDeptAdmin =
          currentUser.adminRole?.trim().toLowerCase() == 'dept_admin' &&
              (currentUser.departmentId ?? '').isNotEmpty;
      final scopedDeptId = currentUser.departmentId ?? '';
      final scopedDeptCode = (currentUser.departmentCode ?? '').trim().toLowerCase();
      final scopedDeptName = currentUser.department.trim().toLowerCase();

      bool matchesScopedDept(
        Map<String, dynamic> row, {
        bool allowCampusWide = false,
      }) {
        if (!isDeptAdmin) return true;
        final rowDeptId = (row['department_id'] ?? '').toString();
        if (rowDeptId.isNotEmpty) return rowDeptId == scopedDeptId;
        final rowDeptName = (row['department_name'] ?? '').toString().trim().toLowerCase();
        if (rowDeptName.isNotEmpty) {
          if (allowCampusWide &&
              (rowDeptName == 'campus wide' ||
                  rowDeptName == 'all departments' ||
                  rowDeptName == 'general')) {
            return true;
          }
          return (scopedDeptName.isNotEmpty && rowDeptName == scopedDeptName) ||
              (scopedDeptCode.isNotEmpty && rowDeptName == scopedDeptCode);
        }
        return false;
      }

      final allProfiles = results[0];
      final departments = isDeptAdmin
          ? results[1].where((d) => (d['id'] ?? '').toString() == scopedDeptId).toList()
          : results[1];
      final studentDeptLookup = <String, String>{};
      for (final p in allProfiles) {
        final uid = (p['id'] ?? '').toString();
        final did = (p['department_id'] ?? '').toString();
        if (uid.isNotEmpty && did.isNotEmpty) {
          studentDeptLookup[uid] = did;
        }
      }

      final profiles = isDeptAdmin
          ? allProfiles.where((p) {
              final r = (p['role'] ?? 'student').toString().toLowerCase();
              return r != 'admin' && (p['department_id'] ?? '').toString() == scopedDeptId;
            }).toList()
          : allProfiles;

      final payments = isDeptAdmin
          ? results[2].where((p) {
              final uid = (p['user_id'] ?? p['profile_id'] ?? p['student_profile_id'] ?? '').toString();
              if (uid.isNotEmpty && studentDeptLookup.containsKey(uid)) {
                return studentDeptLookup[uid] == scopedDeptId;
              }
              return matchesScopedDept(p);
            }).toList()
          : results[2];

      final invoices = isDeptAdmin
          ? results[3].where((inv) {
              final sid = (inv['student_profile_id'] ?? '').toString();
              if (sid.isNotEmpty && studentDeptLookup.containsKey(sid)) {
                return studentDeptLookup[sid] == scopedDeptId;
              }
              return matchesScopedDept(inv);
            }).toList()
          : results[3];

      final notices = isDeptAdmin
          ? results[4]
              .where((n) => matchesScopedDept(n, allowCampusWide: true))
              .toList()
          : results[4];

      final attendance = isDeptAdmin
          ? results[5].where((a) {
              final sid = (a['student_profile_id'] ?? '').toString();
              return sid.isNotEmpty && studentDeptLookup[sid] == scopedDeptId;
            }).toList()
          : results[5];

      final logs = isDeptAdmin
          ? results[6].where((l) {
              final actorId = (l['actor_id'] ?? '').toString();
              if (actorId.isNotEmpty && studentDeptLookup.containsKey(actorId)) {
                return studentDeptLookup[actorId] == scopedDeptId;
              }
              return (l['actor_name'] ?? '').toString() == currentUser.name;
            }).toList()
          : results[6];

      var pendingTotal = 0;
      var pendingStudents = 0;
      var pendingFaculty = 0;
      var activeStudents = 0;
      var activeFaculty = 0;
      final deptStudentCounts = <String, int>{};

      for (final p in profiles) {
        final role = (p['role'] ?? 'student').toString().toLowerCase();
        final status = (p['account_status'] ?? 'pending').toString().toLowerCase();
        final approved = p['is_approved'] == true;
        final deptId = (p['department_id'] ?? '').toString();

        final isPending = status == 'pending' || (!approved && status != 'rejected' && status != 'suspended');
        if (isPending) {
          pendingTotal++;
          if (role == 'teacher' || role == 'faculty') {
            pendingFaculty++;
          } else if (role == 'student') {
            pendingStudents++;
          }
        } else if (status == 'active') {
          if (role == 'student') {
            activeStudents++;
            if (deptId.isNotEmpty) {
              deptStudentCounts[deptId] = (deptStudentCounts[deptId] ?? 0) + 1;
            }
          } else if (role == 'teacher' || role == 'faculty') {
            activeFaculty++;
          }
        }
      }

      // Compute fee collection rate & invoice totals
      double ratePct = 0.0;
      double totalBilled = 0;
      double totalPaid = 0;
      double totalDue = 0;
      if (invoices.isNotEmpty) {
        for (final inv in invoices) {
          final totalAmt = _toDouble(inv['total_amount'] ?? inv['amount']);
          final paidAmt = _toDouble(inv['paid_amount']);
          final dueAmt = _toDouble(inv['due_amount']);
          totalBilled += totalAmt;
          final st = (inv['status'] ?? '').toString().toLowerCase();
          final effectivePaid = paidAmt > 0
              ? paidAmt.clamp(0.0, totalAmt)
              : (st == 'paid' ? totalAmt : 0.0);
          totalPaid += effectivePaid;
          totalDue +=
              dueAmt > 0 ? dueAmt : (totalAmt - effectivePaid).clamp(0.0, totalAmt);
        }
        if (totalBilled > 0) {
          ratePct = ((totalPaid / totalBilled) * 100).clamp(0.0, 100.0);
        }
      } else if (payments.isNotEmpty) {
        final studentPayments = payments
            .where((p) => (p['type'] ?? 'student_fee').toString() != 'teacher_wage')
            .toList();
        if (studentPayments.isNotEmpty) {
          var paidCount = 0;
          for (final p in studentPayments) {
            final amt = _toDouble(p['amount']);
            totalBilled += amt;
            if ((p['status'] ?? '').toString().toLowerCase() == 'paid') {
              paidCount++;
              totalPaid += amt;
            } else {
              totalDue += amt;
            }
          }
          ratePct = (paidCount / studentPayments.length) * 100;
        }
      }
      final feeSubLabel = totalDue > 0
          ? '৳${_formatCompact(totalPaid)} / ৳${_formatCompact(totalDue)} Due'
          : (totalBilled > 0
              ? '৳${_formatCompact(totalPaid)} Collected'
              : 'No invoices yet');

      // Compute department attendance rate
      final deptTotalAtt = <String, int>{};
      final deptPresentAtt = <String, int>{};
      for (final rec in attendance) {
        final sid = (rec['student_profile_id'] ?? '').toString();
        final deptId = studentDeptLookup[sid];
        if (deptId == null || deptId.isEmpty) continue;
        deptTotalAtt[deptId] = (deptTotalAtt[deptId] ?? 0) + 1;
        final st = (rec['status'] ?? '').toString().toLowerCase();
        if (st == 'present' || st == 'late') {
          deptPresentAtt[deptId] = (deptPresentAtt[deptId] ?? 0) + 1;
        }
      }

      final deptSummaries = departments.take(6).map((d) {
        final did = (d['id'] ?? '').toString();
        final tot = deptTotalAtt[did] ?? 0;
        final pres = deptPresentAtt[did] ?? 0;
        final pctLabel = tot > 0 ? '${((pres / tot) * 100).round()}%' : '--';
        return <String, String>{
          'code': (d['code'] ?? 'DEPT').toString(),
          'name': (d['name'] ?? 'Department').toString(),
          'students': '${deptStudentCounts[did] ?? 0}',
          'attendance': pctLabel,
        };
      }).toList();

      final pinnedCount = notices.where((n) => n['pinned'] == true).length;

      setState(() {
        _pendingTotal = pendingTotal;
        _pendingStudents = pendingStudents;
        _pendingFaculty = pendingFaculty;
        _totalStudentsLabel = _formatInt(activeStudents);
        _studentsSubLabel = '${profiles.length} Total Profiles';
        _activeFacultyLabel = _formatInt(activeFaculty);
        _departmentsLabel = isDeptAdmin
            ? '${currentUser.departmentCode ?? 'Dept'} Scope'
            : '${departments.length} Departments';
        _feeRateLabel = '${ratePct.toStringAsFixed(1)}%';
        _feeSubLabel = feeSubLabel;
        _feeRateProgress = (ratePct / 100.0).clamp(0.0, 1.0);
        _activeNoticesLabel = '${notices.length} Active';
        _pinnedNoticesLabel =
            isDeptAdmin ? '$pinnedCount Pinned' : '$pinnedCount Pinned Globally';
        _depts = deptSummaries;
        _recentLogs = logs;
      });
    } catch (_) {
    } finally {
      _isFetchingDashboard = false;
      if (mounted) setState(() => _isLoading = false);
    }
  }

  static double _toDouble(dynamic raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? 0.0;
  }

  static String _formatCompact(double amount) {
    if (amount >= 1000000) {
      return '${(amount / 1000000).toStringAsFixed(1)}M';
    }
    if (amount >= 1000) {
      return '${(amount / 1000).toStringAsFixed(1)}K';
    }
    return amount.toStringAsFixed(0);
  }

  static String _formatInt(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buf.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buf.write(',');
      }
    }
    return buf.toString();
  }

  @override
  void dispose() {
    _profilesSub?.cancel();
    _noticesSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Material(
      color: colors.canvas,
      child: RefreshIndicator(
        color: colors.brand,
        onRefresh: () async {
          if (SupabaseService.instance.isLiveMode) {
            await _loadLiveDashboard();
          }
        },
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Campus Command Overview',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                AuthController.instance.user.adminRole
                                            ?.trim()
                                            .toLowerCase() ==
                                        'dept_admin'
                                    ? '${AuthController.instance.user.department} Governance Console'
                                    : '${SupabaseService.instance.institutionName} Governance Console',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        UcBadge(
                          label: AuthController.instance.user.adminRole
                                      ?.trim()
                                      .toLowerCase() ==
                                  'dept_admin'
                              ? 'DEPT ADMIN'
                              : 'SUPERADMIN',
                          variant: UcBadgeVariant.brand,
                        ),
                      ],
                    ),
                    if (_isLoading) ...[
                      const SizedBox(height: AppSpacing.sm),
                      const LinearProgressIndicator(minHeight: 2),
                    ],
                    const SizedBox(height: AppSpacing.lg),

                    // 1. Pending Approvals Triage Card
                    _buildPendingApprovalsCard(context, colors),

                    const SizedBox(height: AppSpacing.lg),

                    // 2. Quick Admin Action Strip
                    _buildQuickActionStrip(context, colors),

                    const SizedBox(height: AppSpacing.xl),

                    // 3. 2x2 Executive KPI Bento Grid
                    _buildExecutiveKpiGrid(context, colors),

                    const SizedBox(height: AppSpacing.xxl),

                    // 4. Department Enrollment & Health
                    _buildDepartmentHealthCard(context, colors),

                    if (_recentLogs.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xl),
                      _buildRecentAuditLogs(colors),
                    ],

                    const SizedBox(height: 96),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingApprovalsCard(BuildContext context, AppColors colors) {
    final hasPending = _pendingTotal > 0;
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: hasPending ? colors.dangerSoft : colors.successSoft,
      borderColor: (hasPending ? colors.danger : colors.success)
          .withValues(alpha: 0.3),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: hasPending ? colors.danger : colors.success,
              shape: BoxShape.circle,
            ),
            child: Icon(
              hasPending ? Icons.shield_outlined : Icons.verified_user_outlined,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasPending
                      ? '$_pendingTotal Pending Account Approvals'
                      : 'All Accounts Verified',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: hasPending ? colors.danger : colors.success,
                  ),
                ),
                Text(
                  hasPending
                      ? '$_pendingStudents Students • $_pendingFaculty Faculty awaiting verification'
                      : 'No pending student or faculty approvals in queue',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          UcButton(
            label: 'Review',
            variant: UcButtonVariant.primary,
            height: 44,
            onPressed: () {
              AdminUsersScreen.requestedFilterTab.value = 1;
              widget.onNavigate?.call('/admin/users');
            },
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionStrip(BuildContext context, AppColors colors) {
    final isDeptAdmin = AuthController.instance.user.adminRole
            ?.trim()
            .toLowerCase() ==
        'dept_admin';
    final actions = [
      {'icon': Icons.campaign, 'label': 'Broadcast Notice', 'route': '/admin/notices'},
      {'icon': Icons.domain, 'label': 'Departments', 'route': '/admin/departments'},
      if (!isDeptAdmin)
        {'icon': Icons.layers_outlined, 'label': 'Programs', 'route': '/admin/programs'},
      {'icon': Icons.grading_outlined, 'label': 'BD Results', 'route': '/admin/results'},
      {'icon': Icons.trending_up_outlined, 'label': 'Promotion', 'route': '/admin/promotion'},
      {'icon': Icons.workspace_premium_outlined, 'label': 'Certificates', 'route': '/admin/certificates'},
      {'icon': Icons.badge_outlined, 'label': 'ID Cards', 'route': '/admin/id-cards'},
      if (!isDeptAdmin)
        {'icon': Icons.security_outlined, 'label': 'Settings', 'route': '/admin/settings'},
      {'icon': Icons.calendar_today, 'label': 'Master Routine', 'route': '/admin/routine'},
      {'icon': Icons.account_balance, 'label': 'Treasury', 'route': '/admin/finance'},
      {'icon': Icons.analytics, 'label': 'Analytics', 'route': '/admin/analytics'},
    ];

    return SizedBox(
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List.generate(actions.length, (index) {
            final item = actions[index];
            return Padding(
              padding: EdgeInsets.only(
                right: index == actions.length - 1 ? 0 : AppSpacing.sm,
              ),
              child: Material(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: () {
                    widget.onNavigate?.call(item['route'] as String);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: colors.line, width: 1.0),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item['icon'] as IconData,
                          size: 16,
                          color: colors.brand,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          item['label'] as String,
                          style: TextStyle(
                            fontSize: 12,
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
          }),
        ),
      ),
    );
  }

  Widget _buildExecutiveKpiGrid(BuildContext context, AppColors colors) {
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: AppSpacing.md,
        mainAxisSpacing: AppSpacing.md,
        mainAxisExtent: 124,
      ),
      children: [
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => widget.onNavigate?.call('/admin/users'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total Students',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              UcAnimatedCounter(
                value: int.tryParse(_totalStudentsLabel.replaceAll(',', '')) ?? 0,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              Text(_studentsSubLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.success)),
            ],
          ),
        ),
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => widget.onNavigate?.call('/admin/departments'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Active Faculty',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              UcAnimatedCounter(
                value: int.tryParse(_activeFacultyLabel.replaceAll(',', '')) ?? 0,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              Text(_departmentsLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
            ],
          ),
        ),
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => widget.onNavigate?.call('/admin/finance'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Fee Collection Rate',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              Text(_feeRateLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: colors.fg)),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _feeSubLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _feeSubLabel.contains('Due')
                          ? colors.warning
                          : colors.success,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: _feeRateProgress,
                        minHeight: 4,
                        backgroundColor: colors.surface2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(colors.success),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => widget.onNavigate?.call('/admin/notices'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Published Notices',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              Text(_activeNoticesLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: colors.fg)),
              Text(_pinnedNoticesLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.brand)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDepartmentHealthCard(BuildContext context, AppColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Department Enrollment & Attendance',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
              ),
              onPressed: () {
                widget.onNavigate?.call('/admin/departments');
              },
              child: Text(
                'View All →',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.brand,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        UcCard(
          padding: EdgeInsets.zero,
          child: _depts.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                    'No departments configured yet.',
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                )
              : Column(
                  children: _depts.map((d) {
                    return ListTile(
                      leading: Container(
                        width: 44,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.brandSoft,
                          borderRadius: BorderRadius.circular(AppRadius.xs),
                        ),
                        child: Text(
                          d['code']!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.brand,
                          ),
                        ),
                      ),
                      title: Text(
                        d['name']!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      subtitle: Text(
                        '${d['students']} Enrolled Students',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      ),
                      trailing: Text(
                        d['attendance']!,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.success,
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildRecentAuditLogs(AppColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Recent Governance Audit Events',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: colors.fg,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        UcCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: _recentLogs.map((log) {
              return ListTile(
                title: Text(
                  (log['title'] ?? 'Audit Event').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
                subtitle: Text(
                  (log['description'] ?? '').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
                trailing: UcBadge(
                  label: (log['category'] ?? 'Access').toString(),
                  variant: UcBadgeVariant.neutral,
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
