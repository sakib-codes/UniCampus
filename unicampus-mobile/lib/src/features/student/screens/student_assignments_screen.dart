import 'dart:async';
import '../../../widgets/common/uc_loading_indicator.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';
import '../utils/external_link_helper.dart';

class StudentAssignmentsScreen extends StatefulWidget {
  final UserProfile? userOverride;

  const StudentAssignmentsScreen({super.key, this.userOverride});

  @override
  State<StudentAssignmentsScreen> createState() =>
      _StudentAssignmentsScreenState();
}

class _StudentAssignmentsScreenState extends State<StudentAssignmentsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _filterIdx = 0;
  static const List<String> _filters = ['All', 'Pending', 'Submitted', 'Graded'];

  bool _loading = false;
  String? _error;
  List<CourseAssignment> _assignments = const [];
  Map<String, AssignmentSubmission> _submissionsByAsg = const {};
  StreamSubscription<List<Map<String, dynamic>>>? _subStream;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant StudentAssignmentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride) {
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
      final map = <String, AssignmentSubmission>{};
      for (final sub in MockData.assignmentSubmissions) {
        map[sub.assignmentId] = sub;
      }
      setState(() {
        _assignments = List<CourseAssignment>.from(MockData.assignments);
        _submissionsByAsg = map;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final uid = supabase.currentUser?.id ?? _user.id;
      if (!SupabaseService.isValidUuid(_user.departmentId)) {
        setState(() {
          _assignments = const [];
          _submissionsByAsg = const {};
        });
        return;
      }
      final results = await Future.wait([
        supabase.fetchAssignments(departmentId: _user.departmentId),
        supabase.fetchAssignmentSubmissions(studentProfileId: uid),
      ]);
      if (!mounted) return;

      final assignments =
          results[0].map(CourseAssignment.fromSupabase).toList();
      final subs = <String, AssignmentSubmission>{};
      for (final row in results[1]) {
        final sub = AssignmentSubmission.fromSupabase(row);
        if (sub.assignmentId.isNotEmpty) {
          subs[sub.assignmentId] = sub;
        }
      }

      setState(() {
        _assignments = assignments;
        _submissionsByAsg = subs;
      });

      await _subStream?.cancel();
      _subStream = supabase
          .streamAssignmentSubmissions(studentProfileId: uid)
          .listen((rows) {
        if (!mounted) return;
        final next = <String, AssignmentSubmission>{};
        for (final row in rows) {
          final sub = AssignmentSubmission.fromSupabase(row);
          if (sub.assignmentId.isNotEmpty) {
            next[sub.assignmentId] = sub;
          }
        }
        setState(() => _submissionsByAsg = next);
      }, onError: (_) {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Unable to load assignments: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String _statusFor(CourseAssignment asg) {
    final sub = _submissionsByAsg[asg.id];
    if (sub == null) return 'Pending';
    return sub.status;
  }

  Future<void> _openSubmissionSheet(CourseAssignment asg) async {
    final existing = _submissionsByAsg[asg.id];
    final result = await pushFormScreen<AssignmentSubmission>(
      context,
      title: 'Assignment Submission',
      builder: (_) => _SubmitAssignmentSheet(
        assignment: asg,
        user: _user,
        existing: existing,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      final next = Map<String, AssignmentSubmission>.from(_submissionsByAsg);
      next[asg.id] = result;
      _submissionsByAsg = next;
    });
  }

  Future<void> _copySubmissionUrl(AssignmentSubmission sub) async {
    String? resolved;
    String? resolveError;
    try {
      resolved = await SupabaseService.instance.resolveAssignmentStorageUrl(
        sub.fileUrl ?? sub.submissionLink,
      );
    } catch (e) {
      resolveError = e.toString();
    }
    if (!mounted) return;
    final text = resolved ?? sub.submissionLink ?? sub.fileName;
    if (resolved == null && resolveError != null && sub.submissionLink == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not resolve submission link: $resolveError'),
        ),
      );
      return;
    }
    await openExternalUrlOrCopy(
      context,
      rawUrl: text,
      label: 'Submission link',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final selectedFilter = _filters[_filterIdx];
    final q = _searchCtrl.text.trim().toLowerCase();

    final filtered = _assignments.where((asg) {
      final st = _statusFor(asg);
      if (selectedFilter != 'All' && st != selectedFilter) return false;
      if (q.isNotEmpty &&
          !asg.courseCode.toLowerCase().contains(q) &&
          !asg.title.toLowerCase().contains(q) &&
          !asg.instructorName.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          title: Text(AppLocale.pick('Assignments & Labs', 'অ্যাসাইনমেন্ট ও ল্যাব')),
          actions: [
          IconButton(
            tooltip: 'Refresh assignments',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          ),
        ],
      ),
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
                          AppSpacing.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_error != null) ...[
                              UcCard(
                                backgroundColor: colors.dangerSoft,
                                borderColor: colors.danger,
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.danger,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            UcSearchInput(
                              controller: _searchCtrl,
                              hintText:
                                  'Search by course, title, or instructor...',
                              onChanged: (_) => setState(() {}),
                              onClear: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: UcChipBar(
                        chips: _filters,
                        selectedIndex: _filterIdx,
                        onSelected: (idx) {
                          AppHaptics.selection();
                          setState(() => _filterIdx = idx);
                        },
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: AppSpacing.md),
                    ),
                    if (filtered.isEmpty)
                      const SliverToBoxAdapter(
                        child: UcEmptyState(
                          icon: Icons.assignment_outlined,
                          title: 'No assignments in this view',
                          subtitle:
                              'Try switching status filters or check back after your instructor publishes new coursework.',
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                        ),
                        sliver: SliverList.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (context, idx) =>
                              _buildAssignmentCard(colors, filtered[idx]),
                        ),
                      ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: AppSpacing.xxl),
                    ),
                  ],
                ),
              ),
      ),
    ),
    );
  }

  Widget _buildAssignmentCard(AppColors colors, CourseAssignment asg) {
    final sub = _submissionsByAsg[asg.id];
    final isGraded = sub != null && sub.status == 'Graded';
    final isSubmitted = sub != null && !isGraded;

    final statusBadge = isGraded
        ? UcBadge(
            label:
                'GRADED: ${sub.marks?.toStringAsFixed(0) ?? '-'}/${asg.maxMarks.toStringAsFixed(0)}',
            variant: UcBadgeVariant.success,
          )
        : (isSubmitted
            ? const UcBadge(label: 'SUBMITTED', variant: UcBadgeVariant.brand)
            : UcBadge(
                label: 'DUE ${asg.dueDate}',
                variant: UcBadgeVariant.warning,
              ));

    return UcCard(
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
                  asg.courseCode,
                  style: AppTypography.monospace(
                    context,
                    fontSize: 12,
                    color: colors.brand,
                  ),
                ),
              ),
              UcBadge(label: asg.type),
              statusBadge,
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(asg.title, style: AppTypography.cardTitle(context)),
          const SizedBox(height: 4),
          Text(
            asg.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.metadata(context),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              Text(
                'Instructor: ${asg.instructorName}',
                style: AppTypography.metadata(context),
              ),
              Text(
                'Due: ${asg.dueDate} • Max: ${asg.maxMarks.toStringAsFixed(0)} pts',
                style: AppTypography.metadata(context),
              ),
            ],
          ),
          if (sub != null) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: AppRadius.roundedMd,
                border: Border.all(color: colors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.attach_file,
                        size: 16,
                        color: colors.brand,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          sub.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.fg,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy submission link',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: Icon(
                          Icons.copy_outlined,
                          size: 16,
                          color: colors.fgMuted,
                        ),
                        onPressed: () => _copySubmissionUrl(sub),
                      ),
                    ],
                  ),
                  if (sub.feedback != null && sub.feedback!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Feedback: ${sub.feedback}',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.success,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          UcButton(
            label: isGraded
                ? 'View Submission'
                : (isSubmitted ? 'Update Submission' : 'Submit Work'),
            height: 44,
            width: double.infinity,
            variant: isGraded
                ? UcButtonVariant.secondary
                : UcButtonVariant.primary,
            icon: Icon(
              isGraded
                  ? Icons.visibility_outlined
                  : Icons.cloud_upload_outlined,
              size: 18,
            ),
            onPressed: () => _openSubmissionSheet(asg),
          ),
        ],
      ),
    );
  }
}

