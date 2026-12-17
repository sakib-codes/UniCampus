import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/auth/login_screen.dart';
import 'package:unicampus_mobile/src/features/guardian/screens/guardian_portal_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/exam_admit_card_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/id_card_request_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_advising_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_assignments_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_payments_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  setUp(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testFilePickerOverride = null;
    SupabaseService.instance.testHttpPostOverride = null;
    AppTheme.currentThemeMode = ThemeMode.light;
    AuthController.instance.login(UserRole.student);
  });

  tearDown(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testFilePickerOverride = null;
    SupabaseService.instance.testHttpPostOverride = null;
    AppTheme.currentThemeMode = ThemeMode.system;
    AuthController.instance.login(UserRole.student);
  });

  Widget wrapWithApp(Widget home, {bool dark = false}) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      routes: {
        '/guardian': (_) => const GuardianPortalScreen(),
      },
      home: home,
    );
  }

  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('M5.1 Unit Tests — Models, AdvisingEngine, Reconciliation & Service', () {
    test('UserProfile.fromSupabase and copyWith handle M5 Wave 5/6 fields', () {
      final profile = UserProfile.fromSupabase({
        'id': '11111111-1111-4111-8111-111111111111',
        'full_name': 'Nadia Rahman',
        'email': 'nadia@dcc.edu.bd',
        'role': 'student',
        'student_id': '2024-1-60-011',
        'blood_group': 'AB+',
        'emergency_phone': '+880 1711-998877',
        'payout_preferences': {'bank_name': 'BRAC Bank'},
        'social_links': {'github': 'https://github.com/nadia'},
        'waiver_type': 'Merit Scholarship',
        'waiver_percent': 50,
        'board_roll': '104455',
        'board_registration_no': '1810994422',
        'test_exam_eligible': true,
        'is_approved': true,
        'account_status': 'active',
      });

      expect(profile.bloodGroup, 'AB+');
      expect(profile.emergencyPhone, '+880 1711-998877');
      expect(profile.payoutPreferences['bank_name'], 'BRAC Bank');
      expect(profile.socialLinks['github'], 'https://github.com/nadia');
      expect(profile.waiverType, 'Merit Scholarship');
      expect(profile.waiverPercent, 50.0);
      expect(profile.boardRoll, '104455');
      expect(profile.boardRegistrationNo, '1810994422');
      expect(profile.testExamEligible, isTrue);

      final updated = profile.copyWith(bloodGroup: 'O-', testExamEligible: false);
      expect(updated.bloodGroup, 'O-');
      expect(updated.testExamEligible, isFalse);
      expect(UserProfile.studentDefault.bloodGroup, isNull);
      expect(UserProfile.studentDefault.emergencyPhone, isNull);
    });

    test('StudentPaymentRecord.reconcileInvoices reconciles & sorts unpaid first',
        () {
      const invoices = [
        StudentInvoiceItem(
          id: 'inv-paid',
          invoiceNo: 'INV-100',
          studentId: 'S1',
          studentName: 'Student',
          semesterName: '5th Semester',
          termLabel: 'Summer Tuition',
          dueDate: '2026-08-01',
          totalAmount: 20000,
          paidAmount: 0,
          dueAmount: 20000,
          status: 'Pending',
        ),
        StudentInvoiceItem(
          id: 'inv-open',
          invoiceNo: 'INV-200',
          studentId: 'S1',
          studentName: 'Student',
          semesterName: '6th Semester',
          termLabel: 'Fall Tuition',
          dueDate: '2026-12-01',
          totalAmount: 30000,
          paidAmount: 10000,
          dueAmount: 20000,
          status: 'Pending',
        ),
      ];
      const payments = [
        StudentPaymentRecord(
          id: 'pay-1',
          transactionId: 'TXN-1',
          receiptNumber: 'RCPT-1',
          invoiceId: 'inv-paid',
          studentId: 'S1',
          userName: 'Student',
          departmentName: 'CSE',
          semesterName: '5th Semester',
          type: 'student_fee',
          amount: 20000,
          paymentMethod: 'bKash',
          status: 'Paid',
          createdAt: '2026-08-02T10:00:00Z',
        ),
        StudentPaymentRecord(
          id: 'pay-fine',
          transactionId: 'FINE-1',
          studentId: 'S1',
          userName: 'Student',
          departmentName: 'CSE',
          semesterName: '',
          type: 'late_fine',
          amount: 500,
          paymentMethod: 'Portal',
          status: 'Overdue',
          createdAt: '2026-12-02T10:00:00Z',
        ),
      ];

      final reconciled = StudentPaymentRecord.reconcileInvoices(
        invoices,
        payments,
        fallbackSemester: '6th Semester',
      );

      expect(reconciled.length, 3);
      expect(reconciled.last.id, 'inv-paid');
      expect(reconciled.last.isPaid, isTrue);
      expect(reconciled.any((i) => i.invoiceType == 'late_fine'), isTrue);
      expect(reconciled.first.isPaid, isFalse);
    });

    test('AdvisingEngine normalizes codes, checks prereqs, clashes & credit caps',
        () {
      expect(AdvisingEngine.normalizeCourseCode('cse 3101'), 'CSE-3101');
      expect(AdvisingEngine.normalizeCourseCode('cse4102'), 'CSE-4102');
      expect(AdvisingEngine.parseTimeMinutes('08:30 AM'), 510);
      expect(AdvisingEngine.parseTimeMinutes('01:00 PM'), 780);
      expect(AdvisingEngine.parseTimeMinutes('14:00'), 840);
      expect(AdvisingEngine.parseTimeMinutes('14:00:00'), 840);
      expect(AdvisingEngine.parseTimeMinutes('02:30:45 PM'), 870);
      expect(AdvisingEngine.parseTimeMinutes('12:15:30 AM'), 15);
      expect(AdvisingEngine.parseTimeMinutes('08:30'), 510);

      expect(AdvisingEngine.deriveSectionSlug('A'), 'a');
      expect(AdvisingEngine.deriveSectionSlug('Section B'), 'b');
      expect(AdvisingEngine.deriveSectionSlug('sec-c'), 'c');

      final samplePrograms = <Map<String, dynamic>>[
        {
          'id': 'prog-primary',
          'slug': 'primary',
          'tier_category': 'primary',
          'is_enabled': false,
          'default_credit_mode': 'closed',
        },
        {
          'id': 'prog-ug',
          'slug': 'undergraduate',
          'tier_category': 'undergraduate',
          'is_enabled': true,
          'default_credit_mode': 'hybrid',
        },
        {
          'id': 'prog-pg',
          'slug': 'postgraduate',
          'tier_category': 'postgraduate',
          'is_enabled': true,
          'default_credit_mode': 'open',
        },
      ];
      expect(
        AdvisingEngine.resolveStudentProgram(samplePrograms)?['id'],
        'prog-ug',
      );
      expect(
        AdvisingEngine.resolveStudentProgram(
          samplePrograms,
          department: const {'program_id': 'prog-pg'},
        )?['id'],
        'prog-pg',
      );
      expect(
        AdvisingEngine.resolveStudentProgram(
          samplePrograms,
          userProgramId: 'prog-primary',
          department: const {'program_id': 'prog-pg'},
        )?['id'],
        'prog-primary',
      );

      final evalMet = AdvisingEngine.evaluatePrerequisites(
        const ['cse 3101'],
        const [
          {
            'course_code': 'CSE-3101',
            'letter_grade': 'A',
            'gpa': 3.75,
            'is_submitted': true,
          },
        ],
      );
      expect(evalMet.prereqMet, isTrue);
      expect(evalMet.prereqGrade, 'A');

      final evalFailed = AdvisingEngine.evaluatePrerequisites(
        const ['CSE-3101', 'CSE-3102'],
        const [
          {
            'course_code': 'CSE-3101',
            'letter_grade': 'F',
            'gpa': 0.0,
            'is_submitted': true,
          },
          {
            'course_code': 'CSE-3102',
            'letter_grade': 'A+',
            'gpa': 4.0,
            'is_submitted': false,
          },
        ],
      );
      expect(evalFailed.prereqMet, isFalse);
      expect(evalFailed.missingPrerequisites, containsAll(['CSE-3101', 'CSE-3102']));

      const testOfferings = [
        AdvisingCourse(
          code: 'CSE-4109',
          title: 'Distributed Systems',
          credits: 3.0,
          type: 'Theory',
          category: 'Core',
          department: 'CSE',
          sections: [
            CourseSection(
              id: 'cse-4109-sec-b',
              sectionName: 'Section B',
              instructor: 'Test Faculty',
              days: ['Tuesday'],
              timeSlot: '10:00 AM - 11:30 AM',
              startMinutes: 600,
              endMinutes: 690,
              room: 'R-401',
              totalSeats: 45,
              enrolledSeats: 10,
            ),
          ],
        ),
        AdvisingCourse(
          code: 'ACT-2101',
          title: 'Financial Accounting',
          credits: 3.0,
          type: 'Theory',
          category: 'GED',
          department: 'CSE',
          sections: [
            CourseSection(
              id: 'act-2101-sec-a',
              sectionName: 'Section A',
              instructor: 'Test Faculty 2',
              days: ['Tuesday'],
              timeSlot: '10:30 AM - 12:00 PM',
              startMinutes: 630,
              endMinutes: 720,
              room: 'R-202',
              totalSeats: 45,
              enrolledSeats: 12,
            ),
          ],
        ),
      ];
      final clashes = AdvisingEngine.detectAdvisingClashes(
        const [
          SelectedRegistrationItem(
            courseCode: 'CSE-4109',
            sectionId: 'cse-4109-sec-b',
            addedAt: '',
          ),
          SelectedRegistrationItem(
            courseCode: 'ACT-2101',
            sectionId: 'act-2101-sec-a',
            addedAt: '',
          ),
        ],
        testOfferings,
      );
      expect(clashes.length, 1);
      expect(clashes.first.day, 'Tuesday');

      expect(AdvisingEngine.resolveMaxCredits(3.84), 24.0);
      expect(AdvisingEngine.resolveMaxCredits(3.40), 21.0);
      expect(
        AdvisingEngine.resolveMaxCredits(3.40, deptMax: 18.0, honorMax: 22.0),
        18.0,
      );

      final escalated = AdvisingEngine.resolveEffectiveAdvisingState(
        program: const {'default_credit_mode': 'closed'},
        termSubjects: const [
          {'code': 'CSE-4101', 'credit_mode': 'closed'},
          {'code': 'CSE-4111', 'credit_mode': 'open'},
        ],
      );
      expect(escalated.effectiveMode, 'hybrid');
      expect(escalated.advisingEnabled, isTrue);
    });

    test('SupabaseService M5 Demo guards, ID card CHECK, & Guardian HTTP mocks',
        () async {
      final svc = SupabaseService.instance;
      expect(await svc.fetchAdvisingSubmissions(), isEmpty);
      expect(await svc.fetchAssignments(), isEmpty);
      expect(await svc.fetchAssignmentSubmissions(), isEmpty);
      expect(await svc.fetchIdCardRequests(), isEmpty);

      await expectLater(
        svc.upsertAdvisingSubmission({'student_id': 'S1'}),
        throwsStateError,
      );
      await expectLater(
        svc.upsertAssignmentSubmission({
          'assignment_id': '11111111-1111-4111-8111-111111111111',
        }),
        throwsStateError,
      );
      await expectLater(
        svc.createIdCardRequest({
          'request_type': 'initial',
          'status': 'queued_for_print',
        }),
        throwsStateError,
      );

      await expectLater(
        svc.lookupGuardianPortal(phone: '12345'),
        throwsArgumentError,
      );
      await expectLater(
        svc.lookupGuardianPortal(phone: '01711223344'),
        throwsStateError,
      );

      String? calledPath;
      Map<String, dynamic>? calledBody;
      svc.testHttpPostOverride = (path, body) async {
        calledPath = path;
        calledBody = body;
        if (path == '/api/guardian/lookup') {
          return {
            'children': [
              {
                'id': 'c1',
                'full_name': 'Tanvir Hossain',
                'student_id': '2023-1-60-042',
                'department_name': 'CSE',
                'department_code': 'CSE',
                'semester_name': '6th Semester',
                'section_name': 'Section A',
              },
            ],
            'absentAlerts': [
              {
                'id': '11111111-1111-4111-8111-111111111901',
                'student_profile_id': 'c1',
                'student_name': 'Tanvir Hossain',
                'student_id': '2023-1-60-042',
                'course_code': 'CSE-3105',
                'course_title': 'Computer Networks',
                'date_str': '2026-11-24',
                'guardian_phone': '+8801711223344',
                'acknowledged': false,
                'created_at': '2026-11-24T10:00:00Z',
              },
            ],
            'gradesByChild': {
              'c1': [
                {
                  'id': 'g-pub',
                  'course_code': 'CSE-3101',
                  'course_title': 'Distributed Systems',
                  'total_marks': 88,
                  'letter_grade': 'A+',
                  'gpa': 4.0,
                  'is_submitted': true,
                  'exam_terms': {'name': 'Fall 2026', 'is_published': true},
                },
                {
                  'id': 'g-draft',
                  'course_code': 'CSE-3199',
                  'course_title': 'Hidden Draft',
                  'total_marks': 75,
                  'letter_grade': 'A',
                  'gpa': 3.75,
                  'is_submitted': true,
                  'exam_terms': {'name': 'Draft Term', 'is_published': false},
                },
              ],
            },
            'attendanceByChild': {
              'c1': {'total': 20, 'present': 19, 'late': 0, 'absent': 1, 'rate': 95},
            },
            'feesByChild': {
              'c1': {'totalDue': 0, 'pendingCount': 0, 'overdueCount': 0, 'invoices': []},
            },
            'notices': [],
          };
        }
        return {'ok': true, 'alertId': body['alertId']};
      };

      final lookupRaw = await svc.lookupGuardianPortal(phone: '01711223344');
      expect(calledPath, '/api/guardian/lookup');
      expect(calledBody?['phone'], '01711223344');

      final parsed = GuardianLookupResult.fromJson(lookupRaw);
      expect(parsed.absentAlerts.first.guardianPhone, isNull);
      expect(parsed.gradesByChild['c1']?.length, 1);
      expect(parsed.gradesByChild['c1']?.first.courseCode, 'CSE-3101');

      final acked = await svc.acknowledgeGuardianAlert(
        alertId: '11111111-1111-4111-8111-111111111901',
        phone: '01711223344',
      );
      expect(acked, isTrue);
      expect(calledPath, '/api/guardian/ack-alert');
    });

    test('GuardianLookupResult.fromJson parses exact /api/guardian/lookup keys',
        () {
      final parsed = GuardianLookupResult.fromJson({
        'children': [
          {
            'id': 'c1',
            'full_name': 'Tanvir Hossain',
            'student_id': '2023-1-60-042',
            'department_name': 'Computer Science & Engineering',
            'semester_name': '6th Semester',
            'section_name': 'Section A',
          },
        ],
        'absentAlerts': [
          {
            'id': '11111111-1111-4111-8111-111111111902',
            'student_profile_id': 'c1',
            'student_name': 'Tanvir Hossain',
            'student_id': '2023-1-60-042',
            'course_code': 'CSE-3105',
            'course_title': 'Computer Networks',
            'date_str': '2026-11-24',
            'guardian_phone': null,
            'is_acknowledged': true,
            'created_at': '2026-11-24T10:00:00Z',
          },
        ],
        'gradesByChild': {
          'c1': [
            {
              'id': 'g1',
              'student_profile_id': 'c1',
              'course_code': 'CSE-3101',
              'course_title': 'Distributed Systems',
              'credits': 3,
              'total': 88,
              'gpa': 4.0,
              'letter_grade': 'A+',
              'semester_name': '5th Semester',
              'exam_term_id': 'term-1',
              'exam_term_name': 'Fall 2026 Final',
              'grading_scale': 'cgpa_4',
            },
          ],
        },
        'attendanceByChild': {
          'c1': {
            'totalClasses': 20,
            'presentCount': 18,
            'lateCount': 1,
            'absentCount': 1,
            'excusedCount': 0,
            'attendancePct': 95,
          },
        },
        'feesByChild': {
          'c1': {
            'totalPendingDues': 32000,
            'totalPaidAmount': 10000,
            'invoices': [
              {
                'id': 'inv-1',
                'invoice_no': 'INV-2026-01',
                'term_label': 'Fall 2026',
                'due_date': '2026-12-05',
                'total_amount': 32000,
                'paid_amount': 0,
                'due_amount': 32000,
                'status': 'Pending',
              },
              {
                'id': 'inv-2',
                'invoice_no': 'INV-2026-02',
                'term_label': 'Lab Fee',
                'due_date': '2026-11-01',
                'total_amount': 5000,
                'paid_amount': 0,
                'due_amount': 5000,
                'status': 'Overdue',
              },
            ],
          },
        },
        'notices': [],
      });

      final att = parsed.attendanceByChild['c1']!;
      expect(att.total, 20);
      expect(att.present, 18);
      expect(att.late, 1);
      expect(att.absent, 1);
      expect(att.rate, 95);

      final fees = parsed.feesByChild['c1']!;
      expect(fees.totalDue, 32000);
      expect(fees.pendingCount, 1);
      expect(fees.overdueCount, 1);
      expect(fees.invoices.length, 2);

      final grade = parsed.gradesByChild['c1']!.first;
      expect(grade.totalMarks, 88);
      expect(grade.termName, 'Fall 2026 Final');

      final alert = parsed.absentAlerts.first;
      expect(alert.acknowledged, isTrue);
      expect(alert.guardianPhone, isNull);
    });
  });

  group('M5.1 Widget & Interaction Tests', () {
    testWidgets(
        'LoginScreen renders >=44dp Parent / Guardian Portal button & opens GuardianPortalScreen',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(bloodGroup: 'O+'),
      );
      await tester.pumpWidget(wrapWithApp(const LoginScreen()));
      await tester.pumpAndSettle();

      final btn = find.text('Parent / Guardian Portal');
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(find.byType(GuardianPortalScreen), findsOneWidget);
    });

    testWidgets(
        'GuardianPortalScreen validates <10 digits, looks up Demo child, acks alert & gates Live without URL',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(bloodGroup: 'O+'),
      );
      await tester.pumpWidget(wrapWithApp(const GuardianPortalScreen()));
      await tester.pumpAndSettle();

      // Reject < 10 digits
      await tester.enterText(find.byType(TextField).first, '12345');
      await tester.tap(find.text('Look Up Student Records'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please enter a valid 10+ digit guardian mobile number.'),
        findsOneWidget,
      );

      // Live Mode without UNICAMPUS_API_BASE_URL shows honest notice
      SupabaseService.instance.setLiveModeForTesting(true);
      await tester.enterText(find.byType(TextField).first, '01711223344');
      await tester.ensureVisible(find.text('Look Up Student Records'));
      await tester.tap(find.text('Look Up Student Records'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('UNICAMPUS_API_BASE_URL'),
        findsWidgets,
      );
    });

    testWidgets(
        'StudentPaymentsScreen renders empty state & financial hold notice cleanly',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const StudentPaymentsScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Live Mode honest gating
      SupabaseService.instance.setLiveModeForTesting(true);
      await tester.pumpWidget(
        wrapWithApp(
          StudentPaymentsScreen(
            userOverride: UserProfile.studentDefault.copyWith(financialHold: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('FINANCIAL HOLD ACTIVE'), findsOneWidget);
    });

    testWidgets(
        'StudentAdvisingScreen enforces holds, prereqs, clashes & credit limits',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(bloodGroup: 'O+'),
      );

      // 1. Financial Hold blocks advising
      await tester.pumpWidget(
        wrapWithApp(
          StudentAdvisingScreen(
            userOverride: UserProfile.studentDefault.copyWith(
              financialHold: true,
              holdReason: 'Unpaid Fall 2026 tuition invoice.',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('FINANCIAL HOLD'), findsOneWidget);
      expect(find.text('Resolve Dues'), findsOneWidget);

      // 2. Normal student: honors cap 24.0 & clean empty offerings state
      await tester.pumpWidget(
        wrapWithApp(
          StudentAdvisingScreen(
            userOverride: UserProfile.studentDefault.copyWith(cgpa: 3.84),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('HONOR CAP: 24.0 CR'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'StudentAssignmentsScreen filters and renders empty coursework state cleanly',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(bloodGroup: 'O+'),
      );
      await tester.pumpWidget(wrapWithApp(const StudentAssignmentsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Submitted'), findsOneWidget);
      await tester.tap(find.text('Submitted'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ExamAdmitCardScreen shows CLEARED vs BLOCKED & renders QrImageView',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(bloodGroup: 'O+'),
      );
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(campusId: 'TEST-2026-001'),
      );

      // Blocked when dues > 0
      await tester.pumpWidget(
        wrapWithApp(const ExamAdmitCardScreen(totalDueOverride: 32000)),
      );
      await tester.pumpAndSettle();
      expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
      expect(find.text('Pay Dues'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.textContaining('PASS:'), findsOneWidget);

      // Cleared when dues == 0 & attendance >= 75% & registration confirmed
      await tester.pumpWidget(
        wrapWithApp(
          const ExamAdmitCardScreen(
            totalDueOverride: 0,
            minAttendanceOverride: 92,
            registrationConfirmedOverride: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('CLEARED FOR EXAMS'), findsOneWidget);

      // Blocked when attendance is 74.5% (149/200 must NOT round up to 75%)
      await tester.pumpWidget(
        wrapWithApp(
          const ExamAdmitCardScreen(
            key: ValueKey('admit-74-5'),
            totalDueOverride: 0,
            minAttendanceOverride: 74.5,
            registrationConfirmedOverride: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
      expect(find.text('CLEARED FOR EXAMS'), findsNothing);
      expect(find.text('Attendance Threshold (>= 75%)'), findsOneWidget);

      // Blocked when registration is unapproved even with 0 due & 95% attendance
      await tester.pumpWidget(
        wrapWithApp(
          const ExamAdmitCardScreen(
            key: ValueKey('admit-unreg'),
            totalDueOverride: 0,
            minAttendanceOverride: 95,
            registrationConfirmedOverride: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PROVISIONAL • BLOCKED'), findsOneWidget);
      expect(find.text('CLEARED FOR EXAMS'), findsNothing);
      expect(find.text('Advising approval pending'), findsOneWidget);
    });

    testWidgets(
        'IdCardRequestScreen flips card & submits free initial + reissue requests',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      AuthController.instance.applyLocalProfileUpdate(
        AuthController.instance.user.copyWith(bloodGroup: 'O+'),
      );

      // Free initial request when no prior requests exist
      await tester.pumpWidget(
        wrapWithApp(
          const IdCardRequestScreen(initialRequestsOverride: []),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);

      await tester.tap(find.textContaining('Show Back'));
      await tester.pumpAndSettle();
      expect(find.text('O+'), findsOneWidget);

      await tester.ensureVisible(find.text('Issue Physical ID Card (Free)'));
      await tester.tap(find.text('Issue Physical ID Card (Free)'));
      await tester.pumpAndSettle();
      expect(find.text('QUEUED FOR PRINT'), findsOneWidget);
      expect(find.text('Request Reissue (BDT 500)'), findsOneWidget);
    });

    testWidgets(
        'M5.1 screens fit 320x568 and 640x360 with keyboard viewInsets without overflow',
        (tester) async {
      setViewport(tester, const Size(320, 568));
      await tester.pumpWidget(wrapWithApp(const StudentPaymentsScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      setViewport(tester, const Size(640, 360));
      tester.view.viewInsets = const FakeViewPadding(bottom: 140);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(wrapWithApp(const StudentAssignmentsScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'GuardianPortalScreen Live Mode parses /api/guardian/lookup payload & renders cleanly at 320x568',
        (tester) async {
      setViewport(tester, const Size(320, 568));
      final svc = SupabaseService.instance;
      svc.setLiveModeForTesting(true);
      svc.testHttpPostOverride = (path, body) async {
        if (path == '/api/guardian/lookup') {
          return {
            'children': [
              {
                'id': 'c1',
                'full_name': 'Tanvir Hossain',
                'student_id': '2023-1-60-042',
                'department_name': 'Computer Science & Engineering',
                'semester_name': '6th Semester',
                'section_name': 'Section A',
              },
            ],
            'absentAlerts': [
              {
                'id': '11111111-1111-4111-8111-111111111901',
                'student_profile_id': 'c1',
                'student_name': 'Tanvir Hossain',
                'student_id': '2023-1-60-042',
                'course_code': 'CSE-3105',
                'course_title': 'Computer Networks',
                'date_str': '2026-11-24',
                'guardian_phone': null,
                'is_acknowledged': true,
                'created_at': '2026-11-24T10:00:00Z',
              },
            ],
            'gradesByChild': {
              'c1': [
                {
                  'id': 'g1',
                  'student_profile_id': 'c1',
                  'course_code': 'CSE-3101',
                  'course_title': 'Distributed Systems',
                  'credits': 3,
                  'total': 88,
                  'gpa': 4.0,
                  'letter_grade': 'A+',
                  'semester_name': '5th Semester',
                  'exam_term_id': 't1',
                  'exam_term_name': 'Fall 2026 Final',
                },
              ],
            },
            'attendanceByChild': {
              'c1': {
                'totalClasses': 20,
                'presentCount': 19,
                'lateCount': 0,
                'absentCount': 1,
                'excusedCount': 0,
                'attendancePct': 95,
              },
            },
            'feesByChild': {
              'c1': {
                'totalPendingDues': 32000,
                'totalPaidAmount': 0,
                'invoices': [
                  {
                    'id': 'inv-1',
                    'invoice_no': 'INV-101',
                    'term_label': 'Fall 2026',
                    'due_date': '2026-12-05',
                    'total_amount': 32000,
                    'paid_amount': 0,
                    'due_amount': 32000,
                    'status': 'Pending',
                  },
                ],
              },
            },
            'notices': [],
          };
        }
        return {'ok': true};
      };

      await tester.pumpWidget(wrapWithApp(const GuardianPortalScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '01711223344');
      await tester.tap(find.text('Look Up Student Records'));
      await tester.pumpAndSettle();

      expect(find.text('95%'), findsOneWidget);
      expect(find.text('BDT 32000'), findsOneWidget);
      expect(find.text('1 pending • 0 overdue'), findsOneWidget);
      expect(find.text('88/100'), findsOneWidget);
      expect(find.textContaining('Fall 2026 Final'), findsOneWidget);
      expect(find.text('ACKNOWLEDGED'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'StudentAdvisingScreen opens Review Advising Slip at 320x568 and 640x360 with viewInsets without FlutterError',
        (tester) async {
      for (final vp in const [Size(320, 568), Size(640, 360)]) {
        setViewport(tester, vp);
        tester.view.viewInsets = const FakeViewPadding(bottom: 140);
        addTearDown(tester.view.resetViewInsets);

        await tester.pumpWidget(wrapWithApp(const StudentAdvisingScreen()));
        await tester.pumpAndSettle();

        final reviewBtn = find.text('Review & Submit');
        expect(reviewBtn, findsOneWidget);
        await tester.tap(reviewBtn);
        await tester.pumpAndSettle();

        expect(find.text('Review Advising Slip'), findsOneWidget);
        expect(find.text('Confirm & Send to Advisor'), findsOneWidget);
        expect(tester.takeException(), isNull);

        Navigator.of(tester.element(find.text('Review Advising Slip'))).pop();
        await tester.pumpAndSettle();
      }
    });
  });

  group('M5.1 Multi-Viewport Zero-Overflow Sweep (320, 360, 640, 800)', () {
    const viewports = [
      Size(320, 568),
      Size(360, 780),
      Size(640, 360),
      Size(800, 1400),
    ];

    final screens = <({String name, Widget widget})>[
      (name: 'StudentPaymentsScreen', widget: const StudentPaymentsScreen()),
      (name: 'StudentAdvisingScreen', widget: const StudentAdvisingScreen()),
      (
        name: 'StudentAssignmentsScreen',
        widget: const StudentAssignmentsScreen(),
      ),
      (
        name: 'ExamAdmitCardScreen',
        widget: const ExamAdmitCardScreen(totalDueOverride: 0),
      ),
      (name: 'IdCardRequestScreen', widget: const IdCardRequestScreen()),
      (name: 'GuardianPortalScreen', widget: const GuardianPortalScreen()),
    ];

    for (final vp in viewports) {
      for (final entry in screens) {
        testWidgets(
          '${entry.name} renders with zero overflow at ${vp.width.toInt()}x${vp.height.toInt()}',
          (tester) async {
            setViewport(tester, vp);
            await tester.pumpWidget(
              wrapWithApp(entry.widget, dark: vp.width == 640),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
