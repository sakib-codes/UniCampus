import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../auth/controllers/auth_controller.dart';

class GradebookScreen extends StatefulWidget {
  final String initialScale;
  final bool embedded;
  final String? initialExamTermId;

  const GradebookScreen({
    super.key,
    this.initialScale = 'cgpa_4',
    this.embedded = false,
    this.initialExamTermId,
  });

  /// Filters directory students to the teacher's department when a valid UUID
  /// departmentId is present on the teacher profile.
  static List<UserProfile> filterDirectoryStudentsForGradebook(
    List<UserProfile> directory,
    String? teacherDepartmentId,
  ) {
    final students = directory.where((u) => u.role == UserRole.student);
    if (SupabaseService.isValidUuid(teacherDepartmentId)) {
      final scopedDept = teacherDepartmentId!.trim();
      return students
          .where((u) => (u.departmentId ?? '').trim() == scopedDept)
          .toList();
    }
    return students.toList();
  }

  /// Merges existing grade rows with live student profiles, deduplicating by
  /// `student_profile_id` first (fallback normalized `student_id`).
  /// When legacy grade rows exist under an old ID format for the same profile,
  /// preserves the best row (published/submitted > higher total > latest update)
  /// and always displays the student's current `profile.studentId`.
  @visibleForTesting
  static List<Map<String, dynamic>> mergeGradebookRows({
    required List<UserProfile> students,
    required List<Map<String, dynamic>> existingGrades,
    required Map<String, dynamic> Function(UserProfile profile) buildBlankRow,
  }) {
    final liveByPid = <String, UserProfile>{};
    final liveBySid = <String, UserProfile>{};
    for (final p in students) {
      final pid = p.id.trim();
      final sid = (p.studentId ?? p.campusId).trim();
      if (pid.isNotEmpty) liveByPid[pid] = p;
      if (sid.isNotEmpty) liveBySid[sid.toLowerCase()] = p;
    }

    int scoreRow(Map<String, dynamic> r) {
      final published = r['is_submitted'] == true || r['is_published'] == true;
      final totalRaw = r['total'];
      final total = totalRaw is num
          ? totalRaw.toDouble()
          : double.tryParse(totalRaw?.toString() ?? '') ?? 0.0;
      return (published ? 100000 : 0) + (total * 100).round();
    }

    bool shouldReplace(Map<String, dynamic> current, Map<String, dynamic> candidate) {
      final curScore = scoreRow(current);
      final candScore = scoreRow(candidate);
      if (candScore != curScore) return candScore > curScore;
      final curTs = (current['updated_at'] ?? '').toString();
      final candTs = (candidate['updated_at'] ?? '').toString();
      return candTs.compareTo(curTs) > 0;
    }

    final bestByKey = <String, Map<String, dynamic>>{};
    final order = <String>[];
    final matchedProfileIds = <String>{};

    for (final raw in existingGrades) {
      final g = Map<String, dynamic>.from(raw);
      final rawPid = (g['student_profile_id'] ?? '').toString().trim();
      final rawSid = (g['student_id'] ?? '').toString().trim();
      final liveProfile =
          (rawPid.isNotEmpty ? liveByPid[rawPid] : null) ??
          (rawSid.isNotEmpty ? liveBySid[rawSid.toLowerCase()] : null);

      final resolvedPid = liveProfile?.id.trim() ?? rawPid;
      final key = resolvedPid.isNotEmpty
          ? 'p:$resolvedPid'
          : (rawSid.isNotEmpty ? 's:${rawSid.toLowerCase()}' : '');
      if (key.isEmpty) continue;

      if (liveProfile != null) {
        g['student_profile_id'] = liveProfile.id;
        g['student_id'] = liveProfile.studentId ?? liveProfile.campusId;
        g['student_name'] = liveProfile.name;
        matchedProfileIds.add(liveProfile.id.trim());
      }

      if (!bestByKey.containsKey(key)) {
        bestByKey[key] = g;
        order.add(key);
      } else if (shouldReplace(bestByKey[key]!, g)) {
        bestByKey[key] = g;
      }
    }

    final merged = <Map<String, dynamic>>[
      for (final key in order) bestByKey[key]!,
    ];

    for (final p in students) {
      final pid = p.id.trim();
      final sid = (p.studentId ?? p.campusId).trim();
      if (pid.isNotEmpty && matchedProfileIds.contains(pid)) continue;
      if (sid.isNotEmpty && bestByKey.containsKey('s:${sid.toLowerCase()}')) continue;
      merged.add(buildBlankRow(p));
    }

    return merged;
  }

