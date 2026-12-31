// نماذج بيانات ميزة "استراحة" (ألعاب الأزواج والأصدقاء + دفترنا).

enum BreakGameMode {
  discussionCards,
  secretAnswer,
  whosMoreLikely,
}

enum DiscussionCategory {
  light,
  deep,
  afterMovie,
}

enum BreakPlayStyle {
  /// مزامنة فورية عبر غرفة WatchPartySyncService (أو تحضير فردي قبل انضمام الشريك).
  syncedOrSolo,

  /// اللعب بالتناوب على نفس الهاتف (اللاعب 1 -> تسليم الهاتف -> اللاعب 2 -> كشف).
  passAndPlay,
}

enum SecretRevealPhase {
  /// بانتظار إجابة اللاعب الأول / الإجابة المحلية.
  answering,

  /// في وضع نفس الهاتف: اللاعب 1 أجاب وبانتظار تسليم الهاتف للاعب 2.
  handoffToPartner,

  /// في وضع نفس الهاتف: اللاعب 2 يجيب بالسر الآن.
  partnerAnswering,

  /// في الوضع المتزامن: المستخدم المحلي جاهز وبانتظار إجابة الشريك.
  waitingPartner,

  /// تم الكشف عن إجابتي الطرفين معاً.
  revealed,
}

enum WhosLikelyVote {
  me,
  partner,
}

class DiscussionCardItem {
  final String id;
  final DiscussionCategory category;
  final String prompt;

  const DiscussionCardItem({
    required this.id,
    required this.category,
    required this.prompt,
  });
}

class SecretScenarioItem {
  final String id;
  final String prompt;
  final List<String> options;

  const SecretScenarioItem({
    required this.id,
    required this.prompt,
    required this.options,
  });
}

class WhosLikelyItem {
  final String id;
  final String prompt;

  const WhosLikelyItem({
    required this.id,
    required this.prompt,
  });
}

/// إجابة مستخدم في جولة "جاوب بالسر" أو "من فينا؟".
class BreakPlayerAnswer {
  final int? optionIndex;
  final String? customText;
  final WhosLikelyVote? vote;
  final bool ready;

  const BreakPlayerAnswer({
    this.optionIndex,
    this.customText,
    this.vote,
    this.ready = false,
  });

  bool get hasValue =>
      optionIndex != null ||
      (customText != null && customText!.trim().isNotEmpty) ||
      vote != null;

  String displayText({List<String>? options, bool isPartnerPerspective = false}) {
    if (vote != null) {
      if (!isPartnerPerspective) {
        return vote == WhosLikelyVote.me ? 'أنا' : 'الشريك';
      }
      // من منظور الشريك على جهازه: اختياره "me" يعني "الشريك" بالنسبة لي، والعكس.
      return vote == WhosLikelyVote.me ? 'الشريك (اختار نفسه)' : 'أنا (اختارني)';
    }
    if (customText != null && customText!.trim().isNotEmpty) {
      return customText!.trim();
    }
    if (optionIndex != null &&
        options != null &&
        optionIndex! >= 0 &&
        optionIndex! < options.length) {
      return options[optionIndex!];
    }
    return '—';
  }

  Map<String, dynamic> toJson() => {
        if (optionIndex != null) 'optionIndex': optionIndex,
        if (customText != null) 'customText': customText,
        if (vote != null) 'vote': vote!.name,
        'ready': ready,
      };

  factory BreakPlayerAnswer.fromJson(Map<String, dynamic> json) {
    final rawVote = json['vote']?.toString();
    WhosLikelyVote? parsedVote;
    if (rawVote == WhosLikelyVote.me.name) {
      parsedVote = WhosLikelyVote.me;
    } else if (rawVote == WhosLikelyVote.partner.name) {
      parsedVote = WhosLikelyVote.partner;
    }
    return BreakPlayerAnswer(
      optionIndex: json['optionIndex'] is int
          ? json['optionIndex'] as int
          : int.tryParse('${json['optionIndex']}'),
      customText: json['customText']?.toString(),
      vote: parsedVote,
      ready: json['ready'] == true,
    );
  }
}

/// مدخل محفوظ في "دفترنا" (محفوظ محلياً عبر SharedPreferences).
class BreakNotebookEntry {
  final String id;
  final BreakGameMode mode;
  final String categoryLabel;
  final String prompt;
  final String? myAnswer;
  final String? partnerAnswer;
  final bool? isMatch;
  final DateTime savedAt;

