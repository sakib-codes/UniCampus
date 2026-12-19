import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_academic_id_card.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../auth/controllers/auth_controller.dart';
import 'moneybag_checkout_screen.dart';

class IdCardRequestScreen extends StatefulWidget {
  final UserProfile? userOverride;
  final List<IdCardRequestItem>? initialRequestsOverride;

  const IdCardRequestScreen({
    super.key,
    this.userOverride,
    this.initialRequestsOverride,
  });

  @override
  State<IdCardRequestScreen> createState() => _IdCardRequestScreenState();
}

class _IdCardRequestScreenState extends State<IdCardRequestScreen> {
  static const List<String> _reissueReasons = [
    'Lost / Misplaced',
    'Damaged / Broken',
    'Photo or Info Update',
    'Expired Card',
    'Stolen (GD Attached)',
  ];

  static const List<String> _paymentMethods = [
    'Moneybag',
    'bKash',
    'Nagad',
  ];

  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _trxCtrl = TextEditingController();

  bool _showFront = true;
  bool _loading = false;
  bool _submitting = false;
  bool _payingRequest = false;
  String? _error;

  String _selectedReason = _reissueReasons.first;
  String _selectedMethod = _paymentMethods.first;
  List<IdCardRequestItem> _requests = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _reqSub;
  RealtimeChannel? _pgChannel;
  bool _refreshing = false;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant IdCardRequestScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride ||
        widget.initialRequestsOverride != oldWidget.initialRequestsOverride) {
      _loadData();
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _trxCtrl.dispose();
    _reqSub?.cancel();
    final ch = _pgChannel;
    _pgChannel = null;
    if (ch != null) {
      unawaited(() async {
        try {
          await SupabaseService.instance.client?.removeChannel(ch);
        } catch (_) {}
      }());
    }
    super.dispose();
  }

  List<IdCardRequestItem> _sortRequests(List<IdCardRequestItem> items) {
    final sorted = List<IdCardRequestItem>.from(items);
    sorted.sort((a, b) {
      final ca = DateTime.tryParse(a.createdAt)?.millisecondsSinceEpoch ?? 0;
      final cb = DateTime.tryParse(b.createdAt)?.millisecondsSinceEpoch ?? 0;
      if (ca != cb) return cb.compareTo(ca);
      final ua = DateTime.tryParse(a.updatedAt)?.millisecondsSinceEpoch ?? 0;
      final ub = DateTime.tryParse(b.updatedAt)?.millisecondsSinceEpoch ?? 0;
      return ub.compareTo(ua);
    });
    return sorted;
  }

  Future<void> _refreshSilently() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || _refreshing) return;
    _refreshing = true;
    try {
      final uid = supabase.currentUser?.id ?? _user.id;
      final hasUuid = SupabaseService.isValidUuid(uid);
      final rows = await supabase.fetchIdCardRequests(
        userId: hasUuid ? uid : null,
        academicId: hasUuid ? null : _user.campusId,
      );
      if (!mounted) return;
      setState(() {
        _requests = _sortRequests(rows.map(IdCardRequestItem.fromSupabase).toList());
      });
    } catch (_) {
      // Keep current list on transient realtime refresh errors.
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _loadData() async {
    if (widget.initialRequestsOverride != null) {
      setState(() {
        _requests = _sortRequests(widget.initialRequestsOverride!);
      });
      return;
    }

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      setState(() {
        _requests = _sortRequests(MockData.idCardRequests);
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await supabase.fetchSystemSettings().catchError((_) => null);
      final uid = supabase.currentUser?.id ?? _user.id;
      final hasUuid = SupabaseService.isValidUuid(uid);
      final rows = await supabase.fetchIdCardRequests(
        userId: hasUuid ? uid : null,
        academicId: hasUuid ? null : _user.campusId,
      );
      if (!mounted) return;
      setState(() {
        _requests = _sortRequests(rows.map(IdCardRequestItem.fromSupabase).toList());
      });

      await _reqSub?.cancel();
      if (hasUuid) {
        _reqSub = supabase.streamIdCardRequests(userId: uid).listen((rows) {
          if (!mounted) return;
          setState(() {
            _requests =
                _sortRequests(rows.map(IdCardRequestItem.fromSupabase).toList());
          });
        }, onError: (e) {
          if (!mounted) return;
          setState(() => _error = 'ID card request sync error: $e');
        });
      }

      // Dedicated postgres_changes listener guarantees instant refresh even when
      // updates come from Web Admin or service-role payment settlement.
      final oldCh = _pgChannel;
      if (oldCh != null) {
        _pgChannel = null;
        await supabase.client?.removeChannel(oldCh).catchError((_) => '');
      }
      final client = supabase.client;
      if (client != null && hasUuid) {
        final channel = client
            .channel('id-card-status-$uid')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'id_card_requests',
              callback: (_) => unawaited(_refreshSilently()),
            )
            .subscribe();
        _pgChannel = channel;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Unable to load ID card requests: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _submitRequest({required bool isReissue}) async {
    if (_submitting) return;
    final supabase = SupabaseService.instance;
    final isLive = supabase.isLiveMode;
    final user = _user;
    final nowIso = DateTime.now().toIso8601String();
    final idSuffix =
        DateTime.now().millisecondsSinceEpoch.toString().substring(7);
    final reqId = 'IDC-${DateTime.now().year}-$idSuffix';

    final trx = _trxCtrl.text.trim();
    final String paymentStatus;
    final String status;
    final String? paymentTrxId;
    final String? paymentMethod;

    if (!isReissue) {
      paymentStatus = 'free';
      status = 'queued_for_print';
      paymentTrxId = null;
      paymentMethod = null;
    } else if (!isLive) {
      paymentStatus = 'paid';
      status = 'queued_for_print';
      paymentMethod = _selectedMethod;
      paymentTrxId = trx.isNotEmpty
          ? trx
          : '${_selectedMethod.toUpperCase()}-DEMO-$idSuffix';
    } else {
      // Live Mode: reissue requests must never self-mark paid/queued_for_print on client.
      paymentMethod = _selectedMethod;
      paymentStatus = 'pending';
      status = 'payment_pending';
      paymentTrxId = null;
    }

    final resolvedDeptCode = (user.departmentCode?.trim().isNotEmpty == true)
        ? user.departmentCode!.trim()
        : (user.department.trim().isNotEmpty ? user.department.trim() : 'GEN');
    final validThroughLabel = 'Dec ${DateTime.now().year + 1}';

    if (!isLive) {
      final created = IdCardRequestItem(
        id: reqId,
        userId: user.id,
        academicId: user.campusId,
        fullName: user.name,
        role: user.role.dbValue,
        departmentCode: resolvedDeptCode,
        departmentName: user.department,
        section: user.sectionName,
        semesterName: user.semesterName,
        designation: user.designation,
        phone: user.phone,
        emergencyPhone: user.emergencyPhone,
        bloodGroup: user.bloodGroup,
        photoUrl: user.avatarUrl,
        validThrough: validThroughLabel,
        requestType: isReissue ? 'reissue' : 'initial',
        reason: isReissue ? _selectedReason : 'First-Time Issuance',
        reasonNote:
            _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        feeAmount: isReissue ? 500 : 0,
        paymentStatus: paymentStatus,
        paymentMethod: paymentMethod,
        paymentTrxId: paymentTrxId,
        status: status,
        createdAt: nowIso,
        updatedAt: nowIso,
      );
      setState(() {
        _requests = [created, ..._requests];
      });
      _noteCtrl.clear();
      _trxCtrl.clear();
      AppHaptics.success();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isReissue
                ? 'Reissue request $reqId queued for print.'
                : 'Initial physical ID request $reqId queued for print.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final uid = supabase.currentUser?.id ?? user.id;
      final saved = await supabase.createIdCardRequest({
        'id': reqId,
        'user_id': uid,
        'academic_id': user.campusId,
        'full_name': user.name,
        'role': user.role == UserRole.teacher ? 'teacher' : 'student',
        'department_code': resolvedDeptCode,
        'department_name': user.department,
        if (user.sectionName != null) 'section': user.sectionName,
        if (user.semesterName != null) 'semester_name': user.semesterName,
        if (user.designation != null) 'designation': user.designation,
        if (user.phone != null) 'phone': user.phone,
        if (user.emergencyPhone != null) 'emergency_phone': user.emergencyPhone,
        if (user.bloodGroup != null) 'blood_group': user.bloodGroup,
        if (user.avatarUrl.isNotEmpty) 'photo_url': user.avatarUrl,
        'valid_through': validThroughLabel,
        'request_type': isReissue ? 'reissue' : 'initial',
        'reason': isReissue ? _selectedReason : 'First-Time Issuance',
        if (_noteCtrl.text.trim().isNotEmpty)
          'reason_note': _noteCtrl.text.trim(),
        'fee_amount': isReissue ? 500 : 0,
        'payment_status': paymentStatus,
        'payment_method': ?paymentMethod,
        'payment_trx_id': ?paymentTrxId,
        'status': status,
      });
      if (!mounted) return;
      final item = IdCardRequestItem.fromSupabase(saved);
      setState(() {
        _requests = [item, ..._requests];
      });
      _noteCtrl.clear();
      _trxCtrl.clear();
      AppHaptics.success();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('ID Card request ${item.id} submitted (${item.statusLabel}).'),
        ),
      );
      if (isReissue && _selectedMethod == 'Moneybag' && item.feeAmount > 0) {
        await _payViaMoneybag(item);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Request failed: $e');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final user = _user;
    final latest = _requests.isNotEmpty ? _requests.first : null;
    final isInitialEligible = _requests.isEmpty;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Digital & Print ID Card'),
        actions: [
          IconButton(
            tooltip: 'Flip Card',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.flip_outlined),
            onPressed: () {
              AppHaptics.selection();
              setState(() => _showFront = !_showFront);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const UcLoadingIndicator()
            : RefreshIndicator(
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_error != null) ...[
                        UcCard(
                          backgroundColor: colors.dangerSoft,
                          borderColor: colors.danger,
                          child: Row(
                            children: [
                              Icon(Icons.error_outline,
                                  size: 18, color: colors.danger),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                      fontSize: 12, color: colors.danger),
                                ),
                              ),
                              TextButton(
                                onPressed: _loadData,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      // Digital ID Front/Back Card (CR80 Portrait matching Web)
                      UcAcademicIdCard(
                        user: user,
                        showFront: _showFront,
                        validThroughOverride: latest?.validThrough,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      UcButton(
                        label: _showFront
                            ? 'Show Back (Blood Group & Emergency)'
                            : 'Show Front (QR Pass)',
                        height: 44,
                        width: double.infinity,
                        variant: UcButtonVariant.secondary,
                        icon: const Icon(Icons.sync_outlined, size: 18),
                        onPressed: () {
                          AppHaptics.selection();
                          setState(() => _showFront = !_showFront);
                        },
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Physical Card Status Step Tracker
                      if (latest != null) ...[
                        Text(
                          'Physical Print Status',
                          style: AppTypography.sectionHeader(context),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _buildStatusTracker(colors, latest),
                        if (_requests.length > 1) ...[
                          const SizedBox(height: AppSpacing.md),
                          _buildEarlierRequestsSection(
                            colors,
                            _requests.skip(1).toList(),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      // Request Action Panel
                      Text(
                        isInitialEligible
                            ? 'Request Physical ID Card'
                            : 'Request Replacement / Reissue',
                        style: AppTypography.sectionHeader(context),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      _buildRequestForm(colors, isInitialEligible),
                      const SizedBox(height: AppSpacing.xxl),
                    ],
                  ),
                ),
              ),
      ),
    );
  }


  Future<void> _payViaMoneybag(IdCardRequestItem req) async {
    if (_payingRequest) return;
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) return;
    setState(() {
      _payingRequest = true;
      _error = null;
    });
    try {
      final res = await supabase.initMoneybagCheckout(
        amount: req.feeAmount.toDouble(),
        invoiceNo: req.id,
        idCardRequestId: req.id,
        studentProfileId: _user.id,
        studentId: _user.studentId ?? _user.campusId,
        studentName: _user.name,
        studentEmail: _user.email,
        departmentName: _user.department,
        semesterName: _user.semesterName,
      );
      final redirectUrl =
          (res['redirectUrl'] ?? res['checkoutUrl'] ?? '').toString().trim();
      if (redirectUrl.isEmpty) {
        throw StateError('Moneybag checkout URL was not returned.');
      }
      if (!mounted) return;
      final canUseInAppWebView =
          !kIsWeb && (Platform.isAndroid || Platform.isIOS);
      if (canUseInAppWebView) {
        final outcome = await Navigator.of(context).push<MoneybagCheckoutResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => MoneybagCheckoutScreen(
              checkoutUrl: redirectUrl,
              invoiceNo: req.id,
              amountLabel: 'BDT ${req.feeAmount}',
            ),
          ),
        );
        if (!mounted) return;
        if (outcome != null) {
          if (outcome.isSuccess) {
            AppHaptics.success();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  outcome.reason == 'settlement_pending'
                      ? 'Payment received. Status will update shortly.'
                      : 'Payment verified! ${req.id} is queued for print.',
                ),
              ),
            );
          } else if (outcome.isCancelled) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Payment was cancelled.')),
            );
          } else {
            setState(() => _error = 'Moneybag payment failed. Please retry.');
          }
        }
        await _loadData();
      } else {
        final uri = Uri.tryParse(redirectUrl);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Unable to start Moneybag checkout: $e');
    } finally {
      if (mounted) setState(() => _payingRequest = false);
    }
  }

  String _formatShortDate(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ap = dt.hour >= 12 ? 'PM' : 'AM';
    return '${months[dt.month - 1]} ${dt.day}, $h:$m $ap';
  }

  String _stepSubtitle(String step, IdCardRequestItem req) {
    switch (step) {
      case 'payment_pending':
        return req.paymentStatus == 'pending'
            ? 'Complete or verify BDT ${req.feeAmount} fee to start printing.'
            : 'Replacement fee submitted for review.';
      case 'queued_for_print':
        return 'Approved and waiting in the Registrar print queue.';
      case 'printing':
        return 'Your physical RFID card is being printed and encoded.';
      case 'ready_for_pickup':
        return 'Ready for collection at the Registrar / ID Card desk.';
      case 'collected':
        return 'Card handed over and marked collected.';
      default:
        return '';
    }
  }

  IconData _stepIcon(String step) {
    switch (step) {
      case 'payment_pending':
        return Icons.payments_outlined;
      case 'queued_for_print':
        return Icons.schedule_rounded;
      case 'printing':
        return Icons.print_outlined;
      case 'ready_for_pickup':
        return Icons.inventory_2_outlined;
      case 'collected':
        return Icons.verified_outlined;
      default:
        return Icons.circle_outlined;
    }
  }

  String _stepTitle(String step) {
    switch (step) {
      case 'payment_pending':
        return 'Payment Pending';
      case 'queued_for_print':
        return 'Queued for Print';
      case 'printing':
        return 'Printing';
      case 'ready_for_pickup':
        return 'Ready for Pickup';
      case 'collected':
        return 'Collected';
      default:
        return step;
    }
  }

  Widget _buildStatusTracker(AppColors colors, IdCardRequestItem req) {
    final isFreeInitial = req.requestType == 'initial' &&
        req.feeAmount == 0 &&
        req.status != 'payment_pending';
    final steps = isFreeInitial
        ? const [
            'queued_for_print',
            'printing',
            'ready_for_pickup',
            'collected',
          ]
        : IdCardRequestItem.allowedStatuses;
    final currentIdx = steps.indexOf(req.status);
    final isLive = SupabaseService.instance.isLiveMode;
    final updatedLabel = _formatShortDate(req.updatedAt);

    final paymentBadgeLabel = req.paymentStatus == 'free'
        ? 'FREE'
        : req.paymentStatus == 'pending'
            ? 'PENDING • BDT ${req.feeAmount}'
            : 'PAID • BDT ${req.feeAmount}';
    final paymentBadgeVariant = req.paymentStatus == 'paid'
        ? UcBadgeVariant.success
        : req.paymentStatus == 'pending'
            ? UcBadgeVariant.warning
            : UcBadgeVariant.neutral;

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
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
                      req.id,
                      style: AppTypography.monospace(context, color: colors.brand),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        UcBadge(
                          label: req.statusLabel.toUpperCase(),
                          variant: req.status == 'collected' ||
                                  req.status == 'ready_for_pickup'
                              ? UcBadgeVariant.success
                              : (req.status == 'payment_pending'
                                  ? UcBadgeVariant.warning
                                  : UcBadgeVariant.brand),
                        ),
                        UcBadge(
                          label: paymentBadgeLabel,
                          variant: paymentBadgeVariant,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh Status',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 20,
                  color: colors.fgMuted,
                ),
                onPressed: _refreshing ? null : _refreshSilently,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Reason: ${req.reason}'
            '${updatedLabel.isNotEmpty ? ' · Updated $updatedLabel' : ''}',
            style: AppTypography.metadata(context),
          ),
          if (req.reasonNote != null && req.reasonNote!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Note: ${req.reasonNote!.trim()}',
              style: TextStyle(fontSize: 12, color: colors.fgMuted),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Divider(height: 1, thickness: 1, color: colors.line),
          const SizedBox(height: AppSpacing.md),

          // Connected Vertical Timeline Stepper
          for (var i = 0; i < steps.length; i++)
            Builder(
              builder: (context) {
                final step = steps[i];
                final isLast = i == steps.length - 1;
                final isDone = currentIdx > i ||
                    (req.status == 'collected' && i == currentIdx);
                final isCurrent = !isDone && currentIdx == i;
                final nodeBg = isDone
                    ? colors.success
                    : isCurrent
                        ? colors.brandSoft
                        : colors.surface2;
                final nodeBorder = isDone
                    ? colors.success
                    : isCurrent
                        ? colors.brand
                        : colors.line;
                final connectorColor = isDone ? colors.success : colors.line;

                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 28,
                        child: Column(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: nodeBg,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: nodeBorder,
                                  width: isCurrent ? 2.0 : 1.0,
                                ),
                              ),
                              child: Center(
                                child: isDone
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                        color: Colors.white,
                                      )
                                    : isCurrent
                                        ? Icon(
                                            _stepIcon(step),
                                            size: 14,
                                            color: colors.brand,
                                          )
                                        : Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              color: colors.fgSubtle,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                              ),
                            ),
                            if (!isLast)
                              Expanded(
                                child: Container(
                                  width: 2,
                                  margin: const EdgeInsets.symmetric(vertical: 3),
                                  color: connectorColor,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: isLast ? 2 : 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      _stepTitle(step),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: (isDone || isCurrent)
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: (isDone || isCurrent)
                                            ? colors.fg
                                            : colors.fgMuted,
                                      ),
                                    ),
                                  ),
                                  if (isCurrent) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.brandSoft,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        'Current',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: colors.brand,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _stepSubtitle(step, req),
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.35,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

          if (isLive && req.status == 'payment_pending' && req.feeAmount > 0) ...[
            const SizedBox(height: AppSpacing.md),
            UcButton(
              label: 'Pay BDT ${req.feeAmount} via Moneybag',
              width: double.infinity,
              isLoading: _payingRequest,
              icon: const Icon(Icons.lock_outline_rounded, size: 17),
              onPressed: _payingRequest ? null : () => _payViaMoneybag(req),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEarlierRequestsSection(
    AppColors colors,
    List<IdCardRequestItem> earlier,
  ) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Earlier Requests',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < earlier.length; i++) ...[
            if (i > 0) Divider(height: 16, thickness: 1, color: colors.line),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        earlier[i].id,
                        style: AppTypography.monospace(
                          context,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${earlier[i].requestType == 'reissue' ? 'Reissue' : 'First Issue'} · ${earlier[i].reason}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                UcBadge(
                  label: earlier[i].statusLabel.toUpperCase(),
                  variant: earlier[i].status == 'collected' ||
                          earlier[i].status == 'ready_for_pickup'
                      ? UcBadgeVariant.success
                      : earlier[i].status == 'payment_pending'
                          ? UcBadgeVariant.warning
                          : UcBadgeVariant.brand,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRequestForm(AppColors colors, bool isInitialEligible) {
    final isLive = SupabaseService.instance.isLiveMode;
    return UcCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isInitialEligible) ...[
            Text(
              'First-time physical RFID student ID card issuance is complimentary (BDT 0).',
              style: AppTypography.body(context),
            ),
            const SizedBox(height: AppSpacing.md),
            UcButton(
              label: 'Issue Physical ID Card (Free)',
              width: double.infinity,
              isLoading: _submitting,
              icon: const Icon(Icons.credit_card_outlined, size: 18),
              onPressed: () => _submitRequest(isReissue: false),
            ),
          ] else ...[
            Text(
              'Reissuing a lost, damaged, or updated physical card carries a BDT 500 replacement fee.',
              style: AppTypography.metadata(context),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              initialValue: _selectedReason,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Reissue Reason',
                border: OutlineInputBorder(),
              ),
              items: _reissueReasons
                  .map(
                    (r) => DropdownMenuItem<String>(
                      value: r,
                      child: Text(r, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selectedReason = v);
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Supporting Note / GD Reference (Optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Payment Method (BDT 500)',
              style: AppTypography.cardTitle(context),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: _paymentMethods.map((m) {
                return ChoiceChip(
                  label: Text(m),
                  selected: _selectedMethod == m,
                  onSelected: (_) {
                    AppHaptics.selection();
                    setState(() => _selectedMethod = m);
                  },
                );
              }).toList(),
            ),
            if (isLive) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: AppRadius.roundedSm,
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: colors.brand),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Live Mode reissue requests start as Payment Pending and are queued for print after gateway or Accounts verification.',
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            UcButton(
              label: 'Request Reissue (BDT 500)',
              width: double.infinity,
              isLoading: _submitting,
              icon: const Icon(Icons.print_outlined, size: 18),
              onPressed: () => _submitRequest(isReissue: true),
            ),
          ],
        ],
      ),
    );
  }
}
