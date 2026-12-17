import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_notices_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_promotion_screen.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/student/screens/progress_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';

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
    AppTheme.currentThemeMode = ThemeMode.light;
    AuthController.instance.login(UserRole.admin);
  });

  Widget wrapScreen(Widget child) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: child,
    );
  }

  group('M5 Cross-Platform Parity & Scoping Regression Tests', () {
    test(
      'AdvisingEngine.evaluatePrerequisites rejects null/missing is_submitted and only accepts true',
      () {
        final nullSubmitted = AdvisingEngine.evaluatePrerequisites(
          const ['CSE-1101'],
          const [
            {
              'course_code': 'CSE-1101',
              'gpa': 4.0,
              'letter_grade': 'A+',
            },
          ],
        );
        expect(nullSubmitted.prereqMet, isFalse);
        expect(nullSubmitted.missingPrerequisites, ['CSE-1101']);

        final explicitTrue = AdvisingEngine.evaluatePrerequisites(
          const ['CSE-1101'],
          const [
            {
              'course_code': 'CSE-1101',
              'gpa': 3.75,
              'letter_grade': 'A',
              'is_submitted': true,
            },
          ],
        );
        expect(explicitTrue.prereqMet, isTrue);
        expect(explicitTrue.missingPrerequisites, isEmpty);
        expect(explicitTrue.prereqGrade, 'A');
      },
    );

    test(
      'ProgressScreen.computeProgressSummary (EDGE-9) prefers canonical exam_terms.name over stale raw exam_term_name',
      () {
        final summary = ProgressScreen.computeProgressSummary(
          rows: const [
            {
              'course_code': 'BAN-101',
              'course_title': 'Bangla',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-hy-1',
              'exam_term_name': 'Annual Exam 2026',
              'credit': 0.0,
              'total': 84.0,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_submitted': true,
            },
          ],
          examTerms: const [
            {
              'id': 'term-hy-1',
              'name': 'Half-Yearly 2026',
              'is_published': true,
            },
          ],
          gradingScale: 'gpa_5',
        );

        expect(summary.history.length, 1);
        expect(summary.history.first.semester, 'Class 9 • Half-Yearly 2026');
        expect(summary.cgpa, 5.0);
      },
    );

    test(
      'SupabaseService.isNoticeTargetedToUser enforces strict role and department scoping for search & notifications',
      () {
        const cseStudent = UserProfile(
          id: 'stu-cse-1',
          name: 'Nadia',
          role: UserRole.student,
          campusId: '26-CSE-001',
          email: 'nadia@dcc.edu.bd',
          avatarUrl: '',
          department: 'Computer Science & Engineering',
          departmentId: 'dept-cse',
          departmentCode: 'CSE',
        );

        final eeeNotice = {
          'id': 'n1',
          'title': 'EEE Lab Notice',
          'target_role': 'student',
          'department_id': 'dept-eee',
          'department_name': 'EEE',
        };
        final teacherOnlyNotice = {
          'id': 'n2',
          'title': 'Faculty Council',
          'target_role': 'teacher',
          'department_id': 'dept-cse',
          'department_name': 'CSE',
        };
        final cseStudentNotice = {
          'id': 'n3',
          'title': 'CSE Midterm',
          'target_role': 'student',
          'department_id': 'dept-cse',
          'department_name': 'CSE',
        };

        expect(
          SupabaseService.isNoticeTargetedToUser(eeeNotice, cseStudent),
          isFalse,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(teacherOnlyNotice, cseStudent),
          isFalse,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(cseStudentNotice, cseStudent),
          isTrue,
        );

        const deptAdminCse = UserProfile(
          id: 'adm-dept-1',
          name: 'Dept Admin',
          role: UserRole.admin,
          adminRole: 'dept_admin',
          campusId: 'ADM-CSE-1',
          email: 'deptadmin@dcc.edu.bd',
          avatarUrl: '',
          department: 'Computer Science & Engineering',
          departmentId: 'dept-cse',
          departmentCode: 'CSE',
        );
        const unassignedDeptAdmin = UserProfile(
          id: 'adm-dept-2',
          name: 'Unassigned Dept Admin',
          role: UserRole.admin,
          adminRole: 'dept_admin',
          campusId: 'ADM-GEN-1',
          email: 'unassigned@dcc.edu.bd',
          avatarUrl: '',
          department: '',
          departmentId: null,
          departmentCode: null,
        );
        const superAdmin = UserProfile(
          id: 'adm-super-1',
          name: 'Super Admin',
          role: UserRole.admin,
          adminRole: 'super_admin',
          campusId: 'ADM-SUP-1',
          email: 'superadmin@dcc.edu.bd',
          avatarUrl: '',
          department: 'Administration',
          departmentId: 'dept-admin',
          departmentCode: 'ADM',
        );

        final eeeAdminNotice = {
          'id': 'n4',
          'title': 'EEE Dept Admin Memo',
          'target_role': 'admin',
          'department_id': 'dept-eee',
          'department_name': 'EEE',
        };
        final cseAdminNotice = {
          'id': 'n5',
          'title': 'CSE Dept Admin Memo',
          'target_role': 'admin',
          'department_id': 'dept-cse',
          'department_name': 'CSE',
        };
        final campusWideAllNotice = {
          'id': 'n6',
          'title': 'Holiday Circular',
          'target_role': 'all',
          'department_id': '',
          'department_name': 'All Departments',
        };

        expect(
          SupabaseService.isNoticeTargetedToUser(eeeAdminNotice, deptAdminCse),
          isFalse,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(cseAdminNotice, deptAdminCse),
          isTrue,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(
            cseStudentNotice,
            deptAdminCse,
          ),
          isFalse,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(
            campusWideAllNotice,
            deptAdminCse,
          ),
          isTrue,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(
            cseAdminNotice,
            unassignedDeptAdmin,
          ),
          isFalse,
        );

        expect(
          SupabaseService.isNoticeTargetedToUser(eeeAdminNotice, superAdmin),
          isTrue,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(eeeNotice, superAdmin),
          isFalse,
        );
        expect(
          SupabaseService.isNoticeTargetedToUser(
            {...eeeNotice, 'target_role': 'all'},
            superAdmin,
          ),
          isTrue,
        );
      },
    );

    test(
      'AdminNoticesScreen.canModifyNoticeForUser rejects empty user.id even when notice.authorId is empty',
      () {
        const noticeWithEmptyAuthor = NoticeItem(
          id: 'n-empty',
          title: 'Dept Circular',
          content: 'Body',
          category: 'Academic',
          departmentName: 'Physics',
          author: 'Unknown',
          authorRole: 'Admin',
          authorId: '',
          date: '2026-12-01',
        );
        const deptAdminEmptyId = UserProfile(
          id: '',
          name: 'Dept Admin',
          role: UserRole.admin,
          adminRole: 'dept_admin',
          campusId: 'ADM-1',
          email: 'adm@dcc.edu.bd',
          avatarUrl: '',
          department: 'CSE',
          departmentId: 'dept-cse',
          departmentCode: 'CSE',
        );

        expect(
          AdminNoticesScreen.canModifyNoticeForUser(
            noticeWithEmptyAuthor,
            deptAdminEmptyId,
          ),
          isFalse,
        );
      },
    );

    testWidgets(
      'AdminPromotionScreen preserves 0.0 credits, isolates by exam_term_id, and requires is_submitted == true',
      (WidgetTester tester) async {
        const sscStudent = UserProfile(
          id: 'stu-ssc-1',
          name: 'Rafiq Islam',
          role: UserRole.student,
          campusId: '26-SSC-001',
          studentId: '26-SSC-001',
          email: 'rafiq@school.edu.bd',
          avatarUrl: '',
          department: 'SSC Science',
          departmentId: 'dept-ssc',
          semesterName: 'Class 9',
          isApproved: true,
          accountStatus: 'active',
          classRoll: 1,
        );

        await tester.pumpWidget(
          wrapScreen(
            AdminPromotionScreen(
              initialDepartmentsOverride: const [
                {
                  'id': 'dept-ssc',
                  'code': 'SSC',
                  'name': 'SSC Science',
                  'program_id': 'prog-secondary-ssc',
                  'program_slug': 'secondary_ssc',
                  'grading_scale': 'gpa_5',
                  'term_labels': ['Class 9', 'Class 10'],
                },
              ],
              initialStudentsOverride: const [sscStudent],
              initialHistoryOverride: const [],
              initialExamTermsOverride: const [
                {
                  'id': 'term-ann',
                  'program_id': 'prog-secondary-ssc',
                  'program_slug': 'secondary_ssc',
                  'name': 'Annual Exam 2026',
                  'is_published': true,
                },
                {
                  'id': 'term-hy',
                  'program_id': 'prog-secondary-ssc',
                  'program_slug': 'secondary_ssc',
                  'name': 'Half-Yearly 2026',
                  'is_published': true,
                },
              ],
              initialGradesOverride: const [
                // Selected Annual term compulsory pass (0 credit)
                {
                  'student_profile_id': 'stu-ssc-1',
                  'student_id': '26-SSC-001',
                  'semester_name': 'Class 9',
                  'exam_term_id': 'term-ann',
                  'course_code': 'SSC-101',
                  'course_title': 'Bangla',
                  'credit': 0.0,
                  'total': 75.0,
                  'gpa': 4.0,
                  'letter_grade': 'A',
                  'is_submitted': true,
                },
                // Other term failing row must NOT leak into Annual term
                {
                  'student_profile_id': 'stu-ssc-1',
                  'student_id': '26-SSC-001',
                  'semester_name': 'Class 9',
                  'exam_term_id': 'term-hy',
                  'course_code': 'SSC-107',
                  'course_title': 'English',
                  'credit': 0.0,
                  'total': 20.0,
                  'gpa': 0.0,
                  'letter_grade': 'F',
                  'is_submitted': true,
                },
                // Null is_submitted draft in Annual term must be ignored
                {
                  'student_profile_id': 'stu-ssc-1',
                  'student_id': '26-SSC-001',
                  'semester_name': 'Class 9',
                  'exam_term_id': 'term-ann',
                  'course_code': 'SSC-109',
                  'course_title': 'Math',
                  'credit': 0.0,
                  'total': 10.0,
                  'gpa': 0.0,
                  'letter_grade': 'F',
                },
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Evaluation Exam Term'), findsOneWidget);
        expect(find.text('Rafiq Islam'), findsOneWidget);
        expect(find.textContaining('GPA 4.00'), findsOneWidget);
      },
    );
  });
}
