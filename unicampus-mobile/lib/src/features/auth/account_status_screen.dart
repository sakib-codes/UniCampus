import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/common/uc_button.dart';
import '../../widgets/shell/adaptive_portal_shell.dart';
import 'controllers/auth_controller.dart';
import 'login_screen.dart';
import 'register_screen.dart';

class AccountStatusScreen extends StatefulWidget {
  final AuthGateState initialState;

  const AccountStatusScreen({
    super.key,
    required this.initialState,
  });

  @override
  State<AccountStatusScreen> createState() => _AccountStatusScreenState();
}

class _AccountStatusScreenState extends State<AccountStatusScreen> {
  late AuthGateState _state;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState;
  }

  Future<void> _refreshStatus() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    final next = await AuthController.instance.evaluateCurrentSession();
    if (!mounted) return;
    setState(() {
      _isRefreshing = false;
      _state = next;
    });

    if (next == AuthGateState.authenticated) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AdaptivePortalShell()),
        (_) => false,
      );
    } else if (next == AuthGateState.unauthenticated) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Please sign in to check your updated approval status.',
            ),
          ),
        );
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    } else if (next == AuthGateState.pendingApproval) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Still pending administrator approval.'),
          ),
        );
    }
  }

  Future<void> _signOutToLogin() async {
    await AuthController.instance.resetAndSignOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Future<void> _tryAnotherGoogle() async {
    await AuthController.instance.resetAndSignOut();
    if (!mounted) return;
    await AuthController.instance.signInWithGoogle();
  }

  void _openRegister({required bool isOAuth}) {
    final auth = AuthController.instance;
    final profile = auth.pendingOrRejectedProfile;
    final email = profile?.email ?? auth.oauthUnregisteredEmail ?? '';
    final name = profile?.name ?? auth.oauthUnregisteredName ?? '';

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RegisterScreen(
          initialEmail: email.isNotEmpty ? email : null,
          initialName: name.isNotEmpty ? name : null,
          isOAuthRegistration: isOAuth,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final auth = AuthController.instance;
    final profile = auth.pendingOrRejectedProfile;
    final email = profile?.email ?? auth.oauthUnregisteredEmail ?? '';

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.line, width: 1.0),
                  boxShadow: AppShadows.subtle(context),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BrandLogo(size: 48, withOuterContainer: true),
                    const SizedBox(height: 20),
                    if (_state == AuthGateState.notFound)
                      ..._buildNotFound(colors, email)
                    else if (_state == AuthGateState.rejected)
                      ..._buildRejected(colors, profile?.rejectionReason)
                    else
                      ..._buildPending(colors, profile?.name, profile?.campusId, email),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildNotFound(AppColors colors, String email) {
    return [
      Text(
        'No account found',
        style: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w600,
          color: colors.fg,
          letterSpacing: -0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        email.isNotEmpty
            ? 'We couldn\'t find a UniCampus account for $email.'
            : 'We couldn\'t find a UniCampus account for this Google email.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: colors.fgMuted, height: 1.5),
      ),
      const SizedBox(height: 24),
      UcButton(
        label: 'Continue to Registration',
        width: double.infinity,
        height: 48,
        borderRadius: 14,
        onPressed: () => _openRegister(isOAuth: true),
      ),
      const SizedBox(height: 10),
      UcButton(
        label: 'Try another Google account',
        variant: UcButtonVariant.outline,
        width: double.infinity,
        height: 48,
        borderRadius: 14,
        onPressed: _tryAnotherGoogle,
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _signOutToLogin,
        child: Text(
          'Back to Sign In',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.fgMuted,
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildPending(
    AppColors colors,
    String? name,
    String? academicId,
    String email,
  ) {
    return [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: colors.warningSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.warning.withValues(alpha: 0.3)),
        ),
        child: Text(
          'Pending Verification',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.warning,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Waiting for approval',
        style: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w600,
          color: colors.fg,
          letterSpacing: -0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Your application is under review by an administrator. You\'ll get full access once approved.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: colors.fgMuted, height: 1.5),
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.line),
        ),
        child: Column(
          children: [
            if (name != null && name.isNotEmpty)
              _metaRow(colors, 'Applicant', name),
            if (academicId != null && academicId.isNotEmpty) ...[
              const SizedBox(height: 8),
              _metaRow(colors, 'Academic ID', academicId),
            ],
            if (email.isNotEmpty) ...[
              const SizedBox(height: 8),
              _metaRow(colors, 'Email', email),
            ],
          ],
        ),
      ),
      const SizedBox(height: 20),
      UcButton(
        label: 'Refresh Status',
        width: double.infinity,
        height: 48,
        borderRadius: 14,
        isLoading: _isRefreshing,
        onPressed: _isRefreshing ? null : _refreshStatus,
      ),
      const SizedBox(height: 10),
      UcButton(
        label: 'Sign Out',
        variant: UcButtonVariant.outline,
        width: double.infinity,
        height: 48,
        borderRadius: 14,
        onPressed: _signOutToLogin,
      ),
    ];
  }

  List<Widget> _buildRejected(AppColors colors, String? reason) {
    return [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: colors.dangerSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.danger.withValues(alpha: 0.3)),
        ),
        child: Text(
          'Action Required',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.danger,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Application declined',
        style: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w600,
          color: colors.fg,
          letterSpacing: -0.3,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'An administrator reviewed your application and requested corrections.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: colors.fgMuted, height: 1.5),
      ),
      const SizedBox(height: 16),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.dangerSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.danger.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ADMIN NOTE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: colors.danger,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              reason?.trim().isNotEmpty == true
                  ? reason!
                  : 'Please review your submitted details and documents.',
              style: TextStyle(fontSize: 13, color: colors.fg, height: 1.45),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      UcButton(
        label: 'Fix & Re-apply',
        width: double.infinity,
        height: 48,
        borderRadius: 14,
        onPressed: () => _openRegister(isOAuth: false),
      ),
      const SizedBox(height: 10),
      UcButton(
        label: 'Sign Out',
        variant: UcButtonVariant.outline,
        width: double.infinity,
        height: 48,
        borderRadius: 14,
        onPressed: _signOutToLogin,
      ),
    ];
  }

  Widget _metaRow(AppColors colors, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: colors.fgMuted)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.fg,
            ),
          ),
        ),
      ],
    );
  }
}
