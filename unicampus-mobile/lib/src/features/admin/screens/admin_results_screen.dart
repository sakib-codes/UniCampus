import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';

class TabulationStudentRow {
  final UserProfile student;
  final List<BdSubjectScoreEntry> subjects;
  final int gradedCount;
  final int totalSubjectCount;
  final bool hasIncompleteCoverage;
  final double totalMarks;
  final double gpaWithoutOptional;
  final double optionalBonusPoints;
  final double finalGpa;
  final String letterGrade;
  final bool isPass;
  final int? meritPosition;

  const TabulationStudentRow({
    required this.student,
    required this.subjects,
    required this.gradedCount,
    this.totalSubjectCount = 0,
    this.hasIncompleteCoverage = false,
    required this.totalMarks,
    required this.gpaWithoutOptional,
    required this.optionalBonusPoints,
    required this.finalGpa,
    required this.letterGrade,
    required this.isPass,
    this.meritPosition,
  });

  TabulationStudentRow copyWithRank(int? rank) {
    return TabulationStudentRow(
      student: student,
      subjects: subjects,
      gradedCount: gradedCount,
      totalSubjectCount: totalSubjectCount,
      hasIncompleteCoverage: hasIncompleteCoverage,
      totalMarks: totalMarks,
      gpaWithoutOptional: gpaWithoutOptional,
      optionalBonusPoints: optionalBonusPoints,
      finalGpa: finalGpa,
      letterGrade: letterGrade,
      isPass: isPass,
      meritPosition: rank,
    );
  }
}

class AdminResultsScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialDepartmentsOverride;
  final List<ExamTermItem>? initialExamTermsOverride;
  final List<UserProfile>? initialStudentsOverride;

  const AdminResultsScreen({
    super.key,
    this.initialDepartmentsOverride,
    this.initialExamTermsOverride,
    this.initialStudentsOverride,
  });

  static String buildTabulationCsv(
    List<TabulationStudentRow> rows, {
    required String examTermName,
    required String departmentCode,
    required String gradingScale,
  }) {
    String q(Object? v) {
      var s = (v ?? '').toString();
      const formulaPrefixes = ['=', '+', '-', '@', '\t', '\r'];
      if (s.isNotEmpty && formulaPrefixes.any(s.startsWith)) {
        s = "'$s";
      }
      s = s
          .replaceAll('\r\n', ' ')
          .replaceAll('\r', ' ')
          .replaceAll('\n', ' ')
          .replaceAll('"', '""');
      return '"$s"';
    }

    final header = [
      'Merit Rank',
      'Roll/ID',
      'Student Name',
      'Department',
      'Term',
      'Scale',
      'Graded Subjects',
      'Total Marks',
      '4th Subject Bonus',
      'Final GPA',
      'Letter Grade',
      'Status',
    ].map(q).join(',');

    final lines = <String>[header];
    for (final r in rows) {
      final ungraded = r.gradedCount == 0;
      final rollOrId = r.student.classRoll != null
          ? 'Roll ${r.student.classRoll}'
          : (r.student.studentId ?? r.student.campusId);
      final safeTotal = GradingEngine.sanitizeFinite(r.totalMarks);
      final safeBonus = GradingEngine.sanitizeFinite(r.optionalBonusPoints);
      final safeGpa = GradingEngine.sanitizeFinite(r.finalGpa);

      final statusLabel = ungraded
          ? 'Not Graded'
          : (r.hasIncompleteCoverage
              ? '${r.isPass ? 'Passed' : 'Failed'} (Incomplete ${r.gradedCount}/${r.totalSubjectCount > 0 ? r.totalSubjectCount : r.subjects.length})'
              : (r.isPass ? 'Passed' : 'Failed'));

      lines.add(
        [
          r.meritPosition?.toString() ?? '—',
          rollOrId,
          r.student.name,
          departmentCode,
          examTermName,
          gradingScale == 'gpa_5' ? 'GPA 5.00' : 'CGPA 4.00',
          r.gradedCount.toString(),
          ungraded ? 'Not Graded' : safeTotal.toStringAsFixed(1),
          ungraded ? '—' : safeBonus.toStringAsFixed(2),
          ungraded ? 'Not Graded' : safeGpa.toStringAsFixed(2),
          ungraded ? 'Not Graded' : r.letterGrade,
          statusLabel,
        ].map(q).join(','),
      );
    }
    return lines.join('\n');
  }

  static String _normCourseCode(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return '';
    final normalized = AdvisingEngine.normalizeCourseCode(cleaned);
    return normalized.isNotEmpty ? normalized : cleaned.toUpperCase();
  }

  static double _parseSubjectCredit(
    Map<String, dynamic>? gradeRow,
    Map<String, dynamic>? subjectMeta,
  ) {
    final rawGrade = gradeRow?['credits'];
    if (rawGrade != null) {
      final parsed = rawGrade is num
          ? rawGrade.toDouble()
          : double.tryParse(rawGrade.toString());
      if (parsed != null && parsed.isFinite && parsed >= 0) {
        return parsed;
      }
    }
    final rawSub = subjectMeta?['credit'];
    if (rawSub != null) {
      final parsed = rawSub is num
          ? rawSub.toDouble()
          : double.tryParse(rawSub.toString());
      if (parsed != null && parsed.isFinite && parsed >= 0) {
        return parsed;
      }
    }
    return 3.0;
  }

  static BdSubjectScoreEntry _entryFromGradeRow(
    Map<String, dynamic> gradeRow, {
    required String displayCode,
    required String displayTitle,
    required double credits,
    required bool defaultOptional,
    required String scale,
    required bool isLive,
  }) {
    final isSubmitted = gradeRow['is_submitted'] == true;
    final rawTotal = gradeRow['total'];
    final total = GradingEngine.sanitizeFinite(
      rawTotal is num
          ? rawTotal.toDouble()
          : double.tryParse(rawTotal?.toString() ?? '') ?? 0.0,
    );

    if (isLive && !isSubmitted) {
      return BdSubjectScoreEntry(
        courseCode: displayCode,
        courseTitle: displayTitle,
        totalMarks: 0.0,
        gpa: 0.0,
        letterGrade: total > 0 ? 'Draft (Not Submitted)' : 'Not Graded',
        isOptionalSubject:
            gradeRow['is_optional_subject'] == true || defaultOptional,
        passedComponents: false,
        isGraded: false,
        credits: credits,
      );
    }

    final cqOk = gradeRow['cq_passed'] != false;
    final mcqOk = gradeRow['mcq_passed'] != false;
    final pracOk = gradeRow['practical_passed'] != false;
    final compOk = cqOk && mcqOk && pracOk;
    final calc = GradingEngine.calculateGradeByScale(total, scale: scale);
    final rawGpa = gradeRow['gpa'];
    final parsedGpa = rawGpa is num
        ? GradingEngine.sanitizeFinite(rawGpa.toDouble())
        : (double.tryParse(rawGpa?.toString() ?? '') ?? calc.gpa);
    final effectiveGpa = compOk ? parsedGpa : 0.0;
    final letter = compOk
        ? (gradeRow['letter_grade']?.toString() ?? calc.letterGrade)
        : 'F';

    return BdSubjectScoreEntry(
      courseCode: displayCode,
      courseTitle: displayTitle,
      totalMarks: total,
      gpa: effectiveGpa,
      letterGrade: letter,
      isOptionalSubject:
          gradeRow['is_optional_subject'] == true || defaultOptional,
      passedComponents: compOk,
      isGraded: true,
      credits: credits,
    );
  }

  /// Builds the full subject list for a student's tabulation & marksheet.
  /// Keeps `termSubjects` first, then appends any additional cross-semester,
  /// retake, or unmapped graded subjects for that student so submitted marks
  /// never vanish when the subject's semester differs from the student's.
  @visibleForTesting
  static List<BdSubjectScoreEntry> buildStudentSubjectEntries({
    required List<Map<String, dynamic>> termSubjects,
    required List<Map<String, dynamic>> allDeptSubjects,
    required List<Map<String, dynamic>> studentGrades,
    String? studentReligion,
    required String scale,
    required bool isLive,
  }) {
    final seenCodes = <String>{};
    final deptByCode = <String, Map<String, dynamic>>{};
    for (final sub in allDeptSubjects) {
      final key = _normCourseCode((sub['code'] ?? '').toString());
      if (key.isNotEmpty) {
        deptByCode.putIfAbsent(key, () => sub);
      }
    }

    Map<String, dynamic>? findBestGrade(String normalizedCode) {
      Map<String, dynamic>? fallback;
      for (final g in studentGrades) {
        if (_normCourseCode((g['course_code'] ?? '').toString()) !=
            normalizedCode) {
          continue;
        }
        if (g['is_submitted'] == true) return g;
        fallback ??= g;
      }
      return fallback;
    }

    final entries = <BdSubjectScoreEntry>[];
    for (final sub in termSubjects) {
      final code = (sub['code'] ?? '').toString();
      final norm = _normCourseCode(code);
      if (norm.isNotEmpty) seenCodes.add(norm);
      final rawTitle = (sub['title'] ?? code).toString();
      final title =
          GradingEngine.resolveReligionSubjectTitle(rawTitle, studentReligion);
      final isOpt = sub['is_optional_subject'] == true;
      final gradeRow = norm.isNotEmpty ? findBestGrade(norm) : null;
      final credits = _parseSubjectCredit(gradeRow, sub);

      if (gradeRow == null) {
        entries.add(
          BdSubjectScoreEntry(
            courseCode: code,
            courseTitle: title,
            totalMarks: 0.0,
            gpa: 0.0,
            letterGrade: isLive ? 'Not Graded' : 'F',
            isOptionalSubject: isOpt,
            passedComponents: !isLive,
            isGraded: false,
            credits: credits,
          ),
        );
      } else {
        entries.add(
          _entryFromGradeRow(
            gradeRow,
            displayCode: code,
            displayTitle: title,
            credits: credits,
            defaultOptional: isOpt,
            scale: scale,
            isLive: isLive,
          ),
        );
      }
    }

    // Append any extra graded subjects not present in `termSubjects`
    final orderedGrades = <Map<String, dynamic>>[
      ...studentGrades.where((g) => g['is_submitted'] == true),
      ...studentGrades.where((g) => g['is_submitted'] != true),
    ];
    for (final g in orderedGrades) {
      final rawCode = (g['course_code'] ?? '').toString();
      final norm = _normCourseCode(rawCode);
      if (norm.isEmpty || seenCodes.contains(norm)) continue;
      seenCodes.add(norm);

      final meta = deptByCode[norm];
      final displayCode = (meta?['code'] ?? rawCode).toString();
      final rawTitle = (meta?['title'] ??
              (g['course_title']?.toString().trim().isNotEmpty == true
                  ? g['course_title']
                  : displayCode))
          .toString();
      final displayTitle =
          GradingEngine.resolveReligionSubjectTitle(rawTitle, studentReligion);
      final credits = _parseSubjectCredit(g, meta);
      final defaultOpt = meta?['is_optional_subject'] == true;

      final isSubmitted = g['is_submitted'] == true;
      final rawTotal = g['total'];
      final total = GradingEngine.sanitizeFinite(
        rawTotal is num
            ? rawTotal.toDouble()
            : double.tryParse(rawTotal?.toString() ?? '') ?? 0.0,
      );
      if (isLive && !isSubmitted && total <= 0) {
        continue;
      }

      entries.add(
        _entryFromGradeRow(
          g,
          displayCode: displayCode,
          displayTitle: displayTitle,
          credits: credits,
          defaultOptional: defaultOpt,
          scale: scale,
          isLive: isLive,
        ),
      );
    }

    return entries;
  }

  @override
  State<AdminResultsScreen> createState() => _AdminResultsScreenState();
}

