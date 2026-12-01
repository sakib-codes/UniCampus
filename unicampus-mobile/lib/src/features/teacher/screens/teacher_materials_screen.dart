import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherMaterialsScreen extends StatefulWidget {
  const TeacherMaterialsScreen({super.key});

  @override
  State<TeacherMaterialsScreen> createState() => _TeacherMaterialsScreenState();
}

class _TeacherMaterialsScreenState extends State<TeacherMaterialsScreen> {
  List<CourseMaterial> _materials = List.from(MockData.materials);
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _materials = [];
      _loadLiveMaterials();
    }
  }

  Future<void> _loadLiveMaterials() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    setState(() => _isLoading = true);
    try {
      final rows = await supabase.fetchCourseMaterials();
      if (!mounted) return;
      setState(() {
        _materials = rows.map(CourseMaterial.fromSupabase).toList();
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openUploadSheet(AppColors colors) {
    pushFormScreen<void>(
      context,
      title: 'Upload Material',
      builder: (ctx) {
        return _UploadMaterialSheet(
          colors: colors,
          onDemoInsert: (mat) {
            setState(() => _materials.insert(0, mat));
          },
          onReloadLive: _loadLiveMaterials,
        );
      },
    );
  }

  Future<void> _deleteMaterial(CourseMaterial mat) async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.deleteCourseMaterial(mat.id);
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
      _materials.removeWhere((m) => m.id == mat.id);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted "${mat.title}"')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Faculty Course Materials Manager'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Upload New Lecture Material',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Supported files: PDF, PPTX, ZIP, SQL (Max 25 MB)',
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
                const SizedBox(height: AppSpacing.lg),
                UcButton(
                  label: 'Select File & Upload',
                  icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                  width: double.infinity,
                  onPressed: () => _openUploadSheet(colors),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'Your Published Materials',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_isLoading)
            const Center(child: CircularProgressIndicator())
          else if (_materials.isEmpty)
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                'No course materials published yet.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
            )
          else
            ..._materials.map((mat) {
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: UcCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Icon(Icons.description, color: colors.brand, size: 30),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mat.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                            Text(
                              '${mat.courseCode} • ${mat.fileSize} • ${mat.uploadDate}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12, color: colors.fgMuted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon:
                            const Icon(Icons.delete_outline, color: Colors.red),
                        tooltip: 'Delete Material',
                        onPressed: () => _deleteMaterial(mat),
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

class _UploadMaterialSheet extends StatefulWidget {
  final AppColors colors;
  final ValueChanged<CourseMaterial> onDemoInsert;
  final Future<void> Function() onReloadLive;

  const _UploadMaterialSheet({
    required this.colors,
    required this.onDemoInsert,
    required this.onReloadLive,
  });

  @override
  State<_UploadMaterialSheet> createState() => _UploadMaterialSheetState();
}

class _UploadMaterialSheetState extends State<_UploadMaterialSheet> {
  final TextEditingController _courseCtrl =
      TextEditingController(text: 'CSE-3101');
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _moduleCtrl =
      TextEditingController(text: 'Module 04');
  String _selectedType = 'Slides';
  PlatformFile? _pickedFile;
  bool _isUploading = false;

  static const int _maxBytes = 26214400; // 25 MB

  @override
  void dispose() {
    _courseCtrl.dispose();
    _titleCtrl.dispose();
    _moduleCtrl.dispose();
    super.dispose();
  }

  String _mapFormat(String fileName) {
    final ext = fileName.split('.').last.toUpperCase();
    if (const {'PDF', 'ZIP', 'PPTX', 'SQL'}.contains(ext)) return ext;
    return 'PDF';
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).clamp(1, 999).toStringAsFixed(0)} KB';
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
                'Upload Course Material',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _courseCtrl,
                decoration: InputDecoration(
                  labelText: 'Course Code',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _titleCtrl,
                decoration: InputDecoration(
                  labelText: 'Material Title',
                  hintText: 'e.g. Lecture 09: Paxos & Replicated Logs',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                children: ['Slides', 'Lab Manual', 'Syllabus', 'Assignment']
                    .map((t) {
                  return ChoiceChip(
                    label: Text(t),
                    selected: _selectedType == t,
                    onSelected: (v) {
                      if (v) setState(() => _selectedType = t);
                    },
                    selectedColor: colors.brandSoft,
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _moduleCtrl,
                decoration: InputDecoration(
                  labelText: 'Module Tag',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await SupabaseService.instance.pickSingleFile(
                    type: FileType.custom,
                    allowedExtensions: const [
                      'pdf',
                      'pptx',
                      'zip',
                      'sql',
                      'docx',
                      'txt',
                    ],
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _pickedFile = picked;
                      if (_titleCtrl.text.trim().isEmpty) {
                        _titleCtrl.text = picked.name;
                      }
                    });
                  }
                },
                icon: const Icon(Icons.attach_file, size: 16),
                label: Text(
                  _pickedFile == null
                      ? 'Choose File (PDF, PPTX, ZIP, SQL)'
                      : _pickedFile!.name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Publish Material',
                width: double.infinity,
                isLoading: _isUploading,
                onPressed: () async {
                  final title = _titleCtrl.text.trim();
                  if (title.isEmpty || _pickedFile == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content:
                            Text('Please enter a title and select a file.'),
                      ),
                    );
                    return;
                  }
                  final supabase = SupabaseService.instance;
                  final bytes =
                      await supabase.readPlatformFileBytes(_pickedFile!);
                  if (bytes == null) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Unable to read the selected file.'),
                      ),
                    );
                    return;
                  }
                  final sizeBytes = bytes.length;
                  if (sizeBytes > _maxBytes) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('File exceeds the 25 MB limit.'),
                      ),
                    );
                    return;
                  }

                  final format = _mapFormat(_pickedFile!.name);
                  final sizeStr = _formatSize(sizeBytes);
                  final user = AuthController.instance.user;

                  setState(() => _isUploading = true);
                  if (supabase.isLiveMode && supabase.client != null) {
                    try {
                      final fileUrl = await supabase.uploadFile(
                        bucket: SupabaseService.bucketCourseMaterials,
                        path:
                            '${_courseCtrl.text.trim()}/${DateTime.now().millisecondsSinceEpoch}_${_pickedFile!.name}',
                        bytes: bytes,
                      );
                      await supabase.insertCourseMaterial({
                        'title': title,
                        'course_code': _courseCtrl.text.trim(),
                        'course_title': _moduleCtrl.text.trim(),
                        'module_tag': _moduleCtrl.text.trim(),
                        'type': _selectedType,
                        'format': format,
                        'file_size': sizeStr,
                        'file_url': fileUrl,
                        'instructor_name': user.name,
                        if (SupabaseService.isValidUuid(user.departmentId))
                          'department_id': user.departmentId,
                      });
                      await widget.onReloadLive();
                    } catch (e) {
                      if (mounted) {
                        setState(() => _isUploading = false);
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(content: Text('Upload failed: $e')),
                        );
                      }
                      return;
                    }
                  } else {
                    widget.onDemoInsert(
                      CourseMaterial(
                        id: 'mat_${DateTime.now().millisecondsSinceEpoch}',
                        title: title,
                        courseCode: _courseCtrl.text.trim(),
                        courseTitle: _moduleCtrl.text.trim(),
                        fileType: format,
                        fileSize: sizeStr,
                        uploadedBy: user.name,
                        uploadDate: 'Just now',
                        type: _selectedType,
                      ),
                    );
                  }

                  if (!mounted) return;
                  Navigator.pop(this.context);
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(content: Text('Published "$title"')),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
