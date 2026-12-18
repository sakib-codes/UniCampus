import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_analytics_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_certificates_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_departments_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_finance_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_notices_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_programs_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_promotion_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_results_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_routine_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_settings_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_users_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_button.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_empty_state.dart';

import 'e2e_test_helpers.dart';

void main() {
  setUpAll(() {
    setUpE2eEnvironment();
  });

  setUp(() async {
    await resetE2eEnvironment(defaultRole: UserRole.admin);
    loginAsSuperAdmin();
  });

  tearDown(() async {
    await resetE2eEnvironment(defaultRole: UserRole.admin);
  });

  group('Tier 1: Feature 10 — Admin Governance & Finance Happy Paths', () {
    testWidgets(
      'T1-F10-01: AdminFinanceScreen records payment receipt, exports CSV, and generates payroll via UI',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final clipboard = installClipboardCapture();

        final breakdown = AdminFinanceScreen.calculatePayrollBreakdown(
          baseSalary: 80000,
          designation: 'Associate Professor',
        );
        expect(breakdown.baseSalary, 80000.0);
        expect(breakdown.allowances, 14400.0);
        expect(breakdown.deductions, 4000.0);
        expect(breakdown.netPay, 90400.0);

        final fallbackBreakdown = AdminFinanceScreen.calculatePayrollBreakdown(
          baseSalary: null,
          designation: 'Professor',
        );
        expect(fallbackBreakdown.baseSalary, 95000.0);
        expect(fallbackBreakdown.netPay, 107350.0);

        await pumpScreen(tester, const AdminFinanceScreen());
        expect(find.text('Campus Treasury & Finance'), findsOneWidget);

        // Open Record Payment sheet and save a valid Nagad receipt
        await tester.tap(find.text('Record Payment'));
        await tester.pumpAndSettle();
        expect(find.text('Record Treasury Payment'), findsOneWidget);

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
          '15000',
        );
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nagad').last);
        await tester.pumpAndSettle();

        await scrollAndTap(tester, find.text('Save Payment Receipt'));
        expect(find.text('Nadia Rahman'), findsOneWidget);
        expect(find.text('৳ 15,000'), findsOneWidget);
        expect(find.textContaining('Nagad'), findsOneWidget);

        await clearSnackBars(tester);
        await tester.tap(find.text('Export CSV'));
        await tester.pumpAndSettle();
        expect(clipboard.copiedText, contains('Nadia Rahman'));
        expect(clipboard.copiedText, contains('Nagad'));
        await clearSnackBars(tester);

        // Switch to Faculty Payroll tab and trigger Generate Payroll
        await tester.tap(find.text('Faculty Payroll'));
        await tester.pumpAndSettle();
        expect(find.text('Generate Payroll'), findsOneWidget);
        await tester.tap(find.text('Generate Payroll'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Generated payroll for'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F10-02: AdminDepartmentsScreen creates, edits, and deletes a department in Demo Mode',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await pumpScreen(tester, const AdminDepartmentsScreen());

        await tester.tap(find.text('+ Add Department'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Department Code (e.g. EEE)'),
          'EEE',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Department Name'),
          'Electrical & Electronic Engineering',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Head of Department'),
          'Dr. Shamsul Haque',
        );
        await scrollAndTap(
          tester,
          find.text('Create Department & Semesters'),
        );

        expect(
          find.text('EEE · Electrical & Electronic Engineering'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Edit Department').first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Office Location'),
          'Block C, Room 302',
        );
        await scrollAndTap(tester, find.text('Save Department'));
        expect(find.text('Block C, Room 302'), findsOneWidget);

        await tester.tap(find.byTooltip('Delete Department').first);
        await tester.pumpAndSettle();
        expect(
          find.text('EEE · Electrical & Electronic Engineering'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'T1-F10-03: AdminResultsScreen creates exam term, toggles Publish/Draft, opens bilingual report card, and exports CSV',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        final clipboard = installClipboardCapture();

        final dept = <String, dynamic>{
          'id': 'dept-cse-1',
          'code': 'CSE',
          'name': 'Computer Science & Engineering',
          'grading_scale': 'cgpa_4',
          'term_labels': ['3rd Semester'],
        };
        final student = loginAsStudent(
          departmentId: 'dept-cse-1',
          departmentCode: 'CSE',
          semesterName: '3rd Semester',
        );
        loginAsSuperAdmin();

        await pumpScreen(
          tester,
          AdminResultsScreen(
            initialDepartmentsOverride: [dept],
            initialExamTermsOverride: const [],
            initialStudentsOverride: [student],
          ),
        );

        await tester.tap(find.text('+ Exam Term'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Exam Term Name'),
          'Spring Final 2026',
        );
        await scrollAndTap(tester, find.text('Save Exam Term'));

        expect(find.text('Publish'), findsOneWidget);
        await tester.tap(find.text('Publish'));
        await tester.pumpAndSettle();
        expect(find.text('Set Draft'), findsOneWidget);

        // Open student report card sheet and switch EN <-> বাংলা
        await scrollAndTap(tester, find.text('Marksheet'));
        expect(find.text('Progress Report Card'), findsOneWidget);
        await tester.tap(find.text('বাংলা'));
        await tester.pumpAndSettle();
        expect(find.text('একাডেমিক প্রগ্রেস রিপোর্ট কার্ড'), findsOneWidget);
        await dismissModalSheet(tester);

        await tester.tap(find.text('Export CSV'));
        await tester.pumpAndSettle();
        expect(clipboard.copiedText, isNotNull);
        expect(clipboard.copiedText, contains('Nadia Rahman'));
      },
    );

    testWidgets(
      'T1-F10-04: AdminUsersScreen provisions a user and applies Academic Hold badge',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await pumpScreen(tester, const AdminUsersScreen());

        await tester.tap(find.byTooltip('Provision Campus User'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Full Name'),
          'Sadia Afrin',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Campus Email'),
          'sadia@unicampus.edu.bd',
        );
        await scrollAndTap(tester, find.text('Create & Activate Account'));

        expect(find.text('Sadia Afrin'), findsOneWidget);

        await tester.tap(find.byTooltip('Manage User Account').first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Academic Hold'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Hold Reason'),
          'Incomplete Lab Clearance',
        );
        await scrollAndTap(tester, find.text('Save Governance Changes'));

        expect(find.text('HOLD'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F10-05: AdminAnalyticsScreen, AdminProgramsScreen, and AdminNoticesScreen execute core workflows',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        await pumpScreen(tester, const AdminAnalyticsScreen());
        expect(find.text('Real-time Campus Attendance Average'), findsOneWidget);
        expect(find.text('Portal Daily Active Users (DAU)'), findsOneWidget);
        expect(find.text('Academic Grading & Pass Distribution'), findsOneWidget);
        expect(find.text('No governance audit logs recorded yet.'), findsOneWidget);

        await pumpScreen(tester, const AdminProgramsScreen());
        await scrollAndTap(
          tester,
          find.text('School & College (Play – HSC)'),
        );
        expect(find.text('Apply Preset'), findsOneWidget);
        await tester.tap(find.text('Apply Preset'));
        await tester.pumpAndSettle();

        expect(find.text('Provision Starter Structure'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Seed BD Starter'), findsWidgets);

        await pumpScreen(tester, const AdminNoticesScreen());
        await tester.enterText(
          find.widgetWithText(TextField, 'Notice Title'),
          'Midterm Seat Plan Published',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Notice Content'),
          'All departments must verify room allocations by Sunday.',
        );
        await scrollAndTap(tester, find.text('Publish to Entire Campus'));
        expect(find.text('Midterm Seat Plan Published'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F10-06: AdminPromotionScreen executes batch promotion and records promotion history',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        final stu1 = loginAsStudent(
          id: 'stu-p-1',
          name: 'Arafat Hossain',
          campusId: '26-SCI-001',
          departmentId: 'dept-sci-1',
          departmentCode: 'SCI',
          semesterName: 'Class 8',
          classRoll: 3,
        );
        final stu2 = loginAsStudent(
          id: 'stu-p-2',
          name: 'Tasnim Akter',
          campusId: '26-SCI-002',
          departmentId: 'dept-sci-1',
          departmentCode: 'SCI',
          semesterName: 'Class 8',
          classRoll: 5,
        );
        loginAsSuperAdmin();

        await pumpScreen(
          tester,
          AdminPromotionScreen(
            initialDepartmentsOverride: const [
              {
                'id': 'dept-sci-1',
                'code': 'SCI',
                'name': 'Science Wing',
                'program_slug': 'secondary_ssc',
                'term_labels': ['Class 8', 'Class 9', 'Class 10'],
              },
            ],
            initialStudentsOverride: [stu1, stu2],
            initialHistoryOverride: const [],
          ),
        );

        expect(find.text('Eligible Cohort (2)'), findsOneWidget);
        await scrollAndTap(tester, find.text('Promote 2 Students'));
        expect(find.text('Recent Promotion History (2)'), findsOneWidget);
        expect(find.text('PROMOTED'), findsNWidgets(2));
      },
    );
  });

  group('Tier 2: Feature 10 — Admin Governance & Finance Edge Cases', () {
    testWidgets(
      'T2-F10-01: dept_admin and teacher are blocked from Super Admin governance and department creation',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsDeptAdmin(departmentId: 'dept-cse-1', departmentCode: 'CSE');

        await pumpScreen(tester, const AdminSettingsScreen());
        expect(find.text('Institutional Authority Required'), findsOneWidget);

        await pumpScreen(tester, const AdminProgramsScreen());
        expect(find.text('Institutional Authority Required'), findsOneWidget);

        await pumpScreen(tester, const AdminDepartmentsScreen());
        expect(find.text('+ Add Department'), findsNothing);

        loginAsTeacher();
        await pumpScreen(tester, const AdminSettingsScreen());
        expect(find.text('Institutional Authority Required'), findsOneWidget);
      },
    );

    testWidgets(
      'T2-F10-02: AdminResultsScreen neutralizes CSV formula injection, renders ungraded state, and defaults fallback scale to cgpa_4',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        final student = UserProfile.studentDefault.copyWith(
          id: 'stu-inj-1',
          name: '=CMD("calc")\r\n+Evil',
          campusId: '+26-CSE-0001',
          studentId: '+26-CSE-0001',
          departmentId: 'dept-plain-1',
          departmentCode: 'CSE',
          isApproved: true,
        );
        final csv = AdminResultsScreen.buildTabulationCsv(
          [
            TabulationStudentRow(
              student: student,
              subjects: const [],
              totalMarks: 0,
              gpaWithoutOptional: 0,
              optionalBonusPoints: 0,
              finalGpa: 0,
              letterGrade: 'F',
              isPass: false,
              gradedCount: 0,
              meritPosition: null,
            ),
          ],
          examTermName: 'Annual\nTerm',
          departmentCode: 'CSE',
          gradingScale: 'cgpa_4',
        );
        expect(csv, contains('"\'=CMD(""calc"") +Evil"'));
        expect(csv, contains("'+26-CSE-0001"));

        await pumpScreen(
          tester,
          AdminResultsScreen(
            initialDepartmentsOverride: const [
              {
                'id': 'dept-plain-1',
                'code': 'CSE',
                'name': 'Computer Science',
              },
            ],
            initialExamTermsOverride: const [
              ExamTermItem(
                id: 'term-1',
                programSlug: 'undergraduate',
                academicYear: '2026',
                name: 'Spring 2026',
                examType: 'semester_final',
                weightPercent: 100,
                isPublished: false,
                isLocked: false,
              ),
            ],
            initialStudentsOverride: [student],
          ),
        );

        expect(find.text('Not Graded'), findsOneWidget);
        expect(find.text('—'), findsWidgets);
        // M3 Target: Default scale fallback must be 'cgpa_4' ('UGC CGPA 4.00'), not 'gpa_5'.
        expect(find.text('UGC CGPA 4.00'), findsOneWidget);
      },
    );

    testWidgets(
      'T2-F10-03: AdminPromotionScreen & AdminCertificatesScreen enforce empty-roster disablement and status/type CHECKs',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        await pumpScreen(
          tester,
          const AdminPromotionScreen(
            initialDepartmentsOverride: [
              {'id': 'd1', 'code': 'CSE', 'name': 'CSE'},
            ],
            initialStudentsOverride: [],
            initialHistoryOverride: [],
          ),
        );
        expect(find.byType(UcEmptyState), findsOneWidget);
        final promoteBtn = tester.widget<UcButton>(
          find.widgetWithText(UcButton, 'Promote 0 Students'),
        );
        expect(promoteBtn.onPressed, isNull);

        expect(
          () => SupabaseService.instance.executeBatchPromotion(
            entries: const [
              {'status': 'expelled'},
            ],
            academicYear: '2026',
            actorName: 'Admin',
          ),
          throwsArgumentError,
        );

        await pumpScreen(
          tester,
          const AdminCertificatesScreen(
            initialStudentsOverride: [],
            initialCertificatesOverride: [],
          ),
        );
        final certBtn = tester.widget<UcButton>(
          find.widgetWithText(UcButton, 'Issue & Preview Certificate'),
        );
        expect(certBtn.onPressed, isNull);

        expect(
          () => SupabaseService.instance.issueCertificate({
            'type': 'invalid_cert',
            'certificate_no': 'X-1',
            'student_id': 'S-1',
            'student_name': 'Test',
          }),
          throwsArgumentError,
        );
      },
    );

    testWidgets(
      'T2-F10-04: AdminFinanceScreen rejects invalid payment input, omits Treasury Counter method, and enforces payments CHECK constraints',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await pumpScreen(tester, const AdminFinanceScreen());

        await tester.tap(find.text('Record Payment'));
        await tester.pumpAndSettle();

        // Submitting empty payer & zero amount is blocked
        await scrollAndTap(tester, find.text('Save Payment Receipt'));
        expect(
          find.text('Enter payer name and positive amount.'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        // Payment Method dropdown excludes non-schema 'Treasury Counter'
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        expect(find.text('Treasury Counter'), findsNothing);
        expect(find.text('bKash'), findsWidgets);
        expect(find.text('Nagad'), findsWidgets);
        expect(find.text('Bank Transfer'), findsWidgets);
        expect(find.text('Card'), findsWidgets);
        await tester.tap(find.text('bKash').last);
        await tester.pumpAndSettle();
        await dismissModalSheet(tester);

        // Demo guards throw StateError
        await expectLater(
          () => SupabaseService.instance.createPayment({
            'user_name': 'Nadia Rahman',
            'department_name': 'CSE',
            'type': 'student_fee',
            'amount': 5000,
            'payment_method': 'bKash',
            'status': 'Paid',
            'receipt_number': 'RCP-1001',
          }),
          throwsStateError,
        );
        await expectLater(
          () => SupabaseService.instance.createTeacherWagesBatch(const []),
          throwsStateError,
        );

        // Payments CHECK constraint validation: disallowed method throws ArgumentError
        expect(
          () => SupabaseService.normalizeAndValidatePaymentPayload({
            'user_name': 'Nadia Rahman',
            'department_name': 'CSE',
            'type': 'student_fee',
            'amount': 5000,
            'payment_method': 'CryptoWallet',
            'status': 'Paid',
          }),
          throwsArgumentError,
        );

        final normalized = SupabaseService.normalizeAndValidatePaymentPayload({
          'user_name': 'Nadia Rahman',
          'department_name': 'CSE',
          'type': 'student_fee',
          'amount': 12500,
          'payment_method': 'bKash',
          'status': 'Paid',
          'receipt_number': 'RCP-2026-01',
        });
        expect(normalized['payment_method'], 'bKash');
        expect(normalized['type'], 'student_fee');
        expect(normalized['user_name'], 'Nadia Rahman');
        expect(normalized['department_name'], 'CSE');
        expect(normalized['receipt_number'], 'RCP-2026-01');
      },
    );

    testWidgets(
      'T2-F10-05: Admin screens enforce Live Mode isolation and render across 4 responsive viewports without overflow',
      (tester) async {
        SupabaseService.instance.setLiveModeForTesting(true);

        for (final size in kResponsiveMatrixSizes) {
          setViewport(tester, size);
          await pumpScreen(tester, const AdminFinanceScreen());
          expect(tester.takeException(), isNull);
          expect(find.textContaining('Dr. Rafiqul'), findsNothing);

          await pumpScreen(tester, const AdminUsersScreen());
          expect(tester.takeException(), isNull);

          await pumpScreen(tester, const AdminRoutineScreen());
          expect(tester.takeException(), isNull);
        }

        setViewport(tester, kStandardPhoneSize);
        await pumpScreen(tester, const AdminSettingsScreen());
        await scrollAndTap(tester, find.text('Gateways'));
        expect(
          find.textContaining('UNICAMPUS_API_BASE_URL not configured'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'T2-F10-06: AdminDepartmentsScreen validates required/semester bounds and GradingEngine detects incomplete subject coverage',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        await pumpScreen(tester, const AdminDepartmentsScreen());

        await tester.tap(find.text('+ Add Department'));
        await tester.pumpAndSettle();

        // Empty code/name blocked
        await scrollAndTap(
          tester,
          find.text('Create Department & Semesters'),
        );
        expect(
          find.text('Department code and name are required.'),
          findsOneWidget,
        );
        await clearSnackBars(tester);

        // Out-of-bounds semesters (>20) rejected
        await tester.enterText(
          find.widgetWithText(TextField, 'Department Code (e.g. EEE)'),
          'ARC',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Department Name'),
          'Architecture',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Total Semesters / Terms (1–20)'),
          '25',
        );
        await scrollAndTap(
          tester,
          find.text('Create Department & Semesters'),
        );
        expect(
          find.text('Total semesters must be between 1 and 20.'),
          findsOneWidget,
        );

        // Verify incomplete subject coverage detection helper
        expect(
          GradingEngine.hasIncompleteCoverage(const [
            BdSubjectScoreEntry(
              courseCode: 'SSC-101',
              courseTitle: 'Bangla',
              totalMarks: 82,
              gpa: 5.0,
              letterGrade: 'A+',
              isGraded: true,
              credits: 0.0,
            ),
            BdSubjectScoreEntry(
              courseCode: 'SSC-107',
              courseTitle: 'English',
              totalMarks: 0,
              gpa: 0.0,
              letterGrade: 'F',
              isGraded: false,
              credits: 0.0,
            ),
          ]),
          isTrue,
        );
      },
    );
  });
}
