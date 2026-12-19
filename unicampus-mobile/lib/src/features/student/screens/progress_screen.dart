import 'dart:async';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';

class ProgressScreen extends StatefulWidget {
  final bool embedded;

  const ProgressScreen({super.key, this.embedded = false});

  @visibleForTesting
  static List<Map<String, dynamic>> resolveLiveSimulatedCourses({
    required List<Map<String, dynamic>> submissions,
    required List<Map<String, dynamic>> subjects,
    String? semesterId,
    String? semesterName,
  }) {
    final subjectByCode = <String, Map<String, dynamic>>{};
    for (final s in subjects) {
      final norm = AdvisingEngine.normalizeCourseCode(
        (s['code'] ?? '').toString(),
      );
      if (norm.isNotEmpty) subjectByCode[norm] = s;
    }

    final simList = <Map<String, dynamic>>[];
    final seenSim = <String>{};
    if (submissions.isNotEmpty) {
      final preferred = submissions.cast<Map<String, dynamic>?>().firstWhere(
            (r) => r?['status'] == 'approved',
            orElse: () => submissions.first,
          );
      if (preferred != null) {
        final parsed = AdvisingSubmission.fromSupabase(preferred);
        for (final item in parsed.items) {
          final norm = AdvisingEngine.normalizeCourseCode(item.courseCode);
          if (norm.isEmpty || !seenSim.add(norm)) continue;
          final subj = subjectByCode[norm];
          final cr = SchemaNormalizer.credit(
            subj ?? const <String, dynamic>{},
            fallback: 3.0,
          );
          simList.add(<String, dynamic>{
            'code': (subj?['code'] ?? item.courseCode).toString(),
            'title': (subj?['title'] ?? subj?['name'] ?? item.courseCode)
                .toString(),
            'credits': cr,
            'isOptionalSubject': subj?['is_optional_subject'] == true,
          });
        }
      }
    }

    if (simList.isEmpty && subjects.isNotEmpty) {
      final semSubjects = subjects.where((s) {
        final sid = s['semester_id']?.toString();
        if (semesterId != null && sid != null && sid == semesterId) {
          return true;
        }
        final sName = (s['semester_name'] ?? '').toString();
        return semesterName != null && sName == semesterName;
      }).toList();
      final pool = semSubjects.isNotEmpty ? semSubjects : subjects;
      for (final subj in pool) {
        final code = (subj['code'] ?? '').toString().trim();
        final norm = AdvisingEngine.normalizeCourseCode(code);
        if (norm.isEmpty || !seenSim.add(norm)) continue;
        final cr = SchemaNormalizer.credit(subj, fallback: 3.0);
        simList.add(<String, dynamic>{
          'code': code,
          'title': (subj['title'] ?? subj['name'] ?? code).toString(),
          'credits': cr,
          'isOptionalSubject': subj['is_optional_subject'] == true,
        });
      }
    }

    return simList;
  }

