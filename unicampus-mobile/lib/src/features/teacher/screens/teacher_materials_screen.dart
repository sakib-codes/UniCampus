import 'package:file_picker/file_picker.dart';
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
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherMaterialsScreen extends StatefulWidget {
  const TeacherMaterialsScreen({super.key});

  @visibleForTesting
  static bool canDeleteMaterial({
    required Map<String, dynamic> materialRow,
    required UserProfile user,
    bool isLiveMode = true,
  }) {
    if (!isLiveMode) return true;
    final rowDept = (materialRow['department_id'] ?? '').toString().trim();
    final userDept = (user.departmentId ?? '').trim();
    if (rowDept.isNotEmpty && userDept.isNotEmpty && rowDept != userDept) {
      return false;
    }
    final rowInstId = (materialRow['instructor_id'] ?? '').toString().trim();
    final userId = user.id.trim();
    if (rowInstId.isNotEmpty) {
      return userId.isNotEmpty && rowInstId == userId;
    }
    final rowInstName =
        (materialRow['instructor_name'] ?? '').toString().trim().toLowerCase();
    final userName = user.name.trim().toLowerCase();
    if (rowInstName.isNotEmpty && userName.isNotEmpty) {
      return rowInstName == userName;
    }
    return false;
  }

  static String mapFileFormat(String fileName) {
    final parts = fileName.trim().split('.');
    if (parts.length < 2) return 'PDF';
    final ext = parts.last.trim().toUpperCase();
    const known = {'PDF', 'PPTX', 'PPT', 'DOCX', 'DOC', 'ZIP', 'SQL', 'TXT'};
    if (known.contains(ext)) return ext;
    return ext.isNotEmpty ? ext : 'FILE';
  }

  @visibleForTesting
  static Map<String, dynamic> buildMaterialInsertPayload({
    required String title,
    required String courseCode,
    required Map<String, String> courseTitleByCode,
    required String moduleTag,
    required String type,
    required String format,
    required String fileSize,
    required String? fileUrl,
    required UserProfile user,
    required String uid,
  }) {
    final trimmedCode = courseCode.trim().toUpperCase();
    final normCode = AdvisingEngine.normalizeCourseCode(trimmedCode);
    final resolvedTitle = courseTitleByCode[normCode] ??
        courseTitleByCode[trimmedCode] ??
        trimmedCode;
    final cleanModule = moduleTag.trim();
    return <String, dynamic>{
      'title': title.trim(),
      'course_code': trimmedCode,
      'course_title': resolvedTitle,
      'module_tag': cleanModule.isNotEmpty ? cleanModule : 'Course Resource',
      'type': type,
      'format': format,
      'file_size': fileSize,
      'file_url': fileUrl,
      if (SupabaseService.isValidUuid(uid)) 'instructor_id': uid,
      'instructor_name': user.name,
      if (SupabaseService.isValidUuid(user.departmentId))
        'department_id': user.departmentId,
    };
  }

  @override
  State<TeacherMaterialsScreen> createState() => _TeacherMaterialsScreenState();
}

