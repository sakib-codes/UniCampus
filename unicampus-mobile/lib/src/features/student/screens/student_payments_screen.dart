import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../../widgets/common/uc_sub_app_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';
import 'moneybag_checkout_screen.dart';

class StudentPaymentsScreen extends StatefulWidget {
  final UserProfile? userOverride;

  const StudentPaymentsScreen({super.key, this.userOverride});

  @override
  State<StudentPaymentsScreen> createState() => _StudentPaymentsScreenState();
}

class _StudentPaymentsScreenState extends State<StudentPaymentsScreen>
    with WidgetsBindingObserver {
  int _tabIndex = 0; // 0: Invoices & Dues, 1: Payment History, 2: Gateway Guide
  bool _loading = false;
  bool _awaitingExternalCheckout = false;
  String? _error;
  String? _bannerStatus; // 'success' | 'warning' | 'failed'
  String? _bannerTitle;
  String? _bannerMessage;
  String? _bannerRef;
  StudentInvoiceItem? _bannerInvoice;

  List<StudentInvoiceItem> _rawInvoices = const [];
  List<StudentPaymentRecord> _payments = const [];
  List<StudentInvoiceItem> _reconciledInvoices = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _paymentsSub;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingExternalCheckout) {
      _awaitingExternalCheckout = false;
      unawaited(closeInAppWebView().catchError((_) {}));
      _loadData();
    }
  }

  @override
  void didUpdateWidget(covariant StudentPaymentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride) {
      _loadData();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _paymentsSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      setState(() {
        _rawInvoices = List<StudentInvoiceItem>.from(MockData.studentInvoices);
        _payments = List<StudentPaymentRecord>.from(MockData.studentPayments);
        _reconciledInvoices = StudentPaymentRecord.reconcileInvoices(
          _rawInvoices,
          _payments,
          fallbackSemester: _user.semesterName ?? 'Current Semester',
        );
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final uid = supabase.currentUser?.id ?? _user.id;
      final results = await Future.wait([
        supabase.fetchStudentInvoices(studentProfileId: uid),
        supabase.fetchPayments(userId: uid),
      ]);
      if (!mounted) return;

      final invRows = results[0].map(StudentInvoiceItem.fromSupabase).toList();
      final payRows = results[1]
          .where((r) =>
              r['type'] == null ||
              r['type'] == 'student_fee' ||
              r['type'] == 'late_fine')
          .map(StudentPaymentRecord.fromSupabase)
          .toList();

      final reconciled = StudentPaymentRecord.reconcileInvoices(
        invRows,
        payRows,
        fallbackSemester: _user.semesterName ?? 'Current Semester',
      );
      setState(() {
        _rawInvoices = invRows;
        _payments = payRows;
        _reconciledInvoices = reconciled;
        if (_bannerStatus == 'warning' && _bannerInvoice != null) {
          final updated = reconciled
              .where((i) => i.invoiceNo == _bannerInvoice!.invoiceNo)
              .firstOrNull;
          if (updated != null && updated.isPaid) {
            _bannerStatus = 'success';
            _bannerTitle = 'Payment Verified';
            _bannerMessage =
                'Your Moneybag payment for ${updated.invoiceNo} has been verified and settled.';
            _bannerInvoice = updated;
          }
        }
      });

      await _paymentsSub?.cancel();
      _paymentsSub = supabase.streamPayments().listen((rows) {
        if (!mounted) return;
        final filtered = rows
            .where((r) =>
                (r['user_id']?.toString() ?? '') == uid &&
                (r['type'] == null ||
                    r['type'] == 'student_fee' ||
                    r['type'] == 'late_fine'))
            .map(StudentPaymentRecord.fromSupabase)
            .toList();
        setState(() {
          _payments = filtered;
          _reconciledInvoices = StudentPaymentRecord.reconcileInvoices(
            _rawInvoices,
            _payments,
            fallbackSemester: _user.semesterName ?? 'Current Semester',
          );
          if (_bannerStatus == 'warning' && _bannerInvoice != null) {
            final updated = _reconciledInvoices.where(
              (inv) => inv.id == _bannerInvoice!.id,
            );
            if (updated.isNotEmpty &&
                updated.first.paidAmount > _bannerInvoice!.paidAmount) {
              _bannerStatus = 'success';
              _bannerTitle = 'Payment Verified & Settled';
              _bannerMessage =
                  'Moneybag confirmed your payment server-side and updated your UniCampus ledger.';
              _bannerRef = updated.first.transactionId ?? _bannerRef;
              _bannerInvoice = updated.first;
            }
          }
        });
      }, onError: (_) {});
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load tuition invoices: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  double get _totalBilled =>
      _reconciledInvoices.fold<double>(0.0, (s, i) => s + i.totalAmount);

  double get _totalPaid =>
      _reconciledInvoices.fold<double>(0.0, (s, i) => s + i.paidAmount);

  double get _totalDue =>
      _reconciledInvoices.fold<double>(0.0, (s, i) => s + i.dueAmount);

  Widget _sheetMetaRow(
    AppColors colors,
    String label,
    String value, {
    bool mono = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 13, color: colors.fgMuted),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.fg,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatBdt(double amount) {
    final rounded = amount.round();
    final str = rounded.toString();
    final buf = StringBuffer();
    for (var i = 0; i < str.length; i++) {
      final posFromEnd = str.length - i;
      if (i > 0 && posFromEnd % 3 == 0) buf.write(',');
      buf.write(str[i]);
    }
    return 'BDT $buf';
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied: $value')),
    );
  }

  void _openPaySheet(StudentInvoiceItem invoice) {
    final supabase = SupabaseService.instance;
    final isLive = supabase.isLiveMode;
    String selectedMethod = 'Moneybag';
    bool settling = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = ctx.appColors;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: AppRadius.roundedSheet,
              ),
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: AppSpacing.lg,
                    right: AppSpacing.lg,
                    top: AppSpacing.md,
                    bottom: MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.lg,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: colors.line,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                isLive ? 'Confirm Payment' : 'Demo Checkout',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              style: IconButton.styleFrom(
                                backgroundColor: colors.surface2,
                                foregroundColor: colors.fgMuted,
                                shape: RoundedRectangleBorder(
                                  borderRadius: AppRadius.roundedMd,
                                ),
                              ),
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => Navigator.of(ctx).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Center(
                          child: Column(
                            children: [
                              Text(
                                'Total Due',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: colors.fgMuted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatBdt(invoice.dueAmount),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.metric(
                                  ctx,
                                  fontSize: 30,
                                  color: colors.fg,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface2,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: colors.line),
                          ),
                          child: Column(
                            children: [
                              _sheetMetaRow(colors, 'Student', _user.name),
                              Divider(height: 1, thickness: 1, color: colors.line),
                              _sheetMetaRow(colors, 'Term', invoice.termLabel),
                              Divider(height: 1, thickness: 1, color: colors.line),
                              _sheetMetaRow(
                                colors,
                                'Invoice',
                                invoice.invoiceNo,
                                mono: true,
                              ),
                              Divider(height: 1, thickness: 1, color: colors.line),
                              _sheetMetaRow(colors, 'Due Date', invoice.dueDate),
                              if (isLive) ...[
                                Divider(
                                    height: 1, thickness: 1, color: colors.line),
                                _sheetMetaRow(
                                  colors,
                                  'Method',
                                  'Moneybag · Cards, bKash, Nagad',
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        if (isLive) ...[
                          if (supabase.hasApiBaseUrl) ...[
                            UcButton(
                              label: 'Pay ${_formatBdt(invoice.dueAmount)}',
                              width: double.infinity,
                              isLoading: settling,
                              icon: const Icon(
                                Icons.lock_outline_rounded,
                                size: 17,
                              ),
                              onPressed: () async {
                                if (settling) return;
                                setSheetState(() => settling = true);
                                try {
                                  final uuidRe = RegExp(
                                    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
                                    caseSensitive: false,
                                  );
                                  final res = await supabase.initMoneybagCheckout(
                                    amount: invoice.dueAmount,
                                    invoiceNo: invoice.invoiceNo,
                                    invoiceUuid: uuidRe.hasMatch(invoice.id)
                                        ? invoice.id
                                        : null,
                                    studentProfileId: _user.id,
                                    studentId: _user.studentId ?? _user.campusId,
                                    studentName: _user.name,
                                    studentEmail: _user.email,
                                    departmentName: _user.department,
                                    semesterName: invoice.semesterName,
                                  );
                                  final redirectUrl =
                                      (res['redirectUrl'] ?? res['checkoutUrl'] ?? '')
                                          .toString()
                                          .trim();
                                  if (redirectUrl.isEmpty) {
                                    throw StateError(
                                      'Moneybag checkout URL was not returned.',
                                    );
                                  }
                                  final canUseInAppWebView = !kIsWeb &&
                                      (Platform.isAndroid || Platform.isIOS);
                                  if (canUseInAppWebView) {
                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    if (!mounted) return;
                                    final outcome = await Navigator.of(context)
                                        .push<MoneybagCheckoutResult>(
                                      MaterialPageRoute(
                                        fullscreenDialog: true,
                                        builder: (_) => MoneybagCheckoutScreen(
                                          checkoutUrl: redirectUrl,
                                          invoiceNo: invoice.invoiceNo,
                                          amountLabel:
                                              _formatBdt(invoice.dueAmount),
                                        ),
                                      ),
                                    );
                                    if (!mounted) return;
                                    if (outcome != null) {
                                      if (outcome.isSuccess) {
                                        AppHaptics.success();
                                        setState(() {
                                          _bannerStatus = 'success';
                                          _bannerTitle = 'Payment Verified';
                                          _bannerMessage =
                                              'Your Moneybag payment for ${invoice.invoiceNo} has been verified and settled.';
                                          _bannerRef = outcome.transactionId ??
                                              invoice.invoiceNo;
                                          _bannerInvoice = invoice;
                                        });
                                      } else if (outcome.isCancelled) {
                                        setState(() {
                                          _bannerStatus = 'warning';
                                          _bannerTitle = 'Payment Cancelled';
                                          _bannerMessage =
                                              'You cancelled the Moneybag checkout for ${invoice.invoiceNo}. No funds were deducted.';
                                          _bannerRef = invoice.invoiceNo;
                                          _bannerInvoice = invoice;
                                        });
                                      } else {
                                        final failureCopy = switch (
                                            outcome.reason) {
                                          'missing_transaction_id' =>
                                            'Moneybag returned without a transaction reference. Check your payment history before retrying.',
                                          'gateway_unconfigured' =>
                                            'Moneybag verification is temporarily unavailable on the server. Please try again shortly or contact accounts.',
                                          'verification_failed' =>
                                            'Moneybag could not confirm this transaction yet. If money was deducted, wait a minute and refresh your invoices.',
                                          'order_mismatch' =>
                                            'The payment reference did not match this invoice. Contact accounts with your transaction ID.',
                                          'callback_error' =>
                                            'We could not reach the payment verifier. Refresh your invoices to check if the payment went through.',
                                          _ =>
                                            'Moneybag could not complete this payment. No duplicate charge will occur — please refresh or try again.',
                                        };
                                        setState(() {
                                          _bannerStatus = 'failed';
                                          _bannerTitle = 'Payment Failed';
                                          _bannerMessage = failureCopy;
                                          _bannerRef = outcome.transactionId ??
                                              invoice.invoiceNo;
                                          _bannerInvoice = invoice;
                                        });
                                      }
                                    }
                                    await _loadData();
                                    if (mounted &&
                                        _bannerStatus != 'success') {
                                      final updated = _reconciledInvoices
                                          .where(
                                            (i) =>
                                                i.invoiceNo ==
                                                invoice.invoiceNo,
                                          )
                                          .firstOrNull;
                                      if (updated != null &&
                                          (updated.isPaid ||
                                              updated.paidAmount >
                                                  invoice.paidAmount)) {
                                        AppHaptics.success();
                                        setState(() {
                                          _bannerStatus = 'success';
                                          _bannerTitle = 'Payment Verified';
                                          _bannerMessage =
                                              'Your Moneybag payment for ${updated.invoiceNo} has been verified and settled.';
                                          _bannerRef = updated.transactionId ??
                                              _bannerRef ??
                                              updated.invoiceNo;
                                          _bannerInvoice = updated;
                                        });
                                      }
                                    }
                                    return;
                                  }

                                  final uri = Uri.parse(redirectUrl);
                                  var launched = await launchUrl(
                                    uri,
                                    mode: LaunchMode.inAppBrowserView,
                                  );
                                  if (!launched) {
                                    launched = await launchUrl(
                                      uri,
                                      mode: LaunchMode.externalApplication,
                                    );
                                  }
                                  if (!launched) {
                                    throw StateError(
                                      'Could not open Moneybag checkout in browser.',
                                    );
                                  }
                                  _awaitingExternalCheckout = true;
                                  if (!ctx.mounted) return;
                                  Navigator.pop(ctx);
                                  if (!mounted) return;
                                  setState(() {
                                    _bannerStatus = 'warning';
                                    _bannerTitle =
                                        'Awaiting Moneybag Confirmation';
                                    _bannerMessage =
                                        'Complete payment in Moneybag checkout. Your receipt will sync automatically once verified.';
                                    _bannerRef =
                                        (res['tran_id'] ?? res['paymentId'])
                                            ?.toString();
                                    _bannerInvoice = invoice;
                                  });
                                } catch (err) {
                                  if (ctx.mounted) {
                                    Navigator.pop(ctx);
                                  }
                                  if (!mounted) return;
                                  setState(() {
                                    _bannerStatus = 'failed';
                                    _bannerTitle =
                                        'Payment Could Not Be Started';
                                    _bannerMessage = err
                                        .toString()
                                        .replaceFirst('Bad state: ', '');
                                    _bannerRef = invoice.invoiceNo;
                                    _bannerInvoice = invoice;
                                  });
                                }
                              },
                            ),
                          ] else ...[
                            UcCard(
                              backgroundColor: colors.warningSoft,
                              borderColor: colors.warning,
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.verified_user_outlined,
                                        size: 18,
                                        color: colors.warning,
                                      ),
                                      const SizedBox(width: AppSpacing.xs),
                                      Expanded(
                                        child: Text(
                                          'Portal API URL Required for Live Checkout',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: colors.warning,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    'Online Moneybag checkout requires UNICAMPUS_API_BASE_URL to reach the UniCampus server gateway, or pay via the UniCampus Web Portal.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.fg,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            UcButton(
                              label: 'Copy Invoice Reference',
                              width: double.infinity,
                              icon: const Icon(Icons.copy_outlined, size: 18),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _copyText(invoice.invoiceNo, 'Invoice reference');
                              },
                            ),
                          ],
                        ] else ...[
                          Text(
                            'Payment Gateway',
                            style: AppTypography.cardTitle(ctx),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: ['Moneybag'].map((m) {
                              final selected = selectedMethod == m;
                              return ChoiceChip(
                                label: Text(m),
                                selected: selected,
                                onSelected: (_) {
                                  AppHaptics.selection();
                                  setSheetState(() => selectedMethod = m);
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          UcButton(
                            label: 'Settle ${_formatBdt(invoice.dueAmount)} (Demo)',
                            width: double.infinity,
                            isLoading: settling,
                            icon: const Icon(Icons.lock_open_outlined, size: 18),
                            onPressed: () {
                              if (settling) return;
                              setSheetState(() => settling = true);
                              final nowIso = DateTime.now().toIso8601String();
                              final suffix = DateTime.now()
                                  .millisecondsSinceEpoch
                                  .toString()
                                  .substring(8);
                              final txnId =
                                  '${selectedMethod.toUpperCase()}-DEMO-$suffix';
                              final receiptNo = 'RCPT-DEMO-$suffix';

                              final newPay = StudentPaymentRecord(
                                id: 'pay-demo-$suffix',
                                transactionId: txnId,
                                receiptNumber: receiptNo,
                                invoiceId: invoice.id,
                                studentId: _user.studentId ?? _user.campusId,
                                userName: _user.name,
                                departmentName: _user.department,
                                semesterName: invoice.semesterName,
                                type: invoice.invoiceType == 'late_fine'
                                    ? 'late_fine'
                                    : 'student_fee',
                                amount: invoice.dueAmount,
                                paymentMethod: selectedMethod,
                                status: 'Paid',
                                createdAt: nowIso,
                              );

                              final updatedRaw = _rawInvoices.map((inv) {
                                if (inv.id != invoice.id) return inv;
                                return inv.copyWith(
                                  paidAmount: inv.totalAmount,
                                  dueAmount: 0,
                                  status: 'Paid',
                                  receiptNumber: receiptNo,
                                  transactionId: txnId,
                                  lastPaidAt: nowIso,
                                );
                              }).toList();

                              final nextPayments = [newPay, ..._payments];
                              setState(() {
                                _rawInvoices = updatedRaw;
                                _payments = nextPayments;
                                _reconciledInvoices =
                                    StudentPaymentRecord.reconcileInvoices(
                                  updatedRaw,
                                  nextPayments,
                                  fallbackSemester:
                                      _user.semesterName ?? 'Current Semester',
                                );
                              });
                              Navigator.pop(ctx);
                              AppHaptics.success();
                              final settledInv = _reconciledInvoices.firstWhere(
                                (e) => e.id == invoice.id,
                                orElse: () => invoice.copyWith(
                                  paidAmount: invoice.totalAmount,
                                  dueAmount: 0,
                                  status: 'Paid',
                                  receiptNumber: receiptNo,
                                  transactionId: txnId,
                                  lastPaidAt: nowIso,
                                ),
                              );
                              setState(() {
                                _bannerStatus = 'success';
                                _bannerTitle = 'Payment Verified & Settled';
                                _bannerMessage =
                                    'Moneybag sandbox payment confirmed and receipt generated.';
                                _bannerRef = txnId;
                                _bannerInvoice = settledInv;
                              });
                              _openReceiptSheet(settledInv);
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openReceiptSheet(StudentInvoiceItem invoice) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = ctx.appColors;
        final receiptCode =
            invoice.receiptNumber ?? 'RCPT-${invoice.invoiceNo}';
        final txnCode = invoice.transactionId ?? 'VERIFIED';
        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: AppRadius.roundedSheet,
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: AppSpacing.md),
                        decoration: BoxDecoration(
                          color: colors.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          size: 20,
                          color: colors.success,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'Payment Receipt',
                            style: AppTypography.screenTitle(ctx),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        const UcBadge(
                          label: 'PAID',
                          variant: UcBadgeVariant.success,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    UcCard(
                      backgroundColor: colors.surface2,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Amount Paid',
                            style: AppTypography.metadata(ctx),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _formatBdt(invoice.paidAmount),
                            style: AppTypography.metric(
                              ctx,
                              fontSize: 24,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Paid via Moneybag • ${invoice.termLabel}',
                            style: AppTypography.metadata(ctx),
                          ),
                          Divider(
                            height: AppSpacing.lg,
                            thickness: 1,
                            color: colors.line,
                          ),
                          _kvRow(ctx, 'Receipt No', receiptCode),
                          const SizedBox(height: 8),
                          _kvRow(ctx, 'Transaction ID', txnCode),
                          const SizedBox(height: 8),
                          _kvRow(ctx, 'Invoice No', invoice.invoiceNo),
                          const SizedBox(height: 8),
                          _kvRow(
                            ctx,
                            'Student',
                            '${_user.name} (${_user.campusId})',
                          ),
                          const SizedBox(height: 8),
                          _kvRow(ctx, 'Department', _user.department),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    UcButton(
                      label: 'Copy Receipt Summary',
                      width: double.infinity,
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _copyText(
                          'UniCampus Receipt $receiptCode | Invoice ${invoice.invoiceNo} | Txn $txnCode | ${_formatBdt(invoice.paidAmount)}',
                          'Receipt summary',
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _kvRow(BuildContext context, String label, String value) {
    final colors = context.appColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: colors.fgMuted),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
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

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final user = _user;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: UcSubAppBar(
        title: 'Tuition & Payments',
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (user.financialHold) ...[
                        UcCard(
                          backgroundColor: colors.dangerSoft,
                          borderColor: colors.danger,
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                color: colors.danger,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const UcBadge(
                                      label: 'FINANCIAL HOLD ACTIVE',
                                      variant: UcBadgeVariant.danger,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      user.holdReason ??
                                          'Outstanding dues must be settled to unlock course advising and exam admit card clearance.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.fg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (_error != null) ...[
                        UcCard(
                          backgroundColor: colors.dangerSoft,
                          borderColor: colors.danger,
                          child: Text(
                            _error!,
                            style: TextStyle(fontSize: 12, color: colors.danger),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeOut,
                        child: _bannerStatus != null
                            ? Padding(
                                key: ValueKey(
                                  '${_bannerStatus}_$_bannerRef',
                                ),
                                padding: const EdgeInsets.only(
                                  bottom: AppSpacing.md,
                                ),
                                child: _buildGatewayOutcomeBanner(colors),
                              )
                            : const SizedBox.shrink(),
                      ),
                      _buildKpiStrip(colors),
                      const SizedBox(height: AppSpacing.md),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  child: UcSegmentedTabs(
                    tabs: const ['Invoices', 'History', 'Guide'],
                    selectedIndex: _tabIndex,
                    onSelected: (idx) {
                      setState(() => _tabIndex = idx);
                    },
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
              if (_loading)
                const UcSliverLoadingIndicator()
              else if (_tabIndex == 0)
                _buildInvoicesSliver(colors)
              else if (_tabIndex == 1)
                _buildHistorySliver(colors)
              else
                _buildGuideSliver(colors),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGatewayOutcomeBanner(AppColors colors) {
    final status = _bannerStatus;
    final isSuccess = status == 'success';
    final isWarning = status == 'warning';

    final Color bg = isSuccess
        ? colors.successSoft
        : isWarning
            ? colors.warningSoft
            : colors.dangerSoft;
    final Color accent = isSuccess
        ? colors.success
        : isWarning
            ? colors.warning
            : colors.danger;
    final IconData iconData = isSuccess
        ? Icons.check_circle_rounded
        : isWarning
            ? Icons.warning_amber_rounded
            : Icons.error_outline_rounded;
    final UcBadgeVariant badgeVariant = isSuccess
        ? UcBadgeVariant.success
        : isWarning
            ? UcBadgeVariant.warning
            : UcBadgeVariant.danger;
    final String badgeLabel = isSuccess
        ? 'Verified'
        : isWarning
            ? 'Pending'
            : 'Failed';

    return UcCard(
      backgroundColor: bg,
      borderColor: accent.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.25)),
                ),
                child: Icon(iconData, size: 20, color: accent),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _bannerTitle ?? 'Payment Status',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                        UcBadge(label: badgeLabel, variant: badgeVariant),
                      ],
                    ),
                    if (_bannerMessage != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _bannerMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.fg,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (_bannerRef != null && _bannerRef!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: colors.line),
                        ),
                        child: Text(
                          'Ref: $_bannerRef',
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: colors.fg,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: () => setState(() => _bannerStatus = null),
                icon: Icon(Icons.close_rounded, size: 18, color: colors.fgMuted),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (isSuccess && _bannerInvoice != null)
                UcButton(
                  label: 'View Receipt',
                  variant: UcButtonVariant.primary,
                  height: 44,
                  icon: const Icon(Icons.receipt_long_outlined, size: 16),
                  onPressed: () => _openReceiptSheet(_bannerInvoice!),
                ),
              if (isWarning)
                UcButton(
                  label: 'Refresh Status',
                  variant: UcButtonVariant.primary,
                  height: 44,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  onPressed: _loadData,
                ),
              if (!isSuccess && _bannerInvoice != null)
                UcButton(
                  label: 'Retry Payment',
                  variant: isWarning
                      ? UcButtonVariant.secondary
                      : UcButtonVariant.primary,
                  height: 44,
                  icon: const Icon(Icons.replay_rounded, size: 16),
                  onPressed: () => _openPaySheet(_bannerInvoice!),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildKpiStrip(AppColors colors) {
    final hasDue = _totalDue > 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Outstanding Balance',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.fgMuted,
                  ),
                ),
              ),
              UcBadge(
                label: hasDue ? 'Payment Due' : 'All Paid',
                variant:
                    hasDue ? UcBadgeVariant.warning : UcBadgeVariant.success,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _formatBdt(_totalDue),
            style: AppTypography.metric(
              context,
              fontSize: 28,
              color: hasDue ? colors.fg : colors.success,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(height: 1, thickness: 1, color: colors.line),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Billed',
                      style: TextStyle(fontSize: 11, color: colors.fgMuted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatBdt(_totalBilled),
                      style: AppTypography.metric(
                        context,
                        fontSize: 14,
                        color: colors.fg,
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 28, color: colors.line),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Paid',
                      style: TextStyle(fontSize: 11, color: colors.fgMuted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatBdt(_totalPaid),
                      style: AppTypography.metric(
                        context,
                        fontSize: 14,
                        color: colors.success,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInvoicesSliver(AppColors colors) {
    if (_reconciledInvoices.isEmpty) {
      return const SliverToBoxAdapter(
        child: UcEmptyState(
          icon: Icons.receipt_long_outlined,
          title: 'No Tuition Invoices Yet',
          subtitle: 'Your term invoices and fee breakdowns will appear here.',
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverList.separated(
        itemCount: _reconciledInvoices.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, index) {
          final inv = _reconciledInvoices[index];
          final badgeVariant = inv.isPaid
              ? UcBadgeVariant.success
              : (inv.status.toLowerCase() == 'overdue'
                  ? UcBadgeVariant.danger
                  : UcBadgeVariant.warning);

          return Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(AppRadius.xl),
              border: Border.all(color: colors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            inv.termLabel,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${inv.invoiceNo} · Due ${inv.dueDate}',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.fgMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    UcBadge(
                      label: inv.status.toUpperCase(),
                      variant: badgeVariant,
                    ),
                  ],
                ),
                if (inv.lineItems.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Divider(height: 1, thickness: 1, color: colors.line),
                  const SizedBox(height: AppSpacing.xs),
                  Column(
                    children: inv.lineItems
                        .map(
                          (li) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    li.label,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.fgMuted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Text(
                                  _formatBdt(li.amount),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: colors.fg,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                Divider(height: 1, thickness: 1, color: colors.line),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            inv.isPaid ? 'Total Settled' : 'Balance Due',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.fgMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatBdt(
                              inv.isPaid ? inv.totalAmount : inv.dueAmount,
                            ),
                            style: AppTypography.metric(
                              context,
                              fontSize: 18,
                              color: inv.isPaid ? colors.success : colors.fg,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    if (!inv.isPaid)
                      UcButton(
                        label: 'Pay Due',
                        height: 44,
                        onPressed: () => _openPaySheet(inv),
                      )
                    else
                      UcButton(
                        label: 'Receipt',
                        height: 44,
                        variant: UcButtonVariant.secondary,
                        icon: const Icon(Icons.receipt_outlined, size: 17),
                        onPressed: () => _openReceiptSheet(inv),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHistorySliver(AppColors colors) {
    if (_payments.isEmpty) {
      return const SliverToBoxAdapter(
        child: UcEmptyState(
          icon: Icons.history_outlined,
          title: 'No Payment History',
          subtitle: 'Completed tuition and fee transactions will appear here.',
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverList.separated(
        itemCount: _payments.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          final pay = _payments[index];
          return UcCard(
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colors.successSoft,
                    borderRadius: AppRadius.roundedMd,
                  ),
                  child: Icon(
                    Icons.check_circle_outline,
                    color: colors.success,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${pay.paymentMethod} • ${pay.semesterName}',
                        style: AppTypography.cardTitle(context),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Txn: ${pay.transactionId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.monospace(
                          context,
                          fontSize: 11,
                          color: colors.fgMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _formatBdt(pay.amount),
                      style: AppTypography.metric(
                        context,
                        fontSize: 14,
                        color: colors.success,
                      ),
                    ),
                    const SizedBox(height: 4),
                    UcBadge(
                      label: pay.status.toUpperCase(),
                      variant: UcBadgeVariant.success,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildGuideSliver(AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverToBoxAdapter(
        child: UcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.account_balance_outlined, color: colors.brand),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Campus Tuition & Gateway Policy',
                      style: AppTypography.cardTitle(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                isLive
                    ? 'Live Mode enforces server-verified Moneybag payment settlement. Pay via Moneybag Hosted Checkout or at the Accounts Office; receipts sync automatically via Realtime.'
                    : 'Demo Mode provides interactive Moneybag sandbox settlement for testing invoice clearance and receipt previews.',
                style: AppTypography.body(context),
              ),
              const SizedBox(height: AppSpacing.md),
              UcButton(
                label: 'Copy Student Billing ID',
                variant: UcButtonVariant.secondary,
                height: 44,
                icon: const Icon(Icons.copy_outlined, size: 18),
                onPressed: () =>
                    _copyText(_user.campusId, 'Student billing ID'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
