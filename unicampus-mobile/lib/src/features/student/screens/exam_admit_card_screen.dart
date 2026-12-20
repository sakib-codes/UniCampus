import 'package:flutter/services.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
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
import '../../../widgets/common/uc_sub_app_bar.dart';
import '../../auth/controllers/auth_controller.dart';
import 'student_advising_screen.dart';
import 'student_payments_screen.dart';

class _AdmitCourseEntry {
  final String code;
  final String title;
  final double credits;
  final double? attendancePct;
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
    final pct = attendancePct;
    if (pct == null) return 'Pending';
    if (pct == pct.roundToDouble()) {
      return '${pct.toInt()}%';
    }
    return '${pct.toStringAsFixed(1)}%';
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

  @visibleForTesting
  static ({
    bool registrationConfirmed,
    bool minAttendanceMet,
    bool hasRecordedAttendance,
  }) evaluateEligibility({
    required List<Map<String, dynamic>> attendanceRows,
    required Map<String, dynamic>? approvedOrLatestSub,
    required String effectiveAdvisingMode,
    num? minAttendanceOverride,
    bool? registrationConfirmedOverride,
  }) {
    final registrationConfirmed = registrationConfirmedOverride ??
        (effectiveAdvisingMode == 'closed'
            ? true
            : (approvedOrLatestSub != null &&
                approvedOrLatestSub['status'] == 'approved'));

    if (minAttendanceOverride != null) {
      return (
        registrationConfirmed: registrationConfirmed,
        minAttendanceMet: minAttendanceOverride.toDouble() >= 75.0,
        hasRecordedAttendance: true,
      );
    }

    if (attendanceRows.isEmpty) {
      return (
        registrationConfirmed: registrationConfirmed,
        minAttendanceMet: false,
        hasRecordedAttendance: false,
      );
    }

    final presentAtt = attendanceRows.where((r) {
      final st = (r['status'] ?? 'present').toString().trim().toLowerCase();
      return st == 'present' || st == 'late' || st == 'excused';
    }).length;
    final pct = (presentAtt / attendanceRows.length) * 100.0;
    return (
      registrationConfirmed: registrationConfirmed,
      minAttendanceMet: pct >= 75.0,
      hasRecordedAttendance: true,
    );
  }

  @visibleForTesting
  static double? resolveCourseAttendancePct({
    required String courseCode,
    required Map<String, ({int total, int present})> perCourseStats,
    num? minAttendanceOverride,
  }) {
    if (minAttendanceOverride != null) {
      return minAttendanceOverride.toDouble();
    }
    final norm = AdvisingEngine.normalizeCourseCode(courseCode);
    final stats = perCourseStats[norm] ?? perCourseStats[courseCode];
    if (stats != null && stats.total > 0) {
      return (stats.present / stats.total) * 100.0;
    }
    return null;
  }

  @visibleForTesting
  static bool evaluateFinalAttendanceMet({
    required bool hasRecordedAttendance,
    required bool overallAttendanceMet,
    required List<double?> courseAttendancePcts,
    num? minAttendanceOverride,
  }) {
    if (minAttendanceOverride != null) {
      return minAttendanceOverride.toDouble() >= 75.0;
    }
    if (!hasRecordedAttendance) return false;
    final recordedCourses = courseAttendancePcts.whereType<double>().toList();
    if (recordedCourses.isEmpty) return overallAttendanceMet;
    return recordedCourses.every((pct) => pct >= 75.0);
  }

  @override
  State<ExamAdmitCardScreen> createState() => _ExamAdmitCardScreenState();
}

class _ExamAdmitCardScreenState extends State<ExamAdmitCardScreen> {
  bool _loading = false;
  String? _error;

  double _totalDue = 0.0;
  bool _registrationConfirmed = true;
  String _effectiveAdvisingMode = 'closed';
  String? _advisingSubmissionStatus;
  bool _hasRecordedAttendance = false;
  bool _overallAttendanceMet = false;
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
      final hasAttOverride = widget.minAttendanceOverride != null;
      setState(() {
        _totalDue = widget.totalDueOverride ?? 0.0;
        _registrationConfirmed = widget.registrationConfirmedOverride ?? false;
        _hasRecordedAttendance = hasAttOverride;
        _overallAttendanceMet =
            hasAttOverride && widget.minAttendanceOverride!.toDouble() >= 75.0;
        _courses = const [];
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
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchSemesters(),
      ]);
      await supabase.fetchSystemSettings().catchError((_) => null);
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
      final departments = results[7];
      final programs = results[8];
      final semesters = results[9];

