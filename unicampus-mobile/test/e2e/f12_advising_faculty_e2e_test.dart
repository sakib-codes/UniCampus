import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/student/screens/id_card_request_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_advising_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_advising_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_profile_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_button.dart';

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

  group('Tier 1: Feature 12 — Advising & Faculty Profile Happy Paths', () {
    testWidgets(
      'T1-F12-01: StudentAdvisingScreen drives search, category chips, Save Draft, Review Slip, and Honor Cap (24.0 Cr)',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        expect(AdvisingEngine.resolveMaxCredits(3.84), 24.0);
        expect(AdvisingEngine.resolveMaxCredits(3.20), 21.0);
        expect(
          AdvisingEngine.resolveMaxCredits(
            4.60,
            gradingScale: 'gpa_5',
            deptMax: 18.0,
            honorMax: 21.0,
          ),
          21.0,
        );

        final prereqPass = AdvisingEngine.evaluatePrerequisites(
          const ['CSE-1101'],
          const [
            {
              'course_code': 'CSE-1101',
              'gpa': 3.5,
              'letter_grade': 'A-',
              'is_submitted': true,
            },
          ],
        );
        expect(prereqPass.prereqMet, isTrue);
        expect(prereqPass.missingPrerequisites, isEmpty);

        final student = loginAsStudent(cgpa: 3.84);
        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: student,
            effectiveModeOverride: 'hybrid',
          ),
        );

        expect(find.text('Course Advising'), findsOneWidget);
        expect(find.text('DRAFT'), findsOneWidget);
        expect(find.text('MODE: HYBRID'), findsOneWidget);
        expect(find.text('HONOR CAP: 24.0 CR'), findsOneWidget);
        expect(find.text('0.0 / 24.0 Cr Selected'), findsOneWidget);
        expect(find.text('Min 9 • Max 24'), findsOneWidget);
        expect(find.text('0 Courses • 0.0 Cr'), findsOneWidget);
        expect(find.text('Limit: 24.0 Cr'), findsOneWidget);
        expect(find.text('No Courses Match Filter'), findsOneWidget);

        // Drive search & clear + category chips
        await tester.enterText(
          find.widgetWithText(TextField, 'Search course code or title...'),
          'Algorithms',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.close).first);
        await tester.pumpAndSettle();
        for (final cat in const [
          'Core Requirement',
          'Major Elective',
          'Open Elective',
          'All',
        ]) {
          await tapChipInBar(tester, cat);
        }

        // Save Draft via bottom bar button
        await tester.tap(find.text('Save Draft'));
        await tester.pumpAndSettle();
        expect(find.text('Advising draft saved.'), findsOneWidget);
        await clearSnackBars(tester);

        // Open Review Advising Slip sheet & verify empty-plan confirmation gate
        await tester.tap(find.text('Review & Submit'));
        await tester.pumpAndSettle();
        expect(find.text('Review Advising Slip'), findsOneWidget);
        expect(find.text('0.0 / 24.0 Cr'), findsOneWidget);
        expect(
          find.text('I confirm my selected sections have no exam conflicts.'),
          findsOneWidget,
        );
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        final confirmBtn = tester.widget<UcButton>(
          find.widgetWithText(UcButton, 'Confirm & Send to Advisor'),
        );
        expect(confirmBtn.onPressed, isNull);
        await dismissModalSheet(tester);
      },
    );

    testWidgets(
      'T1-F12-02: StudentAdvisingScreen renders closed, hybrid, and open curriculum modes accurately',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final student = loginAsStudent(cgpa: 3.50);

        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: student,
            effectiveModeOverride: 'closed',
          ),
        );
        expect(find.text('FIXED CURRICULUM'), findsOneWidget);
        expect(find.text('MODE: CLOSED'), findsOneWidget);
        expect(find.text('Save Draft'), findsNothing);
        expect(find.text('Review & Submit'), findsNothing);

        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: student,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('DRAFT'), findsOneWidget);
        expect(find.text('MODE: HYBRID'), findsOneWidget);
        expect(find.text('Save Draft'), findsOneWidget);
        expect(find.text('Review & Submit'), findsOneWidget);

        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: student,
            effectiveModeOverride: 'open',
          ),
        );
        expect(find.text('MODE: OPEN'), findsOneWidget);
        await tester.tap(find.byTooltip('Review Advising Slip'));
        await tester.pumpAndSettle();
        expect(find.text('Review Advising Slip'), findsOneWidget);
        await dismissModalSheet(tester);
      },
    );

    testWidgets(
      'T1-F12-03: TeacherAdvisingScreen switches filter tabs, searches queue, and enforces closed curriculum gate',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final teacher = loginAsTeacher();

        await pumpScreen(
          tester,
          TeacherAdvisingScreen(
            userOverride: teacher,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('Advising Approval Queue'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextField, 'Search student name, ID, or course...'),
          'Nadia',
        );
        await tester.pumpAndSettle();
        for (final tab in const ['Pending', 'Approved', 'Revision', 'All']) {
          await tapChipInBar(tester, tab);
        }
        expect(find.text('No Advisee Plans Found'), findsOneWidget);
        await scrollAndTap(tester, find.text('Show All'));

        await pumpScreen(
          tester,
          TeacherAdvisingScreen(
            userOverride: teacher,
            effectiveModeOverride: 'closed',
          ),
        );
        expect(find.text('Closed Credit Curriculum Active'), findsOneWidget);
        expect(find.text('Refresh Status'), findsOneWidget);

        // Verify resolveIsStrictlyClosed contract for closed vs open departments
        expect(
          TeacherAdvisingScreen.resolveIsStrictlyClosed(
            departments: const [
              {'id': 'd1', 'code': 'HSC', 'credit_mode': 'closed'},
            ],
            programs: const [
              {'slug': 'hsc', 'default_credit_mode': 'closed', 'is_enabled': true},
            ],
            allSubjects: const [],
            facultyEffectiveState: const EffectiveAdvisingState(
              effectiveMode: 'closed',
              advisingEnabled: false,
              lockedCourseCodes: [],
              advisableCourseCodes: [],
              minCredits: 0,
              maxCredits: 0,
              honorMaxCredits: 0,
            ),
            facultyDepartmentCode: 'HSC',
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'T1-F12-04: TeacherProfileScreen updates availability status, edits office room, and shows Courses Taught',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsTeacher(
          officeRoom: 'UB-402',
          availabilityStatus: 'In Office',
        );

        await pumpScreen(tester, const TeacherProfileScreen());
        expect(find.text('Faculty Profile'), findsOneWidget);
        expect(find.textContaining('Courses Taught'), findsOneWidget);
        expect(find.textContaining('Consultation'), findsWidgets);

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Advising').last);
        await tester.pumpAndSettle();
        expect(AuthController.instance.user.availabilityStatus, 'Advising');

        await tester.tap(find.byTooltip('Edit Profile'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Faculty Profile'), findsWidgets);

        await tester.enterText(
          find.widgetWithText(TextField, 'Office Location'),
          'Annex-508',
        );
        await scrollAndTap(tester, find.text('Save Changes'));
        expect(AuthController.instance.user.officeRoom, 'Annex-508');
      },
    );

    testWidgets(
      'T1-F12-05: TeacherProfileScreen uploads avatar and opens Digital Faculty ID with Designation',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsTeacher(
          name: 'Dr. Kamal Uddin',
          designation: 'Associate Professor',
          bloodGroup: 'B+',
        );

        SupabaseService.instance.testFilePickerOverride = () async =>
            FakePlatformFile(
              'faculty_photo.png',
              Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]),
            );

        await pumpScreen(tester, const TeacherProfileScreen());
        await tester.tap(find.byTooltip('Upload Profile Photo'));
        await tester.pumpAndSettle();
        expect(
          AuthController.instance.user.avatarUrl,
          'demo-avatar://faculty_photo.png',
        );

        await scrollAndTap(tester, find.text('Digital Faculty ID & Print'));
        expect(find.byType(IdCardRequestScreen), findsOneWidget);

        await tester.tap(find.textContaining('Show Back'));
        await tester.pumpAndSettle();
        expect(find.text('Designation'), findsOneWidget);
        expect(find.text('Associate Professor'), findsOneWidget);
      },
    );
  });

  group('Tier 2: Feature 12 — Advising & Faculty Profile Edge Cases', () {
    testWidgets(
      'T2-F12-01: StudentAdvisingScreen blocks advising on financialHold and academicHold',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        var paymentsOpened = false;

        final finHoldStudent = loginAsStudent(
          financialHold: true,
          holdReason: 'Unpaid tuition installment',
        );
        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: finHoldStudent,
            effectiveModeOverride: 'hybrid',
            onOpenPayments: () => paymentsOpened = true,
          ),
        );
        expect(find.text('FINANCIAL HOLD'), findsOneWidget);
        expect(find.text('Resolve Dues'), findsOneWidget);
        await tester.tap(find.text('Resolve Dues'));
        await tester.pumpAndSettle();
        expect(paymentsOpened, isTrue);

        final acadHoldStudent = loginAsStudent(
          academicHold: true,
          holdReason: 'Probation review required',
        );
        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: acadHoldStudent,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('ACADEMIC HOLD'), findsOneWidget);
        expect(find.text('Resolve Dues'), findsNothing);
      },
    );

    testWidgets(
      'T2-F12-02: StudentAdvisingScreen enforces non-honor cap, blocks empty submission, and AdvisingEngine blocks unmet prereqs',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final student = loginAsStudent(cgpa: 3.20);

        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: student,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('MAX: 21.0 CR'), findsOneWidget);
        expect(find.text('0.0 / 21.0 Cr Selected'), findsOneWidget);
        expect(find.text('Min 9 • Max 21'), findsOneWidget);
        expect(find.textContaining('HONOR CAP'), findsNothing);

        // Open Review Slip with 0 courses selected -> Confirm & Send to Advisor is disabled
        await tester.tap(find.text('Review & Submit'));
        await tester.pumpAndSettle();
        expect(find.text('0.0 / 21.0 Cr'), findsOneWidget);
        final confirmBtn = tester.widget<UcButton>(
          find.widgetWithText(UcButton, 'Confirm & Send to Advisor'),
        );
        expect(confirmBtn.onPressed, isNull);
        await dismissModalSheet(tester);

        // Verify GPA-5 student honor cap & unpublished term exclusion in StudentAdvisingScreen
        final gpa5Student = loginAsStudent(cgpa: 4.80);
        await pumpScreen(
          tester,
          StudentAdvisingScreen(
            userOverride: gpa5Student,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('HONOR CAP: 24.0 CR'), findsOneWidget);
        expect(
          StudentAdvisingScreen.computeLiveCgpa(
            const [
              {
                'course_code': 'HSC-101',
                'gpa': 5.0,
                'letter_grade': 'A+',
                'credit': 0,
                'is_submitted': true,
                'exam_term_id': 'term-pub',
              },
              {
                'course_code': 'HSC-102',
                'gpa': 2.0,
                'letter_grade': 'C',
                'credit': 0,
                'is_submitted': false,
                'exam_term_id': 'term-pub',
              },
            ],
            0.0,
            gradingScale: 'gpa_5',
            examTerms: const [
              {'id': 'term-pub', 'is_published': true},
            ],
          ),
          5.0,
        );

        // Verify section capacity full (40/40) vs available (39/40) boundary
        const fullSection = CourseSection(
          id: 'sec-full',
          sectionName: 'Section A',
          instructor: 'Dr. Kamal',
          days: ['Sun', 'Tue'],
          timeSlot: '10:00 AM - 11:30 AM',
          startMinutes: 600,
          endMinutes: 690,
          room: 'UB-301',
          totalSeats: 40,
          enrolledSeats: 40,
        );
        const openSection = CourseSection(
          id: 'sec-open',
          sectionName: 'Section B',
          instructor: 'Dr. Kamal',
          days: ['Sun', 'Tue'],
          timeSlot: '10:00 AM - 11:30 AM',
          startMinutes: 600,
          endMinutes: 690,
          room: 'UB-301',
          totalSeats: 40,
          enrolledSeats: 39,
        );
        expect(fullSection.isFull, isTrue);
        expect(openSection.isFull, isFalse);

        // Verify prerequisite blocking for F-grade & unsubmitted draft grades
        final failedEval = AdvisingEngine.evaluatePrerequisites(
          const ['CSE-1101'],
          const [
            {
              'course_code': 'CSE-1101',
              'gpa': 0.0,
              'letter_grade': 'F',
              'is_submitted': true,
            },
          ],
        );
        expect(failedEval.prereqMet, isFalse);
        expect(failedEval.missingPrerequisites, contains('CSE-1101'));

        final draftEval = AdvisingEngine.evaluatePrerequisites(
          const ['CSE-2101'],
          const [
            {
              'course_code': 'CSE-2101',
              'gpa': 3.75,
              'letter_grade': 'A',
              'is_submitted': false,
            },
          ],
        );
        expect(draftEval.prereqMet, isFalse);
        expect(draftEval.missingPrerequisites, contains('CSE-2101'));

        // Verify schema column normalization for class_routines & subjects
        expect(
          SchemaNormalizer.subjectCode({'subject_code': 'cse 3101'}),
          'CSE 3101',
        );
        expect(SchemaNormalizer.credit({'credit': 1.5}), 1.5);
        expect(BdCalendar.fullDayName(0), 'Sunday');
      },
    );

    testWidgets(
      'T2-F12-03: TeacherAdvisingScreen queue controls and AdvisingEngine 12h/24h Tuesday slot clash detection',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final teacher = loginAsTeacher();

        await pumpScreen(
          tester,
          TeacherAdvisingScreen(
            userOverride: teacher,
            effectiveModeOverride: 'hybrid',
          ),
        );
        expect(find.text('Pending Advisor Review'), findsOneWidget);
        expect(find.text('Approved & Enrolled'), findsOneWidget);
        expect(find.text('Returned for Revision'), findsOneWidget);
        expect(find.text('Total Advisee Plans'), findsOneWidget);

        await tester.tap(find.byTooltip('Refresh Advising Queue'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Search student name, ID, or course...'),
          'CSE-3101',
        );
        await tester.pumpAndSettle();
        expect(find.text('No Advisee Plans Found'), findsOneWidget);
        await scrollAndTap(tester, find.text('Show All'));
        await tapChipInBar(tester, 'Pending');
        await tapChipInBar(tester, 'Approved');
        await tapChipInBar(tester, 'Revision');
        await tapChipInBar(tester, 'All');

        expect(AdvisingEngine.normalizeCourseCode('cse 3101'), 'CSE-3101');
        expect(AdvisingEngine.normalizeCourseCode('  mat-1102 '), 'MAT-1102');
        expect(AdvisingEngine.parseTimeMinutes('14:00:00'), 840);
        expect(AdvisingEngine.parseTimeMinutes('02:30:45 PM'), 870);

        final offerings = [
          const AdvisingCourse(
            code: 'CSE-3101',
            title: 'Algorithms',
            credits: 3.0,
            type: 'Core',
            category: 'Core',
            department: 'CSE',
            sections: [
              CourseSection(
                id: 'sec-a',
                sectionName: 'Section A',
                instructor: 'Dr. Kamal',
                days: ['Tue', 'Thu'],
                timeSlot: '02:00 PM - 03:30 PM',
                startMinutes: 840,
                endMinutes: 930,
                room: 'UB-301',
                totalSeats: 40,
                enrolledSeats: 20,
              ),
            ],
          ),
          const AdvisingCourse(
            code: 'CSE-3105',
            title: 'DBMS',
            credits: 3.0,
            type: 'Core',
            category: 'Core',
            department: 'CSE',
            sections: [
              CourseSection(
                id: 'sec-b',
                sectionName: 'Section B',
                instructor: 'Dr. Nusrat',
                days: ['Sun', 'Tue'],
                timeSlot: '02:30 PM - 04:00 PM',
                startMinutes: 870,
                endMinutes: 960,
                room: 'UB-405',
                totalSeats: 40,
                enrolledSeats: 15,
              ),
            ],
          ),
        ];

        final clashes = AdvisingEngine.detectAdvisingClashes(
          [
            SelectedRegistrationItem(
              courseCode: 'CSE-3101',
              sectionId: 'sec-a',
              addedAt: DateTime(2026, 5, 1).toIso8601String(),
            ),
            SelectedRegistrationItem(
              courseCode: 'CSE-3105',
              sectionId: 'sec-b',
              addedAt: DateTime(2026, 5, 1).toIso8601String(),
            ),
          ],
          offerings,
        );
        expect(clashes, isNotEmpty);
        expect(clashes.first.day, 'Tue');
      },
    );

    testWidgets(
      'T2-F12-04: TeacherProfileScreen rejects cancelled, >5 MB, and non-image avatar uploads',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsTeacher();
        await pumpScreen(tester, const TeacherProfileScreen());

        SupabaseService.instance.testFilePickerOverride = () async => null;
        await tester.tap(find.byTooltip('Upload Profile Photo'));
        await tester.pumpAndSettle();
        expect(AuthController.instance.user.avatarUrl, isEmpty);

        SupabaseService.instance.testFilePickerOverride = () async =>
            FakePlatformFile('huge.png', Uint8List(5242881));
        await tester.tap(find.byTooltip('Upload Profile Photo'));
        await tester.pumpAndSettle();
        expect(
          find.text('Avatar image exceeds the 5 MB upload limit.'),
          findsOneWidget,
        );

        SupabaseService.instance.testFilePickerOverride = () async =>
            FakePlatformFile('cv.pdf', Uint8List.fromList([1, 2, 3, 4]));
        await tester.tap(find.byTooltip('Upload Profile Photo'));
        await tester.pumpAndSettle();
        expect(
          find.text('Please select a JPG, PNG, or WebP image.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'T2-F12-05: TeacherProfileScreen Live Mode shows empty qualifications and fits 320x568 with keyboard insets',
      (tester) async {
        setViewport(tester, kCompactSmallSize, keyboardInsetBottom: 140);
        SupabaseService.instance.setLiveModeForTesting(true);
        final teacher = loginAsTeacher();

        await pumpScreen(
          tester,
          TeacherProfileScreen(userOverride: teacher),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('No academic degrees recorded yet.'), findsOneWidget);
        expect(find.textContaining('Oxford'), findsNothing);

        await tester.tap(find.byTooltip('Edit Profile'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Faculty Profile'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
