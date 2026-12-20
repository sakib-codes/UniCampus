import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/presence_status.dart';
import '../../../core/services/presence_realtime_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../utils/call_log_format.dart';
import 'call_push_service.dart';
import 'call_tones.dart';

/// Max wait for the callee to answer before auto-cancelling.
const Duration _ringTimeout = Duration(seconds: 45);

/// Max wait for ICE/DTLS to connect after the call is accepted.
const Duration _connectTimeout = Duration(seconds: 30);

/// `disconnected` is often transient on mobile networks; allow recovery.
const Duration _disconnectGrace = Duration(seconds: 8);

const String _noRelayFailureMessage =
    'Could not connect audio because the network blocks direct calls. '
    'Configure a TURN relay server.';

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
  DateTime? _connectedAt;
  bool _hadScreenShare = false;
  final Set<String> _loggedCallIds = <String>{};

  String? _currentUserId;
  String _currentUserName = 'UniCampus User';
  late final String _deviceId = _generateUuid();
  String? _remoteDeviceId;
  final Set<String> _handledCallIds = <String>{};
  RealtimeChannel? _signalChannel;
  final Set<String> _processedSignalIds = <String>{};
  IncomingCallInvite? _pendingPushAcceptInvite;

  @visibleForTesting
  String get deviceIdForTest => _deviceId;

  RTCPeerConnection? _pc;
  MediaStream? _localAudioStream;
  MediaStream? _localScreenStream;
  RTCRtpSender? _screenSender;
  final List<RTCIceCandidate> _pendingIce = <RTCIceCandidate>[];

  /// Serializes realtime signal handling so ICE never races the offer/answer.
  Future<void> _signalQueue = Future<void>.value();
  Timer? _ringTimer;
  Timer? _connectTimer;
  Timer? _disconnectTimer;
  Timer? _pollTimer;
  Timer? _endedTimer;

  final RTCVideoRenderer remoteScreenRenderer = RTCVideoRenderer();
  final RTCVideoRenderer localScreenRenderer = RTCVideoRenderer();
  bool _renderersReady = false;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  bool _notificationsInitialized = false;
  static const int _incomingCallNotificationId = 9042;
  static const MethodChannel _screenShareChannel =
      MethodChannel('com.unicampus.apps/screen_share');

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      SystemChannels.textInput
          .invokeMethod<void>('TextInput.hide')
          .catchError((_) {}),
    );
  }

  Future<void> _startScreenShareService() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _screenShareChannel.invokeMethod<bool>('start');
    } catch (_) {}
  }

  Future<void> _stopScreenShareService() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _screenShareChannel.invokeMethod<bool>('stop');
    } catch (_) {}
  }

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
  bool get hasActiveOverlay => _phase != CallPhase.idle;

  void dismissEndedState() {
    if (_phase != CallPhase.ended) return;
    _endedTimer?.cancel();
    _endedTimer = null;
    _phase = CallPhase.idle;
    _peerName = '';
    _error = null;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    _syncTones();
    super.notifyListeners();
  }

  void _syncTones() {
    switch (_phase) {
      case CallPhase.ringingOut:
        unawaited(CallTonePlayer.instance.play(CallToneKind.ringback));
      case CallPhase.ringingIn:
        unawaited(CallTonePlayer.instance.play(CallToneKind.ringtone));
      default:
        unawaited(CallTonePlayer.instance.stop());
    }
  }

  void _startRingTimeout(String callId) {
    _ringTimer?.cancel();
    _ringTimer = Timer(_ringTimeout, () {
      if (_callId != callId) return;
      if (_phase == CallPhase.ringingOut) {
        unawaited(endCall(errorMessage: 'No answer.', logStatusOverride: 'missed'));
      } else if (_phase == CallPhase.ringingIn) {
        _cleanupCall('Missed call.');
      }
    });
  }

  void _startConnectTimeout(String callId) {
    _ringTimer?.cancel();
    _ringTimer = null;
    _connectTimer?.cancel();
    _connectTimer = Timer(_connectTimeout, () {
      if (_callId != callId || _phase != CallPhase.connecting) return;
      unawaited(endCall(
        errorMessage: _hasTurnRelay
            ? 'Could not connect audio. Please check your network and try again.'
            : _noRelayFailureMessage,
      ));
    });
  }

  void _markConnected() {
    _connectTimer?.cancel();
    _connectTimer = null;
    _disconnectTimer?.cancel();
    _disconnectTimer = null;
    if (_phase == CallPhase.connected) return;
    _phase = CallPhase.connected;
    _connectedAt ??= DateTime.now();
    _error = null;
    notifyListeners();
    if (_pendingAutoScreenShare && !_isIncoming) {
      _pendingAutoScreenShare = false;
      unawaited(_startScreenShare());
    }
  }

  void _scheduleDisconnect(RTCPeerConnection pc) {
    if (_disconnectTimer != null) return;
    _disconnectTimer = Timer(_disconnectGrace, () async {
      _disconnectTimer = null;
      if (!identical(_pc, pc)) return;
      final state = await pc.getConnectionState();
      final ice = await pc.getIceConnectionState();
      final recovered =
          state == RTCPeerConnectionState.RTCPeerConnectionStateConnected ||
              ice == RTCIceConnectionState.RTCIceConnectionStateConnected ||
              ice == RTCIceConnectionState.RTCIceConnectionStateCompleted;
      if (!recovered && identical(_pc, pc)) {
        unawaited(endCall(errorMessage: 'Call disconnected.'));
      }
    });
  }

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
            ? 'Incoming Audio Call + Screen Share · Tap to answer'
            : 'Incoming Audio Call · Tap to answer',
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

  static String _envValue(String key, String compileTime) {
    if (compileTime.isNotEmpty) return compileTime.trim();
    if (!dotenv.isInitialized) return '';
    return (dotenv.env[key] ?? '').trim();
  }

  /// Comma-separated TURN URLs (same values as web `NEXT_PUBLIC_TURN_URL`).
  List<String> get _turnUrls => _envValue(
        'TURN_URL',
        const String.fromEnvironment('TURN_URL'),
      )
          .split(',')
          .map((u) => u.trim())
          .where((u) => u.startsWith('turn:') || u.startsWith('turns:'))
          .toList();

  String get _turnUsername => _envValue(
        'TURN_USERNAME',
        const String.fromEnvironment('TURN_USERNAME'),
      );

  String get _turnCredential => _envValue(
        'TURN_CREDENTIAL',
        const String.fromEnvironment('TURN_CREDENTIAL'),
      );

  bool get _hasTurnRelay =>
      _turnUrls.isNotEmpty &&
      _turnUsername.isNotEmpty &&
      _turnCredential.isNotEmpty;

  @visibleForTesting
  static Map<String, dynamic> buildIceConfig({
    required List<String> turnUrls,
    required String turnUser,
    required String turnPass,
  }) {
    final validTurnUrls = turnUrls
        .map((u) => u.trim())
        .where((u) => u.startsWith('turn:') || u.startsWith('turns:'))
        .toList();
    final hasValidTurn = validTurnUrls.isNotEmpty &&
        turnUser.trim().isNotEmpty &&
        turnPass.trim().isNotEmpty;
    final servers = <Map<String, dynamic>>[
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
          'stun:stun.relay.metered.ca:80',
        ],
      },
      if (hasValidTurn)
        {
          'urls': validTurnUrls,
          'username': turnUser.trim(),
          'credential': turnPass.trim(),
        },
    ];
    return {'iceServers': servers, 'sdpSemantics': 'unified-plan'};
  }

  Map<String, dynamic> _iceConfig({bool stunOnly = false}) => buildIceConfig(
        turnUrls: stunOnly ? const <String>[] : _turnUrls,
        turnUser: stunOnly ? '' : _turnUsername,
        turnPass: stunOnly ? '' : _turnCredential,
      );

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
    unawaited(CallPushService.instance.registerDeviceToken(userId));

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
            _signalQueue = _signalQueue
                .then((_) => _handleIncomingSignal(row))
                .catchError((_) {});
          },
        )
        .subscribe();

    _signalChannel = ch;

    final pending = _pendingPushAcceptInvite;
    if (pending != null) {
      _pendingPushAcceptInvite = null;
      unawaited(acceptIncomingFromPush(pending));
    } else {
      unawaited(CallPushService.instance.checkPendingAcceptedCall());
    }
  }

  void stopListeningForIncomingCalls() {
    final client = SupabaseService.instance.client;
    if (_signalChannel != null && client != null) {
      client.removeChannel(_signalChannel!);
    }
    _signalChannel = null;
    _currentUserId = null;
    _processedSignalIds.clear();
    _handledCallIds.clear();
    _loggedCallIds.clear();
  }

  Future<void> _sendSignal({
    required String callId,
    String? threadId,
    required String recipientId,
    required String signalType,
    Map<String, dynamic> payload = const {},
  }) async {
    final client = SupabaseService.instance.client;
    final senderId = _currentUserId ?? SupabaseService.instance.currentUser?.id;
    if (client == null || senderId == null || senderId.isEmpty) return;
    final enrichedPayload = <String, dynamic>{
      ...payload,
      'deviceId': _deviceId,
    };
    await client.from('call_signals').insert({
      'call_id': callId,
      'thread_id': threadId ?? _threadId ?? '',
      'sender_id': senderId,
      'sender_name': _currentUserName,
      'recipient_id': recipientId,
      'signal_type': signalType,
      'payload': enrichedPayload,
    });
    if (signalType == 'invite' ||
        signalType == 'cancel' ||
        signalType == 'call_handled') {
      unawaited(
        client.functions
            .invoke(
              'send-call-push',
              body: {
                'type': signalType == 'invite' ? 'call_invite' : 'call_cancel',
                'callId': callId,
                'threadId': threadId ?? _threadId ?? '',
                'recipientId': recipientId,
                'callerName': _currentUserName,
                'withScreenShare': payload['withScreenShare'] == true,
              },
            )
            .catchError((_) => FunctionResponse(status: 500)),
      );
    }
  }

  /// Silently dismisses a ringing incoming call (e.g. answered/declined on
  /// another device or cancelled by the caller) without sending a `reject`.
  void dismissIncomingCall(String callId) {
    if (callId.isEmpty) return;
    _handledCallIds.add(callId);
    if (_callId == callId && _phase == CallPhase.ringingIn) {
      _cleanupCall(null);
    }
  }

  bool _isFromBoundRemoteDevice(String senderDeviceId) {
    if (_remoteDeviceId == null ||
        _remoteDeviceId!.isEmpty ||
        senderDeviceId.isEmpty) {
      return true;
    }
    return senderDeviceId == _remoteDeviceId;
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
    final senderDeviceId = (payload['deviceId'] ?? '').toString();

    if (_currentUserId == null) return;
    if (senderId == _currentUserId) {
      if (signalType == 'call_handled') {
        if (senderDeviceId.isNotEmpty && senderDeviceId == _deviceId) return;
        dismissIncomingCall(callId);
      }
      return;
    }

    switch (signalType) {
      case 'invite':
        if (_handledCallIds.contains(callId)) return;
        final isDnd = PushNotificationService.instance.isDoNotDisturb ||
            PresenceStatus.fromRaw(AuthController.instance.user.availabilityStatus)
                .isDnd;
        if (isDnd) {
          await _sendSignal(
            callId: callId,
            threadId: threadId,
            recipientId: senderId,
            signalType: 'reject',
            payload: const {'reason': 'dnd'},
          ).catchError((_) {});
          return;
        }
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
        _remoteDeviceId = senderDeviceId.isNotEmpty ? senderDeviceId : null;
        _isIncoming = true;
        _incomingInvite = invite;
        _error = null;
        _dismissKeyboard();
        PresenceRealtimeService.instance.setActiveCallProtection(true);
        notifyListeners();
        final isForeground =
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
        if (!isForeground) {
          unawaited(_showIncomingCallNotification(invite));
        }
        _startRingTimeout(invite.callId);
        return;

      case 'cancel':
        _handledCallIds.add(callId);
        if (_phase == CallPhase.ringingIn && callId == _callId) {
          _cleanupCall(null);
        }
        return;

      case 'accept':
        if (callId != _callId || _isIncoming) return;
        if (_phase != CallPhase.ringingOut) return;
        _remoteDeviceId = senderDeviceId.isNotEmpty ? senderDeviceId : null;
        _phase = CallPhase.connecting;
        notifyListeners();
        _startConnectTimeout(callId);
        try {
          await _createAndSendOffer();
        } catch (_) {
          await endCall(errorMessage: 'Failed to start call audio.');
        }
        return;

      case 'reject':
        if (callId != _callId || _isIncoming || _phase != CallPhase.ringingOut) {
          return;
        }
        final reason = (payload['reason'] ?? '').toString();
        _cleanupCall(
          reason == 'dnd'
              ? 'User is on Do Not Disturb.'
              : reason == 'busy'
                  ? 'User is currently on another call.'
                  : 'Call declined.',
          logStatusOverride: reason == 'busy' ? 'missed' : 'declined',
        );
        return;

      case 'offer':
        if (callId == _callId && _phase == CallPhase.ringingIn) {
          dismissIncomingCall(callId);
          return;
        }
        if (callId != _callId || _pc == null) return;
        if (!_isFromBoundRemoteDevice(senderDeviceId)) return;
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
          await endCall(errorMessage: 'Failed to negotiate call audio.');
        }
        return;

      case 'answer':
        if (callId != _callId || _pc == null) return;
        if (!_isFromBoundRemoteDevice(senderDeviceId)) return;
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
        if (!_isFromBoundRemoteDevice(senderDeviceId)) return;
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
          try {
            await _pc!.addCandidate(candidate);
          } catch (_) {}
        } else {
          _pendingIce.add(candidate);
        }
        return;

      case 'screen_state':
        if (callId != _callId) return;
        if (!_isFromBoundRemoteDevice(senderDeviceId)) return;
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
        if (!_isFromBoundRemoteDevice(senderDeviceId)) return;
        _cleanupCall(null);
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

    _endedTimer?.cancel();
    _endedTimer = null;
    if (_phase != CallPhase.idle && _phase != CallPhase.ended) {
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
    _dismissKeyboard();
    PresenceRealtimeService.instance.setActiveCallProtection(true);
    notifyListeners();
    _startOutgoingPoll(newCallId);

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
      _startRingTimeout(newCallId);
    } catch (e) {
      _cleanupCall('Could not start call: $e');
    }
  }

  /// Called when the user taps Accept on the native lock-screen CallKit UI.
  Future<void> acceptIncomingFromPush(IncomingCallInvite invite) async {
    if (_currentUserId == null) {
      _pendingPushAcceptInvite = invite;
      return;
    }
    if (_phase == CallPhase.connecting || _phase == CallPhase.connected) {
      if (_callId == invite.callId) return;
    }
    if (_phase == CallPhase.idle) {
      _phase = CallPhase.ringingIn;
      _callId = invite.callId;
      _threadId = invite.threadId;
      _peerId = invite.callerId;
      _peerName = invite.callerName;
      _isIncoming = true;
      _incomingInvite = invite;
      _error = null;
      _dismissKeyboard();
      notifyListeners();
    }
    await acceptIncomingCall();
  }

  void _startOutgoingPoll(String callId) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 3000), (_) async {
      if (_callId != callId || _phase != CallPhase.ringingOut) {
        _pollTimer?.cancel();
        _pollTimer = null;
        return;
      }
      final client = SupabaseService.instance.client;
      final uid = _currentUserId ?? SupabaseService.instance.currentUser?.id;
      if (client == null || uid == null) return;
      try {
        final rows = await client
            .from('call_signals')
            .select()
            .eq('call_id', callId)
            .eq('recipient_id', uid)
            .inFilter('signal_type', ['reject', 'accept', 'hangup'])
            .order('created_at', ascending: true);
        for (final row in rows) {
          final id = (row['id'] ?? '').toString();
          if (id.isEmpty || _processedSignalIds.contains(id)) continue;
          _processedSignalIds.add(id);
          await _handleIncomingSignal(row);
        }
      } catch (_) {}
    });
  }

  /// Called when the user taps Decline on the native lock-screen CallKit UI.
  Future<void> rejectIncomingFromPush(IncomingCallInvite invite) async {
    if (SupabaseService.instance.client == null) {
      await SupabaseService.initializeFromEnvironment();
    }
    _currentUserId ??= SupabaseService.instance.currentUser?.id;
    if (_incomingInvite == null) {
      _incomingInvite = invite;
      _callId = invite.callId;
      _threadId = invite.threadId;
      _peerId = invite.callerId;
    }
    await rejectIncomingCall();
  }

  Future<void> acceptIncomingCall() async {
    final invite = _incomingInvite;
    if (invite == null || _currentUserId == null) return;

    _phase = CallPhase.connecting;
    _error = null;
    PresenceRealtimeService.instance.setActiveCallProtection(true);
    notifyListeners();
    unawaited(_cancelIncomingCallNotification());
    _startConnectTimeout(invite.callId);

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
      unawaited(
        _sendSignal(
          callId: invite.callId,
          threadId: invite.threadId,
          recipientId: _currentUserId!,
          signalType: 'call_handled',
          payload: const {'action': 'accepted'},
        ).catchError((_) {}),
      );
    } catch (e) {
      _cleanupCall('Could not accept call: $e');
    }
  }

  Future<void> rejectIncomingCall({String reason = 'declined'}) async {
    final invite = _incomingInvite;
    final activeCallId = invite?.callId ?? _callId;
    final targetPeer = invite?.callerId ?? _peerId;
    final activeThreadId = invite?.threadId ?? _threadId;
    if (activeCallId != null && activeCallId.isNotEmpty) {
      _handledCallIds.add(activeCallId);
    }
    if (activeCallId != null &&
        activeCallId.isNotEmpty &&
        targetPeer != null &&
        targetPeer.isNotEmpty) {
      await _sendSignal(
        callId: activeCallId,
        threadId: activeThreadId,
        recipientId: targetPeer,
        signalType: 'reject',
        payload: {'reason': reason},
      ).catchError((_) {});
    }
    if (activeCallId != null &&
        activeCallId.isNotEmpty &&
        _currentUserId != null &&
        reason == 'declined') {
      unawaited(
        _sendSignal(
          callId: activeCallId,
          threadId: activeThreadId,
          recipientId: _currentUserId!,
          signalType: 'call_handled',
          payload: const {'action': 'rejected'},
        ).catchError((_) {}),
      );
    }
    _cleanupCall(null);
  }

  /// Triggers the full-screen in-app incoming call UI when a foreground FCM
  /// `call_invite` arrives before (or instead of) Supabase Realtime.
  Future<void> handleForegroundPushInvite(IncomingCallInvite invite) async {
    if (_handledCallIds.contains(invite.callId)) return;
    final isDnd = PushNotificationService.instance.isDoNotDisturb ||
        PresenceStatus.fromRaw(AuthController.instance.user.availabilityStatus)
            .isDnd;
    if (isDnd) {
      await _sendSignal(
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: invite.callerId,
        signalType: 'reject',
        payload: const {'reason': 'dnd'},
      ).catchError((_) {});
      return;
    }
    if (_phase != CallPhase.idle || _callId == invite.callId) return;
    _phase = CallPhase.ringingIn;
    _callId = invite.callId;
    _threadId = invite.threadId;
    _peerId = invite.callerId;
    _peerName = invite.callerName;
    _isIncoming = true;
    _incomingInvite = invite;
    _error = null;
    _dismissKeyboard();
    PresenceRealtimeService.instance.setActiveCallProtection(true);
    notifyListeners();
    _startRingTimeout(invite.callId);
  }

  Future<void> endCall({
    String? errorMessage,
    String? logStatusOverride,
  }) async {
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
    _cleanupCall(errorMessage, logStatusOverride: logStatusOverride);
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
      if (!kIsWeb && Platform.isAndroid) {
        final granted = await Helper.requestCapturePermission();
        if (!granted) {
          return;
        }
        await _startScreenShareService();
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      final stream = await navigator.mediaDevices.getDisplayMedia({
        'video': true,
        'audio': false,
      });
      final tracks = stream.getVideoTracks();
      if (tracks.isEmpty) {
        await _stopScreenShareService();
        return;
      }

      final videoTrack = tracks.first;
      videoTrack.onEnded = () {
        _stopScreenShare();
      };

      _localScreenStream = stream;
      localScreenRenderer.srcObject = stream;
      _screenSender = await _pc!.addTrack(videoTrack, stream);
      _isLocalScreenSharing = true;
      _hadScreenShare = true;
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
      await _stopScreenShareService();
      _error = 'Screen share cancelled or unavailable.';
      notifyListeners();
    }
  }

  Future<void> _stopScreenShare() async {
    unawaited(_stopScreenShareService());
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
      _error = 'Microphone unavailable. Connected in listen-only mode.';
      notifyListeners();
    }
  }

  Future<void> _createPeerConnection(String activeCallId, String peerId) async {
    Future<RTCPeerConnection> initPc({required bool stunOnly}) async {
      final candidatePc = await createPeerConnection(
        _iceConfig(stunOnly: stunOnly),
      ).timeout(const Duration(seconds: 5));
      try {
        if (_localAudioStream != null) {
          for (final track in _localAudioStream!.getAudioTracks()) {
            await candidatePc.addTrack(track, _localAudioStream!);
          }
        }
        return candidatePc;
      } catch (_) {
        try {
          await candidatePc.close();
        } catch (_) {}
        rethrow;
      }
    }

    RTCPeerConnection pc;
    try {
      pc = await initPc(stunOnly: false);
    } catch (_) {
      pc = await initPc(stunOnly: true);
    }
    _pendingIce.clear();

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
      if (!identical(_pc, pc)) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _markConnected();
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _scheduleDisconnect(pc);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          unawaited(endCall(
            errorMessage: _phase == CallPhase.connected || _hasTurnRelay
                ? 'Call connection lost.'
                : _noRelayFailureMessage,
          ));
        default:
          break;
      }
    };

    // Fallback: some Android builds report ICE state before connection state.
    pc.onIceConnectionState = (RTCIceConnectionState state) {
      if (!identical(_pc, pc)) return;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _markConnected();
      } else if (state ==
          RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        _scheduleDisconnect(pc);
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

  void _cleanupCall(String? errorMessage, {String? logStatusOverride}) {
    final wasActive = _phase != CallPhase.idle && _phase != CallPhase.ended;
    final lastPeerName = _peerName;
    final endedCallId = _callId;
    final endedPeerId = _peerId;
    final endedThreadId = _threadId;
    final wasIncoming = _isIncoming;
    final prevPhase = _phase;
    final connectedAt = _connectedAt;
    final hadScreenShare =
        _hadScreenShare || _isLocalScreenSharing || _isRemoteScreenSharing;

    if (!wasIncoming &&
        _currentUserId != null &&
        _currentUserId!.isNotEmpty &&
        endedCallId != null &&
        endedCallId.isNotEmpty &&
        endedPeerId != null &&
        endedPeerId.isNotEmpty &&
        !_loggedCallIds.contains(endedCallId)) {
      String? logStatus;
      var durationSec = 0;
      if (connectedAt != null) {
        logStatus = 'answered';
        durationSec = DateTime.now().difference(connectedAt).inSeconds;
      } else if (logStatusOverride != null) {
        logStatus = logStatusOverride;
      } else if (prevPhase == CallPhase.ringingOut) {
        logStatus = 'cancelled';
      }
      if (logStatus != null) {
        _loggedCallIds.add(endedCallId);
        unawaited(
          SupabaseService.instance
              .sendDirectMessage(
                senderId: _currentUserId!,
                senderName: _currentUserName,
                recipientId: endedPeerId,
                recipientName:
                    lastPeerName.isNotEmpty ? lastPeerName : 'Campus Member',
                body: encodeCallLog(
                  status: logStatus,
                  durationSec: durationSec,
                  screenShare: hadScreenShare,
                ),
                threadId: endedThreadId,
              )
              .catchError((_) => <String, dynamic>{}),
        );
      }
    }

    unawaited(_cancelIncomingCallNotification());
    unawaited(CallPushService.instance.endCallkitUi(_callId));
    unawaited(_stopScreenShareService());
    PresenceRealtimeService.instance.setActiveCallProtection(false);
    _ringTimer?.cancel();
    _ringTimer = null;
    _connectTimer?.cancel();
    _connectTimer = null;
    _disconnectTimer?.cancel();
    _disconnectTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _endedTimer?.cancel();
    _endedTimer = null;
    _pendingAutoScreenShare = false;
    _connectedAt = null;
    _hadScreenShare = false;
    try {
      unawaited(Helper.setSpeakerphoneOn(false).catchError((_) {}));
    } catch (_) {}
    final audioStream = _localAudioStream;
    _localAudioStream = null;
    if (audioStream != null) {
      try {
        for (final t in audioStream.getTracks()) {
          try {
            unawaited(t.stop().catchError((_) {}));
          } catch (_) {}
        }
      } catch (_) {}
      try {
        unawaited(audioStream.dispose().catchError((_) {}));
      } catch (_) {}
    }
    final screenStream = _localScreenStream;
    _localScreenStream = null;
    if (screenStream != null) {
      try {
        for (final t in screenStream.getTracks()) {
          try {
            unawaited(t.stop().catchError((_) {}));
          } catch (_) {}
        }
      } catch (_) {}
      try {
        unawaited(screenStream.dispose().catchError((_) {}));
      } catch (_) {}
    }
    _screenSender = null;
    if (_renderersReady) {
      try {
        remoteScreenRenderer.srcObject = null;
      } catch (_) {}
      try {
        localScreenRenderer.srcObject = null;
      } catch (_) {}
    }
    final activePc = _pc;
    _pc = null;
    if (activePc != null) {
      try {
        unawaited(activePc.close().catchError((_) {}));
      } catch (_) {}
    }
    _pendingIce.clear();

    _callId = null;
    _threadId = null;
    _peerId = null;
    _remoteDeviceId = null;
    _isIncoming = false;
    _isMuted = false;
    _isSpeakerOn = false;
    _isLocalScreenSharing = false;
    _isRemoteScreenSharing = false;
    _incomingInvite = null;

    if (wasActive && errorMessage != null && errorMessage.isNotEmpty) {
      _phase = CallPhase.ended;
      _peerName = lastPeerName;
      _error = errorMessage;
      notifyListeners();
      _endedTimer = Timer(const Duration(milliseconds: 1800), () {
        if (_phase != CallPhase.ended) return;
        _phase = CallPhase.idle;
        _peerName = '';
        _error = null;
        notifyListeners();
      });
      return;
    }

    _phase = CallPhase.idle;
    _peerName = '';
    _error = errorMessage;
    notifyListeners();
  }

  @visibleForTesting
  void seedStateForTest({
    required String currentUserId,
    required CallPhase phase,
    String? callId,
    String? threadId,
    String? peerId,
    String peerName = 'Peer',
    String? remoteDeviceId,
    bool isIncoming = false,
    IncomingCallInvite? incomingInvite,
  }) {
    _currentUserId = currentUserId;
    _phase = phase;
    _callId = callId;
    _threadId = threadId;
    _peerId = peerId;
    _peerName = peerName;
    _remoteDeviceId = remoteDeviceId;
    _isIncoming = isIncoming;
    _incomingInvite = incomingInvite;
    _error = null;
  }

  @visibleForTesting
  Future<void> handleSignalForTest(Map<String, dynamic> row) =>
      _handleIncomingSignal(row);

  @visibleForTesting
  void resetForTest() {
    _ringTimer?.cancel();
    _ringTimer = null;
    _connectTimer?.cancel();
    _connectTimer = null;
    _disconnectTimer?.cancel();
    _disconnectTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _endedTimer?.cancel();
    _endedTimer = null;
    _phase = CallPhase.idle;
    _callId = null;
    _threadId = null;
    _peerId = null;
    _peerName = '';
    _remoteDeviceId = null;
    _isIncoming = false;
    _isMuted = false;
    _isSpeakerOn = false;
    _isLocalScreenSharing = false;
    _isRemoteScreenSharing = false;
    _incomingInvite = null;
    _error = null;
    _currentUserId = null;
    _handledCallIds.clear();
    _processedSignalIds.clear();
    _loggedCallIds.clear();
    _pendingIce.clear();
  }
}
