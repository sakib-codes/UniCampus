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
import 'package:unicampus_mobile/src/features/student/screens/moneybag_checkout_screen.dart';
import 'package:unicampus_mobile/src/features/student/utils/notice_action_resolver.dart';

void main() {
  group('PushNotificationService foreground suppression', () {
    final service = PushNotificationService.instance;

    tearDown(() {
      service.clearActiveChat();
      service.setViewingInbox(false);
      service.setLifecycleStateForTest(AppLifecycleState.resumed);
    });

    test('suppresses message banner when app is resumed', () {
      service.setLifecycleStateForTest(AppLifecycleState.resumed);
      expect(
        service.shouldShowNativeBanner(
          category: 'message',
          senderId: 'peer-1',
          threadId: 'thread-1',
        ),
        isFalse,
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
}
