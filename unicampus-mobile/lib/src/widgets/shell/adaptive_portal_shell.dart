import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/mock_data.dart';
import '../../core/models/user_role.dart';
import '../../core/services/presence_realtime_service.dart';
import '../../core/services/supabase_service.dart';
import '../../core/services/push_notification_service.dart';
import '../../core/theme.dart';
import '../../features/admin/screens/admin_analytics_screen.dart';
import '../../features/admin/screens/admin_certificates_screen.dart';
import '../../features/admin/screens/admin_dashboard_screen.dart';
import '../../features/admin/screens/admin_departments_screen.dart';
import '../../features/admin/screens/admin_finance_screen.dart';
import '../../features/admin/screens/admin_id_cards_screen.dart';
import '../../features/admin/screens/admin_notices_screen.dart';
import '../../features/admin/screens/admin_programs_screen.dart';
import '../../features/admin/screens/admin_promotion_screen.dart';
import '../../features/admin/screens/admin_results_screen.dart';
import '../../features/admin/screens/admin_routine_screen.dart';
import '../../features/admin/screens/admin_settings_screen.dart';
import '../../features/admin/screens/admin_users_screen.dart';
import '../../features/auth/controllers/auth_controller.dart';
import '../../features/auth/login_screen.dart';
import '../../features/messages/services/call_signaling_service.dart';
import '../../features/dashboard/screens/student_dashboard_screen.dart';
import '../../features/messages/screens/messages_screen.dart';
import '../../features/student/screens/exam_admit_card_screen.dart';
import '../../features/student/screens/id_card_request_screen.dart';
import '../../features/student/screens/materials_screen.dart';
import '../../features/student/screens/notices_screen.dart';
import '../../features/student/screens/profile_screen.dart';
import '../../features/student/screens/progress_screen.dart';
import '../../features/student/screens/routine_screen.dart';
import '../../features/student/screens/settings_screen.dart';
import '../../features/student/screens/student_advising_screen.dart';
import '../../features/student/screens/student_assignments_screen.dart';
import '../../features/student/screens/student_attendance_screen.dart';
import '../../features/student/screens/student_payments_screen.dart';
import '../../features/student/screens/students_screen.dart';
import '../../features/student/screens/teachers_screen.dart';
import '../../features/teacher/screens/attendance_hub_screen.dart';
import '../../features/teacher/screens/gradebook_screen.dart';
import '../../features/teacher/screens/teacher_advising_screen.dart';
import '../../features/teacher/screens/teacher_assignments_screen.dart';
import '../../features/teacher/screens/teacher_dashboard_screen.dart';
import '../../features/teacher/screens/teacher_materials_screen.dart';
import '../../features/teacher/screens/teacher_notices_screen.dart';
import '../../features/teacher/screens/teacher_payroll_screen.dart';
import '../../features/teacher/screens/teacher_profile_screen.dart';
import '../../features/teacher/screens/teacher_routine_screen.dart';
import '../brand_logo.dart';
import '../common/uc_button.dart';
import '../common/uc_card.dart';
import 'bottom_nav_bar.dart';
import 'more_sheet.dart';
import 'top_app_bar.dart';

/// Responsive role-aware navigation shell for UniCampus Mobile.
///
/// Adapts dynamically across form factors:
/// - Compact phones (<600dp): 5-tab [BottomNavBar] with lazy state-preserving [IndexedStack].
/// - Medium tablets (600–839dp): 72dp compact [NavigationRail].
/// - Expanded tablets (>=840dp): 228dp extended [NavigationRail] with labels.
class AdaptivePortalShell extends StatefulWidget {
  const AdaptivePortalShell({super.key});

  /// Global notification badge counts for real-time shell indicators.
  static final ValueNotifier<Map<String, int>> notificationBadges =
      ValueNotifier<Map<String, int>>({
    'notices': 0,
    'messages': 0,
    'pending_users': 0,
    'live_attendance': 0,
    'due_payments': 0,
  });

  /// Updates the live count of unpaid student invoices shown on menus and quick actions.
  static void setDuePaymentsBadge(int count) {
    final safeCount = count < 0 ? 0 : count;
    if ((notificationBadges.value['due_payments'] ?? 0) == safeCount) return;
    final next = Map<String, int>.from(notificationBadges.value);
    next['due_payments'] = safeCount;
    notificationBadges.value = next;
  }

  /// Clears static notice/badge caches on sign-out so a newly signed-in
  /// account never inherits the previous user's badge state.
  static void resetStaticSessionCaches() {
    _seenNoticeUserId = null;
    _persistedSeenNoticeIds.clear();
    _latestTargetedNoticeIds = <String>[];
    notificationBadges.value = {
      'notices': 0,
      'messages': 0,
      'pending_users': 0,
      'live_attendance': 0,
      'due_payments': 0,
    };
  }

  static const FlutterSecureStorage _seenStorage = FlutterSecureStorage();
  static String? _seenNoticeUserId;
  static final Set<String> _persistedSeenNoticeIds = <String>{};
  static List<String> _latestTargetedNoticeIds = <String>[];

