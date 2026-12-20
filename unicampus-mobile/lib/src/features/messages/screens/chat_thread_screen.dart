import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/presence_status.dart';
import '../../../core/services/presence_realtime_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../core/utils/emoji_text.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../student/utils/external_link_helper.dart';
import '../services/call_signaling_service.dart';
import '../utils/call_log_format.dart';
import '../widgets/voice_message_bubble.dart';

class ChatThreadScreen extends StatefulWidget {
  final Conversation conversation;

  const ChatThreadScreen({super.key, required this.conversation});

  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen> {
  final TextEditingController _msgController = TextEditingController();
  final FocusNode _composerFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final AudioRecorder _audioRecorder = AudioRecorder();
  late List<ChatMessage> _messages;
  late bool _isMuted;
  bool _isLoading = false;
  String? _loadError;
  bool _isUploadingAttachment = false;
  bool _isComposerFocused = false;
  bool _hasComposerText = false;
  bool _showMediaIconsWhileTyping = false;
  bool _isRecordingVoice = false;
  bool _isUploadingVoice = false;
  int _recordingSeconds = 0;
  Timer? _recordingTimer;
  String? _recordingFilePath;
  StreamSubscription<List<Map<String, dynamic>>>? _dmSub;
  final Set<String> _pendingDeletedIds = <String>{};
  static const Duration _editWindow = Duration(minutes: 15);
  ChatMessage? _editingMessage;
  final Set<String> _editedMessageIds = <String>{};

  bool _canEditMessage(ChatMessage msg) {
    if (!msg.isMe) return false;
    if (tryParseCallLog(msg.text) != null) return false;
    if (_isAudioAttachment(msg)) return false;
    if ((msg.attachmentUrl ?? '').trim().isNotEmpty) return false;
    if (msg.text.trim().isEmpty) return false;
    final created = msg.createdAt;
    if (created != null &&
        DateTime.now().difference(created.toLocal()) > _editWindow) {
      return false;
    }
    return true;
  }

  void _startEditingMessage(ChatMessage msg) {
    setState(() {
      _editingMessage = msg;
      _msgController.text = msg.text;
      _msgController.selection = TextSelection.fromPosition(
        TextPosition(offset: _msgController.text.length),
      );
      _hasComposerText = msg.text.trim().isNotEmpty;
    });
    _composerFocusNode.requestFocus();
  }

  void _cancelEditingMessage() {
    setState(() {
      _editingMessage = null;
      _msgController.clear();
      _hasComposerText = false;
    });
  }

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
    _composerFocusNode.addListener(_handleComposerFocusChange);
    _msgController.addListener(_handleComposerTextChange);
    PushNotificationService.instance.setActiveChat(
      threadId: _threadId,
      peerId: _peerId,
    );
    if (SupabaseService.instance.isLiveMode) {
      _messages = <ChatMessage>[];
      _initLiveThread();
    } else {
      _messages = List.from(MockData.chatMessages);
    }
  }

  void _handleComposerFocusChange() {
    final focused = _composerFocusNode.hasFocus;
    if (focused != _isComposerFocused && mounted) {
      setState(() => _isComposerFocused = focused);
    }
  }

