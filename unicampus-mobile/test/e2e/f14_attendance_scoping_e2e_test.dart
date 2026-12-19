import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/dashboard/screens/student_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/notices_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_assignments_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/students_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/attendance_hub_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_assignments_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_materials_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_notices_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_routine_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_button.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/more_sheet.dart';

import 'e2e_test_helpers.dart';

void main() {
  setUpAll(() {
    setUpE2eEnvironment();
  });

  setUp(() async {
    await resetE2eEnvironment();
    loginAsTeacher();
  });

  tearDown(() async {
    await resetE2eEnvironment();
  });

  group('Tier 1: Feature 14 — Attendance, Teacher Portal & Scoping Happy Paths', () {
    testWidgets(
      'T1-F14-01: AttendanceHubScreen renders QR view, opens history sheet, toggles LIVE/PAUSED, and finalizes Manual Roll-Call',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await pumpScreen(tester, const AttendanceHubScreen());

        expect(find.text('Faculty Attendance Hub'), findsOneWidget);
        expect(find.byType(QrImageView), findsOneWidget);

        await tester.tap(find.text('LIVE'));
        await tester.pumpAndSettle();
        expect(find.text('PAUSED'), findsOneWidget);
        await tester.tap(find.text('PAUSED'));
        await tester.pumpAndSettle();
        expect(find.text('LIVE'), findsOneWidget);

        await tester.tap(find.byTooltip('Attendance History'));
        await tester.pumpAndSettle();
        expect(find.text('Attendance Session History'), findsOneWidget);
        expect(find.text('No past attendance sessions found.'), findsOneWidget);

        await dismissModalSheet(tester);

        await tester.tap(find.text('Manual Roll-Call'));
        await tester.pumpAndSettle();
        expect(find.text('Finalize & Save Roll-Call'), findsOneWidget);

        await scrollAndTap(tester, find.text('Finalize & Save Roll-Call'));
        expect(find.text('Attendance session saved to cloud'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F14-02: StudentDashboardScreen quick navigation, UcViewfinderScanner QR check-in UI, & AttendanceHub row builder',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent(name: 'Nadia Rahman', campusId: '26-CSE-0011', cgpa: 3.84);
        final navigated = <String>[];
        await pumpScreen(
          tester,
          StudentDashboardScreen(onNavigate: navigated.add),
        );

        expect(find.textContaining('Nadia'), findsWidgets);
        expect(find.text('CSE • 3rd Semester'), findsOneWidget);
        expect(find.text('ACTIVE'), findsOneWidget);
        expect(find.text('3.84'), findsOneWidget);
        expect(find.text('Honors'), findsOneWidget);
        expect(find.text('No Active Attendance Session'), findsOneWidget);

        await scrollAndTap(tester, find.text('Course Syllabus'));
        expect(find.text('Course Materials'), findsOneWidget);
        expect(find.text('Syllabus'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await scrollAndTap(tester, find.text('Materials'));
        await scrollAndTap(tester, find.text('Full Schedule'));
        await scrollAndTap(tester, find.text('See All'));
        await scrollAndTap(tester, find.text('Open Inbox'));
        expect(
          navigated,
          containsAll(const [
            '/student/routine',
            '/materials',
            '/notices',
            '/messages',
          ]),
        );

        // Drive UcViewfinderScanner UI with extracted QR token
        const jsonQr = '{"token":"UNICAMPUS:CSE-3101:A:R1:12345:654321"}';
        final extracted = UcViewfinderScanner.extractAttendanceToken(jsonQr);
        expect(extracted, 'UNICAMPUS:CSE-3101:A:R1:12345:654321');
        expect(
          UcViewfinderScanner.extractAttendanceToken(
            '{"token": "", "pin": "482910"}',
          ),
          '482910',
        );
        expect(
          UcViewfinderScanner.extractAttendanceToken(
            '  UNICAMPUS:CSE-3101:A:R1:12345:654321  ',
          ),
          'UNICAMPUS:CSE-3101:A:R1:12345:654321',
        );

        String? scannedPayload;
        var closed = false;
        await pumpScreen(
          tester,
          UcViewfinderScanner(
            title: 'Scan Attendance QR',
            simulatedScanPayload: extracted,
            onScanned: (v) => scannedPayload = v,
            onClose: () => closed = true,
          ),
        );
        await tester.tap(find.byTooltip('Toggle Flashlight'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simulate Scan'));
        await tester.pump();
        expect(scannedPayload, 'UNICAMPUS:CSE-3101:A:R1:12345:654321');
        expect(
          find.text('✓ UNICAMPUS:CSE-3101:A:R1:12345:654321 Marked Present'),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 2600));
        await tester.tap(find.byTooltip('Close Scanner'));
        await tester.pumpAndSettle();
        expect(closed, isTrue);

        final row = AttendanceHubScreen.buildAttendanceRecordRow(
          sessionId: 'CSE-3101::Section A::2026-12-13',
          courseCode: 'CSE-3101',
          courseTitle: 'Algorithms',
          section: 'Section A',
          studentRow: const {
            'id': '11111111-1111-4111-8111-111111111101',
            'studentId': '26-CSE-0011',
            'name': 'Nadia Rahman',
          },
          status: 'present',
          checkInMethod: 'QR',
          now: DateTime(2026, 12, 13, 10, 0),
        );
        expect(row['date_str'], '2026-12-13');
        expect(row['course_title'], 'Algorithms');
        expect(row['section'], 'Section A');
        expect(row['status'], 'present');
        expect(row['check_in_method'], 'QR');
      },
    );

    testWidgets(
      'T1-F14-03: TeacherDashboardScreen navigates quick actions and opens inquiries sheet',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final navigated = <String>[];

        await pumpScreen(
          tester,
          TeacherDashboardScreen(onNavigate: navigated.add),
        );

        await scrollAndTap(tester, find.text('Assignments'));
        await scrollAndTap(tester, find.text('Advising'));
        await scrollAndTap(tester, find.text('Payroll'));
        expect(
          navigated,
          containsAll(const [
            '/teacher/assignments',
            '/teacher/advising',
            '/teacher/payroll',
          ]),
        );

        await scrollAndTap(tester, find.text('Student Inquiries'));
        expect(find.text('Student Inquiries Queue'), findsOneWidget);
        expect(find.text('No student inquiries to review.'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F14-04: TeacherMaterialsScreen and TeacherNoticesScreen publish and delete items',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        SupabaseService.instance.testFilePickerOverride = () async =>
            FakePlatformFile(
              'lecture_slides.pdf',
              Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 1, 2, 3]),
            );

        await pumpScreen(tester, const TeacherMaterialsScreen());
        expect(find.text('Faculty Course Materials Manager'), findsOneWidget);
        await tester.tap(find.text('Select File & Upload'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Material Title'),
          'Week 1 Lecture Slides',
        );
        await scrollAndTap(
          tester,
          find.text('Choose File (PDF, PPTX, ZIP, SQL)'),
        );
        await scrollAndTap(tester, find.text('Publish Material'));
        expect(find.text('Week 1 Lecture Slides'), findsOneWidget);

        await tester.tap(find.byTooltip('Delete Material').first);
        await tester.pumpAndSettle();
        expect(find.text('Week 1 Lecture Slides'), findsNothing);

        await pumpScreen(tester, const TeacherNoticesScreen());
        expect(find.text('Faculty Notice Publisher'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextField, 'Notice Title'),
          'Lab Quiz Rescheduled',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Notice Body'),
          'Lab quiz moves to Sunday 10:00 AM in UB-301.',
        );
        await scrollAndTap(tester, find.text('Broadcast to Enrolled Students'));
        expect(find.text('Lab Quiz Rescheduled'), findsOneWidget);

        await clearSnackBars(tester);
        await scrollAndTap(tester, find.byTooltip('Delete Notice'));
        expect(find.text('Lab Quiz Rescheduled'), findsNothing);
      },
    );

    testWidgets(
      'T1-F14-05: TeacherRoutineScreen day chip filters, StudentsScreen directory, and NoticesScreen search/filters',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await pumpScreen(tester, const TeacherRoutineScreen());
        expect(find.text('Faculty Master Routine'), findsOneWidget);

        for (final day in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'All']) {
          await tapChipInBar(tester, day);
        }
        expect(find.text('No teaching slots for this day filter.'), findsOneWidget);

        loginAsStudent(departmentCode: 'CSE');
        await pumpScreen(tester, const StudentsScreen());
        expect(find.text('CSE Classmates Directory'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, 'Nadia');
        await tester.pumpAndSettle();
        expect(find.text('No classmates found'), findsOneWidget);

        await pumpScreen(tester, const NoticesScreen());
        await tapChipInBar(tester, 'Exam');
        await tapChipInBar(tester, 'All');
        await tester.enterText(find.byType(TextField).first, 'Final');
        await tester.pumpAndSettle();
        expect(find.textContaining('Final'), findsWidgets);
      },
    );

    testWidgets(
      'T1-F14-06: TeacherAssignmentsScreen and StudentAssignmentsScreen filter tabs, search, and course option deduplication',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsTeacher(departmentCode: 'CSE');
        await pumpScreen(tester, const TeacherAssignmentsScreen());

        expect(find.text('Assignments & Grader'), findsOneWidget);
        await tapChipInBar(tester, 'Needs Grading');
        await tapChipInBar(tester, 'Graded');
        await tapChipInBar(tester, 'All');

        await tester.tap(find.text('New Assignment'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('No courses configured for your department'),
          findsOneWidget,
        );

        expect(
          TeacherAssignmentsScreen.buildCourseOptions(const [
            {'code': 'CSE-3101', 'title': 'Algorithms'},
            {'code': 'CSE-3101', 'title': 'Algorithms Dup'},
            {'code': 'CSE-3105', 'name': 'DBMS'},
          ]).length,
          2,
        );

        loginAsStudent(departmentCode: 'CSE');
        await pumpScreen(tester, const StudentAssignmentsScreen());
        expect(find.text('Assignments & Labs'), findsOneWidget);
        await tapChipInBar(tester, 'Pending');
        await tapChipInBar(tester, 'Submitted');
        await tapChipInBar(tester, 'Graded');
        await tapChipInBar(tester, 'All');
      },
    );
  });

  group('Tier 2: Feature 14 — Attendance, Teacher Portal & Scoping Edge Cases', () {
    testWidgets(
      'T2-F14-01: AttendanceHubScreen blocks empty course in Live Mode and drops malformed UUIDs',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final normalized = SupabaseService.normalizeAttendanceRecordRows(
          const [
            {
              'session_id': 'CSE-3101::Section A::2026-12-13',
              'student_profile_id': 'not-a-uuid',
              'status': 'present',
            },
            {
              'session_id': 'CSE-3101::Section A::2026-12-13',
              'student_profile_id': '11111111-1111-4111-8111-111111111101',
              'status': 'present',
            },
          ],
          now: DateTime(2026, 12, 13),
        );
        expect(normalized.length, 1);
        expect(
          normalized.first['student_profile_id'],
          '11111111-1111-4111-8111-111111111101',
        );

        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const AttendanceHubScreen());
        await tester.tap(find.text('Manual Roll-Call'));
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('Finalize & Save Roll-Call'));
        expect(
          find.text('No active course configured to save attendance.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'T2-F14-02: Attendance preserves excused status and MoreSheet avoids hardcoded CSE faculty subtitle',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        final excusedRow = AttendanceHubScreen.buildAttendanceRecordRow(
          sessionId: 'CSE-3101::Section A::2026-12-13',
          courseCode: 'CSE-3101',
          courseTitle: 'Algorithms',
          section: 'Section A',
          studentRow: const {
            'id': '11111111-1111-4111-8111-111111111101',
            'studentId': '26-CSE-0011',
            'name': 'Nadia Rahman',
          },
          status: 'excused',
        );
        expect(excusedRow['status'], 'excused');
        final normalized =
            SupabaseService.normalizeAttendanceRecordRows([excusedRow]);
        expect(normalized.first['status'], 'excused');

        // M4 Target: MoreSheet for EEE faculty must NOT leak hardcoded 'CSE faculty & staff'.
        loginAsTeacher(
          departmentId: '22222222-3333-4222-8222-222222222202',
          departmentCode: 'EEE',
          department: 'Electrical & Electronic Engineering',
        );
        await pumpScreen(tester, const MoreSheet());
        expect(find.text('CSE faculty & staff'), findsNothing);
      },
    );

    testWidgets(
      'T2-F14-03: StudentDashboardScreen live session filter isolates expired, wrong-dept, and wrong-section sessions',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final now = DateTime(2026, 12, 13, 10, 0);
        final student = loginAsStudent(
          departmentId: '11111111-2222-4111-8111-111111111101',
          departmentCode: 'CSE',
          semesterName: '3rd Semester',
          sectionName: 'Section A',
        );

        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const StudentDashboardScreen());
        expect(find.textContaining('Nadia'), findsWidgets);
        expect(find.text('No Active Attendance Session'), findsOneWidget);
        expect(find.text('0 of 0 Sessions'), findsOneWidget);
        expect(find.text('No Data'), findsOneWidget);
        expect(find.text('0 Subjects'), findsOneWidget);
        expect(find.text('0 Routine Slots'), findsOneWidget);
        expect(find.text('No classes scheduled for today.'), findsOneWidget);
        expect(find.text('No campus notices published yet.'), findsOneWidget);
        expect(find.text('No recent direct messages.'), findsOneWidget);

        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, 300),
          1000,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        SupabaseService.instance.setLiveModeForTesting(null);

        final filtered = StudentDashboardScreen.filterStudentLiveSessions(
          user: student,
          now: now,
          advisedSectionsByCourse: const {'CSE-3101': 'Section A'},
          sessions: [
            {
              'id': 'valid-session',
              'is_live': true,
              'department_id': '11111111-2222-4111-8111-111111111101',
              'course_code': 'CSE-3101',
              'section': 'Section A',
              'expires_at': now.add(const Duration(minutes: 5)).toIso8601String(),
            },
            {
              'id': 'expired-session',
              'is_live': true,
              'department_id': '11111111-2222-4111-8111-111111111101',
              'course_code': 'CSE-3101',
              'section': 'Section A',
              'expires_at':
                  now.subtract(const Duration(minutes: 1)).toIso8601String(),
            },
            {
              'id': 'wrong-dept-session',
              'is_live': true,
              'department_id': '99999999-9999-4999-8999-999999999999',
              'course_code': 'CSE-3101',
              'section': 'Section A',
              'expires_at': now.add(const Duration(minutes: 5)).toIso8601String(),
            },
            {
              'id': 'wrong-section-session',
              'is_live': true,
              'department_id': '11111111-2222-4111-8111-111111111101',
              'course_code': 'CSE-3101',
              'section': 'Section B',
              'expires_at': now.add(const Duration(minutes: 5)).toIso8601String(),
            },
          ],
        );

        expect(filtered.length, 1);
        expect(filtered.first['id'], 'valid-session');
      },
    );

    testWidgets(
      'T2-F14-04: TeacherNoticesScreen & TeacherMaterialsScreen validation, Live guards, and notice role/dept isolation',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        await pumpScreen(tester, const TeacherMaterialsScreen());
        await tester.tap(find.text('Select File & Upload'));
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('Publish Material'));
        expect(
          find.text('Please enter a title and select a file.'),
          findsOneWidget,
        );

        await pumpScreen(tester, const TeacherNoticesScreen());
        await scrollAndTap(tester, find.text('Broadcast to Enrolled Students'));
        expect(
          find.text('Please enter both a notice title and body.'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        SupabaseService.instance.testFilePickerOverride = () async =>
            FakePlatformFile('oversized.pdf', Uint8List(10 * 1024 * 1024 + 1));
        await scrollAndTap(
          tester,
          find.text('Attach Circular PDF / Image (Optional)'),
        );
        expect(
          find.text('Attachment exceeds the 10 MB limit.'),
          findsOneWidget,
        );

        await expectLater(
          () => SupabaseService.instance.createNotice({'title': 'Blocked'}),
          throwsStateError,
        );

        // Notice targeting isolates wrong role & wrong department
        final cseStu = loginAsStudent(
          departmentId: 'dept-cse-uuid',
          departmentCode: 'CSE',
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(
            {'target_role': 'teacher', 'department_id': 'dept-cse-uuid'},
            cseStu,
          ),
          isFalse,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(
            {'target_role': 'student', 'department_id': 'dept-eee-uuid'},
            cseStu,
          ),
          isFalse,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(
            {'target_role': 'student', 'department_id': 'dept-cse-uuid'},
            cseStu,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'T2-F14-05: StudentInquiriesReviewSheet recovers _busy on throw and satisfies >=44dp touch targets',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        await pumpScreen(
          tester,
          Scaffold(
            body: StudentInquiriesReviewSheet(
              colors: AppColors.light,
              inquiries: const [
                {
                  'id': 'inq-1',
                  'student_name': 'Nadia Rahman',
                  'student_id': '26-CSE-0011',
                  'inquiry_type': 'advising',
                  'subject': 'Credit Overload Approval',
                  'message': 'Requesting 24.0 Cr honor cap approval.',
                  'status': 'pending',
                },
              ],
              onReply: (_, _) async => throw StateError('Reply failed'),
              onApprove: (_) async => throw StateError('Approve failed'),
              onCloseInquiry: (_) async => throw StateError('Close failed'),
              onMessageStudent: () {},
            ),
          ),
        );

        final approveBtn = find.widgetWithText(UcButton, 'Approve');
        expect(approveBtn, findsOneWidget);
        expect(tester.getSize(approveBtn).height, greaterThanOrEqualTo(44.0));

        await tester.tap(approveBtn);
        await tester.pumpAndSettle();

        final widgetAfter = tester.widget<UcButton>(approveBtn);
        expect(widgetAfter.isLoading, isFalse);
        expect(widgetAfter.onPressed, isNotNull);

        final closeBtn = find.widgetWithText(TextButton, 'Close');
        expect(tester.getSize(closeBtn).height, greaterThanOrEqualTo(44.0));
      },
    );
  });
}
