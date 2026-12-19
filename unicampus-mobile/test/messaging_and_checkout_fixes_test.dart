import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unicampus_mobile/src/core/models/mock_data.dart';
import 'package:unicampus_mobile/src/core/models/presence_status.dart';
import 'package:unicampus_mobile/src/core/models/user_role.dart';
import 'package:unicampus_mobile/src/core/services/push_notification_service.dart';
import 'package:unicampus_mobile/src/core/services/supabase_service.dart';
import 'package:unicampus_mobile/src/core/theme.dart';
import 'package:unicampus_mobile/src/core/utils/emoji_text.dart';
import 'package:unicampus_mobile/src/features/messages/screens/chat_thread_screen.dart';
import 'package:unicampus_mobile/src/features/messages/services/call_push_service.dart';
import 'package:unicampus_mobile/src/features/messages/services/call_signaling_service.dart';
import 'package:unicampus_mobile/src/features/messages/utils/call_log_format.dart';
import 'package:unicampus_mobile/src/features/student/screens/materials_screen.dart';
import 'package:unicampus_mobile/src/features/student/screens/moneybag_checkout_screen.dart';
import 'package:unicampus_mobile/src/features/student/utils/notice_action_resolver.dart';
import 'package:unicampus_mobile/src/features/teacher/screens/teacher_materials_screen.dart';
import 'package:unicampus_mobile/src/widgets/common/uc_profile_registration_sections.dart';

