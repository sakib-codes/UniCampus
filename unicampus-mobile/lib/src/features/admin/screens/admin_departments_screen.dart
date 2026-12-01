import 'package:material_ui/material_ui.dart';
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
  int _activeProgramsCount = 4;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _departments = [
      {
        'id': 'dept_cse',
        'code': 'CSE',
        'name': 'Computer Science & Engineering',
        'head': 'Dr. Rafiqul Islam',
        'faculty': 'Faculty of Science & Engineering',
        'office': 'Academic Bldg 1, Floor 4',
        'total_semesters': 8,
        'students': '1,240',
        'facultyCount': '42',
        'status': 'Active',
      },
      {
        'id': 'dept_bba',
        'code': 'BBA',
        'name': 'Business Administration',
        'head': 'Prof. M. A. Jalil',
        'faculty': 'Faculty of Business Studies',
        'office': 'Academic Bldg 2, Floor 2',
        'total_semesters': 8,
        'students': '980',
        'facultyCount': '34',
        'status': 'Active',
      },
      {
        'id': 'dept_eng',
        'code': 'ENG',
        'name': 'English Language & Literature',
        'head': 'Dr. Selina Hossain',
        'faculty': 'Faculty of Arts & Humanities',
        'office': 'Academic Bldg 1, Floor 3',
        'total_semesters': 8,
        'students': '520',
        'facultyCount': '20',
        'status': 'Active',
      },
      {
        'id': 'dept_acc',
        'code': 'ACC',
        'name': 'Accounting & Information Systems',
        'head': 'Dr. K. M. Hasan',
        'faculty': 'Faculty of Business Studies',
        'office': 'Academic Bldg 2, Floor 3',
        'total_semesters': 8,
        'students': '680',
        'facultyCount': '26',
        'status': 'Active',
      },
    ];

    if (SupabaseService.instance.isLiveMode) {
      _departments = [];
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

      setState(() {
        _departments = mapped;
        _activeProgramsCount = programs.length;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openDepartmentEditor(
    AppColors colors, {
    Map<String, dynamic>? existing,
  }) {
    pushFormScreen<void>(
      context,
      title: existing == null ? 'New Department' : 'Edit Department',
      builder: (ctx) {
        return _DepartmentEditorSheet(
          colors: colors,
          existing: existing,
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

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Academic Departments'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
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
                      '${_departments.length} Departments • $_activeProgramsCount Active Programs',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              UcButton(
                label: '+ Add Department',
                height: 44,
                onPressed: () => _openDepartmentEditor(colors),
              ),
            ],
          ),
          if (_isLoading) ...[
            const SizedBox(height: AppSpacing.md),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: AppSpacing.md),
          if (_departments.isEmpty && !_isLoading)
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                'No academic departments found. Tap "+ Add Department" to create one.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
            )
          else
            ..._departments.map((d) {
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
                              '${d['code']} — ${d['name']}',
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
                          IconButton(
                            tooltip: 'Delete Department',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(
                              Icons.delete_outline,
                              color: colors.danger,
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
  final void Function(Map<String, dynamic> dept, bool isEdit) onDemoSaved;
  final Future<void> Function(String msg) onLiveSaved;

  const _DepartmentEditorSheet({
    required this.colors,
    this.existing,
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
  late String _status;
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
      text: (e?['office'] ?? 'Academic Bldg 1').toString(),
    );
    _headCtrl = TextEditingController(text: (e?['head'] ?? '').toString());
    _semestersCtrl = TextEditingController(
      text: (e?['total_semesters'] ?? 8).toString(),
    );
    _status = (e?['status'] ?? 'Active').toString();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _facultyCtrl.dispose();
    _officeCtrl.dispose();
    _headCtrl.dispose();
    _semestersCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    final name = _nameCtrl.text.trim();
    final head = _headCtrl.text.trim();
    final parsedSemesters = int.tryParse(_semestersCtrl.text.trim());
    if (!_isEdit &&
        (parsedSemesters == null || parsedSemesters < 2 || parsedSemesters > 12)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Total semesters must be between 2 and 12.'),
        ),
      );
      return;
    }
    final semesters = (parsedSemesters ?? 8).clamp(2, 12);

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
        'total_semesters': semesters.clamp(2, 12),
        'students': base['students'] ?? '0',
        'facultyCount': base['facultyCount'] ?? '0',
        'status': _status,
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
        await supabase.updateDepartment(id, {
          'code': code,
          'name': name,
          'faculty': _facultyCtrl.text.trim(),
          'office': _officeCtrl.text.trim(),
          'head_teacher_name': head.isEmpty ? null : head,
          'status': _status,
        });
        await supabase.insertAuditLog({
          'category': 'Curriculum',
          'title': 'Updated Department',
          'description': 'Updated $code — $name',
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
          totalSemesters: semesters,
        );
        await supabase.insertAuditLog({
          'category': 'Curriculum',
          'title': 'Created Department',
          'description': 'Created $code — $name with $semesters semesters',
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
                decoration: const InputDecoration(labelText: 'Head of Department'),
              ),
              if (!_isEdit) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _semestersCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Total Semesters (2–12)',
                  ),
                ),
              ] else ...[
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'Active', child: Text('Active')),
                    DropdownMenuItem(value: 'Inactive', child: Text('Inactive')),
                  ],
                  onChanged: (v) {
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
