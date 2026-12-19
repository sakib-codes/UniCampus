import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/theme.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_loading_indicator.dart';

/// Structured outcome returned to [StudentPaymentsScreen] when the in-app
/// Moneybag checkout completes or is dismissed.
class MoneybagCheckoutResult {
  final String status; // 'VALID' | 'CANCELLED' | 'FAILED'
  final String? transactionId;
  final String? amount;
  final String? invoiceNo;
  final String? reason;

  const MoneybagCheckoutResult({
    required this.status,
    this.transactionId,
    this.amount,
    this.invoiceNo,
    this.reason,
  });

  bool get isSuccess => status == 'VALID';
  bool get isCancelled => status == 'CANCELLED';

  static String normalizeStatus(String? raw) {
    final upper = (raw ?? 'FAILED').trim().toUpperCase();
    if (upper == 'VALID' || upper == 'CANCELLED' || upper == 'FAILED') {
      return upper;
    }
    return 'FAILED';
  }

  /// Parses a return URL (`unicampus://payments?...`, `intent://payments?...`,
  /// or web `/payments?status=...`) into a structured result, or `null` if not
  /// a checkout return URL.
  static MoneybagCheckoutResult? parseReturnUrl(
    String rawUrl, {
    String? fallbackInvoiceNo,
  }) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;

    Uri? parsed;
    if (trimmed.startsWith('unicampus://payments')) {
      parsed = Uri.tryParse(trimmed);
    } else if (trimmed.startsWith('intent://payments')) {
      final beforeHash = trimmed.split('#').first;
      parsed = Uri.tryParse(
        beforeHash.replaceFirst('intent://', 'unicampus://'),
      );
    } else {
      final candidate = Uri.tryParse(trimmed);
      if (candidate != null &&
          candidate.path == '/payments' &&
          candidate.queryParameters.containsKey('status')) {
        parsed = candidate;
      }
    }
    if (parsed == null) return null;

