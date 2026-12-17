import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_viewfinder_scanner.dart';
import '../../auth/controllers/auth_controller.dart';

class AttendanceHubScreen extends StatefulWidget {
  final bool embedded;

  const AttendanceHubScreen({super.key, this.embedded = false});

  /// Builds a Postgres-aligned `public.attendance_records` payload row
  /// including required `date_str` (`NOT NULL`), `course_title`, and `section`.
  static Map<String, dynamic> buildAttendanceRecordRow({
    required String sessionId,
    required String courseCode,
    required String courseTitle,
    required String section,
    required Map<String, dynamic> studentRow,
    required String status,
    String? checkInMethod,
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    return <String, dynamic>{
      'session_id': sessionId,
      'course_code': courseCode,
      'course_title': courseTitle,
      'section': section,
      'date_str': ts.toIso8601String().split('T').first,
      'student_profile_id': studentRow['id'],
      'student_id': (studentRow['studentId'] ?? '').toString(),
      'student_name': (studentRow['name'] ?? '').toString(),
      'status': status,
      'check_in_method':
          checkInMethod ?? (studentRow['checkInMethod'] ?? 'MANUAL').toString(),
      'checked_in_at': ts.toIso8601String(),
    };
  }

  @visibleForTesting
  static String resolveFinalizedAttendanceStatus(dynamic rawStatus) {
    final norm = (rawStatus ?? '').toString().trim().toLowerCase();
    if (norm == 'present' || norm == 'late' || norm == 'excused') {
      return norm;
    }
    return 'absent';
  }

  @visibleForTesting
  static List<Map<String, dynamic>> buildScopedRoster({
    required List<UserProfile> directory,
    required UserProfile teacher,
    required String courseCode,
    String section = '',
    String semesterName = '',
    List<Map<String, dynamic>> advisingSubmissions = const [],
  }) {
    final deptId = (teacher.departmentId ?? '').trim();
    final deptName = teacher.department.trim().toLowerCase();
    final deptStudents = directory.where((p) {
      if (p.role != UserRole.student || !p.isApproved) return false;
      if (deptId.isNotEmpty && (p.departmentId ?? '').trim().isNotEmpty) {
        return p.departmentId!.trim() == deptId;
      }
      if (deptName.isNotEmpty &&
          deptName != 'campus wide' &&
          p.department.trim().isNotEmpty) {
        return p.department.trim().toLowerCase() == deptName;
      }
      return deptId.isEmpty;
    }).toList();

    final normCourse = AdvisingEngine.normalizeCourseCode(courseCode);
    final targetSecSlug = section.trim().isNotEmpty
        ? AdvisingEngine.deriveSectionSlug(section)
        : '';

    final enrolledProfileIds = <String>{};
    final enrolledStudentIds = <String>{};
    if (normCourse.isNotEmpty && advisingSubmissions.isNotEmpty) {
      for (final raw in advisingSubmissions) {
        final st = (raw['status'] ?? '').toString().trim().toLowerCase();
        if (st != 'approved' && st != 'submitted') continue;
        final parsed = AdvisingSubmission.fromSupabase(raw);
        final hasCourse = parsed.items.any((item) {
          if (AdvisingEngine.normalizeCourseCode(item.courseCode) !=
              normCourse) {
            return false;
          }
          if (targetSecSlug.isEmpty) return true;
          final secPart = item.sectionId.contains('-sec-')
              ? item.sectionId.split('-sec-').last
              : item.sectionId;
          final itemSlug = AdvisingEngine.deriveSectionSlug(secPart);
          return itemSlug.isEmpty || itemSlug == targetSecSlug;
        });
        if (hasCourse) {
          if (parsed.studentProfileId.trim().isNotEmpty) {
            enrolledProfileIds.add(parsed.studentProfileId.trim());
          }
          if (parsed.studentId.trim().isNotEmpty) {
            enrolledStudentIds.add(parsed.studentId.trim());
          }
        }
      }
    }

    final hasAdvisingFilter =
        enrolledProfileIds.isNotEmpty || enrolledStudentIds.isNotEmpty;
    final normSem = semesterName.trim().toLowerCase();

    final scoped = deptStudents.where((p) {
      final sid = (p.studentId ?? p.campusId).trim();
      if (hasAdvisingFilter) {
        return enrolledProfileIds.contains(p.id.trim()) ||
            (sid.isNotEmpty && enrolledStudentIds.contains(sid));
      }
      if (normSem.isNotEmpty &&
          (p.semesterName ?? '').trim().isNotEmpty &&
          p.semesterName!.trim().toLowerCase() != normSem) {
        return false;
      }
      if (targetSecSlug.isNotEmpty &&
          (p.sectionName ?? '').trim().isNotEmpty &&
          AdvisingEngine.deriveSectionSlug(p.sectionName!) != targetSecSlug) {
        return false;
      }
      return true;
    }).toList();

    return scoped
        .map((p) => <String, dynamic>{
              'id': p.id,
              'name': p.name,
              'studentId': p.studentId ?? p.campusId,
              'guardianPhone': p.emergencyPhone ?? '',
              'avatarText': p.name.isNotEmpty ? p.name[0].toUpperCase() : 'S',
              'checkInTime': '--',
              'checkInMethod': '--',
              'status': 'unscanned',
            })
        .toList();
  }

  @visibleForTesting
  static List<Map<String, dynamic>> buildAbsentAlertRows({
    required List<Map<String, dynamic>> finalizedRecords,
    required List<Map<String, dynamic>> roster,
    required String courseCode,
    required String courseTitle,
    required String teacherName,
    String? departmentId,
    String? dateStr,
    List<Map<String, dynamic>> existingAlerts = const [],
  }) {
    final targetDate =
        (dateStr ?? DateTime.now().toIso8601String().split('T').first).trim();
    final normCourse = AdvisingEngine.normalizeCourseCode(courseCode);

    final alreadyAlerted = <String>{};
    for (final a in existingAlerts) {
      final aDate = (a['date_str'] ?? '').toString().trim();
      final aCode = AdvisingEngine.normalizeCourseCode(
        (a['course_code'] ?? '').toString(),
      );
      if (aDate.isNotEmpty && aDate != targetDate) continue;
      if (aCode.isNotEmpty && aCode != normCourse) continue;
      final pid = (a['student_profile_id'] ?? '').toString().trim();
      final sid = (a['student_id'] ?? '').toString().trim();
      if (pid.isNotEmpty) alreadyAlerted.add('p:$pid');
      if (sid.isNotEmpty) alreadyAlerted.add('s:$sid');
    }

    final rosterById = <String, Map<String, dynamic>>{};
    for (final r in roster) {
      final id = (r['id'] ?? '').toString().trim();
      final sid = (r['studentId'] ?? '').toString().trim();
      if (id.isNotEmpty) rosterById['p:$id'] = r;
      if (sid.isNotEmpty) rosterById['s:$sid'] = r;
    }

    final alerts = <Map<String, dynamic>>[];
    for (final rec in finalizedRecords) {
      if ((rec['status'] ?? '').toString().trim().toLowerCase() != 'absent') {
        continue;
      }
      final pid = (rec['student_profile_id'] ?? '').toString().trim();
      final sid = (rec['student_id'] ?? '').toString().trim();
      final pKey = pid.isNotEmpty ? 'p:$pid' : '';
      final sKey = sid.isNotEmpty ? 's:$sid' : '';
      if ((pKey.isNotEmpty && alreadyAlerted.contains(pKey)) ||
          (sKey.isNotEmpty && alreadyAlerted.contains(sKey))) {
        continue;
      }
      if (pKey.isNotEmpty) alreadyAlerted.add(pKey);
      if (sKey.isNotEmpty) alreadyAlerted.add(sKey);

      final rosterRow =
          (pKey.isNotEmpty ? rosterById[pKey] : null) ??
          (sKey.isNotEmpty ? rosterById[sKey] : null);
      final guardianPhone =
          (rosterRow?['guardianPhone'] ?? '').toString().trim();

      alerts.add(<String, dynamic>{
        'student_id': sid,
        if (SupabaseService.isValidUuid(pid)) 'student_profile_id': pid,
        'student_name': (rec['student_name'] ?? '').toString(),
        if (guardianPhone.isNotEmpty) 'guardian_phone': guardianPhone,
        if (SupabaseService.isValidUuid(departmentId))
          'department_id': departmentId,
        'course_code': courseCode,
        'course_title': courseTitle,
        'teacher_name': teacherName,
        'date_str': targetDate,
        'is_acknowledged': false,
      });
    }
    return alerts;
  }

  @override
  State<AttendanceHubScreen> createState() => _AttendanceHubScreenState();
}

class _AttendanceHubScreenState extends State<AttendanceHubScreen> {
  final Random _random = Random();
  bool _isGeneratingQr = true;
  bool _isSessionLive = true;
  final bool _isRotating = true;
  int _rotationCount = 1;
  int _secondsLeft = 15;
  Timer? _rotationTimer;
  StreamSubscription<List<Map<String, dynamic>>>? _sessionsSub;

