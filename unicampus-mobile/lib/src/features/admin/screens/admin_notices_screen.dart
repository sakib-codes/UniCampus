import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../auth/controllers/auth_controller.dart';

class AdminNoticesScreen extends StatefulWidget {
  final bool embedded;

  const AdminNoticesScreen({super.key, this.embedded = false});

  @override
  State<AdminNoticesScreen> createState() => _AdminNoticesScreenState();
}

class _AdminNoticesScreenState extends State<AdminNoticesScreen> {
  static const int _maxAttachmentBytes = 10 * 1024 * 1024;
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController();
  String _category = 'Academic';
  String _targetRole = 'all';
  bool _isPinned = true;
  PlatformFile? _pickedAttachment;
  bool _isPublishing = false;

  late List<NoticeItem> _notices;
  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;

  @override
  void initState() {
    super.initState();
    _notices = List.from(MockData.notices);
    if (SupabaseService.instance.isLiveMode) {
      _notices = [];
      _loadLiveNotices();
    }
  }

  Future<void> _loadLiveNotices() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    try {
      final rows = await supabase.fetchNotices();
      if (!mounted) return;
      setState(() {
        _notices = rows.map(NoticeItem.fromSupabase).toList();
      });

      _noticesSub?.cancel();
      _noticesSub = supabase.streamNotices().listen((rows) {
        if (!mounted) return;
        setState(() {
          _notices = rows.map(NoticeItem.fromSupabase).toList();
        });
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> _publishNotice() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter both a notice title and content.'),
        ),
      );
      return;
    }

    final supabase = SupabaseService.instance;
    final user = AuthController.instance.user;

    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _notices.insert(
          0,
          NoticeItem(
            id: 'not_adm_${DateTime.now().millisecondsSinceEpoch}',
            title: title,
            category: _category,
            date: 'Just now',
            author: user.name,
            authorRole: 'Campus Administration',
            content: body,
            isPinned: _isPinned,
            isUrgent: _category == 'Urgent',
            attachmentName: _pickedAttachment?.name,
            departmentName: 'Campus Wide',
          ),
        );
        _titleCtrl.clear();
        _bodyCtrl.clear();
        _pickedAttachment = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Notice broadcasted to all campus students and faculty'),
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
        'department_name': 'Campus Wide',
        if (SupabaseService.isValidUuid(uid)) 'author_id': uid,
        'author_name': user.name,
        'pinned': _isPinned,
        if (attachments.isNotEmpty) 'attachments': attachments,
      });

      await supabase.insertAuditLog({
        'category': 'Notice',
        'title': 'Published Campus Circular',
        'description': 'Published "$title" (target=$_targetRole, pinned=$_isPinned)',
        if (SupabaseService.isValidUuid(uid)) 'actor_id': uid,
        'actor_name': user.name,
      });

      if (!mounted) return;
      _titleCtrl.clear();
      _bodyCtrl.clear();
      setState(() => _pickedAttachment = null);
      await _loadLiveNotices();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notice broadcasted to campus')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Publish failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  Future<void> _togglePin(NoticeItem notice) async {
    final nextPin = !notice.isPinned;
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.updateNotice(notice.id, {'pinned': nextPin});
        final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;
        await supabase.insertAuditLog({
          'category': 'Notice',
          'title': nextPin ? 'Pinned Notice' : 'Unpinned Notice',
          'description': notice.title,
          if (SupabaseService.isValidUuid(uid)) 'actor_id': uid,
          'actor_name': AuthController.instance.user.name,
        });
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pin update failed: $e')),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      final idx = _notices.indexWhere((n) => n.id == notice.id);
      if (idx >= 0) {
        _notices[idx] = NoticeItem(
          id: notice.id,
          title: notice.title,
          category: notice.category,
          date: notice.date,
          author: notice.author,
          authorRole: notice.authorRole,
          content: notice.content,
          isPinned: nextPin,
          isUrgent: notice.isUrgent,
          attachmentName: notice.attachmentName,
          attachmentSize: notice.attachmentSize,
          attachmentUrl: notice.attachmentUrl,
          departmentName: notice.departmentName,
        );
      }
    });
  }

  Future<void> _deleteNotice(NoticeItem notice) async {
    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      try {
        await supabase.deleteNotice(notice.id);
        final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;
        await supabase.insertAuditLog({
          'category': 'Notice',
          'title': 'Deleted Notice',
          'description': notice.title,
          if (SupabaseService.isValidUuid(uid)) 'actor_id': uid,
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
      _notices.removeWhere((n) => n.id == notice.id);
    });
  }

  @override
  void dispose() {
    _noticesSub?.cancel();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Campus Broadcast Manager'),
            ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          widget.embedded ? 96 : AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.embedded) ...[
              Text(
                'Campus Broadcast Manager',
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
                'Publish official circulars & pinned notices',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Create Official Campus Circular',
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
                      hintText: 'e.g. Winter Vacation & Semester Break Schedule',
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
                        value: 'all',
                        child: Text('All Campus (Students & Faculty)'),
                      ),
                      DropdownMenuItem(
                        value: 'student',
                        child: Text('Students Only'),
                      ),
                      DropdownMenuItem(
                        value: 'teacher',
                        child: Text('Faculty Only'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _targetRole = val);
                    },
                    decoration: InputDecoration(
                      labelText: 'Target Role',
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
                    maxLines: 5,
                    decoration: InputDecoration(
                      labelText: 'Notice Content',
                      hintText: 'Enter full text...',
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
                      'Pin Globally',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    value: _isPinned,
                    onChanged: (v) => setState(() => _isPinned = v),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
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
                    icon: const Icon(Icons.attach_file, size: 16),
                    label: Text(
                      _pickedAttachment == null
                          ? 'Attach Circular PDF / Image (Optional)'
                          : _pickedAttachment!.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  UcButton(
                    label: 'Publish to Entire Campus',
                    icon: const Icon(Icons.broadcast_on_personal, size: 18),
                    width: double.infinity,
                    isLoading: _isPublishing,
                    onPressed: _publishNotice,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Published Campus Notices (${_notices.length})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ..._notices.map((n) {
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
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                UcBadge(
                                  label: n.category,
                                  variant: n.isUrgent
                                      ? UcBadgeVariant.danger
                                      : UcBadgeVariant.brand,
                                ),
                                if (n.isPinned)
                                  const UcBadge(
                                    label: 'PINNED',
                                    variant: UcBadgeVariant.warning,
                                  ),
                                Text(
                                  n.date,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgMuted,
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
                      IconButton(
                        tooltip: n.isPinned ? 'Unpin Notice' : 'Pin Notice',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: Icon(
                          n.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                          color: n.isPinned ? colors.brand : colors.fgMuted,
                        ),
                        onPressed: () => _togglePin(n),
                      ),
                      IconButton(
                        tooltip: 'Delete Notice',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: Icon(Icons.delete_outline, color: colors.danger),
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
    );
  }
}
