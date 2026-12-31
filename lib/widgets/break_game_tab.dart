import 'package:flutter/material.dart';
import '../data/break_game_questions.dart';
import '../models/break_game_models.dart';
import '../services/break_game_controller.dart';

/// واجهة تبويب "استراحة" (بطاقات استراحة، جاوب بالسر، من فينا؟، ودفترنا).
class BreakGameTab extends StatefulWidget {
  final BreakGameController controller;
  final void Function(String message) onToast;

  const BreakGameTab({
    super.key,
    required this.controller,
    required this.onToast,
  });

  @override
  State<BreakGameTab> createState() => _BreakGameTabState();
}

class _BreakGameTabState extends State<BreakGameTab> {
  bool _showNotebook = false;
  int? _draftOptionIndex;
  final _customAnswerCtrl = TextEditingController();
  String? _lastPromptKey;

  @override
  void dispose() {
    _customAnswerCtrl.dispose();
    super.dispose();
  }

  void _syncDraftReset(BreakGameSessionState state) {
    final key = '${state.sessionId}|${state.cardIndex}|${state.phase.name}';
    if (_lastPromptKey != key) {
      _lastPromptKey = key;
      _draftOptionIndex = null;
      _customAnswerCtrl.clear();
    }
  }

  Future<void> _saveCurrent() async {
    final saved = await widget.controller.saveCurrentToNotebook();
    if (widget.controller.lastSaveWasDuplicate) {
      widget.onToast('محفوظ مسبقاً في دفترنا ✓');
    } else if (saved != null) {
      widget.onToast('تم الحفظ في دفترنا');
    }
  }

