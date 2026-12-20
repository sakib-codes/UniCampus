import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../core/models/bd_calendar.dart';
import '../../../core/models/system_config.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../student/screens/routine_screen.dart';

class AdminRoutineScreen extends StatefulWidget {
  final bool embedded;

  const AdminRoutineScreen({super.key, this.embedded = false});

  /// Parses time strings like `'09:00 AM'`, `'01:30 PM'`, `'13:30'`, or `'01:30'`
  /// (applying 12h afternoon normalization for `01:00–06:59` when AM/PM is omitted)
  /// into minutes since midnight. Returns `null` if invalid.
  static int? parseTimeMinutes(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim().toUpperCase();
    if (trimmed.isEmpty) return null;
    final match = RegExp(r'^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$').firstMatch(trimmed);
    if (match == null) return null;
    var hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    final meridiem = match.group(3);
    if (hour == null || minute == null || minute < 0 || minute > 59) {
      return null;
    }
    if (meridiem != null) {
      if (hour < 1 || hour > 12) return null;
      if (meridiem == 'AM') {
        if (hour == 12) hour = 0;
      } else {
        if (hour != 12) hour += 12;
      }
    } else {
      if (hour < 0 || hour > 23) return null;
      if (hour >= 1 && hour <= 6) {
        hour += 12;
      }
    }
    return hour * 60 + minute;
  }

  /// Detects same-day overlapping room or faculty assignments across routine slots.
  static List<Map<String, dynamic>> detectRoutineConflicts(
    List<Map<String, dynamic>> slots,
  ) {
    final byDay = <int, List<Map<String, dynamic>>>{};
    for (final slot in slots) {
      final day = _normalizeDayOfWeek(slot['day_of_week'] ?? slot['day']);
      byDay.putIfAbsent(day, () => <Map<String, dynamic>>[]).add(slot);
    }

    final conflicts = <Map<String, dynamic>>[];
    for (final entry in byDay.entries) {
      final list = entry.value;
      for (var i = 0; i < list.length; i++) {
        final a = list[i];
        final aStart = parseTimeMinutes(a['start_time']?.toString());
        final aEnd = parseTimeMinutes(a['end_time']?.toString());
        if (aStart == null || aEnd == null || aEnd <= aStart) continue;

        final aRoom = (a['room'] ?? '').toString().trim().toLowerCase();
        final aTeacherId = (a['teacher_id'] ?? '').toString().trim();
        final aTeacherName =
            (a['teacher_name'] ?? '').toString().trim().toLowerCase();

        for (var j = i + 1; j < list.length; j++) {
          final b = list[j];
          final bStart = parseTimeMinutes(b['start_time']?.toString());
          final bEnd = parseTimeMinutes(b['end_time']?.toString());
          if (bStart == null || bEnd == null || bEnd <= bStart) continue;

          if (!(aStart < bEnd && bStart < aEnd)) continue;

          final bRoom = (b['room'] ?? '').toString().trim().toLowerCase();
          final bTeacherId = (b['teacher_id'] ?? '').toString().trim();
          final bTeacherName =
              (b['teacher_name'] ?? '').toString().trim().toLowerCase();

          final roomOverlap = aRoom.isNotEmpty && aRoom == bRoom;
          final teacherOverlap =
              (aTeacherId.isNotEmpty && bTeacherId.isNotEmpty)
                  ? aTeacherId == bTeacherId
                  : (aTeacherName.isNotEmpty && aTeacherName == bTeacherName);

          if (!roomOverlap && !teacherOverlap) continue;

          conflicts.add(<String, dynamic>{
            'day_of_week': entry.key,
            'type': (roomOverlap && teacherOverlap)
                ? 'Room & Faculty Conflict'
                : (roomOverlap ? 'Room Conflict' : 'Faculty Conflict'),
            'room': (a['room'] ?? '').toString(),
            'teacher': (a['teacher_name'] ?? '').toString(),
            'slot_a':
                '${a['subject_code'] ?? a['courseCode'] ?? 'Course A'} (${a['start_time']}–${a['end_time']})',
            'slot_b':
                '${b['subject_code'] ?? b['courseCode'] ?? 'Course B'} (${b['start_time']}–${b['end_time']})',
          });
        }
      }
    }
    return conflicts;
  }

