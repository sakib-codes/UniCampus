import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';

class AdminSettingsScreen extends StatefulWidget {
  final UserProfile? userOverride;
  final AdminSystemSettingsData? initialSettingsOverride;
  final List<Map<String, dynamic>>? initialAuditLogsOverride;

  const AdminSettingsScreen({
    super.key,
    this.userOverride,
    this.initialSettingsOverride,
    this.initialAuditLogsOverride,
  });

  static bool isSuperAdmin(UserProfile user) {
    if (user.role != UserRole.admin) return false;
    final adminRole = user.adminRole?.trim().toLowerCase();
    return adminRole == null || adminRole.isEmpty || adminRole == 'super_admin';
  }

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  static const List<String> _tabs = [
    'Branding',
    'Schedule & System',
    'ID Formats',
    'Gateways',
    'Audit Logs',
  ];

  static const List<String> _auditCategories = [
    'All',
    'Access',
    'Finance',
    'Gradebook',
    'Routine',
    'Snapshot',
    'Curriculum',
    'Notice',
    'Hold',
  ];

  late AdminSystemSettingsData _settings;
  late TextEditingController _instNameCtrl;
  late TextEditingController _instShortCtrl;
  late TextEditingController _instTaglineCtrl;
  late TextEditingController _timeoutCtrl;
  late TextEditingController _maintenanceReasonCtrl;

  List<Map<String, dynamic>> _auditLogs = [];
  GatewayStatusInfo? _gatewayStatus;
  String? _gatewayError;
  bool _gatewayProbing = false;

  int _activeTab = 0;
  String _idRoleTab = 'student';
  String _auditFilter = 'All';
  bool _isLoading = false;
  bool _isSaving = false;

  UserProfile get _user => widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    final supabase = SupabaseService.instance;
    if (widget.initialSettingsOverride != null) {
      _settings = widget.initialSettingsOverride!;
    } else {
      _settings = AdminSystemSettingsData.defaults();
    }

    _instNameCtrl = TextEditingController(text: _settings.institutionName);
    _instShortCtrl =
        TextEditingController(text: _settings.institutionShortName);
    _instTaglineCtrl =
        TextEditingController(text: _settings.institutionTagline);
    _timeoutCtrl =
        TextEditingController(text: _settings.sessionTimeoutMinutes.toString());
    _maintenanceReasonCtrl =
        TextEditingController(text: _settings.maintenanceReason);

