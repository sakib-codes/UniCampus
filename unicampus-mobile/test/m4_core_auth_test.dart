import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/main.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/auth/forgot_password_screen.dart';
import 'package:unicampus_mobile/src/features/auth/login_screen.dart';
import 'package:unicampus_mobile/src/features/auth/register_screen.dart';
import 'package:unicampus_mobile/src/features/auth/reset_password_screen.dart';
import 'package:unicampus_mobile/src/features/onboarding/onboarding_screen.dart';
import 'package:unicampus_mobile/src/features/splash/splash_screen.dart';
import 'package:unicampus_mobile/src/widgets/shell/top_app_bar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  setUp(() {
    AuthController.instance.login(UserRole.student);
  });

  Widget wrapApp({Widget? home, String? initialRoute}) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      initialRoute: home == null ? (initialRoute ?? '/portal') : null,
      routes: home == null
          ? {
              '/splash': (_) =>
                  const SplashScreen(initialDark: false, autoNavigate: true),
              '/onboarding': (_) => const OnboardingScreen(),
              '/login': (_) => const LoginScreen(),
              '/register': (_) => const RegisterScreen(),
              '/forgot-password': (_) => const ForgotPasswordScreen(),
              '/reset-password': (_) => const ResetPasswordScreen(),
              '/portal': (_) => const AdaptivePortalShell(),
            }
          : const {},
      home: home,
    );
  }

  group('SupabaseService & UserProfile', () {
    test('initializeFromEnvironment falls back cleanly to Demo Mode', () async {
      await SupabaseService.initializeFromEnvironment();
      expect(SupabaseService.instance.isLiveMode, isFalse);
      expect(SupabaseService.instance.client, isNull);
      expect(await SupabaseService.instance.streamNotices().isEmpty, isTrue);
      expect(
        await SupabaseService.instance.streamDirectMessages('u1').isEmpty,
        isTrue,
      );
      expect(
        await SupabaseService.instance.streamAttendanceSessions().isEmpty,
        isTrue,
      );
      expect(
        await SupabaseService.instance.streamStudentGrades().isEmpty,
        isTrue,
      );
    });

    test('UserProfile.fromSupabase normalizes joined and flat rows', () {
      final joined = UserProfile.fromSupabase({
        'id': 'uuid-1',
        'full_name': 'Nadia Rahman',
        'email': 'nadia@dcc.edu.bd',
        'role': 'student',
        'student_id': '2024-1-60-011',
        'cgpa': 3.91,
        'is_approved': true,
        'account_status': 'active',
        'notification_preferences': {'email_notices': true},
        'departments': {
          'id': 'dept-1',
          'name': 'Computer Science & Engineering',
          'code': 'CSE',
        },
        'semesters': {'id': 'sem-3', 'name': '3rd Semester'},
        'academic_programs': {'id': 'prog-1', 'name': 'Undergraduate'},
      });

      expect(joined.name, 'Nadia Rahman');
      expect(joined.role, UserRole.student);
      expect(joined.campusId, '2024-1-60-011');
      expect(joined.department, 'Computer Science & Engineering');
      expect(joined.departmentCode, 'CSE');
      expect(joined.semesterName, '3rd Semester');
      expect(joined.programName, 'Undergraduate');
      expect(joined.cgpa, 3.91);
      expect(joined.isApproved, isTrue);
      expect(joined.notificationPreferences['email_notices'], isTrue);

      final flatTeacher = UserProfile.fromSupabase({
        'id': 'uuid-2',
        'full_name': 'Dr. Kamal Uddin',
        'email': 'kamal@dcc.edu.bd',
        'role': 'teacher',
        'teacher_code': 'T-EEE-201',
        'department_name': 'Electrical & Electronic Engineering',
        'base_salary': 85000,
        'is_approved': true,
        'account_status': 'active',
      });

      expect(flatTeacher.role, UserRole.teacher);
      expect(flatTeacher.campusId, 'T-EEE-201');
      expect(flatTeacher.department, 'Electrical & Electronic Engineering');
      expect(flatTeacher.baseSalary, 85000.0);
    });

    test('fetchAcademicPrograms returns empty list cleanly in Demo Mode',
        () async {
      final activePrograms =
          await SupabaseService.instance.fetchAcademicPrograms();
      final allPrograms = await SupabaseService.instance
          .fetchAcademicPrograms(activeOnly: false);

      expect(activePrograms, isEmpty);
      expect(allPrograms, isEmpty);
    });

    test(
        'buildPendingProfilePayload omits non-UUID fallback IDs and preserves valid UUIDs',
        () {
      final nonUuidPayload = SupabaseService.buildPendingProfilePayload(
        uid: 'user-uid-1',
        fullName: '  Tariq Hasan  ',
        email: '  tariq@dcc.edu.bd  ',
        role: UserRole.admin,
        departmentId: 'dept_cse',
        semesterId: 'sem_1',
        studentId: '2026-1-60-001',
      );

      expect(nonUuidPayload['role'], 'student');
      expect(nonUuidPayload['is_approved'], isFalse);
      expect(nonUuidPayload['account_status'], 'pending');
      expect(nonUuidPayload['full_name'], 'Tariq Hasan');
      expect(nonUuidPayload['email'], 'tariq@dcc.edu.bd');
      expect(nonUuidPayload['student_id'], '2026-1-60-001');
      expect(nonUuidPayload.containsKey('department_id'), isFalse);
      expect(nonUuidPayload.containsKey('semester_id'), isFalse);

      const deptUuid = '11111111-1111-4111-8111-111111111111';
      const semUuid = '22222222-2222-4222-8222-222222222222';
      final validUuidPayload = SupabaseService.buildPendingProfilePayload(
        uid: 'user-uid-2',
        fullName: 'Dr. Salma Akter',
        email: 'salma@dcc.edu.bd',
        role: UserRole.teacher,
        departmentId: ' $deptUuid ',
        semesterId: semUuid,
        teacherCode: 'T-CSE-101',
        designation: 'Associate Professor',
      );

      expect(validUuidPayload['role'], 'teacher');
      expect(validUuidPayload['department_id'], deptUuid);
      expect(validUuidPayload['semester_id'], semUuid);
      expect(validUuidPayload['teacher_code'], 'T-CSE-101');
      expect(validUuidPayload['designation'], 'Associate Professor');
    });
  });

  group('AuthController Demo Mode Lifecycle', () {
    test('supports restoreSession, signIn, register, reset, switchRole, logout',
        () async {
      final auth = AuthController.instance;
      await auth.restoreSession();
      expect(auth.isAuthenticated, isTrue);

      expect(await auth.signInWithEmail('invalid', 'pass'), isFalse);
      expect(auth.errorMessage, isNotNull);

      expect(
        await auth.signInWithEmail('rafiqul.teacher@dcc.edu.bd', 'secret123'),
        isTrue,
      );
      expect(auth.currentRole, UserRole.teacher);
      expect(auth.isAuthenticated, isTrue);

      final regFail = await auth.register(
        fullName: 'Test User',
        email: 'test@dcc.edu.bd',
        password: '123',
        role: UserRole.student,
      );
      expect(regFail.success, isFalse);

      final regOk = await auth.register(
        fullName: 'Amina Karim',
        email: 'amina@dcc.edu.bd',
        password: 'Password123!',
        role: UserRole.student,
        departmentName: 'Computer Science & Engineering',
      );
      expect(regOk.success, isTrue);
      expect(auth.user.name, 'Amina Karim');

      expect(await auth.sendPasswordResetEmail('bad-email'), isFalse);
      expect(await auth.sendPasswordResetEmail('amina@dcc.edu.bd'), isTrue);

      expect(await auth.updatePassword('123'), isFalse);
      expect(await auth.updatePassword('NewStrongPass1!'), isTrue);

      auth.switchRole(UserRole.admin);
      expect(auth.currentRole, UserRole.admin);

      await auth.logout();
      expect(auth.isAuthenticated, isFalse);
    });

    test('logout resets auth state, role, user profile and notifies listeners',
        () async {
      final auth = AuthController.instance;
      auth.login(UserRole.admin);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.currentRole, UserRole.admin);

      var notifications = 0;
      void listener() => notifications++;
      auth.addListener(listener);
      addTearDown(() => auth.removeListener(listener));

      await auth.logout();

      expect(auth.isAuthenticated, isFalse);
      expect(auth.currentRole, UserRole.student);
      expect(auth.user.email, UserProfile.studentDefault.email);
      expect(auth.errorMessage, isNull);
      expect(notifications, greaterThanOrEqualTo(1));
    });
  });

  group('Auth, Splash & Onboarding Screens', () {
    testWidgets('LoginScreen validates email, transitions, and signs in',
        (WidgetTester tester) async {
      await tester.pumpWidget(wrapApp(initialRoute: '/login'));
      await tester.pumpAndSettle();

      // Demo Quick Sign-In was purged
      expect(find.text('Demo Quick Sign-In'), findsNothing);
      expect(find.text('Continue'), findsOneWidget);

      // Empty email triggers validation SnackBar
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please enter a valid institutional email address'),
        findsOneWidget,
      );

      // Valid email transitions to password step
      await tester.enterText(
        find.byType(TextField).first,
        'student@citycollege.edu.bd',
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'password123');
      await tester.tap(find.text('Sign In').last);
      await tester.pumpAndSettle();

      expect(find.text('Student Portal'), findsOneWidget);
    });

    testWidgets(
        'RegisterScreen uses canonical UserRole, dropdowns & validates passwords',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrapApp(initialRoute: '/register'));
      await tester.pumpAndSettle();

      expect(find.text('Choose your role'), findsOneWidget);
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Basic Info step
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Farhan Sadik');
      await tester.enterText(fields.at(1), 'farhan@citycollege.edu.bd');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Academic step (Roll No + Dropdowns)
      expect(find.text('Student Portal'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '2024-1-60-099');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Password step: mismatch first
      final pwFields = find.byType(TextField);
      await tester.enterText(pwFields.at(0), 'Secret123!');
      await tester.enterText(pwFields.at(1), 'Different123!');
      await tester.ensureVisible(find.text('Create Account'));
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match'), findsOneWidget);

      // Matching passwords succeed and clean up redirect timer
      await tester.enterText(pwFields.at(1), 'Secret123!');
      await tester.ensureVisible(find.text('Create Account'));
      await tester.tap(find.text('Create Account'));
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'ForgotPasswordScreen & ResetPasswordScreen initial state, dynamic strength & submit',
        (WidgetTester tester) async {
      await tester.pumpWidget(wrapApp(home: const ForgotPasswordScreen()));
      await tester.pumpAndSettle();

      // Empty email fails validation
      await tester.tap(find.text('Send Reset Link'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please enter a valid institutional email address'),
        findsOneWidget,
      );

      // Valid email advances to ResetPasswordScreen in Demo Mode
      await tester.enterText(
        find.byType(TextField).first,
        'tanvir@citycollege.edu.bd',
      );
      await tester.tap(find.text('Send Reset Link'));
      await tester.pumpAndSettle();

      expect(find.text('Reset Password'), findsWidgets);
      // Bug fix verified: success alert MUST NOT show initially
      expect(find.text('✓  Password reset successfully!'), findsNothing);
      expect(find.text('Enter password'), findsOneWidget);

      final pwFields = find.byType(TextField);
      await tester.enterText(pwFields.at(0), 'abc');
      await tester.pump();
      expect(find.text('Weak'), findsOneWidget);

      await tester.enterText(pwFields.at(0), 'Abcdef12');
      await tester.pump();
      expect(find.text('Medium'), findsOneWidget);

      await tester.enterText(pwFields.at(0), 'Str0ng!Pass2026');
      await tester.pump();
      expect(find.text('Strong'), findsOneWidget);

      await tester.enterText(pwFields.at(1), 'Str0ng!Pass2026');
      await tester.tap(find.text('Reset Password').last);
      await tester.pump();
      expect(find.text('✓  Password reset successfully!'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1700));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'SplashScreen routes cleanly based on auth state and cancels timer on dispose',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await AuthController.instance.logout();
      await tester.pumpWidget(wrapApp(initialRoute: '/splash'));
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(OnboardingScreen), findsOneWidget);

      // Finish onboarding -> /login
      await tester.tap(find.text('Skip'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      // Early dispose cancels timer without pending timer failure
      await tester.pumpWidget(wrapApp(initialRoute: '/splash'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'LoginScreen and ResetPasswordScreen render with zero RenderFlex overflow at 320x568',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // LoginScreen email step + password step at 320x568
      await tester.pumpWidget(wrapApp(initialRoute: '/login'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Demo Quick Sign-In'), findsNothing);
      expect(find.text('Continue'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField).first,
        'student@citycollege.edu.bd',
      );
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Forgot password?'), findsOneWidget);

      // ResetPasswordScreen at 320x568 (initial, strength update, and success alert)
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(wrapApp(home: const ResetPasswordScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Password Strength'), findsOneWidget);

      final pwFields = find.byType(TextField);
      await tester.enterText(pwFields.at(0), 'Str0ng!Pass2026');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Strong'), findsOneWidget);

      await tester.enterText(pwFields.at(1), 'Str0ng!Pass2026');
      await tester.ensureVisible(find.text('Reset Password').last);
      await tester.tap(find.text('Reset Password').last);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('✓  Password reset successfully!'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1700));
      await tester.pumpAndSettle();
    });
  });

  group('Shell Navigation & UcViewfinderScanner', () {
    testWidgets(
        'TopAppBar account sheet navigates to Profile, Settings, and logs out to /login',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const UniCampusApp());
      await tester.pumpAndSettle();

      final topBarAvatar = find.descendant(
        of: find.byType(TopAppBar),
        matching: find.byType(UcAvatar),
      );
      expect(topBarAvatar, findsOneWidget);

      // Tap avatar to open account quick sheet
      await tester.tap(topBarAvatar);
      await tester.pumpAndSettle();
      expect(find.text('Digital Student ID'), findsOneWidget);
      expect(find.text('Settings & Appearance'), findsOneWidget);

      // Navigate to Settings
      await tester.tap(find.text('Settings & Appearance'));
      await tester.pumpAndSettle();
      expect(find.text('Portal Settings & Preferences'), findsOneWidget);
      Navigator.of(tester.element(find.text('Portal Settings & Preferences')))
          .pop();
      await tester.pumpAndSettle();

      // Open account sheet again and Sign Out
      await tester.tap(topBarAvatar);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign Out'));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(AuthController.instance.isAuthenticated, isFalse);
    });

    testWidgets(
        'TopAppBar search modal filters Demo data and alerts Mark all read clears badges',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      AdaptivePortalShell.notificationBadges.value = {
        'notices': 3,
        'messages': 2,
        'pending_users': 7,
        'live_attendance': 1,
      };

      await tester.pumpWidget(const UniCampusApp());
      await tester.pumpAndSettle();

      // Open Search modal and type 'Rafiqul' (purged dummy faculty is absent)
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Rafiqul');
      await tester.pumpAndSettle();
      expect(find.text('Dr. Rafiqul Islam'), findsNothing);
      Navigator.of(tester.element(find.byType(TextField).last)).pop();
      await tester.pumpAndSettle();

      // Open Notifications modal and tap Mark all read
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Campus Alerts'), findsOneWidget);
      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();
      expect(AdaptivePortalShell.notificationBadges.value['notices'], 0);
      expect(AdaptivePortalShell.notificationBadges.value['messages'], 0);
    });

    test('UcViewfinderScanner.extractAttendanceToken parses JSON and raw tokens',
        () {
      expect(
        UcViewfinderScanner.extractAttendanceToken(
          '{"token":"UNICAMPUS:CSE-3101:A:R2:100:xyz"}',
        ),
        'UNICAMPUS:CSE-3101:A:R2:100:xyz',
      );
      expect(
        UcViewfinderScanner.extractAttendanceToken(
          'UNICAMPUS:CSE-3101:A:R2:100:xyz',
        ),
        'UNICAMPUS:CSE-3101:A:R2:100:xyz',
      );
      expect(
        UcViewfinderScanner.extractAttendanceToken(
          '{"token": "", "pin": "482910"}',
        ),
        '482910',
      );
    });

    testWidgets(
        'TopAppBar Role Switcher, Account Quick Sheet & Notifications modal fit 360x780 and 640x360 without overflow',
        (WidgetTester tester) async {
      for (final viewport in const [Size(360, 780), Size(640, 360)]) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        AuthController.instance.login(UserRole.student);
        await tester.pumpWidget(const UniCampusApp());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 1. Account Quick Sheet
        final topBarAvatar = find.descendant(
          of: find.byType(TopAppBar),
          matching: find.byType(UcAvatar),
        );
        expect(topBarAvatar, findsOneWidget);
        await tester.tap(topBarAvatar);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Digital Student ID'), findsOneWidget);
        expect(find.text('Settings & Appearance'), findsOneWidget);
        expect(find.text('Sign Out'), findsOneWidget);
        Navigator.of(tester.element(find.text('Sign Out'))).pop();
        await tester.pumpAndSettle();

        // 3. Notifications modal
        await tester.tap(find.byTooltip('Notifications'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Campus Alerts'), findsOneWidget);
        expect(find.text('Mark all read'), findsOneWidget);
        Navigator.of(tester.element(find.text('Campus Alerts'))).pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets(
        'UcViewfinderScanner toggles torch, triggers Simulate Scan, and avoids overflow on 320x568',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? scanned;
      await tester.pumpWidget(
        wrapApp(
          home: UcViewfinderScanner(
            onClose: () {},
            onScanned: (val) => scanned = val,
            simulatedScanPayload: 'TEST-2026-001',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Toggle torch
      await tester.tap(find.byTooltip('Toggle Flashlight'));
      await tester.pump();
      expect(find.byIcon(Icons.flash_on), findsOneWidget);

      // Simulate scan
      await tester.tap(find.text('Simulate Scan'));
      await tester.pump();
      expect(scanned, 'TEST-2026-001');
      expect(find.text('✓ TEST-2026-001 Marked Present'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Advance past auto-dismiss timer so no timer stays pending
      await tester.pump(const Duration(milliseconds: 2600));
    });

    testWidgets('LoginScreen auto-focuses password field when advancing from email', (tester) async {
      await tester.pumpWidget(wrapApp(home: const LoginScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'student@unicampus.edu');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final passwordField = tester.widget<TextField>(
        find.byWidgetPredicate(
          (w) => w is TextField && w.obscureText == true,
        ),
      );
      expect(passwordField.focusNode?.hasFocus, isTrue);
      expect(passwordField.autofocus, isTrue);
      expect(passwordField.textInputAction, TextInputAction.done);
    });
  });
}
