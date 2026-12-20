import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_sub_app_bar.dart';
import '../../../widgets/common/uc_viewfinder_scanner.dart';
import '../../auth/controllers/auth_controller.dart';

/// Shared helper to resolve the exact active `attendance_sessions` row ID
/// for a scanned QR token or entered 6-digit PIN across all live sessions.
class AttendanceCheckInHelper {
  /// Matches a QR token (`UNICAMPUS:<CODE>:<SEC>:...` or JSON/raw token) or
  /// 6-digit PIN against live `attendance_sessions` rows.
  static Map<String, dynamic>? matchLiveSessionForCheckIn({
    required List<Map<String, dynamic>> liveSessions,
    String? token,
    String? pin,
  }) {
    final cleanPin = (pin ?? '').trim();
    final cleanToken = token != null
        ? UcViewfinderScanner.extractAttendanceToken(token)
        : '';

    final activeOnly =
        liveSessions.where((s) => s['is_live'] == true).toList();
    if (activeOnly.isEmpty) return null;

    if (cleanPin.isNotEmpty) {
      for (final s in activeOnly) {
        if ((s['current_pin'] ?? '').toString().trim() == cleanPin) {
          return s;
        }
      }
    }

    if (cleanToken.isNotEmpty) {
      for (final s in activeOnly) {
        if ((s['current_token'] ?? '').toString().trim() == cleanToken) {
          return s;
        }
        final valid = s['valid_tokens'];
        if (valid is List &&
            valid.any((e) => e.toString().trim() == cleanToken)) {
          return s;
        }
      }

      // Fallback: parse `UNICAMPUS:<COURSE>:<SECTION>:...`
      if (cleanToken.startsWith('UNICAMPUS:')) {
        final parts = cleanToken.split(':');
        if (parts.length >= 3) {
          final targetCourse = AdvisingEngine.normalizeCourseCode(parts[1]);
          final targetSec = AdvisingEngine.deriveSectionSlug(parts[2]);
          for (final s in activeOnly) {
            final sCourse = AdvisingEngine.normalizeCourseCode(
              (s['course_code'] ?? '').toString(),
            );
            final sSec = AdvisingEngine.deriveSectionSlug(
              (s['section'] ?? '').toString(),
            );
            if (sCourse == targetCourse &&
                (targetSec.isEmpty || sSec.isEmpty || sSec == targetSec)) {
              return s;
            }
          }
          for (final s in activeOnly) {
            final sCourse = AdvisingEngine.normalizeCourseCode(
              (s['course_code'] ?? '').toString(),
            );
            if (sCourse == targetCourse) return s;
          }
        }
      }
    }

    return null;
  }