  @visibleForTesting
  static ProgressSummary computeProgressSummary({
    required List<Map<String, dynamic>> rows,
    List<Map<String, dynamic>> examTerms = const [],
    String gradingScale = 'cgpa_4',
    double fallbackCgpa = 0.0,
  }) {
    final unpublishedTermIds = <String>{};
    final unpublishedTermNames = <String>{};
    final idsByLowerName = <String, Set<String>>{};
    final displayTermNameById = <String, String>{};
    for (final t in examTerms) {
      final id = SchemaNormalizer.normalizeExamTermId(t['id']);
      final rawName = (t['name'] ?? '').toString().trim();
      final lowerName = rawName.toLowerCase();
      if (t['is_published'] == false) {
        if (id != null) unpublishedTermIds.add(id);
        if (lowerName.isNotEmpty) unpublishedTermNames.add(lowerName);
      }
      if (id != null && id.isNotEmpty) {
        if (rawName.isNotEmpty) {
          displayTermNameById[id] = rawName;
        }
        if (lowerName.isNotEmpty) {
          idsByLowerName.putIfAbsent(lowerName, () => <String>{}).add(id);
        }
      }
    }
    final uniqueTermIdByName = <String, String>{
      for (final entry in idsByLowerName.entries)
        if (entry.value.length == 1) entry.key: entry.value.first,
    };

    final grouped = <String, List<CourseProgress>>{};
    final displaySemByKey = <String, String>{};
    final displayTermByKey = <String, String>{};
    final displayLabelByKey = <String, String>{};
    final earliestAtByKey = <String, DateTime>{};
    final allGraded = <BdSubjectScoreEntry>[];
    final semGraded = <String, List<BdSubjectScoreEntry>>{};
    var activeCredits = 0.0;

    for (final r in rows) {
      final nestedTerm = r['exam_terms'];
      if (nestedTerm is Map && nestedTerm['is_published'] == false) {
        continue;
      }
      final termId = SchemaNormalizer.normalizeExamTermId(r);
      final rawTermName =
          (r['exam_term_name'] ?? r['examTermName'] ?? '').toString().trim();
      final lowerTermName = rawTermName.toLowerCase();
      if (termId != null && unpublishedTermIds.contains(termId)) {
        continue;
      }
      if (termId == null &&
          lowerTermName.isNotEmpty &&
          unpublishedTermNames.contains(lowerTermName)) {
        continue;
      }

      final rawSem =
          (r['semester_name'] ?? r['semesterName'] ?? '').toString().trim();
      final semPart = rawSem.isEmpty ? 'default-sem' : rawSem.toLowerCase();
      final displaySem = rawSem.isNotEmpty
          ? rawSem
          : (gradingScale == 'gpa_5' ? 'Current Term' : 'Current Semester');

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
      final groupKey = '$semPart::$termPart';

      final firstSem = displaySemByKey.putIfAbsent(groupKey, () => displaySem);
      final lookupTermId = termId ?? uniqueTermIdByName[lowerTermName];
      final canonicalTermName = lookupTermId != null
          ? (displayTermNameById[lookupTermId] ?? '').trim()
          : '';
      if (canonicalTermName.isNotEmpty) {
        displayTermByKey[groupKey] = canonicalTermName;
      } else if (rawTermName.isNotEmpty) {
        displayTermByKey.putIfAbsent(groupKey, () => rawTermName);
      }
      final effectiveTermLabel = displayTermByKey[groupKey] ?? '';
      final rawDisplayLabel = (effectiveTermLabel.isNotEmpty &&
              effectiveTermLabel.toLowerCase() != firstSem.toLowerCase())
          ? '$firstSem • $effectiveTermLabel'
          : firstSem;
      displayLabelByKey[groupKey] = rawDisplayLabel;

      final rowDateRaw = r['created_at'] ?? r['updated_at'];
      final rowDate = rowDateRaw != null
          ? DateTime.tryParse(rowDateRaw.toString())
          : null;
      if (rowDate != null) {
        final prev = earliestAtByKey[groupKey];
        if (prev == null || rowDate.isBefore(prev)) {
          earliestAtByKey[groupKey] = rowDate;
        }
      }

      final cr = SchemaNormalizer.credit(
        r,
        fallback: gradingScale == 'gpa_5' ? 0.0 : 3.0,
      );

      final rawGp = r['gpa'] ?? r['grade_point'];
      final gp = rawGp is num
          ? rawGp.toDouble()
          : double.tryParse(rawGp?.toString() ?? '') ?? 0.0;

      final rawLetter =
          (r['letter_grade'] ?? r['letterGrade'] ?? r['grade'] ?? '')
              .toString()
              .trim();
      final upperLetter = rawLetter.toUpperCase();
      final submittedVal = r['is_submitted'] ?? r['isSubmitted'];
      final isDraft = submittedVal != true ||
          upperLetter == 'IP' ||
          upperLetter == 'NOT GRADED';
      final isGraded = !isDraft;
      final derivedLetter = GradingEngine.letterGradeFromGpa(
        gp,
        isGpa5: gradingScale == 'gpa_5',
      );
      final displayGrade =
          isDraft ? 'IP' : (rawLetter.isNotEmpty ? rawLetter : derivedLetter);

      grouped.putIfAbsent(groupKey, () => <CourseProgress>[]).add(
            CourseProgress(
              code: SchemaNormalizer.subjectCode(r, normalize: false)
                      .isNotEmpty
                  ? SchemaNormalizer.subjectCode(r, normalize: false)
                  : 'COURSE',
              title: SchemaNormalizer.subjectTitle(
                r,
                fallback: (r['course_code'] ?? 'Course').toString(),
              ),
              credits: cr,
              grade: displayGrade,
              point: isGraded ? gp : 0.0,
            ),
          );

      if (isGraded) {
        final totalMarks = SchemaNormalizer.finiteDouble(
          r['total'] ?? r['total_marks'] ?? r['marks'],
        );
        final passedComponents = r['passed_components'] != false &&
            r['cq_passed'] != false &&
            r['mcq_passed'] != false &&
            r['practical_passed'] != false;
        final entry = BdSubjectScoreEntry(
          courseCode: (r['course_code'] ?? 'COURSE').toString(),
          courseTitle:
              (r['course_title'] ?? r['course_code'] ?? 'Course').toString(),
          totalMarks: totalMarks,
          gpa: gp,
          letterGrade: upperLetter.isNotEmpty ? upperLetter : derivedLetter,
          isOptionalSubject: r['is_optional_subject'] == true,
          passedComponents: passedComponents,
          credits: cr,
        );
        allGraded.add(entry);
        semGraded
            .putIfAbsent(groupKey, () => <BdSubjectScoreEntry>[])
            .add(entry);
      } else {
        activeCredits += cr;
      }
    }

    // Deduplicate retakes / grade improvements by normalized course code (keep best GP attempt).
    final bestAttemptByCode = <String, BdSubjectScoreEntry>{};
    for (final entry in allGraded) {
      final normCode = entry.courseCode.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
      final key = normCode.isEmpty ? entry.courseTitle.trim().toUpperCase() : normCode;
      final prev = bestAttemptByCode[key];
      if (prev == null) {
        bestAttemptByCode[key] = entry;
      } else {
        final prevEffective = prev.passedComponents ? prev.gpa : 0.0;
        final nextEffective = entry.passedComponents ? entry.gpa : 0.0;
        if (nextEffective >= prevEffective) {
          bestAttemptByCode[key] = entry;
        }
      }
    }
    final dedupedGraded = bestAttemptByCode.values.toList();
    var gradedCredits = 0.0;
    var completedCredits = 0.0;
    for (final entry in dedupedGraded) {
      final cr = entry.credits >= 0 ? entry.credits : 0.0;
      gradedCredits += cr;
      if (entry.gpa > 0 && entry.letterGrade != 'F' && entry.passedComponents) {
        completedCredits += cr;
      }
    }

    // Sort semesters chronologically (oldest -> newest) so trajectory chart runs left-to-right.
    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) {
        final da = earliestAtByKey[a];
        final db = earliestAtByKey[b];
        if (da != null && db != null) {
          final cmp = da.compareTo(db);
          if (cmp != 0) return cmp;
        }
        final semA = displaySemByKey[a] ?? a;
        final semB = displaySemByKey[b] ?? b;
        final numA = int.tryParse(RegExp(r'\d+').firstMatch(semA)?.group(0) ?? '');
        final numB = int.tryParse(RegExp(r'\d+').firstMatch(semB)?.group(0) ?? '');
        if (numA != null && numB != null && numA != numB) {
          return numA.compareTo(numB);
        }
        return (displayLabelByKey[a] ?? a).compareTo(displayLabelByKey[b] ?? b);
      });

    final records = <SemesterRecord>[];
    final termGpas = <double>[];
    for (final groupKey in sortedKeys) {
      final courses = grouped[groupKey]!;
      final semCr = courses.fold<double>(0.0, (s, c) => s + c.credits);
      final entries = semGraded[groupKey] ?? const <BdSubjectScoreEntry>[];
      final sgpa = entries.isEmpty
          ? 0.0
          : (gradingScale == 'gpa_5'
              ? GradingEngine.calculateBdCombinedGpa(entries).finalGpa
              : GradingEngine.calculateUgcCgpa(entries).finalGpa);
      if (entries.isNotEmpty) {
        termGpas.add(sgpa);
      }
      records.add(
        SemesterRecord(
          semester: displayLabelByKey[groupKey] ?? groupKey,
          gpa: double.parse(sgpa.toStringAsFixed(2)),
          credits: semCr,
          courses: courses,
        ),
      );
    }

    final double overallCgpa;
    if (dedupedGraded.isEmpty) {
      overallCgpa = fallbackCgpa;
    } else if (gradingScale == 'gpa_5') {
      if (termGpas.length > 1) {
        final avg = termGpas.reduce((a, b) => a + b) / termGpas.length;
        overallCgpa = double.parse(avg.toStringAsFixed(2));
      } else {
        overallCgpa = GradingEngine.calculateBdCombinedGpa(dedupedGraded).finalGpa;
      }
    } else {
      overallCgpa = GradingEngine.calculateUgcCgpa(dedupedGraded).finalGpa;
    }

    return ProgressSummary(
      history: records,
      cgpa: overallCgpa,
      completedCredits: completedCredits,
      gradedCredits: gradedCredits,
      activeCredits: activeCredits,
    );
  }

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class ProgressSummary {
  final List<SemesterRecord> history;
  final double cgpa;
  final double completedCredits;
  final double gradedCredits;
  final double activeCredits;

  const ProgressSummary({
    required this.history,
    required this.cgpa,
    required this.completedCredits,
    required this.gradedCredits,
    required this.activeCredits,
  });
}

