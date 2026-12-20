import 'dart:async';
import '../../../widgets/common/uc_loading_indicator.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';
import 'materials_screen.dart';
import 'student_payments_screen.dart';

class StudentAdvisingScreen extends StatefulWidget {
  final UserProfile? userOverride;
  final String? effectiveModeOverride;
  final VoidCallback? onOpenPayments;

  const StudentAdvisingScreen({
    super.key,
    this.userOverride,
    this.effectiveModeOverride,
    this.onOpenPayments,
  });

  @visibleForTesting
  static List<Map<String, dynamic>> filterPublishedGrades(
    List<Map<String, dynamic>> grades, {
    List<Map<String, dynamic>> examTerms = const [],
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

    return grades.where((g) {
      final isSubmitted = g['is_submitted'] == true || g['isSubmitted'] == true;
      if (!isSubmitted) return false;
      final nestedTerm = g['exam_terms'];
      if (nestedTerm is Map && nestedTerm['is_published'] == false) {
        return false;
      }
      final termId = SchemaNormalizer.normalizeExamTermId(g);
      final termName = (g['exam_term_name'] ?? g['examTermName'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      if (termId != null && unpublishedTermIds.contains(termId)) return false;
      if (termId == null &&
          termName.isNotEmpty &&
          unpublishedTermNames.contains(termName)) {
        return false;
      }
      return true;
    }).toList();
  }

  @visibleForTesting
  static double computeLiveCgpa(
    List<Map<String, dynamic>> grades,
    double fallbackCgpa, {
    String gradingScale = 'cgpa_4',
    List<Map<String, dynamic>> examTerms = const [],
  }) {
    final publishedGrades = filterPublishedGrades(grades, examTerms: examTerms);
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

    final entries = <BdSubjectScoreEntry>[];
    final termGroups = <String, List<BdSubjectScoreEntry>>{};
    for (final g in publishedGrades) {
      final letter = (g['letter_grade'] ?? g['letterGrade'] ?? g['grade'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      if (letter == 'IP' || letter == 'NOT GRADED') continue;
      final rawGp = g['gpa'] ?? g['grade_point'];
      final gp = rawGp is num
          ? rawGp.toDouble()
          : double.tryParse(rawGp?.toString() ?? '') ?? 0.0;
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
          g['total'] ?? g['total_marks'],
        ),
        gpa: gp,
        letterGrade: letter.isNotEmpty ? letter : (gp > 0 ? 'A' : 'F'),
        credits: cr,
        isOptionalSubject: g['is_optional_subject'] == true,
        passedComponents: passedComponents,
      );
      entries.add(entry);

      final rawSem =
          (g['semester_name'] ?? g['semesterName'] ?? '').toString().trim();
      final semPart = rawSem.isEmpty ? 'default-sem' : rawSem.toLowerCase();
      final termId = SchemaNormalizer.normalizeExamTermId(g);
      final lowerTermName = (g['exam_term_name'] ?? g['examTermName'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final String termPart;
      if (termId != null && termId.isNotEmpty) {
        termPart = termId;
      } else if (lowerTermName.isNotEmpty &&
          uniqueTermIdByName.containsKey(lowerTermName)) {
        termPart = uniqueTermIdByName[lowerTermName]!;
      } else if (lowerTermName.isNotEmpty) {
        termPart = 'name:$lowerTermName';
      } else {
        termPart = 'default-term';
      }
      final termKey = '$semPart::$termPart';
      termGroups.putIfAbsent(termKey, () => <BdSubjectScoreEntry>[]).add(entry);
    }
    if (entries.isEmpty) return fallbackCgpa;
    if (gradingScale == 'gpa_5') {
      final termGpas = termGroups.values
          .map((bucket) => GradingEngine.calculateBdCombinedGpa(bucket).finalGpa)
          .toList();
      if (termGpas.length == 1) return termGpas.first;
      final avg = termGpas.reduce((a, b) => a + b) / termGpas.length;
      return double.parse(avg.toStringAsFixed(2));
    }
    return GradingEngine.calculateSummaryByScale(
      entries,
      scale: gradingScale,
    ).finalGpa;
  }

  @visibleForTesting
  static String resolveFallbackCategory(Map<String, dynamic> subj, int index) {
    final explicit = (subj['category'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;
    final type = (subj['type'] ?? 'Theory').toString().trim();
    final creditMode = (subj['credit_mode'] ?? 'open').toString().trim();
    if (creditMode == 'closed' || type == 'Lab' || index < 4) {
      return 'Core Requirement';
    }
    return index % 3 == 0 ? 'Open Elective' : 'Major Elective';
  }

  @override
  State<StudentAdvisingScreen> createState() => _StudentAdvisingScreenState();
}

class _StudentAdvisingScreenState extends State<StudentAdvisingScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _categoryIdx = 0;
  static const List<String> _categories = [
    'All',
    'Core Requirement',
    'Major Elective',
    'Open Elective',
  ];

  bool _loading = false;
  bool _saving = false;
  String? _error;

  EffectiveAdvisingState _effectiveState = const EffectiveAdvisingState(
    effectiveMode: 'hybrid',
    advisingEnabled: true,
    lockedCourseCodes: [],
    advisableCourseCodes: [],
    minCredits: 9.0,
    maxCredits: 21.0,
    honorMaxCredits: 24.0,
  );

  double _creditLimit = 24.0;
  double _effectiveCgpa = 0.0;
  String _gradingScale = 'cgpa_4';
  String? _resolvedDeptId;
  String? _resolvedDeptCode;
  String? _resolvedSemesterName;
  List<AdvisingCourse> _offerings = const [];
  List<SelectedRegistrationItem> _selectedItems = const [];
  String _status = 'draft'; // draft | submitted | approved | revision_requested
  String? _submissionId;
  String? _advisorNote;
  StreamSubscription<List<Map<String, dynamic>>>? _submissionSub;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant StudentAdvisingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride ||
        widget.effectiveModeOverride != oldWidget.effectiveModeOverride) {
      _loadData();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _submissionSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final supabase = SupabaseService.instance;
    final user = _user;

    if (!supabase.isLiveMode) {
      final cgpa = user.cgpa ?? 0.0;
      final demoScale = cgpa > 4.0 ? 'gpa_5' : 'cgpa_4';
      final modeOverride = widget.effectiveModeOverride;
      final isClosed = modeOverride == 'closed';
      final effective = EffectiveAdvisingState(
        effectiveMode: modeOverride ?? 'hybrid',
        advisingEnabled: !isClosed,
        lockedCourseCodes: const [],
        advisableCourseCodes: const [],
        minCredits: isClosed ? 0 : 9.0,
        maxCredits: isClosed ? 0 : 21.0,
        honorMaxCredits: isClosed ? 0 : 24.0,
      );

      setState(() {
        _effectiveCgpa = cgpa;
        _gradingScale = demoScale;
        _effectiveState = effective;
        _creditLimit = isClosed
            ? 0.0
            : AdvisingEngine.resolveMaxCredits(
                cgpa,
                gradingScale: demoScale,
              );
        _offerings = List<AdvisingCourse>.from(MockData.advisingOfferings);
        _selectedItems =
            List<SelectedRegistrationItem>.from(MockData.initialAdvisingSelection);
        _status = MockData.advisingSubmissionDemo.status;
        _submissionId = MockData.advisingSubmissionDemo.id;
        _advisorNote = MockData.advisingSubmissionDemo.advisorNote;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final uid = supabase.currentUser?.id ?? user.id;
      Future<List<Map<String, dynamic>>> fetchAcademicSectionsSafe() async {
        final client = supabase.client;
        if (client == null) return const [];
        try {
          var q = client.from('academic_sections').select();
          if (SupabaseService.isValidUuid(user.departmentId)) {
            q = q.eq('department_id', user.departmentId!.trim());
          }
          final rows = await q;
          return List<Map<String, dynamic>>.from(rows);
        } catch (e) {
          debugPrint('fetchAcademicSectionsSafe error: $e');
          return const [];
        }
      }

      final resolvedDeptHint = user.departmentCode?.trim();
      final results = await Future.wait([
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.fetchClassRoutines(
          departmentName:
              user.department.trim().isNotEmpty ? user.department.trim() : null,
        ),
        supabase.fetchStudentGrades(studentProfileId: uid),
        (resolvedDeptHint != null && resolvedDeptHint.isNotEmpty)
            ? supabase.fetchAdvisingSubmissions(
                departmentCode: resolvedDeptHint,
              )
            : supabase.fetchAdvisingSubmissions(studentProfileId: uid),
        supabase.fetchSemesters(),
        fetchAcademicSectionsSafe(),
        supabase.fetchExamTerms(),
        supabase.fetchSystemSettings(),
      ]);
      if (!mounted) return;

      final depts = results[0] as List<Map<String, dynamic>>;
      final programs = results[1] as List<Map<String, dynamic>>;
      final subjects = results[2] as List<Map<String, dynamic>>;
      final routines = results[3] as List<Map<String, dynamic>>;
      final grades = results[4] as List<Map<String, dynamic>>;
      final submissions = results[5] as List<Map<String, dynamic>>;
      final semesters = results[6] as List<Map<String, dynamic>>;
      final academicSections = results[7] as List<Map<String, dynamic>>;
      final examTerms = results[8] as List<Map<String, dynamic>>;

      final semNameById = <String, String>{
        for (final s in semesters)
          if (s['id'] != null && s['name'] != null)
            s['id'].toString(): s['name'].toString(),
      };

      final dept = depts.cast<Map<String, dynamic>?>().firstWhere(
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
      final gradingScale = resolveEffectiveGradingScaleFromMap(
        program: program,
        department: dept,
        gradeRows: grades,
      );

      final cgpa = StudentAdvisingScreen.computeLiveCgpa(
        grades,
        user.cgpa ?? 0.0,
        gradingScale: gradingScale,
        examTerms: examTerms,
      );
      final resolvedDeptCode = (dept?['code']?.toString().trim() ??
              user.departmentCode?.trim() ??
              (user.department.trim().isNotEmpty ? user.department.trim() : null))
          ?.toUpperCase();
      _resolvedDeptId = dept?['id']?.toString();
      final resolvedSemName = user.semesterName ??
          (user.semesterId != null ? semNameById[user.semesterId!] : null);

      final termSubjects = subjects.where((s) {
        final sid = s['semester_id']?.toString();
        if (user.semesterId != null &&
            user.semesterId!.isNotEmpty &&
            sid != null &&
            sid == user.semesterId) {
          return true;
        }
        final subjectSemName =
            ((sid != null ? semNameById[sid] : null) ??
                    s['semester_name']?.toString() ??
                    '')
                .trim()
                .toLowerCase();
        final targetSem = (resolvedSemName ?? user.semesterName ?? '')
            .trim()
            .toLowerCase();
        if (targetSem.isEmpty || subjectSemName.isEmpty) {
          return true;
        }
        if (subjectSemName == targetSem) return true;
        final tTok = targetSem.split(RegExp(r'\s+')).first;
        final sTok = subjectSemName.split(RegExp(r'\s+')).first;
        if (tTok == sTok && RegExp(r'\d').hasMatch(tTok)) return true;
        return subjectSemName.startsWith(targetSem) ||
            targetSem.startsWith(subjectSemName);
      }).toList();
      final activeSubjects = termSubjects.isNotEmpty ? termSubjects : subjects;

      final resolvedState = AdvisingEngine.resolveEffectiveAdvisingState(
        program: program,
        department: dept,
        termSubjects: activeSubjects,
      );
      final maxCr = resolvedState.effectiveMode == 'closed'
          ? 0.0
          : AdvisingEngine.resolveMaxCredits(
              cgpa,
              deptMax:
                  resolvedState.maxCredits > 0 ? resolvedState.maxCredits : null,
              programMax:
                  resolvedState.maxCredits > 0 ? resolvedState.maxCredits : null,
              honorMax: resolvedState.honorMaxCredits > 0
                  ? resolvedState.honorMaxCredits
                  : null,
              gradingScale: gradingScale,
            );

      final enrolledByCourseSection = <String, int>{};
      for (final rawSub in submissions) {
        final st = (rawSub['status'] ?? '').toString().toLowerCase();
        if (st != 'approved' && st != 'submitted') {
          continue;
        }
        final parsed = AdvisingSubmission.fromSupabase(rawSub);
        for (final item in parsed.items) {
          final norm = AdvisingEngine.normalizeCourseCode(item.courseCode);
          final sec = item.sectionId.trim().toLowerCase();
          if (norm.isNotEmpty && sec.isNotEmpty) {
            final key = '$norm::$sec';
            enrolledByCourseSection[key] =
                (enrolledByCourseSection[key] ?? 0) + 1;
          }
        }
      }

      final publishedGrades = StudentAdvisingScreen.filterPublishedGrades(
        grades,
        examTerms: examTerms,
      );
      final builtOfferings = _buildLiveOfferings(
        subjects: activeSubjects,
        routines: routines,
        grades: publishedGrades,
        effectiveState: resolvedState,
        academicSections: academicSections,
        enrolledByCourseSection: enrolledByCourseSection,
        weeklyHolidays: supabase.weeklyHolidays,
      );

      final mySubmissions = submissions.where((rawSub) {
        final pId = rawSub['student_profile_id']?.toString();
        final sId = rawSub['student_id']?.toString();
        return (pId != null && pId == uid) ||
            (user.studentId != null && sId == user.studentId);
      }).toList();
      AdvisingSubmission? latestSub;
      if (mySubmissions.isNotEmpty) {
        latestSub = AdvisingSubmission.fromSupabase(mySubmissions.first);
      } else if (resolvedDeptHint == null || resolvedDeptHint.isEmpty) {
        if (submissions.isNotEmpty) {
          latestSub = AdvisingSubmission.fromSupabase(submissions.first);
        }
      }

      var initialItems =
          latestSub?.items ?? const <SelectedRegistrationItem>[];
      if (resolvedState.effectiveMode == 'hybrid') {
        final existingCodes = initialItems
            .map((e) => AdvisingEngine.normalizeCourseCode(e.courseCode))
            .toSet();
        final merged = List<SelectedRegistrationItem>.from(initialItems);
        for (final c in builtOfferings) {
          if (c.isLocked &&
              c.sections.isNotEmpty &&
              !existingCodes.contains(AdvisingEngine.normalizeCourseCode(c.code))) {
            merged.add(
              SelectedRegistrationItem(
                courseCode: c.code,
                sectionId: c.sections.first.id,
                addedAt: DateTime.now().toIso8601String(),
              ),
            );
          }
        }
        initialItems = merged;
      }

      setState(() {
        _effectiveCgpa = cgpa;
        _gradingScale = gradingScale;
        _resolvedDeptCode = resolvedDeptCode;
        _resolvedSemesterName = resolvedSemName;
        _effectiveState = resolvedState;
        _creditLimit = maxCr;
        _offerings = builtOfferings;
        _selectedItems = initialItems;
        _status = latestSub?.status ?? 'draft';
        _submissionId = latestSub?.id;
        _advisorNote = latestSub?.advisorNote;
      });

      await _submissionSub?.cancel();
      _submissionSub = supabase
          .streamAdvisingSubmissions(studentProfileId: uid)
          .listen((rows) {
        if (!mounted || rows.isEmpty) return;
        final sub = AdvisingSubmission.fromSupabase(rows.first);
        setState(() {
          _submissionId = sub.id;
          _status = sub.status;
          _advisorNote = sub.advisorNote;
          if (sub.items.isNotEmpty) {
            _selectedItems = sub.items;
          }
        });
      }, onError: (e) {
        if (!mounted) return;
        setState(() => _error = 'Advising updates paused: $e');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load advising offerings: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  int _resolveSectionCapacity(
    String sectionName,
    List<Map<String, dynamic>> academicSections,
  ) {
    final targetSlug = AdvisingEngine.deriveSectionSlug(sectionName);
    final userSem = (_user.semesterName ?? '').trim().toLowerCase();
    Map<String, dynamic>? fallbackMatch;
    for (final row in academicSections) {
      final rowSec = (row['section_name'] ?? '').toString().trim();
      if (rowSec.isEmpty) continue;
      if (AdvisingEngine.deriveSectionSlug(rowSec) != targetSlug) continue;
      final rowTerm = (row['term_name'] ?? '').toString().trim().toLowerCase();
      if (userSem.isNotEmpty && rowTerm == userSem) {
        final cap = row['capacity'] is num
            ? (row['capacity'] as num).toInt()
            : int.tryParse(row['capacity']?.toString() ?? '');
        if (cap != null && cap > 0) return cap;
      }
      fallbackMatch ??= row;
    }
    if (fallbackMatch != null) {
      final cap = fallbackMatch['capacity'] is num
          ? (fallbackMatch['capacity'] as num).toInt()
          : int.tryParse(fallbackMatch['capacity']?.toString() ?? '');
      if (cap != null && cap > 0) return cap;
    }
    return 45;
  }

  List<AdvisingCourse> _buildLiveOfferings({
    required List<Map<String, dynamic>> subjects,
    required List<Map<String, dynamic>> routines,
    required List<Map<String, dynamic>> grades,
    required EffectiveAdvisingState effectiveState,
    List<Map<String, dynamic>> academicSections = const [],
    Map<String, int> enrolledByCourseSection = const {},
    List<String> weeklyHolidays = BdCalendar.defaultWeeklyHolidays,
  }) {
    final activeWorkingDays = BdCalendar.getActiveWorkingDayFullNames(
      weeklyHolidays,
    );
    final fallbackDaysPool = activeWorkingDays.isNotEmpty
        ? activeWorkingDays
        : BdCalendar.getActiveWorkingDayFullNames(null);
    final defaultSecLabel = (_user.sectionName?.trim().isNotEmpty == true)
        ? _user.sectionName!.trim()
        : 'General';

    return subjects.asMap().entries.map((entry) {
      final idx = entry.key;
      final subj = entry.value;
      final rawCode = SchemaNormalizer.subjectCode(subj, normalize: false);
      final code = AdvisingEngine.normalizeCourseCode(
        rawCode.isNotEmpty ? rawCode : 'COURSE',
      );
      final title = SchemaNormalizer.subjectTitle(subj, fallback: code);
      final credits = SchemaNormalizer.credit(subj, fallback: 3.0);
      final type = (subj['type'] ?? 'Theory').toString();
      final category = StudentAdvisingScreen.resolveFallbackCategory(subj, idx);
      final creditMode = (subj['credit_mode'] ?? 'open').toString();
      final rawPrereqs = subj['prerequisites'];
      final prereqs = rawPrereqs is List
          ? rawPrereqs.map((e) => e.toString()).toList()
          : <String>[];
      final eval = AdvisingEngine.evaluatePrerequisites(prereqs, grades);

      final matchedRoutines = routines.where((r) {
        final rCode = AdvisingEngine.normalizeCourseCode(
          SchemaNormalizer.subjectCode(r, normalize: false),
        );
        return rCode == code;
      }).toList();

      final bySec = <String, List<Map<String, dynamic>>>{};
      for (final r in matchedRoutines) {
        final rawSec = (r['section'] ?? '').toString().trim();
        final sec = rawSec.isNotEmpty ? rawSec : defaultSecLabel;
        bySec.putIfAbsent(sec, () => <Map<String, dynamic>>[]).add(r);
      }

      final sections = <CourseSection>[];
      if (bySec.isEmpty) {
        final fallbackSlug = AdvisingEngine.deriveSectionSlug(defaultSecLabel);
        final fallbackId = '${code.toLowerCase()}-sec-$fallbackSlug';
        final displayName = defaultSecLabel == 'General' ||
                defaultSecLabel.toLowerCase().startsWith('sec')
            ? defaultSecLabel
            : 'Section $defaultSecLabel';
        final fallbackDays = type == 'Lab'
            ? [fallbackDaysPool[(idx + 1) % fallbackDaysPool.length]]
            : <String>{
                fallbackDaysPool[idx % fallbackDaysPool.length],
                fallbackDaysPool[(idx + 2) % fallbackDaysPool.length],
              }.toList();
        sections.add(
          CourseSection(
            id: fallbackId,
            sectionName: displayName,
            instructor: 'Department Faculty',
            days: fallbackDays,
            timeSlot: '10:00 AM - 11:30 AM',
            startMinutes: 600,
            endMinutes: 690,
            room: 'TBA',
            totalSeats: _resolveSectionCapacity(defaultSecLabel, academicSections),
            enrolledSeats:
                enrolledByCourseSection['$code::${fallbackId.toLowerCase()}'] ?? 0,
          ),
        );
      } else {
        final usedSecIds = <String>{};
        bySec.forEach((secName, slots) {
          final first = slots.first;
          final days = slots
              .map(
                (s) => BdCalendar.fullDayName(
                  s['day_of_week'] ?? s['day'],
                  fallbackIndex: 0,
                ),
              )
              .toSet()
              .toList();
          final startStr = (first['start_time'] ?? '10:00 AM').toString();
          final endStr = (first['end_time'] ?? '11:30 AM').toString();
          final slug = AdvisingEngine.deriveSectionSlug(secName);
          final baseSecId = '${code.toLowerCase()}-sec-$slug';
          var secId = baseSecId;
          var dupIndex = 2;
          while (usedSecIds.contains(secId)) {
            secId = '$baseSecId-$dupIndex';
            dupIndex++;
          }
          usedSecIds.add(secId);
          final trimmedSec = secName.trim();
          final displaySecName = trimmedSec == 'General' ||
                  trimmedSec.toLowerCase().startsWith('sec')
              ? trimmedSec
              : 'Section $trimmedSec';
          sections.add(
            CourseSection(
              id: secId,
              sectionName: displaySecName,
              instructor:
                  (first['teacher_name'] ?? 'Department Faculty').toString(),
              days: days,
              timeSlot: '$startStr - $endStr',
              startMinutes: AdvisingEngine.parseTimeMinutes(startStr),
              endMinutes: AdvisingEngine.parseTimeMinutes(endStr),
              room: (first['room'] ?? 'TBA').toString(),
              totalSeats: _resolveSectionCapacity(trimmedSec, academicSections),
              enrolledSeats:
                  enrolledByCourseSection['$code::${secId.toLowerCase()}'] ?? 0,
            ),
          );
        });
      }

      final isLocked = effectiveState.effectiveMode != 'open' &&
          (effectiveState.lockedCourseCodes.contains(code) ||
              creditMode == 'closed');

      return AdvisingCourse(
        code: code,
        title: title,
        credits: credits,
        type: type,
        category: category,
        department: _user.department,
        creditMode: creditMode,
        isLocked: isLocked,
        prerequisites: eval.prerequisites,
        prereqMet: eval.prereqMet,
        missingPrerequisites: eval.missingPrerequisites,
        prereqGrade: eval.prereqGrade,
        description: (subj['description'] ?? '').toString(),
        sections: sections,
      );
    }).toList();
  }

  bool get _hasHold => AdvisingEngine.hasAdvisingHold(_user);

  bool get _isEditableStatus =>
      _status == 'draft' || _status == 'revision_requested';

  double get _selectedCredits {
    var total = 0.0;
    for (final item in _selectedItems) {
      final idx = _offerings.indexWhere(
        (c) =>
            AdvisingEngine.normalizeCourseCode(c.code) ==
            AdvisingEngine.normalizeCourseCode(item.courseCode),
      );
      if (idx >= 0) total += _offerings[idx].credits;
    }
    return total;
  }

  List<AdvisingClash> get _clashes =>
      AdvisingEngine.detectAdvisingClashes(_selectedItems, _offerings);

  SelectedRegistrationItem? _selectedFor(String courseCode) {
    final norm = AdvisingEngine.normalizeCourseCode(courseCode);
    for (final item in _selectedItems) {
      if (AdvisingEngine.normalizeCourseCode(item.courseCode) == norm) {
        return item;
      }
    }
    return null;
  }

  void _toggleCourse(AdvisingCourse course, {String? sectionId}) {
    if (_hasHold) {
      _showMessage(
        'Action blocked: ${AdvisingEngine.advisingHoldLabel(_user)} is active.',
      );
      return;
    }
    if (!_isEditableStatus) {
      _showMessage('Withdraw or await advisor review before editing courses.');
      return;
    }
    final existing = _selectedFor(course.code);
    if (existing != null && sectionId == null) {
      if (course.isLocked && _effectiveState.effectiveMode == 'hybrid') {
        _showMessage('${course.code} is a locked core requirement.');
        return;
      }
      AppHaptics.selection();
      setState(() {
        _selectedItems = _selectedItems
            .where((e) =>
                AdvisingEngine.normalizeCourseCode(e.courseCode) !=
                AdvisingEngine.normalizeCourseCode(course.code))
            .toList();
      });
      return;
    }

    if (!course.prereqMet) {
      _showMessage(
        'Missing prerequisite(s): ${course.missingPrerequisites.join(', ')}',
      );
      return;
    }

    final targetSection = sectionId != null
        ? course.sections.firstWhere(
            (s) => s.id == sectionId,
            orElse: () => course.sections.first,
          )
        : course.sections.first;
    if (targetSection.isFull) {
      _showMessage('${targetSection.sectionName} is currently full.');
      return;
    }

    if (existing == null && _selectedCredits + course.credits > _creditLimit) {
      _showMessage(
        'Adding ${course.code} exceeds your ${_creditLimit.toStringAsFixed(1)} Cr limit.',
      );
      return;
    }

    AppHaptics.selection();
    final updated = List<SelectedRegistrationItem>.from(_selectedItems);
    updated.removeWhere(
      (e) =>
          AdvisingEngine.normalizeCourseCode(e.courseCode) ==
          AdvisingEngine.normalizeCourseCode(course.code),
    );
    updated.add(
      SelectedRegistrationItem(
        courseCode: course.code,
        sectionId: targetSection.id,
        addedAt: DateTime.now().toIso8601String(),
      ),
    );
    setState(() => _selectedItems = updated);
  }

  Future<void> _persistSubmission(String nextStatus) async {
    if (_saving) return;
    if (_hasHold) {
      _showMessage(
        'Cannot submit while ${AdvisingEngine.advisingHoldLabel(_user)} is active.',
      );
      return;
    }
    if (nextStatus == 'submitted') {
      if (_selectedItems.isEmpty) {
        _showMessage('Select at least one course before submitting.');
        return;
      }
      if (_clashes.isNotEmpty) {
        _showMessage('Resolve schedule clashes before submitting.');
        return;
      }
      if (_selectedCredits < _effectiveState.minCredits ||
          _selectedCredits > _creditLimit) {
        _showMessage(
          'Total credits must be between ${_effectiveState.minCredits.toStringAsFixed(0)} and ${_creditLimit.toStringAsFixed(1)} Cr.',
        );
        return;
      }
    }

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      setState(() {
        _status = nextStatus;
      });
      AppHaptics.success();
      _showMessage(
        nextStatus == 'submitted'
            ? 'Advising plan submitted for faculty advisor approval.'
            : 'Advising draft saved.',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final uid = supabase.currentUser?.id ?? _user.id;
      final saved = await supabase.upsertAdvisingSubmission({
        if (_submissionId != null && _submissionId!.isNotEmpty)
          'id': _submissionId,
        'student_profile_id': uid,
        'student_id': _user.studentId ?? _user.campusId,
        'student_name': _user.name,
        'department_id': _resolvedDeptId ?? _user.departmentId,
        'department_code': (_resolvedDeptCode ??
                _user.departmentCode ??
                (_user.department.trim().isNotEmpty
                    ? _user.department.trim()
                    : 'GEN'))
            .toUpperCase(),
        'semester_name': _resolvedSemesterName ??
            _user.semesterName ??
            _user.batch ??
            'Current Term',
        'cgpa': _effectiveCgpa,
        'max_credits': _creditLimit,
        'selected_courses': _selectedItems.map((e) => e.toJson()).toList(),
        'status': nextStatus,
        if (nextStatus == 'submitted')
          'submitted_at': DateTime.now().toIso8601String(),
      });
      if (!mounted) return;
      setState(() {
        _submissionId = saved['id']?.toString() ?? _submissionId;
        _status = (saved['status'] ?? nextStatus).toString();
      });
      AppHaptics.success();
      _showMessage(
        nextStatus == 'submitted'
            ? 'Advising plan submitted to advisor!'
            : 'Advising draft saved.',
      );
    } catch (e) {
      if (!mounted) return;
      _showMessage('Could not save advising plan: $e');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _openReviewSheet() {
    bool policyAccepted = true;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = ctx.appColors;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final clashes = _clashes;
            final canConfirm = !_hasHold &&
                clashes.isEmpty &&
                _selectedItems.isNotEmpty &&
                _selectedCredits >= _effectiveState.minCredits &&
                _selectedCredits <= _creditLimit &&
                policyAccepted;

            return Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: AppRadius.roundedSheet,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: AppSpacing.lg,
                      right: AppSpacing.lg,
                      top: AppSpacing.md,
                      bottom:
                          MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.lg,
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Review Advising Slip',
                                  style: AppTypography.screenTitle(ctx),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              UcBadge(
                                label:
                                    '${_selectedCredits.toStringAsFixed(1)} / ${_creditLimit.toStringAsFixed(1)} Cr',
                                variant: _selectedCredits > _creditLimit
                                    ? UcBadgeVariant.danger
                                    : UcBadgeVariant.brand,
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          for (final item in _selectedItems)
                            Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.xs),
                              child: UcCard(
                                backgroundColor: colors.surface2,
                                padding: const EdgeInsets.all(AppSpacing.sm),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.courseCode,
                                        style: AppTypography.monospace(ctx),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Flexible(
                                      child: Text(
                                        item.sectionId.toUpperCase(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.end,
                                        style: AppTypography.metadata(ctx),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (clashes.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.sm),
                            UcCard(
                              backgroundColor: colors.dangerSoft,
                              borderColor: colors.danger,
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              child: Text(
                                'Schedule clash detected: ${clashes.first.courseA} vs ${clashes.first.courseB} (${clashes.first.day})',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.danger,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.sm),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: policyAccepted,
                            onChanged: (v) {
                              setSheetState(() => policyAccepted = v ?? false);
                            },
                            title: const Text(
                              'I confirm my selected sections have no exam conflicts.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          UcButton(
                            label: 'Confirm & Send to Advisor',
                            width: double.infinity,
                            isLoading: _saving,
                            onPressed: canConfirm
                                ? () {
                                    Navigator.pop(ctx);
                                    _persistSubmission('submitted');
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showMessage(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openPayments() {
    if (widget.onOpenPayments != null) {
      widget.onOpenPayments!();
      return;
    }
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
    final cgpa = _effectiveCgpa > 0 ? _effectiveCgpa : (user.cgpa ?? 0.0);
    final query = _searchCtrl.text.trim().toLowerCase();
    final selectedCat = _categories[_categoryIdx];

    final filteredCourses = _offerings.where((c) {
      if (selectedCat != 'All' && c.category != selectedCat) return false;
      if (query.isNotEmpty &&
          !c.code.toLowerCase().contains(query) &&
          !c.title.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();

    final clashes = _clashes;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Course Advising'),
        actions: [
          IconButton(
            tooltip: 'Review Advising Slip',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: _openReviewSheet,
          ),
        ],
      ),
      bottomNavigationBar: _effectiveState.advisingEnabled
          ? _buildBottomBar(colors, clashes)
          : null,
      body: SafeArea(
        child: _loading
            ? const UcLoadingIndicator()
            : RefreshIndicator(
                onRefresh: _loadData,
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.md,
                          AppSpacing.lg,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_hasHold) ...[
                              _buildHoldBanner(colors, user),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            if (_error != null) ...[
                              UcCard(
                                backgroundColor: colors.dangerSoft,
                                borderColor: colors.danger,
                                child: Row(
                                  children: [
                                    Icon(Icons.error_outline,
                                        size: 18, color: colors.danger),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.danger,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _loadData,
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            _buildStatusHeader(colors, cgpa),
                            const SizedBox(height: AppSpacing.md),
                            if (clashes.isNotEmpty) ...[
                              _buildClashBanner(colors, clashes),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            if (_effectiveState.advisingEnabled) ...[
                              UcSearchInput(
                                controller: _searchCtrl,
                                hintText: 'Search course code or title...',
                                onChanged: (_) => setState(() {}),
                                onClear: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (_effectiveState.advisingEnabled) ...[
                      SliverToBoxAdapter(
                        child: UcChipBar(
                          chips: _categories,
                          selectedIndex: _categoryIdx,
                          onSelected: (idx) {
                            AppHaptics.selection();
                            setState(() => _categoryIdx = idx);
                          },
                        ),
                      ),
                      const SliverToBoxAdapter(
                        child: SizedBox(height: AppSpacing.md),
                      ),
                    ],
                    if (_error != null && _offerings.isEmpty)
                      SliverToBoxAdapter(
                        child: UcEmptyState(
                          icon: Icons.error_outline,
                          title: 'Could Not Load Advising',
                          subtitle: _error!,
                          actionLabel: 'Retry',
                          onAction: _loadData,
                        ),
                      )
                    else if (filteredCourses.isEmpty)
                      const SliverToBoxAdapter(
                        child: UcEmptyState(
                          icon: Icons.playlist_add_check_outlined,
                          title: 'No Courses Match Filter',
                          subtitle:
                              'Adjust your search or category filter to inspect available offerings.',
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                        ),
                        sliver: SliverList.separated(
                          itemCount: filteredCourses.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (context, idx) =>
                              _buildCourseCard(colors, filteredCourses[idx]),
                        ),
                      ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: AppSpacing.xxl),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildHoldBanner(AppColors colors, UserProfile user) {
    return UcCard(
      backgroundColor: colors.dangerSoft,
      borderColor: colors.danger,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.block_outlined, color: colors.danger),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: UcBadge(
                  label: AdvisingEngine.advisingHoldLabel(user).toUpperCase(),
                  variant: UcBadgeVariant.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            user.holdReason ??
                'Course add/drop and advising submission are disabled until this hold is cleared.',
            style: TextStyle(fontSize: 12, color: colors.fg),
          ),
          if (user.financialHold) ...[
            const SizedBox(height: AppSpacing.sm),
            UcButton(
              label: 'Resolve Dues',
              height: 44,
              variant: UcButtonVariant.dangerTonal,
              icon: const Icon(Icons.payments_outlined, size: 18),
              onPressed: _openPayments,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusHeader(AppColors colors, double cgpa) {
    final badgeVariant = _status == 'approved'
        ? UcBadgeVariant.success
        : (_status == 'submitted'
            ? UcBadgeVariant.brand
            : (_status == 'revision_requested'
                ? UcBadgeVariant.warning
                : UcBadgeVariant.neutral));
    final ratio = _creditLimit > 0
        ? (_selectedCredits / _creditLimit).clamp(0.0, 1.0)
        : 0.0;

    return UcCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              UcBadge(
                label: _effectiveState.advisingEnabled
                    ? _status.replaceAll('_', ' ').toUpperCase()
                    : 'FIXED CURRICULUM',
                variant: badgeVariant,
              ),
              UcBadge(
                label: 'MODE: ${_effectiveState.effectiveMode.toUpperCase()}',
                variant: UcBadgeVariant.brand,
              ),
              UcBadge(
                label: _creditLimit > 0 &&
                        cgpa >=
                            GradingEngine.getHonorThresholdForScale(
                              _gradingScale,
                            )
                    ? 'HONOR CAP: ${_creditLimit.toStringAsFixed(1)} CR'
                    : 'MAX: ${_creditLimit.toStringAsFixed(1)} CR',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_selectedCredits.toStringAsFixed(1)} / ${_creditLimit.toStringAsFixed(1)} Cr Selected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cardTitle(context),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  'Min ${_effectiveState.minCredits.toStringAsFixed(0)} • Max ${_creditLimit.toStringAsFixed(0)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.metadata(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 7,
              backgroundColor: colors.surface2,
              color: _selectedCredits > _creditLimit
                  ? colors.danger
                  : colors.brand,
            ),
          ),
          if (_advisorNote != null && _advisorNote!.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.warningSoft,
                borderRadius: AppRadius.roundedSm,
              ),
              child: Text(
                'Advisor Note: $_advisorNote',
                style: TextStyle(fontSize: 12, color: colors.fg),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildClashBanner(AppColors colors, List<AdvisingClash> clashes) {
    return UcCard(
      backgroundColor: colors.dangerSoft,
      borderColor: colors.danger,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_outlined, color: colors.danger),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Schedule Clash Detected (${clashes.length})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.danger,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final c in clashes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• ${c.courseA} conflicts with ${c.courseB} on ${c.day} (${c.timeSlot})',
                style: TextStyle(fontSize: 12, color: colors.fg),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCourseCard(AppColors colors, AdvisingCourse course) {
    final selected = _selectedFor(course.code);
    final isSelected = selected != null;
    final canEditCourse =
        _effectiveState.advisingEnabled && !_hasHold && _isEditableStatus;

    return UcCard(
      borderColor: isSelected ? colors.brand : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  course.code,
                  style: AppTypography.monospace(
                    context,
                    fontSize: 12,
                    color: colors.brand,
                  ),
                ),
              ),
              UcBadge(label: '${course.credits.toStringAsFixed(1)} Cr'),
              UcBadge(
                label: course.isLocked ? 'LOCKED CORE' : 'OPEN CREDIT',
                variant: course.isLocked
                    ? UcBadgeVariant.neutral
                    : UcBadgeVariant.brand,
              ),
              UcBadge(label: course.category),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(course.title, style: AppTypography.cardTitle(context)),
          if (course.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              course.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.metadata(context),
            ),
          ],
          if (course.prerequisites.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Icon(
                  course.prereqMet
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  size: 16,
                  color: course.prereqMet ? colors.success : colors.danger,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    course.prereqMet
                        ? 'Prerequisites met (${course.prerequisites.join(', ')})'
                        : 'Missing prerequisite: ${course.missingPrerequisites.join(', ')}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: course.prereqMet ? colors.success : colors.danger,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Column(
            children: course.sections.map((sec) {
              final secActive = selected?.sectionId == sec.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: InkWell(
                  borderRadius: AppRadius.roundedMd,
                  onTap: (canEditCourse && course.prereqMet && !sec.isFull)
                      ? () => _toggleCourse(course, sectionId: sec.id)
                      : null,
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: secActive ? colors.brandSoft : colors.surface2,
                      borderRadius: AppRadius.roundedMd,
                      border: Border.all(
                        color: secActive ? colors.brand : colors.line,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${sec.sectionName} • ${sec.instructor}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: secActive ? colors.brand : colors.fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              '${sec.enrolledSeats}/${sec.totalSeats} seats',
                              style: AppTypography.metadata(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${sec.days.join(', ')} • ${sec.timeSlot} • ${sec.room}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.fgMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (_effectiveState.advisingEnabled) ...[
            const SizedBox(height: AppSpacing.xs),
            UcButton(
              label: !course.prereqMet
                  ? 'Prerequisite Locked'
                  : (isSelected
                      ? (course.isLocked &&
                              _effectiveState.effectiveMode == 'hybrid'
                          ? 'Required Core (Selected)'
                          : 'Remove from Plan')
                      : 'Add to Plan'),
              height: 44,
              width: double.infinity,
              variant: !course.prereqMet
                  ? UcButtonVariant.secondary
                  : (isSelected
                      ? (course.isLocked &&
                              _effectiveState.effectiveMode == 'hybrid'
                          ? UcButtonVariant.secondary
                          : UcButtonVariant.dangerTonal)
                      : UcButtonVariant.primary),
              onPressed: (!canEditCourse ||
                      !course.prereqMet ||
                      (isSelected &&
                          course.isLocked &&
                          _effectiveState.effectiveMode == 'hybrid'))
                  ? null
                  : () => _toggleCourse(course),
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                const UcBadge(
                  label: 'AUTO-ENROLLED',
                  variant: UcBadgeVariant.success,
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => MaterialsScreen(
                          initialCourseCode: course.code,
                          initialTypeFilter: 'Syllabus',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                  label: const Text(
                    'Syllabus & Lessons',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomBar(AppColors colors, List<AdvisingClash> clashes) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final summary = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_selectedItems.length} Courses • ${_selectedCredits.toStringAsFixed(1)} Cr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.cardTitle(context),
                  ),
                  Text(
                    clashes.isNotEmpty
                        ? '${clashes.length} schedule clash(es)'
                        : 'Limit: ${_creditLimit.toStringAsFixed(1)} Cr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color:
                          clashes.isNotEmpty ? colors.danger : colors.fgMuted,
                    ),
                  ),
                ],
              );

              if (constraints.maxWidth < 460) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    summary,
                    const SizedBox(height: AppSpacing.xs),
                    if (_isEditableStatus)
                      Row(
                        children: [
                          Expanded(
                            child: UcButton(
                              label: 'Save Draft',
                              height: 44,
                              variant: UcButtonVariant.secondary,
                              isLoading: _saving,
                              onPressed: _hasHold
                                  ? null
                                  : () => _persistSubmission('draft'),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: UcButton(
                              label: 'Review & Submit',
                              height: 44,
                              onPressed: _hasHold ? null : _openReviewSheet,
                            ),
                          ),
                        ],
                      )
                    else
                      UcButton(
                        label: _status == 'submitted'
                            ? 'Withdraw Draft'
                            : 'View Advising Slip',
                        height: 44,
                        width: double.infinity,
                        variant: UcButtonVariant.secondary,
                        onPressed: _status == 'submitted' && !_hasHold
                            ? () => _persistSubmission('draft')
                            : _openReviewSheet,
                      ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: summary),
                  const SizedBox(width: AppSpacing.sm),
                  if (_isEditableStatus) ...[
                    UcButton(
                      label: 'Save Draft',
                      height: 44,
                      variant: UcButtonVariant.secondary,
                      isLoading: _saving,
                      onPressed:
                          _hasHold ? null : () => _persistSubmission('draft'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    UcButton(
                      label: 'Review & Submit',
                      height: 44,
                      onPressed: _hasHold ? null : _openReviewSheet,
                    ),
                  ] else
                    UcButton(
                      label: _status == 'submitted'
                          ? 'Withdraw Draft'
                          : 'View Advising Slip',
                      height: 44,
                      variant: UcButtonVariant.secondary,
                      onPressed: _status == 'submitted' && !_hasHold
                          ? () => _persistSubmission('draft')
                          : _openReviewSheet,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
