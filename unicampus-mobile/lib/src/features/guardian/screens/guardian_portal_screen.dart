import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';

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
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _studentIdCtrl.dispose();
    _serverUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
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

    if (!supabase.isLiveMode) {
      final tail10 = digits.substring(digits.length - 10);
      final matchesDemoPhone = tail10 == '1711223344';
      if (!matchesDemoPhone) {
        setState(() {
          _validationError = null;
          _apiError = null;
          _result = const GuardianLookupResult(
            children: [],
            absentAlerts: [],
            gradesByChild: {},
            attendanceByChild: {},
            feesByChild: {},
            notices: [],
          );
          _selectedChildIdx = 0;
        });
        return;
      }

      var children = List<GuardianChildInfo>.from(MockData.guardianDemoChildren);
      if (filterId.isNotEmpty) {
        children = children
            .where((c) => c.studentId.toLowerCase().contains(filterId))
            .toList();
      }
      final childIds = children.map((c) => c.id).toSet();
      final alerts = MockData.guardianDemoAlerts
          .where((a) => childIds.contains(a.studentProfileId))
          .toList();

      setState(() {
        _validationError = null;
        _apiError = null;
        _selectedChildIdx = 0;
        _result = GuardianLookupResult(
          children: children,
          absentAlerts: alerts,
          gradesByChild: MockData.guardianDemoGradesByChild,
          attendanceByChild: MockData.guardianDemoAttendanceByChild,
          feesByChild: MockData.guardianDemoFeesByChild,
          notices: MockData.notices.take(3).toList(),
        );
      });
      return;
    }

    final customUrl = _serverUrlCtrl.text.trim();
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
      setState(() {
        _apiError = e.toString();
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
    final isLive = SupabaseService.instance.isLiveMode;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Parent / Guardian Portal'),
        actions: [
          IconButton(
            tooltip: 'Portal API Settings',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.dns_outlined),
            onPressed: () {
              setState(() => _showServerConfig = !_showServerConfig);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Lookup Form Card
              UcCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const UcBadge(
                          label: 'PUBLIC GUARDIAN ACCESS',
                          variant: UcBadgeVariant.brand,
                        ),
                        UcBadge(
                          label: isLive ? 'LIVE API' : 'DEMO OFFLINE',
                          variant: isLive
                              ? UcBadgeVariant.success
                              : UcBadgeVariant.neutral,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Check Student Attendance, Published Results & Dues',
                      style: AppTypography.cardTitle(context),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Enter the registered guardian mobile number (10+ digits). Raw phone digits are masked in alert summaries.',
                      style: AppTypography.metadata(context),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Guardian Mobile Number',
                        hintText: 'e.g. 01711223344',
                        prefixIcon: Icon(Icons.phone_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: _studentIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Student ID Filter (Optional)',
                        hintText: 'e.g. 2023-1-60-042',
                        prefixIcon: Icon(Icons.badge_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (_showServerConfig) ...[
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _serverUrlCtrl,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'Portal API Server URL',
                          hintText: 'https://campus.example.edu',
                          prefixIcon: Icon(Icons.link_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    if (!isLive) ...[
                      const SizedBox(height: AppSpacing.sm),
                      ActionChip(
                        label: const Text('Use Demo Guardian: 01711223344'),
                        onPressed: () {
                          _phoneCtrl.text = '01711223344';
                          _lookup();
                        },
                      ),
                    ],
                    if (_validationError != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _validationError!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.danger,
                        ),
                      ),
                    ],
                    if (_apiError != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      UcCard(
                        backgroundColor: colors.warningSoft,
                        borderColor: colors.warning,
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Text(
                          _apiError!,
                          style: TextStyle(fontSize: 12, color: colors.fg),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    UcButton(
                      label: 'Look Up Student Records',
                      width: double.infinity,
                      isLoading: _loading,
                      icon: const Icon(Icons.search_outlined, size: 18),
                      onPressed: _lookup,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              if (_result != null) _buildResultsSection(colors, _result!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResultsSection(AppColors colors, GuardianLookupResult res) {
    if (res.children.isEmpty) {
      return const UcEmptyState(
        icon: Icons.person_search_outlined,
        title: 'No Matching Student Records',
        subtitle:
            'Verify the registered guardian phone number or optional Student ID filter.',
      );
    }

    final safeIdx = _selectedChildIdx.clamp(0, res.children.length - 1);
    final child = res.children[safeIdx];
    final att = res.attendanceByChild[child.id];
    final grades = res.gradesByChild[child.id] ?? const [];
    final fees = res.feesByChild[child.id];
    final childAlerts =
        res.absentAlerts.where((a) => a.studentProfileId == child.id).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (res.children.length > 1) ...[
          Text('Linked Wards', style: AppTypography.sectionHeader(context)),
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

        // Student Profile Summary
        UcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  UcBadge(
                    label: child.studentId,
                    variant: UcBadgeVariant.brand,
                  ),
                  UcBadge(label: child.departmentCode),
                  if (child.cgpa != null)
                    UcBadge(
                      label: 'CGPA ${child.cgpa!.toStringAsFixed(2)}',
                      variant: UcBadgeVariant.success,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(child.fullName, style: AppTypography.screenTitle(context)),
              Text(
                '${child.departmentName} • ${child.semesterName} • ${child.sectionName}',
                style: AppTypography.metadata(context),
              ),
              if (child.academicHold || child.financialHold) ...[
                const SizedBox(height: AppSpacing.sm),
                const UcBadge(
                  label: 'ACTIVE PORTAL HOLD — CONTACT OFFICE',
                  variant: UcBadgeVariant.danger,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Attendance & Fees Row
        LayoutBuilder(
          builder: (context, constraints) {
            final attCard = UcCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Attendance Rate', style: AppTypography.metadata(context)),
                  const SizedBox(height: 4),
                  Text(
                    '${att?.rate ?? 0}%',
                    style: AppTypography.metric(
                      context,
                      color: (att?.rate ?? 0) >= 75
                          ? colors.success
                          : colors.danger,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Present: ${att?.present ?? 0} • Late: ${att?.late ?? 0} • Absent: ${att?.absent ?? 0}',
                    style: AppTypography.metadata(context),
                  ),
                ],
              ),
            );
            final feeCard = UcCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pending Tuition Dues', style: AppTypography.metadata(context)),
                  const SizedBox(height: 4),
                  Text(
                    'BDT ${(fees?.totalDue ?? 0).toStringAsFixed(0)}',
                    style: AppTypography.metric(
                      context,
                      color: (fees?.totalDue ?? 0) > 0
                          ? colors.danger
                          : colors.success,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${fees?.pendingCount ?? 0} pending • ${fees?.overdueCount ?? 0} overdue',
                    style: AppTypography.metadata(context),
                  ),
                ],
              ),
            );

            if (constraints.maxWidth < 460) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  attCard,
                  const SizedBox(height: AppSpacing.sm),
                  feeCard,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: attCard),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: feeCard),
              ],
            );
          },
        ),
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UcBadge(label: n.category),
                  const SizedBox(height: 4),
                  Text(n.title, style: AppTypography.cardTitle(context)),
                  const SizedBox(height: 2),
                  Text(n.date, style: AppTypography.metadata(context)),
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
