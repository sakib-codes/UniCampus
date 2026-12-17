import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_id_cards_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_programs_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_results_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_settings_screen.dart';
import 'package:unicampus_mobile/src/features/guardian/screens/guardian_portal_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/exam_admit_card_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/id_card_request_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/progress_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_advising_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/attendance_hub_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_advising_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_notices_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_routine_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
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

  group('Tier 3: Cross-Feature Pairwise E2E Journeys', () {
    testWidgets(
      'T3-01 (F9 <-> F10): dept_admin scope locks AdminResults/Settings/Programs and ID card status matches AdminIdCardsScreen',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsDeptAdmin(
          departmentId: 'dept-cse-uuid',
          departmentCode: 'CSE',
        );

        await pumpApp(tester, initialRoute: '/portal');
        expect(find.text('Campus Admin Console'), findsOneWidget);

        await pumpScreen(tester, const AdminSettingsScreen());
        expect(find.text('Institutional Authority Required'), findsOneWidget);

        await pumpScreen(tester, const AdminProgramsScreen());
        expect(find.text('Institutional Authority Required'), findsOneWidget);

        await pumpScreen(
          tester,
          const AdminResultsScreen(
            initialDepartmentsOverride: [
              {'id': 'dept-cse-uuid', 'code': 'CSE', 'name': 'CSE'},
              {'id': 'dept-eee-uuid', 'code': 'EEE', 'name': 'EEE'},
            ],
            initialExamTermsOverride: [],
            initialStudentsOverride: [],
          ),
        );
        expect(find.text('Department (Locked to Scope)'), findsOneWidget);

        final student = loginAsStudent();
        await pumpScreen(
          tester,
          IdCardRequestScreen(
            userOverride: student,
            initialRequestsOverride: const [],
          ),
        );
        await scrollAndTap(
          tester,
          find.text('Issue Physical ID Card (Free)'),
        );
        expect(find.text('QUEUED FOR PRINT'), findsOneWidget);
        expect(
          IdCardRequestItem.allowedStatuses,
          contains('queued_for_print'),
        );

        loginAsSuperAdmin();
        await pumpScreen(
          tester,
          const AdminIdCardsScreen(initialRequestsOverride: []),
        );
        expect(find.text('Queued'), findsOneWidget);
        expect(find.text('Rejected'), findsNothing);
      },
    );

    testWidgets(
      'T3-02 (F10 <-> F13): Program grading_scale drives consistent GPA-5 vs CGPA-4 UI across Admin, Gradebook, and Progress',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final clipboard = installClipboardCapture();

        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminProgramsScreen());
        expect(find.text('School & College (Play – HSC)'), findsOneWidget);
        expect(find.text('University (BSc + MSc)'), findsOneWidget);
        await scrollAndTap(tester, find.text('School & College (Play – HSC)'));
        expect(find.text('Apply Preset'), findsOneWidget);

        final hscProg = builtInAcademicPrograms.firstWhere(
          (p) => p.slug == 'hsc',
        );
        final ugProg = builtInAcademicPrograms.firstWhere(
          (p) => p.slug == 'undergraduate',
        );
        expect(resolveEffectiveGradingScale(hscProg), 'gpa_5');
        expect(resolveEffectiveGradingScale(ugProg), 'cgpa_4');

        // Faculty Gradebook Studio UI in gpa_5 & cgpa_4 modes
        loginAsTeacher();
        await pumpScreen(tester, const GradebookScreen(initialScale: 'gpa_5'));
        await scrollAndTap(
          tester,
          find.text('Publish Grades to Student Portal'),
        );
        expect(find.text('Grades published officially'), findsOneWidget);
        await clearSnackBars(tester);

        await tester.tap(find.byTooltip('Export CSV'));
        await tester.pumpAndSettle();
        expect(clipboard.copiedText, isNotNull);
        await dismissModalSheet(tester);

        final gbBd = GradebookScreen.calculateGradeSummary(
          scale: 'gpa_5',
          ctMarks: 15,
          mcqMarks: 20,
          cqMarks: 35,
          practicalMarks: 8,
        );
        final gbUgc = GradebookScreen.calculateGradeSummary(
          scale: 'cgpa_4',
          attendance: 8,
          quiz: 14,
          midterm: 22,
          lab: 8,
          finalExam: 26,
        );
        expect(gbBd.gpa, 4.00);
        expect(gbUgc.gpa, 3.75);

        // Student ProgressScreen & GPA Simulator UI
        loginAsStudent(cgpa: 3.75);
        await pumpScreen(tester, const ProgressScreen());
        await scrollAndTap(tester, find.text('Simulate Next Semester GPA'));
        expect(find.text('GPA Target Simulator'), findsOneWidget);
        await scrollAndTap(tester, find.text('Done'));
      },
    );

    testWidgets(
      'T3-03 (F11 <-> F13/F14): Dark Mode toggle & weekly_holidays propagate across Shell and Routine screens',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent();
        await pumpApp(tester, initialRoute: '/portal');

        final avatar = find.descendant(
          of: find.byType(TopAppBar),
          matching: find.byType(UcAvatar),
        );
        await tester.tap(avatar);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dark Mode'));
        await tester.pumpAndSettle();
        expect(AppTheme.currentThemeMode, ThemeMode.dark);
        await dismissModalSheet(tester);

        final defaults = AdminSystemSettingsData.defaults();
        expect(
          BdCalendar.getActiveWorkingDayIndices(defaults.weeklyHolidays),
          const [0, 1, 2, 3, 4],
        );

        await pumpScreen(tester, const RoutineScreen());
        expect(find.text('Thursday Schedule'), findsOneWidget);
        await tester.tap(find.text('Sun'));
        await tester.pumpAndSettle();
        expect(find.text('Sunday Schedule'), findsOneWidget);

        loginAsTeacher();
        await pumpScreen(tester, const TeacherRoutineScreen());
        expect(find.text('Faculty Master Routine'), findsOneWidget);
        await tapChipInBar(tester, 'Sun');
        expect(find.text('No teaching slots for this day filter.'), findsOneWidget);
      },
    );

    testWidgets(
      'T3-04 (F12 <-> F13): Student Advising -> Faculty Queue -> Admit Card clearance UI coupling',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final student = loginAsStudent(cgpa: 3.84);

        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: student,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('HONOR CAP: 24.0 CR'), findsOneWidget);
        expect(find.text('0.0 / 24.0 Cr Selected'), findsOneWidget);
        await tester.tap(find.text('Review & Submit'));
        await tester.pumpAndSettle();
        expect(find.text('Review Advising Slip'), findsOneWidget);
        await dismissModalSheet(tester);
        await tester.tap(find.text('Save Draft'));
        await tester.pumpAndSettle();
        expect(find.text('Advising draft saved.'), findsOneWidget);

        final teacher = loginAsTeacher();
        await pumpScreen(
          tester,
          TeacherAdvisingScreen(
            userOverride: teacher,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('Pending Advisor Review'), findsOneWidget);
        expect(find.text('Total Advisee Plans'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextField, 'Search student name, ID, or course...'),
          'Nadia',
        );
        await tester.pumpAndSettle();
        await tapChipInBar(tester, 'Pending');
        await scrollAndTap(tester, find.text('Show All'));

        // Student ProgressScreen Live fallback UI reflects CGPA & GPA Simulator
        loginAsStudent(cgpa: 3.84);
        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const ProgressScreen());
        expect(find.text('3.84'), findsOneWidget);
        await scrollAndTap(tester, find.text('Simulate Next Semester GPA'));
        expect(find.text('GPA Target Simulator'), findsOneWidget);
        expect(find.text('Current: 3.84'), findsOneWidget);
        await scrollAndTap(tester, find.text('Done'));
        SupabaseService.instance.setLiveModeForTesting(null);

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
        expect(resolved.map((e) => e['credits']), const [3.0, 1.5]);

        // Derive ExamAdmitCardScreen clearance from ExamAdmitCardScreen.evaluateEligibility
        final draftEligibility = ExamAdmitCardScreen.evaluateEligibility(
          attendanceRows: const [],
          approvedOrLatestSub: const {'status': 'draft'},
          effectiveAdvisingMode: 'hybrid',
          minAttendanceOverride: 95.0,
        );
        expect(draftEligibility.registrationConfirmed, isFalse);

        await pumpScreen(
          tester,
          ExamAdmitCardScreen(
            userOverride: student,
            totalDueOverride: 0.0,
            minAttendanceOverride: 95.0,
            registrationConfirmedOverride: draftEligibility.registrationConfirmed,
          ),
        );
        expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
        expect(find.text('Advising approval pending'), findsOneWidget);

        final approvedEligibility = ExamAdmitCardScreen.evaluateEligibility(
          attendanceRows: const [],
          approvedOrLatestSub: const {'status': 'approved'},
          effectiveAdvisingMode: 'hybrid',
          minAttendanceOverride: 95.0,
        );
        expect(approvedEligibility.registrationConfirmed, isTrue);

        await pumpScreen(
          tester,
          ExamAdmitCardScreen(
            userOverride: student,
            totalDueOverride: 0.0,
            minAttendanceOverride: 95.0,
            registrationConfirmedOverride:
                approvedEligibility.registrationConfirmed,
          ),
        );
        expect(find.text('CLEARED FOR EXAMS'), findsOneWidget);
        expect(
          find.text('Semester courses verified for examination'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'T3-05 (F14 <-> Guardian): AttendanceHub roll-call UI links to GuardianLookupResult PII-free alerts & ack API',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsTeacher();

        await pumpScreen(tester, const AttendanceHubScreen());
        await tester.tap(find.text('Manual Roll-Call'));
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('Finalize & Save Roll-Call'));
        expect(find.text('Attendance session saved to cloud'), findsOneWidget);

        final attRow = AttendanceHubScreen.buildAttendanceRecordRow(
          sessionId: 'CSE-3101::Section A::2026-12-13',
          courseCode: 'CSE-3101',
          courseTitle: 'Algorithms',
          section: 'Section A',
          studentRow: const {
            'id': '11111111-1111-4111-8111-111111111101',
            'studentId': '26-CSE-0011',
            'name': 'Nadia Rahman',
          },
          status: 'absent',
        );
        expect(attRow['status'], 'absent');

        final svc = SupabaseService.instance;
        svc.setLiveModeForTesting(true);
        var ackCalled = false;
        svc.testHttpPostOverride = (path, body) async {
          if (path == '/api/guardian/lookup') {
            return {
              'children': [
                {
                  'id': '11111111-1111-4111-8111-111111111101',
                  'full_name': 'Nadia Rahman',
                  'student_id': '26-CSE-0011',
                  'department_name': 'Computer Science & Engineering',
                  'semester_name': '3rd Semester',
                },
              ],
              'absentAlerts': [
                {
                  'id': '11111111-1111-4111-8111-111111111901',
                  'student_profile_id': '11111111-1111-4111-8111-111111111101',
                  'student_name': 'Nadia Rahman',
                  'course_code': 'CSE-3101',
                  'date_str': '2026-12-13',
                  'guardian_phone': '01700000000',
                  'acknowledged_at': null,
                },
              ],
              'gradesByChild': {
                '11111111-1111-4111-8111-111111111101': [
                  {
                    'course_code': 'CSE-3101',
                    'gpa': 4.0,
                    'letter_grade': 'A+',
                    'is_submitted': true,
                    'exam_terms': {'is_published': true},
                  },
                  {
                    'course_code': 'CSE-3103',
                    'gpa': 2.0,
                    'letter_grade': 'D',
                    'is_submitted': true,
                    'exam_terms': {'is_published': false},
                  },
                ],
              },
            };
          }
          if (path == '/api/guardian/ack-alert') {
            ackCalled = true;
            return {'ok': true};
          }
          return {};
        };

        final parsed = GuardianLookupResult.fromJson(
          await svc.testHttpPostOverride!(
            '/api/guardian/lookup',
            {'phone': '01711000001'},
          ),
        );
        expect(parsed.absentAlerts.first.guardianPhone, isNull);
        expect(
          parsed.gradesByChild['11111111-1111-4111-8111-111111111101']!.length,
          1,
        );

        await pumpScreen(tester, const GuardianPortalScreen());
        await tester.enterText(
          find.widgetWithText(TextField, 'Guardian Mobile Number'),
          '01711000001',
        );
        await scrollAndTap(tester, find.text('Look Up Student Records'));
        expect(find.text('Nadia Rahman'), findsWidgets);
        expect(find.text('Acknowledge'), findsOneWidget);

        await scrollAndTap(tester, find.text('Acknowledge'));
        expect(ackCalled, isTrue);
      },
    );

    testWidgets(
      'T3-06 (F10/F11 <-> F13/F14): AdminSettings weeklyHolidays + AdminResults term publish + TeacherNotices broadcast',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsSuperAdmin();

        // 1. AdminSettingsScreen configures weekly holidays & saves
        await pumpScreen(tester, const AdminSettingsScreen());
        await tester.tap(find.text('Schedule & System'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilterChip, 'Thu'));
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('Save System Settings'));
        expect(
          find.text('System settings saved (Demo Mode).'),
          findsOneWidget,
        );

        // 2. AdminResultsScreen publishes an exam term
        final student = loginAsStudent(
          departmentId: 'dept-cse-1',
          departmentCode: 'CSE',
          semesterName: '3rd Semester',
        );
        loginAsSuperAdmin();
        await pumpScreen(
          tester,
          AdminResultsScreen(
            initialDepartmentsOverride: const [
              {
                'id': 'dept-cse-1',
                'code': 'CSE',
                'name': 'Computer Science',
                'grading_scale': 'cgpa_4',
                'term_labels': ['3rd Semester'],
              },
            ],
            initialExamTermsOverride: const [],
            initialStudentsOverride: [student],
          ),
        );
        await tester.tap(find.text('+ Exam Term'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Exam Term Name'),
          'Annual 2026',
        );
        await scrollAndTap(tester, find.text('Save Exam Term'));
        await tester.tap(find.text('Publish'));
        await tester.pumpAndSettle();
        expect(find.text('Set Draft'), findsOneWidget);

        // 3. TeacherNoticesScreen publishes & deletes a circular
        loginAsTeacher();
        await pumpScreen(tester, const TeacherNoticesScreen());
        await tester.enterText(
          find.widgetWithText(TextField, 'Notice Title'),
          'Term Result Published',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Notice Body'),
          'Check Progress screen for official grades.',
        );
        await scrollAndTap(tester, find.text('Broadcast to Enrolled Students'));
        expect(find.text('Term Result Published'), findsOneWidget);
        await clearSnackBars(tester);
        await scrollAndTap(tester, find.byTooltip('Delete Notice'));
        expect(find.text('Term Result Published'), findsNothing);
      },
    );
  });
}
