import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import 'call_signaling_service.dart';

/// Top-level background handler required by Firebase Messaging.
/// Wakes up Android even when the screen is locked or the app is terminated
/// and displays a native full-screen incoming call UI (like WhatsApp / SIM).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  await CallPushService.handleRemoteCallMessage(message.data);
}

class CallPushService {
  CallPushService._();
  static final CallPushService instance = CallPushService._();

  bool _initialized = false;
  String? _registeredUserId;
  StreamSubscription<String>? _tokenRefreshSub;

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    _initialized = true;

    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      // Foreground FCM messages: Realtime usually delivers first, but cancel
      // should still dismiss any visible CallKit UI.
      FirebaseMessaging.onMessage.listen((msg) {
        final type = (msg.data['type'] ?? '').toString();
        if (type == 'call_cancel') {
          final cid = (msg.data['callId'] ?? '').toString();
          if (cid.isNotEmpty) {
            unawaited(FlutterCallkitIncoming.endCall(cid));
          }
        }
      });

      FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        final type = (msg.data['type'] ?? '').toString();
        if (type != 'call_invite' && type != 'call_cancel') {
          PushNotificationService.instance.handleExternalTap(msg.data);
        }
      });

      final initialMsg = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMsg != null) {
        final type = (initialMsg.data['type'] ?? '').toString();
        if (type != 'call_invite' && type != 'call_cancel') {
          PushNotificationService.instance.handleExternalTap(initialMsg.data);
        }
      }

      FlutterCallkitIncoming.onEvent.listen(_onCallkitEvent);
    } catch (_) {
      // Best-effort: never block app startup in tests or unsupported platforms.
    }
  }

  Future<void> registerDeviceToken(String userId) async {
    if (kIsWeb || userId.isEmpty) return;
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    await initialize();
    _registeredUserId = userId;

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _saveToken(userId, token);
      }

      await _tokenRefreshSub?.cancel();
      // ignore: deprecated_member_use
      _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
        final uid = _registeredUserId;
        if (uid != null && newToken.isNotEmpty) {
          unawaited(_saveToken(uid, newToken));
        }
      });
    } catch (_) {
      // Ignore if Google Play Services / Firebase is unavailable.
    }
  }

  Future<void> _saveToken(String userId, String token) async {
    final client = SupabaseService.instance.client;
    if (client == null) return;
    final platform = Platform.isIOS ? 'ios' : 'android';
    try {
      final existing = await client
          .from('push_subscriptions')
          .select('id')
          .eq('user_id', userId)
          .eq('fcm_token', token)
          .maybeSingle();
      if (existing != null) {
        await client.from('push_subscriptions').update({
          'is_active': true,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', existing['id']);
      } else {
        await client.from('push_subscriptions').insert({
          'user_id': userId,
          'platform': platform,
          'fcm_token': token,
          'is_active': true,
        });
      }
    } catch (_) {}
  }

  Future<void> endCallkitUi(String? callId) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      if (callId != null && callId.isNotEmpty) {
        await FlutterCallkitIncoming.endCall(callId);
      } else {
        await FlutterCallkitIncoming.endAllCalls();
      }
    } catch (_) {}
  }

  IncomingCallInvite? _inviteFromParams(CallKitParams params) {
    final extra = params.extra ?? const <String, dynamic>{};
    final callId =
        params.id.isNotEmpty ? params.id : (extra['callId'] ?? '').toString();
    final callerId = (extra['callerId'] ?? '').toString();
    if (callId.isEmpty || callerId.isEmpty) return null;
    final callerName =
        (extra['callerName'] ?? params.nameCaller ?? 'Campus Member')
            .toString();
    final threadId = (extra['threadId'] ?? '').toString();
    final withScreenShare = extra['withScreenShare'] == true ||
        extra['withScreenShare'] == 'true';
    return IncomingCallInvite(
      callId: callId,
      threadId: threadId,
      callerId: callerId,
      callerName: callerName,
      withScreenShare: withScreenShare,
    );
  }

  void _onCallkitEvent(CallEvent? event) {
    if (event == null) return;
    switch (event) {
      case CallEventActionCallAccept(:final callKitParams):
        final invite = _inviteFromParams(callKitParams);
        if (invite != null) {
          unawaited(
            CallSignalingService.instance.acceptIncomingFromPush(invite),
          );
        }
      case CallEventActionCallDecline(:final callKitParams):
        final invite =
            _inviteFromParams(callKitParams) ??
            CallSignalingService.instance.incomingInvite;
        if (invite != null) {
          unawaited(
            CallSignalingService.instance.rejectIncomingFromPush(invite),
          );
        } else {
          unawaited(CallSignalingService.instance.rejectIncomingCall());
        }
      case CallEventActionCallEnded(:final callKitParams):
        final cid = callKitParams.id;
        final signaling = CallSignalingService.instance;
        if (cid.isNotEmpty && signaling.callId == cid) {
          if (signaling.phase == CallPhase.ringingIn) {
            unawaited(signaling.rejectIncomingCall());
          } else {
            unawaited(signaling.endCall());
          }
        }
      default:
        break;
    }
  }

  /// Checks if the user accepted an incoming call from CallKit while the app
  /// was terminated and resumes the WebRTC handshake once signed in.
  Future<void> checkPendingAcceptedCall() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      final active = await FlutterCallkitIncoming.activeCalls();
      for (final params in active) {
        if (!params.isAccepted) continue;
        final invite = _inviteFromParams(params);
        if (invite != null) {
          await CallSignalingService.instance.acceptIncomingFromPush(invite);
          break;
        }
      }
    } catch (_) {}
  }

  static Future<void> handleRemoteCallMessage(
    Map<String, dynamic> data,
  ) async {
    final type = (data['type'] ?? '').toString();
    final callId = (data['callId'] ?? '').toString();
    if (callId.isEmpty) return;

    if (type == 'call_cancel') {
      try {
        await FlutterCallkitIncoming.endCall(callId);
      } catch (_) {}
      return;
    }

    if (type != 'call_invite') return;

    final callerName = (data['callerName'] ?? 'Campus Member').toString();
    final withScreenShare = data['withScreenShare'] == 'true';

    final params = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'UniCampus',
      handle: withScreenShare
          ? 'Audio Call + Screen Share'
          : 'UniCampus Audio Call',
      type: 0, // 0 = Audio call
      duration: 45000,
      extra: <String, dynamic>{
        'callId': callId,
        'threadId': (data['threadId'] ?? '').toString(),
        'callerId': (data['callerId'] ?? '').toString(),
        'callerName': callerName,
        'withScreenShare': withScreenShare,
      },
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#0B0B10',
        actionColor: '#605BFF',
        textColor: '#FFFFFF',
        textAccept: 'Accept',
        textDecline: 'Decline',
        incomingCallNotificationChannelName: 'Incoming Calls',
        missedCallNotificationChannelName: 'Missed Calls',
        isShowFullLockedScreen: true,
      ),
      ios: const IOSParams(
        iconName: 'AppIcon',
        handleType: 'generic',
        supportsVideo: false,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
      ),
    );

    try {
      await FlutterCallkitIncoming.showCallkitIncoming(params);
    } catch (_) {}
  }
}
