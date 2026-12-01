import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../auth/controllers/auth_controller.dart';
import 'materials_screen.dart';

class _DayInfo {
  final String dayName;
  final String shortName;
  final int dateNumber;
  final int classCount;

  const _DayInfo({
    required this.dayName,
    required this.shortName,
    required this.dateNumber,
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

  @override
  State<RoutineScreen> createState() => _RoutineScreenState();
}

class _RoutineScreenState extends State<RoutineScreen> {
  int _selectedDayIndex = 4; // Defaults to Thursday
  int _modeIndex = 0; // 0 = Classes, 1 = Peer Circles

  static const List<_DayInfo> _baseDays = [
    _DayInfo(dayName: 'Sunday', shortName: 'Sun', dateNumber: 18, classCount: 3),
    _DayInfo(dayName: 'Monday', shortName: 'Mon', dateNumber: 19, classCount: 4),
    _DayInfo(dayName: 'Tuesday', shortName: 'Tue', dateNumber: 20, classCount: 3),
    _DayInfo(dayName: 'Wednesday', shortName: 'Wed', dateNumber: 21, classCount: 4),
    _DayInfo(dayName: 'Thursday', shortName: 'Thu', dateNumber: 22, classCount: 3),
  ];

  late final List<_StudyCircleItem> _studyCircles;
  List<RoutineSlot> _liveRoutines = const [];
  List<Map<String, dynamic>> _swapRequests = [];
  StreamSubscription<List<Map<String, dynamic>>>? _swapsSub;
  bool _isLoading = false;

  List<_DayInfo> get _days {
    if (!SupabaseService.instance.isLiveMode) return _baseDays;
    final hasFriSat =
        _liveRoutines.any((r) => r.dayOfWeek == 5 || r.dayOfWeek == 6);
    final base = <_DayInfo>[
      for (int i = 0; i < _baseDays.length; i++)
        _DayInfo(
          dayName: _baseDays[i].dayName,
          shortName: _baseDays[i].shortName,
          dateNumber: _baseDays[i].dateNumber,
          classCount: _liveRoutines.where((r) => r.dayOfWeek == i).length,
        ),
      if (hasFriSat) ...[
        _DayInfo(
          dayName: 'Friday',
          shortName: 'Fri',
          dateNumber: 23,
          classCount: _liveRoutines.where((r) => r.dayOfWeek == 5).length,
        ),
        _DayInfo(
          dayName: 'Saturday',
          shortName: 'Sat',
          dateNumber: 24,
          classCount: _liveRoutines.where((r) => r.dayOfWeek == 6).length,
        ),
      ],
    ];
    return base;
  }

  @override
  void initState() {
    super.initState();
    _studyCircles = [
      _StudyCircleItem(
        id: 'sc-1',
        courseCode: 'CSE-3101',
        topic: 'Raft Consensus & Distributed Log Replication',
        timeAndRoom: 'Wednesday 03:00 PM – 04:30 PM (Lab 4 Available)',
        host: 'Tanvir Ahmed',
        currentPeers: 4,
        maxPeers: 6,
        isJoined: true,
      ),
      _StudyCircleItem(
        id: 'sc-2',
        courseCode: 'CSE-3205',
        topic: 'Microservices Architecture & gRPC Deep-Dive',
        timeAndRoom: 'Thursday 04:00 PM – 05:30 PM (Discussion Room 2)',
        host: 'Sadia Afrin',
        currentPeers: 5,
        maxPeers: 6,
      ),
      _StudyCircleItem(
        id: 'sc-3',
        courseCode: 'CSE-3102',
        topic: 'B-Tree Indexing & Query Optimization Workshop',
        timeAndRoom: 'Friday 10:00 AM – 11:30 AM (Online Meet)',
        host: 'Fahim Shahriar',
        currentPeers: 3,
        maxPeers: 5,
      ),
    ];

    if (SupabaseService.instance.isLiveMode) {
      _selectedDayIndex = DateTime.now().weekday % 7;
      if (_selectedDayIndex > 4) _selectedDayIndex = 0;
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
      final rows = await supabase.fetchClassRoutines(
        departmentName: user.department != 'General' ? user.department : null,
        semesterName: user.semesterName,
      );
      final swaps = await supabase.fetchSectionSwapRequests(studentProfileId: uid);
      if (!mounted) return;
      setState(() {
        _liveRoutines = rows.map(RoutineSlot.fromSupabase).toList();
        _swapRequests = List<Map<String, dynamic>>.from(swaps);
      });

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
    final days = _days;
    final safeIdx = _selectedDayIndex.clamp(0, days.length - 1);
    final currentDay = days[safeIdx];

    return Scaffold(
      backgroundColor: colors.canvas,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: AppSpacing.md),
                // 1. Weekday Pill Strip
                _buildWeekdayPillStrip(colors),
                const SizedBox(height: AppSpacing.md),

                // 2. Mode Switch: Classes vs Peer Circles
                _buildModeSwitch(colors),
                const SizedBox(height: AppSpacing.md),

                // 3. Section Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _modeIndex == 0
                              ? '${currentDay.dayName} Schedule'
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
                              ? '${currentDay.classCount} Classes • ${(currentDay.classCount * 1.5).toStringAsFixed(1)} Hours'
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
            _buildClassesSliverList(colors)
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
    );
  }

  Widget _buildWeekdayPillStrip(AppColors colors) {
    final days = _days;
    return SizedBox(
      height: 68,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        separatorBuilder: (context, index) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final day = days[index];
          final isSelected = index == _selectedDayIndex;

          return Material(
            color: isSelected ? colors.brand : colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () {
                AppHaptics.selection();
                setState(() => _selectedDayIndex = index);
              },
              child: Container(
                width: 58,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: isSelected ? colors.brand : colors.line,
                    width: 1.0,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      day.shortName,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isSelected ? Colors.white70 : colors.fgMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${day.dateNumber}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: isSelected ? Colors.white : colors.fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isSelected ? Colors.white : colors.brand,
                        shape: BoxShape.circle,
                      ),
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

  Widget _buildModeSwitch(AppColors colors) {
    final modes = ['Classes', 'Peer Circles'];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: colors.surface2,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.line, width: 1.0),
        ),
        child: Row(
          children: List.generate(modes.length, (idx) {
            final isSelected = _modeIndex == idx;
            return Expanded(
              child: GestureDetector(
                onTap: () {
                  AppHaptics.selection();
                  setState(() => _modeIndex = idx);
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: isSelected ? colors.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: isSelected
                        ? Border.all(color: colors.line, width: 1.0)
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    modes[idx],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? colors.fg : colors.fgMuted,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  void _openClassroomLink(RoutineSlot slot, AppColors colors) {
    final url = slot.meetingUrl;
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'No live classroom URL configured — opening course materials'),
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
      backgroundColor: colors.surface,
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
    final courseOptions = slots.map((s) => s.courseCode).toSet().toList();
    if (courseOptions.isEmpty) {
      courseOptions.addAll(const ['CSE-3101', 'CSE-3103', 'CSE-3102']);
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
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

  Widget _buildClassesSliverList(AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final slots = isLive
        ? _liveRoutines.where((r) => r.dayOfWeek == _selectedDayIndex).toList()
        : MockData.todayRoutine;

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          if (_isLoading && slots.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (slots.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'No classes scheduled for this day.',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
              ),
            )
          else
            ...slots.map((slot) {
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
                          Row(
                            mainAxisSize: MainAxisSize.min,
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
                              const SizedBox(width: AppSpacing.xs),
                              UcBadge(
                                label: slot.isLab ? 'LAB' : 'THEORY',
                                variant: slot.isLab
                                    ? UcBadgeVariant.warning
                                    : UcBadgeVariant.neutral,
                              ),
                            ],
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
                                        fontSize: 11,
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
                      child: Text(
                        'Section Swap Requests',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    UcButton(
                      label: 'Request Swap',
                      height: 34,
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
                                      fontSize: 11,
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
                                icon: Icon(Icons.close,
                                    size: 16, color: colors.danger),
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
                    fontSize: 11,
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
                              fontSize: 11,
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
                                  fontSize: 11,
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
      backgroundColor: colors.surface,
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
  late String _selectedCourse;
  late final TextEditingController _currentSecCtrl;
  late final TextEditingController _targetSlotCtrl;
  late final TextEditingController _reasonCtrl;

  @override
  void initState() {
    super.initState();
    final user = AuthController.instance.user;
    _selectedCourse = widget.courseOptions.first;
    _currentSecCtrl =
        TextEditingController(text: user.sectionName ?? 'Section A');
    _targetSlotCtrl = TextEditingController(text: 'Section B • 10:45 AM');
    _reasonCtrl = TextEditingController();
  }

  @override
  void dispose() {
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
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _currentSecCtrl,
                decoration: InputDecoration(
                  labelText: 'Current Section',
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
                        'course_code': _selectedCourse,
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
                      'course_code': _selectedCourse,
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
  String _selectedCourse = 'CSE-3101';
  final TextEditingController _topicController =
      TextEditingController(text: 'Distributed Storage Consensus');
  String _selectedRoom = 'Lab 4 (Available)';
  int _maxPeers = 6;

  @override
  void dispose() {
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
              Wrap(
                spacing: 8,
                children: ['CSE-3101', 'CSE-3102', 'CSE-3205'].map((c) {
                  final isSel = _selectedCourse == c;
                  return ChoiceChip(
                    label: Text(c),
                    selected: isSel,
                    onSelected: (val) {
                      if (val) setState(() => _selectedCourse = c);
                    },
                    selectedColor: colors.brandSoft,
                    labelStyle: TextStyle(
                      color: isSel ? colors.brand : colors.fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  );
                }).toList(),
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
                initialValue: _selectedRoom,
                items: const [
                  DropdownMenuItem(
                    value: 'Lab 4 (Available)',
                    child: Text(
                      'Wednesday 03:00 PM – Lab 4',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'Discussion Room 2',
                    child: Text(
                      'Thursday 04:00 PM – Discussion Room 2',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'Central Library Room 102',
                    child: Text(
                      'Thursday 05:00 PM – Library Room 102',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'Online Google Meet',
                    child: Text(
                      'Friday 10:00 AM – Online Meet',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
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
                          style: TextStyle(fontSize: 11, color: colors.fgMuted),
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
                      courseCode: _selectedCourse,
                      topic: _topicController.text.trim().isEmpty
                          ? 'Group Study'
                          : _topicController.text.trim(),
                      timeAndRoom: _selectedRoom,
                      host: 'Tanvir Ahmed',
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
