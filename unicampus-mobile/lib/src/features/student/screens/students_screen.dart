import 'package:material_ui/material_ui.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import 'package:flutter/services.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_chip_bar.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../messages/screens/chat_thread_screen.dart';

class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @visibleForTesting
  static List<UserProfile> filterClassmates(
    List<UserProfile> directory,
    UserProfile currentUser,
  ) {
    final uid = currentUser.id.trim();
    final userDeptId = (currentUser.departmentId ?? '').trim();
    final userDeptCode = (currentUser.departmentCode ?? '').trim().toLowerCase();
    final userDeptName = currentUser.department.trim().toLowerCase();
    final userProgId = (currentUser.programId ?? '').trim();

    return directory.where((p) {
      if (p.role != UserRole.student) return false;
      if (uid.isNotEmpty && p.id.trim() == uid) return false;

      final pDeptId = (p.departmentId ?? '').trim();
      final pDeptCode = (p.departmentCode ?? '').trim().toLowerCase();
      final pDeptName = p.department.trim().toLowerCase();

      if (userDeptId.isNotEmpty) {
        if (pDeptId.isNotEmpty) {
          if (pDeptId != userDeptId) return false;
        } else if (userDeptCode.isNotEmpty && pDeptCode.isNotEmpty) {
          if (pDeptCode != userDeptCode) return false;
        } else if (userDeptName.isNotEmpty &&
            userDeptName != 'general' &&
            pDeptName.isNotEmpty) {
          if (pDeptName != userDeptName) return false;
        } else {
          return false;
        }
      } else if (userDeptCode.isNotEmpty && pDeptCode.isNotEmpty) {
        if (pDeptCode != userDeptCode) return false;
      } else if (userDeptName.isNotEmpty &&
          userDeptName != 'general' &&
          pDeptName.isNotEmpty) {
        if (pDeptName != userDeptName) return false;
      }

      final pProgId = (p.programId ?? '').trim();
      if (userProgId.isNotEmpty && pProgId.isNotEmpty && pProgId != userProgId) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  int _selectedFilterIndex = 0;
  List<String> _filters = [
    'All Peers',
    'Online Now',
  ];

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<PeerStudent> _peers = List.from(MockData.peers);
  bool _isLoading = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isLiveMode) {
      _peers = const [];
      _loadDirectory();
    }
  }

  Future<void> _loadDirectory() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final currentUser = AuthController.instance.user.copyWith(
      id: supabase.currentUser?.id ?? AuthController.instance.user.id,
    );
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final dir = await supabase.getCampusDirectory();
      if (!mounted) return;
      final students = StudentsScreen.filterClassmates(dir, currentUser)
          .map(PeerStudent.fromSupabase)
          .toList();
      final batches = students.map((s) => s.batch).toSet().toList()..sort();
      setState(() {
        _peers = students;
        _filters = ['All Peers', 'Online Now', ...batches.take(4)];
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load classmates directory: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    final query = _searchQuery.toLowerCase().trim();
    final filteredPeers = _peers.where((peer) {
      final activeFilter =
          _selectedFilterIndex < _filters.length ? _filters[_selectedFilterIndex] : 'All Peers';
      final matchesFilter = _selectedFilterIndex == 0 ||
          (activeFilter == 'Online Now' && peer.isOnline) ||
          (peer.batch == activeFilter);
      final matchesQuery = query.isEmpty ||
          peer.name.toLowerCase().contains(query) ||
          peer.roll.toLowerCase().contains(query) ||
          peer.department.toLowerCase().contains(query) ||
          peer.note.toLowerCase().contains(query);
      return matchesFilter && matchesQuery;
    }).toList();

    final deptCode = AuthController.instance.user.departmentCode?.trim();
    final appBarTitle = (deptCode != null && deptCode.isNotEmpty)
        ? '$deptCode Classmates Directory'
        : 'Classmates Directory';

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          title: Text(appBarTitle),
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
                  hintText: 'Search by student name or roll...',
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

          // Filter Chips
          UcChipBar(
            chips: _filters,
            selectedIndex: _selectedFilterIndex,
            onSelected: (idx) {
              AppHaptics.selection();
              setState(() => _selectedFilterIndex = idx);
            },
          ),
          const SizedBox(height: AppSpacing.sm),

          // Peers List
          Expanded(
            child: _isLoading && _peers.isEmpty
                ? const UcLoadingIndicator()
                : (_loadError != null && _peers.isEmpty)
                    ? UcEmptyState(
                        icon: Icons.error_outline,
                        title: 'Unable to Load Directory',
                        subtitle: _loadError!,
                        actionLabel: 'Retry',
                        onAction: _loadDirectory,
                      )
                    : filteredPeers.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.person_off_outlined,
                                  size: 48, color: colors.fgMuted),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                'No classmates found',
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
                        itemCount: filteredPeers.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: AppSpacing.md),
                        itemBuilder: (context, index) {
                          final student = filteredPeers[index];
                          return _buildPeerCard(context, student, colors);
                        },
                      ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildPeerCard(
      BuildContext context, PeerStudent student, AppColors colors) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: () => _showStudentDetailSheet(context, student, colors),
      child: Row(
        children: [
          // Avatar with presence status dot
          Stack(
            children: [
              UcAvatar(
                name: student.name,
                imageUrl: student.avatar,
                size: 48,
                showOnlineDot: true,
                isOnline: student.isOnline,
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: student.isOnline ? colors.success : colors.fgSubtle,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.surface, width: 2.0),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: AppSpacing.md),

          // Information Column
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        student.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.verified, size: 14, color: colors.brand),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${student.roll} • ${student.department}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: colors.fgMuted,
                  ),
                ),
                if (student.note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    student.note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: colors.brand,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Actions: 1-Tap Copy & Chat
          IconButton(
            icon: Icon(Icons.copy_outlined, size: 16, color: colors.fgMuted),
            tooltip: 'Copy Student ID',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: student.roll));
              AppHaptics.light();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('ID ${student.roll} copied to clipboard'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(Icons.chat_outlined, color: colors.brand),
            tooltip: 'Send Direct Message',
            onPressed: () {
              final myUid = SupabaseService.instance.currentUser?.id ??
                  AuthController.instance.user.id;
              final threadId = SupabaseService.instance.isLiveMode &&
                      SupabaseService.isValidUuid(myUid) &&
                      SupabaseService.isValidUuid(student.id)
                  ? SupabaseService.buildCanonicalThreadId(myUid, student.id)
                  : null;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ChatThreadScreen(
                    conversation: Conversation(
                      id: student.id,
                      peerId: student.id,
                      threadId: threadId,
                      peerName: student.name,
                      peerRole: student.roll,
                      avatar: student.avatar,
                      lastMessage: 'Hey ${student.name.split(" ").first}!',
                      timestamp: 'Just now',
                      isOnline: student.isOnline,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showStudentDetailSheet(
      BuildContext context, PeerStudent student, AppColors colors) {
    final email = (student.email != null && student.email!.isNotEmpty)
        ? student.email!
        : 'Not provided';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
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
                  children: [
                    UcAvatar(
                      name: student.name,
                      imageUrl: student.avatar,
                      size: 64,
                      showOnlineDot: true,
                      isOnline: student.isOnline,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  student.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: colors.fg,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.verified, size: 16, color: colors.brand),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${student.roll} • ${student.department}',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: colors.fgMuted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          UcBadge(
                            label: student.isOnline ? 'ONLINE NOW' : 'AWAY',
                            variant: student.isOnline
                                ? UcBadgeVariant.success
                                : UcBadgeVariant.neutral,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (student.note.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.brandSoft,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Text(
                      'Status: "${student.note}"',
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: colors.brand,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),

                // Copyable Contact Rows
                UcCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    children: [
                      _buildCopyableRow(
                        context: context,
                        label: 'Institutional Email',
                        value: email,
                        colors: colors,
                      ),
                      const Divider(),
                      _buildCopyableRow(
                        context: context,
                        label: 'Student Roll ID',
                        value: student.roll,
                        colors: colors,
                      ),
                      const Divider(),
                      _buildCopyableRow(
                        context: context,
                        label: 'Academic Batch',
                        value: student.batch,
                        colors: colors,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),

                // Direct message CTA
                UcButton(
                  label: 'Send Direct Message',
                  icon: const Icon(Icons.chat_bubble_outline, size: 18),
                  width: double.infinity,
                  onPressed: () {
                    final myUid = SupabaseService.instance.currentUser?.id ??
                        AuthController.instance.user.id;
                    final threadId = SupabaseService.instance.isLiveMode &&
                            SupabaseService.isValidUuid(myUid) &&
                            SupabaseService.isValidUuid(student.id)
                        ? SupabaseService.buildCanonicalThreadId(
                            myUid, student.id)
                        : null;
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatThreadScreen(
                          conversation: Conversation(
                            id: student.id,
                            peerId: student.id,
                            threadId: threadId,
                            peerName: student.name,
                            peerRole: student.roll,
                            avatar: student.avatar,
                            lastMessage: 'Hey ${student.name.split(" ").first}!',
                            timestamp: 'Just now',
                            isOnline: student.isOnline,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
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
