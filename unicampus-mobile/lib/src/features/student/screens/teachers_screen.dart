import 'dart:async';
import '../../../widgets/common/uc_loading_indicator.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../messages/screens/chat_thread_screen.dart';

class TeachersScreen extends StatefulWidget {
  const TeachersScreen({super.key});

  @override
  State<TeachersScreen> createState() => _TeachersScreenState();
}

class _TeachersScreenState extends State<TeachersScreen> {
  int _selectedDeptIndex = 0;
  List<String> _departments = [
    'All Faculty',
    'In Office',
  ];

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<FacultyMember> _faculty = List.from(MockData.faculty);
  List<Map<String, dynamic>> _inquiries = [];
  StreamSubscription<List<Map<String, dynamic>>>? _inquiriesSub;
  bool _isLoading = false;
  String? _loadError;

  void _syncDepartments() {
    final deptCodes = _faculty
        .map((t) => t.department.trim())
        .where((d) => d.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    _departments = ['All Faculty', ...deptCodes.take(4), 'In Office'];
    if (_selectedDeptIndex >= _departments.length) {
      _selectedDeptIndex = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _faculty = const [];
      _loadLiveDirectoryAndInquiries();
    } else {
      _syncDepartments();
    }
  }

  Future<void> _loadLiveDirectoryAndInquiries() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final dir = await supabase.getCampusDirectory();
      final inq = await supabase.fetchStudentInquiries(studentProfileId: uid);
      List<Map<String, dynamic>> routineRows = const [];
      try {
        routineRows = await supabase.fetchClassRoutines();
      } catch (_) {}
      if (!mounted) return;

      final coursesByTeacherId = <String, Set<String>>{};
      final coursesByTeacherName = <String, Set<String>>{};
      for (final r in routineRows) {
        final code =
            (r['subject_code'] ?? r['course_code'] ?? '').toString().trim();
        if (code.isEmpty) continue;
        final tid = (r['teacher_id'] ?? '').toString().trim();
        final tname = (r['teacher_name'] ?? '').toString().trim().toLowerCase();
        if (tid.isNotEmpty) {
          coursesByTeacherId.putIfAbsent(tid, () => <String>{}).add(code);
        }
        if (tname.isNotEmpty) {
          coursesByTeacherName.putIfAbsent(tname, () => <String>{}).add(code);
        }
      }

      final teachers = dir.where((p) => p.role == UserRole.teacher).map((p) {
        final assigned = <String>{
          ...?coursesByTeacherId[p.id],
          ...?coursesByTeacherName[p.name.trim().toLowerCase()],
        }.toList()
          ..sort();
        return FacultyMember(
          id: p.id,
          name: p.name,
          designation: p.designation ?? 'Faculty Member',
          department: p.departmentCode ?? p.department,
          email: p.email,
          phone: p.phone ?? 'Department Office',
          room: p.officeRoom ?? 'Faculty Wing',
          status: p.availabilityStatus ?? 'In Office',
          avatar: p.avatarUrl,
          courses: assigned,
          officeHours: p.officeHours ?? 'By Appointment',
        );
      }).toList();

      setState(() {
        _faculty = teachers;
        _syncDepartments();
        _inquiries = List<Map<String, dynamic>>.from(inq);
        _loadError = null;
      });

      _inquiriesSub?.cancel();
      _inquiriesSub = supabase
          .streamStudentInquiries(studentProfileId: uid)
          .listen((rows) {
        if (!mounted) return;
        setState(() => _inquiries = rows);
      }, onError: (_) {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load faculty directory: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _inquiriesSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    final query = _searchQuery.toLowerCase().trim();
    final filteredFaculty = _faculty.where((teacher) {
      final activeChip = _selectedDeptIndex < _departments.length
          ? _departments[_selectedDeptIndex]
          : 'All Faculty';
      final matchesDept = _selectedDeptIndex == 0 ||
          (activeChip == 'In Office'
              ? teacher.status.toLowerCase() == 'in office'
              : teacher.department
                  .toLowerCase()
                  .contains(activeChip.toLowerCase()));
      final matchesQuery = query.isEmpty ||
          teacher.name.toLowerCase().contains(query) ||
          teacher.designation.toLowerCase().contains(query) ||
          teacher.department.toLowerCase().contains(query) ||
          teacher.room.toLowerCase().contains(query);
      return matchesDept && matchesQuery;
    }).toList();

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          title: Text(
            AppLocale.pick(
              'Faculty & Teachers Directory',
              'শিক্ষক ও অনুষদ তালিকা',
            ),
          ),
        actions: [
          IconButton(
            icon: const Icon(Icons.assignment_ind_outlined),
            tooltip: 'My Inquiries',
            onPressed: () => _showMyInquiriesSheet(context, colors),
          ),
        ],
      ),
      body: Column(
        children: [
          // Search Input
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: colors.line, width: 1.0),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                style: TextStyle(fontSize: 14, color: colors.fg),
                decoration: InputDecoration(
                  hintText: 'Search faculty by name or department...',
                  hintStyle: TextStyle(fontSize: 13, color: colors.fgMuted),
                  prefixIcon:
                      Icon(Icons.search, size: 20, color: colors.fgMuted),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),

          // Department Filter Chips
          UcChipBar(
            chips: _departments,
            selectedIndex: _selectedDeptIndex,
            onSelected: (idx) {
              AppHaptics.selection();
              setState(() => _selectedDeptIndex = idx);
            },
          ),
          const SizedBox(height: AppSpacing.sm),

          // Faculty List
          Expanded(
            child: _isLoading && _faculty.isEmpty
                ? const UcLoadingIndicator()
                : (_loadError != null && _faculty.isEmpty)
                    ? UcEmptyState(
                        icon: Icons.error_outline,
                        title: 'Unable to Load Faculty Directory',
                        subtitle: _loadError!,
                        actionLabel: 'Retry',
                        onAction: _loadLiveDirectoryAndInquiries,
                      )
                    : filteredFaculty.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.school_outlined,
                                  size: 48, color: colors.fgMuted),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                'No faculty members found',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding:
                            const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                        itemCount: filteredFaculty.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: AppSpacing.md),
                        itemBuilder: (context, index) {
                          final teacher = filteredFaculty[index];
                          return _buildFacultyCard(context, teacher, colors);
                        },
                      ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildFacultyCard(
      BuildContext context, FacultyMember teacher, AppColors colors) {
    final statusColor = _getStatusColor(teacher.status, colors);

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: () => _showTeacherDetailSheet(context, teacher, colors),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar with live status ring / dot
              Stack(
                children: [
                  UcAvatar(
                    name: teacher.name,
                    imageUrl: teacher.avatar,
                    size: 50,
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.surface, width: 2.0),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: AppSpacing.md),

              // Title and Designation
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            teacher.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                        ),
                        UcBadge(
                          label: teacher.status.toUpperCase(),
                          variant: teacher.status.toLowerCase() == 'in office'
                              ? UcBadgeVariant.success
                              : UcBadgeVariant.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${teacher.designation} • ${teacher.department}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.fgMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.location_on_outlined,
                            size: 13, color: colors.brand),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            teacher.room,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // 1-Tap Copy Contact Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.email_outlined,
                          size: 13, color: colors.fgMuted),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          teacher.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: colors.fgMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: teacher.email));
                    AppHaptics.light();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Email copied: ${teacher.email}')),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'Copy',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.brand,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),