  String _selectedOptionKey = '';
  String _courseCode = '';
  String _courseTitle = '';
  String _section = '';
  String _semesterName = '';
  String _room = '';
  String _topic = '';
  String _currentPin = '';
  String _currentToken = '';
  final TextEditingController _topicCtrl = TextEditingController();
  final List<String> _validTokens = [];
  List<Map<String, String>> _courseOptions = const [];

  late List<Map<String, dynamic>> _roster;
  List<UserProfile> _cachedDirectory = const [];
  List<Map<String, dynamic>> _cachedAdvisingSubmissions = const [];
  List<Map<String, dynamic>> _historySessions = const [];
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _roster = [];
    if (SupabaseService.instance.isLiveMode) {
      _loadLiveHub();
    } else {
      _rotateTokenOnly();
    }
    _startRotationTimerIfNeeded();
  }

  String get _shortSection {
    final cleaned = _section.replaceAll('Section ', '').trim();
    return cleaned.isEmpty ? 'A' : cleaned;
  }

  String get _sessionId {
    final now = DateTime.now();
    final yyyyMmDd =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return '$_courseCode::Section $_shortSection::$yyyyMmDd';
  }

  int get _presentCount {
    return _roster
        .where((r) =>
            r['status'] == 'present' ||
            r['status'] == 'late' ||
            r['status'] == 'excused')
        .length;
  }

