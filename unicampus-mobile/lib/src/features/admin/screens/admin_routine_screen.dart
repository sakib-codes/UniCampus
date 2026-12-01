import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../auth/controllers/auth_controller.dart';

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
    if (raw is int) return raw.clamp(0, 6);
    final str = (raw ?? '').toString().trim().toLowerCase();
    final parsed = int.tryParse(str);
    if (parsed != null) return parsed.clamp(0, 6);
    if (str.startsWith('sun')) return 0;
    if (str.startsWith('mon')) return 1;
    if (str.startsWith('tue')) return 2;
    if (str.startsWith('wed')) return 3;
    if (str.startsWith('thu')) return 4;
    if (str.startsWith('fri')) return 5;
    if (str.startsWith('sat')) return 6;
    return 4;
  }

  @override
  State<AdminRoutineScreen> createState() => _AdminRoutineScreenState();
}

class _AdminRoutineScreenState extends State<AdminRoutineScreen> {
  static const List<String> _dayNames = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  late List<Map<String, dynamic>> _slots;
  late List<Map<String, dynamic>> _swapRequests;
  List<Map<String, dynamic>> _departments = const [
    {'id': 'dept_cse', 'code': 'CSE', 'name': 'Computer Science & Engineering'},
    {'id': 'dept_bba', 'code': 'BBA', 'name': 'Business Administration'},
  ];
  List<Map<String, dynamic>> _facultyProfiles = const [];
  List<Map<String, dynamic>>? _lastConflicts;
  bool _isLoading = false;
  StreamSubscription<List<Map<String, dynamic>>>? _swapsSub;

  @override
  void initState() {
    super.initState();
    _slots = [
      {
        'id': 'demo_r1',
        'subject_code': 'CSE-3201',
        'subject_title': 'Operating Systems',
        'room': 'Room 402 (CSE)',
        'day_of_week': 4,
        'start_time': '09:00 AM',
        'end_time': '10:30 AM',
        'teacher_name': 'Dr. Rafiqul Islam',
        'department_name': 'Computer Science & Engineering',
        'semester_name': 'Semester 6',
        'section': 'Section A',
      },
      {
        'id': 'demo_r2',
        'subject_code': 'FAC-501',
        'subject_title': 'Faculty Consultation Hour',
        'room': 'Room 501 (Faculty Office)',
        'day_of_week': 4,
        'start_time': '10:45 AM',
        'end_time': '12:15 PM',
        'teacher_name': 'Tanvir Ahmed',
        'department_name': 'Computer Science & Engineering',
        'semester_name': 'Semester 6',
        'section': 'Office',
      },
      {
        'id': 'demo_r3',
        'subject_code': 'CSE-3101',
        'subject_title': 'Distributed Systems',
        'room': 'Room 502 (CSE-3101)',
        'day_of_week': 4,
        'start_time': '12:30 PM',
        'end_time': '02:00 PM',
        'teacher_name': 'Dr. Rafiqul Islam',
        'department_name': 'Computer Science & Engineering',
        'semester_name': 'Semester 6',
        'section': 'Section A',
      },
      {
        'id': 'demo_r4',
        'subject_code': 'CSE-3102',
        'subject_title': 'Distributed Systems Lab',
        'room': 'Software Lab 3',
        'day_of_week': 4,
        'start_time': '02:15 PM',
        'end_time': '04:30 PM',
        'teacher_name': 'Dr. Rafiqul Islam',
        'department_name': 'Computer Science & Engineering',
        'semester_name': 'Semester 6',
        'section': 'Section A',
      },
    ];
    _swapRequests = [
      {
        'id': 'swap_adm_1',
        'student_name': 'Sadia Afrin',
        'student_id': '2023-1-60-015',
        'course_code': 'CSE-3101',
        'current_section': 'Section A',
        'requested_slot': 'Section B • 10:45 AM',
        'reason': 'Schedule clash with elective lab',
        'status': 'pending',
      },
    ];

    if (SupabaseService.instance.isLiveMode) {
      _slots = [];
      _swapRequests = [];
      _departments = const [];
      _initLiveRoutine();
    }
  }

