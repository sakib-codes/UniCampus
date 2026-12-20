import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../../widgets/common/uc_sub_app_bar.dart';
import '../../auth/controllers/auth_controller.dart';
import '../utils/external_link_helper.dart';

class MaterialsScreen extends StatefulWidget {
  final String? initialCourseCode;
  final String? initialTypeFilter;
  final int? initialTab; // 0 = Syllabus & Lessons, 1 = Files & Slides

  const MaterialsScreen({
    super.key,
    this.initialCourseCode,
    this.initialTypeFilter,
    this.initialTab,
  });

  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
  static const List<String> _defaultTypeFilters = [
    'All Types',
    'Slides',
    'Syllabus',
    'Lab Manual',
    'Assignment',
  ];

  int _selectedCourseFilter = 0;
  List<String> _courseFilters = ['All Courses'];

  int _selectedTypeFilter = 0;
  List<String> _typeFilters = List<String>.from(_defaultTypeFilters);

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _isSearchFocused = false;
  String _searchQuery = '';
  List<CourseMaterial> _materials = [];
  List<CourseLesson> _lessons = [];
  List<Map<String, dynamic>> _deptSubjects = [];
  int _activeTab = 1; // 0 = Syllabus & Lessons, 1 = Files & Slides
  bool _isLoading = false;
  String? _loadError;

  static const List<String> _dayLabels = [
    'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat',
  ];

  static String _normCode(String raw) {
    final norm = AdvisingEngine.normalizeCourseCode(raw);
    return norm.isNotEmpty ? norm : raw.trim().toUpperCase();
  }