  void _handleComposerTextChange() {
    final hasText = _msgController.text.trim().isNotEmpty;
    if (hasText != _hasComposerText && mounted) {
      setState(() {
        _hasComposerText = hasText;
        if (!hasText) _showMediaIconsWhileTyping = false;
      });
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
            actionUrl:
                '/messages?peer=${Uri.encodeComponent(uid)}&thread=${Uri.encodeComponent(_threadId)}',
            targetUserId: _peerId,
          )
          .catchError((_) => false),
    );
  }

  @override
  void dispose() {
    PushNotificationService.instance.clearActiveChat();
    _recordingTimer?.cancel();
    _recordingTimer = null;
    if (_isRecordingVoice) {
      unawaited(_audioRecorder.cancel().catchError((_) => null));
    }
    unawaited(_audioRecorder.dispose());
    _dmSub?.cancel();
    _composerFocusNode.removeListener(_handleComposerFocusChange);
    _composerFocusNode.dispose();
    _msgController.removeListener(_handleComposerTextChange);
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _showChatSnackBar(String message) {
    if (!mounted) return;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1800),
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding + 72),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (animate) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(0.0);
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _msgController.text.trim();
    if (text.isEmpty) return;

    final editing = _editingMessage;
    if (editing != null) {
      _msgController.clear();
      setState(() {
        _editingMessage = null;
        _hasComposerText = false;
      });
      if (text == editing.text.trim()) return;
      final now = DateTime.now();
      setState(() {
        _editedMessageIds.add(editing.id);
        final idx = _messages.indexWhere((m) => m.id == editing.id);
        if (idx != -1) {
          _messages[idx] = _messages[idx].copyWith(text: text, editedAt: now);
        }
      });
      if (SupabaseService.instance.isLiveMode &&
          SupabaseService.instance.client != null) {
        try {
          final ok = await SupabaseService.instance.editDirectMessage(
            editing.id,
            text,
          );
          if (!mounted) return;
          if (!ok) {
            _showChatSnackBar('Could not edit message on server.');
          }
        } catch (e) {
          if (!mounted) return;
          _showChatSnackBar('Could not edit message: $e');
        }
      }
      return;
    }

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
        _showChatSnackBar('Could not send message: $e');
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

  final ImagePicker _imagePicker = ImagePicker();

  Future<void> _uploadAndSendImageBytes({
    required Uint8List bytes,
    required String fileName,
    required String contentType,
  }) async {
    final supabase = SupabaseService.instance;
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    if (supabase.isLiveMode && supabase.client != null) {
      setState(() => _isUploadingAttachment = true);
      try {
        final url = await supabase.uploadFile(
          bucket: SupabaseService.bucketChatAttachments,
          path: '$_threadId/${DateTime.now().millisecondsSinceEpoch}_$safeName',
          bytes: bytes,
          contentType: contentType,
        );
        final uid = _myUid;
        final inserted = await supabase.sendDirectMessage(
          senderId: uid,
          senderName: AuthController.instance.user.name,
          recipientId: _peerId,
          recipientName: widget.conversation.peerName,
          body: '📷 Photo',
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
          bodyPreview: '📷 Photo',
          senderName: AuthController.instance.user.name,
        );
      } catch (e) {
        if (!mounted) return;
        _showChatSnackBar('Photo upload failed: $e');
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
          text: '📷 $safeName',
          timestamp: 'Just now',
          isMe: true,
          status: 'sent',
          attachmentUrl: safeName,
        ),
      );
    });
    _scrollToBottom();
  }

  Future<void> _handleCameraPhotoPick() async {
    if (_isUploadingAttachment) return;
    AppHaptics.light();
    try {
      final photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 82,
        maxWidth: 1600,
      );
      if (photo == null || !mounted) return;
      final bytes = await photo.readAsBytes();
      final name = photo.name.isNotEmpty
          ? photo.name
          : 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final ext = name.split('.').last.toLowerCase();
      final contentType = switch (ext) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      await _uploadAndSendImageBytes(
        bytes: bytes,
        fileName: name,
        contentType: contentType,
      );
    } catch (_) {
      if (!mounted) return;
      _showChatSnackBar('Camera unavailable or permission denied.');
    }
  }

  Future<void> _handleGalleryPhotoPick() async {
    if (_isUploadingAttachment) return;
    AppHaptics.light();
    try {
      final photo = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1920,
      );
      if (photo != null && mounted) {
        final bytes = await photo.readAsBytes();
        final name = photo.name.isNotEmpty
            ? photo.name
            : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final ext = name.split('.').last.toLowerCase();
        final contentType = switch (ext) {
          'png' => 'image/png',
          'webp' => 'image/webp',
          'gif' => 'image/gif',
          _ => 'image/jpeg',
        };
        await _uploadAndSendImageBytes(
          bytes: bytes,
          fileName: name,
          contentType: contentType,
        );
        return;
      }
    } catch (_) {
      // Fallback to FilePicker image selection on unsupported platforms
      final picked = await SupabaseService.instance.pickSingleFile(
        type: FileType.image,
        dialogTitle: 'Select photo from gallery',
      );
      if (picked == null || !mounted) return;
      final bytes = await SupabaseService.instance.readPlatformFileBytes(picked);
      if (bytes == null || !mounted) {
        _showChatSnackBar('Unable to read selected image.');
        return;
      }
      final ext = (picked.extension ?? 'jpg').toLowerCase();
      final contentType = switch (ext) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/jpeg',
      };
      await _uploadAndSendImageBytes(
        bytes: bytes,
        fileName: picked.name,
        contentType: contentType,
      );
    }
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
          _showChatSnackBar('Unable to read selected file.');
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
        _showChatSnackBar('Attachment upload failed: $e');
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

  String _formatRecordingDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  bool _isAudioAttachment(ChatMessage msg) {
    final url = (msg.attachmentUrl ?? '').split('?').first.toLowerCase();
    return url.endsWith('.m4a') ||
        url.endsWith('.mp3') ||
        url.endsWith('.webm') ||
        url.endsWith('.ogg') ||
        url.endsWith('.wav') ||
        url.endsWith('.aac') ||
        (msg.text.startsWith('🎤') &&
            (msg.attachmentUrl?.trim().isNotEmpty ?? false));
  }

  String? _extractVoiceDurationLabel(String text) {
    final match = RegExp(r'\((\d+:\d{2})\)').firstMatch(text);
    return match?.group(1);
  }

  Future<void> _startVoiceRecording() async {
    if (_isRecordingVoice || _isUploadingVoice) return;
    _composerFocusNode.unfocus();
    unawaited(
      SystemChannels.textInput
          .invokeMethod<void>('TextInput.hide')
          .catchError((_) {}),
    );
    try {
      final hasPermission = await _audioRecorder.hasPermission();
      if (!hasPermission) {
        if (!mounted) return;
        _showChatSnackBar(
          'Microphone permission is required to record a voice message. Enable it in app settings and try again.',
        );
        return;
      }

      final dir = await getTemporaryDirectory();
      final filePath =
          '${dir.path}/unicampus_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _audioRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 96000,
          sampleRate: 44100,
        ),
        path: filePath,
      );

      if (!mounted) {
        await _audioRecorder.cancel();
        return;
      }
      AppHaptics.light();
      _recordingTimer?.cancel();
      setState(() {
        _isRecordingVoice = true;
        _recordingSeconds = 0;
        _recordingFilePath = filePath;
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_isRecordingVoice) return;
        setState(() => _recordingSeconds++);
      });
    } catch (_) {
      if (!mounted) return;
      _showChatSnackBar(
        'Could not start voice recording on this device. Please try again.',
      );
    }
  }

  Future<void> _cancelVoiceRecording() async {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    final path = _recordingFilePath;
    if (mounted) {
      setState(() {
        _isRecordingVoice = false;
        _recordingSeconds = 0;
        _recordingFilePath = null;
      });
    }
    try {
      await _audioRecorder.cancel();
    } catch (_) {}
    if (path != null && path.isNotEmpty) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> _stopAndSendVoiceRecording() async {
    if (!_isRecordingVoice || _isUploadingVoice) return;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    final durationSeconds = _recordingSeconds < 1 ? 1 : _recordingSeconds;
    final durationLabel = _formatRecordingDuration(durationSeconds);
    final fallbackPath = _recordingFilePath;

    setState(() {
      _isRecordingVoice = false;
      _recordingSeconds = 0;
      _recordingFilePath = null;
      _isUploadingVoice = true;
    });

    try {
      final recordedPath = await _audioRecorder.stop() ?? fallbackPath;
      if (recordedPath == null || recordedPath.isEmpty) {
        throw StateError('No audio file was captured.');
      }
      final file = File(recordedPath);
      if (!await file.exists()) {
        throw StateError('Recorded audio file could not be read.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw StateError('Recorded audio is empty. Hold or speak slightly longer.');
      }

      final supabase = SupabaseService.instance;
      if (supabase.isLiveMode && supabase.client != null) {
        final url = await supabase.uploadFile(
          bucket: SupabaseService.bucketChatAttachments,
          path: '$_threadId/${DateTime.now().millisecondsSinceEpoch}_voice.m4a',
          bytes: bytes,
          contentType: 'audio/mp4',
        );
        final uid = _myUid;
        final bodyText = '🎤 Voice message ($durationLabel)';
        final inserted = await supabase.sendDirectMessage(
          senderId: uid,
          senderName: AuthController.instance.user.name,
          recipientId: _peerId,
          recipientName: widget.conversation.peerName,
          body: bodyText,
          threadId: _threadId,
          attachmentUrl: url,
        );
        try {
          await file.delete();
        } catch (_) {}
        if (!mounted) return;
        final parsed = ChatMessage.fromSupabase(inserted, currentUserId: uid);
        setState(() {
          if (!_messages.any((m) => m.id == parsed.id)) {
            _messages.add(parsed);
          }
        });
        _scrollToBottom();
        _notifyPeerDm(
          bodyPreview: bodyText,
          senderName: AuthController.instance.user.name,
        );
      } else {
        if (!mounted) return;
        setState(() {
          _messages.add(
            ChatMessage(
              id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
              senderId: 'me',
              text: '🎤 Voice message ($durationLabel)',
              timestamp: 'Just now',
              isMe: true,
              status: 'sent',
              attachmentUrl: recordedPath,
            ),
          );
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (!mounted) return;
      _showChatSnackBar(
        'Could not send voice message: ${e.toString().replaceFirst('Bad state: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => _isUploadingVoice = false);
      }
    }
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
          _showChatSnackBar('Could not update reaction: $e');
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
          _showChatSnackBar('Could not update pin: $e');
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
        await SupabaseService.instance.deleteDirectMessage(
          msg.id,
          attachmentUrl: msg.attachmentUrl,
        );
      } catch (e) {
        _pendingDeletedIds.remove(msg.id);
        if (mounted) {
          setState(() {
            _messages = previous;
          });
          _showChatSnackBar('Could not delete message: $e');
        }
        return;
      } finally {
        Future.delayed(const Duration(seconds: 2), () {
          _pendingDeletedIds.remove(msg.id);
        });
      }
    }

    if (mounted) {
      _showChatSnackBar('Message deleted');
    }
  }

  Widget _buildSheetActionRow({
    required AppColors colors,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? iconColor,
    Color? labelColor,
    Widget? trailing,
  }) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: iconColor ?? colors.fgMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: labelColor ?? colors.fg,
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionTile({
    required AppColors colors,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Expanded(
      child: Material(
        color: active ? colors.brandSoft : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: active
                ? colors.brand.withValues(alpha: 0.35)
                : colors.line,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: active ? colors.brand : colors.fg,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: active ? colors.brand : colors.fgMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showMessageActionsSheet(ChatMessage msg, AppColors colors) {
    AppHaptics.selection();
    const emojis = ['👍', '❤️', '😂', '🔥', '🎉', '👏'];
    final myId = SupabaseService.instance.isLiveMode ? _myUid : 'me';
    final previewText = msg.text.trim().isNotEmpty
        ? msg.text.trim()
        : (msg.attachmentUrl != null ? 'Attachment' : '');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: colors.canvas,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
                  if (previewText.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.line),
                      ),
                      child: Text.rich(
                        buildEmojiSafeTextSpan(
                          previewText,
                          TextStyle(
                            fontSize: 13,
                            color: colors.fgMuted,
                          ),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // Unified WhatsApp/Telegram Reaction Pill Bar
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.line),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: emojis.map((emoji) {
                        final selected =
                            msg.reactionsMap[emoji]?.contains(myId) == true ||
                                (msg.reactionsMap.isEmpty &&
                                    msg.reaction == emoji);
                        return Material(
                          color: selected
                              ? colors.brandSoft
                              : Colors.transparent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              Navigator.pop(ctx);
                              _toggleReaction(msg, emoji);
                            },
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: Text(
                                  emoji,
                                  style: emojiTextStyle(fontSize: 24),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Grouped Action Card
                  Material(
                    color: colors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: colors.line),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_canEditMessage(msg)) ...[
                          _buildSheetActionRow(
                            colors: colors,
                            icon: Icons.edit_outlined,
                            label: 'Edit Message',
                            onTap: () {
                              Navigator.pop(ctx);
                              _startEditingMessage(msg);
                            },
                          ),
                          Divider(
                            height: 1,
                            thickness: 1,
                            indent: 48,
                            color: colors.line,
                          ),
                        ],
                        _buildSheetActionRow(
                          colors: colors,
                          icon: msg.isPinned
                              ? Icons.push_pin_rounded
                              : Icons.push_pin_outlined,
                          label: msg.isPinned ? 'Unpin Message' : 'Pin Message',
                          onTap: () {
                            Navigator.pop(ctx);
                            _togglePin(msg);
                          },
                        ),
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 48,
                          color: colors.line,
                        ),
                        _buildSheetActionRow(
                          colors: colors,
                          icon: Icons.copy_rounded,
                          label: 'Copy Text',
                          onTap: () {
                            final textToCopy = msg.text.trim().isNotEmpty
                                ? msg.text
                                : (msg.attachmentUrl ?? '');
                            Navigator.pop(ctx);
                            if (textToCopy.isEmpty) {
                              _showChatSnackBar('No text to copy');
                              return;
                            }
                            Clipboard.setData(ClipboardData(text: textToCopy));
                            _showChatSnackBar('Message copied to clipboard');
                          },
                        ),
                      ],
                    ),
                  ),
                  if (msg.isMe) ...[
                    const SizedBox(height: 10),
                    Material(
                      color: colors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: colors.line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _buildSheetActionRow(
                        colors: colors,
                        icon: Icons.delete_outline_rounded,
                        iconColor: colors.danger,
                        label: 'Delete Message',
                        labelColor: colors.danger,
                        onTap: () {
                          Navigator.pop(ctx);
                          _deleteMessage(msg);
                        },
                      ),
                    ),
                  ],
                ],
              ),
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
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            ValueListenableBuilder<Set<String>>(
              valueListenable: PresenceRealtimeService.instance.onlineUserIds,
              builder: (context, onlineIds, _) {
                final peerId = widget.conversation.peerId ?? widget.conversation.id;
                final isLive = SupabaseService.instance.isLiveMode;
                final effective = isLive
                    ? PresenceStatus.resolveEffective(
                        rawStatus: widget.conversation.peerPresenceStatus ??
                            (widget.conversation.isOnline ? 'Active' : 'Offline'),
                        isRealtimeOnline: onlineIds.contains(peerId),
                      )
                    : PresenceStatus.fromRaw(
                        widget.conversation.peerPresenceStatus ??
                            (widget.conversation.isOnline ? 'Active' : 'Offline'),
                      );
                return UcAvatar(
                  imageUrl: widget.conversation.avatar,
                  name: widget.conversation.peerName,
                  size: 36,
                  presenceStatus: effective,
                );
              },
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
                  ValueListenableBuilder<Set<String>>(
                    valueListenable: PresenceRealtimeService.instance.onlineUserIds,
                    builder: (context, onlineIds, _) {
                      final peerId =
                          widget.conversation.peerId ?? widget.conversation.id;
                      final isLive = SupabaseService.instance.isLiveMode;
                      final effective = isLive
                          ? PresenceStatus.resolveEffective(
                              rawStatus: widget.conversation.peerPresenceStatus ??
                                  (widget.conversation.isOnline
                                      ? 'Active'
                                      : 'Offline'),
                              isRealtimeOnline: onlineIds.contains(peerId),
                            )
                          : PresenceStatus.fromRaw(
                              widget.conversation.peerPresenceStatus ??
                                  (widget.conversation.isOnline
                                      ? 'Active'
                                      : 'Offline'),
                            );
                      return Text(
                        '${effective.label} • ${widget.conversation.peerRole}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      );
                    },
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
      body: Column(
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
                    child: Text.rich(
                      buildEmojiSafeTextSpan(
                        pinnedMessage.text,
                        TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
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
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final msg = _messages[_messages.length - 1 - index];
                            return _buildMessageBubble(msg, colors);
                          },
                        ),
            ),
          ),
          _buildComposer(colors),
        ],
      ),
    );
  }

  void _startRealCall({required bool withScreenShare}) {
    _composerFocusNode.unfocus();
    unawaited(
      SystemChannels.textInput
          .invokeMethod<void>('TextInput.hide')
          .catchError((_) {}),
    );
    if (!SupabaseService.instance.isLiveMode) {
      _showChatSnackBar(
        'Sign in to Live Mode to place real audio calls or share your screen.',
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

    final callLog = tryParseCallLog(msg.text);
    if (callLog != null) {
      final isMissedOrDeclined = callLog.isMissed ||
          callLog.isDeclined ||
          (callLog.isCancelled && !isMe);
      final accent = isMissedOrDeclined
          ? colors.danger
          : (callLog.isAnswered ? colors.success : colors.fgMuted);
      final iconData = isMissedOrDeclined
          ? Icons.phone_missed_rounded
          : (callLog.isCancelled
              ? Icons.call_end_rounded
              : Icons.call_rounded);
      final title = formatCallLogTitle(callLog, isMe: isMe);
      final detail = callLog.isAnswered && callLog.durationSec > 0
          ? '${formatCallDuration(callLog.durationSec)} · ${msg.timestamp}'
          : (callLog.isMissed
              ? 'No answer · ${msg.timestamp}'
              : msg.timestamp);

      return Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.line, width: 1.0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(iconData, size: 18, color: accent),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.fgMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Call back',
                constraints:
                    const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: colors.surface2,
                  side: BorderSide(color: colors.line),
                ),
                icon: Icon(
                  Icons.call_outlined,
                  size: 18,
                  color: colors.brand,
                ),
                onPressed: () {
                  CallSignalingService.instance.startCall(
                    threadId: _threadId,
                    peerId: _peerId,
                    peerName: widget.conversation.peerName,
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    final attachmentUrl = msg.attachmentUrl?.trim() ?? '';
    final isRemoteImage = attachmentUrl.isNotEmpty &&
        _isImageAttachment(attachmentUrl) &&
        (attachmentUrl.startsWith('http://') ||
            attachmentUrl.startsWith('https://'));
    final hasCaption =
        msg.text.trim().isNotEmpty && !msg.text.trim().startsWith('📎');
    final bubbleRadius = BorderRadius.only(
      topLeft: const Radius.circular(AppRadius.lg),
      topRight: const Radius.circular(AppRadius.lg),
      bottomLeft: Radius.circular(isMe ? AppRadius.lg : 4.0),
      bottomRight: Radius.circular(isMe ? 4.0 : AppRadius.lg),
    );

    Widget buildImageError() => Container(
          width: 248,
          height: 160,
          color: colors.surface2,
          child: Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: colors.fgMuted,
            ),
          ),
        );

    Widget buildTimestampPill() => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                msg.timestamp,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (isMe) ...[
                const SizedBox(width: 4),
                Icon(
                  msg.status == 'seen' ? Icons.done_all : Icons.done,
                  size: 13,
                  color: Colors.white,
                ),
              ],
            ],
          ),
        );

    Widget contentBubble;
    if (isRemoteImage && !hasCaption) {
      contentBubble = GestureDetector(
        onTap: () => _showImagePreview(attachmentUrl),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 248, maxHeight: 280),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.surface2,
            borderRadius: bubbleRadius,
            border: Border.all(color: colors.line, width: 1.0),
          ),
          child: Stack(
            children: [
              Image.network(
                attachmentUrl,
                width: 248,
                cacheWidth: 720,
                gaplessPlayback: true,
                fit: BoxFit.cover,
                loadingBuilder: (_, child, progress) {
                  if (progress == null) return child;
                  return Container(
                    width: 248,
                    height: 180,
                    color: colors.surface2,
                    child: const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                },
                errorBuilder: (_, _, _) => buildImageError(),
              ),
              if (msg.isPinned)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.push_pin, size: 11, color: Colors.white),
                        SizedBox(width: 3),
                        Text(
                          'Pinned',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                right: 8,
                bottom: 8,
                child: buildTimestampPill(),
              ),
            ],
          ),
        ),
      );
    } else if (isRemoteImage && hasCaption) {
      contentBubble = Container(
        constraints: const BoxConstraints(maxWidth: 256),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: isMe ? colors.brand : colors.surface,
          borderRadius: bubbleRadius,
          border: isMe ? null : Border.all(color: colors.line, width: 1.0),
        ),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => _showImagePreview(attachmentUrl),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 248, maxHeight: 260),
                  child: Image.network(
                    attachmentUrl,
                    width: 248,
                    cacheWidth: 720,
                    gaplessPlayback: true,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => buildImageError(),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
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
                  Text.rich(
                    buildEmojiSafeTextSpan(
                      msg.text,
                      TextStyle(
                        fontSize: 14,
                        color: isMe ? Colors.white : colors.fg,
                        height: 1.4,
                      ),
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
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (isMe) ...[
                        const SizedBox(width: 4),
                        Icon(
                          msg.status == 'seen' ? Icons.done_all : Icons.done,
                          size: 13,
                          color: Colors.white70,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      contentBubble = Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isMe ? colors.brand : colors.surface,
          borderRadius: bubbleRadius,
          border: isMe ? null : Border.all(color: colors.line, width: 1.0),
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
            if (attachmentUrl.isNotEmpty) ...[
              if (_isAudioAttachment(msg))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: VoiceMessageBubble(
                    source: attachmentUrl,
                    fallbackDurationLabel: _extractVoiceDurationLabel(msg.text),
                    isMe: isMe,
                  ),
                )
              else
                InkWell(
                  onTap: () => _openAttachmentUrl(attachmentUrl),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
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
                            (Uri.tryParse(attachmentUrl)
                                        ?.pathSegments
                                        .lastOrNull ??
                                    attachmentUrl)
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
            if (!_isAudioAttachment(msg))
              Text.rich(
                buildEmojiSafeTextSpan(
                  msg.text,
                  TextStyle(
                    fontSize: 14,
                    color: isMe ? Colors.white : colors.fg,
                    height: 1.4,
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (msg.editedAt != null ||
                    _editedMessageIds.contains(msg.id)) ...[
                  Text(
                    'Edited · ',
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: isMe ? Colors.white70 : colors.fgSubtle,
                    ),
                  ),
                ],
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
                    msg.status == 'seen' ? Icons.done_all : Icons.done,
                    size: 13,
                    color: Colors.white70,
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    }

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
              contentBubble,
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
                        child: Text.rich(
                          buildEmojiSafeTextSpan(
                            entry.value.length > 1
                                ? '${entry.key} ${entry.value.length}'
                                : entry.key,
                            TextStyle(
                              fontSize: 12,
                              color: colors.fg,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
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
    final bottomSafe = MediaQuery.viewInsetsOf(context).bottom > 0
        ? AppSpacing.sm
        : MediaQuery.paddingOf(context).bottom + AppSpacing.sm;

    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        _editingMessage != null ? AppSpacing.xs : AppSpacing.sm,
        AppSpacing.md,
        bottomSafe,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line, width: 1.0)),
      ),
      child: _isRecordingVoice
          ? _buildRecordingBar(colors)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_editingMessage != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(10, 4, 2, 4),
                    decoration: BoxDecoration(
                      color: colors.surface2,
                      borderRadius: BorderRadius.circular(12),
                      border: Border(
                        left: BorderSide(color: colors.brand, width: 2.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: colors.brand,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Editing message',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.brand,
                                ),
                              ),
                              Text(
                                _editingMessage!.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cancel edit',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: colors.fgMuted,
                          ),
                          onPressed: _cancelEditingMessage,
                        ),
                      ],
                    ),
                  ),
                Row(
              children: [
                if (!_hasComposerText || _showMediaIconsWhileTyping) ...[
                  IconButton(
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: _isUploadingAttachment
                        ? UcLoadingIndicator.inline(
                            size: 18,
                            strokeWidth: 2,
                            color: colors.brand,
                          )
                        : Icon(
                            Icons.photo_camera_outlined,
                            color: colors.brand,
                            size: 22,
                          ),
                    tooltip: 'Take photo',
                    onPressed: _handleCameraPhotoPick,
                  ),
                  IconButton(
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.photo_library_outlined,
                      color: colors.brand,
                      size: 22,
                    ),
                    tooltip: 'Choose photo',
                    onPressed: _handleGalleryPhotoPick,
                  ),
                  IconButton(
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.attach_file_rounded,
                      color: colors.brand,
                      size: 22,
                    ),
                    tooltip: 'Attach file or image',
                    onPressed: _handleAttachmentPick,
                  ),
                ] else
                  IconButton(
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.add_circle_outline_rounded,
                      color: colors.brand,
                      size: 24,
                    ),
                    tooltip: 'More attachments',
                    onPressed: () {
                      AppHaptics.selection();
                      setState(() => _showMediaIconsWhileTyping = true);
                    },
                  ),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    constraints: const BoxConstraints(minHeight: 44),
                    decoration: BoxDecoration(
                      color: _isComposerFocused
                          ? colors.surface
                          : colors.surface2,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      border: Border.all(
                        color:
                            _isComposerFocused ? colors.brand : colors.line,
                        width: _isComposerFocused ? 1.5 : 1.0,
                      ),
                      boxShadow: _isComposerFocused
                          ? [
                              BoxShadow(
                                color: colors.brand.withValues(alpha: 0.14),
                                blurRadius: 0,
                                spreadRadius: 2.5,
                              ),
                            ]
                          : null,
                    ),
                    child: TextField(
                      controller: _msgController,
                      focusNode: _composerFocusNode,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      style: TextStyle(fontSize: 14, color: colors.fg),
                      decoration: InputDecoration(
                        filled: false,
                        isDense: true,
                        hintText: 'Type a message...',
                        hintStyle:
                            TextStyle(fontSize: 13, color: colors.fgSubtle),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: anim,
                    child: child,
                  ),
                  child: _isUploadingVoice
                      ? SizedBox(
                          key: const ValueKey('voice-uploading'),
                          width: 44,
                          height: 44,
                          child: Center(
                            child: UcLoadingIndicator.inline(
                              size: 20,
                              strokeWidth: 2,
                              color: colors.brand,
                            ),
                          ),
                        )
                      : _hasComposerText
                          ? ConstrainedBox(
                              key: const ValueKey('composer-send'),
                              constraints: const BoxConstraints(
                                  minWidth: 44, minHeight: 44),
                              child: Material(
                                color: colors.brand,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: _sendMessage,
                                  child: const Padding(
                                    padding: EdgeInsets.all(13),
                                    child: Icon(
                                      Icons.send_rounded,
                                      size: 18,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : ConstrainedBox(
                              key: const ValueKey('composer-mic'),
                              constraints: const BoxConstraints(
                                  minWidth: 44, minHeight: 44),
                              child: Material(
                                color: colors.surface2,
                                shape: CircleBorder(
                                  side: BorderSide(color: colors.line),
                                ),
                                child: Tooltip(
                                  message: 'Record voice message',
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: _startVoiceRecording,
                                    child: Padding(
                                      padding: const EdgeInsets.all(11),
                                      child: Icon(
                                        Icons.mic_none_rounded,
                                        size: 22,
                                        color: colors.fg,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                ),
              ],
            ),
            ],
          ),
    );
  }

  Widget _buildRecordingBar(AppColors colors) {
    return Row(
      children: [
        IconButton(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          tooltip: 'Cancel recording',
          icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
          onPressed: _cancelVoiceRecording,
        ),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.dangerSoft,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(
                color: colors.danger.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.4, end: 1.0),
                  duration: const Duration(milliseconds: 550),
                  builder: (_, opacity, child) => Opacity(
                    opacity: _recordingSeconds.isEven ? 1.0 : opacity,
                    child: child,
                  ),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colors.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatRecordingDuration(_recordingSeconds),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.danger,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Recording voice message',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.fgMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Material(
            color: colors.brand,
            shape: const CircleBorder(),
            child: Tooltip(
              message: 'Send voice message',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _stopAndSendVoiceRecording,
                child: const Padding(
                  padding: EdgeInsets.all(13),
                  child: Icon(
                    Icons.send_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showSharedMediaSheet(
    BuildContext context,
    AppColors colors,
    List<ChatMessage> sharedDocs,
  ) {
    final sharedImages = sharedDocs.where((m) {
      final url = m.attachmentUrl?.trim() ?? '';
      return _isImageAttachment(url) &&
          (url.startsWith('http://') || url.startsWith('https://'));
    }).toList();
    final sharedFiles = sharedDocs.where((m) {
      final url = m.attachmentUrl?.trim() ?? '';
      final isRemoteImg = _isImageAttachment(url) &&
          (url.startsWith('http://') || url.startsWith('https://'));
      return !isRemoteImg;
    }).toList();

    String cleanDisplayName(ChatMessage msg) {
      final raw = msg.text.trim().replaceFirst(RegExp(r'^📎\s*'), '');
      if (raw.isNotEmpty) return raw;
      final url = msg.attachmentUrl?.trim() ?? '';
      return (Uri.tryParse(url)?.pathSegments.lastOrNull ?? url)
          .replaceFirst(RegExp(r'^\d{10,}_'), '');
    }

    var selectedTab = sharedImages.isNotEmpty ? 0 : 1;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
              ),
              decoration: BoxDecoration(
                color: colors.canvas,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Shared Media & Files',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: colors.fg,
                              ),
                            ),
                          ),
                          Text(
                            '${sharedDocs.length} total',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: colors.fgMuted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: UcSegmentedTabs(
                        tabs: [
                          'Media (${sharedImages.length})',
                          'Files (${sharedFiles.length})',
                        ],
                        selectedIndex: selectedTab,
                        onSelected: (idx) =>
                            setSheetState(() => selectedTab = idx),
                        height: 40,
                      ),
                    ),
                    if (selectedTab == 0)
                      sharedImages.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.fromLTRB(16, 8, 16, 28),
                              child: UcEmptyState(
                                icon: Icons.photo_library_outlined,
                                title: 'No Shared Photos',
                                subtitle:
                                    'Photos shared in this conversation will appear here.',
                              ),
                            )
                          : Flexible(
                              child: GridView.builder(
                                shrinkWrap: true,
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 6,
                                  mainAxisSpacing: 6,
                                  childAspectRatio: 1,
                                ),
                                itemCount: sharedImages.length,
                                itemBuilder: (_, idx) {
                                  final url =
                                      sharedImages[idx].attachmentUrl!.trim();
                                  return GestureDetector(
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      _showImagePreview(url);
                                    },
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        color: colors.surface2,
                                        child: Image.network(
                                          url,
                                          cacheWidth: 360,
                                          gaplessPlayback: true,
                                          fit: BoxFit.cover,
                                          loadingBuilder: (_, child, progress) {
                                            if (progress == null) return child;
                                            return Container(
                                              color: colors.surface2,
                                            );
                                          },
                                          errorBuilder: (_, _, _) => Center(
                                            child: Icon(
                                              Icons.broken_image_outlined,
                                              size: 20,
                                              color: colors.fgMuted,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            )
                    else
                      sharedFiles.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.fromLTRB(16, 8, 16, 28),
                              child: UcEmptyState(
                                icon: Icons.folder_open_rounded,
                                title: 'No Shared Files',
                                subtitle:
                                    'Documents and voice notes shared in this chat will appear here.',
                              ),
                            )
                          : Flexible(
                              child: SingleChildScrollView(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                child: Material(
                                  color: colors.surface,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(color: colors.line),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (var i = 0;
                                          i < sharedFiles.length;
                                          i++) ...[
                                        if (i > 0)
                                          Divider(
                                            height: 1,
                                            thickness: 1,
                                            indent: 48,
                                            color: colors.line,
                                          ),
                                        _buildSheetActionRow(
                                          colors: colors,
                                          icon:
                                              _isAudioAttachment(sharedFiles[i])
                                                  ? Icons.graphic_eq_rounded
                                                  : Icons.description_outlined,
                                          label:
                                              cleanDisplayName(sharedFiles[i]),
                                          trailing: Icon(
                                            Icons.open_in_new_rounded,
                                            size: 16,
                                            color: colors.fgSubtle,
                                          ),
                                          onTap: () {
                                            final url =
                                                sharedFiles[i].attachmentUrl ??
                                                    '';
                                            Navigator.pop(ctx);
                                            if (url.isNotEmpty) {
                                              _openAttachmentUrl(url);
                                            }
                                          },
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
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

  void _showThreadInfoSheet(BuildContext context, AppColors colors) {
    final sharedDocs = _messages
        .where((m) => m.attachmentUrl != null && m.attachmentUrl!.isNotEmpty)
        .toList();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            void toggleMute() {
              AppHaptics.selection();
              setState(() => _isMuted = !_isMuted);
              setSheetState(() {});
            }

            return Container(
              decoration: BoxDecoration(
                color: colors.canvas,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
                      const SizedBox(height: 16),
                      ValueListenableBuilder<Set<String>>(
                        valueListenable:
                            PresenceRealtimeService.instance.onlineUserIds,
                        builder: (context, onlineIds, _) {
                          final peerId = widget.conversation.peerId ??
                              widget.conversation.id;
                          final isLive = SupabaseService.instance.isLiveMode;
                          final isOnlineNow = isLive
                              ? PresenceStatus.resolveEffective(
                                  rawStatus:
                                      widget.conversation.peerPresenceStatus ??
                                          (widget.conversation.isOnline
                                              ? 'Active'
                                              : 'Offline'),
                                  isRealtimeOnline: onlineIds.contains(peerId),
                                ).isOnline
                              : widget.conversation.isOnline;
                          return UcAvatar(
                            imageUrl: widget.conversation.avatar,
                            name: widget.conversation.peerName,
                            size: 64,
                            showOnlineDot: isOnlineNow,
                            isOnline: isOnlineNow,
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        widget.conversation.peerName,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.3,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.conversation.peerRole,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.fgMuted,
                        ),
                      ),
                      const SizedBox(height: 18),
                      // 3-Column Quick Actions Row
                      Row(
                        children: [
                          _buildQuickActionTile(
                            colors: colors,
                            icon: Icons.call_outlined,
                            label: 'Audio',
                            onTap: () {
                              Navigator.pop(ctx);
                              _startRealCall(withScreenShare: false);
                            },
                          ),
                          const SizedBox(width: 10),
                          _buildQuickActionTile(
                            colors: colors,
                            icon: Icons.screen_share_outlined,
                            label: 'Share',
                            onTap: () {
                              Navigator.pop(ctx);
                              _startRealCall(withScreenShare: true);
                            },
                          ),
                          const SizedBox(width: 10),
                          _buildQuickActionTile(
                            colors: colors,
                            icon: _isMuted
                                ? Icons.notifications_off_rounded
                                : Icons.notifications_none_rounded,
                            label: _isMuted ? 'Muted' : 'Mute',
                            active: _isMuted,
                            onTap: toggleMute,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Grouped Details Card
                      Material(
                        color: colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: colors.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildSheetActionRow(
                              colors: colors,
                              icon: _isMuted
                                  ? Icons.notifications_off_outlined
                                  : Icons.notifications_outlined,
                              label: _isMuted
                                  ? 'Unmute Notifications'
                                  : 'Mute Notifications',
                              trailing: Switch.adaptive(
                                value: !_isMuted,
                                activeThumbColor: Colors.white,
                                activeTrackColor: colors.brand,
                                onChanged: (_) => toggleMute(),
                              ),
                              onTap: toggleMute,
                            ),
                            Divider(
                              height: 1,
                              thickness: 1,
                              indent: 48,
                              color: colors.line,
                            ),
                            _buildSheetActionRow(
                              colors: colors,
                              icon: Icons.photo_library_outlined,
                              label: 'Shared Media & Files',
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.surface2,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: colors.line),
                                    ),
                                    child: Text(
                                      '${sharedDocs.length}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: colors.fgMuted,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: colors.fgSubtle,
                                  ),
                                ],
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                _showSharedMediaSheet(
                                  context,
                                  colors,
                                  sharedDocs,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
