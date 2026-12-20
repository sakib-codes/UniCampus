import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/presence_realtime_service.dart';
import 'package:unicampus_mobile/src/core/services/push_notification_service.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_promotion_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_results_screen.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/guardian/screens/guardian_portal_screen.dart';
import 'package:unicampus_mobile/src/features/messages/screens/chat_thread_screen.dart';
import 'package:unicampus_mobile/src/features/messages/services/call_signaling_service.dart';
import 'package:unicampus_mobile/src/features/student/screens/exam_admit_card_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/notice_detail_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/student_attendance_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/attendance_hub_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_advising_screen.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: child,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PushNotificationService reminders & dedup', () {
    test('computeReminderTime subtracts 10 minutes and wraps across midnight', () {
      final morning = PushNotificationService.computeReminderTime(
        1,
        '09:00 AM',
        leadMinutes: 10,
      );
      expect(morning, (dayOfWeek: 1, hour: 8, minute: 50));

      final midnightWrap = PushNotificationService.computeReminderTime(
        0,
        '12:05 AM',
        leadMinutes: 10,
      );
      expect(midnightWrap, (dayOfWeek: 6, hour: 23, minute: 55));
    });

    test('shouldShowNativeBanner suppresses background Realtime banner when FCM active', () {
      final svc = PushNotificationService.instance;
      svc.markFcmActive(true);
      svc.setLifecycleStateForTest(AppLifecycleState.paused);
      expect(
        svc.shouldShowNativeBanner(
          category: 'notices',
          fromRealtime: true,
          isMobileOverride: true,
        ),
        isFalse,
      );
      expect(
        svc.shouldShowNativeBanner(
          category: 'notices',
          fromRealtime: false,
          isMobileOverride: true,
        ),
        isTrue,
      );
      svc.setLifecycleStateForTest(AppLifecycleState.resumed);
      svc.markFcmActive(false);
    });
  });

  group('Attendance check-in & scoped roster', () {
    test('matchLiveSessionForCheckIn matches PIN, token, valid_tokens, and UNICAMPUS prefix', () {
      final sessions = [
        {
          'id': 's1',
          'is_live': true,
          'course_code': 'CSE-3101',
          'section': 'Section A',
          'current_pin': '123456',
          'current_token': 'UNICAMPUS:CSE3101:A:R3',
          'valid_tokens': ['UNICAMPUS:CSE3101:A:R2'],
        },
        {
          'id': 's2',
          'is_live': true,
          'course_code': 'ENG-101',
          'section': 'Section B',
          'current_pin': '654321',
          'current_token': 'UNICAMPUS:ENG101:B:R1',
          'valid_tokens': <String>[],
        },
      ];

      expect(
        StudentAttendanceScreen.matchLiveSessionForCheckIn(
          liveSessions: sessions,
          pin: '654321',
        )?['id'],
        's2',
      );
      expect(
        StudentAttendanceScreen.matchLiveSessionForCheckIn(
          liveSessions: sessions,
          token: 'UNICAMPUS:CSE3101:A:R2',
        )?['id'],
        's1',
      );
      expect(
        StudentAttendanceScreen.matchLiveSessionForCheckIn(
          liveSessions: sessions,
          token: 'UNICAMPUS:ENG-101:B:R99',
        )?['id'],
        's2',
      );
    });

    test('buildScopedRoster falls back cleanly and merges existing records', () {
      final teacher = UserProfile.studentDefault.copyWith(
        id: 't1',
        role: UserRole.teacher,
        department: 'English',
        departmentId: 'dept-eng',
      );
      final student = UserProfile.studentDefault.copyWith(
        id: 'u1',
        name: 'Faiza Ahmed',
        studentId: 'ENG-26-101',
        role: UserRole.student,
        department: 'English',
        departmentId: 'dept-eng',
        semesterName: '1st Semester',
        sectionName: 'Section A',
        isApproved: true,
      );

      final roster = AttendanceHubScreen.buildScopedRoster(
        directory: [student],
        teacher: teacher,
        courseCode: 'ENG-101',
        section: 'A',
        semesterName: '1st',
        courseDepartmentName: 'English',
        existingRecords: [
          {
            'student_profile_id': 'u1',
            'student_id': 'ENG-26-101',
            'status': 'present',
            'check_in_method': 'QR',
          },
        ],
      );

      expect(roster, hasLength(1));
      expect(roster.first['status'], 'present');
    });
  });

  group('Routine loose matching & week dates', () {
    test('filterRoutinesForStudent matches new dept by name/code and loose section/semester', () {
      final rows = [
        {
          'id': 'r1',
          'day_of_week': 0,
          'subject_code': 'AI-101',
          'subject_title': 'Intro to AI',
          'department_name': 'Artificial Intelligence',
          'semester_name': '1st Semester',
          'section': 'A',
          'start_time': '09:00 AM',
          'end_time': '10:30 AM',
          'room': 'Room 301',
        },
        {
          'id': 'r2',
          'day_of_week': 0,
          'subject_code': 'BBA-201',
          'subject_title': 'Accounting',
          'department_name': 'Business Administration',
          'semester_name': '2nd Semester',
          'section': 'B',
          'start_time': '11:00 AM',
          'end_time': '12:30 PM',
          'room': 'Room 102',
        },
      ];

      final matched = RoutineScreen.filterRoutinesForStudent(
        rows,
        departmentName: 'Artificial Intelligence',
        departmentCode: 'AI',
        semesterName: '1st',
        sectionName: 'Section A',
      );
      expect(matched.map((e) => e.id).toList(), ['r1']);
      expect(
        RoutineScreen.formatWeekRange(DateTime(2026, 12, 20)),
        'Dec 20 – Dec 26, 2026',
      );
    });
  });

  group('GuardianPortalScreen & ChatThreadScreen UI polish', () {
    testWidgets('GuardianPortalScreen hides dev badges and has zero overflow at 320x568', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(const GuardianPortalScreen()));
      await tester.pumpAndSettle();

      expect(find.text('PUBLIC GUARDIAN ACCESS'), findsNothing);
      expect(find.text('LIVE API'), findsNothing);
      expect(find.text('DEMO OFFLINE'), findsNothing);
      expect(find.byIcon(Icons.dns_outlined), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ChatThreadScreen shows 44x44 Camera & Gallery icons with zero overflow at 320x568', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const conv = Conversation(
        id: 'conv-1',
        peerName: 'Faiza Ahmed',
        peerRole: 'Student',
        avatar: 'FA',
        lastMessage: 'Hello',
        timestamp: '10:00 AM',
      );

      await tester.pumpWidget(_wrap(const ChatThreadScreen(conversation: conv)));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Take photo'), findsOneWidget);
      expect(find.byTooltip('Choose photo'), findsOneWidget);
      expect(find.byTooltip('Attach file or image'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Calls ICE config, student_grades sanitizer & presence protection', () {
    test('CallSignalingService.buildIceConfig excludes unauthenticated TURN entries', () {
      final stunOnly = CallSignalingService.buildIceConfig(
        turnUrls: const ['turn:global.relay.metered.ca:80', 'turns:global.relay.metered.ca:443'],
        turnUser: '',
        turnPass: '',
      );
      final stunServers = stunOnly['iceServers'] as List<Map<String, dynamic>>;
      expect(stunServers, hasLength(1));
      expect(
        stunServers.first['urls'],
        contains('stun:stun.relay.metered.ca:80'),
      );

      final withTurn = CallSignalingService.buildIceConfig(
        turnUrls: const ['turn:global.relay.metered.ca:80', 'https://invalid.example.com'],
        turnUser: 'user1',
        turnPass: 'pass1',
      );
      final turnServers = withTurn['iceServers'] as List<Map<String, dynamic>>;
      expect(turnServers, hasLength(2));
      expect(turnServers[1]['urls'], ['turn:global.relay.metered.ca:80']);
      expect(turnServers[1]['username'], 'user1');
      expect(turnServers[1]['credential'], 'pass1');
    });

    test('SupabaseService.sanitizeStudentGradePayload strips unknown DB columns', () {
      final sanitized = SupabaseService.sanitizeStudentGradePayload({
        'student_id': 'CSE-26-1001',
        'course_code': 'CSE-3209',
        'course_title': 'Software Engineering',
        'total': 85.0,
        'gpa': 4.0,
        'letter_grade': 'A+',
        'cq_passed': true,
        'mcq_passed': true,
        'practical_passed': true,
        'passed_components': true,
        'exam_terms': {'is_published': false},
        'subject_code': 'CSE-3209',
        'is_submitted': true,
      });

      expect(sanitized.containsKey('passed_components'), isFalse);
      expect(sanitized.containsKey('exam_terms'), isFalse);
      expect(sanitized.containsKey('subject_code'), isFalse);
      expect(sanitized['course_code'], 'CSE-3209');
      expect(sanitized['cq_passed'], isTrue);
      expect(sanitized['is_submitted'], isTrue);
    });

    test('PresenceRealtimeService keeps tracking during active call while backgrounded', () {
      final presence = PresenceRealtimeService.instance;
      presence.setAppInForeground(false);
      presence.setActiveCallProtection(true);
      expect(presence.isActiveCallProtected, isTrue);
      expect(presence.shouldTrackPresence, isTrue);

      presence.setActiveCallProtection(false);
      expect(presence.isActiveCallProtected, isFalse);
      expect(presence.shouldTrackPresence, isFalse);
      presence.setAppInForeground(true);
    });
  });

  group('Section-subject QR auto-selection, CourseLesson & BD grading', () {
    test('AttendanceHubScreen picks live slot and auto-matches section subject', () {
      final options = [
        {
          'key': 'CSE-101::a',
          'code': 'CSE-101',
          'title': 'Programming',
          'section': 'Section A',
          'dayOfWeek': '0',
          'startTime': '09:00 AM',
          'endTime': '10:30 AM',
        },
        {
          'key': 'CSE-205::b',
          'code': 'CSE-205',
          'title': 'Algorithms',
          'section': 'Section B',
          'dayOfWeek': '0',
          'startTime': '11:00 AM',
          'endTime': '12:30 PM',
        },
      ];

      final live = AttendanceHubScreen.pickLiveOrNextRoutineOption(
        options,
        now: DateTime(2026, 12, 20, 11, 10), // Sunday 11:10 AM
      );
      expect(live?['code'], 'CSE-205');

      final matched = AttendanceHubScreen.resolveOptionForSection(
        options,
        'Section A',
        currentCode: 'CSE-205',
      );
      expect(matched?['code'], 'CSE-101');
      expect(matched?['section'], 'Section A');
    });

    test('CourseLesson.fromSupabase parses module details and status safely', () {
      final lesson = CourseLesson.fromSupabase({
        'id': 'lesson-1',
        'course_code': 'cse-101',
        'course_title': 'Programming',
        'section': 'Section A',
        'lesson_number': 2,
        'day_of_week': 0,
        'scheduled_date': '2026-12-20',
        'module_title': 'Loops & Control Flow',
        'topics': 'for, while, break',
        'status': 'in_progress',
      });
      expect(lesson.courseCode, 'CSE-101');
      expect(lesson.lessonNumber, 2);
      expect(lesson.status, 'in_progress');
    });

    test('GradingEngine matches Bangladesh Board GPA 5.00 & UGC CGPA 4.00 scales', () {
      expect(GradingEngine.calculateGradeByScale(80, scale: 'gpa_5').gpa, 5.0);
      expect(GradingEngine.calculateGradeByScale(33, scale: 'gpa_5').letterGrade, 'D');
      expect(GradingEngine.calculateGradeByScale(32, scale: 'gpa_5').letterGrade, 'F');
      expect(GradingEngine.calculateGradeByScale(80, scale: 'cgpa_4').gpa, 4.0);
      expect(GradingEngine.calculateGradeByScale(75, scale: 'cgpa_4').gpa, 3.75);
      expect(GradingEngine.calculateGradeByScale(39, scale: 'cgpa_4').letterGrade, 'F');

      final passCheck = GradingEngine.evaluateBdSubjectPass(
        cq: 45,
        mcq: 5,
        practical: 10,
        classTest: 10,
        cqMax: 50,
        mcqMax: 30,
        practicalMax: 10,
        enforceSeparatePass: true,
      );
      expect(passCheck.mcqPassed, isFalse);
      expect(passCheck.letterGrade, 'F');
    });

    test('AuthController.logout resets auth gate, role, and oauth fields cleanly', () async {
      final auth = AuthController.instance;
      await auth.logout();

      expect(auth.isAuthenticated, isFalse);
      expect(auth.isLoading, isFalse);
      expect(auth.gateState, AuthGateState.unauthenticated);
      expect(auth.oauthUnregisteredEmail, isNull);
      expect(auth.oauthUnregisteredName, isNull);
      expect(auth.currentRole, UserRole.student);
    });

    test('AdminResultsScreen.buildStudentSubjectEntries includes cross-semester submitted grades and flags drafts', () {
      final entries = AdminResultsScreen.buildStudentSubjectEntries(
        termSubjects: const [],
        allDeptSubjects: const [
          {
            'code': 'ENGLISH',
            'title': 'English literature',
            'credit': 3.0,
            'is_optional_subject': false,
          },
          {
            'code': 'HIST-101',
            'title': 'History',
            'credit': 3.0,
            'is_optional_subject': false,
          },
        ],
        studentGrades: const [
          {
            'course_code': 'english',
            'course_title': 'English literature',
            'credits': 3.0,
            'total': 80.0,
            'gpa': 4.0,
            'letter_grade': 'A+',
            'is_submitted': true,
            'cq_passed': true,
            'mcq_passed': true,
            'practical_passed': true,
          },
          {
            'course_code': 'HIST-101',
            'total': 60.0,
            'gpa': 3.0,
            'letter_grade': 'B',
            'is_submitted': false,
          },
        ],
        scale: 'cgpa_4',
        isLive: true,
      );

      expect(entries, hasLength(2));
      expect(entries[0].courseCode, 'ENGLISH');
      expect(entries[0].isGraded, isTrue);
      expect(entries[0].totalMarks, 80.0);
      expect(entries[0].gpa, 4.0);
      expect(entries[0].letterGrade, 'A+');

      expect(entries[1].courseCode, 'HIST-101');
      expect(entries[1].isGraded, isFalse);
      expect(entries[1].letterGrade, 'Draft (Not Submitted)');

      final gradedOnly = entries.where((e) => e.isGraded).toList();
      final summary = GradingEngine.calculateUgcCgpa(gradedOnly);
      expect(summary.finalGpa, 4.0);
      expect(summary.letterGrade, 'A+');
      expect(summary.isPass, isTrue);
    });

    test('AdminSystemSettingsData resolves canonical format IDs matching Web', () {
      const settings = AdminSystemSettingsData(
        activeStudentIdFormatId: 'std-dept-yy-seq4',
      );
      final fmt = settings.resolveActiveAcademicIdFormat('student');
      expect(fmt.pattern, '{DEPT}-{YY}-{SEQ4}');
      expect(
        AcademicIdFormatItem.renderAcademicIdFromPattern(
          fmt.pattern,
          'CSE',
          1001,
          year: 2026,
        ),
        'CSE-26-1001',
      );

      // Legacy alias compatibility
      const legacy = AdminSystemSettingsData(
        activeStudentIdFormatId: 'stu-bd-dash',
      );
      expect(
        legacy.resolveActiveAcademicIdFormat('student').id,
        'std-yy-dept-seq4',
      );
    });

    test('AdminPromotionScreen.allocatePromotionRolls skips occupiedTargetRolls and nulls retained/graduated', () {
      final rolls = AdminPromotionScreen.allocatePromotionRolls(
        currentRolls: const [1, 2, 223380],
        isRetainedList: const [false, false, true],
        isGraduating: false,
        autoMeritRoll: true,
        occupiedTargetRolls: const [1, 223380],
      );
      expect(rolls, [2, 3, isNull]);

      final nonMerit = AdminPromotionScreen.allocatePromotionRolls(
        currentRolls: const [1, 2],
        isRetainedList: const [false, false],
        isGraduating: false,
        autoMeritRoll: false,
        occupiedTargetRolls: const [1],
      );
      expect(nonMerit, [2, 3]);

      final graduated = AdminPromotionScreen.allocatePromotionRolls(
        currentRolls: const [1],
        isRetainedList: const [false],
        isGraduating: true,
        autoMeritRoll: true,
        occupiedTargetRolls: const [1],
      );
      expect(graduated, [isNull]);
    });

    testWidgets('NoticeDetailScreen renders full circular without role action at 320x568', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const notice = NoticeItem(
        id: 'notice-1',
        title: 'Winter Vacation Circular',
        category: 'Administrative',
        date: '20 Dec 2026',
        author: 'Registrar Office',
        authorRole: 'Admin',
        content: 'The university will remain closed from 25 Dec to 02 Jan.',
        isPinned: true,
      );

      await tester.pumpWidget(
        _wrap(const NoticeDetailScreen(notice: notice, showRoleAction: false)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Winter Vacation Circular'), findsOneWidget);
      expect(
        find.text('The university will remain closed from 25 Dec to 02 Jan.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('RES-086: slot duration, strict QR & gradebook ID deduplication', () {
    test('AdminSystemSettingsData generates 45m slots and 90m lab end time', () {
      expect(AdminSystemSettingsData.defaultClassSlotDurationMinutes, 45);
      final slots = AdminSystemSettingsData.generateCampusTimeSlots(45);
      expect(slots.first['startTime'], '08:30 AM');
      expect(slots.first['endTime'], '09:15 AM');
      expect(slots.any((s) => s['isBreak'] == true), isTrue);
      expect(
        AdminSystemSettingsData.computeEndTimeFromStart('08:30 AM', 90),
        '10:00 AM',
      );
    });

    test('AttendanceHubScreen.isOptionLiveNow checks strict scheduled window', () {
      final option = <String, dynamic>{
        'dayOfWeek': 0, // Sunday
        'startTime': '08:30 AM',
        'endTime': '09:15 AM',
      };
      expect(
        AttendanceHubScreen.isOptionLiveNow(option, now: DateTime(2026, 12, 20, 8, 29)),
        isFalse,
      );
      expect(
        AttendanceHubScreen.isOptionLiveNow(option, now: DateTime(2026, 12, 20, 8, 30)),
        isTrue,
      );
      expect(
        AttendanceHubScreen.isOptionLiveNow(option, now: DateTime(2026, 12, 20, 9, 15)),
        isTrue,
      );
      expect(
        AttendanceHubScreen.isOptionLiveNow(option, now: DateTime(2026, 12, 20, 9, 16)),
        isFalse,
      );
    });

    test('AttendanceCheckInHelper.validateStudentSessionEligibility blocks wrong course or expired session', () {
      final now = DateTime(2026, 12, 20, 9, 0);
      const student = UserProfile(
        id: 'stu-eng-1',
        name: 'Raisa Islam',
        email: 'raisa@campus.edu',
        avatarUrl: '',
        role: UserRole.student,
        campusId: 'ENGLIS-26-1001',
        studentId: 'ENGLIS-26-1001',
        department: 'English',
        departmentId: 'dept-eng',
        semesterId: 'sem-1',
        sectionName: 'Section A',
      );
      final subjects = <Map<String, dynamic>>[
        {'code': 'ENG-101', 'department_id': 'dept-eng', 'semester_id': 'sem-1'},
        {'code': 'CSE-101', 'department_id': 'dept-cse', 'semester_id': 'sem-1'},
      ];

      expect(
        AttendanceCheckInHelper.validateStudentSessionEligibility(
          session: {
            'is_live': true,
            'course_code': 'ENG-101',
            'department_id': 'dept-eng',
            'section': 'Section A',
            'expires_at': now.millisecondsSinceEpoch + 15000,
          },
          student: student,
          subjects: subjects,
          now: now,
        ),
        isNull,
      );

      expect(
        AttendanceCheckInHelper.validateStudentSessionEligibility(
          session: {
            'is_live': true,
            'course_code': 'CSE-101',
            'department_id': 'dept-cse',
            'section': 'Section A',
            'expires_at': now.millisecondsSinceEpoch + 15000,
          },
          student: student,
          subjects: subjects,
          now: now,
        ),
        isNotNull,
      );

      expect(
        AttendanceCheckInHelper.validateStudentSessionEligibility(
          session: {
            'is_live': true,
            'course_code': 'ENG-101',
            'department_id': 'dept-eng',
            'section': 'Section A',
            'expires_at': now.millisecondsSinceEpoch - 60000,
          },
          student: student,
          subjects: subjects,
          now: now,
        ),
        isNotNull,
      );
    });

    test('GradebookScreen.mergeGradebookRows deduplicates reformatted student ID keeping marks and live ID', () {
      const student = UserProfile(
        id: 'profile-raisa',
        name: 'Raisa Islam',
        email: 'raisa@campus.edu',
        avatarUrl: '',
        role: UserRole.student,
        campusId: 'ENGLIS-26-1001',
        studentId: 'ENGLIS-26-1001',
        department: 'English',
        departmentId: 'dept-eng',
      );
      final merged = GradebookScreen.mergeGradebookRows(
        students: const [student],
        existingGrades: const [
          {
            'student_profile_id': 'profile-raisa',
            'student_id': '26-ENGLI-1001',
            'student_name': 'Raisa Islam',
            'total': 80.0,
            'is_submitted': true,
          },
          {
            'student_profile_id': 'profile-raisa',
            'student_id': 'ENGLIS-26-1001',
            'student_name': 'Raisa Islam',
            'total': 0.0,
            'is_submitted': false,
          },
        ],
        buildBlankRow: (p) => {
          'student_profile_id': p.id,
          'student_id': p.studentId ?? p.campusId,
          'student_name': p.name,
          'total': 0.0,
          'is_submitted': false,
        },
      );

      expect(merged.length, 1);
      expect(merged.first['student_id'], 'ENGLIS-26-1001');
      expect(merged.first['total'], 80.0);
    });
  });

  group('RES-087: advising credit-mode gating, admit card & queue scope', () {
    test('AdvisingEngine.isAdvisingEnabledForUser disables closed dept and enables open dept', () {
      final programs = <Map<String, dynamic>>[
        {
          'id': 'prog-ug',
          'slug': 'undergraduate',
          'default_credit_mode': 'closed',
          'is_enabled': true,
        },
      ];
      final departments = <Map<String, dynamic>>[
        {'id': 'dept-eng', 'code': 'ENGLIS', 'name': 'English literature', 'program_id': 'prog-ug', 'credit_mode': 'closed'},
        {'id': 'dept-cse', 'code': 'CSE', 'name': 'Computer Science', 'program_id': 'prog-ug', 'credit_mode': 'open'},
      ];
      final subjects = <Map<String, dynamic>>[
        {'department_id': 'dept-eng', 'semester_id': 'sem-1', 'code': 'ENG-101', 'credit_mode': 'closed'},
        {'department_id': 'dept-cse', 'semester_id': 'sem-1', 'code': 'CSE-101', 'credit_mode': 'open'},
      ];

      const engStudent = UserProfile(
        id: 'u-eng-stu',
        name: 'Raisa Islam',
        email: 'raisa@campus.edu',
        avatarUrl: '',
        role: UserRole.student,
        campusId: 'ENGLIS-26-1001',
        department: 'English literature',
        departmentId: 'dept-eng',
        departmentCode: 'ENGLIS',
        semesterId: 'sem-1',
      );
      const engTeacher = UserProfile(
        id: 'u-eng-tch',
        name: 'Dr. Eng',
        email: 'eng@campus.edu',
        avatarUrl: '',
        role: UserRole.teacher,
        campusId: 'FAC-ENG-001',
        department: 'English literature',
        departmentId: 'dept-eng',
        departmentCode: 'ENGLIS',
      );
      const cseTeacher = UserProfile(
        id: 'u-cse-tch',
        name: 'Dr. Cse',
        email: 'cse@campus.edu',
        avatarUrl: '',
        role: UserRole.teacher,
        campusId: 'FAC-CSE-001',
        department: 'Computer Science',
        departmentId: 'dept-cse',
        departmentCode: 'CSE',
      );

      expect(
        AdvisingEngine.isAdvisingEnabledForUser(
          user: engStudent,
          departments: departments,
          programs: programs,
          subjects: subjects,
        ),
        isFalse,
      );
      expect(
        AdvisingEngine.isAdvisingEnabledForUser(
          user: engTeacher,
          departments: departments,
          programs: programs,
          subjects: subjects,
        ),
        isFalse,
      );
      expect(
        AdvisingEngine.isAdvisingEnabledForUser(
          user: cseTeacher,
          departments: departments,
          programs: programs,
          subjects: subjects,
        ),
        isTrue,
      );
    });

    test('ExamAdmitCardScreen.evaluateEligibility confirms closed mode even with stale draft', () {
      final closedRes = ExamAdmitCardScreen.evaluateEligibility(
        attendanceRows: const [],
        approvedOrLatestSub: const {'status': 'draft'},
        effectiveAdvisingMode: 'closed',
      );
      expect(closedRes.registrationConfirmed, isTrue);

      final hybridRes = ExamAdmitCardScreen.evaluateEligibility(
        attendanceRows: const [],
        approvedOrLatestSub: null,
        effectiveAdvisingMode: 'hybrid',
      );
      expect(hybridRes.registrationConfirmed, isFalse);

      final openApprovedRes = ExamAdmitCardScreen.evaluateEligibility(
        attendanceRows: const [],
        approvedOrLatestSub: const {'status': 'approved'},
        effectiveAdvisingMode: 'open',
      );
      expect(openApprovedRes.registrationConfirmed, isTrue);
    });

    test('TeacherAdvisingScreen.submissionMatchesFacultyScope matches by departmentId and excludes drafts', () {
      const faculty = UserProfile(
        id: 'fac-1',
        name: 'Dr. Eng',
        email: 'eng@campus.edu',
        avatarUrl: '',
        role: UserRole.teacher,
        campusId: 'FAC-ENG-001',
        department: 'English literature',
        departmentId: 'dept-eng',
        departmentCode: 'ENG',
      );
      final draftSub = const AdvisingSubmission(
        id: 'sub-draft',
        studentId: 'ENGLIS-26-1001',
        studentName: 'Raisa Islam',
        departmentId: 'dept-eng',
        departmentCode: 'ENGLIS',
        semesterName: '12th Semester',
        cgpa: 3.5,
        maxCredits: 18,
        items: [],
        status: 'draft',
      );
      final submittedSub = const AdvisingSubmission(
        id: 'sub-sent',
        studentId: 'ENGLIS-26-1001',
        studentName: 'Raisa Islam',
        departmentId: 'dept-eng',
        departmentCode: 'ENGLIS',
        semesterName: '12th Semester',
        cgpa: 3.5,
        maxCredits: 18,
        items: [],
        status: 'submitted',
      );

      expect(
        TeacherAdvisingScreen.submissionMatchesFacultyScope(
          sub: draftSub,
          faculty: faculty,
          facultyDept: const {'id': 'dept-eng', 'code': 'ENGLIS', 'name': 'English literature'},
        ),
        isFalse,
      );
      expect(
        TeacherAdvisingScreen.submissionMatchesFacultyScope(
          sub: submittedSub,
          faculty: faculty,
          facultyDept: const {'id': 'dept-eng', 'code': 'ENGLIS', 'name': 'English literature'},
        ),
        isTrue,
      );
    });
  });
}
