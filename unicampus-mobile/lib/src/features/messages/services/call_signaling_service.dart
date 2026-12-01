import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/supabase_service.dart';

enum CallPhase {
  idle,
  ringingOut,
  ringingIn,
  connecting,
  connected,
  ended,
}

class IncomingCallInvite {
  final String callId;
  final String threadId;
  final String callerId;
  final String callerName;
  final bool withScreenShare;

  const IncomingCallInvite({
    required this.callId,
    required this.threadId,
    required this.callerId,
    required this.callerName,
    this.withScreenShare = false,
  });
}

/// Cross-platform WebRTC Audio Call + Screen Share signaling service backed by
/// `public.call_signals` + Supabase `postgres_changes` Realtime (the exact same
/// proven pipeline powering `direct_messages` across Web and Mobile).
class CallSignalingService extends ChangeNotifier {
  static final CallSignalingService instance = CallSignalingService._internal();
  CallSignalingService._internal();

  CallPhase _phase = CallPhase.idle;
  String? _callId;
  String? _threadId;
  String? _peerId;
  String _peerName = '';
  bool _isIncoming = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isLocalScreenSharing = false;
  bool _isRemoteScreenSharing = false;
  String? _error;
  IncomingCallInvite? _incomingInvite;
  bool _pendingAutoScreenShare = false;

  String? _currentUserId;
  String _currentUserName = 'UniCampus User';
  RealtimeChannel? _signalChannel;
  final Set<String> _processedSignalIds = <String>{};

  RTCPeerConnection? _pc;
  MediaStream? _localAudioStream;
  MediaStream? _localScreenStream;
  RTCRtpSender? _screenSender;
  final List<RTCIceCandidate> _pendingIce = <RTCIceCandidate>[];

  final RTCVideoRenderer remoteScreenRenderer = RTCVideoRenderer();
  final RTCVideoRenderer localScreenRenderer = RTCVideoRenderer();
  bool _renderersReady = false;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  bool _notificationsInitialized = false;
  static const int _incomingCallNotificationId = 9042;

  CallPhase get phase => _phase;
  String? get callId => _callId;
  String? get threadId => _threadId;
  String? get peerId => _peerId;
  String get peerName => _peerName;
  bool get isIncoming => _isIncoming;
  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isLocalScreenSharing => _isLocalScreenSharing;
  bool get isRemoteScreenSharing => _isRemoteScreenSharing;
  String? get error => _error;
  IncomingCallInvite? get incomingInvite => _incomingInvite;
  bool get hasActiveOverlay =>
      _phase != CallPhase.idle && _phase != CallPhase.ended;

