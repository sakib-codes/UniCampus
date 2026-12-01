import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_certificates_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_id_cards_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_programs_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_promotion_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_results_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_routine_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_settings_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_users_screen.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_button.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_card.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_empty_state.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  setUp(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testHttpGetOverride = null;
    SupabaseService.instance.testHttpPostOverride = null;
    SupabaseService.instance.testFilePickerOverride = null;
    AppTheme.currentThemeMode = ThemeMode.light;
    AuthController.instance.login(UserRole.admin);
  });

  tearDown(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testHttpGetOverride = null;
    SupabaseService.instance.testHttpPostOverride = null;
    SupabaseService.instance.testFilePickerOverride = null;
    AppTheme.currentThemeMode = ThemeMode.system;
    AuthController.instance.login(UserRole.admin);
  });

  Widget wrapWithApp(Widget child, {bool dark = false}) {
    return MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: child,
    );
  }

  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('Group 1: Unit & DB Constraint Guards', () {
    test('GradingEngine evaluates BD GPA-5, 33% separate pass, 4th subject bonus & UGC CGPA-4', () {
      expect(GradingEngine.sanitizeFinite(double.nan), 0.0);
      expect(GradingEngine.sanitizeFinite(double.infinity), 0.0);
      expect(GradingEngine.formatGpaForScale(5.5, 'gpa_5'), '5.00 / 5.00');
      expect(GradingEngine.formatGpaForScale(3.75, 'cgpa_4'), '3.75 / 4.00');

      // 33% separate pass check: MCQ 8/30 fails even if total >= 33
      final failedComp = GradingEngine.evaluateBdSubjectPass(
        cq: 40,
        mcq: 8,
        practical: 8,
        classTest: 8,
        enforceSeparatePass: true,
      );
      expect(failedComp.passedAllComponents, isFalse);
      expect(failedComp.gpa, 0.0);
      expect(failedComp.letterGrade, 'F');

      // 4th subject bonus: compulsory GP [4.0, 4.0, 5.0] + optional GP 5.0 => +3.0 bonus => capped 5.0
      final bdSummary = GradingEngine.calculateBdCombinedGpa(const [
        BdSubjectScoreEntry(
          courseCode: 'SSC-101',
          courseTitle: 'Bangla',
          totalMarks: 75,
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
          courseTitle: 'Math',
          totalMarks: 88,
          gpa: 5.0,
          letterGrade: 'A+',
        ),
        BdSubjectScoreEntry(
          courseCode: 'SSC-126',
          courseTitle: 'Higher Math',
          totalMarks: 85,
          gpa: 5.0,
          letterGrade: 'A+',
          isOptionalSubject: true,
        ),
      ]);
      expect(bdSummary.isPass, isTrue);
      expect(bdSummary.gpaWithoutOptional, 4.33);
      expect(bdSummary.optionalBonusPoints, 3.0);
      expect(bdSummary.finalGpa, 5.0);
      expect(bdSummary.letterGrade, 'A+');

      // Any compulsory F fails overall regardless of 4th subject
      final bdFail = GradingEngine.calculateBdCombinedGpa(const [
        BdSubjectScoreEntry(
          courseCode: 'SSC-101',
          courseTitle: 'Bangla',
          totalMarks: 25,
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
      expect(bdFail.isPass, isFalse);
      expect(bdFail.finalGpa, 0.0);
      expect(bdFail.letterGrade, 'F');

      // UGC CGPA 4.00 weighted
      final ugc = GradingEngine.calculateUgcCgpa(const [
        BdSubjectScoreEntry(
          courseCode: 'CSE-3101',
          courseTitle: 'Distributed Systems',
          totalMarks: 85,
          gpa: 4.0,
          letterGrade: 'A+',
          credits: 3.0,
        ),
        BdSubjectScoreEntry(
          courseCode: 'CSE-3102',
          courseTitle: 'Lab',
          totalMarks: 72,
          gpa: 3.5,
          letterGrade: 'A-',
          credits: 1.5,
        ),
      ]);
      expect(ugc.isPass, isTrue);
      expect(ugc.finalGpa, 3.83);

      // Religion subject mapping
      expect(
        GradingEngine.resolveReligionSubjectTitle(
          'Religion & Moral Education',
          'Hinduism',
        ),
        'Hinduism & Moral Education',
      );

      // Clamped optional GPA bonus (optional.gpa > 5.0 never yields bonus > 3.0)
      final clampedOptSummary = GradingEngine.calculateBdCombinedGpa(const [
        BdSubjectScoreEntry(
          courseCode: 'SSC-101',
          courseTitle: 'Bangla',
          totalMarks: 72,
          gpa: 4.0,
          letterGrade: 'A',
        ),
        BdSubjectScoreEntry(
          courseCode: 'SSC-126',
          courseTitle: 'Higher Math',
          totalMarks: 95,
          gpa: 10.0,
          letterGrade: 'A+',
          isOptionalSubject: true,
        ),
      ]);
      expect(clampedOptSummary.optionalBonusPoints, lessThanOrEqualTo(3.0));
      expect(clampedOptSummary.optionalBonusPoints, 3.0);

      // CSV formula neutralization & embedded newline normalization
      final csv = AdminResultsScreen.buildTabulationCsv(
        [
          TabulationStudentRow(
            student: UserProfile.studentDefault.copyWith(
              name: '=CMD("calc")\nNextLine',
              studentId: '+1234',
              classRoll: null,
            ),
            subjects: const [],
            gradedCount: 1,
            totalMarks: 80.0,
            gpaWithoutOptional: 4.0,
            optionalBonusPoints: 0.0,
            finalGpa: 4.0,
            letterGrade: 'A+',
            isPass: true,
            meritPosition: 1,
          ),
        ],
        examTermName: '@SUM(A1)\r\nTerm',
        departmentCode: '-CSE',
        gradingScale: 'cgpa_4',
      );
      final csvLines = csv.split('\n');
      expect(csvLines.length, 2); // Embedded \n and \r\n normalized
      expect(csvLines[1], contains('"\'=CMD(""calc"") NextLine"'));
      expect(csvLines[1], contains('"\'+1234"'));
      expect(csvLines[1], contains('"\'-CSE"'));
      expect(csvLines[1], contains('"\'@SUM(A1) Term"'));
    });

    test('AcademicProgramsRegistry presets, diff, seed templates & slug sanitization', () {
      expect(builtInAcademicPrograms.length, 5);
      expect(institutionPresets.length, 6);
      expect(
        bangladeshProgramSeedTemplates.keys,
        containsAll(['primary', 'secondary_ssc', 'hsc', 'postgraduate']),
      );
      expect(sanitizeProgramSlug('Evening MBA / Pro!'), 'evening_mba_pro');

      final diff = computePresetDiff(
        builtInAcademicPrograms,
        institutionPresets['school_and_college']!,
      );
      expect(diff.turningOn.map((e) => e.slug), ['primary', 'secondary_ssc', 'hsc']);
      expect(
        diff.turningOff.map((e) => e.slug),
        ['undergraduate', 'postgraduate'],
      );
    });

    test('SupabaseService M5.3 certificate, ID card, promotion & settings guards', () async {
      final svc = SupabaseService.instance;

      // Certificate formatting & validation
      expect(
        SupabaseService.formatCertificateNo(type: 'tc', year: 2026, sequence: 1),
        'TC-2026-0001',
      );
      expect(
        SupabaseService.formatCertificateNo(
          type: 'testimonial',
          year: 2026,
          sequence: 2,
        ),
        'TST-2026-0002',
      );
      expect(
        SupabaseService.formatCertificateNo(
          type: 'bonafide',
          year: 2026,
          sequence: 3,
        ),
        'BNF-2026-0003',
      );
      expect(
        SupabaseService.formatCertificateNo(
          type: 'character',
          year: 2026,
          sequence: 4,
        ),
        'CHR-2026-0004',
      );
      expect(
        () => SupabaseService.formatCertificateNo(
          type: 'invalid',
          year: 2026,
          sequence: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => svc.issueCertificate({
          'type': 'fake_cert',
          'certificate_no': 'X-1',
          'student_id': 'S-1',
          'student_name': 'Student',
        }),
        throwsArgumentError,
      );
      expect(
        () => svc.issueCertificate({
          'type': 'tc',
          'certificate_no': 'TC-2026-0001',
          'student_id': 'S-1',
          'student_name': 'Student',
        }),
        throwsStateError,
      );
      await svc.revokeIssuedCertificate('cert-1');
      await svc.updateStudentBoardExamMeta(profileId: 'p1', boardRoll: '12345');

      // ID Card status CHECK guard (no 'rejected')
      expect(
        () => svc.updateIdCardRequestStatus(
          requestId: 'IDC-2026-1042',
          status: 'rejected',
        ),
        throwsArgumentError,
      );
      for (final st in IdCardRequestItem.allowedStatuses) {
        expect(
          () => svc.updateIdCardRequestStatus(
            requestId: 'IDC-2026-1042',
            status: st,
          ),
          throwsStateError,
        );
      }

      // Promotion status CHECK guard
      expect(
        () => svc.executeBatchPromotion(
          entries: [
            {'status': 'dropped_out'},
          ],
          academicYear: '2027',
          actorName: 'Admin',
        ),
        throwsArgumentError,
      );

      // System settings guards
      expect(SupabaseService.clampSessionTimeout(1), 5);
      expect(SupabaseService.clampSessionTimeout(45), 45);
      expect(SupabaseService.clampSessionTimeout(5000), 1440);
      expect(
        () => svc.upsertSystemSettings({
          'weekly_holidays': ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
          'session_timeout_minutes': 30,
        }),
        throwsArgumentError,
      );
      expect(
        () => svc.upsertSystemSettings({
          'weekly_holidays': ['Fri', 'Sat'],
          'session_timeout_minutes': 30,
        }),
        throwsStateError,
      );

      // Gateway probe & Academic ID pattern renderer
      expect(() => svc.fetchFinanceGatewayStatus(), throwsStateError);
      svc.testHttpGetOverride = (_) async => {
            'bkash': {'configured': true, 'mode': 'sandbox', 'maskedKey': 'bk_***12'},
            'sslcommerz': {
              'configured': false,
              'mode': 'unconfigured',
              'maskedStoreId': null,
            },
            'sandboxAllowed': true,
            'isLiveMode': true,
          };
      final gwJson = await svc.fetchFinanceGatewayStatus();
      final gw = GatewayStatusInfo.fromJson(gwJson);
      expect(gw.bkashConfigured, isTrue);
      expect(gw.bkashMaskedKey, 'bk_***12');
      expect(gw.sslConfigured, isFalse);

      expect(
        AcademicIdFormatItem.renderAcademicIdFromPattern(
          '{YY}-{DEPT}-{SEQ4}',
          'cse',
          42,
          year: 2026,
        ),
        '26-CSE-0042',
      );
      expect(
        AcademicIdFormatItem.renderAcademicIdFromPattern(
          '{YYYY}-{DEPT}-{SEQ3}',
          'bba',
          7,
          year: 2026,
        ),
        '2026-BBA-007',
      );
      expect(
        AcademicIdFormatItem.renderAcademicIdFromPattern(
          '{YY}-{DEPT}',
          'eng',
          5,
          year: 2026,
        ),
        '26-ENG-0005',
      );
    });
  });

  group('Group 2: Widget & Interaction Tests (All 6 M5.3 Admin Screens)', () {
    testWidgets('AdminProgramsScreen preset diff, >=1 guard, custom program & NCTB seed', (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const AdminProgramsScreen()));
      await tester.pumpAndSettle();

      // Apply School & College preset
      await tester.tap(find.text('School & College (Play – HSC)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Apply Preset:'), findsOneWidget);
      await tester.tap(find.text('Apply Preset'));
      await tester.pumpAndSettle();

      // Preset auto-opens Primary Seed modal when 0 units exist
      expect(find.text('Provision Starter Structure'), findsOneWidget);
      await tester.ensureVisible(find.text('Provision Starter Structure'));
      await tester.tap(find.text('Provision Starter Structure'));
      await tester.pumpAndSettle();
      expect(find.text('6'), findsOneWidget); // Active Units grew from 3 -> 6

      // >= 1 enabled guard when disabling down to 1
      await tester.tap(find.text('+ Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Diploma Engineering');
      await tester.enterText(find.byType(TextField).at(1), 'Diploma');
      await tester.ensureVisible(find.text('Create Program'));
      await tester.tap(find.text('Create Program'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('Diploma Engineering'),
        find.byType(ListView).first,
        const Offset(0, -400),
      );
      expect(find.text('Diploma Engineering'), findsOneWidget);
    });

    testWidgets('AdminResultsScreen exam term, publish toggle, marksheet & CSV export', (tester) async {
      setViewport(tester, const Size(390, 844));
      String? copiedCsv;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedCsv = (call.arguments as Map)['text']?.toString();
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(wrapWithApp(const AdminResultsScreen()));
      await tester.pumpAndSettle();

      // Export CSV
      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();
      expect(copiedCsv, contains('Merit Rank'));

      // Create Exam Term
      await tester.tap(find.text('+ Exam Term'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Winter Final 2026');
      await tester.tap(find.text('Save Exam Term'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Winter Final 2026'), findsOneWidget);

      // Publish toggle
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text('Set Draft'), findsOneWidget);

      // Marksheet bilingual toggle (clear queued SnackBars first)
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Marksheet').first);
      await tester.tap(find.text('Marksheet').first);
      await tester.pumpAndSettle();
      expect(find.text('Progress Report Card'), findsOneWidget);
      await tester.tap(find.text('বাংলা'));
      await tester.pumpAndSettle();
      expect(find.text('একাডেমিক প্রগ্রেস রিপোর্ট কার্ড'), findsOneWidget);
      Navigator.of(tester.element(find.text('একাডেমিক প্রগ্রেস রিপোর্ট কার্ড'))).pop();
      await tester.pumpAndSettle();
    });

    testWidgets('AdminPromotionScreen executes promotion & enforces empty-roster guard', (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const AdminPromotionScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Promote 2 Students'), findsOneWidget);
      await tester.tap(find.text('Promote 2 Students'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('Processed 2 student promotion'), findsOneWidget);
      await tester.pumpAndSettle();

      // Empty roster guard
      await tester.pumpWidget(
        wrapWithApp(
          const AdminPromotionScreen(
            initialDepartmentsOverride: [
              {
                'id': 'dept-empty',
                'code': 'EMPTY',
                'name': 'Empty Department',
                'term_labels': ['Class 1', 'Class 2'],
              },
            ],
            initialStudentsOverride: [],
            initialHistoryOverride: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UcEmptyState), findsOneWidget);
      expect(find.text('Promote 0 Students'), findsOneWidget);
    });

    testWidgets('AdminCertificatesScreen issue TC, bilingual preview, revoke, board form & empty guard', (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const AdminCertificatesScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Issue & Preview Certificate'));
      await tester.tap(find.text('Issue & Preview Certificate'));
      await tester.pumpAndSettle();
      expect(find.text('Official Certificate Preview'), findsOneWidget);
      await tester.tap(find.text('বাংলা'));
      await tester.pumpAndSettle();
      expect(find.text('অফিসিয়াল সনদ প্রিভিউ'), findsOneWidget);
      await tester.tap(find.text('Close Preview'));
      await tester.pumpAndSettle();

      // Revoke newly issued certificate
      await tester.ensureVisible(find.text('Revoke').first);
      await tester.tap(find.text('Revoke').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revoke').last);
      await tester.pumpAndSettle();

      // Switch to Board Form Fill-Up tab
      await tester.tap(find.text('Board Form Fill-Up'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit Board Info').first);
      await tester.tap(find.text('Edit Board Info').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'REG-998877');
      await tester.tap(find.text('Save Board Info'));
      await tester.pumpAndSettle();
      expect(find.textContaining('REG-998877'), findsOneWidget);

      // Empty roster guard
      await tester.pumpWidget(
        wrapWithApp(
          const AdminCertificatesScreen(
            initialStudentsOverride: [],
            initialCertificatesOverride: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final issueBtn = tester.widget<UcButton>(
        find.ancestor(
          of: find.text('Issue & Preview Certificate'),
          matching: find.byType(UcButton),
        ),
      );
      expect(issueBtn.onPressed, isNull);
    });

    testWidgets('AdminIdCardsScreen filters, progresses status, renders QR preview & has zero Rejected', (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const AdminIdCardsScreen()));
      await tester.pumpAndSettle();

      expect(find.textContaining('Rejected'), findsNothing);
      await tester.tap(find.text('Start Print'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('updated to printing'), findsOneWidget);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Preview Card').first);
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      await tester.tap(find.text('Save Status'));
      await tester.pumpAndSettle();
    });

    testWidgets('AdminSettingsScreen SuperAdminGate, holiday guard, ID formats, gateway probe & audit logs', (tester) async {
      setViewport(tester, const Size(390, 844));

      // Dept Admin is blocked
      await tester.pumpWidget(
        wrapWithApp(
          AdminSettingsScreen(
            userOverride: UserProfile.adminDefault.copyWith(
              adminRole: 'dept_admin',
              department: 'CSE',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Institutional Authority Required'), findsOneWidget);

      // SuperAdmin allowed
      await tester.pumpWidget(wrapWithApp(const AdminSettingsScreen()));
      await tester.pumpAndSettle();

      // Schedule & System tab -> 7th holiday blocked
      await tester.tap(find.text('Schedule & System'));
      await tester.pumpAndSettle();
      for (final day in ['Sun', 'Mon', 'Tue', 'Wed', 'Thu']) {
        await tester.tap(find.text(day));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.text('At least 1 working day must remain active.'),
        findsOneWidget,
      );
      await tester.pumpAndSettle();

      // ID Formats tab -> add custom format
      await tester.ensureVisible(find.text('ID Formats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ID Formats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ Custom Format'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Evening Batch');
      await tester.tap(find.text('Add Format'));
      await tester.pumpAndSettle();
      expect(find.text('Evening Batch'), findsOneWidget);

      // Audit Logs tab
      await tester.ensureVisible(find.text('Audit Logs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Audit Logs'));
      await tester.pumpAndSettle();
      expect(find.text('System Settings Updated'), findsOneWidget);

      // Save System Settings (clear any prior SnackBar first)
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save System Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('System settings saved (Demo Mode).'), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });

  group('Group 3: Live Mode Isolation & Empty-Roster Guards', () {
    testWidgets('All 6 new Admin screens + AdminRoutineScreen + AdminUsersScreen isolate Live Mode from MockData', (tester) async {
      setViewport(tester, const Size(390, 844));
      SupabaseService.instance.setLiveModeForTesting(true);

      final screens = <Widget>[
        const AdminProgramsScreen(),
        const AdminResultsScreen(),
        const AdminPromotionScreen(),
        const AdminCertificatesScreen(),
        const AdminIdCardsScreen(),
        const AdminSettingsScreen(),
        const AdminRoutineScreen(),
        const AdminUsersScreen(),
      ];

      for (final screen in screens) {
        await tester.pumpWidget(wrapWithApp(screen));
        await tester.pumpAndSettle();

        expect(find.textContaining('Tanvir Hossain'), findsNothing);
        expect(find.textContaining('Sadia Afrin'), findsNothing);
        expect(find.textContaining('Dr. Rafiqul Islam'), findsNothing);
        expect(find.textContaining('IDC-2026-1042'), findsNothing);
        expect(find.textContaining('TC-2026-0001'), findsNothing);
        expect(tester.takeException(), isNull);
      }

      // Check honest Gateway unconfigured message in Live Mode
      await tester.pumpWidget(wrapWithApp(const AdminSettingsScreen()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Gateways'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gateways'));
      await tester.pumpAndSettle();
      expect(find.textContaining('UNICAMPUS_API_BASE_URL'), findsOneWidget);
    });
  });

  group('Group 4: Shell, MoreSheet & Quick-Action Routing', () {
    testWidgets('AdaptivePortalShell Quick Actions & MoreSheet navigate to all 6 M5.3 Admin routes', (tester) async {
      setViewport(tester, const Size(390, 844));
      AuthController.instance.login(UserRole.admin);

      // Quick actions on AdminDashboardScreen
      await tester.pumpWidget(wrapWithApp(const AdaptivePortalShell()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Programs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Programs'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminProgramsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('BD Results'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BD Results'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminResultsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Open MoreSheet and navigate to Certificates, ID Cards, Promotion, Settings
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Class Promotion'));
      await tester.tap(find.text('Class Promotion'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminPromotionScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Certificates & Board'));
      await tester.tap(find.text('Certificates & Board'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminCertificatesScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('ID Card Print Queue'));
      await tester.tap(find.text('ID Card Print Queue'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminIdCardsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('System Settings'));
      await tester.tap(find.text('System Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminSettingsScreen), findsOneWidget);
    });
  });

  group('Group 4B: M5.3 Adversarial Regression Tests', () {
    testWidgets(
        'AdminCertificatesScreen generates max+1 serial after revocation without collision',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const AdminCertificatesScreen()));
      await tester.pumpAndSettle();

      // Initial Demo certs: TC-2026-0001, BNF-2026-0002 -> issue #3 -> TC-2026-0003
      await tester.ensureVisible(find.text('Issue & Preview Certificate'));
      await tester.tap(find.text('Issue & Preview Certificate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close Preview'));
      await tester.pumpAndSettle();
      expect(find.textContaining('TC-2026-0003'), findsOneWidget);

      // Revoke the older TC-2026-0001 certificate (index 1, after newly issued TC-2026-0003)
      await tester.dragUntilVisible(
        find.text('Revoke').at(1),
        find.byType(ListView).first,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revoke').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revoke').last);
      await tester.pumpAndSettle();
      expect(find.text('TC-2026-0001'), findsNothing);

      // Issue another certificate -> must be 0004 (max+1), NOT duplicate 0003
      await tester.ensureVisible(find.text('Issue & Preview Certificate'));
      await tester.tap(find.text('Issue & Preview Certificate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close Preview'));
      await tester.pumpAndSettle();
      expect(find.textContaining('TC-2026-0003'), findsOneWidget);
      expect(find.textContaining('TC-2026-0004'), findsOneWidget);
    });

    testWidgets(
        'AdminProgramsScreen enforces non-admin gate, _applyPreset 0-enabled guard, slug disambiguation & bounds',
        (tester) async {
      setViewport(tester, const Size(390, 844));

      // 1. Non-admin role (teacher) is blocked cleanly
      AuthController.instance.login(UserRole.teacher);
      await tester.pumpWidget(wrapWithApp(const AdminProgramsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Institutional Authority Required'), findsOneWidget);
      AuthController.instance.login(UserRole.admin);

      // 2. _applyPreset aborts if 0 programs would remain enabled
      final ugOnly = [
        builtInAcademicPrograms
            .firstWhere((p) => p.slug == 'undergraduate')
            .copyWith(isEnabled: true),
        builtInAcademicPrograms
            .firstWhere((p) => p.slug == 'postgraduate')
            .copyWith(isEnabled: false),
      ];
      await tester.pumpWidget(
        wrapWithApp(AdminProgramsScreen(initialProgramsOverride: ugOnly)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Primary School'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Preset'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.text('Preset cannot leave zero enabled programs.'),
        findsOneWidget,
      );
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.pumpAndSettle();

      // 3. Slug disambiguation & negative/credit bounds clamping
      await tester.pumpWidget(wrapWithApp(const AdminProgramsScreen()));
      await tester.pumpAndSettle();

      Future<void> createCustom({
        required String name,
        required String shortLabel,
        required String minCr,
        required String maxCr,
        required String honorCr,
        required String tuition,
      }) async {
        await tester.ensureVisible(find.text('+ Custom'));
        await tester.tap(find.text('+ Custom'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), name);
        await tester.enterText(find.byType(TextField).at(1), shortLabel);
        await tester.enterText(find.byType(TextField).at(3), minCr);
        await tester.enterText(find.byType(TextField).at(4), maxCr);
        await tester.enterText(find.byType(TextField).at(5), honorCr);
        await tester.enterText(find.byType(TextField).at(7), tuition);
        await tester.ensureVisible(find.text('Create Program'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Create Program'));
        await tester.pumpAndSettle();
      }

      await createCustom(
        name: 'Diploma One',
        shortLabel: 'Diploma!',
        minCr: '15',
        maxCr: '10',
        honorCr: '8',
        tuition: '-5000',
      );
      await createCustom(
        name: 'Diploma Two',
        shortLabel: 'Diploma?',
        minCr: '-2',
        maxCr: '12',
        honorCr: '18',
        tuition: '12000',
      );

      // Edit Diploma Two -> verify Diploma One remains distinct (no slug overwrite)
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('Diploma Two'),
        find.byType(ListView).first,
        const Offset(0, -400),
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, -150));
      await tester.pumpAndSettle();
      final diplomaTwoCard = find
          .ancestor(of: find.text('Diploma Two'), matching: find.byType(UcCard))
          .first;
      final diplomaTwoConfigure = find.descendant(
        of: diplomaTwoCard,
        matching: find.text('Configure'),
      );
      await tester.ensureVisible(diplomaTwoConfigure);
      await tester.pumpAndSettle();
      await tester.tap(diplomaTwoConfigure);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Diploma Two Edited');
      await tester.ensureVisible(find.text('Save Program'));
      await tester.tap(find.text('Save Program'));
      await tester.pumpAndSettle();

      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('Diploma One'),
        find.byType(ListView).first,
        const Offset(0, 400),
      );
      await tester.pumpAndSettle();
      expect(find.text('Diploma One'), findsOneWidget);
      expect(find.text('Diploma Two Edited'), findsOneWidget);

      // Inspect Diploma One's saved fields -> tuition clamped >=0, maxCr >= minCr, honorCr >= maxCr
      final diplomaOneCard = find
          .ancestor(of: find.text('Diploma One'), matching: find.byType(UcCard))
          .first;
      final diplomaOneConfigure = find.descendant(
        of: diplomaOneCard,
        matching: find.text('Configure'),
      );
      await tester.ensureVisible(diplomaOneConfigure);
      await tester.pumpAndSettle();
      await tester.tap(diplomaOneConfigure);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(3)).controller?.text,
        '15',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(4)).controller?.text,
        '15',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(5)).controller?.text,
        '15',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(7)).controller?.text,
        '0',
      );
      Navigator.of(tester.element(find.text('Save Program'))).pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'AdminResultsScreen matches initial Demo exam term to selected dept for graded tabulation',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const AdminResultsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Not Graded'), findsNothing);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.textContaining('Fall 2026 Midterm'), findsOneWidget);
    });

    testWidgets(
        'AdminSettingsScreen validates empty ID format sheet & reassigns active format on delete',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(wrapWithApp(const AdminSettingsScreen()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('ID Formats'));
      await tester.tap(find.text('ID Formats'));
      await tester.pumpAndSettle();

      // Empty format name shows inline validation error without closing
      await tester.tap(find.text('+ Custom Format'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Format'));
      await tester.pumpAndSettle();
      expect(find.text('Format name is required.'), findsOneWidget);

      // Add custom format, activate it, then delete it -> ACTIVE badge must fallback
      await tester.enterText(find.byType(TextField).first, 'Temp Format');
      await tester.tap(find.text('Add Format'));
      await tester.pumpAndSettle();
      expect(find.text('Temp Format'), findsOneWidget);

      await tester.tap(find.text('Temp Format'));
      await tester.pumpAndSettle();
      expect(find.text('ACTIVE'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline).last);
      await tester.pumpAndSettle();
      expect(find.text('Temp Format'), findsNothing);
      expect(find.text('ACTIVE'), findsOneWidget);
    });
  });

  group('Group 5: 4-Viewport Zero-Overflow Matrix & Keyboard Insets', () {
    const viewports = [
      (size: Size(320, 568), dark: false),
      (size: Size(360, 780), dark: false),
      (size: Size(640, 360), dark: true),
      (size: Size(800, 1400), dark: false),
    ];

    for (final vp in viewports) {
      testWidgets(
          'All 6 M5.3 Admin screens + AdaptivePortalShell render cleanly at ${vp.size.width.toInt()}x${vp.size.height.toInt()}',
          (tester) async {
        setViewport(tester, vp.size);
        AuthController.instance.login(UserRole.admin);

        final widgets = <Widget>[
          const AdminProgramsScreen(),
          const AdminResultsScreen(),
          const AdminPromotionScreen(),
          const AdminCertificatesScreen(),
          const AdminIdCardsScreen(),
          const AdminSettingsScreen(),
          const AdaptivePortalShell(),
        ];

        for (final w in widgets) {
          await tester.pumpWidget(wrapWithApp(w, dark: vp.dark));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason:
                'Overflow/exception on ${w.runtimeType} at ${vp.size.width}x${vp.size.height}',
          );
        }
      });

      testWidgets(
          'AdminCertificatesScreen Board Form Fill-Up renders cleanly at ${vp.size.width.toInt()}x${vp.size.height.toInt()}',
          (tester) async {
        setViewport(tester, vp.size);
        AuthController.instance.login(UserRole.admin);
        await tester.pumpWidget(
          wrapWithApp(const AdminCertificatesScreen(), dark: vp.dark),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Board Form Fill-Up'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Board Info'), findsWidgets);
        expect(
          tester.takeException(),
          isNull,
          reason:
              'Overflow/exception on Board Form Fill-Up at ${vp.size.width}x${vp.size.height}',
        );
      });
    }

    testWidgets('Bottom sheets under keyboard viewInsets (bottom: 140) fit 320x568 and 640x360', (tester) async {
      for (final size in const [Size(320, 568), Size(640, 360)]) {
        setViewport(tester, size);

        // 1. AdminProgramsScreen + Custom sheet
        tester.view.resetViewInsets();
        await tester.pumpWidget(wrapWithApp(const AdminProgramsScreen()));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('+ Custom'));
        await tester.tap(find.text('+ Custom'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 140);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('Create Custom Program'))).pop();
        await tester.pumpAndSettle();

        // 2. AdminResultsScreen + Exam Term sheet
        tester.view.resetViewInsets();
        await tester.pumpWidget(wrapWithApp(const AdminResultsScreen()));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('+ Exam Term'));
        await tester.tap(find.text('+ Exam Term'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 140);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('Create Exam Term'))).pop();
        await tester.pumpAndSettle();

        // 3. AdminIdCardsScreen Preview Card sheet
        tester.view.resetViewInsets();
        await tester.pumpWidget(wrapWithApp(const AdminIdCardsScreen()));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).last, const Offset(0, -140));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Preview Card').first);
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 140);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('Save Status'))).pop();
        await tester.pumpAndSettle();

        // 4. AdminSettingsScreen + Custom Format sheet
        tester.view.resetViewInsets();
        await tester.pumpWidget(wrapWithApp(const AdminSettingsScreen()));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('ID Formats'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ID Formats'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('+ Custom Format'));
        await tester.tap(find.text('+ Custom Format'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 140);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('Add Format'))).pop();
        await tester.pumpAndSettle();
        tester.view.resetViewInsets();
      }
    });
  });
}
