import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_button.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_voice_field.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_vocab_page.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

const _kCardAccent = Color(0xFFF3B48F);

/// TV word-selection bar, floating lookup card (`learnWord`), voice lookup
/// ("说单词"), and in-player vocab page host plugged into `learningOverlayBuilder`.
class EvTvLearningOverlay extends StatefulWidget {
  const EvTvLearningOverlay({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvLearningOverlay> createState() => _EvTvLearningOverlayState();
}

class _EvTvLearningOverlayState extends State<EvTvLearningOverlay> {
  late EvTvLearningController _learn;
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_learn_overlay_scope');
  final _wordStepNode = FocusNode(debugLabel: 'ev_tv_learn_word_step');
  final _speakBtnNode = FocusNode(debugLabel: 'ev_tv_learn_card_speak');
  final _saveBtnNode = FocusNode(debugLabel: 'ev_tv_learn_card_save');
  final _aiBtnNode = FocusNode(debugLabel: 'ev_tv_learn_card_ai');
  final _voiceBtnNode = FocusNode(debugLabel: 'ev_tv_learn_voice_word');
  final _voiceFieldNode = FocusNode(debugLabel: 'ev_tv_learn_voice_field');
  final _voiceTextCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _learn = EvTvLearningController.of(widget.controller)..attachHost();
    _learn.wordSelectActive.addListener(_onWordSelectChanged);
    _learn.voiceLookupOpen.addListener(_onVoiceOpenChanged);
    if (_learn.wordSelectActive.value) _onWordSelectChanged();
  }

  @override
  void didUpdateWidget(EvTvLearningOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      _learn.wordSelectActive.removeListener(_onWordSelectChanged);
      _learn.voiceLookupOpen.removeListener(_onVoiceOpenChanged);
      _learn.detachHost();
      _learn = EvTvLearningController.of(widget.controller)..attachHost();
      _learn.wordSelectActive.addListener(_onWordSelectChanged);
      _learn.voiceLookupOpen.addListener(_onVoiceOpenChanged);
    }
  }

