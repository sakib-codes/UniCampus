import 'dart:async';
import '../../../widgets/common/uc_loading_indicator.dart';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../auth/controllers/auth_controller.dart';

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
    'bKash',
    'Nagad',
    'SSLCommerz',
  ];

  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _trxCtrl = TextEditingController();

  bool _showFront = true;
  bool _loading = false;
  bool _submitting = false;
  String? _error;

  String _selectedReason = _reissueReasons.first;
  String _selectedMethod = _paymentMethods.first;
  List<IdCardRequestItem> _requests = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _reqSub;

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
    super.dispose();
  }

  Future<void> _loadData() async {
    if (widget.initialRequestsOverride != null) {
      setState(() {
        _requests =
            List<IdCardRequestItem>.from(widget.initialRequestsOverride!);
      });
      return;
    }

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      setState(() {
        _requests = List<IdCardRequestItem>.from(MockData.idCardRequests);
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
      final rows = await supabase.fetchIdCardRequests(
        userId: SupabaseService.isValidUuid(uid) ? uid : null,
        academicId: _user.campusId,
      );
      if (!mounted) return;
      setState(() {
        _requests = rows.map(IdCardRequestItem.fromSupabase).toList();
      });

      await _reqSub?.cancel();
      if (SupabaseService.isValidUuid(uid)) {
        _reqSub = supabase.streamIdCardRequests(userId: uid).listen((rows) {
          if (!mounted) return;
          setState(() {
            _requests = rows.map(IdCardRequestItem.fromSupabase).toList();
          });
        }, onError: (e) {
          if (!mounted) return;
          setState(() => _error = 'ID card request sync error: $e');
        });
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
                      // Digital ID Front/Back Card
                      _buildDigitalIdCard(colors, user, latest),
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

  Widget _buildDigitalIdCard(
    AppColors colors,
    UserProfile user,
    IdCardRequestItem? latest,
  ) {
    final termParts = [
      if (user.semesterName?.trim().isNotEmpty == true)
        user.semesterName!.trim(),
      if (user.sectionName?.trim().isNotEmpty == true) user.sectionName!.trim(),
    ];
    final termDisplay = termParts.isNotEmpty ? termParts.join(' • ') : 'Not set';

    return UcCard(
      borderRadius: AppRadius.xl,
      borderColor: colors.brand.withValues(alpha: 0.35),
      child: _showFront
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    UcBadge(
                      label:
                          SupabaseService.instance.institutionName.toUpperCase(),
                      variant: UcBadgeVariant.brand,
                    ),
                    UcBadge(
                      label: user.role.badgeLabel,
                      variant: UcBadgeVariant.success,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  user.name.isNotEmpty ? user.name : 'Campus Member',
                  style: AppTypography.screenTitle(context),
                ),
                const SizedBox(height: 2),
                Text(
                  user.department.isNotEmpty
                      ? user.department
                      : (user.departmentCode ?? '—'),
                  style: AppTypography.metadata(context),
                ),
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface2,
                    borderRadius: AppRadius.roundedSm,
                    border: Border.all(color: colors.line),
                  ),
                  child: Text(
                    'ID: ${user.campusId.isNotEmpty ? user.campusId : '—'}',
                    style: AppTypography.monospace(
                      context,
                      color: colors.brand,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: AppRadius.roundedMd,
                      border: Border.all(color: colors.line),
                    ),
                    child: QrImageView(
                      data: 'UNICAMPUS:ID:${user.campusId}:${user.id}',
                      version: QrVersions.auto,
                      size: 124,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const UcBadge(
                  label: 'EMERGENCY & LIBRARY DETAILS',
                  variant: UcBadgeVariant.brand,
                ),
                const SizedBox(height: AppSpacing.md),
                _detailRow(
                  colors,
                  'Blood Group',
                  (user.bloodGroup?.trim().isNotEmpty == true)
                      ? user.bloodGroup!.trim()
                      : 'Not set',
                ),
                const SizedBox(height: 6),
                _detailRow(
                  colors,
                  'Emergency Phone',
                  user.emergencyPhone ?? user.phone ?? 'Not provided',
                ),
                const SizedBox(height: 6),
                _detailRow(
                  colors,
                  user.role == UserRole.teacher
                      ? 'Designation'
                      : 'Semester / Section',
                  user.role == UserRole.teacher
                      ? (user.designation ?? 'Faculty Member')
                      : termDisplay,
                ),
                const SizedBox(height: 6),
                _detailRow(
                  colors,
                  'Valid Through',
                  latest?.validThrough ?? 'Active Enrollment',
                ),
                const SizedBox(height: AppSpacing.md),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: colors.surface2,
                    borderRadius: AppRadius.roundedSm,
                    border: Border.all(color: colors.line),
                  ),
                  child: Text(
                    '*LIB-${user.campusId.isNotEmpty ? user.campusId : '—'}*',
                    textAlign: TextAlign.center,
                    style: AppTypography.monospace(context),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _detailRow(AppColors colors, String label, String value) {
    return Row(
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

  Widget _buildStatusTracker(AppColors colors, IdCardRequestItem req) {
    final currentIdx = IdCardRequestItem.allowedStatuses.indexOf(req.status);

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
                req.id,
                style: AppTypography.monospace(context, color: colors.brand),
              ),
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
                label: req.feeAmount == 0 ? 'FREE' : 'BDT ${req.feeAmount}',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Reason: ${req.reason}',
            style: AppTypography.metadata(context),
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < IdCardRequestItem.allowedStatuses.length; i++) ...[
            Builder(
              builder: (context) {
                final step = IdCardRequestItem.allowedStatuses[i];
                final done = currentIdx >= i;
                final label = IdCardRequestItem(
                  id: '',
                  userId: '',
                  academicId: '',
                  fullName: '',
                  role: 'student',
                  departmentCode: '',
                  departmentName: '',
                  requestType: 'initial',
                  reason: '',
                  feeAmount: 0,
                  paymentStatus: 'free',
                  status: step,
                  createdAt: '',
                  updatedAt: '',
                ).statusLabel;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(
                        done
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 18,
                        color: done ? colors.success : colors.fgSubtle,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: done ? FontWeight.w600 : FontWeight.w400,
                            color: done ? colors.fg : colors.fgMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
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
