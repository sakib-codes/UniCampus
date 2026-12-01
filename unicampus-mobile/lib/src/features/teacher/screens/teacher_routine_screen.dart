import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherRoutineScreen extends StatefulWidget {
  final bool embedded;

  const TeacherRoutineScreen({super.key, this.embedded = false});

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
  List<RoutineSlot> _slots = List.from(MockData.todayRoutine);
  List<Map<String, dynamic>> _swapRequests = [
    {
      'id': 'swap_demo_1',
      'student_name': 'Naimur Rahman',
      'student_id': '2023-1-60-022',
      'course_code': 'CSE-3101',
      'current_section': 'Section A',
      'requested_slot': 'Section B • 10:45 AM',
      'reason': 'Lab overlap with CSE-3102',
      'status': 'pending',
    },
  ];
  StreamSubscription<List<Map<String, dynamic>>>? _swapsSub;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _slots = [];
      _swapRequests = [];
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
        final all = await supabase.fetchClassRoutines();
        final lowerName = user.name.toLowerCase();
        routines = all
            .where((r) => (r['teacher_name'] ?? '')
                .toString()
                .toLowerCase()
                .contains(lowerName))
            .toList();
      }
      final swaps = await supabase.fetchSectionSwapRequests();
      if (!mounted) return;
      setState(() {
        _slots = routines.map(RoutineSlot.fromSupabase).toList();
        _swapRequests = List<Map<String, dynamic>>.from(swaps);
      });

      _swapsSub?.cancel();
      _swapsSub = supabase.streamSectionSwapRequests().listen((rows) {
        if (!mounted) return;
        setState(() => _swapRequests = rows);
      }, onError: (_) {});
    } catch (_) {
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
    final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;

    if (supabase.isLiveMode && supabase.client != null) {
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

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Faculty Master Routine'),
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
                    'Faculty Master Routine',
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
                    'Weekly teaching slots & assigned rooms',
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
          const SizedBox(height: AppSpacing.lg),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (filteredSlots.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: UcEmptyState.card(
                icon: Icons.event_available_outlined,
                title: 'No teaching slots for this day filter.',
                subtitle: 'Select another day above to view scheduled classes.',
              ),
            )
          else
            ...filteredSlots.map((slot) {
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
                          UcBadge(
                            label: slot.isLab ? 'LAB' : 'THEORY',
                            variant: slot.isLab
                                ? UcBadgeVariant.warning
                                : UcBadgeVariant.neutral,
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
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(44, 44),
                              ),
                              onPressed: () =>
                                  _handleSwapDecision(idx, 'approved'),
                              child: const Text('Approve'),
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
  }
}