    return MoneybagCheckoutResult(
      status: normalizeStatus(parsed.queryParameters['status']),
      transactionId: parsed.queryParameters['tran_id'] ??
          parsed.queryParameters['transaction_id'],
      amount: parsed.queryParameters['amount'],
      invoiceNo: parsed.queryParameters['invoice_no'] ?? fallbackInvoiceNo,
      reason: parsed.queryParameters['reason'],
    );
  }

  /// Parses a JSON payload posted via the `UniCampusCheckout` JS channel.
  static MoneybagCheckoutResult? parseJsPayload(
    String rawJson, {
    String? fallbackInvoiceNo,
  }) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      return MoneybagCheckoutResult(
        status: normalizeStatus(decoded['status']?.toString()),
        transactionId: decoded['tran_id']?.toString() ??
            decoded['transaction_id']?.toString(),
        amount: decoded['amount']?.toString(),
        invoiceNo: decoded['invoice_no']?.toString() ?? fallbackInvoiceNo,
        reason: decoded['reason']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Dedicated in-app WebView checkout screen for Moneybag hosted payments.
///
/// Keeps the entire payment journey inside UniCampus (zero external Chrome
/// switch) and automatically pops back to the Payments screen the instant the
/// server callback confirms `VALID`, `CANCELLED`, or `FAILED`.
class MoneybagCheckoutScreen extends StatefulWidget {
  final String checkoutUrl;
  final String invoiceNo;
  final String amountLabel;

  const MoneybagCheckoutScreen({
    super.key,
    required this.checkoutUrl,
    required this.invoiceNo,
    required this.amountLabel,
  });

  @override
  State<MoneybagCheckoutScreen> createState() => _MoneybagCheckoutScreenState();
}

class _MoneybagCheckoutScreenState extends State<MoneybagCheckoutScreen> {
  late final WebViewController _controller;
  double _progress = 0.0;
  bool _initialLoaded = false;
  bool _verifyingCallback = false;
  bool _completed = false;
  String _currentHost = 'payment.moneybag.com.bd';
  String? _loadError;

  bool _isCallbackUrl(String url) =>
      url.contains('/api/payments/moneybag/callback');

  @override
  void initState() {
    super.initState();
    final initialUri = Uri.tryParse(widget.checkoutUrl);
    if (initialUri != null && initialUri.host.isNotEmpty) {
      _currentHost = initialUri.host;
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'UniCampusCheckout',
        onMessageReceived: _handleJsChannelMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() {
              _progress = (progress / 100.0).clamp(0.0, 1.0);
              if (progress >= 80) _initialLoaded = true;
            });
          },
          onPageStarted: (url) {
            if (_tryHandleReturnUrl(url)) return;
            if (_isCallbackUrl(url) && !_verifyingCallback && mounted) {
              setState(() {
                _verifyingCallback = true;
                _loadError = null;
              });
              return;
            }
            final uri = Uri.tryParse(url);
            if (mounted) {
              setState(() {
                _loadError = null;
                if (uri != null && uri.host.isNotEmpty) {
                  _currentHost = uri.host;
                }
              });
            }
          },
          onPageFinished: (url) {
            if (_tryHandleReturnUrl(url)) return;
            if (mounted) {
              setState(() {
                _initialLoaded = true;
                _progress = 1.0;
              });
            }
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null) _tryHandleReturnUrl(url);
          },
          onWebResourceError: (error) {
            // Ignore errors from intercepted custom-scheme redirects or subframes.
            if (error.isForMainFrame != true || _completed) return;
            final failingUrl = error.url ?? '';
            if (_tryHandleReturnUrl(failingUrl)) return;
            if (mounted) {
              setState(() {
                _initialLoaded = true;
                _verifyingCallback = false;
                _loadError = error.description.isNotEmpty
                    ? error.description
                    : 'Unable to load Moneybag checkout. Check your connection and retry.';
              });
            }
          },
          onNavigationRequest: (request) {
            if (_tryHandleReturnUrl(request.url)) {
              return NavigationDecision.prevent;
            }
            if (_isCallbackUrl(request.url) &&
                !_verifyingCallback &&
                mounted) {
              setState(() {
                _verifyingCallback = true;
                _loadError = null;
              });
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.checkoutUrl));
  }

  void _completeWithResult(MoneybagCheckoutResult result) {
    if (_completed) return;
    _completed = true;
    if (mounted) {
      Navigator.of(context).pop(result);
    }
  }

  void _handleJsChannelMessage(JavaScriptMessage message) {
    if (_completed) return;
    final result = MoneybagCheckoutResult.parseJsPayload(
      message.message,
      fallbackInvoiceNo: widget.invoiceNo,
    );
    if (result != null) {
      _completeWithResult(result);
    }
  }

  /// Parses `unicampus://payments?...`, `intent://payments?...#Intent;...`,
  /// or web `/payments?status=...` callback URLs and pops with the result.
  bool _tryHandleReturnUrl(String rawUrl) {
    if (_completed || rawUrl.isEmpty) return false;
    final result = MoneybagCheckoutResult.parseReturnUrl(
      rawUrl,
      fallbackInvoiceNo: widget.invoiceNo,
    );
    if (result == null) return false;
    _completeWithResult(result);
    return true;
  }

  Future<void> _confirmCancel() async {
    if (_completed) return;
    final colors = context.appColors;
    final shouldClose = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(color: colors.line),
        ),
        title: Text(
          'Leave Checkout?',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
        content: Text(
          'If you have not completed payment yet, leaving now will cancel this checkout session.',
          style: TextStyle(fontSize: 14, color: colors.fgMuted, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Continue Paying',
              style: TextStyle(
                color: colors.brand,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: colors.danger,
              backgroundColor: colors.dangerSoft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
            ),
            child: const Text(
              'Leave',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (shouldClose == true && mounted && !_completed) {
      _completed = true;
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleBackPress() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return;
    }
    await _confirmCancel();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBackPress();
      },
      child: Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          leadingWidth: 52,
          leading: IconButton(
            tooltip: 'Close Checkout',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(Icons.close_rounded, size: 22, color: colors.fg),
            onPressed: _confirmCancel,
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline_rounded,
                      size: 14, color: colors.success),
                  const SizedBox(width: 5),
                  Text(
                    'Moneybag Checkout',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
              Text(
                '${widget.amountLabel} · $_currentHost',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: colors.fgMuted,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Reload',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: Icon(Icons.refresh_rounded, size: 20, color: colors.fgMuted),
              onPressed: () {
                setState(() => _loadError = null);
                _controller.reload();
              },
            ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2.5),
            child: _progress < 1.0
                ? LinearProgressIndicator(
                    value: _progress > 0.05 ? _progress : null,
                    minHeight: 2.5,
                    backgroundColor: colors.line,
                    valueColor: AlwaysStoppedAnimation<Color>(colors.brand),
                  )
                : Container(height: 1, color: colors.line),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Stack(
            children: [
              if (_loadError == null)
                WebViewWidget(controller: _controller)
              else
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxWidth: 380),
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                        border: Border.all(color: colors.line),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: colors.dangerSoft,
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            child: Icon(
                              Icons.wifi_off_rounded,
                              color: colors.danger,
                              size: 24,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            'Connection Interrupted',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.fgMuted,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          UcButton(
                            label: 'Retry Checkout',
                            width: double.infinity,
                            height: 44,
                            onPressed: () {
                              setState(() {
                                _loadError = null;
                                _progress = 0.1;
                              });
                              _controller.reload();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!_initialLoaded && _loadError == null)
                Container(
                  color: colors.canvas,
                  child: const Center(
                    child: UcLoadingIndicator(),
                  ),
                ),
              if (_verifyingCallback && _loadError == null)
                Container(
                  color: colors.canvas,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxWidth: 320),
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                          border: Border.all(color: colors.line),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const UcLoadingIndicator(),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              'Verifying Payment',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Confirming with Moneybag and updating your tuition ledger…',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.fgMuted,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
