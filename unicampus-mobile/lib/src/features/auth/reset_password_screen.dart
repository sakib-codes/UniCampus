import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'controllers/auth_controller.dart';
import 'widgets/auth_header.dart';
import 'widgets/auth_text_field.dart';

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _showSuccessAlert = false;
  bool _isSubmitting = false;
  int _strengthTier = 0; // 0: empty, 1: Weak, 2: Medium, 3: Strong
  Timer? _redirectTimer;

  @override
  void initState() {
    super.initState();
    _newPasswordController.addListener(_evaluateStrength);
  }

  @override
  void dispose() {
    _redirectTimer?.cancel();
    _newPasswordController.removeListener(_evaluateStrength);
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _evaluateStrength() {
    final value = _newPasswordController.text;
    int tier = 0;
    if (value.isNotEmpty) {
      int score = 0;
      if (value.length >= 6) score++;
      if (value.length >= 10) score++;
      if (RegExp(r'[A-Z]').hasMatch(value) &&
          RegExp(r'[a-z]').hasMatch(value)) {
        score++;
      }
      if (RegExp(r'[0-9]').hasMatch(value)) score++;
      if (RegExp(r'[^A-Za-z0-9]').hasMatch(value)) score++;

      if (value.length < 6 || score <= 1) {
        tier = 1;
      } else if (score <= 3) {
        tier = 2;
      } else {
        tier = 3;
      }
    }
    if (tier != _strengthTier) {
      setState(() => _strengthTier = tier);
    }
  }

  String get _strengthLabel {
    switch (_strengthTier) {
      case 1:
        return 'Weak';
      case 2:
        return 'Medium';
      case 3:
        return 'Strong';
      default:
        return 'Enter password';
    }
  }

  Color get _strengthColor {
    switch (_strengthTier) {
      case 1:
        return const Color(0xFFE5484D);
      case 2:
        return const Color(0xFFB45309);
      case 3:
        return const Color(0xFF10B981);
      default:
        return const Color(0xFF94A3B8);
    }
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

  Future<void> _handleReset() async {
    if (_isSubmitting) return;
    final newPassword = _newPasswordController.text;
    final confirm = _confirmPasswordController.text;

    if (newPassword.length < 6) {
      _showError('Password must be at least 6 characters long');
      return;
    }
    if (newPassword != confirm) {
      _showError('Passwords do not match');
      return;
    }

    setState(() => _isSubmitting = true);
    final ok = await AuthController.instance.updatePassword(newPassword);
    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (!ok) {
      _showError(
        AuthController.instance.errorMessage ??
            'Failed to update password. Please try again.',
      );
      return;
    }

    setState(() {
      _showSuccessAlert = true;
    });

    _redirectTimer?.cancel();
    _redirectTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );

    final Color inactiveBarColor = colors.line;
    final Color bar1Color = _strengthTier >= 1
        ? (_strengthTier == 1 ? colors.danger : colors.brand)
        : inactiveBarColor;
    final Color bar2Color = _strengthTier >= 2
        ? (_strengthTier == 2 ? colors.warning : colors.brand)
        : inactiveBarColor;
    final Color bar3Color =
        _strengthTier >= 3 ? colors.success : inactiveBarColor;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar
            const AuthHeader(showHelp: false, showBack: true),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 16),

                    // Titles
                    Text(
                      'Reset Password',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: colors.fg,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Must be different from previously used passwords.',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: colors.fgMuted,
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Main Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colors.line, width: 1.0),
                        boxShadow: AppShadows.subtle(context),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // New Password
                          AuthTextField(
                            label: 'New Password',
                            hintText: '••••••••',
                            controller: _newPasswordController,
                            isPassword: true,
                          ),
                          const SizedBox(height: 18),

                          // Confirm New Password
                          AuthTextField(
                            label: 'Confirm New Password',
                            hintText: '••••••••',
                            controller: _confirmPasswordController,
                            isPassword: true,
                          ),
                          const SizedBox(height: 16),

                          // Password Strength
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Flexible(
                                child: Text(
                                  'Password Strength',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _strengthLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: _strengthColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          // 3-Segmented Strength Indicator
                          Row(
                            children: [
                              Expanded(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  height: 3.5,
                                  decoration: BoxDecoration(
                                    color: bar1Color,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  height: 3.5,
                                  decoration: BoxDecoration(
                                    color: bar2Color,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  height: 3.5,
                                  decoration: BoxDecoration(
                                    color: bar3Color,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 26),

                          // Reset Password Button
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              onPressed: _isSubmitting ? null : _handleReset,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF605BFF),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              child: _isSubmitting
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    )
                                  : const Text(
                                      'Reset Password',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Success Alert Toast
                    if (_showSuccessAlert)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2F4EE),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.3),
                            width: 1,
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                '✓  Password reset successfully!',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Color(0xFF0F766E),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
