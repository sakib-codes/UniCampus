import 'dart:async';
import '../../../widgets/common/uc_loading_indicator.dart';

import 'package:material_ui/material_ui.dart';
import '../../../core/models/system_config.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';
import '../widgets/admin_registration_review_screen.dart';

class AdminUsersScreen extends StatefulWidget {
  final bool embedded;

  /// Allows Dashboard and other admin screens to deep-link into a specific
  /// filter tab (e.g., `1` for Pending Approvals).
  static final ValueNotifier<int?> requestedFilterTab = ValueNotifier<int?>(null);

  const AdminUsersScreen({super.key, this.embedded = false});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _selectedFilter = 0;
  final List<String> _filters = const [
    'All Users',
    'Pending Approvals',
    'Students',
    'Faculty',
  ];

  late List<Map<String, dynamic>> _users;
  List<Map<String, dynamic>> _departments = const [];
  bool _isLoading = false;
  StreamSubscription<List<Map<String, dynamic>>>? _profilesSub;

  @override
  void initState() {
    super.initState();
    _users = [];
    AdminUsersScreen.requestedFilterTab.addListener(_consumeRequestedTab);
    _consumeRequestedTab();

    if (SupabaseService.instance.isLiveMode) {
      _initLiveUsers();
    }
  }

  void _consumeRequestedTab() {
    final tab = AdminUsersScreen.requestedFilterTab.value;
    if (tab == null) return;
    AdminUsersScreen.requestedFilterTab.value = null;
    if (tab >= 0 && tab < _filters.length && mounted) {
      setState(() => _selectedFilter = tab);
    }
  }

  Future<void> _initLiveUsers() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _profilesSub?.cancel();
    _profilesSub = supabase.streamAllProfiles().listen((_) {
      if (mounted) _loadLiveUsers();
    }, onError: (_) {});

