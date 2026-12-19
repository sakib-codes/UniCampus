import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherMaterialsScreen extends StatefulWidget {
  const TeacherMaterialsScreen({super.key});

  @visibleForTesting
  static bool canDeleteMaterial({
    required Map<String, dynamic> materialRow,
    required UserProfile user,
    bool isLiveMode = true,
  }) {
    if (!isLiveMode) return true;
    final rowDept = (materialRow['department_id'] ?? '').toString().trim();
    final userDept = (user.departmentId ?? '').trim();
    if (rowDept.isNotEmpty && userDept.isNotEmpty && rowDept != userDept) {
      return false;
    }
    final rowInstId = (materialRow['instructor_id'] ?? '').toString().trim();
    final userId = user.id.trim();
    if (rowInstId.isNotEmpty) {
      return userId.isNotEmpty && rowInstId == userId;
    }
    final rowInstName =
        (materialRow['instructor_name'] ?? '').toString().trim().toLowerCase();
    final userName = user.name.trim().toLowerCase();
    if (rowInstName.isNotEmpty && userName.isNotEmpty) {
      return rowInstName == userName;
    }
    return false;
  }

  static String mapFileFormat(String fileName) {
    final parts = fileName.trim().split('.');
    if (parts.length < 2) return 'PDF';
    final ext = parts.last.trim().toUpperCase();
    const known = {'PDF', 'PPTX', 'PPT', 'DOCX', 'DOC', 'ZIP', 'SQL', 'TXT'};
    if (known.contains(ext)) return ext;
    return ext.isNotEmpty ? ext : 'FILE';
  }

  @visibleForTesting
  static Map<String, dynamic> buildMaterialInsertPayload({
    required String title,
    required String courseCode,
    required Map<String, String> courseTitleByCode,
    required String moduleTag,
    required String type,
    required String format,
    required String fileSize,
    required String? fileUrl,
    required UserProfile user,
    required String uid,
  }) {
    final trimmedCode = courseCode.trim().toUpperCase();
    final normCode = AdvisingEngine.normalizeCourseCode(trimmedCode);
    final resolvedTitle = courseTitleByCode[normCode] ??
        courseTitleByCode[trimmedCode] ??
        trimmedCode;
    final cleanModule = moduleTag.trim();
    return <String, dynamic>{
      'title': title.trim(),
      'course_code': trimmedCode,
      'course_title': resolvedTitle,
      'module_tag': cleanModule.isNotEmpty ? cleanModule : 'Course Resource',
      'type': type,
      'format': format,
      'file_size': fileSize,
      'file_url': fileUrl,
      if (SupabaseService.isValidUuid(uid)) 'instructor_id': uid,
      'instructor_name': user.name,
      if (SupabaseService.isValidUuid(user.departmentId))
        'department_id': user.departmentId,
    };
  }

  @override
  State<TeacherMaterialsScreen> createState() => _TeacherMaterialsScreenState();
}

class _TeacherMaterialsScreenState extends State<TeacherMaterialsScreen> {
  List<CourseMaterial> _materials = List.from(MockData.materials);
  Map<String, Map<String, dynamic>> _materialMetaById = const {};
  Map<String, String> _courseTitleByCode = const {};
  List<String> _availableCourseCodes = const [];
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
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    final hasValidDept = SupabaseService.isValidUuid(user.departmentId);
    final hasValidUid = SupabaseService.isValidUuid(uid);
    if (!hasValidDept && !hasValidUid) {
      setState(() {
        _materials = const [];
        _materialMetaById = const {};
        _courseTitleByCode = const {};
      });
      return;
    }

    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        supabase.fetchCourseMaterials(
          departmentId: hasValidDept ? user.departmentId : null,
          instructorId: hasValidDept ? null : uid,
        ),
        supabase.fetchSubjects(departmentId: user.departmentId),
        supabase.fetchClassRoutines(
          teacherId: hasValidUid ? uid : null,
        ),
      ]);
      if (!mounted) return;
      final rows = results[0];
      final subjects = results[1];
      final routines = results[2];

      final titleMap = <String, String>{};
      final displayCodesByNorm = <String, String>{};
      for (final s in subjects) {
        final code = SchemaNormalizer.subjectCode(s, normalize: false).trim();
        final norm = AdvisingEngine.normalizeCourseCode(code);
        final title = SchemaNormalizer.subjectTitle(s, fallback: code);
        if (norm.isNotEmpty && title.isNotEmpty) {
          titleMap[norm] = title;
        }
        if (norm.isNotEmpty && code.isNotEmpty) {
          displayCodesByNorm.putIfAbsent(norm, () => code.toUpperCase());
        }
      }
      for (final r in routines) {
        final code = SchemaNormalizer.subjectCode(r, normalize: false).trim();
        final norm = AdvisingEngine.normalizeCourseCode(code);
        final title = SchemaNormalizer.subjectTitle(r, fallback: code);
        if (norm.isNotEmpty && title.isNotEmpty) {
          titleMap.putIfAbsent(norm, () => title);
        }
        if (norm.isNotEmpty && code.isNotEmpty) {
          displayCodesByNorm.putIfAbsent(norm, () => code.toUpperCase());
        }
      }
      final sortedCodes = displayCodesByNorm.values.toList()..sort();

      final metaById = <String, Map<String, dynamic>>{
        for (final row in rows)
          if ((row['id'] ?? '').toString().isNotEmpty)
            row['id'].toString(): row,
      };
      setState(() {
        _materials = rows.map(CourseMaterial.fromSupabase).toList();
        _materialMetaById = metaById;
        _courseTitleByCode = titleMap;
        _availableCourseCodes = sortedCodes;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load materials: $e')),
        );
      }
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
          courseTitleByCode: _courseTitleByCode,
          availableCourseCodes: _availableCourseCodes,
          onDemoInsert: (mat) {
            setState(() => _materials.insert(0, mat));
          },
          onReloadLive: _loadLiveMaterials,
        );
      },
    );
  }

  bool _canDelete(CourseMaterial mat) {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) return true;
    final user = AuthController.instance.user.copyWith(
      id: supabase.currentUser?.id ?? AuthController.instance.user.id,
    );
    final row = _materialMetaById[mat.id] ??
        <String, dynamic>{
          'instructor_name': mat.uploadedBy,
        };
    return TeacherMaterialsScreen.canDeleteMaterial(
      materialRow: row,
      user: user,
      isLiveMode: true,
    );
  }

  Future<void> _deleteMaterial(CourseMaterial mat) async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && !_canDelete(mat)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only the uploading instructor can delete this material.'),
          ),
        );
      }
      return;
    }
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

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          title: Text(
            AppLocale.pick(
              'Faculty Course Materials Manager',
              'শিক্ষক পাঠ্যসামগ্রী ব্যবস্থাপক',
            ),
          ),
        ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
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
            const UcLoadingIndicator(minHeight: 220)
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
                      if (_canDelete(mat))
                        IconButton(
                          style: ucDangerIconStyle(colors),
                          icon: const Icon(Icons.delete_outline, size: 18),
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
    ),
    );
  }
}

