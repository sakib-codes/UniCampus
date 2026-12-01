import 'package:material_ui/material_ui.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_card.dart';

class AdminAnalyticsScreen extends StatefulWidget {
  const AdminAnalyticsScreen({super.key});

  @override
  State<AdminAnalyticsScreen> createState() => _AdminAnalyticsScreenState();
}

class _AdminAnalyticsScreenState extends State<AdminAnalyticsScreen> {
  String _attendanceAvgLabel = '90.8%';
  String _attendanceSubLabel = 'Highest: CSE (92%) • Lowest: ENG (86%)';
  String _dauLabel = '2,840 Users / Day';
  String _dauSubLabel = '83% Student Engagement Rate';
  String _cgpaLabel = '3.62 Avg CGPA';
  String _passRateLabel = '94.2% Course Pass Rate';
  List<Map<String, String>> _deptMetrics = const [
    {'code': 'CSE', 'name': 'Computer Science & Engineering', 'rate': '92%'},
    {'code': 'BBA', 'name': 'Business Administration', 'rate': '88%'},
    {'code': 'ENG', 'name': 'English Language & Literature', 'rate': '86%'},
    {'code': 'ACC', 'name': 'Accounting & Finance', 'rate': '89%'},
  ];
  List<Map<String, dynamic>> _auditLogs = const [
    {
      'category': 'Access',
      'title': 'Account Approval Policy Active',
      'description': 'All faculty & student registrations require Registrar sign-off.',
    },
    {
      'category': 'Finance',
      'title': 'Fall 2026 Fee Settlement Audit',
      'description': '89.4% tuition collection verified across campus gateways.',
    },
  ];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _attendanceAvgLabel = '0.0%';
      _attendanceSubLabel = 'Calculating live campus metrics...';
      _dauLabel = '0 Active Profiles';
      _dauSubLabel = '0 Pending • 0 Suspended';
      _cgpaLabel = '0.00 Avg GPA';
      _passRateLabel = '0.0% Pass Rate';
      _deptMetrics = const [];
      _auditLogs = const [];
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
        supabase.fetchPayments(),
        supabase.fetchAuditLogs(limit: 20),
      ]);
      if (!mounted) return;

      final attendance = results[0];
      final grades = results[1];
      final profiles = results[2];
      final departments = results[3];
      final logs = results[5];

      final studentDeptLookup = <String, String>{};
      var activeUsers = 0;
      var pendingUsers = 0;
      var suspendedUsers = 0;

      for (final p in profiles) {
        final uid = (p['id'] ?? '').toString();
        final did = (p['department_id'] ?? '').toString();
        if (uid.isNotEmpty && did.isNotEmpty) {
          studentDeptLookup[uid] = did;
        }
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
        final ok = st == 'present' || st == 'late';
        if (ok) presentCount++;
        final did = studentDeptLookup[(rec['student_profile_id'] ?? '').toString()];
        if (did != null && did.isNotEmpty) {
          deptTot[did] = (deptTot[did] ?? 0) + 1;
          if (ok) deptPres[did] = (deptPres[did] ?? 0) + 1;
        }
      }
      final overallAtt = attendance.isNotEmpty
          ? (presentCount / attendance.length) * 100
          : 0.0;

      double gpaSum = 0;
      var gpaCount = 0;
      var passCount = 0;
      for (final g in grades) {
        final rawGpa = g['gpa'] ?? g['grade_point'];
        final gpa = rawGpa is num
            ? rawGpa.toDouble()
            : (double.tryParse(rawGpa?.toString() ?? '') ?? 0.0);
        final letter = (g['letter_grade'] ?? '').toString().toUpperCase();
        gpaSum += gpa;
        gpaCount++;
        if (gpa > 0 && letter != 'F') {
          passCount++;
        }
      }
      final avgGpa = gpaCount > 0 ? gpaSum / gpaCount : 0.0;
      final passRate = gpaCount > 0 ? (passCount / gpaCount) * 100 : 0.0;

      final deptMetrics = departments.map((d) {
        final did = (d['id'] ?? '').toString();
        final t = deptTot[did] ?? 0;
        final p = deptPres[did] ?? 0;
        final pct = t > 0 ? '${((p / t) * 100).round()}%' : '--';
        return <String, String>{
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
        _cgpaLabel = '${avgGpa.toStringAsFixed(2)} Avg GPA';
        _passRateLabel =
            '${passRate.toStringAsFixed(1)}% Pass Rate (${grades.length} grades)';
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
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (_isLoading) ...[
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: AppSpacing.md),
            ],
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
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
                      fontWeight: FontWeight.w800,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _attendanceSubLabel,
                    style: TextStyle(fontSize: 12, color: colors.brand),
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
                      trailing: Text(
                        d['rate']!,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          color: colors.success,
                        ),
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
