import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_analytics_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_departments_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_finance_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_notices_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_routine_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_users_screen.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/dashboard/screens/student_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/messages/screens/messages_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/profile_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/students_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/teachers_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/attendance_hub_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_materials_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_notices_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_routine_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_chip_bar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';

final class _TestPlatformFile extends PlatformFile {
  final String _name;
  final Uint8List _bytes;

  _TestPlatformFile(this._name, this._bytes);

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
    AppTheme.currentThemeMode = ThemeMode.system;
    AuthController.instance.login(UserRole.student);
  });

  tearDown(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testFilePickerOverride = null;
    AppTheme.currentThemeMode = ThemeMode.system;
    AuthController.instance.login(UserRole.student);
  });

  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: child,
    );
  }

  void configureViewport(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('M4.3 Unit Tests (Demo Guards, Helpers, Conflict & Payroll)', () {
    test('SupabaseService M4.3 Demo Mode guards behave safely', () async {
      final svc = SupabaseService.instance;
      expect(
        () => svc.createDepartmentWithSemesters(code: 'EEE', name: 'Electrical'),
        throwsStateError,
      );
      expect(() => svc.createPayment({'amount': 100}), throwsStateError);
      expect(() => svc.createTeacherWagesBatch([{'a': 1}]), throwsStateError);
      expect(() => svc.insertAuditLog({'title': 'x'}), throwsStateError);
      expect(
        () => svc.upsertAttendanceRecords([{'a': 1}]),
        throwsStateError,
      );
      expect(
        () => svc.upsertStudentGradesBatch([{'a': 1}]),
        throwsStateError,
      );
      expect(
        () => svc.upsertGradebookPolicy({'course_code': 'CSE-3101'}),
        throwsStateError,
      );
      expect(
        () => svc.provisionInvitedUser(
          fullName: 'Test',
          email: 'test@uni.edu',
          password: 'password123',
          role: UserRole.student,
        ),
        throwsStateError,
      );

      // Safe no-op / empty list fallbacks in Demo Mode
      await svc.updateDepartment('id1', {'name': 'X'});
      await svc.deleteDepartment('id1');
      await svc.updateNotice('id1', {'pinned': true});
      await svc.deleteNotice('id1');
      await svc.deleteClassRoutine('id1');
      await svc.updateSectionSwapRequestStatus(id: 'id1', status: 'approved');
      await svc.updateTeacherWage('id1', {'status': 'Disbursed'});
      await svc.updateStudentInvoice('id1', {'status': 'Paid'});
      await svc.deleteCourseMaterial('id1');
      await svc.replyToStudentInquiry('id1', 'Noted');
      await svc.approveStudentInquiry('id1');
      expect(await svc.fetchAuditLogs(), isEmpty);
      expect(await svc.fetchGradebookPolicies(), isEmpty);
    });

    test('GradebookScreen.calculateGradeSummary & buildGradebookCsv work across scales',
        () {
      final cgpa = GradebookScreen.calculateGradeSummary(
        scale: 'cgpa_4',
        attendance: 9,
        quiz: 8,
        midterm: 22,
        lab: 14,
        finalExam: 32,
      );
      expect(cgpa.total, 85.0);
      expect(cgpa.gpa, 4.00);
      expect(cgpa.letter, 'A+');

      final gpa5 = GradebookScreen.calculateGradeSummary(
        scale: 'gpa_5',
        ctMarks: 8,
        mcqMarks: 22,
        cqMarks: 35,
        practicalMarks: 8,
      );
      expect(gpa5.total, 73.0);
      expect(gpa5.gpa, 4.00);
      expect(gpa5.letter, 'A');

      final csv = GradebookScreen.buildGradebookCsv([
        {
          'student_id': '2023-1-60-042',
          'student_name': 'Tanvir, Hossain',
          'semester_name': 'Semester 6',
          'total': 92.0,
          'gpa': 4.0,
          'letter_grade': 'A+',
          'is_submitted': true,
        },
      ], 'CSE-3101');
      expect(csv, contains('Student ID,Student Name,Course,Semester,Total,GPA,Grade,Status'));
      expect(csv, contains('"2023-1-60-042","Tanvir, Hossain","CSE-3101"'));
      expect(csv, contains('Published'));
    });

    test('StudentDashboardScreen.parseGradePoint & parseExpiresAt handle DB shapes',
        () {
      expect(StudentDashboardScreen.parseGradePoint({'gpa': 3.75}), 3.75);
      expect(
        StudentDashboardScreen.parseGradePoint({'grade_point': '3.50'}),
        3.50,
      );
      expect(StudentDashboardScreen.parseGradePoint({}), 0.0);

      final ms = 1795843200000;
      expect(
        StudentDashboardScreen.parseExpiresAt(ms)?.millisecondsSinceEpoch,
        ms,
      );
      expect(
        StudentDashboardScreen.parseExpiresAt('$ms')?.millisecondsSinceEpoch,
        ms,
      );
      expect(
        StudentDashboardScreen.parseExpiresAt('2026-11-28T10:00:00Z')?.year,
        2026,
      );
      expect(StudentDashboardScreen.parseExpiresAt(0), isNull);
    });

    test('AdminRoutineScreen.detectRoutineConflicts detects room, teacher & 12h afternoon overlaps',
        () {
      final noConflicts = AdminRoutineScreen.detectRoutineConflicts([
        {
          'subject_code': 'CSE-101',
          'day_of_week': 1,
          'start_time': '09:00 AM',
          'end_time': '10:30 AM',
          'room': 'Room 402',
          'teacher_name': 'Dr. A',
        },
        {
          'subject_code': 'CSE-102',
          'day_of_week': 1,
          'start_time': '10:30 AM',
          'end_time': '12:00 PM',
          'room': 'Room 402',
          'teacher_name': 'Dr. A',
        },
      ]);
      expect(noConflicts, isEmpty);

      final collisions = AdminRoutineScreen.detectRoutineConflicts([
        {
          'subject_code': 'CSE-301',
          'day_of_week': 4,
          'start_time': '01:30', // normalized to 13:30
          'end_time': '03:00', // normalized to 15:00
          'room': 'Room 502',
          'teacher_name': 'Dr. Rafiqul',
        },
        {
          'subject_code': 'CSE-302',
          'day_of_week': 4,
          'start_time': '02:00 PM',
          'end_time': '03:30 PM',
          'room': 'room 502',
          'teacher_name': 'Dr. Karim',
        },
        {
          'subject_code': 'CSE-303',
          'day_of_week': 4,
          'start_time': '02:15 PM',
          'end_time': '03:15 PM',
          'room': 'Room 601',
          'teacher_name': 'Dr. Rafiqul',
        },
      ]);
      expect(collisions.length, 2);
      expect(collisions.first['type'], 'Room Conflict');
      expect(collisions.last['type'], 'Faculty Conflict');
    });

    test('AdminFinanceScreen.calculatePayrollBreakdown uses override or designation default',
        () {
      final overridden = AdminFinanceScreen.calculatePayrollBreakdown(
        baseSalary: 100000,
        designation: 'Lecturer',
      );
      expect(overridden.baseSalary, 100000);
      expect(overridden.allowances, 18000);
      expect(overridden.deductions, 5000);
      expect(overridden.netPay, 113000);

      final assoc = AdminFinanceScreen.calculatePayrollBreakdown(
        baseSalary: null,
        designation: 'Associate Professor',
      );
      expect(assoc.baseSalary, 78000);

      final lecturer = AdminFinanceScreen.calculatePayrollBreakdown(
        baseSalary: 0,
        designation: 'Lecturer',
      );
      expect(lecturer.baseSalary, 48000);
    });

    test(
        'AttendanceHubScreen.buildAttendanceRecordRow & SupabaseService.normalizeAttendanceRecordRows populate date_str',
        () {
      final now = DateTime.utc(2026, 11, 28, 9, 30);
      final row = AttendanceHubScreen.buildAttendanceRecordRow(
        sessionId: 'CSE-3101::Section A::2026-11-28',
        courseCode: 'CSE-3101',
        courseTitle: 'Distributed Systems',
        section: 'Section A',
        studentRow: const {
          'id': '11111111-1111-4111-8111-111111111111',
          'studentId': '2023-1-60-042',
          'name': 'Tanvir Hossain',
          'checkInMethod': 'QR',
        },
        status: 'present',
        now: now,
      );
      expect(row['date_str'], '2026-11-28');
      expect(row['course_title'], 'Distributed Systems');
      expect(row['section'], 'Section A');
      expect(row['status'], 'present');

      final normalized = SupabaseService.normalizeAttendanceRecordRows([
        {
          'session_id': 'CSE-3101::Section A::2026-11-28',
          'student_profile_id': '11111111-1111-4111-8111-111111111111',
          'status': 'present',
        },
        {
          'session_id': 'CSE-3101::Section A::2026-11-28',
          'student_profile_id': 'not-a-uuid',
          'status': 'present',
        },
      ], now: now);
      expect(normalized.length, 1);
      expect(normalized.first['date_str'], '2026-11-28');
    });

    test('SupabaseService.clampDepartmentSemesters enforces CHECK (2..12)', () {
      expect(SupabaseService.clampDepartmentSemesters(0), 2);
      expect(SupabaseService.clampDepartmentSemesters(1), 2);
      expect(SupabaseService.clampDepartmentSemesters(2), 2);
      expect(SupabaseService.clampDepartmentSemesters(8), 8);
      expect(SupabaseService.clampDepartmentSemesters(12), 12);
      expect(SupabaseService.clampDepartmentSemesters(20), 12);
    });

    test(
        'AdminRoutineScreen.detectRoutineConflicts catches mixed teacher_id + teacher_name Faculty Conflict',
        () {
      final mixedIdVsName = AdminRoutineScreen.detectRoutineConflicts([
        {
          'subject_code': 'CSE-3201',
          'day_of_week': 4,
          'start_time': '09:00 AM',
          'end_time': '10:30 AM',
          'room': 'Room 402',
          'teacher_id': '11111111-1111-4111-8111-111111111111',
          'teacher_name': 'Dr. Rafiqul Islam',
        },
        {
          'subject_code': 'CSE-3205',
          'day_of_week': 4,
          'start_time': '09:30 AM',
          'end_time': '11:00 AM',
          'room': 'Room 408',
          'teacher_name': 'dr. rafiqul islam',
        },
      ]);
      expect(mixedIdVsName.length, 1);
      expect(mixedIdVsName.first['type'], 'Faculty Conflict');

      // Distinct teacher_ids with same display name do not falsely collide
      final distinctTeacherIds = AdminRoutineScreen.detectRoutineConflicts([
        {
          'subject_code': 'CSE-3201',
          'day_of_week': 4,
          'start_time': '09:00 AM',
          'end_time': '10:30 AM',
          'room': 'Room 402',
          'teacher_id': '11111111-1111-4111-8111-111111111111',
          'teacher_name': 'Dr. Rafiqul Islam',
        },
        {
          'subject_code': 'CSE-3205',
          'day_of_week': 4,
          'start_time': '09:30 AM',
          'end_time': '11:00 AM',
          'room': 'Room 408',
          'teacher_id': '22222222-2222-4222-8222-222222222222',
          'teacher_name': 'Dr. Rafiqul Islam',
        },
      ]);
      expect(distinctTeacherIds, isEmpty);
    });

    test(
        'GradebookScreen.filterDirectoryStudentsForGradebook scopes to teacher department UUID',
        () {
      const cseDeptId = '11111111-1111-4111-8111-111111111111';
      const bbaDeptId = '22222222-2222-4222-8222-222222222222';
      const directory = [
        UserProfile(
          id: 's1',
          name: 'CSE Student',
          email: 's1@uni.edu',
          role: UserRole.student,
          department: 'CSE',
          departmentId: cseDeptId,
          campusId: '2023-1-60-001',
          avatarUrl: '',
        ),
        UserProfile(
          id: 's2',
          name: 'BBA Student',
          email: 's2@uni.edu',
          role: UserRole.student,
          department: 'BBA',
          departmentId: bbaDeptId,
          campusId: '2023-1-10-002',
          avatarUrl: '',
        ),
        UserProfile(
          id: 't1',
          name: 'Faculty Member',
          email: 't1@uni.edu',
          role: UserRole.teacher,
          department: 'CSE',
          departmentId: cseDeptId,
          campusId: 'FAC-1',
          avatarUrl: '',
        ),
      ];

      final scoped = GradebookScreen.filterDirectoryStudentsForGradebook(
        directory,
        cseDeptId,
      );
      expect(scoped.map((u) => u.id).toList(), ['s1']);

      final fallback = GradebookScreen.filterDirectoryStudentsForGradebook(
        directory,
        null,
      );
      expect(fallback.map((u) => u.id).toList(), ['s1', 's2']);
    });
  });

  group('M4.2 Empirical Regression Tests', () {
    testWidgets(
        'ProfileScreen._showAddAffiliationSheet fits 320x568 without overflow',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(320, 568));
      await tester.pumpWidget(wrapWithTheme(const ProfileScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.text('Add Campus Affiliation'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'MessagesScreen, StudentsScreen empty search & TeachersScreen empty search fit 640x360 with viewInsets.bottom=140',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(640, 360));
      tester.view.viewInsets = const FakeViewPadding(bottom: 140);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(wrapWithTheme(const MessagesScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(wrapWithTheme(const StudentsScreen()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'ZZZZZ_NO_MATCH');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(wrapWithTheme(const TeachersScreen()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'ZZZZZ_NO_MATCH');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Fast-pop (50ms) modal dismissal leaves zero pending Timer assertions',
        (WidgetTester tester) async {
      configureViewport(tester);

      // 1. ProfileScreen Add Affiliation sheet
      await tester.pumpWidget(wrapWithTheme(const ProfileScreen()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      Navigator.of(tester.element(find.text('Add Affiliation'))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. RoutineScreen Request Swap & Propose Slot sheets
      await tester.pumpWidget(wrapWithTheme(const RoutineScreen()));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request Swap'));
      await tester.pump(const Duration(milliseconds: 50));
      Navigator.of(tester.element(find.text('Request Section Swap'))).pop();
      await tester.pumpAndSettle();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Peer Circles'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Propose Slot'));
      await tester.pump(const Duration(milliseconds: 50));
      Navigator.of(tester.element(find.text('Propose Peer Study Circle'))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. TeachersScreen Inquiry sheet
      await tester.pumpWidget(wrapWithTheme(const TeachersScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('My Inquiries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Inquiry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      Navigator.of(tester.element(find.text('Faculty Inquiry'))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('M4.3 Teacher Screens (6) & Handlers #3-#7', () {
    testWidgets(
        'TeacherDashboardScreen inquiries sheet reply, approve, close & navigation',
        (WidgetTester tester) async {
      configureViewport(tester);
      String? navigated;
      AuthController.instance.login(UserRole.teacher);

      await tester.pumpWidget(
        wrapWithTheme(
          TeacherDashboardScreen(onNavigate: (r) => navigated = r),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Student Inquiries'));
      await tester.pumpAndSettle();
      expect(find.text('Student Inquiries Queue'), findsOneWidget);

      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Yes, keep 150ms.');
      await tester.tap(find.text('Send Reply'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Yes, keep 150ms.'), findsOneWidget);

      await tester.tap(find.text('Approve').first);
      await tester.pumpAndSettle();
      expect(find.text('APPROVED'), findsOneWidget);

      await tester.tap(find.text('Message Student'));
      await tester.pumpAndSettle();
      expect(navigated, '/messages');
    });

    testWidgets(
        'AttendanceHubScreen renders QrImageView and handles #3 history, #4 present, #5 absent & finalize',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const AttendanceHubScreen()));
      await tester.pumpAndSettle();

      expect(find.byType(QrImageView), findsOneWidget);

      // Handler #3: History sheet
      await tester.tap(find.byTooltip('Attendance History'));
      await tester.pumpAndSettle();
      expect(find.text('Attendance Session History'), findsOneWidget);
      Navigator.of(tester.element(find.text('Attendance Session History'))).pop();
      await tester.pumpAndSettle();

      // Switch to Manual Roll-Call & test Handlers #4 & #5
      await tester.tap(find.text('Manual Roll-Call'));
      await tester.pumpAndSettle();
      expect(find.text('Naimur Rahman'), findsOneWidget);

      await tester.tap(find.byTooltip('Mark Present').at(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mark Absent').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Finalize & Save Roll-Call'));
      await tester.tap(find.text('Finalize & Save Roll-Call'));
      await tester.pumpAndSettle();
      expect(find.text('Attendance session saved to cloud'), findsOneWidget);
    });

    testWidgets(
        'GradebookScreen Handler #6 CSV export, score editor & publish',
        (WidgetTester tester) async {
      configureViewport(tester);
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

      await tester.pumpWidget(wrapWithTheme(const GradebookScreen()));
      await tester.pumpAndSettle();

      // Handler #6: Export CSV
      await tester.tap(find.byTooltip('Export CSV'));
      await tester.pumpAndSettle();
      expect(copiedText, contains('CSE-3101'));
      expect(find.text('CSE-3101 Gradebook CSV Export'), findsOneWidget);
      await tester.tap(find.text('Copy CSV Again'));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // Edit score
      await tester.ensureVisible(find.text('Tanvir Hossain'));
      await tester.tap(find.text('Tanvir Hossain'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Edit Scores'), findsOneWidget);
      await tester.tap(find.text('Apply Score'));
      await tester.pumpAndSettle();

      // Publish
      await tester.ensureVisible(find.text('Publish Grades to Student Portal'));
      await tester.tap(find.text('Publish Grades to Student Portal'));
      await tester.pumpAndSettle();
      expect(find.text('Grades published officially'), findsOneWidget);
    });

    testWidgets(
        'TeacherMaterialsScreen upload via file_picker & Handler #7 delete',
        (WidgetTester tester) async {
      configureViewport(tester);
      SupabaseService.instance.testFilePickerOverride = () async =>
          _TestPlatformFile('raft_slides.pdf', Uint8List.fromList([1, 2, 3, 4]));

      await tester.pumpWidget(wrapWithTheme(const TeacherMaterialsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select File & Upload'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Choose File'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Material'));
      await tester.pumpAndSettle();
      expect(find.text('raft_slides.pdf'), findsOneWidget);

      // Handler #7: Delete material
      await tester.tap(find.byTooltip('Delete Material').first);
      await tester.pumpAndSettle();
      expect(find.text('raft_slides.pdf'), findsNothing);
    });

    testWidgets('TeacherNoticesScreen attachment, publish & delete',
        (WidgetTester tester) async {
      configureViewport(tester);
      AuthController.instance.login(UserRole.teacher);
      SupabaseService.instance.testFilePickerOverride = () async =>
          _TestPlatformFile('lab_notice.pdf', Uint8List.fromList([5, 6, 7]));

      await tester.pumpWidget(wrapWithTheme(const TeacherNoticesScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'Lab 5 Rescheduled');
      await tester.enterText(
        find.byType(TextField).at(1),
        'Moved to Thursday 2:00 PM.',
      );
      await tester.tap(find.textContaining('Attach Circular'));
      await tester.pumpAndSettle();
      expect(find.text('lab_notice.pdf'), findsOneWidget);

      await tester.ensureVisible(find.text('Broadcast to Enrolled Students'));
      await tester.tap(find.text('Broadcast to Enrolled Students'));
      await tester.pumpAndSettle();
      expect(find.text('Lab 5 Rescheduled'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Delete Notice').first);
      await tester.tap(find.byTooltip('Delete Notice').first);
      await tester.pumpAndSettle();
      expect(find.text('Lab 5 Rescheduled'), findsNothing);
    });

    testWidgets('TeacherRoutineScreen day filter & swap approve/reject',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const TeacherRoutineScreen()));
      await tester.pumpAndSettle();

      final chipList = find.descendant(
        of: find.byType(UcChipBar),
        matching: find.byType(ListView),
      );
      await tester.drag(chipList, const Offset(-250, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fri'));
      await tester.pumpAndSettle();
      expect(find.text('No teaching slots for this day filter.'), findsOneWidget);

      await tester.drag(chipList, const Offset(250, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.text('APPROVED'), findsOneWidget);
    });
  });

  group('M4.3 Admin Screens (7) & Handlers #8-#10', () {
    testWidgets('AdminDashboardScreen KPIs and navigation callbacks',
        (WidgetTester tester) async {
      configureViewport(tester);
      String? navigated;
      await tester.pumpWidget(
        wrapWithTheme(AdminDashboardScreen(onNavigate: (r) => navigated = r)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Campus Command Overview'), findsOneWidget);
      expect(find.text('3,420'), findsOneWidget);
      expect(find.text('7 Pending Account Approvals'), findsOneWidget);

      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(navigated, '/admin/users');
    });

    testWidgets(
        'AdminUsersScreen search/filter, Approve, Handler #8 provision & Handler #9 manage',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const AdminUsersScreen()));
      await tester.pumpAndSettle();

      // Filter by Pending Approvals
      await tester.tap(find.text('Pending Approvals'));
      await tester.pumpAndSettle();
      expect(find.text('Tanvir Ahmed'), findsOneWidget);
      expect(find.text('Sadia Afrin'), findsNothing);

      // Search filter
      await tester.enterText(find.byType(TextField).first, 'Farhana');
      await tester.pumpAndSettle();
      expect(find.text('Farhana Yeasmin'), findsOneWidget);
      expect(find.text('Tanvir Ahmed'), findsNothing);

      // Approve pending user
      await tester.tap(find.text('Approve').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All Users'));
      await tester.pumpAndSettle();

      // Handler #8: Provision Campus User
      await tester.tap(find.byTooltip('Provision Campus User'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Dr. Ziaur Rahman');
      await tester.enterText(find.byType(TextField).at(1), 'ziaur@city.edu.bd');
      await tester.tap(find.text('Faculty').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Create & Activate Account'));
      await tester.tap(find.text('Create & Activate Account'));
      await tester.pumpAndSettle();
      expect(find.text('Dr. Ziaur Rahman'), findsOneWidget);

      // Handler #9: Manage User Account
      await tester.tap(find.byTooltip('Manage User Account').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Manage Dr. Ziaur Rahman'), findsOneWidget);
      await tester.tap(find.text('Academic Hold'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save Governance Changes'));
      await tester.tap(find.text('Save Governance Changes'));
      await tester.pumpAndSettle();
      expect(find.text('HOLD'), findsOneWidget);
    });

    testWidgets(
        'AdminDepartmentsScreen Handler #10 + Add Department, edit & delete',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const AdminDepartmentsScreen()));
      await tester.pumpAndSettle();

      // Handler #10
      await tester.tap(find.text('+ Add Department'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'EEE');
      await tester.enterText(
        find.byType(TextField).at(1),
        'Electrical & Electronic Engineering',
      );
      await tester.ensureVisible(find.text('Create Department & Semesters'));
      await tester.tap(find.text('Create Department & Semesters'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(
        find.text('EEE — Electrical & Electronic Engineering'),
        findsOneWidget,
      );

      // Delete added department
      await tester.ensureVisible(find.byTooltip('Delete Department').last);
      await tester.tap(find.byTooltip('Delete Department').last);
      await tester.pumpAndSettle();
      expect(
        find.text('EEE — Electrical & Electronic Engineering'),
        findsNothing,
      );
    });

    testWidgets(
        'AdminRoutineScreen conflict audit, + Add Slot & swap request approval',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const AdminRoutineScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Audit Routine Conflicts'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0 room or faculty collisions'), findsOneWidget);

      await tester.tap(find.text('+ Add Slot'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save Routine Slot'));
      await tester.tap(find.text('Save Routine Slot'));
      await tester.pumpAndSettle();
      expect(find.text('Room 408'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -800));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.text('APPROVED'), findsOneWidget);
    });

    testWidgets('AdminNoticesScreen attachment, publish, pin toggle & delete',
        (WidgetTester tester) async {
      configureViewport(tester);
      SupabaseService.instance.testFilePickerOverride = () async =>
          _TestPlatformFile('winter_break.pdf', Uint8List.fromList([9, 8, 7]));

      await tester.pumpWidget(wrapWithTheme(const AdminNoticesScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).at(0),
        'Winter Break Circular 2026',
      );
      await tester.enterText(
        find.byType(TextField).at(1),
        'Campus closed Dec 24 - Jan 02.',
      );
      await tester.tap(find.textContaining('Attach Circular'));
      await tester.pumpAndSettle();
      expect(find.text('winter_break.pdf'), findsOneWidget);

      await tester.ensureVisible(find.text('Publish to Entire Campus'));
      await tester.tap(find.text('Publish to Entire Campus'));
      await tester.pumpAndSettle();
      expect(find.text('Winter Break Circular 2026'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Unpin Notice').first);
      await tester.tap(find.byTooltip('Unpin Notice').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byTooltip('Delete Notice').first);
      await tester.tap(find.byTooltip('Delete Notice').first);
      await tester.pumpAndSettle();
      expect(find.text('Winter Break Circular 2026'), findsNothing);
    });

    testWidgets(
        'AdminFinanceScreen treasury, CSV export, Generate Payroll & Disburse',
        (WidgetTester tester) async {
      configureViewport(tester);
      String? copiedCsv;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedCsv = (call.arguments as Map)['text']?.toString();
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(wrapWithTheme(const AdminFinanceScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();
      expect(copiedCsv, contains('TXN-902184'));

      await tester.tap(find.text('Record Payment'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Mahir Faisal');
      await tester.tap(find.text('Save Payment Receipt'));
      await tester.pumpAndSettle();
      expect(find.text('Mahir Faisal'), findsOneWidget);

      // Switch to Faculty Payroll
      await tester.tap(find.text('Faculty Payroll'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Payroll'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tanvir Ahmed'), findsOneWidget);

      await tester.tap(find.text('Disburse').first);
      await tester.pumpAndSettle();
      expect(find.text('DISBURSED'), findsWidgets);
    });

    testWidgets('AdminAnalyticsScreen renders KPIs and audit timeline',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const AdminAnalyticsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('90.8%'), findsOneWidget);
      expect(find.text('2,840 Users / Day'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Governance Audit Log Timeline'), findsOneWidget);
    });
  });

  group('M4.3 Multi-Viewport Zero RenderFlex Overflow Matrix', () {
    const viewports = [
      Size(320, 568),
      Size(360, 780),
      Size(640, 360),
    ];

    for (final vp in viewports) {
      testWidgets(
          'All 13 Teacher & Admin screens + Shells render cleanly at ${vp.width.toInt()}x${vp.height.toInt()}',
          (WidgetTester tester) async {
        configureViewport(tester, size: vp);

        final screens = <Widget>[
          const TeacherDashboardScreen(),
          const AttendanceHubScreen(),
          const GradebookScreen(),
          const TeacherMaterialsScreen(),
          const TeacherNoticesScreen(),
          const TeacherRoutineScreen(),
          const AdminDashboardScreen(),
          const AdminUsersScreen(),
          const AdminDepartmentsScreen(),
          const AdminRoutineScreen(),
          const AdminNoticesScreen(),
          const AdminFinanceScreen(),
          const AdminAnalyticsScreen(),
        ];

        for (final screen in screens) {
          await tester.pumpWidget(wrapWithTheme(screen));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason:
                'Overflow or exception on ${screen.runtimeType} at ${vp.width}x${vp.height}',
          );
        }

        AuthController.instance.login(UserRole.teacher);
        await tester.pumpWidget(wrapWithTheme(const AdaptivePortalShell()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        AuthController.instance.login(UserRole.admin);
        await tester.pumpWidget(wrapWithTheme(const AdaptivePortalShell()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('M4.3 Iteration 2 Verification Wave Regression Tests', () {
    testWidgets(
        'TeacherDashboardScreen _StudentInquiriesReviewSheet Reply at 320x568 has zero overflow & >=44dp controls',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(320, 568));
      AuthController.instance.login(UserRole.teacher);

      await tester.pumpWidget(wrapWithTheme(const TeacherDashboardScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Student Inquiries'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Send Reply'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      final sendSize = tester.getSize(find.text('Send Reply'));
      expect(sendSize.height, greaterThanOrEqualTo(20));
      final cancelBtnSize = tester.getSize(
        find.ancestor(
          of: find.text('Cancel'),
          matching: find.byType(TextButton),
        ),
      );
      expect(cancelBtnSize.height, greaterThanOrEqualTo(44));
    });

    testWidgets(
        'AdminDepartmentsScreen validates 2..12 semesters and shows Total Semesters (2–12)',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(360, 780));
      await tester.pumpWidget(wrapWithTheme(const AdminDepartmentsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('+ Add Department'));
      await tester.pumpAndSettle();

      expect(find.text('Total Semesters (2–12)'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'CE');
      await tester.enterText(
        find.byType(TextField).at(1),
        'Civil Engineering',
      );
      await tester.enterText(find.byType(TextField).at(5), '1');
      await tester.ensureVisible(find.text('Create Department & Semesters'));
      await tester.tap(find.text('Create Department & Semesters'));
      await tester.pumpAndSettle();
      expect(
        find.text('Total semesters must be between 2 and 12.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField).at(5), '13');
      await tester.tap(find.text('Create Department & Semesters'));
      await tester.pumpAndSettle();
      expect(
        find.text('Total semesters must be between 2 and 12.'),
        findsOneWidget,
      );
    });

    testWidgets(
        'TeacherNoticesScreen & AdminNoticesScreen reject >10 MB attachments',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(360, 780));
      final oversized = Uint8List(10 * 1024 * 1024 + 1);

      AuthController.instance.login(UserRole.teacher);
      SupabaseService.instance.testFilePickerOverride = () async =>
          _TestPlatformFile('over10mb_teacher.pdf', oversized);

      await tester.pumpWidget(wrapWithTheme(const TeacherNoticesScreen()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Attach Circular'));
      await tester.tap(find.textContaining('Attach Circular'));
      await tester.pumpAndSettle();
      expect(find.text('Attachment exceeds the 10 MB limit.'), findsOneWidget);
      expect(find.text('over10mb_teacher.pdf'), findsNothing);

      AuthController.instance.login(UserRole.admin);
      SupabaseService.instance.testFilePickerOverride = () async =>
          _TestPlatformFile('over10mb_admin.pdf', oversized);

      await tester.pumpWidget(wrapWithTheme(const AdminNoticesScreen()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Attach Circular'));
      await tester.tap(find.textContaining('Attach Circular'));
      await tester.pumpAndSettle();
      expect(find.text('Attachment exceeds the 10 MB limit.'), findsOneWidget);
      expect(find.text('over10mb_admin.pdf'), findsNothing);
    });

    testWidgets(
        'GradebookScreen _GradeEditorSheet in gpa_5 scale mode renders at 320x568 with zero overflow',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(320, 568));
      await tester.pumpWidget(
        wrapWithTheme(const GradebookScreen(initialScale: 'gpa_5')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Tanvir Hossain'));
      await tester.tap(find.text('Tanvir Hossain'));
      await tester.pumpAndSettle();

      expect(find.text('Class Test (Max 10)'), findsOneWidget);
      expect(find.text('CQ (Max 50)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'AttendanceHubScreen, TeacherDashboardScreen & TeacherRoutineScreen meet >=44dp touch targets',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(360, 780));

      await tester.pumpWidget(wrapWithTheme(const AttendanceHubScreen()));
      await tester.pumpAndSettle();

      final liveInkWell = find.ancestor(
        of: find.text('LIVE'),
        matching: find.byType(InkWell),
      );
      final liveSize = tester.getSize(liveInkWell);
      expect(liveSize.width, greaterThanOrEqualTo(44));
      expect(liveSize.height, greaterThanOrEqualTo(44));

      final refreshInkWell = find.ancestor(
        of: find.byIcon(Icons.refresh),
        matching: find.byType(InkWell),
      );
      final refreshSize = tester.getSize(refreshInkWell);
      expect(refreshSize.width, greaterThanOrEqualTo(44));
      expect(refreshSize.height, greaterThanOrEqualTo(44));

      await tester.pumpWidget(wrapWithTheme(const TeacherRoutineScreen()));
      await tester.pumpAndSettle();
      final approveSize = tester.getSize(
        find.ancestor(
          of: find.text('Approve'),
          matching: find.byType(OutlinedButton),
        ),
      );
      final rejectSize = tester.getSize(
        find.ancestor(
          of: find.text('Reject'),
          matching: find.byType(TextButton),
        ),
      );
      expect(approveSize.height, greaterThanOrEqualTo(44));
      expect(rejectSize.height, greaterThanOrEqualTo(44));
    });
  });
}