class _SubmitAssignmentSheet extends StatefulWidget {
  final CourseAssignment assignment;
  final UserProfile user;
  final AssignmentSubmission? existing;

  const _SubmitAssignmentSheet({
    required this.assignment,
    required this.user,
    this.existing,
  });

  @override
  State<_SubmitAssignmentSheet> createState() => _SubmitAssignmentSheetState();
}

class _SubmitAssignmentSheetState extends State<_SubmitAssignmentSheet> {
  late final TextEditingController _linkCtrl;
  late final TextEditingController _notesCtrl;

  PlatformFile? _pickedFile;
  bool _isSubmitting = false;
  String? _sheetError;

  @override
  void initState() {
    super.initState();
    _linkCtrl = TextEditingController(text: widget.existing?.submissionLink ?? '');
    _notesCtrl = TextEditingController(text: widget.existing?.notes ?? '');
  }

  @override
  void dispose() {
    _linkCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final supabase = SupabaseService.instance;
    try {
      final file = await supabase.pickSingleFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'zip', 'docx', 'png', 'jpg', 'jpeg'],
        dialogTitle: 'Select Assignment File (Max 25 MB)',
      );
      if (!mounted || file == null) return;

      final bytes = await supabase.readPlatformFileBytes(file);
      if (!mounted) return;
      if (bytes != null && bytes.length > 26214400) {
        setState(() => _sheetError = 'File exceeds 25 MB upload limit.');
        return;
      }

