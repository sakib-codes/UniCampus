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

class AdminNoticesScreen extends StatefulWidget {
  final bool embedded;
  final List<NoticeItem>? initialNoticesOverride;

  const AdminNoticesScreen({
    super.key,
    this.embedded = false,
    this.initialNoticesOverride,
  });

  /// Returns whether [user] is permitted to pin/unpin or delete [notice].
  /// `dept_admin` is fail-closed when `departmentId` is empty and cannot modify
  /// campus-wide or cross-department notices.
  @visibleForTesting
  static bool canModifyNoticeForUser(NoticeItem notice, UserProfile user) {
    final isDeptAdmin = user.adminRole?.trim().toLowerCase() == 'dept_admin';
    if (!isDeptAdmin) return true;
    final scopedId = (user.departmentId ?? '').trim();
    if (scopedId.isEmpty) return false;
    final nDeptId = (notice.departmentId ?? '').trim();
    if (nDeptId.isNotEmpty) return nDeptId == scopedId;
    final nDeptName = notice.departmentName.trim().toLowerCase();
    if (nDeptName.isEmpty ||
        nDeptName == 'campus wide' ||
        nDeptName == 'all departments' ||
        nDeptName == 'general') {
      return false;
    }
    if (user.id.trim().isNotEmpty &&
        (notice.authorId ?? '').trim() == user.id.trim()) {
      return true;
    }
    final scopedName = user.department.trim().toLowerCase();
    final scopedCode = (user.departmentCode ?? '').trim().toLowerCase();
    return (scopedName.isNotEmpty && nDeptName == scopedName) ||
        (scopedCode.isNotEmpty && nDeptName == scopedCode);
  }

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
    if (widget.initialNoticesOverride != null) {
      _notices =
          widget.initialNoticesOverride!.where(_matchesDeptNotice).toList();
    } else if (SupabaseService.instance.isLiveMode) {
      _notices = [];
      _loadLiveNotices();
    } else {
      _notices = List<NoticeItem>.from(MockData.notices)
          .where(_matchesDeptNotice)
          .toList();
    }
  }

  bool get _isDeptAdmin {
    final u = AuthController.instance.user;
    return u.adminRole?.trim().toLowerCase() == 'dept_admin';
  }

  bool _matchesDeptNotice(NoticeItem n) {
    if (!_isDeptAdmin) return true;
    final u = AuthController.instance.user;
    final scopedId = (u.departmentId ?? '').trim();
    final scopedCode = (u.departmentCode ?? '').trim().toLowerCase();
    final scopedName = u.department.trim().toLowerCase();
    final nDeptId = (n.departmentId ?? '').trim();
    if (nDeptId.isNotEmpty) {
      return scopedId.isNotEmpty && nDeptId == scopedId;
    }
    final nDeptName = n.departmentName.trim().toLowerCase();
    if (nDeptName.isEmpty ||
        nDeptName == 'campus wide' ||
        nDeptName == 'all departments' ||
        nDeptName == 'general') {
      return true;
    }
    if (scopedId.isEmpty) return false;
    return (scopedName.isNotEmpty && nDeptName == scopedName) ||
        (scopedCode.isNotEmpty && nDeptName == scopedCode);
  }

  bool _canModifyNotice(NoticeItem n) =>
      AdminNoticesScreen.canModifyNoticeForUser(n, AuthController.instance.user);

  Future<void> _loadLiveNotices() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    try {
      final rows = await supabase.fetchNotices();
      if (!mounted) return;
      setState(() {
        _notices = rows.map(NoticeItem.fromSupabase).where(_matchesDeptNotice).toList();
      });

      _noticesSub?.cancel();
      _noticesSub = supabase.streamNotices().listen((rows) {
        if (!mounted) return;
        setState(() {
          _notices = rows.map(NoticeItem.fromSupabase).where(_matchesDeptNotice).toList();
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
      final isDeptAdmin = _isDeptAdmin;
      final scopedDeptName = (user.department.isNotEmpty
              ? user.department
              : (user.departmentCode ?? 'Department'))
          .trim();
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
            departmentId: isDeptAdmin ? user.departmentId : null,
            departmentName: isDeptAdmin ? scopedDeptName : 'Campus Wide',
            authorId: user.id,
          ),
        );
        _titleCtrl.clear();
        _bodyCtrl.clear();
        _pickedAttachment = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isDeptAdmin
                ? 'Notice published to ${user.departmentCode ?? 'department'}'
                : 'Notice broadcasted to all campus students and faculty',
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

      final isDeptAdmin = _isDeptAdmin;
      final scopedDeptName = (user.department.isNotEmpty
              ? user.department
              : (user.departmentCode ?? 'Department'))
          .trim();

      await supabase.createNotice({
        'title': title,
        'body': body,
        'category': _category,
        'target_role': _targetRole,
        if (isDeptAdmin && SupabaseService.isValidUuid(user.departmentId))
          'department_id': user.departmentId,
        'department_name': isDeptAdmin ? scopedDeptName : 'Campus Wide',
        if (SupabaseService.isValidUuid(uid)) 'author_id': uid,
        'author_name': user.name,
        'pinned': _isPinned,
        if (attachments.isNotEmpty) 'attachments': attachments,
      });

      unawaited(
        PushNotificationService.instance.sendPushNotification(
          title: 'Notice: $title',
          body: body,
          targetType: isDeptAdmin
              ? PushTargetType.department
              : (_targetRole == 'all'
                  ? PushTargetType.all
                  : PushTargetType.role),
          targetRole: _targetRole == 'all' ? null : _targetRole,
          targetDepartmentId: isDeptAdmin ? user.departmentId : null,
          category: 'notice',
          actionUrl: '/notices',
        ),
      );

      await supabase.insertAuditLog({
        'category': 'Notice',
        'title': isDeptAdmin
            ? 'Published $scopedDeptName Notice'
            : 'Published Campus Circular',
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
        SnackBar(
          content: Text(
            isDeptAdmin
                ? 'Notice published to ${user.departmentCode ?? 'department'}'
                : 'Notice broadcasted to campus',
          ),
        ),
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
    if (!_canModifyNotice(notice)) return;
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
          departmentId: notice.departmentId,
          authorId: notice.authorId,
        );
      }
    });
  }

  Future<void> _deleteNotice(NoticeItem notice) async {
    if (!_canModifyNotice(notice)) return;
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
    final isDeptAdmin = _isDeptAdmin;
    final deptCode = AuthController.instance.user.departmentCode ?? 'Department';

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(
                isDeptAdmin
                    ? '$deptCode Notices Manager'
                    : 'Campus Broadcast Manager',
              ),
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
                isDeptAdmin
                    ? '$deptCode Notices Manager'
                    : 'Campus Broadcast Manager',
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
                isDeptAdmin
                    ? 'Publish official $deptCode circulars & department notices'
                    : 'Publish official circulars & pinned notices',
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
                    isDeptAdmin
                        ? 'Create Official $deptCode Notice'
                        : 'Create Official Campus Circular',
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
                    items: [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text(
                          isDeptAdmin
                              ? 'Everyone in $deptCode (Students & Faculty)'
                              : 'All Campus (Students & Faculty)',
                        ),
                      ),
                      const DropdownMenuItem(
                        value: 'student',
                        child: Text('Students Only'),
                      ),
                      const DropdownMenuItem(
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
                      isDeptAdmin ? 'Pin in $deptCode' : 'Pin Globally',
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
                    label: isDeptAdmin
                        ? 'Publish to $deptCode'
                        : 'Publish to Entire Campus',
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
              isDeptAdmin
                  ? '$deptCode & Campus Notices (${_notices.length})'
                  : 'Published Campus Notices (${_notices.length})',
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
                      if (_canModifyNotice(n)) ...[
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
                      ] else
                        const UcBadge(
                          label: 'CAMPUS',
                          variant: UcBadgeVariant.neutral,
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
