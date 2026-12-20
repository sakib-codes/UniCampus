import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../auth/controllers/auth_controller.dart';
import 'materials_screen.dart';
import 'student_attendance_screen.dart';

class _DayInfo {
  final int dayOfWeek;
  final String dayName;
  final String shortName;
  final int dateNumber;
  final DateTime date;
  final int classCount;

  const _DayInfo({
    required this.dayOfWeek,
    required this.dayName,
    required this.shortName,
    required this.dateNumber,
    required this.date,
    required this.classCount,
  });
}

class _StudyCircleItem {
  final String id;
  final String courseCode;
  final String topic;
  final String timeAndRoom;
  final String host;
  final int currentPeers;
  final int maxPeers;
  bool isJoined;

  _StudyCircleItem({
    required this.id,
    required this.courseCode,
    required this.topic,
    required this.timeAndRoom,
    required this.host,
    required this.currentPeers,
    required this.maxPeers,
    this.isJoined = false,
  });
}

class RoutineScreen extends StatefulWidget {
  const RoutineScreen({super.key});

  @visibleForTesting
  static double computeTotalHours(List<RoutineSlot> slots) {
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

  static String formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String formatMonthDay(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}';
  }

  static String formatWeekRange(DateTime sunday) {
    final saturday = sunday.add(const Duration(days: 6));
    return '${formatMonthDay(sunday)} – ${formatMonthDay(saturday)}, ${saturday.year}';
  }

  static String _normalizeSemesterKey(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'\b(semester|sem|level|term|class)\b'), '')
        .replaceAll(RegExp(r'(st|nd|rd|th)\b'), '')
        .replaceAll(RegExp(r'[^a-z0-9]'), '')
        .trim();
  }

  static String _normalizeDeptKey(String raw) {
    return raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '').trim();
  }

  static List<RoutineSlot> filterRoutinesForStudent(
    List<Map<String, dynamic>> rawRows, {
    String? sectionName,
    String? departmentName,
    String? departmentCode,
    String? semesterName,
    List<Map<String, dynamic>> advisingSubmissions = const [],
  }) {
    final advisedSectionByCourse = <String, String>{};
    for (final rawSub in advisingSubmissions) {
      final st = (rawSub['status'] ?? '').toString().trim().toLowerCase();
      if (st != 'approved' && st != 'submitted') continue;
      final parsed = AdvisingSubmission.fromSupabase(rawSub);
      for (final item in parsed.items) {
        final normCode = AdvisingEngine.normalizeCourseCode(item.courseCode);
        if (normCode.isEmpty) continue;
        final secPart = item.sectionId.contains('-sec-')
            ? item.sectionId.split('-sec-').last
            : item.sectionId;
        final secSlug = AdvisingEngine.deriveSectionSlug(secPart);
        if (secSlug.isNotEmpty) {
          advisedSectionByCourse[normCode] = secSlug;
        }
      }
    }

    final studentSec = (sectionName ?? '').trim();
    final studentSecSlug = studentSec.isNotEmpty
        ? AdvisingEngine.deriveSectionSlug(studentSec)
        : '';

    final normDeptName = _normalizeDeptKey(departmentName ?? '');
    final normDeptCode = _normalizeDeptKey(departmentCode ?? '');
    final hasDeptFilter =
        (normDeptName.isNotEmpty && normDeptName != 'general') ||
            normDeptCode.isNotEmpty;
    final normSem = _normalizeSemesterKey(semesterName ?? '');

    final filtered = <RoutineSlot>[];
    for (final row in rawRows) {
      final slot = RoutineSlot.fromSupabase(row);
      final normCode = AdvisingEngine.normalizeCourseCode(slot.courseCode);

      // Loose department filter (unless explicitly advised into the course)
      if (hasDeptFilter && !advisedSectionByCourse.containsKey(normCode)) {
        final rowDept = _normalizeDeptKey(
          (row['department_name'] ?? '').toString(),
        );
        final rowDeptCode = _normalizeDeptKey(
          (row['department_code'] ?? '').toString(),
        );
        final hasRowDept = rowDept.isNotEmpty || rowDeptCode.isNotEmpty;
        if (hasRowDept) {
          final matchesName =
              normDeptName.isNotEmpty && (rowDept == normDeptName || rowDeptCode == normDeptName);
          final matchesCode =
              normDeptCode.isNotEmpty && (rowDept == normDeptCode || rowDeptCode == normDeptCode || rowDept.contains(normDeptCode));
          final coursePrefix = normCode.split('-').first.toLowerCase();
          final matchesPrefix =
              normDeptCode.isNotEmpty && coursePrefix == normDeptCode;
          if (!matchesName && !matchesCode && !matchesPrefix) continue;
        }
      }

      // Loose semester filter (unless explicitly advised into the course)
      if (normSem.isNotEmpty && !advisedSectionByCourse.containsKey(normCode)) {
        final rowSem = _normalizeSemesterKey(
          (row['semester_name'] ?? '').toString(),
        );
        if (rowSem.isNotEmpty && rowSem != normSem) continue;
      }

      final rawSec = (row['section'] ?? '').toString().trim();
      final rowSecSlug =
          rawSec.isNotEmpty ? AdvisingEngine.deriveSectionSlug(rawSec) : '';

      final advisedSlug = advisedSectionByCourse[normCode];
      if (advisedSlug != null && advisedSlug.isNotEmpty) {
        if (rowSecSlug.isNotEmpty && rowSecSlug != advisedSlug) continue;
      } else if (studentSecSlug.isNotEmpty &&
          rowSecSlug.isNotEmpty &&
          rowSecSlug != 'general' &&
          rowSecSlug != studentSecSlug) {
        continue;
      }
      filtered.add(slot);
    }
    return filtered;
  }

  @override
  State<RoutineScreen> createState() => _RoutineScreenState();
}