  int get _totalStudents => _roster.length;

  void _rotateTokenOnly() {
    if (_courseCode.trim().isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final timeBlock = nowMs ~/ 15000;
    final nonce = (100000 + _random.nextInt(899999)).toString();
    final pin = (100000 + _random.nextInt(899999)).toString();
    final token =
        'UNICAMPUS:$_courseCode:$_shortSection:R$_rotationCount:$timeBlock:$nonce';

    _rotationCount++;
    _currentPin = pin;
    _currentToken = token;
    _secondsLeft = 15;
    _validTokens.insert(0, token);
    if (_validTokens.length > 5) {
      _validTokens.removeRange(5, _validTokens.length);
    }
  }

  void _startRotationTimerIfNeeded() {
    _rotationTimer?.cancel();
    if (UcAvatar.isTestMode || UcViewfinderScanner.isTestMode) return;
    if (!SupabaseService.instance.isLiveMode) return;

    _rotationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted ||
          !_isSessionLive ||
          !_isRotating ||
          _courseCode.trim().isEmpty) {
        return;
      }
      if (_secondsLeft <= 1) {
        setState(() {
          _rotateTokenOnly();
        });
        _syncSessionToSupabase();
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  Future<void> _loadLiveHub() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    try {
      final results = await Future.wait([
        supabase.fetchClassRoutines(
          teacherId: SupabaseService.isValidUuid(uid) ? uid : null,
        ),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.getCampusDirectory(),
        supabase.fetchAttendanceSessions(),
        supabase.fetchAdvisingSubmissions(
          departmentCode: user.departmentCode,
        ),
      ]);

      final routines = results[0] as List<Map<String, dynamic>>;
      final subjects = results[1] as List<Map<String, dynamic>>;
      final directory = results[2] as List<UserProfile>;
      final sessions = results[3] as List<Map<String, dynamic>>;
      final advisingSubs = results[4] as List<Map<String, dynamic>>;

      if (!mounted) return;

      final options = <Map<String, String>>[];
      final seenKeys = <String>{};
      for (final r in routines) {
        final code = SchemaNormalizer.subjectCode(r, normalize: false);
        if (code.isEmpty) continue;
        final sec = (r['section'] ?? 'Section A').toString().trim();
        final optKey =
            '${AdvisingEngine.normalizeCourseCode(code)}::${AdvisingEngine.deriveSectionSlug(sec)}';
        if (!seenKeys.add(optKey)) continue;
        options.add({
          'key': optKey,
          'code': code,
          'title': SchemaNormalizer.subjectTitle(r, fallback: code),
          'section': sec,
          'semesterName': (r['semester_name'] ?? '').toString().trim(),
          'room': (r['room'] ?? 'TBA').toString(),
        });
      }
      if (options.isEmpty) {
        for (final s in subjects) {
          final code = SchemaNormalizer.subjectCode(s, normalize: false);
          if (code.isEmpty) continue;
          final optKey =
              '${AdvisingEngine.normalizeCourseCode(code)}::section-a';
          if (!seenKeys.add(optKey)) continue;
          options.add({
            'key': optKey,
            'code': code,
            'title': SchemaNormalizer.subjectTitle(s, fallback: code),
            'section': 'Section A',
            'semesterName': (s['semester_name'] ?? '').toString().trim(),
            'room': 'Academic Room',
          });
        }
      }

      final activeOpt = options.isNotEmpty ? options.first : null;
      final activeCode = activeOpt?['code'] ?? '';
      final activeSection = activeOpt?['section'] ?? '';
      final activeSem = activeOpt?['semesterName'] ?? '';

      final studentRoster = AttendanceHubScreen.buildScopedRoster(
        directory: directory,
        teacher: user,
        courseCode: activeCode,
        section: activeSection,
        semesterName: activeSem,
        advisingSubmissions: advisingSubs,
      );

      final courseCodesSet = options
          .map((o) => AdvisingEngine.normalizeCourseCode(o['code'] ?? ''))
          .where((c) => c.isNotEmpty)
          .toSet();
      bool isScopedSession(Map<String, dynamic> s) {
        final instId = (s['instructor_id'] ?? '').toString().trim();
        if (SupabaseService.isValidUuid(uid) && instId == uid) return true;
        final sDept = (s['department_id'] ?? '').toString().trim();
        if (SupabaseService.isValidUuid(user.departmentId) &&
            sDept.isNotEmpty &&
            sDept != user.departmentId!.trim()) {
          return false;
        }
        final cCode = AdvisingEngine.normalizeCourseCode(
          (s['course_code'] ?? '').toString(),
        );
        if (courseCodesSet.isNotEmpty) {
          return courseCodesSet.contains(cCode);
        }
        return SupabaseService.isValidUuid(user.departmentId) &&
            sDept == user.departmentId!.trim();
      }

      final scopedSessions = sessions.where(isScopedSession).toList();

      setState(() {
        _cachedDirectory = directory;
        _cachedAdvisingSubmissions = advisingSubs;
        _courseOptions = options;
        if (activeOpt != null) {
          _selectedOptionKey = activeOpt['key']!;
          _courseCode = activeOpt['code']!;
          _courseTitle = activeOpt['title']!;
          _section = activeOpt['section']!;
          _semesterName = activeOpt['semesterName'] ?? '';
          _room = activeOpt['room']!;
          if (_topicCtrl.text.trim().isEmpty) {
            _topicCtrl.text = 'Live Session';
          }
          _topic = _topicCtrl.text.trim();
          _rotateTokenOnly();
        } else {
          _selectedOptionKey = '';
          _courseCode = '';
          _courseTitle = '';
          _section = '';
          _semesterName = '';
          _room = '';
          _topic = '';
          _topicCtrl.clear();
          _currentToken = '';
          _currentPin = '';
          _validTokens.clear();
        }
        _roster = studentRoster;
        _historySessions = scopedSessions;
      });

      _sessionsSub?.cancel();
      _sessionsSub = supabase.streamAttendanceSessions().listen((rows) {
        if (!mounted) return;
        final scopedRows = rows.where(isScopedSession).toList();
        final match =
            scopedRows.where((r) => r['id'] == _sessionId).firstOrNull;
        if (match != null && match['roster'] is List) {
          final remoteRoster = List<Map<String, dynamic>>.from(
            (match['roster'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e)),
          );
          if (remoteRoster.isNotEmpty) {
            setState(() {
              _roster = remoteRoster;
              _historySessions = scopedRows;
            });
            return;
          }
        }
        setState(() => _historySessions = scopedRows);
      }, onError: (_) {});

      if (_courseCode.isNotEmpty) {
        await _syncSessionToSupabase();
      }
      if (mounted && _loadError != null) {
        setState(() => _loadError = null);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e.toString());
    }
  }

  Future<void> _syncSessionToSupabase() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode ||
        supabase.client == null ||
        _courseCode.trim().isEmpty) {
      return;
    }
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    final expiresAtMs = DateTime.now().millisecondsSinceEpoch + 15000;