class _AdminResultsScreenState extends State<AdminResultsScreen> {
  List<Map<String, dynamic>> _departments = [];
  List<AcademicProgramItem> _programs = [];
  List<Map<String, dynamic>> _semesters = [];
  List<Map<String, dynamic>> _subjects = [];
  List<UserProfile> _students = [];
  List<ExamTermItem> _examTerms = [];
  List<Map<String, dynamic>> _grades = [];

  String _selectedDeptId = '';
  String _selectedTermLabel = '';
  String _selectedExamTermId = '';
  bool _isLoading = false;
  bool _isSaving = false;

  StreamSubscription<List<Map<String, dynamic>>>? _termsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _gradesSub;

  @override
  void initState() {
    super.initState();
    final supabase = SupabaseService.instance;
    if (widget.initialDepartmentsOverride != null ||
        widget.initialExamTermsOverride != null ||
        widget.initialStudentsOverride != null) {
      _departments = widget.initialDepartmentsOverride ?? const [];
      _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);
      _examTerms = widget.initialExamTermsOverride ?? const [];
      _students = widget.initialStudentsOverride ?? const [];
      _syncInitialSelections();
    } else if (!supabase.isLiveMode) {
      _departments =
          List<Map<String, dynamic>>.from(MockData.demoAdminDepartments);
      _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);
      _examTerms = List<ExamTermItem>.from(MockData.demoExamTerms);
      _students = List<UserProfile>.from(MockData.demoStudents);
      _subjects = [
        for (final entry in MockData.demoSubjectsByDept.entries)
          for (final s in entry.value)
            {...s, 'department_id': entry.key},
      ];
      _grades = _buildDemoGrades();
      _syncInitialSelections();
    } else {
      _departments = [];
      _programs = [];
      _semesters = [];
      _subjects = [];
      _students = [];
      _examTerms = [];
      _grades = [];
      _initLive();
    }
  }

  List<Map<String, dynamic>> _buildDemoGrades() => const [];

  String _matchingTermIdForSelectedDept() {
    if (_examTerms.isEmpty) return '';
    final deptSlug = _selectedDept?['program_slug']?.toString().trim();
    if (deptSlug != null && deptSlug.isNotEmpty) {
      for (final t in _examTerms) {
        if (t.programSlug == deptSlug) return t.id;
      }
    }
    return _examTerms.first.id;
  }

  void _syncInitialSelections() {
    final user = AuthController.instance.user;
    final isDeptAdmin =
        user.adminRole?.trim().toLowerCase() == 'dept_admin' &&
            (user.departmentId ?? '').isNotEmpty;
    if (isDeptAdmin) {
      _selectedDeptId = user.departmentId!;
    } else if (_departments.isNotEmpty) {
      _selectedDeptId = (_departments.first['id'] ?? '').toString();
    }
    _syncTermLabelsForDept();
    if (_examTerms.isNotEmpty) {
      _selectedExamTermId = _matchingTermIdForSelectedDept();
    }
  }

  void _syncTermLabelsForDept() {
    final labels = _termLabelsForDept(_selectedDeptId);
    if (labels.isNotEmpty && !labels.contains(_selectedTermLabel)) {
      _selectedTermLabel = labels.firstWhere(
        (l) => _students.any(
          (s) => s.departmentId == _selectedDeptId && s.semesterName == l,
        ),
        orElse: () => labels.first,
      );
    } else if (labels.isEmpty) {
      _selectedTermLabel = '';
    }
  }

  Future<void> _initLive() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _termsSub?.cancel();
    _termsSub = supabase.streamExamTerms().listen((rows) {
      if (!mounted) return;
      setState(() {
        _examTerms = rows.map(ExamTermItem.fromSupabase).toList();
      });
    }, onError: (_) {});

    _gradesSub?.cancel();
    _gradesSub = supabase.streamStudentGrades().listen((_) {
      if (mounted) _loadGradesOnly();
    }, onError: (_) {});

    await _loadLiveData();
  }

  Future<void> _loadGradesOnly() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    try {
      // Fetch without SQL departmentId/examTermId filter so rows saved by
      // cross-department teachers or matched by exam_term_name are included.
      final rows = await supabase.fetchStudentGrades();
      if (!mounted) return;
      setState(() => _grades = rows);
    } catch (_) {}
  }

  Future<void> _loadLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchSemesters(),
        supabase.fetchSubjects(),
        supabase.fetchAllProfiles(),
        supabase.fetchExamTerms(),
      ]);
      if (!mounted) return;

      final depts = results[0];
      final progs = results[1].map(AcademicProgramItem.fromSupabase).toList();
      final sems = results[2];
      final subs = results[3];
      final profs = results[4]
          .map(UserProfile.fromSupabase)
          .where((p) => p.role == UserRole.student && p.isApproved)
          .toList();
      final terms = results[5].map(ExamTermItem.fromSupabase).toList();

      setState(() {
        _departments = depts;
        _programs = progs;
        _semesters = sems;
        _subjects = subs;
        _students = profs;
        _examTerms = terms;
        if (_selectedDeptId.isEmpty) {
          _syncInitialSelections();
        } else {
          _syncTermLabelsForDept();
          if (_selectedExamTermId.isEmpty && terms.isNotEmpty) {
            _selectedExamTermId = _matchingTermIdForSelectedDept();
          }
        }
      });
      await _loadGradesOnly();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _termsSub?.cancel();
    _gradesSub?.cancel();
    super.dispose();
  }

  bool get _isDeptAdminLocked {
    final user = AuthController.instance.user;
    return user.adminRole?.trim().toLowerCase() == 'dept_admin' &&
        (user.departmentId ?? '').isNotEmpty;
  }

  Map<String, dynamic>? get _selectedDept {
    for (final d in _departments) {
      if (d['id']?.toString() == _selectedDeptId) return d;
    }
    return _departments.isNotEmpty ? _departments.first : null;
  }

  AcademicProgramItem? _programForDept(Map<String, dynamic>? dept) {
    if (dept == null) return null;
    final pid = dept['program_id']?.toString();
    final slug = dept['program_slug']?.toString();
    for (final p in _programs) {
      if (p.id == pid || p.slug == slug) return p;
    }
    return null;
  }

  List<String> _termLabelsForDept(String deptId) {
    Map<String, dynamic>? dept;
    for (final d in _departments) {
      if (d['id']?.toString() == deptId) {
        dept = d;
        break;
      }
    }
    if (dept == null) return const [];
    final rawLabels = dept['term_labels'];
    if (rawLabels is List && rawLabels.isNotEmpty) {
      return rawLabels.map((e) => e.toString()).toList();
    }
    final deptSems = _semesters
        .where((s) => s['department_id']?.toString() == deptId)
        .map((s) => (s['name'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .toList();
    if (deptSems.isNotEmpty) return deptSems;
    return _programForDept(dept)?.termLabels ?? const [];
  }

  String get _effectiveScale {
    final dept = _selectedDept;
    final prog = _programForDept(dept);
    return resolveEffectiveGradingScale(prog, department: dept);
  }

  ExamTermItem? get _activeExamTerm {
    for (final t in _examTerms) {
      if (t.id == _selectedExamTermId) return t;
    }
    return _examTerms.isNotEmpty ? _examTerms.first : null;
  }

  List<TabulationStudentRow> _computeTabulation() {
    final dept = _selectedDept;
    if (dept == null) return const [];
    final deptId = (dept['id'] ?? '').toString();
    final isLive = SupabaseService.instance.isLiveMode;
    final scale = _effectiveScale;

    final deptStudents = _students.where((s) {
      if (s.role != UserRole.student || !s.isApproved) return false;
      final matchesDept = s.departmentId == deptId ||
          (s.departmentCode != null &&
              s.departmentCode == dept['code']?.toString());
      if (!matchesDept) return false;
      if (_selectedTermLabel.isNotEmpty &&
          s.semesterName != null &&
          s.semesterName!.isNotEmpty) {
        return s.semesterName == _selectedTermLabel;
      }
      return true;
    }).toList();

    final semesterNameById = <String, String>{};
    for (final sem in _semesters) {
      final sid = sem['id']?.toString();
      final sname = sem['name']?.toString().trim();
      if (sid != null && sid.isNotEmpty && sname != null && sname.isNotEmpty) {
        semesterNameById[sid] = sname;
      }
    }

    final allDeptSubjects = _subjects
        .where((sub) => sub['department_id']?.toString() == deptId)
        .toList();

    final termSubjects = allDeptSubjects.where((sub) {
      var semName = sub['semester_name']?.toString().trim();
      if (semName == null || semName.isEmpty) {
        final semId = sub['semester_id']?.toString();
        if (semId != null && semId.isNotEmpty) {
          semName = semesterNameById[semId];
        }
      }
      if (_selectedTermLabel.isNotEmpty &&
          semName != null &&
          semName.isNotEmpty) {
        return semName == _selectedTermLabel;
      }
      return true;
    }).toList();

    final activeTermNameLower =
        (_activeExamTerm?.name ?? '').trim().toLowerCase();

    final rows = <TabulationStudentRow>[];
    for (final student in deptStudents) {
      final sid = (student.studentId ?? student.campusId).trim();
      final sidLower = sid.toLowerCase();
      final pidLower = student.id.trim().toLowerCase();

      final studentGrades = _grades.where((g) {
        final gSid = (g['student_id'] ?? '').toString().trim().toLowerCase();
        final gPid =
            (g['student_profile_id'] ?? '').toString().trim().toLowerCase();
        final sameStu = (sidLower.isNotEmpty && gSid == sidLower) ||
            (pidLower.isNotEmpty && gPid == pidLower);
        if (!sameStu) return false;
        if (_selectedExamTermId.isEmpty) return true;
        final gTerm = (g['exam_term_id'] ?? '').toString().trim();
        final gTermName =
            (g['exam_term_name'] ?? '').toString().trim().toLowerCase();
        if (gTerm.isNotEmpty) return gTerm == _selectedExamTermId;
        if (activeTermNameLower.isNotEmpty && gTermName.isNotEmpty) {
          return gTermName == activeTermNameLower;
        }
        return false;
      }).toList();

      final entries = AdminResultsScreen.buildStudentSubjectEntries(
        termSubjects: termSubjects,
        allDeptSubjects: allDeptSubjects,
        studentGrades: studentGrades,
        studentReligion: student.religion,
        scale: scale,
        isLive: isLive,
      );
      final gradedCount = entries.where((e) => e.isGraded).length;

      final hasIncomplete =
          entries.isNotEmpty && GradingEngine.hasIncompleteCoverage(entries);
      if (gradedCount == 0 && isLive) {
        rows.add(
          TabulationStudentRow(
            student: student,
            subjects: entries,
            gradedCount: 0,
            totalSubjectCount: entries.length,
            hasIncompleteCoverage: hasIncomplete,
            totalMarks: 0.0,
            gpaWithoutOptional: 0.0,
            optionalBonusPoints: 0.0,
            finalGpa: 0.0,
            letterGrade: 'Not Graded',
            isPass: false,
          ),
        );
      } else {
        final gradedOnly = entries.where((e) => e.isGraded).toList();
        final calcList = gradedOnly.isNotEmpty ? gradedOnly : entries;
        final summary = scale == 'gpa_5'
            ? GradingEngine.calculateBdCombinedGpa(calcList)
            : GradingEngine.calculateUgcCgpa(calcList);
        rows.add(
          TabulationStudentRow(
            student: student,
            subjects: entries,
            gradedCount: gradedCount,
            totalSubjectCount: entries.length,
            hasIncompleteCoverage: hasIncomplete,
            totalMarks: summary.totalMarks,
            gpaWithoutOptional: summary.gpaWithoutOptional,
            optionalBonusPoints: summary.optionalBonusPoints,
            finalGpa: summary.finalGpa,
            letterGrade: summary.letterGrade,
            isPass: summary.isPass,
          ),
        );
      }
    }

    return GradingEngine.rankTabulationStudents<TabulationStudentRow>(
      rows,
      isPass: (r) => r.isPass && r.gradedCount > 0,
      finalGpa: (r) => r.finalGpa,
      totalMarks: (r) => r.totalMarks,
      studentId: (r) => r.student.studentId ?? r.student.campusId,
      copyWithRank: (r, rank) => r.copyWithRank(rank),
    );
  }

  Future<void> _togglePublish(ExamTermItem term) async {
    if (_isDeptAdminLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Super Admin authority required to publish exam terms.',
          ),
        ),
      );
      return;
    }
    final nextPublished = !term.isPublished;
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _examTerms = _examTerms
            .map(
              (t) => t.id == term.id
                  ? t.copyWith(isPublished: nextPublished)
                  : t,
            )
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextPublished
                ? 'Published "${term.name}".'
                : 'Set "${term.name}" to Draft.',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await supabase.toggleExamTermPublish(
        termId: term.id,
        isPublished: nextPublished,
      );
      await supabase.insertAuditLog({
        'category': 'Gradebook',
        'title': nextPublished ? 'Exam Term Published' : 'Exam Term Unpublished',
        'description': '${term.name} (${term.academicYear}) set to ${nextPublished ? 'Published' : 'Draft'}.',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveData();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              nextPublished
                  ? 'Published "${term.name}" to Student & Guardian portals.'
                  : 'Set "${term.name}" back to Draft.',
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update exam term: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _openCreateExamTermSheet() {
    if (_isDeptAdminLocked) return;
    final colors = context.appColors;
    final prog = _programForDept(_selectedDept);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return _CreateExamTermSheet(
          colors: colors,
          onSave: ({
            required String name,
            required String examType,
            required String academicYear,
          }) {
            return _createExamTerm(
              name: name,
              examType: examType,
              academicYear: academicYear,
              programId: prog?.id,
              programSlug: prog?.slug ?? 'undergraduate',
            );
          },
        );
      },
    );
  }

  Future<void> _createExamTerm({
    required String name,
    required String examType,
    required String academicYear,
    String? programId,
    required String programSlug,
  }) async {
    if (_isDeptAdminLocked) return;
    final cleanYear = academicYear.trim().isEmpty
        ? DateTime.now().year.toString()
        : academicYear.trim();
    final cleanSlug =
        programSlug.trim().isEmpty ? 'undergraduate' : programSlug.trim();
    final canonicalName =
        SupabaseService.canonicalExamTermName(examType, cleanYear);
    final canonicalLower = canonicalName.toLowerCase();

    ExamTermItem? existing;
    for (final t in _examTerms) {
      final tSlug = t.programSlug.trim();
      final slugMatch = tSlug == cleanSlug || tSlug.isEmpty;
      final yearMatch = t.academicYear.trim() == cleanYear;
      final typeOrNameMatch = t.examType.trim() == examType.trim() ||
          t.name.trim().toLowerCase() == canonicalLower;
      if (slugMatch && yearMatch && typeOrNameMatch) {
        existing = t;
        break;
      }
    }
    if (existing != null) {
      final matched = existing;
      setState(() => _selectedExamTermId = matched.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '"${matched.name}" already exists — selected existing term.',
          ),
        ),
      );
      return;
    }

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      final created = ExamTermItem(
        id: 'term-demo-${DateTime.now().millisecondsSinceEpoch}',
        programId: programId,
        programSlug: cleanSlug,
        academicYear: cleanYear,
        name: canonicalName,
        examType: examType,
        weightPercent: 100,
        isPublished: false,
      );
      setState(() {
        _examTerms = [created, ..._examTerms];
        _selectedExamTermId = created.id;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created exam term "$canonicalName".')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final res = await supabase.createExamTerm(
        programId: programId,
        programSlug: cleanSlug,
        academicYear: cleanYear,
        name: canonicalName,
        examType: examType,
      );
      final savedName = (res['name'] ?? canonicalName).toString();
      await supabase.insertAuditLog({
        'category': 'Gradebook',
        'title': 'Exam Term Created',
        'description': '$savedName ($examType · $cleanYear)',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveData();
      if (!mounted) return;
      final createdId = res['id']?.toString();
      if (createdId != null && createdId.isNotEmpty) {
        setState(() => _selectedExamTermId = createdId);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created exam term "$savedName".')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to create exam term: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _openReportCardSheet(TabulationStudentRow row) {
    final colors = context.appColors;
    final scale = _effectiveScale;
    final termName = _activeExamTerm?.name ?? 'Current Exam Term';
    var isBn = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final ungraded = row.gradedCount == 0;
            final safeTotal = GradingEngine.sanitizeFinite(row.totalMarks);
            final safeGpa = GradingEngine.sanitizeFinite(row.finalGpa);
            final safeBonus =
                GradingEngine.sanitizeFinite(row.optionalBonusPoints);

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xl,
                  AppSpacing.xl,
                  MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.xl,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            isBn
                                ? 'একাডেমিক প্রগ্রেস রিপোর্ট কার্ড'
                                : 'Progress Report Card',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                          SizedBox(
                            height: 44,
                            child: SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(value: false, label: Text('EN')),
                                ButtonSegment(
                                  value: true,
                                  label: Text('বাংলা'),
                                ),
                              ],
                              selected: {isBn},
                              onSelectionChanged: (s) =>
                                  setSheetState(() => isBn = s.first),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        '${row.student.name} • ${row.student.studentId ?? row.student.campusId}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      Text(
                        '$termName • ${row.student.semesterName ?? _selectedTermLabel}',
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      ...row.subjects.map(
                        (s) => Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface2,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            border: Border.all(color: colors.line),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.courseTitle,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: colors.fg,
                                      ),
                                    ),
                                    Text(
                                      '${s.courseCode}${s.isOptionalSubject ? (isBn ? ' (৪র্থ বিষয়)' : ' (4th Subject)') : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.fgMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                !s.isGraded
                                    ? (isBn ? 'মূল্যায়ন বাকি' : 'Not Graded')
                                    : '${GradingEngine.sanitizeFinite(s.totalMarks).toStringAsFixed(0)} • ${s.letterGrade} (${GradingEngine.sanitizeFinite(s.gpa).toStringAsFixed(2)})',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: !s.isGraded
                                      ? colors.fgMuted
                                      : (s.letterGrade == 'F'
                                          ? colors.danger
                                          : colors.fg),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      UcCard(
                        backgroundColor: colors.surface2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ungraded
                                  ? (isBn
                                      ? 'ফলাফল: মূল্যায়ন বাকি'
                                      : 'Summary: Not Graded')
                                  : '${isBn ? 'মোট নম্বর' : 'Total Marks'}: ${safeTotal.toStringAsFixed(1)} • ${scale == 'gpa_5' ? 'GPA' : 'CGPA'}: ${safeGpa.toStringAsFixed(2)} (${row.letterGrade})',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: colors.fg,
                              ),
                            ),
                            if (!ungraded && row.hasIncompleteCoverage)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  isBn
                                      ? 'অসম্পূর্ণ ফলাফল: ${row.gradedCount}/${row.totalSubjectCount > 0 ? row.totalSubjectCount : row.subjects.length}টি বিষয়ের নম্বর দেওয়া হয়েছে'
                                      : 'Incomplete (${row.gradedCount}/${row.totalSubjectCount > 0 ? row.totalSubjectCount : row.subjects.length} subjects graded)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.warning,
                                  ),
                                ),
                              ),
                            if (!ungraded && scale == 'gpa_5')
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${isBn ? '৪র্থ বিষয় বোনাস' : '4th Subject Bonus'}: +${safeBonus.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.brand,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      UcButton(
                        label: isBn
                            ? 'রিপোর্ট কপি করুন'
                            : 'Copy Report Summary',
                        width: double.infinity,
                        height: 48,
                        onPressed: () {
                          final summary =
                              '${row.student.name} (${row.student.studentId ?? row.student.campusId}) | $termName | ${ungraded ? 'Not Graded' : '${safeGpa.toStringAsFixed(2)} (${row.letterGrade})'}';
                          Clipboard.setData(ClipboardData(text: summary));
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Report summary copied to clipboard.'),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final rows = _computeTabulation();
    final evaluated = rows.where((r) => r.gradedCount > 0).toList();
    final passed = evaluated.where((r) => r.isPass).length;
    final aPlus = evaluated.where((r) => r.letterGrade == 'A+').length;
    final passRate =
        evaluated.isEmpty ? 0 : ((passed / evaluated.length) * 100).round();
    final termLabels = _termLabelsForDept(_selectedDeptId);
    final activeTerm = _activeExamTerm;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('BD Results & Tabulation'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_isLoading || _isSaving)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      if (!_isDeptAdminLocked) ...[
                        UcButton(
                          label: '+ Exam Term',
                          height: 44,
                          variant: UcButtonVariant.outline,
                          onPressed: _openCreateExamTermSheet,
                        ),
                        if (activeTerm != null)
                          UcButton(
                            label:
                                activeTerm.isPublished ? 'Set Draft' : 'Publish',
                            height: 44,
                            variant: activeTerm.isPublished
                                ? UcButtonVariant.secondary
                                : UcButtonVariant.primary,
                            onPressed: () => _togglePublish(activeTerm),
                          ),
                      ],
                      UcButton(
                        label: 'Export CSV',
                        height: 44,
                        variant: UcButtonVariant.outline,
                        onPressed: () {
                          final csv = AdminResultsScreen.buildTabulationCsv(
                            rows,
                            examTermName: activeTerm?.name ?? 'Exam Term',
                            departmentCode:
                                (_selectedDept?['code'] ?? 'DEPT').toString(),
                            gradingScale: _effectiveScale,
                          );
                          Clipboard.setData(ClipboardData(text: csv));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Tabulation CSV copied to clipboard.'),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Filter Card
                  UcCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _departments.any(
                                  (d) => d['id']?.toString() == _selectedDeptId)
                              ? _selectedDeptId
                              : null,
                          decoration: InputDecoration(
                            labelText: _isDeptAdminLocked
                                ? 'Department (Locked to Scope)'
                                : 'Department / Group',
                          ),
                          items: _departments
                              .map(
                                (d) => DropdownMenuItem<String>(
                                  value: (d['id'] ?? '').toString(),
                                  child: Text(
                                    '${d['code']} · ${d['name']}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: _isDeptAdminLocked
                              ? null
                              : (v) {
                                  if (v == null) return;
                                  setState(() {
                                    _selectedDeptId = v;
                                    _syncTermLabelsForDept();
                                    final currentTerm = _activeExamTerm;
                                    final nextDeptSlug = _selectedDept?[
                                            'program_slug']
                                        ?.toString()
                                        .trim();
                                    if (currentTerm != null &&
                                        nextDeptSlug != null &&
                                        nextDeptSlug.isNotEmpty &&
                                        currentTerm.programSlug !=
                                            nextDeptSlug) {
                                      _selectedExamTermId =
                                          _matchingTermIdForSelectedDept();
                                    }
                                  });
                                  _loadGradesOnly();
                                },
                        ),
                        if (termLabels.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: termLabels.contains(_selectedTermLabel)
                                ? _selectedTermLabel
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Class / Semester',
                            ),
                            items: termLabels
                                .map(
                                  (l) => DropdownMenuItem<String>(
                                    value: l,
                                    child: Text(
                                      l,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _selectedTermLabel = v);
                              }
                            },
                          ),
                        ],
                        if (_examTerms.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _examTerms
                                    .any((t) => t.id == _selectedExamTermId)
                                ? _selectedExamTermId
                                : null,
                            decoration:
                                const InputDecoration(labelText: 'Exam Term'),
                            items: _examTerms
                                .map(
                                  (t) => DropdownMenuItem<String>(
                                    value: t.id,
                                    child: Text(
                                      '${t.name} (${t.isPublished ? 'Published' : 'Draft'})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() => _selectedExamTermId = v);
                              _loadGradesOnly();
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // 2x2 KPI Strip
                  GridView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: AppSpacing.md,
                      mainAxisSpacing: AppSpacing.md,
                      mainAxisExtent: 92,
                    ),
                    children: [
                      _ResultKpi(
                        label: 'Evaluated Students',
                        value: '${evaluated.length} / ${rows.length}',
                        colors: colors,
                      ),
                      _ResultKpi(
                        label: 'Passed',
                        value: '$passed ($passRate%)',
                        colors: colors,
                      ),
                      _ResultKpi(
                        label: 'A+ Achievers',
                        value: '$aPlus',
                        colors: colors,
                      ),
                      _ResultKpi(
                        label: 'Grading Rule',
                        value: _effectiveScale == 'gpa_5'
                            ? 'BD GPA 5.00'
                            : 'UGC CGPA 4.00',
                        colors: colors,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  if (rows.isEmpty)
                    const UcEmptyState(
                      icon: Icons.grading_outlined,
                      title: 'No students in this cohort',
                      subtitle:
                          'Select a department or class with approved students to view tabulation.',
                    )
                  else
                    ...rows.map((r) {
                      final ungraded = r.gradedCount == 0;
                      final safeTotal =
                          GradingEngine.sanitizeFinite(r.totalMarks);
                      final safeGpa = GradingEngine.sanitizeFinite(r.finalGpa);
                      final safeBonus =
                          GradingEngine.sanitizeFinite(r.optionalBonusPoints);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: UcCard(
                          onTap: () => _openReportCardSheet(r),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  UcBadge(
                                    label: r.meritPosition != null
                                        ? '#${r.meritPosition}'
                                        : '—',
                                    variant: r.meritPosition != null &&
                                            r.meritPosition! <= 3
                                        ? UcBadgeVariant.brand
                                        : UcBadgeVariant.neutral,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      r.student.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: colors.fg,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  UcBadge(
                                    label: ungraded
                                        ? 'Not Graded'
                                        : (r.isPass ? 'Passed' : 'Failed'),
                                    variant: ungraded
                                        ? UcBadgeVariant.neutral
                                        : (r.isPass
                                            ? UcBadgeVariant.success
                                            : UcBadgeVariant.danger),
                                  ),
                                  if (!ungraded && r.hasIncompleteCoverage) ...[
                                    const SizedBox(width: 6),
                                    UcBadge(
                                      label:
                                          'Incomplete (${r.gradedCount}/${r.totalSubjectCount > 0 ? r.totalSubjectCount : r.subjects.length})',
                                      variant: UcBadgeVariant.warning,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${r.student.classRoll != null ? 'Roll ${r.student.classRoll}' : (r.student.studentId ?? r.student.campusId)} • ${r.student.semesterName ?? _selectedTermLabel}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Wrap(
                                spacing: AppSpacing.md,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'Total: ${ungraded ? '—' : safeTotal.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      color: colors.fg,
                                    ),
                                  ),
                                  if (_effectiveScale == 'gpa_5')
                                    Text(
                                      '4th Sub Bonus: ${ungraded ? '—' : '+${safeBonus.toStringAsFixed(2)}'}',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 12,
                                        color: colors.brand,
                                      ),
                                    ),
                                  Text(
                                    'Result: ${ungraded ? '—' : '${safeGpa.toStringAsFixed(2)} (${r.letterGrade})'}',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: colors.fg,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Align(
                                alignment: Alignment.centerRight,
                                child: UcButton(
                                  label: 'Marksheet',
                                  height: 44,
                                  variant: UcButtonVariant.outline,
                                  onPressed: () => _openReportCardSheet(r),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateExamTermSheet extends StatefulWidget {
  final AppColors colors;
  final Future<void> Function({
    required String name,
    required String examType,
    required String academicYear,
  }) onSave;

  const _CreateExamTermSheet({
    required this.colors,
    required this.onSave,
  });

  @override
  State<_CreateExamTermSheet> createState() => _CreateExamTermSheetState();
}

class _CreateExamTermSheetState extends State<_CreateExamTermSheet> {
  late final TextEditingController _yearCtrl;
  String _examType = 'annual';

  @override
  void initState() {
    super.initState();
    _yearCtrl = TextEditingController(text: DateTime.now().year.toString());
    _yearCtrl.addListener(_onYearChanged);
  }

  void _onYearChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _yearCtrl.removeListener(_onYearChanged);
    _yearCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final fallbackYear = DateTime.now().year.toString();
    final effectiveYear = _yearCtrl.text.trim().isEmpty
        ? fallbackYear
        : _yearCtrl.text.trim();
    final canonicalName =
        SupabaseService.canonicalExamTermName(_examType, effectiveYear);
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
                'Create Exam Term',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _examType,
                decoration: const InputDecoration(labelText: 'Exam Type'),
                items: const [
                  DropdownMenuItem(
                    value: 'half_yearly',
                    child: Text(
                      'Half-Yearly Exam',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'annual',
                    child: Text(
                      'Annual Exam',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'pre_test',
                    child: Text(
                      'Pre-Test Exam',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'test',
                    child: Text(
                      'Test Exam',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'midterm',
                    child: Text(
                      'Midterm Exam',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'semester_final',
                    child: Text(
                      'Semester Final',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _examType = v);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _yearCtrl,
                decoration: const InputDecoration(labelText: 'Academic Year'),
              ),
              const SizedBox(height: AppSpacing.sm),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Exam Term Name (Auto-Standardized)',
                  enabled: false,
                ),
                child: Text(
                  canonicalName,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Save Exam Term',
                width: double.infinity,
                height: 48,
                onPressed: () async {
                  Navigator.pop(context);
                  await widget.onSave(
                    name: canonicalName,
                    examType: _examType,
                    academicYear: effectiveYear,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultKpi extends StatelessWidget {
  final String label;
  final String value;
  final AppColors colors;

  const _ResultKpi({
    required this.label,
    required this.value,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.fgMuted),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ],
      ),
    );
  }
}
