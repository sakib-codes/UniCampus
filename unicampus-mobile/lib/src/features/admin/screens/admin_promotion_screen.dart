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
import '../../auth/controllers/auth_controller.dart';

class _PromotionCandidate {
  final UserProfile student;
  final double finalGpa;
  final double totalMarks;
  final bool hasGrades;
  final bool isPass;
  final int? meritPosition;
  final int? newRoll;

  const _PromotionCandidate({
    required this.student,
    required this.finalGpa,
    required this.totalMarks,
    required this.hasGrades,
    required this.isPass,
    this.meritPosition,
    this.newRoll,
  });

  _PromotionCandidate copyWith({int? meritPosition, int? newRoll}) {
    return _PromotionCandidate(
      student: student,
      finalGpa: finalGpa,
      totalMarks: totalMarks,
      hasGrades: hasGrades,
      isPass: isPass,
      meritPosition: meritPosition ?? this.meritPosition,
      newRoll: newRoll ?? this.newRoll,
    );
  }
}

class AdminPromotionScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialDepartmentsOverride;
  final List<UserProfile>? initialStudentsOverride;
  final List<PromotionRecordItem>? initialHistoryOverride;
  final List<Map<String, dynamic>>? initialGradesOverride;
  final List<Map<String, dynamic>>? initialExamTermsOverride;

  const AdminPromotionScreen({
    super.key,
    this.initialDepartmentsOverride,
    this.initialStudentsOverride,
    this.initialHistoryOverride,
    this.initialGradesOverride,
    this.initialExamTermsOverride,
  });

  /// Returns whether [user] is allowed to execute a batch promotion for
  /// [selectedDeptId]. `dept_admin` fails closed if `departmentId` is empty
  /// or does not match [selectedDeptId].
  @visibleForTesting
  static bool canExecutePromotionForDept({
    required UserProfile user,
    required String selectedDeptId,
  }) {
    final isDeptAdmin = user.adminRole?.trim().toLowerCase() == 'dept_admin';
    if (!isDeptAdmin) return true;
    final scopedDeptId = (user.departmentId ?? '').trim();
    if (scopedDeptId.isEmpty) return false;
    return selectedDeptId.trim() == scopedDeptId;
  }

  /// Assigns collision-free class rolls for a promotion batch while respecting
  /// rolls already occupied in the target `(department, toTerm)` cohort.
  /// Retained and graduating students always receive `null`.
  @visibleForTesting
  static List<int?> allocatePromotionRolls({
    required List<int?> currentRolls,
    required List<bool> isRetainedList,
    required bool isGraduating,
    required bool autoMeritRoll,
    Iterable<int> occupiedTargetRolls = const [],
  }) {
    final usedRolls = <int>{
      for (final r in occupiedTargetRolls)
        if (r > 0) r,
    };

    var nextRoll = 1;
    int allocateFree() {
      while (usedRolls.contains(nextRoll)) {
        nextRoll += 1;
      }
      final assigned = nextRoll;
      usedRolls.add(assigned);
      nextRoll += 1;
      return assigned;
    }

    final out = <int?>[];
    for (var i = 0; i < currentRolls.length; i++) {
      final isRetained = i < isRetainedList.length && isRetainedList[i];
      if (isRetained || isGraduating) {
        out.add(null);
        continue;
      }
      final cur = currentRolls[i];
      if (autoMeritRoll) {
        out.add(allocateFree());
      } else if (cur != null && cur > 0 && !usedRolls.contains(cur)) {
        usedRolls.add(cur);
        out.add(cur);
      } else {
        out.add(allocateFree());
      }
    }
    return out;
  }

  @override
  State<AdminPromotionScreen> createState() => _AdminPromotionScreenState();
}

class _AdminPromotionScreenState extends State<AdminPromotionScreen> {
  final TextEditingController _yearCtrl = TextEditingController(text: '2027');

  List<Map<String, dynamic>> _departments = [];
  List<AcademicProgramItem> _programs = [];
  List<Map<String, dynamic>> _semesters = [];
  List<UserProfile> _students = [];
  List<Map<String, dynamic>> _grades = [];
  List<Map<String, dynamic>> _examTerms = [];
  List<PromotionRecordItem> _history = [];

