import 'package:material_ui/material_ui.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../core/models/academic_programs.dart';
import '../../../core/models/grading_engine.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_card.dart';
import 'admin_attendance_logs_screen.dart';

class AdminAnalyticsScreen extends StatefulWidget {
  const AdminAnalyticsScreen({super.key});

  /// Aggregates grade rows separately for BD `gpa_5` (0–5.00) and UGC
  /// `cgpa_4` (0–4.00) so mixed-tier institutions never average 4.0 and 5.0
  /// GPAs into a single number.
  @visibleForTesting
  static ({
    double? avgGpa5,
    int gpa5Count,
    double? avgCgpa4,
    int cgpa4Count,
    double passRate,
    int totalGrades,
    String headline,
  }) aggregateGradesByScale(
    List<Map<String, dynamic>> grades, {
    Map<String, Map<String, dynamic>> deptById = const {},
    Map<String, Map<String, dynamic>> progById = const {},
    Map<String, String> studentDeptLookup = const {},
  }) {
    var gpa5Sum = 0.0;
    var gpa5Count = 0;
    var cgpa4Sum = 0.0;
    var cgpa4Count = 0;
    var passCount = 0;

    for (final g in grades) {
      final rawGpa = g['gpa'] ?? g['grade_point'];
      final parsedGpa = rawGpa is num
          ? rawGpa.toDouble()
          : (double.tryParse(rawGpa?.toString() ?? '') ?? 0.0);
      final gpa = GradingEngine.sanitizeFinite(parsedGpa);
      final letter = (g['letter_grade'] ?? '').toString().trim().toUpperCase();

      final sid =
          (g['student_profile_id'] ?? g['student_id'] ?? '').toString().trim();
      final deptId = (g['department_id'] ?? studentDeptLookup[sid] ?? '')
          .toString()
          .trim();
      final dept = deptById[deptId];
      final progId =
          (g['program_id'] ?? dept?['program_id'] ?? '').toString().trim();
      final prog = progById[progId];

      final scale = resolveEffectiveGradingScaleFromMap(
        program: prog,
        department: dept,
        gradeRows: [g],
      );

      if (scale == 'gpa_5') {
        gpa5Sum += gpa;
        gpa5Count++;
      } else {
        cgpa4Sum += gpa;
        cgpa4Count++;
      }

      final componentsOk = g['cq_passed'] != false &&
          g['mcq_passed'] != false &&
          g['practical_passed'] != false;
      if (gpa > 0 && letter != 'F' && componentsOk) {
        passCount++;
      }
    }

    final total = gpa5Count + cgpa4Count;
    final double? avgGpa5 = gpa5Count > 0 ? gpa5Sum / gpa5Count : null;
    final double? avgCgpa4 = cgpa4Count > 0 ? cgpa4Sum / cgpa4Count : null;
    final passRate = total > 0 ? (passCount / total) * 100 : 0.0;

    final String headline;
    if (avgGpa5 != null && avgCgpa4 != null) {
      headline =
          'GPA 5.00: ${avgGpa5.toStringAsFixed(2)} • CGPA 4.00: ${avgCgpa4.toStringAsFixed(2)}';
    } else if (avgGpa5 != null) {
      headline = '${avgGpa5.toStringAsFixed(2)} / 5.00 Avg GPA';
    } else if (avgCgpa4 != null) {
      headline = '${avgCgpa4.toStringAsFixed(2)} / 4.00 Avg CGPA';
    } else {
      headline = '0.00 Avg GPA / CGPA';
    }

    return (
      avgGpa5: avgGpa5,
      gpa5Count: gpa5Count,
      avgCgpa4: avgCgpa4,
      cgpa4Count: cgpa4Count,
      passRate: passRate,
      totalGrades: total,
      headline: headline,
    );
  }

  @override
  State<AdminAnalyticsScreen> createState() => _AdminAnalyticsScreenState();
}

