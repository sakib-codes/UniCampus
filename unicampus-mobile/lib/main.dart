import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'src/core/i18n.dart';
import 'src/core/services/supabase_service.dart';
import 'src/core/theme.dart';
import 'src/features/auth/controllers/auth_controller.dart';
import 'src/features/auth/forgot_password_screen.dart';
import 'src/features/auth/login_screen.dart';
import 'src/features/auth/register_screen.dart';
import 'src/features/auth/reset_password_screen.dart';
import 'src/features/guardian/screens/guardian_portal_screen.dart';
import 'src/features/messages/services/call_push_service.dart';
import 'src/features/messages/services/call_signaling_service.dart';
import 'src/features/messages/widgets/active_call_sheet.dart';
import 'src/features/onboarding/onboarding_screen.dart';
import 'src/features/splash/splash_screen.dart';
import 'src/widgets/shell/adaptive_portal_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await CallPushService.instance.initialize();
  await AppLocale.init();
  await AppTheme.init();
  await SupabaseService.initializeFromEnvironment();
  await AuthController.instance.restoreSession();
  runApp(const UniCampusApp());
}

class UniCampusApp extends StatefulWidget {
  const UniCampusApp({super.key});

  static final GlobalKey<NavigatorState> appNavigatorKey =
      GlobalKey<NavigatorState>();

  @override
  State<UniCampusApp> createState() => _UniCampusAppState();
}

class _UniCampusAppState extends State<UniCampusApp> {
  StreamSubscription<AuthState>? _authSub;
  bool _isHandlingRecovery = false;

  @override
  void initState() {
    super.initState();
    _authSub = SupabaseService.instance.onAuthStateChange.listen((authState) {
      if (authState.event == AuthChangeEvent.passwordRecovery) {
        _openResetPassword();
      }
    });
  }

  void _openResetPassword() {
    if (_isHandlingRecovery) return;
    _isHandlingRecovery = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = UniCampusApp.appNavigatorKey.currentState;
      if (nav != null) {
        nav.pushNamed('/reset-password').whenComplete(() {
          _isHandlingRecovery = false;
        });
      } else {
        _isHandlingRecovery = false;
      }
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget portalOrLogin() => (!SupabaseService.instance.isLiveMode ||
            AuthController.instance.isAuthenticated)
        ? const AdaptivePortalShell()
        : const LoginScreen();

    return ListenableBuilder(
      listenable: Listenable.merge([
        AppTheme.themeModeNotifier,
        AppLocale.localeNotifier,
      ]),
      builder: (context, _) {
        final mode = AppTheme.themeModeNotifier.value;
        return MaterialApp(
          navigatorKey: UniCampusApp.appNavigatorKey,
          title: 'UniCampus',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) {
            final brightness = Theme.of(context).brightness;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.systemUiOverlayStyle(brightness),
              child: Stack(
                children: [
                  ?child,
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: CallSignalingService.instance,
                      builder: (_, _) => const ActiveCallOverlay(),
                    ),
                  ),
                ],
              ),
            );
          },
          initialRoute: '/',
          routes: {
            '/': (context) => portalOrLogin(),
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
            '/portal': (context) => portalOrLogin(),
          },
        );
      },
    );
  }
}