  static Future<void> _loadPersistedSeenNotices(String uid) async {
    if (uid.isEmpty) return;
    if (_seenNoticeUserId == uid && _persistedSeenNoticeIds.isNotEmpty) return;
    _seenNoticeUserId = uid;
    _persistedSeenNoticeIds.clear();
    try {
      final raw = await _seenStorage.read(key: 'uc_seen_notices_$uid');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final id = item?.toString() ?? '';
            if (id.isNotEmpty) _persistedSeenNoticeIds.add(id);
          }
        }
      }
    } catch (_) {}
  }

  /// Marks all currently targeted notices as read (Facebook-style) and persists
  /// them so the badge clears immediately and stays 0 until a new notice arrives.
  static void markAllNoticesSeen() {
    var added = false;
    for (final id in _latestTargetedNoticeIds) {
      if (id.isNotEmpty && _persistedSeenNoticeIds.add(id)) {
        added = true;
      }
    }
    final next = Map<String, int>.from(notificationBadges.value);
    if ((next['notices'] ?? 0) != 0) {
      next['notices'] = 0;
      notificationBadges.value = next;
    }
    final uid = _seenNoticeUserId;
    if (added && uid != null && uid.isNotEmpty) {
      unawaited(
        _seenStorage
            .write(
              key: 'uc_seen_notices_$uid',
              value: jsonEncode(_persistedSeenNoticeIds.toList()),
            )
            .catchError((_) {}),
      );
    }
  }

  /// Maps an incoming push notification category to the matching shell badge key.
  @visibleForTesting
  static String resolvePushBadgeKey(
    Map<String, dynamic> notification,
    UserRole role,
  ) {
    final category =
        (notification['category'] ?? '').toString().trim().toLowerCase();
    if (category == 'message' ||
        category == 'messages' ||
        category == 'chat' ||
        category == 'dm') {
      return 'messages';
    }
    if (category == 'attendance' || category == 'live_attendance') {
      return 'live_attendance';
    }
    if (role == UserRole.admin &&
        (category == 'pending_user' ||
            category == 'pending_users' ||
            category == 'registration')) {
      return 'pending_users';
    }
    return 'notices';
  }

  /// Resolves a push notification tap payload into a dedicated portal route.
  @visibleForTesting
  static String resolveNotificationRoute(
    Map<String, dynamic> payload,
    UserRole role,
  ) {
    final explicitRoute =
        (payload['route'] ??
                payload['target_route'] ??
                payload['action_url'] ??
                '')
            .toString()
            .trim();
    if (explicitRoute.startsWith('/')) {
      if (explicitRoute == '/payments') {
        return role == UserRole.admin ? '/admin/finance' : '/student/payments';
      }
      if (explicitRoute == '/routine') {
        if (role == UserRole.admin) return '/admin/routine';
        if (role == UserRole.teacher) return '/teacher/routine';
        return '/student/routine';
      }
      if (explicitRoute == '/advising') {
        return role == UserRole.teacher ? '/teacher/advising' : '/student/advising';
      }
      if (explicitRoute == '/assignments') {
        return role == UserRole.teacher
            ? '/teacher/assignments'
            : '/student/assignments';
      }
      return explicitRoute;
    }

    final category = (payload['category'] ?? payload['type'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final title = (payload['title'] ?? '').toString().trim().toLowerCase();
    final signal = '$category $title';

    if (category == 'message' ||
        category == 'messages' ||
        category == 'chat' ||
        category == 'dm' ||
        payload['conversation_id'] != null ||
        signal.contains('new message')) {
      return '/messages';
    }

    if (category.contains('payment') ||
        category.contains('fee') ||
        category.contains('invoice') ||
        category.contains('tuition') ||
        category.contains('payroll') ||
        signal.contains('payment') ||
        signal.contains('invoice') ||
        signal.contains('tuition')) {
      if (role == UserRole.admin) return '/admin/finance';
      if (role == UserRole.teacher) return '/teacher/payroll';
      return '/student/payments';
    }

    if (category.contains('attendance') || signal.contains('attendance')) {
      if (role == UserRole.teacher) return '/teacher/attendance';
      return '/student/attendance';
    }

    if (category.contains('advising') || signal.contains('advising')) {
      if (role == UserRole.teacher) return '/teacher/advising';
      return '/student/advising';
    }

    if (category.contains('assignment') || signal.contains('assignment')) {
      if (role == UserRole.teacher) return '/teacher/assignments';
      return '/student/assignments';
    }

    if (category.contains('id_card') || signal.contains('id card')) {
      if (role == UserRole.admin) return '/admin/id-cards';
      if (role == UserRole.teacher) return '/teacher/id-card';
      return '/student/id-card';
    }

    if (category.contains('result') ||
        category.contains('grade') ||
        signal.contains('grade') ||
        signal.contains('result')) {
      if (role == UserRole.admin) return '/admin/results';
      if (role == UserRole.teacher) return '/teacher/grades';
      return '/student/progress';
    }

    if (category.contains('routine') ||
        category.contains('schedule') ||
        signal.contains('routine')) {
      if (role == UserRole.admin) return '/admin/routine';
      if (role == UserRole.teacher) return '/teacher/routine';
      return '/student/routine';
    }

    if (role == UserRole.admin &&
        (category.contains('pending_user') ||
            category.contains('registration') ||
            signal.contains('registration'))) {
      return '/admin/users';
    }

    if (role == UserRole.teacher) return '/teacher/notices';
    if (role == UserRole.admin) return '/admin/notices';
    return '/student/notices';
  }

  /// Counts pending user accounts visible to [currentUser] (`dept_admin` is
  /// strictly scoped to their own department and excludes `admin` accounts).
  @visibleForTesting
  static int countScopedPendingUsers(
    List<Map<String, dynamic>> rows,
    UserProfile currentUser,
  ) {
    final isDeptAdmin =
        currentUser.adminRole?.trim().toLowerCase() == 'dept_admin';
    final scopedDeptId = (currentUser.departmentId ?? '').trim();
    if (isDeptAdmin && scopedDeptId.isEmpty) {
      return 0;
    }
    return rows.where((r) {
      if ((r['account_status'] ?? '').toString().trim().toLowerCase() !=
          'pending') {
        return false;
      }
      if (!isDeptAdmin) return true;
      final roleStr = (r['role'] ?? '').toString().trim().toLowerCase();
      if (roleStr == 'admin') return false;
      return (r['department_id'] ?? '').toString().trim() == scopedDeptId;
    }).length;
  }

  @override
  State<AdaptivePortalShell> createState() => _AdaptivePortalShellState();
}

class _AdaptivePortalShellState extends State<AdaptivePortalShell>
    with WidgetsBindingObserver {
  int _currentTabIndex = 0;
  UserRole? _hydratedRole;
  final Set<int> _hydratedTabs = <int>{0};
  final List<int> _tabHistory = <int>[];
  DateTime? _lastBackPressAt;
  bool _isNavBarVisible = true;
  double _scrollAccumulator = 0.0;

  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _messagesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _attendanceSub;
  StreamSubscription<List<Map<String, dynamic>>>? _profilesSub;
  StreamSubscription<Map<String, dynamic>?>? _settingsSub;
  final Set<String> _seenNoticeIds = <String>{};
  bool _noticesHydrated = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initRealtimeBadges();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final inForeground = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    PresenceRealtimeService.instance.setAppInForeground(inForeground);
  }

  void _initRealtimeBadges() {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) return;

    unawaited(supabase.warmupPortalCache());
    unawaited(supabase.refreshAdvisingAvailability(AuthController.instance.user));
    _settingsSub = supabase.streamSystemSettings().listen((_) {}, onError: (_) {});

    final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;
    unawaited(
      AdaptivePortalShell._loadPersistedSeenNotices(uid).then((_) {
        if (!mounted) return;
        final unread = AdaptivePortalShell._latestTargetedNoticeIds
            .where((id) => !AdaptivePortalShell._persistedSeenNoticeIds.contains(id))
            .length;
        _updateBadge('notices', unread);
      }),
    );

    _noticesSub = supabase.streamNotices().listen((rows) {
      final currentUser = AuthController.instance.user;
      final targeted = rows
          .where((r) => SupabaseService.isNoticeTargetedToUser(r, currentUser))
          .toList();
      final targetedIds = targeted
          .map((r) => (r['id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toList();
      AdaptivePortalShell._latestTargetedNoticeIds = targetedIds;

      final role = AuthController.instance.currentRole;
      final viewingNoticesTab =
          (role == UserRole.student || role == UserRole.admin) &&
              _currentTabIndex == 3;
      if (viewingNoticesTab) {
        AdaptivePortalShell.markAllNoticesSeen();
      } else {
        final unreadCount = targetedIds
            .where((id) => !AdaptivePortalShell._persistedSeenNoticeIds.contains(id))
            .length;
        _updateBadge('notices', unreadCount);
      }

      if (!_noticesHydrated) {
        for (final r in rows) {
          final id = (r['id'] ?? '').toString();
          if (id.isNotEmpty) _seenNoticeIds.add(id);
        }
        _noticesHydrated = true;
        return;
      }

      for (final r in targeted) {
        final id = (r['id'] ?? '').toString();
        if (id.isEmpty || _seenNoticeIds.contains(id)) continue;
        _seenNoticeIds.add(id);
        final authorId = (r['author_id'] ?? '').toString();
        if (authorId.isNotEmpty && authorId == uid) continue;
        _showLiveNoticeToast(r);
      }
    }, onError: (_) {});

    if (uid.isNotEmpty) {
      CallSignalingService.instance.listenForIncomingCalls(
        uid,
        AuthController.instance.user.name,
      );
      PushNotificationService.instance.start(
        user: AuthController.instance.user,
        onNotificationReceived: (notification) {
          final badgeKey = AdaptivePortalShell.resolvePushBadgeKey(
            notification,
            AuthController.instance.currentRole,
          );
          final current =
              AdaptivePortalShell.notificationBadges.value[badgeKey] ?? 0;
          _updateBadge(badgeKey, current + 1);
        },
        onNotificationTapped: _handleNotificationTap,
      );
      // Track & listen to real online presence on the shared `unicampus-presence` channel
      PresenceRealtimeService.instance.connect(
        userId: uid,
        status: AuthController.instance.presenceStatus,
      );
      _messagesSub = supabase.streamDirectMessages(uid).listen((rows) {
        final unreadCount = rows
            .where((r) => r['recipient_id'] == uid && r['is_read'] != true)
            .length;
        _updateBadge('messages', unreadCount);
      }, onError: (_) {});
    }

    _attendanceSub = supabase.streamAttendanceSessions().listen((rows) {
      final liveCount = rows.where((r) => r['is_live'] == true).length;
      _updateBadge('live_attendance', liveCount);
    }, onError: (_) {});

    // Automatically schedule local 10-min pre-class reminders on launch for Student & Teacher
    final currentRole = AuthController.instance.currentRole;
    if ((currentRole == UserRole.student || currentRole == UserRole.teacher) &&
        uid.isNotEmpty) {
      unawaited(() async {
        try {
          final user = AuthController.instance.user;
          final rows = currentRole == UserRole.teacher
              ? await supabase.fetchClassRoutines(
                  teacherId: SupabaseService.isValidUuid(uid) ? uid : null,
                )
              : await supabase.fetchClassRoutines();
          if (!mounted) return;
          final slots = currentRole == UserRole.teacher
              ? rows.map(RoutineSlot.fromSupabase).toList()
              : RoutineScreen.filterRoutinesForStudent(
                  rows,
                  sectionName: user.sectionName,
                  departmentName: user.department,
                  departmentCode: user.departmentCode,
                  semesterName: user.semesterName,
                );
          if (slots.isNotEmpty) {
            await PushNotificationService.instance.scheduleClassReminders(
              slots,
              role: currentRole,
              weeklyHolidays: supabase.weeklyHolidays,
            );
          }
        } catch (_) {}
      }());
    }

    if (AuthController.instance.currentRole == UserRole.student &&
        uid.isNotEmpty) {
      Future.wait([
        supabase.fetchStudentInvoices(studentProfileId: uid),
        supabase.fetchPayments(userId: uid),
      ]).then((results) {
        if (!mounted) return;
        final invRows =
            results[0].map(StudentInvoiceItem.fromSupabase).toList();
        final payRows = results[1]
            .where((r) =>
                r['type'] == null ||
                r['type'] == 'student_fee' ||
                r['type'] == 'late_fine')
            .map(StudentPaymentRecord.fromSupabase)
            .toList();
        final reconciled = StudentPaymentRecord.reconcileInvoices(
          invRows,
          payRows,
          fallbackSemester:
              AuthController.instance.user.semesterName ?? 'Current Semester',
        );
        final dueCount = reconciled.where((i) => i.dueAmount > 0).length;
        AdaptivePortalShell.setDuePaymentsBadge(dueCount);
      }).catchError((_) {});
    }

    if (AuthController.instance.currentRole == UserRole.admin) {
      _profilesSub = supabase.streamAllProfiles().listen((rows) {
        final pendingCount = AdaptivePortalShell.countScopedPendingUsers(
          rows,
          AuthController.instance.user,
        );
        _updateBadge('pending_users', pendingCount);
      }, onError: (_) {});

      supabase
          .fetchAllProfiles(accountStatus: 'pending')
          .then((pending) {
        if (mounted) {
          _updateBadge(
            'pending_users',
            AdaptivePortalShell.countScopedPendingUsers(
              pending,
              AuthController.instance.user,
            ),
          );
        }
      }).catchError((_) {});
    }
  }

  void _updateBadge(String key, int count) {
    final next = Map<String, int>.from(AdaptivePortalShell.notificationBadges.value);
    next[key] = count;
    AdaptivePortalShell.notificationBadges.value = next;
  }

  void _showLiveNoticeToast(Map<String, dynamic> row) {
    if (!mounted) return;
    final colors = context.appColors;
    final title = (row['title'] ?? 'New campus notice published').toString().trim();
    final author = (row['author_name'] ?? '').toString().trim();
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        backgroundColor: colors.surface,
        elevation: 0,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.line),
        ),
        duration: const Duration(seconds: 5),
        content: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.brandSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.campaign_rounded,
                size: 18,
                color: colors.brand,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    author.isNotEmpty ? 'Notice • $author' : 'Campus Notice',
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
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () {
                  messenger.hideCurrentSnackBar();
                  final role = AuthController.instance.currentRole;
                  if (role == UserRole.student) {
                    _onTabSelected(3);
                  } else if (role == UserRole.teacher) {
                    _navigateToRoute('/teacher/notices');
                  } else {
                    _navigateToRoute('/admin/notices');
                  }
                },
                style: TextButton.styleFrom(
                  backgroundColor: colors.brandSoft,
                  foregroundColor: colors.brand,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'View',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _noticesSub?.cancel();
    _messagesSub?.cancel();
    _attendanceSub?.cancel();
    _profilesSub?.cancel();
    _settingsSub?.cancel();
    unawaited(PresenceRealtimeService.instance.disconnect());
    if (SupabaseService.instance.isLiveMode) {
      unawaited(PushNotificationService.instance.stop());
      CallSignalingService.instance.stopListeningForIncomingCalls();
    }
    super.dispose();
  }

  void _handleNotificationTap(Map<String, dynamic> payload) {
    if (!mounted) return;
    final route = AdaptivePortalShell.resolveNotificationRoute(
      payload,
      AuthController.instance.currentRole,
    );
    if (route == '/messages' || route.startsWith('/messages?')) {
      final uri = Uri.tryParse(route);
      final peerId = uri?.queryParameters['peer']?.trim().isNotEmpty == true
          ? uri!.queryParameters['peer']!.trim()
          : payload['sender_id']?.toString().trim();
      final threadId = uri?.queryParameters['thread']?.trim().isNotEmpty == true
          ? uri!.queryParameters['thread']!.trim()
          : payload['thread_id']?.toString().trim();
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MessagesScreen(
            initialPeerId:
                (peerId != null && peerId.isNotEmpty) ? peerId : null,
            initialThreadId:
                (threadId != null && threadId.isNotEmpty) ? threadId : null,
          ),
        ),
      );
      return;
    }
    _navigateToRoute(route);
  }

  void _handleSystemBack() {
    if (_tabHistory.isNotEmpty) {
      final previous = _tabHistory.removeLast();
      setState(() {
        _currentTabIndex = previous;
        _isNavBarVisible = true;
        _scrollAccumulator = 0.0;
      });
      return;
    }

    if (_currentTabIndex != 0) {
      setState(() {
        _currentTabIndex = 0;
        _isNavBarVisible = true;
        _scrollAccumulator = 0.0;
      });
      return;
    }

    final now = DateTime.now();
    if (_lastBackPressAt != null &&
        now.difference(_lastBackPressAt!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressAt = now;
    if (!mounted) return;
    final colors = context.appColors;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Press back again to exit'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.fg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _switchTab(int index) {
    if (index == _currentTabIndex) return;
    _tabHistory.remove(index);
    _tabHistory.add(_currentTabIndex);
    if (_tabHistory.length > 8) {
      _tabHistory.removeAt(0);
    }
    setState(() {
      _currentTabIndex = index;
      _isNavBarVisible = true;
      _scrollAccumulator = 0.0;
    });
  }

  void _onTabSelected(int index) {
    AppHaptics.selection();
    final role = AuthController.instance.currentRole;
    if ((role == UserRole.student || role == UserRole.admin) && index == 3) {
      AdaptivePortalShell.markAllNoticesSeen();
    }
    _switchTab(index);
  }

  bool _handleBodyScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    // Reveal chrome if the user pulls down at the top (overscroll < 0)
    if (notification is OverscrollNotification && notification.overscroll < 0) {
      if (!_isNavBarVisible) {
        setState(() {
          _isNavBarVisible = true;
          _scrollAccumulator = 0.0;
        });
      }
      return false;
    }

    // If viewport metrics change (e.g. after TopAppBar collapses) and content
    // no longer scrolls or is back at the top, restore the chrome safely.
    if (notification is ScrollMetricsNotification) {
      if (!_isNavBarVisible &&
          (notification.metrics.maxScrollExtent <= 0 ||
              notification.metrics.pixels <= 16)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _isNavBarVisible) return;
          setState(() {
            _isNavBarVisible = true;
            _scrollAccumulator = 0.0;
          });
        });
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0.0;
      final pixels = notification.metrics.pixels;

      if (pixels <= 16) {
        if (!_isNavBarVisible) {
          setState(() {
            _isNavBarVisible = true;
            _scrollAccumulator = 0.0;
          });
        }
        return false;
      }

      // Only hide/reveal on genuine user drag gestures (ignore programmatic scrolls)
      if (notification.dragDetails == null) return false;

      if (delta > 0) {
        // Only hide chrome when there is enough scrollable content beyond the
        // collapsed TopAppBar height, otherwise collapsing traps the viewport.
        if (notification.metrics.maxScrollExtent <= 80) return false;

        // Scrolling down (content moving up) -> hide after 18dp
        _scrollAccumulator =
            _scrollAccumulator > 0 ? _scrollAccumulator + delta : delta;
        if (_scrollAccumulator > 18 && _isNavBarVisible) {
          setState(() {
            _isNavBarVisible = false;
            _scrollAccumulator = 0.0;
          });
        }
      } else if (delta < 0) {
        // Scrolling up / pulling down a little -> reveal quickly after 8dp
        _scrollAccumulator =
            _scrollAccumulator < 0 ? _scrollAccumulator + delta : delta;
        if (_scrollAccumulator < -8 && !_isNavBarVisible) {
          setState(() {
            _isNavBarVisible = true;
            _scrollAccumulator = 0.0;
          });
        }
      }
    }
    return false;
  }

  void _showMoreSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MoreSheet(
        onNavigate: _navigateToRoute,
      ),
    );
  }

  void _navigateToRoute(String route) {
    Widget target;
    switch (route) {
      case '/student/dashboard':
        _switchTab(0);
        return;
      case '/student/routine':
        _switchTab(1);
        return;
      case '/student/progress':
        _switchTab(2);
        return;
      case '/student/notices':
      case '/notices':
        AdaptivePortalShell.markAllNoticesSeen();
        if (AuthController.instance.currentRole == UserRole.teacher) {
          target = const TeacherNoticesScreen();
          break;
        }
        _switchTab(3);
        return;
      case '/teacher/dashboard':
        _switchTab(0);
        return;
      case '/teacher/attendance':
        _switchTab(1);
        return;
      case '/teacher/grades':
        _switchTab(2);
        return;
      case '/teacher/routine':
        _switchTab(3);
        return;
      case '/admin/dashboard':
        _switchTab(0);
        return;
      case '/admin/users':
        _switchTab(1);
        return;
      case '/admin/routine':
        _switchTab(2);
        return;
      case '/admin/notices':
        AdaptivePortalShell.markAllNoticesSeen();
        _switchTab(3);
        return;
      case '/messages':
        target = const MessagesScreen();
        break;
      case '/materials':
        target = const MaterialsScreen();
        break;
      case '/students':
        target = const StudentsScreen();
        break;
      case '/teachers':
        target = const TeachersScreen();
        break;
      case '/profile':
        target = AuthController.instance.currentRole == UserRole.teacher
            ? const TeacherProfileScreen()
            : const ProfileScreen();
        break;
      case '/settings':
        target = const SettingsScreen();
        break;
      case '/teacher/assignments':
        target = const TeacherAssignmentsScreen();
        break;
      case '/teacher/advising':
        target = const TeacherAdvisingScreen();
        break;
      case '/teacher/payroll':
        target = const TeacherPayrollScreen();
        break;
      case '/teacher/profile':
        target = const TeacherProfileScreen();
        break;
      case '/teacher/id-card':
        target = const IdCardRequestScreen();
        break;
      case '/teacher/materials':
        target = const TeacherMaterialsScreen();
        break;
      case '/teacher/notices':
        AdaptivePortalShell.markAllNoticesSeen();
        target = const TeacherNoticesScreen();
        break;
      case '/admin/departments':
        target = const AdminDepartmentsScreen();
        break;
      case '/admin/finance':
        target = const AdminFinanceScreen();
        break;
      case '/student/attendance':
        target = const StudentAttendanceScreen();
        break;
      case '/student/payments':
        target = const StudentPaymentsScreen();
        break;
      case '/student/advising':
        target = const StudentAdvisingScreen();
        break;
      case '/student/assignments':
        target = const StudentAssignmentsScreen();
        break;
      case '/student/admit-card':
        target = const ExamAdmitCardScreen();
        break;
      case '/student/id-card':
        target = const IdCardRequestScreen();
        break;
      case '/admin/analytics':
        target = const AdminAnalyticsScreen();
        break;
      case '/admin/programs':
        target = const AdminProgramsScreen();
        break;
      case '/admin/results':
        target = const AdminResultsScreen();
        break;
      case '/admin/promotion':
        target = const AdminPromotionScreen();
        break;
      case '/admin/certificates':
        target = const AdminCertificatesScreen();
        break;
      case '/admin/id-cards':
        target = const AdminIdCardsScreen();
        break;
      case '/admin/settings':
        target = const AdminSettingsScreen();
        break;
      default:
        return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => target),
    );
  }

  Widget _buildMaintenanceLockdown(BuildContext context, AppColors colors) {
    final rawReason = SupabaseService.instance.maintenanceReason.trim();
    final reason = rawReason.isNotEmpty
        ? rawReason
        : AppLocale.tr('settings.maintenanceReason');
    final instName = SupabaseService.instance.institutionName;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.xl),
                borderRadius: AppRadius.xl,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: colors.warningSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.engineering_outlined,
                        color: colors.warning,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      instName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.brand,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppLocale.tr('settings.maintenanceActive'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      reason,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: colors.fgMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    UcButton(
                      label: AppLocale.tr('settings.signOut'),
                      variant: UcButtonVariant.dangerTonal,
                      width: double.infinity,
                      height: 48,
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      onPressed: () async {
                        final rootNav =
                            Navigator.of(context, rootNavigator: true);
                        final hasLogin = context
                                .findAncestorWidgetOfExactType<MaterialApp>()
                                ?.routes
                                ?.containsKey('/login') ??
                            false;
                        await AuthController.instance.logout();
                        if (!rootNav.mounted) return;
                        if (hasLogin) {
                          rootNav.pushNamedAndRemoveUntil(
                            '/login',
                            (_) => false,
                          );
                        } else {
                          rootNav.pushAndRemoveUntil(
                            MaterialPageRoute(
                              builder: (_) => const LoginScreen(),
                            ),
                            (_) => false,
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isTablet = screenWidth >= 600;
    final isExtended = screenWidth >= 840;

    return ListenableBuilder(
      listenable: Listenable.merge([
        AuthController.instance,
        SupabaseService.instance.systemSettingsNotifier,
        AppLocale.localeNotifier,
      ]),
      builder: (context, _) {
        final role = AuthController.instance.currentRole;

        if (SupabaseService.instance.maintenanceMode &&
            !AdminSettingsScreen.isSuperAdmin(AuthController.instance.user)) {
          return _buildMaintenanceLockdown(context, colors);
        }

        List<String> tabTitles;
        List<Widget> tabScreens;

        switch (role) {
          case UserRole.student:
            tabTitles = [
              AppLocale.pick('Student Portal', 'শিক্ষার্থী পোর্টাল'),
              AppLocale.pick('Class Routine', 'ক্লাস রুটিন'),
              AppLocale.pick('Academic Progress', 'একাডেমিক অগ্রগতি'),
              AppLocale.pick('Campus Notices', 'ক্যাম্পাস নোটিশ'),
              AppLocale.pick('Menu', 'মেনু'),
            ];
            tabScreens = [
              StudentDashboardScreen(onNavigate: _navigateToRoute),
              const RoutineScreen(),
              const ProgressScreen(embedded: true),
              const NoticesScreen(),
              MoreSheet(embedded: true, onNavigate: _navigateToRoute),
            ];
            break;

          case UserRole.teacher:
            tabTitles = [
              AppLocale.pick('Faculty Portal', 'শিক্ষক পোর্টাল'),
              AppLocale.pick('Attendance Hub', 'উপস্থিতি কেন্দ্র'),
              AppLocale.pick('Gradebook', 'গ্রেডবুক'),
              AppLocale.pick('Teaching Routine', 'পাঠদান রুটিন'),
              AppLocale.pick('Menu', 'মেনু'),
            ];
            tabScreens = [
              TeacherDashboardScreen(onNavigate: _navigateToRoute),
              const AttendanceHubScreen(embedded: true),
              const GradebookScreen(embedded: true),
              const TeacherRoutineScreen(embedded: true),
              MoreSheet(embedded: true, onNavigate: _navigateToRoute),
            ];
            break;

          case UserRole.admin:
            tabTitles = [
              AppLocale.pick('Campus Admin Console', 'ক্যাম্পাস অ্যাডমিন কনসোল'),
              AppLocale.pick('User Accounts', 'ব্যবহারকারী অ্যাকাউন্ট'),
              AppLocale.pick('Master Routine', 'মাস্টার রুটিন'),
              AppLocale.pick('Broadcasts', 'বার্তা ও ঘোষণা'),
              AppLocale.pick('Menu', 'মেনু'),
            ];
            tabScreens = [
              AdminDashboardScreen(onNavigate: _navigateToRoute),
              const AdminUsersScreen(embedded: true),
              const AdminRoutineScreen(embedded: true),
              const AdminNoticesScreen(embedded: true),
              MoreSheet(embedded: true, onNavigate: _navigateToRoute),
            ];
            break;
        }

        final activeIndex =
            _currentTabIndex >= tabScreens.length ? 0 : _currentTabIndex;
        if (_hydratedRole != role) {
          _hydratedRole = role;
          _hydratedTabs
            ..clear()
            ..add(activeIndex);
        } else {
          _hydratedTabs.add(activeIndex);
        }
        final appTitle = tabTitles[activeIndex];

        final bodyContent = IndexedStack(
          key: ValueKey<String>('portal_tabs_${role.name}'),
          index: activeIndex,
          children: List<Widget>.generate(
            tabScreens.length,
            (i) => _hydratedTabs.contains(i)
                ? KeyedSubtree(
                    key: ValueKey<String>('${role.name}_$i'),
                    child: tabScreens[i],
                  )
                : const SizedBox.shrink(),
          ),
        );

        if (isTablet) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _handleSystemBack();
            },
            child: Scaffold(
            backgroundColor: colors.canvas,
            resizeToAvoidBottomInset: false,
            body: Row(
              children: [
                ValueListenableBuilder<Map<String, int>>(
                  valueListenable: AdaptivePortalShell.notificationBadges,
                  builder: (context, badges, _) {
                    return NavigationRail(
                      selectedIndex: activeIndex,
                      onDestinationSelected: _onTabSelected,
                      extended: isExtended,
                      minWidth: 72.0,
                      minExtendedWidth: 228.0,
                      backgroundColor: colors.surface,
                      useIndicator: true,
                      indicatorColor: colors.brandSoft,
                      indicatorShape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      selectedIconTheme: IconThemeData(color: colors.brand),
                      unselectedIconTheme: IconThemeData(color: colors.fgMuted),
                      selectedLabelTextStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.brand,
                      ),
                      unselectedLabelTextStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.fgMuted,
                      ),
                      leading: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: colors.surface2,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            border: Border.all(color: colors.line, width: 1.0),
                          ),
                          alignment: Alignment.center,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            child: const BrandLogo(size: 28),
                          ),
                        ),
                      ),
                      trailing: Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: IconButton(
                              icon: const Icon(Icons.tune),
                              tooltip: 'Campus Hub & Settings',
                              onPressed: _showMoreSheet,
                            ),
                          ),
                        ),
                      ),
                      destinations:
                          _buildRailDestinations(role, badges, colors),
                    );
                  },
                ),
                VerticalDivider(thickness: 1, width: 1, color: colors.line),
                Expanded(
                  child: Scaffold(
                    backgroundColor: colors.canvas,
                    appBar: TopAppBar(
                      title: appTitle,
                      onNavigate: _navigateToRoute,
                    ),
                    body: bodyContent,
                  ),
                ),
              ],
            ),
          ),
          );
        }

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _handleSystemBack();
          },
          child: Scaffold(
          backgroundColor: colors.canvas,
          extendBody: true,
          body: Stack(
            children: [
              SafeArea(
            bottom: false,
            child: Column(
              children: [
                ClipRect(
                  child: AnimatedAlign(
                    alignment: Alignment.bottomCenter,
                    heightFactor: _isNavBarVisible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _isNavBarVisible ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      child: IgnorePointer(
                        ignoring: !_isNavBarVisible,
                        child: TopAppBar(
                          title: appTitle,
                          onNavigate: _navigateToRoute,
                          showAvatar: activeIndex != 4,
                          includeSafeArea: false,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleBodyScrollNotification,
                    child: bodyContent,
                  ),
                ),
              ],
            ),
          ),
            ],
          ),
          bottomNavigationBar: AnimatedSlide(
            offset: _isNavBarVisible ? Offset.zero : const Offset(0, 1.45),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: _isNavBarVisible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: IgnorePointer(
                ignoring: !_isNavBarVisible,
                child: BottomNavBar(
                  selectedIndex: activeIndex,
                  onTabSelected: _onTabSelected,
                ),
              ),
            ),
          ),
        ),
        );
      },
    );
  }

  List<NavigationRailDestination> _buildRailDestinations(
    UserRole role,
    Map<String, int> badges,
    AppColors colors,
  ) {
    switch (role) {
      case UserRole.student:
        return [
          NavigationRailDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: Text(AppLocale.pick('Home', 'হোম')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.calendar_today_outlined),
            selectedIcon: const Icon(Icons.calendar_today_rounded),
            label: Text(AppLocale.tr('nav.routine')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.leaderboard_outlined),
            selectedIcon: const Icon(Icons.leaderboard_rounded),
            label: Text(AppLocale.tr('nav.progress')),
          ),
          NavigationRailDestination(
            icon: Badge(
              isLabelVisible: (badges['notices'] ?? 0) > 0,
              label: Text('${badges['notices'] ?? 0}'),
              child: const Icon(Icons.campaign_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: (badges['notices'] ?? 0) > 0,
              label: Text('${badges['notices'] ?? 0}'),
              child: const Icon(Icons.campaign_rounded),
            ),
            label: Text(AppLocale.tr('nav.notices')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.widgets_outlined),
            selectedIcon: const Icon(Icons.widgets_rounded),
            label: Text(AppLocale.tr('nav.more')),
          ),
        ];

      case UserRole.teacher:
        return [
          NavigationRailDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: Text(AppLocale.pick('Home', 'হোম')),
          ),
          NavigationRailDestination(
            icon: Badge(
              isLabelVisible: (badges['live_attendance'] ?? 0) > 0,
              backgroundColor: colors.success,
              smallSize: 8,
              child: const Icon(Icons.qr_code_scanner_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: (badges['live_attendance'] ?? 0) > 0,
              backgroundColor: colors.success,
              smallSize: 8,
              child: const Icon(Icons.qr_code_scanner),
            ),
            label: Text(AppLocale.tr('nav.attendance')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.fact_check_outlined),
            selectedIcon: const Icon(Icons.fact_check),
            label: Text(AppLocale.tr('nav.grades')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.schedule_outlined),
            selectedIcon: const Icon(Icons.schedule),
            label: Text(AppLocale.tr('nav.routine')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.grid_view_outlined),
            selectedIcon: const Icon(Icons.grid_view),
            label: Text(AppLocale.tr('nav.more')),
          ),
        ];

      case UserRole.admin:
        return [
          NavigationRailDestination(
            icon: const Icon(Icons.admin_panel_settings_outlined),
            selectedIcon: const Icon(Icons.admin_panel_settings),
            label: Text(AppLocale.pick('Overview', 'সারসংক্ষেপ')),
          ),
          NavigationRailDestination(
            icon: Badge(
              isLabelVisible: (badges['pending_users'] ?? 0) > 0,
              backgroundColor: colors.danger,
              label: Text('${badges['pending_users'] ?? 0}'),
              child: const Icon(Icons.manage_accounts_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: (badges['pending_users'] ?? 0) > 0,
              backgroundColor: colors.danger,
              label: Text('${badges['pending_users'] ?? 0}'),
              child: const Icon(Icons.manage_accounts),
            ),
            label: Text(AppLocale.tr('nav.users')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.calendar_today_outlined),
            selectedIcon: const Icon(Icons.calendar_today),
            label: Text(AppLocale.tr('nav.routine')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.broadcast_on_personal_outlined),
            selectedIcon: const Icon(Icons.broadcast_on_personal),
            label: Text(AppLocale.pick('Broadcasts', 'ঘোষণা')),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.grid_view_outlined),
            selectedIcon: const Icon(Icons.grid_view),
            label: Text(AppLocale.tr('nav.more')),
          ),
        ];
    }
  }
}