          // Action Buttons: Message & Office Hours
          Row(
            children: [
              Expanded(
                child: UcButton(
                  label: 'Message',
                  variant: UcButtonVariant.outline,
                  height: 44,
                  icon: const Icon(Icons.chat_bubble_outline, size: 16),
                  onPressed: () {
                    final myUid = SupabaseService.instance.currentUser?.id ??
                        AuthController.instance.user.id;
                    final threadId = SupabaseService.instance.isLiveMode &&
                            SupabaseService.isValidUuid(myUid) &&
                            SupabaseService.isValidUuid(teacher.id)
                        ? SupabaseService.buildCanonicalThreadId(
                            myUid, teacher.id)
                        : null;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatThreadScreen(
                          conversation: Conversation(
                            id: teacher.id,
                            peerId: teacher.id,
                            threadId: threadId,
                            peerName: teacher.name,
                            peerRole: teacher.designation,
                            avatar: teacher.avatar,
                            lastMessage: 'Consultation message...',
                            timestamp: 'Now',
                            isOnline: true,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: UcButton(
                  label: 'Office Hours',
                  variant: UcButtonVariant.outline,
                  height: 44,
                  icon: const Icon(Icons.info_outline, size: 16),
                  onPressed: () {
                    _showTeacherDetailSheet(context, teacher, colors);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status, AppColors colors) {
    switch (status.toLowerCase()) {
      case 'in office':
        return colors.success;
      case 'in class':
        return colors.warning;
      case 'online':
        return colors.brand;
      default:
        return colors.fgSubtle;
    }
  }

  void _showTeacherDetailSheet(
      BuildContext context, FacultyMember teacher, AppColors colors) {
    showModalBottomSheet(
      context: context,
      backgroundColor: colors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Header with Avatar and Status
                  Row(
                    children: [
                      UcAvatar(
                        name: teacher.name,
                        imageUrl: teacher.avatar,
                        size: 64,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              teacher.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: colors.fg,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${teacher.designation} • ${teacher.department}',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            UcBadge(
                              label: teacher.status.toUpperCase(),
                              variant:
                                  teacher.status.toLowerCase() == 'in office'
                                      ? UcBadgeVariant.success
                                      : UcBadgeVariant.warning,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Contact Details Card
                  UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      children: [
                        _buildCopyableRow(
                          context: context,
                          label: 'Institutional Email',
                          value: teacher.email,
                          colors: colors,
                        ),
                        const Divider(),
                        _buildCopyableRow(
                          context: context,
                          label: 'Direct Cabin Phone',
                          value: teacher.phone,
                          colors: colors,
                        ),
                        const Divider(),
                        _buildCopyableRow(
                          context: context,
                          label: 'Office Location',
                          value: teacher.room,
                          colors: colors,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Weekly Office Consultation Hours
                  UcCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Office & Advising Hours',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: teacher.status.toLowerCase() ==
                                        'in office'
                                    ? colors.successSoft
                                    : colors.surface2,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.xs),
                              ),
                              child: Text(
                                teacher.status,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: teacher.status.toLowerCase() ==
                                          'in office'
                                      ? colors.success
                                      : colors.fgMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          teacher.officeHours,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.fg,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Walk-ins welcome during office hours or book via message.',
                          style: TextStyle(
                              fontSize: 12, color: colors.fgMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Courses Taught
                  Text(
                    'Courses Taught This Semester',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (teacher.courses.isEmpty)
                    Text(
                      'No courses assigned this semester.',
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: teacher.courses.map((c) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: colors.brandSoft,
                            borderRadius:
                                BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(
                            c,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: AppSpacing.xl),

                  // Consultation & Inquiry CTAs
                  UcButton(
                    label: 'Send Consultation Message',
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    width: double.infinity,
                    onPressed: () {
                      final myUid = SupabaseService.instance.currentUser?.id ??
                          AuthController.instance.user.id;
                      final threadId = SupabaseService.instance.isLiveMode &&
                              SupabaseService.isValidUuid(myUid) &&
                              SupabaseService.isValidUuid(teacher.id)
                          ? SupabaseService.buildCanonicalThreadId(
                              myUid, teacher.id)
                          : null;
                      Navigator.pop(ctx);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatThreadScreen(
                            conversation: Conversation(
                              id: teacher.id,
                              peerId: teacher.id,
                              threadId: threadId,
                              peerName: teacher.name,
                              peerRole: teacher.designation,
                              avatar: teacher.avatar,
                              lastMessage: 'Consultation message...',
                              timestamp: 'Now',
                              isOnline: true,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  UcButton(
                    label: 'Submit Academic Inquiry',
                    icon: const Icon(Icons.help_outline, size: 18),
                    variant: UcButtonVariant.secondary,
                    width: double.infinity,
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showInquiryComposerSheet(context, colors, teacher);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showMyInquiriesSheet(BuildContext context, AppColors colors) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'My Faculty Inquiries',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                        ),
                        UcButton(
                          label: 'New Inquiry',
                          height: 34,
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showInquiryComposerSheet(
                              context,
                              colors,
                              _faculty.isNotEmpty ? _faculty.first : null,
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_inquiries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'No submitted inquiries yet. Tap "New Inquiry" to ask a faculty member.',
                          style: TextStyle(fontSize: 13, color: colors.fgMuted),
                        ),
                      )
                    else
                      ..._inquiries.map((inq) {
                        final status = (inq['status'] ?? 'open').toString();
                        final reply = inq['reply_text']?.toString();
                        final inqId = (inq['id'] ?? '').toString();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: UcCard(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        (inq['subject'] ?? 'Inquiry')
                                            .toString(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: colors.fg,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    UcBadge(
                                      label: status.toUpperCase(),
                                      variant: status == 'closed'
                                          ? UcBadgeVariant.neutral
                                          : status == 'replied' ||
                                                  status == 'approved'
                                              ? UcBadgeVariant.success
                                              : UcBadgeVariant.warning,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${inq['teacher_name'] ?? 'Faculty'} • ${inq['course_code'] ?? 'General'} • ${inq['inquiry_type'] ?? 'general'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  (inq['message'] ?? '').toString(),
                                  style:
                                      TextStyle(fontSize: 12, color: colors.fg),
                                ),
                                if (reply != null && reply.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: colors.successSoft,
                                      borderRadius:
                                          BorderRadius.circular(AppRadius.sm),
                                    ),
                                    child: Text(
                                      'Reply: $reply',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.success,
                                      ),
                                    ),
                                  ),
                                ],
                                if (status == 'open') ...[
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      onPressed: () async {
                                        if (SupabaseService
                                            .instance.isLiveMode) {
                                          await SupabaseService.instance
                                              .closeStudentInquiry(inqId);
                                          await _loadLiveDirectoryAndInquiries();
                                        } else {
                                          setState(() {
                                            inq['status'] = 'closed';
                                          });
                                        }
                                        setSheetState(() {});
                                      },
                                      child: const Text('Close Inquiry'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showInquiryComposerSheet(
    BuildContext context,
    AppColors colors,
    FacultyMember? initialTeacher,
  ) {
    final teacherList = _faculty.isNotEmpty ? _faculty : MockData.faculty;
    pushFormScreen<void>(
      context,
      title: 'Faculty Inquiry',
      builder: (ctx) {
        return _InquiryComposerSheet(
          colors: colors,
          teacherList: teacherList,
          initialTeacher: initialTeacher,
          onLocalInsert: (item) {
            setState(() => _inquiries.insert(0, item));
          },
          onReloadLive: _loadLiveDirectoryAndInquiries,
        );
      },
    );
  }

  Widget _buildCopyableRow({
    required BuildContext context,
    required String label,
    required String value,
    required AppColors colors,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: colors.fgMuted)),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        IconButton(
          icon: Icon(Icons.copy_outlined, size: 16, color: colors.brand),
          tooltip: 'Copy $label',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            AppHaptics.light();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('$label copied to clipboard')),
            );
          },
        ),
      ],
    );
  }
}

class _InquiryComposerSheet extends StatefulWidget {
  final AppColors colors;
  final List<FacultyMember> teacherList;
  final FacultyMember? initialTeacher;
  final ValueChanged<Map<String, dynamic>> onLocalInsert;
  final Future<void> Function() onReloadLive;

  const _InquiryComposerSheet({
    required this.colors,
    required this.teacherList,
    required this.initialTeacher,
    required this.onLocalInsert,
    required this.onReloadLive,
  });

  @override
  State<_InquiryComposerSheet> createState() => _InquiryComposerSheetState();
}

class _InquiryComposerSheetState extends State<_InquiryComposerSheet> {
  FacultyMember? _selectedTeacher;
  String _inquiryType = 'general';
  final TextEditingController _courseCtrl = TextEditingController();
  final TextEditingController _subjectCtrl = TextEditingController();
  final TextEditingController _messageCtrl = TextEditingController();
  PlatformFile? _pickedAttachment;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _selectedTeacher = widget.initialTeacher ??
        (widget.teacherList.isNotEmpty ? widget.teacherList.first : null);
  }

  @override
  void dispose() {
    _courseCtrl.dispose();
    _subjectCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    if (widget.teacherList.isEmpty && _selectedTeacher == null) {
      return const SafeArea(
        child: UcEmptyState(
          icon: Icons.school_outlined,
          title: 'No faculty members available',
          subtitle:
              'Faculty profiles will appear here once added to the campus directory.',
        ),
      );
    }

    final effectiveTeacherList = widget.teacherList.isNotEmpty
        ? widget.teacherList
        : <FacultyMember>[_selectedTeacher!];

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
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Submit Faculty Inquiry',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Send an advising, medical leave, or course inquiry.',
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: effectiveTeacherList
                        .any((t) => t.id == _selectedTeacher?.id)
                    ? _selectedTeacher!.id
                    : (effectiveTeacherList.isNotEmpty
                        ? effectiveTeacherList.first.id
                        : null),
                items: effectiveTeacherList
                    .map((t) => DropdownMenuItem(
                          value: t.id,
                          child: Text(t.name, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (id) {
                  if (id == null) return;
                  final found =
                      effectiveTeacherList.where((t) => t.id == id).firstOrNull;
                  if (found != null) {
                    setState(() => _selectedTeacher = found);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Faculty Member',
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
                children: ['general', 'medical', 'advising'].map((t) {
                  return ChoiceChip(
                    label: Text(t.toUpperCase()),
                    selected: _inquiryType == t,
                    onSelected: (v) {
                      if (v) setState(() => _inquiryType = t);
                    },
                    selectedColor: colors.brandSoft,
                  );
                }).toList(),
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
                controller: _subjectCtrl,
                decoration: InputDecoration(
                  labelText: 'Subject',
                  hintText: 'e.g. Lab 4 makeup request',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _messageCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Message',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              UcButton(
                label: _pickedAttachment == null
                    ? 'Attach Supporting Document (Optional)'
                    : _pickedAttachment!.name,
                variant: UcButtonVariant.outline,
                width: double.infinity,
                height: 44,
                icon: const Icon(Icons.attach_file, size: 16),
                onPressed: () async {
                  final picked = await SupabaseService.instance.pickSingleFile(
                    type: FileType.custom,
                    allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
                  );
                  if (picked != null && mounted) {
                    setState(() => _pickedAttachment = picked);
                  }
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Send Inquiry',
                width: double.infinity,
                isLoading: _isSubmitting,
                onPressed: () async {
                  final teacher = _selectedTeacher;
                  if (teacher == null) return;
                  final subj = _subjectCtrl.text.trim();
                  final msg = _messageCtrl.text.trim();
                  if (subj.isEmpty || msg.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please enter a subject and message.'),
                      ),
                    );
                    return;
                  }
                  setState(() => _isSubmitting = true);
                  final supabase = SupabaseService.instance;
                  final user = AuthController.instance.user;
                  if (supabase.isLiveMode && supabase.client != null) {
                    final uid = supabase.currentUser?.id ?? user.id;
                    try {
                      String? attachmentUrl;
                      if (_pickedAttachment != null) {
                        final bytes = await supabase
                            .readPlatformFileBytes(_pickedAttachment!);
                        if (bytes != null) {
                          attachmentUrl = await supabase.uploadFile(
                            bucket: SupabaseService.bucketAcademicDocuments,
                            path:
                                'inquiries/${DateTime.now().millisecondsSinceEpoch}_${_pickedAttachment!.name}',
                            bytes: bytes,
                          );
                        }
                      }
                      await supabase.createStudentInquiry({
                        if (SupabaseService.isValidUuid(uid))
                          'student_profile_id': uid,
                        'student_id': user.studentId ?? user.campusId,
                        'student_name': user.name,
                        if (SupabaseService.isValidUuid(teacher.id))
                          'teacher_profile_id': teacher.id,
                        'teacher_name': teacher.name,
                        'course_code': _courseCtrl.text.trim(),
                        'subject': subj,
                        'message': msg,
                        'attachment_name': ?_pickedAttachment?.name,
                        'attachment_url': ?attachmentUrl,
                        'inquiry_type': _inquiryType,
                        'status': 'open',
                      });
                      await widget.onReloadLive();
                    } catch (e) {
                      if (mounted) {
                        setState(() => _isSubmitting = false);
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(content: Text('Submit failed: $e')),
                        );
                      }
                      return;
                    }
                  } else {
                    widget.onLocalInsert({
                      'id': 'inq_${DateTime.now().millisecondsSinceEpoch}',
                      'teacher_name': teacher.name,
                      'course_code': _courseCtrl.text.trim(),
                      'subject': subj,
                      'message': msg,
                      'inquiry_type': _inquiryType,
                      'status': 'open',
                    });
                  }
                  if (!mounted) return;
                  Navigator.pop(this.context);
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(content: Text('Inquiry sent to faculty!')),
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
