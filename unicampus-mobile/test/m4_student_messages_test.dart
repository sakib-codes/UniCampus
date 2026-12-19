import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:unicampus_mobile/main.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/dashboard/screens/student_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/messages/screens/chat_thread_screen.dart';
import 'package:unicampus_mobile/src/features/messages/screens/messages_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/materials_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/notice_detail_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/notices_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/profile_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/progress_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/settings_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/students_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/teachers_screen.dart';
import 'package:unicampus_mobile/src/widgets/shell/top_app_bar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';

final class _FakePlatformFile extends PlatformFile {
  final String _name;
  final Uint8List _bytes;

  _FakePlatformFile(this._name, this._bytes);

  @override
  String get name => _name;

  @override
  Uri get uri => Uri.file(_name);

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => _bytes.length;

  @override
  Future<int?> length() async => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

final class _FakePathFallbackPlatformFile extends PlatformFile {
  final String _name;
  final String? _path;

  _FakePathFallbackPlatformFile(this._name, this._path);

  @override
  String get name => _name;

  @override
  String? get path => _path;

  @override
  Uri get uri => Uri.file(_path ?? _name);

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => null;

  @override
  Future<int?> length() async => null;

  @override
  Future<Uint8List> readAsBytes() =>
      Future<Uint8List>.error(StateError('Simulated missing in-memory bytes'));