  final Set<String> _excludedIds = <String>{};
  String _selectedDeptId = '';
  String _selectedExamTermId = '';
  String _fromTerm = '';
  String _toTerm = 'Graduated';
  bool _autoMeritRoll = true;
  bool _isLoading = false;
  bool _isPromoting = false;

  StreamSubscription<List<Map<String, dynamic>>>? _historySub;

  @override
  void initState() {
    super.initState();
    final supabase = SupabaseService.instance;
    if (widget.initialDepartmentsOverride != null ||
        widget.initialStudentsOverride != null ||
        widget.initialHistoryOverride != null ||
        widget.initialGradesOverride != null ||
        widget.initialExamTermsOverride != null) {
      _departments = widget.initialDepartmentsOverride ?? const [];
      _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);
      _students = widget.initialStudentsOverride ?? const [];
      _grades = widget.initialGradesOverride ?? const [];
      _examTerms = widget.initialExamTermsOverride ?? const [];
      final rawHist = widget.initialHistoryOverride ?? const [];
      _history = _isDeptAdminLocked
          ? rawHist
              .where(
                (h) =>
                    h.departmentId ==
                    (AuthController.instance.user.departmentId ?? ''),
              )
              .toList()
          : rawHist;
      _syncSelections();
    } else if (!supabase.isLiveMode) {
      _departments =
          List<Map<String, dynamic>>.from(MockData.demoAdminDepartments);
      _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);
      _students = List<UserProfile>.from(MockData.demoStudents);
      final rawHist =
          List<PromotionRecordItem>.from(MockData.demoPromotionHistory);
      _history = _isDeptAdminLocked
          ? rawHist
              .where(
                (h) =>
                    h.departmentId ==
                    (AuthController.instance.user.departmentId ?? ''),
              )
              .toList()
          : rawHist;
      _grades = _demoGrades();
      _examTerms = const [];
      _syncSelections();
    } else {
      _departments = [];
      _programs = [];
      _semesters = [];
      _students = [];
      _grades = [];
      _examTerms = [];
      _history = [];
      _initLive();
    }
  }

  List<Map<String, dynamic>> _demoGrades() => const [];

  void _syncSelections() {
    final user = AuthController.instance.user;
    final isDeptAdmin = user.adminRole?.trim().toLowerCase() == 'dept_admin';
    if (isDeptAdmin) {
      _selectedDeptId = (user.departmentId ?? '').trim();
    } else if (_departments.isNotEmpty && _selectedDeptId.isEmpty) {
      _selectedDeptId = (_departments.first['id'] ?? '').toString();
    }
    _syncTermsForDept();
  }

  void _syncTermsForDept() {
    final labels = _termLabelsForDept(_selectedDeptId);
    if (labels.isEmpty) {
      _fromTerm = '';
      _toTerm = 'Graduated';
      return;
    }
    if (!labels.contains(_fromTerm)) {
      // Pick first label with students if available, else first label
      final withStudents = labels.firstWhere(
        (l) => _students.any(
          (s) => s.departmentId == _selectedDeptId && s.semesterName == l,
        ),
        orElse: () => labels.first,
      );
      _fromTerm = withStudents;
    }
    final fromIdx = labels.indexOf(_fromTerm);
    if (fromIdx >= 0 && fromIdx + 1 < labels.length) {
      _toTerm = labels[fromIdx + 1];
    } else {
      _toTerm = 'Graduated';
    }
    _syncExamTermForDept();
  }

  List<Map<String, dynamic>> get _examTermsForSelectedDept {
    if (_examTerms.isEmpty) return const [];
    final dept = _selectedDept;
    if (dept == null) return _examTerms;
    final deptProgId = (dept['program_id'] ?? '').toString().trim();
    final deptProgSlug = (dept['program_slug'] ?? '').toString().trim();
    if (deptProgId.isEmpty && deptProgSlug.isEmpty) {
      return _examTerms;
    }
    final matched = _examTerms.where((t) {
      final tid = (t['program_id'] ?? '').toString().trim();
      final tslug = (t['program_slug'] ?? '').toString().trim();
      return (deptProgId.isNotEmpty && tid == deptProgId) ||
          (deptProgSlug.isNotEmpty && tslug == deptProgSlug);
    }).toList();
    return matched.isNotEmpty ? matched : _examTerms;
  }

  void _syncExamTermForDept() {
    final terms = _examTermsForSelectedDept;
    if (terms.isEmpty) {
      _selectedExamTermId = '';
      return;
    }
    if (terms.any((t) => (t['id'] ?? '').toString() == _selectedExamTermId)) {
      return;
    }
    final published = terms.firstWhere(
      (t) => t['is_published'] == true,
      orElse: () => terms.first,
    );
    _selectedExamTermId = (published['id'] ?? '').toString();
  }

  Future<void> _initLive() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _historySub?.cancel();
    _historySub = supabase.streamPromotionHistory().listen((rows) {
      if (!mounted) return;
      final parsed = rows.map(PromotionRecordItem.fromSupabase).toList();
      setState(() {
        _history = _isDeptAdminLocked
            ? parsed.where((h) => h.departmentId == _selectedDeptId).toList()
            : parsed;
      });
    }, onError: (_) {});

    await _loadLiveData();
  }

  Future<void> _loadLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      final isDeptAdmin = _isDeptAdminLocked;
      final scopedDeptId = AuthController.instance.user.departmentId ?? '';
      final results = await Future.wait([
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchSemesters(),
        supabase.fetchAllProfiles(),
        supabase.fetchStudentGrades(
          departmentId: isDeptAdmin ? scopedDeptId : null,
        ),
        supabase.fetchPromotionHistory(
          departmentId: isDeptAdmin ? scopedDeptId : null,
        ),
        supabase.fetchExamTerms(),
      ]);
      if (!mounted) return;
      setState(() {
        _departments = results[0];
        _programs = results[1].map(AcademicProgramItem.fromSupabase).toList();
        _semesters = results[2];
        _students = results[3].map(UserProfile.fromSupabase).toList();
        _grades = results[4];
        final loadedHistory =
            results[5].map(PromotionRecordItem.fromSupabase).toList();
        _history = isDeptAdmin
            ? loadedHistory
                .where((h) => h.departmentId == scopedDeptId)
                .toList()
            : loadedHistory;
        _examTerms = results[6];
        _syncSelections();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load promotion data: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _yearCtrl.dispose();
    _historySub?.cancel();
    super.dispose();
  }

  bool get _isDeptAdminLocked {
    final user = AuthController.instance.user;
    return user.adminRole?.trim().toLowerCase() == 'dept_admin';
  }

  Map<String, dynamic>? get _selectedDept {
    for (final d in _departments) {
      if (d['id']?.toString() == _selectedDeptId) return d;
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
    final raw = dept['term_labels'];
    if (raw is List && raw.isNotEmpty) {
      return raw.map((e) => e.toString()).toList();
    }
    final matchingSems = _semesters
        .where((s) => s['department_id']?.toString() == deptId)
        .toList()
      ..sort((a, b) {
        int parseOrder(Map<String, dynamic> row) {
          final raw = row['order_index'] ?? row['semester_number'];
          final parsed = int.tryParse((raw ?? '').toString());
          if (parsed != null) return parsed;
          final match = RegExp(r'\d+').firstMatch((row['name'] ?? '').toString());
          return match != null ? (int.tryParse(match.group(0)!) ?? 999) : 999;
        }
        final ao = parseOrder(a);
        final bo = parseOrder(b);
        if (ao != bo) return ao.compareTo(bo);
        return (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString());
      });
    final sems = <String>[];
    for (final s in matchingSems) {
      final name = (s['name'] ?? '').toString().trim();
      if (name.isNotEmpty && !sems.contains(name)) {
        sems.add(name);
      }
    }
    if (sems.isNotEmpty) return sems;
    for (final p in _programs) {
      if (p.id == dept['program_id']?.toString() ||
          p.slug == dept['program_slug']?.toString()) {
        return p.termLabels;
      }
    }
    return const [];
  }

  String get _effectiveScale {
    final dept = _selectedDept;
    if (dept == null) return 'cgpa_4';
    for (final p in _programs) {
      if (p.id == dept['program_id']?.toString() ||
          p.slug == dept['program_slug']?.toString()) {
        return resolveEffectiveGradingScale(p);
      }
    }
    final raw = dept['grading_scale']?.toString();
    return (raw == 'gpa_5' || raw == 'cgpa_4') ? raw! : 'cgpa_4';
  }

  List<_PromotionCandidate> _buildCandidates() {
    if (_selectedDeptId.isEmpty) return const [];
    final graduatedIds = _history
        .where((h) => h.status == 'graduated')
        .map((h) => h.studentProfileId)
        .toSet();
    final scale = _effectiveScale;

    final filtered = _students.where((s) {
      if (s.role != UserRole.student || !s.isApproved) return false;
      if (s.accountStatus.toLowerCase() == 'suspended') return false;
      if (s.semesterName == 'Graduated') return false;
      if ((s.academicYear ?? '').startsWith('Graduated')) return false;
      if (graduatedIds.contains(s.id)) return false;
      if (s.departmentId != _selectedDeptId) return false;
      if (_fromTerm.isNotEmpty &&
          s.semesterName != null &&
          s.semesterName!.isNotEmpty) {
        return s.semesterName == _fromTerm;
      }
      return true;
    }).toList();

    final activeTerms = _examTermsForSelectedDept;
    Map<String, dynamic>? activeExam;
    if (activeTerms.isNotEmpty && _selectedExamTermId.isNotEmpty) {
      for (final t in activeTerms) {
        if ((t['id'] ?? '').toString() == _selectedExamTermId) {
          activeExam = t;
          break;
        }
      }
    }
    final activeExamId = (activeExam?['id'] ?? '').toString().trim();
    final activeExamNameLower =
        (activeExam?['name'] ?? '').toString().trim().toLowerCase();

    final base = <_PromotionCandidate>[];
    for (final student in filtered) {
      final sid = student.studentId ?? student.campusId;
      final stuGrades = _grades.where((g) {
        if (g['is_submitted'] != true && g['isSubmitted'] != true) {
          return false;
        }
        final sameStu =
            g['student_profile_id']?.toString() == student.id ||
                g['student_id']?.toString() == sid;
        if (!sameStu) return false;
        final gSem = g['semester_name']?.toString();
        if (_fromTerm.isNotEmpty && gSem != null && gSem.isNotEmpty) {
          if (gSem != _fromTerm) return false;
        }
        if (activeExam != null && activeExamId.isNotEmpty) {
          final gTermId = SchemaNormalizer.normalizeExamTermId(g);
          if (gTermId != null && gTermId.isNotEmpty) {
            if (gTermId != activeExamId) return false;
          } else {
            final gTermNameLower =
                (g['exam_term_name'] ?? g['examTermName'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
            if (gTermNameLower.isEmpty ||
                gTermNameLower != activeExamNameLower) {
              return false;
            }
          }
        }
        return true;
      }).toList();

      if (stuGrades.isEmpty) {
        base.add(
          _PromotionCandidate(
            student: student,
            finalGpa: 0.0,
            totalMarks: 0.0,
            hasGrades: false,
            isPass: false,
          ),
        );
      } else {
        final entries = stuGrades.map((g) {
          final rawTotal = g['total'];
          final total = GradingEngine.sanitizeFinite(
            rawTotal is num
                ? rawTotal.toDouble()
                : double.tryParse(rawTotal?.toString() ?? '') ?? 0.0,
          );
          final calc = GradingEngine.calculateGradeByScale(total, scale: scale);
          return BdSubjectScoreEntry(
            courseCode: (g['course_code'] ?? '').toString(),
            courseTitle: (g['course_title'] ?? '').toString(),
            totalMarks: total,
            gpa: g['gpa'] is num
                ? GradingEngine.sanitizeFinite((g['gpa'] as num).toDouble())
                : calc.gpa,
            letterGrade: g['letter_grade']?.toString() ?? calc.letterGrade,
            isOptionalSubject: g['is_optional_subject'] == true,
            passedComponents:
                g['cq_passed'] != false &&
                g['mcq_passed'] != false &&
                g['practical_passed'] != false,
            credits: SchemaNormalizer.credit(
              g,
              fallback: scale == 'gpa_5' ? 0.0 : 3.0,
            ),
          );
        }).toList();

        final summary = scale == 'gpa_5'
            ? GradingEngine.calculateBdCombinedGpa(entries)
            : GradingEngine.calculateUgcCgpa(entries);

        base.add(
          _PromotionCandidate(
            student: student,
            finalGpa: summary.finalGpa,
            totalMarks: summary.totalMarks,
            hasGrades: true,
            isPass: summary.isPass,
          ),
        );
      }
    }

    final ranked = GradingEngine.rankTabulationStudents<_PromotionCandidate>(
      base,
      isPass: (c) => c.hasGrades && c.isPass,
      finalGpa: (c) => c.finalGpa,
      totalMarks: (c) => c.totalMarks,
      studentId: (c) => c.student.studentId ?? c.student.campusId,
      copyWithRank: (c, rank) => c.copyWith(meritPosition: rank),
    );

    final candidateIds = ranked.map((c) => c.student.id).toSet();
    final targetTermLower = _toTerm.trim().toLowerCase();
    final occupiedTargetRolls = <int>{};
    if (_toTerm != 'Graduated' && targetTermLower.isNotEmpty) {
      for (final s in _students) {
        if (s.role != UserRole.student || !s.isApproved) continue;
        if (candidateIds.contains(s.id)) continue;
        if (s.departmentId != _selectedDeptId) continue;
        if ((s.semesterName ?? '').trim().toLowerCase() != targetTermLower) {
          continue;
        }
        final roll = s.classRoll;
        if (roll != null && roll > 0) {
          occupiedTargetRolls.add(roll);
        }
      }
    }

    final allocatedRolls = AdminPromotionScreen.allocatePromotionRolls(
      currentRolls: ranked.map((c) => c.student.classRoll).toList(),
      isRetainedList: ranked.map((c) => _excludedIds.contains(c.student.id)).toList(),
      isGraduating: _toTerm == 'Graduated',
      autoMeritRoll: _autoMeritRoll,
      occupiedTargetRolls: occupiedTargetRolls,
    );

    return [
      for (var i = 0; i < ranked.length; i++)
        ranked[i].copyWith(newRoll: allocatedRolls[i]),
    ];
  }

  Future<void> _executePromotion(List<_PromotionCandidate> candidates) async {
    if (candidates.isEmpty) return;
    final currentUser = AuthController.instance.user;
    if (!AdminPromotionScreen.canExecutePromotionForDept(
      user: currentUser,
      selectedDeptId: _selectedDeptId,
    )) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Department admins may only promote students in their assigned department.',
            ),
          ),
        );
      }
      return;
    }
    if (_isDeptAdminLocked &&
        candidates.any((c) => (c.student.departmentId ?? '').trim() != _selectedDeptId.trim())) {
      return;
    }
    final academicYear =
        _yearCtrl.text.trim().isEmpty ? '2027' : _yearCtrl.text.trim();
    final actorName = AuthController.instance.user.name;
    final termLabels = _termLabelsForDept(_selectedDeptId);
    final isGraduating = _toTerm == 'Graduated';

    final entries = candidates.map((c) {
      final isRetained = _excludedIds.contains(c.student.id);
      final status = isRetained
          ? 'retained'
          : (isGraduating ? 'graduated' : 'promoted');
      return <String, dynamic>{
        'student_profile_id': c.student.id,
        'student_id': c.student.studentId ?? c.student.campusId,
        'student_name': c.student.name,
        'department_id': _selectedDeptId,
        'academic_year': academicYear,
        'from_term': _fromTerm,
        'to_term': isRetained ? _fromTerm : _toTerm,
        'from_roll': c.student.classRoll,
        'to_roll': status == 'promoted' ? c.newRoll : null,
        'merit_position': c.meritPosition,
        'gpa': GradingEngine.sanitizeFinite(c.finalGpa),
        'total_marks': GradingEngine.sanitizeFinite(c.totalMarks),
        'status': status,
        'promoted_by': actorName,
      };
    }).toList();

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        final newRecords = entries.asMap().entries.map((entry) {
          final e = entry.value;
          return PromotionRecordItem(
            id: 'prom-${DateTime.now().millisecondsSinceEpoch}-${entry.key}',
            studentProfileId: e['student_profile_id'].toString(),
            studentId: e['student_id'].toString(),
            studentName: e['student_name'].toString(),
            departmentId: _selectedDeptId,
            academicYear: academicYear,
            fromTerm: e['from_term'].toString(),
            toTerm: e['to_term'].toString(),
            fromRoll: e['from_roll'] as int?,
            toRoll: e['to_roll'] as int?,
            meritPosition: e['merit_position'] as int?,
            gpa: (e['gpa'] as num).toDouble(),
            totalMarks: (e['total_marks'] as num).toDouble(),
            status: e['status'].toString(),
            promotedBy: actorName,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          );
        }).toList();
        _history = [...newRecords, ..._history];

        final entryMap = {
          for (final e in entries) e['student_profile_id'].toString(): e,
        };
        _students = _students.map((s) {
          final upd = entryMap[s.id];
          if (upd == null) return s;
          final st = upd['status'].toString();
          if (st == 'retained') return s;
          if (st == 'graduated') {
            return s.copyWith(
              semesterName: 'Graduated',
              academicYear: 'Graduated · $academicYear',
              classRoll: upd['to_roll'] as int?,
            );
          }
          return s.copyWith(
            semesterName: _toTerm,
            academicYear: academicYear,
            classRoll: upd['to_roll'] as int?,
          );
        }).toList();
        _excludedIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Processed ${entries.length} student promotion record(s).'),
        ),
      );
      return;
    }

    setState(() => _isPromoting = true);
    try {
      await supabase.executeBatchPromotion(
        entries: entries,
        academicYear: academicYear,
        actorName: actorName,
        termLabels: termLabels,
      );
      _excludedIds.clear();
      await _loadLiveData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Batch promotion complete (${entries.length} records).'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Promotion failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isPromoting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final termLabels = _termLabelsForDept(_selectedDeptId);
    final examTermOptions = _examTermsForSelectedDept;
    final toOptions = [...termLabels, 'Graduated'];
    final candidates = _buildCandidates();
    final promotingCount =
        candidates.where((c) => !_excludedIds.contains(c.student.id)).length;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Annual Class Promotion'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_isLoading || _isPromoting)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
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
                                ? 'Department (Locked)'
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
                                    _excludedIds.clear();
                                    _syncTermsForDept();
                                  });
                                },
                        ),
                        if (termLabels.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: termLabels.contains(_fromTerm)
                                ? _fromTerm
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Promote From',
                            ),
                            items: termLabels
                                .map(
                                  (l) => DropdownMenuItem<String>(
                                    value: l,
                                    child: Text(l),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _fromTerm = v;
                                _excludedIds.clear();
                                final idx = termLabels.indexOf(v);
                                _toTerm = (idx >= 0 && idx + 1 < termLabels.length)
                                    ? termLabels[idx + 1]
                                    : 'Graduated';
                              });
                            },
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue:
                                toOptions.contains(_toTerm) ? _toTerm : 'Graduated',
                            decoration: const InputDecoration(
                              labelText: 'Promote To',
                            ),
                            items: toOptions
                                .map(
                                  (l) => DropdownMenuItem<String>(
                                    value: l,
                                    child: Text(l),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _toTerm = v);
                            },
                          ),
                        ],
                        if (examTermOptions.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: examTermOptions.any(
                              (t) =>
                                  (t['id'] ?? '').toString() ==
                                  _selectedExamTermId,
                            )
                                ? _selectedExamTermId
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Evaluation Exam Term',
                            ),
                            items: examTermOptions
                                .map(
                                  (t) => DropdownMenuItem<String>(
                                    value: (t['id'] ?? '').toString(),
                                    child: Text(
                                      (t['name'] ?? 'Exam Term').toString(),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _selectedExamTermId = v);
                              }
                            },
                          ),
                        ],
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: _yearCtrl,
                          decoration: const InputDecoration(
                            labelText: 'New Academic Year',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Auto-Assign Class Rolls by Merit Order',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          value: _autoMeritRoll,
                          onChanged: (v) =>
                              setState(() => _autoMeritRoll = v),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        UcButton(
                          label: 'Promote $promotingCount Students',
                          width: double.infinity,
                          height: 48,
                          isLoading: _isPromoting,
                          onPressed: candidates.isEmpty
                              ? null
                              : () => _executePromotion(candidates),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  Text(
                    'Eligible Cohort (${candidates.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),

                  if (candidates.isEmpty)
                    UcEmptyState(
                      icon: Icons.school_outlined,
                      title: _fromTerm.isEmpty
                          ? 'No students enrolled in this unit'
                          : 'No students enrolled in $_fromTerm',
                      subtitle:
                          'Select a class or department with approved students to run annual promotion.',
                    )
                  else
                    ...candidates.map((c) {
                      final isRetained = _excludedIds.contains(c.student.id);
                      final safeGpa = GradingEngine.sanitizeFinite(c.finalGpa);
                      final currRoll = c.student.classRoll != null
                          ? c.student.classRoll.toString().padLeft(2, '0')
                          : '—';
                      final nextRoll = c.newRoll != null
                          ? c.newRoll.toString().padLeft(2, '0')
                          : '—';

                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: UcCard(
                          child: Row(
                            children: [
                              SizedBox(
                                width: 44,
                                height: 44,
                                child: Checkbox(
                                  value: !isRetained,
                                  onChanged: (checked) {
                                    setState(() {
                                      if (checked == false) {
                                        _excludedIds.add(c.student.id);
                                      } else {
                                        _excludedIds.remove(c.student.id);
                                      }
                                    });
                                  },
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (c.meritPosition != null) ...[
                                          UcBadge(
                                            label: '#${c.meritPosition}',
                                            variant: UcBadgeVariant.brand,
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        Expanded(
                                          child: Text(
                                            c.student.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: colors.fg,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Roll $currRoll → $nextRoll • GPA ${safeGpa.toStringAsFixed(2)}',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 12,
                                        color: colors.fgMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              UcBadge(
                                label: isRetained
                                    ? 'Retained'
                                    : (!c.hasGrades ? 'Pending' : _toTerm),
                                variant: isRetained
                                    ? UcBadgeVariant.warning
                                    : (!c.hasGrades
                                        ? UcBadgeVariant.neutral
                                        : UcBadgeVariant.success),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),

                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Recent Promotion History (${_history.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (_history.isEmpty)
                    const UcEmptyCard(
                      icon: Icons.history_rounded,
                      title: 'No promotion history recorded yet.',
                      subtitle:
                          'Completed batch promotions will be logged here.',
                    )
                  else
                    ..._history.take(15).map(
                      (h) {
                        final liveStudent = _students
                            .where((s) => s.id == h.studentProfileId)
                            .firstOrNull;
                        final displayId =
                            (liveStudent?.studentId?.trim().isNotEmpty == true)
                                ? liveStudent!.studentId!
                                : h.studentId;
                        final rollSuffix =
                            (h.status == 'promoted' && h.toRoll != null)
                                ? ' • New Roll #${h.toRoll!.toString().padLeft(2, '0')}'
                                : '';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: UcCard(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${h.studentName} ($displayId)',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: colors.fg,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${h.fromTerm} → ${h.toTerm}$rollSuffix (${h.academicYear})',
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
                                  label: h.status.toUpperCase(),
                                  variant: h.status == 'retained'
                                      ? UcBadgeVariant.warning
                                      : (h.status == 'graduated'
                                          ? UcBadgeVariant.brand
                                          : UcBadgeVariant.success),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
