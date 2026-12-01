import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_viewfinder_scanner.dart';
import '../../auth/controllers/auth_controller.dart';

class AttendanceHubScreen extends StatefulWidget {
  final bool embedded;

  const AttendanceHubScreen({super.key, this.embedded = false});

  /// Builds a Postgres-aligned `public.attendance_records` payload row
  /// including required `date_str` (`NOT NULL`), `course_title`, and `section`.
  static Map<String, dynamic> buildAttendanceRecordRow({
    required String sessionId,
    required String courseCode,
    required String courseTitle,
    required String section,
    required Map<String, dynamic> studentRow,
    required String status,
    String? checkInMethod,
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    return <String, dynamic>{
      'session_id': sessionId,
      'course_code': courseCode,
      'course_title': courseTitle,
      'section': section,
      'date_str': ts.toIso8601String().split('T').first,
      'student_profile_id': studentRow['id'],
      'student_id': (studentRow['studentId'] ?? '').toString(),
      'student_name': (studentRow['name'] ?? '').toString(),
      'status': status,
      'check_in_method':
          checkInMethod ?? (studentRow['checkInMethod'] ?? 'MANUAL').toString(),
      'checked_in_at': ts.toIso8601String(),
    };
  }

  @override
  State<AttendanceHubScreen> createState() => _AttendanceHubScreenState();
}

class _AttendanceHubScreenState extends State<AttendanceHubScreen> {
  final Random _random = Random();
  bool _isGeneratingQr = true;
  bool _isSessionLive = true;
  final bool _isRotating = true;
  int _rotationCount = 1;
  int _secondsLeft = 15;
  Timer? _rotationTimer;
  StreamSubscription<List<Map<String, dynamic>>>? _sessionsSub;

  String _courseCode = 'CSE-3101';
  String _courseTitle = 'Distributed Systems';
  String _section = 'Section A';
  String _room = 'Room 502';
  String _topic = 'Lecture 18';
  String _currentPin = '482910';
  String _currentToken = '';
  final List<String> _validTokens = [];
  List<Map<String, String>> _courseOptions = const [
    {
      'code': 'CSE-3101',
      'title': 'Distributed Systems',
      'section': 'Section A',
      'room': 'Room 502',
    },
    {
      'code': 'CSE-3103',
      'title': 'Compiler Design & Automata',
      'section': 'Section B',
      'room': 'Room 604',
    },
  ];

  late List<Map<String, dynamic>> _roster;
  List<Map<String, dynamic>> _historySessions = const [];
  final int _demoBasePresent = 42;
  final int _demoTotalEnrolled = 48;

  @override
  void initState() {
    super.initState();
    _roster = [
      {
        'id': 'std_01',
        'name': 'Tanvir Hossain',
        'studentId': '2023-1-60-042',
        'status': 'present',
        'checkInMethod': 'QR',
      },
      {
        'id': 'std_02',
        'name': 'Sadia Afrin',
        'studentId': '2023-1-60-015',
        'status': 'present',
        'checkInMethod': 'QR',
      },
      {
        'id': 'std_03',
        'name': 'Naimur Rahman',
        'studentId': '2023-1-60-022',
        'status': 'unscanned',
        'checkInMethod': '--',
      },
      {
        'id': 'std_04',
        'name': 'Anika Tabassum',
        'studentId': '2023-1-60-038',
        'status': 'present',
        'checkInMethod': 'PIN',
      },
      {
        'id': 'std_05',
        'name': 'Mahir Faisal',
        'studentId': '2023-1-60-050',
        'status': 'absent',
        'checkInMethod': 'MANUAL',
      },
    ];
    if (SupabaseService.instance.isLiveMode) {
      _courseOptions = const [];
      _roster = [];
      _courseCode = '';
      _courseTitle = '';
      _section = '';
      _room = '';
      _topic = '';
      _currentToken = '';
      _currentPin = '';
      _validTokens.clear();
      _loadLiveHub();
    } else {
      _rotateTokenOnly();
    }
    _startRotationTimerIfNeeded();
  }

  String get _shortSection {
    final cleaned = _section.replaceAll('Section ', '').trim();
    return cleaned.isEmpty ? 'A' : cleaned;
  }

  String get _sessionId {
    final now = DateTime.now();
    final yyyyMmDd =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return '$_courseCode::Section $_shortSection::$yyyyMmDd';
  }

  int get _presentCount {
    if (!SupabaseService.instance.isLiveMode) {
      final delta = _roster.where((r) => r['status'] == 'present').length - 3;
      return (_demoBasePresent + delta).clamp(0, _demoTotalEnrolled);
    }
    return _roster
        .where((r) => r['status'] == 'present' || r['status'] == 'late')
        .length;
  }

