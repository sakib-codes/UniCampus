import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../auth/controllers/auth_controller.dart';

class AdminFinanceScreen extends StatefulWidget {
  const AdminFinanceScreen({super.key});

  /// Maps a teacher's `payout_preferences` JSON to a valid `public.payments`
  /// `payment_method` (`'bKash'`, `'SSLCommerz'`, `'Nagad'`, `'Card'`, or
  /// `'Bank Transfer'`) and human-readable account reference.
  @visibleForTesting
  static ({String paymentMethod, String accountReference, String label})
      resolveWagePayoutChannel(
    Map<String, dynamic>? rawPreferences, {
    String? fallbackHolder,
  }) {
    final raw = rawPreferences ?? const <String, dynamic>{};
    final rawChannel = (raw['channel'] ?? 'bank').toString().trim().toLowerCase();
    final prefs = PayoutPreferencesData.fromJson(
      raw,
      fallbackHolder: fallbackHolder,
    );

    if (rawChannel == 'bkash') {
      final num = prefs.bkashNumber.trim();
      return (
        paymentMethod: 'bKash',
        accountReference: num,
        label: num.isNotEmpty ? 'bKash ($num)' : 'bKash',
      );
    }
    if (rawChannel == 'sslcommerz') {
      final pid = prefs.sslPayoutId.trim();
      return (
        paymentMethod: 'SSLCommerz',
        accountReference: pid,
        label: pid.isNotEmpty ? 'SSLCommerz ($pid)' : 'SSLCommerz',
      );
    }
    if (rawChannel == 'nagad') {
      final num = (raw['nagadNumber'] ?? raw['accountNumber'] ?? '')
          .toString()
          .trim();
      return (
        paymentMethod: 'Nagad',
        accountReference: num,
        label: num.isNotEmpty ? 'Nagad ($num)' : 'Nagad',
      );
    }
    if (rawChannel == 'card') {
      final card = prefs.sslLinkedCard.trim();
      return (
        paymentMethod: 'Card',
        accountReference: card,
        label: card.isNotEmpty ? 'Card ($card)' : 'Card',
      );
    }

    final bankRef = prefs.bankName.trim().isNotEmpty &&
            prefs.accountNumber.trim().isNotEmpty
        ? '${prefs.bankName.trim()} (${prefs.accountNumber.trim()})'
        : (prefs.accountNumber.trim().isNotEmpty
            ? prefs.accountNumber.trim()
            : prefs.bankName.trim());
    return (
      paymentMethod: 'Bank Transfer',
      accountReference: bankRef,
      label: bankRef.isNotEmpty ? 'Bank Transfer ($bankRef)' : 'Bank Transfer',
    );
  }

  /// Builds a schema-valid `public.payments` payload for settling a student invoice.
  @visibleForTesting
  static Map<String, dynamic> buildInvoicePaymentPayload({
    required Map<String, dynamic> invoice,
    required double settledAmount,
    String? fallbackDepartmentName,
    String paymentMethod = 'Bank Transfer',
    required String transactionId,
    required String receiptNumber,
  }) {
    final rawName =
        (invoice['student_name'] ?? invoice['user_name'] ?? '').toString().trim();
    final userName = rawName.isEmpty ? 'Student' : rawName;
    final rawDept =
        (invoice['department_name'] ?? fallbackDepartmentName ?? '').toString().trim();
    final deptName = rawDept.isEmpty ? 'General' : rawDept;
    final stuProfileId = (invoice['student_profile_id'] ?? '').toString().trim();
    final stuCode = (invoice['student_id'] ?? '').toString().trim();
    final term = (invoice['semester_name'] ?? 'Current Term').toString().trim();
    final invId = (invoice['id'] ?? '').toString().trim();

    return <String, dynamic>{
      if (SupabaseService.isValidUuid(stuProfileId)) 'user_id': stuProfileId,
      if (stuCode.isNotEmpty) 'student_id': stuCode,
      'user_name': userName,
      'department_name': deptName,
      'semester_name': term.isEmpty ? 'Current Term' : term,
      'type': 'student_fee',
      'amount': settledAmount,
      'payment_method': paymentMethod,
      'status': 'Paid',
      'transaction_id': transactionId,
      'receipt_number': receiptNumber,
      if (SupabaseService.isValidUuid(invId)) 'invoice_id': invId,
    };
  }