class _TeacherMaterialsScreenState extends State<TeacherMaterialsScreen> {
  List<CourseMaterial> _materials = List.from(MockData.materials);
  List<CourseLesson> _lessons = const [];
  List<Map<String, dynamic>> _assignedPairs = const [];
  Map<String, Map<String, dynamic>> _materialMetaById = const {};
  Map<String, String> _courseTitleByCode = const {};
  List<String> _availableCourseCodes = const [];
  int _activeTab = 0; // 0 = Lesson Plans, 1 = Course Files
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _materials = [];
      _loadLiveMaterials();
    }
  }

  Future<void> _loadLiveMaterials() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    final hasValidDept = SupabaseService.isValidUuid(user.departmentId);
    final hasValidUid = SupabaseService.isValidUuid(uid);
    if (!hasValidDept && !hasValidUid) {
      setState(() {
        _materials = const [];
        _materialMetaById = const {};
        _courseTitleByCode = const {};
      });
      return;
    }

    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        supabase.fetchCourseMaterials(
          departmentId: hasValidDept ? user.departmentId : null,
          instructorId: hasValidDept ? null : uid,
        ),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.fetchClassRoutines(
          teacherId: hasValidUid ? uid : null,
        ),
        supabase.fetchCourseLessons(
          departmentId: hasValidDept ? user.departmentId : null,
        ),
      ]);
      if (!mounted) return;
      final rows = results[0];
      final subjects = results[1];
      final routines = results[2];
      final lessonRows = results[3];

      final titleMap = <String, String>{};
      final displayCodesByNorm = <String, String>{};
      final pairMap = <String, Map<String, dynamic>>{};
      for (final s in subjects) {
        final code = SchemaNormalizer.subjectCode(s, normalize: false).trim();
        final norm = AdvisingEngine.normalizeCourseCode(code);
        final title = SchemaNormalizer.subjectTitle(s, fallback: code);
        if (norm.isNotEmpty && title.isNotEmpty) {
          titleMap[norm] = title;
        }
        if (norm.isNotEmpty && code.isNotEmpty) {
          displayCodesByNorm.putIfAbsent(norm, () => code.toUpperCase());
        }
      }
      for (final r in routines) {
        final code = SchemaNormalizer.subjectCode(r, normalize: false).trim();
        final norm = AdvisingEngine.normalizeCourseCode(code);
        final title = SchemaNormalizer.subjectTitle(r, fallback: code);
        final secRaw = (r['section'] ?? 'Section A').toString().trim();
        final secLabel = secRaw.toLowerCase().startsWith('sec')
            ? secRaw
            : 'Section ${secRaw.isEmpty ? 'A' : secRaw}';
        if (norm.isNotEmpty && title.isNotEmpty) {
          titleMap.putIfAbsent(norm, () => title);
        }
        if (norm.isNotEmpty && code.isNotEmpty) {
          displayCodesByNorm.putIfAbsent(norm, () => code.toUpperCase());
          final pairKey = '$norm::${secLabel.toLowerCase()}';
          final existing = pairMap[pairKey];
          if (existing != null) {
            (existing['routines'] as List<Map<String, dynamic>>).add(r);
          } else {
            pairMap[pairKey] = {
              'key': pairKey,
              'code': code.toUpperCase(),
              'title': title,
              'section': secLabel,
              'semesterName': (r['semester_name'] ?? '').toString(),
              'routines': <Map<String, dynamic>>[r],
            };
          }
        }
      }
      if (pairMap.isEmpty) {
        for (final code in displayCodesByNorm.values) {
          final norm = AdvisingEngine.normalizeCourseCode(code);
          final pairKey = '$norm::section a';
          pairMap[pairKey] = {
            'key': pairKey,
            'code': code,
            'title': titleMap[norm] ?? code,
            'section': 'Section A',
            'semesterName': '',
            'routines': <Map<String, dynamic>>[],
          };
        }
      }
      final sortedCodes = displayCodesByNorm.values.toList()..sort();

      final metaById = <String, Map<String, dynamic>>{
        for (final row in rows)
          if ((row['id'] ?? '').toString().isNotEmpty)
            row['id'].toString(): row,
      };
      setState(() {
        _materials = rows.map(CourseMaterial.fromSupabase).toList();
        _lessons = lessonRows.map(CourseLesson.fromSupabase).toList();
        _assignedPairs = pairMap.values.toList();
        _materialMetaById = metaById;
        _courseTitleByCode = titleMap;
        _availableCourseCodes = sortedCodes;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load materials: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openUploadSheet(AppColors colors) {
    pushFormScreen<void>(
      context,
      title: 'Upload Material',
      builder: (ctx) {
        return _UploadMaterialSheet(
          colors: colors,
          courseTitleByCode: _courseTitleByCode,
          availableCourseCodes: _availableCourseCodes,
          onDemoInsert: (mat) {
            setState(() => _materials.insert(0, mat));
          },
          onReloadLive: _loadLiveMaterials,
        );
      },
    );
  }

  bool _canDelete(CourseMaterial mat) {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) return true;
    final user = AuthController.instance.user.copyWith(
      id: supabase.currentUser?.id ?? AuthController.instance.user.id,
    );
    final row = _materialMetaById[mat.id] ??
        <String, dynamic>{
          'instructor_name': mat.uploadedBy,
        };
    return TeacherMaterialsScreen.canDeleteMaterial(
      materialRow: row,
      user: user,
      isLiveMode: true,
    );
  }

  Future<void> _deleteMaterial(CourseMaterial mat) async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && !_canDelete(mat)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only the uploading instructor can delete this material.'),
          ),
        );
      }
      return;
    }
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.deleteCourseMaterial(mat.id);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _materials.removeWhere((m) => m.id == mat.id);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted "${mat.title}"')),
    );
  }

  static const List<String> _dayLabels = [
    'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat',
  ];

  void _openLessonEditor(AppColors colors, {CourseLesson? existing}) {
    if (_assignedPairs.isEmpty && existing == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No assigned courses found yet for syllabus planning.'),
        ),
      );
      return;
    }
    var selectedPairKey = existing != null
        ? _assignedPairs
                .where(
                  (p) =>
                      p['code'] == existing.courseCode &&
                      (p['section'] as String).toLowerCase() ==
                          existing.section.toLowerCase(),
                )
                .map((p) => p['key'] as String)
                .firstOrNull ??
            (_assignedPairs.isNotEmpty ? _assignedPairs.first['key'] as String : '')
        : (_assignedPairs.first['key'] as String);
    final nextNum = existing?.lessonNumber ??
        (_lessons.fold<int>(0, (m, l) => l.lessonNumber > m ? l.lessonNumber : m) + 1);
    final numCtrl = TextEditingController(text: nextNum.toString());
    final titleCtrl = TextEditingController(text: existing?.moduleTitle ?? '');
    final topicsCtrl = TextEditingController(text: existing?.topics ?? '');
    final notesCtrl = TextEditingController(text: existing?.homeworkOrNotes ?? '');
    var selectedDow = existing?.dayOfWeek;
    var selectedDate = existing?.scheduledDate ?? '';
    var selectedRoutineId = existing?.routineId ?? '';
    var status = existing?.status ?? 'planned';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final pair = _assignedPairs
                  .where((p) => p['key'] == selectedPairKey)
                  .firstOrNull ??
              (_assignedPairs.isNotEmpty ? _assignedPairs.first : null);
          final pairRoutines = pair != null
              ? (pair['routines'] as List<Map<String, dynamic>>)
              : const <Map<String, dynamic>>[];

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.lg,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      existing == null ? 'Add Syllabus Lesson' : 'Edit Syllabus Lesson',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_assignedPairs.isNotEmpty)
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: selectedPairKey,
                        decoration:
                            const InputDecoration(labelText: 'Course & Section'),
                        items: _assignedPairs
                            .map(
                              (p) => DropdownMenuItem<String>(
                                value: p['key'] as String,
                                child: Text(
                                  '${p['code']} • ${p['section']} (${p['title']})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setSheetState(() {
                              selectedPairKey = v;
                              selectedRoutineId = '';
                            });
                          }
                        },
                      ),
                    if (pairRoutines.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Routine Slot Quick-Pick',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.fgMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: pairRoutines.map((r) {
                          final dow = (r['day_of_week'] is int)
                              ? r['day_of_week'] as int
                              : int.tryParse(r['day_of_week']?.toString() ?? '') ?? 0;
                          final rid = (r['id'] ?? '').toString();
                          final selected = selectedRoutineId == rid && rid.isNotEmpty;
                          return ChoiceChip(
                            selected: selected,
                            label: Text(
                              '${_dayLabels[dow.clamp(0, 6)]} · ${r['start_time'] ?? ''}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            onSelected: (_) {
                              final now = DateTime.now();
                              final diff = (dow - (now.weekday % 7) + 7) % 7;
                              final dt = DateTime(now.year, now.month, now.day + diff);
                              setSheetState(() {
                                selectedRoutineId = rid;
                                selectedDow = dow;
                                selectedDate =
                                    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: numCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Lesson #'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: status,
                            decoration: const InputDecoration(labelText: 'Status'),
                            items: const [
                              DropdownMenuItem(value: 'planned', child: Text('Planned')),
                              DropdownMenuItem(
                                value: 'in_progress',
                                child: Text('In Progress'),
                              ),
                              DropdownMenuItem(
                                value: 'completed',
                                child: Text('Completed'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) setSheetState(() => status = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Module / Lesson Title',
                        hintText: 'e.g. Chapter 2: Relational Algebra',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: topicsCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Topics to Cover',
                        hintText: 'Summary or bullet points for this session...',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Homework / Notes (Optional)',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    UcButton(
                      label: existing == null ? 'Save Lesson' : 'Update Lesson',
                      width: double.infinity,
                      height: 48,
                      onPressed: () async {
                        final modTitle = titleCtrl.text.trim();
                        if (modTitle.isEmpty || pair == null) return;
                        final supabase = SupabaseService.instance;
                        final user = AuthController.instance.user;
                        final uid = supabase.currentUser?.id ?? user.id;
                        final lesson = CourseLesson(
                          id: existing?.id ?? '',
                          departmentId: user.departmentId,
                          semesterName: (pair['semesterName'] ?? '').toString(),
                          courseCode: pair['code'] as String,
                          courseTitle: pair['title'] as String,
                          section: pair['section'] as String,
                          teacherId: uid,
                          teacherName: user.name,
                          routineId: selectedRoutineId.isNotEmpty
                              ? selectedRoutineId
                              : null,
                          lessonNumber:
                              (int.tryParse(numCtrl.text.trim()) ?? 1).clamp(1, 999),
                          dayOfWeek: selectedDow,
                          scheduledDate:
                              selectedDate.isNotEmpty ? selectedDate : null,
                          moduleTitle: modTitle,
                          topics: topicsCtrl.text.trim(),
                          homeworkOrNotes: notesCtrl.text.trim().isNotEmpty
                              ? notesCtrl.text.trim()
                              : null,
                          status: status,
                        );
                        Navigator.pop(ctx);
                        if (supabase.isLiveMode && supabase.client != null) {
                          try {
                            await supabase.upsertCourseLesson(lesson.toMap());
                            await _loadLiveMaterials();
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Saved Lesson ${lesson.lessonNumber} for ${lesson.courseCode} (${lesson.section}).',
                                ),
                              ),
                            );
                          } catch (e) {
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Could not save lesson: $e')),
                            );
                          }
                        } else {
                          setState(() {
                            final local = lesson.copyWith(
                              id: lesson.id.isNotEmpty
                                  ? lesson.id
                                  : 'lesson-${DateTime.now().millisecondsSinceEpoch}',
                            );
                            _lessons = [
                              local,
                              ..._lessons.where((l) => l.id != local.id),
                            ]..sort(
                                (a, b) => a.lessonNumber.compareTo(b.lessonNumber),
                              );
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _cycleLessonStatus(CourseLesson lesson) async {
    final next = lesson.status == 'planned'
        ? 'in_progress'
        : lesson.status == 'in_progress'
            ? 'completed'
            : 'planned';
    final updated = lesson.copyWith(status: next);
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.upsertCourseLesson(updated.toMap());
        await _loadLiveMaterials();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Status update failed: $e')),
          );
        }
      }
      return;
    }
    setState(() {
      _lessons = _lessons.map((l) => l.id == lesson.id ? updated : l).toList();
    });
  }

  Future<void> _deleteLesson(CourseLesson lesson) async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.deleteCourseLesson(lesson.id);
        await _loadLiveMaterials();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Delete failed: $e')),
          );
        }
      }
      return;
    }
    setState(() => _lessons.removeWhere((l) => l.id == lesson.id));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          title: Text(
            AppLocale.pick(
              'Syllabus & Course Materials',
              'সিলেবাস ও পাঠ্যসামগ্রী',
            ),
          ),
        ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          UcSegmentedTabs(
            tabs: const ['Lesson Plans', 'Course Files'],
            selectedIndex: _activeTab,
            onSelected: (idx) => setState(() => _activeTab = idx),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (_activeTab == 0) ...[
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Day-Wise Syllabus & Lesson Plan',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Post routine-wise modules & topics so students see what will be taught each day.',
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  UcButton(
                    label: 'Add Lesson / Module',
                    icon: const Icon(Icons.add, size: 18),
                    width: double.infinity,
                    onPressed: () => _openLessonEditor(colors),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_isLoading)
              const UcLoadingIndicator(minHeight: 180)
            else if (_lessons.isEmpty)
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'No syllabus lessons added yet. Tap "Add Lesson / Module" to plan your first class.',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
              )
            else
              ..._lessons.map((lesson) {
                final badgeVariant = lesson.status == 'completed'
                    ? UcBadgeVariant.success
                    : lesson.status == 'in_progress'
                        ? UcBadgeVariant.warning
                        : UcBadgeVariant.neutral;
                final badgeLabel = lesson.status == 'completed'
                    ? 'COMPLETED'
                    : lesson.status == 'in_progress'
                        ? 'IN PROGRESS'
                        : 'PLANNED';
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            UcBadge(
                              label: '${lesson.courseCode} · ${lesson.section}',
                              variant: UcBadgeVariant.brand,
                            ),
                            UcBadge(label: 'Lesson ${lesson.lessonNumber}'),
                            UcBadge(label: badgeLabel, variant: badgeVariant),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          lesson.moduleTitle,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                          ),
                        ),
                        if (lesson.dayOfWeek != null ||
                            (lesson.scheduledDate?.isNotEmpty ?? false)) ...[
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (lesson.dayOfWeek != null)
                                _dayLabels[lesson.dayOfWeek!.clamp(0, 6)],
                              if (lesson.scheduledDate?.isNotEmpty ?? false)
                                lesson.scheduledDate!,
                            ].join(' • '),
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                        ],
                        if (lesson.topics.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            lesson.topics,
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            IconButton(
                              tooltip: 'Cycle status',
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              icon: Icon(
                                Icons.check_circle_outline,
                                size: 20,
                                color: colors.brand,
                              ),
                              onPressed: () => _cycleLessonStatus(lesson),
                            ),
                            IconButton(
                              tooltip: 'Edit lesson',
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 20,
                                color: colors.fgMuted,
                              ),
                              onPressed: () =>
                                  _openLessonEditor(colors, existing: lesson),
                            ),
                            IconButton(
                              tooltip: 'Delete lesson',
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              icon: Icon(
                                Icons.delete_outline,
                                size: 20,
                                color: colors.danger,
                              ),
                              onPressed: () => _deleteLesson(lesson),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ] else ...[
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Upload New Lecture Material',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Supported files: PDF, PPTX, ZIP, SQL (Max 25 MB)',
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
                const SizedBox(height: AppSpacing.lg),
                UcButton(
                  label: 'Select File & Upload',
                  icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                  width: double.infinity,
                  onPressed: () => _openUploadSheet(colors),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'Your Published Materials',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_isLoading)
            const UcLoadingIndicator(minHeight: 220)
          else if (_materials.isEmpty)
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                'No course materials published yet.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
            )
          else
            ..._materials.map((mat) {
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: UcCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Icon(Icons.description, color: colors.brand, size: 30),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mat.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                            Text(
                              '${mat.courseCode} • ${mat.fileSize} • ${mat.uploadDate}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12, color: colors.fgMuted),
                            ),
                          ],
                        ),
                      ),
                      if (_canDelete(mat))
                        IconButton(
                          style: ucDangerIconStyle(colors),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          tooltip: 'Delete Material',
                          onPressed: () => _deleteMaterial(mat),
                        ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    ),
    );
  }
}