    try {
      await supabase.upsertAttendanceSession({
        'id': _sessionId,
        'session_id': _sessionId,
        if (SupabaseService.isValidUuid(user.departmentId))
          'department_id': user.departmentId,
        'course_code': _courseCode,
        'course_title': _courseTitle,
        'section': 'Section $_shortSection',
        'room': _room,
        if (SupabaseService.isValidUuid(uid)) 'instructor_id': uid,
        'instructor_name': user.name,
        'topic': _topic,
        'date_str': DateTime.now().toIso8601String().split('T').first,
        'current_token': _currentToken,
        'current_pin': _currentPin,
        'valid_tokens': _validTokens,
        'rotation_count': _rotationCount,
        'expires_at': expiresAtMs,
        'total_seconds': 15,
        'is_rotating': _isRotating,
        'is_live': _isSessionLive,
        'total_enrolled': _totalStudents,
        'roster': _roster,
        'updated_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<void> _setStudentStatus(int index, String status) async {
    setState(() {
      _roster[index] = {
        ..._roster[index],
        'status': status,
        'checkInMethod': 'MANUAL',
        'checkInTime': TimeOfDay.now().format(context),
      };
    });

    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      await _syncSessionToSupabase();
      final row = _roster[index];
      final pid = row['id']?.toString();
      if (SupabaseService.isValidUuid(pid)) {
        try {
          await supabase.upsertAttendanceRecords([
            AttendanceHubScreen.buildAttendanceRecordRow(
              sessionId: _sessionId,
              courseCode: _courseCode,
              courseTitle: _courseTitle,
              section: 'Section $_shortSection',
              studentRow: row,
              status: status,
              checkInMethod: 'MANUAL',
            ),
          ]);
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Attendance update failed: $e')),
          );
        }
      }
    }
  }

