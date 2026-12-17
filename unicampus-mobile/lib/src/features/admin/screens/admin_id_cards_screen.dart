import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';

class AdminIdCardsScreen extends StatefulWidget {
  final List<IdCardRequestItem>? initialRequestsOverride;

  const AdminIdCardsScreen({
    super.key,
    this.initialRequestsOverride,
  });

  @override
  State<AdminIdCardsScreen> createState() => _AdminIdCardsScreenState();
}

class _AdminIdCardsScreenState extends State<AdminIdCardsScreen> {
  static const List<({String key, String label})> _filters = [
    (key: 'all', label: 'All'),
    (key: 'queued_for_print', label: 'Queued'),
    (key: 'printing', label: 'Printing'),
    (key: 'ready_for_pickup', label: 'Ready'),
    (key: 'collected', label: 'Collected'),
    (key: 'payment_pending', label: 'Pay Pending'),
  ];

  final TextEditingController _searchCtrl = TextEditingController();
  List<IdCardRequestItem> _requests = [];
  int _selectedFilterIdx = 0;
  String _search = '';
  bool _isLoading = false;
  bool _isUpdating = false;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  bool get _isDeptAdmin {
    final u = AuthController.instance.user;
    return u.adminRole?.trim().toLowerCase() == 'dept_admin' &&
        ((u.departmentId ?? '').isNotEmpty ||
            (u.departmentCode ?? '').trim().isNotEmpty ||
            u.department.trim().isNotEmpty);
  }

  bool _matchesDeptRequest(IdCardRequestItem r) {
    if (!_isDeptAdmin) return true;
    final u = AuthController.instance.user;
    final scopedCode = (u.departmentCode ?? '').trim().toLowerCase();
    final scopedName = u.department.trim().toLowerCase();
    final rCode = r.departmentCode.trim().toLowerCase();
    final rName = r.departmentName.trim().toLowerCase();
    final matchesCode = scopedCode.isNotEmpty && rCode == scopedCode;
    final matchesName = scopedName.isNotEmpty && rName == scopedName;
    return matchesCode || matchesName;
  }

  @override
  void initState() {
    super.initState();
    final supabase = SupabaseService.instance;
    if (widget.initialRequestsOverride != null) {
      _requests = List<IdCardRequestItem>.from(widget.initialRequestsOverride!);
    } else if (!supabase.isLiveMode) {
      _requests = List<IdCardRequestItem>.from(MockData.adminIdCardQueueDemo);
    } else {
      _requests = [];
      _initLive();
    }
  }

  Future<void> _initLive() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _sub?.cancel();
    _sub = supabase.streamIdCardRequests().listen((rows) {
      if (!mounted) return;
      final parsed = rows.map(IdCardRequestItem.fromSupabase).toList();
      setState(() {
        _requests = _isDeptAdmin
            ? parsed.where(_matchesDeptRequest).toList()
            : parsed;
      });
    }, onError: (_) {});

