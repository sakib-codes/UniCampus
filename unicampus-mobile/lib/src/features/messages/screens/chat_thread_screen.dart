import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../student/utils/external_link_helper.dart';
import '../services/call_signaling_service.dart';
import '../widgets/active_call_sheet.dart';

class ChatThreadScreen extends StatefulWidget {
  final Conversation conversation;

  const ChatThreadScreen({super.key, required this.conversation});

  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen> {
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late List<ChatMessage> _messages;
  late bool _isMuted;
  bool _isLoading = false;
  String? _loadError;
  bool _isUploadingAttachment = false;
  StreamSubscription<List<Map<String, dynamic>>>? _dmSub;
  final Set<String> _pendingDeletedIds = <String>{};

  String get _myUid =>
      SupabaseService.instance.currentUser?.id ?? AuthController.instance.user.id;
  String get _peerId => widget.conversation.peerId ?? widget.conversation.id;
  String get _threadId {
    final explicit = widget.conversation.threadId;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    if (SupabaseService.isValidUuid(_myUid) &&
        SupabaseService.isValidUuid(_peerId)) {
      return SupabaseService.buildCanonicalThreadId(_myUid, _peerId);
    }
    return widget.conversation.id;
  }

  @override
  void initState() {
    super.initState();
    _isMuted = widget.conversation.isMuted;
    if (SupabaseService.instance.isLiveMode) {
      _messages = <ChatMessage>[];
      _initLiveThread();
    } else {
      _messages = List.from(MockData.chatMessages);
    }
  }

  Future<void> _initLiveThread() async {
    final supabase = SupabaseService.instance;
    final uid = _myUid;
    final threadId = _threadId;
    if (!supabase.isLiveMode || supabase.client == null || uid.isEmpty) return;

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final rows = await supabase.fetchDirectMessages(uid, threadId: threadId);
      if (!mounted) return;
      setState(() {
        _messages = rows
            .map((r) => ChatMessage.fromSupabase(r, currentUserId: uid))
            .toList();
        _loadError = null;
      });
      await supabase.markDirectMessagesRead(
        threadId: threadId,
        recipientId: uid,
      );

      _dmSub?.cancel();
      _dmSub = supabase.streamDirectMessages(uid).listen((allRows) {
        if (!mounted) return;
        final threadRows = allRows.where((r) {
          final id = (r['id'] ?? '').toString();
          if (_pendingDeletedIds.contains(id)) return false;
          final rThread = (r['thread_id'] ?? '').toString();
          if (rThread == threadId) return true;
          final s = (r['sender_id'] ?? '').toString();
          final rec = (r['recipient_id'] ?? '').toString();
          return (s == uid && rec == _peerId) || (s == _peerId && rec == uid);
        }).toList();
        setState(() {
          _messages = threadRows
              .map((r) => ChatMessage.fromSupabase(r, currentUserId: uid))
              .toList();
        });
        final hasUnread = threadRows.any(
          (r) => r['recipient_id'] == uid && r['is_read'] != true,
        );
        if (hasUnread) {
          supabase
              .markDirectMessagesRead(threadId: threadId, recipientId: uid)
              .catchError((e) => debugPrint('markDirectMessagesRead: $e'));
        }
      }, onError: (e) {
        if (!mounted) return;
        setState(() => _loadError = 'Live message sync error: $e');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load messages: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _notifyPeerDm({
    required String bodyPreview,
    required String senderName,
  }) {
    final supabase = SupabaseService.instance;
    final uid = _myUid;
    if (!supabase.isLiveMode ||
        supabase.client == null ||
        !SupabaseService.isValidUuid(_peerId) ||
        _peerId == uid) {
      return;
    }
    final trimmed = bodyPreview.trim();
    final preview =
        trimmed.length > 140 ? '${trimmed.substring(0, 137)}...' : trimmed;
    final cleanSender = senderName.trim();
    unawaited(
      PushNotificationService.instance
          .sendPushNotification(
            title: cleanSender.isNotEmpty
                ? 'New message from $cleanSender'
                : 'New Direct Message',
            body: preview.isNotEmpty ? preview : 'Sent a message',
            targetType: PushTargetType.user,
            category: 'message',
            actionUrl: '/messages',
            targetUserId: _peerId,
          )
          .catchError((_) => false),
    );
  }

  @override
  void dispose() {
    _dmSub?.cancel();
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    });
  }

  Future<void> _sendMessage() async {
    final text = _msgController.text.trim();
    if (text.isEmpty) return;
    _msgController.clear();

    if (SupabaseService.instance.isLiveMode &&
        SupabaseService.instance.client != null) {
      final uid = _myUid;
      final myName = AuthController.instance.user.name;
      try {
        final inserted = await SupabaseService.instance.sendDirectMessage(
          senderId: uid,
          senderName: myName,
          recipientId: _peerId,
          recipientName: widget.conversation.peerName,
          body: text,
          threadId: _threadId,
        );
        if (!mounted) return;
        final parsed = ChatMessage.fromSupabase(inserted, currentUserId: uid);
        setState(() {
          if (!_messages.any((m) => m.id == parsed.id)) {
            _messages.add(parsed);
          }
        });
        _scrollToBottom();
        _notifyPeerDm(bodyPreview: text, senderName: myName);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send message: $e')),
        );
      }
      return;
    }

    setState(() {
      _messages.add(
        ChatMessage(
          id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
          senderId: 'me',
          text: text,
          timestamp: 'Just now',
          isMe: true,
          status: 'sent',
        ),
      );
    });
    _scrollToBottom();
  }

  Future<void> _handleAttachmentPick() async {
    if (_isUploadingAttachment) return;
    AppHaptics.light();
    final picked = await SupabaseService.instance.pickSingleFile(
      type: FileType.custom,
      allowedExtensions: const [
        'pdf',
        'jpg',
        'jpeg',
        'png',
        'webp',
        'gif',
        'doc',
        'docx',
        'ppt',
        'pptx',
        'xls',
        'xlsx',
        'zip',
        'txt',
        'csv',
      ],
      dialogTitle: 'Select file or image to share',
    );
    if (picked == null || !mounted) return;

    final supabase = SupabaseService.instance;
    if (supabase.isLiveMode && supabase.client != null) {
      setState(() => _isUploadingAttachment = true);
      try {
        final bytes = await supabase.readPlatformFileBytes(picked);
        if (bytes == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Unable to read selected file.')),
          );
          return;
        }
        final ext = picked.extension?.toLowerCase() ?? 'bin';
        final contentType = switch (ext) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'webp' => 'image/webp',
          'gif' => 'image/gif',
          'pdf' => 'application/pdf',
          'doc' => 'application/msword',
          'docx' =>
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'ppt' => 'application/vnd.ms-powerpoint',
          'pptx' =>
            'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          'xls' => 'application/vnd.ms-excel',
          'xlsx' =>
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'zip' => 'application/zip',
          'txt' => 'text/plain',
          'csv' => 'text/csv',
          _ => 'application/octet-stream',
        };
        final safeName = picked.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final url = await supabase.uploadFile(
          bucket: SupabaseService.bucketChatAttachments,
          path:
              '$_threadId/${DateTime.now().millisecondsSinceEpoch}_$safeName',
          bytes: bytes,
          contentType: contentType,
        );
        final uid = _myUid;
        final inserted = await supabase.sendDirectMessage(
          senderId: uid,
          senderName: AuthController.instance.user.name,
          recipientId: _peerId,
          recipientName: widget.conversation.peerName,
          body: '📎 ${picked.name}',
          threadId: _threadId,
          attachmentUrl: url,
        );
        if (!mounted) return;
        final parsed = ChatMessage.fromSupabase(inserted, currentUserId: uid);
        setState(() {
          if (!_messages.any((m) => m.id == parsed.id)) {
            _messages.add(parsed);
          }
        });
        _scrollToBottom();
        _notifyPeerDm(
          bodyPreview: '📎 ${picked.name}',
          senderName: AuthController.instance.user.name,
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Attachment upload failed: $e')),
        );
      } finally {
        if (mounted) setState(() => _isUploadingAttachment = false);
      }
      return;
    }

