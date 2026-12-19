import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../auth/controllers/auth_controller.dart';

class TeacherNoticesScreen extends StatefulWidget {
  const TeacherNoticesScreen({super.key});

  @visibleForTesting
  static bool canDeleteNotice(
    NoticeItem notice,
    UserProfile user, {
    bool isLiveMode = true,
  }) {
    if (!isLiveMode) return true;
    final uid = user.id.trim();
    final authorId = (notice.authorId ?? '').trim();
    if (uid.isEmpty || authorId.isEmpty || authorId != uid) {
      return false;
    }
    if (notice.departmentName.trim().toLowerCase() == 'campus wide') {
      return false;
    }
    final userDept = (user.departmentId ?? '').trim();
    final noticeDept = (notice.departmentId ?? '').trim();
    if (userDept.isNotEmpty && noticeDept.isNotEmpty && noticeDept != userDept) {
      return false;
    }
    return true;
  }

  @override
  State<TeacherNoticesScreen> createState() => _TeacherNoticesScreenState();
}

class _TeacherNoticesScreenState extends State<TeacherNoticesScreen> {
  static const int _maxAttachmentBytes = 10 * 1024 * 1024;
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController();
  String _category = 'Academic';
  String _targetRole = 'student'; // Strictly never 'admin' for teachers per RLS
  bool _isPinned = false;
  PlatformFile? _pickedAttachment;
  bool _isPublishing = false;

