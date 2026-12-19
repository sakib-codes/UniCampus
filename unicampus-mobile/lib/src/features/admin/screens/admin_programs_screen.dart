import 'dart:async';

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

class AdminProgramsScreen extends StatefulWidget {
  final List<AcademicProgramItem>? initialProgramsOverride;
  final List<Map<String, dynamic>>? initialDepartmentsOverride;

  const AdminProgramsScreen({
    super.key,
    this.initialProgramsOverride,
    this.initialDepartmentsOverride,
  });

  @override
  State<AdminProgramsScreen> createState() => _AdminProgramsScreenState();
}

class _AdminProgramsScreenState extends State<AdminProgramsScreen> {
  List<AcademicProgramItem> _programs = [];
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _profiles = [];
  String _activePresetKey = 'university';
  bool _isLoading = false;
  bool _isSaving = false;
  StreamSubscription<List<Map<String, dynamic>>>? _programsSub;

  @override
  void initState() {
    super.initState();
    final supabase = SupabaseService.instance;
    if (widget.initialProgramsOverride != null) {
      _programs = List<AcademicProgramItem>.from(
        widget.initialProgramsOverride!,
      );
      _departments = widget.initialDepartmentsOverride ?? const [];
    } else if (!supabase.isLiveMode) {
      _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);
      _departments =
          List<Map<String, dynamic>>.from(MockData.demoAdminDepartments);
      _profiles = MockData.demoStudents
          .map(
            (s) => <String, dynamic>{
              'id': s.id,
              'role': 'student',
              'department_id': s.departmentId,
              'program_id': s.programId,
              'is_approved': true,
            },
          )
          .toList();
      _activePresetKey = 'university';
    } else {
      _programs = [];
      _departments = widget.initialDepartmentsOverride ?? [];
      _profiles = [];
      final user = AuthController.instance.user;
      final adminRole = user.adminRole?.trim().toLowerCase();
      final isSuperAdmin = user.role == UserRole.admin &&
          (adminRole == null || adminRole.isEmpty || adminRole == 'super_admin');
      if (isSuperAdmin) {
        _initLive();
      }
    }
  }

  Future<void> _initLive() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _programsSub?.cancel();
    _programsSub = supabase.streamAcademicPrograms().listen((rows) {
      if (!mounted || rows.isEmpty) return;
      setState(() {
        _programs = rows.map(AcademicProgramItem.fromSupabase).toList();
      });
    }, onError: (_) {});

    await _loadLiveData();
  }

  Future<void> _loadLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        supabase.fetchAcademicPrograms(activeOnly: false),
        supabase.fetchDepartments(),
        supabase.fetchAllProfiles(),
        supabase.fetchSystemSettings(),
      ]);
      if (!mounted) return;
      final progRows = results[0] as List<Map<String, dynamic>>;
      final deptRows = results[1] as List<Map<String, dynamic>>;
      final profRows = results[2] as List<Map<String, dynamic>>;
      final sysRow = results[3] as Map<String, dynamic>?;

      setState(() {
        _programs = progRows.map(AcademicProgramItem.fromSupabase).toList();
        _departments = deptRows;
        _profiles = profRows;
        final preset = sysRow?['institution_preset']?.toString();
        if (preset != null && institutionPresets.containsKey(preset)) {
          _activePresetKey = preset;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load academic programs: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _programsSub?.cancel();
    super.dispose();
  }

  bool get _isDeptAdmin {
    final role = AuthController.instance.user.adminRole?.trim().toLowerCase();
    return role == 'dept_admin';
  }

  int _unitsCountFor(AcademicProgramItem program) {
    return _departments.where((d) {
      final pid = d['program_id']?.toString();
      final slug = d['program_slug']?.toString();
      return pid == program.id || slug == program.slug;
    }).length;
  }

  int _studentsCountFor(AcademicProgramItem program) {
    final deptIds = _departments
        .where(
          (d) =>
              d['program_id']?.toString() == program.id ||
              d['program_slug']?.toString() == program.slug,
        )
        .map((d) => d['id']?.toString())
        .whereType<String>()
        .toSet();
    return _profiles.where((p) {
      if ((p['role'] ?? '').toString().toLowerCase() != 'student') {
        return false;
      }
      final pid = p['program_id']?.toString();
      final did = p['department_id']?.toString();
      return pid == program.id || (did != null && deptIds.contains(did));
    }).length;
  }

  bool _isSchoolOrHscTier(String tierCategory) {
    return tierCategory == 'primary' ||
        tierCategory == 'secondary' ||
        tierCategory == 'higher_secondary';
  }

  List<String> _allowedBillingModels(String tierCategory) {
    return _isSchoolOrHscTier(tierCategory)
        ? const ['monthly', 'fixed_term']
        : const ['fixed_term', 'per_credit', 'monthly'];
  }

  List<String> _allowedTermTypes(String tierCategory) {
    if (tierCategory == 'primary' || tierCategory == 'secondary') {
      return const ['class'];
    }
    if (tierCategory == 'higher_secondary') {
      return const ['year'];
    }
    if (tierCategory == 'undergraduate' || tierCategory == 'postgraduate') {
      return const ['semester', 'year'];
    }
    return const ['semester', 'year', 'class'];
  }

  List<String> _allowedPriorExams(String tierCategory) {
    if (tierCategory == 'primary' || tierCategory == 'secondary') {
      return const [];
    }
    if (tierCategory == 'higher_secondary') {
      return const ['SSC'];
    }
    if (tierCategory == 'undergraduate') {
      return const ['SSC', 'HSC'];
    }
    return const ['SSC', 'HSC', 'UNDERGRAD'];
  }

  bool _supportsBoardExamLabel(String tierCategory) {
    return _isSchoolOrHscTier(tierCategory) || tierCategory == 'custom';
  }

  List<String> _buildOrdinalTerms(int count, String suffix) {
    return List<String>.generate(count, (idx) {
      final n = idx + 1;
      final mod100 = n % 100;
      final ord = (mod100 >= 11 && mod100 <= 13)
          ? 'th'
          : (n % 10 == 1
              ? 'st'
              : (n % 10 == 2 ? 'nd' : (n % 10 == 3 ? 'rd' : 'th')));
      return '$n$ord $suffix';
    });
  }

  String _termTypeLabel(String termType, String tierCategory) {
    if (termType == 'class') return 'Class (Play – Class 10)';
    if (termType == 'year') {
      if (tierCategory == 'higher_secondary') {
        return 'Academic Year (HSC 1st – 2nd Year)';
      }
      if (tierCategory == 'undergraduate') {
        return 'Academic Year (1st – 4th Year Honours)';
      }
      if (tierCategory == 'postgraduate') {
        return 'Academic Year (1st – 2nd Year)';
      }
      return 'Academic Year';
    }
    if (tierCategory == 'undergraduate') {
      return 'Semester (Bi-Semester 8 / Trimester 12)';
    }
    if (tierCategory == 'postgraduate') {
      return 'Semester (2 – 6 Semesters)';
    }
    return 'Semester';
  }

  List<({String label, List<String> terms})> _termPresetsFor(
    String tierCategory,
    String termType,
  ) {
    if (tierCategory == 'undergraduate') {
      if (termType == 'semester') {
        return [
          (
            label: '8 Semesters (Bi-Sem)',
            terms: _buildOrdinalTerms(8, 'Semester'),
          ),
          (
            label: '12 Semesters (Trimester)',
            terms: _buildOrdinalTerms(12, 'Semester'),
          ),
          (
            label: '10 Semesters (5-Year)',
            terms: _buildOrdinalTerms(10, 'Semester'),
          ),
        ];
      }
      if (termType == 'year') {
        return [
          (label: '4 Years (Honours)', terms: _buildOrdinalTerms(4, 'Year')),
          (label: '3 Years (Pass)', terms: _buildOrdinalTerms(3, 'Year')),
          (label: '5 Years (B.Arch/MBBS)', terms: _buildOrdinalTerms(5, 'Year')),
        ];
      }
    }
    if (tierCategory == 'postgraduate') {
      if (termType == 'semester') {
        return [
          (
            label: '2 Semesters (1 Yr)',
            terms: _buildOrdinalTerms(2, 'Semester'),
          ),
          (
            label: '3 Semesters (1.5 Yr)',
            terms: _buildOrdinalTerms(3, 'Semester'),
          ),
          (
            label: '4 Semesters (2 Yr)',
            terms: _buildOrdinalTerms(4, 'Semester'),
          ),
          (
            label: '6 Semesters (Trimester)',
            terms: _buildOrdinalTerms(6, 'Semester'),
          ),
        ];
      }
      if (termType == 'year') {
        return [
          (label: '1 Year (Final)', terms: const ['1st Year']),
          (label: '2 Years (Masters)', terms: _buildOrdinalTerms(2, 'Year')),
        ];
      }
    }
    if (tierCategory == 'higher_secondary' && termType == 'year') {
      return [
        (label: '2 Years (HSC)', terms: const ['HSC 1st Year', 'HSC 2nd Year']),
      ];
    }
    if (tierCategory == 'primary' && termType == 'class') {
      return [
        (
          label: 'Play – Class 5',
          terms: const [
            'Play',
            'Nursery',
            'KG',
            'Class 1',
            'Class 2',
            'Class 3',
            'Class 4',
            'Class 5',
          ],
        ),
        (
          label: 'Class 1 – Class 5',
          terms: const ['Class 1', 'Class 2', 'Class 3', 'Class 4', 'Class 5'],
        ),
      ];
    }
    if (tierCategory == 'secondary' && termType == 'class') {
      return [
        (
          label: 'Class 6 – Class 10',
          terms: const [
            'Class 6',
            'Class 7',
            'Class 8',
            'Class 9',
            'Class 10',
          ],
        ),
      ];
    }
    if (termType == 'semester') {
      return [
        (label: '4 Semesters', terms: _buildOrdinalTerms(4, 'Semester')),
        (label: '8 Semesters', terms: _buildOrdinalTerms(8, 'Semester')),
        (label: '12 Semesters', terms: _buildOrdinalTerms(12, 'Semester')),
      ];
    }
    if (termType == 'year') {
      return [
        (label: '2 Years', terms: _buildOrdinalTerms(2, 'Year')),
        (label: '4 Years', terms: _buildOrdinalTerms(4, 'Year')),
      ];
    }
    return const [
      (
        label: 'Class 1 – Class 5',
        terms: ['Class 1', 'Class 2', 'Class 3', 'Class 4', 'Class 5'],
      ),
      (
        label: 'Class 6 – Class 10',
        terms: ['Class 6', 'Class 7', 'Class 8', 'Class 9', 'Class 10'],
      ),
    ];
  }

  String _creditModeLabel(String mode, {String? tierCategory}) {
    if (tierCategory != null &&
        _isSchoolOrHscTier(tierCategory) &&
        mode == 'closed') {
      return 'Fixed Syllabus';
    }
    switch (mode) {
      case 'open':
        return 'Open Credit';
      case 'hybrid':
        return 'Hybrid Credit';
      case 'closed':
      default:
        return 'Closed (Fixed)';
    }
  }

  String _billingLabel(String model) {
    switch (model) {
      case 'monthly':
        return 'Monthly Tuition';
      case 'per_credit':
        return 'Per-Credit Fee';
      case 'fixed_term':
      default:
        return 'Fixed Term Fee';
    }
  }

  Future<void> _toggleProgramEnabled(AcademicProgramItem program, bool next) async {
    final enabledCount = _programs.where((p) => p.isEnabled).length;
    if (!next && enabledCount <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'At least one academic program must remain enabled for the institution.',
          ),
        ),
      );
      return;
    }

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _programs = _programs
            .map((p) => p.slug == program.slug ? p.copyWith(isEnabled: next) : p)
            .toList();
      });
      return;
    }

    setState(() => _isSaving = true);
    try {
      await supabase.updateAcademicProgram(program.id, {'is_enabled': next});
      await supabase.insertAuditLog({
        'category': 'Curriculum',
        'title': next ? 'Program Tier Enabled' : 'Program Tier Disabled',
        'description': '${program.name} (${program.slug}) set to ${next ? 'ON' : 'OFF'}.',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update program: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _openPresetSheet(InstitutionPresetDef preset) {
    final diff = computePresetDiff(_programs, preset);
    final colors = context.appColors;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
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
                    'Apply Preset: ${preset.label}',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    preset.shortDescription,
                    style: TextStyle(fontSize: 13, color: colors.fgMuted),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _buildDiffBlock(
                    colors,
                    title: 'Will Turn ON (${diff.turningOn.length})',
                    items: diff.turningOn.map((e) => e.shortLabel).toList(),
                    accent: colors.success,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _buildDiffBlock(
                    colors,
                    title: 'Will Turn OFF (${diff.turningOff.length})',
                    items: diff.turningOff.map((e) => e.shortLabel).toList(),
                    accent: colors.warning,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _buildDiffBlock(
                    colors,
                    title: 'Remains Active (${diff.unchangedOn.length})',
                    items: diff.unchangedOn.map((e) => e.shortLabel).toList(),
                    accent: colors.brand,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: UcButton(
                          label: 'Cancel',
                          variant: UcButtonVariant.outline,
                          height: 48,
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: UcButton(
                          label: 'Apply Preset',
                          height: 48,
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _applyPreset(preset);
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

  Widget _buildDiffBlock(
    AppColors colors, {
    required String title,
    required List<String> items,
    required Color accent,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            items.isEmpty ? 'None' : items.join(', '),
            style: TextStyle(fontSize: 13, color: colors.fg),
          ),
        ],
      ),
    );
  }

  Future<void> _applyPreset(InstitutionPresetDef preset) async {
    final targetSlugs = preset.enabledProgramSlugs.toSet();
    final resultingEnabledCount = _programs.where((p) {
      if (targetSlugs.contains(p.slug)) return true;
      return p.isBuiltIn ? false : p.isEnabled;
    }).length;
    if (resultingEnabledCount == 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Preset cannot leave zero enabled programs.'),
          ),
        );
      }
      return;
    }

    final supabase = SupabaseService.instance;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _activePresetKey = preset.key;
        _programs = _programs.map((p) {
          if (targetSlugs.contains(p.slug)) {
            return p.copyWith(isEnabled: true);
          }
          if (p.isBuiltIn) {
            return p.copyWith(isEnabled: false);
          }
          return p;
        }).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Preset applied: ${preset.label}')),
      );
      _maybeOfferStarterSeed(targetSlugs);
      return;
    }

    setState(() => _isSaving = true);
    try {
      for (final p in _programs) {
        final next = targetSlugs.contains(p.slug)
            ? true
            : (p.isBuiltIn ? false : p.isEnabled);
        if (next != p.isEnabled) {
          await supabase.updateAcademicProgram(p.id, {'is_enabled': next});
        }
      }
      await supabase.updateSystemInstitutionPreset(preset.key);
      await supabase.insertAuditLog({
        'category': 'Curriculum',
        'title': 'Institution Preset Applied',
        'description': 'Applied preset "${preset.label}" (${preset.key}).',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveData();
      if (!mounted) return;
      setState(() => _activePresetKey = preset.key);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Preset applied: ${preset.label}')),
      );
      _maybeOfferStarterSeed(targetSlugs);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Preset update failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _maybeOfferStarterSeed(Set<String> enabledSlugs) {
    for (final p in _programs) {
      if (enabledSlugs.contains(p.slug) &&
          _unitsCountFor(p) == 0 &&
          bangladeshProgramSeedTemplates.containsKey(p.slug)) {
        _openSeedModal(p);
        break;
      }
    }
  }

  void _openSeedModal(AcademicProgramItem program) {
    final template = bangladeshProgramSeedTemplates[program.slug];
    if (template == null) return;
    final colors = context.appColors;
    var includeSubjects = true;

    pushFormScreen<void>(
      context,
      title: 'Seed Curriculum Template',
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
                        template.title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        template.description,
                        style: TextStyle(fontSize: 13, color: colors.fgMuted),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      ...template.units.map(
                        (u) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: colors.surface2,
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(color: colors.line),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${u.code} · ${u.name}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: colors.fg,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${u.termLabels.length} terms • ${u.subjects.length} NCTB subjects',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Include NCTB Starter Subjects',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        value: includeSubjects,
                        onChanged: (v) =>
                            setSheetState(() => includeSubjects = v),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      UcButton(
                        label: 'Provision Starter Structure',
                        width: double.infinity,
                        height: 48,
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _executeSeed(
                            program: program,
                            template: template,
                            includeSubjects: includeSubjects,
                          );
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

  Future<void> _executeSeed({
    required AcademicProgramItem program,
    required BangladeshProgramSeedTemplate template,
    required bool includeSubjects,
  }) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      final existingCodes = _departments
          .map((d) => (d['code'] ?? '').toString().toUpperCase())
          .toSet();
      var addedUnits = 0;
      var addedSubjects = 0;
      final nextDepts = List<Map<String, dynamic>>.from(_departments);
      for (final unit in template.units) {
        if (!existingCodes.contains(unit.code.toUpperCase())) {
          nextDepts.add({
            'id': 'dept-${unit.code.toLowerCase()}',
            'code': unit.code,
            'name': unit.name,
            'program_id': program.id,
            'program_slug': program.slug,
            'grading_scale': program.gradingScale,
            'credit_mode': unit.creditMode,
            'billing_model': unit.billingModel,
            'term_labels': unit.termLabels,
          });
          existingCodes.add(unit.code.toUpperCase());
          addedUnits++;
          if (includeSubjects) {
            addedSubjects += unit.subjects.length;
          }
        }
      }
      setState(() => _departments = nextDepts);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Provisioned $addedUnits unit(s) and $addedSubjects subject(s).',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final res = await supabase.seedBangladeshProgramTemplate(
        template: template,
        programId: program.id,
        includeSubjects: includeSubjects,
      );
      await supabase.insertAuditLog({
        'category': 'Curriculum',
        'title': 'NCTB Starter Structure Provisioned',
        'description':
            'Seeded ${res.createdUnits} unit(s) & ${res.createdSubjects} subject(s) for ${program.name}.',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Provisioned ${res.createdUnits} unit(s) & ${res.createdSubjects} subject(s).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Starter seed failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _openProgramEditor({AcademicProgramItem? existing}) {
    final colors = context.appColors;
    final isCreate = existing == null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final shortCtrl = TextEditingController(text: existing?.shortLabel ?? '');
    final termsCtrl = TextEditingController(
      text: existing?.termLabels.join(', ') ??
          '1st Semester, 2nd Semester, 3rd Semester, 4th Semester',
    );
    final boardCtrl = TextEditingController(
      text: existing?.boardExamName ?? '',
    );
    final tuitionCtrl = TextEditingController(
      text: (existing?.defaultTuitionAmount ?? 15000).round().toString(),
    );
    final baseFeeCtrl = TextEditingController(
      text: (existing?.baseTermFee ?? 3000).round().toString(),
    );
    final perCreditCtrl = TextEditingController(
      text: (existing?.perCreditRate ?? 2500).round().toString(),
    );
    final minCreditCtrl = TextEditingController(
      text: (existing?.minCredits ?? 9).toString(),
    );
    final maxCreditCtrl = TextEditingController(
      text: (existing?.maxCredits ?? 18).toString(),
    );
    final honorCreditCtrl = TextEditingController(
      text: (existing?.honorMaxCredits ?? 21).toString(),
    );

    final tierCategory = existing?.tierCategory ?? 'custom';
    final isNonCreditTier = _isSchoolOrHscTier(tierCategory);
    final allowedTermTypes = _allowedTermTypes(tierCategory);
    final allowedBillingModels = _allowedBillingModels(tierCategory);
    final allowedPriorExams = _allowedPriorExams(tierCategory);
    final showBoardExamField = _supportsBoardExamLabel(tierCategory);

    var termType = existing?.termType ?? allowedTermTypes.first;
    if (!allowedTermTypes.contains(termType)) {
      termType = allowedTermTypes.first;
    }
    var creditMode = isNonCreditTier
        ? 'closed'
        : (existing?.defaultCreditMode ?? 'hybrid');
    var gradingScale = isNonCreditTier
        ? 'gpa_5'
        : (existing?.gradingScale ?? 'cgpa_4');
    var billingModel = existing?.billingModel ?? allowedBillingModels.first;
    if (!allowedBillingModels.contains(billingModel)) {
      billingModel = allowedBillingModels.first;
    }
    var enableNow = existing?.isEnabled ?? true;
    final priorExams = List<String>.from(
      (existing?.requiredPriorExams ?? []).where(allowedPriorExams.contains),
    );

    pushFormScreen<void>(
      context,
      title: isCreate ? 'New Academic Program' : 'Edit Program',
      onDispose: () {
        nameCtrl.dispose();
        shortCtrl.dispose();
        termsCtrl.dispose();
        boardCtrl.dispose();
        tuitionCtrl.dispose();
        baseFeeCtrl.dispose();
        perCreditCtrl.dispose();
        minCreditCtrl.dispose();
        maxCreditCtrl.dispose();
        honorCreditCtrl.dispose();
      },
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
                        isCreate
                            ? 'Create Custom Program'
                            : 'Configure ${existing.shortLabel}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: nameCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Program Name'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: shortCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Short Label'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: termsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Term Labels (comma-separated)',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: termType,
                        decoration:
                            const InputDecoration(labelText: 'Term Type'),
                        items: allowedTermTypes
                            .map(
                              (t) => DropdownMenuItem(
                                value: t,
                                child: Text(_termTypeLabel(t, tierCategory)),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setSheetState(() {
                              termType = v;
                              final nextPresets =
                                  _termPresetsFor(tierCategory, v);
                              if (nextPresets.isNotEmpty) {
                                termsCtrl.text =
                                    nextPresets.first.terms.join(', ');
                              }
                            });
                          }
                        },
                      ),
                      Builder(
                        builder: (_) {
                          final presets =
                              _termPresetsFor(tierCategory, termType);
                          if (presets.length <= 1) {
                            return const SizedBox.shrink();
                          }
                          final currentNorm = termsCtrl.text
                              .split(',')
                              .map((e) => e.trim().toLowerCase())
                              .where((e) => e.isNotEmpty)
                              .join('|');
                          return Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: presets.map((preset) {
                                final isSelected = currentNorm ==
                                    preset.terms
                                        .map((e) => e.toLowerCase())
                                        .join('|');
                                return ChoiceChip(
                                  label: Text(
                                    preset.label,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  selected: isSelected,
                                  onSelected: (_) {
                                    setSheetState(() {
                                      termsCtrl.text =
                                          preset.terms.join(', ');
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (isNonCreditTier)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface2,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(color: colors.line),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Curriculum Model',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fg,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  'Fixed National Curriculum',
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: creditMode,
                          decoration:
                              const InputDecoration(labelText: 'Credit Mode'),
                          items: const [
                            DropdownMenuItem(
                              value: 'closed',
                              child: Text('Closed (Fixed)'),
                            ),
                            DropdownMenuItem(
                              value: 'hybrid',
                              child: Text('Hybrid Credit'),
                            ),
                            DropdownMenuItem(
                              value: 'open',
                              child: Text('Open Credit'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setSheetState(() => creditMode = v);
                          },
                        ),
                        if (creditMode != 'closed') ...[
                          const SizedBox(height: AppSpacing.sm),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: minCreditCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Min Cr',
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: TextField(
                                  controller: maxCreditCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Max Cr',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextField(
                            controller: honorCreditCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Honor Max Credits',
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: gradingScale,
                        decoration:
                            const InputDecoration(labelText: 'Grading Scale'),
                        items: isNonCreditTier
                            ? const [
                                DropdownMenuItem(
                                  value: 'gpa_5',
                                  child: Text('BD Board GPA 5.00'),
                                ),
                              ]
                            : const [
                                DropdownMenuItem(
                                  value: 'gpa_5',
                                  child: Text('BD Board GPA 5.00'),
                                ),
                                DropdownMenuItem(
                                  value: 'cgpa_4',
                                  child: Text('UGC CGPA 4.00'),
                                ),
                              ],
                        onChanged: (v) {
                          if (v != null) setSheetState(() => gradingScale = v);
                        },
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: billingModel,
                        decoration:
                            const InputDecoration(labelText: 'Billing Model'),
                        items: allowedBillingModels
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(_billingLabel(m)),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setSheetState(() => billingModel = v);
                        },
                      ),
                      if (showBoardExamField) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: boardCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Board Exam Name (Optional)',
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          if (billingModel == 'per_credit')
                            Expanded(
                              child: TextField(
                                controller: perCreditCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Per-Credit Rate (BDT)',
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: TextField(
                                controller: tuitionCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: billingModel == 'monthly'
                                      ? 'Monthly Tuition (BDT)'
                                      : 'Flat Term Tuition (BDT)',
                                ),
                              ),
                            ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: TextField(
                              controller: baseFeeCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: billingModel == 'monthly'
                                    ? 'Session Fee (BDT)'
                                    : 'Base / Session Fee',
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (allowedPriorExams.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Prior Exam Requirements',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.fgMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: allowedPriorExams.map((ex) {
                            final selected = priorExams.contains(ex);
                            return SizedBox(
                              height: 44,
                              child: FilterChip(
                                label: Text(
                                  ex,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                selected: selected,
                                onSelected: (val) {
                                  setSheetState(() {
                                    if (val) {
                                      priorExams.add(ex);
                                    } else {
                                      priorExams.remove(ex);
                                    }
                                  });
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                      if (isCreate) ...[
                        const SizedBox(height: AppSpacing.sm),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: Colors.white,
                          activeTrackColor: colors.brand,
                          title: const Text(
                            'Enable Program Immediately',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          value: enableNow,
                          onChanged: (v) =>
                              setSheetState(() => enableNow = v),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      UcButton(
                        label: isCreate ? 'Create Program' : 'Save Program',
                        width: double.infinity,
                        height: 48,
                        onPressed: () async {
                          final cleanName = nameCtrl.text.trim();
                          if (cleanName.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Program name is required.'),
                              ),
                            );
                            return;
                          }
                          final labels = termsCtrl.text
                              .split(',')
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList();
                          if (labels.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Enter at least one academic term label.',
                                ),
                              ),
                            );
                            return;
                          }
                          final normalizedLabels =
                              labels.map((e) => e.toLowerCase()).toSet();
                          if (normalizedLabels.length != labels.length) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Term labels must be unique (duplicate term detected).',
                                ),
                              ),
                            );
                            return;
                          }
                          final safeLabels = labels;
                          final cleanShort = shortCtrl.text.trim().isEmpty
                              ? cleanName
                              : shortCtrl.text.trim();
                          final baseSlug = sanitizeProgramSlug(cleanShort).trim();
                          if (baseSlug.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Program slug cannot be empty.'),
                              ),
                            );
                            return;
                          }
                          var uniqueSlug = existing?.slug ?? baseSlug;
                          if (isCreate) {
                            final existingSlugs = _programs
                                .map((p) => p.slug.toLowerCase())
                                .toSet();
                            if (existingSlugs.contains(uniqueSlug.toLowerCase())) {
                              var suffix = 2;
                              while (existingSlugs.contains(
                                '${baseSlug}_$suffix'.toLowerCase(),
                              )) {
                                suffix++;
                              }
                              uniqueSlug = '${baseSlug}_$suffix';
                            }
                          }

                          final rawTuition = GradingEngine.sanitizeFinite(
                            double.tryParse(tuitionCtrl.text.trim()) ?? 0,
                          );
                          final tuition = rawTuition < 0 ? 0.0 : rawTuition;
                          final rawBaseFee = GradingEngine.sanitizeFinite(
                            double.tryParse(baseFeeCtrl.text.trim()) ?? 0,
                          );
                          final baseFee = rawBaseFee < 0 ? 0.0 : rawBaseFee;
                          final rawPerCr = GradingEngine.sanitizeFinite(
                            double.tryParse(perCreditCtrl.text.trim()) ?? 0,
                          );
                          final perCr = billingModel == 'per_credit'
                              ? (rawPerCr < 0 ? 0.0 : rawPerCr)
                              : 0.0;
                          if (billingModel == 'per_credit' && perCr <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Per-Credit Rate must be greater than 0 for Per-Credit billing.',
                                ),
                              ),
                            );
                            return;
                          }
                          final effectiveCreditMode =
                              isNonCreditTier ? 'closed' : creditMode;
                          final rawMinCr = effectiveCreditMode == 'closed'
                              ? 0
                              : (int.tryParse(minCreditCtrl.text.trim()) ?? 9);
                          final minCr = rawMinCr < 0 ? 0 : rawMinCr;
                          final rawMaxCr = effectiveCreditMode == 'closed'
                              ? 0
                              : (int.tryParse(maxCreditCtrl.text.trim()) ?? 18);
                          final rawHonorCr = effectiveCreditMode == 'closed'
                              ? 0
                              : (int.tryParse(honorCreditCtrl.text.trim()) ??
                                  21);
                          if (effectiveCreditMode != 'closed' &&
                              (rawMaxCr <= 0 ||
                                  minCr > rawMaxCr ||
                                  rawMaxCr > rawHonorCr)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Credit caps must satisfy 0 ≤ Min ≤ Max ≤ Honor Max, with Max > 0.',
                                ),
                              ),
                            );
                            return;
                          }
                          final maxCr = rawMaxCr < 0 ? 0 : rawMaxCr;
                          final honorCr = rawHonorCr < 0 ? 0 : rawHonorCr;
                          final board = showBoardExamField
                              ? boardCtrl.text.trim()
                              : '';

                          final nextItem = AcademicProgramItem(
                            id: existing?.id ??
                                'custom-${DateTime.now().millisecondsSinceEpoch}',
                            slug: uniqueSlug,
                            name: cleanName,
                            shortLabel: cleanShort,
                            tierCategory: tierCategory,
                            isBuiltIn: existing?.isBuiltIn ?? false,
                            isEnabled: enableNow,
                            termType: termType,
                            termLabels: safeLabels,
                            defaultCreditMode: effectiveCreditMode,
                            minCredits: minCr,
                            maxCredits: maxCr,
                            honorMaxCredits: honorCr,
                            gradingScale: gradingScale,
                            boardExamName: board.isEmpty ? null : board,
                            requiredPriorExams: priorExams
                                .where(allowedPriorExams.contains)
                                .toList(),
                            billingModel: billingModel,
                            defaultTuitionAmount: billingModel == 'per_credit'
                                ? (existing?.defaultTuitionAmount ?? 0.0)
                                : tuition,
                            perCreditRate: perCr,
                            baseTermFee: baseFee,
                            terminology: termType == 'class'
                                ? schoolTerminology
                                : (termType == 'year'
                                    ? collegeTerminology
                                    : universityTerminology),
                            sortOrder:
                                existing?.sortOrder ?? _programs.length + 1,
                          );

                          Navigator.pop(ctx);
                          await _saveProgram(nextItem, isCreate: isCreate);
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

  Future<void> _saveProgram(
    AcademicProgramItem item, {
    required bool isCreate,
  }) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        if (isCreate) {
          _programs = [..._programs, item];
        } else {
          _programs = _programs
              .map((p) => p.slug == item.slug ? item : p)
              .toList();
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isCreate
                ? 'Created custom program "${item.shortLabel}".'
                : 'Updated "${item.shortLabel}".',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      if (isCreate) {
        await supabase.upsertAcademicProgram(item.toSupabaseMap());
      } else {
        await supabase.updateAcademicProgram(item.id, item.toSupabaseMap());
      }
      await supabase.insertAuditLog({
        'category': 'Curriculum',
        'title': isCreate
            ? 'Custom Academic Program Created'
            : 'Academic Program Updated',
        'description':
            '${item.name} (${item.gradingScale}, ${item.defaultCreditMode}, ${item.billingModel}).',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': AuthController.instance.user.name,
      });
      await _loadLiveData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isCreate
                ? 'Created custom program "${item.shortLabel}".'
                : 'Updated "${item.shortLabel}".',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Program save failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    if (AuthController.instance.user.role != UserRole.admin || _isDeptAdmin) {
      return Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(title: const Text('Academic Programs')),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: UcCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_outline, size: 40, color: colors.danger),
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
                      'Academic Programs is restricted to Super Admin. Department Admins and non-admin accounts cannot modify institution tiers.',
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

    final enabledCount = _programs.where((p) => p.isEnabled).length;
    final advisingCount = _programs
        .where((p) => p.isEnabled && p.defaultCreditMode != 'closed')
        .length;
    final activePreset = institutionPresets[_activePresetKey];

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Academic Programs'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_isLoading || _isSaving)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  UcCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Bangladesh Multi-Tier Architecture',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: colors.fg,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Configure Primary, SSC, HSC, Undergraduate & Postgraduate tiers.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.fgMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            UcButton(
                              label: '+ Custom',
                              height: 44,
                              onPressed: () => _openProgramEditor(),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // 2x2 KPI Grid
                  GridView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: AppSpacing.md,
                      mainAxisSpacing: AppSpacing.md,
                      mainAxisExtent: 92,
                    ),
                    children: [
                      _KpiBox(
                        label: 'Enabled Programs',
                        value: '$enabledCount / ${_programs.length}',
                        colors: colors,
                      ),
                      _KpiBox(
                        label: 'Active Units',
                        value: '${_departments.length}',
                        colors: colors,
                      ),
                      _KpiBox(
                        label: 'Advising Tiers',
                        value: '$advisingCount',
                        colors: colors,
                      ),
                      _KpiBox(
                        label: 'Active Preset',
                        value: activePreset?.label.split(' ').first ?? 'Custom',
                        colors: colors,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  Text(
                    'Institution Presets',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: institutionPresets.values.map((preset) {
                      final isSelected = preset.key == _activePresetKey;
                      return SizedBox(
                        height: 44,
                        child: Material(
                          color: isSelected ? colors.brandSoft : colors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            onTap: () => _openPresetSheet(preset),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.md),
                                border: Border.all(
                                  color:
                                      isSelected ? colors.brand : colors.line,
                                ),
                              ),
                              child: Text(
                                preset.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: isSelected ? colors.brand : colors.fg,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  Text(
                    'Academic Program Tiers (${_programs.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),

                  if (_programs.isEmpty)
                    UcEmptyState(
                      icon: Icons.layers_outlined,
                      title: 'No academic programs loaded',
                      subtitle:
                          'Create a custom program or retry loading from Supabase.',
                      actionLabel: 'Retry',
                      onAction: _loadLiveData,
                    )
                  else
                    ..._programs.map((program) {
                      final unitsCount = _unitsCountFor(program);
                      final studentsCount = _studentsCountFor(program);
                      final hasSeed = bangladeshProgramSeedTemplates
                          .containsKey(program.slug);
                      final termRange = program.termLabels.isEmpty
                          ? 'No terms'
                          : (program.termLabels.length == 1
                              ? program.termLabels.first
                              : '${program.termLabels.first} – ${program.termLabels.last}');

                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: UcCard(
                          borderColor:
                              program.isEnabled ? colors.brand : colors.line,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        UcBadge(
                                          label: program.shortLabel,
                                          variant: program.isEnabled
                                              ? UcBadgeVariant.brand
                                              : UcBadgeVariant.neutral,
                                        ),
                                        if (!program.isBuiltIn)
                                          const UcBadge(
                                            label: 'Custom',
                                            variant: UcBadgeVariant.warning,
                                          ),
                                        if (program.boardExamName != null)
                                          UcBadge(
                                            label: program.boardExamName!,
                                            variant: UcBadgeVariant.success,
                                          ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(
                                    height: 44,
                                    child: Switch.adaptive(
                                      value: program.isEnabled,
                                      onChanged: (v) =>
                                          _toggleProgramEnabled(program, v),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                program.name,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _MetaPill(text: termRange, colors: colors),
                                  _MetaPill(
                                    text: _creditModeLabel(
                                      program.defaultCreditMode,
                                      tierCategory: program.tierCategory,
                                    ),
                                    colors: colors,
                                  ),
                                  _MetaPill(
                                    text: program.gradingScale == 'gpa_5'
                                        ? 'GPA 5.00'
                                        : 'CGPA 4.00',
                                    colors: colors,
                                  ),
                                  _MetaPill(
                                    text: _billingLabel(program.billingModel),
                                    colors: colors,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                '$unitsCount Units • $studentsCount Enrolled Students',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.sm,
                                children: [
                                  if (program.isEnabled &&
                                      unitsCount == 0 &&
                                      hasSeed)
                                    UcButton(
                                      label: 'Seed BD Starter',
                                      height: 44,
                                      variant: UcButtonVariant.primary,
                                      onPressed: () => _openSeedModal(program),
                                    ),
                                  UcButton(
                                    label: 'Configure',
                                    height: 44,
                                    variant: UcButtonVariant.outline,
                                    onPressed: () =>
                                        _openProgramEditor(existing: program),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiBox extends StatelessWidget {
  final String label;
  final String value;
  final AppColors colors;

  const _KpiBox({
    required this.label,
    required this.value,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.fgMuted),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  final String text;
  final AppColors colors;

  const _MetaPill({required this.text, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: colors.line),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.fgMuted,
        ),
      ),
    );
  }
}