  Future<void> _confirmClearNotebook() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161F),
        title: const Text('مسح دفترنا', style: TextStyle(fontSize: 16)),
        content: const Text(
          'هل أنت متأكد من حذف جميع البطاقات والإجابات المحفوظة في دفترنا؟',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('مسح الكل'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.clearNotebook();
      widget.onToast('تم مسح دفترنا');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final state = ctrl.state;
        _syncDraftReset(state);

        return Column(
          children: [
            _buildTopSubBar(ctrl, state),
            Expanded(
              child: _showNotebook
                  ? _buildNotebookView(ctrl)
                  : _buildGameView(ctrl, state),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTopSubBar(BreakGameController ctrl, BreakGameSessionState state) {
    final isPassAndPlay = state.playStyle == BreakPlayStyle.passAndPlay;
    final statusLabel = isPassAndPlay
        ? 'نفس الهاتف'
        : (ctrl.isRoomConnected ? 'متزامن بالغرفة' : 'وضع فردي');
    final statusColor = isPassAndPlay
        ? Colors.amberAccent
        : (ctrl.isRoomConnected ? Colors.greenAccent : Colors.purpleAccent);

    return Container(
      color: const Color(0xFF111118),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isPassAndPlay
                          ? Icons.smartphone
                          : (ctrl.isRoomConnected ? Icons.sync : Icons.person_outline),
                      size: 14,
                      color: statusColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              FilterChip(
                selected: isPassAndPlay,
                avatar: const Icon(Icons.swap_horiz, size: 16),
                label: const Text('نفس الهاتف', style: TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                onSelected: (enabled) {
                  ctrl.setPlayStyle(
                    enabled
                        ? BreakPlayStyle.passAndPlay
                        : BreakPlayStyle.syncedOrSolo,
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _modeChip(
                  label: 'بطاقات استراحة',
                  icon: Icons.style_outlined,
                  selected: !_showNotebook &&
                      state.mode == BreakGameMode.discussionCards,
                  onTap: () {
                    setState(() => _showNotebook = false);
                    if (state.mode != BreakGameMode.discussionCards) {
                      ctrl.selectMode(BreakGameMode.discussionCards);
                    }
                  },
                ),
                const SizedBox(width: 6),
                _modeChip(
                  label: 'جاوب بالسر',
                  icon: Icons.lock_outline,
                  selected:
                      !_showNotebook && state.mode == BreakGameMode.secretAnswer,
                  onTap: () {
                    setState(() => _showNotebook = false);
                    if (state.mode != BreakGameMode.secretAnswer) {
                      ctrl.selectMode(BreakGameMode.secretAnswer);
                    }
                  },
                ),
                const SizedBox(width: 6),
                _modeChip(
                  label: 'من فينا؟',
                  icon: Icons.people_outline,
                  selected: !_showNotebook &&
                      state.mode == BreakGameMode.whosMoreLikely,
                  onTap: () {
                    setState(() => _showNotebook = false);
                    if (state.mode != BreakGameMode.whosMoreLikely) {
                      ctrl.selectMode(BreakGameMode.whosMoreLikely);
                    }
                  },
                ),
                const SizedBox(width: 6),
                _modeChip(
                  label: 'دفترنا (${ctrl.notebookEntries.length})',
                  icon: Icons.menu_book_outlined,
                  selected: _showNotebook,
                  onTap: () => setState(() => _showNotebook = true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      avatar: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildGameView(BreakGameController ctrl, BreakGameSessionState state) {
    switch (state.mode) {
      case BreakGameMode.discussionCards:
        return _buildDiscussionView(ctrl, state);
      case BreakGameMode.secretAnswer:
        return _buildSecretAnswerView(ctrl, state);
      case BreakGameMode.whosMoreLikely:
        return _buildWhosLikelyView(ctrl, state);
    }
  }

  // ===== 1. بطاقات استراحة =====
  Widget _buildDiscussionView(
    BreakGameController ctrl,
    BreakGameSessionState state,
  ) {
    final itemId = state.currentItemId;
    final card = itemId != null ? BreakGameQuestions.findDiscussion(itemId) : null;
    final total = state.deckOrder.length;
    final currentNum = total == 0 ? 0 : state.cardIndex + 1;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Wrap(
          spacing: 8,
          children: DiscussionCategory.values.map((cat) {
            final active = state.discussionCategory == cat;
            return ChoiceChip(
              label: Text(
                discussionCategoryLabel(cat),
                style: const TextStyle(fontSize: 12),
              ),
              selected: active,
              onSelected: (_) => ctrl.setDiscussionCategory(cat),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        _buildProgressBar(currentNum, total),
        const SizedBox(height: 14),
        Container(
          constraints: const BoxConstraints(minHeight: 190),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF2B183A), Color(0xFF191529)],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFF9F67FF).withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  discussionCategoryLabel(state.discussionCategory),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFFD8B4FE),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                card?.prompt ?? 'لا توجد بطاقات متاحة حالياً',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ctrl.previousCard,
                icon: const Icon(Icons.chevron_right, size: 18),
                label: const Text('السابق'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'خلط البطاقات',
              onPressed: ctrl.shuffleDeck,
              icon: const Icon(Icons.shuffle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: ctrl.nextCard,
                icon: const Icon(Icons.chevron_left, size: 18),
                label: const Text('التالي'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: _saveCurrent,
            icon: const Icon(Icons.bookmark_add_outlined, size: 18),
            label: const Text('حفظ في دفترنا'),
          ),
        ),
      ],
    );
  }

  // ===== 2. جاوب بالسر =====
  Widget _buildSecretAnswerView(
    BreakGameController ctrl,
    BreakGameSessionState state,
  ) {
    final itemId = state.currentItemId;
    final scenario =
        itemId != null ? BreakGameQuestions.findScenario(itemId) : null;
    final total = state.deckOrder.length;
    final currentNum = total == 0 ? 0 : state.cardIndex + 1;

    if (scenario == null) {
      return const Center(child: Text('لا توجد أسئلة متاحة حالياً'));
    }

    final isPassAndPlay = state.playStyle == BreakPlayStyle.passAndPlay;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(child: _buildProgressBar(currentNum, total)),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'خلط الأسئلة',
              onPressed: ctrl.shuffleDeck,
              icon: const Icon(Icons.shuffle, size: 20),
            ),
          ],
        ),
        if (state.completedRounds > 0) ...[
          const SizedBox(height: 6),
          _buildCompatibilityBar(state),
        ],
        const SizedBox(height: 8),
        if (state.phase == SecretRevealPhase.handoffToPartner)
          _buildHandoffShield(ctrl)
        else if (state.phase == SecretRevealPhase.waitingPartner)
          _buildWaitingPartnerCard(ctrl, scenario.prompt)
        else if (state.phase == SecretRevealPhase.revealed)
          _buildRevealedSecretCard(ctrl, state, scenario)
        else ...[
          Row(
            children: [
              const Icon(Icons.lock_outline, size: 15, color: Color(0xFFF472B6)),
              const SizedBox(width: 6),
              Text(
                isPassAndPlay
                    ? (state.phase == SecretRevealPhase.partnerAnswering
                        ? 'دور الشريك — جاوب بالسر'
                        : 'دور اللاعب 1 — جاوب بالسر')
                    : 'جاوب بالسر — تبقى مخفية حتى يجهز الطرفان',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFF472B6),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (!isPassAndPlay && ctrl.partnerHasAnsweredCurrent) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.4)),
              ),
              child: const Text(
                'شريكك أجاب بالسر ومستني إجابتك للكشف معاً 🔒',
                style: TextStyle(fontSize: 12, color: Colors.greenAccent),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            scenario.prompt,
            style: const TextStyle(
              fontSize: 17,
              height: 1.45,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          ...List.generate(scenario.options.length, (idx) {
            final selected =
                _draftOptionIndex == idx && _customAnswerCtrl.text.trim().isEmpty;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  setState(() {
                    _draftOptionIndex = idx;
                    _customAnswerCtrl.clear();
                  });
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFF7C3AED).withValues(alpha: 0.25)
                        : const Color(0xFF16161F),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFFC084FC)
                          : Colors.grey.shade800,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          scenario.options[idx],
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 20,
                        color: selected
                            ? const Color(0xFFC084FC)
                            : Colors.grey.shade600,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 4),
          TextField(
            controller: _customAnswerCtrl,
            onChanged: (_) => setState(() {
              if (_customAnswerCtrl.text.trim().isNotEmpty) {
                _draftOptionIndex = null;
              }
            }),
            decoration: InputDecoration(
              hintText: 'أو اكتب إجابتك الخاصة بالسر...',
              isDense: true,
              filled: true,
              fillColor: const Color(0xFF16161F),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_draftOptionIndex != null ||
                          _customAnswerCtrl.text.trim().isNotEmpty)
                      ? () => ctrl.submitSecretAnswer(
                            optionIndex: _draftOptionIndex,
                            customText: _customAnswerCtrl.text,
                          )
                      : null,
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: Text(
                    isPassAndPlay && state.phase == SecretRevealPhase.answering
                        ? 'حفظ بالسر وتسليم الهاتف'
                        : 'جاهز / كشف الإجابات',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: ctrl.nextCard,
                child: const Text('تخطي'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildHandoffShield(BreakGameController ctrl) {
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF16161F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          const Icon(Icons.lock, size: 42, color: Colors.amberAccent),
          const SizedBox(height: 12),
          const Text(
            'تم حفظ إجابة اللاعب 1 بالسر',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'سلّم الهاتف لشريكك الآن ليختار إجابته قبل الكشف معاً.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade400),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: ctrl.beginPassAndPlayPartnerTurn,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('أنا الشريك — جاهز للإجابة'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaitingPartnerCard(BreakGameController ctrl, String prompt) {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF16161F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.purpleAccent.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          const Icon(Icons.hourglass_top_rounded,
              size: 38, color: Colors.purpleAccent),
          const SizedBox(height: 10),
          const Text(
            'إجابتك محفوظة بالسر 🔒',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            ctrl.isRoomConnected
                ? 'بانتظار شريكك في الغرفة يضغط "جاهز" حتى تنكشف الإجابتان معاً...'
                : 'لست متصلاً بغرفة حالياً. يمكنك عرض إجابتك وحفظها، أو تفعيل "نفس الهاتف" لتسليم الهاتف لشريكك.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
          ),
          const SizedBox(height: 14),
          if (!ctrl.isRoomConnected) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: ctrl.revealSoloPreview,
                icon: const Icon(Icons.visibility, size: 18),
                label: const Text('عرض إجابتي وحفظها في دفترنا'),
              ),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: ctrl.nextCard,
            icon: const Icon(Icons.skip_next, size: 18),
            label: const Text('الانتقال للسؤال التالي'),
          ),
        ],
      ),
    );
  }

  Widget _buildRevealedSecretCard(
    BreakGameController ctrl,
    BreakGameSessionState state,
    SecretScenarioItem scenario,
  ) {
    final isPassAndPlay = state.playStyle == BreakPlayStyle.passAndPlay;
    final hasPartner = state.partnerAnswer != null;
    final isMatch = hasPartner && ctrl.isCurrentRoundMatch;
    final myText =
        state.myAnswer?.displayText(options: scenario.options) ?? '—';
    final partnerText =
        state.partnerAnswer?.displayText(options: scenario.options) ?? '—';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasPartner)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isMatch
                  ? const Color(0xFF14532D)
                  : const Color(0xFF2B183A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isMatch ? Colors.greenAccent : Colors.purpleAccent,
              ),
            ),
            child: Text(
              isMatch
                  ? 'تطابق تام بينكما! ✨'
                  : 'إجابتان مختلفتان — فرصة حلوة للنقاش 💬',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          scenario.prompt,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        _answerTile(
          label: isPassAndPlay ? 'إجابة اللاعب 1' : 'إجابتك',
          value: myText,
          accent: const Color(0xFFC084FC),
        ),
        if (hasPartner) ...[
          const SizedBox(height: 8),
          _answerTile(
            label: isPassAndPlay ? 'إجابة اللاعب 2' : 'إجابة الشريك',
            value: partnerText,
            accent: const Color(0xFFF472B6),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _saveCurrent,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('حفظ في دفترنا'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: ctrl.nextCard,
                icon: const Icon(Icons.chevron_left, size: 18),
                label: const Text('السؤال التالي'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ===== 3. من فينا؟ =====
  Widget _buildWhosLikelyView(
    BreakGameController ctrl,
    BreakGameSessionState state,
  ) {
    final itemId = state.currentItemId;
    final item =
        itemId != null ? BreakGameQuestions.findWhosLikely(itemId) : null;
    final total = state.deckOrder.length;
    final currentNum = total == 0 ? 0 : state.cardIndex + 1;

    if (item == null) {
      return const Center(child: Text('لا توجد بطاقات متاحة حالياً'));
    }

    final isPassAndPlay = state.playStyle == BreakPlayStyle.passAndPlay;
    final firstChoiceLabel = isPassAndPlay ? 'اللاعب 1' : 'أنا';
    final secondChoiceLabel = isPassAndPlay ? 'اللاعب 2' : 'الشريك';

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(child: _buildProgressBar(currentNum, total)),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'خلط الأسئلة',
              onPressed: ctrl.shuffleDeck,
              icon: const Icon(Icons.shuffle, size: 20),
            ),
          ],
        ),
        if (state.completedRounds > 0) ...[
          const SizedBox(height: 6),
          _buildCompatibilityBar(state),
        ],
        const SizedBox(height: 10),
        if (state.phase == SecretRevealPhase.handoffToPartner)
          _buildHandoffShield(ctrl)
        else if (state.phase == SecretRevealPhase.waitingPartner)
          _buildWaitingPartnerCard(ctrl, item.prompt)
        else if (state.phase == SecretRevealPhase.revealed)
          _buildRevealedWhosLikelyCard(ctrl, state, item)
        else ...[
          if (!isPassAndPlay && ctrl.partnerHasAnsweredCurrent) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'شريكك صوّت بالفعل! اختر لتظهر النتيجة فوراً',
                style: TextStyle(fontSize: 12, color: Colors.greenAccent),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1D2647), Color(0xFF14182B)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.blueAccent.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              children: [
                Text(
                  isPassAndPlay
                      ? (state.phase == SecretRevealPhase.partnerAnswering
                          ? 'تصويت اللاعب 2 السري'
                          : 'تصويت اللاعب 1 السري')
                      : 'صوّت بسرعة',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF93C5FD),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  item.prompt,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    height: 1.45,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: const Color(0xFF7C3AED),
                  ),
                  onPressed: () =>
                      ctrl.submitWhosLikelyVote(WhosLikelyVote.me),
                  icon: const Icon(Icons.person),
                  label: Text(firstChoiceLabel,
                      style: const TextStyle(fontSize: 15)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: const Color(0xFFDB2777),
                  ),
                  onPressed: () =>
                      ctrl.submitWhosLikelyVote(WhosLikelyVote.partner),
                  icon: const Icon(Icons.favorite_border),
                  label: Text(secondChoiceLabel,
                      style: const TextStyle(fontSize: 15)),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildRevealedWhosLikelyCard(
    BreakGameController ctrl,
    BreakGameSessionState state,
    WhosLikelyItem item,
  ) {
    final isPassAndPlay = state.playStyle == BreakPlayStyle.passAndPlay;
    final hasPartner = state.partnerAnswer?.vote != null;
    final isMatch = hasPartner && ctrl.isCurrentRoundMatch;

    final myVoteLabel = isPassAndPlay
        ? (state.myAnswer?.vote == WhosLikelyVote.me ? 'اللاعب 1' : 'اللاعب 2')
        : (state.myAnswer?.displayText() ?? '—');
    final partnerVoteLabel = isPassAndPlay
        ? (state.partnerAnswer?.vote == WhosLikelyVote.me
            ? 'اللاعب 1'
            : 'اللاعب 2')
        : (state.partnerAnswer?.displayText(isPartnerPerspective: true) ?? '—');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasPartner)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isMatch
                  ? const Color(0xFF14532D)
                  : const Color(0xFF3B1D2E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isMatch ? Colors.greenAccent : Colors.pinkAccent,
              ),
            ),
            child: Text(
              isMatch
                  ? 'اتفقتوا على نفس الشخص! 🎯'
                  : 'كل واحد أشار للثاني! 😄',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          item.prompt,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        _answerTile(
          label: isPassAndPlay ? 'تصويت اللاعب 1' : 'تصويتك',
          value: myVoteLabel,
          accent: const Color(0xFFC084FC),
        ),
        if (hasPartner) ...[
          const SizedBox(height: 8),
          _answerTile(
            label: isPassAndPlay ? 'تصويت اللاعب 2' : 'تصويت الشريك',
            value: partnerVoteLabel,
            accent: const Color(0xFFF472B6),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _saveCurrent,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('حفظ في دفترنا'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: ctrl.nextCard,
                icon: const Icon(Icons.chevron_left, size: 18),
                label: const Text('التالي'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ===== 4. دفترنا =====
  Widget _buildNotebookView(BreakGameController ctrl) {
    final entries = ctrl.notebookEntries;
    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.menu_book_rounded,
                  size: 48, color: Colors.purpleAccent),
              const SizedBox(height: 12),
              const Text(
                'دفتركم لسا فاضي',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                'احفظوا البطاقات والإجابات اللي عجبتكم من الألعاب لتضل محفوظة هنا دائماً.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
              ),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () => setState(() => _showNotebook = false),
                icon: const Icon(Icons.style_outlined, size: 18),
                label: const Text('العودة للألعاب'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Row(
            children: [
              Text(
                'المحفوظات (${entries.length})',
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _confirmClearNotebook,
                icon: const Icon(Icons.delete_sweep_outlined,
                    size: 18, color: Colors.redAccent),
                label: const Text('مسح الكل',
                    style: TextStyle(color: Colors.redAccent, fontSize: 12)),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final e = entries[i];
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF16161F),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.purple.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            e.categoryLabel,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Color(0xFFD8B4FE),
                            ),
                          ),
                        ),
                        if (e.isMatch == true) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.verified,
                              size: 15, color: Colors.greenAccent),
                        ],
                        const Spacer(),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: 'حذف',
                          onPressed: () => ctrl.deleteNotebookEntry(e.id),
                          icon: const Icon(Icons.delete_outline,
                              size: 18, color: Colors.grey),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      e.prompt,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (e.myAnswer != null || e.partnerAnswer != null) ...[
                      const SizedBox(height: 8),
                      if (e.myAnswer != null)
                        Text(
                          'إجابتك: ${e.myAnswer}',
                          style: TextStyle(
                              fontSize: 12, color: Colors.purple.shade200),
                        ),
                      if (e.partnerAnswer != null)
                        Text(
                          'الشريك: ${e.partnerAnswer}',
                          style: TextStyle(
                              fontSize: 12, color: Colors.pink.shade200),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCompatibilityBar(BreakGameSessionState state) {
    final pct = state.compatibilityPercent ?? 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF1A172B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.favorite, size: 15, color: Color(0xFFF472B6)),
          const SizedBox(width: 6),
          Text(
            'التوافق في الجلسة: ${state.matchedRounds} من ${state.completedRounds} ($pct%)',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFFE9D5FF),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBar(int current, int total) {
    final progress = total == 0 ? 0.0 : (current / total).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'بطاقة $current من $total',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
            ),
            Text(
              '${(progress * 100).round()}%',
              style: const TextStyle(fontSize: 11, color: Color(0xFFC084FC)),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 5,
            backgroundColor: Colors.grey.shade800,
          ),
        ),
      ],
    );
  }

  Widget _answerTile({
    required String label,
    required String value,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF16161F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: accent,
            ),
          ),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 14)),
        ],
      ),
    );
  }
}