  const BreakNotebookEntry({
    required this.id,
    required this.mode,
    required this.categoryLabel,
    required this.prompt,
    this.myAnswer,
    this.partnerAnswer,
    this.isMatch,
    required this.savedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'mode': mode.name,
        'categoryLabel': categoryLabel,
        'prompt': prompt,
        if (myAnswer != null) 'myAnswer': myAnswer,
        if (partnerAnswer != null) 'partnerAnswer': partnerAnswer,
        if (isMatch != null) 'isMatch': isMatch,
        'savedAt': savedAt.toIso8601String(),
      };

  factory BreakNotebookEntry.fromJson(Map<String, dynamic> json) {
    final rawMode = json['mode']?.toString();
    final mode = BreakGameMode.values.firstWhere(
      (m) => m.name == rawMode,
      orElse: () => BreakGameMode.discussionCards,
    );
    return BreakNotebookEntry(
      id: (json['id'] ?? '').toString(),
      mode: mode,
      categoryLabel: (json['categoryLabel'] ?? '').toString(),
      prompt: (json['prompt'] ?? '').toString(),
      myAnswer: json['myAnswer']?.toString(),
      partnerAnswer: json['partnerAnswer']?.toString(),
      isMatch: json['isMatch'] is bool ? json['isMatch'] as bool : null,
      savedAt: DateTime.tryParse((json['savedAt'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

/// حالة الجلسة النشطة القابلة للمزامنة عبر WatchPartySyncService.
class BreakGameSessionState {
  final String sessionId;
  final BreakGameMode mode;
  final DiscussionCategory discussionCategory;
  final BreakPlayStyle playStyle;
  final List<String> deckOrder;
  final int cardIndex;
  final BreakPlayerAnswer? myAnswer;
  final BreakPlayerAnswer? partnerAnswer;
  final SecretRevealPhase phase;
  final int completedRounds;
  final int matchedRounds;

  const BreakGameSessionState({
    required this.sessionId,
    required this.mode,
    required this.discussionCategory,
    required this.playStyle,
    required this.deckOrder,
    required this.cardIndex,
    this.myAnswer,
    this.partnerAnswer,
    required this.phase,
    this.completedRounds = 0,
    this.matchedRounds = 0,
  });

  String? get currentItemId =>
      (cardIndex >= 0 && cardIndex < deckOrder.length) ? deckOrder[cardIndex] : null;

  bool get isRevealed => phase == SecretRevealPhase.revealed;

  int? get compatibilityPercent =>
      completedRounds > 0 ? ((matchedRounds / completedRounds) * 100).round() : null;

  BreakGameSessionState copyWith({
    String? sessionId,
    BreakGameMode? mode,
    DiscussionCategory? discussionCategory,
    BreakPlayStyle? playStyle,
    List<String>? deckOrder,
    int? cardIndex,
    BreakPlayerAnswer? myAnswer,
    bool clearMyAnswer = false,
    BreakPlayerAnswer? partnerAnswer,
    bool clearPartnerAnswer = false,
    SecretRevealPhase? phase,
    int? completedRounds,
    int? matchedRounds,
  }) {
    return BreakGameSessionState(
      sessionId: sessionId ?? this.sessionId,
      mode: mode ?? this.mode,
      discussionCategory: discussionCategory ?? this.discussionCategory,
      playStyle: playStyle ?? this.playStyle,
      deckOrder: deckOrder ?? this.deckOrder,
      cardIndex: cardIndex ?? this.cardIndex,
      myAnswer: clearMyAnswer ? null : (myAnswer ?? this.myAnswer),
      partnerAnswer: clearPartnerAnswer ? null : (partnerAnswer ?? this.partnerAnswer),
      phase: phase ?? this.phase,
      completedRounds: completedRounds ?? this.completedRounds,
      matchedRounds: matchedRounds ?? this.matchedRounds,
    );
  }

  Map<String, dynamic> toSyncPayload() => {
        'type': 'game_state',
        'sessionId': sessionId,
        'mode': mode.name,
        'category': discussionCategory.name,
        'deckOrder': deckOrder,
        'cardIndex': cardIndex,
      };
}

String breakModeLabel(BreakGameMode mode) {
  switch (mode) {
    case BreakGameMode.discussionCards:
      return 'بطاقات استراحة';
    case BreakGameMode.secretAnswer:
      return 'جاوب بالسر';
    case BreakGameMode.whosMoreLikely:
      return 'من فينا؟';
  }
}

String discussionCategoryLabel(DiscussionCategory category) {
  switch (category) {
    case DiscussionCategory.light:
      return 'خفيفة';
    case DiscussionCategory.deep:
      return 'عميقة';
    case DiscussionCategory.afterMovie:
      return 'بعد الفيلم';
  }
}
