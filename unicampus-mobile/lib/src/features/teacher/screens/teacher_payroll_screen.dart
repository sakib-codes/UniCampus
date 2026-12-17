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
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherPayrollScreen extends StatefulWidget {
  final UserProfile? userOverride;
  final List<TeacherWageItem>? initialWagesOverride;

  const TeacherPayrollScreen({
    super.key,
    this.userOverride,
    this.initialWagesOverride,
  });

  @override
  State<TeacherPayrollScreen> createState() => _TeacherPayrollScreenState();
}

class _TeacherPayrollScreenState extends State<TeacherPayrollScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _activeTab = 0; // 0: Salary Ledger, 1: Payout Account
  int _statusFilterIdx = 0;
  int _yearFilterIdx = 0;
  static const List<String> _statusFilters = ['All', 'Disbursed', 'Pending'];

  bool _loading = false;
  bool _saving = false;
  String? _error;

  List<TeacherWageItem> _wages = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _wagesSub;

  late PayoutPreferencesData _savedPrefs;
  late String _editChannel;
  late TextEditingController _bankNameCtrl;
  late TextEditingController _accountHolderCtrl;
  late TextEditingController _accountNumberCtrl;
  late TextEditingController _branchNameCtrl;
  late TextEditingController _routingNumberCtrl;
  late TextEditingController _bkashNumberCtrl;
  late TextEditingController _bkashWalletTypeCtrl;
  late TextEditingController _sslPayoutIdCtrl;
  late TextEditingController _sslLinkedCardCtrl;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _initPrefsControllers();
    _loadData();
  }

  void _initPrefsControllers() {
    _savedPrefs = PayoutPreferencesData.fromJson(
      _user.payoutPreferences,
      fallbackHolder: _user.name,
    );
    _bankNameCtrl = TextEditingController();
    _accountHolderCtrl = TextEditingController();
    _accountNumberCtrl = TextEditingController();
    _branchNameCtrl = TextEditingController();
    _routingNumberCtrl = TextEditingController();
    _bkashNumberCtrl = TextEditingController();
    _bkashWalletTypeCtrl = TextEditingController();
    _sslPayoutIdCtrl = TextEditingController();
    _sslLinkedCardCtrl = TextEditingController();
    _applySavedPrefsToControllers();
  }

  void _applySavedPrefsToControllers() {
    _editChannel = _savedPrefs.channel;
    _bankNameCtrl.text = _savedPrefs.bankName;
    _accountHolderCtrl.text = _savedPrefs.accountHolder;
    _accountNumberCtrl.text = _savedPrefs.accountNumber;
    _branchNameCtrl.text = _savedPrefs.branchName;
    _routingNumberCtrl.text = _savedPrefs.routingNumber;
    _bkashNumberCtrl.text = _savedPrefs.bkashNumber;
    _bkashWalletTypeCtrl.text = _savedPrefs.bkashWalletType;
    _sslPayoutIdCtrl.text = _savedPrefs.sslPayoutId;
    _sslLinkedCardCtrl.text = _savedPrefs.sslLinkedCard;
  }

  void _syncPrefsFromUser(UserProfile user) {
    _savedPrefs = PayoutPreferencesData.fromJson(
      user.payoutPreferences,
      fallbackHolder: user.name,
    );
    _applySavedPrefsToControllers();
  }

  @override
  void didUpdateWidget(covariant TeacherPayrollScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride ||
        widget.initialWagesOverride != oldWidget.initialWagesOverride) {
      _syncPrefsFromUser(_user);
      _loadData();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _wagesSub?.cancel();
    _bankNameCtrl.dispose();
    _accountHolderCtrl.dispose();
    _accountNumberCtrl.dispose();
    _branchNameCtrl.dispose();
    _routingNumberCtrl.dispose();
    _bkashNumberCtrl.dispose();
    _bkashWalletTypeCtrl.dispose();
    _sslPayoutIdCtrl.dispose();
    _sslLinkedCardCtrl.dispose();
    super.dispose();
  }

  PayoutPreferencesData get _draftPrefs => PayoutPreferencesData(
        channel: _editChannel,
        bankName: _bankNameCtrl.text.trim(),
        accountHolder: _accountHolderCtrl.text.trim(),
        accountNumber: _accountNumberCtrl.text.trim(),
        branchName: _branchNameCtrl.text.trim(),
        routingNumber: _routingNumberCtrl.text.trim(),
        bkashNumber: _bkashNumberCtrl.text.trim(),
        bkashWalletType: _bkashWalletTypeCtrl.text.trim(),
        sslPayoutId: _sslPayoutIdCtrl.text.trim(),
        sslLinkedCard: _sslLinkedCardCtrl.text.trim(),
      );

  bool get _isDirty {
    final a = _savedPrefs.toJson();
    final b = _draftPrefs.toJson();
    for (final k in a.keys) {
      if (a[k] != b[k]) return true;
    }
    return false;
  }

  Future<void> _loadData() async {
    if (widget.initialWagesOverride != null) {
      setState(() {
        _wages = List<TeacherWageItem>.from(widget.initialWagesOverride!);
        _error = null;
      });
      return;
    }

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      setState(() {
        _wages = List<TeacherWageItem>.from(MockData.teacherWagesDemo);
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final uid = supabase.currentUser?.id ?? _user.id;
      final rows = SupabaseService.isValidUuid(uid)
          ? await supabase.fetchTeacherWages(teacherId: uid)
          : const <Map<String, dynamic>>[];
      if (!mounted) return;

      setState(() {
        _wages = rows.map(TeacherWageItem.fromSupabase).toList();
      });

      _wagesSub?.cancel();
      if (SupabaseService.isValidUuid(uid)) {
        _wagesSub = supabase.streamTeacherWages(teacherId: uid).listen(
          (streamRows) {
            if (!mounted) return;
            setState(() {
              _wages = streamRows.map(TeacherWageItem.fromSupabase).toList();
            });
          },
          onError: (_) {},
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  List<String> get _yearOptions {
    final years = <String>{};
    for (final w in _wages) {
      final match = RegExp(r'\b(20\d{2})\b').firstMatch(w.month);
      if (match != null) {
        years.add(match.group(1)!);
      }
    }
    final sorted = years.toList()..sort((a, b) => b.compareTo(a));
    return ['All Years', ...sorted];
  }

  List<TeacherWageItem> get _filteredWages {
    final query = _searchCtrl.text.trim().toLowerCase();
    final years = _yearOptions;
    final selectedYear =
        (_yearFilterIdx > 0 && _yearFilterIdx < years.length)
            ? years[_yearFilterIdx]
            : null;

    return _wages.where((w) {
      if (_statusFilterIdx == 1 && !w.isDisbursed) return false;
      if (_statusFilterIdx == 2 && w.isDisbursed) return false;
      if (selectedYear != null && !w.month.contains(selectedYear)) {
        return false;
      }
      if (query.isEmpty) return true;
      return w.month.toLowerCase().contains(query) ||
          w.paymentMethod.toLowerCase().contains(query) ||
          w.status.toLowerCase().contains(query) ||
          (w.transactionId ?? '').toLowerCase().contains(query);
    }).toList();
  }

  TeacherWageItem? get _currentMonthWage {
    if (_wages.isEmpty) return null;
    const months = <String>[
      'january',
      'february',
      'march',
      'april',
      'may',
      'june',
      'july',
      'august',
      'september',
      'october',
      'november',
      'december',
    ];
    final now = DateTime.now();
    final target = '${months[now.month - 1]} ${now.year}';
    final current = _wages
        .where((w) => w.month.toLowerCase().contains(target))
        .firstOrNull;
    return current ?? _wages.first;
  }

  String _formatBdt(double amount) {
    final rounded = amount.round();
    final str = rounded.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < str.length; i++) {
      final posFromRight = str.length - i;
      if (i > 0 && posFromRight % 3 == 0) {
        buf.write(',');
      }
      buf.write(str[i]);
    }
    return rounded < 0 ? '-BDT ${buf.toString()}' : 'BDT ${buf.toString()}';
  }

  String _csvCell(String value) => '"${value.replaceAll('"', '""')}"';

  Future<void> _exportAnnualCsv() async {
    final rows = <String>[
      'Month,Teacher Code,Department,Base Salary,Allowances,Deductions,Net Amount,Status,Payment Method,Transaction ID',
      ..._wages.map((w) {
        final txn = w.transactionId ?? '';
        return '${_csvCell(w.month)},${_csvCell(w.teacherCode)},${_csvCell(w.departmentName)},${w.baseAmount.toStringAsFixed(2)},${w.allowances.toStringAsFixed(2)},${w.deductions.toStringAsFixed(2)},${w.netAmount.toStringAsFixed(2)},${_csvCell(w.status)},${_csvCell(w.paymentMethod)},${_csvCell(txn)}';
      }),
    ];
    await Clipboard.setData(ClipboardData(text: rows.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Annual salary statement CSV copied to clipboard.'),
      ),
    );
  }

  Future<void> _savePayoutPreferences() async {
    final next = _draftPrefs;
    setState(() => _saving = true);
    final supabase = SupabaseService.instance;

    try {
      if (!supabase.isLiveMode) {
        final updatedUser = _user.copyWith(payoutPreferences: next.toJson());
        AuthController.instance.applyLocalProfileUpdate(updatedUser);
        setState(() => _savedPrefs = next);
      } else {
        final uid = supabase.currentUser?.id ?? _user.id;
        await supabase.updateProfile(
          uid,
          <String, dynamic>{'payout_preferences': next.toJson()},
        );
        await AuthController.instance.refreshProfile();
        if (!mounted) return;
        setState(() => _savedPrefs = next);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved payout account (${next.summaryChannelLabel}).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save payout preferences: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _openPayslipSheet(TeacherWageItem wage) {
    final colors = context.appColors;
    final b = wage.breakdown;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadius.roundedSheet,
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.lg,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Official Salary Payslip',
                              style: AppTypography.screenTitle(ctx),
                            ),
                            Text(
                              '${wage.month} • ${wage.teacherCode}',
                              style: AppTypography.metadata(ctx),
                            ),
                          ],
                        ),
                      ),
                      UcBadge(
                        label: wage.status.toUpperCase(),
                        variant: wage.isDisbursed
                            ? UcBadgeVariant.success
                            : UcBadgeVariant.warning,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    backgroundColor: colors.surface2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wage.teacherName,
                          style: AppTypography.cardTitle(ctx),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          wage.departmentName,
                          style: AppTypography.metadata(ctx),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text(
                              'Channel: ${wage.paymentMethod}',
                              style: AppTypography.metadata(ctx),
                            ),
                            if (wage.transactionId != null &&
                                wage.transactionId!.isNotEmpty)
                              Text(
                                'Txn: ${wage.transactionId}',
                                style: AppTypography.monospace(
                                  ctx,
                                  fontSize: 12,
                                  color: colors.brand,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('Earnings', style: AppTypography.sectionHeader(ctx)),
                  const SizedBox(height: AppSpacing.xs),
                  _PayslipLine(
                    label: 'Basic Salary',
                    amount: _formatBdt(b.baseSalary),
                    colors: colors,
                  ),
                  _PayslipLine(
                    label: 'House Rent (50%)',
                    amount: _formatBdt(b.houseRent),
                    colors: colors,
                  ),
                  _PayslipLine(
                    label: 'Medical (30%)',
                    amount: _formatBdt(b.medical),
                    colors: colors,
                  ),
                  _PayslipLine(
                    label: 'Conveyance (20%)',
                    amount: _formatBdt(b.transport),
                    colors: colors,
                  ),
                  const Divider(),
                  _PayslipLine(
                    label: 'Gross Earnings',
                    amount: _formatBdt(b.grossEarnings),
                    colors: colors,
                    bold: true,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('Deductions', style: AppTypography.sectionHeader(ctx)),
                  const SizedBox(height: AppSpacing.xs),
                  _PayslipLine(
                    label: 'Provident Fund (60%)',
                    amount: '-${_formatBdt(b.providentFund)}',
                    colors: colors,
                    valueColor: colors.danger,
                  ),
                  _PayslipLine(
                    label: 'Withholding Tax (30%)',
                    amount: '-${_formatBdt(b.withholdingTax)}',
                    colors: colors,
                    valueColor: colors.danger,
                  ),
                  _PayslipLine(
                    label: 'Welfare Fund (10%)',
                    amount: '-${_formatBdt(b.welfareFund)}',
                    colors: colors,
                    valueColor: colors.danger,
                  ),
                  const Divider(),
                  _PayslipLine(
                    label: 'Total Deductions',
                    amount: '-${_formatBdt(b.totalDeductions)}',
                    colors: colors,
                    bold: true,
                    valueColor: colors.danger,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.brandSoft,
                      borderRadius: AppRadius.roundedMd,
                      border: Border.all(
                        color: colors.brand.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Net Disbursed Pay',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.brand,
                          ),
                        ),
                        Text(
                          _formatBdt(b.netDisbursed),
                          style: AppTypography.metric(
                            ctx,
                            fontSize: 18,
                            color: colors.brand,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (b.isEstimatedBreakdown) ...[
                    Text(
                      PayslipBreakdown.estimatedDisclaimer,
                      style: AppTypography.metadata(ctx),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close'),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: UcButton(
                          label: 'Copy Receipt Text',
                          icon: const Icon(Icons.copy_outlined, size: 16),
                          height: 44,
                          onPressed: () async {
                            final receipt = [
                              'UNICAMPUS OFFICIAL PAYSLIP — ${wage.month}',
                              'Faculty: ${wage.teacherName} (${wage.teacherCode})',
                              'Department: ${wage.departmentName}',
                              'Status: ${wage.status} • ${wage.paymentMethod}',
                              if (wage.transactionId != null)
                                'Txn ID: ${wage.transactionId}',
                              '--- Earnings ---',
                              'Basic Salary: ${_formatBdt(b.baseSalary)}',
                              'House Rent (50%): ${_formatBdt(b.houseRent)}',
                              'Medical (30%): ${_formatBdt(b.medical)}',
                              'Conveyance (20%): ${_formatBdt(b.transport)}',
                              'Gross Earnings: ${_formatBdt(b.grossEarnings)}',
                              '--- Deductions ---',
                              'Provident Fund (60%): -${_formatBdt(b.providentFund)}',
                              'Withholding Tax (30%): -${_formatBdt(b.withholdingTax)}',
                              'Welfare Fund (10%): -${_formatBdt(b.welfareFund)}',
                              'Total Deductions: -${_formatBdt(b.totalDeductions)}',
                              'NET DISBURSED: ${_formatBdt(b.netDisbursed)}',
                              if (b.isEstimatedBreakdown)
                                'Note: ${PayslipBreakdown.estimatedDisclaimer}',
                            ].join('\n');
                            await Clipboard.setData(ClipboardData(text: receipt));
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Payslip receipt copied for ${wage.month}.',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final currentWage = _currentMonthWage;
    final currentYear = DateTime.now().year.toString();
    final ytdTotal = TeacherWageItem.computeYtdDisbursed(
      _wages,
      year: currentYear,
    );
    final ytdDisbursedCount = _wages
        .where((w) => w.isDisbursed && w.month.contains(currentYear))
        .length;
    final gross = currentWage != null
        ? (currentWage.baseAmount + currentWage.allowances)
        : 0.0;
    final basePct = gross > 0
        ? ((currentWage!.baseAmount / gross) * 100).round()
        : 0;
    final allowancePct = gross > 0 ? 100 - basePct : 0;
    final filtered = _filteredWages;
    final years = _yearOptions;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          title: Text(AppLocale.pick('Payroll & Payslips', 'বেতন ও পে-স্লিপ')),
        actions: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Export Annual CSV',
            icon: const Icon(Icons.download_outlined),
            onPressed: _exportAnnualCsv,
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.brand,
          onRefresh: _loadData,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Banner
                      UcCard(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  _user.name,
                                  style: AppTypography.cardTitle(context),
                                ),
                                UcBadge(
                                  label: _user.teacherCode ?? _user.campusId,
                                  variant: UcBadgeVariant.brand,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_user.designation ?? 'Faculty Member'} • ${_user.department}',
                              style: AppTypography.metadata(context),
                            ),
                            if (_user.baseSalary != null) ...[
                              const SizedBox(height: 8),
                              UcBadge(
                                label:
                                    'Contractual Base: ${_formatBdt(_user.baseSalary!)}',
                                variant: UcBadgeVariant.neutral,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // KPI Grid
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final twoCol = constraints.maxWidth >= 300;
                          final cardW = twoCol
                              ? (constraints.maxWidth - AppSpacing.sm) / 2
                              : constraints.maxWidth;
                          return Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              SizedBox(
                                width: cardW,
                                child: UcCard(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Current Month Net Pay',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.metadata(context),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        currentWage != null
                                            ? _formatBdt(currentWage.netAmount)
                                            : 'BDT 0',
                                        style: AppTypography.metric(
                                          context,
                                          fontSize: 18,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      if (currentWage != null)
                                        UcBadge(
                                          label:
                                              currentWage.status.toUpperCase(),
                                          variant: currentWage.isDisbursed
                                              ? UcBadgeVariant.success
                                              : UcBadgeVariant.warning,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: cardW,
                                child: UcCard(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'YTD Disbursed ($currentYear)',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.metadata(context),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _formatBdt(ytdTotal),
                                        style: AppTypography.metric(
                                          context,
                                          fontSize: 18,
                                          color: colors.success,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '$ytdDisbursedCount disbursed cycles',
                                        style: AppTypography.metadata(context),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: cardW,
                                child: UcCard(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Base + Allowances',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.metadata(context),
                                      ),
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: AppRadius.roundedPill,
                                        child: LinearProgressIndicator(
                                          value:
                                              gross > 0 ? basePct / 100.0 : 0.0,
                                          minHeight: 8,
                                          backgroundColor: colors.brandSoft,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                            colors.brand,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '$basePct% Base • $allowancePct% Allow.',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.metadata(context),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: cardW,
                                child: UcCard(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Primary Payout',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.metadata(context),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _savedPrefs.summaryChannelLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.cardTitle(context),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _savedPrefs.summaryDetails,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.metadata(context),
                                      ),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton(
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(44, 44),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                            ),
                                          ),
                                          onPressed: () => setState(
                                            () => _activeTab = 1,
                                          ),
                                          child: const Text('Manage ->'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Segmented Tab Switcher
                      UcSegmentedTabs(
                        tabs: [
                          'Salary Ledger (${_wages.length})',
                          'Payout Account',
                        ],
                        selectedIndex: _activeTab,
                        onSelected: (idx) => setState(() => _activeTab = idx),
                      ),
                    ],
                  ),
                ),
              ),
              if (_activeTab == 0) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Column(
                      children: [
                        UcSearchInput(
                          controller: _searchCtrl,
                          hintText: 'Search month, channel, or Txn ID...',
                          onChanged: (_) => setState(() {}),
                          onClear: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: UcChipBar(
                      chips: _statusFilters,
                      selectedIndex: _statusFilterIdx,
                      onSelected: (i) =>
                          setState(() => _statusFilterIdx = i),
                    ),
                  ),
                ),
                if (years.length > 1)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: UcChipBar(
                        chips: years,
                        selectedIndex: _yearFilterIdx,
                        onSelected: (i) =>
                            setState(() => _yearFilterIdx = i),
                      ),
                    ),
                  ),
                if (_loading && _wages.isEmpty)
                  const UcSliverLoadingIndicator()
                else if (_error != null && _wages.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: UcEmptyState(
                      icon: Icons.error_outline,
                      title: 'Could Not Load Payroll Ledger',
                      subtitle: _error!,
                      actionLabel: 'Retry',
                      onAction: _loadData,
                    ),
                  )
                else if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: UcEmptyState(
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'No Payslips Found',
                      subtitle:
                          'No salary cycles match your current search or filters.',
                      actionLabel: 'Reset Filters',
                      onAction: () {
                        _searchCtrl.clear();
                        setState(() {
                          _statusFilterIdx = 0;
                          _yearFilterIdx = 0;
                        });
                      },
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.xxl,
                    ),
                    sliver: SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, index) {
                        final w = filtered[index];
                        return UcCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      w.month,
                                      style: AppTypography.cardTitle(context),
                                    ),
                                  ),
                                  UcBadge(
                                    label: w.status,
                                    variant: w.isDisbursed
                                        ? UcBadgeVariant.success
                                        : UcBadgeVariant.warning,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Net: ${_formatBdt(w.netAmount)}',
                                style: AppTypography.metric(
                                  context,
                                  fontSize: 18,
                                  color: colors.brand,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'Base: ${_formatBdt(w.baseAmount)}',
                                    style: AppTypography.metadata(context),
                                  ),
                                  Text(
                                    '+Allowances: ${_formatBdt(w.allowances)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: colors.success,
                                    ),
                                  ),
                                  Text(
                                    '-Deductions: ${_formatBdt(w.deductions)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: colors.danger,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    w.paymentMethod,
                                    style: AppTypography.metadata(context),
                                  ),
                                  if (w.transactionId != null &&
                                      w.transactionId!.isNotEmpty)
                                    Text(
                                      w.transactionId!,
                                      style: AppTypography.monospace(
                                        context,
                                        fontSize: 12,
                                        color: colors.fgMuted,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.md),
                              SizedBox(
                                width: double.infinity,
                                child: UcButton(
                                  label: 'View Official Payslip',
                                  variant: UcButtonVariant.secondary,
                                  height: 44,
                                  onPressed: () => _openPayslipSheet(w),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ] else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.xxl,
                    ),
                    child: UcCard(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Disbursement Channel',
                            style: AppTypography.sectionHeader(context),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            AppLocale.pick(
                              'Configure where your monthly institutional salary is deposited.',
                              'আপনার মাসিক প্রাতিষ্ঠানিক বেতন কোথায় জমা হবে তা নির্ধারণ করুন।',
                            ),
                            style: AppTypography.metadata(context),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ChoiceChip(
                                label: const Text('Bank Transfer'),
                                selected: _editChannel == 'bank',
                                selectedColor: colors.brandSoft,
                                onSelected: (v) {
                                  if (v) setState(() => _editChannel = 'bank');
                                },
                              ),
                              ChoiceChip(
                                label: const Text('bKash Payroll'),
                                selected: _editChannel == 'bkash',
                                selectedColor: colors.brandSoft,
                                onSelected: (v) {
                                  if (v) setState(() => _editChannel = 'bkash');
                                },
                              ),
                              ChoiceChip(
                                label: const Text('SSLCommerz Direct'),
                                selected: _editChannel == 'sslcommerz',
                                selectedColor: colors.brandSoft,
                                onSelected: (v) {
                                  if (v) {
                                    setState(() => _editChannel = 'sslcommerz');
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (_editChannel == 'bank') ...[
                            _buildField(
                              _bankNameCtrl,
                              'Bank Name',
                              colors,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            _buildField(
                              _accountHolderCtrl,
                              'Account Holder Name',
                              colors,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            _buildField(
                              _accountNumberCtrl,
                              'Account Number',
                              colors,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            _buildField(
                              _branchNameCtrl,
                              'Branch Name',
                              colors,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            _buildField(
                              _routingNumberCtrl,
                              'Routing Number',
                              colors,
                            ),
                          ] else if (_editChannel == 'bkash') ...[
                            _buildField(
                              _bkashNumberCtrl,
                              'bKash Wallet Number',
                              colors,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            _buildField(
                              _bkashWalletTypeCtrl,
                              'Wallet Type',
                              colors,
                            ),
                          ] else ...[
                            _buildField(
                              _sslPayoutIdCtrl,
                              'SSLCommerz Payout ID',
                              colors,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            _buildField(
                              _sslLinkedCardCtrl,
                              'Linked Debit / Bank Card',
                              colors,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.lg),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              UcButton(
                                label: 'Discard',
                                variant: UcButtonVariant.dangerTonal,
                                height: 44,
                                onPressed: _isDirty && !_saving
                                    ? () => setState(
                                          _applySavedPrefsToControllers,
                                        )
                                    : null,
                              ),
                              UcButton(
                                label: 'Save Payout Preferences',
                                height: 44,
                                isLoading: _saving,
                                onPressed: _isDirty && !_saving
                                    ? _savePayoutPreferences
                                    : null,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildField(
    TextEditingController controller,
    String label,
    AppColors colors,
  ) {
    return TextField(
      controller: controller,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: colors.surface2,
        border: OutlineInputBorder(
          borderRadius: AppRadius.roundedMd,
        ),
      ),
    );
  }
}

class _PayslipLine extends StatelessWidget {
  final String label;
  final String amount;
  final AppColors colors;
  final bool bold;
  final Color? valueColor;

  const _PayslipLine({
    required this.label,
    required this.amount,
    required this.colors,
    this.bold = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                color: colors.fg,
              ),
            ),
          ),
          Text(
            amount,
            style: AppTypography.monospace(
              context,
              fontSize: 13,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: valueColor ?? colors.fg,
            ),
          ),
        ],
      ),
    );
  }
}
