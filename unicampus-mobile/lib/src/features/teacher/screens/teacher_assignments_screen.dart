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
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../student/utils/external_link_helper.dart';

class TeacherAssignmentsScreen extends StatefulWidget {
  final UserProfile? userOverride;

  const TeacherAssignmentsScreen({super.key, this.userOverride});

  static List<Map<String, String>> buildCourseOptions(
    List<Map<String, dynamic>> subjects,
  ) {
    final seenCodes = <String>{};
    final options = <Map<String, String>>[];
    for (final s in subjects) {
      final code = (s['code'] ?? '').toString().trim();
      if (code.isEmpty || !seenCodes.add(code)) continue;
      options.add(<String, String>{
        'code': code,
        'title': (s['title'] ?? s['name'] ?? 'Course').toString().trim(),
      });
    }
    return options;
  }

  @visibleForTesting
  static List<AssignmentSubmission> filterSubmissionsByAssignments(
    List<Map<String, dynamic>> rows,
    Set<String> assignmentIds,
  ) {
    if (assignmentIds.isEmpty) return const [];
    return rows
        .map(AssignmentSubmission.fromSupabase)
        .where((s) => assignmentIds.contains(s.assignmentId))
        .toList();
  }

  @visibleForTesting
  static bool canDeleteAssignment({
    required Map<String, dynamic> assignmentRow,
    required UserProfile user,
    bool isLiveMode = true,
  }) {
    if (!isLiveMode) return true;
    final rowDept = (assignmentRow['department_id'] ?? '').toString().trim();
    final userDept = (user.departmentId ?? '').trim();
    if (rowDept.isNotEmpty && userDept.isNotEmpty && rowDept != userDept) {
      return false;
    }
    final rowInstId = (assignmentRow['instructor_id'] ?? '').toString().trim();
    final userId = user.id.trim();
    if (rowInstId.isNotEmpty) {
      return userId.isNotEmpty && rowInstId == userId;
    }
    final rowInstName =
        (assignmentRow['instructor_name'] ?? '').toString().trim().toLowerCase();
    final userName = user.name.trim().toLowerCase();
    if (rowInstName.isNotEmpty && userName.isNotEmpty) {
      return rowInstName == userName;
    }
    return false;
  }

  @override
  State<TeacherAssignmentsScreen> createState() =>
      _TeacherAssignmentsScreenState();
}