class _RoutineScreenState extends State<RoutineScreen> {
  int _selectedDayOfWeek = 4; // Defaults to Thursday
  int _weekOffset = 0; // 0 = current week, -1 = last week, +1 = next week
  int _modeIndex = 0; // 0 = Classes, 1 = Peer Circles
  bool _hasUserSelectedDay = false;

  late final List<_StudyCircleItem> _studyCircles;
  List<RoutineSlot> _liveRoutines = const [];
  List<Map<String, dynamic>> _swapRequests = [];
  List<Map<String, dynamic>> _attendanceRecords = const [];
  List<Map<String, dynamic>> _liveSessions = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _swapsSub;
  bool _isLoading = false;

  DateTime _currentWeekSunday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today.subtract(Duration(days: today.weekday % 7)).add(Duration(days: _weekOffset * 7));
  }

  List<_DayInfo> _buildDays(List<String> weeklyHolidays) {
    final sunday = _currentWeekSunday();
    final isLive = SupabaseService.instance.isLiveMode;
    final sourceSlots = isLive ? _liveRoutines : MockData.todayRoutine;
    final activeIndices = BdCalendar.getActiveWorkingDayIndices(weeklyHolidays);
    final dayIndices = <int>{
      ...activeIndices,
      if (isLive) ...sourceSlots.map((r) => r.dayOfWeek),
    }.toList()
      ..sort();
    if (dayIndices.isEmpty) {
      dayIndices.addAll(BdCalendar.defaultWorkingDayIndices);
    }
    return [
      for (final dayIdx in dayIndices)
        _DayInfo(
          dayOfWeek: dayIdx,
          dayName: BdCalendar.fullDayName(dayIdx),
          shortName: BdCalendar.shortDayName(dayIdx),
          dateNumber: sunday.add(Duration(days: dayIdx)).day,
          date: sunday.add(Duration(days: dayIdx)),
          classCount: sourceSlots.where((r) => r.dayOfWeek == dayIdx).length,
        ),
    ];
  }

  @override
  void initState() {
    super.initState();
    _studyCircles = [];

    final todayIdx = DateTime.now().weekday % 7;
    final active = BdCalendar.getActiveWorkingDayIndices(
      SupabaseService.instance.weeklyHolidays,
    );
    _selectedDayOfWeek = active.contains(todayIdx)
        ? todayIdx
        : (active.isNotEmpty ? active.first : 0);

    if (SupabaseService.instance.isLiveMode) {
      _loadLiveRoutine();
    }
  }

  Future<void> _loadLiveRoutine() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        supabase.fetchClassRoutines(),
        supabase.fetchSectionSwapRequests(studentProfileId: uid),
        supabase.fetchAdvisingSubmissions(studentProfileId: uid),
        supabase.fetchSystemSettings(),
      ]);
      List<Map<String, dynamic>> attRows = const [];
      List<Map<String, dynamic>> liveSessRows = const [];
      try {
        final extra = await Future.wait<List<Map<String, dynamic>>>([
          supabase.fetchAttendanceRecords(studentProfileId: uid),
          supabase.fetchAttendanceSessions(activeOnly: true),
        ]);
        attRows = extra[0];
        liveSessRows = extra[1];
      } catch (_) {}
      if (!mounted) return;
      final rows = results[0] as List<Map<String, dynamic>>;
      final swaps = results[1] as List<Map<String, dynamic>>;
      final advisingSubs = results[2] as List<Map<String, dynamic>>;
      final loaded = RoutineScreen.filterRoutinesForStudent(
        rows,
        sectionName: user.sectionName,
        departmentName: user.department,
        departmentCode: user.departmentCode,
        semesterName: user.semesterName,
        advisingSubmissions: advisingSubs,
      );
      setState(() {
        _liveRoutines = loaded;
        _swapRequests = List<Map<String, dynamic>>.from(swaps);
        _attendanceRecords = attRows;
        _liveSessions = liveSessRows;
        if (!_hasUserSelectedDay) {
          final todayIdx = DateTime.now().weekday % 7;
          final active = BdCalendar.getActiveWorkingDayIndices(
            supabase.weeklyHolidays,
          );
          final hasTodaySlot = loaded.any((r) => r.dayOfWeek == todayIdx);
          _selectedDayOfWeek = (active.contains(todayIdx) || hasTodaySlot)
              ? todayIdx
              : (active.isNotEmpty ? active.first : 0);
        }
      });

      unawaited(
        PushNotificationService.instance.scheduleClassReminders(
          loaded,
          role: UserRole.student,
          weeklyHolidays: supabase.weeklyHolidays,
        ),
      );

      _swapsSub?.cancel();
      _swapsSub = supabase
          .streamSectionSwapRequests(studentProfileId: uid)
          .listen((rows) {
        if (!mounted) return;
        setState(() => _swapRequests = rows);
      }, onError: (_) {});
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _swapsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ValueListenableBuilder<AdminSystemSettingsData>(
      valueListenable: SupabaseService.instance.systemSettingsNotifier,
      builder: (context, settings, _) {
        final days = _buildDays(settings.weeklyHolidays);
        final matchIdx =
            days.indexWhere((d) => d.dayOfWeek == _selectedDayOfWeek);
        final safeIdx = matchIdx >= 0 ? matchIdx : 0;
        final currentDay = days[safeIdx];
        final isLive = SupabaseService.instance.isLiveMode;
        final allSlots = isLive ? _liveRoutines : MockData.todayRoutine;
        final daySlots = allSlots
            .where((r) => r.dayOfWeek == currentDay.dayOfWeek)
            .toList();
        final dayHours = RoutineScreen.computeTotalHours(daySlots);

        return Scaffold(
          backgroundColor: colors.canvas,
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v < -300) {
                AppHaptics.selection();
                setState(() => _weekOffset += 1);
              } else if (v > 300) {
                AppHaptics.selection();
                setState(() => _weekOffset -= 1);
              }
            },
            child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: AppSpacing.md),
                    // 0. Week Range & Navigation Bar (Prev / Range / Today / Next)
                    _buildWeekNavigatorBar(colors, _currentWeekSunday()),
                    const SizedBox(height: AppSpacing.sm),
                    // 1. Weekday Pill Strip
                    _buildWeekdayPillStrip(colors, days, safeIdx, allSlots),
                    const SizedBox(height: AppSpacing.md),

                    // 2. Mode Switch: Classes vs Peer Circles
                    _buildModeSwitch(colors),
                    const SizedBox(height: AppSpacing.md),

                    // 3. Section Header
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              _modeIndex == 0
                                  ? '${currentDay.dayName}, ${RoutineScreen.formatMonthDay(currentDay.date)}'
                                  : 'Peer Study Circles',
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
                              _modeIndex == 0
                                  ? '${daySlots.length} Classes • ${dayHours.toStringAsFixed(1)} Hours'
                                  : '${_studyCircles.length} Active Circles',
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
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),

              // Content body based on mode
              if (_modeIndex == 0)
                _buildClassesSliverList(colors, daySlots, currentDay.date)
              else
                _buildPeerCirclesSliverList(colors),

              // Bottom clearance for the floating BottomNavBar (extendBody: true)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).bottom + 96,
                ),
              ),
            ],
          ),
          ),
        );
      },
    );
  }

  Widget _buildWeekNavigatorBar(AppColors colors, DateTime sunday) {
    final rangeLabel = RoutineScreen.formatWeekRange(sunday);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        children: [
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () {
                AppHaptics.selection();
                setState(() => _weekOffset -= 1);
              },
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.line),
                ),
                child: Icon(Icons.chevron_left_rounded, size: 22, color: colors.fg),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  rangeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (_weekOffset != 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _weekOffset < 0
                          ? '${_weekOffset.abs()} week${_weekOffset.abs() == 1 ? '' : 's'} ago'
                          : 'In $_weekOffset week${_weekOffset == 1 ? '' : 's'}',
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                  ),
              ],
            ),
          ),
          if (_weekOffset != 0) ...[
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: colors.brand,
              ),
              onPressed: () {
                AppHaptics.selection();
                final todayIdx = DateTime.now().weekday % 7;
                setState(() {
                  _weekOffset = 0;
                  _selectedDayOfWeek = todayIdx;
                  _hasUserSelectedDay = true;
                });
              },
              child: const Text('Today', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 4),
          ],
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () {
                AppHaptics.selection();
                setState(() => _weekOffset += 1);
              },
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.line),
                ),
                child: Icon(Icons.chevron_right_rounded, size: 22, color: colors.fg),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdayPillStrip(
    AppColors colors,
    List<_DayInfo> days,
    int safeIdx,
    List<RoutineSlot> allSlots,
  ) {
    Widget buildDayTile(int index, {double? fixedWidth}) {
      final day = days[index];
      final isSelected = index == safeIdx;
      final hasClasses = allSlots.any((r) => r.dayOfWeek == day.dayOfWeek);

      return Material(
        color: isSelected ? colors.brandFill : colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () {
            AppHaptics.selection();
            setState(() {
              _hasUserSelectedDay = true;
              _selectedDayOfWeek = day.dayOfWeek;
            });
          },
          child: Container(
            width: fixedWidth,
            height: 68,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: isSelected ? colors.brandFill : colors.line,
                width: 1.0,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  day.shortName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isSelected ? Colors.white70 : colors.fgMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${day.dateNumber}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.white : colors.fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                if (hasClasses)
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.white : colors.brand,
                      shape: BoxShape.circle,
                    ),
                  )
                else
                  const SizedBox(height: 4),
              ],
            ),
          ),
        ),
      );
    }

    if (days.length <= 6) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Row(
          children: [
            for (var i = 0; i < days.length; i++) ...[
              Expanded(child: buildDayTile(i)),
              if (i < days.length - 1) const SizedBox(width: AppSpacing.sm),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      height: 68,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        separatorBuilder: (context, index) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) => buildDayTile(index, fixedWidth: 58),
      ),
    );
  }

  Widget _buildModeSwitch(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: UcSegmentedTabs(
        tabs: const ['Classes', 'Peer Circles'],
        selectedIndex: _modeIndex,
        onSelected: (idx) => setState(() => _modeIndex = idx),
      ),
    );
  }

  void _openClassroomLink(RoutineSlot slot, AppColors colors) {
    final url = slot.meetingUrl;
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'No live classroom URL configured. Opening course materials.'),
        ),
      );
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MaterialsScreen(initialCourseCode: slot.courseCode),
        ),
      );
      return;
    }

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
                Text(
                  '${slot.courseCode} Classroom Link',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  slot.courseTitle,
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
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
                    url,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: colors.brand,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                UcButton(
                  label: 'Copy Classroom Link',
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  width: double.infinity,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: url));
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Classroom link copied to clipboard')),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSectionSwapSheet(AppColors colors, List<RoutineSlot> slots) {
    final sourceSlots = slots.isNotEmpty ? slots : _liveRoutines;
    final courseOptions = sourceSlots.map((s) => s.courseCode).toSet().toList();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return _SectionSwapSheet(
          colors: colors,
          courseOptions: courseOptions,
          onSubmittedLocal: (item) {
            setState(() => _swapRequests.insert(0, item));
          },
          onReloadLive: _loadLiveRoutine,
        );
      },
    );
  }

  Map<String, dynamic>? _findAttendanceForSlot(RoutineSlot slot, DateTime date) {
    final targetIso = RoutineScreen.formatIsoDate(date);
    final normCode = AdvisingEngine.normalizeCourseCode(slot.courseCode);
    for (final rec in _attendanceRecords) {
      final recCode = AdvisingEngine.normalizeCourseCode(
        (rec['course_code'] ?? '').toString(),
      );
      if (recCode != normCode) continue;
      final recDate = (rec['attendance_date'] ?? rec['date_str'] ?? '').toString();
      if (recDate.startsWith(targetIso)) return rec;
    }
    return null;
  }

  Map<String, dynamic>? _findLiveSessionForSlot(RoutineSlot slot, DateTime date) {
    final now = DateTime.now();
    if (date.year != now.year || date.month != now.month || date.day != now.day) {
      return null;
    }
    final normCode = AdvisingEngine.normalizeCourseCode(slot.courseCode);
    for (final s in _liveSessions) {
      if (s['is_live'] != true) continue;
      final sCode = AdvisingEngine.normalizeCourseCode(
        (s['course_code'] ?? '').toString(),
      );
      if (sCode == normCode) return s;
    }
    return null;
  }

  Widget _buildClassesSliverList(
    AppColors colors,
    List<RoutineSlot> slots,
    DateTime selectedDate,
  ) {
    if (_isLoading && slots.isEmpty) {
      return const UcSliverLoadingIndicator();
    }
    final selectedIso = RoutineScreen.formatIsoDate(selectedDate);
    final today = DateTime.now();
    final isPastOrToday = !selectedDate.isAfter(DateTime(today.year, today.month, today.day));

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          if (slots.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xl,
                ),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: colors.line),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(
                        Icons.event_available_outlined,
                        size: 22,
                        color: colors.fgMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm + 2),
                    Text(
                      'Free Day',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'No classes scheduled for this day.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: colors.fgMuted),
                    ),
                  ],
                ),
              ),
            )
          else
            ...slots.map((slot) {
              final attRec = isPastOrToday ? _findAttendanceForSlot(slot, selectedDate) : null;
              final attStatus = (attRec?['status'] ?? '').toString().toLowerCase();
              final liveSession = _findLiveSessionForSlot(slot, selectedDate);
              final isCorrectionEligible =
                  attStatus == 'absent' || attStatus == 'late';

              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: UcCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Wrap(
                              spacing: AppSpacing.xs,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  slot.courseCode,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: colors.brand,
                                  ),
                                ),
                                UcBadge(
                                  label: slot.isLab ? 'LAB' : 'THEORY',
                                  variant: slot.isLab
                                      ? UcBadgeVariant.warning
                                      : UcBadgeVariant.neutral,
                                ),
                                if (liveSession != null)
                                  const UcBadge(
                                    label: 'LIVE NOW',
                                    variant: UcBadgeVariant.success,
                                  )
                                else if (attStatus.isNotEmpty && attStatus != 'unscanned')
                                  UcBadge(
                                    label: attStatus.toUpperCase(),
                                    variant: switch (attStatus) {
                                      'present' => UcBadgeVariant.success,
                                      'late' => UcBadgeVariant.warning,
                                      'excused' => UcBadgeVariant.brand,
                                      _ => UcBadgeVariant.danger,
                                    },
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: colors.surface2,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.xs),
                                border: Border.all(
                                    color: colors.line, width: 1.0),
                              ),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: Padding(
                                        padding:
                                            const EdgeInsets.only(right: 3),
                                        child: Icon(Icons.location_on_outlined,
                                            size: 12, color: colors.fgMuted),
                                      ),
                                    ),
                                    TextSpan(
                                      text: slot.room,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: colors.fg,
                                      ),
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        slot.courseTitle,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.schedule,
                                  size: 15, color: colors.fgMuted),
                              const SizedBox(width: 5),
                              Text(
                                '${slot.startTime} – ${slot.endTime}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                          Text.rich(
                            TextSpan(
                              children: [
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 5),
                                    child: Icon(Icons.person_outline,
                                        size: 15, color: colors.fgMuted),
                                  ),
                                ),
                                TextSpan(
                                  text: slot.teacher,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (liveSession != null) ...[
                        UcButton(
                          label: 'Scan Attendance QR',
                          height: 44,
                          width: double.infinity,
                          icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                          onPressed: () {
                            AttendanceCheckInHelper.openQrScannerAndSubmit(
                              context: context,
                              preferredSessionId: (liveSession['id'] ?? '').toString(),
                              preferredCourseCode: slot.courseCode,
                              preferredCourseTitle: slot.courseTitle,
                              preferredInstructor: slot.teacher,
                              preferredRoom: slot.room,
                              onSuccess: _loadLiveRoutine,
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _buildQuickResourcePill(
                            'Course Materials',
                            Icons.description_outlined,
                            colors,
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => MaterialsScreen(
                                    initialCourseCode: slot.courseCode,
                                  ),
                                ),
                              );
                            },
                          ),
                          _buildQuickResourcePill(
                            'Classroom Link',
                            Icons.video_camera_front_outlined,
                            colors,
                            onTap: () => _openClassroomLink(slot, colors),
                          ),
                          if (isCorrectionEligible)
                            _buildQuickResourcePill(
                              'Request Correction',
                              Icons.edit_note_outlined,
                              colors,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => StudentAttendanceScreen(
                                      initialCourseCode: slot.courseCode,
                                      initialCorrectionDate: selectedIso,
                                    ),
                                  ),
                                ).then((_) {
                                  if (mounted) _loadLiveRoutine();
                                });
                              },
                            ),
                          if (slot.isLab)
                            _buildQuickResourcePill(
                              'Lab Manual',
                              Icons.code_outlined,
                              colors,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => MaterialsScreen(
                                      initialCourseCode: slot.courseCode,
                                      initialTypeFilter: 'Lab Manual',
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),

          // Section Swap Requests Card
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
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
                            'Section Swap Requests',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _swapRequests.isEmpty
                                ? 'No active requests · Need a different section?'
                                : '${_swapRequests.length} active request(s)',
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
                    UcButton(
                      label: 'Request Swap',
                      height: 38,
                      variant: UcButtonVariant.secondary,
                      onPressed: () => _showSectionSwapSheet(colors, slots),
                    ),
                  ],
                ),
                if (_swapRequests.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  ..._swapRequests.map((req) {
                    final status = (req['status'] ?? 'pending').toString();
                    final reqId = (req['id'] ?? '').toString();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: Border.all(color: colors.line),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${req['course_code']} • ${req['current_section']} → ${req['requested_slot']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.fg,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    (req['reason'] ?? '').toString(),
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
                            const SizedBox(width: 8),
                            UcBadge(
                              label: status.toUpperCase(),
                              variant: status == 'approved'
                                  ? UcBadgeVariant.success
                                  : status == 'rejected'
                                      ? UcBadgeVariant.danger
                                      : UcBadgeVariant.warning,
                            ),
                            if (status == 'pending')
                              IconButton(
                                style: ucDangerIconStyle(colors),
                                icon: const Icon(Icons.close, size: 16),
                                tooltip: 'Cancel Request',
                                onPressed: () async {
                                  if (SupabaseService.instance.isLiveMode) {
                                    await SupabaseService.instance
                                        .deleteSectionSwapRequest(reqId);
                                    await _loadLiveRoutine();
                                  } else {
                                    setState(() {
                                      _swapRequests.removeWhere(
                                          (item) => item['id'] == reqId);
                                    });
                                  }
                                },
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
          const SizedBox(height: AppSpacing.xxl),
        ]),
      ),
    );
  }

  Widget _buildQuickResourcePill(
    String label,
    IconData icon,
    AppColors colors, {
    VoidCallback? onTap,
  }) {
    return Material(
      color: colors.surface2,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: colors.brand),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPeerCirclesSliverList(AppColors colors) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          // Propose Slot CTA Banner
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            borderRadius: AppRadius.lg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colors.brandSoft,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(Icons.group_add, color: colors.brand, size: 24),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Organize a Study Session',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Reserve a discussion table or lab slot with peers',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                UcButton(
                  label: 'Propose Slot',
                  width: double.infinity,
                  height: 36,
                  onPressed: () => _showProposeStudySlotSheet(context, colors),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Study Circle Cards
          ..._studyCircles.map((circle) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: colors.brandSoft,
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                          ),
                          child: Text(
                            circle.courseCode,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.brand,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: colors.surface2,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            border: Border.all(color: colors.line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.people_outline,
                                  size: 13, color: colors.fgMuted),
                              const SizedBox(width: 4),
                              Text(
                                '${circle.currentPeers + (circle.isJoined ? 1 : 0)} / ${circle.maxPeers} Peers',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      circle.topic,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        Icon(Icons.schedule, size: 14, color: colors.fgMuted),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            circle.timeAndRoom,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.fgMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              UcAvatar(name: circle.host, size: 26),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Host: ${circle.host}',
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
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        UcButton(
                          label: circle.isJoined ? 'Joined ✓' : 'Join Circle',
                          variant: circle.isJoined
                              ? UcButtonVariant.secondary
                              : UcButtonVariant.primary,
                          height: 36,
                          onPressed: () {
                            AppHaptics.light();
                            setState(() {
                              circle.isJoined = !circle.isJoined;
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(circle.isJoined
                                    ? 'Joined "${circle.topic}"'
                                    : 'Left "${circle.topic}"'),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: AppSpacing.xxl),
        ]),
      ),
    );
  }

  void _showProposeStudySlotSheet(BuildContext context, AppColors colors) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return _ProposeStudySlotSheet(
          colors: colors,
          onPublished: (circle) {
            setState(() {
              _studyCircles.insert(0, circle);
            });
          },
        );
      },
    );
  }
}

