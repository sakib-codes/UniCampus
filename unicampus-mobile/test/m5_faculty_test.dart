import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/auth/reset_password_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/id_card_request_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/settings_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/attendance_hub_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_advising_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_assignments_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_notices_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_payroll_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_profile_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_button.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_chip_bar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';
import 'package:unicampus_mobile/src/widgets/shell/more_sheet.dart';

final class _FakePlatformFile extends PlatformFile {
  final String _name;
  final Uint8List _bytes;

  _FakePlatformFile(this._name, this._bytes);

  @override
  String get name => _name;

  @override
  Uri get uri => Uri.file(_name);

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => _bytes.length;

  @override
  Future<int?> length() async => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  setUp(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testFilePickerOverride = null;
    SupabaseService.instance.testHttpPostOverride = null;
    AppTheme.currentThemeMode = ThemeMode.light;
    AuthController.instance.login(UserRole.teacher);
  });

  tearDown(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testFilePickerOverride = null;
    SupabaseService.instance.testHttpPostOverride = null;
    AppTheme.currentThemeMode = ThemeMode.system;
    AuthController.instance.login(UserRole.teacher);
  });

  Widget wrapWithApp(Widget home, {bool dark = false}) {
    return MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      routes: {
        '/reset-password': (_) => const ResetPasswordScreen(),
      },
      home: home,
    );
  }

  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('Group 1: Unit Tests (Payroll, Payout Prefs, Profile & Service Guards)', () {
    test('PayslipBreakdown.fromWage computes exact 50/30/20 & 60/30/10 remainder-safe splits', () {
      const demoNov = TeacherWageItem(
        id: 'w1',
        teacherName: 'Dr. Rafiqul Islam',
        teacherCode: 'T-CSE-104',
        departmentName: 'CSE',
        month: 'November 2026',
        baseAmount: 78000,
        allowances: 14040,
        deductions: 3900,
        netAmount: 88140,
        status: 'Pending',
        paymentMethod: 'Bank Transfer',
      );
      final b = demoNov.breakdown;
      expect(b.houseRent, 7020);
      expect(b.medical, 4212);
      expect(b.transport, 2808);
      expect(b.grossEarnings, 92040);
      expect(b.providentFund, 2340);
      expect(b.withholdingTax, 1170);
      expect(b.welfareFund, 390);
      expect(b.netDisbursed, 88140);

      // Odd-number remainder check: zero rounding drift
      const oddWage = TeacherWageItem(
        id: 'w2',
        teacherName: 'Faculty',
        teacherCode: 'T-01',
        departmentName: 'CSE',
        month: 'October 2026',
        baseAmount: 50000,
        allowances: 1003,
        deductions: 777,
        netAmount: 50226,
        status: 'Disbursed',
        paymentMethod: 'Bank Transfer',
      );
      final oddB = oddWage.breakdown;
      expect(oddB.houseRent + oddB.medical + oddB.transport, 1003);
      expect(oddB.providentFund + oddB.withholdingTax + oddB.welfareFund, 777);
    });

    test('TeacherWageItem.computeYtdDisbursed sums only Disbursed cycles in matching year', () {
      final ytd2026 = TeacherWageItem.computeYtdDisbursed(
        MockData.teacherWagesDemo,
        year: '2026',
      );
      expect(ytd2026, 264420);

      final ytd2025 = TeacherWageItem.computeYtdDisbursed(
        MockData.teacherWagesDemo,
        year: '2025',
      );
      expect(ytd2025, 0);
    });

    test('PayoutPreferencesData roundtrips bank, bkash, sslcommerz & unconfigured summaries', () {
      final bank = PayoutPreferencesData.fromJson(
        UserProfile.teacherDefault.payoutPreferences,
        fallbackHolder: 'Dr. Rafiqul Islam',
      );
      expect(bank.channel, 'bank');
      expect(bank.isConfigured, isTrue);
      expect(bank.summaryChannelLabel, 'Bank Transfer');
      expect(bank.summaryDetails, contains('Dutch-Bangla Bank PLC'));

      final bkash = bank.copyWith(channel: 'bkash', bkashNumber: '+880 1712-998877');
      final bkashRoundtrip = PayoutPreferencesData.fromJson(bkash.toJson());
      expect(bkashRoundtrip.summaryChannelLabel, 'bKash Payroll');
      expect(bkashRoundtrip.summaryDetails, '+880 1712-998877');

      final ssl = bank.copyWith(
        channel: 'sslcommerz',
        sslPayoutId: 'SSL-99',
        sslLinkedCard: 'Visa 1234',
      );
      expect(ssl.summaryChannelLabel, 'SSLCommerz Direct');
      expect(ssl.summaryDetails, 'SSL-99 • Visa 1234');

      const empty = PayoutPreferencesData();
      expect(empty.isConfigured, isFalse);
      expect(empty.summaryChannelLabel, 'Not Configured');
      expect(empty.summaryDetails, 'Configure payout account');
    });

    test('UserProfile.teacherDefault is enriched with M5.2 faculty metadata', () {
      const t = UserProfile.teacherDefault;
      expect(t.teacherCode, 'T-CSE-104');
      expect(t.departmentCode, 'CSE');
      expect(t.availabilityStatus, 'In Office');
      expect(t.officeRoom, isNotEmpty);
      expect(t.officeHours, isNotEmpty);
      expect(t.baseSalary, 78000.0);
      expect(t.bloodGroup, 'A+');
      expect(t.payoutPreferences['channel'], 'bank');
      expect(t.socialLinks['researchInterests'], isNotEmpty);
    });

    test('SupabaseService M5.2 Demo Mode guards return safely or throw StateError cleanly', () async {
      final s = SupabaseService.instance;
      expect(s.isLiveMode, isFalse);

      expect(await s.fetchAssignments(), isEmpty);
      expect(await s.fetchAssignmentSubmissions(), isEmpty);
      expect(await s.fetchAdvisingSubmissions(), isEmpty);
      expect(await s.fetchTeacherWages(), isEmpty);

      await s.deleteAssignment('non-uuid');
      expect(await s.streamAssignments().isEmpty, isTrue);
      expect(await s.streamTeacherWages().isEmpty, isTrue);
      expect(
        await s.syncPerCreditInvoiceIfApplicable(
          studentId: '2023-1-60-042',
          studentName: 'Tanvir Hossain',
          departmentName: 'CSE',
          semesterName: '6th Semester',
          enrolledCredits: 12,
          perCreditRate: 4500,
        ),
        isNull,
      );

      expect(() => s.createAssignment({'title': 'Test'}), throwsStateError);
      expect(
        () => s.gradeAssignmentSubmission(
          submissionId: '11111111-1111-4111-8111-111111111111',
          marks: 10,
          feedback: 'Good',
        ),
        throwsStateError,
      );
      expect(
        () => s.reviewAdvisingSubmission(
          submissionId: '11111111-1111-4111-8111-111111111111',
          status: 'approved',
          advisorName: 'Dr. Rafiqul Islam',
          advisorNote: 'OK',
        ),
        throwsStateError,
      );
      expect(
        () => s.uploadAvatarFromFile(
          _FakePlatformFile('avatar.png', Uint8List.fromList([1, 2, 3])),
        ),
        throwsStateError,
      );
    });
  });

  group('Group 2: Widget Tests for All 4 M5.2 Faculty Screens', () {
    testWidgets('TeacherAssignmentsScreen creates, resolves link, grades & deletes assignments', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text']?.toString();
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(wrapWithApp(const TeacherAssignmentsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Assignments & Grader'), findsOneWidget);

      // Copy resolved submission link on first assignment (Tanvir Mahmud, maxMarks: 20)
      await tester.scrollUntilVisible(
        find.text('Copy Link').first,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Copy Link').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy Link').first);
      await tester.pumpAndSettle();
      expect(copiedText, isNotNull);

      // Grade first Submitted assignment (reject invalid > maxMarks, then save valid)
      await tester.scrollUntilVisible(
        find.text('Grade').first,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Grade').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grade').first);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(0),
        '99',
      );
      await tester.tap(find.text('Save Grade'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter marks between 0 and'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(0),
        '14',
      );
      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(1),
        'Solid benchmark!',
      );
      await tester.tap(find.text('Save Grade'));
      await tester.pumpAndSettle();
      expect(find.text('14/20'), findsOneWidget);

      // Scroll to second assignment to verify Anika Tabassum submission
      await tester.scrollUntilVisible(
        find.text('Anika Tabassum'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Anika Tabassum'), findsOneWidget);

      // Create new assignment
      await tester.scrollUntilVisible(
        find.text('New Assignment'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('New Assignment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Assignment'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(0),
        'Lab 06: Consensus State Machine',
      );
      await tester.ensureVisible(find.text('Publish Assignment'));
      await tester.tap(find.text('Publish Assignment'));
      await tester.pumpAndSettle();
      expect(find.text('Lab 06: Consensus State Machine'), findsOneWidget);

      // Verify delete button >= 44x44 and deletes assignment
      await tester.ensureVisible(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      final deleteFinder = find.byIcon(Icons.delete_outline).first;
      final deleteBtnSize = tester.getSize(
        find.ancestor(of: deleteFinder, matching: find.byType(IconButton)),
      );
      expect(deleteBtnSize.width, greaterThanOrEqualTo(44));
      expect(deleteBtnSize.height, greaterThanOrEqualTo(44));

      await tester.tap(deleteFinder);
      await tester.pumpAndSettle();
      expect(find.text('Lab 06: Consensus State Machine'), findsNothing);
    });

    testWidgets('TeacherAdvisingScreen supports closed-curriculum gate, filters, approve & required revision note', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));

      // Closed-curriculum gate
      await tester.pumpWidget(
        wrapWithApp(const TeacherAdvisingScreen(effectiveModeOverride: 'closed')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Closed Credit Curriculum Active'), findsOneWidget);

      // Normal Hybrid/Open Queue
      await tester.pumpWidget(wrapWithApp(const TeacherAdvisingScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Anika Tabassum'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Tanvir Mahmud'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tanvir Mahmud'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Zara Rahman'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Zara Rahman'), findsOneWidget);

      // Scroll back up to Pending chip
      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byType(UcChipBar),
          matching: find.text('Pending'),
        ),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.descendant(
          of: find.byType(UcChipBar),
          matching: find.text('Pending'),
        ),
      );
      await tester.pumpAndSettle();

      // Filter by Pending chip
      await tester.tap(
        find.descendant(
          of: find.byType(UcChipBar),
          matching: find.text('Pending'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Zara Rahman'), findsNothing);
      expect(find.text('Anika Tabassum'), findsOneWidget);

      // Approve Anika Tabassum
      await tester.scrollUntilVisible(
        find.text('Approve & Enroll').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Approve & Enroll').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve & Enroll').first);
      await tester.pumpAndSettle();
      expect(find.text('Anika Tabassum'), findsNothing); // Moved out of Pending

      // Return Tanvir Mahmud for revision (button disabled until note entered)
      await tester.scrollUntilVisible(
        find.text('Return for Revision').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Return for Revision').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Return for Revision').first);
      await tester.pumpAndSettle();

      final sendRevBtn = tester.widget<UcButton>(
        find.widgetWithText(UcButton, 'Send Revision Request'),
      );
      expect(sendRevBtn.onPressed, isNull);

      await tester.enterText(
        find.byType(TextField).last,
        'Please switch CSE-4101 to Section A to avoid lab conflict.',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Send Revision Request'));
      await tester.pumpAndSettle();

      // Switch to Revision tab and verify note
      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byType(UcChipBar),
          matching: find.text('Revision'),
        ),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.descendant(
          of: find.byType(UcChipBar),
          matching: find.text('Revision'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(UcChipBar),
          matching: find.text('Revision'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tanvir Mahmud'), findsOneWidget);
      expect(
        find.textContaining('Please switch CSE-4101 to Section A'),
        findsOneWidget,
      );
    });

    testWidgets('TeacherPayrollScreen renders KPIs, payslip breakdown & payout account editor', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      await tester.pumpWidget(wrapWithApp(const TeacherPayrollScreen()));
      await tester.pumpAndSettle();

      expect(find.text('BDT 88,140'), findsWidgets);
      expect(find.text('BDT 264,420'), findsOneWidget);

      // Open Official Payslip sheet
      await tester.scrollUntilVisible(
        find.text('View Official Payslip'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('View Official Payslip').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Official Payslip').first);
      await tester.pumpAndSettle();

      expect(find.text('Official Salary Payslip'), findsOneWidget);
      expect(find.text('House Rent (50%)'), findsOneWidget);
      expect(find.text('Medical (30%)'), findsOneWidget);
      expect(find.text('Provident Fund (60%)'), findsOneWidget);
      expect(find.text('BDT 7,020'), findsOneWidget);
      expect(find.text('BDT 4,212'), findsOneWidget);
      expect(find.text('-BDT 2,340'), findsOneWidget);

      await tester.ensureVisible(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Switch to Payout Account tab & update to bKash Payroll
      await tester.scrollUntilVisible(
        find.text('Payout Account'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Payout Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Payout Account'));
      await tester.pumpAndSettle();

      final saveBtnBefore = tester.widget<UcButton>(
        find.widgetWithText(UcButton, 'Save Payout Preferences'),
      );
      expect(saveBtnBefore.onPressed, isNull);

      await tester.tap(find.text('bKash Payroll'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '+880 1712-555666');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save Payout Preferences'));
      await tester.tap(find.text('Save Payout Preferences'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('+880 1712-555666').first,
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('+880 1712-555666'), findsWidgets);
    });

    testWidgets('TeacherProfileScreen updates availability, edits profile, uploads avatar & routes to Digital ID', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      await tester.pumpWidget(wrapWithApp(const TeacherProfileScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Dr. Rafiqul Islam'), findsOneWidget);
      expect(find.text('T-CSE-104'), findsOneWidget);

      // Change availability status
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advising').last);
      await tester.pumpAndSettle();
      expect(AuthController.instance.user.availabilityStatus, 'Advising');

      // Avatar upload: cancel, oversized (>5 MB), valid image
      SupabaseService.instance.testFilePickerOverride = () async => null;
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();

      SupabaseService.instance.testFilePickerOverride = () async =>
          _FakePlatformFile('big.png', Uint8List(5 * 1024 * 1024 + 1));
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();
      expect(
        find.text('Avatar image exceeds the 5 MB upload limit.'),
        findsOneWidget,
      );

      SupabaseService.instance.testFilePickerOverride = () async =>
          _FakePlatformFile('portrait.png', Uint8List.fromList([1, 2, 3, 4]));
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();
      expect(
        AuthController.instance.user.avatarUrl,
        'demo-avatar://portrait.png',
      );

      // Edit profile screen
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(3), 'Room 707, CSE Tower');
      await tester.ensureVisible(find.text('Save Changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(AuthController.instance.user.officeRoom, 'Room 707, CSE Tower');

      // Navigate to Digital Faculty ID and verify Designation row
      await tester.ensureVisible(find.text('Digital Faculty ID & Print'));
      await tester.tap(find.text('Digital Faculty ID & Print'));
      await tester.pumpAndSettle();
      expect(find.byType(IdCardRequestScreen), findsOneWidget);

      // Flip card to verify Faculty 'Designation' label
      await tester.ensureVisible(
        find.text('Show Back (Blood Group & Emergency)'),
      );
      await tester.tap(find.text('Show Back (Blood Group & Emergency)'));
      await tester.pumpAndSettle();
      expect(find.text('Designation'), findsOneWidget);
      expect(find.text('Associate Professor & Head of CSE'), findsOneWidget);
    });

    testWidgets('SettingsScreen routes Profile Account to TeacherProfileScreen for teachers', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      AuthController.instance.login(UserRole.teacher);
      await tester.pumpWidget(wrapWithApp(const SettingsScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Profile Account'));
      await tester.tap(find.text('Profile Account'));
      await tester.pumpAndSettle();
      expect(find.byType(TeacherProfileScreen), findsOneWidget);
    });
  });

  group('Group 3: M4.3 Polish Regression Tests', () {
    testWidgets('StudentInquiriesReviewSheet resets _busy in finally when callbacks throw & enforces >=44dp controls', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      final inquiries = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'inq-1',
          'subject': 'Medical Leave Request',
          'student_name': 'Tanvir Hossain',
          'student_id': '2023-1-60-042',
          'course_code': 'CSE-3101',
          'inquiry_type': 'medical',
          'status': 'open',
          'message': 'Attaching hospital prescription for Monday lab.',
        },
      ];

      await tester.pumpWidget(
        wrapWithApp(
          Scaffold(
            body: StudentInquiriesReviewSheet(
              colors: AppColors.light,
              inquiries: inquiries,
              onReply: (_, _) async => throw StateError('Network timeout'),
              onApprove: (_) async => throw StateError('Permission denied'),
              onCloseInquiry: (_) async => throw StateError('Server 500'),
              onMessageStudent: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify >= 44dp heights on Message Student, Reply, Approve, Close
      expect(
        tester
            .getSize(
              find.ancestor(
                of: find.text('Message Student'),
                matching: find.byType(TextButton),
              ),
            )
            .height,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester
            .getSize(
              find.ancestor(
                of: find.text('Reply'),
                matching: find.byType(OutlinedButton),
              ),
            )
            .height,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester
            .getSize(
              find.ancestor(
                of: find.text('Approve'),
                matching: find.byType(OutlinedButton),
              ),
            )
            .height,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester
            .getSize(
              find.ancestor(
                of: find.text('Close'),
                matching: find.byType(TextButton),
              ),
            )
            .height,
        greaterThanOrEqualTo(44),
      );

      // Trigger throwing Approve -> _busy must recover in finally
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to approve inquiry'), findsOneWidget);
      final approveAfter = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Approve'),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(approveAfter.onPressed, isNotNull);

      // Trigger throwing Close -> _busy must recover in finally
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to close inquiry'), findsOneWidget);
      final closeAfter = tester.widget<TextButton>(
        find.ancestor(
          of: find.text('Close'),
          matching: find.byType(TextButton),
        ),
      );
      expect(closeAfter.onPressed, isNotNull);

      // Trigger throwing Send Reply -> _busy must recover in finally
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Checking with lab TA.');
      await tester.tap(find.text('Send Reply'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to send reply'), findsOneWidget);
      final sendBtnAfter = tester.widget<UcButton>(
        find.widgetWithText(UcButton, 'Send Reply'),
      );
      expect(sendBtnAfter.isLoading, isFalse);
      expect(sendBtnAfter.onPressed, isNotNull);
    });

    testWidgets('TeacherNoticesScreen enforces >=44x44 Delete IconButton and >=44dp Attach OutlinedButton', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      await tester.pumpWidget(wrapWithApp(const TeacherNoticesScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.textContaining('Attach Circular'));
      final attachSize = tester.getSize(
        find.ancestor(
          of: find.textContaining('Attach Circular'),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(attachSize.height, greaterThanOrEqualTo(44));

      await tester.ensureVisible(find.byIcon(Icons.delete_outline).first);
      final deleteSize = tester.getSize(
        find.ancestor(
          of: find.byIcon(Icons.delete_outline).first,
          matching: find.byType(IconButton),
        ),
      );
      expect(deleteSize.width, greaterThanOrEqualTo(44));
      expect(deleteSize.height, greaterThanOrEqualTo(44));
    });
  });

  group('Group 4: Shell, MoreSheet & Quick-Action Routing Tests', () {
    testWidgets('Teacher Quick-Action chips and MoreSheet Bento tiles navigate to all 4 M5.2 screens', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      AuthController.instance.login(UserRole.teacher);

      await tester.pumpWidget(wrapWithApp(const AdaptivePortalShell()));
      await tester.pumpAndSettle();

      // Quick action chip -> Assignments
      await tester.scrollUntilVisible(
        find.text('Assignments'),
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.ensureVisible(find.text('Assignments'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assignments'));
      await tester.pumpAndSettle();
      expect(find.byType(TeacherAssignmentsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Quick action chip -> Advising
      await tester.scrollUntilVisible(
        find.text('Advising'),
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.ensureVisible(find.text('Advising'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advising'));
      await tester.pumpAndSettle();
      expect(find.byType(TeacherAdvisingScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Quick action chip -> Payroll
      await tester.scrollUntilVisible(
        find.text('Payroll'),
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.ensureVisible(find.text('Payroll'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Payroll'));
      await tester.pumpAndSettle();
      expect(find.byType(TeacherPayrollScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // MoreSheet -> Advising Queue & Faculty Profile
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.byType(MoreSheet), findsOneWidget);
      expect(find.text('Advising Queue'), findsOneWidget);
      expect(find.text('Payroll & Payslips'), findsOneWidget);
      expect(find.text('Faculty Profile'), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, -240));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Faculty Profile'));
      await tester.pumpAndSettle();
      expect(find.byType(TeacherProfileScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Scroll back to top so TopAppBar is visible, then open Account Quick Sheet
      await tester.drag(find.byType(ListView).first, const Offset(0, 240));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(UcAvatar).first);
      await tester.pumpAndSettle();
      expect(find.text('Digital Faculty ID Badge'), findsOneWidget);
      await tester.tap(find.text('Digital Faculty ID Badge'));
      await tester.pumpAndSettle();
      expect(find.byType(TeacherProfileScreen), findsOneWidget);
    });
  });

  group('Group 5: Multi-Viewport Zero-Overflow Matrix & Keyboard Insets', () {
    const viewports = [
      Size(320, 568),
      Size(360, 780),
      Size(640, 360),
      Size(800, 1400),
    ];

    for (final vp in viewports) {
      testWidgets(
        'All 4 M5.2 Faculty screens + Teacher Shell render with zero overflow at ${vp.width.toInt()}x${vp.height.toInt()}',
        (WidgetTester tester) async {
          setViewport(tester, vp);
          final isDark = vp.width == 640;

          final screens = <Widget>[
            const TeacherAssignmentsScreen(),
            const TeacherAdvisingScreen(),
            const TeacherPayrollScreen(),
            const TeacherProfileScreen(),
            const AdaptivePortalShell(),
          ];

          for (final screen in screens) {
            await tester.pumpWidget(wrapWithApp(screen, dark: isDark));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'Unexpected overflow/exception on ${screen.runtimeType} at ${vp.width}x${vp.height}',
            );
          }
        },
      );
    }

    for (final vp in [const Size(320, 568), const Size(640, 360)]) {
      testWidgets(
        'Bottom sheets handle keyboard viewInsets cleanly at ${vp.width.toInt()}x${vp.height.toInt()}',
        (WidgetTester tester) async {
          setViewport(tester, vp);
          addTearDown(tester.view.resetViewInsets);

          // 1. New Assignment sheet
          tester.view.resetViewInsets();
          await tester.pumpWidget(wrapWithApp(const TeacherAssignmentsScreen()));
          await tester.pumpAndSettle();
          await tester.tap(find.text('New Assignment'));
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding(bottom: 140);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 2. Official Salary Payslip sheet
          tester.view.resetViewInsets();
          await tester.pumpWidget(wrapWithApp(const TeacherPayrollScreen()));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('View Official Payslip'),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(find.text('View Official Payslip').first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('View Official Payslip').first);
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding(bottom: 140);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 3. Edit Faculty Profile sheet
          tester.view.resetViewInsets();
          await tester.pumpWidget(wrapWithApp(const TeacherProfileScreen()));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.edit_outlined));
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding(bottom: 140);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Group 6: M5.2 Remediation Regression Tests', () {
    test('UserProfile.fromSupabase parses teacher_qualifications with designation fallback & copyWith preserves it', () {
      final profile = UserProfile.fromSupabase(<String, dynamic>{
        'id': '11111111-1111-4111-8111-111111111111',
        'full_name': 'Dr. Farhana Yasmin',
        'email': 'farhana@unicampus.edu.bd',
        'role': 'teacher',
        'teacher_code': 'T-CSE-205',
        'department_name': 'Computer Science & Engineering',
        'department_code': 'CSE',
        'is_approved': true,
        'account_status': 'active',
        'teacher_qualifications': <String, dynamic>{
          'designation': 'Professor of CSE',
          'highest_degree': 'Ph.D.',
          'experience_years': 8,
          'postgrad_degree': 'Ph.D. in AI',
          'postgrad_university': 'Chittagong University',
          'postgrad_year': '2020',
          'undergrad_degree': 'B.Sc. in CSE',
          'undergrad_university': 'RUET',
          'undergrad_year': '2014',
          'undergrad_cgpa': '3.92',
        },
      });

      expect(profile.designation, 'Professor of CSE');
      expect(profile.teacherQualifications['highest_degree'], 'Ph.D.');
      expect(profile.teacherQualifications['postgrad_degree'], 'Ph.D. in AI');
      expect(profile.teacherQualifications['undergrad_cgpa'], '3.92');

      final copied = profile.copyWith(name: 'Dr. Farhana Rahman');
      expect(copied.name, 'Dr. Farhana Rahman');
      expect(copied.teacherQualifications['postgrad_university'], 'Chittagong University');

      final updatedQual = profile.copyWith(
        teacherQualifications: const <String, dynamic>{
          'highest_degree': 'M.Sc.',
        },
      );
      expect(updatedQual.teacherQualifications['highest_degree'], 'M.Sc.');
    });

    testWidgets('TeacherProfileScreen Live Mode renders teacherQualifications / empty state without MockData leak', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      SupabaseService.instance.setLiveModeForTesting(true);

      const liveUserWithQual = UserProfile(
        id: '11111111-1111-4111-8111-111111111111',
        name: 'Dr. Farhana Yasmin',
        email: 'farhana@unicampus.edu.bd',
        role: UserRole.teacher,
        department: 'Computer Science & Engineering',
        departmentCode: 'CSE',
        campusId: 'T-CSE-205',
        teacherCode: 'T-CSE-205',
        avatarUrl: '',
        designation: 'Professor',
        teacherQualifications: <String, dynamic>{
          'highest_degree': 'Ph.D.',
          'experience_years': 8,
          'postgrad_degree': 'Ph.D. in AI',
          'postgrad_university': 'Chittagong University',
          'postgrad_year': '2020',
          'undergrad_degree': 'B.Sc. in CSE',
          'undergrad_university': 'RUET',
          'undergrad_year': '2014',
          'undergrad_cgpa': '3.92',
        },
      );

      await tester.pumpWidget(
        wrapWithApp(const TeacherProfileScreen(userOverride: liveUserWithQual)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ph.D. in AI'), findsOneWidget);
      expect(find.text('Chittagong University'), findsOneWidget);
      expect(find.text('B.Sc. in CSE (CGPA 3.92)'), findsOneWidget);
      expect(find.text('Ph.D.'), findsOneWidget);
      expect(find.text('8 yrs exp'), findsOneWidget);
      expect(find.textContaining('BUET'), findsNothing);
      expect(find.textContaining('NUS'), findsNothing);
      expect(find.textContaining('University of Dhaka'), findsNothing);

      // Empty teacherQualifications in Live Mode shows honest empty state
      const liveUserEmptyQual = UserProfile(
        id: '22222222-2222-4222-8222-222222222222',
        name: 'Lecturer Tariq',
        email: 'tariq@unicampus.edu.bd',
        role: UserRole.teacher,
        department: 'CSE',
        campusId: 'T-CSE-209',
        avatarUrl: '',
      );

      await tester.pumpWidget(
        wrapWithApp(const TeacherProfileScreen(userOverride: liveUserEmptyQual)),
      );
      await tester.pumpAndSettle();

      expect(find.text('No academic degrees recorded yet.'), findsOneWidget);
      expect(find.textContaining('BUET'), findsNothing);
      expect(find.textContaining('NUS'), findsNothing);
      expect(find.textContaining('University of Dhaka'), findsNothing);

      // Demo Mode preserves MockData.facultyEducationDemo when qualifications empty
      SupabaseService.instance.setLiveModeForTesting(false);
      await tester.pumpWidget(
        wrapWithApp(const TeacherProfileScreen(userOverride: liveUserEmptyQual)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ph.D. in Computer Science & Engineering'), findsOneWidget);
    });

    testWidgets('TeacherProfileScreen avatar validation replaces active SnackBar & catches picker exceptions', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      await tester.pumpWidget(wrapWithApp(const TeacherProfileScreen()));
      await tester.pumpAndSettle();

      // 1. Empty 0-byte file
      SupabaseService.instance.testFilePickerOverride =
          () async => _FakePlatformFile('empty.png', Uint8List(0));
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Selected image could not be read.'), findsOneWidget);

      // 2. Unsupported .gif immediately replaces prior SnackBar via hideCurrentSnackBar()
      SupabaseService.instance.testFilePickerOverride =
          () async => _FakePlatformFile('anim.gif', Uint8List.fromList([1, 2, 3]));
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Please select a JPG, PNG, or WebP image.'), findsOneWidget);
      expect(find.text('Selected image could not be read.'), findsNothing);

      // 3. Throwing picker is caught cleanly without unhandled exception
      SupabaseService.instance.testFilePickerOverride =
          () async => throw StateError('Picker permission denied');
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not select image:'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('TeacherAdvisingScreen.resolveIsStrictlyClosed evaluates faculty department against institution', () {
      final departments = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'dept-cse',
          'code': 'CSE',
          'credit_mode': 'closed',
        },
        <String, dynamic>{
          'id': 'dept-bba',
          'code': 'BBA',
          'credit_mode': 'open',
        },
      ];
      final programs = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'prog-cse',
          'department_id': 'dept-cse',
          'is_enabled': true,
          'advising_credit_mode': 'closed',
        },
        <String, dynamic>{
          'id': 'prog-bba',
          'department_id': 'dept-bba',
          'is_enabled': true,
          'advising_credit_mode': 'open',
        },
      ];

      final closedFacultyState = AdvisingEngine.resolveEffectiveAdvisingState(
        program: programs[0],
        department: departments[0],
        termSubjects: const [],
      );
      expect(
        TeacherAdvisingScreen.resolveIsStrictlyClosed(
          departments: departments,
          programs: programs,
          allSubjects: const [],
          facultyEffectiveState: closedFacultyState,
          facultyDepartmentCode: 'CSE',
        ),
        isTrue,
      );

      final openFacultyState = AdvisingEngine.resolveEffectiveAdvisingState(
        program: programs[1],
        department: departments[1],
        termSubjects: const [],
      );
      expect(
        TeacherAdvisingScreen.resolveIsStrictlyClosed(
          departments: departments,
          programs: programs,
          allSubjects: const [],
          facultyEffectiveState: openFacultyState,
          facultyDepartmentCode: 'BBA',
        ),
        isFalse,
      );
    });

    testWidgets('TeacherAdvisingScreen Live Mode never leaks MockData.advisingOfferings or demo queue', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      SupabaseService.instance.setLiveModeForTesting(true);

      await tester.pumpWidget(
        wrapWithApp(const TeacherAdvisingScreen(effectiveModeOverride: 'open')),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Advisee Plans Found'), findsOneWidget);
      expect(find.text('Anika Tabassum'), findsNothing);
      expect(find.text('Tanvir Mahmud'), findsNothing);
      expect(find.text('Zara Rahman'), findsNothing);

      await tester.pumpWidget(wrapWithApp(const TeacherAdvisingScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Closed Credit Curriculum Active'), findsOneWidget);
    });

    test('TeacherAssignmentsScreen.buildCourseOptions deduplicates duplicate course codes', () {
      final deduped = TeacherAssignmentsScreen.buildCourseOptions([
        <String, dynamic>{'code': 'CSE-3101', 'title': 'Distributed Systems'},
        <String, dynamic>{'code': 'CSE-3101', 'title': 'Distributed Systems (Dup)'},
        <String, dynamic>{'code': 'CSE-3205', 'name': 'Software Engineering'},
        <String, dynamic>{'code': '  ', 'title': 'Blank'},
      ]);

      expect(deduped.length, 2);
      expect(deduped[0]['code'], 'CSE-3101');
      expect(deduped[1]['code'], 'CSE-3205');
      expect(deduped[1]['title'], 'Software Engineering');
    });

    testWidgets('TeacherAssignmentsScreen Live Mode gates New Assignment & hides demo courses when subjects empty', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      SupabaseService.instance.setLiveModeForTesting(true);

      await tester.pumpWidget(wrapWithApp(const TeacherAssignmentsScreen()));
      await tester.pumpAndSettle();

      final newBtn = tester.widget<UcButton>(
        find.widgetWithText(UcButton, 'New Assignment'),
      );
      expect(newBtn.onPressed, isNull);
      expect(find.text('No Courses Configured'), findsOneWidget);
      expect(find.text('Refresh'), findsOneWidget);
      expect(find.textContaining('CSE-3101'), findsNothing);
      expect(find.textContaining('CSE-3205'), findsNothing);
      expect(find.textContaining('CSE-4109'), findsNothing);

      await tester.ensureVisible(find.text('Refresh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('No Courses Configured'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('SupabaseService rejects NaN, Infinity & negative marks with ArgumentError', () {
      final s = SupabaseService.instance;
      const validUuid = '11111111-1111-4111-8111-111111111111';

      expect(
        () => s.gradeAssignmentSubmission(
          submissionId: validUuid,
          marks: double.nan,
          feedback: 'x',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.gradeAssignmentSubmission(
          submissionId: validUuid,
          marks: double.infinity,
          feedback: 'x',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.gradeAssignmentSubmission(
          submissionId: validUuid,
          marks: -0.5,
          feedback: 'x',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.createAssignment({'title': 'Test', 'max_marks': double.nan}),
        throwsArgumentError,
      );
      expect(
        () => s.createAssignment({
          'title': 'Test',
          'max_marks': double.infinity,
        }),
        throwsArgumentError,
      );
    });

    testWidgets('TeacherAssignmentsScreen create & grade sheets reject NaN and Infinity cleanly', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      await tester.pumpWidget(wrapWithApp(const TeacherAssignmentsScreen()));
      await tester.pumpAndSettle();

      // Grade sheet rejects NaN and Infinity
      await tester.scrollUntilVisible(
        find.text('Grade').first,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Grade').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grade').first);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(0),
        'NaN',
      );
      await tester.tap(find.text('Save Grade'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter marks between 0 and'), findsOneWidget);
      expect(find.text('NaN/20'), findsNothing);

      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(0),
        'Infinity',
      );
      await tester.tap(find.text('Save Grade'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter marks between 0 and'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Create sheet rejects NaN max marks
      await tester.scrollUntilVisible(
        find.text('New Assignment'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('New Assignment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Assignment'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(0),
        'NaN Guard Assignment',
      );
      await tester.enterText(
        find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(TextField),
        ).at(3),
        'NaN',
      );
      await tester.ensureVisible(find.text('Publish Assignment'));
      await tester.tap(find.text('Publish Assignment'));
      await tester.pumpAndSettle();
      expect(find.text('Max marks must be between 1 and 100.'), findsOneWidget);
      expect(find.text('Publish Assignment'), findsOneWidget);
      expect(find.text('Max: NaN pts'), findsNothing);
    });

    testWidgets('TeacherPayrollScreen computes dynamic year YTD cycle count & Discard restores saved prefs', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      final currentYear = DateTime.now().year.toString();
      final wages = <TeacherWageItem>[
        TeacherWageItem(
          id: 'w-curr',
          teacherName: 'Dr. Rafiqul Islam',
          teacherCode: 'T-CSE-104',
          departmentName: 'CSE',
          month: 'October $currentYear',
          baseAmount: 78000,
          allowances: 14040,
          deductions: 3900,
          netAmount: 88140,
          status: 'Disbursed',
          paymentMethod: 'Bank Transfer',
        ),
        const TeacherWageItem(
          id: 'w-prev',
          teacherName: 'Dr. Rafiqul Islam',
          teacherCode: 'T-CSE-104',
          departmentName: 'CSE',
          month: 'December 2025',
          baseAmount: 75000,
          allowances: 12000,
          deductions: 3000,
          netAmount: 84000,
          status: 'Disbursed',
          paymentMethod: 'Bank Transfer',
        ),
      ];

      await tester.pumpWidget(
        wrapWithApp(
          TeacherPayrollScreen(
            userOverride: UserProfile.teacherDefault,
            initialWagesOverride: wages,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('YTD Disbursed ($currentYear)'), findsOneWidget);
      expect(find.text('BDT 88,140'), findsWidgets);
      expect(find.text('1 disbursed cycles'), findsOneWidget);
      expect(find.text('2 disbursed cycles'), findsNothing);

      // Save bKash preferences, then edit & Discard -> must restore saved bKash prefs, not stale userOverride
      await tester.tap(find.text('Payout Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('bKash Payroll'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '+880 1999-111222');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save Payout Preferences'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Save Payout Preferences'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Payout Preferences'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byType(TextField).at(0),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byType(TextField).at(0));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '+880 1999-000000');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Discard'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Discard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byType(TextField).at(0),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('+880 1999-111222'), findsWidgets);
      expect(find.text('+880 1999-000000'), findsNothing);
      expect(find.text('Dutch-Bangla Bank PLC (DBBL)'), findsNothing);
    });

    testWidgets('AttendanceHubScreen & GradebookScreen clear demo state in Live Mode', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      SupabaseService.instance.setLiveModeForTesting(true);

      await tester.pumpWidget(wrapWithApp(const AttendanceHubScreen()));
      await tester.pumpAndSettle();
      expect(find.text('No courses configured'), findsOneWidget);
      expect(find.textContaining('CSE-3101'), findsNothing);
      expect(find.text('Tanvir Hossain'), findsNothing);

      await tester.pumpWidget(wrapWithApp(const GradebookScreen()));
      await tester.pumpAndSettle();
      expect(find.text('No Courses Configured'), findsOneWidget);
      expect(find.textContaining('CSE-3101'), findsNothing);
      expect(find.text('Tanvir Hossain'), findsNothing);
    });

    testWidgets('AttendanceHubScreen empty Live Mode clears Lecture 18, demo token & 0 of 1', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      SupabaseService.instance.setLiveModeForTesting(true);

      await tester.pumpWidget(wrapWithApp(const AttendanceHubScreen()));
      await tester.pumpAndSettle();

      expect(find.text('No courses configured'), findsOneWidget);
      expect(find.text('No active session metadata'), findsOneWidget);
      expect(find.textContaining('Lecture 18'), findsNothing);
      expect(find.textContaining(' •  • '), findsNothing);
      expect(find.text('0 of 1 Verified Present'), findsNothing);
      expect(find.text('0 of 0 Verified Present'), findsOneWidget);
      expect(find.text('PIN: --'), findsOneWidget);
      expect(find.text('PIN: 482910'), findsNothing);
      expect(find.textContaining('CSE-3101'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('GradebookScreen Live Mode publish guard & NaN grade summary/editor rejection', (WidgetTester tester) async {
      // 1. Unit checks for calculateGradeSummary non-finite sanitization
      final nanSummary = GradebookScreen.calculateGradeSummary(
        scale: 'cgpa_4',
        attendance: double.nan,
      );
      expect(nanSummary.total, 0.0);
      expect(nanSummary.gpa, 0.0);
      expect(nanSummary.letter, 'F');

      final infSummary = GradebookScreen.calculateGradeSummary(
        scale: 'gpa_5',
        ctMarks: double.infinity,
        cqMarks: 40,
      );
      expect(infSummary.total, 40.0);
      expect(infSummary.gpa, 2.0);
      expect(infSummary.letter, 'C');

      // 2. Live Mode empty publish guard (even with client == null)
      setViewport(tester, const Size(360, 780));
      SupabaseService.instance.setLiveModeForTesting(true);
      await tester.pumpWidget(wrapWithApp(const GradebookScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Publish Grades to Student Portal'));
      await tester.tap(find.text('Publish Grades to Student Portal'));
      await tester.pumpAndSettle();

      expect(
        find.text('No course or student rows available to publish.'),
        findsOneWidget,
      );
      expect(find.text('Grades published officially'), findsNothing);

      // 3. _GradeEditorSheet rejects NaN and Infinity and never previews 100.0 (A+)
      SupabaseService.instance.setLiveModeForTesting(false);
      await tester.pumpWidget(wrapWithApp(const GradebookScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Tanvir Hossain'));
      await tester.tap(find.text('Tanvir Hossain'));
      await tester.pumpAndSettle();

      final sheetFields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      for (var i = 0; i < 5; i++) {
        await tester.enterText(sheetFields.at(i), i == 0 ? 'NaN' : '0');
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('100.0 / 100'), findsNothing);
      expect(find.textContaining('Total: 0.0 / 100 • GPA: 0.00 (F)'), findsOneWidget);

      await tester.tap(find.text('Apply Score'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter valid finite non-negative marks for all fields.'),
        findsOneWidget,
      );
      expect(find.text('Apply Score'), findsOneWidget);

      await tester.enterText(sheetFields.at(0), 'Infinity');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Score'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter valid finite non-negative marks for all fields.'),
        findsOneWidget,
      );
      expect(find.text('Apply Score'), findsOneWidget);
    });

    test('resolveIsStrictlyClosed & AdvisingEngine keep is_enabled: false programs strictly closed', () {
      final departments = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'dept-eee',
          'code': 'EEE',
          'program_id': 'prog-eee',
          'credit_mode': 'open',
        },
        <String, dynamic>{
          'id': 'dept-bba',
          'code': 'BBA',
          'program_id': 'prog-bba',
          'credit_mode': 'open',
        },
      ];
      final programs = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'prog-eee',
          'department_id': 'dept-eee',
          'is_enabled': false,
          'default_credit_mode': 'open',
        },
        <String, dynamic>{
          'id': 'prog-bba',
          'department_id': 'dept-bba',
          'is_enabled': true,
          'default_credit_mode': 'open',
        },
      ];

      final eeeState = AdvisingEngine.resolveEffectiveAdvisingState(
        program: programs[0],
        department: departments[0],
        termSubjects: const [
          {'code': 'EEE-101', 'credit_mode': 'open'},
        ],
      );
      expect(eeeState.effectiveMode, 'closed');
      expect(eeeState.advisingEnabled, isFalse);

      expect(
        TeacherAdvisingScreen.resolveIsStrictlyClosed(
          departments: departments,
          programs: programs,
          allSubjects: const [],
          facultyEffectiveState: eeeState,
          facultyDepartmentCode: 'EEE',
        ),
        isTrue,
      );

      // Even if a caller passes a synthetic open state, disabled program stays closed
      expect(
        TeacherAdvisingScreen.resolveIsStrictlyClosed(
          departments: departments,
          programs: programs,
          allSubjects: const [],
          facultyEffectiveState: const EffectiveAdvisingState(
            effectiveMode: 'open',
            advisingEnabled: true,
            lockedCourseCodes: [],
            advisableCourseCodes: ['EEE-101'],
            minCredits: 9,
            maxCredits: 18,
            honorMaxCredits: 21,
          ),
          facultyDepartmentCode: 'EEE',
        ),
        isTrue,
      );
    });

    testWidgets('TeacherProfileScreen._pickAndUploadAvatar prevents concurrent picker re-entry', (WidgetTester tester) async {
      setViewport(tester, const Size(360, 780));
      var pickerCalls = 0;
      Completer<PlatformFile?>? pendingPicker;
      SupabaseService.instance.testFilePickerOverride = () {
        pickerCalls++;
        pendingPicker = Completer<PlatformFile?>();
        return pendingPicker!.future;
      };

      await tester.pumpWidget(wrapWithApp(const TeacherProfileScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pump();
      expect(pickerCalls, 1);

      final uploadBtnFinder = find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Upload Profile Photo',
      );
      final uploadBtnWhilePending = tester.widget<IconButton>(uploadBtnFinder);
      expect(uploadBtnWhilePending.onPressed, isNull);

      await tester.tap(uploadBtnFinder, warnIfMissed: false);
      await tester.pump();
      expect(pickerCalls, 1);

      pendingPicker!.complete(null);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.camera_alt_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pump();
      expect(pickerCalls, 2);

      pendingPicker!.complete(null);
      await tester.pumpAndSettle();
    });
  });
}
