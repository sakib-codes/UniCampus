import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherRoutineScreen extends StatefulWidget {
  final bool embedded;

  const TeacherRoutineScreen({super.key, this.embedded = false});

  @visibleForTesting
  static double computeTeachingHours(List<RoutineSlot> slots) {
    var totalMinutes = 0;
    for (final slot in slots) {
      final start = AdvisingEngine.parseTimeMinutes(slot.startTime);
      final end = AdvisingEngine.parseTimeMinutes(slot.endTime);
      if (start >= 0 && end > start) {
        totalMinutes += (end - start);
      } else {
        totalMinutes += 90;
      }
    }
    return totalMinutes / 60.0;
  }

  @visibleForTesting
  static List<Map<String, dynamic>> filterScopedSwapRequests(
    List<Map<String, dynamic>> requests, {
    String? departmentId,
    Set<String> teacherCourseCodes = const {},
  }) {
    final validDept = SupabaseService.isValidUuid(departmentId);
    final normCourses = teacherCourseCodes
        .map(AdvisingEngine.normalizeCourseCode)
        .where((c) => c.isNotEmpty)
        .toSet();
    if (!validDept && normCourses.isEmpty) return const [];

    return requests.where((req) {
      final reqDept = (req['department_id'] ?? '').toString().trim();
      final code = AdvisingEngine.normalizeCourseCode(
        (req['course_code'] ?? '').toString(),
      );
      if (reqDept.isEmpty && code.isEmpty) {
        return false;
      }
      if (validDept) {
        if (reqDept.isNotEmpty && reqDept != departmentId!.trim()) {
          return false;
        }
        if (reqDept.isEmpty && normCourses.isEmpty) {
          return false;
        }
      }
      if (normCourses.isNotEmpty) {
        if (code.isEmpty || !normCourses.contains(code)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  @override
  State<TeacherRoutineScreen> createState() => _TeacherRoutineScreenState();
}

class _TeacherRoutineScreenState extends State<TeacherRoutineScreen> {
  static const List<String> _dayLabels = [
    'All',
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  int _selectedDayChip = 0; // 0 = All
  List<RoutineSlot> _slots = [];
  List<Map<String, dynamic>> _swapRequests = [];
  StreamSubscription<List<Map<String, dynamic>>>? _swapsSub;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _loadLiveRoutineAndSwaps();
    }
  }

  Future<void> _loadLiveRoutineAndSwaps() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    setState(() => _isLoading = true);

    try {
      var routines = await supabase.fetchClassRoutines(
        teacherId: SupabaseService.isValidUuid(uid) ? uid : null,
      );
      if (routines.isEmpty && user.name.isNotEmpty) {
        final all = await supabase.fetchClassRoutines(
          departmentName:
              user.department.trim().isNotEmpty ? user.department.trim() : null,
        );
        final lowerName = user.name.toLowerCase();
        routines = all
            .where((r) => (r['teacher_name'] ?? '')
                .toString()
                .toLowerCase()
                .contains(lowerName))
            .toList();
      }
      final deptId =
          SupabaseService.isValidUuid(user.departmentId) ? user.departmentId : null;
      final sideResults = await Future.wait([
        supabase.fetchSectionSwapRequests(departmentId: deptId),
        supabase.fetchSystemSettings(),
      ]);
      final swaps = sideResults[0] as List<Map<String, dynamic>>;
      if (!mounted) return;
      final loadedSlots = routines.map(RoutineSlot.fromSupabase).toList();
      final courseCodes = loadedSlots
          .map((s) => AdvisingEngine.normalizeCourseCode(s.courseCode))
          .where((c) => c.isNotEmpty)
          .toSet();
      setState(() {
        _slots = loadedSlots;
        _swapRequests = TeacherRoutineScreen.filterScopedSwapRequests(
          swaps,
          departmentId: user.departmentId,
          teacherCourseCodes: courseCodes,
        );
      });

      _swapsSub?.cancel();
      _swapsSub = supabase
          .streamSectionSwapRequests(departmentId: deptId)
          .listen((rows) {
        if (!mounted) return;
        setState(() {
          _swapRequests = TeacherRoutineScreen.filterScopedSwapRequests(
            rows,
            departmentId: user.departmentId,
            teacherCourseCodes: courseCodes,
          );
        });
      }, onError: (_) {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load teaching routine: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleSwapDecision(
    int index,
    String status,
  ) async {
    final item = _swapRequests[index];
    final id = (item['id'] ?? '').toString();
    final supabase = SupabaseService.instance;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    if (supabase.isLiveMode && supabase.client != null) {
      final courseCodes = _slots
          .map((s) => AdvisingEngine.normalizeCourseCode(s.courseCode))
          .where((c) => c.isNotEmpty)
          .toSet();
      final allowed = TeacherRoutineScreen.filterScopedSwapRequests(
        [item],
        departmentId: user.departmentId,
        teacherCourseCodes: courseCodes,
      );
      if (allowed.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Swap request is outside your assigned department or courses.',
              ),
            ),
          );
        }
        return;
      }
      try {
        await supabase.updateSectionSwapRequestStatus(
          id: id,
          status: status,
          reviewedBy: uid,
          reviewerNote:
              status == 'approved' ? 'Approved by faculty' : 'Slot full',
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update failed: $e')),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _swapRequests[index] = {
        ..._swapRequests[index],
        'status': status,
      };
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Swap request ${status.toUpperCase()}')),
    );
  }

  @override
  void dispose() {
    _swapsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final filteredSlots = _selectedDayChip == 0
        ? _slots
        : _slots.where((s) => s.dayOfWeek == _selectedDayChip - 1).toList();
    final totalHours = TeacherRoutineScreen.computeTeachingHours(filteredSlots);

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => ValueListenableBuilder<AdminSystemSettingsData>(
        valueListenable: SupabaseService.instance.systemSettingsNotifier,
        builder: (context, settings, _) {
          final isSelectedDayHoliday = _selectedDayChip > 0 &&
              BdCalendar.isHoliday(_selectedDayChip - 1, settings.weeklyHolidays);

          return Scaffold(
            backgroundColor: colors.canvas,
            appBar: widget.embedded
                ? null
                : AppBar(
                    title: Text(
                      AppLocale.pick(
                        'Faculty Master Routine',
                        'শিক্ষক মাস্টার রুটিন',
                      ),
                    ),
                  ),
            body: ListView(
              padding: EdgeInsets.fromLTRB(
                0,
                AppSpacing.lg,
                0,
                widget.embedded ? 96 : AppSpacing.lg,
              ),
              children: [
                if (widget.embedded) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.md,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocale.pick(
                            'Faculty Master Routine',
                            'শিক্ষক মাস্টার রুটিন',
                          ),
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
                          AppLocale.pick(
                            'Weekly teaching slots & assigned rooms',
                            'সাপ্তাহিক পাঠদানের সময়সূচি ও কক্ষ',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                ],
                UcChipBar(
                  chips: _dayLabels,
                  selectedIndex: _selectedDayChip,
                  onSelected: (idx) => setState(() => _selectedDayChip = idx),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      UcBadge(
                        label:
                            '${filteredSlots.length} Slots • ${totalHours.toStringAsFixed(1)} hrs',
                        variant: UcBadgeVariant.brand,
                      ),
                      if (isSelectedDayHoliday)
                        const UcBadge(
                          label: 'WEEKLY HOLIDAY',
                          variant: UcBadgeVariant.warning,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (_isLoading)
                  const UcLoadingIndicator(minHeight: 240)
                else if (filteredSlots.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                    child: UcEmptyState.card(
                      icon: isSelectedDayHoliday
                          ? Icons.weekend_outlined
                          : Icons.event_available_outlined,
                      title: 'No teaching slots for this day filter.',
                      subtitle: isSelectedDayHoliday
                          ? 'Weekly holiday (${settings.weeklyHolidays.join(', ')}). Select an active working day above.'
                          : 'Select another day above to view scheduled classes.',
                    ),
                  )
                else
                  ...filteredSlots.map((slot) {
                    final slotIsHoliday = BdCalendar.isHoliday(
                      slot.dayOfWeek,
                      settings.weeklyHolidays,
                    );
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      child: UcCard(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    '${slot.courseCode} • ${slot.section}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: colors.brand,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    if (slotIsHoliday)
                                      const UcBadge(
                                        label: 'HOLIDAY',
                                        variant: UcBadgeVariant.warning,
                                      ),
                                    UcBadge(
                                      label: slot.isLab ? 'LAB' : 'THEORY',
                                      variant: slot.isLab
                                          ? UcBadgeVariant.warning
                                          : UcBadgeVariant.neutral,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        slot.courseTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${slot.day} • ${slot.startTime} – ${slot.endTime} • ${slot.room}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: colors.fgMuted,
                        ),
                      ),
                      if (slot.meetingUrl != null &&
                          slot.meetingUrl!.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        UcBadge(
                          label: 'Classroom Link: ${slot.meetingUrl}',
                          icon: Icons.video_call_outlined,
                          variant: UcBadgeVariant.brand,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(
              'Section Swap Requests',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_swapRequests.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'No section swap requests pending.',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
              ),
            )
          else
            ...List.generate(_swapRequests.length, (idx) {
              final req = _swapRequests[idx];
              final status = (req['status'] ?? 'pending').toString();
              final isPending = status == 'pending';

              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: UcCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${req['student_name'] ?? 'Student'} • ${req['course_code'] ?? 'COURSE'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: colors.fg,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          UcBadge(
                            label: status.toUpperCase(),
                            variant: status == 'approved'
                                ? UcBadgeVariant.success
                                : (status == 'rejected'
                                    ? UcBadgeVariant.danger
                                    : UcBadgeVariant.warning),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${req['current_section'] ?? 'Section A'} → ${req['requested_slot'] ?? 'Section B'}',
                        style: TextStyle(fontSize: 12, color: colors.brand),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        (req['reason'] ?? '').toString(),
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      ),
                      if (isPending) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: 8,
                          children: [
                            UcButton(
                              label: 'Approve',
                              variant: UcButtonVariant.outline,
                              height: 44,
                              onPressed: () =>
                                  _handleSwapDecision(idx, 'approved'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(44, 44),
                              ),
                              onPressed: () =>
                                  _handleSwapDecision(idx, 'rejected'),
                              child: Text(
                                'Reject',
                                style: TextStyle(color: colors.danger),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
        },
      ),
    );
  }
}