class _SectionSwapSheet extends StatefulWidget {
  final AppColors colors;
  final List<String> courseOptions;
  final ValueChanged<Map<String, dynamic>> onSubmittedLocal;
  final Future<void> Function() onReloadLive;

  const _SectionSwapSheet({
    required this.colors,
    required this.courseOptions,
    required this.onSubmittedLocal,
    required this.onReloadLive,
  });

  @override
  State<_SectionSwapSheet> createState() => _SectionSwapSheetState();
}

class _SectionSwapSheetState extends State<_SectionSwapSheet> {
  String? _selectedCourse;
  late final TextEditingController _manualCourseCtrl;
  late final TextEditingController _currentSecCtrl;
  late final TextEditingController _targetSlotCtrl;
  late final TextEditingController _reasonCtrl;

  @override
  void initState() {
    super.initState();
    final user = AuthController.instance.user;
    _selectedCourse =
        widget.courseOptions.isNotEmpty ? widget.courseOptions.first : null;
    _manualCourseCtrl = TextEditingController();
    _currentSecCtrl = TextEditingController(text: user.sectionName ?? '');
    _targetSlotCtrl = TextEditingController();
    _reasonCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _manualCourseCtrl.dispose();
    _currentSecCtrl.dispose();
    _targetSlotCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final user = AuthController.instance.user;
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
              Text(
                'Request Section Swap',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Submit a formal routine swap request for faculty or admin review.',
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.courseOptions.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: widget.courseOptions.map((c) {
                    final isSel = _selectedCourse == c;
                    return ChoiceChip(
                      label: Text(c),
                      selected: isSel,
                      onSelected: (v) {
                        if (v) setState(() => _selectedCourse = c);
                      },
                      selectedColor: colors.brandSoft,
                    );
                  }).toList(),
                )
              else
                TextField(
                  controller: _manualCourseCtrl,
                  decoration: InputDecoration(
                    labelText: 'Course Code',
                    hintText: 'No scheduled courses. Enter course code',
                    filled: true,
                    fillColor: colors.surface2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _currentSecCtrl,
                decoration: InputDecoration(
                  labelText: 'Current Section',
                  hintText: 'e.g. Section A',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _targetSlotCtrl,
                decoration: InputDecoration(
                  labelText: 'Requested Section / Slot',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _reasonCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Reason',
                  hintText: 'e.g. Lab schedule conflict',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Submit Swap Request',
                width: double.infinity,
                onPressed: () async {
                  final courseCode =
                      (_selectedCourse ?? _manualCourseCtrl.text).trim();
                  if (courseCode.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please select or enter a course code.'),
                      ),
                    );
                    return;
                  }
                  final reason = _reasonCtrl.text.trim().isEmpty
                      ? 'Schedule conflict adjustment'
                      : _reasonCtrl.text.trim();
                  final supabase = SupabaseService.instance;
                  if (supabase.isLiveMode && supabase.client != null) {
                    final uid = supabase.currentUser?.id ?? user.id;
                    try {
                      await supabase.createSectionSwapRequest({
                        'student_profile_id': uid,
                        'student_id': user.studentId ?? user.campusId,
                        'student_name': user.name,
                        if (SupabaseService.isValidUuid(user.departmentId))
                          'department_id': user.departmentId,
                        'course_code': courseCode,
                        'current_section': _currentSecCtrl.text.trim(),
                        'requested_slot': _targetSlotCtrl.text.trim(),
                        'reason': reason,
                        'status': 'pending',
                      });
                      await widget.onReloadLive();
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(content: Text('Swap submit failed: $e')),
                        );
                      }
                      return;
                    }
                  } else {
                    widget.onSubmittedLocal({
                      'id': 'swap_${DateTime.now().millisecondsSinceEpoch}',
                      'course_code': courseCode,
                      'current_section': _currentSecCtrl.text.trim(),
                      'requested_slot': _targetSlotCtrl.text.trim(),
                      'reason': reason,
                      'status': 'pending',
                    });
                  }
                  if (!mounted) return;
                  Navigator.pop(this.context);
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                        content: Text('Section swap request submitted!')),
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

class _ProposeStudySlotSheet extends StatefulWidget {
  final AppColors colors;
  final ValueChanged<_StudyCircleItem> onPublished;

  const _ProposeStudySlotSheet({
    required this.colors,
    required this.onPublished,
  });

  @override
  State<_ProposeStudySlotSheet> createState() => _ProposeStudySlotSheetState();
}

class _ProposeStudySlotSheetState extends State<_ProposeStudySlotSheet> {
  static const List<({int dayOfWeek, String value, String label})>
      _candidateRoomOptions = [
    (
      dayOfWeek: 0,
      value: 'Online Study Meet (Sun)',
      label: 'Sunday 10:00 AM – Online Study Meet',
    ),
    (
      dayOfWeek: 3,
      value: 'Lab 4 (Available)',
      label: 'Wednesday 03:00 PM – Lab 4',
    ),
    (
      dayOfWeek: 4,
      value: 'Discussion Room 2',
      label: 'Thursday 04:00 PM – Discussion Room 2',
    ),
    (
      dayOfWeek: 4,
      value: 'Central Library Room 102',
      label: 'Thursday 05:00 PM – Library Room 102',
    ),
    (
      dayOfWeek: 5,
      value: 'Online Google Meet',
      label: 'Friday 10:00 AM – Online Meet',
    ),
    (
      dayOfWeek: 6,
      value: 'Seminar Room 201',
      label: 'Saturday 11:00 AM – Seminar Room 201',
    ),
  ];

  List<({int dayOfWeek, String value, String label})> get _roomOptions {
    final holidays = SupabaseService.instance.weeklyHolidays;
    final filtered = _candidateRoomOptions
        .where((o) => !BdCalendar.isHoliday(o.dayOfWeek, holidays))
        .toList();
    return filtered.isNotEmpty
        ? filtered
        : [_candidateRoomOptions[1]];
  }

  String _selectedCourse = '';
  final TextEditingController _courseController = TextEditingController();
  final TextEditingController _topicController = TextEditingController();
  late String _selectedRoom = _roomOptions.first.value;
  int _maxPeers = 6;

  @override
  void dispose() {
    _courseController.dispose();
    _topicController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.xl,
          right: AppSpacing.xl,
          top: AppSpacing.xl,
          bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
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
                  decoration: BoxDecoration(
                    color: colors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Propose Peer Study Circle',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Collaborate on coursework with enrolled classmates',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Target Course',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _courseController,
                onChanged: (v) => setState(() => _selectedCourse = v.trim()),
                decoration: InputDecoration(
                  hintText: 'Enter course code',
                  filled: true,
                  fillColor: colors.canvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: colors.line),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Session Topic',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _topicController,
                decoration: InputDecoration(
                  hintText: 'e.g. Exam Prep or Lab Exercise',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: colors.line),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Preferred Location / Slot',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _roomOptions.any((o) => o.value == _selectedRoom)
                    ? _selectedRoom
                    : _roomOptions.first.value,
                items: _roomOptions
                    .map(
                      (o) => DropdownMenuItem<String>(
                        value: o.value,
                        child: Text(
                          o.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedRoom = val);
                },
                decoration: InputDecoration(
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: colors.line),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Max Peers Capacity',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.fg,
                          ),
                        ),
                        Text(
                          'Recommended group size: 4 to 8 peers',
                          style: TextStyle(fontSize: 12, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: _maxPeers > 2
                            ? () => setState(() => _maxPeers--)
                            : null,
                      ),
                      Text(
                        '$_maxPeers',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: _maxPeers < 12
                            ? () => setState(() => _maxPeers++)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              UcButton(
                label: 'Publish Study Circle',
                width: double.infinity,
                onPressed: () {
                  AppHaptics.success();
                  widget.onPublished(
                    _StudyCircleItem(
                      id: 'sc-${DateTime.now().millisecondsSinceEpoch}',
                      courseCode: _selectedCourse.isEmpty ? 'General' : _selectedCourse,
                      topic: _topicController.text.trim().isEmpty
                          ? 'Group Study'
                          : _topicController.text.trim(),
                      timeAndRoom: _selectedRoom,
                      host: AuthController.instance.user.name.isNotEmpty
                          ? AuthController.instance.user.name
                          : 'Student',
                      currentPeers: 1,
                      maxPeers: _maxPeers,
                      isJoined: true,
                    ),
                  );
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Study Circle proposed successfully!'),
                    ),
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
