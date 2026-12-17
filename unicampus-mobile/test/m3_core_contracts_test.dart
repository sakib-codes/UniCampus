import 'package:flutter_test/flutter_test.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/push_notification_service.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_analytics_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_finance_screen.dart';

void main() {
  setUp(() {
    AppLocale.resetForTesting();
    SupabaseService.instance.updateLocalSystemSettings(
      AdminSystemSettingsData.defaults(),
    );
  });

  group('BdCalendar & RoutineSlot Normalization', () {
    test('default working week is Sun-Thu (0..4) with Fri-Sat holidays', () {
      expect(BdCalendar.defaultWeeklyHolidays, ['Fri', 'Sat']);
      expect(BdCalendar.defaultWorkingDayIndices, [0, 1, 2, 3, 4]);
      expect(
        BdCalendar.getActiveWorkingDayIndices(),
        [0, 1, 2, 3, 4],
      );
      expect(
        BdCalendar.getActiveWorkingDayShortNames(),
        ['Sun', 'Mon', 'Tue', 'Wed', 'Thu'],
      );
      expect(
        BdCalendar.getActiveWorkingDayFullNames(),
        ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday'],
      );
      expect(BdCalendar.isHoliday('Fri'), isTrue);
      expect(BdCalendar.isHoliday(6), isTrue);
      expect(BdCalendar.isHoliday(0), isFalse);
    });

    test('tryNormalizeDayIndex & normalizeDayIndex support ints and strings', () {
      expect(BdCalendar.tryNormalizeDayIndex(0), 0);
      expect(BdCalendar.tryNormalizeDayIndex('0'), 0);
      expect(BdCalendar.tryNormalizeDayIndex('sun'), 0);
      expect(BdCalendar.tryNormalizeDayIndex('Sunday'), 0);
      expect(BdCalendar.tryNormalizeDayIndex('THURSDAY'), 4);
      expect(BdCalendar.tryNormalizeDayIndex('6'), 6);
      expect(BdCalendar.tryNormalizeDayIndex(-1), isNull);
      expect(BdCalendar.tryNormalizeDayIndex(7), isNull);
      expect(BdCalendar.tryNormalizeDayIndex('invalid'), isNull);

      expect(BdCalendar.normalizeDayIndex('Friday'), 5);
      expect(BdCalendar.normalizeDayIndex('bad', fallback: 2), 2);
      expect(BdCalendar.shortDayName('Wednesday'), 'Wed');
      expect(BdCalendar.fullDayName('0'), 'Sunday');
    });

    test('normalizeWeeklyHolidays handles deduplication, 7-day fallback, and []', () {
      expect(
        BdCalendar.normalizeWeeklyHolidays(['friday', 'FRI', 6, 'Saturday']),
        ['Fri', 'Sat'],
      );
      expect(
        BdCalendar.normalizeWeeklyHolidays('not-a-list'),
        ['Fri', 'Sat'],
      );
      expect(
        BdCalendar.normalizeWeeklyHolidays(
          ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
        ),
        ['Fri', 'Sat'],
      );
      expect(BdCalendar.normalizeWeeklyHolidays(<String>[]), isEmpty);
      expect(
        BdCalendar.getActiveWorkingDayIndices(<String>[]),
        [0, 1, 2, 3, 4, 5, 6],
      );
      expect(
        BdCalendar.getActiveWorkingDayIndices(['Fri']),
        [0, 1, 2, 3, 4, 6],
      );
    });

    test('RoutineSlot.fromSupabase normalizes day_of_week and subject columns', () {
      final slot = RoutineSlot.fromSupabase({
        'id': 'r1',
        'day_of_week': 'Sunday',
        'subject_code': 'PHY-101',
        'subject_title': 'Physics 1st Paper',
        'start_time': '08:30 AM',
        'end_time': '09:30 AM',
        'room': 'Room 201',
        'teacher_name': 'Prof. Rahman',
      });
      expect(slot.dayOfWeek, 0);
      expect(slot.day, 'Sunday');
      expect(slot.courseCode, 'PHY-101');
      expect(slot.courseTitle, 'Physics 1st Paper');

      const defaultSlot = RoutineSlot(
        id: 'r0',
        day: 'Thursday',
        startTime: '09:00 AM',
        endTime: '10:00 AM',
        courseCode: 'GEN-101',
        courseTitle: 'Orientation',
        room: '101',
        teacher: 'Staff',
      );
      expect(defaultSlot.batch, 'General');
      expect(defaultSlot.dayOfWeek, 4);
    });
  });

  group('SystemConfig & SupabaseService Reactivity', () {
    test('AdminSystemSettingsData defaults and fromSupabase alignment', () {
      final defaults = AdminSystemSettingsData.defaults();
      expect(defaults.institutionName, 'UniCampus');
      expect(defaults.institutionShortName, 'UC');
      expect(defaults.institutionTagline, 'Unified Campus ERP');
      expect(defaults.weeklyHolidays, ['Fri', 'Sat']);
      expect(defaults.activeWorkingDayIndices, [0, 1, 2, 3, 4]);

      final parsed = AdminSystemSettingsData.fromSupabase({
        'maintenance_mode': true,
        'maintenance_reason': 'Board exam sync',
        'weekly_holidays': ['Friday', 'fri', 'Saturday'],
        'institution_name': '',
        'institution_short_name': null,
      });
      expect(parsed.maintenanceMode, isTrue);
      expect(parsed.maintenanceReason, 'Board exam sync');
      expect(parsed.weeklyHolidays, ['Fri', 'Sat']);
      expect(parsed.institutionName, 'UniCampus');
      expect(parsed.institutionShortName, 'UC');
    });

    test('SupabaseService systemSettingsNotifier reacts in Demo Mode and guards upsert', () async {
      final svc = SupabaseService.instance;
      var notifyCount = 0;
      void listener() => notifyCount++;
      svc.systemSettingsNotifier.addListener(listener);
      addTearDown(() => svc.systemSettingsNotifier.removeListener(listener));

      svc.applyLocalSystemSettings({
        'maintenance_mode': true,
        'maintenance_reason': 'Scheduled Upgrade',
        'weekly_holidays': ['Fri'],
        'institution_name': 'Dhaka Model School',
        'institution_short_name': 'DMS',
      });

      expect(notifyCount, 1);
      expect(svc.maintenanceMode, isTrue);
      expect(svc.maintenanceReason, 'Scheduled Upgrade');
      expect(svc.weeklyHolidays, ['Fri']);
      expect(svc.activeWorkingDayIndices, [0, 1, 2, 3, 4, 6]);
      expect(svc.institutionName, 'Dhaka Model School');
      expect(svc.institutionShortName, 'DMS');

      final refreshed = await svc.refreshSystemConfig();
      expect(refreshed?['maintenance_mode'], isTrue);

      await expectLater(
        svc.upsertSystemSettings({
          'weekly_holidays': ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
        }),
        throwsArgumentError,
      );
      await expectLater(
        svc.upsertSystemSettings({
          'weekly_holidays': [
            'Fri',
            'Friday',
            '5',
            'Sat',
            'Saturday',
            '6',
            'শুক্র',
          ],
        }),
        throwsStateError,
      );
      await expectLater(
        svc.upsertSystemSettings({
          'weekly_holidays': ['Fri', 'Sat'],
        }),
        throwsStateError,
      );

      await svc.signOut();
      expect(svc.maintenanceMode, isFalse);
      expect(svc.weeklyHolidays, ['Fri', 'Sat']);
      expect(svc.institutionName, 'UniCampus');
    });
  });

  group('SchemaNormalizer', () {
    test('preserves credit == 0.0 and handles invalid inputs safely', () {
      expect(SchemaNormalizer.credit({'credit': 0}), 0.0);
      expect(SchemaNormalizer.credit({'credit': 0.0}), 0.0);
      expect(SchemaNormalizer.credit({'credits': '0'}), 0.0);
      expect(SchemaNormalizer.credit({'credits': 1.5}), 1.5);
      expect(SchemaNormalizer.credit(0), 0.0);
      expect(SchemaNormalizer.credit({'credit': null}), 3.0);
      expect(SchemaNormalizer.credit({'credit': ''}), 3.0);
      expect(SchemaNormalizer.credit({'credit': '', 'credits': 2.0}), 2.0);
      expect(SchemaNormalizer.credit({'credit': -1, 'credits': 2.0}), 2.0);
      expect(SchemaNormalizer.credit({'credit': 0, 'credits': 2.0}), 0.0);
      expect(SchemaNormalizer.credit({'credit': -2}), 3.0);
      expect(SchemaNormalizer.credit({'credit': double.nan}), 3.0);
      expect(SchemaNormalizer.credit({'credit': double.infinity}), 3.0);
      expect(SchemaNormalizer.credit('invalid', fallback: 4.0), 4.0);
    });

    test('normalizes exam_term_id, gradeTermKey, subjectCode, subjectTitle', () {
      expect(
        SchemaNormalizer.normalizeExamTermId(SchemaNormalizer.zeroUuid),
        isNull,
      );
      expect(SchemaNormalizer.normalizeExamTermId(''), isNull);
      expect(SchemaNormalizer.normalizeExamTermId('null'), isNull);
      expect(
        SchemaNormalizer.normalizeExamTermId({
          'exam_term_id': ' 11111111-1111-4111-8111-111111111111 ',
        }),
        '11111111-1111-4111-8111-111111111111',
      );
      expect(
        SchemaNormalizer.gradeTermKey({
          'course_code': 'ssc-101',
          'student_id': 'ROLL-12',
        }),
        'SSC-101::ROLL-12::00000000-0000-0000-0000-000000000000',
      );
      expect(
        SchemaNormalizer.subjectCode({'course_code': 'cse 101'}),
        'CSE 101',
      );
      expect(
        SchemaNormalizer.subjectTitle({'subject_title': 'Bangla 1st Paper'}),
        'Bangla 1st Paper',
      );
      expect(
        SchemaNormalizer.finiteDouble(double.nan, fallback: 1.5),
        1.5,
      );
    });
  });

  group('GradingEngine, AcademicPrograms & AdvisingEngine', () {
    test('calculateUgcCgpa preserves credit == 0.0 with unweighted fallback', () {
      final nonCreditSubjects = [
        const BdSubjectScoreEntry(
          courseCode: 'PRI-101',
          courseTitle: 'Bangla',
          totalMarks: 82,
          gpa: 4.0,
          letterGrade: 'A+',
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'PRI-102',
          courseTitle: 'English',
          totalMarks: 72,
          gpa: 3.5,
          letterGrade: 'A-',
          credits: 0.0,
        ),
      ];
      final nonCreditSummary = GradingEngine.calculateUgcCgpa(nonCreditSubjects);
      expect(nonCreditSummary.finalGpa, 3.75);
      expect(nonCreditSummary.isPass, isTrue);

      final mixedSubjects = [
        const BdSubjectScoreEntry(
          courseCode: 'CSE-101',
          courseTitle: 'Programming',
          totalMarks: 85,
          gpa: 4.0,
          letterGrade: 'A+',
          credits: 3.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'ENG-001',
          courseTitle: 'Remedial Non-Credit',
          totalMarks: 42,
          gpa: 2.0,
          letterGrade: 'D',
          credits: 0.0,
        ),
      ];
      final mixedSummary = GradingEngine.calculateUgcCgpa(mixedSubjects);
      expect(mixedSummary.finalGpa, 4.0);
    });

    test('calculateBdCombinedGpa enforces compulsory fail and 4th subject bonus', () {
      final failedCompulsory = GradingEngine.calculateBdCombinedGpa([
        const BdSubjectScoreEntry(
          courseCode: 'SSC-101',
          courseTitle: 'Bangla',
          totalMarks: 85,
          gpa: 5.0,
          letterGrade: 'A+',
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'SSC-109',
          courseTitle: 'Math',
          totalMarks: 25,
          gpa: 0.0,
          letterGrade: 'F',
          passedComponents: false,
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'SSC-126',
          courseTitle: 'Higher Math',
          totalMarks: 90,
          gpa: 5.0,
          letterGrade: 'A+',
          isOptionalSubject: true,
          credits: 0.0,
        ),
      ]);
      expect(failedCompulsory.finalGpa, 0.0);
      expect(failedCompulsory.letterGrade, 'F');
      expect(failedCompulsory.isPass, isFalse);

      final passedWithBonus = GradingEngine.calculateBdCombinedGpa([
        const BdSubjectScoreEntry(
          courseCode: 'SSC-101',
          courseTitle: 'Bangla',
          totalMarks: 74,
          gpa: 4.0,
          letterGrade: 'A',
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'SSC-107',
          courseTitle: 'English',
          totalMarks: 74,
          gpa: 4.0,
          letterGrade: 'A',
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'SSC-126',
          courseTitle: 'Higher Math',
          totalMarks: 88,
          gpa: 5.0,
          letterGrade: 'A+',
          isOptionalSubject: true,
          credits: 0.0,
        ),
      ]);
      expect(passedWithBonus.gpaWithoutOptional, 4.0);
      expect(passedWithBonus.optionalBonusPoints, 3.0);
      expect(passedWithBonus.finalGpa, 5.0);
      expect(passedWithBonus.letterGrade, 'A+');
    });

    test('assessment schemas, honor thresholds, summary by scale, and coverage', () {
      expect(
        GradingEngine.getAssessmentSchema('gpa_5').map((c) => c.shortLabel).toList(),
        ['CT', 'MCQ', 'CQ', 'Prac'],
      );
      expect(
        GradingEngine.getAssessmentSchema('cgpa_4').map((c) => c.shortLabel).toList(),
        ['Att', 'Quiz', 'Mid', 'Lab', 'Final'],
      );
      expect(GradingEngine.getHonorThresholdForScale('gpa_5'), 4.50);
      expect(GradingEngine.getHonorThresholdForScale('cgpa_4'), 3.75);

      final rows = [
        const BdSubjectScoreEntry(
          courseCode: 'SSC-101',
          courseTitle: 'Bangla',
          totalMarks: 82,
          gpa: 5.0,
          letterGrade: 'A+',
          isGraded: true,
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'SSC-107',
          courseTitle: 'English',
          totalMarks: 0,
          gpa: 0.0,
          letterGrade: 'F',
          isGraded: false,
          credits: 0.0,
        ),
      ];
      expect(GradingEngine.hasIncompleteCoverage(rows), isTrue);
      final gradedOnly = GradingEngine.calculateSummaryByScale(
        rows,
        scale: 'gpa_5',
        excludeUngraded: true,
      );
      expect(gradedOnly.finalGpa, 5.0);
      expect(gradedOnly.isPass, isTrue);
    });

    test('academic program scale resolution & advising helpers', () {
      expect(resolveEffectiveGradingScale(null), 'cgpa_4');
      expect(
        resolveEffectiveGradingScale(
          null,
          department: {'grading_scale': 'gpa_5'},
        ),
        'gpa_5',
      );
      expect(
        resolveEffectiveGradingScaleFromMap(
          program: {'tier_category': 'secondary'},
        ),
        'gpa_5',
      );
      expect(
        resolveEffectiveGradingScaleFromMap(
          gradeRows: [
            {'grading_scale': 'gpa_5'},
          ],
        ),
        'gpa_5',
      );

      final programs = [
        {'id': 'p1', 'slug': 'undergraduate', 'is_enabled': true},
        {'id': 'p2', 'slug': 'hsc', 'is_enabled': true},
      ];
      final resolved = AdvisingEngine.resolveStudentProgram(
        programs,
        department: {'program_slug': 'hsc'},
      );
      expect(resolved?['id'], 'p2');

      expect(
        AdvisingEngine.resolveMaxCredits(
          4.60,
          gradingScale: 'gpa_5',
          deptMax: 18,
          honorMax: 21,
        ),
        21.0,
      );
      expect(
        AdvisingEngine.resolveMaxCredits(
          4.20,
          gradingScale: 'gpa_5',
          deptMax: 18,
          honorMax: 21,
        ),
        18.0,
      );

      final sub = AdvisingSubmission.fromSupabase({
        'id': 'sub-1',
        'student_id': 'S-1',
        'student_name': 'Karim',
      });
      expect(sub.departmentCode, 'GEN');
      expect(sub.semesterName, 'Current Term');
    });
  });

  group('AppLocale (EN / BN)', () {
    test('switches locales, persists via hooks, and resolves dictionary', () async {
      String? saved;
      AppLocale.testStorageReadOverride = (_) async => 'বাংলা';
      AppLocale.testStorageWriteOverride = (_, val) async {
        saved = val;
      };

      await AppLocale.init();
      expect(AppLocale.current, 'bn');
      expect(AppLocale.isBangla, isTrue);
      expect(AppLocale.displayName, 'বাংলা (BN)');
      expect(AppLocale.tr('nav.dashboard'), 'ড্যাশবোর্ড');
      expect(AppLocale.pick('Save', 'সংরক্ষণ করুন'), 'সংরক্ষণ করুন');

      await AppLocale.setLocale('en');
      expect(saved, 'en');
      expect(AppLocale.isBangla, isFalse);
      expect(AppLocale.tr('nav.dashboard'), 'Dashboard');
      expect(AppLocale.tr('unknown.key'), 'unknown.key');
    });
  });

  group('PayslipBreakdown Safety', () {
    test('handles NaN/Infinity/negative safely and marks estimated breakdown', () {
      const badWage = TeacherWageItem(
        id: 'w-bad',
        teacherName: 'Teacher',
        teacherCode: 'T-1',
        departmentName: 'CSE',
        month: 'Dec 2026',
        baseAmount: double.nan,
        allowances: double.infinity,
        deductions: -500,
        netAmount: double.nan,
        status: 'Pending',
        paymentMethod: 'Bank Transfer',
      );
      final breakdown = PayslipBreakdown.fromWage(badWage);
      expect(breakdown.baseSalary, 0.0);
      expect(breakdown.houseRent, 0.0);
      expect(breakdown.totalDeductions, 0.0);
      expect(breakdown.netDisbursed, 0.0);
      expect(breakdown.isEstimatedBreakdown, isTrue);
      expect(PayslipBreakdown.estimatedDisclaimer, isNotEmpty);

      const fractionalWage = TeacherWageItem(
        id: 'w-frac',
        teacherName: 'Teacher',
        teacherCode: 'T-2',
        departmentName: 'CSE',
        month: 'Dec 2026',
        baseAmount: 100,
        allowances: 1.9,
        deductions: 1.9,
        netAmount: 100,
        status: 'Pending',
        paymentMethod: 'Bank Transfer',
      );
      final fracBreakdown = PayslipBreakdown.fromWage(fractionalWage);
      expect(fracBreakdown.houseRent, 1.0);
      expect(fracBreakdown.medical, closeTo(0.9, 1e-9));
      expect(fracBreakdown.transport, greaterThanOrEqualTo(0.0));
      expect(
        fracBreakdown.houseRent +
            fracBreakdown.medical +
            fracBreakdown.transport,
        closeTo(1.9, 1e-9),
      );
      expect(fracBreakdown.providentFund, 1.0);
      expect(fracBreakdown.withholdingTax, closeTo(0.9, 1e-9));
      expect(fracBreakdown.welfareFund, greaterThanOrEqualTo(0.0));
      expect(
        fracBreakdown.providentFund +
            fracBreakdown.withholdingTax +
            fracBreakdown.welfareFund,
        closeTo(1.9, 1e-9),
      );

      const integerSplitWage = TeacherWageItem(
        id: 'w-int',
        teacherName: 'Teacher',
        teacherCode: 'T-3',
        departmentName: 'CSE',
        month: 'Dec 2026',
        baseAmount: 20000,
        allowances: 1003,
        deductions: 777,
        netAmount: 20226,
        status: 'Pending',
        paymentMethod: 'Bank Transfer',
      );
      final intBreakdown = PayslipBreakdown.fromWage(integerSplitWage);
      expect(intBreakdown.houseRent, 502.0);
      expect(intBreakdown.medical, 301.0);
      expect(intBreakdown.transport, 200.0);
      expect(intBreakdown.providentFund, 466.0);
      expect(intBreakdown.withholdingTax, 233.0);
      expect(intBreakdown.welfareFund, 78.0);
    });
  });

  group('SupabaseService 19-Migration Guards & Helpers', () {
    test('normalizeAndValidatePaymentPayload normalizes and enforces CHECK constraints', () async {
      final normalized = SupabaseService.normalizeAndValidatePaymentPayload({
        'student_name': 'Nadia Rahman',
        'department_name': 'CSE',
        'amount': 15000,
        'payment_method': 'Treasury Counter',
        'title': 'Semester Tuition',
        'semester_name': '  ',
        'user_id': 'not-a-uuid',
      });

      expect(normalized['user_name'], 'Nadia Rahman');
      expect(normalized.containsKey('student_name'), isFalse);
      expect(normalized.containsKey('title'), isFalse);
      expect(normalized.containsKey('semester_name'), isFalse);
      expect(normalized.containsKey('user_id'), isFalse);
      expect(normalized['payment_method'], 'Bank Transfer');
      expect(normalized['type'], 'student_fee');
      expect(normalized['status'], 'Paid');
      expect(normalized['receipt_number'].toString(), startsWith('REC-'));
      expect(normalized['transaction_id'].toString(), startsWith('TXN-'));

      final bkash = SupabaseService.normalizeAndValidatePaymentPayload({
        'user_name': 'Tariq',
        'department_name': 'HSC Science',
        'type': 'late_fine',
        'amount': 200,
        'payment_method': 'bkash',
        'status': 'pending',
      });
      expect(bkash['payment_method'], 'bKash');
      expect(bkash['status'], 'Pending');
      expect(
        bkash['transaction_id'],
        isNot(equals(normalized['transaction_id'])),
      );
      expect(
        bkash['receipt_number'],
        isNot(equals(normalized['receipt_number'])),
      );

      expect(
        () => SupabaseService.normalizeAndValidatePaymentPayload({
          'user_name': 'Tariq',
          'department_name': 'CSE',
          'type': 'bad_type',
          'amount': 100,
          'payment_method': 'bKash',
        }),
        throwsArgumentError,
      );
      expect(
        () => SupabaseService.normalizeAndValidatePaymentPayload({
          'user_name': 'Tariq',
          'department_name': 'CSE',
          'type': 'student_fee',
          'amount': 100,
          'payment_method': 'Crypto',
        }),
        throwsArgumentError,
      );
      expect(
        () => SupabaseService.normalizeAndValidatePaymentPayload({
          'user_name': 'Tariq',
          'department_name': 'CSE',
          'type': 'student_fee',
          'amount': -10,
          'payment_method': 'bKash',
        }),
        throwsArgumentError,
      );

      await expectLater(
        SupabaseService.instance.createPayment({'amount': 500}),
        throwsStateError,
      );
    });

    test('normalizeIdCardRequestPayload prevents non-admin reissue bypass', () {
      const ownUuid = '11111111-1111-4111-8111-111111111111';
      const victimUuid = '22222222-2222-4222-8222-222222222222';
      final studentReissue = SupabaseService.normalizeIdCardRequestPayload(
        {
          'user_id': victimUuid,
          'request_type': 'reissue',
          'fee_amount': -50,
          'handled_by': 'FakeAdmin',
          'payment_status': 'paid',
          'status': 'queued_for_print',
          'transaction_id': 'FAKE-TRX',
        },
        isAdmin: false,
        currentUserId: ownUuid,
      );
      expect(studentReissue['id'].toString(), startsWith('idc_'));
      expect(studentReissue['user_id'], ownUuid);
      expect(studentReissue.containsKey('handled_by'), isFalse);
      expect(studentReissue['fee_amount'], 500);
      expect(studentReissue['payment_status'], 'pending');
      expect(studentReissue['status'], 'payment_pending');

      final secondReissue = SupabaseService.normalizeIdCardRequestPayload(
        {
          'request_type': 'reissue',
          'fee_amount': double.nan,
        },
        isAdmin: false,
        currentUserId: ownUuid,
      );
      expect(secondReissue['id'], isNot(equals(studentReissue['id'])));
      expect(secondReissue['fee_amount'], 500);

      final studentInitial = SupabaseService.normalizeIdCardRequestPayload({
        'id': 'IDC-2026-001',
        'request_type': 'initial',
        'fee_amount': 500,
        'handled_by': 'FakeAdmin',
        'payment_status': 'pending',
        'status': 'collected',
      }, isAdmin: false);
      expect(studentInitial['id'], 'IDC-2026-001');
      expect(studentInitial.containsKey('handled_by'), isFalse);
      expect(studentInitial['fee_amount'], 0);
      expect(studentInitial['payment_status'], 'free');
      expect(studentInitial['status'], 'queued_for_print');

      final adminReissue = SupabaseService.normalizeIdCardRequestPayload({
        'request_type': 'reissue',
        'payment_status': 'paid',
        'status': 'queued_for_print',
      }, isAdmin: true);
      expect(adminReissue['id'].toString(), startsWith('idc_'));
      expect(adminReissue['status'], 'queued_for_print');

      expect(
        () => SupabaseService.normalizeIdCardRequestPayload({
          'request_type': 'replacement',
        }),
        throwsArgumentError,
      );
    });

    test('buildPendingProfilePayload & UserProfile handle registration parity fields', () {
      final payload = SupabaseService.buildPendingProfilePayload(
        uid: 'u1',
        fullName: 'Farhan Ahmed',
        email: 'farhan@school.edu.bd',
        role: UserRole.student,
        admissionPayment: {'method': 'bKash', 'trx_id': 'TRX99'},
        emailVerified: true,
        phoneVerified: true,
      );
      expect(payload['admission_payment'], {'method': 'bKash', 'trx_id': 'TRX99'});
      expect(payload['email_verified'], isTrue);
      expect(payload['email_verified_at'], isNotNull);
      expect(payload['phone_verified'], isTrue);
      expect(payload['phone_verified_at'], isNotNull);

      final omitted = SupabaseService.buildPendingProfilePayload(
        uid: 'u2',
        fullName: 'Nusrat Jahan',
        email: 'nusrat@school.edu.bd',
        role: UserRole.student,
      );
      expect(omitted.containsKey('admission_payment'), isFalse);
      expect(omitted.containsKey('email_verified'), isFalse);
      expect(omitted.containsKey('phone_verified'), isFalse);

      final parsed = UserProfile.fromSupabase({
        'id': 'u1',
        'full_name': 'Farhan Ahmed',
        'email': 'farhan@school.edu.bd',
        'role': 'student',
        'email_verified': true,
        'phone_verified': true,
        'admission_payment': {'method': 'Nagad', 'amount': 500},
        'version_medium': 'English Version',
        'board_exam_center': 'Dhaka Board',
        'undergrad_dossier': {'ssc_gpa': 5.0},
      });
      expect(parsed.emailVerified, isTrue);
      expect(parsed.phoneVerified, isTrue);
      expect(parsed.admissionPayment?['method'], 'Nagad');
      expect(parsed.versionMedium, 'English Version');
      expect(parsed.boardExamCenter, 'Dhaka Board');
      expect(parsed.undergradDossier['ssc_gpa'], 5.0);
    });

    test('department/program clamps, absent alerts, exam lock & notice targeting', () async {
      expect(SupabaseService.clampDepartmentSemesters(1), 2);
      expect(SupabaseService.clampDepartmentSemesters(14), 12);
      expect(SupabaseService.clampProgramTermCount(0), 1);
      expect(SupabaseService.clampProgramTermCount(25), 20);

      final svc = SupabaseService.instance;
      expect(await svc.fetchAbsentAlerts(), isEmpty);
      await expectLater(
        svc.createAbsentAlerts([
          {'student_name': 'Tanvir', 'course_code': 'CSE-101'},
        ]),
        throwsStateError,
      );
      await expectLater(
        svc.toggleExamTermLock(
          termId: '11111111-1111-4111-8111-111111111111',
          isLocked: true,
        ),
        throwsStateError,
      );
      await expectLater(
        svc.toggleExamTermLock(termId: 'not-a-uuid', isLocked: true),
        throwsArgumentError,
      );

      const studentUser = UserProfile(
        id: 's1',
        name: 'Student',
        email: 's@edu.bd',
        role: UserRole.student,
        department: 'Science',
        departmentId: 'dept-sci',
        campusId: 'R-1',
        avatarUrl: '',
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'all', 'department_name': 'Campus Wide'},
          studentUser,
        ),
        isTrue,
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'teacher', 'department_name': 'Campus Wide'},
          studentUser,
        ),
        isFalse,
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'student', 'department_id': 'dept-sci'},
          studentUser,
        ),
        isTrue,
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'student', 'department_id': 'dept-arts'},
          studentUser,
        ),
        isFalse,
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'faculty', 'department_name': 'Campus Wide'},
          studentUser,
        ),
        isFalse,
      );

      const cseStudent = UserProfile(
        id: 's2',
        name: 'CSE Student',
        email: 'cse@edu.bd',
        role: UserRole.student,
        department: 'Computer Science & Engineering',
        departmentCode: 'CSE',
        campusId: 'R-2',
        avatarUrl: '',
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'student', 'department_name': 'cse'},
          cseStudent,
        ),
        isTrue,
      );

      const teacherUser = UserProfile(
        id: 't1',
        name: 'Faculty',
        email: 't@edu.bd',
        role: UserRole.teacher,
        department: 'Computer Science & Engineering',
        departmentCode: 'CSE',
        departmentId: 'dept-cse',
        campusId: 'F-1',
        avatarUrl: '',
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'faculty', 'department_name': 'Campus Wide'},
          teacherUser,
        ),
        isTrue,
      );

      const superAdmin = UserProfile(
        id: 'a1',
        name: 'Super Admin',
        email: 'sa@edu.bd',
        role: UserRole.admin,
        adminRole: 'super_admin',
        department: 'Administration',
        campusId: 'A-1',
        avatarUrl: '',
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {
            'target_role': 'all',
            'department_id': 'dept-cse',
            'department_name': 'CSE',
          },
          superAdmin,
        ),
        isTrue,
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'admin', 'department_id': 'dept-cse'},
          superAdmin,
        ),
        isTrue,
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'student', 'department_id': 'dept-cse'},
          superAdmin,
        ),
        isFalse,
      );

      const deptAdmin = UserProfile(
        id: 'a2',
        name: 'Dept Admin',
        email: 'da@edu.bd',
        role: UserRole.admin,
        adminRole: 'dept_admin',
        department: 'Science',
        departmentId: 'dept-sci',
        campusId: 'A-2',
        avatarUrl: '',
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'admin', 'department_id': 'dept-sci'},
          deptAdmin,
        ),
        isTrue,
      );
      expect(
        SupabaseService.isNoticeTargetedToUser(
          {'target_role': 'admin', 'department_id': 'dept-arts'},
          deptAdmin,
        ),
        isFalse,
      );

      final pushOk = await PushNotificationService.instance.sendPushNotification(
        title: 'Test',
        body: 'Demo push',
        targetType: PushTargetType.department,
        targetDepartmentId: '',
      );
      expect(pushOk, isTrue);

      final push = PushNotificationService.instance;
      expect(
        push.matchesTarget(
          {
            'target_type': 'department',
            'target_department_id': 'dept-sci',
            'target_role': 'student',
          },
          uid: studentUser.id,
          user: studentUser,
        ),
        isTrue,
      );
      expect(
        push.matchesTarget(
          {
            'target_type': 'department',
            'target_department_id': 'dept-sci',
            'target_role': 'teacher',
          },
          uid: studentUser.id,
          user: studentUser,
        ),
        isFalse,
      );
    });
  });

  group('M3 Parity, Finance & Analytics Pure Contracts', () {
    test('GradingEngine.evaluateBdSubjectPass uses Math.ceil(max * 0.33) boundaries', () {
      // CQ 50 * 0.33 = 16.5 -> ceil = 17
      final cq16 = GradingEngine.evaluateBdSubjectPass(
        cq: 16,
        mcq: 10,
        practical: 4,
        enforceSeparatePass: true,
      );
      expect(cq16.cqPassed, isFalse);
      expect(cq16.passedAllComponents, isFalse);
      expect(cq16.letterGrade, 'F');

      final cq17 = GradingEngine.evaluateBdSubjectPass(
        cq: 17,
        mcq: 10,
        practical: 4,
        enforceSeparatePass: true,
      );
      expect(cq17.cqPassed, isTrue);
      expect(cq17.mcqPassed, isTrue);
      expect(cq17.practicalPassed, isTrue);

      // MCQ 30 * 0.33 = 9.9 -> ceil = 10
      final mcq9 = GradingEngine.evaluateBdSubjectPass(
        cq: 20,
        mcq: 9,
        practical: 4,
        enforceSeparatePass: true,
      );
      expect(mcq9.mcqPassed, isFalse);
      expect(mcq9.letterGrade, 'F');

      // Practical 10 * 0.33 = 3.3 -> ceil = 4
      final prac3 = GradingEngine.evaluateBdSubjectPass(
        cq: 20,
        mcq: 15,
        practical: 3,
        enforceSeparatePass: true,
      );
      expect(prac3.practicalPassed, isFalse);
      expect(prac3.letterGrade, 'F');
    });

    test('AdminFinanceScreen resolves payout_preferences channels and builds schema-valid invoice payment payload', () {
      final bkash = AdminFinanceScreen.resolveWagePayoutChannel({
        'channel': 'bkash',
        'bkashNumber': '01711223344',
      });
      expect(bkash.paymentMethod, 'bKash');
      expect(bkash.accountReference, '01711223344');

      final ssl = AdminFinanceScreen.resolveWagePayoutChannel({
        'channel': 'sslcommerz',
        'sslPayoutId': 'SSL-MER-99',
      });
      expect(ssl.paymentMethod, 'SSLCommerz');
      expect(ssl.accountReference, 'SSL-MER-99');

      final nagad = AdminFinanceScreen.resolveWagePayoutChannel({
        'channel': 'nagad',
        'nagadNumber': '01811223344',
      });
      expect(nagad.paymentMethod, 'Nagad');
      expect(nagad.accountReference, '01811223344');

      final bank = AdminFinanceScreen.resolveWagePayoutChannel({
        'channel': 'bank',
        'bankName': 'Sonali Bank',
        'accountNumber': '123456',
      });
      expect(bank.paymentMethod, 'Bank Transfer');
      expect(bank.accountReference, 'Sonali Bank (123456)');

      final rawInvoicePayload = AdminFinanceScreen.buildInvoicePaymentPayload(
        invoice: const {
          'id': 'inv-non-uuid',
          'student_profile_id': 'stu-non-uuid',
          'student_id': '26-CSE-01',
          'student_name': 'Nadia Rahman',
          'semester_name': '3rd Semester',
        },
        settledAmount: 12000,
        fallbackDepartmentName: '',
        transactionId: 'TR-100',
        receiptNumber: 'REC-100',
      );
      final validated =
          SupabaseService.normalizeAndValidatePaymentPayload(rawInvoicePayload);
      expect(validated['user_name'], 'Nadia Rahman');
      expect(validated['department_name'], 'General');
      expect(validated['type'], 'student_fee');
      expect(validated['payment_method'], 'Bank Transfer');
      expect(validated['receipt_number'], 'REC-100');
    });

    test('AdminAnalyticsScreen.aggregateGradesByScale separates gpa_5 and cgpa_4 and checks component pass flags', () {
      final stats = AdminAnalyticsScreen.aggregateGradesByScale([
        const {
          'gpa': 5.0,
          'letter_grade': 'A+',
          'grading_scale': 'gpa_5',
        },
        const {
          'gpa': 4.0,
          'letter_grade': 'A',
          'grading_scale': 'gpa_5',
          'mcq_passed': false,
        },
        const {
          'gpa': 3.5,
          'letter_grade': 'A-',
          'grading_scale': 'cgpa_4',
        },
      ]);
      expect(stats.gpa5Count, 2);
      expect(stats.avgGpa5, 4.5);
      expect(stats.cgpa4Count, 1);
      expect(stats.avgCgpa4, 3.5);
      expect(stats.passRate, closeTo(66.66, 0.1));
      expect(stats.headline, contains('GPA 5.00: 4.50'));
      expect(stats.headline, contains('CGPA 4.00: 3.50'));
    });

    test('GradingEngine regression: component failure in calculateUgcCgpa and letterGrade F optional in calculateBdCombinedGpa', () {
      // Defect 2a: passedComponents == false must fail overall UGC result
      final compFail = GradingEngine.calculateUgcCgpa([
        const BdSubjectScoreEntry(
          courseCode: 'CSE-201',
          courseTitle: 'Data Structures',
          totalMarks: 62,
          gpa: 3.0,
          letterGrade: 'B',
          passedComponents: false,
          credits: 3.0,
        ),
      ]);
      expect(compFail.isPass, isFalse);
      expect(compFail.letterGrade, 'F');
      expect(compFail.failedCompulsoryCount, 1);

      // Defect 2b: optional 4th subject with letterGrade == 'F' grants 0 bonus even if gpa > 2.0
      final optionalGradeF = GradingEngine.calculateBdCombinedGpa([
        const BdSubjectScoreEntry(
          courseCode: 'SSC-101',
          courseTitle: 'Bangla',
          totalMarks: 74,
          gpa: 4.0,
          letterGrade: 'A',
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'SSC-107',
          courseTitle: 'English',
          totalMarks: 74,
          gpa: 4.0,
          letterGrade: 'A',
          credits: 0.0,
        ),
        const BdSubjectScoreEntry(
          courseCode: 'SSC-126',
          courseTitle: 'Higher Math',
          totalMarks: 72,
          gpa: 4.0,
          letterGrade: 'F',
          isOptionalSubject: true,
          credits: 0.0,
        ),
      ]);
      expect(optionalGradeF.optionalBonusPoints, 0.0);
      expect(optionalGradeF.gpaWithoutOptional, 4.0);
      expect(optionalGradeF.finalGpa, 4.0);
      expect(optionalGradeF.isPass, isTrue);
    });

    test('SupabaseService.normalizeIdCardRequestPayload regression: non-admin reissue forces fee_amount=500 and payment_trx_id=null', () {
      const ownUuid = '11111111-1111-4111-8111-111111111111';
      final tampered = SupabaseService.normalizeIdCardRequestPayload(
        {
          'request_type': 'reissue',
          'fee_amount': 0,
          'payment_trx_id': 'FAKE-TRX-999',
          'payment_status': 'paid',
          'status': 'queued_for_print',
        },
        isAdmin: false,
        currentUserId: ownUuid,
      );
      expect(tampered['fee_amount'], 500);
      expect(tampered['payment_trx_id'], isNull);
      expect(tampered['payment_status'], 'pending');
      expect(tampered['status'], 'payment_pending');
    });
  });
}
