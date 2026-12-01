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

  const AdminPromotionScreen({
    super.key,
    this.initialDepartmentsOverride,
    this.initialStudentsOverride,
    this.initialHistoryOverride,
  });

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
  List<PromotionRecordItem> _history = [];

  final Set<String> _excludedIds = <String>{};
  String _selectedDeptId = '';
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
        widget.initialHistoryOverride != null) {
      _departments = widget.initialDepartmentsOverride ?? const [];
      _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);
      _students = widget.initialStudentsOverride ?? const [];
      _history = widget.initialHistoryOverride ?? const [];
      _syncSelections();
    } else if (!supabase.isLiveMode) {
      _departments =
          List<Map<String, dynamic>>.from(MockData.demoAdminDepartments);
      _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);
      _students = List<UserProfile>.from(MockData.demoStudents);
      _history = List<PromotionRecordItem>.from(MockData.demoPromotionHistory);
      _grades = _demoGrades();
      _syncSelections();
    } else {
      _departments = [];
      _programs = [];
      _semesters = [];
      _students = [];
      _grades = [];
      _history = [];
      _initLive();
    }
  }

  List<Map<String, dynamic>> _demoGrades() {
    return const [
      {
        'student_id': '2023-1-60-042',
        'semester_name': '6th Semester',
        'course_code': 'CSE-3101',
        'course_title': 'Distributed Systems',
        'total': 88,
        'gpa': 4.0,
        'letter_grade': 'A+',
      },
      {
        'student_id': '2023-1-60-015',
        'semester_name': '6th Semester',
        'course_code': 'CSE-3101',
        'course_title': 'Distributed Systems',
        'total': 76,
        'gpa': 3.75,
        'letter_grade': 'A',
      },
      {
        'student_id': '2026-SSC-001',
        'semester_name': 'Class 9',
        'course_code': 'SSC-101',
        'course_title': 'Bangla',
        'total': 88,
        'gpa': 5.0,
        'letter_grade': 'A+',
      },
      {
        'student_id': '2026-SSC-002',
        'semester_name': 'Class 9',
        'course_code': 'SSC-101',
        'course_title': 'Bangla',
        'total': 74,
        'gpa': 4.0,
        'letter_grade': 'A',
      },
    ];
  }

  void _syncSelections() {
    final user = AuthController.instance.user;
    final isDeptAdmin =
        user.adminRole?.trim().toLowerCase() == 'dept_admin' &&
            (user.departmentId ?? '').isNotEmpty;
    if (isDeptAdmin) {
      _selectedDeptId = user.departmentId!;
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
  }

  Future<void> _initLive() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _historySub?.cancel();
    _historySub = supabase.streamPromotionHistory().listen((rows) {
      if (!mounted) return;
      setState(() {
        _history = rows.map(PromotionRecordItem.fromSupabase).toList();
      });
    }, onError: (_) {});

    await _loadLiveData();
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
        supabase.fetchAllProfiles(),
        supabase.fetchStudentGrades(),
        supabase.fetchPromotionHistory(),
      ]);
      if (!mounted) return;
      setState(() {
        _departments = results[0];
        _programs = results[1].map(AcademicProgramItem.fromSupabase).toList();
        _semesters = results[2];
        _students = results[3].map(UserProfile.fromSupabase).toList();
        _grades = results[4];
        _history = results[5].map(PromotionRecordItem.fromSupabase).toList();
        _syncSelections();
      });
    } catch (_) {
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
    return user.adminRole?.trim().toLowerCase() == 'dept_admin' &&
        (user.departmentId ?? '').isNotEmpty;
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
    final sems = _semesters
        .where((s) => s['department_id']?.toString() == deptId)
        .map((s) => (s['name'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .toList();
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
    if (dept == null) return 'gpa_5';
    for (final p in _programs) {
      if (p.id == dept['program_id']?.toString() ||
          p.slug == dept['program_slug']?.toString()) {
        return resolveEffectiveGradingScale(p);
      }
    }
    final raw = dept['grading_scale']?.toString();
    return (raw == 'gpa_5' || raw == 'cgpa_4') ? raw! : 'gpa_5';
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

    final base = <_PromotionCandidate>[];
    for (final student in filtered) {
      final sid = student.studentId ?? student.campusId;
      final stuGrades = _grades.where((g) {
        final sameStu =
            g['student_profile_id']?.toString() == student.id ||
                g['student_id']?.toString() == sid;
        if (!sameStu) return false;
        final gSem = g['semester_name']?.toString();
        if (_fromTerm.isNotEmpty && gSem != null && gSem.isNotEmpty) {
          return gSem == _fromTerm;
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

    var nextRoll = 1;
    return ranked.map((c) {
      final isRetained = _excludedIds.contains(c.student.id);
      if (isRetained) {
        return c.copyWith(newRoll: c.student.classRoll);
      }
      final roll = _autoMeritRoll ? nextRoll++ : c.student.classRoll;
      return c.copyWith(newRoll: roll);
    }).toList();
  }

  Future<void> _executePromotion(List<_PromotionCandidate> candidates) async {
    if (candidates.isEmpty) return;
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
        'to_roll': c.newRoll,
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
    final toOptions = [...termLabels, 'Graduated'];
    final candidates = _buildCandidates();
    final promotingCount =
        candidates.where((c) => !_excludedIds.contains(c.student.id)).length;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Annual Class Promotion'),
        actions: [
          IconButton(
            tooltip: 'Refresh Promotion Queue',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading
                ? null
                : () {
                    if (SupabaseService.instance.isLiveMode) {
                      _loadLiveData();
                    } else {
                      setState(() {});
                    }
                  },
          ),
        ],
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
                                    '${d['code']} — ${d['name']}',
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
                      (h) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: UcCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${h.studentName} (${h.studentId})',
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
                                      '${h.fromTerm} → ${h.toTerm} • New Roll #${(h.toRoll ?? 0).toString().padLeft(2, '0')} (${h.academicYear})',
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
                      ),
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
