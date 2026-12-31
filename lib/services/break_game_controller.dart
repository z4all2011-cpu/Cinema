import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../data/break_game_questions.dart';
import '../models/break_game_models.dart';
import 'break_notebook_storage.dart';
import 'watch_party_sync_service.dart';

/// وحدة التحكم بحالة ألعاب "استراحة" + "دفترنا" مع دعم:
/// 1) اللعب الفردي / التحضير المسبق قبل انضمام الشريك.
/// 2) اللعب بالتناوب على نفس الهاتف (Pass & Play).
/// 3) المزامنة الحية المشفّرة فوق WatchPartySyncService (MQTT + AES-GCM).
class BreakGameController extends ChangeNotifier {
  final WatchPartySyncService? sync;
  final BreakNotebookStorage _notebookStorage;
  final void Function(Map<String, dynamic>)? sendEventOverride;
  final bool Function()? isConnectedOverride;
  final bool Function()? isHostOverride;
  final bool Function(Map<String, dynamic>)? isAuthorizedOverride;
  final Random _random;

  StreamSubscription<Map<String, dynamic>>? _eventsSub;
  VoidCallback? _connectionListener;

  BreakGameSessionState _state;
  List<BreakNotebookEntry> _notebookEntries = [];
  bool _notebookLoaded = false;
  bool _hasUnreadGameActivity = false;
  bool _lastSaveWasDuplicate = false;
  int _sessionSeq = 0;

  BreakGameController({
    this.sync,
    BreakNotebookStorage? notebookStorage,
    Stream<Map<String, dynamic>>? eventsStreamOverride,
    this.sendEventOverride,
    this.isConnectedOverride,
    this.isHostOverride,
    this.isAuthorizedOverride,
    Random? random,
  })  : _notebookStorage = notebookStorage ?? BreakNotebookStorage(),
        _random = random ?? Random(),
        _state = BreakGameSessionState(
          sessionId: 'brk_init',
          mode: BreakGameMode.discussionCards,
          discussionCategory: DiscussionCategory.light,
          playStyle: BreakPlayStyle.syncedOrSolo,
          deckOrder: _defaultDeckIds(
            BreakGameMode.discussionCards,
            DiscussionCategory.light,
          ),
          cardIndex: 0,
          phase: SecretRevealPhase.answering,
        ) {
    final stream = eventsStreamOverride ?? sync?.events;
    _eventsSub = stream?.listen(handleIncomingEvent);

    if (sync != null) {
      _connectionListener = notifyListeners;
      sync!.connectionState.addListener(_connectionListener!);
    }
  }

  BreakGameSessionState get state => _state;
  List<BreakNotebookEntry> get notebookEntries => List.unmodifiable(_notebookEntries);
  bool get notebookLoaded => _notebookLoaded;
  bool get hasUnreadGameActivity => _hasUnreadGameActivity;
  bool get lastSaveWasDuplicate => _lastSaveWasDuplicate;

  void clearUnreadActivity() {
    if (!_hasUnreadGameActivity) return;
    _hasUnreadGameActivity = false;
    notifyListeners();
  }

  bool get isRoomConnected =>
      isConnectedOverride?.call() ??
      (sync?.connectionState.value == RoomConnectionState.connected);

  bool get isHost => isHostOverride?.call() ?? (sync?.isHost ?? true);

  bool get isSyncedRoomMode =>
      isRoomConnected && _state.playStyle == BreakPlayStyle.syncedOrSolo;

  bool get partnerHasAnsweredCurrent => _state.partnerAnswer?.ready == true;

  bool get isCurrentRoundMatch => computeRoundMatch(_state);

  Future<void> init() async {
    _notebookEntries = await _notebookStorage.loadEntries();
    _notebookLoaded = true;
    notifyListeners();
  }

  static List<String> _defaultDeckIds(
    BreakGameMode mode,
    DiscussionCategory category,
  ) {
    switch (mode) {
      case BreakGameMode.discussionCards:
        return BreakGameQuestions.discussionByCategory(category)
            .map((e) => e.id)
            .toList();
      case BreakGameMode.secretAnswer:
        return BreakGameQuestions.secretScenarios.map((e) => e.id).toList();
      case BreakGameMode.whosMoreLikely:
        return BreakGameQuestions.whosLikelyPrompts.map((e) => e.id).toList();
    }
  }

