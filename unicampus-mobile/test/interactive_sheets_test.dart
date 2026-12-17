import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/dashboard/screens/student_dashboard_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/materials_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/notices_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/profile_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/progress_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/routine_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/settings_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/students_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/teachers_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';

void main() {
  setUpAll(() {
    UcAvatar.isTestMode = true;
    UcViewfinderScanner.isTestMode = true;
  });

  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: child,
    );
  }

  void configureViewport(WidgetTester tester, {Size size = const Size(390, 844)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('Milestone 2 Interactive Sheets & Components', () {
    testWidgets(
        'Student Dashboard: renders empty schedule cleanly when no sessions exist',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const StudentDashboardScreen()));
      await tester.pumpAndSettle();

      // Verify empty schedule state
      expect(find.text('No classes scheduled for today.'), findsOneWidget);
      expect(find.text('Live Lecture', skipOffstage: false), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Routine Screen: Mode switch and Propose Study Slot sheet',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const RoutineScreen()));
      await tester.pumpAndSettle();

      // Verify Classes mode default
      expect(find.text('Thursday Schedule'), findsOneWidget);
      expect(find.text('Classes'), findsOneWidget);
      expect(find.text('Peer Circles'), findsOneWidget);

      // Switch to Peer Circles mode
      await tester.tap(find.text('Peer Circles'));
      await tester.pumpAndSettle();

      expect(find.text('Peer Study Circles'), findsOneWidget);
      expect(find.text('Organize a Study Session'), findsOneWidget);

      // Open Propose Study Slot sheet
      await tester.tap(find.text('Propose Slot'));
      await tester.pumpAndSettle();

      expect(find.text('Propose Peer Study Circle'), findsOneWidget);
      expect(find.text('Publish Study Circle'), findsOneWidget);

      // Submit new study circle
      await tester.tap(find.text('Publish Study Circle'));
      await tester.pumpAndSettle();
      expect(find.text('Propose Peer Study Circle'), findsNothing);
    });

    testWidgets(
        'Routine Screen: Peer Circles mode renders with zero RenderFlex overflow on 320x568 dp',
        (WidgetTester tester) async {
      configureViewport(tester, size: const Size(320, 568));
      await tester.pumpWidget(wrapWithTheme(const RoutineScreen()));
      await tester.pumpAndSettle();

      // Switch to Peer Circles mode on ultra-compact 320dp viewport
      await tester.tap(find.text('Peer Circles'));
      await tester.pumpAndSettle();

      // Verify CTA banner rendered without overflow
      expect(find.text('Peer Study Circles'), findsOneWidget);
      expect(find.text('Organize a Study Session'), findsOneWidget);
      expect(find.text('Propose Slot'), findsOneWidget);

      // Scroll down cleanly on ultra-compact screen
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Progress Screen: GPA Simulator or empty state renders cleanly',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const ProgressScreen()));
      await tester.pumpAndSettle();

      expect(find.text('No published semester grades recorded yet.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test(
        'ProgressScreen.resolveLiveSimulatedCourses reads Supabase credit column (15.0 Cr)',
        () {
      final resolved = ProgressScreen.resolveLiveSimulatedCourses(
        submissions: [
          {
            'id': 'sub-1',
            'status': 'approved',
            'semester_name': '6th Semester',
            'selected_courses': [
              {'courseCode': 'CSE-3101', 'sectionId': 's1'},
              {'courseCode': 'CSE-3102', 'sectionId': 's2'},
              {'courseCode': 'CSE-3205', 'sectionId': 's3'},
              {'courseCode': 'CSE-3206', 'sectionId': 's4'},
              {'courseCode': 'CSE-3209', 'sectionId': 's5'},
              {'courseCode': 'CSE-3211', 'sectionId': 's6'},
            ],
          },
        ],
        subjects: [
          {'code': 'CSE-3101', 'title': 'Design & Analysis of Algorithms', 'credit': 3.0},
          {'code': 'CSE-3102', 'title': 'Algorithms Lab & Problem Solving', 'credit': 1.5},
          {'code': 'CSE-3205', 'title': 'Software Engineering & Architecture', 'credit': 3.0},
          {'code': 'CSE-3206', 'title': 'Software Development Project Lab', 'credit': 1.5},
          {'code': 'CSE-3209', 'title': 'Computer Networks & Security', 'credit': 3.0},
          {'code': 'CSE-3211', 'title': 'Database Management Systems', 'credit': 3.0},
        ],
      );

      expect(resolved.length, 6);
      final totalCredits = resolved.fold<double>(
        0.0,
        (sum, c) => sum + (c['credits'] as double),
      );
      expect(totalCredits, 15.0);
      expect(resolved[1]['title'], 'Algorithms Lab & Problem Solving');
      expect(resolved[1]['credits'], 1.5);
    });

    testWidgets(
        'Profile Screen: 3D Flip Card animation toggles front and back',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const ProfileScreen()));
      await tester.pumpAndSettle();

      // Tap Flip ID Card AppBar button
      await tester.tap(find.byIcon(Icons.flip_camera_android_outlined));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Tap Flip button again to return to Front
      await tester.tap(find.byIcon(Icons.flip_camera_android_outlined));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Notices Screen: empty feed renders cleanly',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const NoticesScreen()));
      await tester.pumpAndSettle();

      expect(find.text('No campus notices available'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Materials Screen: Resource vault empty state renders cleanly',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const MaterialsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Course Materials & Vault'), findsOneWidget);
      expect(find.text('No course materials found'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Students Screen: empty classmates state renders cleanly',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const StudentsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('No classmates found'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Teachers Screen: directory empty state renders cleanly',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const TeachersScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Faculty & Teachers Directory'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Settings Screen: Cache size breakdown and clear cache action',
        (WidgetTester tester) async {
      configureViewport(tester);
      await tester.pumpWidget(wrapWithTheme(const SettingsScreen()));
      await tester.pumpAndSettle();

      // Scroll down to reveal Storage section
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();

      expect(find.text('Clear Cache'), findsOneWidget);

      // Clear cache
      await tester.tap(find.text('Clear Cache'));
      await tester.pumpAndSettle();

      expect(find.text('Cleared'), findsWidgets);
    });

    group('Multi-Viewport Responsive Breakpoints (Mobile & Landscape)', () {
      final viewports = [
        const Size(320, 568), // Ultra-compact portrait (iPhone SE 1st gen)
        const Size(360, 780), // Standard Android compact portrait
        const Size(390, 844), // Standard iPhone portrait
        const Size(412, 915), // Standard large Android portrait
        const Size(640, 360), // Compact landscape
        const Size(844, 390), // Standard landscape
        const Size(800, 1400), // Tablet portrait
      ];

      for (final vp in viewports) {
        testWidgets(
            'Render all screens cleanly without overflows on ${vp.width.toInt()}x${vp.height.toInt()}',
            (WidgetTester tester) async {
          configureViewport(tester, size: vp);

          final screens = [
            const StudentDashboardScreen(),
            const RoutineScreen(),
            const ProgressScreen(),
            const ProfileScreen(),
            const NoticesScreen(),
            const MaterialsScreen(),
            const StudentsScreen(),
            const TeachersScreen(),
            const SettingsScreen(),
          ];

          for (final screen in screens) {
            await tester.pumpWidget(wrapWithTheme(screen));
            await tester.pumpAndSettle();
            if (screen is RoutineScreen) {
              await tester.tap(find.text('Peer Circles'));
              await tester.pumpAndSettle();
            }
          }
        });
      }

      final landscapeViewports = [
        const Size(568, 320),
        const Size(640, 360),
        const Size(844, 390),
      ];

      for (final vp in landscapeViewports) {
        testWidgets(
            'Interactive bottom sheets render without overflow on landscape ${vp.width.toInt()}x${vp.height.toInt()}',
            (WidgetTester tester) async {
          configureViewport(tester, size: vp);

          // Propose Peer Study Circle sheet on landscape viewport
          await tester.pumpWidget(wrapWithTheme(const RoutineScreen()));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Peer Circles'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Propose Slot'));
          await tester.pumpAndSettle();
          expect(find.text('Propose Peer Study Circle'), findsOneWidget);
          Navigator.of(tester.element(find.text('Propose Peer Study Circle'))).pop();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    });
  });
}
