import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../student/screens/notice_detail_screen.dart';

class GuardianPortalScreen extends StatefulWidget {
  const GuardianPortalScreen({super.key});

  @override
  State<GuardianPortalScreen> createState() => _GuardianPortalScreenState();
}

class _GuardianPortalScreenState extends State<GuardianPortalScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _studentIdCtrl = TextEditingController();
  final TextEditingController _serverUrlCtrl = TextEditingController();

  bool _showServerConfig = false;
  bool _loading = false;
  String? _validationError;
  String? _apiError;
  String? _acknowledgingAlertId;

  GuardianLookupResult? _result;
  int _selectedChildIdx = 0;

  @override
  void initState() {
    super.initState();
    final configured = SupabaseService.instance.apiBaseUrl;
    if (configured.isNotEmpty) {
      _serverUrlCtrl.text = configured;
    }
    _phoneCtrl.addListener(_onInputChanged);
    _studentIdCtrl.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _phoneCtrl.removeListener(_onInputChanged);
    _studentIdCtrl.removeListener(_onInputChanged);
    _phoneCtrl.dispose();
    _studentIdCtrl.dispose();
    _serverUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final rawPhone = _phoneCtrl.text.trim();
    final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      setState(() {
        _validationError =
            'Please enter a valid 10+ digit guardian mobile number.';
        _apiError = null;
      });
      return;
    }

    final supabase = SupabaseService.instance;
    final filterId = _studentIdCtrl.text.trim().toLowerCase();

    final customUrl = _serverUrlCtrl.text.trim();
    if (!supabase.isLiveMode &&
        !supabase.hasPortalLookupTransport &&
        customUrl.isEmpty) {
      setState(() {
        _validationError = null;
        _selectedChildIdx = 0;
        _result = const GuardianLookupResult(
          children: [],
          absentAlerts: [],
          gradesByChild: {},
          attendanceByChild: {},
          feesByChild: {},
          notices: [],
        );
        _apiError =
            'Offline Demo Mode: connect to Supabase and set UNICAMPUS_API_BASE_URL for live guardian lookups.';
      });
      return;
    }

    if (!supabase.hasPortalLookupTransport && customUrl.isEmpty) {
      setState(() {
        _validationError = null;
        _showServerConfig = true;
        _result = null;
        _apiError =
            'Guardian Portal lookup requires UNICAMPUS_API_BASE_URL pointing to the UniCampus Web server.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _validationError = null;
      _apiError = null;
    });

    try {
      final rawJson = await supabase.lookupGuardianPortal(
        phone: rawPhone,
        baseUrlOverride: customUrl.isEmpty ? null : customUrl,
      );
      if (!mounted) return;
      var parsed = GuardianLookupResult.fromJson(rawJson);
      if (filterId.isNotEmpty) {
        final filteredChildren = parsed.children
            .where((c) => c.studentId.toLowerCase().contains(filterId))
            .toList();
        final ids = filteredChildren.map((c) => c.id).toSet();
        parsed = GuardianLookupResult(
          children: filteredChildren,
          absentAlerts: parsed.absentAlerts
              .where((a) => ids.contains(a.studentProfileId))
              .toList(),
          gradesByChild: parsed.gradesByChild,
          attendanceByChild: parsed.attendanceByChild,
          feesByChild: parsed.feesByChild,
          notices: parsed.notices,
        );
      }

      setState(() {
        _result = parsed;
        _selectedChildIdx = 0;
      });
    } catch (e) {
      if (!mounted) return;
      final cleaned = e
          .toString()
          .replaceFirst(RegExp(r'^(Bad state|Invalid argument\(s\)|Exception):\s*'), '')
          .trim();
      setState(() {
        _apiError = cleaned.isEmpty
            ? 'Unable to load student records right now. Please try again.'
            : cleaned;
        _result = null;
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _acknowledgeAlert(GuardianAbsentAlertInfo alert) async {
    if (_acknowledgingAlertId != null || alert.acknowledged) return;
    final supabase = SupabaseService.instance;
    final phone = _phoneCtrl.text.trim();

    if (!supabase.isLiveMode) {
      final current = _result;
      if (current == null) return;
      setState(() {
        _result = GuardianLookupResult(
          children: current.children,
          absentAlerts: current.absentAlerts
              .map((a) => a.id == alert.id ? a.copyWith(acknowledged: true) : a)
              .toList(),
          gradesByChild: current.gradesByChild,
          attendanceByChild: current.attendanceByChild,
          feesByChild: current.feesByChild,
          notices: current.notices,
        );
      });
      AppHaptics.success();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Absentee alert acknowledged.')),
      );
      return;
    }

    setState(() => _acknowledgingAlertId = alert.id);
    try {
      final customUrl = _serverUrlCtrl.text.trim();
      final ok = await supabase.acknowledgeGuardianAlert(
        alertId: alert.id,
        phone: phone,
        baseUrlOverride: customUrl.isEmpty ? null : customUrl,
      );
      if (!mounted) return;
      if (ok && _result != null) {
        final current = _result!;
        setState(() {
          _result = GuardianLookupResult(
            children: current.children,
            absentAlerts: current.absentAlerts
                .map((a) =>
                    a.id == alert.id ? a.copyWith(acknowledged: true) : a)
                .toList(),
            gradesByChild: current.gradesByChild,
            attendanceByChild: current.attendanceByChild,
            feesByChild: current.feesByChild,
            notices: current.notices,
          );
        });
        AppHaptics.success();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to acknowledge alert: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _acknowledgingAlertId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final hasTransport = SupabaseService.instance.hasPortalLookupTransport;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          title: GestureDetector(
            onLongPress: () {
              AppHaptics.selection();
              setState(() => _showServerConfig = !_showServerConfig);
            },
            child: Text(
              AppLocale.pick(
                'Parent / Guardian Portal',
                'অভিভাবক / গার্ডিয়ান পোর্টাল',
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Clean Consumer Lookup Card (zero dev/API badges)
                UcCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocale.pick(
                          'Check Student Progress',
                          'শিক্ষার্থীর অগ্রগতি দেখুন',
                        ),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppLocale.pick(
                          'View attendance, published exam results, absentee alerts, and tuition dues using your registered mobile number.',
                          'নিবন্ধিত মোবাইল নম্বর দিয়ে উপস্থিতি, প্রকাশিত ফলাফল, অনুপস্থিতি বার্তা ও বকেয়া ফি দেখুন।',
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: colors.fgMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        decoration: InputDecoration(
                          labelText: 'Guardian Mobile Number',
                          hintText: 'e.g. 017XXXXXXXX',
                          helperText: 'Enter 10 or more digits',
                          prefixIcon: const Icon(Icons.phone_outlined, size: 20),
                          suffixIcon: _phoneCtrl.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear mobile number',
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () => _phoneCtrl.clear(),
                                )
                              : null,
                          filled: true,
                          fillColor: colors.surface2,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            borderSide: BorderSide(color: colors.line),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            borderSide: BorderSide(color: colors.line),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            borderSide: BorderSide(
                              color: colors.brand,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _studentIdCtrl,
                        textInputAction: TextInputAction.search,
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        onSubmitted: (_) => _lookup(),
                        decoration: InputDecoration(
                          labelText: 'Student ID (Optional)',
                          hintText: 'e.g. CSE-26-1018',
                          prefixIcon: const Icon(Icons.badge_outlined, size: 20),
                          suffixIcon: _studentIdCtrl.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear student ID',
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () => _studentIdCtrl.clear(),
                                )
                              : null,
                          filled: true,
                          fillColor: colors.surface2,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            borderSide: BorderSide(color: colors.line),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            borderSide: BorderSide(color: colors.line),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            borderSide: BorderSide(
                              color: colors.brand,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      if (_showServerConfig || !hasTransport) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: _serverUrlCtrl,
                          keyboardType: TextInputType.url,
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          decoration: InputDecoration(
                            labelText: 'Portal API Server URL',
                            hintText: 'https://campus.example.edu',
                            prefixIcon: const Icon(Icons.link_outlined, size: 20),
                            filled: true,
                            fillColor: colors.surface2,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              borderSide: BorderSide(color: colors.line),
                            ),
                          ),
                        ),
                      ],
                      if (_validationError != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 16,
                              color: colors.danger,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _validationError!,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (_apiError != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        UcCard(
                          backgroundColor: colors.warningSoft,
                          borderColor: colors.warning,
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: colors.warning,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _apiError!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    color: colors.fg,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      UcButton(
                        label: 'Look Up Student Records',
                        width: double.infinity,
                        height: 46,
                        isLoading: _loading,
                        icon: const Icon(Icons.search_outlined, size: 18),
                        onPressed: _lookup,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),

                if (_loading)
                  _buildLoadingSkeleton(colors)
                else if (_result != null)
                  _buildResultsSection(colors, _result!),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton(AppColors colors) {
    Widget bar({double width = double.infinity, double height = 14}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: colors.surface2,
          borderRadius: BorderRadius.circular(AppRadius.xs),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.surface2,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(width: 150, height: 16),
                    const SizedBox(height: 8),
                    bar(width: 210, height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(width: 90, height: 12),
                    const SizedBox(height: 10),
                    bar(width: 64, height: 26),
                    const SizedBox(height: 8),
                    bar(width: 120, height: 12),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: UcCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(width: 90, height: 12),
                    const SizedBox(height: 10),
                    bar(width: 80, height: 26),
                    const SizedBox(height: 8),
                    bar(width: 110, height: 12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildResultsSection(AppColors colors, GuardianLookupResult res) {
    if (res.children.isEmpty) {
      return const UcEmptyState.card(
        icon: Icons.person_search_outlined,
        title: 'No Matching Student Records',
        subtitle:
            'Verify the registered guardian mobile number or optional Student ID filter.',
      );
    }

    final safeIdx = _selectedChildIdx.clamp(0, res.children.length - 1);
    final child = res.children[safeIdx];
    final att = res.attendanceByChild[child.id];
    final grades = res.gradesByChild[child.id] ?? const [];
    final fees = res.feesByChild[child.id];
    final childAlerts =
        res.absentAlerts.where((a) => a.studentProfileId == child.id).toList();
    final hasAttendanceData = att != null && att.total > 0;
    final attColor = !hasAttendanceData
        ? colors.fgMuted
        : att.rate >= 75
            ? colors.success
            : att.rate >= 60
                ? colors.warning
                : colors.danger;
    final totalDue = fees?.totalDue ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (res.children.length > 1) ...[
          Text('Linked Students', style: AppTypography.sectionHeader(context)),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (var i = 0; i < res.children.length; i++)
                ChoiceChip(
                  label: Text(res.children[i].fullName),
                  selected: i == safeIdx,
                  onSelected: (_) {
                    AppHaptics.selection();
                    setState(() => _selectedChildIdx = i);
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // Full-Width Student Profile Summary Card
        UcCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  UcAvatar(
                    name: child.fullName,
                    imageUrl: child.avatarUrl,
                    size: 48,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          child.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: colors.fg,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${child.departmentName} • ${child.semesterName} • ${child.sectionName}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  if (child.studentId.isNotEmpty)
                    UcBadge(
                      label: child.studentId,
                      variant: UcBadgeVariant.brand,
                    ),
                  if (child.departmentCode.isNotEmpty)
                    UcBadge(label: child.departmentCode),
                  if (child.cgpa != null)
                    UcBadge(
                      label:
                          '${child.cgpa! > 4.0 ? 'GPA' : 'CGPA'} ${child.cgpa!.toStringAsFixed(2)}',
                      variant: UcBadgeVariant.success,
                    ),
                  if (child.academicHold || child.financialHold)
                    const UcBadge(
                      label: 'ACCOUNT HOLD · CONTACT OFFICE',
                      variant: UcBadgeVariant.danger,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Equal-Height Responsive KPI Row (>=340dp side-by-side, stacked <340dp)
        LayoutBuilder(
          builder: (context, constraints) {
            final attCard = UcCard(
              padding: const EdgeInsets.all(AppSpacing.md + 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Attendance Rate',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.fgMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hasAttendanceData ? '${att.rate}%' : '—',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: attColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hasAttendanceData
                        ? 'P: ${att.present} • L: ${att.late} • A: ${att.absent}'
                        : 'No sessions recorded yet',
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                ],
              ),
            );
            final feeCard = UcCard(
              padding: const EdgeInsets.all(AppSpacing.md + 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pending Dues',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.fgMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'BDT ${totalDue.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: totalDue > 0 ? colors.danger : colors.success,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${fees?.pendingCount ?? 0} pending • ${fees?.overdueCount ?? 0} overdue',
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                ],
              ),
            );

            if (constraints.maxWidth < 340) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  attCard,
                  const SizedBox(height: AppSpacing.sm),
                  feeCard,
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: attCard),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: feeCard),
                ],
              ),
            );
          },
        ),

        // Recent Attendance Activity (when records exist)
        if (att != null && att.recentRecords.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Recent Attendance Activity',
            style: AppTypography.sectionHeader(context),
          ),
          const SizedBox(height: AppSpacing.sm),
          UcCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Column(
              children: [
                for (var i = 0; i < att.recentRecords.take(5).length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.line),
                  Builder(
                    builder: (_) {
                      final rec = att.recentRecords[i];
                      final st = (rec['status'] ?? 'present').toString().toLowerCase();
                      final badgeVariant = switch (st) {
                        'present' => UcBadgeVariant.success,
                        'late' => UcBadgeVariant.warning,
                        'excused' => UcBadgeVariant.brand,
                        _ => UcBadgeVariant.danger,
                      };
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${rec['course_code'] ?? 'COURSE'}${rec['course_title'] != null && rec['course_title'].toString().isNotEmpty ? ' · ${rec['course_title']}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: colors.fg,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    (rec['date_str'] ?? '').toString(),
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
                              label: st.toUpperCase(),
                              variant: badgeVariant,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),

        // Absent Alerts
        Text('Absentee Alerts', style: AppTypography.sectionHeader(context)),
        const SizedBox(height: AppSpacing.sm),
        if (childAlerts.isEmpty)
          const UcEmptyState.card(
            icon: Icons.check_circle_outline_rounded,
            title: 'No unacknowledged absentee alerts for this student.',
            subtitle: 'Attendance notifications will appear here when triggered.',
          )
        else
          for (final alert in childAlerts) ...[
            UcCard(
              borderColor: alert.acknowledged ? colors.line : colors.warning,
              backgroundColor:
                  alert.acknowledged ? colors.surface : colors.warningSoft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      UcBadge(
                        label: alert.courseCode,
                        variant: UcBadgeVariant.brand,
                      ),
                      UcBadge(
                        label: alert.acknowledged
                            ? 'ACKNOWLEDGED'
                            : 'NEEDS ACKNOWLEDGEMENT',
                        variant: alert.acknowledged
                            ? UcBadgeVariant.success
                            : UcBadgeVariant.warning,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${alert.courseTitle} • ${alert.dateStr}',
                    style: AppTypography.cardTitle(context),
                  ),
                  if (!alert.acknowledged) ...[
                    const SizedBox(height: AppSpacing.sm),
                    UcButton(
                      label: 'Acknowledge',
                      height: 44,
                      isLoading: _acknowledgingAlertId == alert.id,
                      onPressed: () => _acknowledgeAlert(alert),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        const SizedBox(height: AppSpacing.md),

        // Published Exam Results ONLY
        Text(
          'Published Exam Results',
          style: AppTypography.sectionHeader(context),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (grades.isEmpty)
          const UcEmptyState.card(
            icon: Icons.school_outlined,
            title: 'No published exam results available yet.',
            subtitle: 'Results appear once published by the examination office.',
          )
        else
          for (final g in grades) ...[
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${g.courseCode} • ${g.courseTitle}',
                          style: AppTypography.cardTitle(context),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${g.termName} • ${g.semesterName}',
                          style: AppTypography.metadata(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      UcBadge(
                        label: '${g.letterGrade} (${g.gpa.toStringAsFixed(2)})',
                        variant: UcBadgeVariant.success,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${g.totalMarks.toStringAsFixed(0)}/100',
                        style: AppTypography.metadata(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],

        if (res.notices.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            'Institutional Notices',
            style: AppTypography.sectionHeader(context),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final n in res.notices) ...[
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              onTap: () async {
                FocusManager.instance.primaryFocus?.unfocus();
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => NoticeDetailScreen(
                      notice: n,
                      showRoleAction: false,
                    ),
                  ),
                );
                if (!mounted) return;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  FocusManager.instance.primaryFocus?.unfocus();
                });
              },
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            if (n.isPinned)
                              const UcBadge(
                                label: 'Pinned',
                                variant: UcBadgeVariant.brand,
                              ),
                            UcBadge(label: n.category),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(n.title, style: AppTypography.cardTitle(context)),
                        if (n.content.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            n.content.trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.fgMuted,
                              height: 1.4,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          n.author.trim().isNotEmpty
                              ? '${n.date} • ${n.author.trim()}'
                              : n.date,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.metadata(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.fgMuted,
                    size: 20,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ],
    );
  }
}