      final semNameById = <String, String>{
        for (final s in semesters)
          if (s['id'] != null && s['name'] != null)
            s['id'].toString(): s['name'].toString(),
      };
      final targetSemId = (user.semesterId ?? '').trim();
      final targetSemName = (user.semesterName ??
              (targetSemId.isNotEmpty ? semNameById[targetSemId] : null) ??
              '')
          .trim()
          .toLowerCase();
      final termSubjects = subjectRows.where((s) {
        final sid = (s['semester_id'] ?? '').toString().trim();
        if (targetSemId.isNotEmpty && sid == targetSemId) return true;
        final sName =
            ((sid.isNotEmpty ? semNameById[sid] : null) ??
                    (s['semester_name'] ?? '').toString())
                .trim()
                .toLowerCase();
        if (targetSemName.isEmpty || sName.isEmpty) return false;
        if (sName == targetSemName) return true;
        final tTok = targetSemName.split(RegExp(r'\s+')).first;
        final sTok = sName.split(RegExp(r'\s+')).first;
        if (tTok == sTok && RegExp(r'\d').hasMatch(tTok)) return true;
        return sName.startsWith(targetSemName) ||
            targetSemName.startsWith(sName);
      }).toList();
      final activeSubjects = termSubjects.isNotEmpty ? termSubjects : subjectRows;