  String _nextSessionId() {
    _sessionSeq++;
    final rand = _random.nextInt(9000) + 1000;
    return 'brk_${_sessionSeq}_$rand';
  }

  void _emit(Map<String, dynamic> payload) {
    if (sendEventOverride != null) {
      sendEventOverride!(payload);
      return;
    }
    sync?.sendEvent(payload);
  }

  bool _isAuthorized(Map<String, dynamic> data) {
    if (isAuthorizedOverride != null) return isAuthorizedOverride!(data);
    return sync?.isSenderAuthorized(data) ?? true;
  }

  void setPlayStyle(BreakPlayStyle style) {
    if (_state.playStyle == style) return;
    _state = _state.copyWith(
      playStyle: style,
      clearMyAnswer: true,
      clearPartnerAnswer: true,
      phase: SecretRevealPhase.answering,
      completedRounds: 0,
      matchedRounds: 0,
    );
    notifyListeners();
  }

  void selectMode(
    BreakGameMode mode, {
    DiscussionCategory? category,
    bool broadcast = true,
  }) {
    final targetCat = category ?? _state.discussionCategory;
    final order = _defaultDeckIds(mode, targetCat);
    _state = BreakGameSessionState(
      sessionId: _nextSessionId(),
      mode: mode,
      discussionCategory: targetCat,
      playStyle: _state.playStyle,
      deckOrder: order,
      cardIndex: 0,
      phase: SecretRevealPhase.answering,
    );
    notifyListeners();
    if (broadcast && isSyncedRoomMode) {
      _emit(_state.toSyncPayload());
    }
  }

  void setDiscussionCategory(DiscussionCategory category) {
    selectMode(BreakGameMode.discussionCards, category: category);
  }

  void nextCard({bool broadcast = true}) {
    if (_state.deckOrder.isEmpty) return;
    final nextIdx = (_state.cardIndex + 1) % _state.deckOrder.length;
    _state = _state.copyWith(
      cardIndex: nextIdx,
      clearMyAnswer: true,
      clearPartnerAnswer: true,
      phase: SecretRevealPhase.answering,
    );
    notifyListeners();
    if (broadcast && isSyncedRoomMode) {
      _emit({
        'type': 'game_action',
        'sessionId': _state.sessionId,
        'action': 'next',
        'cardIndex': nextIdx,
      });
    }
  }

  void previousCard({bool broadcast = true}) {
    if (_state.deckOrder.isEmpty) return;
    final prevIdx =
        (_state.cardIndex - 1 + _state.deckOrder.length) % _state.deckOrder.length;
    _state = _state.copyWith(
      cardIndex: prevIdx,
      clearMyAnswer: true,
      clearPartnerAnswer: true,
      phase: SecretRevealPhase.answering,
    );
    notifyListeners();
    if (broadcast && isSyncedRoomMode) {
      _emit({
        'type': 'game_action',
        'sessionId': _state.sessionId,
        'action': 'prev',
        'cardIndex': prevIdx,
      });
    }
  }

  void shuffleDeck({bool broadcast = true}) {
    if (_state.deckOrder.length <= 1) return;
    final shuffled = List<String>.from(_state.deckOrder)..shuffle(_random);
    _state = _state.copyWith(
      deckOrder: shuffled,
      cardIndex: 0,
      clearMyAnswer: true,
      clearPartnerAnswer: true,
      phase: SecretRevealPhase.answering,
    );
    notifyListeners();
    if (broadcast && isSyncedRoomMode) {
      _emit({
        'type': 'game_action',
        'sessionId': _state.sessionId,
        'action': 'shuffle',
        'deckOrder': shuffled,
        'cardIndex': 0,
      });
    }
  }

  /// إرسال إجابة في "جاوب بالسر" (اختيار من متعدد أو نص مخصص).
  void submitSecretAnswer({int? optionIndex, String? customText}) {
    final trimmed = customText?.trim();
    final hasCustom = trimmed != null && trimmed.isNotEmpty;
    if (optionIndex == null && !hasCustom) return;

    final answer = BreakPlayerAnswer(
      optionIndex: hasCustom ? null : optionIndex,
      customText: hasCustom ? trimmed : null,
      ready: true,
    );
    _submitPlayerAnswer(answer);
  }

