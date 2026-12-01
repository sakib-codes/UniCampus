import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_viewfinder_scanner.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../messages/screens/chat_thread_screen.dart';
import '../../student/screens/notice_detail_screen.dart';

class StudentDashboardScreen extends StatefulWidget {
  final ValueChanged<String>? onNavigate;

  const StudentDashboardScreen({super.key, this.onNavigate});

  static double parseGradePoint(Map<String, dynamic> row) {
    final raw = row['gpa'] ?? row['grade_point'];
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? 0.0;
  }

  static DateTime? parseExpiresAt(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      final ms = raw.toInt();
      if (ms > 0) return DateTime.fromMillisecondsSinceEpoch(ms);
      return null;
    }
    final str = raw.toString().trim();
    if (str.isEmpty) return null;
    final numericMs = int.tryParse(str);
    if (numericMs != null && numericMs > 0) {
      return DateTime.fromMillisecondsSinceEpoch(numericMs);
    }
    return DateTime.tryParse(str);
  }

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen>
    with SingleTickerProviderStateMixin {
  AnimationController? _radarController;
  Timer? _countdownTimer;
  int _secondsRemaining = 32 * 60; // 32 minutes default
  bool _hasLiveLecture = true;

  // Live Mode state
  List<Map<String, dynamic>> _liveSessions = const [];
  List<Map<String, dynamic>> _liveGrades = const [];
  List<Map<String, dynamic>> _attendanceRecords = const [];
  List<RoutineSlot> _liveRoutines = const [];
  List<NoticeItem> _liveNotices = const [];
  List<Conversation> _liveConversations = const [];
  List<UserProfile> _directory = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _sessionsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _gradesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _dmSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _hasLiveLecture = false;
      _initLiveStreams();
    }

    // Safety check: Avoid infinite animation/timer in test environments
    if (!UcAvatar.isTestMode && !UcViewfinderScanner.isTestMode) {
      _radarController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      )..repeat(reverse: true);

      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() {
          if (_secondsRemaining > 0) {
            _secondsRemaining--;
          } else {
            _hasLiveLecture = false;
            if (!SupabaseService.instance.isLiveMode) {
              timer.cancel();
            }
          }
        });
      });
    }
  }

  Future<void> _initLiveStreams() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    _sessionsSub?.cancel();
    _sessionsSub = supabase.streamAttendanceSessions().listen((rows) {
      if (!mounted) return;
      _applyLiveSessions(rows);
    }, onError: (_) {});

    _gradesSub?.cancel();
    _gradesSub = supabase
        .streamStudentGrades(studentProfileId: uid)
        .listen((rows) {
      if (!mounted) return;
      setState(() => _liveGrades = rows);
    }, onError: (_) {});

    _noticesSub?.cancel();
    _noticesSub = supabase.streamNotices().listen((rows) {
      if (!mounted) return;
      setState(() {
        _liveNotices = rows.map(NoticeItem.fromSupabase).toList();
      });
    }, onError: (_) {});

    if (uid.isNotEmpty) {
      _dmSub?.cancel();
      _dmSub = supabase.streamDirectMessages(uid).listen((rows) {
        if (!mounted) return;
        _rebuildLiveConversations(rows, uid);
      }, onError: (_) {});
    }

    await _refreshLiveData();
  }

  void _applyLiveSessions(List<Map<String, dynamic>> rows) {
    final active = rows.where((r) => r['is_live'] == true).toList();
    int remaining = 0;
    if (active.isNotEmpty) {
      final expiresAt =
          StudentDashboardScreen.parseExpiresAt(active.first['expires_at']);
      if (expiresAt != null) {
        remaining = expiresAt.difference(DateTime.now()).inSeconds;
        if (remaining < 0) remaining = 0;
      } else {
        remaining = 30 * 60;
      }
    }
    setState(() {
      _liveSessions = active;
      _hasLiveLecture = active.isNotEmpty;
      if (active.isNotEmpty) {
        _secondsRemaining = remaining > 0 ? remaining : 60;
      }
    });
  }

  Future<void> _refreshLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;

    try {
      final results = await Future.wait([
        supabase.fetchAttendanceSessions(activeOnly: true),
        supabase.fetchClassRoutines(
          departmentName: user.department != 'General' ? user.department : null,
          semesterName: user.semesterName,
        ),
        supabase.fetchStudentGrades(studentProfileId: uid),
        supabase.fetchAttendanceRecords(studentProfileId: uid),
        supabase.fetchNotices(),
        supabase.getCampusDirectory(),
        if (uid.isNotEmpty) supabase.fetchDirectMessages(uid) else Future.value(const <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      _applyLiveSessions(results[0] as List<Map<String, dynamic>>);
      final routineRows = results[1] as List<Map<String, dynamic>>;
      final gradeRows = results[2] as List<Map<String, dynamic>>;
      final attRows = results[3] as List<Map<String, dynamic>>;
      final noticeRows = results[4] as List<Map<String, dynamic>>;
      _directory = results[5] as List<UserProfile>;
      final dmRows = results[6] as List<Map<String, dynamic>>;

      setState(() {
        _liveRoutines = routineRows.map(RoutineSlot.fromSupabase).toList();
        _liveGrades = gradeRows;
        _attendanceRecords = attRows;
        _liveNotices = noticeRows.map(NoticeItem.fromSupabase).toList();
      });
      if (uid.isNotEmpty) {
        _rebuildLiveConversations(dmRows, uid);
      }
    } catch (_) {}
  }

  void _rebuildLiveConversations(List<Map<String, dynamic>> rows, String uid) {
    final byPeer = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final senderId = (row['sender_id'] ?? '').toString();
      final recipientId = (row['recipient_id'] ?? '').toString();
      if (senderId.isEmpty || recipientId.isEmpty) continue;
      final peerId = senderId == uid ? recipientId : senderId;
      byPeer.putIfAbsent(peerId, () => <Map<String, dynamic>>[]).add(row);
    }

    final dirById = {for (final p in _directory) p.id: p};
    final built = <({Conversation conv, DateTime latestAt})>[];
    byPeer.forEach((peerId, msgs) {
      msgs.sort((a, b) {
        final da = DateTime.tryParse((a['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final db = DateTime.tryParse((b['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return da.compareTo(db);
      });
      final latest = msgs.last;
      final profile = dirById[peerId];
      final fallbackName = (latest['sender_id'] == uid
              ? latest['recipient_name']
              : latest['sender_name'])
          ?.toString();
      final peerName = (profile?.name.isNotEmpty ?? false)
          ? profile!.name
          : (fallbackName?.isNotEmpty == true ? fallbackName! : 'Campus Member');
      final body = (latest['body'] ?? '').toString().trim();
      final threadId = (latest['thread_id'] ?? '').toString().isNotEmpty
          ? latest['thread_id'].toString()
          : SupabaseService.buildCanonicalThreadId(uid, peerId);
      final latestAt =
          DateTime.tryParse((latest['created_at'] ?? '').toString()) ??
              DateTime.fromMillisecondsSinceEpoch(0);
      built.add((
        latestAt: latestAt,
        conv: Conversation(
          id: peerId,
          peerId: peerId,
          threadId: threadId,
          peerName: peerName,
          peerRole: profile?.designation ?? profile?.role.label ?? 'Campus Peer',
          avatar: profile?.avatarUrl ?? '',
          lastMessage: body.isNotEmpty ? body : '📎 Attachment',
          timestamp: 'Recent',
          unreadCount: msgs
              .where((m) => m['recipient_id'] == uid && m['is_read'] != true)
              .length,
          isOnline: (profile?.availabilityStatus ?? '').toLowerCase() ==
              'online',
        ),
      ));
    });
    built.sort((a, b) => b.latestAt.compareTo(a.latestAt));
    setState(() {
      _liveConversations = built.map((e) => e.conv).toList();
    });
  }

  @override
  void dispose() {
    _sessionsSub?.cancel();
    _gradesSub?.cancel();
    _noticesSub?.cancel();
    _dmSub?.cancel();
    _radarController?.dispose();
    _countdownTimer?.cancel();
    super.dispose();
  }

  double get _computedCgpa {
    if (!SupabaseService.instance.isLiveMode) return 3.84;
    if (_liveGrades.isEmpty) return AuthController.instance.user.cgpa ?? 0.0;
    double weighted = 0;
    double credits = 0;
    for (final g in _liveGrades) {
      final cr = (g['credits'] is num)
          ? (g['credits'] as num).toDouble()
          : double.tryParse(g['credits']?.toString() ?? '') ?? 3.0;
      final gp = StudentDashboardScreen.parseGradePoint(g);
      if (gp > 0 || g['is_submitted'] == true) {
        weighted += gp * cr;
        credits += cr;
      }
    }
    return credits > 0 ? weighted / credits : (AuthController.instance.user.cgpa ?? 0.0);
  }

  double get _earnedCredits {
    if (!SupabaseService.instance.isLiveMode) return 98.5;
    double credits = 0;
    for (final g in _liveGrades) {
      final cr = (g['credits'] is num)
          ? (g['credits'] as num).toDouble()
          : double.tryParse(g['credits']?.toString() ?? '') ?? 3.0;
      final gp = StudentDashboardScreen.parseGradePoint(g);
      if (gp > 0) credits += cr;
    }
    return credits;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isLive = SupabaseService.instance.isLiveMode;

    return ListenableBuilder(
      listenable: AuthController.instance,
      builder: (context, _) {
        final user = AuthController.instance.user;
        final firstName = user.name.trim().split(' ').first;
        final hour = DateTime.now().hour;
        final timeSalutation = hour < 12
            ? 'Good Morning'
            : hour < 17
                ? 'Good Afternoon'
                : 'Good Evening';
        final greeting =
            isLive ? '$timeSalutation, $firstName' : '$timeSalutation, Tanvir';
        final deptLabel = user.departmentCode ?? user.department;
        final metaLine = isLive
            ? '$deptLabel • ${user.semesterName ?? user.batch ?? 'Enrolled'}'
            : 'CSE • 6th Semester • Fall 2026';
        final statusLabel = isLive ? user.accountStatus.toUpperCase() : 'ENROLLED';

        return RefreshIndicator(
          color: colors.brand,
          onRefresh: () async {
            if (isLive) {
              await _refreshLiveData();
              await AuthController.instance.refreshProfile();
            } else {
              await Future.delayed(const Duration(milliseconds: 600));
              if (mounted) {
                setState(() {
                  _secondsRemaining = 32 * 60;
                  _hasLiveLecture = true;
                });
              }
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
                      // Greeting & Program Meta
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  greeting,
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
                                  metaLine,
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
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: colors.successSoft,
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: colors.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: colors.success,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // 1. Live Hero Card
                      _buildLiveHeroCard(context, colors),

                      const SizedBox(height: AppSpacing.lg),

                      // 2. Quick Action Strip
                      _buildQuickActionStrip(context, colors),

                      const SizedBox(height: AppSpacing.xl),

                      // 3. 2x2 Bento KPI Grid
                      _buildKpiBentoGrid(context, colors),

                      const SizedBox(height: AppSpacing.xxl),

                      // 4. Today's Routine Preview
                      _buildTodayRoutineSection(context, colors),

                      const SizedBox(height: AppSpacing.xxl),

                      // 5. Pinned Campus Notices Preview
                      _buildNoticesPreview(context, colors),

                      const SizedBox(height: AppSpacing.xxl),

                      // 6. Direct Messages Preview
                      _buildRecentMessagesSection(context, colors),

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

  Widget _buildLiveHeroCard(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    if (!_hasLiveLecture) {
      return _buildFallbackHeroCard(context, colors);
    }

    final liveRow = isLive && _liveSessions.isNotEmpty ? _liveSessions.first : null;
    final sessionId = (liveRow?['id'] ?? 'active').toString();
    final courseCode =
        (liveRow?['course_code'] ?? 'CSE-3101').toString();
    final courseTitle = (liveRow?['course_title'] ??
            'Distributed Systems & Consensus')
        .toString();
    final instructor =
        (liveRow?['instructor_name'] ?? 'Dr. Rafiqul Islam').toString();
    final room = (liveRow?['room'] ?? 'Room 502').toString();
    final timeStr =
        (liveRow?['date_str'] ?? '09:00 – 10:30 AM').toString();

    final minutes = _secondsRemaining ~/ 60;
    final progress = 1.0 - (_secondsRemaining / (90 * 60)).clamp(0.0, 1.0);

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  _buildRadarPulsingDot(colors),
                  const SizedBox(width: 8),
                  Text(
                    'LIVE NOW',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: colors.success,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  courseCode,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: colors.brand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            courseTitle,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.fg,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$room • $instructor • $timeStr',
            style: TextStyle(
              fontSize: 13,
              color: colors.fgMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress.clamp(0.1, 1.0),
              minHeight: 6,
              backgroundColor: colors.surface2,
              valueColor: AlwaysStoppedAnimation<Color>(colors.brand),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (isLive)
                GestureDetector(
                  onTap: () =>
                      _showManualPinSheet(context, colors, sessionId, courseCode, courseTitle, instructor, room),
                  child: Text(
                    'Enter 6-digit PIN instead',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.brand,
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
              Text(
                '$minutes min remaining',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: colors.fgMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: UcButton(
                  label: 'Scan Attendance QR',
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  onPressed: () {
                    _openAttendanceScanner(
                      context,
                      colors,
                      sessionId: sessionId,
                      courseCode: courseCode,
                      courseTitle: courseTitle,
                      instructor: instructor,
                      room: room,
                    );
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              UcButton(
                label: 'Slides',
                icon: const Icon(Icons.description_outlined, size: 18),
                variant: UcButtonVariant.secondary,
                onPressed: () {
                  if (widget.onNavigate != null) {
                    widget.onNavigate!('/materials');
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFallbackHeroCard(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final nextSlot = isLive && _liveRoutines.isNotEmpty
        ? _liveRoutines.first
        : null;

    final title = nextSlot?.courseTitle ??
        (isLive ? 'No Active Attendance Session' : 'Software Engineering & Design Patterns');
    final subtitle = nextSlot != null
        ? '${nextSlot.room} • ${nextSlot.teacher} • ${nextSlot.startTime} – ${nextSlot.endTime}'
        : (isLive
            ? 'Check your routine or enter a session PIN when your instructor starts class.'
            : 'Room 301 • Prof. Kamrul Islam • 11:45 AM – 01:15 PM');

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.schedule, size: 13, color: colors.brand),
                    const SizedBox(width: 5),
                    Text(
                      'NEXT UP',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.brand,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                nextSlot != null
                    ? 'Starts at ${nextSlot.startTime}'
                    : (isLive ? 'Standby' : 'Starts at 11:45 AM'),
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.fgMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.fg,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              color: colors.fgMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: UcButton(
                  label: 'View Course Syllabus',
                  icon: const Icon(Icons.auto_stories_outlined, size: 18),
                  variant: UcButtonVariant.secondary,
                  onPressed: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!('/student/routine');
                    }
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              UcButton(
                label: 'Materials',
                icon: const Icon(Icons.folder_open, size: 18),
                variant: UcButtonVariant.secondary,
                onPressed: () {
                  if (widget.onNavigate != null) {
                    widget.onNavigate!('/materials');
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRadarPulsingDot(AppColors colors) {
    if (_radarController == null) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: colors.success,
          shape: BoxShape.circle,
        ),
      );
    }

    return AnimatedBuilder(
      animation: _radarController!,
      builder: (context, child) {
        final scale = 1.0 + (_radarController!.value * 0.6);
        final alpha = (0.5 * (1.0 - _radarController!.value)).clamp(0.0, 1.0);
        return SizedBox(
          width: 16,
          height: 16,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: scale,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: colors.success.withValues(alpha: alpha),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colors.success,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showManualPinSheet(
    BuildContext context,
    AppColors colors,
    String sessionId,
    String courseCode,
    String courseTitle,
    String instructor,
    String room,
  ) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return _ManualPinSheet(
          colors: colors,
          courseCode: courseCode,
          instructor: instructor,
          onVerifyPin: (pin) async {
            Navigator.pop(ctx);
            await _submitCheckIn(
              context,
              colors,
              sessionId: sessionId,
              pin: pin,
              courseCode: courseCode,
              courseTitle: courseTitle,
              instructor: instructor,
              room: room,
            );
          },
        );
      },
    );
  }

  Future<void> _submitCheckIn(
    BuildContext context,
    AppColors colors, {
    required String sessionId,
    String? token,
    String? pin,
    required String courseCode,
    required String courseTitle,
    required String instructor,
    required String room,
  }) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      _showAttendanceConfirmedSheet(
        context,
        colors,
        token ?? pin ?? '2023-1-60-042',
        courseDisplay: courseTitle == 'Distributed Systems & Consensus'
            ? 'Distributed Systems ($courseCode)'
            : '$courseTitle ($courseCode)',
        instructorDisplay: instructor,
        timeRoomDisplay: '09:00 – 10:30 AM • $room',
      );
      return;
    }

    try {
      final res = await supabase.submitAttendanceCheckIn(
        sessionId: sessionId,
        token: token,
        pin: pin,
      );
      if (!mounted) return;
      if (res['success'] != true) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              (res['error'] ?? 'Invalid or expired attendance code.').toString(),
            ),
          ),
        );
        return;
      }
      await _refreshLiveData();
      if (!mounted) return;
      _showAttendanceConfirmedSheet(
        this.context,
        colors,
        token ?? pin ?? (res['method'] ?? 'QR').toString(),
        courseDisplay: '${res['course_code'] ?? courseCode} • $courseTitle',
        instructorDisplay: instructor,
        timeRoomDisplay:
            '${res['check_in_time'] ?? 'Verified'} • $room',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(content: Text('Check-in failed: $e')),
      );
    }
  }

  void _openAttendanceScanner(
    BuildContext context,
    AppColors colors, {
    required String sessionId,
    required String courseCode,
    required String courseTitle,
    required String instructor,
    required String room,
  }) {
    AppHaptics.selection();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Scaffold(
        backgroundColor: Colors.transparent,
        body: UcViewfinderScanner(
          title: 'Scan Attendance QR',
          subtitle: 'Align the faculty dynamic QR code within the frame',
          onClose: () => Navigator.pop(ctx),
          onScanned: (payload) {
            Navigator.pop(ctx);
            final extracted = UcViewfinderScanner.extractAttendanceToken(payload);
            _submitCheckIn(
              context,
              colors,
              sessionId: sessionId,
              token: extracted,
              courseCode: courseCode,
              courseTitle: courseTitle,
              instructor: instructor,
              room: room,
            );
          },
        ),
      ),
    );
  }

  void _showAttendanceConfirmedSheet(
    BuildContext context,
    AppColors colors,
    String payload, {
    String courseDisplay = 'Distributed Systems (CSE-3101)',
    String instructorDisplay = 'Dr. Rafiqul Islam',
    String timeRoomDisplay = '09:00 – 10:30 AM • Room 502',
  }) {
    AppHaptics.success();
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
              crossAxisAlignment: CrossAxisAlignment.center,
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
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: colors.successSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 38,
                    color: colors.success,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Attendance Confirmed!',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your presence has been securely verified for today\'s session.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
                const SizedBox(height: AppSpacing.lg),
                UcCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    children: [
                      _buildDetailRow('Course', courseDisplay, colors),
                      const SizedBox(height: 10),
                      _buildDetailRow('Instructor', instructorDisplay, colors),
                      const SizedBox(height: 10),
                      _buildDetailRow('Time & Room', timeRoomDisplay, colors),
                      const SizedBox(height: 10),
                      _buildDetailRow('Token Reference', payload, colors, isMono: true),
                      const SizedBox(height: 10),
                      _buildDetailRow('Check-in Status', 'PRESENT (Verified)', colors,
                          isHighlight: true),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                UcButton(
                  label: 'Done',
                  width: double.infinity,
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value, AppColors colors,
      {bool isMono = false, bool isHighlight = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: colors.fgMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: isMono ? 'monospace' : null,
              fontSize: 12,
              fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w600,
              color: isHighlight ? colors.success : colors.fg,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActionStrip(BuildContext context, AppColors colors) {
    final actions = [
      {'icon': Icons.bar_chart_rounded, 'label': 'Progress', 'route': '/student/progress'},
      {'icon': Icons.payments_outlined, 'label': 'Payments', 'route': '/student/payments'},
      {'icon': Icons.playlist_add_check_outlined, 'label': 'Advising', 'route': '/student/advising'},
      {'icon': Icons.assignment_outlined, 'label': 'Assignments', 'route': '/student/assignments'},
      {'icon': Icons.qr_code_2_outlined, 'label': 'Admit Card', 'route': '/student/admit-card'},
      {'icon': Icons.credit_card_outlined, 'label': 'Print ID', 'route': '/student/id-card'},
      {'icon': Icons.menu_book, 'label': 'Materials', 'route': '/materials'},
      {'icon': Icons.groups, 'label': 'Classmates', 'route': '/students'},
      {'icon': Icons.co_present, 'label': 'Faculty', 'route': '/teachers'},
      {'icon': Icons.badge, 'label': 'Digital ID', 'route': '/profile'},
    ];

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: actions.length,
        separatorBuilder: (context, index) =>
            const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final item = actions[index];
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final borderCol =
              Color.lerp(colors.line, colors.fg, isDark ? 0.08 : 0.07) ??
                  colors.line;
          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              boxShadow: AppShadows.subtle(context),
            ),
            child: Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () {
                  if (widget.onNavigate != null) {
                    widget.onNavigate!(item['route'] as String);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: borderCol, width: 1.0),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(item['icon'] as IconData,
                          size: 16, color: colors.brand),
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
            ),
          );
        },
      ),
    );
  }

  Widget _buildKpiBentoGrid(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final cgpa = _computedCgpa;
    final earned = _earnedCredits;
    final presentCount = _attendanceRecords
        .where((r) =>
            (r['status']?.toString().toLowerCase() ?? 'present') == 'present' ||
            (r['status']?.toString().toLowerCase() ?? '') == 'late')
        .length;
    final totalSessions = _attendanceRecords.length;
    final attPct = isLive
        ? (totalSessions > 0 ? ((presentCount / totalSessions) * 100).round() : 100)
        : 94;
    final subjectCount = isLive
        ? _liveRoutines.map((r) => r.courseCode).toSet().length
        : 6;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        final crossAxisCount = isWide ? 4 : 2;

        return GridView.count(
          padding: EdgeInsets.zero,
          crossAxisCount: crossAxisCount,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: AppSpacing.md,
          mainAxisSpacing: AppSpacing.md,
          childAspectRatio: isWide ? 1.45 : 1.42,
          children: [
            // KPI 1: CGPA
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              onTap: () {
                if (widget.onNavigate != null) {
                  widget.onNavigate!('/student/progress');
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Cumulative CGPA',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          cgpa.toStringAsFixed(2),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: UcBadge(
                            label: isLive
                                ? (cgpa >= 3.75 ? 'Honors' : 'Active')
                                : '+0.04',
                            variant: UcBadgeVariant.success,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    cgpa >= 3.75 ? 'Dean\'s Honor Roll' : 'Academic Standing',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.brand,
                    ),
                  ),
                ],
              ),
            ),

            // KPI 2: Attendance
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Attendance Rate',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '$attPct%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: UcBadge(
                            label: attPct >= 75 ? 'Safe >75%' : 'Low <75%',
                            variant: attPct >= 75
                                ? UcBadgeVariant.success
                                : UcBadgeVariant.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    isLive
                        ? '$presentCount of $totalSessions Sessions'
                        : '38 of 40 Sessions',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.fgMuted),
                  ),
                ],
              ),
            ),

            // KPI 3: Credits Completed
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Credits Earned',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Text(
                    isLive ? '${earned.toStringAsFixed(1)} / 144' : '98.5 / 144',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: (earned / 144.0).clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: colors.surface2,
                      valueColor: AlwaysStoppedAnimation<Color>(colors.brand),
                    ),
                  ),
                ],
              ),
            ),

            // KPI 4: Active Courses
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Current Courses',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  Text(
                    '$subjectCount Subjects',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  Text(
                    isLive
                        ? '${_liveRoutines.length} Routine Slots'
                        : '19.5 Credit Hours',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.fgMuted),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTodayRoutineSection(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final todayDayIdx = DateTime.now().weekday % 7;
    final todaySlots = isLive
        ? (_liveRoutines.where((r) => r.dayOfWeek == todayDayIdx).isNotEmpty
            ? _liveRoutines.where((r) => r.dayOfWeek == todayDayIdx).toList()
            : _liveRoutines.take(3).toList())
        : MockData.todayRoutine;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Today\'s Routine',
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
            GestureDetector(
              onTap: () {
                if (widget.onNavigate != null) {
                  widget.onNavigate!('/student/routine');
                }
              },
              child: Text(
                'Full Schedule →',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.brand,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (todaySlots.isEmpty)
          _buildEmptySectionCard(
            colors: colors,
            icon: Icons.event_available_outlined,
            title: 'No classes scheduled for today.',
            subtitle: 'Check your full weekly routine for upcoming sessions.',
            onTap: () => widget.onNavigate?.call('/student/routine'),
          )
        else
          ...todaySlots.map((slot) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            slot.startTime,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                          Text(
                            slot.endTime,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: colors.fgMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 3,
                      height: 38,
                      decoration: BoxDecoration(
                        color: slot.isLab ? colors.warning : colors.brand,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                slot.courseCode,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.brand,
                                ),
                              ),
                              if (slot.isLab) ...[
                                const SizedBox(width: 6),
                                UcBadge(
                                    label: 'LAB',
                                    variant: UcBadgeVariant.warning),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            slot.courseTitle,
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
                            '${slot.room} • ${slot.teacher}',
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

  Widget _buildNoticesPreview(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final items =
        (isLive ? _liveNotices : MockData.notices).take(2).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Campus Notices',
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
            GestureDetector(
              onTap: () {
                if (widget.onNavigate != null) {
                  widget.onNavigate!('/notices');
                }
              },
              child: Text(
                'See All →',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.brand,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (items.isEmpty)
          _buildEmptySectionCard(
            colors: colors,
            icon: Icons.campaign_outlined,
            title: 'No campus notices published yet.',
            subtitle: 'Official academic and exam circulars will appear here.',
            onTap: () => widget.onNavigate?.call('/student/notices'),
          )
        else
          ...items.map((notice) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                onTap: () {
                  if (isLive) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NoticeDetailScreen(notice: notice),
                      ),
                    );
                  } else if (widget.onNavigate != null) {
                    widget.onNavigate!('/notices');
                  }
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              UcBadge(
                                label: notice.category.toUpperCase(),
                                variant: notice.isUrgent
                                    ? UcBadgeVariant.danger
                                    : UcBadgeVariant.brand,
                              ),
                              if (notice.isPinned)
                                UcBadge(
                                  label: 'PINNED',
                                  variant: UcBadgeVariant.neutral,
                                  icon: Icons.push_pin,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          notice.date,
                          style: TextStyle(fontSize: 11, color: colors.fgSubtle),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      notice.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${notice.author} • ${notice.authorRole}',
                      style: TextStyle(fontSize: 11, color: colors.fgMuted),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildEmptySectionCard({
    required AppColors colors,
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      child: UcCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xl,
        ),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: colors.surface2,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: colors.fgMuted),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: colors.fgMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentMessagesSection(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final items =
        (isLive ? _liveConversations : MockData.conversations).take(2).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Recent Conversations',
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
            GestureDetector(
              onTap: () {
                if (widget.onNavigate != null) {
                  widget.onNavigate!('/messages');
                }
              },
              child: Text(
                'Open Inbox →',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.brand,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (items.isEmpty)
          _buildEmptySectionCard(
            colors: colors,
            icon: Icons.chat_bubble_outline_rounded,
            title: 'No recent direct messages.',
            subtitle: 'Start a conversation with classmates or faculty.',
            onTap: () => widget.onNavigate?.call('/messages'),
          )
        else
          UcCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: items.map((conv) {
                return ListTile(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatThreadScreen(
                          conversation: conv,
                        ),
                      ),
                    );
                  },
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: 4),
                  leading: UcAvatar(
                    name: conv.peerName,
                    imageUrl: conv.avatar,
                    size: 44,
                    showOnlineDot: true,
                    isOnline: conv.isOnline,
                  ),
                  title: Text(
                    conv.peerName,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    conv.lastMessage,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  trailing: Text(
                    conv.timestamp,
                    style: TextStyle(fontSize: 11, color: colors.fgSubtle),
                  ),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }
}

class _ManualPinSheet extends StatefulWidget {
  final AppColors colors;
  final String courseCode;
  final String instructor;
  final Future<void> Function(String pin) onVerifyPin;

  const _ManualPinSheet({
    required this.colors,
    required this.courseCode,
    required this.instructor,
    required this.onVerifyPin,
  });

  @override
  State<_ManualPinSheet> createState() => _ManualPinSheetState();
}

class _ManualPinSheetState extends State<_ManualPinSheet> {
  final TextEditingController _pinCtrl = TextEditingController();

  @override
  void dispose() {
    _pinCtrl.dispose();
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
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter Attendance PIN',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Enter the 6-digit PIN displayed by ${widget.instructor} for ${widget.courseCode}.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofocus: true,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                  letterSpacing: 4,
                ),
                decoration: InputDecoration(
                  hintText: '482910',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: colors.line),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              UcButton(
                label: 'Verify PIN Attendance',
                width: double.infinity,
                onPressed: () async {
                  final pin = _pinCtrl.text.trim();
                  if (pin.length < 4) return;
                  await widget.onVerifyPin(pin);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