class _ProgressScreenState extends State<ProgressScreen> {
  int _selectedSplineIndex = 0;
  List<SemesterRecord> _history = List.from(MockData.academicHistory);
  double _cgpa = 0.0;
  double _completedCredits = 0.0;
  double _gradedCredits = 0.0;
  double _activeCredits = 0.0;
  double _totalDegreeCredits = 0.0;
  String _gradingScale = 'cgpa_4';
  String _termLabelPlural = 'Semesters';
  double _maxGpa = 4.0;
  List<Map<String, dynamic>> _examTerms = const [];
  bool _isLoading = false;
  String? _loadError;
  List<_SimulatedCourse> _simCourses = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _gradesSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _history = const [];
      _cgpa = AuthController.instance.user.cgpa ?? 0.0;
      _completedCredits = 0.0;
      _gradedCredits = 0.0;
      _activeCredits = 0.0;
      _selectedSplineIndex = 0;
      _initLiveGrades();
    }
  }

  Future<void> _initLiveGrades() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final results = await Future.wait([
        supabase.fetchStudentGrades(studentProfileId: uid),
        supabase.fetchAdvisingSubmissions(studentProfileId: uid),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchSemesters(departmentId: user.departmentId),
        supabase.fetchExamTerms(),
      ]);
      if (!mounted) return;
      final rows = results[0];
      final submissions = results[1];
      final subjects = results[2];
      final departments = results[3];
      final programs = results[4];
      final semesters = results[5];
      final examTerms = results[6];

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
        gradeRows: rows,
      );
      final maxGpa = GradingEngine.getMaxGpaForScale(scale);
      final terminology = program?['terminology'];
      final termPlural = (terminology is Map &&
              terminology['termLabelPlural'] != null &&
              terminology['termLabelPlural'].toString().trim().isNotEmpty)
          ? terminology['termLabelPlural'].toString().trim()
          : (scale == 'gpa_5' ? 'Terms' : 'Semesters');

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

      final resolved = ProgressScreen.resolveLiveSimulatedCourses(
        submissions: submissions,
        subjects: subjects,
        semesterId: user.semesterId,
        semesterName: user.semesterName,
      );
      _gradingScale = scale;
      _termLabelPlural = termPlural;
      _maxGpa = maxGpa;
      _totalDegreeCredits = totalDegreeCredits;
      _examTerms = examTerms;
      _simCourses = resolved
          .map(
            (c) => _SimulatedCourse(
              code: c['code'] as String,
              title: c['title'] as String,
              credits: c['credits'] as double,
              gradePoint: maxGpa >= 5.0 ? 4.0 : 3.75,
              isOptionalSubject: c['isOptionalSubject'] == true,
            ),
          )
          .toList();
      _applyGradeRows(rows);

      _gradesSub?.cancel();
      _gradesSub = supabase
          .streamStudentGrades(studentProfileId: uid)
          .listen((rows) {
        if (!mounted) return;
        _applyGradeRows(rows);
      }, onError: (e) {
        if (!mounted) return;
        setState(() => _loadError = 'Grades sync error: $e');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load academic progress: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _applyGradeRows(List<Map<String, dynamic>> rows) {
    final summary = ProgressScreen.computeProgressSummary(
      rows: rows,
      examTerms: _examTerms,
      gradingScale: _gradingScale,
      fallbackCgpa: AuthController.instance.user.cgpa ?? 0.0,
    );

    setState(() {
      _history = summary.history;
      _completedCredits = summary.completedCredits;
      _gradedCredits = summary.gradedCredits;
      _activeCredits = summary.activeCredits;
      _cgpa = summary.cgpa;
      _loadError = null;
      if (_history.isNotEmpty) {
        _selectedSplineIndex =
            _selectedSplineIndex.clamp(0, _history.length - 1);
      } else {
        _selectedSplineIndex = 0;
      }
    });
  }

  @override
  void dispose() {
    _gradesSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Academic Progress & Degree Audit'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.calculate_outlined),
                  tooltip: 'GPA Simulator',
                  onPressed: () => _showGpaSimulator(context, colors),
                ),
              ],
            ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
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
                                'Academic Progress',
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
                                'CGPA gauge, degree audit & GPA simulator',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.calculate_outlined,
                            color: colors.brand,
                          ),
                          tooltip: 'GPA Simulator',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          onPressed: () => _showGpaSimulator(context, colors),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  if (_loadError != null && _history.isNotEmpty) ...[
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
                            onPressed: _initLiveGrades,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  // 1. CGPA 240° Radial Gauge & Degree Progress Card
                  _buildCgpaGaugeCard(context, colors),

                  const SizedBox(height: AppSpacing.lg),

                  // 2. SGPA Trend Spline Chart Card
                  _buildSgpaTrajectoryCard(context, colors),

                  const SizedBox(height: AppSpacing.xl),

                  // 3. Semester History & Courses Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _gradingScale == 'gpa_5'
                              ? 'Term History & Subjects'
                              : 'Semester History & Courses',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          '${_history.length} $_termLabelPlural Recorded',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.fgMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Semester list items
                  if (_isLoading && _history.isEmpty)
                    const UcCard(
                      padding: EdgeInsets.all(AppSpacing.xl),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_loadError != null && _history.isEmpty)
                    UcEmptyState.card(
                      icon: Icons.error_outline,
                      title: 'Could Not Load Progress',
                      subtitle: _loadError!,
                      actionLabel: 'Retry',
                      onAction: _initLiveGrades,
                    )
                  else if (_history.isEmpty)
                    const UcEmptyState.card(
                      icon: Icons.school_outlined,
                      title: 'No published semester grades recorded yet.',
                      subtitle:
                          'Completed semester transcripts will appear here.',
                    )
                  else
                    ..._history.map((semester) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                      child: UcCard(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    semester.semester,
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
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: colors.brandSoft,
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.xs),
                                  ),
                                  child: Text(
                                    'GPA ${semester.gpa.toStringAsFixed(2)}',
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
                            const Divider(),
                            const SizedBox(height: AppSpacing.sm),
                            ...semester.courses.map((course) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.xs),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            course.code,
                                            style: TextStyle(
                                              fontFamily: 'monospace',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: colors.brand,
                                            ),
                                          ),
                                          Text(
                                            course.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                              color: colors.fg,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${course.credits} Cr',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.fgMuted,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Container(
                                      width: 34,
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 3),
                                      decoration: BoxDecoration(
                                        color: colors.surface2,
                                        borderRadius: BorderRadius.circular(
                                            AppRadius.xs),
                                        border: Border.all(
                                            color: colors.line, width: 1.0),
                                      ),
                                      child: Text(
                                        course.grade,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: colors.fg,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCgpaGaugeCard(BuildContext context, AppColors colors) {
    final cgpa = _cgpa;
    final completed = _completedCredits;
    final active = _activeCredits;
    final totalDegreeCredits = _totalDegreeCredits;
    final hasDegreeTarget = totalDegreeCredits > 0;
    final remaining = hasDegreeTarget
        ? max(0.0, totalDegreeCredits - completed - active)
        : 0.0;
    final pct = hasDegreeTarget
        ? ((completed / totalDegreeCredits) * 100).clamp(0.0, 100.0)
        : 0.0;
    final completedFlex = (completed * 10).round();
    final activeFlex = (active * 10).round();
    final remainingFlex = (remaining * 10).round();
    final honorsThreshold = _maxGpa >= 5.0 ? 4.50 : 3.75;
    final scaleLabel = _gradingScale == 'gpa_5' ? 'Cumulative GPA' : 'Cumulative CGPA';

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  scaleLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.fgMuted,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              UcBadge(
                label: cgpa >= honorsThreshold
                    ? 'HONORS STANDING'
                    : (cgpa > 0 ? 'GOOD STANDING' : 'NO GRADES'),
                variant: cgpa > 0 ? UcBadgeVariant.brand : UcBadgeVariant.neutral,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),

          // 240° Radial Gauge
          SizedBox(
            width: 220,
            height: 176,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size(220, 176),
                  painter: _CgpaRadialGaugePainter(
                    cgpa: cgpa,
                    maxGpa: _maxGpa,
                    trackColor: colors.surface2,
                    activeColor: colors.brand,
                  ),
                ),
                Positioned(
                  bottom: 24,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            cgpa.toStringAsFixed(2),
                            style: TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                              letterSpacing: -1.0,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '/ ${_maxGpa.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.fgMuted,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        scaleLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.fgMuted,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.md),

          // 3-Segment Degree Credit Progress Bar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  hasDegreeTarget ? 'Degree Completion' : 'Credits Summary',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  hasDegreeTarget
                      ? '${completed.toStringAsFixed(1)} / ${totalDegreeCredits.toStringAsFixed(0)} Cr (${pct.toStringAsFixed(0)}%)'
                      : '${completed.toStringAsFixed(1)} Cr Completed',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
          if (hasDegreeTarget) ...[
            const SizedBox(height: 8),

            // Segmented Bar
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 10,
                child: Row(
                  children: [
                    if (completedFlex > 0)
                      Expanded(
                        flex: completedFlex,
                        child: Container(color: colors.brand),
                      ),
                    if (completedFlex > 0 && (activeFlex > 0 || remainingFlex > 0))
                      const SizedBox(width: 2),
                    if (activeFlex > 0)
                      Expanded(
                        flex: activeFlex,
                        child: Container(color: colors.warning),
                      ),
                    if (activeFlex > 0 && remainingFlex > 0)
                      const SizedBox(width: 2),
                    if (remainingFlex > 0 ||
                        (completedFlex <= 0 && activeFlex <= 0))
                      Expanded(
                        flex: max(1, remainingFlex),
                        child: Container(color: colors.surface2),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),

            // Legend Row
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _buildLegendDot(colors.brand,
                    'Completed ${completed.toStringAsFixed(1)} Cr', colors),
                _buildLegendDot(colors.warning,
                    'Active ${active.toStringAsFixed(1)} Cr', colors),
                _buildLegendDot(colors.fgSubtle,
                    'Remaining ${remaining.toStringAsFixed(1)} Cr', colors),
              ],
            ),
          ],

          const SizedBox(height: AppSpacing.lg),
          UcButton(
            label: 'Simulate Next Semester GPA',
            icon: const Icon(Icons.calculate_outlined, size: 18),
            variant: UcButtonVariant.secondary,
            width: double.infinity,
            onPressed: () => _showGpaSimulator(context, colors),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendDot(Color dotColor, String label, AppColors colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: colors.fgMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildSgpaTrajectoryCard(BuildContext context, AppColors colors) {
    final trajectoryData = _history.isNotEmpty
        ? _history
            .map((s) => _SgpaPoint(s.semester, s.gpa, s.credits))
            .toList()
        : [_SgpaPoint('Current', _cgpa, _completedCredits)];

    final safeIdx = _selectedSplineIndex.clamp(0, trajectoryData.length - 1);
    final currentPoint = trajectoryData[safeIdx];
    final peakGpa = trajectoryData
        .map((p) => p.sgpa)
        .fold<double>(0.0, (a, b) => max(a, b));

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SGPA Trajectory',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Semester-wise Grade Point Trend',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.successSoft,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.trending_up, size: 14, color: colors.success),
                    const SizedBox(width: 4),
                    Text(
                      'Peak: ${peakGpa.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.success,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Interactive Tooltip indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.touch_app_outlined, size: 13, color: colors.brand),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    '${currentPoint.semester} • ${_gradingScale == 'gpa_5' ? 'GPA' : 'SGPA'} ${currentPoint.sgpa.toStringAsFixed(2)}${(_gradingScale == 'gpa_5' && currentPoint.credits <= 0) ? '' : ' • ${currentPoint.credits} Credits'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Spline Chart
          SizedBox(
            height: 150,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const hInset = 24.0;
                final usableWidth = max(1.0, constraints.maxWidth - (hInset * 2));
                return GestureDetector(
                  onTapUp: (details) {
                    if (trajectoryData.length <= 1) return;
                    final tapX = (details.localPosition.dx - hInset)
                        .clamp(0.0, usableWidth);
                    final segment = usableWidth / (trajectoryData.length - 1);
                    final index = (tapX / segment)
                        .round()
                        .clamp(0, trajectoryData.length - 1);
                    AppHaptics.selection();
                    setState(() => _selectedSplineIndex = index);
                  },
                  child: CustomPaint(
                    painter: _SgpaSplineChartPainter(
                      points: trajectoryData,
                      selectedIndex: safeIdx,
                      maxGpa: _maxGpa,
                      lineColor: colors.brand,
                      gridColor: colors.line,
                      textColor: colors.fgMuted,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showGpaSimulator(BuildContext context, AppColors colors) {
    final userSem = AuthController.instance.user.semesterName?.trim();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _GpaSimulatorSheetContent(
          colors: colors,
          initialCompletedCredits:
              _gradedCredits > 0 ? _gradedCredits : _completedCredits,
          initialCgpa: _cgpa,
          initialCourses: _simCourses,
          priorTermCount: _history.length,
          maxGpa: _maxGpa,
          semesterLabel:
              (userSem != null && userSem.isNotEmpty) ? userSem : 'Current Term',
        ),
      ),
    );
  }
}

class _SgpaPoint {
  final String semester;
  final double sgpa;
  final double credits;

  const _SgpaPoint(this.semester, this.sgpa, this.credits);
}

class _CgpaRadialGaugePainter extends CustomPainter {
  final double cgpa;
  final double maxGpa;
  final Color trackColor;
  final Color activeColor;

  _CgpaRadialGaugePainter({
    required this.cgpa,
    required this.maxGpa,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.58);
    final radius = min(size.width, size.height) * 0.44;
    const strokeWidth = 14.0;

    // 240 degrees arc: 150 deg to 390 deg
    const startAngle = 150 * (pi / 180.0);
    const totalSweep = 240 * (pi / 180.0);

    // Track
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      totalSweep,
      false,
      trackPaint,
    );

    // Active sweep
    final safeMax = maxGpa > 0 ? maxGpa : 4.0;
    final activeSweep = totalSweep * (cgpa / safeMax).clamp(0.0, 1.0);
    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      activeSweep,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CgpaRadialGaugePainter oldDelegate) {
    return oldDelegate.cgpa != cgpa ||
        oldDelegate.maxGpa != maxGpa ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.activeColor != activeColor;
  }
}

class _SgpaSplineChartPainter extends CustomPainter {
  final List<_SgpaPoint> points;
  final int selectedIndex;
  final double maxGpa;
  final Color lineColor;
  final Color gridColor;
  final Color textColor;

  _SgpaSplineChartPainter({
    required this.points,
    required this.selectedIndex,
    this.maxGpa = 4.0,
    required this.lineColor,
    required this.gridColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const topPad = 15.0;
    const bottomPad = 25.0;
    final chartHeight = size.height - topPad - bottomPad;
    final width = size.width;

    const minGpa = 0.0;
    final safeMaxGpa = maxGpa > 0 ? maxGpa : 4.0;
    final step = safeMaxGpa / 4.0;

    // Horizontal Grid Lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    for (double g = 0.0; g <= safeMaxGpa + 0.001; g += step) {
      final y = topPad + chartHeight * (1.0 - (g - minGpa) / (safeMaxGpa - minGpa));
      canvas.drawLine(Offset(0, y), Offset(width, y), gridPaint);
    }

    // Calculate node coordinates with horizontal inset so first/last labels never clip
    const hInset = 24.0;
    final usableWidth = max(1.0, width - (hInset * 2));
    final nodeCoords = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = points.length <= 1
          ? width / 2
          : hInset + (i / (points.length - 1)) * usableWidth;
      final y = topPad +
          chartHeight *
              (1.0 - ((points[i].sgpa - minGpa) / (safeMaxGpa - minGpa)).clamp(0.0, 1.0));
      nodeCoords.add(Offset(x, y));
    }

    // Build Cubic Bezier Path
    final path = Path();
    path.moveTo(nodeCoords.first.dx, nodeCoords.first.dy);

    for (int i = 0; i < nodeCoords.length - 1; i++) {
      final p0 = nodeCoords[i];
      final p1 = nodeCoords[i + 1];
      final controlX = (p0.dx + p1.dx) / 2;
      path.cubicTo(controlX, p0.dy, controlX, p1.dy, p1.dx, p1.dy);
    }

    // Fill Gradient under spline
    final fillPath = Path.from(path)
      ..lineTo(nodeCoords.last.dx, size.height - bottomPad)
      ..lineTo(nodeCoords.first.dx, size.height - bottomPad)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.22),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, topPad, width, chartHeight));

    canvas.drawPath(fillPath, fillPaint);

    // Stroke spline
    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(path, strokePaint);

    // Draw Nodes and Labels
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    for (int i = 0; i < nodeCoords.length; i++) {
      final node = nodeCoords[i];
      final isSel = i == selectedIndex;

      // Draw node circle
      if (isSel) {
        canvas.drawCircle(
            node, 6.0, Paint()..color = lineColor.withValues(alpha: 0.3));
        canvas.drawCircle(node, 4.0, Paint()..color = lineColor);
      } else {
        canvas.drawCircle(node, 3.5, Paint()..color = lineColor);
      }

      // Draw Semester Label below
      textPainter.text = TextSpan(
        text: points[i].semester,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
          color: isSel ? lineColor : textColor,
        ),
      );
      textPainter.layout(maxWidth: max(48.0, usableWidth / max(1, points.length)));
      final desiredLeft = node.dx - textPainter.width / 2;
      final clampedLeft =
          desiredLeft.clamp(0.0, max(0.0, width - textPainter.width)).toDouble();
      textPainter.paint(
        canvas,
        Offset(clampedLeft, size.height - 18),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SgpaSplineChartPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.maxGpa != maxGpa ||
        oldDelegate.points != points ||
        oldDelegate.lineColor != lineColor;
  }
}

class _SimulatedCourse {
  final String code;
  final String title;
  final double credits;
  final bool isOptionalSubject;
  double gradePoint;

  _SimulatedCourse({
    required this.code,
    required this.title,
    required this.credits,
    required this.gradePoint,
    this.isOptionalSubject = false,
  });
}

class _GpaSimulatorSheetContent extends StatefulWidget {
  final AppColors colors;
  final double initialCompletedCredits;
  final double initialCgpa;
  final int priorTermCount;
  final List<_SimulatedCourse>? initialCourses;
  final double maxGpa;
  final String semesterLabel;

  const _GpaSimulatorSheetContent({
    required this.colors,
    this.initialCompletedCredits = 0.0,
    this.initialCgpa = 0.0,
    this.priorTermCount = 0,
    this.initialCourses,
    this.maxGpa = 4.0,
    this.semesterLabel = 'Current Term',
  });

  @override
  State<_GpaSimulatorSheetContent> createState() =>
      _GpaSimulatorSheetContentState();
}

class _GpaSimulatorSheetContentState extends State<_GpaSimulatorSheetContent> {
  late final double _priorCompletedCredits;
  late final double _priorCgpa;

  late final List<_SimulatedCourse> _courses;
  late final List<double> _initialGradePoints;

  @override
  void initState() {
    super.initState();
    _priorCompletedCredits = widget.initialCompletedCredits;
    _priorCgpa = widget.initialCgpa;
    if (widget.initialCourses != null) {
      _courses = widget.initialCourses!
          .map((c) => _SimulatedCourse(
                code: c.code,
                title: c.title,
                credits: c.credits,
                gradePoint: c.gradePoint,
                isOptionalSubject: c.isOptionalSubject,
              ))
          .toList();
    } else {
      _courses = [];
    }
    _initialGradePoints = _courses.map((c) => c.gradePoint).toList();
  }

  double get _projectedSgpa {
    if (_courses.isEmpty) return 0.0;
    if (widget.maxGpa >= 5.0) {
      final entries = _courses.map((c) {
        final gp = c.gradePoint.isFinite ? c.gradePoint.clamp(0.0, 5.0) : 0.0;
        final letter = gp <= 0
            ? 'F'
            : (gp >= 5.0
                ? 'A+'
                : (gp >= 4.0
                    ? 'A'
                    : (gp >= 3.5
                        ? 'A-'
                        : (gp >= 3.0 ? 'B' : (gp >= 2.0 ? 'C' : 'D')))));
        return BdSubjectScoreEntry(
          courseCode: c.code,
          courseTitle: c.title,
          totalMarks: 0,
          gpa: gp,
          letterGrade: letter,
          credits: c.credits,
          isOptionalSubject: c.isOptionalSubject,
          passedComponents: gp > 0,
        );
      }).toList();
      final res = GradingEngine.calculateBdCombinedGpa(entries).finalGpa;
      return (res.isFinite ? res : 0.0).clamp(0.0, widget.maxGpa);
    }

    final totalCredits = _courses.fold(0.0, (sum, c) => sum + c.credits);
    final totalQualityPoints =
        _courses.fold(0.0, (sum, c) => sum + (c.credits * c.gradePoint));
    final raw = totalCredits > 0
        ? totalQualityPoints / totalCredits
        : _courses.fold(0.0, (sum, c) => sum + c.gradePoint) / _courses.length;
    return (raw.isFinite ? raw : 0.0).clamp(0.0, widget.maxGpa);
  }

  double get _projectedCgpa {
    if (widget.maxGpa >= 5.0) {
      if (_courses.isEmpty) {
        return (_priorCgpa.isFinite ? _priorCgpa : 0.0).clamp(0.0, widget.maxGpa);
      }
      final termGpa = _projectedSgpa;
      if (_priorCgpa <= 0) return termGpa;
      final priorTerms = widget.priorTermCount > 0 ? widget.priorTermCount : 1;
      final avg = ((_priorCgpa * priorTerms) + termGpa) / (priorTerms + 1);
      return (avg.isFinite ? avg : 0.0).clamp(0.0, widget.maxGpa);
    }

    final priorQualityPoints = _priorCompletedCredits * _priorCgpa;
    final newQualityPoints =
        _courses.fold(0.0, (sum, c) => sum + (c.credits * c.gradePoint));
    final newCredits = _courses.fold(0.0, (sum, c) => sum + c.credits);
    if (_priorCompletedCredits <= 0 && _priorCgpa > 0) {
      final termGpa = _projectedSgpa;
      final priorTerms = widget.priorTermCount > 0 ? widget.priorTermCount : 1;
      final avg = ((_priorCgpa * priorTerms) + termGpa) / (priorTerms + 1);
      return (avg.isFinite ? avg : 0.0).clamp(0.0, widget.maxGpa);
    }
    final denom = _priorCompletedCredits + newCredits;
    final raw = denom > 0 ? (priorQualityPoints + newQualityPoints) / denom : _priorCgpa;
    return (raw.isFinite ? raw : 0.0).clamp(0.0, widget.maxGpa);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final projectedCgpa = _projectedCgpa;
    final projectedSgpa = _projectedSgpa;
    final delta = projectedCgpa - _priorCgpa;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text('GPA Target Simulator'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.line),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Adjust planned course grades to predict your future semester and cumulative CGPA.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Live Recalculated Summary Card
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            widget.maxGpa >= 5.0
                                ? 'Projected Term GPA'
                                : 'Projected SGPA',
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            projectedSgpa.toStringAsFixed(2),
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                          Text(
                            widget.semesterLabel,
                            style: TextStyle(fontSize: 12, color: colors.fgSubtle),
                          ),
                        ],
                      ),
                    ),
                    Container(width: 1, height: 44, color: colors.line),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            'Projected CGPA',
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            children: [
                              Text(
                                projectedCgpa.toStringAsFixed(2),
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: colors.brand,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: delta >= 0
                                      ? colors.successSoft
                                      : colors.dangerSoft,
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.xs),
                                ),
                                child: Text(
                                  '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: delta >= 0
                                        ? colors.success
                                        : colors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Current: ${_priorCgpa.toStringAsFixed(2)}',
                            style: TextStyle(fontSize: 12, color: colors.fgSubtle),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              Text(
                'Enrolled Semester Courses (${_courses.fold(0.0, (s, c) => s + c.credits).toStringAsFixed(1)} Cr)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (_courses.isEmpty)
                UcCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                    'No enrolled or advised courses found for this semester yet.',
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                ),

              // Course Grade Steppers
              ..._courses.map((course) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.surface2,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: colors.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${course.code} • ${course.title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              '${course.credits} Cr',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.fgMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: widget.maxGpa >= 5.0
                              ? [
                                  _buildGradeOption('A+ (5.0)', 5.0, course, colors),
                                  _buildGradeOption('A (4.0)', 4.0, course, colors),
                                  _buildGradeOption('A- (3.5)', 3.5, course, colors),
                                  _buildGradeOption('B (3.0)', 3.0, course, colors),
                                  _buildGradeOption('C (2.0)', 2.0, course, colors),
                                  _buildGradeOption('D (1.0)', 1.0, course, colors),
                                  _buildGradeOption('F (0.0)', 0.0, course, colors),
                                ]
                              : [
                                  _buildGradeOption('A+ (4.0)', 4.00, course, colors),
                                  _buildGradeOption('A (3.75)', 3.75, course, colors),
                                  _buildGradeOption('A- (3.5)', 3.50, course, colors),
                                  _buildGradeOption('B+ (3.25)', 3.25, course, colors),
                                  _buildGradeOption('B (3.0)', 3.00, course, colors),
                                  _buildGradeOption('B- (2.75)', 2.75, course, colors),
                                  _buildGradeOption('C+ (2.5)', 2.50, course, colors),
                                  _buildGradeOption('C (2.25)', 2.25, course, colors),
                                  _buildGradeOption('D (2.0)', 2.00, course, colors),
                                  _buildGradeOption('F (0.0)', 0.00, course, colors),
                                ],
                        ),
                      ],
                    ),
                  ),
                );
              }),

              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: UcButton(
                      label: 'Reset Simulator',
                      variant: UcButtonVariant.secondary,
                      onPressed: _courses.isEmpty
                          ? null
                          : () {
                              setState(() {
                                final defaultGp = widget.maxGpa >= 5.0 ? 4.0 : 3.75;
                                for (int i = 0; i < _courses.length; i++) {
                                  _courses[i].gradePoint =
                                      i < _initialGradePoints.length
                                          ? _initialGradePoints[i]
                                          : defaultGp;
                                }
                              });
                            },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: UcButton(
                      label: 'Done',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGradeOption(String label, double gradePoint,
      _SimulatedCourse course, AppColors colors) {
    final isSelected = course.gradePoint == gradePoint;
    return GestureDetector(
      onTap: () {
        AppHaptics.selection();
        setState(() => course.gradePoint = gradePoint);
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? colors.brand : colors.surface,
          borderRadius: BorderRadius.circular(AppRadius.xs),
          border: Border.all(
            color: isSelected ? colors.brand : colors.line,
            width: 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : colors.fg,
          ),
        ),
      ),
    );
  }
}
