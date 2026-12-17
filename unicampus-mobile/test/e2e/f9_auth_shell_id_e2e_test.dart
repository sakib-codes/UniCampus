import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/push_notification_service.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/auth/forgot_password_screen.dart';
import 'package:unicampus_mobile/src/features/auth/login_screen.dart';
import 'package:unicampus_mobile/src/features/auth/register_screen.dart';
import 'package:unicampus_mobile/src/features/auth/reset_password_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/id_card_request_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/settings_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_button.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';
import 'package:unicampus_mobile/src/widgets/shell/more_sheet.dart';
import 'package:unicampus_mobile/src/widgets/shell/top_app_bar.dart';

import 'e2e_test_helpers.dart';

void main() {
  setUpAll(() {
    setUpE2eEnvironment();
  });

  setUp(() async {
    await resetE2eEnvironment();
  });

  tearDown(() async {
    await resetE2eEnvironment();
  });

  Future<void> signInThroughLoginUi(
    WidgetTester tester, {
    required String email,
    required String expectedShellTitle,
  }) async {
    await resetE2eEnvironment(loggedOut: true);
    await pumpApp(tester, initialRoute: '/login');

    expect(find.text('Welcome back'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, email);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Enter password'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'pass1234');
    await tester.tap(find.text('Sign In').last);
    await tester.pumpAndSettle();

    expect(find.byType(AdaptivePortalShell), findsOneWidget);
    expect(find.text(expectedShellTitle), findsOneWidget);
    expect(AuthController.instance.isAuthenticated, isTrue);
  }

  group('Tier 1: Feature 9 — Auth, Shell & ID Card Happy Paths', () {
    testWidgets(
      'T1-F9-01: Login routes Student, Teacher, and Admin emails to matching portal shells',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        await signInThroughLoginUi(
          tester,
          email: 'nadia.student@unicampus.edu.bd',
          expectedShellTitle: 'Student Portal',
        );
        expect(AuthController.instance.currentRole, UserRole.student);

        await signInThroughLoginUi(
          tester,
          email: 'kamal.teacher@unicampus.edu.bd',
          expectedShellTitle: 'Faculty Portal',
        );
        expect(AuthController.instance.currentRole, UserRole.teacher);

        await signInThroughLoginUi(
          tester,
          email: 'registrar.admin@unicampus.edu.bd',
          expectedShellTitle: 'Campus Admin Console',
        );
        expect(AuthController.instance.currentRole, UserRole.admin);
      },
    );

    testWidgets(
      'T1-F9-02: Multi-step Student and Teacher registration completes 4 steps cleanly',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        // Part A: Student 4-step registration
        await resetE2eEnvironment(loggedOut: true);
        await pumpApp(tester, initialRoute: '/register');

        expect(find.text('Step 1 of 4'), findsOneWidget);
        expect(find.text('Choose your role'), findsOneWidget);
        await tester.tap(find.text('Student'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('Step 2 of 4'), findsOneWidget);
        expect(find.text('Basic Info'), findsOneWidget);
        await enterAuthField(tester, 'Full Name', 'Tanvir Ahmed');
        await enterAuthField(tester, 'Email Address', 'tanvir@unicampus.edu.bd');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('Step 3 of 4'), findsOneWidget);
        expect(find.text('Student Portal'), findsOneWidget);
        await enterAuthField(tester, 'Roll Number', '26-CSE-0042');
        await scrollAndTap(tester, find.text('Continue'));

        expect(find.text('Step 4 of 4'), findsOneWidget);
        expect(find.text('Set Password'), findsOneWidget);
        await enterAuthField(tester, 'New Password', 'secure123');
        await enterAuthField(tester, 'Confirm Password', 'secure123');
        await scrollAndTap(tester, find.text('Create Account'));

        // Flush RegisterScreen 1000ms _redirectTimer cleanly.
        await tester.pump(const Duration(milliseconds: 1100));
        await tester.pumpAndSettle();

        expect(AuthController.instance.user.name, 'Tanvir Ahmed');
        expect(AuthController.instance.user.role, UserRole.student);

        // Part B: Teacher 4-step registration
        await resetE2eEnvironment(loggedOut: true);
        await pumpApp(tester, initialRoute: '/register');

        await tester.tap(find.text('Teacher'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        await enterAuthField(tester, 'Full Name', 'Dr. Nafisa Chowdhury');
        await enterAuthField(tester, 'Email Address', 'nafisa@unicampus.edu.bd');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('Teacher Portal'), findsOneWidget);
        await enterAuthField(tester, 'Designation', 'Associate Professor');
        await scrollAndTap(tester, find.text('Continue'));

        expect(find.text('Step 4 of 4'), findsOneWidget);
        await enterAuthField(tester, 'New Password', 'faculty123');
        await enterAuthField(tester, 'Confirm Password', 'faculty123');
        await scrollAndTap(tester, find.text('Create Account'));

        await tester.pump(const Duration(milliseconds: 1100));
        await tester.pumpAndSettle();

        expect(AuthController.instance.user.name, 'Dr. Nafisa Chowdhury');
        expect(AuthController.instance.user.role, UserRole.teacher);
        expect(AuthController.instance.user.designation, 'Associate Professor');
      },
    );

    testWidgets(
      'T1-F9-03: AdaptivePortalShell switches bottom tabs, NavigationRail, MoreSheet role, and dept_admin badges',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent();
        await pumpApp(tester, initialRoute: '/portal');

        expect(find.text('Student Portal'), findsOneWidget);

        await tester.tap(find.byTooltip('Routine'));
        await tester.pumpAndSettle();
        expect(find.text('Class Routine'), findsOneWidget);

        await tester.tap(find.byTooltip('Progress'));
        await tester.pumpAndSettle();
        expect(find.text('Academic Progress'), findsWidgets);

        // Open MoreSheet and switch to Faculty
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        expect(find.text('Workspace Role'), findsOneWidget);

        await scrollAndTap(tester, find.text('Faculty'));
        expect(AuthController.instance.currentRole, UserRole.teacher);
        await tester.tap(find.byTooltip('Home'));
        await tester.pumpAndSettle();
        expect(find.text('Faculty Portal'), findsOneWidget);

        // Open MoreSheet and switch to Admin
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('Admin'));
        expect(AuthController.instance.currentRole, UserRole.admin);
        await tester.tap(find.byTooltip('Overview'));
        await tester.pumpAndSettle();
        expect(find.text('Campus Admin Console'), findsOneWidget);

        // Tablet viewport uses NavigationRail and surfaces pending_users badge in MoreSheet
        setViewport(tester, kTabletPortraitSize);
        loginAsDeptAdmin(departmentId: 'dept-cse-1', departmentCode: 'CSE');
        AdaptivePortalShell.notificationBadges.value = <String, int>{
          'notices': 2,
          'messages': 1,
          'pending_users': 4,
          'live_attendance': 0,
        };
        await pumpApp(tester, initialRoute: '/portal');
        expect(find.byType(NavigationRail), findsOneWidget);

        await tester.tap(find.byTooltip('Campus Hub & Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Role Approvals'), findsOneWidget);
        expect(find.text('4'), findsWidgets);
        await dismissModalSheet(tester);
      },
    );

    testWidgets(
      'T1-F9-04: TopAppBar Account Quick Sheet opens ID label, Settings, and signs out to /login',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent(name: 'Nadia Rahman');
        await pumpApp(tester, initialRoute: '/portal');

        final avatarInBar = find.descendant(
          of: find.byType(TopAppBar),
          matching: find.byType(UcAvatar),
        );
        expect(avatarInBar, findsOneWidget);
        await tester.tap(avatarInBar);
        await tester.pumpAndSettle();

        expect(find.text('Digital Student ID'), findsOneWidget);
        expect(find.text('Settings & Appearance'), findsOneWidget);

        await tester.tap(find.text('Settings & Appearance'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.tap(avatarInBar);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sign Out'));
        await tester.pumpAndSettle();

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(AuthController.instance.isAuthenticated, isFalse);
      },
    );

    testWidgets(
      'T1-F9-05: IdCardRequestScreen flips 3D card, submits free initial card, and submits BDT 500 reissue',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final student = loginAsStudent(
          name: 'Nadia Rahman',
          campusId: '26-CSE-0011',
          bloodGroup: 'O+',
          emergencyPhone: '+8801811000001',
        );

        await pumpScreen(
          tester,
          IdCardRequestScreen(
            userOverride: student,
            initialRequestsOverride: const [],
          ),
        );

        expect(find.byType(QrImageView), findsOneWidget);
        await tester.tap(find.textContaining('Show Back'));
        await tester.pumpAndSettle();
        expect(find.text('O+'), findsOneWidget);
        expect(find.text('+8801811000001'), findsOneWidget);

        await scrollAndTap(
          tester,
          find.text('Issue Physical ID Card (Free)'),
        );
        expect(find.text('QUEUED FOR PRINT'), findsOneWidget);
        expect(find.text('Request Reissue (BDT 500)'), findsOneWidget);

        await clearSnackBars(tester);
        await scrollAndTap(tester, find.text('Nagad'));
        await tester.enterText(
          find.widgetWithText(TextField, 'Supporting Note / GD Reference (Optional)'),
          'GD-2026-8841',
        );
        await scrollAndTap(tester, find.text('Request Reissue (BDT 500)'));

        expect(find.text('BDT 500'), findsOneWidget);
        expect(find.textContaining('queued for print'), findsWidgets);
      },
    );

    testWidgets(
      'T1-F9-06: ForgotPasswordScreen validates email and navigates through ResetPasswordScreen strength flow',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await resetE2eEnvironment(loggedOut: true);
        await pumpApp(tester, initialRoute: '/login');

        await tester.enterText(
          find.byType(TextField).first,
          'nadia.student@unicampus.edu.bd',
        );
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Forgot password?'));
        await tester.pumpAndSettle();
        expect(find.byType(ForgotPasswordScreen), findsOneWidget);

        // Invalid email rejected
        await enterAuthField(tester, 'Institutional Email', 'bad-email');
        await scrollAndTap(tester, find.text('Send Reset Link'));
        expect(
          find.text('Please enter a valid institutional email address'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        // Valid email pushes ResetPasswordScreen
        await enterAuthField(
          tester,
          'Institutional Email',
          'nadia.student@unicampus.edu.bd',
        );
        await scrollAndTap(tester, find.text('Send Reset Link'));
        expect(find.byType(ResetPasswordScreen), findsOneWidget);

        // Strength indicator transitions Weak -> Strong
        await enterAuthField(tester, 'New Password', 'abc');
        expect(find.text('Weak'), findsOneWidget);

        await enterAuthField(tester, 'New Password', 'UniCampus#2026');
        expect(find.text('Strong'), findsOneWidget);
        await enterAuthField(tester, 'Confirm New Password', 'UniCampus#2026');
        await scrollAndTap(
          tester,
          find.widgetWithText(UcButton, 'Reset Password'),
        );

        expect(find.text('✓  Password reset successfully!'), findsOneWidget);
        // Flush 1600ms _redirectTimer cleanly.
        await tester.pump(const Duration(milliseconds: 1700));
        await tester.pumpAndSettle();
      },
    );
  });

  group('Tier 2: Feature 9 — Auth, Shell & ID Card Edge & Security Cases', () {
    testWidgets(
      'T2-F9-01: LoginScreen rejects empty/invalid email and short password without authenticating',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await resetE2eEnvironment(loggedOut: true);
        await pumpApp(tester, initialRoute: '/login');

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(
          find.text('Please enter a valid institutional email address'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        await tester.enterText(find.byType(TextField).first, 'invalid-email');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(
          find.text('Please enter a valid institutional email address'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        await tester.enterText(
          find.byType(TextField).first,
          'student@unicampus.edu.bd',
        );
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).last, '123');
        await tester.tap(find.text('Sign In').last);
        await tester.pumpAndSettle();
        expect(
          find.text('Password must be at least 6 characters'),
          findsOneWidget,
        );
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(AuthController.instance.isAuthenticated, isFalse);
      },
    );

    testWidgets(
      'T2-F9-02: RegisterScreen rejects mismatched/short passwords, empty teacher designation, and Live Retry Loading Options',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await resetE2eEnvironment(loggedOut: true);

        // Part A: Demo Mode Step 3 short & mismatched password rejection
        await pumpScreen(tester, const RegisterScreen());
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        await enterAuthField(tester, 'Full Name', 'Rafiul Islam');
        await enterAuthField(tester, 'Email Address', 'rafiul@unicampus.edu.bd');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        await enterAuthField(tester, 'Roll Number', '26-CSE-0099');
        await scrollAndTap(tester, find.text('Continue'));

        await enterAuthField(tester, 'New Password', '123');
        await enterAuthField(tester, 'Confirm Password', '123');
        await scrollAndTap(tester, find.text('Create Account'));
        expect(
          find.text('Password must be at least 6 characters long'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        await enterAuthField(tester, 'New Password', 'secret123');
        await enterAuthField(tester, 'Confirm Password', 'different123');
        await scrollAndTap(tester, find.text('Create Account'));
        expect(find.text('Passwords do not match'), findsOneWidget);

        // Part B: Teacher missing designation guard in Demo Mode
        await pumpScreen(tester, const RegisterScreen());
        await tester.tap(find.text('Teacher'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await enterAuthField(tester, 'Full Name', 'Dr. Hasan');
        await enterAuthField(tester, 'Email Address', 'hasan@unicampus.edu.bd');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('Continue'));
        expect(find.text('Please enter your designation'), findsOneWidget);

        // Part C: Live Mode Step 2 Retry Loading Options & missing-department guard
        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const RegisterScreen());
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        await enterAuthField(tester, 'Full Name', 'Rafiul Islam');
        await enterAuthField(tester, 'Email Address', 'rafiul@unicampus.edu.bd');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('Retry Loading Options'), findsOneWidget);
        await enterAuthField(tester, 'Roll Number', '26-CSE-0099');
        await scrollAndTap(tester, find.text('Continue'));
        expect(find.text('Please select a department'), findsOneWidget);
      },
    );

    testWidgets(
      'T2-F9-03: IdCardRequestScreen enforces allowedStatuses and Live Mode payment bypass guard',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        expect(IdCardRequestItem.allowedStatuses, isNot(contains('rejected')));
        expect(
          () => SupabaseService.instance.updateIdCardRequestStatus(
            requestId: 'IDC-2026-001',
            status: 'rejected',
          ),
          throwsArgumentError,
        );

        final student = loginAsStudent();
        SupabaseService.instance.setLiveModeForTesting(true);
        const existingInitial = IdCardRequestItem(
          id: 'IDC-2026-0001',
          userId: '11111111-1111-4111-8111-111111111101',
          academicId: '26-CSE-0011',
          fullName: 'Nadia Rahman',
          role: 'student',
          departmentCode: 'CSE',
          departmentName: 'Computer Science & Engineering',
          requestType: 'initial',
          reason: 'First-Time Issuance',
          feeAmount: 0,
          paymentStatus: 'free',
          status: 'collected',
          createdAt: '2026-01-10T09:00:00Z',
          updatedAt: '2026-01-12T09:00:00Z',
        );

        await pumpScreen(
          tester,
          IdCardRequestScreen(
            userOverride: student,
            initialRequestsOverride: const [existingInitial],
          ),
        );

        // M3 Target: Client in Live Mode must NOT allow self-entering 'Verified Payment TrxID' to bypass Accounts verification.
        expect(find.textContaining('Verified Payment TrxID'), findsNothing);
      },
    );

    testWidgets(
      'T2-F9-04: TopAppBar overlays and MoreSheet render at 320x568 and 640x360 keyboard viewInsets without overflow',
      (tester) async {
        loginAsStudent();

        setViewport(tester, kCompactSmallSize);
        await pumpApp(tester, initialRoute: '/portal');
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        expect(find.byType(MoreSheet), findsOneWidget);
        expect(tester.takeException(), isNull);

        await dismissModalSheet(tester);

        setViewport(tester, kLandscapePhoneSize, keyboardInsetBottom: 140);
        await tester.tap(find.byTooltip('Search'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Notifications'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'T2-F9-05: Live Mode MoreSheet hides role switcher, AuthController guards role switches, and push/badge scopes isolate dept_admin',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final student = loginAsStudent(
          id: '11111111-1111-4111-8111-111111111101',
          departmentId: 'dept-cse-uuid',
        );
        SupabaseService.instance.setLiveModeForTesting(true);

        // Live-mode AdaptivePortalShell keeps Student locked to Student Portal and hides Workspace Role switcher
        await pumpApp(tester, initialRoute: '/portal');
        expect(find.text('Student Portal'), findsOneWidget);
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        expect(find.text('Workspace Role'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Sign Out'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Sign Out'), findsOneWidget);

        AuthController.instance.switchRole(UserRole.admin);
        await tester.pumpAndSettle();
        expect(AuthController.instance.currentRole, UserRole.student);

        AuthController.instance.login(UserRole.teacher);
        await tester.pumpAndSettle();
        expect(AuthController.instance.currentRole, UserRole.student);

        // PushNotificationService target scoping across role/department/user
        final push = PushNotificationService.instance;
        expect(
          push.matchesTarget(
            {'target_type': 'department', 'target_department_id': 'dept-cse-uuid'},
            uid: student.id,
            user: student,
          ),
          isTrue,
        );
        expect(
          push.matchesTarget(
            {'target_type': 'department', 'target_department_id': 'dept-eee-uuid'},
            uid: student.id,
            user: student,
          ),
          isFalse,
        );
        expect(
          push.matchesTarget(
            {'target_type': 'role', 'target_role': 'teacher'},
            uid: student.id,
            user: student,
          ),
          isFalse,
        );

        // Switch to dept_admin in Demo Mode to verify Role Approvals badge in MoreSheet UI
        SupabaseService.instance.setLiveModeForTesting(false);
        loginAsDeptAdmin(departmentId: 'dept-cse-uuid', departmentCode: 'CSE');
        AdaptivePortalShell.notificationBadges.value = <String, int>{
          'notices': 1,
          'messages': 3,
          'pending_users': 2,
          'live_attendance': 0,
        };
        await pumpScreen(tester, const MoreSheet());
        expect(find.text('Role Approvals'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
      },
    );
  });
}