  static int _normalizeDayOfWeek(dynamic raw) {
    return BdCalendar.normalizeDayIndex(raw, fallback: 4);
  }

  @override
  State<AdminRoutineScreen> createState() => _AdminRoutineScreenState();
}

class _AdminRoutineScreenState extends State<AdminRoutineScreen> {
  static const List<String> _dayNames = BdCalendar.fullDayNames;

  late List<Map<String, dynamic>> _slots;
  late List<Map<String, dynamic>> _swapRequests;
  List<Map<String, dynamic>> _departments = const [
    {'id': 'dept_cse', 'code': 'CSE', 'name': 'Computer Science & Engineering'},
    {'id': 'dept_bba', 'code': 'BBA', 'name': 'Business Administration'},
  ];
  List<Map<String, dynamic>> _facultyProfiles = const [];
  List<Map<String, dynamic>>? _lastConflicts;
  String _selectedDeptFilter = 'all';
  int _weekOffset = 0;
  bool _isLoading = false;
  StreamSubscription<List<Map<String, dynamic>>>? _swapsSub;

  DateTime _currentWeekSunday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today
        .subtract(Duration(days: today.weekday % 7))
        .add(Duration(days: _weekOffset * 7));
  }

  bool _slotMatchesFilter(Map<String, dynamic> row, String filterId) {
    if (filterId == 'all' || _isDeptAdmin) return true;
    Map<String, dynamic>? dept;
    for (final d in _departments) {
      if ((d['id'] ?? '').toString() == filterId) {
        dept = d;
        break;
      }
    }
    if (dept == null) return true;
    final dId = (dept['id'] ?? '').toString();
    final dName = (dept['name'] ?? '').toString().trim().toLowerCase();
    final dCode = (dept['code'] ?? '').toString().trim().toLowerCase();

    final rowDeptId = (row['department_id'] ?? '').toString();
    if (rowDeptId.isNotEmpty && rowDeptId == dId) return true;
    final rowDeptName = (row['department_name'] ?? '').toString().trim().toLowerCase();
    if (rowDeptName.isNotEmpty &&
        ((dName.isNotEmpty && rowDeptName == dName) ||
            (dCode.isNotEmpty && rowDeptName == dCode))) {
      return true;
    }
    final subjCode = (row['subject_code'] ?? row['course_code'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (dCode.isNotEmpty && subjCode.startsWith('$dCode-')) return true;

    final teacherId = (row['teacher_id'] ?? '').toString().trim();
    if (teacherId.isNotEmpty) {
      for (final f in _facultyProfiles) {
        if ((f['id'] ?? '').toString() == teacherId &&
            (f['department_id'] ?? '').toString() == dId) {
          return true;
        }
      }
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _slots = [];
    _swapRequests = [];
    _departments = const [];

    if (SupabaseService.instance.isLiveMode) {
      _initLiveRoutine();
    }
  }

  bool get _isDeptAdmin {
    final u = AuthController.instance.user;
    return u.adminRole?.trim().toLowerCase() == 'dept_admin' &&
        (u.departmentId ?? '').isNotEmpty;
  }

  bool _matchesDeptSlot(Map<String, dynamic> row) {
    if (!_isDeptAdmin) return true;
    final u = AuthController.instance.user;
    final scopedId = u.departmentId ?? '';
    final scopedCode = (u.departmentCode ?? '').trim().toLowerCase();
    final scopedName = u.department.trim().toLowerCase();
    final rowId = (row['department_id'] ?? '').toString();
    if (rowId.isNotEmpty) return rowId == scopedId;
    final rowDept = (row['department_name'] ?? '').toString().trim().toLowerCase();
    if (rowDept.isNotEmpty) {
      return (scopedName.isNotEmpty && rowDept == scopedName) ||
          (scopedCode.isNotEmpty && rowDept == scopedCode);
    }
    final subj = (row['subject_code'] ?? row['course_code'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (scopedCode.isNotEmpty && subj.contains('-')) {
      return subj.startsWith('$scopedCode-');
    }
    return false;
  }

  Future<void> _initLiveRoutine() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _swapsSub?.cancel();
    _swapsSub = supabase.streamSectionSwapRequests().listen((rows) {
      if (!mounted) return;
      setState(() => _swapRequests = rows.where(_matchesDeptSlot).toList());
    }, onError: (_) {});

    await _loadLiveRoutine();
  }

  Future<void> _loadLiveRoutine() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        supabase.fetchClassRoutines(),
        supabase.fetchSectionSwapRequests(),
        supabase.fetchDepartments(),
        supabase.fetchAllProfiles(),
      ]);
      if (!mounted) return;
      final isDeptAdmin = _isDeptAdmin;
      final scopedDeptId = AuthController.instance.user.departmentId ?? '';
      setState(() {
        _slots = results[0].where(_matchesDeptSlot).toList();
        _swapRequests = results[1].where(_matchesDeptSlot).toList();
        if (results[2].isNotEmpty) {
          _departments = isDeptAdmin
              ? results[2]
                  .where((d) => (d['id'] ?? '').toString() == scopedDeptId)
                  .toList()
              : results[2];
        }
        _facultyProfiles = results[3].where((p) {
          final role = (p['role'] ?? '').toString().toLowerCase();
          if (role != 'teacher' && role != 'faculty') return false;
          if (isDeptAdmin) {
            return (p['department_id'] ?? '').toString() == scopedDeptId;
          }
          return true;
        }).toList();
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _runConflictAudit() {
    final conflicts = AdminRoutineScreen.detectRoutineConflicts(_slots);
    setState(() => _lastConflicts = conflicts);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          conflicts.isEmpty
              ? 'Audit complete: 0 room collisions detected'
              : 'Audit found ${conflicts.length} routine conflict(s)',
        ),
      ),
    );
  }

  void _openAddSlotSheet(AppColors colors) {
    pushFormScreen<void>(
      context,
      title: 'Allocate Routine Slot',
      builder: (ctx) {
        return _AddRoutineSlotSheet(
          colors: colors,
          departments: _departments,
          facultyProfiles: _facultyProfiles,
          isDeptAdmin: _isDeptAdmin,
          onDemoSaved: (slot) {
            setState(() => _slots.insert(0, slot));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Added slot ${slot['subject_code']}')),
            );
          },
          onLiveSaved: () async {
            await _loadLiveRoutine();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Routine slot saved')),
            );
          },
        );
      },
    );
  }

  Future<void> _deleteSlot(Map<String, dynamic> slot) async {
    if (!_matchesDeptSlot(slot)) return;
    final id = (slot['id'] ?? '').toString();
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.deleteClassRoutine(id);
        final adminUid =
            supabase.currentUser?.id ?? AuthController.instance.user.id;
        await supabase.insertAuditLog({
          'category': 'Routine',
          'title': 'Deleted Routine Slot',
          'description':
              'Removed ${slot['subject_code']} in ${slot['room']}',
          if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
          'actor_name': AuthController.instance.user.name,
        });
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
      _slots.removeWhere((s) => s['id'] == id);
    });
  }

  Future<void> _handleSwapDecision(int index, String status) async {
    final req = _swapRequests[index];
    if (!_matchesDeptSlot(req)) return;
    final id = (req['id'] ?? '').toString();
    final supabase = SupabaseService.instance;
    final adminUid =
        supabase.currentUser?.id ?? AuthController.instance.user.id;

    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.updateSectionSwapRequestStatus(
          id: id,
          status: status,
          reviewedBy: adminUid,
          reviewerNote:
              status == 'approved' ? 'Approved by Registrar' : 'Declined by Registrar',
        );
        await supabase.insertAuditLog({
          'category': 'Routine',
          'title': 'Reviewed Section Swap Request',
          'description':
              '${status.toUpperCase()} ${req['course_code']} swap for ${req['student_name']}',
          if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
          'actor_name': AuthController.instance.user.name,
        });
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
      _swapRequests[index] = {..._swapRequests[index], 'status': status};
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
    final sunday = _currentWeekSunday();
    final visibleSlots =
        _slots.where((s) => _slotMatchesFilter(s, _selectedDeptFilter)).toList();

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Master Routine & Room Allocation'),
            ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          widget.embedded ? 96 : AppSpacing.lg,
        ),
        children: [
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Room & Timetable Allocation',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Detect room & faculty conflicts and manage campus timetable slots',
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    UcButton(
                      label: 'Audit Routine Conflicts',
                      icon: const Icon(Icons.check_circle_outline, size: 16),
                      height: 44,
                      onPressed: _runConflictAudit,
                    ),
                    UcButton(
                      label: '+ Add Slot',
                      variant: UcButtonVariant.outline,
                      height: 44,
                      onPressed: () => _openAddSlotSheet(colors),
                    ),
                  ],
                ),
                if (_lastConflicts != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: _lastConflicts!.isEmpty
                          ? colors.successSoft
                          : colors.dangerSoft,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _lastConflicts!.isEmpty
                              ? '0 room or faculty collisions detected across ${_slots.length} slots.'
                              : '${_lastConflicts!.length} collision(s) detected:',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _lastConflicts!.isEmpty
                                ? colors.success
                                : colors.danger,
                          ),
                        ),
                        ..._lastConflicts!.take(4).map(
                              (c) => Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '• ${c['type']}: ${c['slot_a']} vs ${c['slot_b']} (${c['room']})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fg,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_isLoading) ...[
            const SizedBox(height: AppSpacing.md),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: AppSpacing.md),
          // Week Navigator Bar
          Row(
            children: [
              Material(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: () => setState(() => _weekOffset -= 1),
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
                child: Text(
                  RoutineScreen.formatWeekRange(sunday),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (_weekOffset != 0)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => setState(() => _weekOffset = 0),
                  child: const Text('Today', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              const SizedBox(width: 4),
              Material(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: () => setState(() => _weekOffset += 1),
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
          if (!_isDeptAdmin && _departments.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedDeptFilter == 'all' ||
                      _departments.any((d) => (d['id'] ?? '').toString() == _selectedDeptFilter)
                  ? _selectedDeptFilter
                  : 'all',
              decoration: InputDecoration(
                labelText: 'Filter by Department',
                filled: true,
                fillColor: colors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: BorderSide(color: colors.line),
                ),
              ),
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All Departments')),
                ..._departments.map(
                  (d) => DropdownMenuItem(
                    value: (d['id'] ?? '').toString(),
                    child: Text(
                      '${d['code'] ?? ''} · ${d['name'] ?? ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _selectedDeptFilter = v);
              },
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Active Classrooms & Scheduled Slots (${visibleSlots.length})',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ...visibleSlots.map((slot) {
            final dayIdx =
                AdminRoutineScreen._normalizeDayOfWeek(slot['day_of_week']);
            final dayLabel = _dayNames[dayIdx];
            final slotDate = sunday.add(Duration(days: dayIdx));
            final isHoliday = BdCalendar.isHoliday(
              dayIdx,
              SupabaseService.instance.weeklyHolidays,
            );
            final room = (slot['room'] ?? 'TBA').toString();
            final code = (slot['subject_code'] ?? 'COURSE').toString();
            final time =
                '${slot['start_time'] ?? '--'} – ${slot['end_time'] ?? '--'}';

            return Padding(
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
                            room,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$code • $dayLabel, ${RoutineScreen.formatMonthDay(slotDate)} • $time',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                      label: isHoliday ? 'HOLIDAY' : 'OCCUPIED',
                      variant: isHoliday
                          ? UcBadgeVariant.warning
                          : UcBadgeVariant.success,
                    ),
                    IconButton(
                      tooltip: 'Delete Slot',
                      style: ucDangerIconStyle(colors),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () => _deleteSlot(slot),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Section Swap Requests',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_swapRequests.isEmpty)
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                'No section swap requests in queue.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
            )
          else
            ...List.generate(_swapRequests.length, (idx) {
              final req = _swapRequests[idx];
              final status = (req['status'] ?? 'pending').toString();
              final isPending = status == 'pending';
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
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
  }
}

class _AddRoutineSlotSheet extends StatefulWidget {
  final AppColors colors;
  final List<Map<String, dynamic>> departments;
  final List<Map<String, dynamic>> facultyProfiles;
  final bool isDeptAdmin;
  final ValueChanged<Map<String, dynamic>> onDemoSaved;
  final Future<void> Function() onLiveSaved;

  const _AddRoutineSlotSheet({
    required this.colors,
    required this.departments,
    this.facultyProfiles = const [],
    this.isDeptAdmin = false,
    required this.onDemoSaved,
    required this.onLiveSaved,
  });

  @override
  State<_AddRoutineSlotSheet> createState() => _AddRoutineSlotSheetState();
}

class _AddRoutineSlotSheetState extends State<_AddRoutineSlotSheet> {
  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _roomCtrl = TextEditingController();
  final TextEditingController _startCtrl = TextEditingController();
  final TextEditingController _endCtrl = TextEditingController();
  final TextEditingController _teacherCtrl = TextEditingController();
  final TextEditingController _semesterCtrl = TextEditingController(text: '1st Semester');
  final TextEditingController _sectionCtrl = TextEditingController();
  final TextEditingController _meetingUrlCtrl = TextEditingController();
  late int _dayOfWeek;
  late String _departmentName;
  String? _selectedTeacherId;
  bool _isLab = false;
  bool _saving = false;

  static const _dayLabels = BdCalendar.fullDayNames;

  int get _slotMinutes =>
      AdminSystemSettingsData.clampClassSlotDuration(
        SupabaseService.instance.classSlotDurationMinutes,
      );

  int get _effectiveDurationMinutes => _isLab ? _slotMinutes * 2 : _slotMinutes;

  void _recomputeEndTime() {
    final start = _startCtrl.text.trim().isEmpty
        ? '08:30 AM'
        : _startCtrl.text.trim();
    _endCtrl.text = AdminSystemSettingsData.computeEndTimeFromStart(
      start,
      _effectiveDurationMinutes,
    );
  }

  void _detectLabFromCourseText() {
    final combined = '${_codeCtrl.text} ${_titleCtrl.text}'.toLowerCase();
    final looksLab = combined.contains('lab') ||
        combined.contains('sessional') ||
        combined.contains('practical');
    if (looksLab != _isLab) {
      setState(() {
        _isLab = looksLab;
        _recomputeEndTime();
      });
    }
  }

  Future<void> _pickTime(TextEditingController ctrl, {bool isStart = false}) async {
    final now = TimeOfDay.now();
    final picked = await showTimePicker(context: context, initialTime: now);
    if (picked == null || !mounted) return;
    final h12 = picked.hourOfPeriod == 0 ? 12 : picked.hourOfPeriod;
    final mm = picked.minute.toString().padLeft(2, '0');
    final hh = h12.toString().padLeft(2, '0');
    final mer = picked.period == DayPeriod.am ? 'AM' : 'PM';
    setState(() {
      ctrl.text = '$hh:$mm $mer';
      if (isStart) _recomputeEndTime();
    });
  }

  @override
  void initState() {
    super.initState();
    final activeDays = BdCalendar.getActiveWorkingDayIndices(
      SupabaseService.instance.weeklyHolidays,
    );
    _dayOfWeek = activeDays.isNotEmpty ? activeDays.first : 0;
    _startCtrl.text = '08:30 AM';
    _recomputeEndTime();
    _codeCtrl.addListener(_detectLabFromCourseText);
    _titleCtrl.addListener(_detectLabFromCourseText);
    final u = AuthController.instance.user;
    final fallbackDept = u.department;
    _departmentName = widget.isDeptAdmin
        ? (fallbackDept.trim().isNotEmpty
            ? fallbackDept
            : (u.departmentCode ?? 'Department'))
        : (widget.departments.isNotEmpty
            ? (widget.departments.first['name'] ?? fallbackDept).toString()
            : fallbackDept);
  }

  @override
  void dispose() {
    _codeCtrl.removeListener(_detectLabFromCourseText);
    _titleCtrl.removeListener(_detectLabFromCourseText);
    _codeCtrl.dispose();
    _titleCtrl.dispose();
    _roomCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _teacherCtrl.dispose();
    _semesterCtrl.dispose();
    _sectionCtrl.dispose();
    _meetingUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    final room = _roomCtrl.text.trim();
    if (code.isEmpty || room.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Course code and room are required.')),
      );
      return;
    }

    final teacherName = _teacherCtrl.text.trim();
    final normalizedTeacher = teacherName.toLowerCase();
    String? matchedTeacherId = _selectedTeacherId;
    if (matchedTeacherId == null && normalizedTeacher.isNotEmpty) {
      for (final p in widget.facultyProfiles) {
        final name =
            (p['full_name'] ?? p['name'] ?? '').toString().trim().toLowerCase();
        final pid = (p['id'] ?? '').toString().trim();
        if (name == normalizedTeacher && SupabaseService.isValidUuid(pid)) {
          matchedTeacherId = pid;
          break;
        }
      }
    }

    String? matchedDeptId;
    for (final d in widget.departments) {
      if ((d['name'] ?? '').toString().trim().toLowerCase() ==
          _departmentName.trim().toLowerCase()) {
        final did = (d['id'] ?? '').toString();
        if (SupabaseService.isValidUuid(did)) matchedDeptId = did;
        break;
      }
    }
    matchedDeptId ??= AuthController.instance.user.departmentId;

    final payload = <String, dynamic>{
      'subject_code': code,
      'subject_title': _titleCtrl.text.trim().isEmpty
          ? code
          : _titleCtrl.text.trim(),
      'day_of_week': _dayOfWeek,
      'start_time': _startCtrl.text.trim(),
      'end_time': _endCtrl.text.trim(),
      'room': room,
      'teacher_id': ?matchedTeacherId,
      'teacher_name': teacherName,
      if (SupabaseService.isValidUuid(matchedDeptId)) 'department_id': matchedDeptId,
      'department_name': _departmentName,
      'semester_name': _semesterCtrl.text.trim().isEmpty
          ? '1st Semester'
          : _semesterCtrl.text.trim(),
      'section': _sectionCtrl.text.trim(),
      if (_meetingUrlCtrl.text.trim().isNotEmpty)
        'meeting_url': _meetingUrlCtrl.text.trim(),
    };

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      widget.onDemoSaved({
        ...payload,
        'id': 'slot_${DateTime.now().millisecondsSinceEpoch}',
      });
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() => _saving = true);
    try {
      await supabase.upsertClassRoutine(payload);
      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.insertAuditLog({
        'category': 'Routine',
        'title': 'Added Routine Slot',
        'description': 'Scheduled $code in $room',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onLiveSaved();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
                'Add Routine Slot',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _codeCtrl,
                decoration: const InputDecoration(labelText: 'Course Code'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: 'Course Title'),
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: _dayOfWeek,
                decoration: const InputDecoration(labelText: 'Day of Week'),
                items: List.generate(
                  _dayLabels.length,
                  (i) {
                    final isHol = BdCalendar.isHoliday(
                      i,
                      SupabaseService.instance.weeklyHolidays,
                    );
                    return DropdownMenuItem(
                      value: i,
                      child: Text(
                        isHol ? '${_dayLabels[i]} (Weekly Holiday)' : _dayLabels[i],
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  },
                ),
                onChanged: (v) {
                  if (v != null) setState(() => _dayOfWeek = v);
                },
              ),
              if (BdCalendar.isHoliday(
                _dayOfWeek,
                SupabaseService.instance.weeklyHolidays,
              )) ...[
                const SizedBox(height: 6),
                Text(
                  'Warning: ${_dayLabels[_dayOfWeek]} is configured as a weekly holiday.',
                  style: TextStyle(fontSize: 12, color: colors.warning),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              if (widget.departments.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: widget.departments.any(
                    (d) => (d['name'] ?? '').toString() == _departmentName,
                  )
                      ? _departmentName
                      : (widget.departments.first['name'] ?? '').toString(),
                  decoration: const InputDecoration(labelText: 'Department'),
                  items: widget.departments
                      .map(
                        (d) => DropdownMenuItem(
                          value: (d['name'] ?? '').toString(),
                          child: Text(
                            '${d['code'] ?? ''} · ${d['name'] ?? ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: widget.isDeptAdmin
                      ? null
                      : (v) {
                          if (v != null) setState(() => _departmentName = v);
                        },
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(
                    height: 44,
                    child: ChoiceChip(
                      label: Text('Theory (${_slotMinutes}m)'),
                      selected: !_isLab,
                      onSelected: (_) => setState(() {
                        _isLab = false;
                        _recomputeEndTime();
                      }),
                    ),
                  ),
                  SizedBox(
                    height: 44,
                    child: ChoiceChip(
                      label: Text('Lab (2× · ${_slotMinutes * 2}m)'),
                      selected: _isLab,
                      onSelected: (_) => setState(() {
                        _isLab = true;
                        _recomputeEndTime();
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: AdminSystemSettingsData.generateCampusTimeSlots(
                    _slotMinutes,
                  )
                      .where((s) => s['isBreak'] != true)
                      .take(8)
                      .map((s) {
                    final st = s['startTime'].toString();
                    final selected = _startCtrl.text.trim().toUpperCase() ==
                        st.toUpperCase();
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        label: Text(st, style: const TextStyle(fontSize: 12)),
                        backgroundColor:
                            selected ? colors.brandSoft : colors.surface2,
                        onPressed: () => setState(() {
                          _startCtrl.text = st;
                          _recomputeEndTime();
                        }),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _startCtrl,
                      onChanged: (_) => _recomputeEndTime(),
                      decoration: InputDecoration(
                        labelText: 'Start Time',
                        hintText: '08:30 AM',
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.schedule_outlined, size: 18),
                          tooltip: 'Pick start time',
                          onPressed: () => _pickTime(_startCtrl, isStart: true),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _endCtrl,
                      decoration: InputDecoration(
                        labelText: 'End Time',
                        hintText: AdminSystemSettingsData.computeEndTimeFromStart(
                          '08:30 AM',
                          _effectiveDurationMinutes,
                        ),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.schedule_outlined, size: 18),
                          tooltip: 'Pick end time',
                          onPressed: () => _pickTime(_endCtrl),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _roomCtrl,
                decoration: const InputDecoration(labelText: 'Room / Lab'),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (widget.facultyProfiles.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _selectedTeacherId,
                  decoration: const InputDecoration(labelText: 'Faculty Instructor'),
                  hint: const Text('Select faculty member'),
                  items: widget.facultyProfiles.map((f) {
                    final fid = (f['id'] ?? '').toString();
                    final fname = (f['full_name'] ?? f['name'] ?? 'Faculty').toString();
                    return DropdownMenuItem(
                      value: fid,
                      child: Text(fname, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (v) {
                    setState(() {
                      _selectedTeacherId = v;
                      final match = widget.facultyProfiles.firstWhere(
                        (f) => (f['id'] ?? '').toString() == v,
                        orElse: () => const {},
                      );
                      _teacherCtrl.text =
                          (match['full_name'] ?? match['name'] ?? '').toString();
                    });
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
              ] else ...[
                TextField(
                  controller: _teacherCtrl,
                  decoration: const InputDecoration(labelText: 'Instructor Name'),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _semesterCtrl,
                      decoration: const InputDecoration(labelText: 'Semester / Term'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _sectionCtrl,
                      decoration: const InputDecoration(labelText: 'Section'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _meetingUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Meeting URL (Optional)',
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Save Routine Slot',
                width: double.infinity,
                isLoading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
