import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/presence_status.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_animated_counter.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_viewfinder_scanner.dart';
import '../../../widgets/shell/adaptive_portal_shell.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../messages/screens/chat_thread_screen.dart';
import '../../student/screens/notice_detail_screen.dart';
import '../../student/screens/student_attendance_screen.dart';

class StudentDashboardScreen extends StatefulWidget {
  final ValueChanged<String>? onNavigate;

  const StudentDashboardScreen({super.key, this.onNavigate});

  static double parseGradePoint(Map<String, dynamic> row) {
    final raw = row['gpa'] ?? row['grade_point'];
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? 0.0;
  }

  static DateTime? parseExpiresAt(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      final ms = raw.toInt();
      if (ms > 0) return DateTime.fromMillisecondsSinceEpoch(ms);
      return null;
    }
    final str = raw.toString().trim();
    if (str.isEmpty) return null;
    final numericMs = int.tryParse(str);
    if (numericMs != null && numericMs > 0) {
      return DateTime.fromMillisecondsSinceEpoch(numericMs);
    }
    return DateTime.tryParse(str);
  }

  static String _normalizeSectionToken(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ')
        .trim();
    if (cleaned.isEmpty || cleaned == 'all' || cleaned == 'all sections') {
      return 'all';
    }
    final courseSecMatch = RegExp(r'-sec-([a-z0-9-]+)$').firstMatch(cleaned);
    if (courseSecMatch != null) {
      return AdvisingEngine.deriveSectionSlug(courseSecMatch.group(1)!);
    }
    return AdvisingEngine.deriveSectionSlug(cleaned);
  }

  @visibleForTesting
  static List<Map<String, dynamic>> filterStudentLiveSessions({
    required List<Map<String, dynamic>> sessions,
    required UserProfile user,
    List<RoutineSlot> routines = const [],
    List<Map<String, dynamic>> subjects = const [],
    Map<String, String> advisedSectionsByCourse = const {},
    DateTime? now,
  }) {
    final checkTime = now ?? DateTime.now();
    final userDeptId = (user.departmentId ?? '').trim();
    final userDeptCode = (user.departmentCode ?? '').trim().toUpperCase();
    final userSemId = (user.semesterId ?? '').trim();
    final userSemName = (user.semesterName ?? '').trim().toLowerCase();
    final userSection = (user.sectionName ?? '').trim();

    final normalizedAdvised = <String, String>{};
    advisedSectionsByCourse.forEach((k, v) {
      final norm = AdvisingEngine.normalizeCourseCode(k);
      if (norm.isNotEmpty) {
        normalizedAdvised[norm] = v.trim();
      }
    });

    final allowedCodes = <String>{};
    if (normalizedAdvised.isNotEmpty) {
      allowedCodes.addAll(normalizedAdvised.keys);
    } else {
      for (final slot in routines) {
        final norm = AdvisingEngine.normalizeCourseCode(slot.courseCode);
        if (norm.isNotEmpty) allowedCodes.add(norm);
      }
      final semSubjects = <String>{};
      final allDeptSubjects = <String>{};
      for (final s in subjects) {
        final norm = AdvisingEngine.normalizeCourseCode(
          (s['code'] ?? '').toString(),
        );
        if (norm.isEmpty) continue;
        allDeptSubjects.add(norm);
        final sSemId = (s['semester_id'] ?? '').toString().trim();
        final sSemName = (s['semester_name'] ?? '').toString().trim().toLowerCase();
        final matchesSem = (userSemId.isNotEmpty && sSemId == userSemId) ||
            (userSemName.isNotEmpty && sSemName == userSemName);
        if (matchesSem) {
          semSubjects.add(norm);
        }
      }
      if (semSubjects.isNotEmpty) {
        allowedCodes.addAll(semSubjects);
      } else {
        allowedCodes.addAll(allDeptSubjects);
      }
    }

    if (allowedCodes.isEmpty && userDeptId.isEmpty && userDeptCode.isEmpty) {
      return const [];
    }

    final filtered = <Map<String, dynamic>>[];
    for (final r in sessions) {
      if (r['is_live'] != true) continue;
      final expiresAt = parseExpiresAt(r['expires_at']);
      final updatedAt = parseExpiresAt(r['updated_at']);
      final recentlyUpdated = updatedAt != null &&
          checkTime.difference(updatedAt).inMinutes.abs() <= 180;
      if (expiresAt != null && !expiresAt.isAfter(checkTime) && !recentlyUpdated) {
        continue;
      }

      final sessDeptId = (r['department_id'] ?? '').toString().trim();
      if (sessDeptId.isNotEmpty &&
          userDeptId.isNotEmpty &&
          sessDeptId != userDeptId) {
        continue;
      }

      final code = AdvisingEngine.normalizeCourseCode(
        (r['course_code'] ?? '').toString(),
      );
      if (allowedCodes.isNotEmpty) {
        if (code.isEmpty || !allowedCodes.contains(code)) continue;
      } else {
        if (userDeptId.isEmpty && sessDeptId.isNotEmpty) {
          continue;
        }
        if (sessDeptId.isEmpty &&
            (userDeptCode.isEmpty || !code.startsWith(userDeptCode))) {
          continue;
        }
        if (userDeptId.isEmpty &&
            (userDeptCode.isEmpty || !code.startsWith(userDeptCode))) {
          continue;
        }
      }

      final sessSection = (r['section'] ?? '').toString().trim();
      final sessToken = _normalizeSectionToken(sessSection);
      final advisedSection = normalizedAdvised[code];
      if (advisedSection != null && advisedSection.isNotEmpty) {
        final advisedToken = _normalizeSectionToken(advisedSection);
        if (sessSection.isNotEmpty &&
            sessToken != 'all' &&
            advisedToken != 'all' &&
            sessToken != advisedToken) {
          continue;
        }
      } else if (userSection.isNotEmpty && sessSection.isNotEmpty) {
        final userToken = _normalizeSectionToken(userSection);
        if (sessToken != 'all' &&
            userToken != 'all' &&
            sessToken != userToken) {
          continue;
        }
      }

      filtered.add(r);
    }
    return filtered;
  }

  @visibleForTesting
  static ({double cgpa, double earnedCredits}) computeLiveDashboardAcademics({
    required List<Map<String, dynamic>> grades,
    List<Map<String, dynamic>> examTerms = const [],
    String gradingScale = 'cgpa_4',
    double fallbackCgpa = 0.0,
  }) {
    final unpublishedTermIds = <String>{};
    final unpublishedTermNames = <String>{};
    for (final t in examTerms) {
      if (t['is_published'] == false) {
        final tid = SchemaNormalizer.normalizeExamTermId(t['id']);
        if (tid != null) unpublishedTermIds.add(tid);
        final tName = (t['name'] ?? '').toString().trim().toLowerCase();
        if (tName.isNotEmpty) unpublishedTermNames.add(tName);
      }
    }

    final idsByLowerName = <String, Set<String>>{};
    for (final t in examTerms) {
      final tid = SchemaNormalizer.normalizeExamTermId(t['id']);
      final tName = (t['name'] ?? '').toString().trim().toLowerCase();
      if (tid != null && tid.isNotEmpty && tName.isNotEmpty) {
        idsByLowerName.putIfAbsent(tName, () => <String>{}).add(tid);
      }
    }
    final uniqueTermIdByName = <String, String>{
      for (final entry in idsByLowerName.entries)
        if (entry.value.length == 1) entry.key: entry.value.first,
    };

    final gradedEntries = <BdSubjectScoreEntry>[];
    final termGroups = <String, List<BdSubjectScoreEntry>>{};
    for (final g in grades) {
      final isSubmitted = g['is_submitted'] == true || g['isSubmitted'] == true;
      if (!isSubmitted) continue;
      final nestedTerm = g['exam_terms'];
      if (nestedTerm is Map && nestedTerm['is_published'] == false) {
        continue;
      }

      final termId = SchemaNormalizer.normalizeExamTermId(g);
      final termName = (g['exam_term_name'] ?? g['examTermName'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      if (termId != null && unpublishedTermIds.contains(termId)) continue;
      if (termId == null &&
          termName.isNotEmpty &&
          unpublishedTermNames.contains(termName)) {
        continue;
      }

      final letter = (g['letter_grade'] ?? g['letterGrade'] ?? g['grade'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      if (letter == 'IP' || letter == 'NOT GRADED') continue;
      final gp = StudentDashboardScreen.parseGradePoint(g);
      final cr = SchemaNormalizer.credit(
        g,
        fallback: gradingScale == 'gpa_5' ? 0.0 : 3.0,
      );
      final passedComponents = g['passed_components'] != false &&
          g['cq_passed'] != false &&
          g['mcq_passed'] != false &&
          g['practical_passed'] != false;

      final entry = BdSubjectScoreEntry(
        courseCode: SchemaNormalizer.subjectCode(g, normalize: false),
        courseTitle: SchemaNormalizer.subjectTitle(g),
        totalMarks: SchemaNormalizer.finiteDouble(
          g['total'] ?? g['total_marks'] ?? g['marks'],
        ),
        gpa: gp,
        letterGrade: letter.isNotEmpty
            ? letter
            : GradingEngine.letterGradeFromGpa(
                gp,
                isGpa5: gradingScale == 'gpa_5',
              ),
        isOptionalSubject: g['is_optional_subject'] == true,
        passedComponents: passedComponents,
        credits: cr,
      );
      gradedEntries.add(entry);

      final rawSem =
          (g['semester_name'] ?? g['semesterName'] ?? '').toString().trim();
      final semPart = rawSem.isEmpty ? 'default-sem' : rawSem.toLowerCase();
      final String termPart;
      if (termId != null && termId.isNotEmpty) {
        termPart = termId;
      } else if (termName.isNotEmpty &&
          uniqueTermIdByName.containsKey(termName)) {
        termPart = uniqueTermIdByName[termName]!;
      } else if (termName.isNotEmpty) {
        termPart = 'name:$termName';
      } else {
        termPart = 'default-term';
      }
      final termKey = '$semPart::$termPart';
      termGroups.putIfAbsent(termKey, () => <BdSubjectScoreEntry>[]).add(entry);
    }

    // Deduplicate retakes / grade improvements by normalized course code (keep best GP attempt).
    final bestAttemptByCode = <String, BdSubjectScoreEntry>{};
    for (final entry in gradedEntries) {
      final normCode =
          entry.courseCode.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
      final key = normCode.isEmpty
          ? entry.courseTitle.trim().toUpperCase()
          : normCode;
      final prev = bestAttemptByCode[key];
      if (prev == null) {
        bestAttemptByCode[key] = entry;
      } else {
        final prevEff = prev.passedComponents ? prev.gpa : 0.0;
        final nextEff = entry.passedComponents ? entry.gpa : 0.0;
        if (nextEff >= prevEff) {
          bestAttemptByCode[key] = entry;
        }
      }
    }
    final dedupedEntries = bestAttemptByCode.values.toList();
    var earnedCredits = 0.0;
    for (final entry in dedupedEntries) {
      if (entry.gpa > 0 && entry.letterGrade != 'F' && entry.passedComponents) {
        earnedCredits += entry.credits >= 0 ? entry.credits : 0.0;
      }
    }

    if (dedupedEntries.isEmpty) {
      return (cgpa: fallbackCgpa, earnedCredits: 0.0);
    }
    if (gradingScale == 'gpa_5') {
      final termGpas = termGroups.values
          .map((bucket) => GradingEngine.calculateBdCombinedGpa(bucket).finalGpa)
          .toList();
      final finalGpa = termGpas.length == 1
          ? termGpas.first
          : double.parse(
              (termGpas.reduce((a, b) => a + b) / termGpas.length)
                  .toStringAsFixed(2),
            );
      return (cgpa: finalGpa, earnedCredits: earnedCredits);
    }
    final summary = GradingEngine.calculateSummaryByScale(
      dedupedEntries,
      scale: gradingScale,
    );
    return (cgpa: summary.finalGpa, earnedCredits: earnedCredits);
  }

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen>
    with SingleTickerProviderStateMixin {
  AnimationController? _radarController;
  Timer? _countdownTimer;
  int _secondsRemaining = 0;
  bool _hasLiveLecture = false;

  // Live Mode state
  List<Map<String, dynamic>> _liveSessions = const [];
  List<Map<String, dynamic>> _liveGrades = const [];
  List<Map<String, dynamic>> _examTerms = const [];
  List<Map<String, dynamic>> _attendanceRecords = const [];
  List<Map<String, dynamic>> _deptSubjects = const [];
  Set<String> _advisedCourseCodes = const {};
  Map<String, String> _advisedSections = const {};
  double _totalDegreeCredits = 0.0;
  String _gradingScale = 'cgpa_4';
  String? _loadError;
  List<RoutineSlot> _liveRoutines = const [];
  List<NoticeItem> _liveNotices = const [];
  List<Conversation> _liveConversations = const [];
  List<UserProfile> _directory = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _sessionsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _gradesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _dmSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _initLiveStreams();
    }

    // Safety check: Avoid infinite animation/timer in test environments
    if (!UcAvatar.isTestMode && !UcViewfinderScanner.isTestMode) {
      _radarController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      )..repeat(reverse: true);

      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() {
          if (_secondsRemaining > 0) {
            _secondsRemaining--;
          } else {
            _hasLiveLecture = false;
            if (!SupabaseService.instance.isLiveMode) {
              timer.cancel();
            }
          }
        });
      });
    }
  }

  Future<void> _initLiveStreams() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    _sessionsSub?.cancel();
    _sessionsSub = supabase.streamAttendanceSessions().listen((rows) {
      if (!mounted) return;
      _applyLiveSessions(rows);
    }, onError: (e) {
      if (!mounted) return;
      setState(() => _loadError ??= 'Live session sync error: $e');
    });

    _gradesSub?.cancel();
    _gradesSub = supabase
        .streamStudentGrades(studentProfileId: uid)
        .listen((rows) {
      if (!mounted) return;
      setState(() => _liveGrades = rows);
    }, onError: (e) {
      if (!mounted) return;
      setState(() => _loadError ??= 'Grades sync error: $e');
    });

    _noticesSub?.cancel();
    _noticesSub = supabase.streamNotices().listen((rows) {
      if (!mounted) return;
      final currentUser = AuthController.instance.user;
      final targeted = rows
          .where((r) {
            final st =
                (r['status'] ?? 'published').toString().trim().toLowerCase();
            if (st == 'draft' || st == 'archived') return false;
            if (r['is_published'] == false) return false;
            return SupabaseService.isNoticeTargetedToUser(r, currentUser);
          })
          .map(NoticeItem.fromSupabase)
          .toList();
      setState(() {
        _liveNotices = targeted;
      });
    }, onError: (e) {
      if (!mounted) return;
      setState(() => _loadError ??= 'Notices sync error: $e');
    });

    if (uid.isNotEmpty) {
      _dmSub?.cancel();
      _dmSub = supabase.streamDirectMessages(uid).listen((rows) {
        if (!mounted) return;
        _rebuildLiveConversations(rows, uid);
      }, onError: (e) {
        if (!mounted) return;
        setState(() => _loadError ??= 'Messages sync error: $e');
      });
    }

    await _refreshLiveData();
  }

  void _applyLiveSessions(List<Map<String, dynamic>> rows) {
    final user = AuthController.instance.user;
    final active = StudentDashboardScreen.filterStudentLiveSessions(
      sessions: rows,
      user: user,
      routines: _liveRoutines,
      subjects: _deptSubjects,
      advisedSectionsByCourse: _advisedSections,
    );
    var remaining = 0;
    var hasActive = false;
    if (active.isNotEmpty) {
      final expiresAt =
          StudentDashboardScreen.parseExpiresAt(active.first['expires_at']);
      if (expiresAt != null) {
        remaining = expiresAt.difference(DateTime.now()).inSeconds;
        hasActive = remaining > 0;
      } else {
        remaining = 30 * 60;
        hasActive = true;
      }
    }
    setState(() {
      _liveSessions = hasActive ? active : const [];
      _hasLiveLecture = hasActive;
      _secondsRemaining = hasActive ? remaining : 0;
    });
  }

  Future<void> _refreshLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    if (mounted) {
      setState(() => _loadError = null);
    }

    try {
      final results = await Future.wait([
        supabase.fetchAttendanceSessions(activeOnly: true),
        supabase.fetchClassRoutines(
          departmentName:
              user.department.isNotEmpty && user.department != 'General'
                  ? user.department
                  : null,
          semesterName: user.semesterName,
        ),
        supabase.fetchStudentGrades(studentProfileId: uid),
        supabase.fetchAttendanceRecords(studentProfileId: uid),
        supabase.fetchNotices(),
        supabase.getCampusDirectory(),
        if (uid.isNotEmpty)
          supabase.fetchDirectMessages(uid)
        else
          Future.value(const <Map<String, dynamic>>[]),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.fetchAdvisingSubmissions(studentProfileId: uid),
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchSemesters(departmentId: user.departmentId),
        supabase.fetchExamTerms(),
      ]);
      if (!mounted) return;

      final sessionRows = results[0] as List<Map<String, dynamic>>;
      final routineRows = results[1] as List<Map<String, dynamic>>;
      final gradeRows = results[2] as List<Map<String, dynamic>>;
      final attRows = results[3] as List<Map<String, dynamic>>;
      final noticeRows = results[4] as List<Map<String, dynamic>>;
      _directory = results[5] as List<UserProfile>;
      final dmRows = results[6] as List<Map<String, dynamic>>;
      final subjectRows = results[7] as List<Map<String, dynamic>>;
      final advisingRows = results[8] as List<Map<String, dynamic>>;
      final departments = results[9] as List<Map<String, dynamic>>;
      final programs = results[10] as List<Map<String, dynamic>>;
      final semesters = results[11] as List<Map<String, dynamic>>;
      final examTerms = results[12] as List<Map<String, dynamic>>;

      Map<String, dynamic>? dept;
      for (final d in departments) {
        final dId = (d['id'] ?? '').toString().trim();
        final dCode = (d['code'] ?? '').toString().trim().toLowerCase();
        final dName = (d['name'] ?? '').toString().trim().toLowerCase();
        if ((user.departmentId ?? '').trim().isNotEmpty &&
            dId == user.departmentId!.trim()) {
          dept = d;
          break;
        }
        if ((user.departmentCode ?? '').trim().isNotEmpty &&
            dCode == user.departmentCode!.trim().toLowerCase()) {
          dept = d;
          break;
        }
        if (user.department.trim().isNotEmpty &&
            dName == user.department.trim().toLowerCase()) {
          dept = d;
          break;
        }
      }

      final program = AdvisingEngine.resolveStudentProgram(
        programs,
        userProgramId: user.programId,
        department: dept,
      );
      final scale = resolveEffectiveGradingScaleFromMap(
        program: program,
        department: dept,
        gradeRows: gradeRows,
      );
      final rawDeptMode = (dept?['credit_mode'] ?? '').toString().trim();
      final rawProgMode =
          (program?['default_credit_mode'] ?? '').toString().trim();
      final effectiveMode =
          (rawDeptMode.isNotEmpty && rawDeptMode != 'inherit')
              ? rawDeptMode
              : rawProgMode;
      final deptMaxCr = dept?['max_credits'] is num
          ? (dept!['max_credits'] as num).toDouble()
          : double.tryParse(dept?['max_credits']?.toString() ?? '');
      final progMaxCr = program?['max_credits'] is num
          ? (program!['max_credits'] as num).toDouble()
          : double.tryParse(program?['max_credits']?.toString() ?? '');
      final creditsPerTerm = deptMaxCr ?? progMaxCr ?? 18.0;

      double totalDegreeCredits = 0.0;
      if (scale != 'gpa_5' && !(effectiveMode == 'closed' && creditsPerTerm <= 0)) {
        final deptSemCount = dept?['total_semesters'] is num
            ? (dept!['total_semesters'] as num).toInt()
            : int.tryParse(dept?['total_semesters']?.toString() ?? '');
        final progTerms = program?['term_labels'] is List
            ? (program!['term_labels'] as List).length
            : 0;
        final semCount = deptSemCount ??
            (semesters.isNotEmpty
                ? semesters.length
                : (progTerms > 0 ? progTerms : 8));
        if (creditsPerTerm > 0) {
          totalDegreeCredits = semCount * creditsPerTerm;
        }
      }

      final activeAdvising = advisingRows.where((r) {
        final st = (r['status'] ?? '').toString().toLowerCase();
        return st == 'approved' || st == 'submitted';
      }).toList();
      final advisedCodes = <String>{};
      final advisedSecs = <String, String>{};
      if (activeAdvising.isNotEmpty) {
        final preferred = activeAdvising.firstWhere(
          (r) => (r['status'] ?? '').toString().toLowerCase() == 'approved',
          orElse: () => activeAdvising.first,
        );
        final parsed = AdvisingSubmission.fromSupabase(preferred);
        for (final item in parsed.items) {
          final norm = AdvisingEngine.normalizeCourseCode(item.courseCode);
          if (norm.isNotEmpty) {
            advisedCodes.add(norm);
            if (item.sectionId.trim().isNotEmpty) {
              advisedSecs[norm] = item.sectionId.trim();
            }
          }
        }
      }

      final targetedNotices = noticeRows
          .where((r) {
            final st =
                (r['status'] ?? 'published').toString().trim().toLowerCase();
            if (st == 'draft' || st == 'archived') return false;
            if (r['is_published'] == false) return false;
            return SupabaseService.isNoticeTargetedToUser(r, user);
          })
          .map(NoticeItem.fromSupabase)
          .toList();

      setState(() {
        _liveRoutines = routineRows.map(RoutineSlot.fromSupabase).toList();
        _liveGrades = gradeRows;
        _examTerms = examTerms;
        _attendanceRecords = attRows;
        _liveNotices = targetedNotices;
        _deptSubjects = subjectRows;
        _advisedCourseCodes = advisedCodes;
        _advisedSections = advisedSecs;
        _gradingScale = scale;
        _totalDegreeCredits = totalDegreeCredits;
        _loadError = null;
      });
      _applyLiveSessions(sessionRows);
      if (uid.isNotEmpty) {
        _rebuildLiveConversations(dmRows, uid);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Unable to refresh dashboard: $e');
    }
  }

  void _rebuildLiveConversations(List<Map<String, dynamic>> rows, String uid) {
    final byPeer = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final senderId = (row['sender_id'] ?? '').toString();
      final recipientId = (row['recipient_id'] ?? '').toString();
      if (senderId.isEmpty || recipientId.isEmpty) continue;
      final peerId = senderId == uid ? recipientId : senderId;
      byPeer.putIfAbsent(peerId, () => <Map<String, dynamic>>[]).add(row);
    }

    final dirById = {for (final p in _directory) p.id: p};
    final built = <({Conversation conv, DateTime latestAt})>[];
    byPeer.forEach((peerId, msgs) {
      msgs.sort((a, b) {
        final da = DateTime.tryParse((a['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final db = DateTime.tryParse((b['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return da.compareTo(db);
      });
      final latest = msgs.last;
      final profile = dirById[peerId];
      final fallbackName = (latest['sender_id'] == uid
              ? latest['recipient_name']
              : latest['sender_name'])
          ?.toString();
      final peerName = (profile?.name.isNotEmpty ?? false)
          ? profile!.name
          : (fallbackName?.isNotEmpty == true ? fallbackName! : 'Campus Member');
      final body = (latest['body'] ?? '').toString().trim();
      final threadId = (latest['thread_id'] ?? '').toString().isNotEmpty
          ? latest['thread_id'].toString()
          : SupabaseService.buildCanonicalThreadId(uid, peerId);
      final latestAt =
          DateTime.tryParse((latest['created_at'] ?? '').toString()) ??
              DateTime.fromMillisecondsSinceEpoch(0);
      built.add((
        latestAt: latestAt,
        conv: Conversation(
          id: peerId,
          peerId: peerId,
          threadId: threadId,
          peerName: peerName,
          peerRole: profile?.designation ?? profile?.role.label ?? 'Campus Peer',
          avatar: profile?.avatarUrl ?? '',
          lastMessage: body.isNotEmpty ? body : '📎 Attachment',
          timestamp: _formatConversationTime(latestAt),
          unreadCount: msgs
              .where((m) => m['recipient_id'] == uid && m['is_read'] != true)
              .length,
          isOnline: PresenceStatus.fromRaw(
            profile?.availabilityStatus,
            role: profile?.role,
          ).isOnline,
          peerPresenceStatus: PresenceStatus.fromRaw(
            profile?.availabilityStatus,
            role: profile?.role,
          ).toDbValue(),
        ),
      ));
    });
    built.sort((a, b) => b.latestAt.compareTo(a.latestAt));
    setState(() {
      _liveConversations = built.map((e) => e.conv).toList();
    });
  }

  @override
  void dispose() {
    _sessionsSub?.cancel();
    _gradesSub?.cancel();
    _noticesSub?.cancel();
    _dmSub?.cancel();
    _radarController?.dispose();
    _countdownTimer?.cancel();
    super.dispose();
  }

  double get _computedCgpa {
    if (_liveGrades.isEmpty) return AuthController.instance.user.cgpa ?? 0.0;
    return StudentDashboardScreen.computeLiveDashboardAcademics(
      grades: _liveGrades,
      examTerms: _examTerms,
      gradingScale: _gradingScale,
      fallbackCgpa: AuthController.instance.user.cgpa ?? 0.0,
    ).cgpa;
  }

  double get _earnedCredits {
    if (_liveGrades.isEmpty) return 0.0;
    return StudentDashboardScreen.computeLiveDashboardAcademics(
      grades: _liveGrades,
      examTerms: _examTerms,
      gradingScale: _gradingScale,
      fallbackCgpa: AuthController.instance.user.cgpa ?? 0.0,
    ).earnedCredits;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isLive = SupabaseService.instance.isLiveMode;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => ListenableBuilder(
        listenable: AuthController.instance,
        builder: (context, _) {
        final user = AuthController.instance.user;
        final firstName = user.name.trim().split(' ').first;
        final hour = DateTime.now().hour;
        final timeSalutation = hour < 12
            ? 'Good Morning'
            : hour < 17
                ? 'Good Afternoon'
                : 'Good Evening';
        final greeting = firstName.isNotEmpty
            ? '$timeSalutation, $firstName'
            : timeSalutation;
        final deptLabel = (user.departmentCode?.isNotEmpty == true)
            ? user.departmentCode!
            : user.department;
        final semLabel = user.semesterName ?? user.batch ?? '';
        final metaParts = [deptLabel, semLabel]
            .where((s) => s.trim().isNotEmpty)
            .toList();
        final metaLine =
            metaParts.isNotEmpty ? metaParts.join(' • ') : 'Enrolled';
        final statusLabel = user.accountStatus.isNotEmpty
            ? user.accountStatus.toUpperCase()
            : 'ACTIVE';

        return RefreshIndicator(
          color: colors.brand,
          onRefresh: () async {
            if (isLive) {
              await _refreshLiveData();
              await AuthController.instance.refreshProfile();
            } else {
              await Future.delayed(const Duration(milliseconds: 300));
            }
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppSpacing.lg),
                      if (_loadError != null) ...[
                        UcCard(
                          backgroundColor: colors.dangerSoft,
                          borderColor: colors.danger,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.error_outline,
                                  size: 18, color: colors.danger),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  _loadError!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.danger,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _refreshLiveData,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      // Greeting & Program Meta
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  greeting,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w600,
                                    color: colors.fg,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  metaLine,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: colors.fgMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: colors.successSoft,
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: colors.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: colors.success,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // 1. Live Hero Card
                      _buildLiveHeroCard(context, colors),

                      const SizedBox(height: AppSpacing.lg),

                      // 2. Quick Action Strip
                      _buildQuickActionStrip(context, colors),

                      const SizedBox(height: AppSpacing.xl),

                      // 3. 2x2 Bento KPI Grid
                      _buildKpiBentoGrid(context, colors),

                      const SizedBox(height: AppSpacing.xxl),

                      // 4. Today's Routine Preview
                      _buildTodayRoutineSection(context, colors),

                      const SizedBox(height: AppSpacing.xxl),

                      // 5. Pinned Campus Notices Preview
                      _buildNoticesPreview(context, colors),

                      const SizedBox(height: AppSpacing.xxl),

                      // 6. Direct Messages Preview
                      _buildRecentMessagesSection(context, colors),

                      const SizedBox(height: 96),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
    );
  }

  Widget _buildLiveHeroCard(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    if (!_hasLiveLecture) {
      return _buildFallbackHeroCard(context, colors);
    }

    final liveRow = isLive && _liveSessions.isNotEmpty ? _liveSessions.first : null;
    if (liveRow == null) {
      return _buildFallbackHeroCard(context, colors);
    }
    final sessionId = (liveRow['id'] ?? 'active').toString();
    final courseCode = (liveRow['course_code'] ?? '').toString();
    final courseTitle = (liveRow['course_title'] ?? 'Active Session').toString();
    final instructor = (liveRow['instructor_name'] ?? '').toString();
    final room = (liveRow['room'] ?? 'Campus Room').toString();
    final timeStr = (liveRow['date_str'] ?? '').toString();

    final minutes = _secondsRemaining ~/ 60;
    final progress = 1.0 - (_secondsRemaining / (90 * 60)).clamp(0.0, 1.0);

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  _buildRadarPulsingDot(colors),
                  const SizedBox(width: 8),
                  Text(
                    'LIVE NOW',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.success,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  courseCode,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.brand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            courseTitle,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: colors.fg,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$room • $instructor • $timeStr',
            style: TextStyle(
              fontSize: 13,
              color: colors.fgMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress.clamp(0.1, 1.0),
              minHeight: 6,
              backgroundColor: colors.surface2,
              valueColor: AlwaysStoppedAnimation<Color>(colors.brand),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (isLive)
                GestureDetector(
                  onTap: () =>
                      _showManualPinSheet(context, colors, sessionId, courseCode, courseTitle, instructor, room),
                  child: Text(
                    'Enter 6-digit PIN instead',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.brand,
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
              Text(
                minutes >= 1 ? '$minutes min remaining' : 'Live Check-In Open',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: colors.fgMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: UcButton(
                  label: 'Scan Attendance QR',
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  onPressed: () {
                    _openAttendanceScanner(
                      context,
                      colors,
                      sessionId: sessionId,
                      courseCode: courseCode,
                      courseTitle: courseTitle,
                      instructor: instructor,
                      room: room,
                    );
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              UcButton(
                label: 'Slides',
                icon: const Icon(Icons.description_outlined, size: 18),
                variant: UcButtonVariant.secondary,
                onPressed: () {
                  if (widget.onNavigate != null) {
                    widget.onNavigate!('/materials');
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFallbackHeroCard(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final nextSlot = isLive && _liveRoutines.isNotEmpty
        ? _liveRoutines.first
        : null;

    final title = nextSlot?.courseTitle ?? 'No Active Attendance Session';
    final subtitle = nextSlot != null
        ? '${nextSlot.room} • ${nextSlot.teacher} • ${nextSlot.startTime} – ${nextSlot.endTime}'
        : 'Check your routine or enter a session PIN when your instructor starts class.';

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.schedule, size: 13, color: colors.brand),
                    const SizedBox(width: 5),
                    Text(
                      'NEXT UP',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.brand,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                nextSlot != null
                    ? 'Starts at ${nextSlot.startTime}'
                    : 'Standby',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.fgMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: colors.fg,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              color: colors.fgMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: UcButton(
                  label: 'Scan Attendance QR',
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  variant: UcButtonVariant.primary,
                  onPressed: () {
                    AttendanceCheckInHelper.openQrScannerAndSubmit(
                      context: context,
                      preferredCourseCode: nextSlot?.courseCode,
                      preferredCourseTitle: nextSlot?.courseTitle,
                      preferredInstructor: nextSlot?.teacher,
                      preferredRoom: nextSlot?.room,
                      onSuccess: _refreshLiveData,
                    );
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              UcButton(
                label: 'PIN',
                icon: const Icon(Icons.pin_outlined, size: 18),
                variant: UcButtonVariant.secondary,
                onPressed: () {
                  AttendanceCheckInHelper.openPinSheetAndSubmit(
                    context: context,
                    preferredCourseCode: nextSlot?.courseCode,
                    preferredCourseTitle: nextSlot?.courseTitle,
                    preferredInstructor: nextSlot?.teacher,
                    preferredRoom: nextSlot?.room,
                    onSuccess: _refreshLiveData,
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRadarPulsingDot(AppColors colors) {
    if (_radarController == null) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: colors.success,
          shape: BoxShape.circle,
        ),
      );
    }

    return AnimatedBuilder(
      animation: _radarController!,
      builder: (context, child) {
        final scale = 1.0 + (_radarController!.value * 0.6);
        final alpha = (0.5 * (1.0 - _radarController!.value)).clamp(0.0, 1.0);
        return SizedBox(
          width: 16,
          height: 16,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: scale,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: colors.success.withValues(alpha: alpha),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colors.success,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showManualPinSheet(
    BuildContext context,
    AppColors colors,
    String sessionId,
    String courseCode,
    String courseTitle,
    String instructor,
    String room,
  ) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return _ManualPinSheet(
          colors: colors,
          courseCode: courseCode,
          instructor: instructor,
          onVerifyPin: (pin) async {
            Navigator.pop(ctx);
            await _submitCheckIn(
              context,
              colors,
              sessionId: sessionId,
              pin: pin,
              courseCode: courseCode,
              courseTitle: courseTitle,
              instructor: instructor,
              room: room,
            );
          },
        );
      },
    );
  }

  Future<void> _submitCheckIn(
    BuildContext context,
    AppColors colors, {
    required String sessionId,
    String? token,
    String? pin,
    required String courseCode,
    required String courseTitle,
    required String instructor,
    required String room,
  }) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      _showAttendanceConfirmedSheet(
        context,
        colors,
        token ?? pin ?? 'QR',
        courseDisplay: courseCode.isNotEmpty ? '$courseTitle ($courseCode)' : courseTitle,
        instructorDisplay: instructor,
        timeRoomDisplay: room,
      );
      return;
    }

    try {
      final res = await supabase.submitAttendanceCheckIn(
        sessionId: sessionId,
        token: token,
        pin: pin,
      );
      if (!mounted) return;
      if (res['success'] != true) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              (res['error'] ?? 'Invalid or expired attendance code.').toString(),
            ),
          ),
        );
        return;
      }
      await _refreshLiveData();
      if (!mounted) return;
      _showAttendanceConfirmedSheet(
        this.context,
        colors,
        token ?? pin ?? (res['method'] ?? 'QR').toString(),
        courseDisplay: '${res['course_code'] ?? courseCode} • $courseTitle',
        instructorDisplay: instructor,
        timeRoomDisplay:
            '${res['check_in_time'] ?? 'Verified'} • $room',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(content: Text('Check-in failed: $e')),
      );
    }
  }

  void _openAttendanceScanner(
    BuildContext context,
    AppColors colors, {
    required String sessionId,
    required String courseCode,
    required String courseTitle,
    required String instructor,
    required String room,
  }) {
    AppHaptics.selection();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Scaffold(
        backgroundColor: Colors.transparent,
        body: UcViewfinderScanner(
          title: 'Scan Attendance QR',
          subtitle: 'Align the faculty dynamic QR code within the frame',
          onClose: () => Navigator.pop(ctx),
          onScanned: (payload) {
            Navigator.pop(ctx);
            final extracted = UcViewfinderScanner.extractAttendanceToken(payload);
            _submitCheckIn(
              context,
              colors,
              sessionId: sessionId,
              token: extracted,
              courseCode: courseCode,
              courseTitle: courseTitle,
              instructor: instructor,
              room: room,
            );
          },
        ),
      ),
    );
  }

  void _showAttendanceConfirmedSheet(
    BuildContext context,
    AppColors colors,
    String payload, {
    String courseDisplay = 'Attendance Session',
    String instructorDisplay = '',
    String timeRoomDisplay = '',
  }) {
    AppHaptics.success();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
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
                  'Attendance Confirmed!',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your presence has been securely verified for today\'s session.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
                const SizedBox(height: AppSpacing.lg),
                UcCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    children: [
                      _buildDetailRow('Course', courseDisplay, colors),
                      const SizedBox(height: 10),
                      _buildDetailRow('Instructor', instructorDisplay, colors),
                      const SizedBox(height: 10),
                      _buildDetailRow('Time & Room', timeRoomDisplay, colors),
                      const SizedBox(height: 10),
                      _buildDetailRow('Token Reference', payload, colors, isMono: true),
                      const SizedBox(height: 10),
                      _buildDetailRow('Check-in Status', 'PRESENT (Verified)', colors,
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
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value, AppColors colors,
      {bool isMono = false, bool isHighlight = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: colors.fgMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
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

  Widget _buildQuickActionStrip(BuildContext context, AppColors colors) {
    final actions = [
      {'icon': Icons.qr_code_scanner, 'label': 'Attendance', 'route': '/student/attendance'},
      {'icon': Icons.bar_chart_rounded, 'label': 'Progress', 'route': '/student/progress'},
      {'icon': Icons.payments_outlined, 'label': 'Payments', 'route': '/student/payments'},
      {'icon': Icons.playlist_add_check_outlined, 'label': 'Advising', 'route': '/student/advising'},
      {'icon': Icons.assignment_outlined, 'label': 'Assignments', 'route': '/student/assignments'},
      {'icon': Icons.qr_code_2_outlined, 'label': 'Admit Card', 'route': '/student/admit-card'},
      {'icon': Icons.credit_card_outlined, 'label': 'Print ID', 'route': '/student/id-card'},
      {'icon': Icons.menu_book, 'label': 'Materials', 'route': '/materials'},
      {'icon': Icons.groups, 'label': 'Classmates', 'route': '/students'},
      {'icon': Icons.co_present, 'label': 'Faculty', 'route': '/teachers'},
      {'icon': Icons.badge, 'label': 'Digital ID', 'route': '/profile'},
    ];

    return ValueListenableBuilder<Map<String, int>>(
      valueListenable: AdaptivePortalShell.notificationBadges,
      builder: (context, badges, _) {
        final duePayments = badges['due_payments'] ?? 0;
        return SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: actions.length,
            separatorBuilder: (context, index) =>
                const SizedBox(width: AppSpacing.sm),
            itemBuilder: (context, index) {
              final item = actions[index];
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final showDueBadge =
                  item['route'] == '/student/payments' && duePayments > 0;
              return Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  boxShadow: isDark ? null : AppShadows.subtle(context),
                ),
                child: Material(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: () {
                      if (widget.onNavigate != null) {
                        widget.onNavigate!(item['route'] as String);
                      }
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
                          Icon(item['icon'] as IconData,
                              size: 16, color: colors.brand),
                          const SizedBox(width: 6),
                          Text(
                            item['label'] as String,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          if (showDueBadge) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.dangerSoft,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$duePayments',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: colors.danger,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildKpiBentoGrid(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final cgpa = _computedCgpa;
    final earned = _earnedCredits;
    final honorsThreshold = GradingEngine.getHonorThresholdForScale(
      _gradingScale,
    );
    final presentCount = _attendanceRecords.where((r) {
      final st = (r['status']?.toString().trim().toLowerCase() ?? 'present');
      return st == 'present' || st == 'late' || st == 'excused';
    }).length;
    final totalSessions = _attendanceRecords.length;
    final int? attPct = totalSessions > 0
        ? ((presentCount / totalSessions) * 100).round()
        : null;
    var subjectCount = 0;
    if (isLive) {
      if (_advisedCourseCodes.isNotEmpty) {
        subjectCount = _advisedCourseCodes.length;
      } else if (_liveRoutines.isNotEmpty) {
        subjectCount = _liveRoutines
            .map((r) => AdvisingEngine.normalizeCourseCode(r.courseCode))
            .where((c) => c.isNotEmpty)
            .toSet()
            .length;
      } else {
        final user = AuthController.instance.user;
        final userSemId = (user.semesterId ?? '').trim();
        final userSemName = (user.semesterName ?? '').trim().toLowerCase();
        final semMatch = _deptSubjects.where((s) {
          final sSemId = (s['semester_id'] ?? '').toString().trim();
          final sSemName =
              (s['semester_name'] ?? '').toString().trim().toLowerCase();
          return (userSemId.isNotEmpty && sSemId == userSemId) ||
              (userSemName.isNotEmpty && sSemName == userSemName);
        }).toList();
        subjectCount = (semMatch.isNotEmpty ? semMatch : _deptSubjects).length;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        final crossAxisCount = isWide ? 4 : 2;

        return GridView.count(
          padding: EdgeInsets.zero,
          crossAxisCount: crossAxisCount,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: AppSpacing.md,
          mainAxisSpacing: AppSpacing.md,
          childAspectRatio: isWide ? 1.45 : 1.42,
          children: [
            // KPI 1: CGPA
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              onTap: () {
                if (widget.onNavigate != null) {
                  widget.onNavigate!('/student/progress');
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _gradingScale == 'gpa_5'
                        ? 'Cumulative GPA'
                        : 'Cumulative CGPA',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: UcAnimatedCounter(
                          value: cgpa,
                          decimalPlaces: 2,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: UcBadge(
                            label: cgpa >= honorsThreshold
                                ? 'Honors'
                                : (cgpa > 0 ? 'Active' : 'No Grades'),
                            variant: cgpa >= honorsThreshold
                                ? UcBadgeVariant.success
                                : (cgpa > 0
                                    ? UcBadgeVariant.brand
                                    : UcBadgeVariant.neutral),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    cgpa >= honorsThreshold
                        ? (_gradingScale == 'gpa_5'
                            ? 'Merit Standing'
                            : 'Dean\'s Honor Roll')
                        : (cgpa > 0
                            ? (_gradingScale == 'gpa_5'
                                ? 'GPA 5.00 Scale'
                                : 'Academic Standing')
                            : 'No grades published'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: cgpa > 0 ? FontWeight.w600 : FontWeight.w500,
                      color: cgpa > 0 ? colors.brand : colors.fgMuted,
                    ),
                  ),
                ],
              ),
            ),

            // KPI 2: Attendance
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              onTap: () {
                AppHaptics.light();
                widget.onNavigate?.call('/student/attendance');
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Attendance Rate',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: attPct == null
                            ? Text(
                                '—',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              )
                            : UcAnimatedCounter(
                                value: attPct,
                                suffix: '%',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: UcBadge(
                            label: attPct == null
                                ? 'No Data'
                                : (attPct >= 75 ? 'Safe >75%' : 'Low <75%'),
                            variant: attPct == null
                                ? UcBadgeVariant.neutral
                                : (attPct >= 75
                                    ? UcBadgeVariant.success
                                    : UcBadgeVariant.warning),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    totalSessions > 0
                        ? '$presentCount of $totalSessions Sessions'
                        : '0 of 0 Sessions',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                ],
              ),
            ),

            // KPI 3: Credits Completed
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              onTap: () {
                AppHaptics.light();
                widget.onNavigate?.call('/student/progress');
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Credits Earned',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Text(
                    _totalDegreeCredits > 0
                        ? '${earned.toStringAsFixed(1)} / ${_totalDegreeCredits.toStringAsFixed(0)}'
                        : '${earned.toStringAsFixed(1)} Cr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: _totalDegreeCredits > 0
                          ? (earned / _totalDegreeCredits).clamp(0.0, 1.0)
                          : 0.0,
                      minHeight: 4,
                      backgroundColor: colors.surface2,
                      valueColor: AlwaysStoppedAnimation<Color>(colors.brand),
                    ),
                  ),
                ],
              ),
            ),

            // KPI 4: Active Courses
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              onTap: () {
                AppHaptics.light();
                widget.onNavigate?.call('/student/routine');
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Current Courses',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Text(
                    '$subjectCount Subjects',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  Text(
                    '${_liveRoutines.length} Routine Slots',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _formatConversationTime(DateTime dt) {
    if (dt.millisecondsSinceEpoch <= 0) return '';
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(date).inDays;
    if (diffDays == 0) {
      final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final minute = local.minute.toString().padLeft(2, '0');
      final period = local.hour >= 12 ? 'PM' : 'AM';
      return '$hour12:$minute $period';
    }
    if (diffDays == 1) return 'Yesterday';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[local.month - 1]} ${local.day}';
  }

  Widget _buildSectionHeader({
    required AppColors colors,
    required String title,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onAction,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    actionLabel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.brand,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTodayRoutineSection(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final todayDayIdx = DateTime.now().weekday % 7;
    final todaySlots = isLive
        ? _liveRoutines.where((r) => r.dayOfWeek == todayDayIdx).toList()
        : MockData.todayRoutine;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          colors: colors,
          title: 'Today\'s Routine',
          actionLabel: 'Full Schedule',
          onAction: () => widget.onNavigate?.call('/student/routine'),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (todaySlots.isEmpty)
          _buildEmptySectionCard(
            colors: colors,
            icon: Icons.event_available_outlined,
            title: 'No classes scheduled for today.',
            subtitle: 'Check your full weekly routine for upcoming sessions.',
            onTap: () => widget.onNavigate?.call('/student/routine'),
          )
        else
          ...todaySlots.map((slot) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            slot.startTime,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                          Text(
                            slot.endTime,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: colors.fgMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 3,
                      height: 38,
                      decoration: BoxDecoration(
                        color: slot.isLab ? colors.warning : colors.brand,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                slot.courseCode,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.brand,
                                ),
                              ),
                              if (slot.isLab) ...[
                                const SizedBox(width: 6),
                                UcBadge(
                                    label: 'LAB',
                                    variant: UcBadgeVariant.warning),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            slot.courseTitle,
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
                            '${slot.room} • ${slot.teacher}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildNoticesPreview(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final items =
        (isLive ? _liveNotices : MockData.notices).take(2).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          colors: colors,
          title: 'Campus Notices',
          actionLabel: 'See All',
          onAction: () => widget.onNavigate?.call('/notices'),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (items.isEmpty)
          _buildEmptySectionCard(
            colors: colors,
            icon: Icons.campaign_outlined,
            title: 'No campus notices published yet.',
            subtitle: 'Official academic and exam circulars will appear here.',
            onTap: () => widget.onNavigate?.call('/student/notices'),
          )
        else
          UcCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: List.generate(items.length, (index) {
                final notice = items[index];
                final rawCategory = notice.category.trim();
                final categoryLabel = rawCategory.isEmpty
                    ? 'Notice'
                    : '${rawCategory[0].toUpperCase()}${rawCategory.substring(1).toLowerCase()}';
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (index > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: AppSpacing.md,
                        endIndent: AppSpacing.md,
                        color: colors.line,
                      ),
                    InkWell(
                      borderRadius: BorderRadius.vertical(
                        top: index == 0
                            ? const Radius.circular(AppRadius.lg)
                            : Radius.zero,
                        bottom: index == items.length - 1
                            ? const Radius.circular(AppRadius.lg)
                            : Radius.zero,
                      ),
                      onTap: () {
                        if (isLive) {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  NoticeDetailScreen(notice: notice),
                            ),
                          );
                        } else if (widget.onNavigate != null) {
                          widget.onNavigate!('/notices');
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  categoryLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: notice.isUrgent
                                        ? colors.danger
                                        : colors.brand,
                                  ),
                                ),
                                if (notice.isPinned) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.push_pin_rounded,
                                    size: 12,
                                    color: colors.fgSubtle,
                                  ),
                                ],
                                const Spacer(),
                                Text(
                                  notice.date,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgSubtle,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              notice.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${notice.author} · ${notice.authorRole}',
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
                    ),
                  ],
                );
              }),
            ),
          ),
      ],
    );
  }

  Widget _buildEmptySectionCard({
    required AppColors colors,
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      child: UcCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 14,
        ),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: colors.fgMuted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.fgMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.fgSubtle,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRecentMessagesSection(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final items =
        (isLive ? _liveConversations : MockData.conversations).take(2).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          colors: colors,
          title: 'Recent Conversations',
          actionLabel: 'Open Inbox',
          onAction: () => widget.onNavigate?.call('/messages'),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (items.isEmpty)
          _buildEmptySectionCard(
            colors: colors,
            icon: Icons.chat_bubble_outline_rounded,
            title: 'No recent direct messages.',
            subtitle: 'Start a conversation with classmates or faculty.',
            onTap: () => widget.onNavigate?.call('/messages'),
          )
        else
          UcCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: List.generate(items.length, (index) {
                final conv = items[index];
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (index > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 72,
                        endIndent: AppSpacing.md,
                        color: colors.line,
                      ),
                    ListTile(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ChatThreadScreen(
                              conversation: conv,
                            ),
                          ),
                        );
                      },
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: 4,
                      ),
                      leading: UcAvatar(
                        name: conv.peerName,
                        imageUrl: conv.avatar,
                        size: 44,
                        presenceStatus: PresenceStatus.fromRaw(
                          conv.peerPresenceStatus ??
                              (conv.isOnline ? 'Active' : 'Offline'),
                        ),
                      ),
                      title: Text(
                        conv.peerName,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      subtitle: Text(
                        conv.lastMessage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (conv.timestamp.isNotEmpty)
                            Text(
                              conv.timestamp,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.fgSubtle,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          if (conv.unreadCount > 0) ...[
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.brand,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${conv.unreadCount}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
      ],
    );
  }
}

class _ManualPinSheet extends StatefulWidget {
  final AppColors colors;
  final String courseCode;
  final String instructor;
  final Future<void> Function(String pin) onVerifyPin;

  const _ManualPinSheet({
    required this.colors,
    required this.courseCode,
    required this.instructor,
    required this.onVerifyPin,
  });

  @override
  State<_ManualPinSheet> createState() => _ManualPinSheetState();
}

class _ManualPinSheetState extends State<_ManualPinSheet> {
  final TextEditingController _pinCtrl = TextEditingController();

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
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
                'Enter Attendance PIN',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Enter the 6-digit PIN displayed by ${widget.instructor} for ${widget.courseCode}.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofocus: true,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                  letterSpacing: 4,
                ),
                decoration: InputDecoration(
                  hintText: '6-digit PIN',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: colors.line),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              UcButton(
                label: 'Verify PIN Attendance',
                width: double.infinity,
                onPressed: () async {
                  final pin = _pinCtrl.text.trim();
                  if (pin.length < 4) return;
                  await widget.onVerifyPin(pin);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
