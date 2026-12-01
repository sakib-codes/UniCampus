import 'dart:ui';

import 'package:animations/animations.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/shell/adaptive_portal_shell.dart';
import '../guardian/screens/guardian_portal_screen.dart';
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

  bool _isPasswordStep = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFE5484D),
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
      MaterialPageRoute(builder: (_) => const AdaptivePortalShell()),
      (_) => false,
    );
  }

  void _continueToPassword() {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showError('Please enter a valid university email address');
      return;
    }
    setState(() => _isPasswordStep = true);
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
    setState(() => _isSubmitting = false);

    if (ok) {
      _navigateToPortal();
    } else {
      _showError(
        AuthController.instance.errorMessage ?? 'Unable to sign in. Try again.',
      );
    }
  }

  void _handleDemoRoleLogin(UserRole role) {
    if (SupabaseService.instance.isLiveMode) return;
    AuthController.instance.login(role);
    _navigateToPortal();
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
      body: SafeArea(
        child: Column(
          children: [
            // Custom Back Navigation
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: (_isPasswordStep || Navigator.canPop(context))
                    ? ClipOval(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: colors.surface.withValues(alpha: 0.7),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.line,
                                width: 1.0,
                              ),
                            ),
                            child: IconButton(
                              onPressed: _isPasswordStep
                                  ? () => setState(() => _isPasswordStep = false)
                                  : () => Navigator.of(context).pop(),
                              icon: const Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 20,
                              ),
                              color: colors.fg,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                            ),
                          ),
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
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: colors.fg,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 32),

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
                        duration: const Duration(milliseconds: 400),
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
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthTextField(
          label: 'Email Address',
          hintText: 'Enter email address',
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _continueToPassword,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF605BFF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              'Continue',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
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
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthTextField(
          label: 'Password',
          hintText: 'Enter password',
          controller: _passwordController,
          isPassword: true,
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
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _isSubmitting ? null : _handleSignIn,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF605BFF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Text(
                    'Sign In',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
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
    final isLive = SupabaseService.instance.isLiveMode;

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
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _openGuardianPortal,
            icon: const Icon(Icons.family_restroom_outlined, size: 18),
            label: const Text(
              'Parent / Guardian Portal',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.brand,
              side: BorderSide(color: colors.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        if (!isLive) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                flex: 1,
                child: Container(height: 1, color: colors.line),
              ),
              Flexible(
                flex: 12,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Text(
                    'Demo Quick Sign-In',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.fgSubtle,
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 1,
                child: Container(height: 1, color: colors.line),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: UserRole.values.map((role) {
              return ActionChip(
                label: Text(
                  role.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.brand,
                  ),
                ),
                backgroundColor: colors.brandSoft,
                side: BorderSide(color: colors.line),
                onPressed: () => _handleDemoRoleLogin(role),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