  List<NoticeItem> _recentNotices = List.from(MockData.notices.take(2));
  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _recentNotices = [];
      _loadLiveNotices();
    }
  }

  Future<void> _loadLiveNotices() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    try {
      final rows = await supabase.fetchNotices(
        departmentId: SupabaseService.isValidUuid(user.departmentId)
            ? user.departmentId
            : null,
      );
      if (!mounted) return;
      List<NoticeItem> scopeRows(List<Map<String, dynamic>> raw) {
        return raw
            .where((r) {
              final st = (r['status'] ?? 'published').toString().trim().toLowerCase();
              if (st == 'draft' || st == 'archived') return false;
              final authorId = (r['author_id'] ?? '').toString().trim();
              final uid = (supabase.currentUser?.id ?? user.id).trim();
              if (uid.isNotEmpty && authorId == uid) return true;
              return SupabaseService.isNoticeTargetedToUser(r, user);
            })
            .map(NoticeItem.fromSupabase)
            .toList();
      }

      setState(() {
        _recentNotices = scopeRows(rows);
      });

      _noticesSub?.cancel();
      _noticesSub = supabase.streamNotices().listen((rows) {
        if (!mounted) return;
        setState(() {
          _recentNotices = scopeRows(rows);
        });
      }, onError: (_) {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load notices: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _noticesSub?.cancel();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _broadcastNotice() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter both a notice title and body.'),
        ),
      );
      return;
    }

    final supabase = SupabaseService.instance;
    final user = AuthController.instance.user;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _recentNotices.insert(
          0,
          NoticeItem(
            id: 'not_${DateTime.now().millisecondsSinceEpoch}',
            title: title,
            category: _category,
            date: 'Just now',
            author: user.name,
            authorRole: user.department,
            content: body,
            isPinned: _isPinned,
            attachmentName: _pickedAttachment?.name,
            departmentName: user.department,
            departmentId: user.departmentId,
            authorId: user.id,
          ),
        );
        _titleCtrl.clear();
        _bodyCtrl.clear();
        _pickedAttachment = null;
        _isPinned = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notice broadcast successfully')),
      );
      return;
    }

    if (!SupabaseService.isValidUuid(user.departmentId) ||
        user.department == 'Campus Wide') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Your faculty profile requires an assigned department before publishing notices.',
          ),
        ),
      );
      return;
    }

    setState(() => _isPublishing = true);
    try {
      final uid = supabase.currentUser?.id ?? user.id;
      final attachments = <Map<String, dynamic>>[];

      if (_pickedAttachment != null) {
        final bytes = await supabase.readPlatformFileBytes(_pickedAttachment!);
        if (bytes != null) {
          final url = await supabase.uploadFile(
            bucket: SupabaseService.bucketNotices,
            path:
                'notices/${DateTime.now().millisecondsSinceEpoch}_${_pickedAttachment!.name}',
            bytes: bytes,
          );
          if (url != null) {
            attachments.add({
              'name': _pickedAttachment!.name,
              'size':
                  '${(bytes.length / 1024).clamp(1, 99999).toStringAsFixed(0)} KB',
              'url': url,
            });
          }
        }
      }

      await supabase.createNotice({
        'title': title,
        'body': body,
        'category': _category,
        'target_role': _targetRole,
        'department_id': user.departmentId,
        'department_name': user.department,
        if (SupabaseService.isValidUuid(uid)) 'author_id': uid,
        'author_name': user.name,
        'pinned': _isPinned,
        if (attachments.isNotEmpty) 'attachments': attachments,
      });

      unawaited(
        PushNotificationService.instance.sendPushNotification(
          title: 'Notice: $title',
          body: body,
          targetType: _targetRole == 'all'
              ? PushTargetType.all
              : PushTargetType.role,
          targetRole: _targetRole == 'all' ? null : _targetRole,
          targetDepartmentId: user.departmentId,
          category: 'notice',
          actionUrl: '/notices',
        ),
      );

      if (!mounted) return;
      _titleCtrl.clear();
      _bodyCtrl.clear();
      setState(() {
        _pickedAttachment = null;
        _isPinned = false;
      });
      await _loadLiveNotices();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notice broadcast successfully')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Broadcast failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  bool _canDeleteNotice(NoticeItem notice) {
    final supabase = SupabaseService.instance;
    final user = AuthController.instance.user.copyWith(
      id: supabase.currentUser?.id ?? AuthController.instance.user.id,
    );
    return TeacherNoticesScreen.canDeleteNotice(
      notice,
      user,
      isLiveMode: supabase.isLiveMode,
    );
  }

  Future<void> _deleteNotice(NoticeItem notice) async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && !_canDeleteNotice(notice)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only the authoring faculty member can delete this notice.'),
          ),
        );
      }
      return;
    }
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.deleteNotice(notice.id);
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
      _recentNotices.removeWhere((n) => n.id == notice.id);
    });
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
              'Faculty Notice Publisher',
              'শিক্ষক নোটিশ প্রকাশক',
            ),
          ),
        ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Compose Circular or Class Alert',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _titleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Notice Title',
                      hintText: 'e.g. Lab 4 Assignment Deadline Extension',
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
                    runSpacing: 6,
                    children: ['Academic', 'Exam', 'Events', 'Finance', 'Urgent']
                        .map((cat) {
                      return ChoiceChip(
                        label: Text(cat),
                        selected: _category == cat,
                        onSelected: (v) {
                          if (v) setState(() => _category = cat);
                        },
                        selectedColor: colors.brandSoft,
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _targetRole,
                    items: const [
                      DropdownMenuItem(
                        value: 'student',
                        child: Text('Students Only'),
                      ),
                      DropdownMenuItem(
                        value: 'all',
                        child: Text('Students & Faculty (Department)'),
                      ),
                      DropdownMenuItem(
                        value: 'teacher',
                        child: Text('Faculty Peers Only'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _targetRole = val);
                    },
                    decoration: InputDecoration(
                      labelText: 'Target Audience',
                      filled: true,
                      fillColor: colors.surface2,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _bodyCtrl,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: 'Notice Body',
                      hintText: 'Provide detailed instructions...',
                      filled: true,
                      fillColor: colors.surface2,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Pin Circular',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    value: _isPinned,
                    onChanged: (v) => setState(() => _isPinned = v),
                  ),
                  UcButton(
                    label: _pickedAttachment == null
                        ? 'Attach Circular PDF / Image (Optional)'
                        : _pickedAttachment!.name,
                    variant: UcButtonVariant.outline,
                    width: double.infinity,
                    height: 44,
                    icon: const Icon(Icons.attach_file, size: 16),
                    onPressed: () async {
                      final picked =
                          await SupabaseService.instance.pickSingleFile(
                        type: FileType.custom,
                        allowedExtensions: const [
                          'pdf',
                          'png',
                          'jpg',
                          'jpeg',
                          'webp',
                        ],
                      );
                      if (picked == null) return;
                      final bytes = await SupabaseService.instance
                          .readPlatformFileBytes(picked);
                      if (bytes == null) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Unable to read the selected file.'),
                          ),
                        );
                        return;
                      }
                      if (bytes.length > _maxAttachmentBytes) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Attachment exceeds the 10 MB limit.',
                            ),
                          ),
                        );
                        return;
                      }
                      if (mounted) {
                        setState(() => _pickedAttachment = picked);
                      }
                    },
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  UcButton(
                    label: 'Broadcast to Enrolled Students',
                    icon: const Icon(Icons.send, size: 18),
                    width: double.infinity,
                    isLoading: _isPublishing,
                    onPressed: _broadcastNotice,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Recent Department Notices',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ..._recentNotices.map((n) {
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: UcCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                UcBadge(
                                  label: n.category,
                                  variant: n.isUrgent
                                      ? UcBadgeVariant.danger
                                      : UcBadgeVariant.brand,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    n.date,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.fgMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              n.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_canDeleteNotice(n))
                        IconButton(
                          style: ucDangerIconStyle(colors),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          tooltip: 'Delete Notice',
                          onPressed: () => _deleteNotice(n),
                        ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    ),
    );
  }
}
