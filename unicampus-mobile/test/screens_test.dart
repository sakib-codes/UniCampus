import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_analytics_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_departments_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_finance_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_notices_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_routine_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_users_screen.dart';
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
import 'package:unicampus_mobile/src/features/teacher/screens/attendance_hub_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/gradebook_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_materials_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_notices_screen.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_routine_screen.dart';

import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
  });
  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: child,
    );
  }

  group('Student Screens Verification', () {
    testWidgets('RoutineScreen renders schedule shell and empty state', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const RoutineScreen()));
      await tester.pump();
      expect(find.text('Thursday Schedule'), findsOneWidget);
      expect(find.text('No classes scheduled for this day.'), findsOneWidget);
    });

    testWidgets('ProgressScreen renders CGPA and empty state when ungraded', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const ProgressScreen()));
      await tester.pump();
      expect(find.text('No published semester grades recorded yet.'), findsOneWidget);
    });

    testWidgets('NoticesScreen & NoticeDetailScreen render empty feed and fixture content', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const NoticesScreen()));
      await tester.pump();
      expect(find.text('No campus notices available'), findsOneWidget);

      final testNotice = NoticeItem(
        id: 'test-notice-1',
        title: 'Test Semester Examination Schedule',
        category: 'EXAM',
        date: 'Today',
        author: 'Controller of Examinations',
        authorRole: 'Administration',
        content: 'Official exam schedule details for test verification.',
        isPinned: true,
        attachmentName: 'Exam_Routine_Test.pdf',
      );
      await tester.pumpWidget(wrapWithTheme(NoticeDetailScreen(notice: testNotice)));
      await tester.pump();
      expect(find.text('Official Attachment'), findsOneWidget);
      expect(find.text('Exam_Routine_Test.pdf'), findsOneWidget);
    });

    testWidgets('MaterialsScreen renders vault and empty state', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const MaterialsScreen()));
      await tester.pump();
      expect(find.text('Course Materials & Vault'), findsOneWidget);
      expect(find.text('No course materials found'), findsOneWidget);
    });

    testWidgets('StudentsScreen and TeachersScreen render empty directory states', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const StudentsScreen()));
      await tester.pump();
      expect(find.text('No classmates found'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const TeachersScreen()));
      await tester.pump();
      expect(find.text('Faculty & Teachers Directory'), findsOneWidget);
    });

    testWidgets('ProfileScreen and SettingsScreen render ID card and toggles', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const ProfileScreen()));
      await tester.pump();
      expect(find.text('No campus clubs or society memberships added yet.'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const SettingsScreen()));
      await tester.pump();
      expect(find.text('Push Notifications'), findsOneWidget);
      expect(find.text('Offline Routine & Cache'), findsOneWidget);
    });
  });

  group('Messaging Screens Verification', () {
    testWidgets('MessagesScreen and ChatThreadScreen render empty feed and fixture channel', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const MessagesScreen()));
      await tester.pump();
      expect(find.text('Campus Messages'), findsOneWidget);
      expect(find.text('No conversations found'), findsOneWidget);

      const testConvo = Conversation(
        id: 'test-conv-1',
        peerName: 'Test Study Circle',
        peerRole: 'Group Channel',
        avatar: 'TS',
        lastMessage: 'Welcome to the study circle.',
        timestamp: '10:00 AM',
        unreadCount: 0,
        isOnline: true,
        isGroup: true,
      );
      await tester.pumpWidget(wrapWithTheme(const ChatThreadScreen(conversation: testConvo)));
      await tester.pump();
      expect(find.text('Test Study Circle'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  group('Teacher Screens Verification', () {
    testWidgets('Teacher screens render attendance, gradebook, routine, and materials', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const AttendanceHubScreen()));
      await tester.pump();
      expect(find.text('Dynamic QR Hub'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const GradebookScreen()));
      await tester.pump();
      expect(find.text('Faculty Gradebook Studio'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const TeacherRoutineScreen()));
      await tester.pump();
      expect(find.text('Faculty Master Routine'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const TeacherMaterialsScreen()));
      await tester.pump();
      expect(find.text('Faculty Course Materials Manager'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const TeacherNoticesScreen()));
      await tester.pump();
      expect(find.text('Faculty Notice Publisher'), findsOneWidget);
    });
  });

  group('Admin Screens Verification', () {
    testWidgets('Admin screens render users, depts, routine, notices, finance, and analytics', (tester) async {
      await tester.pumpWidget(wrapWithTheme(const AdminUsersScreen()));
      await tester.pump();
      expect(find.text('Campus User Accounts & Roles'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const AdminDepartmentsScreen()));
      await tester.pump();
      expect(find.text('Academic Departments'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const AdminRoutineScreen()));
      await tester.pump();
      expect(find.text('Master Routine & Room Allocation'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const AdminNoticesScreen()));
      await tester.pump();
      expect(find.text('Campus Broadcast Manager'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const AdminFinanceScreen()));
      await tester.pump();
      expect(find.text('Campus Treasury & Finance'), findsOneWidget);

      await tester.pumpWidget(wrapWithTheme(const AdminAnalyticsScreen()));
      await tester.pump();
      expect(find.text('Institutional Campus Analytics'), findsOneWidget);
    });
  });
}