  int get _totalStudents {
    if (!SupabaseService.instance.isLiveMode) return _demoTotalEnrolled;
    return _roster.length;
  }

  void _rotateTokenOnly() {
    if (_courseCode.trim().isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final timeBlock = nowMs ~/ 15000;
    final nonce = (100000 + _random.nextInt(899999)).toString();
    final pin = (100000 + _random.nextInt(899999)).toString();
    final token =
        'UNICAMPUS:$_courseCode:$_shortSection:R$_rotationCount:$timeBlock:$nonce';

    _rotationCount++;
    _currentPin = pin;
    _currentToken = token;
    _secondsLeft = 15;
    _validTokens.insert(0, token);
    if (_validTokens.length > 5) {
      _validTokens.removeRange(5, _validTokens.length);
    }
  }

  void _startRotationTimerIfNeeded() {
    _rotationTimer?.cancel();
    if (UcAvatar.isTestMode || UcViewfinderScanner.isTestMode) return;
    if (!SupabaseService.instance.isLiveMode) return;

    _rotationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted ||
          !_isSessionLive ||
          !_isRotating ||
          _courseCode.trim().isEmpty) {
        return;
      }
      if (_secondsLeft <= 1) {
        setState(() {
          _rotateTokenOnly();
        });
        _syncSessionToSupabase();
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  Future<void> _loadLiveHub() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    try {
      final routines = await supabase.fetchClassRoutines(
        teacherId: SupabaseService.isValidUuid(uid) ? uid : null,
      );
      final subjects = await supabase.fetchSubjects(
        departmentId: user.departmentId,
      );
      final directory = await supabase.getCampusDirectory();
      final sessions = await supabase.fetchAttendanceSessions();

      if (!mounted) return;

      final options = <Map<String, String>>[];
      for (final r in routines) {
        final code =
            (r['subject_code'] ?? r['course_code'] ?? '').toString().trim();
        if (code.isEmpty) continue;
        if (options.any((o) => o['code'] == code)) continue;
        options.add({
          'code': code,
          'title': (r['subject_title'] ?? r['course_title'] ?? code).toString(),
          'section': (r['section'] ?? 'Section A').toString(),
          'room': (r['room'] ?? 'Room 502').toString(),
        });
      }
      if (options.isEmpty) {
        for (final s in subjects) {
          final code = (s['code'] ?? '').toString().trim();
          if (code.isEmpty) continue;
          options.add({
            'code': code,
            'title': (s['name'] ?? s['title'] ?? code).toString(),
            'section': 'Section A',
            'room': 'Academic Room',
          });
        }
      }

      final studentRoster = directory
          .where((p) => p.role == UserRole.student)
          .map((p) => <String, dynamic>{
                'id': p.id,
                'name': p.name,
                'studentId': p.studentId ?? p.campusId,
                'avatarText': p.name.isNotEmpty ? p.name[0].toUpperCase() : 'S',
                'checkInTime': '--',
                'checkInMethod': '--',
                'status': 'unscanned',
              })
          .toList();

      setState(() {
        _courseOptions = options;
        if (options.isNotEmpty) {
          _courseCode = options.first['code']!;
          _courseTitle = options.first['title']!;
          _section = options.first['section']!;
          _room = options.first['room']!;
          _topic = 'Live Session';
          _rotateTokenOnly();
        } else {
          _courseCode = '';
          _courseTitle = '';
          _section = '';
          _room = '';
          _topic = '';
          _currentToken = '';
          _currentPin = '';
          _validTokens.clear();
        }
        _roster = studentRoster;
        _historySessions = sessions;
      });

      _sessionsSub?.cancel();
      _sessionsSub = supabase.streamAttendanceSessions().listen((rows) {
        if (!mounted) return;
        final match = rows.where((r) => r['id'] == _sessionId).firstOrNull;
        if (match != null && match['roster'] is List) {
          final remoteRoster = List<Map<String, dynamic>>.from(
            (match['roster'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e)),
          );
          if (remoteRoster.isNotEmpty) {
            setState(() {
              _roster = remoteRoster;
              _historySessions = rows;
            });
            return;
          }
        }
        setState(() => _historySessions = rows);
      }, onError: (_) {});

      if (_courseCode.isNotEmpty) {
        await _syncSessionToSupabase();
      }
    } catch (_) {}
  }

  Future<void> _syncSessionToSupabase() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode ||
        supabase.client == null ||
        _courseCode.trim().isEmpty) {
      return;
    }
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    final expiresAtMs = DateTime.now().millisecondsSinceEpoch + 15000;