  /// Validates whether a student is eligible to check in to a live attendance session.
  /// Returns `null` when allowed, or a user-facing error message when rejected.
  @visibleForTesting
  static String? validateStudentSessionEligibility({
    required Map<String, dynamic> session,
    required UserProfile student,
    List<Map<String, dynamic>> subjects = const [],
    List<Map<String, dynamic>> advisingSubmissions = const [],
    DateTime? now,
  }) {
    if (session['is_live'] != true) {
      return 'This attendance session is no longer live.';
    }

    final rawExpires = session['expires_at'];
    final expiresAtMs = rawExpires is int
        ? rawExpires
        : int.tryParse(rawExpires?.toString() ?? '') ?? 0;
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    if (expiresAtMs > 0 && expiresAtMs + 30000 < nowMs) {
      return 'This attendance QR session has ended or expired.';
    }

    if (student.role != UserRole.student) {
      return null;
    }

    final courseCodeNorm = AdvisingEngine.normalizeCourseCode(
      (session['course_code'] ?? '').toString(),
    );
    if (courseCodeNorm.isEmpty) {
      return 'Invalid course code on attendance session.';
    }

    final studentPid = student.id.trim();
    final studentSid = (student.studentId ?? student.campusId).trim().toLowerCase();

    // (a) Advising submission containing the course code
    for (final sub in advisingSubmissions) {
      final status = (sub['status'] ?? '').toString().trim().toLowerCase();
      if (status != 'submitted' && status != 'approved') continue;
      final subPid = (sub['student_profile_id'] ?? '').toString().trim();
      final subSid = (sub['student_id'] ?? '').toString().trim().toLowerCase();
      final matchesStudent =
          (studentPid.isNotEmpty && subPid == studentPid) ||
          (studentSid.isNotEmpty && subSid == studentSid);
      if (!matchesStudent) continue;

      final selected = sub['selected_courses'];
      if (selected is List) {
        for (final item in selected) {
          String code = '';
          if (item is String) {
            code = item;
          } else if (item is Map) {
            code = (item['code'] ?? item['course_code'] ?? '').toString();
          }
          if (AdvisingEngine.normalizeCourseCode(code) == courseCodeNorm) {
            return null;
          }
        }
      }
    }

    // Defer to server RPC when local subjects catalog is unavailable (offline cold start)
    if (subjects.isEmpty) {
      return null;
    }

    final sessionDeptId = (session['department_id'] ?? '').toString().trim();
    Map<String, dynamic>? matchedSubject;
    for (final subj in subjects) {
      final subjCode = AdvisingEngine.normalizeCourseCode(
        (subj['code'] ?? subj['subject_code'] ?? '').toString(),
      );
      if (subjCode != courseCodeNorm) continue;
      final subjDeptId = (subj['department_id'] ?? '').toString().trim();
      if (sessionDeptId.isNotEmpty &&
          subjDeptId.isNotEmpty &&
          subjDeptId != sessionDeptId) {
        continue;
      }
      matchedSubject = subj;
      break;
    }

    if (matchedSubject == null) {
      return 'You are not enrolled in this subject or section.';
    }

    final subjDeptId = (matchedSubject['department_id'] ?? '').toString().trim();
    final subjSemId = (matchedSubject['semester_id'] ?? '').toString().trim();
    final studentDeptId = (student.departmentId ?? '').trim();
    final studentSemId = (student.semesterId ?? '').trim();
    final sameDept =
        studentDeptId.isNotEmpty &&
        subjDeptId.isNotEmpty &&
        studentDeptId == subjDeptId;
    final sameSemester =
        subjSemId.isEmpty || studentSemId.isEmpty || subjSemId == studentSemId;

    final sessionSec = AdvisingEngine.deriveSectionSlug(
      (session['section'] ?? '').toString(),
    );
    final studentSec = AdvisingEngine.deriveSectionSlug(
      (student.sectionName ?? '').toString(),
    );
    final sameSection =
        sessionSec.isEmpty ||
        sessionSec == 'all' ||
        sessionSec == 'gen' ||
        sessionSec == 'general' ||
        sessionSec == 'combined' ||
        studentSec.isEmpty ||
        studentSec == sessionSec;

    if (sameDept && sameSemester && sameSection) {
      return null;
    }

    return 'You are not enrolled in this subject or section.';
  }

