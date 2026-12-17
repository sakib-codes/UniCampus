import 'package:material_ui/material_ui.dart';
import 'package:lottie/lottie.dart';

class NoticesIllustration extends StatelessWidget {
  const NoticesIllustration({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final lottie = Lottie.asset(
      'assets/lottie/rocket.lottie',
      fit: BoxFit.contain,
      animate: animate,
    );
    return SizedBox(
      width: 280,
      height: 240,
      child: isDark
          ? lottie
          : ColorFiltered(
              colorFilter: const ColorFilter.mode(
                Color(0xFFF5F5FA),
                BlendMode.multiply,
              ),
              child: lottie,
            ),
    );
  }
}

/// 2. Routine Illustration: Tilted Glass Cards with Amber Accent Dot
class RoutineIllustration extends StatelessWidget {
  const RoutineIllustration({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final lottie = Lottie.asset(
      'assets/lottie/routine.lottie',
      fit: BoxFit.contain,
      animate: animate,
    );
    return SizedBox(
      width: 280,
      height: 240,
      child: isDark
          ? lottie
          : ColorFiltered(
              colorFilter: const ColorFilter.mode(
                Color(0xFFF5F5FA),
                BlendMode.multiply,
              ),
              child: lottie,
            ),
    );
  }
}

/// 3. Directory Illustration: Intersecting Concentric Rings & Purple Sphere
class DirectoryIllustration extends StatelessWidget {
  const DirectoryIllustration({super.key});

  @override
  Widget build(BuildContext context) {
    final animate = !MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: 280,
      height: 240,
      child: Lottie.asset(
        'assets/lottie/teacher.json',
        fit: BoxFit.contain,
        animate: animate,
        imageProviderFactory: (lottieImage) {
          return AssetImage('assets/lottie/images/${lottieImage.fileName}');
        },
      ),
    );
  }
}
