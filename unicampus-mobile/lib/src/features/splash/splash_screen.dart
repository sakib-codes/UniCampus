import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/brand_logo.dart';
import '../../widgets/shell/adaptive_portal_shell.dart';
import '../auth/controllers/auth_controller.dart';
import '../onboarding/onboarding_screen.dart';

class SplashScreen extends StatefulWidget {
  final bool initialDark;
  final bool autoNavigate;

  const SplashScreen({
    super.key,
    this.initialDark = false,
    this.autoNavigate = false,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late bool isDark;
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    isDark = widget.initialDark;

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    _scaleAnimation = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );

    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );

    _controller.forward();

    if (widget.autoNavigate) {
      _navTimer = Timer(const Duration(milliseconds: 2400), _handleAutoRoute);
    }
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _handleAutoRoute() {
    if (!mounted) return;
    final isAuthenticated = AuthController.instance.isAuthenticated;
    final targetRoute = isAuthenticated ? '/portal' : '/onboarding';
    final app = context.findAncestorWidgetOfExactType<MaterialApp>();
    final hasNamedRoute = app?.routes?.containsKey(targetRoute) ?? false;

    if (hasNamedRoute) {
      Navigator.of(context).pushReplacementNamed(targetRoute);
      return;
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, anim1, anim2) => isAuthenticated
            ? const AdaptivePortalShell()
            : const OnboardingScreen(),
        transitionsBuilder: (context, anim1, anim2, child) {
          return FadeTransition(opacity: anim1, child: child);
        },
      ),
    );
  }

  void _navigateToOnboarding() {
    _navTimer?.cancel();
    final app = context.findAncestorWidgetOfExactType<MaterialApp>();
    if (app?.routes?.containsKey('/onboarding') ?? false) {
      Navigator.of(context).pushNamed('/onboarding');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const OnboardingScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );

    final Color bgColor =
        isDark ? const Color(0xFF0B0B10) : const Color(0xFFF5F5FA);
    final Color titleColor =
        isDark ? const Color(0xFFEDEDF3) : const Color(0xFF14141B);
    final Color subtitleColor = isDark
        ? const Color(0xFF9C9CAE)
        : const Color(0xFF6B6E80);

    return Scaffold(
      backgroundColor: bgColor,
      body: Stack(
        children: [
          // Background subtle ambient radial gradient
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment.center,
                  radius: 0.8,
                  colors: [
                    isDark
                        ? const Color(0xFF605BFF).withValues(alpha: 0.08)
                        : const Color(0xFF605BFF).withValues(alpha: 0.04),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Main Center Brand Content
          Center(
            child: GestureDetector(
              onTap: _navigateToOnboarding,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  return Opacity(
                    opacity: _opacityAnimation.value,
                    child: Transform.scale(
                      scale: _scaleAnimation.value,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          BrandLogo(
                            size: 100,
                            isDark: isDark,
                            withOuterContainer: true,
                          ),
                          const SizedBox(height: 28),
                          Text(
                            'UniCampus',
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: titleColor,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'CAMPUS PORTAL',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 2.2,
                              color: subtitleColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