    await _loadLiveUsers();
  }

  Future<void> _loadLiveUsers() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        supabase.fetchAllProfiles(),
        supabase.fetchDepartments(),
      ]);
      if (!mounted) return;
      final profiles = results[0];
      final depts = results[1];

      final deptById = <String, Map<String, dynamic>>{
        for (final d in depts)
          if (d['id'] != null) d['id'].toString(): d,
      };

      final normalized = profiles.map((row) {
        final rawRole = (row['role'] ?? 'student').toString().toLowerCase();
        final roleLabel = rawRole == 'teacher' || rawRole == 'faculty'
            ? 'FACULTY'
            : (rawRole == 'admin' ? 'ADMIN' : 'STUDENT');
        final statusRaw = (row['account_status'] ?? 'pending').toString().toUpperCase();
        final deptId = (row['department_id'] ?? '').toString();
        final deptMap = row['departments'] is Map
            ? Map<String, dynamic>.from(row['departments'] as Map)
            : deptById[deptId];
        final deptCode = (deptMap?['code'] ?? 'GEN').toString();
        final deptName = (deptMap?['name'] ?? '').toString();
        final semMap = row['semesters'] is Map
            ? Map<String, dynamic>.from(row['semesters'] as Map)
            : null;
        final progMap = row['academic_programs'] is Map
            ? Map<String, dynamic>.from(row['academic_programs'] as Map)
            : null;
        final academicId = (row['student_id'] ??
                row['teacher_code'] ??
                row['id']?.toString().substring(0, 8) ??
                '--')
            .toString();

        return <String, dynamic>{
          'id': (row['id'] ?? '').toString(),
          'name': (row['full_name'] ?? 'UniCampus User').toString(),
          'academic_id': academicId,
          'role': roleLabel,
          'dept': deptCode,
          'department_id': deptId,
          'department_name': deptName,
          'semester_name': (semMap?['name'] ?? '').toString(),
          'program_name': (progMap?['name'] ?? '').toString(),
          'avatar_url': (row['avatar_url'] ?? '').toString(),
          'phone': (row['phone'] ?? '').toString(),
          'created_at': (row['created_at'] ?? '').toString(),
          'rejection_reason': (row['rejection_reason'] ?? '').toString(),
          'status': statusRaw,
          'email': (row['email'] ?? '').toString(),
          'designation': row['designation']?.toString(),
          'base_salary': row['base_salary'],
          'academic_hold': row['academic_hold'] == true,
          'financial_hold': row['financial_hold'] == true,
          'hold_reason': (row['hold_reason'] ?? '').toString(),
          'student_id': row['student_id'],
          'teacher_code': row['teacher_code'],
          'raw': row,
        };
      }).toList();

      setState(() {
        _users = normalized;
        if (depts.isNotEmpty) {
          _departments = depts;
        }
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool get _isDeptAdmin {
    final u = AuthController.instance.user;
    return u.adminRole?.trim().toLowerCase() == 'dept_admin' &&
        (u.departmentId ?? '').isNotEmpty;
  }

  String get _scopedDeptId => AuthController.instance.user.departmentId ?? '';

  List<Map<String, dynamic>> get _filteredUsers {
    final query = _searchCtrl.text.trim().toLowerCase();
    final isDeptAdmin = _isDeptAdmin;
    final scopedDeptId = _scopedDeptId;
    return _users.where((u) {
      final status = (u['status'] ?? '').toString().toUpperCase();
      final role = (u['role'] ?? '').toString().toUpperCase();
      final deptId = (u['department_id'] ?? '').toString();
      if (isDeptAdmin) {
        if (role == 'ADMIN') return false;
        if (deptId != scopedDeptId) return false;
      }
      if (_selectedFilter == 1 && status != 'PENDING') return false;
      if (_selectedFilter == 2 && role != 'STUDENT') return false;
      if (_selectedFilter == 3 && role != 'FACULTY') return false;
      if (query.isNotEmpty) {
        final hay =
            '${u['name']} ${u['academic_id']} ${u['email'] ?? ''} ${u['dept']} $role'
                .toLowerCase();
        if (!hay.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  bool _canManageUser(Map<String, dynamic> user) {
    if (!_isDeptAdmin) return true;
    final role = (user['role'] ?? '').toString().toUpperCase();
    final deptId = (user['department_id'] ?? '').toString();
    return role != 'ADMIN' && deptId == _scopedDeptId;
  }

  Future<bool> _approveUser(Map<String, dynamic> user) async {
    if (!_canManageUser(user)) return false;
    final uid = (user['id'] ?? '').toString();
    final name = (user['name'] ?? 'User').toString();
    final roleStr = (user['role'] ?? 'STUDENT').toString().toUpperCase();
    final isFaculty = roleStr == 'FACULTY';
    final deptCode = (user['dept'] ?? 'CSE').toString();
    final supabase = SupabaseService.instance;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        final idx = _users.indexWhere((u) => u['id'] == uid);
        if (idx >= 0) {
          _users[idx] = {..._users[idx], 'status': 'ACTIVE'};
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Approved $name')),
      );
      return true;
    }

    try {
      final currentAcademicId =
          (isFaculty ? user['teacher_code'] : user['student_id'])?.toString() ??
              '';
      var resolvedId = currentAcademicId;
      if (resolvedId.isEmpty || resolvedId.startsWith('PENDING-')) {
        resolvedId = await supabase.generateAcademicId(
          role: isFaculty ? 'teacher' : 'student',
          deptCode: deptCode,
        );
      }
      final adminUid = supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.updateProfile(
        uid,
        {
          'is_approved': true,
          'account_status': 'active',
          'reviewed_at': DateTime.now().toIso8601String(),
          if (SupabaseService.isValidUuid(adminUid)) 'reviewed_by': adminUid,
          if (!isFaculty) 'student_id': resolvedId,
          if (isFaculty) 'teacher_code': resolvedId,
        },
        isAdmin: true,
      );
      await supabase.insertAuditLog({
        'category': 'Access',
        'title': 'Approved User Account',
        'description': 'Approved $name ($resolvedId) as $roleStr',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveUsers();
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Approved $name ($resolvedId)')),
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Approval failed: $e')),
      );
      return false;
    }
  }

  Future<bool> _rejectUser(Map<String, dynamic> user, String reason) async {
    if (!_canManageUser(user)) return false;
    final uid = (user['id'] ?? '').toString();
    final name = (user['name'] ?? 'User').toString();
    final roleStr = (user['role'] ?? 'STUDENT').toString().toUpperCase();
    final supabase = SupabaseService.instance;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        final idx = _users.indexWhere((u) => u['id'] == uid);
        if (idx >= 0) {
          _users[idx] = {
            ..._users[idx],
            'status': 'REJECTED',
            'rejection_reason': reason,
          };
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rejected $name')),
      );
      return true;
    }

    try {
      final adminUid = supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.updateProfile(
        uid,
        {
          'is_approved': false,
          'account_status': 'rejected',
          'rejection_reason': reason,
          'reviewed_at': DateTime.now().toIso8601String(),
          if (SupabaseService.isValidUuid(adminUid)) 'reviewed_by': adminUid,
        },
        isAdmin: true,
      );
      await supabase.insertAuditLog({
        'category': 'Access',
        'title': 'Rejected Registration',
        'description': 'Rejected $name ($roleStr): $reason',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveUsers();
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rejected $name with correction note')),
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rejection failed: $e')),
      );
      return false;
    }
  }

  void _openRegistrationReviewScreen(Map<String, dynamic> user) {
    pushFormScreen<void>(
      context,
      title: 'Registration Review',
      builder: (ctx) {
        return AdminRegistrationReviewScreen(
          user: user,
          canManage: _canManageUser(user),
          onApprove: () => _approveUser(user),
          onReject: (reason) => _rejectUser(user, reason),
        );
      },
    );
  }

  void _openProvisionUserSheet(AppColors colors) {
    final scopedDepts = _isDeptAdmin
        ? _departments
            .where((d) => (d['id'] ?? '').toString() == _scopedDeptId)
            .toList()
        : _departments;
    pushFormScreen<void>(
      context,
      title: 'New Campus Account',
      builder: (ctx) {
        return _ProvisionUserSheet(
          colors: colors,
          departments: scopedDepts,
          lockDepartment: _isDeptAdmin,
          onDemoCreated: (created) {
            setState(() => _users.insert(0, created));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Provisioned ${created['name']}')),
            );
          },
          onLiveCreated: () async {
            await _loadLiveUsers();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Campus user provisioned')),
            );
          },
        );
      },
    );
  }

  void _openManageUserSheet(AppColors colors, Map<String, dynamic> user) {
    if (!_canManageUser(user)) return;
    pushFormScreen<void>(
      context,
      title: 'Manage User Account',
      builder: (ctx) {
        return _ManageUserSheet(
          colors: colors,
          user: user,
          isDeptAdmin: _isDeptAdmin,
          onOpenDossier: () {
            Navigator.of(ctx).pop();
            _openRegistrationReviewScreen(user);
          },
          onDemoUpdated: (updated) {
            setState(() {
              final idx = _users.indexWhere((u) => u['id'] == updated['id']);
              if (idx >= 0) {
                _users[idx] = updated;
              }
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Updated ${updated['name']}')),
            );
          },
          onLiveUpdated: (msg) async {
            await _loadLiveUsers();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(msg)),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    AdminUsersScreen.requestedFilterTab.removeListener(_consumeRequestedTab);
    _profilesSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final visibleUsers = _filteredUsers;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Campus User Accounts & Roles'),
              actions: [
                IconButton(
                  tooltip: 'Provision Campus User',
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  onPressed: () => _openProvisionUserSheet(colors),
                ),
              ],
            ),
      body: Column(
        children: [
          if (widget.embedded)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                0,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'User Accounts & Roles',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Approvals, role governance & provisioning',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Provision Campus User',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    icon: Icon(
                      Icons.person_add_alt_1_outlined,
                      color: colors.brand,
                    ),
                    onPressed: () => _openProvisionUserSheet(colors),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: UcSearchInput(
              controller: _searchCtrl,
              hintText: 'Search users by name, roll, or email...',
              onChanged: (_) => setState(() {}),
              onClear: () {
                _searchCtrl.clear();
                setState(() {});
              },
            ),
          ),
          UcChipBar(
            chips: _filters,
            selectedIndex: _selectedFilter,
            onSelected: (idx) => setState(() => _selectedFilter = idx),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: _isLoading && visibleUsers.isEmpty
                ? const UcLoadingIndicator()
                : visibleUsers.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.people_outline,
                                  size: 44, color: colors.fgMuted),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'No campus accounts match this filter.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          0,
                          AppSpacing.lg,
                          AppSpacing.xl,
                        ),
                        itemCount: visibleUsers.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: AppSpacing.md),
                        itemBuilder: (context, index) {
                          final u = visibleUsers[index];
                          final status =
                              (u['status'] ?? 'ACTIVE').toString().toUpperCase();
                          final isPending = status == 'PENDING';
                          final isRejected = status == 'REJECTED';
                          final hasHold = u['academic_hold'] == true ||
                              u['financial_hold'] == true;
                          final name = (u['name'] ?? 'User').toString();
                          final avatarUrl =
                              (u['avatar_url'] ?? '').toString().trim();
                          final contactMeta = [
                            if ((u['email'] ?? '').toString().trim().isNotEmpty)
                              u['email'].toString().trim(),
                            if ((u['phone'] ?? '').toString().trim().isNotEmpty)
                              u['phone'].toString().trim(),
                          ].join(' • ');

                          return UcCard(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            onTap: () {
                              if (isPending || isRejected) {
                                _openRegistrationReviewScreen(u);
                              } else {
                                _openManageUserSheet(colors, u);
                              }
                            },
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: colors.surface2,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: colors.line),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: avatarUrl.isNotEmpty
                                      ? Image.network(
                                          avatarUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder:
                                              (context, error, stackTrace) =>
                                                  Center(
                                            child: Text(
                                              name.isNotEmpty
                                                  ? name[0].toUpperCase()
                                                  : 'U',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                color: colors.brand,
                                              ),
                                            ),
                                          ),
                                        )
                                      : Center(
                                          child: Text(
                                            name.isNotEmpty
                                                ? name[0].toUpperCase()
                                                : 'U',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: colors.brand,
                                            ),
                                          ),
                                        ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: colors.fg,
                                            ),
                                          ),
                                          UcBadge(
                                            label: status,
                                            variant: isPending
                                                ? UcBadgeVariant.warning
                                                : (status == 'ACTIVE'
                                                    ? UcBadgeVariant.success
                                                    : UcBadgeVariant.danger),
                                          ),
                                          if (hasHold)
                                            const UcBadge(
                                              label: 'HOLD',
                                              variant: UcBadgeVariant.danger,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${u['academic_id']} • ${u['dept']} • ${u['role']}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                          color: colors.fgMuted,
                                        ),
                                      ),
                                      if (contactMeta.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          contactMeta,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: colors.fgMuted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (isPending)
                                  UcButton(
                                    label: 'Review',
                                    variant: UcButtonVariant.primary,
                                    height: 44,
                                    onPressed: () =>
                                        _openRegistrationReviewScreen(u),
                                  )
                                else
                                  IconButton(
                                    tooltip: 'Manage User Account',
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    icon: Icon(
                                      Icons.more_vert,
                                      color: colors.fgMuted,
                                    ),
                                    onPressed: () =>
                                        _openManageUserSheet(colors, u),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _ProvisionUserSheet extends StatefulWidget {
  final AppColors colors;
  final List<Map<String, dynamic>> departments;
  final bool lockDepartment;
  final ValueChanged<Map<String, dynamic>> onDemoCreated;
  final Future<void> Function() onLiveCreated;

  const _ProvisionUserSheet({
    required this.colors,
    required this.departments,
    this.lockDepartment = false,
    required this.onDemoCreated,
    required this.onLiveCreated,
  });

  @override
  State<_ProvisionUserSheet> createState() => _ProvisionUserSheetState();
}

class _ProvisionUserSheetState extends State<_ProvisionUserSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl =
      TextEditingController();
  final TextEditingController _designationCtrl = TextEditingController();
  final TextEditingController _salaryCtrl = TextEditingController();
  UserRole _role = UserRole.student;
  late String _deptCode;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final fallbackCode =
        (AuthController.instance.user.departmentCode ?? '').trim();
    _deptCode = widget.departments.isNotEmpty
        ? (widget.departments.first['code'] ??
                (fallbackCode.isNotEmpty ? fallbackCode : 'CSE'))
            .toString()
        : (fallbackCode.isNotEmpty ? fallbackCode : 'CSE');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _designationCtrl.dispose();
    _salaryCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (name.isEmpty || email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid name and email address.')),
      );
      return;
    }

    final deptMatch = widget.departments
        .where((d) => (d['code'] ?? '').toString() == _deptCode)
        .firstOrNull;
    final deptId = deptMatch?['id']?.toString();
    final salary = double.tryParse(_salaryCtrl.text.trim());

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      final ts = DateTime.now().millisecondsSinceEpoch % 900;
      final fmt = supabase.systemSettingsNotifier.value
          .resolveActiveAcademicIdFormat(_role.dbValue);
      final demoId = AcademicIdFormatItem.renderAcademicIdFromPattern(
        fmt.pattern,
        _deptCode,
        fmt.startSeq + ts,
      );
      widget.onDemoCreated({
        'id': 'demo_${DateTime.now().millisecondsSinceEpoch}',
        'name': name,
        'academic_id': demoId,
        'role': _role == UserRole.teacher ? 'FACULTY' : 'STUDENT',
        'dept': _deptCode,
        'status': 'ACTIVE',
        'email': email,
        if (_role == UserRole.teacher) ...{
          'designation': _designationCtrl.text.trim(),
          'base_salary': salary ?? 48000.0,
        },
        'academic_hold': false,
        'financial_hold': false,
        'hold_reason': '',
      });
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() => _submitting = true);
    try {
      await supabase.provisionInvitedUser(
        fullName: name,
        email: email,
        password: password.length >= 6
            ? password
            : 'Uc${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}!',
        role: _role,
        departmentId: deptId,
        departmentCode: _deptCode,
        designation: _role == UserRole.teacher ? _designationCtrl.text.trim() : null,
        baseSalary: _role == UserRole.teacher ? salary : null,
      );
      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.insertAuditLog({
        'category': 'Access',
        'title': 'Provisioned Campus Account',
        'description': 'Provisioned $name ($email) as ${_role.label}',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onLiveCreated();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Provisioning failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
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
                'Provision Campus User',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Campus Email'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _passwordCtrl,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Temporary Password'),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Student'),
                    selected: _role == UserRole.student,
                    onSelected: (_) =>
                        setState(() => _role = UserRole.student),
                  ),
                  ChoiceChip(
                    label: const Text('Faculty'),
                    selected: _role == UserRole.teacher,
                    onSelected: (_) =>
                        setState(() => _role = UserRole.teacher),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (widget.departments.isEmpty)
                Text(
                  'No departments loaded yet.',
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                )
              else
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: widget.departments
                          .any((d) => (d['code'] ?? '').toString() == _deptCode)
                      ? _deptCode
                      : null,
                  decoration: const InputDecoration(labelText: 'Department'),
                  items: widget.departments.map((d) {
                    final code = (d['code'] ?? 'CSE').toString();
                    final name = (d['name'] ?? code).toString();
                    return DropdownMenuItem(
                      value: code,
                      child:
                          Text('$code · $name', overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: widget.lockDepartment
                      ? null
                      : (v) {
                          if (v != null) setState(() => _deptCode = v);
                        },
                ),
              if (_role == UserRole.teacher && !widget.lockDepartment) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _designationCtrl,
                  decoration: const InputDecoration(labelText: 'Designation'),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _salaryCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Base Salary (BDT)',
                  ),
                ),
              ] else if (_role == UserRole.teacher) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _designationCtrl,
                  decoration: const InputDecoration(labelText: 'Designation'),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Create & Activate Account',
                width: double.infinity,
                isLoading: _submitting,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManageUserSheet extends StatefulWidget {
  final AppColors colors;
  final Map<String, dynamic> user;
  final bool isDeptAdmin;
  final VoidCallback? onOpenDossier;
  final ValueChanged<Map<String, dynamic>> onDemoUpdated;
  final Future<void> Function(String message) onLiveUpdated;

  const _ManageUserSheet({
    required this.colors,
    required this.user,
    this.isDeptAdmin = false,
    this.onOpenDossier,
    required this.onDemoUpdated,
    required this.onLiveUpdated,
  });

  @override
  State<_ManageUserSheet> createState() => _ManageUserSheetState();
}

class _ManageUserSheetState extends State<_ManageUserSheet> {
  late bool _academicHold;
  late bool _financialHold;
  late TextEditingController _holdReasonCtrl;
  late TextEditingController _salaryCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _academicHold = widget.user['academic_hold'] == true;
    _financialHold = widget.user['financial_hold'] == true;
    _holdReasonCtrl = TextEditingController(
      text: (widget.user['hold_reason'] ?? '').toString(),
    );
    final rawSalary = widget.user['base_salary'];
    final salaryStr = rawSalary != null ? rawSalary.toString() : '';
    _salaryCtrl = TextEditingController(text: salaryStr);
  }

  @override
  void dispose() {
    _holdReasonCtrl.dispose();
    _salaryCtrl.dispose();
    super.dispose();
  }

  bool get _isFaculty =>
      (widget.user['role'] ?? '').toString().toUpperCase() == 'FACULTY';

  Future<void> _saveGovernanceChanges() async {
    final parsedSalary = double.tryParse(_salaryCtrl.text.trim());
    if (_isFaculty &&
        _salaryCtrl.text.trim().isNotEmpty &&
        (parsedSalary == null || parsedSalary < 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Base salary must be >= 0.')),
      );
      return;
    }

    final reason = _holdReasonCtrl.text.trim();
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      widget.onDemoUpdated({
        ...widget.user,
        'academic_hold': _academicHold,
        'financial_hold': _financialHold,
        'hold_reason': reason,
        if (_isFaculty && !widget.isDeptAdmin && parsedSalary != null)
          'base_salary': parsedSalary,
      });
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() => _saving = true);
    try {
      final uid = (widget.user['id'] ?? '').toString();
      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.updateProfile(
        uid,
        {
          'academic_hold': _academicHold,
          'financial_hold': _financialHold,
          'hold_reason': reason.isEmpty ? null : reason,
          if (_isFaculty && !widget.isDeptAdmin && parsedSalary != null)
            'base_salary': parsedSalary,
        },
        isAdmin: true,
      );
      await supabase.insertAuditLog({
        'category': 'Hold',
        'title': 'Updated Account Governance',
        'description':
            'Updated holds/salary for ${widget.user['name']} (academic=$_academicHold, financial=$_financialHold)',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onLiveUpdated('Account controls updated');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Update failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setAccountStatus(String nextStatus, bool approved) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      widget.onDemoUpdated({
        ...widget.user,
        'status': nextStatus.toUpperCase(),
      });
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() => _saving = true);
    try {
      final uid = (widget.user['id'] ?? '').toString();
      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      await supabase.updateProfile(
        uid,
        {
          'account_status': nextStatus,
          'is_approved': approved,
          'reviewed_at': DateTime.now().toIso8601String(),
          if (SupabaseService.isValidUuid(adminUid)) 'reviewed_by': adminUid,
        },
        isAdmin: true,
      );
      await supabase.insertAuditLog({
        'category': 'Access',
        'title': 'Changed Account Status',
        'description':
            'Set ${widget.user['name']} status to ${nextStatus.toUpperCase()}',
        if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
        'actor_name': AuthController.instance.user.name,
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onLiveUpdated(
          '${widget.user['name']} marked ${nextStatus.toUpperCase()}');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Status update failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final status =
        (widget.user['status'] ?? 'ACTIVE').toString().toUpperCase();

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
                'Manage ${widget.user['name']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.user['academic_id']} • ${widget.user['role']} • ${widget.user['dept']} • $status',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: colors.fgMuted,
                ),
              ),
              if (widget.onOpenDossier != null) ...[
                const SizedBox(height: AppSpacing.md),
                UcButton(
                  label: 'View Registration Dossier',
                  icon: const Icon(Icons.assignment_ind_outlined),
                  variant: UcButtonVariant.secondary,
                  width: double.infinity,
                  height: 44,
                  onPressed: widget.onOpenDossier,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Academic Hold'),
                value: _academicHold,
                onChanged: (v) => setState(() => _academicHold = v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Financial Hold'),
                value: _financialHold,
                onChanged: (v) => setState(() => _financialHold = v),
              ),
              TextField(
                controller: _holdReasonCtrl,
                decoration: const InputDecoration(labelText: 'Hold Reason'),
              ),
              if (_isFaculty && !widget.isDeptAdmin) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _salaryCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Faculty Base Salary (BDT)',
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Save Governance Changes',
                width: double.infinity,
                isLoading: _saving,
                onPressed: _saveGovernanceChanges,
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (status != 'SUSPENDED')
                    UcButton(
                      label: 'Suspend',
                      variant: UcButtonVariant.dangerTonal,
                      height: 44,
                      onPressed: _saving
                          ? null
                          : () => _setAccountStatus('suspended', false),
                    ),
                  if (status != 'ACTIVE')
                    UcButton(
                      label: 'Reactivate',
                      variant: UcButtonVariant.outline,
                      height: 44,
                      onPressed: _saving
                          ? null
                          : () => _setAccountStatus('active', true),
                    ),
                  if (status != 'REJECTED')
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _setAccountStatus('rejected', false),
                      child: Text(
                        'Reject',
                        style: TextStyle(color: colors.danger),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