  static double _finiteOrZero(double val) => val.isFinite ? val : 0.0;

  @visibleForTesting
  static ({
    double ctMax,
    double mcqMax,
    double cqMax,
    double practicalMax,
    bool enforceSeparatePass,
  }) resolveBdComponentLimits({
    String subjectType = 'Theory',
    String subjectTitle = '',
    String programSlug = '',
    String tierCategory = '',
  }) {
    final slug = programSlug.trim().toLowerCase();
    final tier = tierCategory.trim().toLowerCase();
    if (tier == 'primary' || slug.contains('primary')) {
      return (
        ctMax: 20,
        mcqMax: 0,
        cqMax: 80,
        practicalMax: 0,
        enforceSeparatePass: false,
      );
    }
    final isLab = subjectType.trim().toLowerCase() == 'lab' ||
        RegExp(
          r'\b(practical|lab|ict|physics|chemistry|biology|computer)\b',
          caseSensitive: false,
        ).hasMatch(subjectTitle);
    if (isLab) {
      return (
        ctMax: 10,
        mcqMax: 30,
        cqMax: 50,
        practicalMax: 10,
        enforceSeparatePass: true,
      );
    }
    return (
      ctMax: 0,
      mcqMax: 30,
      cqMax: 70,
      practicalMax: 0,
      enforceSeparatePass: true,
    );
  }

  static ({double total, double gpa, String letter}) calculateGradeSummary({
    required String scale,
    double attendance = 0,
    double quiz = 0,
    double midterm = 0,
    double lab = 0,
    double finalExam = 0,
    double ctMarks = 0,
    double mcqMarks = 0,
    double cqMarks = 0,
    double practicalMarks = 0,
    double ctMax = 10,
    double mcqMax = 30,
    double cqMax = 50,
    double practicalMax = 10,
    bool enforceSeparatePass = false,
  }) {
    if (scale == 'gpa_5') {
      final safeCt = ctMax > 0 ? _finiteOrZero(ctMarks) : 0.0;
      final safeMcq = mcqMax > 0 ? _finiteOrZero(mcqMarks) : 0.0;
      final safeCq = _finiteOrZero(cqMarks);
      final safePrac = practicalMax > 0 ? _finiteOrZero(practicalMarks) : 0.0;
      if (enforceSeparatePass) {
        final passEval = GradingEngine.evaluateBdSubjectPass(
          cq: safeCq,
          mcq: safeMcq,
          practical: safePrac,
          classTest: safeCt,
          cqMax: cqMax,
          mcqMax: mcqMax,
          practicalMax: practicalMax,
          enforceSeparatePass: true,
        );
        if (!passEval.passedAllComponents) {
          return (total: passEval.total, gpa: 0.00, letter: 'F');
        }
      }
      final rawTotal = safeCt + safeMcq + safeCq + safePrac;
      final total = (rawTotal.isFinite ? rawTotal : 0.0).clamp(0.0, 100.0);
      if (total >= 80) return (total: total, gpa: 5.00, letter: 'A+');
      if (total >= 70) return (total: total, gpa: 4.00, letter: 'A');
      if (total >= 60) return (total: total, gpa: 3.50, letter: 'A-');
      if (total >= 50) return (total: total, gpa: 3.00, letter: 'B');
      if (total >= 40) return (total: total, gpa: 2.00, letter: 'C');
      if (total >= 33) return (total: total, gpa: 1.00, letter: 'D');
      return (total: total, gpa: 0.00, letter: 'F');
    }

    final rawTotal = _finiteOrZero(attendance) +
        _finiteOrZero(quiz) +
        _finiteOrZero(midterm) +
        _finiteOrZero(lab) +
        _finiteOrZero(finalExam);
    final total = (rawTotal.isFinite ? rawTotal : 0.0).clamp(0.0, 100.0);
    if (total >= 80) return (total: total, gpa: 4.00, letter: 'A+');
    if (total >= 75) return (total: total, gpa: 3.75, letter: 'A');
    if (total >= 70) return (total: total, gpa: 3.50, letter: 'A-');
    if (total >= 65) return (total: total, gpa: 3.25, letter: 'B+');
    if (total >= 60) return (total: total, gpa: 3.00, letter: 'B');
    if (total >= 55) return (total: total, gpa: 2.75, letter: 'B-');
    if (total >= 50) return (total: total, gpa: 2.50, letter: 'C+');
    if (total >= 45) return (total: total, gpa: 2.25, letter: 'C');
    if (total >= 40) return (total: total, gpa: 2.00, letter: 'D');
    return (total: total, gpa: 0.00, letter: 'F');
  }