    await _loadLiveData();
  }

  Future<void> _loadLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      final rows = await supabase.fetchIdCardRequests(
        departmentCode: _isDeptAdmin
            ? AuthController.instance.user.departmentCode
            : null,
      );
      if (!mounted) return;
      final parsed = rows.map(IdCardRequestItem.fromSupabase).toList();
      setState(() {
        _requests = _isDeptAdmin
            ? parsed.where(_matchesDeptRequest).toList()
            : parsed;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _updateStatus(IdCardRequestItem req, String nextStatus) async {
    if (!IdCardRequestItem.allowedStatuses.contains(nextStatus)) return;
    if (!_matchesDeptRequest(req)) return;
    final actorName = AuthController.instance.user.name;
    final supabase = SupabaseService.instance;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _requests = _requests.map((r) {
          if (r.id != req.id) return r;
          return IdCardRequestItem(
            id: r.id,
            userId: r.userId,
            academicId: r.academicId,
            fullName: r.fullName,
            role: r.role,
            departmentCode: r.departmentCode,
            departmentName: r.departmentName,
            section: r.section,
            semesterName: r.semesterName,
            designation: r.designation,
            phone: r.phone,
            emergencyPhone: r.emergencyPhone,
            bloodGroup: r.bloodGroup,
            photoUrl: r.photoUrl,
            validThrough: r.validThrough,
            requestType: r.requestType,
            reason: r.reason,
            reasonNote: r.reasonNote,
            feeAmount: r.feeAmount,
            paymentStatus: r.paymentStatus,
            paymentMethod: r.paymentMethod,
            paymentTrxId: r.paymentTrxId,
            status: nextStatus,
            handledBy: actorName,
            createdAt: r.createdAt,
            updatedAt: DateTime.now().toUtc().toIso8601String(),
          );
        }).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${req.id} updated to $nextStatus.')),
      );
      return;
    }

    setState(() => _isUpdating = true);
    try {
      await supabase.updateIdCardRequestStatus(
        requestId: req.id,
        status: nextStatus,
        handledBy: actorName,
      );
      await supabase.insertAuditLog({
        'category': 'Snapshot',
        'title': 'ID Card Status Updated (${req.id})',
        'description':
            '${req.fullName} (${req.academicId}) marked $nextStatus.',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': actorName,
      });
      await _loadLiveData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update ID request: $e')),
      );
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  ({String label, String nextStatus})? _quickNextAction(String status) {
    switch (status) {
      case 'queued_for_print':
        return (label: 'Start Print', nextStatus: 'printing');
      case 'printing':
        return (label: 'Mark Ready', nextStatus: 'ready_for_pickup');
      case 'ready_for_pickup':
        return (label: 'Mark Collected', nextStatus: 'collected');
      default:
        return null;
    }
  }

  UcBadgeVariant _badgeVariant(String status) {
    switch (status) {
      case 'collected':
      case 'ready_for_pickup':
        return UcBadgeVariant.success;
      case 'printing':
        return UcBadgeVariant.brand;
      case 'payment_pending':
        return UcBadgeVariant.warning;
      case 'queued_for_print':
      default:
        return UcBadgeVariant.neutral;
    }
  }

  void _openPreviewSheet(IdCardRequestItem req) {
    final colors = context.appColors;
    var selectedStatus =
        IdCardRequestItem.allowedStatuses.contains(req.status)
            ? req.status
            : 'queued_for_print';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xl,
                  AppSpacing.xl,
                  MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.xl,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Digital & Print ID Card Preview',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: colors.brand, width: 1.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        req.fullName,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: colors.fg,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${req.academicId} • ${req.departmentCode}',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: colors.brand,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${req.role.toUpperCase()} • ${req.semesterName ?? req.designation ?? req.departmentName}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.fgMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.sm),
                                  ),
                                  child: QrImageView(
                                    data:
                                        'UNICAMPUS:ID:${req.academicId}:${req.id}',
                                    size: 72,
                                    padding: EdgeInsets.zero,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 20),
                            Wrap(
                              spacing: AppSpacing.lg,
                              runSpacing: 4,
                              children: [
                                Text(
                                  'Blood: ${req.bloodGroup ?? '—'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fg,
                                  ),
                                ),
                                Text(
                                  'Emergency: ${req.emergencyPhone ?? '—'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fg,
                                  ),
                                ),
                                Text(
                                  'Valid: ${req.validThrough ?? 'Dec 2027'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fg,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: selectedStatus,
                        decoration: const InputDecoration(
                          labelText: 'Update Fulfillment Status',
                        ),
                        items: IdCardRequestItem.allowedStatuses
                            .map(
                              (st) => DropdownMenuItem<String>(
                                value: st,
                                child: Text(st.replaceAll('_', ' ').toUpperCase()),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setSheetState(() => selectedStatus = v);
                          }
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      UcButton(
                        label: 'Save Status',
                        width: double.infinity,
                        height: 48,
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _updateStatus(req, selectedStatus);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final activeFilter = _filters[_selectedFilterIdx].key;
    final q = _search.trim().toLowerCase();

    final filtered = _requests.where((r) {
      if (!_matchesDeptRequest(r)) return false;
      if (activeFilter != 'all' && r.status != activeFilter) return false;
      if (q.isEmpty) return true;
      return r.fullName.toLowerCase().contains(q) ||
          r.academicId.toLowerCase().contains(q) ||
          r.departmentCode.toLowerCase().contains(q) ||
          r.id.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('ID Card Print Queue'),
        actions: [
          IconButton(
            tooltip: 'Refresh ID Card Queue',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading
                ? null
                : () {
                    if (SupabaseService.instance.isLiveMode) {
                      _loadLiveData();
                    } else {
                      setState(() {});
                    }
                  },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_isLoading || _isUpdating)
              const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: UcSearchInput(
                controller: _searchCtrl,
                hintText: 'Search name, academic ID, or dept...',
                onChanged: (v) => setState(() => _search = v),
                onClear: () {
                  _searchCtrl.clear();
                  setState(() => _search = '');
                },
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                itemCount: _filters.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: AppSpacing.sm),
                itemBuilder: (context, idx) {
                  final f = _filters[idx];
                  final selected = idx == _selectedFilterIdx;
                  return Material(
                    color: selected ? colors.brand : colors.surface2,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      onTap: () => setState(() => _selectedFilterIdx = idx),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: selected
                              ? null
                              : Border.all(color: colors.line),
                        ),
                        child: Text(
                          f.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? Colors.white : colors.fgMuted,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: filtered.isEmpty
                  ? const UcEmptyState(
                      icon: Icons.badge_outlined,
                      title: 'No ID card print requests yet',
                      subtitle:
                          'Student and faculty physical RFID print/reissue requests appear here.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      itemCount: filtered.length,
                      itemBuilder: (context, idx) {
                        final req = filtered[idx];
                        final quick = _quickNextAction(req.status);
                        final payLabel = req.feeAmount <= 0
                            ? 'Free'
                            : 'Paid BDT ${req.feeAmount} (${req.paymentMethod ?? 'Online'})${req.paymentTrxId != null ? ' • ${req.paymentTrxId}' : ''}';

                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: UcCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        req.fullName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: colors.fg,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    UcBadge(
                                      label: req.statusLabel,
                                      variant: _badgeVariant(req.status),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${req.id} • ${req.academicId} • ${req.departmentCode} • ${req.role}',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${req.requestType == 'reissue' ? 'Reissue' : 'Initial'} · ${req.reason}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.fg,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  payLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.brand,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.sm,
                                  children: [
                                    if (quick != null)
                                      UcButton(
                                        label: quick.label,
                                        height: 44,
                                        onPressed: () => _updateStatus(
                                          req,
                                          quick.nextStatus,
                                        ),
                                      ),
                                    UcButton(
                                      label: 'Preview Card',
                                      height: 44,
                                      variant: UcButtonVariant.outline,
                                      onPressed: () => _openPreviewSheet(req),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
