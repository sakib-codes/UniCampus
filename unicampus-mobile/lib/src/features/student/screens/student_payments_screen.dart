import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';

class StudentPaymentsScreen extends StatefulWidget {
  final UserProfile? userOverride;

  const StudentPaymentsScreen({super.key, this.userOverride});

  @override
  State<StudentPaymentsScreen> createState() => _StudentPaymentsScreenState();
}

class _StudentPaymentsScreenState extends State<StudentPaymentsScreen> {
  int _tabIndex = 0; // 0: Invoices & Dues, 1: Payment History, 2: Gateway Guide
  bool _loading = false;
  String? _error;

  List<StudentInvoiceItem> _rawInvoices = const [];
  List<StudentPaymentRecord> _payments = const [];
  List<StudentInvoiceItem> _reconciledInvoices = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _paymentsSub;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _loadData();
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

      setState(() {
        _rawInvoices = invRows;
        _payments = payRows;
        _reconciledInvoices = StudentPaymentRecord.reconcileInvoices(
          _rawInvoices,
          _payments,
          fallbackSemester: _user.semesterName ?? 'Current Semester',
        );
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
    final isLive = SupabaseService.instance.isLiveMode;
    String selectedMethod = 'bKash';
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
                            margin: const EdgeInsets.only(bottom: AppSpacing.md),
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
                                isLive
                                    ? 'Official Payment Instructions'
                                    : 'Demo Sandbox Checkout',
                                style: AppTypography.screenTitle(ctx),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            UcBadge(
                              label: invoice.invoiceNo,
                              variant: UcBadgeVariant.brand,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          '${invoice.termLabel} • Due ${invoice.dueDate}',
                          style: AppTypography.metadata(ctx),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        UcCard(
                          backgroundColor: colors.surface2,
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Payable Amount',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.body(ctx),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Flexible(
                                child: Text(
                                  _formatBdt(invoice.dueAmount),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.end,
                                  style: AppTypography.metric(
                                    ctx,
                                    fontSize: 18,
                                    color: colors.brand,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (isLive) ...[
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
                                        'Gateway Checkout Gated in Live Mode',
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
                                  'Online bKash / SSLCommerz checkout requires server payment gateway verification via the UniCampus Web Portal or Accounts Office. Client apps cannot self-mark live tuition invoices as Paid.',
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
                        ] else ...[
                          Text(
                            'Select Demo Payment Gateway',
                            style: AppTypography.cardTitle(ctx),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: ['bKash', 'Nagad', 'SSLCommerz'].map((m) {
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
                    Row(
                      children: [
                        Icon(
                          Icons.receipt_long_outlined,
                          color: colors.success,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            'Official Payment Receipt',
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
                        children: [
                          _kvRow(ctx, 'Student', '${_user.name} (${_user.campusId})'),
                          const SizedBox(height: 6),
                          _kvRow(ctx, 'Invoice No', invoice.invoiceNo),
                          const SizedBox(height: 6),
                          _kvRow(ctx, 'Receipt No', receiptCode),
                          const SizedBox(height: 6),
                          _kvRow(ctx, 'Transaction ID', txnCode),
                          const SizedBox(height: 6),
                          _kvRow(ctx, 'Amount Paid', _formatBdt(invoice.paidAmount)),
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
      appBar: AppBar(
        title: const Text('Tuition & Payments'),
        actions: [
          IconButton(
            tooltip: 'Refresh invoices',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          ),
        ],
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
                      _buildKpiStrip(colors),
                      const SizedBox(height: AppSpacing.md),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: UcChipBar(
                  chips: const [
                    'Invoices & Dues',
                    'Payment History',
                    'Gateway Guide',
                  ],
                  selectedIndex: _tabIndex,
                  onSelected: (idx) {
                    AppHaptics.selection();
                    setState(() => _tabIndex = idx);
                  },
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

  Widget _buildKpiStrip(AppColors colors) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 340;
        final cards = [
          _kpiTile(
            context,
            'Total Billed',
            _formatBdt(_totalBilled),
            colors.fg,
          ),
          _kpiTile(
            context,
            'Total Paid',
            _formatBdt(_totalPaid),
            colors.success,
          ),
          _kpiTile(
            context,
            'Outstanding Due',
            _formatBdt(_totalDue),
            _totalDue > 0 ? colors.danger : colors.success,
          ),
        ];

        if (isNarrow) {
          return Column(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                cards[i],
                if (i < cards.length - 1) const SizedBox(height: AppSpacing.sm),
              ],
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: cards[1]),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: cards[2]),
          ],
        );
      },
    );
  }

  Widget _kpiTile(
    BuildContext context,
    String label,
    String value,
    Color valueColor,
  ) {
    final colors = context.appColors;
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: colors.fgMuted),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.metric(
              context,
              fontSize: 15,
              color: valueColor,
            ),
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

          return UcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      inv.invoiceNo,
                      style: AppTypography.monospace(
                        context,
                        fontSize: 12,
                        color: colors.brand,
                      ),
                    ),
                    UcBadge(label: inv.status.toUpperCase(), variant: badgeVariant),
                    UcBadge(label: inv.semesterName),
                    if (inv.billingModel.trim().isNotEmpty)
                      UcBadge(
                        label: inv.billingModel == 'per_credit'
                            ? 'PER CREDIT (${inv.enrolledCredits.toStringAsFixed(1)} CR)'
                            : inv.billingModel.replaceAll('_', ' ').toUpperCase(),
                        variant: UcBadgeVariant.brand,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(inv.termLabel, style: AppTypography.cardTitle(context)),
                const SizedBox(height: 2),
                Text(
                  'Due Date: ${inv.dueDate}',
                  style: AppTypography.metadata(context),
                ),
                if (inv.lineItems.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colors.surface2,
                      borderRadius: AppRadius.roundedMd,
                      border: Border.all(color: colors.line),
                    ),
                    child: Column(
                      children: inv.lineItems
                          .map(
                            (li) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      li.label,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.fg,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatBdt(li.amount),
                                    style: AppTypography.monospace(
                                      context,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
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
                              fontSize: 11,
                              color: colors.fgMuted,
                            ),
                          ),
                          Text(
                            _formatBdt(
                              inv.isPaid ? inv.totalAmount : inv.dueAmount,
                            ),
                            style: AppTypography.metric(
                              context,
                              fontSize: 16,
                              color: inv.isPaid ? colors.success : colors.danger,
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
                        icon: const Icon(Icons.payments_outlined, size: 18),
                        onPressed: () => _openPaySheet(inv),
                      )
                    else
                      UcButton(
                        label: 'View Receipt',
                        height: 44,
                        variant: UcButtonVariant.secondary,
                        icon: const Icon(Icons.receipt_outlined, size: 18),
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
                    ? 'Live Mode enforces server-verified payment settlement. Pay at the Accounts Office or through the verified UniCampus Web payment gateway; receipts sync automatically via Realtime.'
                    : 'Demo Mode provides interactive bKash / Nagad / SSLCommerz sandbox settlement for testing invoice clearance and receipt previews.',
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