  /// إرسال تصويت في "من فينا؟" ("أنا" / "الشريك").
  void submitWhosLikelyVote(WhosLikelyVote vote) {
    final answer = BreakPlayerAnswer(vote: vote, ready: true);
    _submitPlayerAnswer(answer);
  }

  void _submitPlayerAnswer(BreakPlayerAnswer answer) {
    if (_state.playStyle == BreakPlayStyle.passAndPlay) {
      if (_state.phase == SecretRevealPhase.answering) {
        _state = _state.copyWith(
          myAnswer: answer,
          phase: SecretRevealPhase.handoffToPartner,
        );
      } else if (_state.phase == SecretRevealPhase.partnerAnswering) {
        final next = _state.copyWith(
          partnerAnswer: answer,
          phase: SecretRevealPhase.revealed,
        );
        final matched = computeRoundMatch(next);
        _state = next.copyWith(
          completedRounds: next.completedRounds + 1,
          matchedRounds: next.matchedRounds + (matched ? 1 : 0),
        );
      }
      notifyListeners();
      return;
    }

    // وضع الغرفة المتزامنة أو الفردي:
    final partnerReady = _state.partnerAnswer?.ready == true;
    final wasAlreadyRevealed = _state.isRevealed;
    var next = _state.copyWith(
      myAnswer: answer,
      phase: partnerReady ? SecretRevealPhase.revealed : SecretRevealPhase.waitingPartner,
    );
    if (partnerReady && !wasAlreadyRevealed) {
      final matched = computeRoundMatch(next);
      next = next.copyWith(
        completedRounds: next.completedRounds + 1,
        matchedRounds: next.matchedRounds + (matched ? 1 : 0),
      );
    }
    _state = next;
    notifyListeners();

    if (isSyncedRoomMode) {
      _emit({
        'type': 'game_answer',
        'sessionId': _state.sessionId,
        'cardIndex': _state.cardIndex,
        'answer': answer.toJson(),
      });
    }
  }

  /// في وضع نفس الهاتف: ينتقل الشريك من شاشة التسليم إلى إدخال إجابته السرية.
  void beginPassAndPlayPartnerTurn() {
    if (_state.playStyle != BreakPlayStyle.passAndPlay) return;
    if (_state.phase != SecretRevealPhase.handoffToPartner) return;
    _state = _state.copyWith(phase: SecretRevealPhase.partnerAnswering);
    notifyListeners();
  }

  /// يتيح للمستخدم في الوضع الفردي (بدون غرفة) كشف إجابته ومراجعتها أو حفظها دون انتظار.
  void revealSoloPreview() {
    if (_state.myAnswer == null) return;
    _state = _state.copyWith(phase: SecretRevealPhase.revealed);
    notifyListeners();
  }