class _UploadMaterialSheet extends StatefulWidget {
  final AppColors colors;
  final Map<String, String> courseTitleByCode;
  final List<String> availableCourseCodes;
  final ValueChanged<CourseMaterial> onDemoInsert;
  final Future<void> Function() onReloadLive;

  const _UploadMaterialSheet({
    required this.colors,
    this.courseTitleByCode = const {},
    this.availableCourseCodes = const [],
    required this.onDemoInsert,
    required this.onReloadLive,
  });

  @override
  State<_UploadMaterialSheet> createState() => _UploadMaterialSheetState();
}

class _UploadMaterialSheetState extends State<_UploadMaterialSheet> {
  final TextEditingController _courseCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _moduleCtrl = TextEditingController();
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

  String _mapFormat(String fileName) =>
      TeacherMaterialsScreen.mapFileFormat(fileName);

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
              if (widget.availableCourseCodes.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.availableCourseCodes.map((code) {
                    final isSelected = _courseCtrl.text.trim().toUpperCase() ==
                        code.toUpperCase();
                    return ChoiceChip(
                      label: Text(code),
                      selected: isSelected,
                      selectedColor: colors.brandSoft,
                      onSelected: (selected) {
                        if (selected) {
                          setState(() => _courseCtrl.text = code);
                        }
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              TextField(
                controller: _courseCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Course Code',
                  hintText: 'e.g. CSE-1101',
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
              UcButton(
                label: _pickedFile == null
                    ? 'Choose File (PDF, PPTX, ZIP, SQL)'
                    : _pickedFile!.name,
                variant: UcButtonVariant.outline,
                width: double.infinity,
                height: 44,
                icon: const Icon(Icons.attach_file, size: 16),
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
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Publish Material',
                width: double.infinity,
                isLoading: _isUploading,
                onPressed: () async {
                  final title = _titleCtrl.text.trim();
                  final supabase = SupabaseService.instance;
                  if (supabase.isLiveMode && _courseCtrl.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please enter a course code.'),
                      ),
                    );
                    return;
                  }
                  if (title.isEmpty || _pickedFile == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content:
                            Text('Please enter a title and select a file.'),
                      ),
                    );
                    return;
                  }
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
                  final uid = supabase.currentUser?.id ?? user.id;

                  setState(() => _isUploading = true);
                  if (supabase.isLiveMode && supabase.client != null) {
                    try {
                      final fileUrl = await supabase.uploadFile(
                        bucket: SupabaseService.bucketCourseMaterials,
                        path:
                            '${_courseCtrl.text.trim()}/${DateTime.now().millisecondsSinceEpoch}_${_pickedFile!.name}',
                        bytes: bytes,
                      );
                      await supabase.insertCourseMaterial(
                        TeacherMaterialsScreen.buildMaterialInsertPayload(
                          title: title,
                          courseCode: _courseCtrl.text,
                          courseTitleByCode: widget.courseTitleByCode,
                          moduleTag: _moduleCtrl.text,
                          type: _selectedType,
                          format: format,
                          fileSize: sizeStr,
                          fileUrl: fileUrl,
                          user: user,
                          uid: uid,
                        ),
                      );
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
