import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/i18n.dart';

/// Optional test hook to intercept external URL launch calls in widget/unit tests.
@visibleForTesting
Future<bool> Function(Uri uri)? testExternalUrlLauncher;

/// Opens [rawUrl] in an external browser when it is a valid HTTP/HTTPS URL,
/// falling back gracefully to copying the text to the clipboard if launching fails
/// (including headless test environments without platform plugins).
Future<bool> openExternalUrlOrCopy(
  BuildContext context, {
  required String rawUrl,
  String? label,
}) async {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              AppLocale.pick(
                'No ${label ?? 'link'} available.',
                'কোনো ${label ?? 'লিঙ্ক'} পাওয়া যায়নি।',
              ),
            ),
          ),
        );
    }
    return false;
  }

  final uri = Uri.tryParse(trimmed);
  final isHttp = uri != null &&
      (uri.scheme.toLowerCase() == 'http' ||
          uri.scheme.toLowerCase() == 'https') &&
      uri.host.isNotEmpty;

  var launched = false;
  if (isHttp) {
    try {
      if (testExternalUrlLauncher != null) {
        launched = await testExternalUrlLauncher!(uri);
      } else {
        launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (_) {
      launched = false;
    }
  }

  if (launched) return true;

  await Clipboard.setData(ClipboardData(text: trimmed));
  if (context.mounted) {
    final targetLabel = label ?? 'Link';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AppLocale.pick(
              '$targetLabel copied to clipboard.',
              '$targetLabel ক্লিপবোর্ডে কপি করা হয়েছে।',
            ),
          ),
        ),
      );
  }
  return false;
}
