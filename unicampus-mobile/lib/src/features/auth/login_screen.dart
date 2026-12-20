import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/common/uc_button.dart';
import '../../widgets/common/uc_loading_indicator.dart';
import '../../widgets/shell/adaptive_portal_shell.dart';
import '../guardian/screens/guardian_portal_screen.dart';
import 'account_status_screen.dart';
import 'controllers/auth_controller.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';
import 'widgets/auth_text_field.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _emailFocusNode = FocusNode();
  final FocusNode _passwordFocusNode = FocusNode();

  bool _isPasswordStep = false;
  bool _isSubmitting = false;
  bool _isTransitioningToPortal = false;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _authSub =
          SupabaseService.instance.client?.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.signedIn && mounted) {
          void handleOAuth() async {
            final state =
                await AuthController.instance.evaluateCurrentSession();
            if (!mounted) return;
            if (state == AuthGateState.authenticated) {
              setState(() => _isTransitioningToPortal = true);
              _navigateToPortal();
            } else if (state == AuthGateState.notFound) {
              final auth = AuthController.instance;
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(
                  builder: (_) => RegisterScreen(
                    initialEmail: auth.oauthUnregisteredEmail,
                    initialName: auth.oauthUnregisteredName,
                    isOAuthRegistration: true,
                  ),
                ),
                (_) => false,
              );
            } else if (state == AuthGateState.pendingApproval ||
                state == AuthGateState.rejected) {
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(
                  builder: (_) => AccountStatusScreen(initialState: state),
                ),
                (_) => false,
              );
            } else if (state == AuthGateState.suspended) {
              _showError(
                AuthController.instance.errorMessage ??
                    'This account is currently suspended.',
              );
            }
          }

          handleOAuth();
        }
      });
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    final colors = context.appColors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: colors.danger,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  void _navigateToPortal() {
    if (!mounted) return;
    final app = context.findAncestorWidgetOfExactType<MaterialApp>();
    if (app?.routes?.containsKey('/portal') ?? false) {
      Navigator.of(context).pushNamedAndRemoveUntil('/portal', (_) => false);
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const AdaptivePortalShell(),
        transitionDuration: const Duration(milliseconds: 180),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation,
          child: child,
        ),
      ),
      (_) => false,
    );
  }

  void _continueToPassword() {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showError('Please enter a valid institutional email address');
      return;
    }
    setState(() => _isPasswordStep = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isPasswordStep) {
        _passwordFocusNode.requestFocus();
      }
    });
  }

  void _backToEmail() {
    setState(() => _isPasswordStep = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isPasswordStep) {
        _emailFocusNode.requestFocus();
      }
    });
  }

  Future<void> _handleSignIn() async {
    if (_isSubmitting) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || !email.contains('@')) {
      _showError('Please enter a valid email address');
      return;
    }
    if (password.isEmpty) {
      _showError('Please enter your password');
      return;
    }
    if (password.length < 6) {
      _showError('Password must be at least 6 characters');
      return;
    }

    setState(() => _isSubmitting = true);
    final ok = await AuthController.instance.signInWithEmail(email, password);
    if (!mounted) return;

    if (ok) {
      setState(() => _isTransitioningToPortal = true);
      _navigateToPortal();
    } else {
      setState(() => _isSubmitting = false);
      final gate = AuthController.instance.gateState;
      if (gate == AuthGateState.pendingApproval ||
          gate == AuthGateState.rejected) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => AccountStatusScreen(initialState: gate),
          ),
          (_) => false,
        );
        return;
      }
      _showError(
        AuthController.instance.errorMessage ?? 'Unable to sign in. Try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              children: [
            // Custom Back Navigation
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: (_isPasswordStep || Navigator.canPop(context))
                    ? Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.line,
                            width: 1.0,
                          ),
                        ),
                        child: IconButton(
                          onPressed: _isPasswordStep
                              ? _backToEmail
                              : () => Navigator.of(context).pop(),
                          icon: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 18,
                          ),
                          color: colors.fg,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      )
                    : const SizedBox(height: 44, width: 44),
              ),
            ),

            // Main Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 12),

                    // App Logo
                    const BrandLogo(size: 64, withOuterContainer: true),
                    const SizedBox(height: 24),

                    // Welcome Back Text
                    Text(
                      'Welcome back',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Surface Card with the Split Form
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colors.line, width: 1.0),
                        boxShadow: AppShadows.subtle(context),
                      ),
                      child: PageTransitionSwitcher(
                        duration: const Duration(milliseconds: 180),
                        reverse: !_isPasswordStep,
                        transitionBuilder: (
                          Widget child,
                          Animation<double> animation,
                          Animation<double> secondaryAnimation,
                        ) {
                          return SharedAxisTransition(
                            animation: animation,
                            secondaryAnimation: secondaryAnimation,
                            transitionType: SharedAxisTransitionType.horizontal,
                            fillColor: colors.surface,
                            child: child,
                          );
                        },
                        child: _isPasswordStep
                            ? _buildPasswordStep()
                            : _buildEmailStep(),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
          if (_isTransitioningToPortal)
            Positioned.fill(
              child: ColoredBox(
                color: colors.canvas,
                child: SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxWidth: 340),
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: colors.line),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const BrandLogo(size: 64, withOuterContainer: true),
                            const SizedBox(height: 20),
                            const UcLoadingIndicator(),
                            const SizedBox(height: 16),
                            Text(
                              'Opening your workspace...',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: colors.fg,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Preparing your campus dashboard',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.fgMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmailStep() {
    final colors = context.appColors;
    return Column(
      key: const ValueKey('email_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Sign In',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthTextField(
          label: 'Email Address',
          hintText: 'Enter email address',
          controller: _emailController,
          focusNode: _emailFocusNode,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          onSubmitted: (_) => _continueToPassword(),
        ),
        const SizedBox(height: 28),
        UcButton(
          label: 'Continue',
          onPressed: _continueToPassword,
          width: double.infinity,
          height: 52,
          borderRadius: 16,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Divider(color: colors.line, thickness: 1)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'or',
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
            ),
            Expanded(child: Divider(color: colors.line, thickness: 1)),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton(
            onPressed: () async {
              final started = await AuthController.instance.signInWithGoogle();
              if (!started && mounted) {
                _showError(
                  AuthController.instance.errorMessage ??
                      'Could not start Google Sign-In.',
                );
              }
            },
            style: OutlinedButton.styleFrom(
              backgroundColor: colors.surface,
              foregroundColor: colors.fg,
              side: BorderSide(color: colors.line, width: 1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  'assets/images/google_logo.png',
                  width: 20,
                  height: 20,
                ),
                const SizedBox(width: 10),
                const Text(
                  'Continue with Google',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        _buildFooter(),
      ],
    );
  }

  Widget _buildPasswordStep() {
    final colors = context.appColors;
    return Column(
      key: const ValueKey('password_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Sign In',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthTextField(
          label: 'Password',
          hintText: 'Enter password',
          controller: _passwordController,
          focusNode: _passwordFocusNode,
          autofocus: true,
          isPassword: true,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _handleSignIn(),
          validator: (value) {
            if (value == null || value.length < 6) {
              return 'Password must be at least 6 characters';
            }
            return null;
          },
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: GestureDetector(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => const ForgotPasswordScreen(),
                ),
              );
            },
            child: Text(
              'Forgot password?',
              style: TextStyle(
                color: colors.fgMuted,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        UcButton(
          label: 'Sign In',
          onPressed: _isSubmitting ? null : _handleSignIn,
          isLoading: _isSubmitting,
          width: double.infinity,
          height: 52,
          borderRadius: 16,
        ),
        const SizedBox(height: 28),
        _buildFooter(),
      ],
    );
  }

  void _openGuardianPortal() {
    if (!mounted) return;
    final app = context.findAncestorWidgetOfExactType<MaterialApp>();
    if (app?.routes?.containsKey('/guardian') ?? false) {
      Navigator.of(context).pushNamed('/guardian');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const GuardianPortalScreen()),
    );
  }

  Widget _buildFooter() {
    final colors = context.appColors;

    return Column(
      children: [
        Center(
          child: GestureDetector(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const RegisterScreen()),
              );
            },
            child: RichText(
              text: TextSpan(
                text: "Don't have an account? ",
                style: TextStyle(
                  color: colors.fgMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                children: [
                  TextSpan(
                    text: 'Create Account',
                    style: TextStyle(
                      color: colors.fg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        UcButton(
          label: 'Parent / Guardian Portal',
          onPressed: _openGuardianPortal,
          variant: UcButtonVariant.outline,
          icon: const Icon(Icons.family_restroom_outlined, size: 18),
          width: double.infinity,
          height: 44,
          borderRadius: 14,
        ),
      ],
    );
  }
}