  /// معالجة الأحداث الواردة من WatchPartySyncService.
  void handleIncomingEvent(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    if (type == null) return;

    if (type == 'peer_joined' || type == 'request_state') {
      if (isHost && isSyncedRoomMode) {
        _emit(_state.toSyncPayload());
        if (_state.myAnswer?.ready == true) {
          _emit({
            'type': 'game_answer',
            'sessionId': _state.sessionId,
            'cardIndex': _state.cardIndex,
            'answer': _state.myAnswer!.toJson(),
          });
        }
      }
      return;
    }

    if (type == 'game_state') {
      if (!_isAuthorized(data)) return;
      final sessionId = data['sessionId']?.toString();
      final rawMode = data['mode']?.toString();
      final rawCategory = data['category']?.toString();
      final rawDeck = data['deckOrder'];
      final cardIndex = (data['cardIndex'] as num?)?.toInt() ?? 0;

      if (sessionId == null || sessionId.isEmpty) return;
      final mode = BreakGameMode.values.firstWhere(
        (m) => m.name == rawMode,
        orElse: () => BreakGameMode.discussionCards,
      );
      final category = DiscussionCategory.values.firstWhere(
        (c) => c.name == rawCategory,
        orElse: () => DiscussionCategory.light,
      );
      final deck = rawDeck is List
          ? rawDeck.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : _defaultDeckIds(mode, category);
      if (deck.isEmpty) return;

      final safeIndex = cardIndex.clamp(0, deck.length - 1);
      final sameSession = _state.sessionId == sessionId;
      final sameRound = sameSession && _state.cardIndex == safeIndex;

      _state = BreakGameSessionState(
        sessionId: sessionId,
        mode: mode,
        discussionCategory: category,
        playStyle: BreakPlayStyle.syncedOrSolo,
        deckOrder: deck,
        cardIndex: safeIndex,
        myAnswer: sameRound ? _state.myAnswer : null,
        partnerAnswer: sameRound ? _state.partnerAnswer : null,
        phase: sameRound ? _state.phase : SecretRevealPhase.answering,
        completedRounds: sameSession ? _state.completedRounds : 0,
        matchedRounds: sameSession ? _state.matchedRounds : 0,
      );
      _hasUnreadGameActivity = true;
      notifyListeners();
      return;
    }

    if (type == 'game_answer') {
      // يُقبل دائماً من الشريك المتصل في نفس الجلسة حتى لو كان قفل المضيف مفعّلاً.
      final sessionId = data['sessionId']?.toString();
      final cardIndex = (data['cardIndex'] as num?)?.toInt();
      final rawAnswer = data['answer'];
      if (sessionId != _state.sessionId || cardIndex != _state.cardIndex) return;
      if (rawAnswer is! Map<String, dynamic>) return;

      final partnerAns = BreakPlayerAnswer.fromJson(rawAnswer);
      if (!partnerAns.hasValue) return;

      final myReady = _state.myAnswer?.ready == true;
      final wasAlreadyRevealed = _state.isRevealed;
      var next = _state.copyWith(
        partnerAnswer: partnerAns,
        phase: myReady ? SecretRevealPhase.revealed : _state.phase,
      );
      if (myReady && !wasAlreadyRevealed) {
        final matched = computeRoundMatch(next);
        next = next.copyWith(
          completedRounds: next.completedRounds + 1,
          matchedRounds: next.matchedRounds + (matched ? 1 : 0),
        );
      }
      _state = next;
      _hasUnreadGameActivity = true;
      notifyListeners();
      return;
    }

    if (type == 'game_action') {
      if (!_isAuthorized(data)) return;
      final sessionId = data['sessionId']?.toString();
      if (sessionId != _state.sessionId) return;
      final action = data['action']?.toString();

      if (action == 'shuffle') {
        final rawDeck = data['deckOrder'];
        if (rawDeck is List && rawDeck.isNotEmpty) {
          final deck = rawDeck.map((e) => e.toString()).toList();
          _state = _state.copyWith(
            deckOrder: deck,
            cardIndex: 0,
            clearMyAnswer: true,
            clearPartnerAnswer: true,
            phase: SecretRevealPhase.answering,
          );
          notifyListeners();
        }
        return;
      }

      if (action == 'next' || action == 'prev') {
        final incomingIdx = (data['cardIndex'] as num?)?.toInt();
        if (incomingIdx == null || _state.deckOrder.isEmpty) return;
        final safeIdx = incomingIdx.clamp(0, _state.deckOrder.length - 1);
        _state = _state.copyWith(
          cardIndex: safeIdx,
          clearMyAnswer: true,
          clearPartnerAnswer: true,
          phase: SecretRevealPhase.answering,
        );
        notifyListeners();
      }
    }
  }