    try {
      await supabase.upsertAttendanceSession({
        'id': _sessionId,
        'session_id': _sessionId,
        if (SupabaseService.isValidUuid(user.departmentId))
          'department_id': user.departmentId,
        'course_code': _courseCode,
        'course_title': _courseTitle,
        'section': 'Section $_shortSection',
        'room': _room,
        if (SupabaseService.isValidUuid(uid)) 'instructor_id': uid,
        'instructor_name': user.name,
        'topic': _topic,
        'date_str': DateTime.now().toIso8601String().split('T').first,
        'current_token': _currentToken,
        'current_pin': _currentPin,
        'valid_tokens': _validTokens,
        'rotation_count': _rotationCount,
        'expires_at': expiresAtMs,
        'total_seconds': 15,
        'is_rotating': _isRotating,
        'is_live': _isSessionLive,
        'total_enrolled': _totalStudents,
        'roster': _roster,
        'updated_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<void> _setStudentStatus(int index, String status) async {
    setState(() {
      _roster[index] = {
        ..._roster[index],
        'status': status,
        'checkInMethod': 'MANUAL',
        'checkInTime': TimeOfDay.now().format(context),
      };
    });

    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      await _syncSessionToSupabase();
      final row = _roster[index];
      final pid = row['id']?.toString();
      if (SupabaseService.isValidUuid(pid)) {
        try {
          await supabase.upsertAttendanceRecords([
            AttendanceHubScreen.buildAttendanceRecordRow(
              sessionId: _sessionId,
              courseCode: _courseCode,
              courseTitle: _courseTitle,
              section: 'Section $_shortSection',
              studentRow: row,
              status: status,
              checkInMethod: 'MANUAL',
            ),
          ]);
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Attendance update failed: $e')),
          );
        }
      }
    }
  }

