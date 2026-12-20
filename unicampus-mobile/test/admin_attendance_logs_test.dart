import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_analytics_screen.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_attendance_logs_screen.dart';

Widget _wrapWithTheme(Widget child) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: child,
  );
}

void main() {
  testWidgets(
    'AdminAnalyticsScreen navigates to AdminAttendanceLogsScreen when tapping Attendance card',
    (tester) async {
      await tester.pumpWidget(_wrapWithTheme(const AdminAnalyticsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Real-time Campus Attendance Average'), findsOneWidget);
      await tester.tap(find.text('Real-time Campus Attendance Average'));
      await tester.pumpAndSettle();

      expect(find.byType(AdminAttendanceLogsScreen), findsOneWidget);
      expect(find.text('Attendance Logs'), findsOneWidget);
      expect(find.text('No attendance logs recorded yet'), findsOneWidget);
    },
  );

  testWidgets(
    'AdminAttendanceLogsScreen renders zero-overflow at 320x568 and toggles views',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final errors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(details);
      };
      addTearDown(() => FlutterError.onError = prevOnError);

      await tester.pumpWidget(
        _wrapWithTheme(const AdminAttendanceLogsScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('By Subject (0)'), findsOneWidget);
      expect(find.text('All Logs (0)'), findsOneWidget);
      expect(find.text('No attendance logs recorded yet'), findsOneWidget);

      await tester.tap(find.text('All Logs (0)'));
      await tester.pumpAndSettle();

      expect(find.text('No attendance logs recorded yet'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );
}
