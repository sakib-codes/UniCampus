import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/presence_status.dart';
import 'supabase_service.dart';

/// Shared Supabase Realtime Presence manager (`unicampus-presence`) synchronized
/// with Web (`unicampus-web/src/lib/services/messagesService.ts`).
///
/// A peer is considered genuinely online iff their user UUID is actively present
/// in [onlineUserIds] AND their manual status is not [PresenceStatus.offline].
class PresenceRealtimeService {
  static final PresenceRealtimeService instance =
      PresenceRealtimeService._internal();
  PresenceRealtimeService._internal();

  static const String channelName = 'unicampus-presence';

  final ValueNotifier<Set<String>> onlineUserIds =
      ValueNotifier<Set<String>>(const <String>{});

  RealtimeChannel? _channel;
  String? _userId;
  PresenceStatus _myStatus = PresenceStatus.active;
  bool _inForeground = true;
  bool _subscribed = false;

  bool isUserOnline(String userId) {
    final clean = userId.trim();
    if (clean.isEmpty) return false;
    return onlineUserIds.value.contains(clean);
  }

  void connect({
    required String userId,
    required PresenceStatus status,
  }) {
    final cleanUid = userId.trim();
    final client = SupabaseService.instance.client;
    if (!SupabaseService.instance.isLiveMode ||
        client == null ||
        cleanUid.isEmpty) {
      return;
    }

    _myStatus = status;
    if (_channel != null && _userId == cleanUid) {
      unawaited(_applyTracking());
      return;
    }

    unawaited(disconnect());
    _userId = cleanUid;
    _subscribed = false;

    final channel = client.channel(
      channelName,
      opts: RealtimeChannelConfig(key: cleanUid),
    );
    _channel = channel;

    channel
        .onPresenceSync((_) => _syncOnlineUsers())
        .onPresenceJoin((_) => _syncOnlineUsers())
        .onPresenceLeave((_) => _syncOnlineUsers())
        .subscribe((subStatus, [_]) async {
      if (_channel != channel) return;
      if (subStatus == RealtimeSubscribeStatus.subscribed) {
        _subscribed = true;
        await _applyTracking();
      } else if (subStatus == RealtimeSubscribeStatus.closed ||
          subStatus == RealtimeSubscribeStatus.channelError ||
          subStatus == RealtimeSubscribeStatus.timedOut) {
        _subscribed = false;
      }
    });
  }

  void updateMyStatus(PresenceStatus status) {
    _myStatus = status;
    unawaited(_applyTracking());
  }

  void setAppInForeground(bool inForeground) {
    if (_inForeground == inForeground) return;
    _inForeground = inForeground;
    unawaited(_applyTracking());
  }

  Future<void> _applyTracking() async {
    final channel = _channel;
    final uid = _userId;
    if (channel == null || uid == null || !_subscribed) return;
    try {
      if (_inForeground && _myStatus != PresenceStatus.offline) {
        await channel.track({
          'user_id': uid,
          'online_at': DateTime.now().toUtc().toIso8601String(),
        });
      } else {
        await channel.untrack();
      }
    } catch (_) {
      // Presence tracking is best-effort during transient disconnects.
    }
  }

  void _syncOnlineUsers() {
    final channel = _channel;
    if (channel == null) return;
    final ids = <String>{};
    try {
      final state = channel.presenceState();
      for (final singleState in state) {
        final key = singleState.key.trim();
        if (SupabaseService.isValidUuid(key)) {
          ids.add(key);
        }
        for (final presence in singleState.presences) {
          final uid = presence.payload['user_id']?.toString().trim() ?? '';
          if (uid.isNotEmpty) {
            ids.add(uid);
          }
        }
      }
    } catch (_) {
      return;
    }

    if (!setEquals(onlineUserIds.value, ids)) {
      onlineUserIds.value = Set<String>.unmodifiable(ids);
    }
  }

  Future<void> disconnect() async {
    final channel = _channel;
    _channel = null;
    _userId = null;
    _subscribed = false;
    if (onlineUserIds.value.isNotEmpty) {
      onlineUserIds.value = const <String>{};
    }
    if (channel != null) {
      try {
        await channel.untrack();
      } catch (_) {}
      try {
        await SupabaseService.instance.client?.removeChannel(channel);
      } catch (_) {}
    }
  }
}