  static String buildGradebookCsv(
    List<Map<String, dynamic>> rows,
    String courseCode,
  ) {
    final buf = StringBuffer(
      'Student ID,Student Name,Course,Semester,Total,GPA,Grade,Status\n',
    );
    String esc(String v) => '"${v.replaceAll('"', '""')}"';
    for (final r in rows) {
      final sid = (r['student_id'] ?? '').toString();
      final name = (r['student_name'] ?? '').toString();
      final sem = (r['semester_name'] ?? 'Current').toString();
      final total = ((r['total'] is num)
              ? (r['total'] as num).toDouble()
              : double.tryParse(r['total']?.toString() ?? '') ?? 0.0)
          .toStringAsFixed(1);
      final gpa = ((r['gpa'] is num)
              ? (r['gpa'] as num).toDouble()
              : double.tryParse(r['gpa']?.toString() ?? '') ?? 0.0)
          .toStringAsFixed(2);
      final grade = (r['letter_grade'] ?? 'IP').toString();
      final status = r['is_submitted'] == true ? 'Published' : 'Draft';
      buf.writeln(
        '${esc(sid)},${esc(name)},${esc(courseCode)},${esc(sem)},$total,$gpa,${esc(grade)},${esc(status)}',
      );
    }
    return buf.toString();
  }

  @override
  State<GradebookScreen> createState() => _GradebookScreenState();
}

