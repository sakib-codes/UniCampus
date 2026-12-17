import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/schema_normalizer.dart';
import 'package:unicampus_mobile/src/core/models/system_config.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/features/student/screens/exam_admit_card_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/progress_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_payments_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';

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

  group('Tier 1: Feature 13 — Gradebook, Progress, Routine & Admit Card', () {
    testWidgets(
      'T1-F13-01: GradebookScreen computes cgpa_4 & gpa_5 marks, publishes grades, and exports CSV to clipboard',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final clipboard = installClipboardCapture();
        loginAsTeacher();

        final primaryLimits = GradebookScreen.resolveBdComponentLimits(
          programSlug: 'primary',
          tierCategory: 'primary',
        );
        expect(primaryLimits.ctMax, 20);
        expect(primaryLimits.cqMax, 80);
        expect(primaryLimits.enforceSeparatePass, isFalse);

        final labLimits = GradebookScreen.resolveBdComponentLimits(
          subjectType: 'Lab',
          subjectTitle: 'Physics Lab',
        );
        expect(labLimits.practicalMax, 10);
        expect(labLimits.enforceSeparatePass, isTrue);

        final ugc = GradebookScreen.calculateGradeSummary(
          scale: 'cgpa_4',
          attendance: 9,
          quiz: 14,
          midterm: 22,
          lab: 8,
          finalExam: 26,
        );
        expect(ugc.total, 79.0);
        expect(ugc.gpa, 3.75);
        expect(ugc.letter, 'A');

        final bd = GradebookScreen.calculateGradeSummary(
          scale: 'gpa_5',
          ctMarks: 15,
          mcqMarks: 22,
          cqMarks: 40,
          practicalMarks: 8,
        );
        expect(bd.total, 85.0);
        expect(bd.gpa, 5.00);
        expect(bd.letter, 'A+');

        final csv = GradebookScreen.buildGradebookCsv(
          const [
            {
              'student_id': '26-CSE-0011',
              'student_name': 'Nadia Rahman',
              'semester_name': '3rd Semester',
              'total': 85,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': true,
            },
          ],
          'CSE-3101',
        );
        expect(csv, contains('Student ID,Student Name,Course'));
        expect(csv, contains('"26-CSE-0011","Nadia Rahman","CSE-3101"'));

        // Drive GradebookScreen UI in gpa_5 scale mode with initialExamTermId
        await pumpScreen(
          tester,
          const GradebookScreen(
            initialScale: 'gpa_5',
            initialExamTermId: 'term-annual-2026',
          ),
        );
        expect(find.text('Faculty Gradebook Studio'), findsOneWidget);
        expect(find.text('No Courses Configured'), findsOneWidget);
        expect(
          find.text('Class Average: 0.0% • Median: 0% • Highest: 0%'),
          findsOneWidget,
        );
        expect(find.text('0 std'), findsNWidgets(4));

        await scrollAndTap(
          tester,
          find.text('Publish Grades to Student Portal'),
        );
        expect(find.text('Grades published officially'), findsOneWidget);
        await clearSnackBars(tester);

        await tester.tap(find.byTooltip('Export CSV'));
        await tester.pumpAndSettle();
        expect(
          clipboard.copiedText,
          contains('Student ID,Student Name,Course,Semester,Total,GPA,Grade,Status'),
        );
        expect(find.textContaining('Gradebook CSV Export'), findsOneWidget);
        await scrollAndTap(tester, find.text('Copy CSV Again'));
        expect(find.textContaining('Gradebook CSV Export'), findsNothing);

        // Drive GradebookScreen UI in cgpa_4 scale mode
        await pumpScreen(
          tester,
          const GradebookScreen(
            initialScale: 'cgpa_4',
            initialExamTermId: 'term-fall-2026',
          ),
        );
        expect(find.text('Faculty Gradebook Studio'), findsOneWidget);
        await scrollAndTap(
          tester,
          find.text('Publish Grades to Student Portal'),
        );
        expect(find.text('Grades published officially'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F13-02: ProgressScreen opens GPA Target Simulator UI and preserves 1.5 Cr labs & gpa_5/cgpa_4 summaries',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent(cgpa: 3.84);

        final resolved = ProgressScreen.resolveLiveSimulatedCourses(
          submissions: const [
            {
              'semester_name': '4th Semester',
              'status': 'approved',
              'selected_courses': [
                {'course_code': 'CSE-3101', 'title': 'Algorithms'},
                {'course_code': 'CSE-3102', 'title': 'Algorithms Lab'},
              ],
            },
          ],
          subjects: const [
            {'code': 'CSE-3101', 'title': 'Algorithms', 'credit': 3.0},
            {'code': 'CSE-3102', 'title': 'Algorithms Lab', 'credit': 1.5},
          ],
        );
        expect(resolved.length, 2);
        expect(resolved[1]['credits'], 1.5);

        final summary = ProgressScreen.computeProgressSummary(
          gradingScale: 'cgpa_4',
          rows: const [
            {
              'course_code': 'CSE-1101',
              'course_title': 'Structured Programming',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'CSE-1102',
              'course_title': 'Programming Lab',
              'semester_name': '1st Semester',
              'credits': 1.5,
              'gpa': 3.5,
              'letter_grade': 'A-',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'CSE-1103',
              'course_title': 'Discrete Math',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'CSE-1105',
              'course_title': 'Digital Logic',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 3.75,
              'letter_grade': 'A',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'CSE-1106',
              'course_title': 'Digital Logic Lab',
              'semester_name': '1st Semester',
              'credits': 1.5,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'MAT-1101',
              'course_title': 'Calculus I',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 3.5,
              'letter_grade': 'A-',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
          ],
          examTerms: const [
            {'id': 'term-pub', 'is_published': true},
          ],
        );
        expect(summary.completedCredits, 15.0);
        expect(summary.cgpa, greaterThan(3.75));

        // Live-mode fallback renders student CGPA & HONORS STANDING in ProgressScreen UI
        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const ProgressScreen());
        expect(find.text('Academic Progress & Degree Audit'), findsOneWidget);
        expect(find.text('3.84'), findsOneWidget);
        expect(find.text('/ 4.00'), findsOneWidget);
        expect(find.text('HONORS STANDING'), findsOneWidget);
        expect(find.text('Peak: 3.84'), findsOneWidget);
        expect(find.text('Simulate Next Semester GPA'), findsOneWidget);

        await scrollAndTap(tester, find.text('Simulate Next Semester GPA'));
        expect(find.text('GPA Target Simulator'), findsOneWidget);
        expect(find.text('Projected SGPA'), findsOneWidget);
        expect(find.text('Projected CGPA'), findsOneWidget);
        expect(find.text('Current: 3.84'), findsOneWidget);
        await scrollAndTap(tester, find.text('Done'));
        expect(find.text('Academic Progress & Degree Audit'), findsOneWidget);

        // Demo mode renders empty transcript cleanly
        SupabaseService.instance.setLiveModeForTesting(null);
        await pumpScreen(tester, const ProgressScreen());
        expect(find.text('NO GRADES'), findsOneWidget);
        expect(find.text('0.0 Cr Completed'), findsOneWidget);
        expect(
          find.text('No published semester grades recorded yet.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'T1-F13-03: RoutineScreen switches Classes/Peer Circles and publishes a Study Circle',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent(name: 'Nadia Rahman');
        await pumpScreen(tester, const RoutineScreen());

        expect(find.text('Thursday Schedule'), findsOneWidget);
        await tester.tap(find.text('Peer Circles'));
        await tester.pumpAndSettle();

        expect(find.text('Organize a Study Session'), findsOneWidget);
        await tester.tap(find.text('Propose Slot'));
        await tester.pumpAndSettle();
        expect(find.text('Propose Peer Study Circle'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Enter course code'),
          'CSE-3101',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'e.g. Exam Prep or Lab Exercise'),
          'Dynamic Programming Prep',
        );
        await scrollAndTap(tester, find.text('Publish Study Circle'));

        expect(find.textContaining('Dynamic Programming Prep'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F13-04: ExamAdmitCardScreen displays CLEARED FOR EXAMS, copies summary, and navigates Pay Dues when blocked',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final clipboard = installClipboardCapture();
        final student = loginAsStudent(name: 'Nadia Rahman');

        await pumpScreen(
          tester,
          ExamAdmitCardScreen(
            userOverride: student,
            totalDueOverride: 0.0,
            minAttendanceOverride: 92.0,
            registrationConfirmedOverride: true,
          ),
        );
        expect(find.text('CLEARED FOR EXAMS'), findsOneWidget);
        await scrollAndTap(tester, find.text('Copy Pass Summary'));
        expect(clipboard.copiedText, contains('CLEARED'));

        await pumpScreen(
          tester,
          ExamAdmitCardScreen(
            userOverride: student,
            totalDueOverride: 15000.0,
            minAttendanceOverride: 92.0,
            registrationConfirmedOverride: true,
          ),
        );
        expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
        await scrollAndTap(tester, find.text('Pay Dues'));
        expect(find.byType(StudentPaymentsScreen), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F13-05: RoutineScreen submits Section Swap request, displays PENDING row, and cancels it',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent();
        await pumpScreen(tester, const RoutineScreen());

        await scrollAndTap(tester, find.text('Request Swap'));
        expect(find.text('Request Section Swap'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Course Code'),
          'CSE-3105',
        );
        await scrollAndTap(tester, find.text('Submit Swap Request'));

        expect(find.text('PENDING'), findsOneWidget);
        expect(find.byTooltip('Cancel Request'), findsOneWidget);

        await clearSnackBars(tester);
        await scrollAndTap(tester, find.byTooltip('Cancel Request'));
        expect(find.text('PENDING'), findsNothing);
      },
    );
  });

  group('Tier 2: Feature 13 — Gradebook, Progress, Routine & Admit Card Edge Cases', () {
    testWidgets(
      'T2-F13-01: ExamAdmitCardScreen strictly blocks 74.5% attendance, unapproved advising, and defaults unapproved in Demo Mode',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final student = loginAsStudent();

        // Explicit 74.5% attendance & unapproved advising block
        await pumpScreen(
          tester,
          ExamAdmitCardScreen(
            userOverride: student,
            totalDueOverride: 0.0,
            minAttendanceOverride: 74.5,
            registrationConfirmedOverride: false,
          ),
        );
        expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
        expect(
          find.text('One or more courses below 75% attendance'),
          findsOneWidget,
        );
        expect(find.text('Advising approval pending'), findsOneWidget);

        // Real defaults without overrides must remain blocked when registration isn't confirmed
        await pumpScreen(
          tester,
          ExamAdmitCardScreen(userOverride: student),
        );
        expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
        expect(find.text('Advising approval pending'), findsOneWidget);
      },
    );

    testWidgets(
      'T2-F13-02: ProgressScreen GPA Simulator empty state & computeProgressSummary unpublished/draft term isolation',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent(cgpa: 0.0);
        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const ProgressScreen());

        expect(find.text('NO GRADES'), findsOneWidget);
        expect(
          find.text('No published semester grades recorded yet.'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('GPA Simulator'));
        await tester.pumpAndSettle();
        expect(find.text('GPA Target Simulator'), findsOneWidget);
        expect(
          find.text('No enrolled or advised courses found for this semester yet.'),
          findsOneWidget,
        );
        expect(find.text('0.00'), findsNWidgets(2));
        await scrollAndTap(tester, find.text('Done'));

        final summary = ProgressScreen.computeProgressSummary(
          gradingScale: 'cgpa_4',
          examTerms: const [
            {'id': 'term-pub', 'is_published': true},
            {'id': 'term-unpub', 'is_published': false},
          ],
          rows: const [
            {
              'course_code': 'CSE-1101',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 3.5,
              'letter_grade': 'A-',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'CSE-1102',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': true,
              'exam_term_id': 'term-unpub',
            },
            {
              'course_code': 'CSE-1103',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': false,
              'exam_term_id': 'term-pub',
            },
          ],
        );

        expect(summary.completedCredits, 3.0);
        expect(summary.cgpa, 3.5);
      },
    );

    testWidgets(
      'T2-F13-03: GradebookScreen Live empty-publish guard, NaN/Infinity/>100 clamping, and department directory filtering',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsTeacher();
        SupabaseService.instance.setLiveModeForTesting(true);

        await pumpScreen(tester, const GradebookScreen());
        await scrollAndTap(
          tester,
          find.text('Publish Grades to Student Portal'),
        );
        expect(
          find.text('No course or student rows available to publish.'),
          findsOneWidget,
        );

        final clamped = GradebookScreen.calculateGradeSummary(
          scale: 'cgpa_4',
          attendance: double.nan,
          quiz: double.infinity,
          midterm: 80,
          finalExam: 70,
        );
        expect(clamped.total, 100.0);
        expect(clamped.gpa, 4.0);
        expect(clamped.letter, 'A+');

        const cseDeptId = '11111111-1111-4111-8111-111111111101';
        const eeeDeptId = '22222222-2222-4222-8222-222222222202';
        final directory = [
          UserProfile.studentDefault.copyWith(
            id: 's1',
            name: 'CSE Student',
            role: UserRole.student,
            departmentId: cseDeptId,
          ),
          UserProfile.studentDefault.copyWith(
            id: 's2',
            name: 'EEE Student',
            role: UserRole.student,
            departmentId: eeeDeptId,
          ),
          UserProfile.teacherDefault.copyWith(
            id: 't1',
            name: 'CSE Teacher',
            role: UserRole.teacher,
            departmentId: cseDeptId,
          ),
        ];

        final filtered = GradebookScreen.filterDirectoryStudentsForGradebook(
          directory,
          cseDeptId,
        );
        expect(filtered.length, 1);
        expect(filtered.first.name, 'CSE Student');
      },
    );

    testWidgets(
      'T2-F13-04: RoutineScreen fast-pop (50ms) sheet dismissal and 320x568 Peer Circles have zero timers/overflow',
      (tester) async {
        setViewport(tester, kCompactSmallSize);
        loginAsStudent();
        await pumpScreen(tester, const RoutineScreen());

        await scrollAndTap(tester, find.text('Request Swap'));
        await tester.pump(const Duration(milliseconds: 50));
        await dismissModalSheet(tester);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Peer Circles'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'T2-F13-05: Zero-credit NCTB subjects avoid 0->3 coercion and RoutineScreen respects weekly_holidays & Friday slot exclusion',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        expect(SchemaNormalizer.credit({'credit': 0}), 0.0);
        final summary = ProgressScreen.computeProgressSummary(
          gradingScale: 'gpa_5',
          rows: const [
            {
              'course_code': 'PRI-101',
              'course_title': 'Amar Bangla Boi',
              'semester_name': 'Class 3',
              'credit': 0,
              'total_marks': 86,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_submitted': true,
            },
          ],
        );
        expect(summary.completedCredits, 0.0);
        expect(summary.history.first.credits, 0.0);
        expect(summary.cgpa, 5.0);

        SupabaseService.instance.updateLocalSystemSettings(
          const AdminSystemSettingsData(weeklyHolidays: ['Fri']),
        );
        loginAsStudent();
        await pumpScreen(tester, const RoutineScreen());
        for (final day in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Sat']) {
          expect(find.text(day), findsOneWidget);
        }
        expect(find.text('Fri'), findsNothing);

        await tester.tap(find.text('Sun'));
        await tester.pumpAndSettle();
        expect(find.text('Sunday Schedule'), findsOneWidget);

        await tester.tap(find.text('Sat'));
        await tester.pumpAndSettle();
        expect(find.text('Saturday Schedule'), findsOneWidget);

        await tester.tap(find.text('Peer Circles'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Propose Slot'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        expect(find.textContaining('Friday'), findsNothing);
        expect(find.textContaining('Saturday'), findsWidgets);
      },
    );
  });
}