      final dept = departments.cast<Map<String, dynamic>?>().firstWhere(
            (d) =>
                d?['id']?.toString() == user.departmentId ||
                d?['code']?.toString() == user.departmentCode,
            orElse: () => null,
          );
      final program = AdvisingEngine.resolveStudentProgram(
        programs,
        userProgramId: user.programId,
        department: dept,
      );
      final effectiveState = AdvisingEngine.resolveEffectiveAdvisingState(
        program: program,
        department: dept,
        termSubjects: activeSubjects,
      );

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
        final st = (r['status'] ?? 'present').toString().trim().toLowerCase();
        final ok = st == 'present' || st == 'late' || st == 'excused';
        final prev = perCourseStats[cCode] ?? (total: 0, present: 0);
        perCourseStats[cCode] = (
          total: prev.total + 1,
          present: prev.present + (ok ? 1 : 0),
        );
      }

      double? attendanceForCourse(String code) =>
          ExamAdmitCardScreen.resolveCourseAttendancePct(
            courseCode: code,
            perCourseStats: perCourseStats,
            minAttendanceOverride: widget.minAttendanceOverride,
          );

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
          courseEntries.add(
            _AdmitCourseEntry(
              code: code,
              title: SchemaNormalizer.subjectTitle(
                subj ?? const {},
                fallback: code,
              ),
              credits: SchemaNormalizer.credit(subj, fallback: 3.0),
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
            SchemaNormalizer.subjectCode(r, normalize: false),
          );
          if (code.isEmpty || !seen.add(code)) continue;
          final subj = subjectRows.cast<Map<String, dynamic>?>().firstWhere(
                (s) =>
                    AdvisingEngine.normalizeCourseCode(
                      SchemaNormalizer.subjectCode(
                        s ?? const {},
                        normalize: false,
                      ),
                    ) ==
                    code,
                orElse: () => null,
              );
          courseEntries.add(
            _AdmitCourseEntry(
              code: code,
              title: SchemaNormalizer.subjectTitle(r, fallback: code),
              credits: SchemaNormalizer.credit(subj ?? r, fallback: 3.0),
              attendancePct: attendanceForCourse(code),
              examDate: 'Exam Routine TBA',
              room: (r['room'] ?? 'Main Exam Hall').toString(),
            ),
          );
        }
        if (effectiveState.effectiveMode == 'closed' || courseEntries.isEmpty) {
          for (final s in activeSubjects) {
            final code = AdvisingEngine.normalizeCourseCode(
              SchemaNormalizer.subjectCode(s, normalize: false),
            );
            if (code.isEmpty || !seen.add(code)) continue;
            courseEntries.add(
              _AdmitCourseEntry(
                code: code,
                title: SchemaNormalizer.subjectTitle(s, fallback: code),
                credits: SchemaNormalizer.credit(s, fallback: 3.0),
                attendancePct: attendanceForCourse(code),
                examDate: 'Exam Routine TBA',
                room: 'Main Exam Hall',
              ),
            );
          }
        }
      }

      final eligibility = ExamAdmitCardScreen.evaluateEligibility(
        attendanceRows: attendanceRows,
        approvedOrLatestSub: approvedSub,
        effectiveAdvisingMode: effectiveState.effectiveMode,
        minAttendanceOverride: widget.minAttendanceOverride,
        registrationConfirmedOverride: widget.registrationConfirmedOverride,
      );

      setState(() {
        _totalDue = due;
        _registrationConfirmed = eligibility.registrationConfirmed;
        _effectiveAdvisingMode = effectiveState.effectiveMode;
        _advisingSubmissionStatus = approvedSub?['status']?.toString();
        _hasRecordedAttendance = eligibility.hasRecordedAttendance;
        _overallAttendanceMet = eligibility.minAttendanceMet;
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
      ExamAdmitCardScreen.evaluateFinalAttendanceMet(
        hasRecordedAttendance: _hasRecordedAttendance,
        overallAttendanceMet: _overallAttendanceMet,
        courseAttendancePcts: _courses.map((c) => c.attendancePct).toList(),
        minAttendanceOverride: widget.minAttendanceOverride,
      );

  bool get _attendanceCleared => _minAttendanceMet && !_user.academicHold;

  bool get _isEligible =>
      _duesCleared && _attendanceCleared && _registrationConfirmed;

  String get _passCode {
    final raw = _user.campusId.replaceAll(RegExp(r'\s+'), '');
    final last4 = raw.length >= 4 ? raw.substring(raw.length - 4) : raw;
    return '${SupabaseService.instance.institutionShortName}-COE-$last4';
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
      appBar: UcSubAppBar(
        title: 'Exam Admit Card',
      ),
      body: SafeArea(
        child: _loading
            ? const UcLoadingIndicator()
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
                      // Unified Clearance Checklist Card
                      Text(
                        'Clearance Verification',
                        style: AppTypography.sectionHeader(context),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Container(
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                          border: Border.all(color: colors.line),
                        ),
                        child: Column(
                          children: [
                            _buildClearanceRow(
                              colors,
                              title: 'Course Registration',
                              subtitle: _registrationConfirmed
                                  ? (_effectiveAdvisingMode == 'closed'
                                      ? 'Auto-enrolled (Closed Credit curriculum)'
                                      : 'Course advising approved')
                                  : (_advisingSubmissionStatus == 'submitted'
                                      ? 'Submitted — awaiting faculty advisor review'
                                      : (_advisingSubmissionStatus ==
                                              'revision_requested'
                                          ? 'Revision requested by faculty advisor'
                                          : 'Course advising not submitted yet')),
                              cleared: _registrationConfirmed,
                              trailingAction: (!_registrationConfirmed &&
                                      _effectiveAdvisingMode != 'closed')
                                  ? UcButton(
                                      label: 'Advise',
                                      height: 36,
                                      variant: UcButtonVariant.outline,
                                      onPressed: () {
                                        Navigator.of(context)
                                            .push(
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    const StudentAdvisingScreen(),
                                              ),
                                            )
                                            .then((_) {
                                          if (mounted) _loadData();
                                        });
                                      },
                                    )
                                  : null,
                            ),
                            Divider(height: 1, thickness: 1, color: colors.line),
                            _buildClearanceRow(
                              colors,
                              title: 'Attendance Threshold (>= 75%)',
                              subtitle: _attendanceCleared
                                  ? 'All enrolled courses meet 75% attendance requirement'
                                  : (user.academicHold
                                      ? 'Blocked by Academic Hold'
                                      : (!_hasRecordedAttendance
                                          ? 'No attendance sessions recorded yet'
                                          : 'One or more courses below 75% attendance')),
                              cleared: _attendanceCleared,
                            ),
                            Divider(height: 1, thickness: 1, color: colors.line),
                            _buildClearanceRow(
                              colors,
                              title: 'Tuition & Dues Clearance',
                              subtitle: _duesCleared
                                  ? 'All semester invoices cleared (BDT 0 due)'
                                  : 'BDT ${_totalDue.toStringAsFixed(0)} outstanding due',
                              cleared: _duesCleared,
                              trailingAction: !_duesCleared
                                  ? UcButton(
                                      label: 'Pay',
                                      height: 36,
                                      variant: UcButtonVariant.primary,
                                      onPressed: _openPayments,
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Admit Card Pass
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                          border: Border.all(color: colors.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        user.name,
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.2,
                                          color: colors.fg,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$_passCode · ${user.campusId}',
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
                                  label: _isEligible
                                      ? 'CLEARED FOR EXAMS'
                                      : 'PROVISIONAL • BLOCKED',
                                  variant: _isEligible
                                      ? UcBadgeVariant.success
                                      : UcBadgeVariant.danger,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${user.department} · ${user.semesterName ?? 'Current Semester'} · ${user.sectionName ?? 'Section A'}',
                              style: AppTypography.metadata(context),
                            ),
                            const SizedBox(height: AppSpacing.lg),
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
                              icon: const Icon(Icons.copy_outlined, size: 17),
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
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(AppRadius.lg),
                              border: Border.all(color: colors.line),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.title,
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
                                        '${c.code} · ${c.examDate} · ${c.room}',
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
                                  label: c.attendancePct == null
                                      ? 'Pending Attendance'
                                      : '${c.formattedAttendancePct} Attendance',
                                  variant: (c.attendancePct ?? 0) >= 75.0
                                      ? UcBadgeVariant.success
                                      : (c.attendancePct == null
                                          ? UcBadgeVariant.warning
                                          : UcBadgeVariant.danger),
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

  Widget _buildClearanceRow(
    AppColors colors, {
    required String title,
    required String subtitle,
    required bool cleared,
    Widget? trailingAction,
  }) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: cleared ? colors.successSoft : colors.dangerSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(
              cleared ? Icons.check_rounded : Icons.priority_high_rounded,
              size: 18,
              color: cleared ? colors.success : colors.danger,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (trailingAction != null)
            trailingAction
          else
            UcBadge(
              label: cleared ? 'Cleared' : 'Blocked',
              variant: cleared ? UcBadgeVariant.success : UcBadgeVariant.danger,
            ),
        ],
      ),
    );
  }
}
