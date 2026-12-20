import 'package:material_ui/material_ui.dart';
import '../../../core/models/academic_programs.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../auth/controllers/auth_controller.dart';

class AdminDepartmentsScreen extends StatefulWidget {
  const AdminDepartmentsScreen({super.key});

  @override
  State<AdminDepartmentsScreen> createState() => _AdminDepartmentsScreenState();
}

class _AdminDepartmentsScreenState extends State<AdminDepartmentsScreen> {
  late List<Map<String, dynamic>> _departments;
  List<AcademicProgramItem> _programs = [];
  int _activeProgramsCount = 0;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _departments = [];
    _programs = List<AcademicProgramItem>.from(builtInAcademicPrograms);

    if (SupabaseService.instance.isLiveMode) {
      _loadLiveDepartments();
    }
  }

  Future<void> _loadLiveDepartments() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        supabase.fetchDepartments(),
        supabase.fetchAllProfiles(),
        supabase.fetchAcademicPrograms(),
      ]);
      if (!mounted) return;

      final depts = results[0];
      final profiles = results[1];
      final programs = results[2];

      final studentCounts = <String, int>{};
      final facultyCounts = <String, int>{};

      for (final p in profiles) {
        final deptId = (p['department_id'] ?? '').toString();
        if (deptId.isEmpty) continue;
        final role = (p['role'] ?? 'student').toString().toLowerCase();
        if (role == 'teacher' || role == 'faculty') {
          facultyCounts[deptId] = (facultyCounts[deptId] ?? 0) + 1;
        } else if (role == 'student') {
          studentCounts[deptId] = (studentCounts[deptId] ?? 0) + 1;
        }
      }

      final mapped = depts.map((d) {
        final id = (d['id'] ?? '').toString();
        return <String, dynamic>{
          ...d,
          'id': id,
          'code': (d['code'] ?? 'DEPT').toString(),
          'name': (d['name'] ?? 'Department').toString(),
          'head': (d['head_teacher_name'] ?? 'Assigned HOD').toString(),
          'faculty': (d['faculty'] ?? '').toString(),
          'office': (d['office'] ?? '').toString(),
          'total_semesters': d['total_semesters'] ?? 8,
          'students': '${studentCounts[id] ?? 0}',
          'facultyCount': '${facultyCounts[id] ?? 0}',
          'status': (d['status'] ?? 'Active').toString(),
        };
      }).toList();

      final currentUser = AuthController.instance.user;
      final isDeptAdmin =
          currentUser.adminRole?.trim().toLowerCase() == 'dept_admin' &&
              (currentUser.departmentId ?? '').isNotEmpty;
      final scopedDeptId = currentUser.departmentId ?? '';
      final filteredMapped = isDeptAdmin
          ? mapped.where((d) => (d['id'] ?? '').toString() == scopedDeptId).toList()
          : mapped;

      final loadedPrograms =
          programs.map(AcademicProgramItem.fromSupabase).toList();

      setState(() {
        _departments = filteredMapped;
        _programs = loadedPrograms.isNotEmpty
            ? loadedPrograms
            : List<AcademicProgramItem>.from(builtInAcademicPrograms);
        _activeProgramsCount = programs.length;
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

  void _openDepartmentEditor(
    AppColors colors, {
    Map<String, dynamic>? existing,
  }) {
    if (_isDeptAdmin && existing == null) return;
    pushFormScreen<void>(
      context,
      title: existing == null ? 'New Department' : 'Edit Department',
      builder: (ctx) {
        return _DepartmentEditorSheet(
          colors: colors,
          existing: existing,
          programs: _programs,
          isDeptAdmin: _isDeptAdmin,
          onDemoSaved: (dept, isEdit) {
            setState(() {
              if (isEdit) {
                final idx =
                    _departments.indexWhere((d) => d['id'] == dept['id']);
                if (idx >= 0) _departments[idx] = dept;
              } else {
                _departments.add(dept);
              }
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isEdit
                      ? 'Updated ${dept['code']} department'
                      : 'Created ${dept['code']} department',
                ),
              ),
            );
          },
          onLiveSaved: (msg) async {
            await _loadLiveDepartments();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(msg)),
            );
          },
        );
      },
    );
  }

  Future<void> _deleteDepartment(Map<String, dynamic> dept) async {
    if (_isDeptAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Super Admin authority required to delete departments.'),
        ),
      );
      return;
    }
    final id = (dept['id'] ?? '').toString();
    final code = (dept['code'] ?? 'DEPT').toString();
    final supabase = SupabaseService.instance;

    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.deleteDepartment(id);
        final adminUid =
            supabase.currentUser?.id ?? AuthController.instance.user.id;
        await supabase.insertAuditLog({
          'category': 'Curriculum',
          'title': 'Deleted Department',
          'description': 'Removed department $code (${dept['name']})',
          if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
          'actor_name': AuthController.instance.user.name,
        });
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _departments.removeWhere((d) => d['id'] == id);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Removed department $code')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDeptAdmin = _isDeptAdmin;
    final visibleDepartments = isDeptAdmin
        ? _departments
            .where((d) =>
                (d['id'] ?? '').toString() ==
                (AuthController.instance.user.departmentId ?? ''))
            .toList()
        : _departments;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: Text(isDeptAdmin ? 'My Department' : 'Academic Departments'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Department Governance',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    Text(
                      isDeptAdmin
                          ? '${AuthController.instance.user.departmentCode ?? 'Department'} • Assigned Department Scope'
                          : '${visibleDepartments.length} Departments • $_activeProgramsCount Active Programs',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                  ],
                ),
              ),
              if (!isDeptAdmin) ...[
                const SizedBox(width: 8),
                UcButton(
                  label: '+ Add Department',
                  height: 44,
                  onPressed: () => _openDepartmentEditor(colors),
                ),
              ],
            ],
          ),
          if (_isLoading) ...[
            const SizedBox(height: AppSpacing.md),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: AppSpacing.md),
          if (visibleDepartments.isEmpty && !_isLoading)
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                isDeptAdmin
                    ? 'No assigned department found for your account.'
                    : 'No academic departments found. Tap "+ Add Department" to create one.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
            )
          else
            ...visibleDepartments.map((d) {
              final status = (d['status'] ?? 'Active').toString();
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: UcCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${d['code']} · ${d['name']}',
                              maxLines: 2,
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
                            label: (d['grading_scale']?.toString() == 'gpa_5')
                                ? 'GPA 5.00'
                                : 'CGPA 4.00',
                            variant: UcBadgeVariant.neutral,
                          ),
                          const SizedBox(width: 6),
                          UcBadge(
                            label: status,
                            variant: status == 'Active'
                                ? UcBadgeVariant.brand
                                : UcBadgeVariant.warning,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Department Head: ${d['head']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: colors.fgMuted),
                      ),
                      if ((d['office'] ?? '').toString().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          (d['office'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: colors.fgMuted),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      const Divider(),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${d['students']} Enrolled Students',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: colors.fg),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${d['facultyCount'] ?? d['faculty']} Faculty Members',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: TextStyle(fontSize: 12, color: colors.fg),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: 'Edit Department',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(Icons.edit_outlined, color: colors.brand),
                            onPressed: () =>
                                _openDepartmentEditor(colors, existing: d),
                          ),
                          if (!isDeptAdmin)
                            IconButton(
                              tooltip: 'Delete Department',
                              style: ucDangerIconStyle(colors),
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 18,
                              ),
                              onPressed: () => _deleteDepartment(d),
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
    );
  }
}