class _TeacherAssignmentsScreenState extends State<TeacherAssignmentsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _filterIdx = 0;
  static const List<String> _filters = ['All', 'Needs Grading', 'Graded'];

  bool _loading = false;
  String? _error;

  List<CourseAssignment> _assignments = const [];
  List<AssignmentSubmission> _submissions = const [];
  Map<String, Map<String, dynamic>> _assignmentMetaById = const {};
  List<Map<String, String>> _courseOptions = const [];
  final Set<String> _expandedAssignmentIds = <String>{};

  StreamSubscription<List<Map<String, dynamic>>>? _asgStream;
  StreamSubscription<List<Map<String, dynamic>>>? _subStream;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  static const List<Map<String, String>> _demoCourseOptions = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant TeacherAssignmentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride) {
      _loadData();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _asgStream?.cancel();
    _subStream?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      setState(() {
        _assignments = List<CourseAssignment>.from(MockData.assignments);
        _submissions = List<AssignmentSubmission>.from(
          MockData.facultyAssignmentSubmissions,
        );
        _courseOptions = List<Map<String, String>>.from(_demoCourseOptions);
        _expandedAssignmentIds
          ..clear()
          ..addAll(_assignments.map((a) => a.id));
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final deptId = _user.departmentId;
      if (!SupabaseService.isValidUuid(deptId)) {
        setState(() {
          _assignments = const [];
          _submissions = const [];
          _assignmentMetaById = const {};
          _courseOptions = const [];
        });
        return;
      }
      var subjects = await supabase.fetchSubjects(departmentId: deptId);
      final results = await Future.wait([
        supabase.fetchAssignments(departmentId: deptId),
        supabase.fetchAssignmentSubmissions(),
      ]);
      if (!mounted) return;

      final options = TeacherAssignmentsScreen.buildCourseOptions(subjects);

      final loadedAsg = results[0].map(CourseAssignment.fromSupabase).toList();
      final metaById = <String, Map<String, dynamic>>{
        for (final row in results[0])
          if ((row['id'] ?? '').toString().isNotEmpty)
            row['id'].toString(): row,
      };
      final assignmentIds = loadedAsg.map((a) => a.id).toSet();
      final loadedSubs =
          TeacherAssignmentsScreen.filterSubmissionsByAssignments(
        results[1],
        assignmentIds,
      );

      setState(() {
        _assignments = loadedAsg;
        _submissions = loadedSubs;
        _assignmentMetaById = metaById;
        _courseOptions = options;
        if (_expandedAssignmentIds.isEmpty && loadedAsg.isNotEmpty) {
          _expandedAssignmentIds.add(loadedAsg.first.id);
        }
      });

      _asgStream?.cancel();
      _asgStream = supabase.streamAssignments(departmentId: deptId).listen(
        (rows) {
          if (!mounted) return;
          final nextAsg = rows.map(CourseAssignment.fromSupabase).toList();
          final nextIds = nextAsg.map((a) => a.id).toSet();
          final nextMeta = <String, Map<String, dynamic>>{
            for (final row in rows)
              if ((row['id'] ?? '').toString().isNotEmpty)
                row['id'].toString(): row,
          };
          setState(() {
            _assignments = nextAsg;
            _assignmentMetaById = nextMeta;
            _submissions = _submissions
                .where((s) => nextIds.contains(s.assignmentId))
                .toList();
          });
        },
        onError: (_) {},
      );

      _subStream?.cancel();
      _subStream = supabase.streamAssignmentSubmissions().listen(
        (rows) {
          if (!mounted) return;
          final activeIds = _assignments.map((a) => a.id).toSet();
          setState(() {
            _submissions =
                TeacherAssignmentsScreen.filterSubmissionsByAssignments(
              rows,
              activeIds,
            );
          });
        },
        onError: (_) {},
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  List<AssignmentSubmission> _submissionsFor(String assignmentId) {
    return _submissions
        .where((s) => s.assignmentId == assignmentId)
        .toList();
  }

  List<CourseAssignment> get _filteredAssignments {
    final query = _searchCtrl.text.trim().toLowerCase();
    return _assignments.where((a) {
      final subs = _submissionsFor(a.id);
      if (_filterIdx == 1) {
        final hasUngraded = subs.any((s) => s.status != 'Graded');
        if (!hasUngraded) return false;
      } else if (_filterIdx == 2) {
        final hasGraded = subs.any((s) => s.status == 'Graded');
        if (!hasGraded) return false;
      }

      if (query.isEmpty) return true;
      final matchesAssignment = a.title.toLowerCase().contains(query) ||
          a.courseCode.toLowerCase().contains(query) ||
          a.courseTitle.toLowerCase().contains(query) ||
          a.type.toLowerCase().contains(query);
      final matchesSub = subs.any(
        (s) =>
            s.studentName.toLowerCase().contains(query) ||
            s.studentId.toLowerCase().contains(query),
      );
      return matchesAssignment || matchesSub;
    }).toList();
  }

  bool _canDelete(CourseAssignment assignment) {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) return true;
    final row = _assignmentMetaById[assignment.id] ??
        <String, dynamic>{
          'instructor_name': assignment.instructorName,
        };
    final effectiveUser = _user.copyWith(
      id: supabase.currentUser?.id ?? _user.id,
    );
    return TeacherAssignmentsScreen.canDeleteAssignment(
      assignmentRow: row,
      user: effectiveUser,
      isLiveMode: true,
    );
  }

  Future<void> _deleteAssignment(CourseAssignment assignment) async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && !_canDelete(assignment)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only the owning instructor can delete this assignment.'),
          ),
        );
      }
      return;
    }
    if (!supabase.isLiveMode) {
      setState(() {
        _assignments =
            _assignments.where((a) => a.id != assignment.id).toList();
        _submissions = _submissions
            .where((s) => s.assignmentId != assignment.id)
            .toList();
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "${assignment.title}".')),
        );
      }
      return;
    }

    try {
      await supabase.deleteAssignment(assignment.id);
      if (!mounted) return;
      setState(() {
        _assignments =
            _assignments.where((a) => a.id != assignment.id).toList();
        _submissions = _submissions
            .where((s) => s.assignmentId != assignment.id)
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "${assignment.title}".')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete assignment: $e')),
      );
    }
  }

  Future<void> _openSubmissionLink(AssignmentSubmission sub) async {
    final raw = (sub.fileUrl != null && sub.fileUrl!.trim().isNotEmpty)
        ? sub.fileUrl!
        : (sub.submissionLink ?? '');
    if (raw.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No file or repository link attached.')),
      );
      return;
    }

    try {
      final resolved =
          await SupabaseService.instance.resolveAssignmentStorageUrl(raw);
      final link = resolved ?? raw;
      if (!mounted) return;
      await openExternalUrlOrCopy(
        context,
        rawUrl: link,
        label: '${sub.studentName} (${sub.fileName})',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not resolve file link: $e')),
      );
    }
  }

  void _openCreateAssignmentSheet() {
    if (_courseOptions.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'No courses configured for your department. Ask an administrator to add subjects before creating assignments.',
            ),
          ),
        );
      return;
    }
    final options = _courseOptions;

    pushFormScreen<void>(
      context,
      title: 'Create Assignment',
      builder: (ctx) {
        return _CreateAssignmentSheet(
          courseOptions: options,
          onPublish: ({
            required String courseCode,
            required String courseTitle,
            required String type,
            required String title,
            required String description,
            required String dueDate,
            required double maxMarks,
          }) async {
            final supabase = SupabaseService.instance;
            if (!supabase.isLiveMode) {
              final created = CourseAssignment(
                id: 'asg-${DateTime.now().millisecondsSinceEpoch}',
                courseCode: courseCode,
                courseTitle: courseTitle,
                title: title,
                description: description,
                type: type,
                dueDate: dueDate,
                maxMarks: maxMarks,
                instructorName: _user.name,
                createdAt: DateTime.now().toUtc().toIso8601String(),
              );
              if (mounted) {
                setState(() {
                  _assignments = [created, ..._assignments];
                  _expandedAssignmentIds.add(created.id);
                });
              }
            } else {
              final uid = supabase.currentUser?.id ?? _user.id;
              final row = await supabase.createAssignment({
                'department_id': _user.departmentId,
                'course_code': courseCode,
                'course_title': courseTitle,
                'title': title,
                'description': description,
                'type': type,
                'due_date': dueDate,
                'max_marks': maxMarks,
                'instructor_id': uid,
                'instructor_name': _user.name,
              });
              final created = CourseAssignment.fromSupabase(row);
              if (mounted) {
                setState(() {
                  _assignments = [created, ..._assignments];
                  _expandedAssignmentIds.add(created.id);
                });
              }
            }
            if (mounted) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text('Published "$title" ($courseCode).'),
                  ),
                );
            }
          },
        );
      },
    );
  }

  void _openGradeSheet(
    CourseAssignment assignment,
    AssignmentSubmission submission,
  ) {
    pushFormScreen<void>(
      context,
      title: 'Submission Grading',
      builder: (ctx) {
        return _GradeSubmissionSheet(
          assignment: assignment,
          submission: submission,
          onCopyLink: () => _openSubmissionLink(submission),
          onSaveGrade: (marks, feedback) async {
            final supabase = SupabaseService.instance;
            if (!supabase.isLiveMode) {
              if (mounted) {
                setState(() {
                  _submissions = _submissions.map((s) {
                    if (s.id != submission.id) return s;
                    return AssignmentSubmission(
                      id: s.id,
                      assignmentId: s.assignmentId,
                      studentProfileId: s.studentProfileId,
                      studentId: s.studentId,
                      studentName: s.studentName,
                      fileName: s.fileName,
                      fileUrl: s.fileUrl,
                      submissionLink: s.submissionLink,
                      notes: s.notes,
                      submittedAt: s.submittedAt,
                      status: 'Graded',
                      marks: marks,
                      feedback: feedback,
                      gradedAt: DateTime.now().toUtc().toIso8601String(),
                    );
                  }).toList();
                });
              }
            } else {
              final updatedRow = await supabase.gradeAssignmentSubmission(
                submissionId: submission.id,
                marks: marks,
                feedback: feedback,
              );
              final updated = AssignmentSubmission.fromSupabase(updatedRow);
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
                      'Graded ${submission.studentName} ($marks/${assignment.maxMarks.toStringAsFixed(0)}).',
                    ),
                  ),
                );
            }
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final filtered = _filteredAssignments;
    final pendingCount =
        _submissions.where((s) => s.status != 'Graded').length;
    final isLive = SupabaseService.instance.isLiveMode;
    final canCreate = !isLive || _courseOptions.isNotEmpty;
    final isLiveNoCourses =
        isLive && !_loading && _error == null && _courseOptions.isEmpty;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Assignments & Grader'),
        actions: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Refresh Assignments',
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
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
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _KpiPill(
                            label: 'Tasks',
                            value: '${_assignments.length}',
                            colors: colors,
                          ),
                          _KpiPill(
                            label: 'Submissions',
                            value: '${_submissions.length}',
                            colors: colors,
                          ),
                          _KpiPill(
                            label: 'Needs Grading',
                            value: '$pendingCount',
                            colors: colors,
                            highlight: pendingCount > 0,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      SizedBox(
                        width: double.infinity,
                        child: UcButton(
                          label: 'New Assignment',
                          icon: const Icon(Icons.add, size: 18),
                          height: 44,
                          onPressed:
                              canCreate ? _openCreateAssignmentSheet : null,
                        ),
                      ),
                      if (isLiveNoCourses) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'No department subjects configured yet. Assignment creation is disabled until subjects are added.',
                          style: AppTypography.metadata(context),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      UcSearchInput(
                        controller: _searchCtrl,
                        hintText: 'Search course, title, or student...',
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
                    chips: _filters,
                    selectedIndex: _filterIdx,
                    onSelected: (i) => setState(() => _filterIdx = i),
                  ),
                ),
              ),
              if (_loading && _assignments.isEmpty)
                const UcSliverLoadingIndicator()
              else if (_error != null && _assignments.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: UcEmptyState(
                    icon: Icons.error_outline,
                    title: 'Could Not Load Assignments',
                    subtitle: _error!,
                    actionLabel: 'Retry',
                    onAction: _loadData,
                  ),
                )
              else if (filtered.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: UcEmptyState(
                    icon: Icons.assignment_outlined,
                    title: isLiveNoCourses
                        ? 'No Courses Configured'
                        : 'No Matching Assignments',
                    subtitle: isLiveNoCourses
                        ? 'No subjects were found for your department in Live Mode. Ask an administrator to configure courses before publishing assignments.'
                        : 'Create a new assignment or adjust your search and grading filters.',
                    actionLabel: isLiveNoCourses ? 'Refresh' : null,
                    onAction: isLiveNoCourses ? _loadData : null,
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
                      final asg = filtered[index];
                      final subs = _submissionsFor(asg.id);
                      final isExpanded =
                          _expandedAssignmentIds.contains(asg.id);
                      final ungraded =
                          subs.where((s) => s.status != 'Graded').length;

                      return UcCard(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      UcBadge(
                                        label: asg.courseCode,
                                        variant: UcBadgeVariant.brand,
                                      ),
                                      UcBadge(
                                        label: asg.type,
                                        variant: UcBadgeVariant.neutral,
                                      ),
                                      if (ungraded > 0)
                                        UcBadge(
                                          label: '$ungraded Needs Grading',
                                          variant: UcBadgeVariant.warning,
                                        ),
                                    ],
                                  ),
                                ),
                                if (_canDelete(asg))
                                  IconButton(
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    tooltip: 'Delete Assignment',
                                    icon: Icon(
                                      Icons.delete_outline,
                                      color: colors.danger,
                                    ),
                                    onPressed: () => _deleteAssignment(asg),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              asg.title,
                              style: AppTypography.cardTitle(context),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              asg.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.metadata(context),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Due: ${asg.dueDate}',
                                  style: AppTypography.monospace(
                                    context,
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                                Text(
                                  'Max: ${asg.maxMarks.toStringAsFixed(0)} pts',
                                  style: AppTypography.metadata(context),
                                ),
                                UcButton(
                                  label: 'Submissions (${subs.length})',
                                  variant: UcButtonVariant.outline,
                                  height: 44,
                                  icon: Icon(
                                    isExpanded
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      if (isExpanded) {
                                        _expandedAssignmentIds.remove(asg.id);
                                      } else {
                                        _expandedAssignmentIds.add(asg.id);
                                      }
                                    });
                                  },
                                ),
                              ],
                            ),
                            if (isExpanded) ...[
                              const SizedBox(height: AppSpacing.md),
                              const Divider(),
                              const SizedBox(height: AppSpacing.sm),
                              if (subs.isEmpty)
                                Text(
                                  'No student submissions uploaded yet.',
                                  style: AppTypography.metadata(context),
                                )
                              else
                                ...subs.map((sub) {
                                  final isGraded = sub.status == 'Graded';
                                  return Container(
                                    margin: const EdgeInsets.only(
                                      bottom: AppSpacing.sm,
                                    ),
                                    padding:
                                        const EdgeInsets.all(AppSpacing.md),
                                    decoration: BoxDecoration(
                                      color: colors.surface2,
                                      borderRadius: AppRadius.roundedMd,
                                      border: Border.all(color: colors.line),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    sub.studentName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: colors.fg,
                                                    ),
                                                  ),
                                                  Text(
                                                    sub.studentId,
                                                    style:
                                                        AppTypography.monospace(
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
                                              label: isGraded
                                                  ? '${sub.marks?.toStringAsFixed(0) ?? 0}/${asg.maxMarks.toStringAsFixed(0)}'
                                                  : 'Needs Grading',
                                              variant: isGraded
                                                  ? UcBadgeVariant.success
                                                  : UcBadgeVariant.warning,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          sub.fileName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: colors.brand,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (sub.feedback != null &&
                                            sub.feedback!.trim().isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            'Feedback: ${sub.feedback}',
                                            style: AppTypography.metadata(
                                              context,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: AppSpacing.sm),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: [
                                            if ((sub.fileUrl ?? '')
                                                    .trim()
                                                    .isNotEmpty ||
                                                (sub.submissionLink ?? '')
                                                    .trim()
                                                    .isNotEmpty)
                                              UcButton(
                                                label: 'Copy Link',
                                                variant:
                                                    UcButtonVariant.outline,
                                                height: 44,
                                                icon: const Icon(
                                                  Icons.link,
                                                  size: 16,
                                                ),
                                                onPressed: () =>
                                                    _openSubmissionLink(sub),
                                              ),
                                            UcButton(
                                              label: isGraded
                                                  ? 'Edit Grade'
                                                  : 'Grade',
                                              height: 44,
                                              variant: isGraded
                                                  ? UcButtonVariant.secondary
                                                  : UcButtonVariant.primary,
                                              onPressed: () =>
                                                  _openGradeSheet(asg, sub),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                }),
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
}

class _KpiPill extends StatelessWidget {
  final String label;
  final String value;
  final AppColors colors;
  final bool highlight;

  const _KpiPill({
    required this.label,
    required this.value,
    required this.colors,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: highlight ? colors.warningSoft : colors.surface,
        borderRadius: AppRadius.roundedMd,
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: highlight ? colors.warning : colors.fgMuted,
            ),
          ),
          Text(
            value,
            style: AppTypography.metric(
              context,
              fontSize: 18,
              color: highlight ? colors.warning : colors.fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateAssignmentSheet extends StatefulWidget {
  final List<Map<String, String>> courseOptions;
  final Future<void> Function({
    required String courseCode,
    required String courseTitle,
    required String type,
    required String title,
    required String description,
    required String dueDate,
    required double maxMarks,
  }) onPublish;

  const _CreateAssignmentSheet({
    required this.courseOptions,
    required this.onPublish,
  });

  @override
  State<_CreateAssignmentSheet> createState() => _CreateAssignmentSheetState();
}

class _CreateAssignmentSheetState extends State<_CreateAssignmentSheet> {
  late String _selectedCode;
  String _selectedType = 'Assignment';
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  late final TextEditingController _dueDateCtrl;
  final TextEditingController _maxMarksCtrl = TextEditingController(text: '20');
  String? _formError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedCode = widget.courseOptions.isNotEmpty
        ? (widget.courseOptions.first['code'] ?? '')
        : '';
    final defaultDue = DateTime.now()
        .add(const Duration(days: 7))
        .toIso8601String()
        .split('T')
        .first;
    _dueDateCtrl = TextEditingController(text: defaultDue);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _dueDateCtrl.dispose();
    _maxMarksCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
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
                'New Assignment / Assessment',
                style: AppTypography.screenTitle(context),
              ),
              const SizedBox(height: 4),
              Text(
                'Publish an assignment, lab report, or project milestone to enrolled students.',
                style: AppTypography.metadata(context),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _selectedCode,
                decoration: InputDecoration(
                  labelText: 'Course',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.roundedMd,
                  ),
                ),
                items: widget.courseOptions
                    .map(
                      (opt) => DropdownMenuItem<String>(
                        value: opt['code'],
                        child: Text(
                          '${opt['code']} — ${opt['title']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCode = val);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: SupabaseService.allowedAssignmentTypes
                    .map(
                      (t) => ChoiceChip(
                        label: Text(t),
                        selected: _selectedType == t,
                        selectedColor: colors.brandSoft,
                        onSelected: (selected) {
                          if (selected) setState(() => _selectedType = t);
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _titleCtrl,
                decoration: InputDecoration(
                  labelText: 'Assignment Title',
                  hintText: 'e.g. Lab 06: Consensus State Machine',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.roundedMd,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Instructions',
                  hintText:
                      'Complete and upload your solution before the deadline.',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.roundedMd,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _dueDateCtrl,
                      decoration: InputDecoration(
                        labelText: 'Due Date (YYYY-MM-DD)',
                        filled: true,
                        fillColor: colors.surface2,
                        border: OutlineInputBorder(
                          borderRadius: AppRadius.roundedMd,
                        ),
                        suffixIcon: IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          tooltip: 'Pick Date',
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                          ),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: DateTime.now().add(
                                const Duration(days: 7),
                              ),
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2030),
                            );
                            if (picked != null) {
                              _dueDateCtrl.text =
                                  picked.toIso8601String().split('T').first;
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  SizedBox(
                    width: 112,
                    child: TextField(
                      controller: _maxMarksCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Max Marks',
                        filled: true,
                        fillColor: colors.surface2,
                        border: OutlineInputBorder(
                          borderRadius: AppRadius.roundedMd,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_formError != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _formError!,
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
                      label: 'Publish Assignment',
                      height: 44,
                      isLoading: _saving,
                      onPressed: () async {
                        final title = _titleCtrl.text.trim();
                        final due = _dueDateCtrl.text.trim();
                        final maxMarks = double.tryParse(
                          _maxMarksCtrl.text.trim(),
                        );
                        if (title.isEmpty) {
                          setState(() => _formError = 'Please enter a title.');
                          return;
                        }
                        if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(due)) {
                          setState(
                            () => _formError = 'Due date must be YYYY-MM-DD.',
                          );
                          return;
                        }
                        if (maxMarks == null ||
                            !maxMarks.isFinite ||
                            maxMarks <= 0 ||
                            maxMarks > 100) {
                          setState(
                            () => _formError =
                                'Max marks must be between 1 and 100.',
                          );
                          return;
                        }
                        final courseTitle = widget.courseOptions
                                .where((o) => o['code'] == _selectedCode)
                                .firstOrNull?['title'] ??
                            _selectedCode;
                        final desc = _descCtrl.text.trim().isEmpty
                            ? 'Complete and upload your solution before the deadline.'
                            : _descCtrl.text.trim();

                        setState(() {
                          _formError = null;
                          _saving = true;
                        });
                        try {
                          await widget.onPublish(
                            courseCode: _selectedCode,
                            courseTitle: courseTitle,
                            type: _selectedType,
                            title: title,
                            description: desc,
                            dueDate: due,
                            maxMarks: maxMarks,
                          );
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          if (mounted) setState(() => _formError = e.toString());
                        } finally {
                          if (mounted) setState(() => _saving = false);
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

class _GradeSubmissionSheet extends StatefulWidget {
  final CourseAssignment assignment;
  final AssignmentSubmission submission;
  final VoidCallback onCopyLink;
  final Future<void> Function(double marks, String feedback) onSaveGrade;

  const _GradeSubmissionSheet({
    required this.assignment,
    required this.submission,
    required this.onCopyLink,
    required this.onSaveGrade,
  });

  @override
  State<_GradeSubmissionSheet> createState() => _GradeSubmissionSheetState();
}

class _GradeSubmissionSheetState extends State<_GradeSubmissionSheet> {
  late final TextEditingController _marksCtrl;
  late final TextEditingController _feedbackCtrl;
  String? _gradeError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final marks = widget.submission.marks;
    _marksCtrl = TextEditingController(
      text: marks != null
          ? marks.toStringAsFixed(marks % 1 == 0 ? 0 : 1)
          : '',
    );
    _feedbackCtrl = TextEditingController(
      text: widget.submission.feedback ?? '',
    );
  }

  @override
  void dispose() {
    _marksCtrl.dispose();
    _feedbackCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final sub = widget.submission;
    final asg = widget.assignment;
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
                'Grade Submission',
                style: AppTypography.screenTitle(context),
              ),
              const SizedBox(height: 4),
              Text(
                '${sub.studentName} (${sub.studentId}) • ${asg.courseCode}',
                style: AppTypography.metadata(context),
              ),
              const SizedBox(height: AppSpacing.md),
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                backgroundColor: colors.surface2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sub.fileName,
                      style: AppTypography.cardTitle(context),
                    ),
                    if (sub.notes != null && sub.notes!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        sub.notes!,
                        style: AppTypography.metadata(context),
                      ),
                    ],
                    if ((sub.fileUrl ?? '').trim().isNotEmpty ||
                        (sub.submissionLink ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      UcButton(
                        label: 'Copy Resolved Submission Link',
                        variant: UcButtonVariant.outline,
                        width: double.infinity,
                        height: 44,
                        icon: const Icon(Icons.link, size: 16),
                        onPressed: widget.onCopyLink,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _marksCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText:
                      'Marks (0 – ${asg.maxMarks.toStringAsFixed(asg.maxMarks % 1 == 0 ? 0 : 1)})',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.roundedMd,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _feedbackCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Evaluation Feedback',
                  hintText: 'Evaluated.',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.roundedMd,
                  ),
                ),
              ),
              if (_gradeError != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _gradeError!,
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
                      label: 'Save Grade',
                      height: 44,
                      isLoading: _saving,
                      onPressed: () async {
                        final parsed = double.tryParse(_marksCtrl.text.trim());
                        if (parsed == null ||
                            !parsed.isFinite ||
                            parsed < 0 ||
                            parsed > asg.maxMarks) {
                          setState(
                            () => _gradeError =
                                'Enter marks between 0 and ${asg.maxMarks.toStringAsFixed(0)}.',
                          );
                          return;
                        }
                        final finalFeedback =
                            _feedbackCtrl.text.trim().isEmpty
                                ? 'Evaluated.'
                                : _feedbackCtrl.text.trim();
                        setState(() {
                          _gradeError = null;
                          _saving = true;
                        });
                        try {
                          await widget.onSaveGrade(parsed, finalFeedback);
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          if (mounted) {
                            setState(() => _gradeError = e.toString());
                          }
                        } finally {
                          if (mounted) setState(() => _saving = false);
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
