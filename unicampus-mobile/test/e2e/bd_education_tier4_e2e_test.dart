import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_certificates_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_finance_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_programs_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_results_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_routine_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_settings_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/exam_admit_card_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/id_card_request_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/progress_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_advising_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_payments_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_advising_screen.dart';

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

  group('Tier 4: Bangladesh Education System Scenarios', () {
    testWidgets(
      'T4-BD-01: Primary School (NCTB Play–Class 5) preset, 0-credit subjects, school terminology & ID/Admit Card',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        final primaryProg = builtInAcademicPrograms.firstWhere(
          (p) => p.slug == 'primary',
        );
        expect(primaryProg.gradingScale, 'gpa_5');
        expect(primaryProg.defaultCreditMode, 'closed');
        expect(primaryProg.billingModel, 'monthly');

        final seed = bangladeshProgramSeedTemplates['primary']!;
        expect(seed.units.first.termLabels, const [
          'Play',
          'Nursery',
          'KG',
          'Class 1',
          'Class 2',
          'Class 3',
          'Class 4',
          'Class 5',
        ]);
        expect(seed.units.first.monthlyTuitionFee, 3500.0);
        final pri101 = seed.units.first.subjects.firstWhere(
          (s) => s.code == 'PRI-101',
        );
        expect(pri101.credit, 0.0);

        expect(schoolTerminology['termLabel'], 'Class');
        expect(schoolTerminology['studentIdLabel'], 'Roll No.');
        expect(schoolTerminology['courseLabel'], 'Subject');
        expect(schoolTerminology['gpaLabel'], 'GPA');

        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminProgramsScreen());
        await scrollAndTap(tester, find.text('Primary School'));
        expect(find.text('Apply Preset'), findsOneWidget);
        await tester.tap(find.text('Apply Preset'));
        await tester.pumpAndSettle();

        expect(find.text('Provision Starter Structure'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Seed BD Starter'), findsWidgets);

        final primaryStudent = loginAsStudent(
          name: 'Arafat Karim',
          campusId: '2026-CLS-0007',
          departmentCode: 'PRI',
          department: 'Primary Wing',
          semesterName: 'Class 4',
          programName: 'Primary School (Play–Class 5)',
          classRoll: 7,
        );
        await pumpScreen(
          tester,
          IdCardRequestScreen(
            userOverride: primaryStudent,
            initialRequestsOverride: const [],
          ),
        );
        await scrollAndTap(
          tester,
          find.text('Issue Physical ID Card (Free)'),
        );
        expect(find.text('QUEUED FOR PRINT'), findsOneWidget);

        await pumpScreen(
          tester,
          ExamAdmitCardScreen(
            userOverride: primaryStudent,
            totalDueOverride: 0.0,
            minAttendanceOverride: 96.0,
            registrationConfirmedOverride: true,
          ),
        );
        expect(find.text('CLEARED FOR EXAMS'), findsOneWidget);
      },
    );

    testWidgets(
      'T4-BD-02: Secondary School / SSC (Class 6–10) multi-screen Gradebook, Results bilingual sheet, Progress & BD GPA-5 rules',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final sscProg = builtInAcademicPrograms.firstWhere(
          (p) => p.slug == 'secondary_ssc',
        );
        expect(sscProg.gradingScale, 'gpa_5');
        expect(sscProg.defaultCreditMode, 'closed');

        // 1. AdminProgramsScreen -> select School & College preset
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminProgramsScreen());
        await scrollAndTap(tester, find.text('School & College (Play – HSC)'));
        await tester.tap(find.text('Apply Preset'));
        await tester.pumpAndSettle();
        expect(find.text('Provision Starter Structure'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // 2. GradebookScreen in gpa_5 mode -> Publish & Export CSV
        final clipboard = installClipboardCapture();
        loginAsTeacher();
        await pumpScreen(
          tester,
          const GradebookScreen(
            initialScale: 'gpa_5',
            initialExamTermId: 'term-ssc-2026',
          ),
        );
        await scrollAndTap(
          tester,
          find.text('Publish Grades to Student Portal'),
        );
        expect(find.text('Grades published officially'), findsOneWidget);
        await clearSnackBars(tester);
        await tester.tap(find.byTooltip('Export CSV'));
        await tester.pumpAndSettle();
        expect(clipboard.copiedText, contains('Student ID,Student Name'));
        await dismissModalSheet(tester);

        // 3. AdminResultsScreen -> create SSC term, publish, export CSV, and inspect bilingual report card
        final sscStudent = loginAsStudent(
          id: 'stu-ssc-9',
          name: 'Anirban Roy',
          campusId: '26-SCI-0009',
          departmentId: 'dept-ssc-sci',
          departmentCode: 'SCI',
          department: 'Science Group',
          semesterName: 'Class 9',
          classRoll: 9,
          religion: 'Hinduism',
        );
        loginAsSuperAdmin();
        await pumpScreen(
          tester,
          AdminResultsScreen(
            initialDepartmentsOverride: const [
              {
                'id': 'dept-ssc-sci',
                'code': 'SCI',
                'name': 'Science Group',
                'program_slug': 'secondary_ssc',
                'grading_scale': 'gpa_5',
                'term_labels': ['Class 9', 'Class 10'],
              },
            ],
            initialExamTermsOverride: const [],
            initialStudentsOverride: [sscStudent],
          ),
        );
        expect(find.text('BD GPA 5.00'), findsOneWidget);
        await tester.tap(find.text('+ Exam Term'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Exam Term Name'),
          'SSC Annual 2026',
        );
        await scrollAndTap(tester, find.text('Save Exam Term'));
        await tester.tap(find.text('Publish'));
        await tester.pumpAndSettle();
        expect(find.text('Set Draft'), findsOneWidget);

        await tester.tap(find.text('Export CSV'));
        await tester.pumpAndSettle();
        expect(clipboard.copiedText, contains('Anirban Roy'));
        expect(clipboard.copiedText, contains('GPA 5.00'));
        await clearSnackBars(tester);

        await scrollAndTap(tester, find.text('Marksheet'));
        expect(find.text('Progress Report Card'), findsOneWidget);
        await tester.tap(find.text('বাংলা'));
        await tester.pumpAndSettle();
        expect(find.text('একাডেমিক প্রগ্রেস রিপোর্ট কার্ড'), findsOneWidget);
        await scrollAndTap(tester, find.text('রিপোর্ট কপি করুন'));
        expect(
          find.text('Report summary copied to clipboard.'),
          findsOneWidget,
        );

        // 4. Student ProgressScreen UI check (Live-fallback renders 4.75 GPA & opens Simulator)
        loginAsStudent(
          name: 'Anirban Roy',
          semesterName: 'Class 9',
          programName: 'Secondary School (SSC)',
          cgpa: 4.75,
        );
        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const ProgressScreen());
        expect(find.text('Academic Progress & Degree Audit'), findsOneWidget);
        expect(find.text('4.75'), findsOneWidget);
        expect(find.text('HONORS STANDING'), findsOneWidget);
        await scrollAndTap(tester, find.text('Simulate Next Semester GPA'));
        expect(find.text('GPA Target Simulator'), findsOneWidget);
        expect(find.text('Current: 4.75'), findsOneWidget);
        await scrollAndTap(tester, find.text('Done'));
        SupabaseService.instance.setLiveModeForTesting(null);

        // 5. BD GPA-5 33% separate component pass, compulsory fail, 4th optional bonus, religion & ranking
        final compFail = GradingEngine.evaluateBdSubjectPass(
          cq: 40,
          mcq: 8,
          practical: 8,
          classTest: 8,
          enforceSeparatePass: true,
        );
        expect(compFail.passedAllComponents, isFalse);
        expect(compFail.gpa, 0.0);
        expect(compFail.letterGrade, 'F');

        final compulsoryFailSummary = GradingEngine.calculateBdCombinedGpa(const [
          BdSubjectScoreEntry(
            courseCode: 'SSC-101',
            courseTitle: 'Bangla',
            totalMarks: 82,
            gpa: 5.0,
            letterGrade: 'A+',
          ),
          BdSubjectScoreEntry(
            courseCode: 'SSC-107',
            courseTitle: 'English',
            totalMarks: 30,
            gpa: 0.0,
            letterGrade: 'F',
          ),
          BdSubjectScoreEntry(
            courseCode: 'SSC-126',
            courseTitle: 'Higher Math',
            totalMarks: 90,
            gpa: 5.0,
            letterGrade: 'A+',
            isOptionalSubject: true,
          ),
        ]);
        expect(compulsoryFailSummary.isPass, isFalse);
        expect(compulsoryFailSummary.finalGpa, 0.0);
        expect(compulsoryFailSummary.letterGrade, 'F');

        final bonusSummary = GradingEngine.calculateBdCombinedGpa(const [
          BdSubjectScoreEntry(
            courseCode: 'SSC-101',
            courseTitle: 'Bangla',
            totalMarks: 74,
            gpa: 4.0,
            letterGrade: 'A',
          ),
          BdSubjectScoreEntry(
            courseCode: 'SSC-107',
            courseTitle: 'English',
            totalMarks: 72,
            gpa: 4.0,
            letterGrade: 'A',
          ),
          BdSubjectScoreEntry(
            courseCode: 'SSC-109',
            courseTitle: 'Mathematics',
            totalMarks: 88,
            gpa: 5.0,
            letterGrade: 'A+',
          ),
          BdSubjectScoreEntry(
            courseCode: 'SSC-126',
            courseTitle: 'Higher Math',
            totalMarks: 86,
            gpa: 5.0,
            letterGrade: 'A+',
            isOptionalSubject: true,
          ),
        ]);
        expect(bonusSummary.isPass, isTrue);
        expect(bonusSummary.optionalBonusPoints, 3.0);
        expect(bonusSummary.finalGpa, 5.0);
        expect(bonusSummary.letterGrade, 'A+');

        expect(
          GradingEngine.resolveReligionSubjectTitle(
            'Religion & Moral Education',
            'Hinduism',
          ),
          'Hinduism & Moral Education',
        );

        final ranked = GradingEngine.rankTabulationStudents<Map<String, dynamic>>(
          const [
            {'id': 'SSC-03', 'pass': true, 'gpa': 5.0, 'marks': 950.0, 'rank': null},
            {'id': 'SSC-01', 'pass': true, 'gpa': 5.0, 'marks': 980.0, 'rank': null},
            {'id': 'SSC-02', 'pass': false, 'gpa': 0.0, 'marks': 600.0, 'rank': null},
          ],
          isPass: (r) => r['pass'] as bool,
          finalGpa: (r) => r['gpa'] as double,
          totalMarks: (r) => r['marks'] as double,
          studentId: (r) => r['id'] as String,
          copyWithRank: (r, pos) => {...r, 'rank': pos},
        );
        expect(ranked.firstWhere((r) => r['id'] == 'SSC-01')['rank'], 1);
        expect(ranked.firstWhere((r) => r['id'] == 'SSC-03')['rank'], 2);
        expect(ranked.firstWhere((r) => r['id'] == 'SSC-02')['rank'], isNull);
      },
    );

    testWidgets(
      'T4-BD-03: HSC College (Class 11–12) closed advising gate, terminology & Board Form Fill-Up',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        final hscProg = builtInAcademicPrograms.firstWhere(
          (p) => p.slug == 'hsc',
        );
        expect(hscProg.termType, 'year');
        expect(hscProg.termLabels, const ['HSC 1st Year', 'HSC 2nd Year']);
        expect(hscProg.gradingScale, 'gpa_5');
        expect(hscProg.defaultCreditMode, 'closed');
        expect(hscProg.requiredPriorExams, contains('SSC'));

        expect(collegeTerminology['termLabel'], 'Year');
        expect(collegeTerminology['unitLabel'], 'Group');
        expect(collegeTerminology['facultyLabel'], 'Lecturer');

        final hscStudent = UserProfile.fromSupabase({
          'id': '11111111-1111-4111-8111-111111111501',
          'full_name': 'Mahmudul Hasan',
          'email': 'mahmud.hsc@dcc.edu.bd',
          'role': 'student',
          'student_id': '26-SCI-0102',
          'department_name': 'Science Group',
          'semester_name': 'HSC 2nd Year',
          'board_roll': '104892',
          'board_registration_no': '1810543298',
          'test_exam_eligible': true,
          'is_approved': true,
          'account_status': 'active',
        });
        expect(hscStudent.boardRoll, '104892');
        expect(hscStudent.boardRegistrationNo, '1810543298');
        expect(hscStudent.testExamEligible, isTrue);

        final lecturer = loginAsTeacher(designation: 'Lecturer');
        await pumpScreen(
          tester,
          TeacherAdvisingScreen(
            userOverride: lecturer,
            effectiveModeOverride: 'closed',
          ),
        );
        expect(find.text('Closed Credit Curriculum Active'), findsOneWidget);

        loginAsSuperAdmin();
        await pumpScreen(
          tester,
          AdminCertificatesScreen(
            initialStudentsOverride: [hscStudent],
            initialCertificatesOverride: const [],
          ),
        );
        await tester.tap(find.text('Board Form Fill-Up'));
        await tester.pumpAndSettle();
        expect(
          find.text('Board Roll: 104892 • Reg: 1810543298'),
          findsOneWidget,
        );
        expect(find.text('Eligible'), findsOneWidget);
      },
    );

    testWidgets(
      'T4-BD-04: University (UGC BSc/MSc) Advising -> Treasury Settlement -> Admit Card & CGPA-4 UI journey',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final ugProg = builtInAcademicPrograms.firstWhere(
          (p) => p.slug == 'undergraduate',
        );
        final pgProg = builtInAcademicPrograms.firstWhere(
          (p) => p.slug == 'postgraduate',
        );
        expect(ugProg.gradingScale, 'cgpa_4');
        expect(ugProg.defaultCreditMode, 'hybrid');
        expect(ugProg.billingModel, 'per_credit');
        expect(pgProg.defaultCreditMode, 'open');

        // 1. Student Advising UI (Honor Cap 24.0 Cr)
        final student = loginAsStudent(cgpa: 3.84);
        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: student,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('HONOR CAP: 24.0 CR'), findsOneWidget);
        await tester.tap(find.text('Save Draft'));
        await tester.pumpAndSettle();
        expect(find.text('Advising draft saved.'), findsOneWidget);

        // 2. Faculty Advising Queue UI
        final teacher = loginAsTeacher();
        await pumpScreen(
          tester,
          TeacherAdvisingScreen(
            userOverride: teacher,
            effectiveModeOverride: 'hybrid',
          ),
        );
        await tapChipInBar(tester, 'Pending');
        await tapChipInBar(tester, 'All');

        // 3. Admin Finance Treasury settlement UI (bKash payment receipt)
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminFinanceScreen());
        await tester.tap(find.text('Record Payment'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Student / Payer Name'),
          'Nadia Rahman',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Department'),
          'Computer Science & Engineering',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Amount (BDT)'),
          '18500',
        );
        await scrollAndTap(tester, find.text('Save Payment Receipt'));
        expect(find.text('৳ 18,500'), findsOneWidget);

        // 4. ExamAdmitCardScreen dues-blocked -> Pay Dues -> StudentPaymentsScreen -> cleared + ProgressScreen CGPA-4 UI
        await pumpScreen(
          tester,
          ExamAdmitCardScreen(
            userOverride: student,
            totalDueOverride: 18500.0,
            minAttendanceOverride: 92.0,
            registrationConfirmedOverride: true,
          ),
        );
        expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
        await scrollAndTap(tester, find.text('Pay Dues'));
        expect(find.byType(StudentPaymentsScreen), findsOneWidget);
        await tapChipInBar(tester, 'Payment History');
        await tapChipInBar(tester, 'Gateway Guide');
        await tapChipInBar(tester, 'Invoices & Dues');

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

        // 4b. GradebookScreen (cgpa_4) & ProgressScreen (cgpa_4 3.83 UI + Simulator)
        loginAsTeacher();
        await pumpScreen(tester, const GradebookScreen(initialScale: 'cgpa_4'));
        await scrollAndTap(
          tester,
          find.text('Publish Grades to Student Portal'),
        );
        expect(find.text('Grades published officially'), findsOneWidget);

        loginAsStudent(cgpa: 3.83);
        SupabaseService.instance.setLiveModeForTesting(true);
        await pumpScreen(tester, const ProgressScreen());
        expect(find.text('3.83'), findsOneWidget);
        expect(find.text('/ 4.00'), findsOneWidget);
        expect(find.text('HONORS STANDING'), findsOneWidget);
        await scrollAndTap(tester, find.text('Simulate Next Semester GPA'));
        expect(find.text('Current: 3.83'), findsOneWidget);
        await scrollAndTap(tester, find.text('Done'));
        SupabaseService.instance.setLiveModeForTesting(null);

        // 5. UGC CGPA-4 calculation, hybrid escalation, ID pattern, and payroll math
        final res78 = GradingEngine.calculateGradeByScale(78, scale: 'cgpa_4');
        expect(res78.letterGrade, 'A');
        expect(res78.gpa, 3.75);
        final res38 = GradingEngine.calculateGradeByScale(38, scale: 'cgpa_4');
        expect(res38.letterGrade, 'F');
        expect(res38.gpa, 0.0);

        final ugcSummary = GradingEngine.calculateUgcCgpa(const [
          BdSubjectScoreEntry(
            courseCode: 'CSE-3101',
            courseTitle: 'Algorithms',
            totalMarks: 84,
            gpa: 4.0,
            letterGrade: 'A+',
            credits: 3.0,
          ),
          BdSubjectScoreEntry(
            courseCode: 'CSE-3102',
            courseTitle: 'Algorithms Lab',
            totalMarks: 72,
            gpa: 3.5,
            letterGrade: 'A-',
            credits: 1.5,
          ),
        ]);
        expect(ugcSummary.finalGpa, 3.83);

        final escalated = AdvisingEngine.resolveEffectiveAdvisingState(
          program: ugProg.toSupabaseMap(),
          department: const {'code': 'CSE', 'credit_mode': 'closed'},
          termSubjects: const [
            {'code': 'CSE-4101', 'credit_mode': 'open'},
          ],
        );
        expect(escalated.effectiveMode, 'hybrid');
        expect(AdvisingEngine.resolveMaxCredits(3.84), 24.0);

        final prereqBlocked = AdvisingEngine.evaluatePrerequisites(
          const ['CSE-2101'],
          const [
            {
              'course_code': 'CSE-2101',
              'gpa': 0.0,
              'letter_grade': 'F',
              'is_submitted': true,
            },
          ],
        );
        expect(prereqBlocked.prereqMet, isFalse);

        expect(
          AcademicIdFormatItem.renderAcademicIdFromPattern(
            '{YY}-{DEPT}-{SEQ4}',
            'cse',
            42,
            year: 2026,
          ),
          '26-CSE-0042',
        );
        final pay = AdminFinanceScreen.calculatePayrollBreakdown(
          baseSalary: 100000,
          designation: 'Professor',
        );
        expect(pay.allowances, 18000.0);
        expect(pay.deductions, 5000.0);
        expect(pay.netPay, 113000.0);
      },
    );

    testWidgets(
      'T4-BD-05: Bangladesh Sun–Thu working week, Fri/Sat holidays, AdminRoutine conflict & holiday UI, and 7th holiday guard',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        final defaults = AdminSystemSettingsData.defaults();
        expect(defaults.weeklyHolidays, const ['Fri', 'Sat']);
        expect(defaults.activeWorkingDayIndices, const [0, 1, 2, 3, 4]);
        expect(
          BdCalendar.getActiveWorkingDayFullNames(defaults.weeklyHolidays),
          const ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday'],
        );

        expect(RoutineSlot.fromSupabase({'day_of_week': 0}).day, 'Sunday');
        expect(RoutineSlot.fromSupabase({'day_of_week': 4}).day, 'Thursday');
        expect(RoutineSlot.fromSupabase({'day_of_week': 5}).day, 'Friday');

        // 1. Drive AdminRoutineScreen UI: add 12h/24h overlapping Sunday slots, audit conflicts, and add Friday holiday slot
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminRoutineScreen());

        await tester.tap(find.text('+ Add Slot'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Course Code'),
          'CSE-3101',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Course Title'),
          'Algorithms',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Start Time'),
          '01:30',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'End Time'),
          '03:00',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Room / Lab'),
          'UB-402',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Instructor Name'),
          'Dr. Kamal',
        );
        await scrollAndTap(tester, find.text('Save Routine Slot'));
        expect(find.text('Added slot CSE-3101'), findsOneWidget);
        expect(find.text('OCCUPIED'), findsOneWidget);
        await clearSnackBars(tester);

        await tester.tap(find.text('+ Add Slot'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Course Code'),
          'CSE-3105',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Course Title'),
          'DBMS',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Start Time'),
          '02:00 PM',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'End Time'),
          '03:30 PM',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Room / Lab'),
          'UB-402',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Instructor Name'),
          'Dr. Nusrat',
        );
        await scrollAndTap(tester, find.text('Save Routine Slot'));
        expect(
          find.text('Active Classrooms & Scheduled Slots (2)'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        await scrollAndTap(tester, find.text('Audit Routine Conflicts'));
        expect(find.text('1 collision(s) detected:'), findsOneWidget);
        expect(
          find.textContaining(
            'Room Conflict: CSE-3105 (02:00 PM–03:30 PM) vs CSE-3101 (01:30–03:00) (UB-402)',
          ),
          findsOneWidget,
        );
        expect(find.text('Audit found 1 routine conflict(s)'), findsOneWidget);
        await clearSnackBars(tester);

        // Verify Friday weekly-holiday warning & HOLIDAY badge in AdminRoutineScreen UI
        await scrollAndTap(tester, find.text('+ Add Slot'));
        await tester.tap(find.byType(DropdownButtonFormField<int>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Friday (Weekly Holiday)').last);
        await tester.pumpAndSettle();
        expect(
          find.text('Warning: Friday is configured as a weekly holiday.'),
          findsOneWidget,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Course Code'),
          'CSE-3199',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Start Time'),
          '09:00 AM',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'End Time'),
          '10:30 AM',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Room / Lab'),
          'UB-405',
        );
        await scrollAndTap(tester, find.text('Save Routine Slot'));
        expect(find.text('HOLIDAY'), findsOneWidget);

        // 2. Drive RoutineScreen UI: Sun–Thu active pills, Fri/Sat excluded
        loginAsStudent();
        await pumpScreen(tester, const RoutineScreen());
        for (final day in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu']) {
          expect(find.text(day), findsOneWidget);
        }
        expect(find.text('Fri'), findsNothing);
        expect(find.text('Sat'), findsNothing);
        await tester.tap(find.text('Sun'));
        await tester.pumpAndSettle();
        expect(find.text('Sunday Schedule'), findsOneWidget);

        // 3. AdminSettingsScreen 7th-holiday guard
        loginAsSuperAdmin();
        await pumpScreen(
          tester,
          const AdminSettingsScreen(
            initialSettingsOverride: AdminSystemSettingsData(
              weeklyHolidays: ['Sun', 'Mon', 'Tue', 'Wed', 'Fri', 'Sat'],
            ),
          ),
        );
        await tester.tap(find.text('Schedule & System'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilterChip, 'Thu'));
        await tester.pumpAndSettle();
        expect(
          find.text('At least 1 working day must remain active.'),
          findsOneWidget,
        );
      },
    );
  });
}
