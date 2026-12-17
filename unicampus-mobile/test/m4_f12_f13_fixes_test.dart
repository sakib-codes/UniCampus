import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/dashboard/screens/student_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/exam_admit_card_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/progress_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_advising_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_advising_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_profile_screen.dart';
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
    AuthController.instance.login(UserRole.student);
  });

  Widget wrapScreen(Widget child) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: child,
    );
  }

  group('F12 — Advising & Faculty Profile Schema Fixes', () {
    test(
      'TeacherAdvisingScreen.buildOfferingsFromSupabase normalizes subject_code, day_of_week, 0.0 credit, category & live seat counts',
      () {
        final subjects = [
          {
            'code': 'BAN-101',
            'title': 'Bangla 1st Paper',
            'credit': 0,
            'type': 'Theory',
            'credit_mode': 'closed',
          },
          {
            'code': 'CSE-3101',
            'title': 'Algorithms',
            'credit': 3.0,
            'type': 'Theory',
            'credit_mode': 'open',
            'prerequisites': ['CSE-2101'],
          },
        ];
        final routines = [
          {
            'subject_code': 'BAN-101',
            'subject_title': 'Bangla 1st Paper',
            'day_of_week': 0,
            'section': 'Section A',
            'start_time': '09:00 AM',
            'end_time': '10:30 AM',
            'teacher_name': 'Dr. Karim',
            'room': 'Room 201',
            'capacity': 40,
          },
          {
            'subject_code': 'CSE-3101',
            'day_of_week': 4,
            'section': 'Section B',
            'start_time': '11:00 AM',
            'end_time': '12:30 PM',
            'teacher_name': 'Prof. Rahman',
            'room': 'Room 402',
            'capacity': 45,
          },
        ];
        final submissions = [
          const AdvisingSubmission(
            id: 'sub-1',
            studentId: '26-001',
            studentName: 'S1',
            departmentCode: 'CSE',
            semesterName: 'Sem 3',
            cgpa: 3.5,
            maxCredits: 21,
            status: 'approved',
            items: [
              SelectedRegistrationItem(
                courseCode: 'CSE-3101',
                sectionId: 'cse-3101-sec-b',
                addedAt: '',
              ),
            ],
          ),
          const AdvisingSubmission(
            id: 'sub-2',
            studentId: '26-002',
            studentName: 'S2',
            departmentCode: 'CSE',
            semesterName: 'Sem 3',
            cgpa: 3.4,
            maxCredits: 21,
            status: 'submitted',
            items: [
              SelectedRegistrationItem(
                courseCode: 'CSE-3101',
                sectionId: 'cse-3101-sec-b',
                addedAt: '',
              ),
            ],
          ),
        ];

        final offerings = TeacherAdvisingScreen.buildOfferingsFromSupabase(
          subjects,
          routines,
          submissions: submissions,
          departmentName: 'CSE',
        );

        expect(offerings.length, 2);
        expect(offerings[0].code, 'BAN-101');
        expect(offerings[0].credits, 0.0);
        expect(offerings[0].category, 'Core Requirement');
        expect(offerings[0].sections.first.days, ['Sunday']);

        expect(offerings[1].code, 'CSE-3101');
        expect(offerings[1].credits, 3.0);
        expect(offerings[1].category, 'Open Elective');
        expect(offerings[1].sections.first.days, ['Thursday']);
        expect(offerings[1].sections.first.enrolledSeats, 2);
      },
    );

    test(
      'TeacherProfileScreen.buildCoursesTaught normalizes subject_code, subject_title, 0.0 credit & BdCalendar shortDayName',
      () {
        final courses = TeacherProfileScreen.buildCoursesTaught(
          subjects: const [
            {
              'code': 'PHY-101',
              'title': 'Physics I',
              'credit': 0,
            },
          ],
          routineRows: const [
            {
              'subject_code': 'PHY 101',
              'subject_title': 'Physics I (SSC)',
              'day_of_week': 0,
              'section': 'Section A',
              'room': 'Room 101',
              'start_time': '09:00 AM',
              'end_time': '10:00 AM',
            },
          ],
        );

        expect(courses.length, 1);
        expect(courses.first['credits'], 0.0);
        expect(courses.first['title'], 'Physics I (SSC)');
        expect(courses.first['schedule'], 'Sun • 09:00 AM - 10:00 AM');
      },
    );

    test(
      'StudentAdvisingScreen.computeLiveCgpa excludes unpublished terms, preserves 0.0 credit & supports gpa_5 + optional bonus',
      () {
        final gpa = StudentAdvisingScreen.computeLiveCgpa(
          const [
            {
              'course_code': 'BAN-101',
              'credit': 0,
              'gpa': 4.0,
              'letter_grade': 'A',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'ENG-101',
              'credit': 0,
              'gpa': 4.0,
              'letter_grade': 'A',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'BIO-101',
              'credit': 0,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_optional_subject': true,
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'MAT-101',
              'credit': 0,
              'gpa': 0.0,
              'letter_grade': 'F',
              'is_submitted': true,
              'exam_term_id': 'term-unpub',
            },
          ],
          0.0,
          gradingScale: 'gpa_5',
          examTerms: const [
            {'id': 'term-pub', 'is_published': true},
            {'id': 'term-unpub', 'is_published': false},
          ],
        );
        // (4.0 + 4.0 + (5.0 - 2.0)) / 2 = 5.5 -> capped at 5.00
        expect(gpa, 5.0);
        expect(GradingEngine.getHonorThresholdForScale('gpa_5'), 4.50);
      },
    );

    test(
      'StudentAdvisingScreen.computeLiveCgpa groups gpa_5 by term, rejects is_submitted=null, and filters unpublished prereq terms',
      () {
        // BUG-1a: Term 2 compulsory fail must not wipe Term 1 (5.0 -> avg 2.50)
        final multiTermWithFail = StudentAdvisingScreen.computeLiveCgpa(
          const [
            {
              'course_code': 'BAN-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-hy',
              'exam_term_name': 'Half-Yearly 2026',
              'credit': 0,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_submitted': true,
            },
            {
              'course_code': 'BAN-901',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-ann',
              'exam_term_name': 'Annual 2026',
              'credit': 0,
              'gpa': 0.0,
              'letter_grade': 'F',
              'is_submitted': true,
            },
          ],
          0.0,
          gradingScale: 'gpa_5',
          examTerms: const [
            {'id': 'term-hy', 'name': 'Half-Yearly 2026', 'is_published': true},
            {'id': 'term-ann', 'name': 'Annual 2026', 'is_published': true},
          ],
        );
        expect(multiTermWithFail, 2.5);

        // BUG-1a optional bonus preservation across 2 terms (not diluted to 4.5)
        final multiTermOptional = StudentAdvisingScreen.computeLiveCgpa(
          const [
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
          0.0,
          gradingScale: 'gpa_5',
          examTerms: const [
            {'id': 'term-hy', 'name': 'Half-Yearly 2026', 'is_published': true},
            {'id': 'term-ann', 'name': 'Annual 2026', 'is_published': true},
          ],
        );
        expect(multiTermOptional, 5.0);

        // BUG-2a: is_submitted == null must be strictly excluded
        final strictSubmittedCgpa = StudentAdvisingScreen.computeLiveCgpa(
          const [
            {
              'course_code': 'CSE-1101',
              'credits': 3.0,
              'gpa': 3.0,
              'letter_grade': 'B',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'CSE-1102',
              'credits': 3.0,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': null,
              'exam_term_id': 'term-pub',
            },
          ],
          0.0,
          gradingScale: 'cgpa_4',
          examTerms: const [
            {'id': 'term-pub', 'is_published': true},
          ],
        );
        expect(strictSubmittedCgpa, 3.0);

        // Unpublished exam_terms & null is_submitted excluded before prereq check
        const rawGrades = [
          {
            'course_code': 'CSE-1101',
            'gpa': 3.5,
            'letter_grade': 'A-',
            'is_submitted': true,
            'exam_term_id': 'term-unpub',
          },
          {
            'course_code': 'CSE-1102',
            'gpa': 4.0,
            'letter_grade': 'A+',
            'is_submitted': null,
            'exam_term_id': 'term-pub',
          },
        ];
        const terms = [
          {'id': 'term-pub', 'is_published': true},
          {'id': 'term-unpub', 'is_published': false},
        ];
        final studentFiltered = StudentAdvisingScreen.filterPublishedGrades(
          rawGrades,
          examTerms: terms,
        );
        final teacherFiltered =
            TeacherAdvisingScreen.filterPublishedGradesForPrereqs(
          rawGrades,
          examTerms: terms,
        );
        expect(studentFiltered, isEmpty);
        expect(teacherFiltered, isEmpty);
        expect(
          AdvisingEngine.evaluatePrerequisites(
            const ['CSE-1101', 'CSE-1102'],
            teacherFiltered,
          ).prereqMet,
          isFalse,
        );
      },
    );
  });

  group('F13 — Gradebook, Progress, Routine & Admit Card Fixes', () {
    test(
      'GradebookScreen.resolveBdComponentLimits hides Practical on Theory/Primary & calculateGradeSummary enforces separate pass when requested',
      () {
        final primaryLimits = GradebookScreen.resolveBdComponentLimits(
          tierCategory: 'primary',
        );
        expect(primaryLimits.practicalMax, 0);
        expect(primaryLimits.mcqMax, 0);

        final theoryLimits = GradebookScreen.resolveBdComponentLimits(
          subjectType: 'Theory',
          subjectTitle: 'Bangladesh Studies',
        );
        expect(theoryLimits.practicalMax, 0);
        expect(theoryLimits.enforceSeparatePass, isTrue);

        final labLimits = GradebookScreen.resolveBdComponentLimits(
          subjectType: 'Lab',
          subjectTitle: 'Physics Lab',
        );
        expect(labLimits.practicalMax, 10);

        // Failing MCQ separately (9/30 < 10) fails subject when enforceSeparatePass: true
        final failedSeparate = GradebookScreen.calculateGradeSummary(
          scale: 'gpa_5',
          ctMarks: 10,
          mcqMarks: 9,
          cqMarks: 50,
          practicalMarks: 10,
          enforceSeparatePass: true,
        );
        expect(failedSeparate.gpa, 0.0);
        expect(failedSeparate.letter, 'F');
      },
    );

    test(
      'ProgressScreen.computeProgressSummary isolates terms by exam_term_id, preserves 0.0 credits & computes multi-term gpa_5',
      () {
        final summary = ProgressScreen.computeProgressSummary(
          gradingScale: 'gpa_5',
          examTerms: const [
            {'id': 'term-hy', 'name': 'Half-Yearly 2026', 'is_published': true},
            {'id': 'term-ann', 'name': 'Annual 2026', 'is_published': true},
            {'id': 'term-draft', 'name': 'Model Test', 'is_published': false},
          ],
          rows: const [
            {
              'course_code': 'BAN-901',
              'course_title': 'Bangla',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-hy',
              'exam_term_name': 'Half-Yearly 2026',
              'credit': 0,
              'gpa': 4.0,
              'letter_grade': 'A',
              'is_submitted': true,
            },
            {
              'course_code': 'BAN-901',
              'course_title': 'Bangla',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-ann',
              'exam_term_name': 'Annual 2026',
              'credit': 0,
              'gpa': 5.0,
              'letter_grade': 'A+',
              'is_submitted': true,
            },
            {
              'course_code': 'MAT-901',
              'course_title': 'Math',
              'semester_name': 'Class 9',
              'exam_term_id': 'term-draft',
              'exam_term_name': 'Model Test',
              'credit': 0,
              'gpa': 1.0,
              'letter_grade': 'D',
              'is_submitted': true,
            },
          ],
        );

        expect(summary.history.length, 2);
        expect(summary.history[0].semester, 'Class 9 • Half-Yearly 2026');
        expect(summary.history[0].gpa, 4.0);
        expect(summary.history[0].credits, 0.0);
        expect(summary.history[1].semester, 'Class 9 • Annual 2026');
        expect(summary.history[1].gpa, 5.0);
        expect(summary.cgpa, 4.5);

        // BUG-2b: is_submitted == null must be strictly excluded from GPA/CGPA & displayed as IP
        final draftSummary = ProgressScreen.computeProgressSummary(
          gradingScale: 'cgpa_4',
          examTerms: const [
            {'id': 'term-pub', 'is_published': true},
          ],
          rows: const [
            {
              'course_code': 'CSE-1101',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 3.0,
              'letter_grade': 'B',
              'is_submitted': true,
              'exam_term_id': 'term-pub',
            },
            {
              'course_code': 'CSE-1102',
              'semester_name': '1st Semester',
              'credits': 3.0,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'is_submitted': null,
              'exam_term_id': 'term-pub',
            },
          ],
        );
        expect(draftSummary.cgpa, 3.0);
        expect(draftSummary.completedCredits, 3.0);
        expect(draftSummary.activeCredits, 3.0);
        expect(draftSummary.history.first.courses[1].grade, 'IP');
      },
    );

    testWidgets(
      'RoutineScreen computes real slot hours, filters by advised sections & respects weekly_holidays',
      (tester) async {
        final hours = RoutineScreen.computeTotalHours(const [
          RoutineSlot(
            id: 'r1',
            courseCode: 'CSE-101',
            courseTitle: 'Intro',
            teacher: 'Dr. A',
            room: '101',
            day: 'Sunday',
            dayOfWeek: 0,
            startTime: '08:30 AM',
            endTime: '10:00 AM',
            section: 'Section A',
          ),
          RoutineSlot(
            id: 'r2',
            courseCode: 'CSE-102',
            courseTitle: 'Lab',
            teacher: 'Dr. B',
            room: 'Lab 1',
            day: 'Sunday',
            dayOfWeek: 0,
            startTime: '02:00 PM',
            endTime: '03:00 PM',
            section: 'Section A',
          ),
        ]);
        expect(hours, 2.5);

        final filteredSlots = RoutineScreen.filterRoutinesForStudent(
          const [
            {
              'subject_code': 'CSE-101',
              'subject_title': 'Intro',
              'section': 'Section A',
              'day_of_week': 0,
            },
            {
              'subject_code': 'CSE-101',
              'subject_title': 'Intro',
              'section': 'Section B',
              'day_of_week': 1,
            },
          ],
          sectionName: 'Section A',
          advisingSubmissions: const [
            {
              'status': 'approved',
              'selected_courses': [
                {'course_code': 'CSE-101', 'section_id': 'cse-101-sec-a'},
              ],
            },
          ],
        );
        expect(filteredSlots.length, 1);
        expect(filteredSlots.first.section, 'Section A');

        SupabaseService.instance.updateLocalSystemSettings(
          const AdminSystemSettingsData(weeklyHolidays: ['Fri']),
        );
        await tester.pumpWidget(wrapScreen(const RoutineScreen()));
        await tester.pumpAndSettle();
        expect(find.text('Sat'), findsOneWidget);
        expect(find.text('Fri'), findsNothing);
      },
    );

    test(
      'ExamAdmitCardScreen.evaluateEligibility does not auto-100% 0 sessions, counts excused, and enforces open/hybrid advising',
      () {
        final zeroSessionsOpen = ExamAdmitCardScreen.evaluateEligibility(
          attendanceRows: const [],
          approvedOrLatestSub: null,
          effectiveAdvisingMode: 'open',
        );
        expect(zeroSessionsOpen.hasRecordedAttendance, isFalse);
        expect(zeroSessionsOpen.minAttendanceMet, isFalse);
        expect(zeroSessionsOpen.registrationConfirmed, isFalse);

        final excusedAndClosed = ExamAdmitCardScreen.evaluateEligibility(
          attendanceRows: const [
            {'status': 'present'},
            {'status': 'present'},
            {'status': 'excused'},
            {'status': 'absent'},
          ],
          approvedOrLatestSub: null,
          effectiveAdvisingMode: 'closed',
        );
        expect(excusedAndClosed.hasRecordedAttendance, isTrue);
        expect(excusedAndClosed.minAttendanceMet, isTrue);
        expect(excusedAndClosed.registrationConfirmed, isTrue);

        // BUG-3: 0-session course stays null (Pending) on mixed-session schedules
        final perCourseStats = <String, ({int total, int present})>{
          'CSE-3101': (total: 4, present: 4),
        };
        expect(
          ExamAdmitCardScreen.resolveCourseAttendancePct(
            courseCode: 'CSE-3101',
            perCourseStats: perCourseStats,
          ),
          100.0,
        );
        expect(
          ExamAdmitCardScreen.resolveCourseAttendancePct(
            courseCode: 'CSE-3102',
            perCourseStats: perCourseStats,
          ),
          isNull,
        );

        // Reviewer Finding 1: empty _courses with overallAttendanceMet=false must NOT clear
        expect(
          ExamAdmitCardScreen.evaluateFinalAttendanceMet(
            hasRecordedAttendance: true,
            overallAttendanceMet: false,
            courseAttendancePcts: const [],
          ),
          isFalse,
        );
        // Mixed-session: 100% + Pending clears; 60% + 100% blocks
        expect(
          ExamAdmitCardScreen.evaluateFinalAttendanceMet(
            hasRecordedAttendance: true,
            overallAttendanceMet: true,
            courseAttendancePcts: const [100.0, null],
          ),
          isTrue,
        );
        expect(
          ExamAdmitCardScreen.evaluateFinalAttendanceMet(
            hasRecordedAttendance: true,
            overallAttendanceMet: true,
            courseAttendancePcts: const [60.0, 100.0],
          ),
          isFalse,
        );
      },
    );

    testWidgets(
      'ExamAdmitCardScreen without attendance override or records never renders CLEARED FOR EXAMS',
      (tester) async {
        await tester.pumpWidget(
          wrapScreen(
            ExamAdmitCardScreen(
              userOverride: UserProfile.studentDefault,
              totalDueOverride: 0.0,
              registrationConfirmedOverride: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('CLEARED FOR EXAMS'), findsNothing);
        expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
        expect(
          find.text('No attendance sessions recorded yet'),
          findsOneWidget,
        );
      },
    );

    test(
      'EDGE-1, EDGE-2 & EDGE-3: Cross-screen parity across StudentAdvisingScreen, StudentDashboardScreen & ProgressScreen',
      () {
        // EDGE-1: Distinct exam_term_ids sharing the same exam_term_name MUST stay isolated (2.50, not 0.00)
        const edge1Grades = [
          {
            'course_code': 'BAN-901',
            'semester_name': 'Class 9',
            'exam_term_id': 'term-mt-1',
            'exam_term_name': 'Model Test',
            'credit': 0,
            'gpa': 5.0,
            'letter_grade': 'A+',
            'is_submitted': true,
          },
          {
            'course_code': 'BAN-901',
            'semester_name': 'Class 9',
            'exam_term_id': 'term-mt-2',
            'exam_term_name': 'Model Test',
            'credit': 0,
            'gpa': 0.0,
            'letter_grade': 'F',
            'is_submitted': true,
          },
        ];
        const duplicateNamedTerms = [
          {'id': 'term-mt-1', 'name': 'Model Test', 'is_published': true},
          {'id': 'term-mt-2', 'name': 'Model Test', 'is_published': true},
        ];

        for (final terms in [const <Map<String, dynamic>>[], duplicateNamedTerms]) {
          final adv = StudentAdvisingScreen.computeLiveCgpa(
            edge1Grades,
            0.0,
            gradingScale: 'gpa_5',
            examTerms: terms,
          );
          final dash = StudentDashboardScreen.computeLiveDashboardAcademics(
            grades: edge1Grades,
            gradingScale: 'gpa_5',
            examTerms: terms,
          );
          final prog = ProgressScreen.computeProgressSummary(
            rows: edge1Grades,
            gradingScale: 'gpa_5',
            examTerms: terms,
          );
          expect(adv, 2.5);
          expect(dash.cgpa, 2.5);
          expect(prog.cgpa, 2.5);
          expect(prog.history.length, 2);
        }

        // Duplicate term names in examTerms must NOT coalesce a legacy null-ID row into either term
        const edge1WithLegacyNullId = [
          ...edge1Grades,
          {
            'course_code': 'ENG-901',
            'semester_name': 'Class 9',
            'exam_term_id': null,
            'exam_term_name': 'Model Test',
            'credit': 0,
            'gpa': 4.0,
            'letter_grade': 'A',
            'is_submitted': true,
          },
        ];
        expect(
          StudentAdvisingScreen.computeLiveCgpa(
            edge1WithLegacyNullId,
            0.0,
            gradingScale: 'gpa_5',
            examTerms: duplicateNamedTerms,
          ),
          3.0,
        );
        expect(
          StudentDashboardScreen.computeLiveDashboardAcademics(
            grades: edge1WithLegacyNullId,
            gradingScale: 'gpa_5',
            examTerms: duplicateNamedTerms,
          ).cgpa,
          3.0,
        );
        expect(
          ProgressScreen.computeProgressSummary(
            rows: edge1WithLegacyNullId,
            gradingScale: 'gpa_5',
            examTerms: duplicateNamedTerms,
          ).cgpa,
          3.0,
        );

        // EDGE-2a: Mixed exam_term_id / exam_term_name + case-variant semester_name WITH unique examTerms -> coalesces to 1 term (0.00)
        const mixedTermRows = [
          {
            'course_code': 'BAN-901',
            'semester_name': 'Class 9',
            'exam_term_id': 'term-hy',
            'exam_term_name': null,
            'credit': 0,
            'gpa': 5.0,
            'letter_grade': 'A+',
            'is_submitted': true,
          },
          {
            'course_code': 'ENG-901',
            'semester_name': 'class 9',
            'exam_term_id': null,
            'exam_term_name': 'Half-Yearly 2026',
            'credit': 0,
            'gpa': 0.0,
            'letter_grade': 'F',
            'is_submitted': true,
          },
        ];
        const uniqueTerms = [
          {'id': 'term-hy', 'name': 'Half-Yearly 2026', 'is_published': true},
        ];

        final advCoalesced = StudentAdvisingScreen.computeLiveCgpa(
          mixedTermRows,
          0.0,
          gradingScale: 'gpa_5',
          examTerms: uniqueTerms,
        );
        final dashCoalesced =
            StudentDashboardScreen.computeLiveDashboardAcademics(
          grades: mixedTermRows,
          gradingScale: 'gpa_5',
          examTerms: uniqueTerms,
        );
        final progCoalesced = ProgressScreen.computeProgressSummary(
          rows: mixedTermRows,
          gradingScale: 'gpa_5',
          examTerms: uniqueTerms,
        );
        expect(advCoalesced, 0.0);
        expect(dashCoalesced.cgpa, 0.0);
        expect(progCoalesced.cgpa, 0.0);
        expect(progCoalesced.history.length, 1);
        expect(progCoalesced.history.first.semester, 'Class 9 • Half-Yearly 2026');

        // EDGE-2b: Mixed exam_term_id / exam_term_name WITHOUT examTerms -> all 3 split identically (2.50)
        final advSplit = StudentAdvisingScreen.computeLiveCgpa(
          mixedTermRows,
          0.0,
          gradingScale: 'gpa_5',
        );
        final dashSplit = StudentDashboardScreen.computeLiveDashboardAcademics(
          grades: mixedTermRows,
          gradingScale: 'gpa_5',
        );
        final progSplit = ProgressScreen.computeProgressSummary(
          rows: mixedTermRows,
          gradingScale: 'gpa_5',
        );
        expect(advSplit, 2.5);
        expect(dashSplit.cgpa, 2.5);
        expect(progSplit.cgpa, 2.5);
        expect(progSplit.history.length, 2);

        // EDGE-2c: Case-variant semester_name ('Class 9' vs 'class 9') on same exam_term_id merges into 1 term (0.00)
        const caseSemRows = [
          {
            'course_code': 'BAN-901',
            'semester_name': 'Class 9',
            'exam_term_id': 'term-hy',
            'exam_term_name': 'Half-Yearly 2026',
            'credit': 0,
            'gpa': 5.0,
            'letter_grade': 'A+',
            'is_submitted': true,
          },
          {
            'course_code': 'ENG-901',
            'semester_name': 'class 9',
            'exam_term_id': 'term-hy',
            'exam_term_name': 'Half-Yearly 2026',
            'credit': 0,
            'gpa': 0.0,
            'letter_grade': 'F',
            'is_submitted': true,
          },
        ];
        expect(
          StudentAdvisingScreen.computeLiveCgpa(
            caseSemRows,
            0.0,
            gradingScale: 'gpa_5',
          ),
          0.0,
        );
        expect(
          StudentDashboardScreen.computeLiveDashboardAcademics(
            grades: caseSemRows,
            gradingScale: 'gpa_5',
          ).cgpa,
          0.0,
        );
        final progCaseSem = ProgressScreen.computeProgressSummary(
          rows: caseSemRows,
          gradingScale: 'gpa_5',
        );
        expect(progCaseSem.cgpa, 0.0);
        expect(progCaseSem.history.length, 1);
        expect(progCaseSem.history.first.semester, 'Class 9 • Half-Yearly 2026');

        // EDGE-3: Nested exam_terms.is_published == false excluded across all 3 screens even when examTerms is empty
        const nestedUnpublishedRows = [
          {
            'course_code': 'CSE-1101',
            'semester_name': '1st Semester',
            'credits': 3.0,
            'gpa': 3.0,
            'letter_grade': 'B',
            'is_submitted': true,
            'exam_term_id': 'term-1',
            'exam_terms': {'id': 'term-1', 'is_published': true},
          },
          {
            'course_code': 'CSE-1102',
            'semester_name': '1st Semester',
            'credits': 3.0,
            'gpa': 4.0,
            'letter_grade': 'A+',
            'is_submitted': true,
            'exam_term_id': 'term-2',
            'exam_terms': {'id': 'term-2', 'is_published': false},
          },
        ];
        expect(
          StudentAdvisingScreen.computeLiveCgpa(
            nestedUnpublishedRows,
            0.0,
            gradingScale: 'cgpa_4',
          ),
          3.0,
        );
        expect(
          StudentDashboardScreen.computeLiveDashboardAcademics(
            grades: nestedUnpublishedRows,
            gradingScale: 'cgpa_4',
          ).cgpa,
          3.0,
        );
        final progNested = ProgressScreen.computeProgressSummary(
          rows: nestedUnpublishedRows,
          gradingScale: 'cgpa_4',
        );
        expect(progNested.cgpa, 3.0);
        expect(progNested.history.first.courses.length, 1);
      },
    );
  });
}
