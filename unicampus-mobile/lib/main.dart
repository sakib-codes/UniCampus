import 'package:material_ui/material_ui.dart';
import 'src/core/services/supabase_service.dart';
import 'src/core/theme.dart';
import 'src/features/auth/controllers/auth_controller.dart';
import 'src/features/auth/forgot_password_screen.dart';
import 'src/features/auth/login_screen.dart';
import 'src/features/auth/register_screen.dart';
import 'src/features/auth/reset_password_screen.dart';
import 'src/features/guardian/screens/guardian_portal_screen.dart';
import 'src/features/messages/services/call_signaling_service.dart';
import 'src/features/messages/widgets/active_call_sheet.dart';
import 'src/features/onboarding/onboarding_screen.dart';
import 'src/features/splash/splash_screen.dart';
import 'src/widgets/shell/adaptive_portal_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseService.initializeFromEnvironment();
  await AuthController.instance.restoreSession();
  runApp(const UniCampusApp());
}

class UniCampusApp extends StatelessWidget {
  const UniCampusApp({super.key});

  @override
  Widget build(BuildContext context) {
    final bool showPortal =
        !SupabaseService.instance.isLiveMode ||
        AuthController.instance.isAuthenticated;

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.themeModeNotifier,
      builder: (context, mode, _) {
        return MaterialApp(
          title: 'UniCampus',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) {
            return Stack(
              children: [
                ?child,
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: CallSignalingService.instance,
                    builder: (_, _) => const ActiveCallOverlay(),
                  ),
                ),
              ],
            );
          },
          initialRoute: '/',
          routes: {
            '/': (context) => showPortal
                ? const AdaptivePortalShell()
                : const LoginScreen(),
            '/splash': (context) =>
                const SplashScreen(initialDark: false, autoNavigate: true),
            '/splash-dark': (context) =>
                const SplashScreen(initialDark: true, autoNavigate: true),
            '/onboarding': (context) => const OnboardingScreen(),
            '/login': (context) => const LoginScreen(),
            '/register': (context) => const RegisterScreen(),
            '/forgot-password': (context) => const ForgotPasswordScreen(),
            '/reset-password': (context) => const ResetPasswordScreen(),
            '/guardian': (context) => const GuardianPortalScreen(),
            '/portal': (context) => const AdaptivePortalShell(),
          },
        );
      },
    );
  }
}