  /// حساب التطابق بين إجابتي الطرفين مع مراعاة اختلاف المنظور في "من فينا؟".
  static bool computeRoundMatch(BreakGameSessionState s) {
    final mine = s.myAnswer;
    final partner = s.partnerAnswer;
    if (mine == null || partner == null) return false;

    if (s.mode == BreakGameMode.whosMoreLikely) {
      if (mine.vote == null || partner.vote == null) return false;
      if (s.playStyle == BreakPlayStyle.passAndPlay) {
        // على نفس الهاتف: الخيار الأول "اللاعب 1" والثاني "اللاعب 2"، فالتطابق يعني نفس الاختيار.
        return mine.vote == partner.vote;
      }
      // على جهازين مختلفين: اختياري "أنا" يتطابق مع اختيار شريكي "الشريك"، والعكس.
      return mine.vote != partner.vote;
    }

    if (s.mode == BreakGameMode.secretAnswer) {
      if (mine.optionIndex != null && partner.optionIndex != null) {
        return mine.optionIndex == partner.optionIndex;
      }
      final a = mine.customText?.trim().toLowerCase();
      final b = partner.customText?.trim().toLowerCase();
      if (a != null && b != null && a.isNotEmpty && b.isNotEmpty) {
        return a == b;
      }
    }
    return false;
  }

  /// حفظ البطاقة أو الإجابات المكشوفة الحالية في "دفترنا".
  Future<BreakNotebookEntry?> saveCurrentToNotebook() async {
    final itemId = _state.currentItemId;
    if (itemId == null) return null;

    String prompt;
    String categoryLabel;
    String? myAnsText;
    String? partnerAnsText;
    bool? match;

    switch (_state.mode) {
      case BreakGameMode.discussionCards:
        final card = BreakGameQuestions.findDiscussion(itemId);
        if (card == null) return null;
        prompt = card.prompt;
        categoryLabel = 'بطاقات استراحة • ${discussionCategoryLabel(card.category)}';
        break;
      case BreakGameMode.secretAnswer:
        final scenario = BreakGameQuestions.findScenario(itemId);
        if (scenario == null) return null;
        prompt = scenario.prompt;
        categoryLabel = breakModeLabel(BreakGameMode.secretAnswer);
        if (_state.myAnswer != null) {
          myAnsText = _state.myAnswer!.displayText(options: scenario.options);
        }
        if (_state.isRevealed && _state.partnerAnswer != null) {
          partnerAnsText =
              _state.partnerAnswer!.displayText(options: scenario.options);
          match = isCurrentRoundMatch;
        }
        break;
      case BreakGameMode.whosMoreLikely:
        final item = BreakGameQuestions.findWhosLikely(itemId);
        if (item == null) return null;
        prompt = item.prompt;
        categoryLabel = breakModeLabel(BreakGameMode.whosMoreLikely);
        final isPassAndPlay = _state.playStyle == BreakPlayStyle.passAndPlay;
        if (_state.myAnswer?.vote != null) {
          myAnsText = isPassAndPlay
              ? (_state.myAnswer!.vote == WhosLikelyVote.me ? 'اللاعب 1' : 'اللاعب 2')
              : _state.myAnswer!.displayText();
        }
        if (_state.isRevealed && _state.partnerAnswer?.vote != null) {
          partnerAnsText = isPassAndPlay
              ? (_state.partnerAnswer!.vote == WhosLikelyVote.me ? 'اللاعب 1' : 'اللاعب 2')
              : _state.partnerAnswer!.displayText(isPartnerPerspective: true);
          match = isCurrentRoundMatch;
        }
        break;
    }

    final entry = BreakNotebookEntry(
      id: '${itemId}_${DateTime.now().millisecondsSinceEpoch}',
      mode: _state.mode,
      categoryLabel: categoryLabel,
      prompt: prompt,
      myAnswer: myAnsText,
      partnerAnswer: partnerAnsText,
      isMatch: match,
      savedAt: DateTime.now(),
    );

    final saveRes = await _notebookStorage.saveEntryIfUnique(entry);
    _lastSaveWasDuplicate = saveRes.wasDuplicate;
    _notebookEntries = saveRes.entries;
    notifyListeners();
    return saveRes.wasDuplicate ? null : entry;
  }

  Future<void> deleteNotebookEntry(String id) async {
    _notebookEntries = await _notebookStorage.deleteEntry(id);
    notifyListeners();
  }

  Future<void> clearNotebook() async {
    await _notebookStorage.clearAll();
    _notebookEntries = [];
    notifyListeners();
  }

  @override
  void dispose() {
    _eventsSub?.cancel();
    if (sync != null && _connectionListener != null) {
      sync!.connectionState.removeListener(_connectionListener!);
    }
    super.dispose();
  }
}