class _AdminAnalyticsScreenState extends State<AdminAnalyticsScreen> {
  String _attendanceAvgLabel = '0.0%';
  String _attendanceSubLabel = 'No attendance records yet';
  String _dauLabel = '0 Active Profiles';
  String _dauSubLabel = '0 Pending • 0 Suspended';
  String _cgpaLabel = '0.00 Avg GPA / CGPA';
  String _passRateLabel = '0.0% Pass Rate';
  List<Map<String, String>> _deptMetrics = const [];
  List<Map<String, dynamic>> _auditLogs = const [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _attendanceSubLabel = 'Calculating live campus metrics...';
      _loadLiveAnalytics();
    }
  }

  Future<void> _loadLiveAnalytics() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        supabase.fetchAttendanceRecords(),
        supabase.fetchStudentGrades(),
        supabase.fetchAllProfiles(),
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchAuditLogs(limit: 20),
        supabase.fetchSubjects(),
      ]);
      if (!mounted) return;

      final currentUser = AuthController.instance.user;
      final isDeptAdmin =
          currentUser.adminRole?.trim().toLowerCase() == 'dept_admin' &&
              (currentUser.departmentId ?? '').isNotEmpty;
      final scopedDeptId = currentUser.departmentId ?? '';

      final allProfiles = results[2];
      final studentDeptLookup = <String, String>{};
      for (final p in allProfiles) {
        final uid = (p['id'] ?? '').toString();
        final did = (p['department_id'] ?? '').toString();
        if (uid.isNotEmpty && did.isNotEmpty) {
          studentDeptLookup[uid] = did;
        }
      }
      final subjectDeptLookup = <String, String>{};
      for (final s in results[6]) {
        final code = (s['code'] ?? '').toString().trim().toUpperCase();
        final did = (s['department_id'] ?? '').toString().trim();
        if (code.isNotEmpty && did.isNotEmpty) {
          subjectDeptLookup[code] = did;
        }
      }

      final profiles = isDeptAdmin
          ? allProfiles.where((p) {
              final r = (p['role'] ?? 'student').toString().toLowerCase();
              return r != 'admin' && (p['department_id'] ?? '').toString() == scopedDeptId;
            }).toList()
          : allProfiles;

      final departments = isDeptAdmin
          ? results[3].where((d) => (d['id'] ?? '').toString() == scopedDeptId).toList()
          : results[3];
      final deptById = <String, Map<String, dynamic>>{
        for (final d in results[3])
          if (d['id'] != null) d['id'].toString(): d,
      };
      final progById = <String, Map<String, dynamic>>{
        for (final p in results[4])
          if (p['id'] != null) p['id'].toString(): p,
      };

      String resolveAttendanceDept(Map<String, dynamic> a) {
        final aDept = (a['department_id'] ?? '').toString().trim();
        if (aDept.isNotEmpty) return aDept;
        final sid = (a['student_profile_id'] ?? '').toString().trim();
        if (sid.isNotEmpty && (studentDeptLookup[sid] ?? '').isNotEmpty) {
          return studentDeptLookup[sid]!;
        }
        final code = (a['course_code'] ?? '').toString().trim().toUpperCase();
        return subjectDeptLookup[code] ?? '';
      }

      final verifiedAttendance = results[0].where((a) {
        final st = (a['status'] ?? '').toString().trim().toLowerCase();
        return st.isNotEmpty && st != 'unscanned';
      }).toList();

      final attendance = isDeptAdmin
          ? verifiedAttendance
              .where((a) => resolveAttendanceDept(a) == scopedDeptId)
              .toList()
          : verifiedAttendance;

      final grades = isDeptAdmin
          ? results[1].where((g) {
              final sid = (g['student_profile_id'] ?? g['student_id'] ?? '').toString();
              final gDept = (g['department_id'] ?? '').toString();
              if (gDept.isNotEmpty) return gDept == scopedDeptId;
              return sid.isNotEmpty && studentDeptLookup[sid] == scopedDeptId;
            }).toList()
          : results[1];

      final logs = isDeptAdmin
          ? results[5].where((l) {
              final actorId = (l['actor_id'] ?? '').toString();
              if (actorId.isNotEmpty && studentDeptLookup.containsKey(actorId)) {
                return studentDeptLookup[actorId] == scopedDeptId;
              }
              return (l['actor_name'] ?? '').toString() == currentUser.name;
            }).toList()
          : results[5];

      var activeUsers = 0;
      var pendingUsers = 0;
      var suspendedUsers = 0;

      for (final p in profiles) {
        final status = (p['account_status'] ?? 'pending').toString().toLowerCase();
        if (status == 'active') {
          activeUsers++;
        } else if (status == 'suspended') {
          suspendedUsers++;
        } else {
          pendingUsers++;
        }
      }

      var presentCount = 0;
      final deptTot = <String, int>{};
      final deptPres = <String, int>{};
      for (final rec in attendance) {
        final st = (rec['status'] ?? '').toString().toLowerCase();
        final ok = st == 'present' || st == 'late' || st == 'excused';
        if (ok) presentCount++;
        final did = resolveAttendanceDept(rec);
        if (did.isNotEmpty) {
          deptTot[did] = (deptTot[did] ?? 0) + 1;
          if (ok) deptPres[did] = (deptPres[did] ?? 0) + 1;
        }
      }
      final overallAtt = attendance.isNotEmpty
          ? (presentCount / attendance.length) * 100
          : 0.0;

      final gradeStats = AdminAnalyticsScreen.aggregateGradesByScale(
        grades,
        deptById: deptById,
        progById: progById,
        studentDeptLookup: studentDeptLookup,
      );

      final deptMetrics = departments.map((d) {
        final did = (d['id'] ?? '').toString();
        final t = deptTot[did] ?? 0;
        final p = deptPres[did] ?? 0;
        final pct = t > 0 ? '${((p / t) * 100).round()}%' : '--';
        return <String, String>{
          'id': did,
          'code': (d['code'] ?? 'DEPT').toString(),
          'name': (d['name'] ?? 'Department').toString(),
          'rate': pct,
        };
      }).toList();

      setState(() {
        _attendanceAvgLabel = '${overallAtt.toStringAsFixed(1)}%';
        _attendanceSubLabel =
            'Computed from ${attendance.length} attendance logs';
        _dauLabel = '$activeUsers Active Accounts';
        _dauSubLabel =
            '$pendingUsers Pending • $suspendedUsers Suspended (${profiles.length} total)';
        _cgpaLabel = gradeStats.headline;
        _passRateLabel =
            '${gradeStats.passRate.toStringAsFixed(1)}% Pass Rate (${gradeStats.totalGrades} grades)';
        _deptMetrics = deptMetrics;
        _auditLogs = logs;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Institutional Campus Analytics'),
      ),
      body: RefreshIndicator(
        color: colors.brand,
        onRefresh: () async {
          if (SupabaseService.instance.isLiveMode) {
            await _loadLiveAnalytics();
          }
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (_isLoading) ...[
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: AppSpacing.md),
            ],
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AdminAttendanceLogsScreen(),
                  ),
                );
              },
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Real-time Campus Attendance Average',
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _attendanceAvgLabel,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          _attendanceSubLabel,
                          style: TextStyle(fontSize: 12, color: colors.brand),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Tap to view subject-wise logs',
                          style: TextStyle(fontSize: 12, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colors.fgMuted),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Portal Daily Active Users (DAU)',
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _dauLabel,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _dauSubLabel,
                    style: TextStyle(fontSize: 12, color: colors.success),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Academic Grading & Pass Distribution',
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _cgpaLabel,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _passRateLabel,
                    style: TextStyle(fontSize: 12, color: colors.brand),
                  ),
                ],
              ),
            ),
            if (_deptMetrics.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xl),
              Text(
                'Department Attendance Breakdown',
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
                  children: _deptMetrics.map((d) {
                    return ListTile(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => AdminAttendanceLogsScreen(
                              initialDepartmentId: d['id'],
                              initialDepartmentName: d['name'],
                            ),
                          ),
                        );
                      },
                      leading: UcBadge(
                        label: d['code']!,
                        variant: UcBadgeVariant.brand,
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
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            d['rate']!,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              color: colors.success,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: colors.fgMuted,
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Governance Audit Log Timeline',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (_auditLogs.isEmpty)
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'No governance audit logs recorded yet.',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
              )
            else
              ..._auditLogs.map((log) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                (log['title'] ?? 'Audit Event').toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            UcBadge(
                              label: (log['category'] ?? 'Access').toString(),
                              variant: UcBadgeVariant.neutral,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          (log['description'] ?? '').toString(),
                          style: TextStyle(fontSize: 12, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
