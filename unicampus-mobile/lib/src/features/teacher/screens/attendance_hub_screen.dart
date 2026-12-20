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
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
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

  static int? _parseTimeMinutes(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final clean = raw.trim().toUpperCase();
    final m12 = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$').firstMatch(clean);
    if (m12 != null) {
      var h = int.tryParse(m12.group(1)!) ?? 0;
      final m = int.tryParse(m12.group(2)!) ?? 0;
      final mer = m12.group(3);
      if (mer == 'PM' && h != 12) h += 12;
      if (mer == 'AM' && h == 12) h = 0;
      return h * 60 + m;
    }
    final m24 = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(clean);
    if (m24 != null) {
      return (int.tryParse(m24.group(1)!) ?? 0) * 60 +
          (int.tryParse(m24.group(2)!) ?? 0);
    }
    return null;
  }

  @visibleForTesting
  static Map<String, String>? pickLiveOrNextRoutineOption(
    List<Map<String, String>> options, {
    DateTime? now,
  }) {
    if (options.isEmpty) return null;
    final ref = now ?? DateTime.now();
    final todayDow = ref.weekday % 7; // 0=Sun .. 6=Sat
    final nowMin = ref.hour * 60 + ref.minute;

    for (final opt in options) {
      final dow = int.tryParse(opt['dayOfWeek'] ?? '');
      if (dow != todayDow) continue;
      final start = _parseTimeMinutes(opt['startTime']);
      final end = _parseTimeMinutes(opt['endTime']);
      if (start != null && end != null && nowMin >= start - 15 && nowMin <= end) {
        return opt;
      }
    }
    final upcoming = options.where((opt) {
      final dow = int.tryParse(opt['dayOfWeek'] ?? '');
      if (dow != todayDow) return false;
      final start = _parseTimeMinutes(opt['startTime']);
      return start != null && start > nowMin;
    }).toList()
      ..sort(
        (a, b) => (_parseTimeMinutes(a['startTime']) ?? 9999)
            .compareTo(_parseTimeMinutes(b['startTime']) ?? 9999),
      );
    if (upcoming.isNotEmpty) return upcoming.first;
    return options.first;
  }

  @visibleForTesting
  static Map<String, String>? resolveOptionForSection(
    List<Map<String, String>> options,
    String section, {
    String? currentCode,
    DateTime? now,
  }) {
    final targetSlug = AdvisingEngine.deriveSectionSlug(section);
    final inSection = options.where((opt) {
      return AdvisingEngine.deriveSectionSlug(opt['section'] ?? '') == targetSlug;
    }).toList();
    if (inSection.isEmpty) return null;
    if (currentCode != null && currentCode.trim().isNotEmpty) {
      final normCur = AdvisingEngine.normalizeCourseCode(currentCode);
      final keep = inSection
          .where((o) => AdvisingEngine.normalizeCourseCode(o['code'] ?? '') == normCur)
          .firstOrNull;
      if (keep != null) return keep;
    }
    return pickLiveOrNextRoutineOption(inSection, now: now) ?? inSection.first;
  }

  @visibleForTesting
  static List<Map<String, dynamic>> buildScopedRoster({
    required List<UserProfile> directory,
    required UserProfile teacher,
    required String courseCode,
    String section = '',
    String semesterName = '',
    String courseDepartmentName = '',
    bool includeAllDeptStudents = false,
    List<Map<String, dynamic>> advisingSubmissions = const [],
    List<Map<String, dynamic>> existingRecords = const [],
  }) {
    final deptId = (teacher.departmentId ?? '').trim();
    final deptName = teacher.department.trim().toLowerCase();
    final courseDept = courseDepartmentName.trim().toLowerCase();

    final deptStudents = directory.where((p) {
      if (p.role != UserRole.student || !p.isApproved) return false;
      final pDept = p.department.trim().toLowerCase();
      final pDeptCode = (p.departmentCode ?? '').trim().toLowerCase();
      if (courseDept.isNotEmpty &&
          courseDept != 'campus wide' &&
          courseDept != 'general' &&
          (pDept == courseDept || pDeptCode == courseDept)) {
        return true;
      }
      if (deptId.isNotEmpty && (p.departmentId ?? '').trim().isNotEmpty) {
        return p.departmentId!.trim() == deptId;
      }
      if (deptName.isNotEmpty &&
          deptName != 'campus wide' &&
          deptName != 'general' &&
          pDept.isNotEmpty) {
        return pDept == deptName || pDeptCode == deptName;
      }
      return deptId.isEmpty;
    }).toList();

    final normCourse = AdvisingEngine.normalizeCourseCode(courseCode);
    final targetSecSlug = section.trim().isNotEmpty
        ? AdvisingEngine.deriveSectionSlug(section)
        : '';

    final enrolledProfileIds = <String>{};
    final enrolledStudentIds = <String>{};
    if (!includeAllDeptStudents &&
        normCourse.isNotEmpty &&
        advisingSubmissions.isNotEmpty) {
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

    final hasAdvisingFilter = !includeAllDeptStudents &&
        (enrolledProfileIds.isNotEmpty || enrolledStudentIds.isNotEmpty);
    final normSem = semesterName.trim().toLowerCase();
    final semPrefix = normSem.isNotEmpty ? normSem.split(' ').first : '';

    bool matchesSemester(UserProfile p) {
      if (normSem.isEmpty) return true;
      final pSem = (p.semesterName ?? '').trim().toLowerCase();
      if (pSem.isEmpty) return true;
      return pSem == normSem || (semPrefix.isNotEmpty && pSem.startsWith(semPrefix));
    }

    bool matchesSection(UserProfile p) {
      if (targetSecSlug.isEmpty || targetSecSlug == 'general') return true;
      final pSec = (p.sectionName ?? '').trim();
      if (pSec.isEmpty) return true;
      return AdvisingEngine.deriveSectionSlug(pSec) == targetSecSlug;
    }

    List<UserProfile> scoped;
    if (includeAllDeptStudents) {
      scoped = deptStudents;
    } else if (hasAdvisingFilter) {
      scoped = deptStudents.where((p) {
        final sid = (p.studentId ?? p.campusId).trim();
        return enrolledProfileIds.contains(p.id.trim()) ||
            (sid.isNotEmpty && enrolledStudentIds.contains(sid));
      }).toList();
    } else {
      scoped = deptStudents
          .where((p) => matchesSemester(p) && matchesSection(p))
          .toList();
      if (scoped.isEmpty && deptStudents.isNotEmpty) {
        scoped = deptStudents.where(matchesSemester).toList();
      }
    }

    final existingByPid = <String, Map<String, dynamic>>{};
    final existingBySid = <String, Map<String, dynamic>>{};
    for (final rec in existingRecords) {
      final pid = (rec['student_profile_id'] ?? '').toString().trim();
      final sid = (rec['student_id'] ?? '').toString().trim();
      if (pid.isNotEmpty) existingByPid[pid] = rec;
      if (sid.isNotEmpty) existingBySid[sid] = rec;
    }

    final seenPids = <String>{};
    final rows = <Map<String, dynamic>>[];
    for (final p in scoped) {
      seenPids.add(p.id.trim());
      final sid = (p.studentId ?? p.campusId).trim();
      final rec = existingByPid[p.id.trim()] ?? existingBySid[sid];
      rows.add(<String, dynamic>{
        'id': p.id,
        'name': p.name,
        'studentId': sid,
        'guardianPhone': p.emergencyPhone ?? '',
        'avatarText': p.name.isNotEmpty ? p.name[0].toUpperCase() : 'S',
        'checkInTime': (rec?['check_in_time'] ?? '--').toString(),
        'checkInMethod': (rec?['check_in_method'] ?? '--').toString(),
        'status': (rec?['status'] ?? 'unscanned').toString(),
      });
    }

    // Include any students who already checked in via QR/PIN even if outside default filter
    for (final rec in existingRecords) {
      final pid = (rec['student_profile_id'] ?? '').toString().trim();
      if (pid.isEmpty || seenPids.contains(pid)) continue;
      seenPids.add(pid);
      final name = (rec['student_name'] ?? 'Student').toString();
      rows.add(<String, dynamic>{
        'id': pid,
        'name': name,
        'studentId': (rec['student_id'] ?? pid).toString(),
        'guardianPhone': '',
        'avatarText': name.isNotEmpty ? name[0].toUpperCase() : 'S',
        'checkInTime': (rec['check_in_time'] ?? '--').toString(),
        'checkInMethod': (rec['check_in_method'] ?? 'QR').toString(),
        'status': (rec['status'] ?? 'present').toString(),
      });
    }

    return rows;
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

  @visibleForTesting
  static bool isOptionLiveNow(
    Map<String, dynamic> option, {
    DateTime? now,
  }) {
    final rawDow = option['dayOfWeek'] ?? option['day_of_week'];
    final dow = rawDow is int ? rawDow : int.tryParse(rawDow?.toString() ?? '');
    if (dow == null) return false;
    final ref = now ?? DateTime.now();
    // Dart DateTime.weekday: Mon=1..Sun=7 -> BdCalendar / Postgres: Sun=0..Sat=6
    final todayDow = ref.weekday % 7;
    if (dow != todayDow) return false;

    final startStr = (option['startTime'] ?? option['start_time'] ?? '').toString();
    final endStr = (option['endTime'] ?? option['end_time'] ?? '').toString();
    final startMin = AdminSystemSettingsData.parseTimeToMinutes(startStr);
    final endMin = AdminSystemSettingsData.parseTimeToMinutes(endStr);
    if (startMin == null || endMin == null || endMin <= startMin) return false;
    final nowMin = ref.hour * 60 + ref.minute;
    return nowMin >= startMin && nowMin <= endMin;
  }

  @override
  State<AttendanceHubScreen> createState() => _AttendanceHubScreenState();
}

class _AttendanceHubScreenState extends State<AttendanceHubScreen> {
  final Random _random = Random();
  int _activeTab = 0; // 0 = QR Hub, 1 = Manual Roll-Call, 2 = Corrections
  bool get _isGeneratingQr => _activeTab == 0;
  bool _isSessionLive = true;
  final bool _isRotating = true;
  int _rotationCount = 1;
  int _secondsLeft = 15;
  Timer? _rotationTimer;
  Timer? _clockTimer;
  bool _wasLiveWindowOpen = false;
  StreamSubscription<List<Map<String, dynamic>>>? _sessionsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _correctionsSub;

  String _selectedOptionKey = '';
  String _courseCode = '';
  String _courseTitle = '';
  String _courseDepartmentName = '';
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
  List<Map<String, dynamic>> _correctionRequests = const [];
  String? _loadError;

  Map<String, String>? get _selectedOption {
    if (_selectedOptionKey.isEmpty) return null;
    for (final opt in _courseOptions) {
      if (opt['key'] == _selectedOptionKey) return opt;
    }
    return null;
  }

  bool get _isSelectedOptionLiveNow {
    if (!SupabaseService.instance.isLiveMode) return true;
    final opt = _selectedOption;
    if (opt == null) return false;
    return AttendanceHubScreen.isOptionLiveNow(opt);
  }

  Map<String, String>? get _otherLiveOption {
    if (!SupabaseService.instance.isLiveMode) return null;
    for (final opt in _courseOptions) {
      if (opt['key'] == _selectedOptionKey) continue;
      if (AttendanceHubScreen.isOptionLiveNow(opt)) return opt;
    }
    return null;
  }

  void _selectCourseOption(Map<String, String> match) {
    final user = AuthController.instance.user;
    final nextRoster = _cachedDirectory.isNotEmpty
        ? AttendanceHubScreen.buildScopedRoster(
            directory: _cachedDirectory,
            teacher: user,
            courseCode: match['code']!,
            section: match['section']!,
            semesterName: match['semesterName'] ?? '',
            courseDepartmentName: match['departmentName'] ?? '',
            advisingSubmissions: _cachedAdvisingSubmissions,
          )
        : _roster;
    final liveNow = !SupabaseService.instance.isLiveMode ||
        AttendanceHubScreen.isOptionLiveNow(match);
    setState(() {
      _selectedOptionKey = match['key']!;
      _courseCode = match['code']!;
      _courseTitle = match['title']!;
      _courseDepartmentName = match['departmentName'] ?? '';
      _section = match['section']!;
      _semesterName = match['semesterName'] ?? '';
      _room = match['room']!;
      _roster = nextRoster;
      _isSessionLive = liveNow;
      _wasLiveWindowOpen = liveNow;
      if (liveNow) {
        _rotateTokenOnly();
      } else {
        _currentToken = '';
        _currentPin = '';
        _validTokens.clear();
      }
    });
    if (liveNow) {
      _syncSessionToSupabase();
    }
  }

  void _evaluateScheduleWindow() {
    if (!mounted || !SupabaseService.instance.isLiveMode) return;
    final liveNow = _isSelectedOptionLiveNow;
    if (liveNow) {
      if (!_wasLiveWindowOpen) {
        setState(() {
          _wasLiveWindowOpen = true;
          _isSessionLive = true;
          _rotateTokenOnly();
        });
        _syncSessionToSupabase();
      }
      return;
    }

    if (_wasLiveWindowOpen) {
      _wasLiveWindowOpen = false;
      final endedSessionId = _sessionId;
      setState(() {
        _isSessionLive = false;
        _currentToken = '';
        _currentPin = '';
        _validTokens.clear();
      });
      if (_courseCode.trim().isNotEmpty) {
        unawaited(
          SupabaseService.instance.endAttendanceSession(endedSessionId),
        );
      }
    }

    final otherLive = _otherLiveOption;
    if (otherLive != null) {
      _selectCourseOption(otherLive);
    }
  }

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
    _clockTimer?.cancel();
    if (UcAvatar.isTestMode || UcViewfinderScanner.isTestMode) return;
    if (!SupabaseService.instance.isLiveMode) return;

    _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _evaluateScheduleWindow();
    });

    _rotationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted ||
          !_isSessionLive ||
          !_isRotating ||
          !_isSelectedOptionLiveNow ||
          _courseCode.trim().isEmpty) {
        return;
      }
      if (_secondsLeft <= 1) {
        setState(() {
          _rotateTokenOnly();
        });
        _syncSessionToSupabase(tokenOnly: true);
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
        supabase.fetchStudentInquiries(
          teacherProfileId: SupabaseService.isValidUuid(uid) ? uid : null,
        ),
      ]);

      final fetchedByTeacher = results[0] as List<Map<String, dynamic>>;
      List<Map<String, dynamic>> routines = fetchedByTeacher;
      if (routines.isEmpty) {
        try {
          final allRoutines = await supabase.fetchClassRoutines();
          final myName = user.name.trim().toLowerCase();
          routines = allRoutines.where((r) {
            final tid = (r['teacher_id'] ?? '').toString().trim();
            final tName = (r['teacher_name'] ?? '').toString().trim().toLowerCase();
            return (SupabaseService.isValidUuid(uid) && tid == uid) ||
                (myName.isNotEmpty && tName == myName);
          }).toList();
        } catch (_) {}
      }
      final subjects = results[1] as List<Map<String, dynamic>>;
      final directory = results[2] as List<UserProfile>;
      final sessions = results[3] as List<Map<String, dynamic>>;
      final advisingSubs = results[4] as List<Map<String, dynamic>>;
      final inquiryRows = results[5] as List<Map<String, dynamic>>;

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
          'departmentName': (r['department_name'] ?? '').toString().trim(),
          'section': sec,
          'semesterName': (r['semester_name'] ?? '').toString().trim(),
          'room': (r['room'] ?? 'TBA').toString(),
          'dayOfWeek': (r['day_of_week'] ?? '').toString(),
          'startTime': (r['start_time'] ?? '').toString(),
          'endTime': (r['end_time'] ?? '').toString(),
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
            'departmentName': user.department,
            'section': 'Section A',
            'semesterName': (s['semester_name'] ?? '').toString().trim(),
            'room': 'Academic Room',
          });
        }
      }

      final activeOpt = AttendanceHubScreen.pickLiveOrNextRoutineOption(options);
      final activeCode = activeOpt?['code'] ?? '';
      final activeSection = activeOpt?['section'] ?? '';
      final activeSem = activeOpt?['semesterName'] ?? '';
      final activeDept = activeOpt?['departmentName'] ?? '';
      final activeShortSec = activeSection.replaceAll('Section ', '').trim();
      final now = DateTime.now();
      final todayYmd =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final initialSessionId = activeCode.isNotEmpty
          ? '$activeCode::Section ${activeShortSec.isEmpty ? 'A' : activeShortSec}::$todayYmd'
          : '';
      List<Map<String, dynamic>> existingRecs = const [];
      if (initialSessionId.isNotEmpty) {
        try {
          existingRecs =
              await supabase.fetchAttendanceRecords(sessionId: initialSessionId);
        } catch (_) {}
      }

      final studentRoster = AttendanceHubScreen.buildScopedRoster(
        directory: directory,
        teacher: user,
        courseCode: activeCode,
        section: activeSection,
        semesterName: activeSem,
        courseDepartmentName: activeDept,
        advisingSubmissions: advisingSubs,
        existingRecords: existingRecs,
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

      bool isCorrectionInquiry(Map<String, dynamic> r) {
        final subj = (r['subject'] ?? '').toString().toLowerCase();
        final type = (r['inquiry_type'] ?? '').toString().toLowerCase();
        if (!subj.contains('attendance correction') && type != 'medical') {
          return false;
        }
        final tid = (r['teacher_profile_id'] ?? '').toString().trim();
        final code = AdvisingEngine.normalizeCourseCode(
          (r['course_code'] ?? '').toString(),
        );
        return (SupabaseService.isValidUuid(uid) && tid == uid) ||
            (code.isNotEmpty && courseCodesSet.contains(code)) ||
            tid.isEmpty;
      }

      setState(() {
        _cachedDirectory = directory;
        _cachedAdvisingSubmissions = advisingSubs;
        _courseOptions = options;
        _correctionRequests = inquiryRows.where(isCorrectionInquiry).toList();
        if (activeOpt != null) {
          _selectedOptionKey = activeOpt['key']!;
          _courseCode = activeOpt['code']!;
          _courseTitle = activeOpt['title']!;
          _courseDepartmentName = activeOpt['departmentName'] ?? '';
          _section = activeOpt['section']!;
          _semesterName = activeOpt['semesterName'] ?? '';
          _room = activeOpt['room']!;
          if (_topicCtrl.text.trim().isEmpty) {
            _topicCtrl.text = 'Live Session';
          }
          _topic = _topicCtrl.text.trim();
          final liveNow = AttendanceHubScreen.isOptionLiveNow(activeOpt);
          _isSessionLive = liveNow;
          _wasLiveWindowOpen = liveNow;
          if (liveNow) {
            _rotateTokenOnly();
          } else {
            _currentToken = '';
            _currentPin = '';
            _validTokens.clear();
          }
        } else {
          _selectedOptionKey = '';
          _courseCode = '';
          _courseTitle = '';
          _courseDepartmentName = '';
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

      _correctionsSub?.cancel();
      _correctionsSub = supabase.streamStudentInquiries().listen((rows) {
        if (!mounted) return;
        setState(() {
          _correctionRequests = rows.where(isCorrectionInquiry).toList();
        });
      }, onError: (_) {});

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

      if (_courseCode.isNotEmpty && _isSelectedOptionLiveNow) {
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

  Future<void> _syncSessionToSupabase({bool tokenOnly = false}) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode ||
        supabase.client == null ||
        _courseCode.trim().isEmpty) {
      return;
    }
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    // Rolling 90-min session window so students never lose LIVE NOW on 15s token rotation.
    final expiresAtMs = DateTime.now().millisecondsSinceEpoch +
        const Duration(minutes: 90).inMilliseconds;

    try {
      if (tokenOnly) {
        await supabase.client!
            .from('attendance_sessions')
            .update({
              'current_token': _currentToken,
              'current_pin': _currentPin,
              'valid_tokens': _validTokens,
              'rotation_count': _rotationCount,
              'expires_at': expiresAtMs,
              'is_live': _isSessionLive,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', _sessionId);
        return;
      }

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

  Future<void> _decideCorrection(
    Map<String, dynamic> req, {
    required String decision, // 'present', 'excused', 'declined'
  }) async {
    final supabase = SupabaseService.instance;
    final reqId = (req['id'] ?? '').toString();
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _correctionRequests = _correctionRequests.map((r) {
          if (r['id'] == reqId) {
            return {
              ...r,
              'status': decision == 'declined' ? 'closed' : 'approved',
              'reply_text': decision == 'declined'
                  ? 'Request declined.'
                  : 'Approved as ${decision.toUpperCase()}.',
            };
          }
          return r;
        }).toList();
      });
      return;
    }

    try {
      final isApprove = decision == 'present' || decision == 'excused';
      final subj = (req['subject'] ?? '').toString();
      final dateMatch = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(subj);
      final targetDate = dateMatch?.group(1) ??
          DateTime.now().toIso8601String().split('T').first;
      final courseCode = (req['course_code'] ?? _courseCode).toString().trim();
      final studentPid = (req['student_profile_id'] ?? '').toString().trim();
      final studentId = (req['student_id'] ?? studentPid).toString().trim();
      final studentName = (req['student_name'] ?? 'Student').toString().trim();

      if (isApprove && SupabaseService.isValidUuid(studentPid) && courseCode.isNotEmpty) {
        final sessionKey = '$courseCode::Section $_shortSection::$targetDate';
        await supabase.upsertAttendanceRecords([
          {
            'session_id': sessionKey,
            'course_code': courseCode,
            'course_title': _courseTitle.isNotEmpty ? _courseTitle : courseCode,
            'section': 'Section $_shortSection',
            'date_str': targetDate,
            'student_profile_id': studentPid,
            'student_id': studentId,
            'student_name': studentName,
            'status': decision,
            'check_in_method': 'MANUAL',
            'checked_in_at': DateTime.now().toIso8601String(),
          },
        ]);
        // Acknowledge matching absent alert if one exists
        try {
          final alerts = await supabase.fetchAbsentAlerts(
            studentProfileId: studentPid,
            courseCode: courseCode,
            dateStr: targetDate,
          );
          for (final a in alerts) {
            final aid = (a['id'] ?? '').toString();
            if (aid.isNotEmpty) await supabase.acknowledgeAbsentAlert(aid);
          }
        } catch (_) {}
      }

      await supabase.client!.from('student_inquiries').update({
        'status': isApprove ? 'approved' : 'closed',
        'reply_text': isApprove
            ? 'Attendance updated to ${decision.toUpperCase()} for $targetDate.'
            : 'Correction request declined after attendance verification.',
        'replied_at': DateTime.now().toIso8601String(),
      }).eq('id', reqId);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isApprove
                ? 'Updated $studentName to ${decision.toUpperCase()}.'
                : 'Correction request declined.',
          ),
        ),
      );
      await _loadLiveHub();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to process correction: $e')),
      );
    }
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
    _clockTimer?.cancel();
    _sessionsSub?.cancel();
    _correctionsSub?.cancel();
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
          widget.embedded
              ? MediaQuery.paddingOf(context).bottom + 116
              : MediaQuery.paddingOf(context).bottom + 24,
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
                          if (!_isSessionLive &&
                              SupabaseService.instance.isLiveMode &&
                              !_isSelectedOptionLiveNow) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'QR attendance is only available during your scheduled class time.',
                                ),
                              ),
                            );
                            return;
                          }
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
                  if (_courseOptions
                          .map((o) => o['section'] ?? '')
                          .where((s) => s.trim().isNotEmpty)
                          .toSet()
                          .length >
                      1) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: (_courseOptions
                              .map((o) => (o['section'] ?? '').trim())
                              .where((s) => s.isNotEmpty)
                              .toSet()
                              .toList()
                            ..sort())
                          .map((sec) {
                        final isSelected =
                            AdvisingEngine.deriveSectionSlug(_section) ==
                                AdvisingEngine.deriveSectionSlug(sec);
                        return ChoiceChip(
                          selected: isSelected,
                          label: Text(sec, style: const TextStyle(fontSize: 12)),
                          onSelected: (_) {
                            final match = AttendanceHubScreen
                                .resolveOptionForSection(
                              _courseOptions,
                              sec,
                              currentCode: _courseCode,
                            );
                            if (match == null) return;
                            final user = AuthController.instance.user;
                            final nextRoster = _cachedDirectory.isNotEmpty
                                ? AttendanceHubScreen.buildScopedRoster(
                                    directory: _cachedDirectory,
                                    teacher: user,
                                    courseCode: match['code']!,
                                    section: match['section']!,
                                    semesterName: match['semesterName'] ?? '',
                                    courseDepartmentName:
                                        match['departmentName'] ?? '',
                                    advisingSubmissions:
                                        _cachedAdvisingSubmissions,
                                  )
                                : _roster;
                            setState(() {
                              _selectedOptionKey = match['key']!;
                              _courseCode = match['code']!;
                              _courseTitle = match['title']!;
                              _courseDepartmentName =
                                  match['departmentName'] ?? '';
                              _section = match['section']!;
                              _semesterName = match['semesterName'] ?? '';
                              _room = match['room']!;
                              _roster = nextRoster;
                              _rotateTokenOnly();
                            });
                            _syncSessionToSupabase();
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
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
                        _selectCourseOption(match);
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
                  UcSegmentedTabs(
                    tabs: [
                      'QR Hub',
                      'Roll-Call',
                      'Requests (${_correctionRequests.where((r) => (r['status'] ?? 'open').toString() == 'open').length})',
                    ],
                    selectedIndex: _activeTab,
                    onSelected: (idx) => setState(() => _activeTab = idx),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            if (_isGeneratingQr) ...[
              // QR Hub Display
              if (SupabaseService.instance.isLiveMode && !_isSelectedOptionLiveNow)
                UcCard(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: colors.line),
                        ),
                        child: Icon(
                          Icons.lock_clock_outlined,
                          size: 26,
                          color: colors.fgMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'QR Attendance Locked Outside Class Time',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        () {
                          final opt = _selectedOption;
                          final st = (opt?['startTime'] ?? '').trim();
                          final et = (opt?['endTime'] ?? '').trim();
                          final rawDow = int.tryParse(opt?['dayOfWeek'] ?? '');
                          const shortDays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
                          if (st.isNotEmpty && et.isNotEmpty) {
                            final dayLabel = (rawDow != null && rawDow >= 0 && rawDow < 7)
                                ? '${shortDays[rawDow]} • '
                                : '';
                            return 'Scheduled: $dayLabel$st – $et. QR activates automatically at class time and stops when class ends.';
                          }
                          return 'QR and PIN activate automatically during your scheduled class slot and stop when class ends.';
                        }(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.fgMuted,
                        ),
                      ),
                      if (_otherLiveOption != null) ...[
                        const SizedBox(height: AppSpacing.lg),
                        UcButton(
                          label:
                              'Switch to Live Class (${_otherLiveOption!['code']})',
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          onPressed: () => _selectCourseOption(_otherLiveOption!),
                        ),
                      ],
                    ],
                  ),
                )
              else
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
                                    _syncSessionToSupabase(tokenOnly: true);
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
            ] else if (_activeTab == 1) ...[
              // Manual Roster List
              if (_roster.isEmpty)
                UcCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    children: [
                      const UcEmptyState(
                        icon: Icons.groups_outlined,
                        title: 'No students matched this section',
                        subtitle:
                            'Students who scan the QR code or enter the PIN will appear automatically. You can also load all students in this department.',
                      ),
                      if (_cachedDirectory.any((p) => p.role == UserRole.student)) ...[
                        const SizedBox(height: AppSpacing.md),
                        UcButton(
                          label: 'Load All Dept Students',
                          variant: UcButtonVariant.outline,
                          icon: const Icon(Icons.group_add_outlined, size: 18),
                          onPressed: () {
                            final allDept = AttendanceHubScreen.buildScopedRoster(
                              directory: _cachedDirectory,
                              teacher: AuthController.instance.user,
                              courseCode: _courseCode,
                              section: _section,
                              semesterName: _semesterName,
                              courseDepartmentName: _courseDepartmentName,
                              includeAllDeptStudents: true,
                              advisingSubmissions: _cachedAdvisingSubmissions,
                            );
                            setState(() => _roster = allDept);
                            _syncSessionToSupabase();
                          },
                        ),
                      ],
                    ],
                  ),
                )
              else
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
            ] else ...[
              // Attendance Correction Requests Tab
              if (_correctionRequests.isEmpty)
                const UcEmptyState.card(
                  icon: Icons.rule_folder_outlined,
                  title: 'No correction requests',
                  subtitle:
                      'Student attendance correction and medical excusal requests will appear here.',
                )
              else
                ..._correctionRequests.map((req) {
                  final status = (req['status'] ?? 'open').toString().toLowerCase();
                  final isOpen = status == 'open';
                  return Padding(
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
                                  '${req['student_name'] ?? 'Student'} • ${req['course_code'] ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: colors.fg,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              UcBadge(
                                label: status.toUpperCase(),
                                variant: status == 'approved'
                                    ? UcBadgeVariant.success
                                    : (status == 'closed'
                                        ? UcBadgeVariant.danger
                                        : UcBadgeVariant.warning),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            (req['subject'] ?? '').toString(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            (req['message'] ?? '').toString(),
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                          if (isOpen) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                UcButton(
                                  label: 'Approve Present',
                                  height: 44,
                                  onPressed: () =>
                                      _decideCorrection(req, decision: 'present'),
                                ),
                                UcButton(
                                  label: 'Excused',
                                  variant: UcButtonVariant.outline,
                                  height: 44,
                                  onPressed: () =>
                                      _decideCorrection(req, decision: 'excused'),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                  ),
                                  onPressed: () =>
                                      _decideCorrection(req, decision: 'declined'),
                                  child: Text(
                                    'Decline',
                                    style: TextStyle(color: colors.danger),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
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
