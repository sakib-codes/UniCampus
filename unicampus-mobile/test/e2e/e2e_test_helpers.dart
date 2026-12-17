import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/main.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/features/auth/controllers/auth_controller.dart';
import 'package:unicampus_mobile/src/features/auth/forgot_password_screen.dart';
import 'package:unicampus_mobile/src/features/auth/login_screen.dart';
import 'package:unicampus_mobile/src/features/auth/register_screen.dart';
import 'package:unicampus_mobile/src/features/auth/reset_password_screen.dart';
import 'package:unicampus_mobile/src/features/auth/widgets/auth_text_field.dart';
import 'package:unicampus_mobile/src/features/guardian/screens/guardian_portal_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_avatar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_chip_bar.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_viewfinder_scanner.dart';
import 'package:unicampus_mobile/src/widgets/shell/adaptive_portal_shell.dart';

const Size kCompactSmallSize = Size(320, 568);
const Size kCompactPhoneSize = Size(360, 780);
const Size kStandardPhoneSize = Size(390, 844);
const Size kLandscapePhoneSize = Size(640, 360);
const Size kTabletPortraitSize = Size(800, 1400);

const List<Size> kResponsiveMatrixSizes = <Size>[
  kCompactSmallSize,
  kCompactPhoneSize,
  kLandscapePhoneSize,
  kTabletPortraitSize,
];

/// Initializes global widget-test flags that disable flaky hardware plugins,
/// network image fetching, and infinite viewfinder animations.
void setUpE2eEnvironment() {
  UcAvatar.isTestMode = true;
  UcViewfinderScanner.isTestMode = true;
}

/// Resets all singleton overrides, theme, locale, system settings, and auth state.
Future<void> resetE2eEnvironment({
  UserRole defaultRole = UserRole.student,
  bool loggedOut = false,
  ThemeMode themeMode = ThemeMode.light,
}) async {
  SupabaseService.instance.setLiveModeForTesting(null);
  SupabaseService.instance.testFilePickerOverride = null;
  SupabaseService.instance.testHttpPostOverride = null;
  SupabaseService.instance.testHttpGetOverride = null;
  SupabaseService.instance.updateLocalSystemSettings(
    AdminSystemSettingsData.defaults(),
  );
  AppLocale.resetForTesting();
  AppTheme.currentThemeMode = themeMode;
  AdaptivePortalShell.notificationBadges.value = <String, int>{
    'notices': 0,
    'messages': 0,
    'pending_users': 0,
    'live_attendance': 0,
  };
  if (loggedOut) {
    await AuthController.instance.logout();
  } else {
    AuthController.instance.login(defaultRole);
  }
}

/// Configures test viewport dimensions and optional simulated keyboard inset.
void setViewport(
  WidgetTester tester,
  Size size, {
  double keyboardInsetBottom = 0.0,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.viewInsets = keyboardInsetBottom > 0
      ? FakeViewPadding(bottom: keyboardInsetBottom)
      : FakeViewPadding.zero;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);
}

/// In-memory [PlatformFile] stub for testing file upload & validation paths.
final class FakePlatformFile extends PlatformFile {
  final String _name;
  final Uint8List _bytes;

  FakePlatformFile(this._name, this._bytes);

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
  Stream<Uint8List> readAsByteStream() => Stream<Uint8List>.value(_bytes);
}

/// Captures `Clipboard.setData` text payloads during widget tests.
class ClipboardCapture {
  String? copiedText;
}

ClipboardCapture installClipboardCapture() {
  final capture = ClipboardCapture();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      final args = call.arguments;
      if (args is Map) {
        capture.copiedText = args['text']?.toString();
      }
    }
    return null;
  });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  return capture;
}