class _DepartmentEditorSheet extends StatefulWidget {
  final AppColors colors;
  final Map<String, dynamic>? existing;
  final List<AcademicProgramItem> programs;
  final bool isDeptAdmin;
  final void Function(Map<String, dynamic> dept, bool isEdit) onDemoSaved;
  final Future<void> Function(String msg) onLiveSaved;

  const _DepartmentEditorSheet({
    required this.colors,
    this.existing,
    this.programs = const [],
    this.isDeptAdmin = false,
    required this.onDemoSaved,
    required this.onLiveSaved,
  });

  @override
  State<_DepartmentEditorSheet> createState() => _DepartmentEditorSheetState();
}

class _DepartmentEditorSheetState extends State<_DepartmentEditorSheet> {
  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _facultyCtrl;
  late final TextEditingController _officeCtrl;
  late final TextEditingController _headCtrl;
  late final TextEditingController _semestersCtrl;
  late final TextEditingController _perCreditRateCtrl;
  late final TextEditingController _monthlyFeeCtrl;
  late String _status;
  String? _programId;
  late String _creditMode;
  late String _billingModel;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _codeCtrl = TextEditingController(text: (e?['code'] ?? '').toString());
    _nameCtrl = TextEditingController(text: (e?['name'] ?? '').toString());
    _facultyCtrl = TextEditingController(
      text: (e?['faculty'] ?? 'Faculty of Science & Engineering').toString(),
    );
    _officeCtrl = TextEditingController(
      text: (e?['office'] ?? '').toString(),
    );
    _headCtrl = TextEditingController(text: (e?['head'] ?? '').toString());
    _semestersCtrl = TextEditingController(
      text: (e?['total_semesters'] ?? 8).toString(),
    );
    _perCreditRateCtrl = TextEditingController(
      text: (e?['per_credit_rate'] ?? '').toString(),
    );
    _monthlyFeeCtrl = TextEditingController(
      text: (e?['monthly_tuition_fee'] ?? '').toString(),
    );
    _status = (e?['status'] ?? 'Active').toString();

