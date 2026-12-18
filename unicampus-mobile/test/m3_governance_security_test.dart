import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_certificates_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_departments_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_finance_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_id_cards_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_notices_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_promotion_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_results_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_settings_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_users_screen.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/auth/register_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/id_card_request_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/settings_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  setUp(() async {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.updateLocalSystemSettings(
      AdminSystemSettingsData.defaults(),
    );
    AppLocale.resetForTesting();
    SettingsScreen.resetBiometricOverridesForTesting();
    AppTheme.currentThemeMode = ThemeMode.light;
    AdaptivePortalShell.notificationBadges.value = <String, int>{
      'notices': 0,
      'messages': 0,
      'pending_users': 0,
      'live_attendance': 0,
    };
    AuthController.instance.login(UserRole.student);
  });

  Widget wrapScreen(Widget child) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppTheme.themeModeNotifier,
        AppLocale.localeNotifier,
      ]),
      builder: (_, _) {
        return MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: AppTheme.currentThemeMode,
          home: child,
        );
      },
    );
  }

  UserProfile makeDeptAdmin() {
    AuthController.instance.login(UserRole.admin);
    final profile = AuthController.instance.user.copyWith(
      id: 'da-cse-1',
      name: 'Dept Admin CSE',
      adminRole: 'dept_admin',
      departmentId: 'dept-cse-1',
      departmentCode: 'CSE',
      department: 'Computer Science & Engineering',
      isApproved: true,
      accountStatus: 'active',
    );
    AuthController.instance.applyLocalProfileUpdate(profile);
    return profile;
  }

  group('M3 Security, Registration, Shell & Settings Governance', () {
    test('AdaptivePortalShell.resolvePushBadgeKey & countScopedPendingUsers isolate dept_admin', () {
      expect(
        AdaptivePortalShell.resolvePushBadgeKey(
          const {'category': 'messages'},
          UserRole.student,
        ),
        'messages',
      );
      expect(
        AdaptivePortalShell.resolvePushBadgeKey(
          const {'category': 'live_attendance'},
          UserRole.teacher,
        ),
        'live_attendance',
      );
      expect(
        AdaptivePortalShell.resolvePushBadgeKey(
          const {'category': 'pending_user'},
          UserRole.admin,
        ),
        'pending_users',
      );
      expect(
        AdaptivePortalShell.resolvePushBadgeKey(
          const {'category': 'pending_user'},
          UserRole.student,
        ),
        'notices',
      );

      final deptAdmin = makeDeptAdmin();
      final pendingRows = <Map<String, dynamic>>[
        {'account_status': 'pending', 'role': 'student', 'department_id': 'dept-cse-1'},
        {'account_status': 'pending', 'role': 'teacher', 'department_id': 'dept-cse-1'},
        {'account_status': 'pending', 'role': 'admin', 'department_id': 'dept-cse-1'},
        {'account_status': 'pending', 'role': 'student', 'department_id': 'dept-eee-1'},
        {'account_status': 'active', 'role': 'student', 'department_id': 'dept-cse-1'},
      ];
      expect(
        AdaptivePortalShell.countScopedPendingUsers(pendingRows, deptAdmin),
        2,
      );

      // Fail-closed when dept_admin has empty or null departmentId
      final emptyDeptAdmin = deptAdmin.copyWith(departmentId: '');
      final nullDeptAdmin = UserProfile(
        id: 'da-null',
        name: 'Dept Admin Null',
        email: 'danull@edu.bd',
        role: UserRole.admin,
        adminRole: 'dept_admin',
        department: 'Unassigned',
        departmentId: null,
        campusId: 'A-99',
        avatarUrl: '',
      );
      expect(
        AdaptivePortalShell.countScopedPendingUsers(pendingRows, emptyDeptAdmin),
        0,
      );
      expect(
        AdaptivePortalShell.countScopedPendingUsers(pendingRows, nullDeptAdmin),
        0,
      );
    });

    testWidgets('IdCardRequestScreen hides TrxID bypass in Live Mode', (tester) async {
      SupabaseService.instance.setLiveModeForTesting(true);
      final student = AuthController.instance.user;
      const existing = IdCardRequestItem(
        id: 'IDC-1',
        userId: 'u1',
        academicId: '26-CSE-01',
        fullName: 'Nadia Rahman',
        role: 'student',
        departmentCode: 'CSE',
        departmentName: 'Computer Science & Engineering',
        requestType: 'initial',
        reason: 'First-Time Issuance',
        feeAmount: 0,
        paymentStatus: 'free',
        status: 'collected',
        createdAt: '2026-01-01',
        updatedAt: '2026-01-02',
      );

      await tester.pumpWidget(
        wrapScreen(
          IdCardRequestScreen(
            userOverride: student,
            initialRequestsOverride: const [existing],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Verified Payment TrxID'), findsNothing);
      expect(
        find.textContaining('start as Payment Pending'),
        findsOneWidget,
      );
    });

    testWidgets('RegisterScreen populates Demo Mode dropdowns and optional BD credential sections', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await AuthController.instance.logout();
      await tester.pumpWidget(wrapScreen(const RegisterScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'Nafis Karim');
      await tester.enterText(find.byType(TextField).at(1), 'nafis@edu.bd');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Pre-populated Demo dropdowns
      expect(find.text('ACADEMIC PROGRAM'), findsOneWidget);
      expect(find.text('Undergraduate (B.Sc. / B.A. / BBA / Honours)'), findsOneWidget);
      expect(find.text('Computer Science & Engineering'), findsOneWidget);
      expect(find.text('1st Semester'), findsOneWidget);

      // Expand optional Board Exam & Admission Payment section
      await tester.ensureVisible(
        find.text('Board Exams & Admission Payment (Optional)'),
      );
      await tester.tap(find.text('Board Exams & Admission Payment (Optional)'));
      await tester.pumpAndSettle();
      expect(find.text('Previous Board Exam (SSC / HSC / Equivalent)'), findsOneWidget);
      expect(find.text('Admission Fee Payment (Optional)'), findsOneWidget);
    });

    testWidgets('SettingsScreen persists biometric preference and switches EN/BN locale', (tester) async {
      String? persistedVal = 'true';
      SettingsScreen.testBiometricReadOverride = (_) async => persistedVal;
      SettingsScreen.testBiometricWriteOverride = (_, v) async {
        persistedVal = v;
      };

      await tester.pumpWidget(wrapScreen(const SettingsScreen()));
      await tester.pumpAndSettle();

      // Scroll biometric toggle into the ListView viewport before inspecting/tapping
      await tester.scrollUntilVisible(
        find.text('Biometric Fingerprint Unlock'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      // Loaded persisted true -> toggle off persists false
      final switchTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Biometric Fingerprint Unlock'),
      );
      expect(switchTile.value, isTrue);

      await tester.tap(find.text('Biometric Fingerprint Unlock'));
      await tester.pumpAndSettle();
      expect(persistedVal, 'false');

      // Switch EN -> বাংলা
      await tester.scrollUntilVisible(
        find.text('Language & Regional'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Language & Regional'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('বাংলা (BN)'));
      await tester.pumpAndSettle();
      expect(AppLocale.current, 'bn');
      expect(find.text('সেটিংস'), findsWidgets);
    });

    testWidgets('AdaptivePortalShell enforces maintenance_mode for non-super-admin roles while keeping Super Admin unblocked', (tester) async {
      SupabaseService.instance.updateLocalSystemSettings(
        const AdminSystemSettingsData(
          maintenanceMode: true,
          maintenanceReason: 'Database Maintenance Window',
        ),
      );

      AuthController.instance.login(UserRole.student);
      await tester.pumpWidget(wrapScreen(const AdaptivePortalShell()));
      await tester.pumpAndSettle();
      expect(find.text('Portal Under Scheduled Maintenance'), findsOneWidget);
      expect(find.text('Database Maintenance Window'), findsOneWidget);
      expect(find.text('Sign Out'), findsOneWidget);

      makeDeptAdmin();
      await tester.pumpWidget(wrapScreen(const AdaptivePortalShell()));
      await tester.pumpAndSettle();
      expect(find.text('Database Maintenance Window'), findsOneWidget);

      AuthController.instance.login(UserRole.admin);
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(adminRole: 'super_admin'),
      );
      await tester.pumpWidget(wrapScreen(const AdaptivePortalShell()));
      await tester.pumpAndSettle();
      expect(find.text('Campus Admin Console'), findsOneWidget);
    });
  });

  group('M3 dept_admin Governance Scoping & Isolation', () {
    testWidgets('AdminDepartmentsScreen supports 1..20 terms and program/billing fields in create & edit while blocking dept_admin create/delete', (tester) async {
      AuthController.instance.login(UserRole.admin);
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(adminRole: 'super_admin'),
      );

      await tester.pumpWidget(wrapScreen(const AdminDepartmentsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ Add Department'));
      await tester.pumpAndSettle();

      expect(find.text('Academic Program'), findsOneWidget);
      expect(find.text('Credit Mode'), findsOneWidget);
      expect(find.text('Billing Model'), findsOneWidget);
      expect(find.text('Per-Credit Rate (BDT)'), findsOneWidget);
      expect(find.text('Monthly Fee (BDT)'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'HSC');
      await tester.enterText(find.byType(TextField).at(1), 'HSC Science');
      await tester.enterText(find.byType(TextField).at(5), '2');
      await tester.ensureVisible(find.text('Create Department & Semesters'));
      await tester.tap(find.text('Create Department & Semesters'));
      await tester.pumpAndSettle();
      expect(find.text('HSC · HSC Science'), findsOneWidget);

      await tester.tap(find.byTooltip('Edit Department').first);
      await tester.pumpAndSettle();
      expect(find.text('Total Semesters / Terms (1–20)'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(5), '1');
      await tester.ensureVisible(find.text('Save Department'));
      await tester.tap(find.text('Save Department'));
      await tester.pumpAndSettle();

      makeDeptAdmin();
      await tester.pumpWidget(wrapScreen(const AdminDepartmentsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('+ Add Department'), findsNothing);
      expect(find.byTooltip('Delete Department'), findsNothing);
    });
    testWidgets('AdminResultsScreen hides term creation/publish and flags incomplete coverage for dept_admin', (tester) async {
      makeDeptAdmin();
      final student = UserProfile.studentDefault.copyWith(
        id: 'stu-1',
        name: 'Tariq Hasan',
        campusId: '26-CSE-10',
        studentId: '26-CSE-10',
        departmentId: 'dept-cse-1',
        departmentCode: 'CSE',
        semesterName: '3rd Semester',
        isApproved: true,
      );

      await tester.pumpWidget(
        wrapScreen(
          AdminResultsScreen(
            initialDepartmentsOverride: const [
              {
                'id': 'dept-cse-1',
                'code': 'CSE',
                'name': 'Computer Science & Engineering',
                'term_labels': ['3rd Semester'],
              },
            ],
            initialExamTermsOverride: const [
              ExamTermItem(
                id: 'term-1',
                programSlug: 'undergraduate',
                academicYear: '2026',
                name: 'Final 2026',
                examType: 'semester_final',
                isPublished: false,
              ),
            ],
            initialStudentsOverride: [student],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+ Exam Term'), findsNothing);
      expect(find.text('Publish'), findsNothing);
      expect(find.text('UGC CGPA 4.00'), findsOneWidget);

      final csv = AdminResultsScreen.buildTabulationCsv(
        [
          TabulationStudentRow(
            student: student,
            subjects: const [],
            gradedCount: 1,
            totalSubjectCount: 2,
            hasIncompleteCoverage: true,
            totalMarks: 80,
            gpaWithoutOptional: 4.0,
            optionalBonusPoints: 0,
            finalGpa: 4.0,
            letterGrade: 'A+',
            isPass: true,
          ),
        ],
        examTermName: 'Final 2026',
        departmentCode: 'CSE',
        gradingScale: 'cgpa_4',
      );
      expect(csv, contains('Passed (Incomplete 1/2)'));
    });

    testWidgets('AdminCertificatesScreen, AdminPromotionScreen, AdminIdCardsScreen, AdminFinanceScreen, and AdminSettingsScreen enforce dept_admin scope', (tester) async {
      makeDeptAdmin();

      final cseStu = UserProfile.studentDefault.copyWith(
        id: 'stu-cse',
        name: 'CSE Student',
        campusId: '26-CSE-1',
        studentId: '26-CSE-1',
        departmentId: 'dept-cse-1',
        departmentCode: 'CSE',
        department: 'Computer Science & Engineering',
        isApproved: true,
      );
      final bbaStu = UserProfile.studentDefault.copyWith(
        id: 'stu-bba',
        name: 'BBA Student',
        campusId: '26-BBA-1',
        studentId: '26-BBA-1',
        departmentId: 'dept-bba-1',
        departmentCode: 'BBA',
        department: 'Business Administration',
        isApproved: true,
      );

      // AdminCertificatesScreen isolates students and certificates
      await tester.pumpWidget(
        wrapScreen(
          AdminCertificatesScreen(
            initialStudentsOverride: [cseStu, bbaStu],
            initialCertificatesOverride: const [
              IssuedCertificateItem(
                id: 'c1',
                certificateNo: 'TC-2026-001',
                studentProfileId: 'stu-cse',
                studentId: '26-CSE-1',
                studentName: 'CSE Student',
                type: 'tc',
                issueDate: '2026-01-10',
                issuedBy: 'Admin',
                createdAt: '2026-01-10',
              ),
              IssuedCertificateItem(
                id: 'c2',
                certificateNo: 'TC-2026-002',
                studentProfileId: 'stu-bba',
                studentId: '26-BBA-1',
                studentName: 'BBA Student',
                type: 'tc',
                issueDate: '2026-01-10',
                issuedBy: 'Admin',
                createdAt: '2026-01-10',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('CSE Student'), findsWidgets);
      expect(find.textContaining('BBA Student'), findsNothing);

      // AdminPromotionScreen filters promotion history by dept_admin deptId
      await tester.pumpWidget(
        wrapScreen(
          AdminPromotionScreen(
            initialDepartmentsOverride: const [
              {'id': 'dept-cse-1', 'code': 'CSE', 'name': 'CSE'},
              {'id': 'dept-bba-1', 'code': 'BBA', 'name': 'BBA'},
            ],
            initialStudentsOverride: [cseStu, bbaStu],
            initialHistoryOverride: const [
              PromotionRecordItem(
                id: 'p1',
                studentProfileId: 'stu-cse',
                studentId: '26-CSE-1',
                studentName: 'CSE Promoted',
                departmentId: 'dept-cse-1',
                academicYear: '2026',
                fromTerm: '1st Semester',
                toTerm: '2nd Semester',
                gpa: 3.8,
                totalMarks: 400,
                status: 'promoted',
                promotedBy: 'Admin',
                createdAt: '2026-01-01',
              ),
              PromotionRecordItem(
                id: 'p2',
                studentProfileId: 'stu-bba',
                studentId: '26-BBA-1',
                studentName: 'BBA Promoted',
                departmentId: 'dept-bba-1',
                academicYear: '2026',
                fromTerm: '1st Semester',
                toTerm: '2nd Semester',
                gpa: 3.6,
                totalMarks: 380,
                status: 'promoted',
                promotedBy: 'Admin',
                createdAt: '2026-01-01',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('CSE Promoted'), findsOneWidget);
      expect(find.textContaining('BBA Promoted'), findsNothing);

      // AdminIdCardsScreen filters queue to CSE
      await tester.pumpWidget(
        wrapScreen(
          const AdminIdCardsScreen(
            initialRequestsOverride: [
              IdCardRequestItem(
                id: 'IDC-CSE-1',
                userId: 'u1',
                academicId: '26-CSE-1',
                fullName: 'CSE Applicant',
                role: 'student',
                departmentCode: 'CSE',
                departmentName: 'Computer Science & Engineering',
                requestType: 'initial',
                reason: 'New',
                feeAmount: 0,
                paymentStatus: 'free',
                status: 'queued_for_print',
                createdAt: '2026-01-01',
                updatedAt: '2026-01-01',
              ),
              IdCardRequestItem(
                id: 'IDC-BBA-1',
                userId: 'u2',
                academicId: '26-BBA-1',
                fullName: 'BBA Applicant',
                role: 'student',
                departmentCode: 'BBA',
                departmentName: 'Business Administration',
                requestType: 'initial',
                reason: 'New',
                feeAmount: 0,
                paymentStatus: 'free',
                status: 'queued_for_print',
                createdAt: '2026-01-01',
                updatedAt: '2026-01-01',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('CSE Applicant'), findsOneWidget);
      expect(find.text('BBA Applicant'), findsNothing);

      // AdminFinanceScreen locks department in Record Payment and blocks Payroll
      await tester.pumpWidget(wrapScreen(const AdminFinanceScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record Payment'));
      await tester.pumpAndSettle();
      expect(find.text('Department (Locked to Scope)'), findsOneWidget);
      Navigator.of(tester.element(find.text('Record Treasury Payment'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Faculty Payroll'));
      await tester.pumpAndSettle();
      expect(find.text('Super Admin Authority Required'), findsOneWidget);

      // AdminSettingsScreen blocks dept_admin
      await tester.pumpWidget(wrapScreen(const AdminSettingsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Institutional Authority Required'), findsOneWidget);

      // AdminUsersScreen hides salary input in ProvisionUserSheet for dept_admin
      await tester.pumpWidget(wrapScreen(const AdminUsersScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Provision Campus User'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Faculty'));
      await tester.pumpAndSettle();
      expect(find.text('Base Salary (BDT)'), findsNothing);
    });

    testWidgets('RegisterScreen Demo Mode strictly scopes departments by selected program without cross-tier leakage', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await AuthController.instance.logout();
      await tester.pumpWidget(wrapScreen(const RegisterScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Sadia Islam');
      await tester.enterText(find.byType(TextField).at(1), 'sadia@edu.bd');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Default is Undergraduate -> CSE selected; Primary/Secondary/HSC must NOT appear in Department dropdown
      expect(
        find.text('Undergraduate (B.Sc. / B.A. / BBA / Honours)'),
        findsOneWidget,
      );
      expect(find.text('Computer Science & Engineering'), findsOneWidget);

      await tester.ensureVisible(find.text('Computer Science & Engineering'));
      await tester.tap(find.text('Computer Science & Engineering'));
      await tester.pumpAndSettle();
      expect(find.text('Business Administration'), findsOneWidget);
      expect(find.text('Primary General (Class 1–5)'), findsNothing);
      expect(find.text('Secondary Science (Class 6–10)'), findsNothing);
      expect(find.text('HSC Science'), findsNothing);
      expect(find.text('M.Sc. in Computer Science'), findsNothing);

      // Dismiss Department menu by selecting Business Administration
      await tester.tap(find.text('Business Administration').last);
      await tester.pumpAndSettle();

      // Switch to Postgraduate -> only Postgraduate departments appear
      await tester.ensureVisible(
        find.text('Undergraduate (B.Sc. / B.A. / BBA / Honours)'),
      );
      await tester.tap(
        find.text('Undergraduate (B.Sc. / B.A. / BBA / Honours)'),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.text('Postgraduate (M.Sc. / M.A. / MBA / Masters)').last);
      await tester.pumpAndSettle();

      expect(find.text('M.Sc. in Computer Science'), findsOneWidget);
      await tester.tap(find.text('M.Sc. in Computer Science'));
      await tester.pumpAndSettle();
      expect(
        find.text('Master of Business Administration (MBA)'),
        findsOneWidget,
      );
      expect(find.text('Primary General (Class 1–5)'), findsNothing);
      expect(find.text('Secondary Science (Class 6–10)'), findsNothing);
      expect(find.text('HSC Science'), findsNothing);
      expect(find.text('Computer Science & Engineering'), findsNothing);

      await tester.tap(find.text('M.Sc. in Computer Science').last);
      await tester.pumpAndSettle();

      // Switch to HSC College -> HSC Science + Academic Group appear
      await tester.ensureVisible(
        find.text('Postgraduate (M.Sc. / M.A. / MBA / Masters)'),
      );
      await tester.tap(
        find.text('Postgraduate (M.Sc. / M.A. / MBA / Masters)'),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.text('Higher Secondary College (Class 11 – 12 · HSC)').last);
      await tester.pumpAndSettle();

      expect(find.text('HSC Science'), findsOneWidget);
      expect(find.text('ACADEMIC GROUP'), findsOneWidget);
      expect(find.text('HSC 1st Year'), findsOneWidget);
    });

    testWidgets('AdminNoticesScreen and AdminPromotionScreen enforce handler-level dept_admin scoping and fail-closed guards', (tester) async {
      final deptAdmin = makeDeptAdmin();
      final emptyDeptAdmin = deptAdmin.copyWith(departmentId: '');

      const ownNotice = NoticeItem(
        id: 'n-cse',
        title: 'CSE Lab Schedule',
        category: 'Academic',
        date: 'Today',
        author: 'Dept Admin CSE',
        authorRole: 'Administration',
        content: 'CSE lab starts at 9 AM.',
        departmentId: 'dept-cse-1',
        departmentName: 'Computer Science & Engineering',
        authorId: 'da-cse-1',
      );
      const otherDeptNotice = NoticeItem(
        id: 'n-eee',
        title: 'EEE Seminar',
        category: 'Academic',
        date: 'Today',
        author: 'Dept Admin EEE',
        authorRole: 'Administration',
        content: 'EEE seminar at 2 PM.',
        departmentId: 'dept-eee-1',
        departmentName: 'Electrical & Electronic Engineering',
        authorId: 'da-eee-1',
      );
      const campusNotice = NoticeItem(
        id: 'n-campus',
        title: 'Campus Holiday Notice',
        category: 'Urgent',
        date: 'Today',
        author: 'Registrar',
        authorRole: 'Administration',
        content: 'Campus closed Friday.',
        departmentName: 'Campus Wide',
        authorId: 'sa-1',
      );

      // Pure handler guard checks for AdminNoticesScreen
      expect(AdminNoticesScreen.canModifyNoticeForUser(ownNotice, deptAdmin), isTrue);
      expect(AdminNoticesScreen.canModifyNoticeForUser(otherDeptNotice, deptAdmin), isFalse);
      expect(AdminNoticesScreen.canModifyNoticeForUser(campusNotice, deptAdmin), isFalse);
      expect(AdminNoticesScreen.canModifyNoticeForUser(ownNotice, emptyDeptAdmin), isFalse);

      final superAdmin = deptAdmin.copyWith(adminRole: 'super_admin');
      expect(AdminNoticesScreen.canModifyNoticeForUser(campusNotice, superAdmin), isTrue);
      expect(AdminNoticesScreen.canModifyNoticeForUser(otherDeptNotice, superAdmin), isTrue);

      // Pure handler guard checks for AdminPromotionScreen
      expect(
        AdminPromotionScreen.canExecutePromotionForDept(
          user: deptAdmin,
          selectedDeptId: 'dept-cse-1',
        ),
        isTrue,
      );
      expect(
        AdminPromotionScreen.canExecutePromotionForDept(
          user: deptAdmin,
          selectedDeptId: 'dept-bba-1',
        ),
        isFalse,
      );
      expect(
        AdminPromotionScreen.canExecutePromotionForDept(
          user: emptyDeptAdmin,
          selectedDeptId: 'dept-cse-1',
        ),
        isFalse,
      );
      expect(
        AdminPromotionScreen.canExecutePromotionForDept(
          user: superAdmin,
          selectedDeptId: 'dept-bba-1',
        ),
        isTrue,
      );

      // Widget scoping check on AdminNoticesScreen
      await tester.pumpWidget(
        wrapScreen(
          const AdminNoticesScreen(
            initialNoticesOverride: [ownNotice, otherDeptNotice, campusNotice],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CSE Lab Schedule'), findsOneWidget);
      expect(find.text('Campus Holiday Notice'), findsOneWidget);
      expect(find.text('EEE Seminar'), findsNothing);
      expect(find.text('CAMPUS'), findsOneWidget);
      expect(find.byTooltip('Pin Notice'), findsOneWidget);
      expect(find.byTooltip('Delete Notice'), findsOneWidget);

      // Pinning own notice preserves departmentId so Unpin & Delete remain available
      await tester.ensureVisible(find.byTooltip('Pin Notice'));
      await tester.tap(find.byTooltip('Pin Notice'));
      await tester.pumpAndSettle();
      expect(find.text('PINNED'), findsOneWidget);
      expect(find.byTooltip('Unpin Notice'), findsOneWidget);
      expect(find.byTooltip('Delete Notice'), findsOneWidget);

      // Deleting own notice removes it while Campus Holiday Notice remains untouched
      await tester.tap(find.byTooltip('Delete Notice'));
      await tester.pumpAndSettle();
      expect(find.text('CSE Lab Schedule'), findsNothing);
      expect(find.text('Campus Holiday Notice'), findsOneWidget);
    });
  });
}