      setState(() {
        _pickedFile = file;
        _sheetError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _sheetError = 'File selection error: $e');
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final fileName =
        _pickedFile?.name ?? widget.existing?.fileName ?? '';
    if (fileName.trim().isEmpty) {
      setState(
        () => _sheetError = 'Please attach a coursework file before submitting.',
      );
      return;
    }

    final isLive = SupabaseService.instance.isLiveMode;
    final link = _linkCtrl.text.trim();
    final notes = _notesCtrl.text.trim();

    if (!isLive) {
      final nowIso = DateTime.now().toIso8601String();
      final demoSub = AssignmentSubmission(
        id: widget.existing?.id ??
            'sub-demo-${DateTime.now().millisecondsSinceEpoch}',
        assignmentId: widget.assignment.id,
        studentProfileId: widget.user.id,
        studentId: widget.user.studentId ?? widget.user.campusId,
        studentName: widget.user.name,
        fileName: fileName,
        fileUrl: widget.existing?.fileUrl,
        submissionLink: link.isEmpty ? null : link,
        notes: notes.isEmpty ? null : notes,
        submittedAt: nowIso,
        status: 'Submitted',
      );
      AppHaptics.success();
      Navigator.pop(context, demoSub);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _sheetError = null;
    });

    try {
      final supabase = SupabaseService.instance;
      String? fileUrl = widget.existing?.fileUrl;
      if (_pickedFile != null) {
        fileUrl = await supabase.uploadAssignmentSubmissionFile(
          file: _pickedFile!,
          assignmentId: widget.assignment.id,
        );
      }
      final uid = supabase.currentUser?.id ?? widget.user.id;
      final saved = await supabase.upsertAssignmentSubmission({
        'assignment_id': widget.assignment.id,
        'student_profile_id': uid,
        'student_id': widget.user.studentId ?? widget.user.campusId,
        'student_name': widget.user.name,
        'file_name': fileName,
        if (fileUrl != null && fileUrl.isNotEmpty) 'file_url': fileUrl,
        if (link.isNotEmpty) 'submission_link': link,
        if (notes.isNotEmpty) 'notes': notes,
        'status': 'Submitted',
        'submitted_at': DateTime.now().toIso8601String(),
      });
      if (!mounted) return;
      AppHaptics.success();
      Navigator.pop(context, AssignmentSubmission.fromSupabase(saved));
    } catch (e) {
      if (!mounted) return;
      setState(() => _sheetError = 'Upload failed: $e');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isGraded = widget.existing?.status == 'Graded';
    final selectedName = _pickedFile?.name ?? widget.existing?.fileName;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppRadius.roundedSheet,
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            top: AppSpacing.md,
            bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    UcBadge(
                      label: widget.assignment.courseCode,
                      variant: UcBadgeVariant.brand,
                    ),
                    UcBadge(
                      label:
                          'Max ${widget.assignment.maxMarks.toStringAsFixed(0)} pts',
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  widget.assignment.title,
                  style: AppTypography.screenTitle(context),
                ),
                const SizedBox(height: 4),
                Text(
                  'Due ${widget.assignment.dueDate} • Allowed: PDF, ZIP, DOCX, PNG, JPG (<= 25 MB)',
                  style: AppTypography.metadata(context),
                ),
                const SizedBox(height: AppSpacing.md),
                if (_sheetError != null) ...[
                  UcCard(
                    backgroundColor: colors.dangerSoft,
                    borderColor: colors.danger,
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Text(
                      _sheetError!,
                      style: TextStyle(fontSize: 12, color: colors.danger),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                UcCard(
                  backgroundColor: colors.surface2,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Icon(
                        Icons.insert_drive_file_outlined,
                        color: colors.brand,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          selectedName ?? 'No file selected yet',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: selectedName != null
                                ? colors.fg
                                : colors.fgMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isGraded) ...[
                  const SizedBox(height: AppSpacing.sm),
                  UcButton(
                    label: selectedName == null
                        ? 'Choose Coursework File'
                        : 'Replace File',
                    height: 44,
                    width: double.infinity,
                    variant: UcButtonVariant.secondary,
                    icon: const Icon(Icons.upload_file_outlined, size: 18),
                    onPressed: _pickFile,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _linkCtrl,
                  readOnly: isGraded,
                  decoration: const InputDecoration(
                    labelText: 'Repository / Drive Link (Optional)',
                    hintText: 'https://github.com/...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _notesCtrl,
                  readOnly: isGraded,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Submission Notes (Optional)',
                    hintText: 'Add instructions or comments for your instructor...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (!isGraded)
                  UcButton(
                    label: widget.existing == null
                        ? 'Submit Assignment'
                        : 'Update Submission',
                    width: double.infinity,
                    isLoading: _isSubmitting,
                    onPressed: _submit,
                  )
                else
                  UcButton(
                    label: 'Close',
                    width: double.infinity,
                    variant: UcButtonVariant.secondary,
                    onPressed: () => Navigator.pop(context),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