  /// Opens the QR scanner modal and submits attendance via auto-resolved session.
  static Future<bool> openQrScannerAndSubmit({
    required BuildContext context,
    String? preferredSessionId,
    String? preferredCourseCode,
    String? preferredCourseTitle,
    String? preferredInstructor,
    String? preferredRoom,
    Future<void> Function()? onSuccess,
  }) async {
    AppHaptics.selection();
    String? scannedPayload;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Scaffold(
        backgroundColor: Colors.transparent,
        body: UcViewfinderScanner(
          title: 'Scan Attendance QR',
          subtitle: 'Point your camera at the instructor\'s live QR code',
          onClose: () => Navigator.pop(ctx),
          onScanned: (payload) {
            scannedPayload = UcViewfinderScanner.extractAttendanceToken(payload);
            Navigator.pop(ctx);
          },
        ),
      ),
    );
    if (scannedPayload == null || scannedPayload!.isEmpty || !context.mounted) {
      return false;
    }
    return submitCheckInAuto(
      context: context,
      token: scannedPayload,
      preferredSessionId: preferredSessionId,
      preferredCourseCode: preferredCourseCode,
      preferredCourseTitle: preferredCourseTitle,
      preferredInstructor: preferredInstructor,
      preferredRoom: preferredRoom,
      onSuccess: onSuccess,
    );
  }

  /// Opens a clean 6-digit PIN entry bottom sheet and submits attendance.
  static Future<bool> openPinSheetAndSubmit({
    required BuildContext context,
    String? preferredSessionId,
    String? preferredCourseCode,
    String? preferredCourseTitle,
    String? preferredInstructor,
    String? preferredRoom,
    Future<void> Function()? onSuccess,
  }) async {
    final colors = context.appColors;
    String? enteredPin;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) => _PinEntryBottomSheet(
        colors: colors,
        courseCode: preferredCourseCode ?? '',
        instructor: preferredInstructor ?? '',
        onSubmit: (pin) {
          enteredPin = pin;
          Navigator.pop(ctx);
        },
      ),
    );
    if (enteredPin == null || enteredPin!.length != 6 || !context.mounted) {
      return false;
    }
    return submitCheckInAuto(
      context: context,
      pin: enteredPin,
      preferredSessionId: preferredSessionId,
      preferredCourseCode: preferredCourseCode,
      preferredCourseTitle: preferredCourseTitle,
      preferredInstructor: preferredInstructor,
      preferredRoom: preferredRoom,
      onSuccess: onSuccess,
    );
  }

  /// Resolves the live session by token/PIN and invokes `submit_attendance_checkin`.
  static Future<bool> submitCheckInAuto({
    required BuildContext context,
    String? token,
    String? pin,
    String? preferredSessionId,
    String? preferredCourseCode,
    String? preferredCourseTitle,
    String? preferredInstructor,
    String? preferredRoom,
    Future<void> Function()? onSuccess,
  }) async {
    final supabase = SupabaseService.instance;
    final colors = context.appColors;

    if (!supabase.isLiveMode || supabase.client == null) {
      if (context.mounted) {
        await _showConfirmedSheet(
          context,
          colors,
          token ?? pin ?? 'QR',
          courseDisplay: (preferredCourseCode ?? '').isNotEmpty
              ? '$preferredCourseTitle ($preferredCourseCode)'
              : (preferredCourseTitle ?? 'Demo Session'),
          instructorDisplay: preferredInstructor ?? 'Faculty Instructor',
          timeRoomDisplay: preferredRoom ?? 'Campus Room',
        );
      }
      if (onSuccess != null) await onSuccess();
      return true;
    }

    try {
      String resolvedSessionId = (preferredSessionId ?? '').trim();
      Map<String, dynamic>? matchedSession;

      final liveSessions = await supabase.fetchAttendanceSessions(
        activeOnly: true,
      );
      matchedSession = matchLiveSessionForCheckIn(
        liveSessions: liveSessions,
        token: token,
        pin: pin,
      );
      if (matchedSession != null) {
        resolvedSessionId = (matchedSession['id'] ?? '').toString().trim();
        final student = AuthController.instance.user;
        List<Map<String, dynamic>> subjList = const [];
        List<Map<String, dynamic>> advList = const [];
        try {
          subjList = await supabase.fetchSubjects();
        } catch (_) {}
        try {
          advList = await supabase.fetchAdvisingSubmissions(
            departmentCode: student.departmentCode,
          );
        } catch (_) {}
        final eligibilityErr = validateStudentSessionEligibility(
          session: matchedSession,
          student: student,
          subjects: subjList,
          advisingSubmissions: advList,
        );
        if (eligibilityErr != null) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(eligibilityErr)),
            );
          }
          return false;
        }
      } else if (resolvedSessionId.isEmpty && liveSessions.isNotEmpty) {
        resolvedSessionId = (liveSessions.first['id'] ?? '').toString().trim();
      }

      if (resolvedSessionId.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No matching live attendance session found. Verify the QR or PIN and try again.',
              ),
            ),
          );
        }
        return false;
      }

      final res = await supabase.submitAttendanceCheckIn(
        sessionId: resolvedSessionId,
        token: token,
        pin: pin,
      );

      if (!context.mounted) return false;
      if (res['success'] != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (res['error'] ??
                      'Invalid or expired code. Ask your instructor for the latest QR/PIN.')
                  .toString(),
            ),
          ),
        );
        return false;
      }

      supabase.invalidateReadCache();
      if (onSuccess != null) await onSuccess();
      if (!context.mounted) return true;

      final displayCode =
          (res['course_code'] ?? matchedSession?['course_code'] ?? preferredCourseCode ?? '')
              .toString();
      final displayTitle =
          (matchedSession?['course_title'] ?? preferredCourseTitle ?? 'Class Session')
              .toString();
      final displayInstructor =
          (matchedSession?['instructor_name'] ?? preferredInstructor ?? 'Faculty')
              .toString();
      final displayRoom =
          (matchedSession?['room'] ?? preferredRoom ?? 'Classroom').toString();
      final checkInTime = (res['check_in_time'] ?? 'Verified').toString();

      await _showConfirmedSheet(
        context,
        colors,
        token ?? pin ?? (res['method'] ?? 'QR').toString(),
        courseDisplay:
            displayCode.isNotEmpty ? '$displayCode • $displayTitle' : displayTitle,
        instructorDisplay: displayInstructor,
        timeRoomDisplay: '$checkInTime • $displayRoom',
      );
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Check-in failed: $e')),
        );
      }
      return false;
    }
  }

  static Future<void> _showConfirmedSheet(
    BuildContext context,
    AppColors colors,
    String payload, {
    required String courseDisplay,
    required String instructorDisplay,
    required String timeRoomDisplay,
  }) async {
    AppHaptics.success();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: colors.successSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 38,
                  color: colors.success,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Attendance Confirmed',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Your attendance has been saved and synced to your profile, routine, and instructor roll-call.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.lg),
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  children: [
                    _detailRow('Course', courseDisplay, colors),
                    const SizedBox(height: 10),
                    _detailRow('Instructor', instructorDisplay, colors),
                    const SizedBox(height: 10),
                    _detailRow('Time & Room', timeRoomDisplay, colors),
                    const SizedBox(height: 10),
                    _detailRow('Reference', payload, colors, isMono: true),
                    const SizedBox(height: 10),
                    _detailRow('Status', 'PRESENT (Verified)', colors,
                        isHighlight: true),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              UcButton(
                label: 'Done',
                width: double.infinity,
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _detailRow(
    String label,
    String value,
    AppColors colors, {
    bool isMono = false,
    bool isHighlight = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: colors.fgMuted)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: isMono ? 'monospace' : null,
              fontSize: 12,
              fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w600,
              color: isHighlight ? colors.success : colors.fg,
            ),
          ),
        ),
      ],
    );
  }
}