    final rawPid = e?['program_id']?.toString();
    final rawSlug = e?['program_slug']?.toString();
    AcademicProgramItem? matchedProg;
    for (final p in widget.programs) {
      if ((rawPid != null && p.id == rawPid) ||
          (rawSlug != null && p.slug == rawSlug)) {
        matchedProg = p;
        break;
      }
    }
    _programId = matchedProg?.id ??
        (widget.programs.isNotEmpty ? widget.programs.first.id : null);
    final rawCreditMode = (e?['credit_mode'] ?? 'inherit').toString();
    _creditMode =
        const ['inherit', 'open', 'closed', 'hybrid'].contains(rawCreditMode)
            ? rawCreditMode
            : 'inherit';
    final rawBilling = (e?['billing_model'] ?? 'inherit').toString();
    _billingModel =
        const ['inherit', 'per_credit', 'fixed_term', 'monthly']
                .contains(rawBilling)
            ? rawBilling
            : 'inherit';
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _facultyCtrl.dispose();
    _officeCtrl.dispose();
    _headCtrl.dispose();
    _semestersCtrl.dispose();
    _perCreditRateCtrl.dispose();
    _monthlyFeeCtrl.dispose();
    super.dispose();
  }

  AcademicProgramItem? get _selectedProgram {
    for (final p in widget.programs) {
      if (p.id == _programId) return p;
    }
    return null;
  }

  List<String> _buildTermLabels(int count, AcademicProgramItem? prog) {
    if (prog != null && prog.termLabels.length == count) {
      return List<String>.from(prog.termLabels);
    }
    final termType = prog?.termType ?? 'semester';
    return List<String>.generate(count, (i) {
      final n = i + 1;
      if (termType == 'class') return 'Class $n';
      if (termType == 'year') return 'Year $n';
      if (n % 100 >= 11 && n % 100 <= 13) return '${n}th Semester';
      switch (n % 10) {
        case 1:
          return '${n}st Semester';
        case 2:
          return '${n}nd Semester';
        case 3:
          return '${n}rd Semester';
        default:
          return '${n}th Semester';
      }
    });
  }

  Future<void> _save() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    final name = _nameCtrl.text.trim();
    final head = _headCtrl.text.trim();
    final parsedSemesters = int.tryParse(_semestersCtrl.text.trim());
    if (parsedSemesters == null || parsedSemesters < 1 || parsedSemesters > 20) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Total semesters must be between 1 and 20.'),
        ),
      );
      return;
    }
    final requestedSemesters = parsedSemesters;
    final dbClampedSemesters =
        SupabaseService.clampDepartmentSemesters(requestedSemesters);
    final prog = _selectedProgram;
    final termLabels = _buildTermLabels(requestedSemesters, prog);
    final perCreditRate = double.tryParse(_perCreditRateCtrl.text.trim());
    final monthlyFee = double.tryParse(_monthlyFeeCtrl.text.trim());

    if (code.isEmpty || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Department code and name are required.'),
        ),
      );
      return;
    }

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      final base = widget.existing ?? <String, dynamic>{};
      final saved = <String, dynamic>{
        ...base,
        'id': base['id'] ?? 'dept_${DateTime.now().millisecondsSinceEpoch}',
        'code': code,
        'name': name,
        'head': head.isEmpty ? 'TBA' : head,
        'faculty': _facultyCtrl.text.trim(),
        'office': _officeCtrl.text.trim(),
        'total_semesters': requestedSemesters,
        'term_labels': termLabels,
        if (prog != null) 'program_id': prog.id,
        if (prog != null) 'program_slug': prog.slug,
        if (prog != null) 'grading_scale': prog.gradingScale,
        'credit_mode': _creditMode,
        'billing_model': _billingModel,
        if (perCreditRate != null && perCreditRate >= 0)
          'per_credit_rate': perCreditRate,
        if (monthlyFee != null && monthlyFee >= 0)
          'monthly_tuition_fee': monthlyFee,
        'students': base['students'] ?? '0',
        'facultyCount': base['facultyCount'] ?? '0',
        'status': widget.isDeptAdmin ? (base['status'] ?? 'Active') : _status,
      };
      widget.onDemoSaved(saved, _isEdit);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() => _saving = true);
    try {
      final adminUid =
          supabase.currentUser?.id ?? AuthController.instance.user.id;
      if (_isEdit) {
        final id = (widget.existing!['id'] ?? '').toString();
        final updates = <String, dynamic>{
          if (!widget.isDeptAdmin) 'code': code,
          'name': name,
          'faculty': _facultyCtrl.text.trim(),
          'office': _officeCtrl.text.trim(),
          if (!widget.isDeptAdmin)
            'head_teacher_name': head.isEmpty ? null : head,
          if (!widget.isDeptAdmin) 'status': _status,
          if (!widget.isDeptAdmin &&
              prog != null &&
              SupabaseService.isValidUuid(prog.id))
            'program_id': prog.id,
          'credit_mode': _creditMode,
          'billing_model': _billingModel,
          if (perCreditRate != null && perCreditRate >= 0)
            'per_credit_rate': perCreditRate,
          if (monthlyFee != null && monthlyFee >= 0)
            'monthly_tuition_fee': monthlyFee,
          'total_semesters': dbClampedSemesters,
        };
        await supabase.updateDepartment(id, updates);
        await supabase.insertAuditLog({
          'category': 'Curriculum',
          'title': 'Updated Department',
          'description': 'Updated $code ($name)',
          if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
          'actor_name': AuthController.instance.user.name,
        });
        if (!mounted) return;
        Navigator.of(context).pop();
        await widget.onLiveSaved('Updated $code department');
      } else {
        await supabase.createDepartmentWithSemesters(
          code: code,
          name: name,
          faculty: _facultyCtrl.text.trim(),
          office: _officeCtrl.text.trim(),
          headTeacherName: head,
          totalSemesters: requestedSemesters,
          programId: prog?.id,
          creditMode: _creditMode,
          billingModel: _billingModel == 'inherit' ? null : _billingModel,
          perCreditRate: perCreditRate,
          monthlyTuitionFee: monthlyFee,
          termLabels: termLabels,
        );
        await supabase.insertAuditLog({
          'category': 'Curriculum',
          'title': 'Created Department',
          'description':
              'Created $code ($name) with $requestedSemesters term(s)',
          if (SupabaseService.isValidUuid(adminUid)) 'actor_id': adminUid,
          'actor_name': AuthController.instance.user.name,
        });
        if (!mounted) return;
        Navigator.of(context).pop();
        await widget.onLiveSaved('Created $code department');
      }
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
                _isEdit ? 'Edit Department' : 'Create Department',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _codeCtrl,
                enabled: !widget.isDeptAdmin,
                decoration:
                    const InputDecoration(labelText: 'Department Code (e.g. EEE)'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Department Name'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _facultyCtrl,
                decoration: const InputDecoration(labelText: 'Faculty / School'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _officeCtrl,
                decoration: const InputDecoration(labelText: 'Office Location'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _headCtrl,
                enabled: !widget.isDeptAdmin,
                decoration: InputDecoration(
                  labelText: 'Head of Department',
                  helperText: widget.isDeptAdmin
                      ? 'HOD reassignment requires Super Admin authority'
                      : null,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _semestersCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Total Semesters / Terms (1–20)',
                ),
              ),
              if (widget.programs.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: widget.programs.any((p) => p.id == _programId)
                      ? _programId
                      : null,
                  decoration: InputDecoration(
                    labelText: widget.isDeptAdmin
                        ? 'Academic Program (Locked)'
                        : 'Academic Program',
                  ),
                  items: widget.programs
                      .map(
                        (p) => DropdownMenuItem<String>(
                          value: p.id,
                          child: Text(
                            p.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: widget.isDeptAdmin
                      ? null
                      : (v) {
                          if (v == null) return;
                          setState(() {
                            _programId = v;
                            final prog = _selectedProgram;
                            if (prog != null && !_isEdit) {
                              _creditMode = prog.defaultCreditMode;
                              _semestersCtrl.text =
                                  prog.termLabels.length.toString();
                            }
                          });
                        },
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _creditMode,
                decoration: const InputDecoration(labelText: 'Credit Mode'),
                items: const [
                  DropdownMenuItem(
                    value: 'inherit',
                    child: Text('Inherit from Program (Recommended)'),
                  ),
                  DropdownMenuItem(value: 'open', child: Text('Open Credit')),
                  DropdownMenuItem(value: 'closed', child: Text('Closed Credit')),
                  DropdownMenuItem(value: 'hybrid', child: Text('Hybrid')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _creditMode = v);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _billingModel,
                decoration: const InputDecoration(labelText: 'Billing Model'),
                items: const [
                  DropdownMenuItem(
                    value: 'inherit',
                    child: Text('Inherit from Program'),
                  ),
                  DropdownMenuItem(
                    value: 'per_credit',
                    child: Text('Per Credit'),
                  ),
                  DropdownMenuItem(
                    value: 'fixed_term',
                    child: Text('Fixed Term'),
                  ),
                  DropdownMenuItem(
                    value: 'monthly',
                    child: Text('Monthly Tuition'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _billingModel = v);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _perCreditRateCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Per-Credit Rate (BDT)',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _monthlyFeeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Monthly Fee (BDT)',
                      ),
                    ),
                  ),
                ],
              ),
              if (_isEdit) ...[
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _status,
                  decoration: InputDecoration(
                    labelText: widget.isDeptAdmin ? 'Status (Locked)' : 'Status',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Active', child: Text('Active')),
                    DropdownMenuItem(value: 'Inactive', child: Text('Inactive')),
                  ],
                  onChanged: widget.isDeptAdmin
                      ? null
                      : (v) {
                          if (v != null) setState(() => _status = v);
                        },
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: _isEdit ? 'Save Department' : 'Create Department & Semesters',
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