    if (widget.initialAuditLogsOverride != null) {
      _auditLogs = List<Map<String, dynamic>>.from(
        widget.initialAuditLogsOverride!,
      );
    } else if (!supabase.isLiveMode) {
      _auditLogs = List<Map<String, dynamic>>.from(MockData.adminAuditLogsDemo);
    } else {
      _auditLogs = [];
      if (AdminSettingsScreen.isSuperAdmin(_user)) {
        _loadLiveData();
      }
    }
  }

  Future<void> _loadLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      if (supabase.client != null) {
        final results = await Future.wait([
          supabase.fetchSystemSettings(),
          supabase.fetchAuditLogs(limit: 100),
        ]);
        if (!mounted) return;
        final row = results[0] as Map<String, dynamic>?;
        final logs = results[1] as List<Map<String, dynamic>>;
        setState(() {
          if (row != null) {
            _settings = AdminSystemSettingsData.fromSupabase(row);
            _instNameCtrl.text = _settings.institutionName;
            _instShortCtrl.text = _settings.institutionShortName;
            _instTaglineCtrl.text = _settings.institutionTagline;
            _timeoutCtrl.text = _settings.sessionTimeoutMinutes.toString();
            _maintenanceReasonCtrl.text = _settings.maintenanceReason;
          }
          _auditLogs = logs;
        });
      }
      if (supabase.hasGatewayProbeTransport) {
        await _probeGateways();
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _probeGateways() async {
    final supabase = SupabaseService.instance;
    if (!supabase.hasGatewayProbeTransport) return;
    if (mounted) {
      setState(() {
        _gatewayProbing = true;
        _gatewayError = null;
      });
    }
    try {
      final raw = await supabase.fetchFinanceGatewayStatus();
      if (!mounted) return;
      setState(() {
        _gatewayStatus = GatewayStatusInfo.fromJson(raw);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _gatewayError = e.toString());
    } finally {
      if (mounted) setState(() => _gatewayProbing = false);
    }
  }

  @override
  void dispose() {
    _instNameCtrl.dispose();
    _instShortCtrl.dispose();
    _instTaglineCtrl.dispose();
    _timeoutCtrl.dispose();
    _maintenanceReasonCtrl.dispose();
    super.dispose();
  }

  void _toggleHoliday(String day) {
    final current = List<String>.from(_settings.weeklyHolidays);
    if (current.contains(day)) {
      current.remove(day);
    } else {
      if (current.length >= 6) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('At least 1 working day must remain active.'),
          ),
        );
        return;
      }
      current.add(day);
    }
    setState(() {
      _settings = _settings.copyWith(weeklyHolidays: current);
    });
  }

  void _openAddIdFormatSheet() {
    final colors = context.appColors;
    final nameCtrl = TextEditingController();
    final patternCtrl = TextEditingController(
      text: _idRoleTab == 'teacher' ? 'FAC-{DEPT}-{SEQ3}' : '{YY}-{DEPT}-{SEQ4}',
    );
    final seqCtrl = TextEditingController(text: '1');
    String? nameError;
    String? patternError;

    pushFormScreen<void>(
      context,
      title: 'New ID Format',
      onDispose: () {
        nameCtrl.dispose();
        patternCtrl.dispose();
        seqCtrl.dispose();
      },
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final seq = int.tryParse(seqCtrl.text.trim()) ?? 1;
            final preview = AcademicIdFormatItem.renderAcademicIdFromPattern(
              patternCtrl.text.trim().isEmpty
                  ? '{YY}-{DEPT}-{SEQ4}'
                  : patternCtrl.text,
              'CSE',
              seq,
            );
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
                        'New ${_idRoleTab == 'teacher' ? 'Faculty' : 'Student'} ID Format',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: nameCtrl,
                        onChanged: (_) {
                          if (nameError != null) {
                            setSheetState(() => nameError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Format Name',
                          errorText: nameError,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: patternCtrl,
                        onChanged: (_) => setSheetState(() {
                          patternError = null;
                        }),
                        decoration: InputDecoration(
                          labelText: 'Pattern',
                          errorText: patternError,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          '{YY}',
                          '{YYYY}',
                          '{DEPT}',
                          '{SEQ3}',
                          '{SEQ4}',
                          '{SEQ5}',
                        ].map((tok) {
                          return SizedBox(
                            height: 44,
                            child: UcButton(
                              label: tok,
                              variant: UcButtonVariant.outline,
                              height: 44,
                              onPressed: () {
                                patternCtrl.text = '${patternCtrl.text}$tok';
                                setSheetState(() {});
                              },
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: seqCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setSheetState(() {}),
                        decoration:
                            const InputDecoration(labelText: 'Start Sequence'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Live Preview: $preview',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.brand,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      UcButton(
                        label: 'Add Format',
                        width: double.infinity,
                        height: 48,
                        onPressed: () {
                          final name = nameCtrl.text.trim();
                          final pattern = patternCtrl.text.trim();
                          if (name.isEmpty || pattern.isEmpty) {
                            setSheetState(() {
                              nameError = name.isEmpty
                                  ? 'Format name is required.'
                                  : null;
                              patternError = pattern.isEmpty
                                  ? 'Pattern is required.'
                                  : null;
                            });
                            return;
                          }
                          final item = AcademicIdFormatItem(
                            id: 'fmt-${DateTime.now().millisecondsSinceEpoch}',
                            name: name,
                            role: _idRoleTab,
                            pattern: pattern,
                            startSeq: (int.tryParse(seqCtrl.text.trim()) ?? 1)
                                .clamp(1, 99999),
                          );
                          setState(() {
                            _settings = _settings.copyWith(
                              academicIdFormats: [
                                ..._settings.academicIdFormats,
                                item,
                              ],
                            );
                          });
                          Navigator.pop(ctx);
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

  Future<void> _applyActiveFormatToExisting(String role) async {
    final activeFormat = _settings.resolveActiveAcademicIdFormat(role);
    final roleLabel = role == 'teacher' ? 'faculty' : 'student';
    final sample = AcademicIdFormatItem.renderAcademicIdFromPattern(
      activeFormat.pattern,
      'CSE',
      activeFormat.startSeq,
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update Existing ${role == 'teacher' ? 'Faculty' : 'Student'} IDs?'),
        content: Text(
          'This will save your current settings and re-format all existing $roleLabel IDs using "${activeFormat.name}" (e.g. $sample).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Active $roleLabel format set to ${activeFormat.pattern} (Demo Mode).',
          ),
        ),
      );
      return;
    }

    await _saveSettings();
    if (!mounted) return;
    setState(() => _isSaving = true);
    try {
      final result = await supabase.reformatExistingAcademicIds(role, activeFormat);
      if (!mounted) return;
      final msg = result.failed > 0
          ? 'Updated ${result.updated} $roleLabel IDs (${result.failed} failed).'
          : 'Updated ${result.updated} $roleLabel IDs${result.sample != null ? ' (e.g. ${result.sample})' : ''}.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update IDs: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _saveSettings() async {
    final parsedTimeout =
        int.tryParse(_timeoutCtrl.text.trim()) ?? _settings.sessionTimeoutMinutes;
    final clampedTimeout = SupabaseService.clampSessionTimeout(parsedTimeout);
    final shortName = _instShortCtrl.text.trim().toUpperCase();
    final safeShort =
        shortName.length > 8 ? shortName.substring(0, 8) : shortName;

    final updated = _settings.copyWith(
      institutionName: _instNameCtrl.text.trim().isEmpty
          ? 'UniCampus'
          : _instNameCtrl.text.trim(),
      institutionShortName: safeShort.isEmpty ? 'UC' : safeShort,
      institutionTagline: _instTaglineCtrl.text.trim(),
      sessionTimeoutMinutes: clampedTimeout,
      maintenanceReason: _maintenanceReasonCtrl.text.trim(),
    );

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _settings = updated;
        _timeoutCtrl.text = clampedTimeout.toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('System settings saved (Demo Mode).')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await supabase.upsertSystemSettings(
        updated.toSupabasePayload(actorName: _user.name),
      );
      await supabase.insertAuditLog({
        'category': 'Access',
        'title': 'System Settings Updated',
        'description':
            'Updated branding (${updated.institutionShortName}), timeout (${clampedTimeout}m), maintenance=${updated.maintenanceMode}.',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': _user.name,
      });
      if (!mounted) return;
      setState(() {
        _settings = updated;
        _timeoutCtrl.text = clampedTimeout.toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('System settings saved to Supabase.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save settings: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    if (!AdminSettingsScreen.isSuperAdmin(_user)) {
      return Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(title: const Text('System Settings')),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: UcCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.security_outlined, size: 40, color: colors.danger),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Institutional Authority Required',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'System Settings & Infrastructure Restricted to Super Admin (${_user.name} • ${_user.department}).',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: colors.fgMuted),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    UcButton(
                      label: 'Back to Dashboard',
                      height: 44,
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final roleFormats = _settings.academicIdFormats
        .where((f) => f.role == _idRoleTab)
        .toList();
    final filteredLogs = _auditLogs.where((log) {
      if (_auditFilter == 'All') return true;
      return (log['category'] ?? '').toString() == _auditFilter;
    }).toList();

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('System Settings'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_isLoading || _isSaving)
              const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: 44,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Row(
                  children: List.generate(_tabs.length, (idx) {
                    final selected = idx == _activeTab;
                    return Padding(
                      padding: EdgeInsets.only(
                        right: idx == _tabs.length - 1 ? 0 : AppSpacing.sm,
                      ),
                      child: Material(
                        color: selected ? colors.brand : colors.surface2,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          onTap: () => setState(() => _activeTab = idx),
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
                              _tabs[idx],
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected ? Colors.white : colors.fgMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  if (_activeTab == 0) _buildBrandingTab(colors),
                  if (_activeTab == 1) _buildScheduleSystemTab(colors),
                  if (_activeTab == 2) _buildIdFormatsTab(colors, roleFormats),
                  if (_activeTab == 3) _buildGatewaysTab(colors),
                  if (_activeTab == 4) _buildAuditLogsTab(colors, filteredLogs),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: UcButton(
                label: 'Save System Settings',
                width: double.infinity,
                height: 48,
                isLoading: _isSaving,
                onPressed: _saveSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrandingTab(AppColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UcCard(
          backgroundColor: colors.brandSoft,
          borderColor: colors.brand,
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.brand,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(
                  _instShortCtrl.text.trim().isEmpty
                      ? 'UC'
                      : _instShortCtrl.text.trim().toUpperCase(),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _instNameCtrl.text.trim().isEmpty
                          ? 'UniCampus Institution'
                          : _instNameCtrl.text.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    Text(
                      _instTaglineCtrl.text.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        UcCard(
          child: Column(
            children: [
              TextField(
                controller: _instNameCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Institution Name',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _instShortCtrl,
                maxLength: 8,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Short Name / Crest Code',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _instTaglineCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Tagline'),
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _settings.institutionPreset,
                decoration: const InputDecoration(
                  labelText: 'Institution Preset',
                ),
                items: institutionPresets.values
                    .map(
                      (p) => DropdownMenuItem<String>(
                        value: p.key,
                        child: Text(p.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setState(() {
                      _settings = _settings.copyWith(institutionPreset: v);
                    });
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildScheduleSystemTab(AppColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Weekly Holidays (Max 6)',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AdminSystemSettingsData.allWeekdays.map((day) {
                  final active = _settings.weeklyHolidays.contains(day);
                  return SizedBox(
                    height: 44,
                    child: FilterChip(
                      label: Text(day, style: const TextStyle(fontSize: 12)),
                      selected: active,
                      onSelected: (_) => _toggleHoliday(day),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _timeoutCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Session Timeout (5–1440 mins)',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              const Text(
                'Class Period Duration',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const [30, 40, 45, 50, 60].map((mins) {
                  final selected = _settings.classSlotDurationMinutes == mins;
                  return SizedBox(
                    height: 44,
                    child: ChoiceChip(
                      label: Text('${mins}m', style: const TextStyle(fontSize: 12)),
                      selected: selected,
                      onSelected: (_) => setState(
                        () => _settings = _settings.copyWith(
                          classSlotDurationMinutes: mins,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 6),
              Text(
                'Single Theory Class: ${_settings.classSlotDurationMinutes} min • Lab Class (2 slots): ${_settings.classSlotDurationMinutes * 2} min',
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.sm),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'High-Density Tables',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                value: _settings.highDensityTable,
                onChanged: (v) => setState(
                  () => _settings = _settings.copyWith(highDensityTable: v),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Push Notifications',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                value: _settings.pushNotifications,
                onChanged: (v) => setState(
                  () => _settings = _settings.copyWith(pushNotifications: v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        UcCard(
          borderColor:
              _settings.maintenanceMode ? colors.danger : colors.line,
          backgroundColor:
              _settings.maintenanceMode ? colors.dangerSoft : colors.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Maintenance Mode',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _settings.maintenanceMode ? colors.danger : colors.fg,
                  ),
                ),
                value: _settings.maintenanceMode,
                onChanged: (v) => setState(
                  () => _settings = _settings.copyWith(maintenanceMode: v),
                ),
              ),
              if (_settings.maintenanceMode)
                TextField(
                  controller: _maintenanceReasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Maintenance Notice Banner',
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildIdFormatsTab(
    AppColors colors,
    List<AcademicIdFormatItem> roleFormats,
  ) {
    final activeId = _idRoleTab == 'teacher'
        ? _settings.activeTeacherIdFormatId
        : _settings.activeStudentIdFormatId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: UcButton(
                label: 'Student IDs',
                height: 44,
                variant: _idRoleTab == 'student'
                    ? UcButtonVariant.primary
                    : UcButtonVariant.outline,
                onPressed: () => setState(() => _idRoleTab = 'student'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: UcButton(
                label: 'Faculty IDs',
                height: 44,
                variant: _idRoleTab == 'teacher'
                    ? UcButtonVariant.primary
                    : UcButtonVariant.outline,
                onPressed: () => setState(() => _idRoleTab = 'teacher'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        UcButton(
          label: '+ Custom Format',
          height: 44,
          variant: UcButtonVariant.outline,
          onPressed: _openAddIdFormatSheet,
        ),
        const SizedBox(height: AppSpacing.sm),
        UcButton(
          label: _idRoleTab == 'teacher'
              ? 'Apply Active Format to Existing Faculty'
              : 'Apply Active Format to Existing Students',
          height: 44,
          variant: UcButtonVariant.secondary,
          isLoading: _isSaving,
          onPressed: _isSaving
              ? null
              : () => _applyActiveFormatToExisting(_idRoleTab),
        ),
        const SizedBox(height: AppSpacing.md),
        ...roleFormats.map((fmt) {
          final isActive = fmt.id == activeId;
          final sample = AcademicIdFormatItem.renderAcademicIdFromPattern(
            fmt.pattern,
            'CSE',
            fmt.startSeq,
          );
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: UcCard(
              borderColor: isActive ? colors.brand : colors.line,
              onTap: () {
                setState(() {
                  _settings = _idRoleTab == 'teacher'
                      ? _settings.copyWith(activeTeacherIdFormatId: fmt.id)
                      : _settings.copyWith(activeStudentIdFormatId: fmt.id);
                });
              },
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                fmt.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            if (isActive)
                              const UcBadge(
                                label: 'ACTIVE',
                                variant: UcBadgeVariant.brand,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${fmt.pattern}  →  $sample',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: colors.brand,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!fmt.isBuiltIn && roleFormats.length > 1)
                    IconButton(
                      tooltip: 'Delete Format',
                      style: ucDangerIconStyle(colors),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () {
                        setState(() {
                          final remainingAll = _settings.academicIdFormats
                              .where((f) => f.id != fmt.id)
                              .toList();
                          final remainingForRole = remainingAll
                              .where((f) => f.role == fmt.role)
                              .toList();
                          final fallbackId = remainingForRole.isNotEmpty
                              ? remainingForRole.first.id
                              : null;
                          _settings = _settings.copyWith(
                            academicIdFormats: remainingAll,
                            activeStudentIdFormatId:
                                fmt.role == 'student' &&
                                        _settings.activeStudentIdFormatId ==
                                            fmt.id
                                    ? fallbackId
                                    : null,
                            activeTeacherIdFormatId:
                                fmt.role == 'teacher' &&
                                        _settings.activeTeacherIdFormatId ==
                                            fmt.id
                                    ? fallbackId
                                    : null,
                          );
                        });
                      },
                    ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildGatewaysTab(AppColors colors) {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      return UcCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Payment Gateways',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                ),
                const UcBadge(
                  label: 'DEMO MODE',
                  variant: UcBadgeVariant.warning,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'bKash and SSLCommerz server environment checks run when connected in Live Mode with UNICAMPUS_API_BASE_URL.',
              style: TextStyle(fontSize: 13, color: colors.fgMuted),
            ),
          ],
        ),
      );
    }

    if (!supabase.hasGatewayProbeTransport) {
      return UcCard(
        borderColor: colors.warning,
        backgroundColor: colors.warningSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gateway Probe Unconfigured',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.warning,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'UNICAMPUS_API_BASE_URL not configured. Server gateway probe disabled.',
              style: TextStyle(fontSize: 13, color: colors.fg),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UcButton(
          label: 'Refresh Status',
          height: 44,
          isLoading: _gatewayProbing,
          onPressed: _probeGateways,
        ),
        const SizedBox(height: AppSpacing.md),
        if (_gatewayError != null)
          UcCard(
            borderColor: colors.danger,
            child: Text(
              _gatewayError!,
              style: TextStyle(fontSize: 13, color: colors.danger),
            ),
          )
        else if (_gatewayStatus != null) ...[
          UcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'bKash Merchant Gateway',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    UcBadge(
                      label: _gatewayStatus!.bkashConfigured
                          ? _gatewayStatus!.bkashMode.toUpperCase()
                          : 'UNCONFIGURED',
                      variant: _gatewayStatus!.bkashConfigured
                          ? UcBadgeVariant.success
                          : UcBadgeVariant.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Key: ${_gatewayStatus!.bkashMaskedKey ?? 'Not set'}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: colors.fgMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          UcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'SSLCommerz Gateway',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    UcBadge(
                      label: _gatewayStatus!.sslConfigured
                          ? _gatewayStatus!.sslMode.toUpperCase()
                          : 'UNCONFIGURED',
                      variant: _gatewayStatus!.sslConfigured
                          ? UcBadgeVariant.success
                          : UcBadgeVariant.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Store ID: ${_gatewayStatus!.sslMaskedStoreId ?? 'Not set'} • Sandbox Allowed: ${_gatewayStatus!.sandboxAllowed ? 'Yes' : 'No'}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: colors.fgMuted,
                  ),
                ),
              ],
            ),
          ),
        ] else
          UcCard(
            child: Text(
              'Tap Refresh Status to inspect live server gateway readiness.',
              style: TextStyle(fontSize: 13, color: colors.fgMuted),
            ),
          ),
      ],
    );
  }

  Widget _buildAuditLogsTab(
    AppColors colors,
    List<Map<String, dynamic>> filteredLogs,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _auditCategories.length,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final cat = _auditCategories[idx];
              final selected = cat == _auditFilter;
              return Material(
                color: selected ? colors.brand : colors.surface2,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: () => setState(() => _auditFilter = cat),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: selected ? null : Border.all(color: colors.line),
                    ),
                    child: Text(
                      cat,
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
        const SizedBox(height: AppSpacing.md),
        if (filteredLogs.isEmpty)
          const UcEmptyState(
            icon: Icons.history_outlined,
            title: 'No audit logs for this category',
            subtitle:
                'Administrative governance actions are recorded chronologically here.',
          )
        else
          ...filteredLogs.map(
            (log) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: UcCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            (log['title'] ?? 'Audit Event').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        UcBadge(
                          label: (log['category'] ?? 'Access').toString(),
                          variant: UcBadgeVariant.neutral,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (log['description'] ?? '').toString(),
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${log['actor_name'] ?? 'Admin'} • ${log['created_at'] ?? ''}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: colors.fgSubtle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
