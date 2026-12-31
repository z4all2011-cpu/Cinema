import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cinema_party_app/models/break_game_models.dart';
import 'package:cinema_party_app/services/break_game_controller.dart';
import 'package:cinema_party_app/services/break_notebook_storage.dart';
import 'package:cinema_party_app/services/watch_party_sync_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('WatchPartySyncService security hardening', () {
    test('locks hostSenderId once established and rejects forged hello(isHost: true) spoofing', () {
      final svc = WatchPartySyncService();
      svc.isHost = false;
      final now = DateTime.utc(2026, 12, 31, 12, 0, 0);
      final nowMs = now.millisecondsSinceEpoch;

      // المضيف الحقيقي يرسل hello أولاً -> يثبت hostSenderId
      expect(
        svc.processIncomingPayload({
          'type': 'hello',
          'isHost': true,
          'senderId': 'real_host_1',
          'msgId': 'm1',
          'sentAtMs': nowMs,
        }, nowUtc: now),
        isTrue,
      );
      expect(svc.hostSenderId, 'real_host_1');

      // مهاجم يحاول انتحال صفة المضيف برسالة hello مزورة -> لا يتغير hostSenderId
      expect(
        svc.processIncomingPayload({
          'type': 'hello',
          'isHost': true,
          'senderId': 'attacker_99',
          'msgId': 'm2',
          'sentAtMs': nowMs,
        }, nowUtc: now),
        isTrue,
      );
      expect(svc.hostSenderId, 'real_host_1');

      // المضيف الحقيقي يفعّل قفل التحكم
      expect(
        svc.processIncomingPayload({
          'type': 'host_lock',
          'locked': true,
          'senderId': 'real_host_1',
          'msgId': 'm3',
          'sentAtMs': nowMs,
        }, nowUtc: now),
        isTrue,
      );
      expect(svc.hostLocked.value, isTrue);

      // المهاجم يحاول فك القفل أو تمرير أمر تحكم -> يُرفض
      svc.processIncomingPayload({
        'type': 'host_lock',
        'locked': false,
        'senderId': 'attacker_99',
        'msgId': 'm4',
        'sentAtMs': nowMs,
      }, nowUtc: now);
      expect(svc.hostLocked.value, isTrue);
      expect(svc.isSenderAuthorized({'senderId': 'attacker_99'}), isFalse);
      expect(svc.isSenderAuthorized({'senderId': 'real_host_1'}), isTrue);

      svc.dispose();
    });

    test('rejects replayed duplicate msgId nonces and stale timestamps outside +/-120s', () {
      final svc = WatchPartySyncService();
      final now = DateTime.utc(2026, 12, 31, 12, 0, 0);
      final nowMs = now.millisecondsSinceEpoch;

      final validMsg = {
        'type': 'chat',
        'msg': 'أهلاً',
        'senderId': 'peer_a',
        'msgId': 'nonce_unique_01',
        'sentAtMs': nowMs,
      };

      // أول مرة تُقبل
      expect(svc.processIncomingPayload(validMsg, nowUtc: now), isTrue);
      expect(svc.chatMessages.value.length, 1);

      // إعادة بث نفس msgId -> تُرفض فوراً
      expect(svc.processIncomingPayload(validMsg, nowUtc: now), isFalse);
      expect(svc.chatMessages.value.length, 1);

      // رسالة قديمة جداً (أكثر من 120 ثانية) -> تُرفض
      expect(
        svc.processIncomingPayload({
          'type': 'chat',
          'msg': 'قديمة',
          'senderId': 'peer_a',
          'msgId': 'nonce_old_02',
          'sentAtMs': nowMs - 180 * 1000,
        }, nowUtc: now),
        isFalse,
      );

      // رسالة مستقبلية خارج النافذة (+150 ثانية) -> تُرفض
      expect(
        svc.processIncomingPayload({
          'type': 'chat',
          'msg': 'مستقبلية',
          'senderId': 'peer_a',
          'msgId': 'nonce_future_03',
          'sentAtMs': nowMs + 150 * 1000,
        }, nowUtc: now),
        isFalse,
      );
      expect(svc.chatMessages.value.length, 1);

      svc.dispose();
    });
  });

  group('BreakNotebookStorage deduplication & BreakGameController polish', () {
    test('prevents saving duplicate identical entries in BreakNotebookStorage', () async {
      final storage = BreakNotebookStorage();
      final first = BreakNotebookEntry(
        id: 'id_1',
        mode: BreakGameMode.secretAnswer,
        categoryLabel: 'جاوب بالسر',
        prompt: 'نفس السؤال بالضبط',
        myAnswer: 'خيار 1',
        partnerAnswer: 'خيار 1',
        isMatch: true,
        savedAt: DateTime(2026, 12, 31, 12, 0),
      );
      final duplicateWithNewId = BreakNotebookEntry(
        id: 'id_2',
        mode: BreakGameMode.secretAnswer,
        categoryLabel: 'جاوب بالسر',
        prompt: 'نفس السؤال بالضبط',
        myAnswer: 'خيار 1',
        partnerAnswer: 'خيار 1',
        isMatch: true,
        savedAt: DateTime(2026, 12, 31, 12, 5),
      );

      final res1 = await storage.saveEntryIfUnique(first);
      expect(res1.wasDuplicate, isFalse);
      expect(res1.entries.length, 1);

      final res2 = await storage.saveEntryIfUnique(duplicateWithNewId);
      expect(res2.wasDuplicate, isTrue);
      expect(res2.entries.length, 1);
    });

    test('tracks unread activity badge and session compatibility summary', () async {
      final events = StreamController<Map<String, dynamic>>.broadcast();
      final ctrl = BreakGameController(
        eventsStreamOverride: events.stream,
        isConnectedOverride: () => true,
        isHostOverride: () => false,
      );
      await ctrl.init();

      expect(ctrl.hasUnreadGameActivity, isFalse);

      // وصول لعبة جديدة من الشريك يفعّل الشارة
      events.add({
        'type': 'game_state',
        'sessionId': 'brk_compat_1',
        'mode': BreakGameMode.secretAnswer.name,
        'category': DiscussionCategory.light.name,
        'deckOrder': ['sec_01', 'sec_02'],
        'cardIndex': 0,
      });
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.hasUnreadGameActivity, isTrue);

      ctrl.clearUnreadActivity();
      expect(ctrl.hasUnreadGameActivity, isFalse);

      // جولة 1: تطابق
      ctrl.submitSecretAnswer(optionIndex: 0);
      events.add({
        'type': 'game_answer',
        'sessionId': 'brk_compat_1',
        'cardIndex': 0,
        'answer': const BreakPlayerAnswer(optionIndex: 0, ready: true).toJson(),
      });
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.state.completedRounds, 1);
      expect(ctrl.state.matchedRounds, 1);
      expect(ctrl.state.compatibilityPercent, 100);

      // حفظ مرتين -> الثانية تُكتشف كمكررة
      final firstSave = await ctrl.saveCurrentToNotebook();
      expect(firstSave, isNotNull);
      expect(ctrl.lastSaveWasDuplicate, isFalse);
      final secondSave = await ctrl.saveCurrentToNotebook();
      expect(secondSave, isNull);
      expect(ctrl.lastSaveWasDuplicate, isTrue);

      ctrl.dispose();
      await events.close();
    });
  });
}