class _UploadMaterialSheet extends StatefulWidget {
  final AppColors colors;
  final Map<String, String> courseTitleByCode;
  final List<String> availableCourseCodes;
  final ValueChanged<CourseMaterial> onDemoInsert;
  final Future<void> Function() onReloadLive;

  const _UploadMaterialSheet({
    required this.colors,
    this.courseTitleByCode = const {},
    this.availableCourseCodes = const [],
    required this.onDemoInsert,
    required this.onReloadLive,
  });

  @override
  State<_UploadMaterialSheet> createState() => _UploadMaterialSheetState();
}

class _UploadMaterialSheetState extends State<_UploadMaterialSheet> {
  final TextEditingController _courseCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _moduleCtrl = TextEditingController();
  String _selectedType = 'Slides';
  PlatformFile? _pickedFile;
  bool _isUploading = false;

  static const int _maxBytes = 26214400; // 25 MB

  @override
  void dispose() {
    _courseCtrl.dispose();
    _titleCtrl.dispose();
    _moduleCtrl.dispose();
    super.dispose();
  }

  String _mapFormat(String fileName) =>
      TeacherMaterialsScreen.mapFileFormat(fileName);

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).clamp(1, 999).toStringAsFixed(0)} KB';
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
                'Upload Course Material',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.availableCourseCodes.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.availableCourseCodes.map((code) {
                    final isSelected = _courseCtrl.text.trim().toUpperCase() ==
                        code.toUpperCase();
                    return ChoiceChip(
                      label: Text(code),
                      selected: isSelected,
                      selectedColor: colors.brandSoft,
                      onSelected: (selected) {
                        if (selected) {
                          setState(() => _courseCtrl.text = code);
                        }
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              TextField(
                controller: _courseCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Course Code',
                  hintText: 'e.g. CSE-1101',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _titleCtrl,
                decoration: InputDecoration(
                  labelText: 'Material Title',
                  hintText: 'e.g. Lecture 09: Paxos & Replicated Logs',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                children: ['Slides', 'Lab Manual', 'Syllabus', 'Assignment']
                    .map((t) {
                  return ChoiceChip(
                    label: Text(t),
                    selected: _selectedType == t,
                    onSelected: (v) {
                      if (v) setState(() => _selectedType = t);
                    },
                    selectedColor: colors.brandSoft,
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _moduleCtrl,
                decoration: InputDecoration(
                  labelText: 'Module Tag',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              UcButton(
                label: _pickedFile == null
                    ? 'Choose File (PDF, PPTX, ZIP, SQL)'
                    : _pickedFile!.name,
                variant: UcButtonVariant.outline,
                width: double.infinity,
                height: 44,
                icon: const Icon(Icons.attach_file, size: 16),
                onPressed: () async {
                  final picked = await SupabaseService.instance.pickSingleFile(
                    type: FileType.custom,
                    allowedExtensions: const [
                      'pdf',
                      'pptx',
                      'zip',
                      'sql',
                      'docx',
                      'txt',
                    ],
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _pickedFile = picked;
                      if (_titleCtrl.text.trim().isEmpty) {
                        _titleCtrl.text = picked.name;
                      }
                    });
                  }
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Publish Material',
                width: double.infinity,
                isLoading: _isUploading,
                onPressed: () async {
                  final title = _titleCtrl.text.trim();
                  final supabase = SupabaseService.instance;
                  if (supabase.isLiveMode && _courseCtrl.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please enter a course code.'),
                      ),
                    );
                    return;
                  }
                  if (title.isEmpty || _pickedFile == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content:
                            Text('Please enter a title and select a file.'),
                      ),
                    );
                    return;
                  }
                  final bytes =
                      await supabase.readPlatformFileBytes(_pickedFile!);
                  if (bytes == null) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Unable to read the selected file.'),
                      ),
                    );
                    return;
                  }
                  final sizeBytes = bytes.length;
                  if (sizeBytes > _maxBytes) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('File exceeds the 25 MB limit.'),
                      ),
                    );
                    return;
                  }

                  final format = _mapFormat(_pickedFile!.name);
                  final sizeStr = _formatSize(sizeBytes);
                  final user = AuthController.instance.user;
                  final uid = supabase.currentUser?.id ?? user.id;

                  setState(() => _isUploading = true);
                  if (supabase.isLiveMode && supabase.client != null) {
                    try {
                      final fileUrl = await supabase.uploadFile(
                        bucket: SupabaseService.bucketCourseMaterials,
                        path:
                            '${_courseCtrl.text.trim()}/${DateTime.now().millisecondsSinceEpoch}_${_pickedFile!.name}',
                        bytes: bytes,
                      );
                      await supabase.insertCourseMaterial(
                        TeacherMaterialsScreen.buildMaterialInsertPayload(
                          title: title,
                          courseCode: _courseCtrl.text,
                          courseTitleByCode: widget.courseTitleByCode,
                          moduleTag: _moduleCtrl.text,
                          type: _selectedType,
                          format: format,
                          fileSize: sizeStr,
                          fileUrl: fileUrl,
                          user: user,
                          uid: uid,
                        ),
                      );
                      await widget.onReloadLive();
                    } catch (e) {
                      if (mounted) {
                        setState(() => _isUploading = false);
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(content: Text('Upload failed: $e')),
                        );
                      }
                      return;
                    }
                  } else {
                    widget.onDemoInsert(
                      CourseMaterial(
                        id: 'mat_${DateTime.now().millisecondsSinceEpoch}',
                        title: title,
                        courseCode: _courseCtrl.text.trim(),
                        courseTitle: _moduleCtrl.text.trim(),
                        fileType: format,
                        fileSize: sizeStr,
                        uploadedBy: user.name,
                        uploadDate: 'Just now',
                        type: _selectedType,
                      ),
                    );
                  }

                  if (!mounted) return;
                  Navigator.pop(this.context);
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(content: Text('Published "$title"')),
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