  void _onWordSelectChanged() {
    if (!_learn.wordSelectActive.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _learn.wordSelectActive.value && !_learn.voiceLookupOpen.value && evTvFocusUsable(_wordStepNode)) {
        _wordStepNode.requestFocus();
      }
    });
  }

  void _onVoiceOpenChanged() {
    if (_learn.voiceLookupOpen.value) {
      _voiceTextCtrl.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _learn.voiceLookupOpen.value && evTvFocusUsable(_voiceFieldNode)) _voiceFieldNode.requestFocus();
      });
    } else if (_learn.wordSelectActive.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _learn.wordSelectActive.value && evTvFocusUsable(_saveBtnNode)) _saveBtnNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    if (!_learn.isDisposed) {
      _learn.wordSelectActive.removeListener(_onWordSelectChanged);
      _learn.voiceLookupOpen.removeListener(_onVoiceOpenChanged);
    }
    _learn.detachHost();
    for (final n in [_wordStepNode, _speakBtnNode, _saveBtnNode, _aiBtnNode, _voiceBtnNode, _voiceFieldNode]) { n.dispose(); }
    _voiceTextCtrl.dispose(); _scope.dispose();
    super.dispose();
  }

  KeyEventResult _wordStepKey(FocusNode _, KeyEvent e) {
    if (e is KeyDownEvent || e is KeyRepeatEvent) widget.controller.reportActivity();
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    return switch (a) {
      EvTvAction.left => (() { _learn.stepWord(-1); return KeyEventResult.handled; }()),
      EvTvAction.right => (() { if (!_learn.stepWord(1) && evTvFocusUsable(_voiceBtnNode)) _voiceBtnNode.requestFocus(); return KeyEventResult.handled; }()),
      EvTvAction.up || EvTvAction.select when e is KeyDownEvent => (() { if (evTvFocusUsable(_saveBtnNode)) _saveBtnNode.requestFocus(); return KeyEventResult.handled; }()),
      EvTvAction.down || EvTvAction.back when e is KeyDownEvent => (() { _learn.exitWordSelect(resume: true); return KeyEventResult.handled; }()),
      _ => KeyEventResult.ignored,
    };
  }

  KeyEventResult _cardBtnKey(int idx, KeyEvent e) {
    if (e is KeyDownEvent || e is KeyRepeatEvent) widget.controller.reportActivity();
    final nodes = [_speakBtnNode, _saveBtnNode, _aiBtnNode], a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.left && idx > 0 && evTvFocusUsable(nodes[idx - 1])) { nodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right && idx + 1 < nodes.length && evTvFocusUsable(nodes[idx + 1])) { nodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down && evTvFocusUsable(_wordStepNode)) { _wordStepNode.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { _learn.exitWordSelect(resume: true); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  KeyEventResult _voiceBtnKey(FocusNode _, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.left && evTvFocusUsable(_wordStepNode)) { _wordStepNode.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.up && evTvFocusUsable(_saveBtnNode)) { _saveBtnNode.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down || a == EvTvAction.back) { _learn.exitWordSelect(resume: true); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_learn.wordSelectActive, _learn.vocabOpen]),
    builder: (ctx, _) {
      if (_learn.vocabOpen.value) {
        return Positioned.fill(
          child: EvTvVocabPage(
            services: widget.controller.services, inPlayer: true,
            onBack: () => _learn.closeVocab(resume: true),
            onJumpToClip: (entry) {
              _learn.closeVocab(resume: false);
              evTvJumpToVocabClip(ctx, widget.controller, entry);
            },
          ),
        );
      }
      if (!_learn.wordSelectActive.value) return const SizedBox.shrink();
      return _buildWordSelectOverlay(ctx);
    },
  );

  Widget _buildWordSelectOverlay(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Positioned.fill(
      key: const Key('ev_tv_learn_word_overlay'),
      child: FocusScope(
        node: _scope, autofocus: true,
        child: Stack(fit: StackFit.expand, children: [
          Positioned(left: 0, right: 0, top: 0, bottom: scale.dp(448),
            child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () => _learn.exitWordSelect(resume: true),
              child: const SizedBox.expand())),
          Positioned(left: 0, top: 0, width: 1, height: 1, child: Focus(focusNode: _wordStepNode, onKeyEvent: _wordStepKey, child: const SizedBox.shrink())),
          ListenableBuilder(
            listenable: Listenable.merge([_learn.lookup, _learn.focusedWordIndex, _learn.vocabVersion]),
            builder: (_, _) {
              final st = _learn.lookup.value;
              if (st == null) return const SizedBox.shrink();
              final words = _learn.currentWordTokens();
              final frac = words.length <= 1 ? 0.5 : (_learn.focusedWordIndex.value / (words.length - 1)).clamp(0.0, 1.0);
              const cardWDu = 750.0;
              final leftDu = (280.0 + 1360.0 * frac - cardWDu / 2).clamp(96.0, 1920.0 - 96.0 - cardWDu);
              return Positioned(key: const Key('ev_tv_learn_lookup_pos'), left: scale.dp(leftDu), bottom: scale.dp(452), width: scale.dp(cardWDu),
                child: RepaintBoundary(child: _buildLookupCard(theme, scale, st)));
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _learn.voiceLookupOpen,
            builder: (_, open, _) => !open ? const SizedBox.shrink() : Positioned(
              key: const Key('ev_tv_learn_voice_panel'), left: scale.dp(360), right: scale.dp(360), bottom: scale.dp(140),
              child: RepaintBoundary(child: EvTvGlass(
                solid: true, borderRadius: BorderRadius.circular(scale.dp(22)), padding: EdgeInsets.all(scale.dp(18)),
                child: EvTvVoiceTextField(
                  key: const Key('ev_tv_learn_voice_input'), voice: _learn.voice, controller: _voiceTextCtrl, focusNode: _voiceFieldNode,
                  label: '说单词查词（英文）', hintText: '说出要查的英文单词，按 ▶ 改用键盘', localeId: 'en-US',
                  autoStartVoice: true, autofocus: true, onActivity: widget.controller.reportActivity,
                  onSubmitted: (text) => unawaited(_learn.lookupSpokenWord(text)),
                ),
              )),
            ),
          ),
          Positioned(left: scale.safeHorizontal, right: scale.safeHorizontal, bottom: scale.dp(54), child: _buildWordBar(theme, scale)),
        ]),
      ),
    );
  }

  Widget _buildLookupCard(EvTheme theme, EvTvScale scale, EvTvLearningLookupState st) {
    final saved = _learn.isWordSaved(st.displayWord), fast = st.fastResult, ai = st.aiResult;
    final tags = visibleExamTags(fast?.examTags ?? const [], _learn.focusTags);
    final dictMeaning = fast == null
        ? ''
        : <String>{fast.contextMeaning.trim(), fast.commonMeaning.trim()}.where((m) => m.isNotEmpty).join('；');
    final aiContext = ai?.contextMeaning.trim() ?? '', aiNotes = ai?.notes.trim() ?? '', cueText = st.cue?.foreignText.trim() ?? '';
    final cueTranslation = st.cue?.translation?.trim() ?? '';

    return EvTvGlass(
      key: const Key('ev_tv_learn_lookup_card'), solid: true, borderRadius: BorderRadius.circular(scale.dp(24)),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(34), vertical: scale.dp(26)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Flexible(child: Text(st.displayWord, key: const Key('ev_tv_learn_card_word'), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.displayStyle(scale.displayFont(42), color: const Color(0xFFFFFFFF)))),
          if (st.phonetic.isNotEmpty) ...[SizedBox(width: scale.dp(14)), Text(st.phonetic, key: const Key('ev_tv_learn_card_phonetic'), style: theme.bodyStyle(scale.bodyFont(23), color: const Color.fromRGBO(255, 255, 255, 0.56)))],
          if (st.partOfSpeech.isNotEmpty) ...[SizedBox(width: scale.dp(12)), Text(st.partOfSpeech, style: theme.bodyStyle(scale.auxFont(20), color: _kCardAccent, fontWeight: FontWeight.w600))],
        ]),
        if (tags.isNotEmpty || (fast != null && fast.collins > 0)) ...[
          SizedBox(height: scale.dp(10)),
          Wrap(spacing: scale.dp(8), runSpacing: scale.dp(6), children: [
            for (final t in tags) EvTvChip(label: t.label),
            if (fast != null && fast.collins > 0) EvTvChip(label: '柯林斯 ${'★' * fast.collins.clamp(1, 5)}'),
          ]),
        ],
        SizedBox(height: scale.dp(14)),
        if (st.loading) Text('正在查词…', style: theme.bodyStyle(scale.bodyFont(22), color: const Color.fromRGBO(255, 255, 255, 0.60)))
        else ...[
          if (dictMeaning.isNotEmpty)
            Text(dictMeaning, key: const Key('ev_tv_learn_card_meaning'), maxLines: 3, overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.bodyFont(23), color: const Color(0xFFF5F5F7), height: 1.45))
          else if (st.error != null && !st.aiLoading && ai == null && st.aiError == null)
            Text(st.error!, key: const Key('ev_tv_learn_card_error'), maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.bodyFont(22), color: const Color.fromRGBO(255, 255, 255, 0.68))),
          if (st.aiLoading) ...[SizedBox(height: scale.dp(10)), Text('AI 语境讲解中…', key: const Key('ev_tv_learn_card_ai_loading'), style: theme.bodyStyle(scale.auxFont(20), color: _kCardAccent))]
          else if (st.aiError != null) ...[
            SizedBox(height: scale.dp(10)),
            Text(st.aiError!, key: const Key('ev_tv_learn_card_ai_error'), maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.auxFont(19), color: dictMeaning.isNotEmpty ? const Color.fromRGBO(255, 196, 176, 0.85) : const Color(0xFFFF8E80))),
          ] else if (aiContext.isNotEmpty || aiNotes.isNotEmpty || st.sentenceAnalysis != null) ...[
            SizedBox(height: scale.dp(12)),
            Container(
              key: const Key('ev_tv_learn_card_ai_box'), padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(12)),
              decoration: BoxDecoration(color: const Color.fromRGBO(245, 245, 247, 0.08), borderRadius: BorderRadius.circular(scale.dp(14))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (aiContext.isNotEmpty) Text('语境释义：$aiContext', maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: _kCardAccent, height: 1.4)),
                if (aiNotes.isNotEmpty) ...[SizedBox(height: scale.dp(4)), Text(aiNotes, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(20), color: const Color.fromRGBO(255, 255, 255, 0.80), height: 1.4))],
                if (st.sentenceAnalysis?.structure.trim().isNotEmpty == true) ...[SizedBox(height: scale.dp(4)), Text('句式：${st.sentenceAnalysis!.structure.trim()}', maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.72), height: 1.35))],
              ]),
            ),
          ] else if (cueText.isNotEmpty) ...[
            SizedBox(height: scale.dp(12)),
            Container(padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(12)),
              decoration: BoxDecoration(color: const Color.fromRGBO(245, 245, 247, 0.07), borderRadius: BorderRadius.circular(scale.dp(14))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(cueText, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(20), color: const Color.fromRGBO(255, 255, 255, 0.80), height: 1.4)),
                if (cueTranslation.isNotEmpty) ...[
                  SizedBox(height: scale.dp(4)),
                  Text(cueTranslation, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.62), height: 1.35)),
                ],
              ])),
          ],
        ],
        SizedBox(height: scale.dp(20)),
        Row(children: [
          EvTvButton.secondary(key: const Key('ev_tv_learn_card_btn_speak'), focusNode: _speakBtnNode, icon: EvIcons.vol, label: '发音',
            onActivity: widget.controller.reportActivity, onKeyEvent: (_, e) => _cardBtnKey(0, e), onPressed: () => unawaited(_learn.speakWord(st.displayWord))),
          SizedBox(width: scale.dp(12)),
          EvTvButton.primary(key: const Key('ev_tv_learn_card_btn_save'), focusNode: _saveBtnNode, icon: saved ? EvIcons.check : EvIcons.plus,
            label: saved ? '已在生词本' : '加入生词本', onActivity: widget.controller.reportActivity, onKeyEvent: (_, e) => _cardBtnKey(1, e),
            onPressed: () => unawaited(_learn.toggleSaveCurrentWord())),
          SizedBox(width: scale.dp(12)),
          EvTvButton.secondary(key: const Key('ev_tv_learn_card_btn_ai'), focusNode: _aiBtnNode, icon: EvIcons.spark,
            label: st.aiLoading ? '讲解中…' : 'AI 讲解', onActivity: widget.controller.reportActivity, onKeyEvent: (_, e) => _cardBtnKey(2, e),
            onPressed: st.aiLoading ? null : () => unawaited(_learn.requestAiExplain())),
        ]),
      ]),
    );
  }

  Widget _buildWordBar(EvTheme theme, EvTvScale scale) => Row(
    key: const Key('ev_tv_learn_word_bar'), mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final (cap, txt) in [('◀ ▶', '换单词'), ('▲', '到查词卡'), ('返回', '回到整句继续播放')]) ...[
        EvTvKeyCap(label: cap), SizedBox(width: scale.dp(8)),
        Text(txt, style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.72))), SizedBox(width: scale.dp(24)),
      ],
      EvTvButton.secondary(key: const Key('ev_tv_learn_voice_word_btn'), focusNode: _voiceBtnNode, icon: EvIcons.mic, label: '说单词',
        onActivity: widget.controller.reportActivity, onKeyEvent: _voiceBtnKey, onPressed: _learn.openVoiceLookup),
    ],
  );
}
