import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/mock_data.dart';
import '../models/user_role.dart';
import 'supabase_service.dart';

enum PushTargetType {
  all('all'),
  role('role'),
  department('department'),
  semester('semester'),
  user('user'),
  users('users');

  final String value;
  const PushTargetType(this.value);
}

/// UniCampus Mobile Push Notification Service.
///
/// - Delivers targeted (`user`, `users`), group (`role`, `department`, `semester`),
///   and broadcast (`all`) notifications in real time via Supabase Realtime +
///   native Android/iOS OS notifications (`flutter_local_notifications`).
/// - Deduplicates foreground/background FCM vs Realtime notifications so users
///   never see double banners on the lock screen or notification shade.
/// - Schedules local 10-minute pre-class reminders using `timezone` +
///   `zonedSchedule` for Student and Faculty timetables.
class PushNotificationService extends ChangeNotifier
    with WidgetsBindingObserver {
  static final PushNotificationService instance =
      PushNotificationService._internal();
  PushNotificationService._internal();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _scheduledReminderIdsKey =
      'uc_scheduled_class_reminder_ids';

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _tzInitialized = false;
  bool _observerAttached = false;
  bool _fcmActive = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  String? _activeChatThreadId;
  String? _activeChatPeerId;
  bool _isViewingInbox = false;
  bool _isDoNotDisturb = false;
  String? _listeningUserId;
  RealtimeChannel? _channel;
  final Set<String> _seenIds = <String>{};
  final Set<int> _scheduledReminderIds = <int>{};
  void Function(Map<String, dynamic> notification)? _onNotificationReceived;
  void Function(Map<String, dynamic> payload)? _onNotificationTapped;
  Map<String, dynamic>? _pendingLaunchPayload;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
  }

  /// Marks whether Firebase Cloud Messaging is actively registered on this device.
  /// When active in background/locked state, FCM displays the OS notification
  /// directly so the Realtime listener skips showing a duplicate local banner.
  void markFcmActive(bool active) {
    _fcmActive = active;
  }

  @visibleForTesting
  bool get isFcmActive => _fcmActive;

  /// Marks the currently open direct chat thread so incoming messages in that
  /// thread do not trigger foreground banners or increment unread badges.
  void setActiveChat({String? threadId, String? peerId}) {
    _activeChatThreadId = threadId;
    _activeChatPeerId = peerId;
  }

  /// Clears the currently open direct chat thread tracker.
  void clearActiveChat() {
    _activeChatThreadId = null;
    _activeChatPeerId = null;
  }

  /// Marks whether the user is currently viewing the Messages inbox screen.
  void setViewingInbox(bool viewing) {
    _isViewingInbox = viewing;
  }

  /// Whether the user is currently viewing the inbox or an active chat thread.
  bool get isViewingMessaging =>
      _isViewingInbox ||
      (_activeChatThreadId != null && _activeChatThreadId!.isNotEmpty) ||
      (_activeChatPeerId != null && _activeChatPeerId!.isNotEmpty);

  @visibleForTesting
  void setLifecycleStateForTest(AppLifecycleState state) {
    _lifecycleState = state;
  }

  /// Marks whether the user has enabled Do Not Disturb presence status.
  void setDoNotDisturb(bool enabled) {
    _isDoNotDisturb = enabled;
  }

  /// Whether Do Not Disturb is currently active (silences banners & incoming calls).
  bool get isDoNotDisturb => _isDoNotDisturb;

  @visibleForTesting
  bool shouldShowNativeBanner({
    required String category,
    String? senderId,
    String? threadId,
    bool fromRealtime = false,
    @visibleForTesting bool? isMobileOverride,
  }) {
    if (_isDoNotDisturb) {
      return false;
    }
    final isMobile = isMobileOverride ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));
    // Prevent double lock-screen notifications when FCM already handles background delivery.
    if (fromRealtime &&
        isMobile &&
        _fcmActive &&
        _lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    if (category.toLowerCase() == 'message' &&
        _lifecycleState == AppLifecycleState.resumed &&
        isViewingMessaging) {
      return false;
    }
    return true;
  }

  @visibleForTesting
  bool shouldIncrementBadge({
    required String category,
    String? senderId,
    String? threadId,
  }) {
    if (category.toLowerCase() == 'message' &&
        _lifecycleState == AppLifecycleState.resumed) {
      final matchesPeer = senderId != null &&
          senderId.isNotEmpty &&
          _activeChatPeerId == senderId;
      final matchesThread = threadId != null &&
          threadId.isNotEmpty &&
          _activeChatThreadId == threadId;
      if (matchesPeer || matchesThread) {
        return false;
      }
    }
    return true;
  }

  void _rememberSeenId(String id) {
    if (id.isEmpty) return;
    _seenIds.add(id);
    if (_seenIds.length > 150) {
      _seenIds.remove(_seenIds.first);
    }
  }

  /// Handles a non-call FCM message received while the app is in foreground.
  /// Shares `_seenIds` and Android `tag` with the Realtime listener to guarantee
  /// at most one notification banner per `notification_id`.
  void handleForegroundFcmMessage(RemoteMessage message) {
    final data = message.data;
    final id = (data['notification_id'] ?? message.messageId ?? '').toString().trim();
    if (id.isNotEmpty && _seenIds.contains(id)) return;
    final title =
        (message.notification?.title ?? data['title'] ?? 'UniCampus Alert')
            .toString();
    final body = (message.notification?.body ?? data['body'] ?? '').toString();
    final category = (data['category'] ?? 'general').toString();
    final senderId = data['sender_id']?.toString();
    final threadId = data['conversation_id']?.toString();

    if (id.isNotEmpty) {
      _rememberSeenId(id);
    }

    if (shouldShowNativeBanner(
      category: category,
      senderId: senderId,
      threadId: threadId,
      fromRealtime: false,
    )) {
      final payloadJson = jsonEncode({
        'category': category,
        if (data['action_url'] != null) 'action_url': data['action_url'].toString(),
        if (data['route'] != null) 'route': data['route'].toString(),
        if (data['course_code'] != null) 'course_code': data['course_code'].toString(),
        'title': title,
      });
      final notifId = id.isNotEmpty
          ? (id.hashCode & 0x7fffffff)
          : (DateTime.now().millisecondsSinceEpoch & 0x7fffffff);
      _showNativeNotification(
        id: notifId,
        title: title,
        body: body,
        payload: payloadJson,
        tag: id.isNotEmpty ? id : null,
      );
    }

    if (shouldIncrementBadge(
      category: category,
      senderId: senderId,
      threadId: threadId,
    )) {
      _onNotificationReceived?.call({
        ...data,
        'title': title,
        'body': body,
        'category': category,
      });
    }
    notifyListeners();
  }

  Map<String, dynamic> _parsePayload(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    final trimmed = raw.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) {
          return decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {}
    }
    return {'category': trimmed};
  }

  void handleExternalTap(Map<String, dynamic> data) {
    if (data.isEmpty) return;
    final normalized = data.map((k, v) => MapEntry(k.toString(), v));
    final handler = _onNotificationTapped;
    if (handler != null) {
      handler(normalized);
    } else {
      _pendingLaunchPayload = normalized;
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    final parsed = _parsePayload(response.payload);
    if (parsed.isEmpty) return;
    handleExternalTap(parsed);
  }

  void _ensureTimezoneInitialized() {
    if (_tzInitialized) return;
    _tzInitialized = true;
    try {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Dhaka'));
    } catch (_) {
      try {
        tz.setLocalLocation(tz.UTC);
      } catch (_) {}
    }
  }

  Future<void> _ensureLocalNotificationsReady() async {
    _ensureTimezoneInitialized();
    if (_initialized) return;
    _initialized = true;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings();
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
        macOS: darwinInit,
      );
      await _notifications.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );
      final launchDetails =
          await _notifications.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final parsed =
            _parsePayload(launchDetails?.notificationResponse?.payload);
        if (parsed.isNotEmpty) {
          _pendingLaunchPayload = parsed;
        }
      }
      final androidPlugin = _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          'unicampus_alerts',
          'UniCampus Alerts',
          description:
              'Targeted, group, and campus-wide UniCampus push notifications',
          importance: Importance.high,
        ),
      );
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          'unicampus_class_reminders',
          'Class Reminders',
          description: 'Alerts sent 10 minutes before scheduled classes begin',
          importance: Importance.high,
        ),
      );
    } catch (_) {}
  }

  /// Pure helper computing the weekly reminder day (`0=Sun..6=Sat`), hour, and minute
  /// [leadMinutes] before [startTime] (wrapping across midnight when needed).
  @visibleForTesting
  static ({int dayOfWeek, int hour, int minute})? computeReminderTime(
    int dayOfWeek,
    String startTime, {
    int leadMinutes = 10,
  }) {
    final startMin = AdvisingEngine.parseTimeMinutes(startTime);
    if (startMin < 0) return null;
    var normalizedDay = dayOfWeek % 7;
    if (normalizedDay < 0) normalizedDay += 7;
    var targetMin = startMin - leadMinutes;
    while (targetMin < 0) {
      targetMin += 1440;
      normalizedDay = (normalizedDay - 1 + 7) % 7;
    }
    return (
      dayOfWeek: normalizedDay,
      hour: targetMin ~/ 60,
      minute: targetMin % 60,
    );
  }

  tz.TZDateTime _nextWeeklyOccurrence({
    required int dayOfWeek, // 0=Sun..6=Sat
    required int hour,
    required int minute,
  }) {
    final dartWeekday = dayOfWeek == 0 ? DateTime.sunday : dayOfWeek;
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    var daysUntil = (dartWeekday - now.weekday + 7) % 7;
    if (daysUntil == 0 && !scheduled.isAfter(now)) {
      daysUntil = 7;
    }
    return scheduled.add(Duration(days: daysUntil));
  }

  Future<void> _loadPersistedReminderIds() async {
    if (_scheduledReminderIds.isNotEmpty) return;
    try {
      final raw = await _storage.read(key: _scheduledReminderIdsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final parsed = int.tryParse(item.toString());
            if (parsed != null) _scheduledReminderIds.add(parsed);
          }
        }
      }
    } catch (_) {}
  }

  /// Cancels all scheduled 10-minute pre-class reminder notifications.
  Future<void> cancelClassReminders() async {
    await _loadPersistedReminderIds();
    final ids = List<int>.from(_scheduledReminderIds);
    _scheduledReminderIds.clear();
    for (final id in ids) {
      try {
        await _notifications.cancel(id: id);
      } catch (_) {}
    }
    try {
      await _storage.delete(key: _scheduledReminderIdsKey);
    } catch (_) {}
  }

  /// Schedules weekly recurring local notifications 10 minutes before each
  /// non-holiday routine slot for the current student or faculty member.
  Future<void> scheduleClassReminders(
    List<RoutineSlot> slots, {
    required UserRole role,
    List<String> weeklyHolidays = const [],
  }) async {
    if (kIsWeb) return;
    await _ensureLocalNotificationsReady();
    await cancelClassReminders();
    if (slots.isEmpty) return;

    final nextIds = <int>{};
    const androidDetails = AndroidNotificationDetails(
      'unicampus_class_reminders',
      'Class Reminders',
      channelDescription:
          'Alerts sent 10 minutes before scheduled classes begin',
      importance: Importance.high,
      priority: Priority.high,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: false,
      presentSound: true,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );

    for (final slot in slots) {
      if (BdCalendar.isHoliday(slot.dayOfWeek, weeklyHolidays)) continue;
      final reminder = computeReminderTime(
        slot.dayOfWeek,
        slot.startTime,
        leadMinutes: 10,
      );
      if (reminder == null) continue;

      final key =
          '${slot.courseCode}:${slot.section}:${slot.dayOfWeek}:${slot.startTime}';
      final id = 40000 + (key.hashCode & 0x1fff);
      if (!nextIds.add(id)) continue;

      final scheduledDate = _nextWeeklyOccurrence(
        dayOfWeek: reminder.dayOfWeek,
        hour: reminder.hour,
        minute: reminder.minute,
      );
      final title = 'Class in 10 min · ${slot.courseCode}';
      final body = role == UserRole.teacher
          ? 'Teaching ${slot.courseTitle} (${slot.section}) at ${slot.startTime} in ${slot.room}'
          : '${slot.courseTitle} starts at ${slot.startTime} in ${slot.room}';
      final payloadJson = jsonEncode({
        'category': 'routine',
        'route': '/routine',
        'course_code': slot.courseCode,
        'title': title,
      });

      try {
        await _notifications.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: payloadJson,
        );
      } catch (_) {}
    }

    _scheduledReminderIds
      ..clear()
      ..addAll(nextIds);
    try {
      await _storage.write(
        key: _scheduledReminderIdsKey,
        value: jsonEncode(nextIds.toList()),
      );
    } catch (_) {}
  }

  /// Starts listening for live `public.push_notifications` targeted at [user].
  Future<void> start({
    required UserProfile user,
    void Function(Map<String, dynamic> notification)? onNotificationReceived,
    void Function(Map<String, dynamic> payload)? onNotificationTapped,
  }) async {
    _onNotificationReceived = onNotificationReceived;
    _onNotificationTapped = onNotificationTapped;
    if (!_observerAttached) {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    }
    await _ensureLocalNotificationsReady();

    final pending = _pendingLaunchPayload;
    if (pending != null && _onNotificationTapped != null) {
      _pendingLaunchPayload = null;
      Future.microtask(() => _onNotificationTapped?.call(pending));
    }

    final supabase = SupabaseService.instance;
    final client = supabase.client;
    if (!supabase.isLiveMode || client == null) return;

    final uid = supabase.currentUser?.id ?? user.id;
    if (uid.isEmpty || _listeningUserId == uid) return;

    await stop();
    _listeningUserId = uid;

    _channel = client
        .channel('mobile-push-notifications-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'push_notifications',
          callback: (payload) {
            final row = payload.newRecord;
            if (row.isEmpty) return;
            final id = (row['id'] ?? '').toString().trim();
            if (id.isEmpty || _seenIds.contains(id)) return;
            if (!matchesTarget(row, uid: uid, user: user)) return;

            final senderId = row['sender_id']?.toString();
            final targetType =
                (row['target_type'] ?? '').toString().trim().toLowerCase();
            final targetUserId = (row['target_user_id'] ?? '').toString().trim();
            // Do not echo self-published broadcasts back to the publisher.
            if (senderId != null &&
                senderId.isNotEmpty &&
                senderId == uid &&
                !(targetType == 'user' && targetUserId == uid)) {
              _rememberSeenId(id);
              return;
            }

            _rememberSeenId(id);

            final title = (row['title'] ?? 'UniCampus Alert').toString();
            final body = (row['body'] ?? '').toString();
            final category = (row['category'] ?? 'general').toString();
            final threadId = row['conversation_id']?.toString();
            final payloadJson = jsonEncode({
              'category': category,
              if (row['action_url'] != null)
                'action_url': row['action_url'].toString(),
              if (row['route'] != null) 'route': row['route'].toString(),
              if (row['target_route'] != null)
                'route': row['target_route'].toString(),
              if (row['reference_id'] != null)
                'reference_id': row['reference_id'].toString(),
              if (row['conversation_id'] != null)
                'conversation_id': row['conversation_id'].toString(),
              if (row['sender_id'] != null)
                'sender_id': row['sender_id'].toString(),
              'title': title,
            });

            if (shouldShowNativeBanner(
              category: category,
              senderId: senderId,
              threadId: threadId,
              fromRealtime: true,
            )) {
              _showNativeNotification(
                id: id.hashCode & 0x7fffffff,
                title: title,
                body: body,
                payload: payloadJson,
                tag: id,
              );
            }
            if (shouldIncrementBadge(
              category: category,
              senderId: senderId,
              threadId: threadId,
            )) {
              _onNotificationReceived?.call(row);
            }
            notifyListeners();
          },
        )
        .subscribe();
  }

  /// Stops the active Realtime push listener and clears scheduled reminders.
  Future<void> stop() async {
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAttached = false;
    }
    final client = SupabaseService.instance.client;
    if (_channel != null && client != null) {
      try {
        await client.removeChannel(_channel!);
      } catch (_) {}
    }
    _channel = null;
    _listeningUserId = null;
    _seenIds.clear();
  }

  /// Matches a `public.push_notifications` record against [user] across all 6 scopes:
  /// `all`, `user`, `users`, `role`, `department`, `semester`.
  bool matchesTarget(
    Map<String, dynamic> row, {
    required String uid,
    required UserProfile user,
  }) {
    final targetType = (row['target_type'] ?? '').toString().trim().toLowerCase();
    final roleName = user.role.name.toLowerCase();

    switch (targetType) {
      case 'all':
        return true;
      case 'user':
        return (row['target_user_id'] ?? '').toString() == uid;
      case 'users':
        final raw = row['target_user_ids'];
        if (raw is List) {
          return raw.any((e) => e.toString() == uid);
        }
        return false;
      case 'role':
        final targetRole = (row['target_role'] ?? '').toString().toLowerCase();
        return targetRole.isNotEmpty && targetRole == roleName;
      case 'department':
        final targetDept = (row['target_department_id'] ?? '').toString();
        final targetRole = (row['target_role'] ?? '').toString().toLowerCase();
        final deptMatch =
            targetDept.isNotEmpty && (user.departmentId ?? '') == targetDept;
        final roleMatch = targetRole.isEmpty || targetRole == roleName;
        return deptMatch && roleMatch;
      case 'semester':
        final targetSem = (row['target_semester_id'] ?? '').toString();
        final targetDept = (row['target_department_id'] ?? '').toString();
        final semMatch =
            targetSem.isNotEmpty && (user.semesterId ?? '') == targetSem;
        final deptMatch =
            targetDept.isEmpty || (user.departmentId ?? '') == targetDept;
        return semMatch && deptMatch;
      default:
        return false;
    }
  }

  Future<void> _showNativeNotification({
    required int id,
    required String title,
    required String body,
    required String payload,
    String? tag,
  }) async {
    await _ensureLocalNotificationsReady();
    try {
      final androidDetails = AndroidNotificationDetails(
        'unicampus_alerts',
        'UniCampus Alerts',
        channelDescription:
            'Targeted, group, and campus-wide UniCampus push notifications',
        importance: Importance.high,
        priority: Priority.high,
        tag: tag,
      );
      const darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      final details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
        macOS: darwinDetails,
      );
      await _notifications.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (_) {}
  }

  /// Registers an Android/iOS FCM token in `public.push_subscriptions` using
  /// the atomic `claim_fcm_token` RPC so stale cross-account rows are deactivated.
  Future<void> registerDeviceToken({
    required String fcmToken,
    required String platform,
    String? deviceLabel,
  }) async {
    final supabase = SupabaseService.instance;
    final client = supabase.client;
    final uid = supabase.currentUser?.id;
    if (!supabase.isLiveMode ||
        client == null ||
        uid == null ||
        fcmToken.isEmpty) {
      return;
    }

    final resolvedPlatform = platform == 'ios' ? 'ios' : 'android';
    final resolvedLabel = deviceLabel ?? 'UniCampus Mobile';

    try {
      await client.rpc(
        'claim_fcm_token',
        params: {
          'p_fcm_token': fcmToken,
          'p_platform': resolvedPlatform,
          'p_device_label': resolvedLabel,
        },
      );
      _fcmActive = true;
      return;
    } catch (_) {
      // Fallback if claim_fcm_token migration hasn't been applied yet
    }

    await client.from('push_subscriptions').upsert(
      {
        'user_id': uid,
        'platform': resolvedPlatform,
        'fcm_token': fcmToken,
        'device_label': resolvedLabel,
        'is_active': true,
        'updated_at': DateTime.now().toIso8601String(),
      },
      onConflict: 'user_id,fcm_token',
    );
    _fcmActive = true;
  }

  /// Sends a push notification to a single user, explicit user list, group
  /// (`role` / `department` / `semester`), or all users (`all`).
  Future<bool> sendPushNotification({
    required String title,
    required String body,
    required PushTargetType targetType,
    String category = 'general',
    String? actionUrl,
    String? targetRole,
    String? targetDepartmentId,
    String? targetSemesterId,
    String? targetUserId,
    List<String>? targetUserIds,
  }) async {
    final supabase = SupabaseService.instance;
    final client = supabase.client;
    final uid = supabase.currentUser?.id;
    if (!supabase.isLiveMode || client == null || uid == null) {
      await _showNativeNotification(
        id: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
        title: title,
        body: body,
        payload: jsonEncode({
          'category': category,
          'action_url': ?actionUrl,
          'title': title,
        }),
      );
      return true;
    }

    final safeDeptId = SupabaseService.isValidUuid(targetDepartmentId)
        ? targetDepartmentId!.trim()
        : null;
    final safeSemId = SupabaseService.isValidUuid(targetSemesterId)
        ? targetSemesterId!.trim()
        : null;
    final rawTargetUserId = targetType == PushTargetType.user
        ? (targetUserId ?? uid)
        : targetUserId;
    final safeTargetUserId = SupabaseService.isValidUuid(rawTargetUserId)
        ? rawTargetUserId!.trim()
        : null;
    final safeTargetUserIds = (targetUserIds ?? const <String>[])
        .where((id) => SupabaseService.isValidUuid(id))
        .map((id) => id.trim())
        .toList();

    final payload = <String, dynamic>{
      'title': title,
      'body': body,
      'category': category,
      'action_url': actionUrl,
      'target_type': targetType.value,
      'target_role': targetRole,
      'target_department_id': safeDeptId,
      'target_semester_id': safeSemId,
      'target_user_id': safeTargetUserId,
      'target_user_ids': safeTargetUserIds,
    };

    try {
      final res = await client.functions.invoke('send-push', body: payload);
      if (res.status >= 200 && res.status < 300) {
        return true;
      }
    } catch (_) {
      // Fall back to direct table insert so Realtime delivers immediately
    }

    try {
      await client.from('push_notifications').insert({
        ...payload,
        'sender_id': uid,
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
