import 'dart:async';

import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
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
import '../../features/messages/services/call_signaling_service.dart';
import '../../features/messages/widgets/active_call_sheet.dart';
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
import 'bottom_nav_bar.dart';
import 'more_sheet.dart';
import 'top_app_bar.dart';

/// Responsive role-aware navigation shell for UniCampus Mobile.
///
/// Adapts dynamically across form factors:
/// - Compact phones (<600dp): 5-tab [BottomNavBar] with smooth [PageTransitionSwitcher].
/// - Medium tablets (600–839dp): 72dp compact [NavigationRail].
/// - Expanded tablets (>=840dp): 228dp extended [NavigationRail] with labels.
class AdaptivePortalShell extends StatefulWidget {
  const AdaptivePortalShell({super.key});

  /// Global notification badge counts for real-time shell indicators.
  static final ValueNotifier<Map<String, int>> notificationBadges =
      ValueNotifier<Map<String, int>>({
    'notices': 3,
    'messages': 2,
    'pending_users': 7,
    'live_attendance': 1,
  });

  @override
  State<AdaptivePortalShell> createState() => _AdaptivePortalShellState();
}

class _AdaptivePortalShellState extends State<AdaptivePortalShell> {
  int _currentTabIndex = 0;
  bool _isNavBarVisible = true;
  double _scrollAccumulator = 0.0;

  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _messagesSub;
  StreamSubscription<List<Map<String, dynamic>>>? _attendanceSub;
  StreamSubscription<List<Map<String, dynamic>>>? _profilesSub;

  @override
  void initState() {
    super.initState();
    _initRealtimeBadges();
  }

  void _initRealtimeBadges() {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) return;

    final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;

    _noticesSub = supabase.streamNotices().listen((rows) {
      _updateBadge('notices', rows.length);
    }, onError: (_) {});

    if (uid.isNotEmpty) {
      CallSignalingService.instance.listenForIncomingCalls(
        uid,
        AuthController.instance.user.name,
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

    if (AuthController.instance.currentRole == UserRole.admin) {
      _profilesSub = supabase.streamAllProfiles().listen((rows) {
        final pendingCount =
            rows.where((r) => r['account_status'] == 'pending').length;
        _updateBadge('pending_users', pendingCount);
      }, onError: (_) {});

      supabase
          .fetchAllProfiles(accountStatus: 'pending')
          .then((pending) {
        if (mounted) {
          _updateBadge('pending_users', pending.length);
        }
      }).catchError((_) {});
    }
  }

  void _updateBadge(String key, int count) {
    final next = Map<String, int>.from(AdaptivePortalShell.notificationBadges.value);
    next[key] = count;
    AdaptivePortalShell.notificationBadges.value = next;
  }

  @override
  void dispose() {
    _noticesSub?.cancel();
    _messagesSub?.cancel();
    _attendanceSub?.cancel();
    _profilesSub?.cancel();
    super.dispose();
  }

  void _onTabSelected(int index) {
    AppHaptics.selection();
    setState(() {
      _currentTabIndex = index;
      _isNavBarVisible = true;
      _scrollAccumulator = 0.0;
    });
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
        setState(() => _currentTabIndex = 0);
        return;
      case '/student/routine':
        setState(() => _currentTabIndex = 1);
        return;
      case '/student/progress':
        setState(() => _currentTabIndex = 2);
        return;
      case '/student/notices':
      case '/notices':
        setState(() => _currentTabIndex = 3);
        return;
      case '/teacher/dashboard':
        setState(() => _currentTabIndex = 0);
        return;
      case '/teacher/attendance':
        setState(() => _currentTabIndex = 1);
        return;
      case '/teacher/grades':
        setState(() => _currentTabIndex = 2);
        return;
      case '/teacher/routine':
        setState(() => _currentTabIndex = 3);
        return;
      case '/admin/dashboard':
        setState(() => _currentTabIndex = 0);
        return;
      case '/admin/users':
        setState(() => _currentTabIndex = 1);
        return;
      case '/admin/routine':
        setState(() => _currentTabIndex = 2);
        return;
      case '/admin/notices':
        setState(() => _currentTabIndex = 3);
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
        target = const TeacherNoticesScreen();
        break;
      case '/admin/departments':
        target = const AdminDepartmentsScreen();
        break;
      case '/admin/finance':
        target = const AdminFinanceScreen();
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

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isTablet = screenWidth >= 600;
    final isExtended = screenWidth >= 840;

    return ListenableBuilder(
      listenable: AuthController.instance,
      builder: (context, _) {
        final role = AuthController.instance.currentRole;

        List<String> tabTitles;
        List<Widget> tabScreens;

        switch (role) {
          case UserRole.student:
            tabTitles = const [
              'Student Portal',
              'Class Routine',
              'Academic Progress',
              'Campus Notices',
              'Menu',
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
            tabTitles = const [
              'Faculty Portal',
              'Attendance Hub',
              'Gradebook',
              'Teaching Routine',
              'Menu',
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
            tabTitles = const [
              'Campus Admin Console',
              'User Accounts',
              'Master Routine',
              'Broadcasts',
              'Menu',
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
        final appTitle = tabTitles[activeIndex];

        final bodyContent = PageTransitionSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, primaryAnimation, secondaryAnimation) {
            return FadeThroughTransition(
              animation: primaryAnimation,
              secondaryAnimation: secondaryAnimation,
              child: child,
            );
          },
          child: KeyedSubtree(
            key: ValueKey<String>('${role.name}_$activeIndex'),
            child: tabScreens[activeIndex],
          ),
        );

        if (isTablet) {
          return Scaffold(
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
          );
        }

        return Scaffold(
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
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: CallSignalingService.instance,
                  builder: (_, _) => const ActiveCallOverlay(),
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
          const NavigationRailDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: Text('Home'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.calendar_today_outlined),
            selectedIcon: Icon(Icons.calendar_today_rounded),
            label: Text('Routine'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.leaderboard_outlined),
            selectedIcon: Icon(Icons.leaderboard_rounded),
            label: Text('Progress'),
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
            label: const Text('Notices'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.widgets_outlined),
            selectedIcon: Icon(Icons.widgets_rounded),
            label: Text('More'),
          ),
        ];

      case UserRole.teacher:
        return [
          const NavigationRailDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: Text('Home'),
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
            label: const Text('Attendance'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: Text('Grades'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.schedule_outlined),
            selectedIcon: Icon(Icons.schedule),
            label: Text('Routine'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view),
            label: Text('More'),
          ),
        ];

      case UserRole.admin:
        return [
          const NavigationRailDestination(
            icon: Icon(Icons.admin_panel_settings_outlined),
            selectedIcon: Icon(Icons.admin_panel_settings),
            label: Text('Overview'),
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
            label: const Text('Users'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.calendar_today_outlined),
            selectedIcon: Icon(Icons.calendar_today),
            label: Text('Routine'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.broadcast_on_personal_outlined),
            selectedIcon: Icon(Icons.broadcast_on_personal),
            label: Text('Broadcasts'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view),
            label: Text('More'),
          ),
        ];
    }
  }
}