UserProfile loginAsStudent({
  String id = '11111111-1111-4111-8111-111111111101',
  String name = 'Nadia Rahman',
  String email = 'nadia@unicampus.edu.bd',
  String campusId = '26-CSE-0011',
  String departmentId = '11111111-2222-4111-8111-111111111101',
  String departmentCode = 'CSE',
  String department = 'Computer Science & Engineering',
  String semesterName = '3rd Semester',
  String? sectionName = 'Section A',
  String? programId,
  String? programName = 'Undergraduate',
  double? cgpa = 3.84,
  bool academicHold = false,
  bool financialHold = false,
  String? holdReason,
  String? bloodGroup = 'O+',
  String? phone = '+8801711000001',
  String? emergencyPhone = '+8801811000001',
  String? boardRoll,
  String? boardRegistrationNo,
  bool testExamEligible = false,
  int? classRoll,
  String? religion,
}) {
  AuthController.instance.login(UserRole.student);
  final profile = AuthController.instance.user.copyWith(
    id: id,
    name: name,
    email: email,
    campusId: campusId,
    studentId: campusId,
    departmentId: departmentId,
    departmentCode: departmentCode,
    department: department,
    semesterName: semesterName,
    sectionName: sectionName,
    programId: programId,
    programName: programName,
    cgpa: cgpa,
    academicHold: academicHold,
    financialHold: financialHold,
    holdReason: holdReason,
    bloodGroup: bloodGroup,
    phone: phone,
    emergencyPhone: emergencyPhone,
    boardRoll: boardRoll,
    boardRegistrationNo: boardRegistrationNo,
    testExamEligible: testExamEligible,
    classRoll: classRoll,
    religion: religion,
    isApproved: true,
    accountStatus: 'active',
  );
  AuthController.instance.applyLocalProfileUpdate(profile);
  return profile;
}

UserProfile loginAsTeacher({
  String id = '22222222-2222-4222-8222-222222222201',
  String name = 'Dr. Kamal Uddin',
  String email = 'kamal.teacher@unicampus.edu.bd',
  String campusId = 'FAC-CSE-101',
  String departmentId = '11111111-2222-4111-8111-111111111101',
  String departmentCode = 'CSE',
  String department = 'Computer Science & Engineering',
  String designation = 'Associate Professor',
  String officeRoom = 'UB-402',
  String officeHours = 'Sun–Thu 10:00–13:00',
  String availabilityStatus = 'In Office',
  double? baseSalary = 78000,
  String? bloodGroup = 'B+',
  String? phone = '+8801712000002',
}) {
  AuthController.instance.login(UserRole.teacher);
  final profile = AuthController.instance.user.copyWith(
    id: id,
    name: name,
    email: email,
    campusId: campusId,
    teacherCode: campusId,
    departmentId: departmentId,
    departmentCode: departmentCode,
    department: department,
    designation: designation,
    officeRoom: officeRoom,
    officeHours: officeHours,
    availabilityStatus: availabilityStatus,
    baseSalary: baseSalary,
    bloodGroup: bloodGroup,
    phone: phone,
    isApproved: true,
    accountStatus: 'active',
  );
  AuthController.instance.applyLocalProfileUpdate(profile);
  return profile;
}

UserProfile loginAsSuperAdmin({
  String id = '33333333-3333-4333-8333-333333333301',
  String name = 'Prof. Farhana Kabir',
  String email = 'registrar.admin@unicampus.edu.bd',
  String campusId = 'ADM-001',
}) {
  AuthController.instance.login(UserRole.admin);
  final profile = AuthController.instance.user.copyWith(
    id: id,
    name: name,
    email: email,
    campusId: campusId,
    adminRole: 'super_admin',
    department: 'Campus Administration',
    designation: 'Registrar & Controller',
    isApproved: true,
    accountStatus: 'active',
  );
  AuthController.instance.applyLocalProfileUpdate(profile);
  return profile;
}

UserProfile loginAsDeptAdmin({
  String id = '44444444-4444-4444-8444-444444444401',
  String name = 'Dept Admin CSE',
  String email = 'cse.deptadmin@unicampus.edu.bd',
  String campusId = 'DADM-CSE-01',
  String departmentId = '11111111-2222-4111-8111-111111111101',
  String departmentCode = 'CSE',
  String department = 'Computer Science & Engineering',
}) {
  AuthController.instance.login(UserRole.admin);
  final profile = AuthController.instance.user.copyWith(
    id: id,
    name: name,
    email: email,
    campusId: campusId,
    adminRole: 'dept_admin',
    departmentId: departmentId,
    departmentCode: departmentCode,
    department: department,
    designation: 'Department Coordinator',
    isApproved: true,
    accountStatus: 'active',
  );
  AuthController.instance.applyLocalProfileUpdate(profile);
  return profile;
}

