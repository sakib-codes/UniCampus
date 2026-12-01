import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherDashboardScreen extends StatefulWidget {
  final ValueChanged<String>? onNavigate;

  const TeacherDashboardScreen({super.key, this.onNavigate});

  @override
  State<TeacherDashboardScreen> createState() => _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState extends State<TeacherDashboardScreen> {
  List<RoutineSlot> _routines = List.from(MockData.todayRoutine);
  List<Map<String, dynamic>> _inquiries = [
    {
      'id': 'inq_demo_1',
      'student_name': 'Tanvir Hossain',
      'student_id': '2023-1-60-042',
      'course_code': 'CSE-3101',
      'subject': 'Lab 04 Raft Timeout Question',
      'message': 'Should heartbeat jitter exceed 150ms during leader failover?',
      'inquiry_type': 'general',
      'status': 'open',
    },
    {
      'id': 'inq_demo_2',
      'student_name': 'Sadia Afrin',
      'student_id': '2023-1-60-015',
      'course_code': 'CSE-3101',
      'subject': 'Medical Leave Request for Lab 05',
      'message': 'Submitting hospital slip for Thursday morning lab slot.',
      'inquiry_type': 'medical',
      'status': 'open',
    },
  ];
  List<Map<String, dynamic>> _liveSessions = const [];
  List<Map<String, dynamic>> _grades = const [];
  List<Map<String, dynamic>> _attendanceRecords = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _sessionsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _inquiriesSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _routines = const [];
      _inquiries = [];
      _initLiveStreams();
    }
  }

  Future<void> _initLiveStreams() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;

    _sessionsSub?.cancel();
    _sessionsSub = supabase.streamAttendanceSessions().listen((rows) {
      if (!mounted) return;
      setState(() => _liveSessions = rows);
    }, onError: (_) {});

    _inquiriesSub?.cancel();
    _inquiriesSub = supabase.streamStudentInquiries().listen((rows) {
      if (!mounted) return;
      final filtered = rows.where((r) {
        final tid = r['teacher_profile_id']?.toString();
        return tid == null || tid.isEmpty || tid == uid;
      }).toList();
      setState(() => _inquiries = filtered);
    }, onError: (_) {});

    await _refreshLiveData();
  }

  Future<void> _refreshLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    try {
      final results = await Future.wait([
        supabase.fetchClassRoutines(
          teacherId: SupabaseService.isValidUuid(uid) ? uid : null,
        ),
        supabase.fetchStudentInquiries(teacherProfileId: uid),
        supabase.fetchStudentGrades(),
        supabase.fetchAttendanceRecords(),
        supabase.fetchAttendanceSessions(),
      ]);
      if (!mounted) return;

      var routineRows = results[0];
      if (routineRows.isEmpty && user.name.isNotEmpty) {
        final all = await supabase.fetchClassRoutines();
        final lowerName = user.name.toLowerCase();
        routineRows = all
            .where((r) => (r['teacher_name'] ?? '')
                .toString()
                .toLowerCase()
                .contains(lowerName))
            .toList();
      }

      if (!mounted) return;
      setState(() {
        _routines = routineRows.map(RoutineSlot.fromSupabase).toList();
        _inquiries = List<Map<String, dynamic>>.from(results[1]);
        _grades = results[2];
        _attendanceRecords = results[3];
        _liveSessions = results[4];
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _sessionsSub?.cancel();
    _inquiriesSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isLive = SupabaseService.instance.isLiveMode;

    return ListenableBuilder(
      listenable: AuthController.instance,
      builder: (context, _) {
        final user = AuthController.instance.user;
        final displayName = isLive ? user.name : 'Dr. Rafiqul Islam';
        final displaySub = isLive
            ? (user.designation ?? user.department)
            : 'Head of CSE • Associate Professor';
        final availability = isLive
            ? (user.availabilityStatus ?? 'IN OFFICE').toUpperCase()
            : 'IN OFFICE';

        return RefreshIndicator(
          color: colors.brand,
          onRefresh: () async {
            if (isLive) {
              await _refreshLiveData();
              await AuthController.instance.refreshProfile();
            } else {
              await Future.delayed(const Duration(milliseconds: 600));
            }
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppSpacing.lg),
                      // Faculty Greeting
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: colors.fg,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  displaySub,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: colors.fgMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          UcBadge(
                            label: availability,
                            variant: UcBadgeVariant.success,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // 1. Active Class Command Card
                      _buildActiveClassCard(context, colors, isLive),

                      const SizedBox(height: AppSpacing.lg),

                      // 2. Quick Action Strip
                      _buildQuickActionStrip(context, colors),

                      const SizedBox(height: AppSpacing.xl),

                      // 3. 2x2 Faculty Bento KPI Grid
                      _buildFacultyKpiGrid(context, colors, isLive),

                      const SizedBox(height: AppSpacing.xxl),

                      // 4. Today's Teaching Schedule
                      _buildTeachingSchedule(context, colors),

                      const SizedBox(height: 96),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActiveClassCard(
    BuildContext context,
    AppColors colors,
    bool isLive,
  ) {
    final activeSession =
        _liveSessions.where((s) => s['is_live'] == true).firstOrNull;
    final firstSlot = _routines.isNotEmpty ? _routines.first : null;

    final badgeText = isLive
        ? (activeSession != null ? 'SESSION ACTIVE' : 'NEXT CLASS')
        : 'SESSION ACTIVE';
    final courseMeta = isLive
        ? (activeSession != null
            ? '${activeSession['course_code'] ?? 'COURSE'} • ${activeSession['section'] ?? 'Section A'}'
            : (firstSlot != null
                ? '${firstSlot.courseCode} • ${firstSlot.section}'
                : 'No Active Session'))
        : 'CSE-3101 • Section A';
    final titleText = isLive
        ? (activeSession?['course_title'] ??
                firstSlot?.courseTitle ??
                'Start an Attendance Session')
            .toString()
        : 'Distributed Systems & Consensus';
    final subText = isLive
        ? (activeSession != null
            ? '${activeSession['room'] ?? 'Campus Room'} • ${activeSession['total_enrolled'] ?? 0} Enrolled'
            : (firstSlot != null
                ? '${firstSlot.room} • ${firstSlot.startTime} – ${firstSlot.endTime}'
                : 'Tap below to open Dynamic QR Hub'))
        : 'Room 502 • 52 Enrolled Students • 09:00 – 10:30 AM';

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colors.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        badgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.success,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  courseMeta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.brand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            titleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: colors.fgMuted),
          ),
          const SizedBox(height: AppSpacing.lg),
          LayoutBuilder(
            builder: (context, constraints) {
              final rosterLabel = isLive
                  ? 'Roster (${activeSession?['total_enrolled'] ?? _attendanceRecords.length})'
                  : 'Roster (52)';
              if (constraints.maxWidth < 280) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    UcButton(
                      label: 'Launch Attendance QR',
                      icon: const Icon(Icons.qr_code_2, size: 20),
                      onPressed: () {
                        widget.onNavigate?.call('/teacher/attendance');
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    UcButton(
                      label: rosterLabel,
                      icon: const Icon(Icons.people_outline, size: 18),
                      variant: UcButtonVariant.secondary,
                      onPressed: () {
                        widget.onNavigate?.call('/teacher/attendance');
                      },
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: UcButton(
                      label: 'Launch Attendance QR',
                      icon: const Icon(Icons.qr_code_2, size: 20),
                      onPressed: () {
                        widget.onNavigate?.call('/teacher/attendance');
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  UcButton(
                    label: rosterLabel,
                    icon: const Icon(Icons.people_outline, size: 18),
                    variant: UcButtonVariant.secondary,
                    onPressed: () {
                      widget.onNavigate?.call('/teacher/attendance');
                    },
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionStrip(BuildContext context, AppColors colors) {
    final actions = [
      {'icon': Icons.qr_code_scanner, 'label': 'Attendance', 'route': '/teacher/attendance'},
      {'icon': Icons.fact_check, 'label': 'Gradebook', 'route': '/teacher/grades'},
      {'icon': Icons.assignment_outlined, 'label': 'Assignments', 'route': '/teacher/assignments'},
      {'icon': Icons.playlist_add_check_outlined, 'label': 'Advising', 'route': '/teacher/advising'},
      {'icon': Icons.account_balance_wallet_outlined, 'label': 'Payroll', 'route': '/teacher/payroll'},
      {'icon': Icons.badge_outlined, 'label': 'Profile', 'route': '/teacher/profile'},
      {'icon': Icons.campaign, 'label': 'Post Notice', 'route': '/teacher/notices'},
      {'icon': Icons.upload_file, 'label': 'Upload Material', 'route': '/teacher/materials'},
      {'icon': Icons.calendar_today, 'label': 'Routine', 'route': '/teacher/routine'},
    ];

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: actions.length,
        separatorBuilder: (context, index) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final item = actions[index];
          return Material(
            color: colors.surface2,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () {
                widget.onNavigate?.call(item['route'] as String);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.line, width: 1.0),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(item['icon'] as IconData, size: 16, color: colors.brand),
                    const SizedBox(width: 6),
                    Text(
                      item['label'] as String,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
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

  Widget _buildFacultyKpiGrid(
    BuildContext context,
    AppColors colors,
    bool isLive,
  ) {
    final classesLabel = isLive ? '${_routines.length} Lectures' : '3 Lectures';
    final pendingGradesCount =
        _grades.where((g) => g['is_submitted'] != true).length;
    final pendingGradesLabel =
        isLive ? '$pendingGradesCount Pending' : '18 Submissions';
    final openInquiriesCount =
        _inquiries.where((i) => i['status'] == 'open').length;
    final inquiriesLabel = isLive ? '$openInquiriesCount Open' : '4 Unread';

    String avgAttLabel = '91.2%';
    if (isLive) {
      if (_attendanceRecords.isEmpty) {
        avgAttLabel = '0.0%';
      } else {
        final present = _attendanceRecords
            .where((r) => r['status'] == 'present' || r['status'] == 'late')
            .length;
        final pct = (present / _attendanceRecords.length) * 100;
        avgAttLabel = '${pct.toStringAsFixed(1)}%';
      }
    }

    final width = MediaQuery.sizeOf(context).width;
    final aspect = width < 340 ? 1.25 : 1.42;

    return GridView.count(
      padding: EdgeInsets.zero,
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: AppSpacing.md,
      mainAxisSpacing: AppSpacing.md,
      childAspectRatio: aspect,
      children: [
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => widget.onNavigate?.call('/teacher/routine'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Classes Today',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              Text(classesLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: colors.fg)),
              Text(
                isLive ? 'Synced with Timetable' : '1 Completed • 2 Remaining',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.brand),
              ),
            ],
          ),
        ),
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => widget.onNavigate?.call('/teacher/attendance'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Avg Attendance',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(avgAttLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: colors.fg)),
                  ),
                  const SizedBox(width: 4),
                  const UcBadge(label: '+2.4%', variant: UcBadgeVariant.success),
                ],
              ),
              Text(
                isLive
                    ? '${_liveSessions.length} Recorded Sessions'
                    : 'Across 3 Course Sections',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
            ],
          ),
        ),
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () {
            widget.onNavigate?.call('/teacher/grades');
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Pending Grades',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(pendingGradesLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.fg)),
                  ),
                  const SizedBox(width: 4),
                  const UcBadge(label: 'DUE', variant: UcBadgeVariant.warning),
                ],
              ),
              Text(
                isLive ? 'Tap to open Gradebook' : 'Lab 04 Raft Consensus',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
            ],
          ),
        ),
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => _showInquiriesReviewSheet(context, colors),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Student Inquiries',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(inquiriesLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: colors.fg)),
                  ),
                  const SizedBox(width: 4),
                  const UcBadge(label: 'NEW', variant: UcBadgeVariant.brand),
                ],
              ),
              Text('Tap to review & reply',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted)),
            ],
          ),
        ),
      ],
    );
  }

  void _showInquiriesReviewSheet(BuildContext context, AppColors colors) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return StudentInquiriesReviewSheet(
          colors: colors,
          inquiries: _inquiries,
          onReply: (id, replyText) async {
            final supabase = SupabaseService.instance;
            if (supabase.isLiveMode && supabase.client != null) {
              await supabase.replyToStudentInquiry(id, replyText);
              await _refreshLiveData();
            } else {
              setState(() {
                final idx = _inquiries.indexWhere((i) => i['id'] == id);
                if (idx >= 0) {
                  _inquiries[idx] = {
                    ..._inquiries[idx],
                    'status': 'replied',
                    'reply_text': replyText,
                  };
                }
              });
            }
          },
          onApprove: (id) async {
            final supabase = SupabaseService.instance;
            if (supabase.isLiveMode && supabase.client != null) {
              await supabase.approveStudentInquiry(id);
              await _refreshLiveData();
            } else {
              setState(() {
                final idx = _inquiries.indexWhere((i) => i['id'] == id);
                if (idx >= 0) {
                  _inquiries[idx] = {..._inquiries[idx], 'status': 'approved'};
                }
              });
            }
          },
          onCloseInquiry: (id) async {
            final supabase = SupabaseService.instance;
            if (supabase.isLiveMode && supabase.client != null) {
              await supabase.closeStudentInquiry(id);
              await _refreshLiveData();
            } else {
              setState(() {
                final idx = _inquiries.indexWhere((i) => i['id'] == id);
                if (idx >= 0) {
                  _inquiries[idx] = {..._inquiries[idx], 'status': 'closed'};
                }
              });
            }
          },
          onMessageStudent: () {
            Navigator.pop(ctx);
            widget.onNavigate?.call('/messages');
          },
        );
      },
    );
  }

  Widget _buildTeachingSchedule(BuildContext context, AppColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Teaching Routine for Today',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: colors.fg,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (_routines.isEmpty)
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text(
              'No teaching slots scheduled for today.',
              style: TextStyle(fontSize: 13, color: colors.fgMuted),
            ),
          )
        else
          ..._routines.map((slot) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(
                        slot.startTime,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                    ),
                    Container(
                      width: 3,
                      height: 34,
                      decoration: BoxDecoration(
                        color: colors.brand,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${slot.courseCode} • ${slot.courseTitle}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          Text(
                            '${slot.room} • ${slot.batch}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

@visibleForTesting
class StudentInquiriesReviewSheet extends StatefulWidget {
  final AppColors colors;
  final List<Map<String, dynamic>> inquiries;
  final Future<void> Function(String id, String replyText) onReply;
  final Future<void> Function(String id) onApprove;
  final Future<void> Function(String id) onCloseInquiry;
  final VoidCallback onMessageStudent;

  const StudentInquiriesReviewSheet({
    super.key,
    required this.colors,
    required this.inquiries,
    required this.onReply,
    required this.onApprove,
    required this.onCloseInquiry,
    required this.onMessageStudent,
  });

  @override
  State<StudentInquiriesReviewSheet> createState() =>
      _StudentInquiriesReviewSheetState();
}

class _StudentInquiriesReviewSheetState
    extends State<StudentInquiriesReviewSheet> {
  late List<Map<String, dynamic>> _items;
  String? _replyingId;
  final TextEditingController _replyCtrl = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _items = List<Map<String, dynamic>>.from(widget.inquiries);
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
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
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Student Inquiries Queue',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: widget.onMessageStudent,
                    icon: const Icon(Icons.chat_outlined, size: 16),
                    label: const Text('Message Student'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (_items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(
                    child: Text(
                      'No student inquiries to review.',
                      style: TextStyle(fontSize: 13, color: colors.fgMuted),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, idx) {
                      final inq = _items[idx];
                      final id = (inq['id'] ?? '').toString();
                      final status = (inq['status'] ?? 'open').toString();
                      final type =
                          (inq['inquiry_type'] ?? 'general').toString();
                      final isOpen = status == 'open';
                      final canApprove = (type == 'medical' || type == 'advising') &&
                          status != 'approved' &&
                          status != 'closed';

                      return UcCard(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    (inq['subject'] ?? 'Inquiry').toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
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
                                      : (isOpen
                                          ? UcBadgeVariant.warning
                                          : UcBadgeVariant.neutral),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${inq['student_name'] ?? 'Student'} (${inq['student_id'] ?? '--'}) • ${inq['course_code'] ?? 'GEN'} • ${type.toUpperCase()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              (inq['message'] ?? '').toString(),
                              style: TextStyle(fontSize: 13, color: colors.fg),
                            ),
                            if ((inq['reply_text'] ?? '')
                                .toString()
                                .isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: colors.brandSoft,
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.sm),
                                ),
                                child: Text(
                                  'Reply: ${inq['reply_text']}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.brand,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                            if (_replyingId == id) ...[
                              const SizedBox(height: 8),
                              TextField(
                                controller: _replyCtrl,
                                maxLines: 2,
                                decoration: InputDecoration(
                                  hintText: 'Write your faculty reply...',
                                  filled: true,
                                  fillColor: colors.surface2,
                                  border: OutlineInputBorder(
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.sm),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(44, 44),
                                      ),
                                      onPressed: () => setState(() {
                                        _replyingId = null;
                                        _replyCtrl.clear();
                                      }),
                                      child: const Text('Cancel'),
                                    ),
                                    UcButton(
                                      label: 'Send Reply',
                                      height: 44,
                                      isLoading: _busy,
                                      onPressed: () async {
                                        final txt = _replyCtrl.text.trim();
                                        if (txt.isEmpty) return;
                                        setState(() => _busy = true);
                                        try {
                                          await widget.onReply(id, txt);
                                          if (!mounted) return;
                                          setState(() {
                                            _items[idx] = {
                                              ..._items[idx],
                                              'status': 'replied',
                                              'reply_text': txt,
                                            };
                                            _replyingId = null;
                                            _replyCtrl.clear();
                                          });
                                        } catch (e) {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                              ..hideCurrentSnackBar()
                                              ..showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    'Failed to send reply: $e',
                                                  ),
                                                ),
                                              );
                                          }
                                        } finally {
                                          if (mounted) {
                                            setState(() => _busy = false);
                                          }
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  if (status != 'closed')
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(44, 44),
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : () => setState(() {
                                                _replyingId = id;
                                                _replyCtrl.text =
                                                    (inq['reply_text'] ?? '')
                                                        .toString();
                                              }),
                                      child: const Text('Reply'),
                                    ),
                                  if (canApprove)
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(44, 44),
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : () async {
                                              setState(() => _busy = true);
                                              try {
                                                await widget.onApprove(id);
                                                if (!mounted) return;
                                                setState(() {
                                                  _items[idx] = {
                                                    ..._items[idx],
                                                    'status': 'approved',
                                                  };
                                                });
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                    ..hideCurrentSnackBar()
                                                    ..showSnackBar(
                                                      SnackBar(
                                                        content: Text(
                                                          'Failed to approve inquiry: $e',
                                                        ),
                                                      ),
                                                    );
                                                }
                                              } finally {
                                                if (mounted) {
                                                  setState(() => _busy = false);
                                                }
                                              }
                                            },
                                      child: const Text('Approve'),
                                    ),
                                  if (status != 'closed')
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(44, 44),
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : () async {
                                              setState(() => _busy = true);
                                              try {
                                                await widget.onCloseInquiry(id);
                                                if (!mounted) return;
                                                setState(() {
                                                  _items[idx] = {
                                                    ..._items[idx],
                                                    'status': 'closed',
                                                  };
                                                });
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                    ..hideCurrentSnackBar()
                                                    ..showSnackBar(
                                                      SnackBar(
                                                        content: Text(
                                                          'Failed to close inquiry: $e',
                                                        ),
                                                      ),
                                                    );
                                                }
                                              } finally {
                                                if (mounted) {
                                                  setState(() => _busy = false);
                                                }
                                              }
                                            },
                                      child: const Text('Close'),
                                    ),
                                ],
                              ),
                            ],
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
  }
}