void main() {
  group('PushNotificationService foreground suppression', () {
    final service = PushNotificationService.instance;

    tearDown(() {
      service.clearActiveChat();
      service.setViewingInbox(false);
      service.setLifecycleStateForTest(AppLifecycleState.resumed);
    });

    test('suppresses message banner only when viewing inbox or active thread while resumed', () {
      service.setLifecycleStateForTest(AppLifecycleState.resumed);
      service.setViewingInbox(true);
      expect(
        service.shouldShowNativeBanner(
          category: 'message',
          senderId: 'peer-1',
          threadId: 'thread-1',
        ),
        isFalse,
      );

      service.setViewingInbox(false);
      service.setActiveChat(threadId: 'thread-1', peerId: 'peer-1');
      expect(
        service.shouldShowNativeBanner(
          category: 'message',
          senderId: 'peer-1',
          threadId: 'thread-1',
        ),
        isFalse,
      );

      // On any other in-app screen (Dashboard, Routine, Payments, etc.)
      service.clearActiveChat();
      expect(
        service.shouldShowNativeBanner(
          category: 'message',
          senderId: 'peer-1',
          threadId: 'thread-1',
        ),
        isTrue,
      );
      expect(
        service.shouldShowNativeBanner(category: 'notice'),
        isTrue,
      );
    });

    test('shows message banner when app is paused or inactive', () {
      service.setLifecycleStateForTest(AppLifecycleState.paused);
      expect(
        service.shouldShowNativeBanner(
          category: 'message',
          senderId: 'peer-1',
          threadId: 'thread-1',
        ),
        isTrue,
      );
      service.setLifecycleStateForTest(AppLifecycleState.hidden);
      expect(
        service.shouldShowNativeBanner(category: 'message'),
        isTrue,
      );
    });

    test('suppresses badge only for the actively open thread when resumed', () {
      service.setLifecycleStateForTest(AppLifecycleState.resumed);
      service.setActiveChat(threadId: 'thread-1', peerId: 'peer-1');

      expect(
        service.shouldIncrementBadge(
          category: 'message',
          senderId: 'peer-1',
          threadId: 'thread-1',
        ),
        isFalse,
      );
      expect(
        service.shouldIncrementBadge(
          category: 'message',
          senderId: 'peer-2',
          threadId: 'thread-2',
        ),
        isTrue,
      );
      service.setLifecycleStateForTest(AppLifecycleState.paused);
      expect(
        service.shouldIncrementBadge(
          category: 'message',
          senderId: 'peer-1',
          threadId: 'thread-1',
        ),
        isTrue,
      );
    });
  });

  group('MoneybagCheckoutResult parsing', () {
    test('parses unicampus:// and intent:// return URLs with reason', () {
      final ok = MoneybagCheckoutResult.parseReturnUrl(
        'unicampus://payments?status=VALID&tran_id=TXN-123&amount=5000&invoice_no=INV-1',
      );
      expect(ok, isNotNull);
      expect(ok!.isSuccess, isTrue);
      expect(ok.transactionId, 'TXN-123');
      expect(ok.amount, '5000');
      expect(ok.invoiceNo, 'INV-1');

      final failedIntent = MoneybagCheckoutResult.parseReturnUrl(
        'intent://payments?status=FAILED&reason=verification_failed#Intent;scheme=unicampus;package=com.unicampus.apps;end',
        fallbackInvoiceNo: 'INV-FALLBACK',
      );
      expect(failedIntent, isNotNull);
      expect(failedIntent!.isSuccess, isFalse);
      expect(failedIntent.isCancelled, isFalse);
      expect(failedIntent.reason, 'verification_failed');
      expect(failedIntent.invoiceNo, 'INV-FALLBACK');
    });

    test('parses web /payments?status=... fallback URL and ignores unrelated URLs', () {
      final cancelled = MoneybagCheckoutResult.parseReturnUrl(
        'https://unicampus.edu/payments?status=CANCELLED&invoice_no=INV-9',
      );
      expect(cancelled, isNotNull);
      expect(cancelled!.isCancelled, isTrue);
      expect(cancelled.invoiceNo, 'INV-9');

      expect(
        MoneybagCheckoutResult.parseReturnUrl('https://sandbox.moneybag.com.bd/checkout/abc'),
        isNull,
      );
    });

    test('parses UniCampusCheckout JS channel JSON payload', () {
      final parsed = MoneybagCheckoutResult.parseJsPayload(
        '{"status":"VALID","tran_id":"MB-999","amount":"1200.50","invoice_no":"INV-7"}',
      );
      expect(parsed, isNotNull);
      expect(parsed!.isSuccess, isTrue);
      expect(parsed.transactionId, 'MB-999');
      expect(parsed.amount, '1200.50');
      expect(parsed.invoiceNo, 'INV-7');

      final invalid = MoneybagCheckoutResult.parseJsPayload('not-json');
      expect(invalid, isNull);
    });
  });

  group('Emoji safe text rendering', () {
    test('splits heart emoji into color-emoji fallback span while keeping base font on text', () {
      const base = TextStyle(fontSize: 14, fontFamily: 'Inter');
      final span = buildEmojiSafeTextSpan('Good night ❤️ ok', base);
      expect(span.children, isNotNull);
      expect(span.children!.length, 3);
      final emojiPart = span.children![1] as TextSpan;
      expect(emojiPart.text, '❤️');
      expect(emojiPart.style?.fontFamily, '');
      expect(emojiPart.style?.fontFamilyFallback, kEmojiFontFallback);
      final textPart = span.children![0] as TextSpan;
      expect(textPart.text, 'Good night ');
      expect(textPart.style?.fontFamily, 'Inter');
    });
  });

  group('Contextual notice action resolver', () {
    NoticeItem makeNotice({
      required String category,
      required String title,
      required String content,
    }) {
      return NoticeItem(
        id: 'n-1',
        title: title,
        category: category,
        author: 'University Admin',
        authorRole: 'Admin',
        date: 'Today',
        content: content,
      );
    }

    test('maps finance notices by role', () {
      final notice = makeNotice(
        category: 'Finance',
        title: 'Tuition & Semester Dues Notice',
        content: 'Please clear your pending semester tuition balances.',
      );
      expect(
        resolveNoticeAction(notice, UserRole.student)?.label,
        'View Invoices & Pay Dues',
      );
      expect(
        resolveNoticeAction(notice, UserRole.teacher)?.label,
        'View Faculty Payroll',
      );
      expect(
        resolveNoticeAction(notice, UserRole.admin)?.label,
        'Open Finance Ledger',
      );
    });

    test('maps exam/admit notices and keeps general notices clean', () {
      final exam = makeNotice(
        category: 'Academic',
        title: 'Final Exam Admit Card Notice',
        content: 'Download your admit card before the examination.',
      );
      expect(
        resolveNoticeAction(exam, UserRole.student)?.label,
        'Open Exam Admit Card',
      );

      final general = makeNotice(
        category: 'General',
        title: 'Campus Holiday Notice',
        content: 'Campus will remain closed on Friday.',
      );
      expect(resolveNoticeAction(general, UserRole.student), isNull);
    });
  });

  group('ChatThreadScreen UX fixes', () {
    testWidgets('uses reversed ListView, unfocused border, and mic/send toggle', (
      tester,
    ) async {
      const conv = Conversation(
        id: 'peer-1',
        peerId: 'peer-1',
        threadId: 'thread-1',
        peerName: 'Test Faculty',
        peerRole: 'Faculty • CSE',
        avatar: '',
        lastMessage: 'Hello',
        timestamp: '10:00 AM',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ChatThreadScreen(conversation: conv),
        ),
      );
      await tester.pumpAndSettle();

      // Reversed ListView anchors latest messages at bottom immediately.
      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(listView.reverse, isTrue);
      expect(
        listView.keyboardDismissBehavior,
        ScrollViewKeyboardDismissBehavior.onDrag,
      );

      // Composer shows mic button when empty.
      expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsNothing);

      // Single-ring InputDecoration removes default theme borders.
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.decoration?.filled, isFalse);
      expect(textField.decoration?.focusedBorder, InputBorder.none);
      expect(textField.decoration?.enabledBorder, InputBorder.none);

      // Typing toggles mic -> send button.
      await tester.enterText(find.byType(TextField), 'Assalamu Alaikum');
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(find.byIcon(Icons.mic_none_rounded), findsNothing);
    });
  });

  group('SupabaseService.extractStoragePathFromUrl', () {
    test('extracts decoded object path from public, signed, and auth URLs', () {
      expect(
        SupabaseService.extractStoragePathFromUrl(
          'https://xyz.supabase.co/storage/v1/object/public/chat-attachments/uid-1/uid-1_uid-2/17976_voice.m4a',
          SupabaseService.bucketChatAttachments,
        ),
        'uid-1/uid-1_uid-2/17976_voice.m4a',
      );
      expect(
        SupabaseService.extractStoragePathFromUrl(
          'https://xyz.supabase.co/storage/v1/object/sign/chat-attachments/uid-1/my%20file.pdf?token=abc',
          SupabaseService.bucketChatAttachments,
        ),
        'uid-1/my file.pdf',
      );
      expect(
        SupabaseService.extractStoragePathFromUrl(
          'https://xyz.supabase.co/storage/v1/object/authenticated/chat-attachments/uid-1/photo.jpg#top',
          SupabaseService.bucketChatAttachments,
        ),
        'uid-1/photo.jpg',
      );
    });

    test('returns null for mismatched bucket, empty, or external URLs', () {
      expect(
        SupabaseService.extractStoragePathFromUrl(
          'https://xyz.supabase.co/storage/v1/object/public/avatars/uid-1/pic.png',
          SupabaseService.bucketChatAttachments,
        ),
        isNull,
      );
      expect(
        SupabaseService.extractStoragePathFromUrl(
          'https://example.com/file.pdf',
          SupabaseService.bucketChatAttachments,
        ),
        isNull,
      );
      expect(
        SupabaseService.extractStoragePathFromUrl(
          null,
          SupabaseService.bucketChatAttachments,
        ),
        isNull,
      );
    });
  });

  group('SupabaseService read cache & singleflight coalescing', () {
    final supabase = SupabaseService.instance;

    tearDown(() {
      supabase.invalidateReadCache();
    });

    test('serves cached value within TTL, coalesces concurrent calls, and invalidates by prefix', () async {
      var calls = 0;
      Future<String> fetcher() async {
        calls += 1;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return 'value-$calls';
      }

      // Concurrent calls coalesce into a single fetch.
      final results = await Future.wait([
        supabase.cachedRead('departments:test', const Duration(minutes: 1), fetcher),
        supabase.cachedRead('departments:test', const Duration(minutes: 1), fetcher),
      ]);
      expect(results, ['value-1', 'value-1']);
      expect(calls, 1);

      // Subsequent call within TTL returns cached value.
      final cached = await supabase.cachedRead(
        'departments:test',
        const Duration(minutes: 1),
        fetcher,
      );
      expect(cached, 'value-1');
      expect(calls, 1);

      // Prefix invalidation clears only matching entries.
      await supabase.cachedRead('subjects:test', const Duration(minutes: 1), () async => 'sub-1');
      supabase.invalidateReadCache('departments:');
      final refreshed = await supabase.cachedRead(
        'departments:test',
        const Duration(minutes: 1),
        fetcher,
      );
      expect(refreshed, 'value-2');
      expect(calls, 2);
      expect(supabase.readCacheEntryCount, 2);
    });
  });

  group('PresenceStatus & Do Not Disturb enforcement', () {
    final push = PushNotificationService.instance;

    tearDown(() {
      push.setDoNotDisturb(false);
      push.setLifecycleStateForTest(AppLifecycleState.resumed);
    });

    test('normalizes canonical and legacy availability strings with role scoping', () {
      expect(PresenceStatus.fromRaw('Active'), PresenceStatus.active);
      expect(PresenceStatus.fromRaw('online'), PresenceStatus.active);
      expect(PresenceStatus.fromRaw('In Office'), PresenceStatus.inOffice);
      expect(
        PresenceStatus.fromRaw('In Office', role: UserRole.student),
        PresenceStatus.active,
      );
      expect(PresenceStatus.fromRaw('In Classroom'), PresenceStatus.inClassroom);
      expect(PresenceStatus.fromRaw('In Class'), PresenceStatus.inClassroom);
      expect(
        PresenceStatus.fromRaw('In Classroom', role: UserRole.admin),
        PresenceStatus.inOffice,
      );
      expect(PresenceStatus.fromRaw('Away'), PresenceStatus.away);
      expect(PresenceStatus.fromRaw('Do Not Disturb'), PresenceStatus.doNotDisturb);
      expect(PresenceStatus.fromRaw('dnd'), PresenceStatus.doNotDisturb);
      expect(PresenceStatus.fromRaw('Offline'), PresenceStatus.offline);
      expect(PresenceStatus.fromRaw(null), PresenceStatus.active);

      expect(
        PresenceStatus.optionsForRole(UserRole.student),
        isNot(contains(PresenceStatus.inOffice)),
      );
      expect(
        PresenceStatus.optionsForRole(UserRole.student),
        contains(PresenceStatus.inClassroom),
      );
      expect(
        PresenceStatus.optionsForRole(UserRole.teacher),
        containsAll([PresenceStatus.inOffice, PresenceStatus.inClassroom]),
      );
      expect(
        PresenceStatus.optionsForRole(UserRole.admin),
        isNot(contains(PresenceStatus.inClassroom)),
      );
    });

    test('Do Not Disturb suppresses all native notification banners even in background', () {
      push.setLifecycleStateForTest(AppLifecycleState.paused);
      expect(push.shouldShowNativeBanner(category: 'notice'), isTrue);
      expect(push.shouldShowNativeBanner(category: 'message'), isTrue);

      push.setDoNotDisturb(true);
      expect(push.isDoNotDisturb, isTrue);
      expect(push.shouldShowNativeBanner(category: 'notice'), isFalse);
      expect(push.shouldShowNativeBanner(category: 'message'), isFalse);
    });
  });

  group('Call log format & cross-account call push filtering', () {
    test('encodes, parses, and formats call log entries accurately', () {
      final answered = encodeCallLog(
        status: 'answered',
        durationSec: 83,
        screenShare: false,
      );
      final parsed = tryParseCallLog(answered);
      expect(parsed, isNotNull);
      expect(parsed!.isAnswered, isTrue);
      expect(parsed.durationSec, 83);
      expect(formatCallDuration(83), '1m 23s');
      expect(formatCallLogPreview(parsed, isMe: true), 'Voice call · 1m 23s');

      final missed = tryParseCallLog(encodeCallLog(status: 'missed'))!;
      expect(formatCallLogPreview(missed, isMe: false), 'Missed voice call');
      expect(formatCallLogPreview(missed, isMe: true), 'No answer');

      final cancelled = tryParseCallLog(encodeCallLog(status: 'cancelled'))!;
      expect(formatCallLogPreview(cancelled, isMe: true), 'Cancelled voice call');
      expect(formatCallLogPreview(cancelled, isMe: false), 'Missed voice call');

      expect(tryParseCallLog('Normal message'), isNull);
    });

    test('drops call pushes targeted at a different user account', () {
      expect(
        CallPushService.isCallPushForActiveUser(
          data: const {'recipientId': 'user-tanvir'},
          activeUserId: 'user-other',
        ),
        isFalse,
      );
      expect(
        CallPushService.isCallPushForActiveUser(
          data: const {'recipientId': 'user-tanvir'},
          activeUserId: null,
        ),
        isFalse,
      );
      expect(
        CallPushService.isCallPushForActiveUser(
          data: const {'recipientId': 'user-tanvir'},
          activeUserId: 'user-tanvir',
        ),
        isTrue,
      );
    });
  });

  group('Multi-device call signaling sync', () {
    final signaling = CallSignalingService.instance;

    tearDown(() {
      signaling.resetForTest();
    });

    test('call_handled from another device dismisses ringingIn silently', () async {
      signaling.seedStateForTest(
        currentUserId: 'student-1',
        phase: CallPhase.ringingIn,
        callId: 'call-100',
        threadId: 'thread-1',
        peerId: 'teacher-1',
        isIncoming: true,
      );

      await signaling.handleSignalForTest({
        'call_id': 'call-100',
        'thread_id': 'thread-1',
        'sender_id': 'student-1',
        'recipient_id': 'student-1',
        'signal_type': 'call_handled',
        'payload': {'action': 'accepted', 'deviceId': 'other-device-id'},
      });

      expect(signaling.phase, CallPhase.idle);
      expect(signaling.callId, isNull);
    });

    test('ignores self-echo call_handled and call_handled while connecting/connected', () async {
      signaling.seedStateForTest(
        currentUserId: 'student-1',
        phase: CallPhase.ringingIn,
        callId: 'call-101',
        threadId: 'thread-1',
        peerId: 'teacher-1',
        isIncoming: true,
      );

      await signaling.handleSignalForTest({
        'call_id': 'call-101',
        'sender_id': 'student-1',
        'recipient_id': 'student-1',
        'signal_type': 'call_handled',
        'payload': {'action': 'accepted', 'deviceId': signaling.deviceIdForTest},
      });
      expect(signaling.phase, CallPhase.ringingIn);

      signaling.seedStateForTest(
        currentUserId: 'student-1',
        phase: CallPhase.connecting,
        callId: 'call-101',
        threadId: 'thread-1',
        peerId: 'teacher-1',
        isIncoming: true,
      );
      await signaling.handleSignalForTest({
        'call_id': 'call-101',
        'sender_id': 'student-1',
        'recipient_id': 'student-1',
        'signal_type': 'call_handled',
        'payload': {'action': 'accepted', 'deviceId': 'other-device-id'},
      });
      expect(signaling.phase, CallPhase.connecting);

      signaling.seedStateForTest(
        currentUserId: 'student-1',
        phase: CallPhase.connected,
        callId: 'call-101',
        threadId: 'thread-1',
        peerId: 'teacher-1',
        isIncoming: true,
      );
      await signaling.handleSignalForTest({
        'call_id': 'call-101',
        'sender_id': 'student-1',
        'recipient_id': 'student-1',
        'signal_type': 'call_handled',
        'payload': {'action': 'rejected', 'deviceId': 'other-device-id'},
      });
      expect(signaling.phase, CallPhase.connected);
    });

    test('offer arriving while ringingIn dismisses secondary device (legacy fallback)', () async {
      signaling.seedStateForTest(
        currentUserId: 'student-1',
        phase: CallPhase.ringingIn,
        callId: 'call-102',
        threadId: 'thread-1',
        peerId: 'teacher-1',
        isIncoming: true,
      );

      await signaling.handleSignalForTest({
        'call_id': 'call-102',
        'sender_id': 'teacher-1',
        'recipient_id': 'student-1',
        'signal_type': 'offer',
        'payload': {'sdp': 'v=0...', 'type': 'offer', 'deviceId': 'teacher-dev'},
      });

      expect(signaling.phase, CallPhase.idle);
      expect(signaling.callId, isNull);
    });

    test('late invite for an already-handled callId is ignored', () async {
      signaling.seedStateForTest(
        currentUserId: 'student-1',
        phase: CallPhase.idle,
      );
      signaling.dismissIncomingCall('call-103');

      await signaling.handleSignalForTest({
        'call_id': 'call-103',
        'thread_id': 'thread-1',
        'sender_id': 'teacher-1',
        'sender_name': 'Prof. Rahman',
        'recipient_id': 'student-1',
        'signal_type': 'invite',
        'payload': {'deviceId': 'teacher-dev'},
      });
      expect(signaling.phase, CallPhase.idle);

      await signaling.handleForegroundPushInvite(
        const IncomingCallInvite(
          callId: 'call-103',
          threadId: 'thread-1',
          callerId: 'teacher-1',
          callerName: 'Prof. Rahman',
        ),
      );
      expect(signaling.phase, CallPhase.idle);
    });

    test('caller in connecting/connected ignores late reject from another device', () async {
      signaling.seedStateForTest(
        currentUserId: 'teacher-1',
        phase: CallPhase.connecting,
        callId: 'call-104',
        threadId: 'thread-1',
        peerId: 'student-1',
        remoteDeviceId: 'student-phone',
        isIncoming: false,
      );

      await signaling.handleSignalForTest({
        'call_id': 'call-104',
        'sender_id': 'student-1',
        'recipient_id': 'teacher-1',
        'signal_type': 'reject',
        'payload': {'reason': 'declined', 'deviceId': 'student-emulator'},
      });
      expect(signaling.phase, CallPhase.connecting);

      signaling.seedStateForTest(
        currentUserId: 'teacher-1',
        phase: CallPhase.connected,
        callId: 'call-104',
        threadId: 'thread-1',
        peerId: 'student-1',
        remoteDeviceId: 'student-phone',
        isIncoming: false,
      );

      await signaling.handleSignalForTest({
        'call_id': 'call-104',
        'sender_id': 'student-1',
        'recipient_id': 'teacher-1',
        'signal_type': 'reject',
        'payload': {'reason': 'declined', 'deviceId': 'student-emulator'},
      });
      expect(signaling.phase, CallPhase.connected);
    });

    test('caller ignores hangup from unbound device but honors bound and legacy hangup', () async {
      signaling.seedStateForTest(
        currentUserId: 'teacher-1',
        phase: CallPhase.connected,
        callId: 'call-105',
        threadId: 'thread-1',
        peerId: 'student-1',
        remoteDeviceId: 'student-phone',
        isIncoming: false,
      );

      await signaling.handleSignalForTest({
        'call_id': 'call-105',
        'sender_id': 'student-1',
        'recipient_id': 'teacher-1',
        'signal_type': 'hangup',
        'payload': {'deviceId': 'student-emulator'},
      });
      expect(signaling.phase, CallPhase.connected);

      await signaling.handleSignalForTest({
        'call_id': 'call-105',
        'sender_id': 'student-1',
        'recipient_id': 'teacher-1',
        'signal_type': 'hangup',
        'payload': {'deviceId': 'student-phone'},
      });
      expect(signaling.phase, CallPhase.idle);

      // Legacy hangup with empty deviceId still terminates the call.
      signaling.seedStateForTest(
        currentUserId: 'teacher-1',
        phase: CallPhase.connected,
        callId: 'call-106',
        threadId: 'thread-1',
        peerId: 'student-1',
        remoteDeviceId: 'student-phone',
        isIncoming: false,
      );
      await signaling.handleSignalForTest({
        'call_id': 'call-106',
        'sender_id': 'student-1',
        'recipient_id': 'teacher-1',
        'signal_type': 'hangup',
        'payload': const <String, dynamic>{},
      });
      expect(signaling.phase, CallPhase.idle);
    });

    test('shouldDismissOnCallCancel protects connecting/connected calls', () {
      expect(
        CallPushService.shouldDismissOnCallCancel(
          incomingCallId: 'call-200',
          activeCallId: 'call-200',
          activePhase: CallPhase.connecting,
        ),
        isFalse,
      );
      expect(
        CallPushService.shouldDismissOnCallCancel(
          incomingCallId: 'call-200',
          activeCallId: 'call-200',
          activePhase: CallPhase.connected,
        ),
        isFalse,
      );
      expect(
        CallPushService.shouldDismissOnCallCancel(
          incomingCallId: 'call-200',
          activeCallId: 'call-200',
          activePhase: CallPhase.ringingIn,
        ),
        isTrue,
      );
      expect(
        CallPushService.shouldDismissOnCallCancel(
          incomingCallId: 'call-200',
          activeCallId: null,
          activePhase: CallPhase.idle,
        ),
        isTrue,
      );
    });
  });

  group('Registration dossier profile fields & sections', () {
    test('UserProfile.fromSupabase parses all 11 registration fields', () {
      final profile = UserProfile.fromSupabase({
        'id': 'u-1',
        'full_name': 'Nusrat Jahan',
        'email': 'nusrat@unicampus.edu',
        'role': 'student',
        'date_of_birth': '2004-05-14',
        'gender': 'Female',
        'nationality': 'Bangladeshi',
        'id_document_type': 'NID',
        'nid_or_birth_cert': '1234567890',
        'father_name': 'Md. Karim',
        'father_phone': '01711000001',
        'mother_name': 'Fatema Begum',
        'mother_phone': '01711000002',
        'permanent_address': 'House 12, Road 4, Dhanmondi, Dhaka',
        'board_exams': [
          {
            'exam': 'SSC',
            'board': 'Dhaka',
            'group': 'Science',
            'passing_year': '2020',
            'roll_number': '112233',
            'registration_number': '1900112233',
            'gpa': '5.00',
            'institution': 'Viqarunnisa Noon School',
          },
        ],
      });

      expect(profile.dateOfBirth, '2004-05-14');
      expect(profile.gender, 'Female');
      expect(profile.nationality, 'Bangladeshi');
      expect(profile.idDocumentType, 'NID');
      expect(profile.nidOrBirthCert, '1234567890');
      expect(profile.fatherName, 'Md. Karim');
      expect(profile.fatherPhone, '01711000001');
      expect(profile.motherName, 'Fatema Begum');
      expect(profile.motherPhone, '01711000002');
      expect(profile.permanentAddress, 'House 12, Road 4, Dhanmondi, Dhaka');
      expect(profile.boardExams.length, 1);
      expect(profile.boardExams.first['exam'], 'SSC');
      expect(profile.boardExams.first['gpa'], '5.00');
    });

    testWidgets('renders populated registration sections cleanly at 360px', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const user = UserProfile(
        id: 'u-1',
        name: 'Nusrat Jahan',
        email: 'nusrat@unicampus.edu',
        role: UserRole.student,
        department: 'CSE',
        campusId: 'CSE-2026-001',
        avatarUrl: '',
        dateOfBirth: '2004-05-14',
        gender: 'Female',
        bloodGroup: 'O+',
        religion: 'Islam',
        nationality: 'Bangladeshi',
        idDocumentType: 'NID',
        nidOrBirthCert: '1234567890',
        fatherName: 'Md. Karim',
        fatherPhone: '01711000001',
        motherName: 'Fatema Begum',
        motherPhone: '01711000002',
        presentAddress: 'Flat 3B, Mirpur 10, Dhaka',
        permanentAddress: 'House 12, Road 4, Dhanmondi, Dhaka',
        emergencyPhone: '01811000009',
        verificationDocuments: {
          'father_nid_no': '9988776655',
          'mother_nid_no': '5566778899',
          'previous_school': 'Ideal School & College',
          'previous_class': 'Class 12',
          'local_guardian': {
            'name': 'Tariq Hasan',
            'relation': 'Uncle',
            'phone': '01911000003',
          },
        },
        boardExams: [
          {
            'exam': 'HSC',
            'board': 'Dhaka',
            'group': 'Science',
            'passing_year': '2022',
            'roll_number': '445566',
            'registration_number': '2100445566',
            'gpa': '5.00',
            'institution': 'Notre Dame College',
          },
        ],
        undergradDossier: {
          'degree': 'B.Sc. in CSE',
          'university': 'BUET',
          'department': 'Computer Science',
          'passing_year': '2025',
          'cgpa': '3.88',
        },
        admissionPayment: {
          'method': 'bKash',
          'amount': 'BDT 5,000',
          'trx_id': 'TRX9A8B7C',
          'paid_date': '2026-01-10',
          'slip_filename': 'receipt.pdf',
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: const Column(
                children: [
                  UcPersonalIdentitySection(user: user),
                  UcParentsGuardianSection(user: user),
                  UcPriorAcademicCredentialsSection(user: user),
                  UcAdmissionPaymentSection(user: user),
                  UcTeacherAddressEmergencySection(user: user),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Personal & Identity'), findsOneWidget);
      expect(find.text('2004-05-14'), findsOneWidget);
      expect(find.text('NID Number'), findsOneWidget);
      expect(find.text('1234567890'), findsOneWidget);
      expect(find.text('Parents & Guardian'), findsOneWidget);
      expect(find.text('Md. Karim'), findsOneWidget);
      expect(find.text('9988776655'), findsOneWidget);
      expect(find.text('Tariq Hasan (Uncle)'), findsOneWidget);
      expect(find.text('Prior Academic Credentials'), findsOneWidget);
      expect(find.text('HSC · 2022'), findsOneWidget);
      expect(find.text('GPA 5.00'), findsOneWidget);
      expect(find.text('B.Sc. in CSE · 2025'), findsOneWidget);
      expect(find.text('CGPA 3.88'), findsOneWidget);
      expect(find.text('Admission Payment'), findsOneWidget);
      expect(find.text('TRX9A8B7C'), findsOneWidget);
      expect(find.text('Emergency & Address'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty user collapses all registration sections to zero height', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Column(
              children: [
                UcPersonalIdentitySection(user: UserProfile.studentDefault),
                UcParentsGuardianSection(user: UserProfile.studentDefault),
                UcPriorAcademicCredentialsSection(
                  user: UserProfile.studentDefault,
                ),
                UcAdmissionPaymentSection(user: UserProfile.studentDefault),
                UcTeacherAddressEmergencySection(
                  user: UserProfile.teacherDefault,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Personal & Identity'), findsNothing);
      expect(find.text('Parents & Guardian'), findsNothing);
      expect(find.text('Prior Academic Credentials'), findsNothing);
      expect(find.text('Admission Payment'), findsNothing);
      expect(find.text('Emergency & Address'), findsNothing);
    });
  });

  group('Course materials UX & format mapping fixes', () {
    test('TeacherMaterialsScreen.mapFileFormat recognizes office and text files accurately', () {
      expect(TeacherMaterialsScreen.mapFileFormat('lecture.pdf'), 'PDF');
      expect(TeacherMaterialsScreen.mapFileFormat('slides.pptx'), 'PPTX');
      expect(TeacherMaterialsScreen.mapFileFormat('notes.docx'), 'DOCX');
      expect(TeacherMaterialsScreen.mapFileFormat('readme.txt'), 'TXT');
      expect(TeacherMaterialsScreen.mapFileFormat('lab.zip'), 'ZIP');
      expect(TeacherMaterialsScreen.mapFileFormat('schema.sql'), 'SQL');
    });

    test('buildMaterialInsertPayload uppercases course_code cleanly', () {
      const teacher = UserProfile(
        id: 't-1',
        name: 'Dr. Rahman',
        email: 'rahman@unicampus.edu',
        role: UserRole.teacher,
        department: 'CSE',
        campusId: 'FAC-101',
        avatarUrl: '',
      );
      final payload = TeacherMaterialsScreen.buildMaterialInsertPayload(
        title: 'Lecture 1',
        courseCode: ' cse-1101 ',
        courseTitleByCode: const {'CSE-1101': 'Intro to Programming'},
        moduleTag: 'Week 1',
        type: 'Slides',
        format: 'PPTX',
        fileSize: '2.4 MB',
        fileUrl: null,
        user: teacher,
        uid: 't-1',
      );
      expect(payload['course_code'], 'CSE-1101');
      expect(payload['course_title'], 'Intro to Programming');
      expect(payload['format'], 'PPTX');
    });

    testWidgets('MaterialsScreen separates category tabs and hides duplicate reset CTA on empty state', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const MaterialsScreen(
            initialCourseCode: 'CSE-1101',
            initialTypeFilter: 'Slides',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All Courses'), findsOneWidget);
      expect(find.text('CSE-1101'), findsOneWidget);
      expect(find.text('All Types'), findsOneWidget);
      expect(find.text('Slides'), findsOneWidget);
      expect(find.text('Syllabus'), findsOneWidget);
      expect(find.text('Lab Manual'), findsOneWidget);
      expect(find.text('PDF'), findsNothing);
      expect(find.text('Clear filters'), findsNothing);
      expect(find.text('Show All Materials'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