  Future<void> _initNotifications() async {
    if (_notificationsInitialized) return;
    _notificationsInitialized = true;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _notifications.initialize(settings: initSettings);
      await _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  Future<void> _showIncomingCallNotification(IncomingCallInvite invite) async {
    await _initNotifications();
    try {
      const androidDetails = AndroidNotificationDetails(
        'unicampus_incoming_calls',
        'Incoming Calls',
        channelDescription: 'High-priority audio & screen share call alerts',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
      );
      const details = NotificationDetails(android: androidDetails);
      await _notifications.show(
        id: _incomingCallNotificationId,
        title: invite.callerName,
        body: invite.withScreenShare
            ? 'Incoming Audio Call + Screen Share — Tap to answer'
            : 'Incoming Audio Call — Tap to answer',
        notificationDetails: details,
      );
    } catch (_) {}
  }

  Future<void> _cancelIncomingCallNotification() async {
    try {
      await _notifications.cancel(id: _incomingCallNotificationId);
    } catch (_) {}
  }

  Future<void> _ensureRenderers() async {
    if (_renderersReady) return;
    await remoteScreenRenderer.initialize().timeout(const Duration(seconds: 4));
    await localScreenRenderer.initialize().timeout(const Duration(seconds: 4));
    _renderersReady = true;
  }

  Map<String, dynamic> _iceConfig() {
    const turnUrl = String.fromEnvironment('TURN_URL');
    const turnUser = String.fromEnvironment('TURN_USERNAME');
    const turnPass = String.fromEnvironment('TURN_CREDENTIAL');
    final servers = <Map<String, dynamic>>[
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
        ],
      },
      if (turnUrl.isNotEmpty)
        {
          'urls': turnUrl,
          if (turnUser.isNotEmpty) 'username': turnUser,
          if (turnPass.isNotEmpty) 'credential': turnPass,
        },
    ];
    return {'iceServers': servers};
  }

  String _generateUuid() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    return '${hex(bytes[0])}${hex(bytes[1])}${hex(bytes[2])}${hex(bytes[3])}-'
        '${hex(bytes[4])}${hex(bytes[5])}-'
        '${hex(bytes[6])}${hex(bytes[7])}-'
        '${hex(bytes[8])}${hex(bytes[9])}-'
        '${hex(bytes[10])}${hex(bytes[11])}${hex(bytes[12])}${hex(bytes[13])}${hex(bytes[14])}${hex(bytes[15])}';
  }

  void listenForIncomingCalls(String userId, String userName) {
    final client = SupabaseService.instance.client;
    if (client == null || userId.isEmpty) return;
    _currentUserName = userName.isNotEmpty ? userName : 'UniCampus User';
    if (_currentUserId == userId && _signalChannel != null) return;

    stopListeningForIncomingCalls();
    _currentUserId = userId;
    unawaited(_initNotifications());

    final ch = client
        .channel('unicampus-call-signals-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'call_signals',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'recipient_id',
            value: userId,
          ),
          callback: (payload) {
            final row = payload.newRecord;
            final id = (row['id'] ?? '').toString();
            if (id.isEmpty || _processedSignalIds.contains(id)) return;
            _processedSignalIds.add(id);
            _handleIncomingSignal(row);
          },
        )
        .subscribe();

    _signalChannel = ch;
  }

  void stopListeningForIncomingCalls() {
    final client = SupabaseService.instance.client;
    if (_signalChannel != null && client != null) {
      client.removeChannel(_signalChannel!);
    }
    _signalChannel = null;
    _currentUserId = null;
  }

  Future<void> _sendSignal({
    required String callId,
    String? threadId,
    required String recipientId,
    required String signalType,
    Map<String, dynamic> payload = const {},
  }) async {
    final client = SupabaseService.instance.client;
    if (client == null || _currentUserId == null) return;
    await client.from('call_signals').insert({
      'call_id': callId,
      'thread_id': threadId ?? _threadId ?? '',
      'sender_id': _currentUserId,
      'sender_name': _currentUserName,
      'recipient_id': recipientId,
      'signal_type': signalType,
      'payload': payload,
    });
  }

  Future<void> _handleIncomingSignal(Map<String, dynamic> row) async {
    final senderId = (row['sender_id'] ?? '').toString();
    final callId = (row['call_id'] ?? '').toString();
    final threadId = (row['thread_id'] ?? '').toString();
    final senderName = (row['sender_name'] ?? 'Campus Member').toString();
    final signalType = (row['signal_type'] ?? '').toString();
    final payload = row['payload'] is Map
        ? Map<String, dynamic>.from(row['payload'] as Map)
        : const <String, dynamic>{};

    if (_currentUserId == null || senderId == _currentUserId) return;

    switch (signalType) {
      case 'invite':
        if (_phase != CallPhase.idle) {
          await _sendSignal(
            callId: callId,
            threadId: threadId,
            recipientId: senderId,
            signalType: 'reject',
            payload: const {'reason': 'busy'},
          ).catchError((_) {});
          return;
        }
        final invite = IncomingCallInvite(
          callId: callId,
          threadId: threadId,
          callerId: senderId,
          callerName: senderName,
          withScreenShare: payload['withScreenShare'] == true,
        );
        _phase = CallPhase.ringingIn;
        _callId = invite.callId;
        _threadId = invite.threadId;
        _peerId = invite.callerId;
        _peerName = invite.callerName;
        _isIncoming = true;
        _incomingInvite = invite;
        _error = null;
        notifyListeners();
        unawaited(_showIncomingCallNotification(invite));
        return;

      case 'cancel':
        if (_phase == CallPhase.ringingIn && callId == _callId) {
          _cleanupCall();
        }
        return;

      case 'accept':
        if (callId != _callId || _isIncoming) return;
        _phase = CallPhase.connecting;
        notifyListeners();
        await _createAndSendOffer();
        if (_pendingAutoScreenShare) {
          _pendingAutoScreenShare = false;
          await _startScreenShare();
        }
        return;

      case 'reject':
        if (callId != _callId) return;
        final reason = (payload['reason'] ?? '').toString();
        _cleanupCall(
          reason == 'busy'
              ? 'User is currently on another call.'
              : 'Call declined.',
        );
        return;

      case 'offer':
        if (callId != _callId || _pc == null) return;
        final sdp = (payload['sdp'] ?? '').toString();
        final type = (payload['type'] ?? 'offer').toString();
        if (sdp.isEmpty) return;
        try {
          await _pc!.setRemoteDescription(RTCSessionDescription(sdp, type));
          await _flushPendingIce();
          final answer = await _pc!.createAnswer();
          await _pc!.setLocalDescription(answer);
          await _sendSignal(
            callId: callId,
            recipientId: senderId,
            signalType: 'answer',
            payload: {'sdp': answer.sdp, 'type': answer.type},
          );
        } catch (_) {
          _cleanupCall('Failed to negotiate call audio.');
        }
        return;

      case 'answer':
        if (callId != _callId || _pc == null) return;
        final sdp = (payload['sdp'] ?? '').toString();
        final type = (payload['type'] ?? 'answer').toString();
        if (sdp.isEmpty) return;
        try {
          await _pc!.setRemoteDescription(RTCSessionDescription(sdp, type));
          await _flushPendingIce();
        } catch (_) {}
        return;

      case 'ice':
        if (callId != _callId || _pc == null) return;
        final candStr = (payload['candidate'] ?? '').toString();
        if (candStr.isEmpty) return;
        final candidate = RTCIceCandidate(
          candStr,
          payload['sdpMid']?.toString(),
          payload['sdpMLineIndex'] is int
              ? payload['sdpMLineIndex'] as int
              : int.tryParse('${payload['sdpMLineIndex'] ?? ''}'),
        );
        final remoteDesc = await _pc!.getRemoteDescription();
        if (remoteDesc != null) {
          await _pc!.addCandidate(candidate);
        } else {
          _pendingIce.add(candidate);
        }
        return;

      case 'screen_state':
        if (callId != _callId) return;
        if (payload['sharing'] != true) {
          if (_renderersReady) {
            remoteScreenRenderer.srcObject = null;
          }
          _isRemoteScreenSharing = false;
          notifyListeners();
        }
        return;

      case 'hangup':
        if (callId != _callId) return;
        _cleanupCall();
        return;
    }
  }

  Future<void> startCall({
    required String peerId,
    required String peerName,
    required String threadId,
    bool withScreenShare = false,
  }) async {
    if (_currentUserId == null) {
      _error = 'Live Supabase connection is required for real calls.';
      notifyListeners();
      return;
    }

    if (_phase != CallPhase.idle) {
      await endCall();
    }

    final newCallId = _generateUuid();
    _pendingAutoScreenShare = withScreenShare;
    _phase = CallPhase.ringingOut;
    _callId = newCallId;
    _threadId = threadId;
    _peerId = peerId;
    _peerName = peerName;
    _isIncoming = false;
    _isMuted = false;
    _isSpeakerOn = withScreenShare;
    _isLocalScreenSharing = false;
    _isRemoteScreenSharing = false;
    _error = null;
    _incomingInvite = null;
    notifyListeners();

    try {
      await _ensureRenderers();
      await _acquireLocalAudio();
      await _createPeerConnection(newCallId, peerId);
      await _sendSignal(
        callId: newCallId,
        threadId: threadId,
        recipientId: peerId,
        signalType: 'invite',
        payload: {'withScreenShare': withScreenShare},
      );
    } catch (e) {
      _cleanupCall('Could not start call: $e');
    }
  }

  Future<void> acceptIncomingCall() async {
    final invite = _incomingInvite;
    if (invite == null || _currentUserId == null) return;

    _phase = CallPhase.connecting;
    _error = null;
    notifyListeners();
    unawaited(_cancelIncomingCallNotification());

    try {
      await _ensureRenderers();
      await _acquireLocalAudio();
      await _createPeerConnection(invite.callId, invite.callerId);
      await _sendSignal(
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: invite.callerId,
        signalType: 'accept',
      );
    } catch (e) {
      _cleanupCall('Could not accept call: $e');
    }
  }

  Future<void> rejectIncomingCall({String reason = 'declined'}) async {
    final invite = _incomingInvite;
    if (invite != null && _currentUserId != null) {
      await _sendSignal(
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: invite.callerId,
        signalType: 'reject',
        payload: {'reason': reason},
      ).catchError((_) {});
    }
    _cleanupCall();
  }

  Future<void> endCall() async {
    final activeId = _callId;
    final targetPeer = _peerId;
    if (activeId != null && targetPeer != null && _currentUserId != null) {
      final signalType = _phase == CallPhase.ringingOut ? 'cancel' : 'hangup';
      await _sendSignal(
        callId: activeId,
        recipientId: targetPeer,
        signalType: signalType,
      ).catchError((_) {});
    }
    _cleanupCall();
  }

  void toggleMute() {
    _isMuted = !_isMuted;
    if (_localAudioStream != null) {
      for (final track in _localAudioStream!.getAudioTracks()) {
        track.enabled = !_isMuted;
      }
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> toggleScreenShare() async {
    if (_isLocalScreenSharing) {
      await _stopScreenShare();
    } else {
      await _startScreenShare();
    }
  }

  Future<void> _startScreenShare() async {
    if (_pc == null ||
        _callId == null ||
        _peerId == null ||
        _currentUserId == null) {
      return;
    }
    try {
      final stream = await navigator.mediaDevices.getDisplayMedia({
        'video': true,
        'audio': false,
      });
      final tracks = stream.getVideoTracks();
      if (tracks.isEmpty) return;

      final videoTrack = tracks.first;
      videoTrack.onEnded = () {
        _stopScreenShare();
      };

      _localScreenStream = stream;
      localScreenRenderer.srcObject = stream;
      _screenSender = await _pc!.addTrack(videoTrack, stream);
      _isLocalScreenSharing = true;
      _error = null;
      notifyListeners();

      await _sendSignal(
        callId: _callId!,
        recipientId: _peerId!,
        signalType: 'screen_state',
        payload: const {'sharing': true},
      );
      await _createAndSendOffer();
    } catch (_) {
      _error = 'Screen share cancelled or unavailable.';
      notifyListeners();
    }
  }

  Future<void> _stopScreenShare() async {
    if (_localScreenStream != null) {
      for (final t in _localScreenStream!.getTracks()) {
        await t.stop();
      }
      await _localScreenStream!.dispose();
      _localScreenStream = null;
    }
    if (_renderersReady) {
      localScreenRenderer.srcObject = null;
    }
    if (_pc != null && _screenSender != null) {
      try {
        await _pc!.removeTrack(_screenSender!);
      } catch (_) {}
      _screenSender = null;
    }

    final wasSharing = _isLocalScreenSharing;
    _isLocalScreenSharing = false;
    notifyListeners();

    if (wasSharing &&
        _callId != null &&
        _peerId != null &&
        _currentUserId != null) {
      await _sendSignal(
        callId: _callId!,
        recipientId: _peerId!,
        signalType: 'screen_state',
        payload: const {'sharing': false},
      ).catchError((_) {});
      if (_pc != null) {
        await _createAndSendOffer();
      }
    }
  }

  Future<void> _acquireLocalAudio() async {
    try {
      _localAudioStream = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      }).timeout(const Duration(seconds: 4));
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {
      // Allow call & screen share handshake to proceed in listen-only mode
      // if microphone permission is denied or unavailable on emulator.
      _localAudioStream = null;
      _error = 'Microphone unavailable — connected in listen-only mode.';
      notifyListeners();
    }
  }

  Future<void> _createPeerConnection(String activeCallId, String peerId) async {
    final pc = await createPeerConnection(_iceConfig())
        .timeout(const Duration(seconds: 5));
    _pendingIce.clear();

    if (_localAudioStream != null) {
      for (final track in _localAudioStream!.getAudioTracks()) {
        await pc.addTrack(track, _localAudioStream!);
      }
    }

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate == null || _currentUserId == null) return;
      _sendSignal(
        callId: activeCallId,
        recipientId: peerId,
        signalType: 'ice',
        payload: {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      ).catchError((_) {});
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (event.track.kind == 'video') {
        final stream = event.streams.isNotEmpty ? event.streams.first : null;
        if (stream != null && _renderersReady) {
          remoteScreenRenderer.srcObject = stream;
          _isRemoteScreenSharing = true;
          notifyListeners();
        }
        event.track.onEnded = () {
          if (_renderersReady) {
            remoteScreenRenderer.srcObject = null;
          }
          _isRemoteScreenSharing = false;
          notifyListeners();
        };
      }
    };

    pc.onConnectionState = (RTCPeerConnectionState state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _phase = CallPhase.connected;
        _error = null;
        notifyListeners();
      } else if (state ==
              RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _cleanupCall('Call disconnected.');
      }
    };

    _pc = pc;
  }

  Future<void> _createAndSendOffer() async {
    if (_pc == null ||
        _callId == null ||
        _peerId == null ||
        _currentUserId == null) {
      return;
    }
    final offer = await _pc!.createOffer();
    await _pc!.setLocalDescription(offer);
    await _sendSignal(
      callId: _callId!,
      recipientId: _peerId!,
      signalType: 'offer',
      payload: {'sdp': offer.sdp, 'type': offer.type},
    );
  }

  Future<void> _flushPendingIce() async {
    if (_pc == null) return;
    final queued = List<RTCIceCandidate>.from(_pendingIce);
    _pendingIce.clear();
    for (final c in queued) {
      try {
        await _pc!.addCandidate(c);
      } catch (_) {}
    }
  }

  void _cleanupCall([String? errorMessage]) {
    unawaited(_cancelIncomingCallNotification());
    _pendingAutoScreenShare = false;
    if (_localAudioStream != null) {
      for (final t in _localAudioStream!.getTracks()) {
        t.stop();
      }
      _localAudioStream!.dispose();
      _localAudioStream = null;
    }
    if (_localScreenStream != null) {
      for (final t in _localScreenStream!.getTracks()) {
        t.stop();
      }
      _localScreenStream!.dispose();
      _localScreenStream = null;
    }
    _screenSender = null;
    if (_renderersReady) {
      remoteScreenRenderer.srcObject = null;
      localScreenRenderer.srcObject = null;
    }
    if (_pc != null) {
      _pc!.close();
      _pc = null;
    }
    _pendingIce.clear();

    _phase = CallPhase.idle;
    _callId = null;
    _threadId = null;
    _peerId = null;
    _peerName = '';
    _isIncoming = false;
    _isMuted = false;
    _isSpeakerOn = false;
    _isLocalScreenSharing = false;
    _isRemoteScreenSharing = false;
    _incomingInvite = null;
    _error = errorMessage;
    notifyListeners();
  }
}