  static bool _sameCourse(String a, String b) => _normCode(a) == _normCode(b);

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _activeTab = widget.initialTab ??
        ((widget.initialTypeFilter?.trim().toLowerCase() == 'syllabus') ? 0 : 1);
    if (SupabaseService.instance.isLiveMode) {
      _loadLiveMaterials();
    } else {
      _materials = [];
      _applyInitialFilters();
    }
  }

  void _onSearchFocusChanged() {
    if (mounted && _isSearchFocused != _searchFocusNode.hasFocus) {
      setState(() => _isSearchFocused = _searchFocusNode.hasFocus);
    }
  }

  void _applyInitialFilters() {
    final initCode = widget.initialCourseCode?.trim() ?? '';
    if (initCode.isNotEmpty) {
      final existingIdx = _courseFilters.indexWhere(
        (c) => c != 'All Courses' && _sameCourse(c, initCode),
      );
      if (existingIdx != -1) {
        _selectedCourseFilter = existingIdx;
      } else {
        final rest = [..._courseFilters.skip(1), initCode]..sort(
            (a, b) => _normCode(a).compareTo(_normCode(b)),
          );
        _courseFilters = ['All Courses', ...rest];
        _selectedCourseFilter = _courseFilters.indexWhere(
          (c) => c != 'All Courses' && _sameCourse(c, initCode),
        );
      }
    }
    final initType = widget.initialTypeFilter?.trim() ?? '';
    if (initType.isNotEmpty) {
      final existingIdx = _typeFilters.indexWhere(
        (t) => t.toLowerCase() == initType.toLowerCase(),
      );
      if (existingIdx != -1) {
        _selectedTypeFilter = existingIdx;
      } else {
        _typeFilters = [..._typeFilters, initType];
        _selectedTypeFilter = _typeFilters.length - 1;
      }
    }
  }

  Future<void> _loadLiveMaterials() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final user = AuthController.instance.user;
      if (!SupabaseService.isValidUuid(user.departmentId)) {
        setState(() {
          _materials = const [];
          _loadError = null;
        });
        return;
      }
      final results = await Future.wait([
        supabase.fetchCourseMaterials(departmentId: user.departmentId),
        supabase.fetchCourseLessons(departmentId: user.departmentId),
        supabase.fetchSubjects(departmentId: user.departmentId),
      ]);
      if (!mounted) return;
      final rows = results[0];
      final lessonRows = results[1];
      final subjectRows = results[2];
      final loaded = rows.map(CourseMaterial.fromSupabase).toList();
      final loadedLessons = lessonRows.map(CourseLesson.fromSupabase).toList();
      final codesByNorm = <String, String>{};
      for (final m in loaded) {
        final raw = m.courseCode.trim();
        if (raw.isEmpty) continue;
        codesByNorm.putIfAbsent(_normCode(raw), () => raw);
      }
      for (final s in subjectRows) {
        final raw = SchemaNormalizer.subjectCode(s, normalize: false).trim();
        if (raw.isEmpty) continue;
        codesByNorm.putIfAbsent(_normCode(raw), () => raw);
      }
      final codes = codesByNorm.values.toList()
        ..sort((a, b) => _normCode(a).compareTo(_normCode(b)));

      // Keep content categories strictly separate from file formats (PDF/PPTX).
      final typesByLower = <String, String>{
        for (final t in _defaultTypeFilters.skip(1)) t.toLowerCase(): t,
      };
      for (final m in loaded) {
        final raw = m.type.trim();
        if (raw.isEmpty) continue;
        final lower = raw.toLowerCase();
        if (lower == 'all' || lower == 'all types') continue;
        typesByLower.putIfAbsent(lower, () => raw);
      }
      setState(() {
        _materials = loaded;
        _lessons = loadedLessons;
        _deptSubjects = subjectRows;
        _courseFilters = ['All Courses', ...codes];
        _typeFilters = ['All Types', ...typesByLower.values];
        _applyInitialFilters();
        if (_selectedCourseFilter < 0 ||
            _selectedCourseFilter >= _courseFilters.length) {
          _selectedCourseFilter = 0;
        }
        if (_selectedTypeFilter < 0 ||
            _selectedTypeFilter >= _typeFilters.length) {
          _selectedTypeFilter = 0;
        }
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load course materials: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleDownload(CourseMaterial mat, {bool fromSheet = false}) async {
    AppHaptics.success();
    if (SupabaseService.instance.isLiveMode &&
        SupabaseService.isValidUuid(mat.id)) {
      try {
        final nextCount =
            await SupabaseService.instance.incrementMaterialDownload(mat.id);
        if (mounted) {
          setState(() {
            final idx = _materials.indexWhere((m) => m.id == mat.id);
            if (idx != -1) {
              _materials[idx] = _materials[idx].copyWith(
                downloadCount:
                    nextCount > 0 ? nextCount : mat.downloadCount + 1,
              );
            }
          });
        }
      } catch (e) {
        if (mat.fileUrl != null && mat.fileUrl!.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: mat.fileUrl!));
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              mat.fileUrl != null && mat.fileUrl!.isNotEmpty
                  ? 'Could not record download count, but copied material link: $e'
                  : 'Download failed: $e',
            ),
          ),
        );
        return;
      }
      if (mat.fileUrl != null && mat.fileUrl!.trim().isNotEmpty) {
        if (!mounted) return;
        await openExternalUrlOrCopy(
          context,
          rawUrl: mat.fileUrl!,
          label: mat.title,
        );
        return;
      }
    } else {
      setState(() {
        final idx = _materials.indexWhere((m) => m.id == mat.id);
        if (idx != -1) {
          _materials[idx] =
              _materials[idx].copyWith(downloadCount: mat.downloadCount + 1);
        }
      });
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          fromSheet
              ? 'Downloading "${mat.title}" for offline view...'
              : 'Downloading ${mat.title}...',
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    final query = _searchQuery.toLowerCase().trim();
    final courseIdx = (_selectedCourseFilter >= 0 &&
            _selectedCourseFilter < _courseFilters.length)
        ? _selectedCourseFilter
        : 0;
    final typeIdx = (_selectedTypeFilter >= 0 &&
            _selectedTypeFilter < _typeFilters.length)
        ? _selectedTypeFilter
        : 0;
    final selectedType = _typeFilters[typeIdx].toUpperCase();
    final filtered = _materials.where((mat) {
      final matchesCourse =
          courseIdx == 0 || _sameCourse(mat.courseCode, _courseFilters[courseIdx]);
      final matchesType = typeIdx == 0 ||
          mat.type.toUpperCase() == selectedType ||
          mat.fileType.toUpperCase() == selectedType;
      final matchesQuery = query.isEmpty ||
          mat.title.toLowerCase().contains(query) ||
          mat.courseCode.toLowerCase().contains(query) ||
          mat.fileType.toLowerCase().contains(query) ||
          mat.uploadedBy.toLowerCase().contains(query);

      return matchesCourse && matchesType && matchesQuery;
    }).toList();

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: UcSubAppBar(
          title: AppLocale.pick(
            'Course Materials',
            'পাঠ্যসামগ্রী',
          ),
          actions: [
            UcAppBarAction(
              icon: Icons.download_done_rounded,
              tooltip: 'Downloaded Files',
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      _materials.isEmpty
                          ? 'No offline materials cached yet.'
                          : '${_materials.length} course material(s) available in vault.',
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Mode Switcher: Syllabus & Lessons vs Files & Slides
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    0,
                  ),
                  child: UcSegmentedTabs(
                    tabs: const ['Syllabus & Lessons', 'Files & Slides'],
                    selectedIndex: _activeTab,
                    onSelected: (idx) => setState(() => _activeTab = idx),
                  ),
                ),

                // Search Input (clean pill surface with single brand focus border)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.sm,
                  ),
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      border: Border.all(
                        color: _isSearchFocused ? colors.brand : colors.line,
                        width: _isSearchFocused ? 1.5 : 1.0,
                      ),
                    ),
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      style: TextStyle(fontSize: 14, color: colors.fg),
                      decoration: InputDecoration(
                        hintText: 'Search course materials...',
                        hintStyle: TextStyle(fontSize: 13.5, color: colors.fgSubtle),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 20,
                          color: _isSearchFocused ? colors.brand : colors.fgMuted,
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear search',
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                icon: Icon(Icons.close_rounded, size: 18, color: colors.fgMuted),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ),

                // Level 1: Course Chips (brand-consistent active state)
                _buildCourseChipStrip(
                  colors,
                  items: _courseFilters,
                  selectedIndex: courseIdx,
                  onSelected: (idx) {
                    setState(() => _selectedCourseFilter = idx);
                  },
                ),
                const SizedBox(height: AppSpacing.xs),

                // Level 2: Material Category Underline Tabs (Files tab only)
                if (_activeTab == 1)
                  _buildTypeTabStrip(
                    colors,
                    items: _typeFilters,
                    selectedIndex: typeIdx,
                    onSelected: (idx) {
                      setState(() => _selectedTypeFilter = idx);
                    },
                  ),

                // Hide redundant "0 items · Clear filters" bar when the empty
                // state already renders a primary "Show All Materials" CTA.
                if (filtered.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        Text(
                          '${filtered.length} ${filtered.length == 1 ? 'item' : 'items'}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.fgSubtle,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const Spacer(),
                        if (courseIdx != 0 ||
                            typeIdx != 0 ||
                            _searchQuery.isNotEmpty)
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: TextButton(
                              onPressed: () {
                                AppHaptics.selection();
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _selectedCourseFilter = 0;
                                  _selectedTypeFilter = 0;
                                });
                              },
                              style: TextButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(44, 44),
                                foregroundColor: colors.brand,
                              ),
                              child: const Text(
                                'Clear filters',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ] else
                  const SizedBox(height: AppSpacing.sm),
              ],
            ),
          ),

          // Resources / Syllabus SliverList
          if (_activeTab == 0)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.xxl,
              ),
              sliver: SliverToBoxAdapter(
                child: _buildSyllabusSection(
                  colors,
                  selectedCourseCode:
                      courseIdx > 0 ? _courseFilters[courseIdx] : null,
                ),
              ),
            )
          else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            sliver: _isLoading && _materials.isEmpty
                ? SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (_, _) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: _buildSkeletonCard(colors),
                      ),
                      childCount: 4,
                    ),
                  )
                : (_loadError != null && _materials.isEmpty)
                    ? SliverFillRemaining(
                        hasScrollBody: false,
                        child: UcEmptyState(
                          icon: Icons.error_outline,
                          title: 'Unable to Load Materials',
                          subtitle: _loadError!,
                          actionLabel: 'Retry',
                          onAction: _loadLiveMaterials,
                        ),
                      )
                    : filtered.isEmpty
                    ? SliverFillRemaining(
                        hasScrollBody: false,
                        child: _buildEmptyMaterialsState(
                          colors,
                          courseLabel: courseIdx > 0
                              ? _courseFilters[courseIdx]
                              : null,
                          typeLabel: typeIdx > 0
                              ? _typeFilters[typeIdx]
                              : null,
                          searchText: _searchQuery.trim(),
                        ),
                      )
                    : SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final mat = filtered[index];
                            return Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.md),
                              child: _buildMaterialCard(context, mat, colors),
                            );
                          },
                          childCount: filtered.length,
                        ),
                      ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildSyllabusSection(
    AppColors colors, {
    required String? selectedCourseCode,
  }) {
    final user = AuthController.instance.user;
    final userSec = (user.sectionName ?? '')
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^section\s+'), '')
        .replaceFirst(RegExp(r'^sec\.?\s*'), '');

    final query = _searchQuery.trim().toLowerCase();
    final subjectMap = <String, Map<String, dynamic>>{};
    for (final s in _deptSubjects) {
      final code = SchemaNormalizer.subjectCode(s, normalize: false).trim();
      if (code.isNotEmpty) {
        subjectMap[_normCode(code)] = s;
      }
    }
    for (final l in _lessons) {
      subjectMap.putIfAbsent(
        _normCode(l.courseCode),
        () => <String, dynamic>{
          'code': l.courseCode,
          'title': l.courseTitle,
          'assigned_teacher_name': l.teacherName,
        },
      );
    }

    final visibleEntries = subjectMap.entries.where((e) {
      final code = SchemaNormalizer.subjectCode(e.value, normalize: false);
      final title = SchemaNormalizer.subjectTitle(e.value, fallback: code);
      if (selectedCourseCode != null && !_sameCourse(code, selectedCourseCode)) {
        return false;
      }
      if (query.isNotEmpty &&
          !code.toLowerCase().contains(query) &&
          !title.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();

    if (visibleEntries.isEmpty) {
      return UcEmptyState(
        icon: Icons.menu_book_outlined,
        title: 'No syllabus subjects yet',
        subtitle:
            'Once your admin assigns subjects and teachers post lesson plans, they will appear here automatically.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: visibleEntries.map((entry) {
        final s = entry.value;
        final code = SchemaNormalizer.subjectCode(s, normalize: false);
        final title = SchemaNormalizer.subjectTitle(s, fallback: code);
        final teacher = (s['assigned_teacher_name'] ?? 'Assigned Faculty').toString();
        final isOptional = s['is_optional_subject'] == true;
        final courseLessons = _lessons.where((l) {
          if (!_sameCourse(l.courseCode, code)) return false;
          if (userSec.isEmpty) return true;
          final lSec = l.section
              .trim()
              .toLowerCase()
              .replaceFirst(RegExp(r'^section\s+'), '')
              .replaceFirst(RegExp(r'^sec\.?\s*'), '');
          return lSec.isEmpty ||
              lSec == 'all' ||
              lSec == 'general' ||
              lSec == userSec;
        }).toList()
          ..sort((a, b) => a.lessonNumber.compareTo(b.lessonNumber));

        final completed =
            courseLessons.where((l) => l.status == 'completed').length;

        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    UcBadge(label: code, variant: UcBadgeVariant.brand),
                    UcBadge(
                      label: isOptional ? 'Optional / 4th' : 'Compulsory',
                      variant: isOptional
                          ? UcBadgeVariant.warning
                          : UcBadgeVariant.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  courseLessons.isNotEmpty
                      ? '$teacher • $completed/${courseLessons.length} completed'
                      : teacher,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (courseLessons.isEmpty)
                  Text(
                    'No day-wise lessons posted by your teacher yet.',
                    style: TextStyle(fontSize: 12, color: colors.fgSubtle),
                  )
                else
                  ...courseLessons.map((lesson) {
                    final variant = lesson.status == 'completed'
                        ? UcBadgeVariant.success
                        : lesson.status == 'in_progress'
                            ? UcBadgeVariant.warning
                            : UcBadgeVariant.neutral;
                    return Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: colors.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Lesson ${lesson.lessonNumber}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.brand,
                                ),
                              ),
                              UcBadge(
                                label: lesson.status == 'completed'
                                    ? 'Done'
                                    : lesson.status == 'in_progress'
                                        ? 'Active'
                                        : 'Planned',
                                variant: variant,
                              ),
                              if (lesson.dayOfWeek != null ||
                                  (lesson.scheduledDate?.isNotEmpty ?? false))
                                Text(
                                  [
                                    if (lesson.dayOfWeek != null)
                                      _dayLabels[lesson.dayOfWeek!.clamp(0, 6)],
                                    if (lesson.scheduledDate?.isNotEmpty ?? false)
                                      lesson.scheduledDate!,
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            lesson.moduleTitle,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          if (lesson.topics.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              lesson.topics,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                          ],
                          if (lesson.homeworkOrNotes?.isNotEmpty ?? false) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Notes: ${lesson.homeworkOrNotes}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.fg,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildEmptyMaterialsState(
    AppColors colors, {
    required String? courseLabel,
    required String? typeLabel,
    required String searchText,
  }) {
    final isSyllabus = typeLabel?.toLowerCase() == 'syllabus';
    final hasActiveFilters =
        courseLabel != null || typeLabel != null || searchText.isNotEmpty;

    final String title;
    final String subtitle;
    if (searchText.isNotEmpty) {
      title = 'No results for "$searchText"';
      subtitle = 'Check the spelling or clear filters to browse all course files.';
    } else if (courseLabel != null && typeLabel != null) {
      title = isSyllabus
          ? 'No syllabus for $courseLabel'
          : 'No $typeLabel for $courseLabel';
      subtitle = isSyllabus
          ? 'Your instructor has not uploaded a syllabus file for this course yet.'
          : 'No $typeLabel files have been shared for $courseLabel yet.';
    } else if (typeLabel != null) {
      title = isSyllabus ? 'No syllabus uploaded yet' : 'No $typeLabel files yet';
      subtitle = 'Switch back to All Types to view slides, notes, and manuals.';
    } else if (courseLabel != null) {
      title = 'No materials for $courseLabel';
      subtitle = 'Files uploaded by your instructor for this course will appear here.';
    } else {
      title = 'No materials uploaded yet';
      subtitle = 'Lecture slides, lab manuals, and syllabi will show up here.';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.xxl,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.line, width: 1.0),
                ),
                child: Icon(
                  isSyllabus
                      ? Icons.menu_book_outlined
                      : Icons.folder_open_outlined,
                  size: 24,
                  color: colors.fgMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: colors.fgMuted,
                  height: 1.45,
                ),
              ),
              if (hasActiveFilters) ...[
                const SizedBox(height: AppSpacing.lg),
                UcButton(
                  label: 'Show All Materials',
                  variant: UcButtonVariant.primary,
                  height: 44,
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _selectedTypeFilter = 0;
                      _selectedCourseFilter = 0;
                    });
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonCard(AppColors colors) {
    final barColor = colors.surface2;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 14,
                  width: 180,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 11,
                  width: 120,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCourseChipStrip(
    AppColors colors, {
    required List<String> items,
    required int selectedIndex,
    required ValueChanged<int> onSelected,
  }) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, idx) {
          final isSelected = idx == selectedIndex;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                AppHaptics.selection();
                onSelected(idx);
              },
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.center,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? colors.brand : colors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: isSelected
                        ? null
                        : Border.all(color: colors.line, width: 1.0),
                  ),
                  child: Text(
                    items[idx],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected ? Colors.white : colors.fgMuted,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTypeTabStrip(
    AppColors colors, {
    required List<String> items,
    required int selectedIndex,
    required ValueChanged<int> onSelected,
  }) {
    return Container(
      height: 44,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.line, width: 1.0),
        ),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 20),
        itemBuilder: (context, idx) {
          final isSelected = idx == selectedIndex;
          return InkWell(
            onTap: () {
              AppHaptics.selection();
              onSelected(idx);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: isSelected ? colors.brand : Colors.transparent,
                    width: 2.0,
                  ),
                ),
              ),
              child: Text(
                items[idx],
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? colors.brand : colors.fgMuted,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMaterialCard(
      BuildContext context, CourseMaterial mat, AppColors colors) {
    final typeBadge = _getFileTypeVisual(mat.fileType, colors);

    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showMaterialPreviewSheet(context, mat, colors),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              // 42×42dp File Type Icon
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: typeBadge.bgColor,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(
                  typeBadge.icon,
                  color: typeBadge.fgColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: AppSpacing.md),

              // Details Column
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mat.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${mat.courseCode} · ${mat.fileType} · ${mat.fileSize} · ${mat.uploadDate}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.fgMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),

              // Download Action Button (44×44 tap target, 38×38 circle)
              SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: UcAppBarAction(
                    icon: Icons.download_rounded,
                    iconSize: 18,
                    tooltip: 'Download File',
                    onTap: () => _handleDownload(mat),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  _FileTypeVisual _getFileTypeVisual(String fileType, AppColors colors) {
    switch (fileType.toUpperCase()) {
      case 'PDF':
        return _FileTypeVisual(
          bgColor: colors.dangerSoft,
          fgColor: colors.danger,
          icon: Icons.picture_as_pdf,
          badgeVariant: UcBadgeVariant.danger,
        );
      case 'SLIDES':
      case 'PPTX':
        return _FileTypeVisual(
          bgColor: colors.warningSoft,
          fgColor: colors.warning,
          icon: Icons.slideshow,
          badgeVariant: UcBadgeVariant.warning,
        );
      case 'CODE':
      case 'SQL':
      case 'CPP':
        return _FileTypeVisual(
          bgColor: colors.successSoft,
          fgColor: colors.success,
          icon: Icons.code,
          badgeVariant: UcBadgeVariant.success,
        );
      case 'ZIP':
      case 'ARCHIVE':
      default:
        return _FileTypeVisual(
          bgColor: colors.brandSoft,
          fgColor: colors.brand,
          icon: Icons.folder_zip_outlined,
          badgeVariant: UcBadgeVariant.brand,
        );
    }
  }

  void _showMaterialPreviewSheet(
      BuildContext context, CourseMaterial mat, AppColors colors) {
    final visual = _getFileTypeVisual(mat.fileType, colors);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),

                // File Header
                Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: visual.bgColor,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(visual.icon, size: 28, color: visual.fgColor),
                    ),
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
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${mat.courseCode} • ${mat.fileSize} • Uploaded ${mat.uploadDate}',
                            style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: colors.fgMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),

                // In-App Document Viewport Mockup
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.lg),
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
                              'DOCUMENT PREVIEW • ${mat.fileType}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.fgMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Icon(Icons.fullscreen, size: 18, color: colors.fgMuted),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        mat.title,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Course: ${mat.courseTitle} (${mat.courseCode})\nFaculty Instructor: ${mat.uploadedBy}\nVerified institutional course material available for offline studying.',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.fgMuted,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Icon(Icons.lock_outline, size: 12, color: colors.success),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Encrypted ${SupabaseService.instance.institutionShortName} Campus Cloud Storage',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.success,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),

                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: UcButton(
                        label: 'Download Offline',
                        icon: const Icon(Icons.download, size: 18),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _handleDownload(mat, fromSheet: true);
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    UcButton(
                      label: 'Share',
                      icon: const Icon(Icons.share_outlined, size: 18),
                      variant: UcButtonVariant.secondary,
                      onPressed: () {
                        AppHaptics.light();
                        Clipboard.setData(
                          ClipboardData(
                            text:
                                '${mat.courseCode}: ${mat.title} (${mat.fileUrl ?? mat.fileSize})',
                          ),
                        );
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Material link copied to clipboard')),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FileTypeVisual {
  final Color bgColor;
  final Color fgColor;
  final IconData icon;
  final UcBadgeVariant badgeVariant;

  const _FileTypeVisual({
    required this.bgColor,
    required this.fgColor,
    required this.icon,
    required this.badgeVariant,
  });
}
