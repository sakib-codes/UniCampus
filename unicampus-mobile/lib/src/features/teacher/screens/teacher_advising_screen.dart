import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherAdvisingScreen extends StatefulWidget {
  final UserProfile? userOverride;
  final String? effectiveModeOverride;

  const TeacherAdvisingScreen({
    super.key,
    this.userOverride,
    this.effectiveModeOverride,
  });

  @visibleForTesting
  static bool submissionMatchesFacultyScope({
    required AdvisingSubmission sub,
    required UserProfile faculty,
    Map<String, dynamic>? facultyDept,
  }) {
    if (sub.status.trim().toLowerCase() == 'draft') return false;
    if (faculty.role == UserRole.admin) return true;

    final facultyDeptId =
        (faculty.departmentId ?? facultyDept?['id']?.toString() ?? '').trim();
    final subDeptId = (sub.departmentId ?? '').trim();
    if (facultyDeptId.isNotEmpty &&
        subDeptId.isNotEmpty &&
        facultyDeptId == subDeptId) {
      return true;
    }

    final facultyTokens = <String>{
      for (final raw in [
        faculty.departmentCode,
        facultyDept?['code']?.toString(),
        facultyDept?['name']?.toString(),
        faculty.department,
      ])
        if (raw != null && raw.trim().isNotEmpty) raw.trim().toLowerCase(),
    };
    if (facultyDeptId.isEmpty && facultyTokens.isEmpty) return true;

    final subCode = sub.departmentCode.trim().toLowerCase();
    return subCode.isNotEmpty && facultyTokens.contains(subCode);
  }

  static bool resolveIsStrictlyClosed({
    required List<Map<String, dynamic>> departments,
    required List<Map<String, dynamic>> programs,
    required List<Map<String, dynamic>> allSubjects,
    required EffectiveAdvisingState facultyEffectiveState,
    String? facultyDepartmentCode,
  }) {
    final openHybridDeptCodes = <String>{};
    for (final d in departments) {
      final deptCode = (d['code'] ?? '').toString().trim().toUpperCase();
      if (deptCode.isEmpty) continue;
      final deptProg = AdvisingEngine.resolveStudentProgram(
        programs,
        department: d,
      );
      if (deptProg != null && deptProg['is_enabled'] == false) continue;
      final deptId = d['id']?.toString();
      final deptSubjects = allSubjects
          .where((s) => deptId != null && s['department_id']?.toString() == deptId)
          .toList();
      final deptState = AdvisingEngine.resolveEffectiveAdvisingState(
        program: deptProg,
        department: d,
        termSubjects: deptSubjects,
      );
      if (deptState.advisingEnabled) {
        openHybridDeptCodes.add(deptCode);
      }
    }

    final normFacultyCode = (facultyDepartmentCode ?? '').trim().toUpperCase();
    Map<String, dynamic>? facultyDept;
    for (final d in departments) {
      if ((d['code'] ?? '').toString().trim().toUpperCase() ==
          normFacultyCode) {
        facultyDept = d;
        break;
      }
    }
    final facultyDeptExists = facultyDept != null;
    final facultyProg = facultyDept != null
        ? AdvisingEngine.resolveStudentProgram(programs, department: facultyDept)
        : null;
    final facultyProgramDisabled =
        facultyProg != null && facultyProg['is_enabled'] == false;
    final facultyDeptSupportsAdvising = !facultyProgramDisabled &&
        ((normFacultyCode.isNotEmpty &&
                openHybridDeptCodes.contains(normFacultyCode)) ||
            facultyEffectiveState.advisingEnabled);
    final institutionHasOpenOrHybrid = openHybridDeptCodes.isNotEmpty;
    return !institutionHasOpenOrHybrid ||
        (!facultyDeptSupportsAdvising && facultyDeptExists);
  }

  @visibleForTesting
  static List<AdvisingCourse> buildOfferingsFromSupabase(
    List<Map<String, dynamic>> subjects,
    List<Map<String, dynamic>> routines, {
    List<AdvisingSubmission> submissions = const [],
    String departmentName = '',
  }) {
    if (subjects.isEmpty) return const [];

    final enrolledByCourseSection = <String, int>{};
    for (final sub in submissions) {
      if (sub.status != 'approved' && sub.status != 'submitted') continue;
      for (final item in sub.items) {
        final normCode = AdvisingEngine.normalizeCourseCode(item.courseCode);
        final secKey = item.sectionId.trim().toLowerCase();
        if (normCode.isNotEmpty && secKey.isNotEmpty) {
          final key = '$normCode::$secKey';
          enrolledByCourseSection[key] =
              (enrolledByCourseSection[key] ?? 0) + 1;
        }
      }
    }

    final sectionsByCode = <String, List<CourseSection>>{};
    for (final r in routines) {
      final rawCode = SchemaNormalizer.subjectCode(r, normalize: false);
      final code = AdvisingEngine.normalizeCourseCode(rawCode);
      if (code.isEmpty) continue;
      final sectionName = (r['section'] ?? 'Section A').toString().trim();
      final slug = AdvisingEngine.deriveSectionSlug(sectionName);
      final sectionId = '${code.toLowerCase()}-sec-$slug';
      final day = BdCalendar.fullDayName(
        r['day_of_week'] ?? r['day'],
        fallbackIndex: 1,
      );
      final start = (r['start_time'] ?? '10:00 AM').toString().trim();
      final end = (r['end_time'] ?? '11:30 AM').toString().trim();

      final list = sectionsByCode.putIfAbsent(code, () => []);
      final existingIdx = list.indexWhere((s) => s.id == sectionId);
      if (existingIdx >= 0) {
        final prev = list[existingIdx];
        if (!prev.days.contains(day)) {
          list[existingIdx] = CourseSection(
            id: prev.id,
            sectionName: prev.sectionName,
            instructor: prev.instructor,
            days: [...prev.days, day],
            timeSlot: prev.timeSlot,
            startMinutes: prev.startMinutes,
            endMinutes: prev.endMinutes,
            room: prev.room,
            totalSeats: prev.totalSeats,
            enrolledSeats: prev.enrolledSeats,
          );
        }
      } else {
        list.add(
          CourseSection(
            id: sectionId,
            sectionName: sectionName,
            instructor: (r['teacher_name'] ?? 'Faculty').toString(),
            days: [day],
            timeSlot: '$start - $end',
            startMinutes: AdvisingEngine.parseTimeMinutes(start),
            endMinutes: AdvisingEngine.parseTimeMinutes(end),
            room: (r['room'] ?? 'TBA').toString(),
            totalSeats: int.tryParse((r['capacity'] ?? '').toString()) ?? 45,
            enrolledSeats:
                enrolledByCourseSection['$code::${sectionId.toLowerCase()}'] ??
                    0,
          ),
        );
      }
    }

    return subjects.map((s) {
      final rawCode = SchemaNormalizer.subjectCode(s, normalize: false);
      final code = AdvisingEngine.normalizeCourseCode(rawCode);
      final credits = SchemaNormalizer.credit(s, fallback: 3.0);
      final title = SchemaNormalizer.subjectTitle(s, fallback: code);
      final rawPrereqs = s['prerequisites'];
      final prereqs = rawPrereqs is List
          ? rawPrereqs.map((e) => e.toString()).toList()
          : const <String>[];
      final rawCat = (s['category'] ?? '').toString().trim();
      final category = rawCat.isNotEmpty
          ? rawCat
          : ((s['credit_mode']?.toString() == 'closed' ||
                  s['type']?.toString() == 'Lab')
              ? 'Core Requirement'
              : 'Open Elective');

      return AdvisingCourse(
        code: code,
        title: title,
        credits: credits,
        type: (s['type'] ?? 'Theory').toString(),
        category: category,
        department: departmentName,
        creditMode: (s['credit_mode'] ?? 'open').toString(),
        isLocked: s['credit_mode']?.toString() == 'closed',
        prerequisites: prereqs,
        sections: sectionsByCode[code] ?? const [],
      );
    }).toList();
  }

  @visibleForTesting
  static List<Map<String, dynamic>> filterPublishedGradesForPrereqs(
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

  @override
  State<TeacherAdvisingScreen> createState() => _TeacherAdvisingScreenState();
}

class _TeacherAdvisingScreenState extends State<TeacherAdvisingScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _tabIdx = 0;
  static const List<String> _tabs = ['All', 'Pending', 'Approved', 'Revision'];

  bool _loading = false;
  String? _busyId;
  String? _error;
  bool _isClosedCurriculum = false;

  List<AdvisingSubmission> _submissions = const [];
  List<AdvisingCourse> _offerings = const [];
  List<Map<String, dynamic>> _rawFacultySubjects = const [];
  List<Map<String, dynamic>> _rawRoutines = const [];
  List<Map<String, dynamic>> _examTerms = const [];
  Map<String, List<Map<String, dynamic>>> _gradesByStudentId = const {};
  Map<String, Map<String, dynamic>> _departmentsByCode = const {};
  Map<String, dynamic>? _activeProgram;

  StreamSubscription<List<Map<String, dynamic>>>? _subStream;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant TeacherAdvisingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride ||
        widget.effectiveModeOverride != oldWidget.effectiveModeOverride) {
      _loadData();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _subStream?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      final isClosed = widget.effectiveModeOverride == 'closed';
      setState(() {
        _isClosedCurriculum = isClosed;
        _submissions = List<AdvisingSubmission>.from(MockData.advisingQueueDemo);
        _offerings = List<AdvisingCourse>.from(MockData.advisingOfferings);
        _gradesByStudentId = const {};
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        supabase.fetchDepartments(),
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchSubjects(),
        supabase.fetchClassRoutines(departmentName: _user.department),
        supabase.fetchAdvisingSubmissions(),
        supabase.fetchExamTerms(),
      ]);

      if (!mounted) return;
      final departments = results[0];
      final programs = results[1];
      final allSubjects = results[2];
      final routines = results[3];
      final rawSubs = results[4];
      final examTerms = results[5];

      final deptMap = <String, Map<String, dynamic>>{};
      Map<String, dynamic>? facultyDept;
      for (final d in departments) {
        final code = (d['code'] ?? '').toString().trim().toUpperCase();
        if (code.isNotEmpty) {
          deptMap[code] = d;
        }
        if ((_user.departmentId != null &&
                d['id']?.toString() == _user.departmentId) ||
            (_user.departmentCode != null &&
                code == _user.departmentCode!.trim().toUpperCase())) {
          facultyDept = d;
        }
      }

      final facultySubjects = SupabaseService.isValidUuid(_user.departmentId)
          ? allSubjects
              .where((s) => s['department_id']?.toString() == _user.departmentId)
              .toList()
          : allSubjects;

      final program = AdvisingEngine.resolveStudentProgram(
        programs,
        userProgramId: _user.programId,
        department: facultyDept,
      );

      final effectiveState = AdvisingEngine.resolveEffectiveAdvisingState(
        program: program,
        department: facultyDept,
        termSubjects: facultySubjects,
      );

      final facultyDeptCode =
          (_user.departmentCode ?? facultyDept?['code']?.toString() ?? '')
              .trim()
              .toUpperCase();
      final closed = widget.effectiveModeOverride == 'closed' ||
          (widget.effectiveModeOverride == null &&
              TeacherAdvisingScreen.resolveIsStrictlyClosed(
                departments: departments,
                programs: programs,
                allSubjects: allSubjects,
                facultyEffectiveState: effectiveState,
                facultyDepartmentCode: facultyDeptCode,
              ));

      final parsedSubs = rawSubs
          .map(AdvisingSubmission.fromSupabase)
          .where(
            (s) => TeacherAdvisingScreen.submissionMatchesFacultyScope(
              sub: s,
              faculty: _user,
              facultyDept: facultyDept,
            ),
          )
          .toList();
      final builtOfferings = TeacherAdvisingScreen.buildOfferingsFromSupabase(
        facultySubjects,
        routines,
        submissions: parsedSubs,
        departmentName: _user.department,
      );

      // Fetch student grades in parallel for prerequisite verification in Live Mode
      final gradeMap = <String, List<Map<String, dynamic>>>{};
      final gradeTargets = parsedSubs
          .where((sub) => SupabaseService.isValidUuid(sub.studentProfileId))
          .toList();
      final fetchedGrades = await Future.wait(
        gradeTargets.map((sub) async {
          try {
            final grades = await supabase.fetchStudentGrades(
              studentProfileId: sub.studentProfileId,
            );
            return MapEntry(sub.studentId, grades);
          } catch (_) {
            return MapEntry(sub.studentId, <Map<String, dynamic>>[]);
          }
        }),
      );
      for (final entry in fetchedGrades) {
        gradeMap[entry.key] = entry.value;
      }

      if (!mounted) return;
      setState(() {
        _isClosedCurriculum = closed;
        _departmentsByCode = deptMap;
        _activeProgram = program;
        _rawFacultySubjects = facultySubjects;
        _rawRoutines = routines;
        _examTerms = examTerms;
        _submissions = parsedSubs;
        _offerings = builtOfferings;
        _gradesByStudentId = gradeMap;
      });

      _subStream?.cancel();
      _subStream = supabase.streamAdvisingSubmissions().listen((rows) async {
        if (!mounted) return;
        final next = rows
            .map(AdvisingSubmission.fromSupabase)
            .where(
              (s) => TeacherAdvisingScreen.submissionMatchesFacultyScope(
                sub: s,
                faculty: _user,
                facultyDept: facultyDept,
              ),
            )
            .toList();
        final missing = next
            .where((s) =>
                SupabaseService.isValidUuid(s.studentProfileId) &&
                !_gradesByStudentId.containsKey(s.studentId))
            .toList();
        final nextGrades = Map<String, List<Map<String, dynamic>>>.from(_gradesByStudentId);
        if (missing.isNotEmpty) {
          final fetched = await Future.wait(
            missing.map((sub) async {
              try {
                final g = await supabase.fetchStudentGrades(
                  studentProfileId: sub.studentProfileId,
                );
                return MapEntry(sub.studentId, g);
              } catch (_) {
                return MapEntry(sub.studentId, <Map<String, dynamic>>[]);
              }
            }),
          );
          for (final entry in fetched) {
            nextGrades[entry.key] = entry.value;
          }
        }
        if (!mounted) return;
        final nextOfferings = TeacherAdvisingScreen.buildOfferingsFromSupabase(
          _rawFacultySubjects,
          _rawRoutines,
          submissions: next,
          departmentName: _user.department,
        );
        setState(() {
          _submissions = next;
          _offerings = nextOfferings;
          _gradesByStudentId = nextGrades;
        });
      }, onError: (_) {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  AdvisingCourse? _findOffering(String courseCode) {
    final norm = AdvisingEngine.normalizeCourseCode(courseCode);
    for (final c in _offerings) {
      if (AdvisingEngine.normalizeCourseCode(c.code) == norm) {
        return c;
      }
    }
    return null;
  }

  double _calculateSubmissionCredits(AdvisingSubmission sub) {
    var total = 0.0;
    for (final item in sub.items) {
      final offering = _findOffering(item.courseCode);
      total += offering?.credits ?? 3.0;
    }
    return total;
  }

  List<AdvisingSubmission> get _filteredSubmissions {
    final query = _searchCtrl.text.trim().toLowerCase();
    return _submissions.where((sub) {
      if (_tabIdx == 1 && sub.status != 'submitted') return false;
      if (_tabIdx == 2 && sub.status != 'approved') return false;
      if (_tabIdx == 3 && sub.status != 'revision_requested') return false;

      if (query.isEmpty) return true;
      return sub.studentName.toLowerCase().contains(query) ||
          sub.studentId.toLowerCase().contains(query) ||
          sub.items.any((i) => i.courseCode.toLowerCase().contains(query));
    }).toList();
  }

  Future<void> _approveSubmission(
    AdvisingSubmission sub,
    double totalCredits,
  ) async {
    final hasMissingPrereqs = sub.items.any((item) {
      final offering = _findOffering(item.courseCode);
      return !_evaluatePrereq(sub, offering).prereqMet;
    });
    if (hasMissingPrereqs) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Cannot approve plan with unmet prerequisite courses.',
              ),
            ),
          );
      }
      return;
    }

    setState(() => _busyId = sub.id);
    const defaultNote = 'Approved by Faculty Advisor. Courses enrolled.';
    final supabase = SupabaseService.instance;

    try {
      if (!supabase.isLiveMode) {
        setState(() {
          _submissions = _submissions.map((s) {
            if (s.id != sub.id) return s;
            return s.copyWith(
              status: 'approved',
              advisorNote: defaultNote,
              reviewedBy: _user.name,
              reviewedAt: DateTime.now().toUtc().toIso8601String(),
            );
          }).toList();
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Approved ${sub.studentName}\'s advising plan (${totalCredits.toStringAsFixed(1)} Cr).',
              ),
            ),
          );
        }
        return;
      }

      final uid = supabase.currentUser?.id ?? _user.id;
      final updatedRow = await supabase.reviewAdvisingSubmission(
        submissionId: sub.id,
        status: 'approved',
        advisorName: _user.name,
        advisorNote: defaultNote,
        advisorId: uid,
      );
      final updated = AdvisingSubmission.fromSupabase(updatedRow);

      var syncedInvoice = false;
      final dept = _departmentsByCode[sub.departmentCode.trim().toUpperCase()];
      final billingModel =
          (dept?['billing_model'] ?? _activeProgram?['billing_model'] ?? '')
              .toString()
              .trim();
      if (billingModel == 'per_credit') {
        final rawRate =
            dept?['per_credit_rate'] ?? _activeProgram?['per_credit_rate'];
        final perCreditRate = rawRate is num
            ? rawRate.toDouble()
            : double.tryParse(rawRate?.toString() ?? '') ?? 4500.0;
        final rawBase =
            dept?['base_term_fee'] ?? _activeProgram?['base_term_fee'];
        final baseTermFee = rawBase is num
            ? rawBase.toDouble()
            : double.tryParse(rawBase?.toString() ?? '') ?? 0.0;

        final inv = await supabase.syncPerCreditInvoiceIfApplicable(
          studentId: sub.studentId,
          studentName: sub.studentName,
          departmentName:
              (dept?['name'] ?? _user.department).toString(),
          semesterName: sub.semesterName,
          enrolledCredits: totalCredits,
          perCreditRate: perCreditRate,
          baseTermFee: baseTermFee,
          studentProfileId: sub.studentProfileId,
        );
        syncedInvoice = inv != null;
      }

      if (!mounted) return;
      setState(() {
        _submissions = _submissions
            .map((s) => s.id == updated.id ? updated : s)
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            syncedInvoice
                ? 'Approved ${sub.studentName} and synced per-credit invoice.'
                : 'Approved ${sub.studentName}\'s advising plan.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to approve plan: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
      }
    }
  }

  void _openRevisionSheet(AdvisingSubmission sub) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadius.roundedSheet,
      ),
      builder: (ctx) {
        return _RevisionRequestSheet(
          submission: sub,
          onSendRevision: (noteText) async {
            setState(() => _busyId = sub.id);
            final supabase = SupabaseService.instance;
            try {
              if (!supabase.isLiveMode) {
                if (mounted) {
                  setState(() {
                    _submissions = _submissions.map((s) {
                      if (s.id != sub.id) return s;
                      return s.copyWith(
                        status: 'revision_requested',
                        advisorNote: noteText,
                        reviewedBy: _user.name,
                        reviewedAt: DateTime.now().toUtc().toIso8601String(),
                      );
                    }).toList();
                  });
                }
              } else {
                final uid = supabase.currentUser?.id ?? _user.id;
                final row = await supabase.reviewAdvisingSubmission(
                  submissionId: sub.id,
                  status: 'revision_requested',
                  advisorName: _user.name,
                  advisorNote: noteText,
                  advisorId: uid,
                );
                final updated = AdvisingSubmission.fromSupabase(row);
                if (mounted) {
                  setState(() {
                    _submissions = _submissions
                        .map((s) => s.id == updated.id ? updated : s)
                        .toList();
                  });
                }
              }
              if (mounted) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        'Returned ${sub.studentName}\'s plan for revision.',
                      ),
                    ),
                  );
              }
            } finally {
              if (mounted) setState(() => _busyId = null);
            }
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final pendingCount =
        _submissions.where((s) => s.status == 'submitted').length;
    final approvedCount =
        _submissions.where((s) => s.status == 'approved').length;
    final revisionCount =
        _submissions.where((s) => s.status == 'revision_requested').length;
    final filtered = _filteredSubmissions;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Advising Approval Queue'),
      ),
      body: SafeArea(
        child: _isClosedCurriculum
            ? UcEmptyState(
                icon: Icons.lock_outline,
                title: 'Closed Credit Curriculum Active',
                subtitle:
                    'Your department currently follows a fixed semester curriculum. Course advising approvals apply only to Open or Hybrid credit programs.',
                actionLabel: 'Refresh Status',
                onAction: _loadData,
              )
            : RefreshIndicator(
                color: colors.brand,
                onRefresh: _loadData,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.md,
                          AppSpacing.lg,
                          AppSpacing.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final isTwoCol = constraints.maxWidth >= 300;
                                final cardWidth = isTwoCol
                                    ? (constraints.maxWidth - AppSpacing.sm) / 2
                                    : constraints.maxWidth;
                                return Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.sm,
                                  children: [
                                    SizedBox(
                                      width: cardWidth,
                                      child: _AdvisingKpiCard(
                                        label: 'Pending Advisor Review',
                                        value: '$pendingCount',
                                        accent: colors.warning,
                                      ),
                                    ),
                                    SizedBox(
                                      width: cardWidth,
                                      child: _AdvisingKpiCard(
                                        label: 'Approved & Enrolled',
                                        value: '$approvedCount',
                                        accent: colors.success,
                                      ),
                                    ),
                                    SizedBox(
                                      width: cardWidth,
                                      child: _AdvisingKpiCard(
                                        label: 'Returned for Revision',
                                        value: '$revisionCount',
                                        accent: colors.danger,
                                      ),
                                    ),
                                    SizedBox(
                                      width: cardWidth,
                                      child: _AdvisingKpiCard(
                                        label: 'Total Advisee Plans',
                                        value: '${_submissions.length}',
                                        accent: colors.fg,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            UcSearchInput(
                              controller: _searchCtrl,
                              hintText: 'Search student name, ID, or course...',
                              onChanged: (_) => setState(() {}),
                              onClear: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            ),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: UcChipBar(
                          chips: _tabs,
                          selectedIndex: _tabIdx,
                          onSelected: (i) => setState(() => _tabIdx = i),
                        ),
                      ),
                    ),
                    if (_loading && _submissions.isEmpty)
                      const UcSliverLoadingIndicator()
                    else if (_error != null && _submissions.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: UcEmptyState(
                          icon: Icons.error_outline,
                          title: 'Could Not Load Advising Queue',
                          subtitle: _error!,
                          actionLabel: 'Retry',
                          onAction: _loadData,
                        ),
                      )
                    else if (filtered.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: UcEmptyState(
                          icon: Icons.playlist_add_check_outlined,
                          title: 'No Advisee Plans Found',
                          subtitle:
                              'No course advising submissions match the current filter.',
                          actionLabel: 'Show All',
                          onAction: () {
                            _searchCtrl.clear();
                            setState(() => _tabIdx = 0);
                          },
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          0,
                          AppSpacing.lg,
                          AppSpacing.xxl,
                        ),
                        sliver: SliverList.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (context, index) {
                            final sub = filtered[index];
                            final totalCredits =
                                _calculateSubmissionCredits(sub);
                            final isOverCap = totalCredits > sub.maxCredits;
                            final clashes =
                                AdvisingEngine.detectAdvisingClashes(
                              sub.items,
                              _offerings,
                            );
                            final hasMissingPrereqs = sub.items.any((item) {
                              final offering = _findOffering(item.courseCode);
                              return !_evaluatePrereq(sub, offering).prereqMet;
                            });
                            final isGpa5 =
                                (_activeProgram?['grading_scale'] ?? '')
                                            .toString() ==
                                        'gpa_5' ||
                                    sub.cgpa > 4.0;
                            final isBusy = _busyId == sub.id;
                            final canApprove = clashes.isEmpty &&
                                !isOverCap &&
                                !hasMissingPrereqs &&
                                !isBusy;

                            return UcCard(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              sub.studentName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTypography.cardTitle(
                                                context,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              sub.studentId,
                                              style: AppTypography.monospace(
                                                context,
                                                fontSize: 12,
                                                color: colors.fgMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      UcBadge(
                                        label: _statusLabel(sub.status),
                                        variant: _statusVariant(sub.status),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${sub.departmentCode} • ${sub.semesterName} • ${isGpa5 ? 'GPA' : 'CGPA'} ${sub.cgpa.toStringAsFixed(2)} (Max ${sub.maxCredits.toStringAsFixed(1)} Cr)',
                                    style: AppTypography.metadata(context),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      UcBadge(
                                        label:
                                            '${totalCredits.toStringAsFixed(1)} / ${sub.maxCredits.toStringAsFixed(1)} Cr',
                                        variant: isOverCap
                                            ? UcBadgeVariant.danger
                                            : UcBadgeVariant.brand,
                                      ),
                                      UcBadge(
                                        label: clashes.isEmpty
                                            ? 'No Clashes'
                                            : '${clashes.length} Clash',
                                        variant: clashes.isEmpty
                                            ? UcBadgeVariant.success
                                            : UcBadgeVariant.danger,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  ...sub.items.map((item) {
                                    final offering =
                                        _findOffering(item.courseCode);
                                    final sec = offering?.sections
                                        .where((s) => s.id == item.sectionId)
                                        .firstOrNull;
                                    final prereqEval = _evaluatePrereq(
                                      sub,
                                      offering,
                                    );
                                    return Container(
                                      margin: const EdgeInsets.only(
                                        bottom: AppSpacing.xs,
                                      ),
                                      padding: const EdgeInsets.all(
                                        AppSpacing.sm,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surface2,
                                        borderRadius: AppRadius.roundedSm,
                                        border: Border.all(color: colors.line),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                item.courseCode,
                                                style: AppTypography.monospace(
                                                  context,
                                                  fontSize: 12,
                                                  color: colors.brand,
                                                ),
                                              ),
                                              UcBadge(
                                                label:
                                                    (offering?.isLocked ?? false)
                                                        ? 'Locked'
                                                        : 'Open',
                                                variant:
                                                    (offering?.isLocked ?? false)
                                                        ? UcBadgeVariant.neutral
                                                        : UcBadgeVariant.brand,
                                              ),
                                              UcBadge(
                                                label:
                                                    '${(offering?.credits ?? 3.0).toStringAsFixed(1)} Cr',
                                                variant: UcBadgeVariant.neutral,
                                              ),
                                              UcBadge(
                                                label: prereqEval.prereqMet
                                                    ? 'Prereq Met'
                                                    : 'Missing Prereq',
                                                variant: prereqEval.prereqMet
                                                    ? UcBadgeVariant.success
                                                    : UcBadgeVariant.danger,
                                              ),
                                            ],
                                          ),
                                          if (offering != null) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              offering.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: colors.fg,
                                              ),
                                            ),
                                          ],
                                          if (sec != null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              '${sec.sectionName} • ${sec.days.join(', ')} • ${sec.timeSlot}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTypography.metadata(
                                                context,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  }),
                                  if (sub.advisorNote != null &&
                                      sub.advisorNote!.trim().isNotEmpty) ...[
                                    const SizedBox(height: AppSpacing.sm),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(
                                        AppSpacing.sm,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.brandSoft,
                                        borderRadius: AppRadius.roundedSm,
                                      ),
                                      child: Text(
                                        'Advisor Note: ${sub.advisorNote}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.brand,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (sub.status != 'approved') ...[
                                    const SizedBox(height: AppSpacing.md),
                                    Wrap(
                                      spacing: AppSpacing.sm,
                                      runSpacing: AppSpacing.sm,
                                      children: [
                                        UcButton(
                                          label: 'Return for Revision',
                                          variant: UcButtonVariant.dangerTonal,
                                          height: 44,
                                          onPressed: isBusy
                                              ? null
                                              : () => _openRevisionSheet(sub),
                                        ),
                                        UcButton(
                                          label: 'Approve & Enroll',
                                          height: 44,
                                          isLoading: isBusy,
                                          onPressed: canApprove
                                              ? () => _approveSubmission(
                                                    sub,
                                                    totalCredits,
                                                  )
                                              : null,
                                        ),
                                      ],
                                    ),
                                  ],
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
  }

  PrerequisiteEvaluation _evaluatePrereq(
    AdvisingSubmission sub,
    AdvisingCourse? offering,
  ) {
    if (offering == null || offering.prerequisites.isEmpty) {
      return const PrerequisiteEvaluation(
        prerequisites: [],
        prereqMet: true,
        missingPrerequisites: [],
      );
    }
    if (!SupabaseService.instance.isLiveMode) {
      return PrerequisiteEvaluation(
        prerequisites: offering.prerequisites,
        prereqMet: offering.prereqMet,
        missingPrerequisites: offering.missingPrerequisites,
        prereqGrade: offering.prereqGrade,
      );
    }
    final grades = _gradesByStudentId[sub.studentId] ?? const [];
    final publishedGrades =
        TeacherAdvisingScreen.filterPublishedGradesForPrereqs(
      grades,
      examTerms: _examTerms,
    );
    return AdvisingEngine.evaluatePrerequisites(
      offering.prerequisites,
      publishedGrades,
    );
  }

  static String _statusLabel(String status) {
    switch (status) {
      case 'approved':
        return 'Approved';
      case 'revision_requested':
        return 'Revision';
      case 'submitted':
      default:
        return 'Pending';
    }
  }

  static UcBadgeVariant _statusVariant(String status) {
    switch (status) {
      case 'approved':
        return UcBadgeVariant.success;
      case 'revision_requested':
        return UcBadgeVariant.danger;
      case 'submitted':
      default:
        return UcBadgeVariant.warning;
    }
  }
}

class _AdvisingKpiCard extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _AdvisingKpiCard({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.metadata(context),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: AppTypography.metric(
              context,
              fontSize: 20,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _RevisionRequestSheet extends StatefulWidget {
  final AdvisingSubmission submission;
  final Future<void> Function(String noteText) onSendRevision;

  const _RevisionRequestSheet({
    required this.submission,
    required this.onSendRevision,
  });

  @override
  State<_RevisionRequestSheet> createState() => _RevisionRequestSheetState();
}

class _RevisionRequestSheetState extends State<_RevisionRequestSheet> {
  late final TextEditingController _noteCtrl;
  String _noteText = '';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _noteText = (widget.submission.advisorNote ?? '').trim();
    _noteCtrl = TextEditingController(
      text: widget.submission.advisorNote ?? '',
    );
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final sub = widget.submission;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Return for Revision',
                style: AppTypography.screenTitle(context),
              ),
              const SizedBox(height: 4),
              Text(
                '${sub.studentName} (${sub.studentId}) • ${sub.semesterName}',
                style: AppTypography.metadata(context),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _noteCtrl,
                maxLines: 3,
                onChanged: (val) => setState(() => _noteText = val.trim()),
                decoration: InputDecoration(
                  labelText: 'Advisor Revision Note (Required)',
                  hintText:
                      'Specify which section clash or credit adjustment is required...',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.roundedMd,
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    UcButton(
                      label: 'Send Revision Request',
                      height: 44,
                      variant: UcButtonVariant.danger,
                      isLoading: _busy,
                      onPressed: _noteText.isEmpty || _busy
                          ? null
                          : () async {
                              setState(() {
                                _busy = true;
                                _error = null;
                              });
                              try {
                                await widget.onSendRevision(_noteText);
                                if (context.mounted) Navigator.pop(context);
                              } catch (e) {
                                if (mounted) {
                                  setState(() => _error = e.toString());
                                }
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