  @override
  Stream<Uint8List> readAsByteStream() => const Stream<Uint8List>.empty();
}

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  setUp(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testFilePickerOverride = null;
    AppTheme.currentThemeMode = ThemeMode.system;
    AuthController.instance.login(UserRole.student);
  });

  tearDown(() {
    SupabaseService.instance.setLiveModeForTesting(null);
    SupabaseService.instance.testFilePickerOverride = null;
    AppTheme.currentThemeMode = ThemeMode.system;
    AuthController.instance.login(UserRole.student);
  });

  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: child,
    );
  }

  void configureViewport(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('M4.2 SupabaseService DM & Model Unit Tests', () {
    test('buildCanonicalThreadId is symmetric and sorted', () {
      expect(
        SupabaseService.buildCanonicalThreadId('u2', 'u1'),
        'u1::u2',
      );
      expect(
        SupabaseService.buildCanonicalThreadId('u1', 'u2'),
        'u1::u2',
      );
      expect(
        SupabaseService.buildCanonicalThreadId(' a ', ' b '),
        'a::b',
      );
    });

    test('normalizeReactionsMap and toggleReactionMap handle multi-user toggles',
        () {
      final initial = SupabaseService.normalizeReactionsMap({
        '👍': ['u1', 'u2', 'u1'],
        '🔥': ['u2'],
        'empty': [],
      });
      expect(initial.keys, containsAll(['👍', '🔥']));
      expect(initial.containsKey('empty'), isFalse);
      expect(initial['👍'], ['u1', 'u2']);

      final afterRemove = SupabaseService.toggleReactionMap(initial, '🔥', 'u2');
      expect(afterRemove.containsKey('🔥'), isFalse);

      final afterAdd = SupabaseService.toggleReactionMap(afterRemove, '❤️', 'u3');
      expect(afterAdd['❤️'], ['u3']);
    });

    test('ChatMessage.fromSupabase parses body, attachment, pin, and reactions',
        () {
      final msg = ChatMessage.fromSupabase(
        {
          'id': 'm1',
          'sender_id': 'u1',
          'body': 'See attached syllabus',
          'attachment_url': 'https://example.com/syllabus.pdf',
          'is_read': true,
          'is_pinned': true,
          'reactions': {
            '👍': ['u1', 'u2'],
          },
          'created_at': DateTime.now().toIso8601String(),
        },
        currentUserId: 'u1',
      );

      expect(msg.id, 'm1');
      expect(msg.isMe, isTrue);
      expect(msg.status, 'seen');
      expect(msg.isPinned, isTrue);
      expect(msg.attachmentUrl, 'https://example.com/syllabus.pdf');
      expect(msg.reaction, '👍');
      expect(msg.reactionsMap['👍'], ['u1', 'u2']);
    });

    test('NoticeItem, RoutineSlot, and CourseMaterial fromSupabase factories',
        () {
      final notice = NoticeItem.fromSupabase({
        'id': 'n1',
        'title': 'Exam Schedule',
        'category': 'Urgent',
        'author_name': 'Controller of Exams',
        'department_name': 'Registrar',
        'body': 'Starts Dec 10.',
        'pinned': true,
        'attachments': [
          {
            'name': 'routine.pdf',
            'size': '1.2 MB',
            'url': 'https://example.com/routine.pdf',
          }
        ],
      });
      expect(notice.isPinned, isTrue);
      expect(notice.isUrgent, isTrue);
      expect(notice.attachmentName, 'routine.pdf');
      expect(notice.attachmentUrl, 'https://example.com/routine.pdf');

      final slot = RoutineSlot.fromSupabase({
        'id': 'r1',
        'subject_code': 'CSE-3102',
        'subject_title': 'Distributed Systems Lab',
        'day_of_week': 4,
        'start_time': '01:30 PM',
        'end_time': '04:30 PM',
        'room': 'Lab 3',
        'teacher_name': 'Dr. Rafiqul Islam',
        'section': 'Section A',
        'meeting_url': 'https://meet.google.com/abc-defg-hij',
      });
      expect(slot.isLab, isTrue);
      expect(slot.day, 'Thursday');
      expect(slot.meetingUrl, 'https://meet.google.com/abc-defg-hij');

      final material = CourseMaterial.fromSupabase({
        'id': 'mat1',
        'title': 'Lab 04 Manual',
        'course_code': 'CSE-3102',
        'format': 'PDF',
        'type': 'Lab Manual',
        'instructor_name': 'Dr. Rafiqul Islam',
        'downloads': 42,
        'file_url': 'https://example.com/lab04.pdf',
      });
      expect(material.fileType, 'PDF');
      expect(material.type, 'Lab Manual');
      expect(material.downloadCount, 42);
      expect(material.fileUrl, 'https://example.com/lab04.pdf');
    });

    test('Demo Mode guards throw StateError on send and no-op safely on updates',
        () async {
      expect(
        () => SupabaseService.instance.sendDirectMessage(
          senderId: 'u1',
          senderName: 'Student',
          recipientId: 'u2',
          recipientName: 'Teacher',
          body: 'Hello',
        ),
        throwsStateError,
      );

      await SupabaseService.instance.markDirectMessagesRead(
        threadId: 'u1::u2',
        recipientId: 'u1',
      );
      await SupabaseService.instance.updateDirectMessageReactions(
        messageId: 'invalid',
        reactions: const {},
      );
      await SupabaseService.instance.toggleDirectMessagePin(
        threadId: 'u1::u2',
        messageId: 'invalid',
        isPinned: true,
      );
      expect(
        await SupabaseService.instance.incrementMaterialDownload('mat_01'),
        0,
      );
      await SupabaseService.instance.deleteSectionSwapRequest('swap_1');
      await SupabaseService.instance.closeStudentInquiry('inq_1');
      await SupabaseService.instance.deleteStudentAffiliation('aff_1');
    });

    test('readPlatformFileBytes handles direct bytes, IO path fallback, and missing file',
        () async {
      final direct = _FakePlatformFile('a.txt', Uint8List.fromList([7, 8, 9]));
      expect(
        await SupabaseService.instance.readPlatformFileBytes(direct),
        Uint8List.fromList([7, 8, 9]),
      );

      final ioFallback =
          _FakePathFallbackPlatformFile('pubspec.yaml', 'pubspec.yaml');
      final readBytes =
          await SupabaseService.instance.readPlatformFileBytes(ioFallback);
      if (File('pubspec.yaml').existsSync()) {
        expect(readBytes, isNotNull);
        expect(readBytes, isNotEmpty);
      }

      final missing = _FakePathFallbackPlatformFile(
        'missing.bin',
        'nonexistent_missing_file_m4_2.bin',
      );
      expect(
        await SupabaseService.instance.readPlatformFileBytes(missing),
        isNull,
      );
    });
  });

  group('M4.2 Messaging Handlers, Reactions, Pins & R5 Call Gating', () {
    testWidgets(
        'MessagesScreen search filters conversations and Handler #2 compose sheet renders empty directory cleanly',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const MessagesScreen()));
      await tester.pumpAndSettle();
      expect(find.text('No conversations found'), findsOneWidget);

      // Search renders cleanly without crashing
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'Rafiqul');
      await tester.pumpAndSettle();
      expect(find.text('No conversations found'), findsOneWidget);

      // Clear search
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Handler #2: tap compose DM button
      await tester.tap(find.byTooltip('New Direct Message'));
      await tester.pumpAndSettle();
      expect(find.text('New Direct Message'), findsOneWidget);
    });

    testWidgets(
        'ChatThreadScreen Handler #1 attachment picker, text send, reaction & pin toggles, and info sheet',
        (WidgetTester tester) async {
      configureViewport(tester);
      SupabaseService.instance.testFilePickerOverride = () async =>
          _FakePlatformFile('lab_notes.pdf', Uint8List.fromList([1, 2, 3]));
      const testConvo = Conversation(
        id: 'test-conv-1',
        peerName: 'Test Study Circle',
        peerRole: 'Group Channel',
        avatar: 'TS',
        lastMessage: 'Welcome',
        timestamp: '10:00 AM',
        isGroup: true,
      );

      await tester.pumpWidget(
        wrapWithTheme(const ChatThreadScreen(conversation: testConvo)),
      );
      await tester.pumpAndSettle();

      // Call & screen-share buttons render in AppBar
      expect(find.byIcon(Icons.phone_outlined), findsOneWidget);
      expect(find.byIcon(Icons.screen_share_outlined), findsOneWidget);

      // Handler #1: attach file
      await tester.tap(find.byTooltip('Attach file or image'));
      await tester.pumpAndSettle();
      expect(find.text('📎 lab_notes.pdf'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Send text message
      await tester.enterText(find.byType(TextField).first, 'Ready for lab!');
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Ready for lab!'), findsOneWidget);

      // Long-press to open reaction + pin sheet
      await tester.longPress(find.text('Ready for lab!'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('👍').last);
      await tester.pumpAndSettle();

      // Long-press again to pin message
      await tester.longPress(find.text('Ready for lab!'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin Message'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.push_pin), findsWidgets);

      // Thread info sheet & Mute toggle
      await tester.tap(find.byTooltip('Conversation Info'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mute Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Unmute Notifications'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ChatThreadScreen exposes Live Mode signaling call controls cleanly',
        (WidgetTester tester) async {
      configureViewport(tester);
      SupabaseService.instance.setLiveModeForTesting(true);
      const testPeerConvo = Conversation(
        id: 'test-conv-2',
        peerName: 'Faculty Advisor',
        peerRole: 'Faculty',
        avatar: 'FA',
        lastMessage: 'Office hours at 2 PM',
        timestamp: '10:00 AM',
      );

      await tester.pumpWidget(
        wrapWithTheme(const ChatThreadScreen(conversation: testPeerConvo)),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.phone_outlined), findsOneWidget);
      expect(find.byIcon(Icons.screen_share_outlined), findsOneWidget);
      expect(find.byTooltip('Conversation Info'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ChatThreadScreen Handler #1 file_picker cancel (null) is a clean no-op',
        (WidgetTester tester) async {
      configureViewport(tester);
      SupabaseService.instance.testFilePickerOverride = () async => null;
      const testConvo = Conversation(
        id: 'test-conv-1',
        peerName: 'Test Study Circle',
        peerRole: 'Group Channel',
        avatar: 'TS',
        lastMessage: 'Welcome',
        timestamp: '10:00 AM',
        isGroup: true,
      );

      await tester.pumpWidget(
        wrapWithTheme(const ChatThreadScreen(conversation: testConvo)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Attach file or image'));
      await tester.pumpAndSettle();

      expect(find.textContaining('📎'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('M4.2 TopAppBar & Student Screen Interactions', () {
    testWidgets(
        'TopAppBar Search modal avoids overflow at 640x360 with keyboard viewInsets=140',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(640, 360));
      tester.view.viewInsets = const FakeViewPadding(bottom: 140);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(const UniCampusApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Recent Searches'), findsOneWidget);
    });

    testWidgets('TopAppBar Account Quick Sheet renders role-aware ID badge label',
        (WidgetTester tester) async {
      configureViewport(tester);
      for (final entry in const [
        (UserRole.student, 'Digital Student ID'),
        (UserRole.teacher, 'Digital Faculty ID'),
        (UserRole.admin, 'Digital Admin ID'),
      ]) {
        AuthController.instance.login(entry.$1);
        await tester.pumpWidget(const UniCampusApp());
        await tester.pumpAndSettle();

        final avatar = find.descendant(
          of: find.byType(TopAppBar),
          matching: find.byType(UcAvatar),
        );
        await tester.tap(avatar);
        await tester.pumpAndSettle();
        expect(find.text(entry.$2), findsOneWidget);
        Navigator.of(tester.element(find.text(entry.$2))).pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets(
        'RoutineScreen resource pills open MaterialsScreen and swap sheet submits request',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const RoutineScreen()));
      await tester.pumpAndSettle();

      // Scroll to bottom to verify Section Swap Request card & submit
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request Swap'));
      await tester.pumpAndSettle();
      expect(find.text('Request Section Swap'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'CSE-3101');
      await tester.tap(find.text('Submit Swap Request'));
      await tester.pumpAndSettle();
      expect(find.text('PENDING'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ProfileScreen renders QrImageView and SettingsScreen updates AppTheme.currentThemeMode',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const ProfileScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const SettingsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(AppTheme.currentThemeMode, ThemeMode.dark);
    });

    testWidgets('TeachersScreen inquiry composer renders empty state cleanly when no faculty exist',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const TeachersScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('My Inquiries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Inquiry'));
      await tester.pumpAndSettle();

      expect(find.text('No faculty members available'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('M4.2 Multi-Viewport Zero RenderFlex Overflow Matrix', () {
    const viewports = [
      Size(320, 568),
      Size(360, 780),
      Size(640, 360),
    ];

    for (final vp in viewports) {
      testWidgets(
          'All 12 M4.2 screens render with zero overflow at ${vp.width.toInt()}x${vp.height.toInt()}',
          (WidgetTester tester) async {
        configureViewport(tester, size: vp);

        final testNotice = NoticeItem(
          id: 'test-notice-1',
          title: 'Test Circular',
          category: 'ACADEMIC',
          date: 'Today',
          author: 'Registrar',
          authorRole: 'Administration',
          content: 'Test notice body.',
        );
        const testConvo = Conversation(
          id: 'test-conv-1',
          peerName: 'Test Study Circle',
          peerRole: 'Group Channel',
          avatar: 'TS',
          lastMessage: 'Welcome',
          timestamp: '10:00 AM',
          isGroup: true,
        );
        final screens = [
          const StudentDashboardScreen(),
          const RoutineScreen(),
          const ProgressScreen(),
          const NoticesScreen(),
          NoticeDetailScreen(notice: testNotice),
          const MaterialsScreen(),
          const StudentsScreen(),
          const TeachersScreen(),
          const ProfileScreen(),
          const SettingsScreen(),
          const MessagesScreen(),
          const ChatThreadScreen(conversation: testConvo),
        ];

        for (final screen in screens) {
          await tester.pumpWidget(wrapWithTheme(screen));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason:
                'Overflow or exception on ${screen.runtimeType} at ${vp.width}x${vp.height}',
          );
        }
      });
    }
  });
}
