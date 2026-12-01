import 'package:material_ui/material_ui.dart';
import '../../../core/theme.dart';
import '../../../widgets/brand_logo.dart';

class AuthHeader extends StatelessWidget {
  final bool showHelp;
  final VoidCallback? onHelpPressed;
  final bool showBack;
  final VoidCallback? onBackPressed;

  const AuthHeader({
    super.key,
    this.showHelp = false,
    this.onHelpPressed,
    this.showBack = false,
    this.onBackPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                if (showBack) ...[
                  IconButton(
                    onPressed:
                        onBackPressed ?? () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                    color: colors.fg,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 12),
                ],
                const BrandLogo(size: 38),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'UniCampus',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: colors.fg,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (showHelp) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onHelpPressed ??
                  () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text(
                            'Contact IT desk: support@unicampus.edu'),
                        behavior: SnackBarBehavior.floating,
                        backgroundColor: colors.brand,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    );
                  },
              child: Text(
                'Need Help?',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.brand,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