  /// Computes faculty monthly payroll breakdown using `baseSalary` override
  /// when positive, otherwise falling back to designation default, with +18%
  /// allowances and -5% deductions.
  static ({
    double baseSalary,
    double allowances,
    double deductions,
    double netPay,
  }) calculatePayrollBreakdown({
    required double? baseSalary,
    String? designation,
  }) {
    final lower = (designation ?? '').toLowerCase();
    var defaultBase = 48000.0;
    if (lower.contains('associate')) {
      defaultBase = 78000.0;
    } else if (lower.contains('assistant')) {
      defaultBase = 62000.0;
    } else if (lower.contains('professor')) {
      defaultBase = 95000.0;
    }
    final base =
        (baseSalary != null && baseSalary > 0) ? baseSalary : defaultBase;
    final allowances = double.parse((base * 0.18).toStringAsFixed(2));
    final deductions = double.parse((base * 0.05).toStringAsFixed(2));
    final netPay =
        double.parse((base + allowances - deductions).toStringAsFixed(2));
    return (
      baseSalary: base,
      allowances: allowances,
      deductions: deductions,
      netPay: netPay,
    );
  }

  @override
  State<AdminFinanceScreen> createState() => _AdminFinanceScreenState();
}

class _AdminFinanceScreenState extends State<AdminFinanceScreen> {
  int _selectedTab = 0; // 0 = Treasury & Invoices, 1 = Faculty Payroll
  String _revenueHeadline = '৳ 0 BDT';
  String _clearedHeadline = 'Cleared: ৳ 0 (0.0%)';
  String _outstandingHeadline = 'Outstanding: ৳ 0';

  late List<Map<String, dynamic>> _transactions;
  late List<Map<String, dynamic>> _invoices;
  late List<Map<String, dynamic>> _wages;
  List<Map<String, dynamic>> _facultyProfiles = const [];
  Map<String, String> _profileDeptLookup = const {};
  Map<String, String> _deptNameById = const {};
  bool _isLoading = false;
  StreamSubscription<List<Map<String, dynamic>>>? _paymentsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _wagesSub;

  @override
  void initState() {
    super.initState();
    _transactions = [];
    _invoices = [];
    _wages = [];
    _facultyProfiles = [];
    _revenueHeadline = '৳ 0 BDT';
    _clearedHeadline = 'Cleared: ৳ 0 (0.0%)';
    _outstandingHeadline = 'Outstanding: ৳ 0';

    if (SupabaseService.instance.isLiveMode) {
      _initLiveFinance();
    }
  }

  Future<void> _initLiveFinance() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _paymentsSub?.cancel();
    _paymentsSub = supabase.streamPayments().listen((_) {
      if (mounted) _loadLiveFinance();
    }, onError: (_) {});

    _wagesSub?.cancel();
    _wagesSub = supabase.streamTeacherWages().listen((_) {
      if (mounted) _loadLiveFinance();
    }, onError: (_) {});

