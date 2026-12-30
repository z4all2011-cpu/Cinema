import 'dart:async';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cinema_party_app/models/break_game_models.dart';
import 'package:cinema_party_app/services/break_game_controller.dart';
import 'package:cinema_party_app/services/break_notebook_storage.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('BreakNotebookStorage persistence', () {
    test('saves, reloads across instances, deletes single item, and clears all', () async {
      final storageA = BreakNotebookStorage();
      final entry1 = BreakNotebookEntry(
        id: 'e1',
        mode: BreakGameMode.discussionCards,
        categoryLabel: 'بطاقات استراحة • خفيفة',
        prompt: 'سؤال تجريبي أول',
        savedAt: DateTime(2026, 12, 30, 21, 0),
      );
      final entry2 = BreakNotebookEntry(
        id: 'e2',
        mode: BreakGameMode.secretAnswer,
        categoryLabel: 'جاوب بالسر',
        prompt: 'سؤال سري تجريبي',
        myAnswer: 'الخيار أ',
        partnerAnswer: 'الخيار أ',
        isMatch: true,
        savedAt: DateTime(2026, 12, 30, 21, 5),
      );

      await storageA.saveEntry(entry1);
      await storageA.saveEntry(entry2);

      // محاكاة إعادة تشغيل التطبيق بنسخة جديدة من التخزين
      final storageB = BreakNotebookStorage();
      final loaded = await storageB.loadEntries();
      expect(loaded.length, 2);
      expect(loaded.first.id, 'e2');
      expect(loaded.first.isMatch, isTrue);
      expect(loaded.last.id, 'e1');

      final afterDelete = await storageB.deleteEntry('e1');
      expect(afterDelete.length, 1);
      expect(afterDelete.first.id, 'e2');

      await storageB.clearAll();
      expect(await storageB.loadEntries(), isEmpty);
    });
  });

  group('BreakGameController secret reveal & sync events', () {
    test('keeps partner secret answer hidden until both players are ready', () async {
      final events = StreamController<Map<String, dynamic>>.broadcast();
      final sent = <Map<String, dynamic>>[];

      final ctrl = BreakGameController(
        eventsStreamOverride: events.stream,
        sendEventOverride: sent.add,
        isConnectedOverride: () => true,
        isHostOverride: () => true,
        random: Random(42),
      );
      await ctrl.init();

      ctrl.selectMode(BreakGameMode.secretAnswer);
      expect(sent.last['type'], 'game_state');
      final sessionId = ctrl.state.sessionId;

      // الشريك يرسل إجابته أولاً — يجب ألا تنكشف قبل إجابة اللاعب المحلي
      events.add({
        'type': 'game_answer',
        'sessionId': sessionId,
        'cardIndex': 0,
        'answer': const BreakPlayerAnswer(optionIndex: 1, ready: true).toJson(),
      });
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.partnerHasAnsweredCurrent, isTrue);
      expect(ctrl.state.isRevealed, isFalse);
      expect(ctrl.state.phase, SecretRevealPhase.answering);

      // اللاعب المحلي يختار نفس الخيار -> كشف فوري وتطابق
      ctrl.submitSecretAnswer(optionIndex: 1);
      expect(ctrl.state.isRevealed, isTrue);
      expect(ctrl.isCurrentRoundMatch, isTrue);
      expect(sent.last['type'], 'game_answer');

      // حفظ الجولة المكشوفة في دفترنا
      final saved = await ctrl.saveCurrentToNotebook();
      expect(saved, isNotNull);
      expect(saved!.isMatch, isTrue);
      expect(ctrl.notebookEntries.length, 1);

      ctrl.dispose();
      await events.close();
    });

    test('Pass & Play handoff hides player 1 answer until player 2 submits', () async {
      final ctrl = BreakGameController(
        isConnectedOverride: () => false,
        random: Random(7),
      );
      await ctrl.init();

      ctrl.setPlayStyle(BreakPlayStyle.passAndPlay);
      ctrl.selectMode(BreakGameMode.secretAnswer);

      ctrl.submitSecretAnswer(customText: 'قهوة وشاي');
      expect(ctrl.state.phase, SecretRevealPhase.handoffToPartner);
      expect(ctrl.state.isRevealed, isFalse);

      ctrl.beginPassAndPlayPartnerTurn();
      expect(ctrl.state.phase, SecretRevealPhase.partnerAnswering);

      ctrl.submitSecretAnswer(customText: '  قهوة وشاي  ');
      expect(ctrl.state.phase, SecretRevealPhase.revealed);
      expect(ctrl.isCurrentRoundMatch, isTrue);

      ctrl.dispose();
    });

    test('Whos More Likely vote matching respects synced cross-device perspective', () async {
      final events = StreamController<Map<String, dynamic>>.broadcast();
      final sent = <Map<String, dynamic>>[];

      final ctrl = BreakGameController(
        eventsStreamOverride: events.stream,
        sendEventOverride: sent.add,
        isConnectedOverride: () => true,
        isHostOverride: () => true,
      );
      await ctrl.init();

      ctrl.selectMode(BreakGameMode.whosMoreLikely);
      final sid = ctrl.state.sessionId;

      // على جهازين: أنا اخترت "أنا" والشريك اختار "الشريك" (يعني أنا أيضاً) => تطابق!
      ctrl.submitWhosLikelyVote(WhosLikelyVote.me);
      expect(ctrl.state.phase, SecretRevealPhase.waitingPartner);

      events.add({
        'type': 'game_answer',
        'sessionId': sid,
        'cardIndex': 0,
        'answer': const BreakPlayerAnswer(vote: WhosLikelyVote.partner, ready: true).toJson(),
      });
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.state.isRevealed, isTrue);
      expect(ctrl.isCurrentRoundMatch, isTrue);

      // الجولة التالية: كل طرف اختار "أنا" => عدم تطابق
      ctrl.nextCard();
      expect(sent.last['type'], 'game_action');
      expect(sent.last['action'], 'next');
      expect(ctrl.state.cardIndex, 1);

      ctrl.submitWhosLikelyVote(WhosLikelyVote.me);
      events.add({
        'type': 'game_answer',
        'sessionId': sid,
        'cardIndex': 1,
        'answer': const BreakPlayerAnswer(vote: WhosLikelyVote.me, ready: true).toJson(),
      });
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.state.isRevealed, isTrue);
      expect(ctrl.isCurrentRoundMatch, isFalse);

      ctrl.dispose();
      await events.close();
    });

    test('handles remote game_state and game_action (next/shuffle) events cleanly', () async {
      final events = StreamController<Map<String, dynamic>>.broadcast();
      final ctrl = BreakGameController(
        eventsStreamOverride: events.stream,
        isConnectedOverride: () => true,
        isHostOverride: () => false,
      );
      await ctrl.init();

      events.add({
        'type': 'game_state',
        'sessionId': 'brk_remote_1',
        'mode': BreakGameMode.discussionCards.name,
        'category': DiscussionCategory.afterMovie.name,
        'deckOrder': ['disc_m_01', 'disc_m_02', 'disc_m_03'],
        'cardIndex': 1,
      });
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.state.sessionId, 'brk_remote_1');
      expect(ctrl.state.discussionCategory, DiscussionCategory.afterMovie);
      expect(ctrl.state.cardIndex, 1);

      events.add({
        'type': 'game_action',
        'sessionId': 'brk_remote_1',
        'action': 'shuffle',
        'deckOrder': ['disc_m_03', 'disc_m_01', 'disc_m_02'],
        'cardIndex': 0,
      });
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.state.deckOrder.first, 'disc_m_03');
      expect(ctrl.state.cardIndex, 0);

      ctrl.dispose();
      await events.close();
    });
  });
}