class _PinEntryBottomSheet extends StatefulWidget {
  final AppColors colors;
  final String courseCode;
  final String instructor;
  final ValueChanged<String> onSubmit;

  const _PinEntryBottomSheet({
    required this.colors,
    required this.courseCode,
    required this.instructor,
    required this.onSubmit,
  });

  @override
  State<_PinEntryBottomSheet> createState() => _PinEntryBottomSheetState();
}

class _PinEntryBottomSheetState extends State<_PinEntryBottomSheet> {
  final TextEditingController _pinCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final pin = _pinCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _error = 'Enter the exact 6-digit numeric PIN shown in class.');
      return;
    }
    widget.onSubmit(pin);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter 6-Digit Attendance PIN',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.courseCode.isNotEmpty
                    ? 'Enter the live PIN displayed for ${widget.courseCode}${widget.instructor.isNotEmpty ? ' by ${widget.instructor}' : ''}.'
                    : 'Enter the live 6-digit PIN displayed beneath the faculty QR code.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                autofocus: true,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 8,
                  color: colors.fg,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: '000000',
                  errorText: _error,
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: colors.line),
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Verify Attendance',
                width: double.infinity,
                icon: const Icon(Icons.verified_outlined, size: 18),
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dedicated Student Attendance Screen:
/// Live QR/PIN Check-In, KPI overview, course breakdown, history, and
/// Attendance Correction Requests synced via `public.student_inquiries`.
class StudentAttendanceScreen extends StatefulWidget {
  final bool embedded;
  final String? initialCourseCode;
  final String? initialCorrectionDate;

  const StudentAttendanceScreen({
    super.key,
    this.embedded = false,
    this.initialCourseCode,
    this.initialCorrectionDate,
  });

  /// Convenience alias for tests referencing `StudentAttendanceScreen`.
  @visibleForTesting
  static Map<String, dynamic>? matchLiveSessionForCheckIn({
    required List<Map<String, dynamic>> liveSessions,
    String? token,
    String? pin,
  }) =>
      AttendanceCheckInHelper.matchLiveSessionForCheckIn(
        liveSessions: liveSessions,
        token: token,
        pin: pin,
      );

  @override
  State<StudentAttendanceScreen> createState() =>
      _StudentAttendanceScreenState();
}