  Future<void> _finalizeRollCall() async {
    AppHaptics.success();
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && _courseCode.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active course configured to save attendance.'),
        ),
      );
      return;
    }
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await _syncSessionToSupabase();
        final records = _roster
            .where((r) => SupabaseService.isValidUuid(r['id']?.toString()))
            .map(
              (r) => AttendanceHubScreen.buildAttendanceRecordRow(
                sessionId: _sessionId,
                courseCode: _courseCode,
                courseTitle: _courseTitle,
                section: 'Section $_shortSection',
                studentRow: r,
                status: (r['status'] == 'present' || r['status'] == 'late')
                    ? r['status'].toString()
                    : 'absent',
              ),
            )
            .toList();
        await supabase.upsertAttendanceRecords(records);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Roll-call sync failed: $e')),
        );
        return;
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Attendance session saved to cloud')),
    );
  }

  void _showHistorySheet(AppColors colors) {
    final items = SupabaseService.instance.isLiveMode
        ? _historySessions
        : [
            {
              'course_code': 'CSE-3101',
              'section': 'Section A',
              'date_str': '2026-11-26',
              'topic': 'Lecture 17: Raft Leader Election',
              'total_enrolled': 48,
              'is_live': false,
            },
            {
              'course_code': 'CSE-3101',
              'section': 'Section A',
              'date_str': '2026-11-24',
              'topic': 'Lecture 16: Logical Clocks',
              'total_enrolled': 48,
              'is_live': false,
            },
          ];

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
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Attendance Session History',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (items.isEmpty)
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                      child: Text(
                        'No past attendance sessions found.',
                        style: TextStyle(fontSize: 13, color: colors.fgMuted),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (_, idx) {
                          final s = items[idx];
                          final live = s['is_live'] == true;
                          return UcCard(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${s['course_code'] ?? 'COURSE'} • ${s['section'] ?? 'Section A'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: colors.fg,
                                        ),
                                      ),
                                      Text(
                                        '${s['date_str'] ?? '--'} • ${s['topic'] ?? 'Session'}',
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
                                  label: live ? 'LIVE' : 'CLOSED',
                                  variant: live
                                      ? UcBadgeVariant.success
                                      : UcBadgeVariant.neutral,
                                ),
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
      },
    );
  }

  @override
  void dispose() {
    _rotationTimer?.cancel();
    _sessionsSub?.cancel();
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
              title: const Text('Faculty Attendance Hub'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.history),
                  tooltip: 'Attendance History',
                  onPressed: () => _showHistorySheet(colors),
                ),
              ],
            ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          widget.embedded ? 96 : AppSpacing.lg,
        ),
        child: Column(
          children: [
            if (widget.embedded) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Faculty Attendance Hub',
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
                          'Live QR sessions & manual roll call',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.history, color: colors.brand),
                    tooltip: 'Attendance History',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => _showHistorySheet(colors),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            // Session Selector Card
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'ACTIVE COURSE SESSION',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.brand,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () {
                          setState(() => _isSessionLive = !_isSessionLive);
                          _syncSessionToSupabase();
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          child: Center(
                            widthFactor: 1,
                            heightFactor: 1,
                            child: UcBadge(
                              label: _isSessionLive ? 'LIVE' : 'PAUSED',
                              variant: _isSessionLive
                                  ? UcBadgeVariant.success
                                  : UcBadgeVariant.warning,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (_courseOptions.length > 1)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _courseCode,
                      items: _courseOptions
                          .map((c) => DropdownMenuItem(
                                value: c['code'],
                                child: Text(
                                  '${c['code']}: ${c['title']}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (code) {
                        if (code == null) return;
                        final match = _courseOptions
                            .where((c) => c['code'] == code)
                            .firstOrNull;
                        if (match == null) return;
                        setState(() {
                          _courseCode = match['code']!;
                          _courseTitle = match['title']!;
                          _section = match['section']!;
                          _room = match['room']!;
                          _rotateTokenOnly();
                        });
                        _syncSessionToSupabase();
                      },
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: colors.surface2,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                      ),
                    )
                  else
                    Text(
                      _courseCode.isEmpty
                          ? 'No courses configured'
                          : '$_courseCode: $_courseTitle',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    () {
                      final parts = <String>[
                        if (_room.trim().isNotEmpty) _room.trim(),
                        if (_section.trim().isNotEmpty) _section.trim(),
                        if (_topic.trim().isNotEmpty) _topic.trim(),
                      ];
                      return parts.isEmpty
                          ? 'No active session metadata'
                          : parts.join(' • ');
                    }(),
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            setState(() => _isGeneratingQr = true);
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor:
                                _isGeneratingQr ? colors.brandSoft : null,
                            side: BorderSide(
                              color: _isGeneratingQr ? colors.brand : colors.line,
                            ),
                          ),
                          child: Text(
                            'Dynamic QR Hub',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _isGeneratingQr ? colors.brand : colors.fg,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            setState(() => _isGeneratingQr = false);
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor:
                                !_isGeneratingQr ? colors.brandSoft : null,
                            side: BorderSide(
                              color: !_isGeneratingQr ? colors.brand : colors.line,
                            ),
                          ),
                          child: Text(
                            'Manual Roll-Call',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: !_isGeneratingQr ? colors.brand : colors.fg,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            if (_isGeneratingQr) ...[
              // QR Hub Display
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(color: colors.line, width: 2),
                      ),
                      child: QrImageView(
                        data: _currentToken,
                        version: QrVersions.auto,
                        size: 196,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.brandSoft,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'PIN: ${_currentPin.isEmpty ? '--' : _currentPin}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: colors.brand,
                                letterSpacing: 2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: _courseCode.trim().isEmpty
                                ? null
                                : () {
                                    setState(() => _rotateTokenOnly());
                                    _syncSessionToSupabase();
                                  },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              child: Center(
                                widthFactor: 1,
                                heightFactor: 1,
                                child: Icon(
                                  Icons.refresh,
                                  size: 18,
                                  color: colors.brand,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.timer_outlined, size: 15, color: colors.brand),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _courseCode.trim().isEmpty
                                ? 'Waiting for active course session'
                                : (_isRotating
                                    ? 'Rotating token in ${_secondsLeft}s • R${_rotationCount - 1}'
                                    : 'Token rotation paused'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      '$_presentCount of $_totalStudents Verified Present',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: _totalStudents > 0
                            ? (_presentCount / _totalStudents).clamp(0.0, 1.0)
                            : 0.0,
                        minHeight: 6,
                        backgroundColor: colors.surface2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(colors.success),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Manual Roster List
              UcCard(
                padding: EdgeInsets.zero,
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _roster.length,
                  separatorBuilder: (context, index) => const Divider(),
                  itemBuilder: (context, index) {
                    final row = _roster[index];
                    final status = (row['status'] ?? 'unscanned').toString();
                    final isPresent = status == 'present' || status == 'late';
                    final isAbsent = status == 'absent';

                    return ListTile(
                      title: Text(
                        (row['name'] ?? 'Student').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      subtitle: Text(
                        '${row['studentId'] ?? '--'} • ${status.toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: isPresent
                              ? colors.success
                              : (isAbsent ? colors.danger : colors.fgMuted),
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Mark Present',
                            icon: Icon(
                              isPresent
                                  ? Icons.check_circle
                                  : Icons.check_circle_outline,
                              color: colors.success,
                            ),
                            onPressed: () => _setStudentStatus(index, 'present'),
                          ),
                          IconButton(
                            tooltip: 'Mark Absent',
                            icon: Icon(
                              isAbsent ? Icons.cancel : Icons.cancel_outlined,
                              color: colors.danger,
                            ),
                            onPressed: () => _setStudentStatus(index, 'absent'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            UcButton(
              label: 'Finalize & Save Roll-Call',
              icon: const Icon(Icons.save, size: 18),
              width: double.infinity,
              onPressed: _finalizeRollCall,
            ),
          ],
        ),
      ),
    );
  }
}