  Future<void> _finalizeRollCall() async {
    AppHaptics.success();
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && _courseCode.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active course configured to save attendance.'),
        ),
      );
      return;
    }
    if (supabase.isLiveMode && supabase.client != null) {
      final user = AuthController.instance.user;
      try {
        await _syncSessionToSupabase();
        final records = _roster
            .where((r) => SupabaseService.isValidUuid(r['id']?.toString()))
            .map(
              (r) => AttendanceHubScreen.buildAttendanceRecordRow(
                sessionId: _sessionId,
                courseCode: _courseCode,
                courseTitle: _courseTitle,
                section: 'Section $_shortSection',
                studentRow: r,
                status: AttendanceHubScreen.resolveFinalizedAttendanceStatus(
                  r['status'],
                ),
              ),
            )
            .toList();
        await supabase.upsertAttendanceRecords(records);

        try {
          final todayStr = DateTime.now().toIso8601String().split('T').first;
          final existingAlerts = await supabase.fetchAbsentAlerts(
            courseCode: _courseCode,
            dateStr: todayStr,
          );
          final alerts = AttendanceHubScreen.buildAbsentAlertRows(
            finalizedRecords: records,
            roster: _roster,
            courseCode: _courseCode,
            courseTitle: _courseTitle,
            teacherName: user.name,
            departmentId: user.departmentId,
            dateStr: todayStr,
            existingAlerts: existingAlerts,
          );
          if (alerts.isNotEmpty) {
            await supabase.createAbsentAlerts(alerts);
          }
        } catch (_) {
          // Non-fatal: roll-call attendance persistence succeeded.
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Roll-call sync failed: $e')),
        );
        return;
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Attendance session saved to cloud')),
    );
  }

  void _showHistorySheet(AppColors colors) {
    final items = _historySessions;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Attendance Session History',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (items.isEmpty)
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                      child: Text(
                        'No past attendance sessions found.',
                        style: TextStyle(fontSize: 13, color: colors.fgMuted),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (_, idx) {
                          final s = items[idx];
                          final live = s['is_live'] == true;
                          return UcCard(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${s['course_code'] ?? 'COURSE'} • ${s['section'] ?? 'Section A'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: colors.fg,
                                        ),
                                      ),
                                      Text(
                                        '${s['date_str'] ?? '--'} • ${s['topic'] ?? 'Session'}',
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
                                  label: live ? 'LIVE' : 'CLOSED',
                                  variant: live
                                      ? UcBadgeVariant.success
                                      : UcBadgeVariant.neutral,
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
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _rotationTimer?.cancel();
    _sessionsSub?.cancel();
    _topicCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: widget.embedded
            ? null
            : AppBar(
                title: Text(
                  AppLocale.pick(
                    'Faculty Attendance Hub',
                    'শিক্ষক উপস্থিতি হাব',
                  ),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.history),
                    tooltip: 'Attendance History',
                    onPressed: () => _showHistorySheet(colors),
                  ),
                ],
              ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          widget.embedded ? 96 : AppSpacing.lg,
        ),
        child: Column(
          children: [
            if (widget.embedded) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Faculty Attendance Hub',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Live QR sessions & manual roll call',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.history, color: colors.brand),
                    tooltip: 'Attendance History',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => _showHistorySheet(colors),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            // Session Selector Card
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'ACTIVE COURSE SESSION',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.brand,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () {
                          setState(() => _isSessionLive = !_isSessionLive);
                          _syncSessionToSupabase();
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          child: Center(
                            widthFactor: 1,
                            heightFactor: 1,
                            child: UcBadge(
                              label: _isSessionLive ? 'LIVE' : 'PAUSED',
                              variant: _isSessionLive
                                  ? UcBadgeVariant.success
                                  : UcBadgeVariant.warning,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (_courseOptions.length > 1)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _courseOptions.any(
                        (c) => c['key'] == _selectedOptionKey,
                      )
                          ? _selectedOptionKey
                          : _courseOptions.first['key'],
                      items: _courseOptions
                          .map((c) => DropdownMenuItem(
                                value: c['key'],
                                child: Text(
                                  '${c['code']} (${c['section']}): ${c['title']}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (key) {
                        if (key == null) return;
                        final match = _courseOptions
                            .where((c) => c['key'] == key)
                            .firstOrNull;
                        if (match == null) return;
                        final user = AuthController.instance.user;
                        final nextRoster = _cachedDirectory.isNotEmpty
                            ? AttendanceHubScreen.buildScopedRoster(
                                directory: _cachedDirectory,
                                teacher: user,
                                courseCode: match['code']!,
                                section: match['section']!,
                                semesterName: match['semesterName'] ?? '',
                                advisingSubmissions: _cachedAdvisingSubmissions,
                              )
                            : _roster;
                        setState(() {
                          _selectedOptionKey = match['key']!;
                          _courseCode = match['code']!;
                          _courseTitle = match['title']!;
                          _section = match['section']!;
                          _semesterName = match['semesterName'] ?? '';
                          _room = match['room']!;
                          _roster = nextRoster;
                          _rotateTokenOnly();
                        });
                        _syncSessionToSupabase();
                      },
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: colors.surface2,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                      ),
                    )
                  else
                    Text(
                      _courseCode.isEmpty
                          ? 'No courses configured'
                          : '$_courseCode: $_courseTitle',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    () {
                      final parts = <String>[
                        if (_room.trim().isNotEmpty) _room.trim(),
                        if (_section.trim().isNotEmpty) _section.trim(),
                        if (_semesterName.trim().isNotEmpty)
                          _semesterName.trim(),
                        if (_topic.trim().isNotEmpty) _topic.trim(),
                      ];
                      return parts.isEmpty
                          ? 'No active session metadata'
                          : parts.join(' • ');
                    }(),
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                  if (_courseCode.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: _topicCtrl,
                      onChanged: (val) =>
                          setState(() => _topic = val.trim()),
                      onSubmitted: (_) => _syncSessionToSupabase(),
                      decoration: InputDecoration(
                        labelText: 'Session Topic',
                        hintText: 'e.g. Lecture 05: Dynamic Programming',
                        filled: true,
                        fillColor: colors.surface2,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: UcButton(
                          label: 'Dynamic QR Hub',
                          variant: _isGeneratingQr
                              ? UcButtonVariant.primary
                              : UcButtonVariant.outline,
                          height: 44,
                          onPressed: () {
                            setState(() => _isGeneratingQr = true);
                          },
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: UcButton(
                          label: 'Manual Roll-Call',
                          variant: !_isGeneratingQr
                              ? UcButtonVariant.primary
                              : UcButtonVariant.outline,
                          height: 44,
                          onPressed: () {
                            setState(() => _isGeneratingQr = false);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            if (_isGeneratingQr) ...[
              // QR Hub Display
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(color: colors.line, width: 2),
                      ),
                      child: QrImageView(
                        data: _currentToken,
                        version: QrVersions.auto,
                        size: 196,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.brandSoft,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'PIN: ${_currentPin.isEmpty ? '--' : _currentPin}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: colors.brand,
                                letterSpacing: 2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: _courseCode.trim().isEmpty
                                ? null
                                : () {
                                    setState(() => _rotateTokenOnly());
                                    _syncSessionToSupabase();
                                  },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              child: Center(
                                widthFactor: 1,
                                heightFactor: 1,
                                child: Icon(
                                  Icons.refresh,
                                  size: 18,
                                  color: colors.brand,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.timer_outlined, size: 15, color: colors.brand),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _courseCode.trim().isEmpty
                                ? 'Waiting for active course session'
                                : (_isRotating
                                    ? 'Rotating token in ${_secondsLeft}s • R${_rotationCount - 1}'
                                    : 'Token rotation paused'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      '$_presentCount of $_totalStudents Verified Present',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: _totalStudents > 0
                            ? (_presentCount / _totalStudents).clamp(0.0, 1.0)
                            : 0.0,
                        minHeight: 6,
                        backgroundColor: colors.surface2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(colors.success),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Manual Roster List
              UcCard(
                padding: EdgeInsets.zero,
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _roster.length,
                  separatorBuilder: (context, index) => const Divider(),
                  itemBuilder: (context, index) {
                    final row = _roster[index];
                    final status = (row['status'] ?? 'unscanned').toString();
                    final isPresent = status == 'present' || status == 'late';
                    final isExcused = status == 'excused';
                    final isAbsent = status == 'absent';

                    return ListTile(
                      title: Text(
                        (row['name'] ?? 'Student').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      subtitle: Text(
                        '${row['studentId'] ?? '--'} • ${status.toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: isPresent
                              ? colors.success
                              : (isExcused
                                  ? colors.warning
                                  : (isAbsent ? colors.danger : colors.fgMuted)),
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            tooltip: 'Mark Present',
                            icon: Icon(
                              isPresent
                                  ? Icons.check_circle
                                  : Icons.check_circle_outline,
                              color: colors.success,
                            ),
                            onPressed: () => _setStudentStatus(index, 'present'),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            tooltip: 'Mark Excused',
                            icon: Icon(
                              isExcused
                                  ? Icons.event_available
                                  : Icons.event_busy_outlined,
                              color: colors.warning,
                            ),
                            onPressed: () => _setStudentStatus(index, 'excused'),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            tooltip: 'Mark Absent',
                            icon: Icon(
                              isAbsent ? Icons.cancel : Icons.cancel_outlined,
                              color: colors.danger,
                            ),
                            onPressed: () => _setStudentStatus(index, 'absent'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            UcButton(
              label: 'Finalize & Save Roll-Call',
              icon: const Icon(Icons.save, size: 18),
              width: double.infinity,
              onPressed: _finalizeRollCall,
            ),
          ],
        ),
      ),
    ),
    );
  }
}