class _StudentAttendanceScreenState extends State<StudentAttendanceScreen> {
  bool _isLoading = false;
  List<Map<String, dynamic>> _liveSessions = const [];
  List<Map<String, dynamic>> _records = const [];
  List<Map<String, dynamic>> _corrections = const [];
  List<RoutineSlot> _routines = const [];
  String _selectedSessionId = '';
  StreamSubscription<List<Map<String, dynamic>>>? _sessionsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _inquiriesSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _initLiveData();
    }
    if ((widget.initialCourseCode ?? '').trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openCorrectionForm(
          courseCode: widget.initialCourseCode,
          dateStr: widget.initialCorrectionDate,
        );
      });
    }
  }

  @override
  void dispose() {
    _sessionsSub?.cancel();
    _inquiriesSub?.cancel();
    super.dispose();
  }

  Future<void> _initLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    _sessionsSub?.cancel();
    _sessionsSub = supabase.streamAttendanceSessions().listen((rows) {
      if (!mounted) return;
      final active = rows.where((r) => r['is_live'] == true).toList();
      setState(() {
        _liveSessions = active;
        if (active.isNotEmpty &&
            !active.any((s) => (s['id'] ?? '').toString() == _selectedSessionId)) {
          _selectedSessionId = (active.first['id'] ?? '').toString();
        }
      });
    }, onError: (_) {});

    if (SupabaseService.isValidUuid(uid)) {
      _inquiriesSub?.cancel();
      _inquiriesSub =
          supabase.streamStudentInquiries(studentProfileId: uid).listen((rows) {
        if (!mounted) return;
        setState(() {
          _corrections = _filterCorrections(rows);
        });
      }, onError: (_) {});
    }

    await _loadData();
  }

  List<Map<String, dynamic>> _filterCorrections(
    List<Map<String, dynamic>> rows,
  ) {
    return rows.where((r) {
      final subj = (r['subject'] ?? '').toString().toLowerCase();
      final type = (r['inquiry_type'] ?? '').toString().toLowerCase();
      return subj.contains('attendance correction') || type == 'medical';
    }).toList();
  }

  Future<void> _loadData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        supabase.fetchAttendanceSessions(activeOnly: true),
        supabase.fetchAttendanceRecords(studentProfileId: uid),
        supabase.fetchStudentInquiries(studentProfileId: uid),
        supabase.fetchClassRoutines(),
      ]);
      if (!mounted) return;
      final active = results[0].where((s) => s['is_live'] == true).toList();
      setState(() {
        _liveSessions = active;
        _records = results[1];
        _corrections = _filterCorrections(results[2]);
        _routines = results[3].map(RoutineSlot.fromSupabase).toList();
        if (active.isNotEmpty &&
            !active.any((s) => (s['id'] ?? '').toString() == _selectedSessionId)) {
          _selectedSessionId = (active.first['id'] ?? '').toString();
        }
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openCorrectionForm({
    String? courseCode,
    String? dateStr,
    String? teacherName,
  }) {
    final courseOptions = <String>{
      if ((courseCode ?? '').trim().isNotEmpty) courseCode!.trim().toUpperCase(),
      ..._records
          .map((r) => (r['course_code'] ?? '').toString().trim().toUpperCase())
          .where((c) => c.isNotEmpty),
      ..._routines
          .map((r) => r.courseCode.trim().toUpperCase())
          .where((c) => c.isNotEmpty),
    }.toList();

    pushFormScreen<void>(
      context,
      title: 'Request Attendance Correction',
      builder: (ctx) => _AttendanceCorrectionSheet(
        courseOptions: courseOptions,
        initialCourse: courseCode,
        initialDate: dateStr,
        initialTeacherName: teacherName,
        routines: _routines,
        onSubmitted: (localRow) async {
          if (SupabaseService.instance.isLiveMode) {
            await _loadData();
          } else {
            setState(() => _corrections = [localRow, ..._corrections]);
          }
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Attendance correction request submitted to faculty.'),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final total = _records.length;
    final present = _records
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'present')
        .length;
    final lateCount = _records
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'late')
        .length;
    final excused = _records
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'excused')
        .length;
    final absent = _records
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'absent')
        .length;
    final attended = present + lateCount + excused;
    final int? rate = total > 0 ? ((attended / total) * 100).round() : null;

    final byCourse = <String, ({String title, int attended, int total})>{};
    for (final r in _records) {
      final code = (r['course_code'] ?? 'COURSE').toString().trim().toUpperCase();
      final title = (r['course_title'] ?? code).toString();
      final st = (r['status'] ?? '').toString().toLowerCase();
      final isAtt = st == 'present' || st == 'late' || st == 'excused';
      final prev = byCourse[code];
      byCourse[code] = (
        title: title,
        attended: (prev?.attended ?? 0) + (isAtt ? 1 : 0),
        total: (prev?.total ?? 0) + 1,
      );
    }

    final activeSession = _liveSessions.isNotEmpty
        ? _liveSessions.firstWhere(
            (s) => (s['id'] ?? '').toString() == _selectedSessionId,
            orElse: () => _liveSessions.first,
          )
        : null;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : UcSubAppBar(
              title: AppLocale.pick('Attendance', 'উপস্থিতি'),
              actions: [
                UcAppBarAction(
                  icon: Icons.refresh_rounded,
                  tooltip: 'Refresh Attendance',
                  onTap: _loadData,
                ),
              ],
            ),
      body: RefreshIndicator(
        color: colors.brand,
        onRefresh: _loadData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            // 1. Live Check-In / QR Scanner Hero Card
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      UcBadge(
                        label: activeSession != null ? 'LIVE NOW' : 'CHECK-IN',
                        variant: activeSession != null
                            ? UcBadgeVariant.success
                            : UcBadgeVariant.brand,
                      ),
                      if (activeSession != null)
                        Text(
                          (activeSession['course_code'] ?? '').toString(),
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.brand,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    activeSession != null
                        ? (activeSession['course_title'] ?? 'Active Session')
                            .toString()
                        : 'No Live Class Session Right Now',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    activeSession != null
                        ? '${activeSession['room'] ?? 'Classroom'} • ${activeSession['section'] ?? 'Section A'} • ${activeSession['instructor_name'] ?? 'Instructor'}'
                        : 'You can still scan an active QR code or enter a 6-digit PIN whenever your instructor starts roll-call.',
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                  if (_liveSessions.length > 1) ...[
                    const SizedBox(height: AppSpacing.md),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedSessionId,
                      decoration: InputDecoration(
                        labelText: 'Select Active Session',
                        filled: true,
                        fillColor: colors.surface2,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          borderSide: BorderSide(color: colors.line),
                        ),
                      ),
                      items: _liveSessions.map((s) {
                        final id = (s['id'] ?? '').toString();
                        return DropdownMenuItem(
                          value: id,
                          child: Text(
                            '${s['course_code'] ?? 'COURSE'} • ${s['section'] ?? 'Sec A'} (${s['room'] ?? 'Room'})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedSessionId = v);
                      },
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: UcButton(
                          label: 'Scan QR Code',
                          icon: const Icon(Icons.qr_code_scanner, size: 18),
                          onPressed: () {
                            AttendanceCheckInHelper.openQrScannerAndSubmit(
                              context: context,
                              preferredSessionId:
                                  activeSession?['id']?.toString(),
                              preferredCourseCode:
                                  activeSession?['course_code']?.toString(),
                              preferredCourseTitle:
                                  activeSession?['course_title']?.toString(),
                              preferredInstructor:
                                  activeSession?['instructor_name']?.toString(),
                              preferredRoom: activeSession?['room']?.toString(),
                              onSuccess: _loadData,
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: UcButton(
                          label: 'Enter PIN',
                          variant: UcButtonVariant.outline,
                          icon: const Icon(Icons.pin_outlined, size: 18),
                          onPressed: () {
                            AttendanceCheckInHelper.openPinSheetAndSubmit(
                              context: context,
                              preferredSessionId:
                                  activeSession?['id']?.toString(),
                              preferredCourseCode:
                                  activeSession?['course_code']?.toString(),
                              preferredCourseTitle:
                                  activeSession?['course_title']?.toString(),
                              preferredInstructor:
                                  activeSession?['instructor_name']?.toString(),
                              preferredRoom: activeSession?['room']?.toString(),
                              onSuccess: _loadData,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            // 2. Overall KPI Card
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Overall Attendance Rate',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: colors.fgMuted,
                        ),
                      ),
                      UcBadge(
                        label: rate == null
                            ? 'NO DATA'
                            : (rate >= 75 ? 'SAFE >=75%' : 'LOW <75%'),
                        variant: rate == null
                            ? UcBadgeVariant.neutral
                            : (rate >= 75
                                ? UcBadgeVariant.success
                                : UcBadgeVariant.danger),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    rate == null ? '—' : '$rate%',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      color: rate == null
                          ? colors.fgMuted
                          : (rate >= 75 ? colors.success : colors.danger),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      UcBadge(
                        label: 'Present: $present',
                        variant: UcBadgeVariant.success,
                      ),
                      UcBadge(
                        label: 'Late: $lateCount',
                        variant: UcBadgeVariant.warning,
                      ),
                      UcBadge(
                        label: 'Excused: $excused',
                        variant: UcBadgeVariant.brand,
                      ),
                      UcBadge(
                        label: 'Absent: $absent',
                        variant: absent > 0
                            ? UcBadgeVariant.danger
                            : UcBadgeVariant.neutral,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // 3. Per-Course Breakdown
            if (byCourse.isNotEmpty) ...[
              Text(
                'Course Breakdown',
                style: AppTypography.sectionHeader(context),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final entry in byCourse.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${entry.key} • ${entry.value.title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${((entry.value.attended / entry.value.total) * 100).round()}%',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: (entry.value.attended /
                                            entry.value.total) >=
                                        0.75
                                    ? colors.success
                                    : colors.danger,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: (entry.value.attended / entry.value.total)
                                .clamp(0.0, 1.0),
                            minHeight: 5,
                            backgroundColor: colors.surface2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              (entry.value.attended / entry.value.total) >= 0.75
                                  ? colors.success
                                  : colors.danger,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${entry.value.attended} of ${entry.value.total} sessions attended',
                          style: TextStyle(fontSize: 12, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
            ],

            // 4. Attendance Correction Requests Header + List
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Correction Requests',
                    style: AppTypography.sectionHeader(context),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _openCorrectionForm(),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                  ),
                  icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                  label: const Text('New Request'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            if (_corrections.isEmpty)
              const UcEmptyState.card(
                icon: Icons.rule_folder_outlined,
                title: 'No correction requests yet',
                subtitle:
                    'Missed a QR scan or marked absent incorrectly? Request a review from your instructor.',
              )
            else
              for (final req in _corrections) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                (req['subject'] ?? 'Attendance Correction')
                                    .toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            UcBadge(
                              label: (req['status'] ?? 'open')
                                  .toString()
                                  .toUpperCase(),
                              variant: switch (
                                  (req['status'] ?? '').toString().toLowerCase()) {
                                'approved' => UcBadgeVariant.success,
                                'closed' => UcBadgeVariant.danger,
                                'replied' => UcBadgeVariant.brand,
                                _ => UcBadgeVariant.warning,
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          (req['message'] ?? '').toString(),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: colors.fgMuted),
                        ),
                        if ((req['reply_text'] ?? '').toString().trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: colors.surface2,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Text(
                              'Faculty Note: ${req['reply_text']}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.fg,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            const SizedBox(height: AppSpacing.lg),

            // 5. Recent Attendance History
            Text(
              'Attendance History',
              style: AppTypography.sectionHeader(context),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (_isLoading && _records.isEmpty)
              const UcLoadingIndicator(minHeight: 140)
            else if (_records.isEmpty)
              const UcEmptyState.card(
                icon: Icons.event_note_outlined,
                title: 'No attendance records yet',
                subtitle:
                    'Scan your instructor\'s QR code or enter the class PIN to record your first session.',
              )
            else
              for (final rec in _records) ...[
                Builder(builder: (context) {
                  final st = (rec['status'] ?? 'present').toString().toLowerCase();
                  final canCorrect = st == 'absent' || st == 'late';
                  final code = (rec['course_code'] ?? 'COURSE').toString();
                  final date = (rec['date_str'] ?? '').toString();
                  final method = (rec['check_in_method'] ?? '--').toString();
                  final time = (rec['check_in_time'] ?? '').toString();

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
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '$code • ${rec['course_title'] ?? code}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: colors.fg,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$date${time.isNotEmpty ? ' • $time' : ''} • $method',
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
                              const SizedBox(width: 8),
                              UcBadge(
                                label: st.toUpperCase(),
                                variant: switch (st) {
                                  'present' => UcBadgeVariant.success,
                                  'late' => UcBadgeVariant.warning,
                                  'excused' => UcBadgeVariant.brand,
                                  _ => UcBadgeVariant.danger,
                                },
                              ),
                            ],
                          ),
                          if (canCorrect) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 44),
                                ),
                                onPressed: () => _openCorrectionForm(
                                  courseCode: code,
                                  dateStr: date,
                                ),
                                child: const Text('Request Correction'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              ],
          ],
        ),
      ),
    );
  }
}

class _AttendanceCorrectionSheet extends StatefulWidget {
  final List<String> courseOptions;
  final String? initialCourse;
  final String? initialDate;
  final String? initialTeacherName;
  final List<RoutineSlot> routines;
  final Future<void> Function(Map<String, dynamic> localRow) onSubmitted;

  const _AttendanceCorrectionSheet({
    required this.courseOptions,
    this.initialCourse,
    this.initialDate,
    this.initialTeacherName,
    this.routines = const [],
    required this.onSubmitted,
  });

  @override
  State<_AttendanceCorrectionSheet> createState() =>
      _AttendanceCorrectionSheetState();
}

class _AttendanceCorrectionSheetState
    extends State<_AttendanceCorrectionSheet> {
  final TextEditingController _courseCtrl = TextEditingController();
  final TextEditingController _dateCtrl = TextEditingController();
  final TextEditingController _reasonCtrl = TextEditingController();
  final TextEditingController _linkCtrl = TextEditingController();
  String _requestedStatus = 'present';
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _courseCtrl.text = (widget.initialCourse?.trim().isNotEmpty == true)
        ? widget.initialCourse!.trim().toUpperCase()
        : (widget.courseOptions.isNotEmpty ? widget.courseOptions.first : '');
    _dateCtrl.text = (widget.initialDate?.trim().isNotEmpty == true)
        ? widget.initialDate!.trim()
        : DateTime.now().toIso8601String().split('T').first;
  }

  @override
  void dispose() {
    _courseCtrl.dispose();
    _dateCtrl.dispose();
    _reasonCtrl.dispose();
    _linkCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _courseCtrl.text.trim().toUpperCase();
    final date = _dateCtrl.text.trim();
    final reason = _reasonCtrl.text.trim();
    if (code.isEmpty || date.isEmpty || reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Course code, class date, and reason are required.'),
        ),
      );
      return;
    }

    final supabase = SupabaseService.instance;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    String? teacherName = widget.initialTeacherName;
    String? teacherProfileId;
    for (final r in widget.routines) {
      if (AdvisingEngine.normalizeCourseCode(r.courseCode) ==
          AdvisingEngine.normalizeCourseCode(code)) {
        teacherName ??= r.teacher;
        if (SupabaseService.isValidUuid(r.teacherId)) {
          teacherProfileId = r.teacherId;
        }
        break;
      }
    }

    final subject = '[Attendance Correction] $code • $date';
    final statusLabel = _requestedStatus == 'excused' ? 'EXCUSED' : 'PRESENT';
    final message = 'Requested Status: $statusLabel\nReason: $reason';
    final payload = <String, dynamic>{
      if (SupabaseService.isValidUuid(uid)) 'student_profile_id': uid,
      'student_id': user.studentId ?? user.campusId,
      'student_name': user.name,
      if (SupabaseService.isValidUuid(teacherProfileId))
        'teacher_profile_id': teacherProfileId,
      if (teacherName != null && teacherName.isNotEmpty)
        'teacher_name': teacherName,
      'course_code': code,
      'subject': subject,
      'message': message,
      'inquiry_type': _requestedStatus == 'excused' ? 'medical' : 'general',
      if (_linkCtrl.text.trim().isNotEmpty)
        'attachment_url': _linkCtrl.text.trim(),
      'status': 'open',
    };

    if (!supabase.isLiveMode || supabase.client == null) {
      Navigator.pop(context);
      await widget.onSubmitted({
        ...payload,
        'id': 'corr_${DateTime.now().millisecondsSinceEpoch}',
      });
      return;
    }

    setState(() => _submitting = true);
    try {
      await supabase.createStudentInquiry(payload);
      if (!mounted) return;
      Navigator.pop(context);
      await widget.onSubmitted(payload);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not submit request: $e')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Attendance Correction Request',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Your course instructor will review this request and update your roll-call.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.courseOptions.length > 1)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: widget.courseOptions.contains(_courseCtrl.text)
                      ? _courseCtrl.text
                      : widget.courseOptions.first,
                  decoration: InputDecoration(
                    labelText: 'Course Code',
                    filled: true,
                    fillColor: colors.surface2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                  items: widget.courseOptions
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _courseCtrl.text = v);
                  },
                )
              else
                TextField(
                  controller: _courseCtrl,
                  decoration: InputDecoration(
                    labelText: 'Course Code',
                    hintText: 'e.g. CSE-3101',
                    filled: true,
                    fillColor: colors.surface2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _dateCtrl,
                decoration: InputDecoration(
                  labelText: 'Class Date (YYYY-MM-DD)',
                  hintText: '2026-12-20',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Mark Present'),
                    selected: _requestedStatus == 'present',
                    onSelected: (_) =>
                        setState(() => _requestedStatus = 'present'),
                  ),
                  ChoiceChip(
                    label: const Text('Mark Excused (Medical/Leave)'),
                    selected: _requestedStatus == 'excused',
                    onSelected: (_) =>
                        setState(() => _requestedStatus = 'excused'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _reasonCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Reason',
                  hintText: 'Explain why your attendance needs review...',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _linkCtrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'Supporting Proof URL (Optional)',
                  hintText: 'https://...',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Submit Correction Request',
                width: double.infinity,
                isLoading: _submitting,
                icon: const Icon(Icons.send_rounded, size: 18),
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
