import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/i18n.dart';
import 'package:unicampus_mobile/src/core/models/bd_calendar.dart';
import 'package:unicampus_mobile/src/core/models/system_config.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/admin/screens/admin_settings_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/settings_screen.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';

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

  group('Tier 1: Feature 11 — Settings, Maintenance & i18n Happy Paths', () {
    testWidgets(
      'T1-F11-01: SettingsScreen theme switcher updates AppTheme.currentThemeMode',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent();
        await pumpScreen(tester, const SettingsScreen());

        await scrollAndTap(tester, find.text('Dark'));
        expect(AppTheme.currentThemeMode, ThemeMode.dark);

        await scrollAndTap(tester, find.text('Light'));
        expect(AppTheme.currentThemeMode, ThemeMode.light);

        await scrollAndTap(tester, find.text('System'));
        expect(AppTheme.currentThemeMode, ThemeMode.system);
      },
    );

    testWidgets(
      'T1-F11-02: SettingsScreen toggles notification switches and clears cache',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsStudent();
        await pumpScreen(tester, const SettingsScreen());

        await scrollAndTap(tester, find.text('Offline Routine & Cache'));
        await scrollAndTap(tester, find.text('Urgent Campus Notices'));

        await scrollAndTap(tester, find.text('Clear Cache'));
        expect(find.text('Cleared'), findsWidgets);
        expect(find.text('Cache cleared successfully'), findsOneWidget);
      },
    );

    testWidgets(
      'T1-F11-03: AdminSettingsScreen updates institution branding, adds custom ID format, and saves',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminSettingsScreen());

        await tester.enterText(
          find.widgetWithText(TextField, 'Institution Name'),
          'Dhaka Central College',
        );
        await tester.pumpAndSettle();
        expect(find.text('Dhaka Central College'), findsWidgets);

        await scrollAndTap(tester, find.text('ID Formats'));
        await scrollAndTap(tester, find.text('+ Custom Format'));

        await tester.enterText(
          find.widgetWithText(TextField, 'Format Name'),
          'Evening Batch',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Pattern'),
          '{YY}-EV-{DEPT}-{SEQ3}',
        );
        await scrollAndTap(tester, find.text('Add Format'));
        expect(find.text('Evening Batch'), findsOneWidget);

        await scrollAndTap(tester, find.text('Save System Settings'));
        expect(
          find.text('System settings saved (Demo Mode).'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'T1-F11-04: AdminSettingsScreen configures weekly_holidays preserving BD Sun-Thu default',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminSettingsScreen());

        final defaults = AdminSystemSettingsData.defaults();
        expect(defaults.weeklyHolidays, const ['Fri', 'Sat']);
        expect(defaults.activeWorkingDayIndices, const [0, 1, 2, 3, 4]);
        expect(
          BdCalendar.getActiveWorkingDayShortNames(defaults.weeklyHolidays),
          const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu'],
        );

        await tester.tap(find.text('Schedule & System'));
        await tester.pumpAndSettle();
        expect(find.text('Weekly Holidays (Max 6)'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilterChip, 'Thu'));
        await tester.pumpAndSettle();

        final thuChip = tester.widget<FilterChip>(
          find.widgetWithText(FilterChip, 'Thu'),
        );
        expect(thuChip.selected, isTrue);
      },
    );

    testWidgets(
      'T1-F11-05: AdminSettingsScreen toggles maintenanceMode and SettingsScreen supports global EN/BN i18n',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminSettingsScreen());

        await tester.tap(find.text('Schedule & System'));
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.text('Maintenance Mode'));
        expect(find.text('Maintenance Notice Banner'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextField, 'Maintenance Notice Banner'),
          'Semester Upgrade Window',
        );
        await scrollAndTap(tester, find.text('Save System Settings'));

        // Verify global AppLocale dictionary supports EN & BN tokens cleanly
        expect(
          AppLocale.tr('settings.language', localeOverride: 'en'),
          'Language & Regional',
        );
        expect(
          AppLocale.tr('settings.language', localeOverride: 'bn'),
          'ভাষা ও অঞ্চল',
        );

        loginAsStudent();
        await pumpScreen(tester, const SettingsScreen());
        await scrollAndTap(tester, find.text('Language & Regional'));
        expect(find.textContaining('Region locked'), findsNothing);
        expect(find.textContaining('বাংলা'), findsWidgets);

        await scrollAndTap(tester, find.textContaining('বাংলা').first);
        expect(AppLocale.current, 'bn');
        expect(
          find.text(AppLocale.tr('settings.title', localeOverride: 'bn')),
          findsWidgets,
        );
        expect(
          find.text(AppLocale.tr('settings.language', localeOverride: 'bn')),
          findsOneWidget,
        );
        expect(find.textContaining('বাংলা (BN)'), findsWidgets);
      },
    );
  });

  group('Tier 2: Feature 11 — Settings, Maintenance & i18n Edge Cases', () {
    testWidgets(
      'T2-F11-01: AdminSettingsScreen blocks disabling all 7 working days (7th holiday guard)',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsSuperAdmin();

        await expectLater(
          () => SupabaseService.instance.upsertSystemSettings({
            'weekly_holidays': const [
              'Sun',
              'Mon',
              'Tue',
              'Wed',
              'Thu',
              'Fri',
              'Sat',
            ],
          }),
          throwsArgumentError,
        );

        await pumpScreen(
          tester,
          const AdminSettingsScreen(
            initialSettingsOverride: AdminSystemSettingsData(
              weeklyHolidays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
            ),
          ),
        );

        await tester.tap(find.text('Schedule & System'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilterChip, 'Sun'));
        await tester.pumpAndSettle();

        expect(
          find.text('At least 1 working day must remain active.'),
          findsOneWidget,
        );
        final sunChip = tester.widget<FilterChip>(
          find.widgetWithText(FilterChip, 'Sun'),
        );
        expect(sunChip.selected, isFalse);
      },
    );

    testWidgets(
      'T2-F11-02: AdminSettingsScreen clamps Session Timeout [5, 1440] bounds in UI and helper',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminSettingsScreen());

        await tester.tap(find.text('Schedule & System'));
        await tester.pumpAndSettle();

        final timeoutField = find.widgetWithText(
          TextField,
          'Session Timeout (5–1440 mins)',
        );
        expect(timeoutField, findsOneWidget);

        // Below minimum (< 5) clamps to 5 on Save
        await tester.enterText(timeoutField, '1');
        await scrollAndTap(tester, find.text('Save System Settings'));
        expect(
          tester.widget<TextField>(timeoutField).controller?.text,
          '5',
        );
        await clearSnackBars(tester);

        // Above maximum (> 1440) clamps to 1440 on Save
        await tester.enterText(timeoutField, '5000');
        await scrollAndTap(tester, find.text('Save System Settings'));
        expect(
          tester.widget<TextField>(timeoutField).controller?.text,
          '1440',
        );

        expect(SupabaseService.clampSessionTimeout(1), 5);
        expect(SupabaseService.clampSessionTimeout(-20), 5);
        expect(SupabaseService.clampSessionTimeout(45), 45);
        expect(SupabaseService.clampSessionTimeout(1440), 1440);
        expect(SupabaseService.clampSessionTimeout(5000), 1440);
      },
    );

    testWidgets(
      'T2-F11-03: AdminSettingsScreen validates empty ID format and reassigns active format on delete',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdminSettingsScreen());

        await scrollAndTap(tester, find.text('ID Formats'));

        await scrollAndTap(tester, find.text('+ Custom Format'));
        await scrollAndTap(tester, find.text('Add Format'));
        expect(find.text('Format name is required.'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Format Name'),
          'Temp ID Format',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Pattern'),
          '{YY}-TMP-{SEQ3}',
        );
        await scrollAndTap(tester, find.text('Add Format'));
        expect(find.text('Temp ID Format'), findsOneWidget);

        await scrollAndTap(tester, find.text('Temp ID Format'));
        await scrollAndTap(tester, find.byTooltip('Delete Format').first);

        expect(find.text('Temp ID Format'), findsNothing);
        expect(find.text('ACTIVE'), findsOneWidget);
      },
    );

    testWidgets(
      'T2-F11-04: SettingsScreen and AdminSettingsScreen render cleanly at 320x568 and 640x360 in Dark Mode',
      (tester) async {
        expect(AppColors.dark.canvas, isNot(equals(AppColors.light.canvas)));

        for (final size in [kCompactSmallSize, kLandscapePhoneSize]) {
          setViewport(tester, size);
          loginAsStudent();
          await pumpScreen(tester, const SettingsScreen(), dark: true);
          expect(tester.takeException(), isNull);

          loginAsSuperAdmin();
          await pumpScreen(tester, const AdminSettingsScreen(), dark: true);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'T2-F11-05: Maintenance mode displays lockdown notice for Student, Teacher, and dept_admin while Super Admin retains access',
      (tester) async {
        setViewport(tester, kStandardPhoneSize);

        SupabaseService.instance.updateLocalSystemSettings(
          const AdminSystemSettingsData(
            maintenanceMode: true,
            maintenanceReason: 'Scheduled Exam DB Upgrade',
          ),
        );
        expect(SupabaseService.instance.maintenanceMode, isTrue);

        // M3 Target: Non-super-admin shells must surface maintenance banner/lockdown when maintenanceMode == true
        loginAsStudent();
        await pumpScreen(tester, const AdaptivePortalShell());
        expect(find.textContaining('Scheduled Exam DB Upgrade'), findsOneWidget);

        loginAsTeacher();
        await pumpScreen(tester, const AdaptivePortalShell());
        expect(find.textContaining('Scheduled Exam DB Upgrade'), findsOneWidget);

        loginAsDeptAdmin(departmentId: 'dept-cse-1', departmentCode: 'CSE');
        await pumpScreen(tester, const AdaptivePortalShell());
        expect(find.textContaining('Scheduled Exam DB Upgrade'), findsOneWidget);

        // Super Admin retains full console access
        loginAsSuperAdmin();
        await pumpScreen(tester, const AdaptivePortalShell());
        expect(find.text('Campus Admin Console'), findsOneWidget);
      },
    );
  });
}