  Future<void> _initLiveRoutine() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _swapsSub?.cancel();
    _swapsSub = supabase.streamSectionSwapRequests().listen((rows) {
      if (!mounted) return;
      setState(() => _swapRequests = rows);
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
      setState(() {
        _slots = results[0];
        _swapRequests = results[1];
        if (results[2].isNotEmpty) _departments = results[2];
        _facultyProfiles = results[3].where((p) {
          final role = (p['role'] ?? '').toString().toLowerCase();
          return role == 'teacher' || role == 'faculty';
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
          const SizedBox(height: AppSpacing.xl),
          Text(
            'Active Classrooms & Scheduled Slots (${_slots.length})',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ..._slots.map((slot) {
            final dayIdx =
                AdminRoutineScreen._normalizeDayOfWeek(slot['day_of_week']);
            final dayLabel = _dayNames[dayIdx];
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
                            '$code • $dayLabel • $time',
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
                      label: 'OCCUPIED',
                      variant: UcBadgeVariant.success,
                    ),
                    IconButton(
                      tooltip: 'Delete Slot',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: Icon(Icons.delete_outline, color: colors.danger),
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

class _AddRoutineSlotSheet extends StatefulWidget {
  final AppColors colors;
  final List<Map<String, dynamic>> departments;
  final List<Map<String, dynamic>> facultyProfiles;
  final ValueChanged<Map<String, dynamic>> onDemoSaved;
  final Future<void> Function() onLiveSaved;

  const _AddRoutineSlotSheet({
    required this.colors,
    required this.departments,
    this.facultyProfiles = const [],
    required this.onDemoSaved,
    required this.onLiveSaved,
  });

  @override
  State<_AddRoutineSlotSheet> createState() => _AddRoutineSlotSheetState();
}

class _AddRoutineSlotSheetState extends State<_AddRoutineSlotSheet> {
  final TextEditingController _codeCtrl =
      TextEditingController(text: 'CSE-3205');
  final TextEditingController _titleCtrl =
      TextEditingController(text: 'Computer Networks');
  final TextEditingController _roomCtrl =
      TextEditingController(text: 'Room 408');
  final TextEditingController _startCtrl =
      TextEditingController(text: '10:30 AM');
  final TextEditingController _endCtrl =
      TextEditingController(text: '12:00 PM');
  final TextEditingController _teacherCtrl =
      TextEditingController(text: 'Dr. Rafiqul Islam');
  final TextEditingController _sectionCtrl =
      TextEditingController(text: 'Section A');
  final TextEditingController _meetingUrlCtrl = TextEditingController();
  int _dayOfWeek = 4;
  late String _departmentName;
  bool _saving = false;

  static const _dayLabels = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  @override
  void initState() {
    super.initState();
    _departmentName = widget.departments.isNotEmpty
        ? (widget.departments.first['name'] ?? 'Computer Science & Engineering')
            .toString()
        : 'Computer Science & Engineering';
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _titleCtrl.dispose();
    _roomCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _teacherCtrl.dispose();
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
    String? matchedTeacherId;
    if (normalizedTeacher.isNotEmpty) {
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
      'department_name': _departmentName,
      'semester_name': 'Semester 6',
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
                  (i) => DropdownMenuItem(value: i, child: Text(_dayLabels[i])),
                ),
                onChanged: (v) {
                  if (v != null) setState(() => _dayOfWeek = v);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _startCtrl,
                      decoration: const InputDecoration(labelText: 'Start Time'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _endCtrl,
                      decoration: const InputDecoration(labelText: 'End Time'),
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
              TextField(
                controller: _teacherCtrl,
                decoration: const InputDecoration(labelText: 'Instructor Name'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _sectionCtrl,
                decoration: const InputDecoration(labelText: 'Section'),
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
