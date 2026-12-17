import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/dashboard/screens/student_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/notices_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/profile_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/students_screen.dart';
import 'package:unicampus_mobile/src/features/student/utils/external_link_helper.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/attendance_hub_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_assignments_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_materials_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_notices_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_payroll_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_routine_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/more_sheet.dart';

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  setUp(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.updateLocalSystemSettings(
      AdminSystemSettingsData.defaults(),
    );
    AppLocale.resetForTesting();
    testExternalUrlLauncher = null;
    AppTheme.currentThemeMode = ThemeMode.light;
    AuthController.instance.login(UserRole.student);
  });

  tearDown(() {
    testExternalUrlLauncher = null;
  });

  Widget wrapScreen(Widget child) {
    return ListenableBuilder(
      listenable: AppLocale.localeNotifier,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: child,
      ),
    );
  }

  group('F14 — AttendanceHub, Alerts & Faculty Scoping', () {
    test(
      'AttendanceHubScreen preserves excused, scopes roster by course/section/advising, and emits deduplicated absent_alerts',
      () {
        expect(
          AttendanceHubScreen.resolveFinalizedAttendanceStatus('excused'),
          'excused',
        );
        expect(
          AttendanceHubScreen.resolveFinalizedAttendanceStatus('late'),
          'late',
        );
        expect(
          AttendanceHubScreen.resolveFinalizedAttendanceStatus('unscanned'),
          'absent',
        );

        const teacher = UserProfile(
          id: 't-1',
          name: 'Dr. Teacher',
          email: 't@uni.edu',
          role: UserRole.teacher,
          avatarUrl: '',
          campusId: 'FAC-1',
          department: 'CSE',
          departmentId: 'dept-cse',
        );
        const directory = [
          UserProfile(
            id: 'stu-1',
            name: 'Advised A',
            email: 'a@uni.edu',
            role: UserRole.student,
            avatarUrl: '',
            campusId: '26-001',
            studentId: '26-001',
            department: 'CSE',
            departmentId: 'dept-cse',
            emergencyPhone: '01711111111',
            isApproved: true,
          ),
          UserProfile(
            id: 'stu-2',
            name: 'Unenrolled CSE',
            email: 'b@uni.edu',
            role: UserRole.student,
            avatarUrl: '',
            campusId: '26-002',
            studentId: '26-002',
            department: 'CSE',
            departmentId: 'dept-cse',
            isApproved: true,
          ),
          UserProfile(
            id: 'stu-3',
            name: 'EEE Student',
            email: 'c@uni.edu',
            role: UserRole.student,
            avatarUrl: '',
            campusId: '26-003',
            studentId: '26-003',
            department: 'EEE',
            departmentId: 'dept-eee',
            isApproved: true,
          ),
        ];

        final roster = AttendanceHubScreen.buildScopedRoster(
          directory: directory,
          teacher: teacher,
          courseCode: 'CSE-3101',
          section: 'Section A',
          advisingSubmissions: const [
            {
              'status': 'approved',
              'student_profile_id': 'stu-1',
              'student_id': '26-001',
              'selected_courses': [
                {'course_code': 'CSE-3101', 'section_id': 'cse-3101-sec-a'},
              ],
            },
          ],
        );
        expect(roster.length, 1);
        expect(roster.first['id'], 'stu-1');
        expect(roster.first['guardianPhone'], '01711111111');

        final alerts = AttendanceHubScreen.buildAbsentAlertRows(
          finalizedRecords: const [
            {
              'student_profile_id': 'stu-1',
              'student_id': '26-001',
              'student_name': 'Advised A',
              'status': 'absent',
            },
            {
              'student_profile_id': 'stu-1',
              'student_id': '26-001',
              'student_name': 'Advised A',
              'status': 'absent',
            },
            {
              'student_profile_id': 'stu-2',
              'student_id': '26-002',
              'student_name': 'Unenrolled CSE',
              'status': 'excused',
            },
          ],
          roster: roster,
          courseCode: 'CSE-3101',
          courseTitle: 'Algorithms',
          teacherName: 'Dr. Teacher',
          dateStr: '2026-12-14',
          existingAlerts: const [],
        );
        expect(alerts.length, 1);
        expect(alerts.first['guardian_phone'], '01711111111');
        expect(alerts.first['date_str'], '2026-12-14');
      },
    );

    test(
      'TeacherDashboardScreen.scopeTeacherDashboardData never falls back to campus-wide grades/attendance when teacher has 0 courses',
      () {
        final scoped = TeacherDashboardScreen.scopeTeacherDashboardData(
          teacherUid: '00000000-0000-0000-0000-000000000001',
          routines: const [],
          allSessions: const [
            {'id': 's1', 'course_code': 'CSE-3101', 'instructor_id': 'other'},
          ],
          allGrades: const [
            {'course_code': 'CSE-3101', 'student_id': '26-001'},
          ],
          allAttendance: const [
            {'session_id': 's1', 'status': 'present'},
          ],
        );
        expect(scoped.grades, isEmpty);
        expect(scoped.attendance, isEmpty);
        expect(scoped.sessions, isEmpty);
      },
    );

    test(
      'TeacherRoutineScreen.filterScopedSwapRequests isolates by departmentId and teacher courses',
      () {
        final filtered = TeacherRoutineScreen.filterScopedSwapRequests(
          const [
            {
              'id': 'sw-1',
              'department_id': '00000000-0000-0000-0000-000000000010',
              'course_code': 'CSE-3101',
            },
            {
              'id': 'sw-2',
              'department_id': '00000000-0000-0000-0000-000000000099',
              'course_code': 'CSE-3101',
            },
            {
              'id': 'sw-3',
              'department_id': '00000000-0000-0000-0000-000000000010',
              'course_code': 'MAT-101',
            },
            {
              'id': 'sw-empty-both',
              'department_id': null,
              'course_code': '',
            },
            {
              'id': 'sw-empty-code',
              'department_id': '00000000-0000-0000-0000-000000000010',
              'course_code': '   ',
            },
          ],
          departmentId: '00000000-0000-0000-0000-000000000010',
          teacherCourseCodes: {'CSE-3101'},
        );
        expect(filtered.map((e) => e['id']).toList(), ['sw-1']);
      },
    );

    test(
      'TeacherAssignmentsScreen & TeacherMaterialsScreen enforce ownership delete guards & clean payload mapping',
      () {
        const owner = UserProfile(
          id: 'teacher-1',
          name: 'Dr. Owner',
          email: 'owner@uni.edu',
          role: UserRole.teacher,
          avatarUrl: '',
          campusId: 'FAC-1',
          department: 'CSE',
          departmentId: '00000000-0000-0000-0000-000000000010',
        );
        const peerTeacher = UserProfile(
          id: 'teacher-2',
          name: 'Dr. Peer',
          email: 'peer@uni.edu',
          role: UserRole.teacher,
          avatarUrl: '',
          campusId: 'FAC-2',
          department: 'CSE',
          departmentId: '00000000-0000-0000-0000-000000000010',
        );

        expect(
          TeacherAssignmentsScreen.canDeleteAssignment(
            assignmentRow: const {
              'instructor_id': 'teacher-1',
              'department_id': '00000000-0000-0000-0000-000000000010',
            },
            user: owner,
          ),
          isTrue,
        );
        expect(
          TeacherAssignmentsScreen.canDeleteAssignment(
            assignmentRow: const {
              'instructor_id': 'teacher-1',
              'department_id': '00000000-0000-0000-0000-000000000010',
            },
            user: peerTeacher,
          ),
          isFalse,
        );
        expect(
          TeacherAssignmentsScreen.filterSubmissionsByAssignments(
            const [
              {'id': 'sub1', 'assignment_id': 'a1', 'student_name': 'S1'},
              {'id': 'sub2', 'assignment_id': 'a2', 'student_name': 'S2'},
            ],
            const {},
          ),
          isEmpty,
        );

        expect(
          TeacherMaterialsScreen.canDeleteMaterial(
            materialRow: const {
              'instructor_id': 'teacher-1',
              'department_id': '00000000-0000-0000-0000-000000000010',
            },
            user: peerTeacher,
          ),
          isFalse,
        );
        final payload = TeacherMaterialsScreen.buildMaterialInsertPayload(
          title: 'Week 2 Slides',
          courseCode: 'CSE-3101',
          courseTitleByCode: const {'CSE-3101': 'Algorithms'},
          moduleTag: 'Module 2',
          type: 'Slides',
          format: 'PDF',
          fileSize: '1.2 MB',
          fileUrl: 'https://example.com/slides.pdf',
          user: owner,
          uid: '00000000-0000-0000-0000-000000000001',
        );
        expect(payload['course_title'], 'Algorithms');
        expect(payload['module_tag'], 'Module 2');
        expect(
          payload['instructor_id'],
          '00000000-0000-0000-0000-000000000001',
        );
      },
    );
  });

  group('F14 — Notices, Directory, Shell, Dashboard, Profile, Links & AppLocale', () {
    test(
      'NoticesScreen, TeacherNoticesScreen & StudentsScreen enforce targeting, authorship & department/program isolation',
      () {
        const student = UserProfile(
          id: 'stu-1',
          name: 'Student A',
          email: 's@uni.edu',
          role: UserRole.student,
          avatarUrl: '',
          campusId: '26-001',
          department: 'CSE',
          departmentId: 'dept-cse',
          departmentCode: 'CSE',
          programId: 'prog-ug',
        );

        final targeted = NoticesScreen.filterTargetedNotices(
          const [
            {
              'id': 'n1',
              'title': 'CSE Notice',
              'status': 'published',
              'target_role': 'student',
              'department_id': 'dept-cse',
            },
            {
              'id': 'n2',
              'title': 'Draft Notice',
              'status': 'draft',
              'target_role': 'all',
            },
            {
              'id': 'n3',
              'title': 'EEE Notice',
              'status': 'published',
              'target_role': 'student',
              'department_id': 'dept-eee',
            },
          ],
          student,
        );
        expect(targeted.map((n) => n.id).toList(), ['n1']);

        const teacher = UserProfile(
          id: 't-1',
          name: 'Dr. T',
          email: 't@uni.edu',
          role: UserRole.teacher,
          avatarUrl: '',
          campusId: 'FAC-1',
          department: 'CSE',
          departmentId: 'dept-cse',
        );
        expect(
          TeacherNoticesScreen.canDeleteNotice(
            const NoticeItem(
              id: 'n1',
              title: 'My Notice',
              category: 'Academic',
              date: 'Today',
              author: 'Dr. T',
              authorRole: 'CSE',
              content: 'Body',
              departmentName: 'CSE',
              departmentId: 'dept-cse',
              authorId: 't-1',
            ),
            teacher,
          ),
          isTrue,
        );
        expect(
          TeacherNoticesScreen.canDeleteNotice(
            const NoticeItem(
              id: 'n2',
              title: 'Admin Campus Wide',
              category: 'Academic',
              date: 'Today',
              author: 'Admin',
              authorRole: 'Admin',
              content: 'Body',
              departmentName: 'Campus Wide',
              authorId: 't-1',
            ),
            teacher,
          ),
          isFalse,
        );

        final classmates = StudentsScreen.filterClassmates(
          const [
            student,
            UserProfile(
              id: 'stu-2',
              name: 'CSE UG Peer',
              email: 's2@uni.edu',
              role: UserRole.student,
              avatarUrl: '',
              campusId: '26-002',
              department: 'CSE',
              departmentId: 'dept-cse',
              departmentCode: 'CSE',
              programId: 'prog-ug',
            ),
            UserProfile(
              id: 'stu-3',
              name: 'CSE PG Peer',
              email: 's3@uni.edu',
              role: UserRole.student,
              avatarUrl: '',
              campusId: '26-003',
              department: 'CSE',
              departmentId: 'dept-cse',
              departmentCode: 'CSE',
              programId: 'prog-pg',
            ),
            UserProfile(
              id: 'stu-4',
              name: 'EEE Peer',
              email: 's4@uni.edu',
              role: UserRole.student,
              avatarUrl: '',
              campusId: '26-004',
              department: 'EEE',
              departmentId: 'dept-eee',
              departmentCode: 'EEE',
              programId: 'prog-ug',
            ),
          ],
          student,
        );
        expect(classmates.map((p) => p.id).toList(), ['stu-2']);
      },
    );

    test(
      'StudentDashboardScreen.computeLiveDashboardAcademics excludes unsubmitted/unpublished grades and preserves 0.0 credit',
      () {
        final academics = StudentDashboardScreen.computeLiveDashboardAcademics(
          gradingScale: 'gpa_5',
          examTerms: const [
            {'id': 'term-pub', 'is_published': true},
            {'id': 'term-unpub', 'is_published': false},
          ],
          grades: const [
            {
              'course_code': 'BAN-101',
              'credit': 0,
              'total': 85,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'MAT-101',
              'credit': 0,
              'total': 20,
              'gpa': 0.0,
              'letter_grade': 'F',
              'is_submitted': null, // must be excluded
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'ENG-101',
              'credit': 0,
              'total': 30,
              'gpa': 0.0,
              'letter_grade': 'F',
              'is_submitted': true,
              'exam_term_id': 'term-unpub', // must be excluded
            },
          ],
        );
        expect(academics.cgpa, 5.0);
        expect(academics.earnedCredits, 0.0);

        // BUG-1b: Multi-term gpa_5 grouping on StudentDashboardScreen
        final multiTermFail =
            StudentDashboardScreen.computeLiveDashboardAcademics(
          gradingScale: 'gpa_5',
          examTerms: const [
            {'id': 'term-hy', 'name': 'Half-Yearly 2026', 'is_published': true},
            {'id': 'term-ann', 'name': 'Annual 2026', 'is_published': true},
          ],
          grades: const [
            {
              'course_code': 'BAN-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-hy',
              'credit': 0,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_submitted': true,
            },
            {
              'course_code': 'BAN-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-ann',
              'credit': 0,
              'gpa': 0.0,
              'letter_grade': 'F',
              'is_submitted': true,
            },
          ],
        );
        expect(multiTermFail.cgpa, 2.5);

        final multiTermOptional =
            StudentDashboardScreen.computeLiveDashboardAcademics(
          gradingScale: 'gpa_5',
          examTerms: const [
            {'id': 'term-hy', 'name': 'Half-Yearly 2026', 'is_published': true},
            {'id': 'term-ann', 'name': 'Annual 2026', 'is_published': true},
          ],
          grades: const [
            {
              'course_code': 'BAN-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-hy',
              'credit': 0,
              'gpa': 4.0,
              'letter_grade': 'A',
              'is_submitted': true,
            },
            {
              'course_code': 'ENG-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-hy',
              'credit': 0,
              'gpa': 4.0,
              'letter_grade': 'A',
              'is_submitted': true,
            },
            {
              'course_code': 'BIO-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-hy',
              'credit': 0,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_optional_subject': true,
              'is_submitted': true,
            },
            {
              'course_code': 'BAN-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-ann',
              'credit': 0,
              'gpa': 4.0,
              'letter_grade': 'A',
              'is_submitted': true,
            },
            {
              'course_code': 'ENG-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-ann',
              'credit': 0,
              'gpa': 4.0,
              'letter_grade': 'A',
              'is_submitted': true,
            },
            {
              'course_code': 'BIO-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-ann',
              'credit': 0,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_optional_subject': true,
              'is_submitted': true,
            },
          ],
        );
        expect(multiTermOptional.cgpa, 5.0);
      },
    );

    testWidgets(
      'MoreSheet renders dynamic department subtitle & reacts to AppLocale Bangla toggle',
      (tester) async {
        AuthController.instance.login(UserRole.teacher);
        AuthController.instance.applyLocalProfileUpdate(
          AuthController.instance.user.copyWith(
            department: 'Electrical & Electronic Engineering',
            departmentCode: 'EEE',
          ),
        );

        await tester.pumpWidget(wrapScreen(const MoreSheet(embedded: true)));
        await tester.pumpAndSettle();

        expect(find.text('EEE faculty & staff'), findsOneWidget);
        expect(find.text('CSE faculty & staff'), findsNothing);

        AppLocale.setLocale('bn');
        await tester.pumpAndSettle();
        expect(find.text('EEE শিক্ষক ও কর্মকর্তা'), findsOneWidget);
      },
    );

    testWidgets(
      'TeacherPayrollScreen shows BD-neutral institutional salary copy',
      (tester) async {
        AuthController.instance.login(UserRole.teacher);
        await tester.pumpWidget(wrapScreen(const TeacherPayrollScreen()));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Payout Account'));
        await tester.tap(find.text('Payout Account'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Configure where your monthly institutional salary is deposited.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('monthly university salary'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'ProfileScreen separates Academic Group from Advisor',
      (tester) async {
        AuthController.instance.login(UserRole.student);
        AuthController.instance.applyLocalProfileUpdate(
          AuthController.instance.user.copyWith(academicGroup: 'Science'),
        );

        await tester.pumpWidget(wrapScreen(const ProfileScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Advisor'), findsOneWidget);
        expect(find.text('Academic Group'), findsOneWidget);
        expect(find.text('Science'), findsOneWidget);
      },
    );

    testWidgets(
      'openExternalUrlOrCopy launches valid HTTPS URLs and falls back to clipboard safely in headless mode',
      (tester) async {
        String? copied;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text']?.toString();
          }
          return null;
        });

        Uri? launchedUri;
        testExternalUrlLauncher = (uri) async {
          launchedUri = uri;
          return true;
        };

        late BuildContext captured;
        await tester.pumpWidget(
          wrapScreen(
            Scaffold(
              body: Builder(
                builder: (ctx) {
                  captured = ctx;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        final ok = await openExternalUrlOrCopy(
          captured,
          rawUrl: 'https://scholar.google.com/citations?user=demo',
          label: 'Google Scholar URL',
        );
        expect(ok, isTrue);
        expect(
          launchedUri?.toString(),
          'https://scholar.google.com/citations?user=demo',
        );

        // Simulate platform failure -> clipboard fallback without throwing
        testExternalUrlLauncher = (_) async => throw Exception('No browser');
        final fallbackOk = await openExternalUrlOrCopy(
          captured,
          rawUrl: 'https://orcid.org/0000-0001-2345-6789',
          label: 'ORCID URL',
        );
        await tester.pumpAndSettle();
        expect(fallbackOk, isFalse);
        expect(copied, 'https://orcid.org/0000-0001-2345-6789');
      },
    );
  });
}