    await _loadLiveFinance();
  }

  Future<void> _loadLiveFinance() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        supabase.fetchPayments(),
        supabase.fetchStudentInvoices(),
        supabase.fetchTeacherWages(),
        supabase.fetchAllProfiles(accountStatus: 'active'),
        supabase.fetchDepartments(),
      ]);
      if (!mounted) return;

      final currentUser = AuthController.instance.user;
      final isDeptAdmin =
          currentUser.adminRole?.trim().toLowerCase() == 'dept_admin' &&
              (currentUser.departmentId ?? '').isNotEmpty;
      final scopedDeptId = currentUser.departmentId ?? '';
      final scopedDeptCode = (currentUser.departmentCode ?? '').trim().toLowerCase();
      final scopedDeptName = currentUser.department.trim().toLowerCase();

      final profiles = results[3];
      final departments = results[4];

      final profileDeptLookup = <String, String>{};
      for (final p in profiles) {
        final uid = (p['id'] ?? '').toString();
        final did = (p['department_id'] ?? '').toString();
        if (uid.isNotEmpty && did.isNotEmpty) {
          profileDeptLookup[uid] = did;
        }
      }

      bool matchesDeptRow(Map<String, dynamic> row, {List<String> idKeys = const []}) {
        if (!isDeptAdmin) return true;
        for (final key in idKeys) {
          final uid = (row[key] ?? '').toString();
          if (uid.isNotEmpty && profileDeptLookup.containsKey(uid)) {
            return profileDeptLookup[uid] == scopedDeptId;
          }
        }
        final did = (row['department_id'] ?? '').toString();
        if (did.isNotEmpty) return did == scopedDeptId;
        final dname = (row['department_name'] ?? '').toString().trim().toLowerCase();
        if (dname.isNotEmpty) {
          return (scopedDeptName.isNotEmpty && dname == scopedDeptName) ||
              (scopedDeptCode.isNotEmpty && dname == scopedDeptCode);
        }
        return false;
      }

      final payments = isDeptAdmin
          ? results[0]
              .where((p) => matchesDeptRow(p, idKeys: const [
                    'user_id',
                    'profile_id',
                    'student_profile_id',
                    'teacher_id',
                  ]))
              .toList()
          : results[0];
      final invoices = isDeptAdmin
          ? results[1]
              .where((inv) => matchesDeptRow(inv, idKeys: const ['student_profile_id']))
              .toList()
          : results[1];
      final wages = isDeptAdmin
          ? results[2]
              .where((w) => matchesDeptRow(w, idKeys: const ['teacher_id']))
              .toList()
          : results[2];

      final deptNameById = <String, String>{
        for (final d in departments)
          if (d['id'] != null)
            d['id'].toString(): (d['name'] ?? 'General').toString(),
      };

      final faculty = profiles.where((p) {
        final role = (p['role'] ?? '').toString().toLowerCase();
        if (role != 'teacher' && role != 'faculty') return false;
        if (isDeptAdmin) {
          return (p['department_id'] ?? '').toString() == scopedDeptId;
        }
        return true;
      }).map((p) {
        final did = (p['department_id'] ?? '').toString();
        return <String, dynamic>{
          ...p,
          'department_name': deptNameById[did] ?? 'General',
        };
      }).toList();

      double totalBilled = 0;
      double totalCleared = 0;
      double totalOutstanding = 0;

      for (final inv in invoices) {
        final tot = _toDouble(inv['total_amount']);
        final paid = _toDouble(inv['paid_amount']);
        final due = _toDouble(inv['due_amount']);
        totalBilled += tot;
        totalCleared += paid;
        totalOutstanding += due > 0 ? due : (tot - paid).clamp(0.0, tot);
      }

      if (invoices.isEmpty) {
        for (final p in payments) {
          if ((p['type'] ?? '').toString() == 'teacher_wage') continue;
          final amt = _toDouble(p['amount']);
          totalBilled += amt;
          if ((p['status'] ?? '').toString().toLowerCase() == 'paid') {
            totalCleared += amt;
          } else {
            totalOutstanding += amt;
          }
        }
      }

      final pct = totalBilled > 0
          ? ((totalCleared / totalBilled) * 100).clamp(0.0, 100.0)
          : 0.0;

      final mappedTxns = payments.map((p) {
        final amt = _toDouble(p['amount']);
        final userName = (p['user_name'] ?? 'Campus User').toString();
        final sid = (p['student_id'] ?? '').toString();
        return <String, dynamic>{
          ...p,
          'student': sid.isNotEmpty ? '$userName ($sid)' : userName,
          'amount': amt,
          'amount_label': '৳ ${_formatMoney(amt)}',
          'method': (p['payment_method'] ?? 'Gateway').toString(),
        };
      }).toList();

      setState(() {
        _transactions = mappedTxns;
        _invoices = invoices;
        _wages = wages;
        _facultyProfiles = faculty;
        _profileDeptLookup = profileDeptLookup;
        _deptNameById = deptNameById;
        _revenueHeadline = '৳ ${_formatMoney(totalBilled)} BDT';
        _clearedHeadline =
            'Cleared: ৳ ${_formatCompact(totalCleared)} (${pct.toStringAsFixed(1)}%)';
        _outstandingHeadline =
            'Outstanding: ৳ ${_formatCompact(totalOutstanding)}';
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  static double _toDouble(dynamic raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? 0.0;
  }

  static String _formatMoney(double amount) {
    final rounded = amount.round();
    final s = rounded.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buf.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buf.write(',');
      }
    }
    return buf.toString();
  }

  static String _formatCompact(double amount) {
    if (amount >= 1000000) {
      return '${(amount / 1000000).toStringAsFixed(1)}M';
    }
    if (amount >= 1000) {
      return '${(amount / 1000).toStringAsFixed(1)}K';
    }
    return amount.toStringAsFixed(0);
  }

  Future<void> _exportCsv() async {
    final buf = StringBuffer('Transaction ID,Name,Department,Method,Amount,Status\n');
    String esc(String v) => '"${v.replaceAll('"', '""')}"';
    for (final t in _transactions) {
      buf.writeln(
        '${esc((t['transaction_id'] ?? t['id'] ?? '').toString())},${esc((t['student'] ?? t['user_name'] ?? '').toString())},${esc((t['department_name'] ?? 'General').toString())},${esc((t['method'] ?? '').toString())},${t['amount'] ?? 0},${esc((t['status'] ?? 'Paid').toString())}',
      );
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Finance CSV copied to clipboard')),
    );
  }

  void _openRecordPaymentSheet(AppColors colors) {
    final user = AuthController.instance.user;
    final lockedDept = user.department.trim().isNotEmpty
        ? user.department.trim()
        : (user.departmentCode ?? '').trim();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return _RecordPaymentSheet(
          colors: colors,
          isDeptAdmin: _isDeptAdmin,
          lockedDepartmentName: lockedDept,
          onDemoSaved: (txn) {
            setState(() => _transactions.insert(0, txn));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Recorded ${txn['transaction_id']}')),
            );
          },
          onLiveSaved: () async {
            await _loadLiveFinance();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Payment recorded in treasury')),
            );
          },
        );
      },
    );
  }

  bool get _isDeptAdmin {
    final u = AuthController.instance.user;
    return u.adminRole?.trim().toLowerCase() == 'dept_admin' &&
        (u.departmentId ?? '').isNotEmpty;
  }

  Future<void> _generatePayroll() async {
    if (_isDeptAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Super Admin authority required for payroll actions.'),
        ),
      );
      return;
    }
    final now = DateTime.now();
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final monthLabel = '${months[now.month - 1]} ${now.year}';
    final supabase = SupabaseService.instance;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        for (final f in _facultyProfiles) {
          final name = (f['full_name'] ?? 'Faculty').toString();
          final exists = _wages.any(
            (w) => w['teacher_name'] == name && w['month'] == monthLabel,
          );
          if (exists) continue;
          final breakdown = AdminFinanceScreen.calculatePayrollBreakdown(
            baseSalary: _toDouble(f['base_salary']),
            designation: f['designation']?.toString(),
          );
          _wages.insert(0, {
            'id': 'demo_w_${DateTime.now().millisecondsSinceEpoch}_${name.hashCode}',
            'teacher_name': name,
            'teacher_code': (f['teacher_code'] ?? 'T-FAC').toString(),
            'department_name': (f['department_name'] ?? 'General').toString(),
            'month': monthLabel,
            'base_amount': breakdown.baseSalary,
            'allowances': breakdown.allowances,
            'deductions': breakdown.deductions,
            'net_amount': breakdown.netPay,
            'status': 'Pending',
            'transaction_id': null,
          });
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Generated payroll for $monthLabel')),
      );
      return;
    }

    if (_facultyProfiles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active faculty profiles found.')),
      );
      return;
    }

    final existingKeys = _wages
        .where((w) => (w['month'] ?? '').toString() == monthLabel)
        .map((w) => (w['teacher_id'] ?? '').toString())
        .toSet();

    final rows = <Map<String, dynamic>>[];
    for (final f in _facultyProfiles) {
      final tid = (f['id'] ?? '').toString();
      if (tid.isEmpty || existingKeys.contains(tid)) continue;
      final breakdown = AdminFinanceScreen.calculatePayrollBreakdown(
        baseSalary:
            f['base_salary'] != null ? _toDouble(f['base_salary']) : null,
        designation: f['designation']?.toString(),
      );
      final rawPrefs = f['payout_preferences'] is Map
          ? Map<String, dynamic>.from(f['payout_preferences'] as Map)
          : null;
      final payout = AdminFinanceScreen.resolveWagePayoutChannel(
        rawPrefs,
        fallbackHolder: f['full_name']?.toString(),
      );
      rows.add({
        'teacher_name': (f['full_name'] ?? 'Faculty').toString(),
        'teacher_code':
            (f['teacher_code'] ?? 'T-FAC-${tid.substring(0, 4)}').toString(),
        'teacher_id': tid,
        'department_name': (f['department_name'] ?? 'General').toString(),
        'month': monthLabel,
        'base_amount': breakdown.baseSalary,
        'allowances': breakdown.allowances,
        'deductions': breakdown.deductions,
        'net_amount': breakdown.netPay,
        'status': 'Pending',
        'payment_method': payout.paymentMethod,
      });
    }

    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Payroll for $monthLabel already generated.')),
      );
      return;
    }

    try {
      await supabase.createTeacherWagesBatch(rows);
      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.insertAuditLog({
        'category': 'Finance',
        'title': 'Generated Faculty Payroll',
        'description': 'Generated ${rows.length} wage entries for $monthLabel',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveFinance();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Generated ${rows.length} payroll entries')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Payroll generation failed: $e')),
      );
    }
  }

  Map<String, dynamic>? _findFacultyProfileForWage(Map<String, dynamic> wage) {
    final tid = (wage['teacher_id'] ?? '').toString().trim();
    final tcode = (wage['teacher_code'] ?? '').toString().trim().toLowerCase();
    final tname = (wage['teacher_name'] ?? '').toString().trim().toLowerCase();
    for (final f in _facultyProfiles) {
      if (tid.isNotEmpty && (f['id'] ?? '').toString().trim() == tid) return f;
      if (tcode.isNotEmpty &&
          (f['teacher_code'] ?? '').toString().trim().toLowerCase() == tcode) {
        return f;
      }
      if (tname.isNotEmpty &&
          (f['full_name'] ?? '').toString().trim().toLowerCase() == tname) {
        return f;
      }
    }
    return null;
  }

  bool _isInvoiceInDeptScope(Map<String, dynamic> inv) {
    if (!_isDeptAdmin) return true;
    final currentUser = AuthController.instance.user;
    final scopedDeptId = currentUser.departmentId ?? '';
    final scopedCode = (currentUser.departmentCode ?? '').trim().toLowerCase();
    final scopedName = currentUser.department.trim().toLowerCase();
    final stuProfileId = (inv['student_profile_id'] ?? '').toString().trim();
    if (stuProfileId.isNotEmpty &&
        _profileDeptLookup.containsKey(stuProfileId)) {
      return _profileDeptLookup[stuProfileId] == scopedDeptId;
    }
    final did = (inv['department_id'] ?? '').toString().trim();
    if (did.isNotEmpty) return did == scopedDeptId;
    final dname = (inv['department_name'] ?? '').toString().trim().toLowerCase();
    if (dname.isNotEmpty) {
      return (scopedName.isNotEmpty && dname == scopedName) ||
          (scopedCode.isNotEmpty && dname == scopedCode);
    }
    return false;
  }

  Future<void> _disburseWage(int index) async {
    if (_isDeptAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Super Admin authority required for payroll actions.'),
        ),
      );
      return;
    }
    final wage = _wages[index];
    final wageId = (wage['id'] ?? '').toString();
    final teacherName = (wage['teacher_name'] ?? 'Faculty').toString();
    final deptName = (wage['department_name'] ?? 'General').toString();
    final netAmount = _toDouble(wage['net_amount']);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final txnId = 'TXN-PAY-$nowMs';
    final receiptNo = 'REC-PAY-${nowMs % 1000000}';
    final facultyProfile = _findFacultyProfileForWage(wage);
    final rawPrefs = facultyProfile?['payout_preferences'] is Map
        ? Map<String, dynamic>.from(facultyProfile!['payout_preferences'] as Map)
        : null;
    final payout = AdminFinanceScreen.resolveWagePayoutChannel(
      rawPrefs,
      fallbackHolder: teacherName,
    );
    final supabase = SupabaseService.instance;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _wages[index] = {
          ..._wages[index],
          'status': 'Disbursed',
          'transaction_id': txnId,
          'payment_method': payout.paymentMethod,
        };
        _transactions.insert(0, {
          'id': 'demo_p_$nowMs',
          'transaction_id': txnId,
          'student': '$teacherName (${wage['teacher_code']})',
          'user_name': teacherName,
          'department_name': deptName,
          'amount': netAmount,
          'amount_label': '৳ ${_formatMoney(netAmount)}',
          'method': payout.paymentMethod,
          'status': 'Paid',
          'type': 'teacher_wage',
        });
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Disbursed $teacherName via ${payout.label} ($txnId)',
          ),
        ),
      );
      return;
    }

    try {
      // 1. Insert payments row FIRST so teacher_wages.transaction_id FK succeeds.
      final payment = await supabase.createPayment({
        'transaction_id': txnId,
        'user_name': teacherName,
        if (SupabaseService.isValidUuid(wage['teacher_id']?.toString()))
          'user_id': wage['teacher_id'],
        'department_name': deptName.trim().isEmpty ? 'General' : deptName,
        'type': 'teacher_wage',
        'amount': netAmount,
        'payment_method': payout.paymentMethod,
        'status': 'Paid',
        'receipt_number': receiptNo,
      });

      final createdTxnId = (payment['transaction_id'] ?? txnId).toString();
      await supabase.updateTeacherWage(wageId, {
        'status': 'Disbursed',
        'transaction_id': createdTxnId,
        'payment_method': payout.paymentMethod,
        'disbursed_at': DateTime.now().toIso8601String(),
      });

      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.insertAuditLog({
        'category': 'Finance',
        'title': 'Disbursed Faculty Salary',
        'description':
            'Disbursed ৳${_formatMoney(netAmount)} to $teacherName via ${payout.label} ($createdTxnId)',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveFinance();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Disbursed $teacherName via ${payout.label} ($createdTxnId)',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Disbursement failed: $e')),
      );
    }
  }

  Future<void> _markInvoicePaid(int index) async {
    final inv = _invoices[index];
    if (!_isInvoiceInDeptScope(inv)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Department Admin can only settle department invoices.'),
        ),
      );
      return;
    }
    final id = (inv['id'] ?? '').toString();
    final total = _toDouble(inv['total_amount']);
    final due = _toDouble(inv['due_amount']);
    final settledAmount = due > 0 ? due : total;
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final nowIso = DateTime.now().toIso8601String();
        final stuProfileId = (inv['student_profile_id'] ?? '').toString();
        final deptId = (inv['department_id'] ??
                _profileDeptLookup[stuProfileId] ??
                AuthController.instance.user.departmentId ??
                '')
            .toString();
        final fallbackDept = _deptNameById[deptId] ??
            (AuthController.instance.user.department.trim().isNotEmpty
                ? AuthController.instance.user.department.trim()
                : AuthController.instance.user.departmentCode);
        final txnId = 'TR-$nowMs';
        final receiptNo = 'REC-INV-${nowMs % 1000000}';
        final paymentPayload = AdminFinanceScreen.buildInvoicePaymentPayload(
          invoice: inv,
          settledAmount: settledAmount,
          fallbackDepartmentName: fallbackDept,
          paymentMethod: 'Bank Transfer',
          transactionId: txnId,
          receiptNumber: receiptNo,
        );

        // Create payment row FIRST so failed payment writes never leave invoice Paid.
        final createdPayment = await supabase.createPayment(paymentPayload);
        final createdPaymentId = (createdPayment['id'] ?? '').toString();
        final createdTxnId =
            (createdPayment['transaction_id'] ?? txnId).toString();
        final createdReceipt =
            (createdPayment['receipt_number'] ?? receiptNo).toString();

        await supabase.updateStudentInvoice(id, {
          'status': 'Paid',
          'paid_amount': total,
          'due_amount': 0,
          'last_paid_at': nowIso,
          if (SupabaseService.isValidUuid(createdPaymentId))
            'payment_id': createdPaymentId,
          'transaction_id': createdTxnId,
          'receipt_number': createdReceipt,
        });

        final stuName = paymentPayload['user_name'];
        final term = paymentPayload['semester_name'];
        final actorUid =
            supabase.currentUser?.id ?? AuthController.instance.user.id;
        await supabase.insertAuditLog({
          'category': 'Finance',
          'title': 'Invoice Marked Paid',
          'description':
              'Settled invoice $id ($stuName • $term) for BDT ${settledAmount.toStringAsFixed(0)} ($createdTxnId).',
          if (SupabaseService.isValidUuid(actorUid)) 'actor_id': actorUid,
          'actor_name': AuthController.instance.user.name,
        });
        await _loadLiveFinance();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invoice update failed: $e')),
        );
      }
      return;
    }

    setState(() {
      _invoices[index] = {
        ..._invoices[index],
        'status': 'Paid',
        'paid_amount': total,
        'due_amount': 0.0,
      };
    });
  }

  @override
  void dispose() {
    _paymentsSub?.cancel();
    _wagesSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Campus Treasury & Finance'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            borderRadius: AppRadius.xl,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isDeptAdmin
                      ? '${AuthController.instance.user.departmentCode ?? 'Department'} Tuition Revenue'
                      : 'Total Tuition Revenue',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
                const SizedBox(height: 4),
                Text(
                  _revenueHeadline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _clearedHeadline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _outstandingHeadline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_isLoading) ...[
            const SizedBox(height: AppSpacing.sm),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: AppSpacing.md),

          // Segmented Toggle
          UcSegmentedTabs(
            tabs: const ['Treasury & Invoices', 'Faculty Payroll'],
            selectedIndex: _selectedTab,
            onSelected: (idx) => setState(() => _selectedTab = idx),
          ),
          const SizedBox(height: AppSpacing.lg),

          if (_selectedTab == 0) ...[
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                UcButton(
                  label: 'Record Payment',
                  icon: const Icon(Icons.add, size: 16),
                  height: 44,
                  onPressed: () => _openRecordPaymentSheet(colors),
                ),
                UcButton(
                  label: 'Export CSV',
                  icon: const Icon(Icons.download_outlined, size: 16),
                  variant: UcButtonVariant.outline,
                  height: 44,
                  onPressed: _exportCsv,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Recent Digital Gateway Transactions',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ..._transactions.map((txn) {
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: UcCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (txn['student'] ?? txn['user_name'] ?? 'User')
                                  .toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                            Text(
                              '${txn['transaction_id'] ?? txn['id']} • ${txn['method']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        (txn['amount_label'] ?? '৳ ${txn['amount']}').toString(),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.success,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            if (_invoices.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Student Tuition Invoices (${_invoices.length})',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              ...List.generate(_invoices.length, (idx) {
                final inv = _invoices[idx];
                final status = (inv['status'] ?? 'Pending').toString();
                final isPaid = status.toLowerCase() == 'paid';
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${inv['student_name'] ?? 'Student'} • ${inv['invoice_no'] ?? 'INV'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: colors.fg,
                                ),
                              ),
                              Text(
                                'Due: ৳ ${_formatMoney(_toDouble(inv['due_amount']))} / Total: ৳ ${_formatMoney(_toDouble(inv['total_amount']))}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (isPaid)
                          const UcBadge(
                            label: 'PAID',
                            variant: UcBadgeVariant.success,
                          )
                        else
                          UcButton(
                            label: 'Mark Paid',
                            height: 44,
                            variant: UcButtonVariant.outline,
                            onPressed: () => _markInvoicePaid(idx),
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ] else if (_isDeptAdmin) ...[
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lock_outline, color: colors.warning, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Super Admin Authority Required',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Campus-wide faculty payroll generation and salary disbursement are restricted to Central Super Administrators.',
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                ],
              ),
            ),
          ] else ...[
            UcButton(
              label: 'Generate Payroll',
              icon: const Icon(Icons.payments_outlined, size: 16),
              height: 44,
              width: double.infinity,
              onPressed: _generatePayroll,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Faculty Monthly Payroll Queue (${_wages.length})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (_wages.isEmpty)
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'No payroll entries generated yet.',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
              )
            else
              ...List.generate(_wages.length, (idx) {
                final w = _wages[idx];
                final status = (w['status'] ?? 'Pending').toString();
                final isDisbursed = status.toLowerCase() == 'disbursed';
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${w['teacher_name']} • ${w['month']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            UcBadge(
                              label: status.toUpperCase(),
                              variant: isDisbursed
                                  ? UcBadgeVariant.success
                                  : UcBadgeVariant.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Base: ৳${_formatMoney(_toDouble(w['base_amount']))} + Allow: ৳${_formatMoney(_toDouble(w['allowances']))} - Ded: ৳${_formatMoney(_toDouble(w['deductions']))}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: colors.fgMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Net Pay: ৳ ${_formatMoney(_toDouble(w['net_amount']))}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.brand,
                                ),
                              ),
                            ),
                            if (!isDisbursed)
                              UcButton(
                                label: 'Disburse',
                                height: 44,
                                onPressed: () => _disburseWage(idx),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ],
      ),
    );
  }
}

class _RecordPaymentSheet extends StatefulWidget {
  final AppColors colors;
  final bool isDeptAdmin;
  final String lockedDepartmentName;
  final ValueChanged<Map<String, dynamic>> onDemoSaved;
  final Future<void> Function() onLiveSaved;

  const _RecordPaymentSheet({
    required this.colors,
    this.isDeptAdmin = false,
    this.lockedDepartmentName = '',
    required this.onDemoSaved,
    required this.onLiveSaved,
  });

  @override
  State<_RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<_RecordPaymentSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  late final TextEditingController _deptCtrl;
  final TextEditingController _amountCtrl =
      TextEditingController();
  String _method = 'bKash';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _deptCtrl = TextEditingController(
      text: widget.isDeptAdmin ? widget.lockedDepartmentName : '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _deptCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final payer = _nameCtrl.text.trim();
    final amt = double.tryParse(_amountCtrl.text.trim());
    if (payer.isEmpty || amt == null || amt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter payer name and positive amount.')),
      );
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final txnId = 'TXN-$nowMs';
    final recNo = 'REC-${nowMs % 1000000}';
    final dept = widget.isDeptAdmin && widget.lockedDepartmentName.isNotEmpty
        ? widget.lockedDepartmentName
        : (_deptCtrl.text.trim().isEmpty
            ? 'General'
            : _deptCtrl.text.trim());

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      widget.onDemoSaved({
        'id': 'demo_p_$nowMs',
        'transaction_id': txnId,
        'student': payer,
        'user_name': payer,
        'department_name': dept,
        'amount': amt,
        'amount_label': '৳ ${_AdminFinanceScreenState._formatMoney(amt)}',
        'method': _method,
        'status': 'Paid',
        'type': 'student_fee',
      });
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() => _saving = true);
    try {
      await supabase.createPayment({
        'transaction_id': txnId,
        'user_name': payer,
        'department_name': dept,
        'semester_name': '1st Semester',
        'type': 'student_fee',
        'amount': amt,
        'payment_method': _method,
        'status': 'Paid',
        'receipt_number': recNo,
      });
      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.insertAuditLog({
        'category': 'Finance',
        'title': 'Recorded Manual Payment',
        'description': 'Recorded ৳${amt.toStringAsFixed(0)} from $payer ($txnId)',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onLiveSaved();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Record Treasury Payment',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _nameCtrl,
                decoration:
                    const InputDecoration(labelText: 'Student / Payer Name'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _deptCtrl,
                enabled: !widget.isDeptAdmin,
                decoration: InputDecoration(
                  labelText: widget.isDeptAdmin
                      ? 'Department (Locked to Scope)'
                      : 'Department',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount (BDT)'),
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _method,
                decoration: const InputDecoration(labelText: 'Payment Method'),
                items: const [
                  DropdownMenuItem(value: 'bKash', child: Text('bKash')),
                  DropdownMenuItem(value: 'Nagad', child: Text('Nagad')),
                  DropdownMenuItem(
                    value: 'Bank Transfer',
                    child: Text('Bank Transfer'),
                  ),
                  DropdownMenuItem(value: 'Card', child: Text('Card')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _method = v);
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Save Payment Receipt',
                width: double.infinity,
                isLoading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
