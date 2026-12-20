import 'dart:async';
import '../../../widgets/common/uc_loading_indicator.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/presence_status.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/presence_realtime_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../core/utils/emoji_text.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../auth/controllers/auth_controller.dart';
import '../utils/call_log_format.dart';
import 'chat_thread_screen.dart';

class MessagesScreen extends StatefulWidget {
  final String? initialPeerId;
  final String? initialThreadId;

  const MessagesScreen({
    super.key,
    this.initialPeerId,
    this.initialThreadId,
  });

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  int _categoryIndex = 0; // 0: Inbox, 1: Faculty, 2: Peers, 3: Offices

  List<UserProfile> _directory = const [];
  List<PeerStudent> _activePeers = List.from(MockData.peers);
  List<Conversation> _conversations = List.from(MockData.conversations);
  List<Map<String, dynamic>> _latestDmRows = const [];
  StreamSubscription<List<Map<String, dynamic>>>? _dmSub;
  bool _isLoading = false;
  bool _openedInitialTarget = false;
  String? _loadError;

  String get _currentUid =>
      SupabaseService.instance.currentUser?.id ?? AuthController.instance.user.id;

  @override
  void initState() {
    super.initState();
    PushNotificationService.instance.setViewingInbox(true);
    PresenceRealtimeService.instance.onlineUserIds
        .addListener(_onPresenceChanged);
    if (SupabaseService.instance.isLiveMode) {
      _conversations = const [];
      _activePeers = const [];
      _initLiveMessaging();
    } else if (_hasInitialTarget) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tryOpenInitialTarget();
      });
    }
  }

  bool get _hasInitialTarget =>
      (widget.initialPeerId?.trim().isNotEmpty ?? false) ||
      (widget.initialThreadId?.trim().isNotEmpty ?? false);

  void _tryOpenInitialTarget() {
    if (_openedInitialTarget || !mounted || !_hasInitialTarget) return;
    final targetPeer = widget.initialPeerId?.trim() ?? '';
    final targetThread = widget.initialThreadId?.trim() ?? '';
    final onlineIds = PresenceRealtimeService.instance.onlineUserIds.value;

    Conversation? match;
    for (final c in _conversations) {
      if (targetPeer.isNotEmpty &&
          (c.id == targetPeer || c.peerId == targetPeer)) {
        match = c;
        break;
      }
      if (targetThread.isNotEmpty && c.threadId == targetThread) {
        match = c;
        break;
      }
    }

    if (match == null && targetPeer.isNotEmpty) {
      final profile = _directory.where((p) => p.id == targetPeer).firstOrNull;
      final uid = _currentUid;
      final threadId = targetThread.isNotEmpty
          ? targetThread
          : (SupabaseService.isValidUuid(uid) &&
                  SupabaseService.isValidUuid(targetPeer))
              ? SupabaseService.buildCanonicalThreadId(uid, targetPeer)
              : targetPeer;
      final presence = PresenceStatus.resolveEffective(
        rawStatus: profile?.availabilityStatus,
        role: profile?.role,
        isRealtimeOnline: onlineIds.contains(targetPeer),
      );
      match = Conversation(
        id: targetPeer,
        peerId: targetPeer,
        threadId: threadId,
        peerName: (profile?.name.isNotEmpty ?? false)
            ? profile!.name
            : 'Campus Member',
        peerRole: profile != null
            ? (profile.designation ??
                '${profile.role.label} • ${profile.department}')
            : 'UniCampus Directory',
        avatar: profile?.avatarUrl ?? '',
        lastMessage: '',
        timestamp: '',
        unreadCount: 0,
        isOnline: presence.isOnline,
        peerPresenceStatus: presence.toDbValue(),
      );
    }

    if (match != null) {
      _openedInitialTarget = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openConversation(match!);
      });
    }
  }

  void _onPresenceChanged() {
    if (!mounted || !SupabaseService.instance.isLiveMode) return;
    _refreshActivePeers();
    _rebuildLiveConversations(_latestDmRows);
  }

  void _refreshActivePeers() {
    final onlineIds = PresenceRealtimeService.instance.onlineUserIds.value;
    final peers = _directory
        .map(
          (p) => PeerStudent.fromSupabase(
            p,
            isRealtimeOnline: onlineIds.contains(p.id),
          ),
        )
        .toList();
    // Sort online peers first, preserving relative order.
    peers.sort((a, b) {
      if (a.isOnline == b.isOnline) return 0;
      return a.isOnline ? -1 : 1;
    });
    _activePeers = peers;
  }

  Future<void> _initLiveMessaging() async {
    final supabase = SupabaseService.instance;
    final uid = _currentUid;
    if (!supabase.isLiveMode || supabase.client == null || uid.isEmpty) return;

    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final dir = await supabase.getCampusDirectory();
      final messages = await supabase.fetchDirectMessages(uid);
      if (!mounted) return;
      _directory = dir.where((p) => p.id != uid).toList();
      _refreshActivePeers();
      _rebuildLiveConversations(messages);
      _tryOpenInitialTarget();
      if (mounted) {
        setState(() => _loadError = null);
      }

      _dmSub?.cancel();
      _dmSub = supabase.streamDirectMessages(uid).listen((rows) {
        if (!mounted) return;
        _rebuildLiveConversations(rows);
      }, onError: (e) {
        if (!mounted) return;
        setState(() => _loadError = 'Live messages sync error: $e');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load conversations: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _rebuildLiveConversations(List<Map<String, dynamic>> rows) {
    _latestDmRows = rows;
    final onlineIds = PresenceRealtimeService.instance.onlineUserIds.value;
    final uid = _currentUid;
    final byPeer = <String, List<Map<String, dynamic>>>{};

    for (final row in rows) {
      final senderId = (row['sender_id'] ?? '').toString();
      final recipientId = (row['recipient_id'] ?? '').toString();
      if (senderId.isEmpty || recipientId.isEmpty) continue;
      final peerId = senderId == uid ? recipientId : senderId;
      byPeer.putIfAbsent(peerId, () => <Map<String, dynamic>>[]).add(row);
    }

    final dirById = {for (final p in _directory) p.id: p};
    final built = <({Conversation conv, DateTime latestAt})>[];

    byPeer.forEach((peerId, msgs) {
      msgs.sort((a, b) {
        final da = DateTime.tryParse((a['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final db = DateTime.tryParse((b['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return da.compareTo(db);
      });
      final latest = msgs.last;
      final profile = dirById[peerId];
      final fallbackName = (latest['sender_id'] == uid
              ? latest['recipient_name']
              : latest['sender_name'])
          ?.toString();
      final peerName = (profile?.name.isNotEmpty ?? false)
          ? profile!.name
          : (fallbackName?.isNotEmpty == true ? fallbackName! : 'Campus Member');
      final peerRole = profile != null
          ? (profile.designation ?? '${profile.role.label} • ${profile.department}')
          : 'UniCampus Directory';
      final body = (latest['body'] ?? '').toString().trim();
      final callLog = tryParseCallLog(body);
      final hasAttachment =
          (latest['attachment_url'] ?? '').toString().trim().isNotEmpty;
      final lastMessage = callLog != null
          ? formatCallLogPreview(
              callLog,
              isMe: latest['sender_id'] == uid,
            )
          : body.isNotEmpty
              ? body
              : (hasAttachment ? '📎 Attachment' : 'Message');
      final unread = msgs
          .where((m) => m['recipient_id'] == uid && m['is_read'] != true)
          .length;
      final latestAt =
          DateTime.tryParse((latest['created_at'] ?? '').toString()) ??
              DateTime.fromMillisecondsSinceEpoch(0);
      final threadId = (latest['thread_id'] ?? '').toString().isNotEmpty
          ? latest['thread_id'].toString()
          : SupabaseService.buildCanonicalThreadId(uid, peerId);

      final effectivePresence = PresenceStatus.resolveEffective(
        rawStatus: profile?.availabilityStatus,
        role: profile?.role,
        isRealtimeOnline: onlineIds.contains(peerId),
      );
      built.add((
        latestAt: latestAt,
        conv: Conversation(
          id: peerId,
          peerId: peerId,
          threadId: threadId,
          peerName: peerName,
          peerRole: peerRole,
          avatar: profile?.avatarUrl ?? '',
          lastMessage: lastMessage,
          timestamp: _formatConvTimestamp(latest['created_at']),
          unreadCount: unread,
          isOnline: effectivePresence.isOnline,
          peerPresenceStatus: effectivePresence.toDbValue(),
        ),
      ));
    });

    built.sort((a, b) => b.latestAt.compareTo(a.latestAt));
    setState(() {
      _conversations = built.map((e) => e.conv).toList();
      _loadError = null;
    });
  }

  String _formatConvTimestamp(dynamic raw) {
    final dt = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (dt == null) return 'Now';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dt.year, dt.month, dt.day);
    if (date == today) {
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final m = dt.minute.toString().padLeft(2, '0');
      final ap = dt.hour >= 12 ? 'PM' : 'AM';
      return '$h:$m $ap';
    }
    if (date == today.subtract(const Duration(days: 1))) {
      return 'Yesterday';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}';
  }

  @override
  void dispose() {
    PresenceRealtimeService.instance.onlineUserIds
        .removeListener(_onPresenceChanged);
    PushNotificationService.instance.setViewingInbox(false);
    _dmSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _openConversation(Conversation conv) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatThreadScreen(conversation: conv),
      ),
    );
  }

  void _showNewMessageSheet(BuildContext context, AppColors colors) {
    final isLive = SupabaseService.instance.isLiveMode;
    final uid = _currentUid;
    final onlineIds = PresenceRealtimeService.instance.onlineUserIds.value;
    final contacts = isLive
        ? _directory
            .map(
              (p) {
                final presence = PresenceStatus.resolveEffective(
                  rawStatus: p.availabilityStatus,
                  role: p.role,
                  isRealtimeOnline: onlineIds.contains(p.id),
                );
                return (
                  id: p.id,
                  name: p.name,
                  subtitle: p.designation ?? '${p.role.label} • ${p.department}',
                  avatar: p.avatarUrl,
                  isOnline: presence.isOnline,
                  presenceStatus: presence.toDbValue(),
                );
              },
            )
            .toList()
        : [
            ...MockData.faculty.map(
              (f) {
                final presence = PresenceStatus.fromRaw(
                  f.status,
                  role: UserRole.teacher,
                );
                return (
                  id: f.id,
                  name: f.name,
                  subtitle: '${f.designation} • ${f.department}',
                  avatar: f.avatar,
                  isOnline: presence.isOnline,
                  presenceStatus: presence.toDbValue(),
                );
              },
            ),
            ...MockData.peers.map(
              (s) => (
                id: s.id,
                name: s.name,
                subtitle: '${s.roll} • ${s.department}',
                avatar: s.avatar,
                isOnline: s.isOnline,
                presenceStatus: s.isOnline ? 'Active' : 'Offline',
              ),
            ),
          ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) {
        var sheetQuery = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = sheetQuery.trim().toLowerCase();
            final filteredContacts = contacts
                .where(
                  (c) =>
                      q.isEmpty ||
                      c.name.toLowerCase().contains(q) ||
                      c.subtitle.toLowerCase().contains(q),
                )
                .toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.7,
              minChildSize: 0.45,
              maxChildSize: 0.92,
              expand: false,
              builder: (_, scrollCtrl) {
                final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
                return SafeArea(
                  top: false,
                  child: CustomScrollView(
                    controller: scrollCtrl,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.lg,
                          AppSpacing.lg,
                          AppSpacing.md,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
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
                                'New Direct Message',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Select a student or faculty member to start chatting',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextField(
                                onChanged: (v) =>
                                    setSheetState(() => sheetQuery = v),
                                style: TextStyle(fontSize: 14, color: colors.fg),
                                decoration: InputDecoration(
                                  prefixIcon: Icon(
                                    Icons.search,
                                    color: colors.brand,
                                  ),
                                  hintText: 'Search directory by name or role...',
                                  hintStyle: TextStyle(color: colors.fgSubtle),
                                  filled: true,
                                  fillColor: colors.surface2,
                                  border: OutlineInputBorder(
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.md),
                                    borderSide: BorderSide(color: colors.line),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.md),
                                    borderSide: BorderSide(color: colors.line),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (filteredContacts.isEmpty)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.xl,
                            AppSpacing.lg,
                            bottomInset + AppSpacing.lg,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: Center(
                              child: Text(
                                'No campus contacts found',
                                style: TextStyle(color: colors.fgMuted),
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            AppSpacing.sm,
                            0,
                            AppSpacing.sm,
                            bottomInset + AppSpacing.lg,
                          ),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (_, idx) {
                                final c = filteredContacts[idx];
                                return ListTile(
                                  leading: UcAvatar(
                                    name: c.name,
                                    imageUrl: c.avatar,
                                    size: 42,
                                    presenceStatus: PresenceStatus.fromRaw(
                                      c.presenceStatus,
                                    ),
                                  ),
                                  title: Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: colors.fg,
                                    ),
                                  ),
                                  subtitle: Text(
                                    c.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.fgMuted,
                                    ),
                                  ),
                                  trailing: Icon(
                                    Icons.chevron_right,
                                    color: colors.fgMuted,
                                  ),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    final threadId = isLive &&
                                            SupabaseService.isValidUuid(uid) &&
                                            SupabaseService.isValidUuid(c.id)
                                        ? SupabaseService.buildCanonicalThreadId(
                                            uid,
                                            c.id,
                                          )
                                        : null;
                                    _openConversation(
                                      Conversation(
                                        id: c.id,
                                        peerId: c.id,
                                        threadId: threadId,
                                        peerName: c.name,
                                        peerRole: c.subtitle,
                                        avatar: c.avatar,
                                        lastMessage: 'Start a conversation...',
                                        timestamp: 'Now',
                                        isOnline: c.isOnline,
                                        peerPresenceStatus: c.presenceStatus,
                                      ),
                                    );
                                  },
                                );
                              },
                              childCount: filteredContacts.length,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  bool _matchesCategory(Conversation conv) {
    if (_categoryIndex == 0) return true;
    final role = '${conv.peerRole} ${conv.peerName}'.toLowerCase();
    switch (_categoryIndex) {
      case 1: // Faculty
        return role.contains('faculty') ||
            role.contains('teacher') ||
            role.contains('prof') ||
            role.contains('dr.') ||
            role.contains('lecturer');
      case 2: // Peers
        return role.contains('student') ||
            role.contains('peer') ||
            role.contains('semester') ||
            role.contains('cse-') ||
            role.contains('batch');
      case 3: // Offices
        return role.contains('admin') ||
            role.contains('registrar') ||
            role.contains('office') ||
            role.contains('accounts') ||
            role.contains('support');
      default:
        return true;
    }
  }

  String _shortFirstName(String fullName) {
    final cleaned = fullName
        .trim()
        .replaceFirst(RegExp(r'^(Dr\.|Prof\.|Engr\.|Ms\.|Mr\.)\s+', caseSensitive: false), '');
    final first = cleaned.split(RegExp(r'\s+')).first;
    return first.isNotEmpty ? first : fullName;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final q = _searchQuery.trim().toLowerCase();
    final filteredConversations = _conversations.where((conv) {
      if (!_matchesCategory(conv)) return false;
      if (q.isEmpty) return true;
      return conv.peerName.toLowerCase().contains(q) ||
          conv.peerRole.toLowerCase().contains(q) ||
          conv.lastMessage.toLowerCase().contains(q);
    }).toList();
    final onlinePeers = _activePeers.where((p) => p.isOnline).toList();

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          title: Text(
            AppLocale.pick('Chats', 'মেসেজ'),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
              color: colors.fg,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: IconButton(
                tooltip: 'New Conversation',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                style: IconButton.styleFrom(
                  backgroundColor: colors.surface2,
                  foregroundColor: colors.fg,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadius.roundedMd,
                  ),
                ),
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () {
                  AppHaptics.light();
                  _showNewMessageSheet(context, colors);
                },
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: colors.line),
          ),
        ),
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  // Search + Segmented Category Tabs (matching Web ConversationList)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: UcSearchInput(
                      controller: _searchController,
                      hintText: 'Search chats…',
                      onChanged: (val) => setState(() => _searchQuery = val),
                      onClear: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.md,
                    ),
                    child: UcSegmentedTabs(
                      tabs: const ['Inbox', 'Faculty', 'Peers', 'Offices'],
                      selectedIndex: _categoryIndex,
                      onSelected: (idx) => setState(() => _categoryIndex = idx),
                      height: 40,
                    ),
                  ),
                  Divider(height: 1, thickness: 1, color: colors.line),

                  // Active Now Strip (shown only when contacts are actually online)
                  if (onlinePeers.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm + 2,
                        AppSpacing.lg,
                        4,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'ACTIVE NOW',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                              color: colors.fgMuted,
                            ),
                          ),
                          Text(
                            '${onlinePeers.length} online',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: colors.fgMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 82,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: 6,
                        ),
                        itemCount: onlinePeers.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(width: AppSpacing.md),
                        itemBuilder: (context, index) {
                          final peer = onlinePeers[index];
                          return GestureDetector(
                            onTap: () {
                              final uid = _currentUid;
                              final isLive = SupabaseService.instance.isLiveMode;
                              final threadId = isLive &&
                                      SupabaseService.isValidUuid(uid) &&
                                      SupabaseService.isValidUuid(peer.id)
                                  ? SupabaseService.buildCanonicalThreadId(
                                      uid, peer.id)
                                  : null;
                              _openConversation(
                                Conversation(
                                  id: peer.id,
                                  peerId: peer.id,
                                  threadId: threadId,
                                  peerName: peer.name,
                                  peerRole: '${peer.roll} • ${peer.department}',
                                  avatar: peer.avatar,
                                  lastMessage: 'Start a conversation...',
                                  timestamp: 'Now',
                                  isOnline: true,
                                ),
                              );
                            },
                            child: Column(
                              children: [
                                UcAvatar(
                                  name: peer.name,
                                  imageUrl: peer.avatar,
                                  size: 46,
                                  showOnlineDot: true,
                                  isOnline: true,
                                ),
                                const SizedBox(height: 5),
                                SizedBox(
                                  width: 56,
                                  child: Text(
                                    _shortFirstName(peer.name),
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: colors.fgMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: colors.line),
                  ],
                ],
              ),
            ),
          // Conversation List (WhatsApp Style)
          if (_loadError != null && _conversations.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              sliver: SliverToBoxAdapter(
                child: UcCard(
                  backgroundColor: colors.dangerSoft,
                  borderColor: colors.danger,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, size: 18, color: colors.danger),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          _loadError!,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.danger,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _initLiveMessaging,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_isLoading)
            const UcSliverLoadingIndicator()
          else if (_loadError != null && _conversations.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: UcEmptyState(
                icon: Icons.error_outline,
                title: 'Could Not Load Messages',
                subtitle: _loadError!,
                actionLabel: 'Retry',
                onAction: _initLiveMessaging,
              ),
            )
          else if (filteredConversations.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: UcEmptyState(
                icon: Icons.chat_bubble_outline,
                title: 'No conversations found',
                subtitle: q.isEmpty
                    ? 'Tap the compose icon above to start messaging peers or faculty.'
                    : 'No matches for "$_searchQuery".',
                actionLabel: 'New Message',
                onAction: () => _showNewMessageSheet(context, colors),
              ),
            )
          else
            SliverList.separated(
              itemCount: filteredConversations.length,
              separatorBuilder: (context, index) => Divider(
                indent: 78,
                color: colors.line,
                height: 1,
              ),
              itemBuilder: (context, index) {
                final conv = filteredConversations[index];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: 4,
                  ),
                  onTap: () => _openConversation(conv),
                  leading: UcAvatar(
                    name: conv.peerName,
                    imageUrl: conv.avatar,
                    size: 48,
                    presenceStatus: PresenceStatus.fromRaw(
                      conv.peerPresenceStatus ??
                          (conv.isOnline ? 'Active' : 'Offline'),
                    ),
                  ),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          conv.peerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.fg,
                          ),
                        ),
                      ),
                      Text(
                        conv.timestamp,
                        style: TextStyle(
                          fontSize: 12,
                          color: conv.unreadCount > 0
                              ? colors.brand
                              : colors.fgSubtle,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          buildEmojiSafeTextSpan(
                            conv.lastMessage,
                            TextStyle(
                              fontSize: 13,
                              color: conv.unreadCount > 0
                                  ? colors.fg
                                  : colors.fgMuted,
                              fontWeight: conv.unreadCount > 0
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (conv.unreadCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.brand,
                            borderRadius:
                                BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(
                            '${conv.unreadCount}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    ),
    );
  }
}
