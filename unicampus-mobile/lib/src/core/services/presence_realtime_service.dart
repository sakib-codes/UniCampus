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
  bool _activeCallProtected = false;
  bool _subscribed = false;
  Timer? _backgroundGraceTimer;
  Timer? _remoteGraceTimer;
  final Map<String, DateTime> _lastSeenOnlineAt = <String, DateTime>{};

  static const Duration _backgroundGrace = Duration(seconds: 6);
  static const Duration _remoteOfflineGrace = Duration(seconds: 4);

  @visibleForTesting
  bool get isActiveCallProtected => _activeCallProtected;

  @visibleForTesting
  bool get shouldTrackPresence =>
      (_inForeground || _activeCallProtected) &&
      _myStatus != PresenceStatus.offline;

  bool isUserOnline(String userId) {
    final clean = userId.trim();
    if (clean.isEmpty) return false;
    return onlineUserIds.value.contains(clean);
  }

  /// Keeps the user's presence tracked while an audio/screen call or incoming
  /// ring is active, even if Android briefly backgrounds or overlays CallKit.
  void setActiveCallProtection(bool active) {
    if (_activeCallProtected == active) return;
    _activeCallProtected = active;
    if (active) {
      _backgroundGraceTimer?.cancel();
      _backgroundGraceTimer = null;
      unawaited(_applyTracking());
    } else if (!_inForeground) {
      _scheduleBackgroundUntrack();
    }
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
    if (inForeground) {
      _backgroundGraceTimer?.cancel();
      _backgroundGraceTimer = null;
      unawaited(_applyTracking());
    } else if (_activeCallProtected) {
      _backgroundGraceTimer?.cancel();
      _backgroundGraceTimer = null;
    } else {
      _scheduleBackgroundUntrack();
    }
  }

  void _scheduleBackgroundUntrack() {
    _backgroundGraceTimer?.cancel();
    _backgroundGraceTimer = Timer(_backgroundGrace, () {
      _backgroundGraceTimer = null;
      if (!_inForeground && !_activeCallProtected) {
        unawaited(_applyTracking());
      }
    });
  }

  Future<void> _applyTracking() async {
    final channel = _channel;
    final uid = _userId;
    if (channel == null || uid == null || !_subscribed) return;
    try {
      if (shouldTrackPresence) {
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
    final rawIds = <String>{};
    try {
      final state = channel.presenceState();
      for (final singleState in state) {
        final key = singleState.key.trim();
        if (SupabaseService.isValidUuid(key)) {
          rawIds.add(key);
        }
        for (final presence in singleState.presences) {
          final uid = presence.payload['user_id']?.toString().trim() ?? '';
          if (uid.isNotEmpty) {
            rawIds.add(uid);
          }
        }
      }
    } catch (_) {
      return;
    }

    final now = DateTime.now();
    for (final id in rawIds) {
      _lastSeenOnlineAt[id] = now;
    }

    final mergedIds = <String>{...rawIds};
    Duration? earliestExpiry;
    final staleKeys = <String>[];

    for (final prevId in onlineUserIds.value) {
      if (rawIds.contains(prevId)) continue;
      final lastSeen = _lastSeenOnlineAt[prevId];
      if (lastSeen == null) continue;
      final elapsed = now.difference(lastSeen);
      if (elapsed < _remoteOfflineGrace) {
        mergedIds.add(prevId);
        final remaining = _remoteOfflineGrace - elapsed;
        if (earliestExpiry == null || remaining < earliestExpiry) {
          earliestExpiry = remaining;
        }
      } else {
        staleKeys.add(prevId);
      }
    }
    for (final key in staleKeys) {
      _lastSeenOnlineAt.remove(key);
    }

    _remoteGraceTimer?.cancel();
    _remoteGraceTimer = null;
    if (earliestExpiry != null) {
      _remoteGraceTimer = Timer(
        earliestExpiry + const Duration(milliseconds: 50),
        _syncOnlineUsers,
      );
    }

    if (!setEquals(onlineUserIds.value, mergedIds)) {
      onlineUserIds.value = Set<String>.unmodifiable(mergedIds);
    }
  }

  Future<void> disconnect() async {
    _backgroundGraceTimer?.cancel();
    _backgroundGraceTimer = null;
    _remoteGraceTimer?.cancel();
    _remoteGraceTimer = null;
    _lastSeenOnlineAt.clear();
    _activeCallProtected = false;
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
