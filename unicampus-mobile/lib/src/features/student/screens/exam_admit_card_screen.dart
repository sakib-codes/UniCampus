import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';
import 'student_payments_screen.dart';

class _AdmitCourseEntry {
  final String code;
  final String title;
  final double credits;
  final double attendancePct;
  final String examDate;
  final String room;

  const _AdmitCourseEntry({
    required this.code,
    required this.title,
    required this.credits,
    required this.attendancePct,
    required this.examDate,
    required this.room,
  });

  String get formattedAttendancePct {
    if (attendancePct == attendancePct.roundToDouble()) {
      return '${attendancePct.toInt()}%';
    }
    return '${attendancePct.toStringAsFixed(1)}%';
  }
}

class ExamAdmitCardScreen extends StatefulWidget {
  final UserProfile? userOverride;
  final double? totalDueOverride;
  final num? minAttendanceOverride;
  final bool? registrationConfirmedOverride;

  const ExamAdmitCardScreen({
    super.key,
    this.userOverride,
    this.totalDueOverride,
    this.minAttendanceOverride,
    this.registrationConfirmedOverride,
  });

  @override
  State<ExamAdmitCardScreen> createState() => _ExamAdmitCardScreenState();
}

class _ExamAdmitCardScreenState extends State<ExamAdmitCardScreen> {
  bool _loading = false;
  String? _error;