/// Pumps the root [UniCampusApp] or a routed [MaterialApp] when an explicit
/// initial route (such as `'/login'` or `'/register'`) is requested.
Future<void> pumpApp(
  WidgetTester tester, {
  String? initialRoute,
  bool dark = false,
}) async {
  if (initialRoute == null) {
    await tester.pumpWidget(const UniCampusApp());
    await tester.pumpAndSettle();
    return;
  }

  await tester.pumpWidget(
    ListenableBuilder(
      key: UniqueKey(),
      listenable: Listenable.merge([
        AppTheme.themeModeNotifier,
        AppLocale.localeNotifier,
      ]),
      builder: (context, _) {
        final mode = AppTheme.themeModeNotifier.value;
        return MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: dark ? ThemeMode.dark : mode,
          initialRoute: initialRoute,
          routes: <String, WidgetBuilder>{
            '/login': (_) => const LoginScreen(),
            '/register': (_) => const RegisterScreen(),
            '/forgot-password': (_) => const ForgotPasswordScreen(),
            '/reset-password': (_) => const ResetPasswordScreen(),
            '/guardian': (_) => const GuardianPortalScreen(),
            '/portal': (_) => const AdaptivePortalShell(),
          },
        );
      },
    ),
  );
  await tester.pumpAndSettle();
}

/// Pumps a single screen wrapped in a themed [MaterialApp].
Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  bool dark = false,
  Map<String, WidgetBuilder>? routes,
}) async {
  await tester.pumpWidget(
    ListenableBuilder(
      key: UniqueKey(),
      listenable: Listenable.merge([
        AppTheme.themeModeNotifier,
        AppLocale.localeNotifier,
      ]),
      builder: (context, _) {
        final mode = AppTheme.themeModeNotifier.value;
        return MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: dark ? ThemeMode.dark : mode,
          routes: routes ??
              <String, WidgetBuilder>{
                '/login': (_) => const LoginScreen(),
                '/register': (_) => const RegisterScreen(),
                '/forgot-password': (_) => const ForgotPasswordScreen(),
                '/reset-password': (_) => const ResetPasswordScreen(),
                '/portal': (_) => const AdaptivePortalShell(),
              },
          home: screen,
        );
      },
    ),
  );
  await tester.pumpAndSettle();
}

/// Ensures [finder] is built and visible inside scrollable views before tapping it.
Future<void> scrollAndTap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        finder,
        240,
        scrollable: scrollables.first,
      );
      await tester.pumpAndSettle();
    }
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Enters text into an [AuthTextField] matched by its case-insensitive label.
Future<void> enterAuthField(
  WidgetTester tester,
  String label,
  String value,
) async {
  final authField = find.ancestor(
    of: find.text(label.toUpperCase()),
    matching: find.byType(AuthTextField),
  );
  final input = find.descendant(
    of: authField,
    matching: find.byType(TextField),
  );
  await tester.ensureVisible(input);
  await tester.pumpAndSettle();
  await tester.enterText(input, value);
  await tester.pumpAndSettle();
}

/// Dismisses an active modal bottom sheet cleanly.
Future<void> dismissModalSheet(WidgetTester tester) async {
  final sheets = find.byType(BottomSheet);
  if (sheets.evaluate().isNotEmpty) {
    Navigator.of(tester.element(sheets.first)).pop();
    await tester.pumpAndSettle();
    return;
  }
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
}

/// Clears any active SnackBars so subsequent SnackBar assertions observe fresh messages.
Future<void> clearSnackBars(WidgetTester tester) async {
  final messengers = find.byType(ScaffoldMessenger);
  if (messengers.evaluate().isNotEmpty) {
    tester.state<ScaffoldMessengerState>(messengers.first).clearSnackBars();
    await tester.pumpAndSettle();
  }
}

/// Scrolls a horizontal [UcChipBar] until [label] is built & visible, then taps it.
Future<void> tapChipInBar(WidgetTester tester, String label) async {
  final finder = find.descendant(
    of: find.byType(UcChipBar),
    matching: find.text(label),
  );
  final chipScrollable = find.descendant(
    of: find.byType(UcChipBar),
    matching: find.byType(Scrollable),
  );
  if (chipScrollable.evaluate().isNotEmpty) {
    if (finder.evaluate().isEmpty) {
      await tester.drag(chipScrollable.first, const Offset(-260, 0));
      await tester.pumpAndSettle();
    }
    if (finder.evaluate().isEmpty) {
      await tester.drag(chipScrollable.first, const Offset(520, 0));
      await tester.pumpAndSettle();
    }
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