    setState(() {
      _messages.add(
        ChatMessage(
          id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
          senderId: 'me',
          text: '📎 ${picked.name}',
          timestamp: 'Just now',
          isMe: true,
          status: 'sent',
          attachmentUrl: picked.name,
        ),
      );
    });
    _scrollToBottom();
  }

  Future<void> _toggleReaction(ChatMessage msg, String emoji) async {
    final userId = SupabaseService.instance.isLiveMode ? _myUid : 'me';
    final baseMap = msg.reactionsMap.isNotEmpty
        ? msg.reactionsMap
        : (msg.reaction != null
            ? <String, List<String>>{
                msg.reaction!: [userId]
              }
            : <String, List<String>>{});
    final nextMap = SupabaseService.toggleReactionMap(baseMap, emoji, userId);

    setState(() {
      final idx = _messages.indexWhere((m) => m.id == msg.id);
      if (idx != -1) {
        _messages[idx] = _messages[idx].copyWith(
          reactionsMap: nextMap,
          reaction: nextMap.isNotEmpty ? nextMap.keys.first : null,
          clearReaction: nextMap.isEmpty,
        );
      }
    });

    if (SupabaseService.instance.isLiveMode &&
        SupabaseService.instance.client != null) {
      try {
        await SupabaseService.instance.updateDirectMessageReactions(
          messageId: msg.id,
          reactions: nextMap,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not update reaction: $e')),
          );
        }
      }
    }
  }

  Future<void> _togglePin(ChatMessage msg) async {
    final nextPinned = !msg.isPinned;
    setState(() {
      _messages = _messages.map((m) {
        if (m.id == msg.id) {
          return m.copyWith(isPinned: nextPinned);
        }
        return nextPinned ? m.copyWith(isPinned: false) : m;
      }).toList();
    });

    if (SupabaseService.instance.isLiveMode &&
        SupabaseService.instance.client != null) {
      try {
        await SupabaseService.instance.toggleDirectMessagePin(
          threadId: _threadId,
          messageId: msg.id,
          isPinned: nextPinned,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not update pin: $e')),
          );
        }
      }
    }
  }

  Future<void> _deleteMessage(ChatMessage msg) async {
    if (!msg.isMe) return;
    final previous = List<ChatMessage>.from(_messages);
    _pendingDeletedIds.add(msg.id);
    setState(() {
      _messages = _messages.where((m) => m.id != msg.id).toList();
    });

    if (SupabaseService.instance.isLiveMode &&
        SupabaseService.instance.client != null) {
      try {
        await SupabaseService.instance.deleteDirectMessage(msg.id);
      } catch (e) {
        _pendingDeletedIds.remove(msg.id);
        if (mounted) {
          setState(() {
            _messages = previous;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not delete message: $e')),
          );
        }
        return;
      } finally {
        Future.delayed(const Duration(seconds: 2), () {
          _pendingDeletedIds.remove(msg.id);
        });
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message deleted')),
      );
    }
  }

  void _showMessageActionsSheet(ChatMessage msg, AppColors colors) {
    AppHaptics.selection();
    const emojis = ['👍', '❤️', '🔥', '🎉', '👏'];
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
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: emojis.map((emoji) {
                    return InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      onTap: () {
                        Navigator.pop(ctx);
                        _toggleReaction(msg, emoji);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          border: Border.all(color: colors.line),
                        ),
                        child: Text(emoji, style: const TextStyle(fontSize: 20)),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.lg),
                ListTile(
                  leading: Icon(
                    msg.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                    color: colors.brand,
                  ),
                  title: Text(
                    msg.isPinned ? 'Unpin Message' : 'Pin Message',
                    style: TextStyle(color: colors.fg),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _togglePin(msg);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.copy_outlined, color: colors.fg),
                  title: Text('Copy Message Text', style: TextStyle(color: colors.fg)),
                  onTap: () {
                    final textToCopy = msg.text.trim().isNotEmpty
                        ? msg.text
                        : (msg.attachmentUrl ?? '');
                    Navigator.pop(ctx);
                    if (textToCopy.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('No text to copy')),
                      );
                      return;
                    }
                    Clipboard.setData(ClipboardData(text: textToCopy));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Message copied to clipboard')),
                    );
                  },
                ),
                if (msg.isMe)
                  ListTile(
                    leading: Icon(Icons.delete_outline, color: colors.danger),
                    title: Text(
                      'Delete Message',
                      style: TextStyle(color: colors.danger),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _deleteMessage(msg);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final pinnedMessage = _messages.where((m) => m.isPinned).lastOrNull;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            UcAvatar(
              imageUrl: widget.conversation.avatar,
              name: widget.conversation.peerName,
              size: 36,
              showOnlineDot: true,
              isOnline: widget.conversation.isOnline,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.conversation.peerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.fg,
                    ),
                  ),
                  Text(
                    widget.conversation.isOnline
                        ? 'Online • ${SupabaseService.instance.institutionName}'
                        : widget.conversation.peerRole,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.phone_outlined, color: colors.fg),
            tooltip: 'Audio Call',
            onPressed: () => _startRealCall(withScreenShare: false),
          ),
          IconButton(
            icon: Icon(Icons.screen_share_outlined, color: colors.fg),
            tooltip: 'Audio Call & Screen Share',
            onPressed: () => _startRealCall(withScreenShare: true),
          ),
          IconButton(
            icon: Icon(Icons.more_vert, color: colors.fg),
            tooltip: 'Conversation Info',
            onPressed: () {
              _showThreadInfoSheet(context, colors);
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
        children: [
          if (_loadError != null && _messages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
              child: UcCard(
                backgroundColor: colors.dangerSoft,
                borderColor: colors.danger,
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, size: 16, color: colors.danger),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        _loadError!,
                        style: TextStyle(fontSize: 12, color: colors.danger),
                      ),
                    ),
                    TextButton(
                      onPressed: _initLiveThread,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          if (pinnedMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg, vertical: 8),
              decoration: BoxDecoration(
                color: colors.brandSoft,
                border: Border(bottom: BorderSide(color: colors.line)),
              ),
              child: Row(
                children: [
                  Icon(Icons.push_pin, size: 14, color: colors.brand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pinnedMessage.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, size: 16, color: colors.fgMuted),
                    tooltip: 'Unpin',
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => _togglePin(pinnedMessage),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _isLoading && _messages.isEmpty
                ? const UcLoadingIndicator()
                : (_loadError != null && _messages.isEmpty)
                    ? UcEmptyState(
                        icon: Icons.error_outline,
                        title: 'Could Not Load Thread',
                        subtitle: _loadError!,
                        actionLabel: 'Retry',
                        onAction: _initLiveThread,
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final msg = _messages[index];
                          return _buildMessageBubble(msg, colors);
                        },
                      ),
          ),
          _buildComposer(colors),
        ],
      ),
          Positioned.fill(
            child: ListenableBuilder(
              listenable: CallSignalingService.instance,
              builder: (_, _) => const ActiveCallOverlay(),
            ),
          ),
        ],
      ),
    );
  }

  void _startRealCall({required bool withScreenShare}) {
    if (!SupabaseService.instance.isLiveMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sign in to Live Mode to place real audio calls or share your screen.',
          ),
        ),
      );
      return;
    }
    final user = AuthController.instance.user;
    CallSignalingService.instance.listenForIncomingCalls(_myUid, user.name);
    CallSignalingService.instance.startCall(
      peerId: _peerId,
      peerName: widget.conversation.peerName,
      threadId: _threadId,
      withScreenShare: withScreenShare,
    );
  }

  bool _isImageAttachment(String url) {
    final clean = url.split('?').first.toLowerCase();
    return clean.endsWith('.jpg') ||
        clean.endsWith('.jpeg') ||
        clean.endsWith('.png') ||
        clean.endsWith('.webp') ||
        clean.endsWith('.gif');
  }

  Future<void> _openAttachmentUrl(String rawUrl) async {
    await openExternalUrlOrCopy(
      context,
      rawUrl: rawUrl,
      label: 'Attachment',
    );
  }

  void _showImagePreview(String imageUrl) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: Image.network(imageUrl, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage msg, AppColors colors) {
    final isMe = msg.isMe;
    final reactions = msg.reactionsMap.isNotEmpty
        ? msg.reactionsMap
        : (msg.reaction != null
            ? <String, List<String>>{
                msg.reaction!: ['peer']
              }
            : const <String, List<String>>{});

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _showMessageActionsSheet(msg, colors),
        child: Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.76,
          ),
          child: Column(
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isMe ? colors.brand : colors.surface,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(AppRadius.lg),
                    topRight: const Radius.circular(AppRadius.lg),
                    bottomLeft: Radius.circular(isMe ? AppRadius.lg : 2.0),
                    bottomRight: Radius.circular(isMe ? 2.0 : AppRadius.lg),
                  ),
                  border:
                      isMe ? null : Border.all(color: colors.line, width: 1.0),
                ),
                child: Column(
                  crossAxisAlignment:
                      isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (msg.isPinned)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.push_pin,
                              size: 11,
                              color: isMe ? Colors.white70 : colors.brand,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Pinned',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isMe ? Colors.white70 : colors.brand,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (msg.attachmentUrl != null &&
                        msg.attachmentUrl!.isNotEmpty) ...[
                      if (_isImageAttachment(msg.attachmentUrl!) &&
                          (msg.attachmentUrl!.startsWith('http://') ||
                              msg.attachmentUrl!.startsWith('https://')))
                        GestureDetector(
                          onTap: () => _showImagePreview(msg.attachmentUrl!),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            constraints: const BoxConstraints(
                              maxWidth: 220,
                              maxHeight: 180,
                            ),
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            child: Image.network(
                              msg.attachmentUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                padding: const EdgeInsets.all(12),
                                color: colors.surface2,
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                        )
                      else
                        InkWell(
                          onTap: () => _openAttachmentUrl(msg.attachmentUrl!),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: isMe
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : colors.surface2,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.description_outlined,
                                  size: 16,
                                  color: isMe ? Colors.white : colors.brand,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    (Uri.tryParse(msg.attachmentUrl!)
                                                ?.pathSegments
                                                .lastOrNull ??
                                            msg.attachmentUrl!)
                                        .replaceFirst(RegExp(r'^\d{10,}_'), ''),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isMe ? Colors.white : colors.fg,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.open_in_new_rounded,
                                  size: 14,
                                  color: isMe ? Colors.white70 : colors.fgMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                    Text(
                      msg.text,
                      style: TextStyle(
                        fontSize: 14,
                        color: isMe ? Colors.white : colors.fg,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          msg.timestamp,
                          style: TextStyle(
                            fontSize: 12,
                            color: isMe ? Colors.white70 : colors.fgSubtle,
                          ),
                        ),
                        if (isMe) ...[
                          const SizedBox(width: 4),
                          Icon(
                            msg.status == 'seen'
                                ? Icons.done_all
                                : Icons.done,
                            size: 13,
                            color: Colors.white70,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (reactions.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  children: reactions.entries.map((entry) {
                    return GestureDetector(
                      onTap: () => _toggleReaction(msg, entry.key),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          border: Border.all(color: colors.line),
                        ),
                        child: Text(
                          entry.value.length > 1
                              ? '${entry.key} ${entry.value.length}'
                              : entry.key,
                          style: TextStyle(fontSize: 12, color: colors.fg),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(AppColors colors) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        MediaQuery.of(context).padding.bottom + AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line, width: 1.0)),
      ),
      child: Row(
        children: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: _isUploadingAttachment
                ? UcLoadingIndicator.inline(
                    size: 18,
                    strokeWidth: 2,
                    color: colors.brand,
                  )
                : Icon(Icons.add_circle_outline, color: colors.brand),
            tooltip: 'Attach file or image',
            onPressed: _handleAttachmentPick,
          ),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 42),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: colors.line),
              ),
              child: TextField(
                controller: _msgController,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendMessage(),
                style: TextStyle(fontSize: 14, color: colors.fg),
                decoration: InputDecoration(
                  hintText: 'Type a message...',
                  hintStyle: TextStyle(fontSize: 13, color: colors.fgSubtle),
                  border: InputBorder.none,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Material(
              color: colors.brand,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _sendMessage,
                child: const Padding(
                  padding: EdgeInsets.all(13),
                  child: Icon(Icons.send, size: 18, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showThreadInfoSheet(BuildContext context, AppColors colors) {
    final sharedDocs = _messages
        .where((m) => m.attachmentUrl != null && m.attachmentUrl!.isNotEmpty)
        .toList();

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
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    UcAvatar(
                      imageUrl: widget.conversation.avatar,
                      name: widget.conversation.peerName,
                      size: 64,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      widget.conversation.peerName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.fg,
                      ),
                    ),
                    Text(
                      widget.conversation.peerRole,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: colors.fgMuted),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    ListTile(
                      leading: Icon(
                        _isMuted
                            ? Icons.notifications_active_outlined
                            : Icons.notifications_off_outlined,
                        color: colors.fg,
                      ),
                      title: Text(
                        _isMuted
                            ? 'Unmute Notifications'
                            : 'Mute Notifications',
                        style: TextStyle(color: colors.fg),
                      ),
                      onTap: () {
                        AppHaptics.selection();
                        setState(() => _isMuted = !_isMuted);
                        setSheetState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              _isMuted
                                  ? 'Conversation notifications muted'
                                  : 'Conversation notifications enabled',
                            ),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading:
                          Icon(Icons.photo_library_outlined, color: colors.fg),
                      title: Text(
                        'Shared Media & Documents (${sharedDocs.length})',
                        style: TextStyle(color: colors.fg),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              sharedDocs.isEmpty
                                  ? 'No shared attachments in this conversation yet.'
                                  : '${sharedDocs.length} shared file(s): ${sharedDocs.map((d) => d.text).join(', ')}',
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
      },
    );
  }
}