  double _totalDue = 0.0;
  bool _registrationConfirmed = true;
  List<_AdmitCourseEntry> _courses = const [];

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant ExamAdmitCardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride ||
        widget.totalDueOverride != oldWidget.totalDueOverride ||
        widget.minAttendanceOverride != oldWidget.minAttendanceOverride ||
        widget.registrationConfirmedOverride !=
            oldWidget.registrationConfirmedOverride) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final supabase = SupabaseService.instance;
    final user = _user;

    if (!supabase.isLiveMode) {
      final demoInvoices = StudentPaymentRecord.reconcileInvoices(
        MockData.studentInvoices,
        MockData.studentPayments,
      );
      final demoDue = widget.totalDueOverride ??
          demoInvoices.fold<double>(0.0, (s, i) => s + i.dueAmount);
      final attPct = widget.minAttendanceOverride?.toDouble() ?? 94.0;

      setState(() {
        _totalDue = demoDue;
        _registrationConfirmed = widget.registrationConfirmedOverride ?? true;
        _courses = [
          _AdmitCourseEntry(
            code: 'CSE-3101',
            title: 'Distributed Systems',
            credits: 3.0,
            attendancePct: attPct,
            examDate: 'Dec 10, 2026 • 10:00 AM',
            room: 'Hall 502',
          ),
          _AdmitCourseEntry(
            code: 'CSE-3103',
            title: 'Compiler Design & Automata',
            credits: 3.0,
            attendancePct: attPct >= 75.0 ? 92.0 : attPct,
            examDate: 'Dec 13, 2026 • 10:00 AM',
            room: 'Hall 604',
          ),
          _AdmitCourseEntry(
            code: 'CSE-3105',
            title: 'Computer Networks',
            credits: 3.0,
            attendancePct: attPct >= 75.0 ? 88.0 : attPct,
            examDate: 'Dec 16, 2026 • 02:00 PM',
            room: 'Hall 401',
          ),
        ];
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final uid = supabase.currentUser?.id ?? user.id;
      final results = await Future.wait([
        supabase.fetchStudentInvoices(studentProfileId: uid),
        supabase.fetchPayments(userId: uid),
        supabase.fetchAttendanceRecords(studentProfileId: uid),
        supabase.fetchAdvisingSubmissions(studentProfileId: uid),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.fetchClassRoutines(
          departmentName: user.department,
          semesterName: user.semesterName,
        ),
        supabase.fetchAttendanceSessions(),
      ]);
      if (!mounted) return;

      final invoices = results[0].map(StudentInvoiceItem.fromSupabase).toList();
      final payments = results[1]
          .where((r) =>
              r['type'] == null ||
              r['type'] == 'student_fee' ||
              r['type'] == 'late_fine')
          .map(StudentPaymentRecord.fromSupabase)
          .toList();
      final reconciled = StudentPaymentRecord.reconcileInvoices(
        invoices,
        payments,
        fallbackSemester: user.semesterName ?? 'Current Semester',
      );
      final due = widget.totalDueOverride ??
          reconciled.fold<double>(0.0, (s, i) => s + i.dueAmount);

      final attendanceRows = results[2];
      final advisingRows = results[3];
      final subjectRows = results[4];
      final routineRows = results[5];
      final sessionRows = results[6];

      final approvedSub = advisingRows.cast<Map<String, dynamic>?>().firstWhere(
            (r) => r?['status'] == 'approved',
            orElse: () => advisingRows.isNotEmpty ? advisingRows.first : null,
          );

      final sessionCourseById = <String, String>{};
      for (final s in sessionRows) {
        final sid = s['id']?.toString();
        final cCode = AdvisingEngine.normalizeCourseCode(
          (s['course_code'] ?? '').toString(),
        );
        if (sid != null && sid.isNotEmpty && cCode.isNotEmpty) {
          sessionCourseById[sid] = cCode;
        }
      }

      final perCourseStats = <String, ({int total, int present})>{};
      for (final r in attendanceRows) {
        final sid = r['session_id']?.toString();
        final cCode = sid != null ? sessionCourseById[sid] : null;
        if (cCode == null || cCode.isEmpty) continue;
        final st = (r['status'] ?? 'present').toString().toLowerCase();
        final ok = st == 'present' || st == 'late';
        final prev = perCourseStats[cCode] ?? (total: 0, present: 0);
        perCourseStats[cCode] = (
          total: prev.total + 1,
          present: prev.present + (ok ? 1 : 0),
        );
      }

      final totalAtt = attendanceRows.length;
      final presentAtt = attendanceRows.where((r) {
        final st = (r['status'] ?? 'present').toString().toLowerCase();
        return st == 'present' || st == 'late';
      }).length;
      final globalAttPct = widget.minAttendanceOverride?.toDouble() ??
          (totalAtt > 0 ? (presentAtt / totalAtt) * 100.0 : 100.0);

      double attendanceForCourse(String code) {
        if (widget.minAttendanceOverride != null) {
          return widget.minAttendanceOverride!.toDouble();
        }
        final stats = perCourseStats[code];
        if (stats != null && stats.total > 0) {
          return (stats.present / stats.total) * 100.0;
        }
        return globalAttPct;
      }

      final courseEntries = <_AdmitCourseEntry>[];
      final selectedCourses = approvedSub?['selected_courses'];
      if (selectedCourses is List && selectedCourses.isNotEmpty) {
        for (final item in selectedCourses) {
          if (item is! Map) continue;
          final code = AdvisingEngine.normalizeCourseCode(
            (item['courseCode'] ?? item['course_code'] ?? '').toString(),
          );
          if (code.isEmpty) continue;
          final subj = subjectRows.cast<Map<String, dynamic>?>().firstWhere(
                (s) =>
                    AdvisingEngine.normalizeCourseCode(
                      (s?['code'] ?? '').toString(),
                    ) ==
                    code,
                orElse: () => null,
              );
          final routine = routineRows.cast<Map<String, dynamic>?>().firstWhere(
                (r) =>
                    AdvisingEngine.normalizeCourseCode(
                      (r?['subject_code'] ?? r?['course_code'] ?? '')
                          .toString(),
                    ) ==
                    code,
                orElse: () => null,
              );
          final crRaw = subj?['credit'] ?? subj?['credits'];
          courseEntries.add(
            _AdmitCourseEntry(
              code: code,
              title: (subj?['title'] ?? subj?['name'] ?? code).toString(),
              credits: crRaw is num
                  ? crRaw.toDouble()
                  : double.tryParse(crRaw?.toString() ?? '') ?? 3.0,
              attendancePct: attendanceForCourse(code),
              examDate: 'Exam Routine TBA',
              room: (routine?['room'] ?? 'Main Exam Hall').toString(),
            ),
          );
        }
      } else {
        final seen = <String>{};
        for (final r in routineRows) {
          final code = AdvisingEngine.normalizeCourseCode(
            (r['subject_code'] ?? r['course_code'] ?? '').toString(),
          );
          if (code.isEmpty || !seen.add(code)) continue;
          courseEntries.add(
            _AdmitCourseEntry(
              code: code,
              title: (r['subject_title'] ?? r['course_title'] ?? code)
                  .toString(),
              credits: 3.0,
              attendancePct: attendanceForCourse(code),
              examDate: 'Exam Routine TBA',
              room: (r['room'] ?? 'Main Exam Hall').toString(),
            ),
          );
        }
      }

      setState(() {
        _totalDue = due;
        _registrationConfirmed = widget.registrationConfirmedOverride ??
            (approvedSub == null || approvedSub['status'] == 'approved');
        _courses = courseEntries;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Unable to verify admit card eligibility: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  bool get _duesCleared => _totalDue <= 0 && !_user.financialHold;

  bool get _minAttendanceMet =>
      _courses.isEmpty || _courses.every((c) => c.attendancePct >= 75.0);

  bool get _attendanceCleared => _minAttendanceMet && !_user.academicHold;

  bool get _isEligible =>
      _duesCleared && _attendanceCleared && _registrationConfirmed;

  String get _passCode {
    final raw = _user.campusId.replaceAll(RegExp(r'\s+'), '');
    final last4 = raw.length >= 4 ? raw.substring(raw.length - 4) : raw;
    return 'DCC-COE-$last4';
  }

  String get _qrPayload =>
      'UNICAMPUS:ADMIT:${_user.campusId}:$_passCode:${_isEligible ? 'CLEARED' : 'PROVISIONAL'}';

  Future<void> _copyPassSummary() async {
    final summary =
        'PASS: $_passCode | ${_user.name} (${_user.campusId}) | Status: ${_isEligible ? 'CLEARED' : 'PROVISIONAL (BLOCKED)'} | Dues: BDT ${_totalDue.toStringAsFixed(0)}';
    await Clipboard.setData(ClipboardData(text: summary));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Exam pass summary copied to clipboard.')),
    );
  }

  void _openPayments() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StudentPaymentsScreen(userOverride: widget.userOverride),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final user = _user;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Exam Admit Card'),
        actions: [
          IconButton(
            tooltip: 'Refresh eligibility',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_error != null) ...[
                        UcCard(
                          backgroundColor: colors.dangerSoft,
                          borderColor: colors.danger,
                          child: Text(
                            _error!,
                            style: TextStyle(fontSize: 12, color: colors.danger),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      // Eligibility Verification Cards
                      Text(
                        'Clearance Verification',
                        style: AppTypography.sectionHeader(context),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      _buildClearanceCard(
                        colors,
                        title: 'Course Registration',
                        subtitle: _registrationConfirmed
                            ? 'Semester courses verified for examination'
                            : 'Advising approval pending',
                        cleared: _registrationConfirmed,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      _buildClearanceCard(
                        colors,
                        title: 'Attendance Threshold (>= 75%)',
                        subtitle: _attendanceCleared
                            ? 'All enrolled courses meet 75% attendance requirement'
                            : (user.academicHold
                                ? 'Blocked by Academic Hold'
                                : 'One or more courses below 75% attendance'),
                        cleared: _attendanceCleared,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      _buildClearanceCard(
                        colors,
                        title: 'Tuition & Dues Clearance',
                        subtitle: _duesCleared
                            ? 'All semester invoices cleared (BDT 0 due)'
                            : 'Blocked: BDT ${_totalDue.toStringAsFixed(0)} outstanding due',
                        cleared: _duesCleared,
                        trailingAction: !_duesCleared
                            ? UcButton(
                                label: 'Pay Dues',
                                height: 44,
                                variant: UcButtonVariant.danger,
                                onPressed: _openPayments,
                              )
                            : null,
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Admit Card Pass
                      UcCard(
                        borderRadius: AppRadius.xl,
                        borderColor: _isEligible ? colors.success : colors.danger,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                UcBadge(
                                  label: 'PASS: $_passCode',
                                  variant: UcBadgeVariant.brand,
                                ),
                                UcBadge(
                                  label: _isEligible
                                      ? 'CLEARED FOR EXAMS'
                                      : 'PROVISIONAL • BLOCKED',
                                  variant: _isEligible
                                      ? UcBadgeVariant.success
                                      : UcBadgeVariant.danger,
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              user.name,
                              style: AppTypography.screenTitle(context),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'ID: ${user.campusId} • ${user.department}',
                              style: AppTypography.metadata(context),
                            ),
                            Text(
                              '${user.semesterName ?? 'Current Semester'} • ${user.sectionName ?? 'Section A'}',
                              style: AppTypography.metadata(context),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Center(
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: AppRadius.roundedMd,
                                  border: Border.all(color: colors.line),
                                ),
                                child: QrImageView(
                                  data: _qrPayload,
                                  version: QrVersions.auto,
                                  size: 132,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Center(
                              child: Text(
                                _isEligible
                                    ? 'Scan at Exam Hall Entrance'
                                    : 'Clear blocked requirements to finalize admit pass',
                                textAlign: TextAlign.center,
                                style: AppTypography.metadata(context),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            UcButton(
                              label: 'Copy Pass Summary',
                              width: double.infinity,
                              height: 44,
                              variant: UcButtonVariant.secondary,
                              icon: const Icon(Icons.copy_outlined, size: 18),
                              onPressed: _copyPassSummary,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Course Exam Schedule
                      Text(
                        'Registered Exam Courses',
                        style: AppTypography.sectionHeader(context),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (_courses.isEmpty)
                        const UcEmptyState.card(
                          icon: Icons.assignment_outlined,
                          title:
                              'No registered exam courses found for this term yet.',
                          subtitle:
                              'Approved courses for this term will list here.',
                        )
                      else
                        for (final c in _courses) ...[
                          UcCard(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.xs,
                                  children: [
                                    Text(
                                      c.code,
                                      style: AppTypography.monospace(
                                        context,
                                        color: colors.brand,
                                      ),
                                    ),
                                    UcBadge(
                                      label:
                                          '${c.formattedAttendancePct} Attendance',
                                      variant: c.attendancePct >= 75.0
                                          ? UcBadgeVariant.success
                                          : UcBadgeVariant.danger,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  c.title,
                                  style: AppTypography.cardTitle(context),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${c.examDate} • ${c.room}',
                                  style: AppTypography.metadata(context),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildClearanceCard(
    AppColors colors, {
    required String title,
    required String subtitle,
    required bool cleared,
    Widget? trailingAction,
  }) {
    return UcCard(
      backgroundColor: cleared ? colors.surface : colors.dangerSoft,
      borderColor: cleared ? colors.line : colors.danger,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                cleared ? Icons.verified_outlined : Icons.gpp_bad_outlined,
                color: cleared ? colors.success : colors.danger,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(title, style: AppTypography.cardTitle(context)),
              ),
              const SizedBox(width: AppSpacing.sm),
              UcBadge(
                label: cleared ? 'CLEARED' : 'BLOCKED',
                variant:
                    cleared ? UcBadgeVariant.success : UcBadgeVariant.danger,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: AppTypography.metadata(context)),
          if (trailingAction != null) ...[
            const SizedBox(height: AppSpacing.sm),
            trailingAction,
          ],
        ],
      ),
    );
  }
}