class _GradebookScreenState extends State<GradebookScreen> {
  String _selectedCourse = '';
  String _courseTitle = '';
  String _gradingScale = 'cgpa_4';
  String? _selectedExamTermId;
  String _selectedExamTermName = '';
  double _selectedSubjectCredit = 3.0;
  String _selectedSubjectType = 'Theory';
  bool _selectedSubjectOptional = false;
  String _activeProgramSlug = '';
  String _activeTierCategory = '';
  bool _isLocked = false;
  bool _isLoading = false;
  bool _isPublishing = false;
  List<String> _courseCodes = const [];
  List<Map<String, dynamic>> _examTerms = const [];

  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _gradingScale = widget.initialScale;
    _selectedExamTermId = widget.initialExamTermId;
    if (SupabaseService.instance.isLiveMode) {
      _loadLiveGradebook();
    }
  }

  Future<void> _loadLiveGradebook({
    String? overrideCourse,
    String? overrideExamTermId,
  }) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    setState(() => _isLoading = true);

    try {
      final metaResults = await Future.wait([
        supabase.fetchClassRoutines(
          teacherId: SupabaseService.isValidUuid(uid) ? uid : null,
        ),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchExamTerms(),
      ]);

      final routines = metaResults[0];
      final subjects = metaResults[1];
      final departments = metaResults[2];
      final programs = metaResults[3];
      final allExamTerms = metaResults[4];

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
      final programSlug = (program?['slug'] ?? '').toString().trim();
      final tierCategory = (program?['tier_category'] ?? '').toString().trim();

      final filteredTerms = programSlug.isEmpty
          ? allExamTerms
          : allExamTerms.where((t) {
              final tSlug = (t['program_slug'] ?? '').toString().trim();
              return tSlug.isEmpty || tSlug == programSlug;
            }).toList();
      final usableTerms =
          filteredTerms.isNotEmpty ? filteredTerms : allExamTerms;

      final courseMap = <String, String>{};
      final subjectByNorm = <String, Map<String, dynamic>>{};
      for (final s in subjects) {
        final code = SchemaNormalizer.subjectCode(s, normalize: false);
        final norm = AdvisingEngine.normalizeCourseCode(code);
        if (norm.isNotEmpty) subjectByNorm[norm] = s;
      }
      for (final r in routines) {
        final code = SchemaNormalizer.subjectCode(r, normalize: false);
        if (code.isNotEmpty) {
          courseMap[code] = SchemaNormalizer.subjectTitle(
            r,
            fallback: code,
          );
        }
      }
      if (courseMap.isEmpty) {
        for (final s in subjects) {
          final code = SchemaNormalizer.subjectCode(s, normalize: false);
          if (code.isNotEmpty) {
            courseMap[code] = SchemaNormalizer.subjectTitle(s, fallback: code);
          }
        }
      }

      final activeCode = overrideCourse ??
          (courseMap.keys.isNotEmpty ? courseMap.keys.first : '');
      final activeTitle = courseMap[activeCode] ?? '';

      if (activeCode.isEmpty) {
        if (!mounted) return;
        setState(() {
          _courseCodes = const [];
          _examTerms = usableTerms;
          _selectedCourse = '';
          _courseTitle = '';
          _rows = [];
        });
        return;
      }

      final activeTermId = overrideExamTermId ??
          _selectedExamTermId ??
          (usableTerms.isNotEmpty
              ? usableTerms.first['id']?.toString()
              : null);
      final activeTerm = usableTerms.cast<Map<String, dynamic>?>().firstWhere(
            (t) => t?['id']?.toString() == activeTermId,
            orElse: () => null,
          );
      final activeTermName = (activeTerm?['name'] ?? '').toString().trim();

      final results = await Future.wait([
        supabase.fetchStudentGrades(
          courseCode: activeCode,
          examTermId: activeTermId,
        ),
        supabase.fetchGradebookPolicies(courseCode: activeCode),
        supabase.getCampusDirectory(),
      ]);

      final existingGrades = results[0] as List<Map<String, dynamic>>;
      final policies = results[1] as List<Map<String, dynamic>>;
      final directory = results[2] as List<UserProfile>;

      final activeSubject =
          subjectByNorm[AdvisingEngine.normalizeCourseCode(activeCode)];
      final detectedScale = resolveEffectiveGradingScaleFromMap(
        program: program,
        department: dept,
        gradeRows: existingGrades,
      );
      final subjectCredit = SchemaNormalizer.credit(
        activeSubject ?? const <String, dynamic>{},
        fallback: detectedScale == 'gpa_5' ? 0.0 : 3.0,
      );
      final subjectType = (activeSubject?['type'] ?? 'Theory').toString();
      final subjectOptional = activeSubject?['is_optional_subject'] == true;
      final defaultTermLabel = detectedScale == 'gpa_5'
          ? (activeTermName.isNotEmpty ? activeTermName : 'Current Term')
          : 'Semester 1';

      final scopedStudents = GradebookScreen.filterDirectoryStudentsForGradebook(
        directory,
        user.departmentId,
      );
      final merged = GradebookScreen.mergeGradebookRows(
        students: scopedStudents,
        existingGrades: existingGrades,
        buildBlankRow: (p) => {
          'student_id': p.studentId ?? p.campusId,
          'student_profile_id': p.id,
          'student_name': p.name,
          'department_id': (p.departmentId != null &&
                  p.departmentId!.trim().isNotEmpty)
              ? p.departmentId
              : (activeSubject?['department_id']?.toString() ??
                  user.departmentId),
          'semester_name':
              (p.semesterName != null && p.semesterName!.trim().isNotEmpty)
                  ? p.semesterName!.trim()
                  : defaultTermLabel,
          'exam_term_id': ?activeTermId,
          if (activeTermName.isNotEmpty) 'exam_term_name': activeTermName,
          'course_code': activeCode,
          'course_title': activeTitle,
          'credits': subjectCredit,
          'is_optional_subject': subjectOptional,
          'section': p.sectionName ?? 'Section A',
          'instructor_name': user.name,
          'grading_scale': detectedScale,
          'attendance': 0.0,
          'quiz': 0.0,
          'midterm': 0.0,
          'lab': 0.0,
          'final_exam': 0.0,
          'cq_marks': 0.0,
          'mcq_marks': 0.0,
          'practical_marks': 0.0,
          'class_test_marks': 0.0,
          'cq_passed': true,
          'mcq_passed': true,
          'practical_passed': true,
          'total': 0.0,
          'gpa': 0.0,
          'letter_grade': 'F',
          'is_submitted': false,
        },
      );

      final isLocked =
          (policies.isNotEmpty && policies.first['is_locked'] == true) ||
              (activeTerm?['is_locked'] == true);

      if (!mounted) return;
      setState(() {
        _courseCodes = courseMap.keys.toList();
        _examTerms = usableTerms;
        _selectedExamTermId = activeTermId;
        _selectedExamTermName = activeTermName;
        _selectedCourse = activeCode;
        _courseTitle = activeTitle;
        _selectedSubjectCredit = subjectCredit;
        _selectedSubjectType = subjectType;
        _selectedSubjectOptional = subjectOptional;
        _activeProgramSlug = programSlug;
        _activeTierCategory = tierCategory;
        _gradingScale = detectedScale;
        _isLocked = isLocked;
        _rows = merged;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load gradebook: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _exportCsv(AppColors colors) async {
    final csv = GradebookScreen.buildGradebookCsv(_rows, _selectedCourse);
    await Clipboard.setData(ClipboardData(text: csv));
    AppHaptics.light();
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Gradebook CSV copied to clipboard')),
    );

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
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$_selectedCourse Gradebook CSV Export',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.surface2,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: colors.line),
                    ),
                    child: SelectableText(
                      csv,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: colors.fg,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  UcButton(
                    label: 'Copy CSV Again',
                    width: double.infinity,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: csv));
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openScoreEditor(int index, AppColors colors) {
    if (_isLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gradebook is locked by administration.'),
        ),
      );
      return;
    }

    final limits = GradebookScreen.resolveBdComponentLimits(
      subjectType: _selectedSubjectType,
      subjectTitle: _courseTitle,
      programSlug: _activeProgramSlug,
      tierCategory: _activeTierCategory,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return _GradeEditorSheet(
          colors: colors,
          row: _rows[index],
          scale: _gradingScale,
          ctMax: limits.ctMax,
          mcqMax: limits.mcqMax,
          cqMax: limits.cqMax,
          practicalMax: limits.practicalMax,
          enforceSeparatePass: limits.enforceSeparatePass,
          onSaved: (updated) {
            setState(() {
              _rows[index] = updated;
            });
          },
        );
      },
    );
  }

  Future<void> _publishGrades() async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode &&
        (_selectedCourse.trim().isEmpty || _rows.isEmpty)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('No course or student rows available to publish.'),
          ),
        );
      return;
    }

    if (!supabase.isLiveMode) {
      AppHaptics.success();
      setState(() {
        _rows = _rows.map((r) => {...r, 'is_submitted': true}).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Grades published officially')),
      );
      return;
    }

    if (supabase.client == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Supabase client is not initialized in Live Mode.'),
          ),
        );
      return;
    }

    AppHaptics.success();
    setState(() => _isPublishing = true);
    final user = AuthController.instance.user;
    try {
      final batch = _rows
          .map((r) => <String, dynamic>{
                ...r,
                if ((r['department_id'] ?? '').toString().trim().isEmpty &&
                    user.departmentId != null &&
                    user.departmentId!.trim().isNotEmpty)
                  'department_id': user.departmentId,
                'course_code': _selectedCourse,
                'course_title': _courseTitle,
                if (_selectedExamTermId != null)
                  'exam_term_id': _selectedExamTermId,
                if (_selectedExamTermName.isNotEmpty)
                  'exam_term_name': _selectedExamTermName,
                'grading_scale': _gradingScale,
                'credits': SchemaNormalizer.credit(
                  r,
                  fallback: _selectedSubjectCredit,
                ),
                'is_optional_subject':
                    r['is_optional_subject'] ?? _selectedSubjectOptional,
                'instructor_name': user.name,
                'is_submitted': true,
                'updated_at': DateTime.now().toIso8601String(),
              })
          .toList();
      await supabase.upsertStudentGradesBatch(batch);
      try {
        await supabase.upsertGradebookPolicy({
          'course_code': _selectedCourse,
          'course_title': _courseTitle,
          if (SupabaseService.isValidUuid(user.departmentId))
            'department_id': user.departmentId,
          'status': 'Submitted',
        });
      } catch (_) {
        // Gradebook policy table write is admin-scoped; ignore 42501 on teacher publish.
      }
      if (!mounted) return;
      setState(() {
        _rows = batch;
      });
      final selectedTerm = _examTerms
          .where((t) => (t['id'] ?? '').toString() == (_selectedExamTermId ?? ''))
          .firstOrNull;
      final isTermPublished = selectedTerm?['is_published'] == true;
      final msg = selectedTerm == null
          ? 'Marks submitted successfully for $_selectedCourse.'
          : isTermPublished
              ? 'Grades submitted & live on Student Portal (${selectedTerm['name']}).'
              : 'Marks submitted (${selectedTerm['name']}). Waiting for Admin to publish the exam term.';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Publish failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    final totals = _rows
        .map((r) => (r['total'] is num)
            ? (r['total'] as num).toDouble()
            : double.tryParse(r['total']?.toString() ?? '') ?? 0.0)
        .toList();
    final avg = totals.isEmpty
        ? 0.0
        : totals.reduce((a, b) => a + b) / totals.length;
    final sorted = List<double>.from(totals)..sort();
    final median = sorted.isEmpty ? 0.0 : sorted[sorted.length ~/ 2];
    final highest = sorted.isEmpty ? 0.0 : sorted.last;

    final aPlusCount = _rows.where((r) => r['letter_grade'] == 'A+').length;
    final aCount = _rows
        .where((r) => r['letter_grade'] == 'A' || r['letter_grade'] == 'A-')
        .length;
    final bCount = _rows
        .where((r) => (r['letter_grade'] ?? '').toString().startsWith('B'))
        .length;
    final fCount = _rows.where((r) => r['letter_grade'] == 'F').length;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Faculty Gradebook Studio'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.file_download_outlined),
                  tooltip: 'Export CSV',
                  onPressed: () => _exportCsv(colors),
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
          crossAxisAlignment: CrossAxisAlignment.start,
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
                          'Faculty Gradebook Studio',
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
                          'Marks entry, GPA scaling & publication',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.file_download_outlined, color: colors.brand),
                    tooltip: 'Export CSV',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => _exportCsv(colors),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (_courseCodes.length > 1) ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _selectedCourse,
                items: _courseCodes
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (code) {
                  if (code != null) _loadLiveGradebook(overrideCourse: code);
                },
                decoration: InputDecoration(
                  labelText: 'Course',
                  filled: true,
                  fillColor: colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (_examTerms.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _selectedExamTermId,
                items: _examTerms
                    .map(
                      (t) => DropdownMenuItem<String>(
                        value: t['id']?.toString(),
                        child: Text((t['name'] ?? 'Exam Term').toString()),
                      ),
                    )
                    .toList(),
                onChanged: (termId) {
                  if (termId != null) {
                    _loadLiveGradebook(
                      overrideCourse: _selectedCourse,
                      overrideExamTermId: termId,
                    );
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Exam Term',
                  filled: true,
                  fillColor: colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            // Distribution Summary
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _selectedCourse.isEmpty
                              ? 'No Courses Configured'
                              : '$_selectedCourse: ${_selectedExamTermName.isNotEmpty ? _selectedExamTermName : (_gradingScale == 'gpa_5' ? 'Board / Term Evaluation' : 'Course Evaluation')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                          ),
                        ),
                      ),
                      if (_isLocked)
                        const UcBadge(
                          label: 'LOCKED',
                          variant: UcBadgeVariant.danger,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Class Average: ${avg.toStringAsFixed(1)}% • Median: ${median.toStringAsFixed(0)}% • Highest: ${highest.toStringAsFixed(0)}%',
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildGradeMetric('A+', '$aPlusCount', colors.success),
                      _buildGradeMetric('A', '$aCount', colors.brand),
                      _buildGradeMetric('B+', '$bCount', colors.warning),
                      _buildGradeMetric('F', '$fCount', colors.danger),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Student Evaluations',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_isLoading)
              const UcLoadingIndicator(minHeight: 220)
            else
              UcCard(
                padding: EdgeInsets.zero,
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _rows.length,
                  separatorBuilder: (context, index) => const Divider(),
                  itemBuilder: (context, index) {
                    final s = _rows[index];
                    final total = ((s['total'] is num)
                            ? (s['total'] as num).toDouble()
                            : double.tryParse(s['total']?.toString() ?? '') ??
                                0.0)
                        .toStringAsFixed(0);
                    final grade = (s['letter_grade'] ?? 'IP').toString();

                    return ListTile(
                      onTap: () => _openScoreEditor(index, colors),
                      title: Text(
                        (s['student_name'] ?? 'Student').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      subtitle: Text(
                        (s['student_id'] ?? '--').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: colors.fgMuted,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$total / 100',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: colors.brandSoft,
                              borderRadius: BorderRadius.circular(AppRadius.xs),
                            ),
                            child: Text(
                              grade,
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
                    );
                  },
                ),
              ),
            const SizedBox(height: AppSpacing.lg),
            UcButton(
              label: 'Publish Grades to Student Portal',
              width: double.infinity,
              isLoading: _isPublishing,
              onPressed: _isLocked ? null : _publishGrades,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGradeMetric(String label, String count, Color color) {
    return Column(
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w700, color: color)),
        const SizedBox(height: 2),
        Text('$count std',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
      ],
    );
  }
}

class _GradeEditorSheet extends StatefulWidget {
  final AppColors colors;
  final Map<String, dynamic> row;
  final String scale;
  final double ctMax;
  final double mcqMax;
  final double cqMax;
  final double practicalMax;
  final bool enforceSeparatePass;
  final ValueChanged<Map<String, dynamic>> onSaved;

  const _GradeEditorSheet({
    required this.colors,
    required this.row,
    required this.scale,
    this.ctMax = 10,
    this.mcqMax = 30,
    this.cqMax = 50,
    this.practicalMax = 10,
    this.enforceSeparatePass = false,
    required this.onSaved,
  });

  @override
  State<_GradeEditorSheet> createState() => _GradeEditorSheetState();
}

class _GradeEditorSheetState extends State<_GradeEditorSheet> {
  late final TextEditingController _f1;
  late final TextEditingController _f2;
  late final TextEditingController _f3;
  late final TextEditingController _f4;
  late final TextEditingController _f5;
  String? _validationError;

  double _num(dynamic v) {
    final parsed = v is num
        ? v.toDouble()
        : double.tryParse(v?.toString() ?? '') ?? 0.0;
    return parsed.isFinite ? parsed : 0.0;
  }

  double _safeFinite(String text) {
    final parsed = double.tryParse(text.trim());
    if (parsed == null || !parsed.isFinite) return 0.0;
    return parsed;
  }

  double? _parseValidMark(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0.0;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < 0) return null;
    return parsed;
  }

  @override
  void initState() {
    super.initState();
    if (widget.scale == 'gpa_5') {
      _f1 = TextEditingController(
          text: _num(widget.row['class_test_marks']).toString());
      _f2 = TextEditingController(text: _num(widget.row['mcq_marks']).toString());
      _f3 = TextEditingController(text: _num(widget.row['cq_marks']).toString());
      _f4 = TextEditingController(
          text: _num(widget.row['practical_marks']).toString());
      _f5 = TextEditingController();
    } else {
      _f1 =
          TextEditingController(text: _num(widget.row['attendance']).toString());
      _f2 = TextEditingController(text: _num(widget.row['quiz']).toString());
      _f3 = TextEditingController(text: _num(widget.row['midterm']).toString());
      _f4 = TextEditingController(text: _num(widget.row['lab']).toString());
      _f5 = TextEditingController(
          text: _num(widget.row['final_exam']).toString());
    }
  }

  @override
  void dispose() {
    _f1.dispose();
    _f2.dispose();
    _f3.dispose();
    _f4.dispose();
    _f5.dispose();
    super.dispose();
  }

  ({double total, double gpa, String letter}) get _preview {
    if (widget.scale == 'gpa_5') {
      return GradebookScreen.calculateGradeSummary(
        scale: 'gpa_5',
        ctMarks: _safeFinite(_f1.text),
        mcqMarks: _safeFinite(_f2.text),
        cqMarks: _safeFinite(_f3.text),
        practicalMarks: _safeFinite(_f4.text),
        ctMax: widget.ctMax,
        mcqMax: widget.mcqMax,
        cqMax: widget.cqMax,
        practicalMax: widget.practicalMax,
        enforceSeparatePass: widget.enforceSeparatePass,
      );
    }
    return GradebookScreen.calculateGradeSummary(
      scale: 'cgpa_4',
      attendance: _safeFinite(_f1.text),
      quiz: _safeFinite(_f2.text),
      midterm: _safeFinite(_f3.text),
      lab: _safeFinite(_f4.text),
      finalExam: _safeFinite(_f5.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final preview = _preview;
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
                'Edit Scores • ${widget.row['student_name'] ?? 'Student'}',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Total: ${preview.total.toStringAsFixed(1)} / 100 • GPA: ${preview.gpa.toStringAsFixed(2)} (${preview.letter})',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.brand,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.scale == 'gpa_5') ...[
                if (widget.ctMax > 0)
                  _field('Class Test (Max ${widget.ctMax.toInt()})', _f1, colors),
                if (widget.mcqMax > 0)
                  _field('MCQ (Max ${widget.mcqMax.toInt()})', _f2, colors),
                _field('CQ (Max ${widget.cqMax.toInt()})', _f3, colors),
                if (widget.practicalMax > 0)
                  _field(
                    'Practical (Max ${widget.practicalMax.toInt()})',
                    _f4,
                    colors,
                  ),
              ] else ...[
                _field('Attendance (Max 10)', _f1, colors),
                _field('Quiz (Max 10)', _f2, colors),
                _field('Midterm (Max 25)', _f3, colors),
                _field('Lab (Max 15)', _f4, colors),
                _field('Final Exam (Max 40)', _f5, colors),
              ],
              if (_validationError != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _validationError!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.danger,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              UcButton(
                label: 'Apply Score',
                width: double.infinity,
                onPressed: () {
                  final v1 = (widget.scale == 'gpa_5' && widget.ctMax <= 0)
                      ? 0.0
                      : _parseValidMark(_f1.text);
                  final v2 = (widget.scale == 'gpa_5' && widget.mcqMax <= 0)
                      ? 0.0
                      : _parseValidMark(_f2.text);
                  final v3 = _parseValidMark(_f3.text);
                  final v4 =
                      (widget.scale == 'gpa_5' && widget.practicalMax <= 0)
                          ? 0.0
                          : _parseValidMark(_f4.text);
                  final v5 =
                      widget.scale == 'gpa_5' ? 0.0 : _parseValidMark(_f5.text);
                  if (v1 == null ||
                      v2 == null ||
                      v3 == null ||
                      v4 == null ||
                      v5 == null) {
                    setState(() {
                      _validationError =
                          'Enter valid finite non-negative marks for all fields.';
                    });
                    return;
                  }
                  if (widget.scale == 'gpa_5' &&
                      ((widget.ctMax > 0 && v1 > widget.ctMax) ||
                          (widget.mcqMax > 0 && v2 > widget.mcqMax) ||
                          v3 > widget.cqMax ||
                          (widget.practicalMax > 0 &&
                              v4 > widget.practicalMax))) {
                    setState(() {
                      _validationError =
                          'One or more marks exceed the component maximum.';
                    });
                    return;
                  }
                  final next = Map<String, dynamic>.from(widget.row);
                  if (widget.scale == 'gpa_5') {
                    next['class_test_marks'] = v1;
                    next['mcq_marks'] = v2;
                    next['cq_marks'] = v3;
                    next['practical_marks'] = v4;
                    final passEval = GradingEngine.evaluateBdSubjectPass(
                      cq: v3,
                      mcq: v2,
                      practical: v4,
                      classTest: v1,
                      cqMax: widget.cqMax,
                      mcqMax: widget.mcqMax,
                      practicalMax: widget.practicalMax,
                      enforceSeparatePass: widget.enforceSeparatePass,
                    );
                    next['cq_passed'] = passEval.cqPassed;
                    next['mcq_passed'] = passEval.mcqPassed;
                    next['practical_passed'] = passEval.practicalPassed;
                  } else {
                    next['attendance'] = v1;
                    next['quiz'] = v2;
                    next['midterm'] = v3;
                    next['lab'] = v4;
                    next['final_exam'] = v5;
                  }
                  next['total'] = preview.total;
                  next['gpa'] = preview.gpa;
                  next['letter_grade'] = preview.letter;
                  widget.onSaved(next);
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl, AppColors colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: TextField(
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() => _validationError = null),
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: colors.surface2,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
        ),
      ),
    );
  }
}
