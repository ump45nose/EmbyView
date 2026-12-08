import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_voice_field.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_vocab_page.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

const _kPaperBorder = Color(0xFFDEDAD0);
const _kPaperSubFill = Color(0xFFF0EEE6);
const _kWhite = Color(0xFFFFFFFF);
const _kClear = Color(0x00000000);
Color _w(double a) => Color.fromRGBO(255, 255, 255, a);

enum _DictTab { definition, sentence }

/// Floating TV word lookup modal (`p16`), voice lookup ("说单词") panel,
/// and solid full-screen in-player vocabulary notebook host.
/// Zero `BackdropFilter`, zero mouse `×` close button, zero legacy font methods.
class EvTvLearningOverlay extends StatefulWidget {
  const EvTvLearningOverlay({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvLearningOverlay> createState() => _EvTvLearningOverlayState();
}

class _EvTvLearningOverlayState extends State<EvTvLearningOverlay> {
  late EvTvLearningController _learn;
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_learn_overlay_scope');
  final _tabDefNode = FocusNode(debugLabel: 'ev_tv_learn_dict_tab_def');
  final _tabSentenceNode = FocusNode(debugLabel: 'ev_tv_learn_dict_tab_sentence');
  final _panelBtnNode = FocusNode(debugLabel: 'ev_tv_learn_dict_btn_panel');
  final _speakBtnNode = FocusNode(debugLabel: 'ev_tv_learn_card_speak');
  final _saveBtnNode = FocusNode(debugLabel: 'ev_tv_learn_card_save');
  final _aiBtnNode = FocusNode(debugLabel: 'ev_tv_learn_card_ai');
  final _voiceFieldNode = FocusNode(debugLabel: 'ev_tv_learn_voice_field');
  final _voiceTextCtrl = TextEditingController();

  _DictTab _tab = _DictTab.definition;
  bool _wasDictModal = false;
  bool _wasVoiceOpen = false;

  bool get _isDictModal {
    final s = widget.controller.surface.value;
    return s.kind == EvTvSurfaceKind.modal && s.modalKind == EvTvModalKind.dict;
  }

  @override
  void initState() {
    super.initState();
    _learn = EvTvLearningController.of(widget.controller)..attachHost();
    widget.controller.surface.addListener(_onSurfaceChanged);
    _learn.addListener(_onLearnChanged);
    _wasDictModal = _isDictModal;
    _wasVoiceOpen = _learn.voiceLookupOpen;
    if (_wasDictModal) {
      _ensureDictLookupIfReady();
      _scheduleFocusSave();
    }
  }

  @override
  void didUpdateWidget(EvTvLearningOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      old.controller.surface.removeListener(_onSurfaceChanged);
      _learn.removeListener(_onLearnChanged);
      _learn.detachHost();
      _learn = EvTvLearningController.of(widget.controller)..attachHost();
      widget.controller.surface.addListener(_onSurfaceChanged);
      _learn.addListener(_onLearnChanged);
      _wasDictModal = _isDictModal;
      _wasVoiceOpen = _learn.voiceLookupOpen;
      if (_wasDictModal) {
        _ensureDictLookupIfReady();
        _scheduleFocusSave();
      }
    }
  }

  void _onLearnChanged() {
    _ensureDictLookupIfReady();
    final nowVoice = _learn.voiceLookupOpen;
    if (nowVoice != _wasVoiceOpen) {
      _wasVoiceOpen = nowVoice;
      _onVoiceOpenChanged();
    }
  }

  void _onSurfaceChanged() {
    final nowDict = _isDictModal;
    if (nowDict && !_wasDictModal) {
      if (_tab != _DictTab.definition && mounted) setState(() => _tab = _DictTab.definition);
      _ensureDictLookupIfReady();
      _scheduleFocusSave();
    }
    _wasDictModal = nowDict;
  }

  void _ensureDictLookupIfReady() {
    if (!mounted || !_isDictModal || _learn.vocabOpen || _learn.state.hasLookupOpen) return;
    if (_learn.displayCue == null && _learn.state.cues.isEmpty) return;
    widget.controller.onPrepareDictModal?.call();
    _scheduleFocusSave();
  }

  void _scheduleFocusSave() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isDictModal || _learn.vocabOpen) return;
      if (_tab == _DictTab.definition && evTvFocusUsable(_saveBtnNode)) {
        _saveBtnNode.requestFocus();
      } else if (evTvFocusUsable(_tabDefNode)) {
        _tabDefNode.requestFocus();
      }
    });
  }

  void _onVoiceOpenChanged() {
    if (_learn.voiceLookupOpen) {
      _voiceTextCtrl.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _learn.voiceLookupOpen && evTvFocusUsable(_voiceFieldNode)) {
          _voiceFieldNode.requestFocus();
        }
      });
    }
  }

  void _selectTab(_DictTab next) {
    if (_tab == next) return;
    setState(() => _tab = next);
    _learn.logic.switchLookupTab(sentence: next == _DictTab.sentence);
  }

  void _focus(FocusNode node) { if (evTvFocusUsable(node)) node.requestFocus(); }

  @override
  void dispose() {
    if (!widget.controller.isDisposed) widget.controller.surface.removeListener(_onSurfaceChanged);
    if (!_learn.isDisposed) _learn.removeListener(_onLearnChanged);
    _learn.detachHost();
    for (final n in [_tabDefNode, _tabSentenceNode, _panelBtnNode, _speakBtnNode, _saveBtnNode, _aiBtnNode, _voiceFieldNode]) {
      n.dispose();
    }
    _voiceTextCtrl.dispose();
    _scope.dispose();
    super.dispose();
  }

  KeyEventResult _handleDictKey(KeyEvent e, {VoidCallback? onUp, VoidCallback? onDown, VoidCallback? onLeft, VoidCallback? onRight}) {
    if (e is KeyDownEvent || e is KeyRepeatEvent) widget.controller.reportActivity();
    final a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.back && e is KeyDownEvent) { widget.controller.back(); return KeyEventResult.handled; }
    if (a == EvTvAction.up) { onUp?.call(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { onDown?.call(); return KeyEventResult.handled; }
    if (a == EvTvAction.left) { onLeft?.call(); return KeyEventResult.handled; }
    if (a == EvTvAction.right) { onRight?.call(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.controller.surface, _learn]),
    builder: (ctx, _) {
      final st = _learn.state;
      if (_learn.vocabOpen) {
        final tokens = EvTvTokens.of(ctx);
        return Positioned.fill(
          child: ColoredBox(
            color: tokens.isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF0B0B0D),
            child: EvTvVocabPage(
              services: widget.controller.services, playerController: widget.controller, inPlayer: true,
              onBack: () => unawaited(_learn.closeVocab(resume: true)),
              onJumpToClip: (entry) {
                final sameFilm = entry.itemId == widget.controller.snapshot.value.target.itemId;
                unawaited(_learn.closeVocab(resume: sameFilm, clip: sameFilm ? entry : null).then((_) {
                  if (!sameFilm && ctx.mounted) evTvJumpToVocabClip(ctx, widget.controller, entry);
                }));
              },
            ),
          ),
        );
      }
      if (_learn.voiceLookupOpen) return _buildVoicePanel(ctx);
      if (!_isDictModal || !st.hasLookupOpen) return const SizedBox.shrink();
      return _buildDictModal(ctx, st);
    },
  );

  Widget _buildVoicePanel(BuildContext context) {
    final tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), isPaper = tokens.isPaper;
    return Positioned.fill(
      key: const Key('ev_tv_learn_voice_panel'),
      child: FocusScope(
        node: _scope, autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent &&
              EvTvGamepadMapper.resolveEvent(e, isEditingText: EvTvGamepadMapper.isTextInputFocused()) == EvTvAction.back) {
            _learn.closeVoiceLookup();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(fit: StackFit.expand, children: [
          Positioned(
            left: scale.dp(460), right: scale.dp(460), bottom: scale.dp(296),
            child: RepaintBoundary(
              child: Container(
                padding: EdgeInsets.all(scale.dp(24)),
                decoration: BoxDecoration(
                  color: tokens.solid, borderRadius: BorderRadius.circular(scale.dp(24)),
                  border: Border.all(color: isPaper ? _kPaperBorder : _w(0.14)),
                  boxShadow: [BoxShadow(color: Color.fromRGBO(0, 0, 0, isPaper ? 0.16 : 0.50), offset: Offset(0, scale.dp(12)), blurRadius: scale.dp(24))],
                ),
                child: EvTvVoiceTextField(
                  key: const Key('ev_tv_learn_voice_input'), voice: _learn.voice, controller: _voiceTextCtrl,
                  focusNode: _voiceFieldNode, label: '说单词查词', hintText: '说出要查的英文单词，按 ► 改用键盘',
                  localeId: _learn.state.foreignLanguageHint ?? 'en-US', autoStartVoice: true, autofocus: true,
                  onActivity: widget.controller.reportActivity, onSubmitted: (t) => unawaited(_learn.lookupSpokenWord(t)),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildDictModal(BuildContext context, LearningState st) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), isPaper = tokens.isPaper;
    return Positioned.fill(
      key: const Key('ev_tv_learn_word_overlay'),
      child: FocusScope(
        node: _scope, autofocus: true,
        child: Stack(fit: StackFit.expand, children: [
          Positioned(
            left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.dp(118), bottom: scale.dp(320),
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: scale.dp(820),
                child: RepaintBoundary(
                  child: Container(
                    key: const Key('ev_tv_learn_lookup_card'),
                    padding: EdgeInsets.symmetric(horizontal: scale.dp(30), vertical: scale.dp(24)),
                    decoration: BoxDecoration(
                      color: tokens.solid, borderRadius: BorderRadius.circular(scale.dp(26)),
                      border: Border.all(color: isPaper ? _kPaperBorder : _w(0.12)),
                      boxShadow: [BoxShadow(color: Color.fromRGBO(0, 0, 0, isPaper ? 0.16 : 0.52), offset: Offset(0, scale.dp(14)), blurRadius: scale.dp(28))],
                    ),
                    child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _buildTopBar(theme, tokens, scale, isPaper),
                        SizedBox(height: scale.dp(18)),
                        if (_tab == _DictTab.definition) _buildDefinitionBody(theme, tokens, scale, isPaper, st)
                        else _buildSentenceBody(theme, tokens, scale, isPaper, st),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildTopBar(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    Widget segBtn(Key key, FocusNode node, String label, _DictTab value, VoidCallback onLeft, VoidCallback onRight) {
      final sel = _tab == value;
      return EvTvFocusable(
        key: key, kind: EvTvFocusKind.tab, enableScale: false, focusNode: node, semanticLabel: label,
        onActivity: widget.controller.reportActivity, onSelect: () => _selectTab(value),
        onKeyEvent: (_, e) => _handleDictKey(e, onLeft: onLeft, onRight: onRight, onDown: () {
          if (_tab == _DictTab.definition) { _focus(_saveBtnNode); }
          else if (evTvFocusUsable(_aiBtnNode)) { _focus(_aiBtnNode); }
        }),
        builder: (_, focused) {
          final bg = focused ? tokens.focusBg : (sel ? (isPaper ? _kWhite : _w(0.18)) : _kClear);
          final fg = focused ? tokens.focusFg : (sel ? tokens.ink : (isPaper ? tokens.inkMuted : _w(0.72)));
          return AnimatedContainer(
            duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(48),
            padding: EdgeInsets.symmetric(horizontal: scale.dp(20)), alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(12))),
            child: Text(label, maxLines: 1, softWrap: false,
              style: theme.bodyStyle(scale.type.aux, fontWeight: (sel || focused) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.0)),
          );
        },
      );
    }

    return Row(children: [
      Container(
        padding: EdgeInsets.all(scale.dp(4)),
        decoration: BoxDecoration(
          color: isPaper ? _kPaperSubFill : _w(0.08),
          borderRadius: BorderRadius.circular(scale.dp(16)),
          border: Border.all(color: isPaper ? _kPaperBorder : _w(0.10)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          segBtn(const Key('ev_tv_learn_dict_tab_def'), _tabDefNode, '释义', _DictTab.definition, () {}, () => _focus(_tabSentenceNode)),
          SizedBox(width: scale.dp(4)),
          segBtn(const Key('ev_tv_learn_dict_tab_sentence'), _tabSentenceNode, '整句精讲', _DictTab.sentence, () => _focus(_tabDefNode), () => _focus(_panelBtnNode)),
        ]),
      ),
      const Spacer(),
      EvTvFocusable(
        key: const Key('ev_tv_learn_dict_btn_panel'), kind: EvTvFocusKind.button, enableScale: false,
        focusNode: _panelBtnNode, semanticLabel: '学习面板', onActivity: widget.controller.reportActivity,
        onSelect: () => widget.controller.open(const EvTvPlayerSurface.leftPanel()),
        onKeyEvent: (_, e) => _handleDictKey(e, onLeft: () => _focus(_tabSentenceNode), onRight: () {}, onDown: () {
          if (_tab == _DictTab.definition) { _focus(_saveBtnNode); }
          else if (evTvFocusUsable(_aiBtnNode)) { _focus(_aiBtnNode); }
        }),
        builder: (_, focused) => AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(48),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(18)), alignment: Alignment.center,
          decoration: BoxDecoration(color: focused ? tokens.focusBg : _kClear, borderRadius: BorderRadius.circular(999)),
          child: Text('学习面板', maxLines: 1, softWrap: false,
            style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: focused ? tokens.focusFg : (isPaper ? tokens.inkMuted : _w(0.80)), height: 1.0)),
        ),
      ),
    ]);
  }

  Widget _buildDefinitionBody(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, LearningState st) {
    final fast = st.wordResult?.isFastLocal == true ? st.wordResult : null;
    final ai = st.aiSupplement ?? (st.wordResult?.isFastLocal == false ? st.wordResult : null);
    final rawWord = st.selectedWord ?? '';
    final displayWord = fast?.lemma.isNotEmpty == true
        ? fast!.lemma
        : (ai?.lemma.isNotEmpty == true ? ai!.lemma : rawWord);
    final phonetic = fast?.phonetic.isNotEmpty == true ? fast!.phonetic : (ai?.phonetic ?? '');
    final partOfSpeech = fast?.partOfSpeech.isNotEmpty == true ? fast!.partOfSpeech : (ai?.partOfSpeech ?? '');
    final saved = _learn.logic.isWordSaved(displayWord, currentItemOnly: true);
    final matched = visibleExamTags(fast?.examTags ?? const [], st.focusTags);
    final examTags = matched.isNotEmpty ? matched : (fast?.examTags.take(4).toList() ?? const <ExamTag>[]);
    final dictMeaning = fast == null ? '' : <String>{fast.commonMeaning.trim(), fast.contextMeaning.trim()}.where((m) => m.isNotEmpty).join('；');
    final hasAi = ai != null && (ai.contextMeaning.trim().isNotEmpty || ai.collocations.isNotEmpty || ai.synonyms.isNotEmpty || ai.antonyms.isNotEmpty || ai.notes.trim().isNotEmpty);
    final showAiBtn = !st.aiSupplementLoading && (st.aiSupplementNote != null || !hasAi);
    final badgeBg = isPaper ? _kPaperSubFill : _w(0.08), badgeBorder = isPaper ? _kPaperBorder : _w(0.14);

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: scale.dp(12), runSpacing: scale.dp(6), children: [
          Text(displayWord, key: const Key('ev_tv_learn_card_word'), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.displayStyle(scale.display(48), color: tokens.ink, height: 1.1)),
          if (phonetic.isNotEmpty)
            Text(phonetic, key: const Key('ev_tv_learn_card_phonetic'),
              style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.62), height: 1.1)),
          if (partOfSpeech.isNotEmpty)
            Container(
              padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(4)),
              decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(scale.dp(8))),
              child: Text(partOfSpeech, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: tokens.ink, height: 1.0)),
            ),
        ])),
        SizedBox(width: scale.dp(12)),
        _actionPill(key: const Key('ev_tv_learn_card_btn_speak'), node: _speakBtnNode, theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
          icon: EvIcons.vol, label: '发音', primary: false, onPressed: () => unawaited(_learn.logic.speak(displayWord)),
          onKeyEvent: (_, e) => _handleDictKey(e, onLeft: () {}, onRight: () => _focus(_saveBtnNode), onUp: () => _focus(_tabDefNode), onDown: showAiBtn ? () => _focus(_aiBtnNode) : null)),
        SizedBox(width: scale.dp(10)),
        _actionPill(key: const Key('ev_tv_learn_card_btn_save'), node: _saveBtnNode, theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
          icon: saved ? EvIcons.star : EvIcons.plus, label: saved ? '移出生词本' : '加入生词本', primary: true,
          onPressed: () => unawaited(_learn.logic.saveCurrentWord()),
          onKeyEvent: (_, e) => _handleDictKey(e, onLeft: () => _focus(_speakBtnNode), onRight: () {}, onUp: () => _focus(_tabDefNode), onDown: showAiBtn ? () => _focus(_aiBtnNode) : null)),
      ]),
      if (examTags.isNotEmpty || (fast != null && (fast.collins > 0 || fast.oxford3000 || (fast.frequencyRank ?? 0) > 0 || fast.forms.isNotEmpty))) ...[
        SizedBox(height: scale.dp(12)),
        Wrap(spacing: scale.dp(8), runSpacing: scale.dp(8), children: [
          for (final t in examTags)
            _metaTag(theme, scale, t.label, fg: tokens.accent, bg: isPaper ? const Color(0xFFF5EAE4) : _kClear, border: tokens.accent.withValues(alpha: 0.72)),
          if (fast != null && fast.collins > 0)
            _metaTag(theme, scale, '柯林斯 ${'★' * fast.collins.clamp(1, 5)}', fg: isPaper ? tokens.inkMuted : _w(0.78), bg: badgeBg, border: badgeBorder),
          if (fast != null && fast.oxford3000)
            _metaTag(theme, scale, '牛津 3000', fg: isPaper ? tokens.inkMuted : _w(0.78), bg: badgeBg, border: badgeBorder),
          if (fast != null && (fast.frequencyRank ?? 0) > 0)
            _metaTag(theme, scale, '第 ${fast.frequencyRank} 位', fg: isPaper ? tokens.inkMuted : _w(0.78), bg: badgeBg, border: badgeBorder),
          if (fast != null && fast.forms.isNotEmpty)
            _metaTag(theme, scale, '词形 ${fast.forms.take(2).map((f) => f.label.isNotEmpty ? '${f.label} ${f.form}' : f.form).join(' · ')}',
              fg: isPaper ? tokens.inkMuted : _w(0.74), bg: badgeBg, border: badgeBorder),
        ]),
      ],
      SizedBox(height: scale.dp(16)),
      if (st.lookupLoading)
        Text('正在查词…', style: theme.bodyStyle(scale.type.body, color: isPaper ? tokens.inkMuted : _w(0.68)))
      else ...[
        if (dictMeaning.isNotEmpty)
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '常见释义：', style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w700, color: tokens.ink, height: 1.4)),
              TextSpan(text: partOfSpeech.isNotEmpty && !dictMeaning.startsWith(partOfSpeech) ? '$partOfSpeech $dictMeaning' : dictMeaning,
                style: theme.bodyStyle(scale.type.body, color: isPaper ? tokens.inkMuted : _w(0.88), height: 1.4)),
            ]),
            key: const Key('ev_tv_learn_card_meaning'), maxLines: 3, overflow: TextOverflow.ellipsis,
          )
        else if (st.lookupError != null && !st.aiSupplementLoading && !hasAi && st.aiSupplementNote == null)
          Text(st.lookupError!, key: const Key('ev_tv_learn_card_error'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.type.body, color: isPaper ? tokens.inkMuted : _w(0.76))),
        SizedBox(height: scale.dp(14)),
        _buildContextCard(theme, tokens, scale, isPaper, st, ai, hasAi),
      ],
    ]);
  }

  Widget _buildContextCard(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, LearningState st, WordLookupResult? ai, bool hasAi) {
    Widget dlRow(String label, String text) => Padding(
      padding: EdgeInsets.only(bottom: scale.dp(8)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: scale.dp(72), child: Text(label, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: tokens.accent, height: 1.38))),
        Expanded(child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.ink : _w(0.88), height: 1.38))),
      ]),
    );

    return Container(
      key: const Key('ev_tv_learn_card_ai_box'),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(16)),
      decoration: BoxDecoration(color: isPaper ? _kPaperSubFill : _w(0.06), borderRadius: BorderRadius.circular(scale.dp(18)), border: Border.all(color: isPaper ? _kPaperBorder : _w(0.08))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (st.aiSupplementLoading)
          Text('AI 语境讲解中…', key: const Key('ev_tv_learn_card_ai_loading'), style: theme.bodyStyle(scale.type.aux, color: tokens.accent, fontWeight: FontWeight.w500))
        else if (st.aiSupplementNote != null) ...[
          Text(st.aiSupplementNote!, key: const Key('ev_tv_learn_card_ai_error'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.type.aux, color: isPaper ? const Color(0xFFB53D2A) : const Color(0xFFFF9B8C), height: 1.35)),
          SizedBox(height: scale.dp(12)),
          _actionPill(key: const Key('ev_tv_learn_card_btn_ai'), node: _aiBtnNode, theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
            icon: EvIcons.refresh, label: '重试', primary: false, onPressed: () => unawaited(_learn.logic.requestAiExplain()),
            onKeyEvent: (_, e) => _handleDictKey(e, onUp: () => _focus(_saveBtnNode))),
        ] else if (hasAi && ai != null) ...[
          if (ai.contextMeaning.trim().isNotEmpty) dlRow('本句', ai.contextMeaning.trim()),
          if (ai.collocations.isNotEmpty) dlRow('搭配', ai.collocations.take(4).join(' · ')),
          if (ai.synonyms.isNotEmpty) dlRow('近义', ai.synonyms.take(4).join(' · ')),
          if (ai.antonyms.isNotEmpty) dlRow('反义', ai.antonyms.take(4).join(' · ')),
          if (ai.contextMeaning.trim().isEmpty && ai.notes.trim().isNotEmpty) dlRow('说明', ai.notes.trim()),
        ] else ...[
          if (st.selectedCue != null && st.selectedCue!.foreignText.trim().isNotEmpty) ...[
            dlRow('本句', st.selectedCue!.foreignText.trim()),
            if (st.selectedCue!.translation?.trim().isNotEmpty == true) dlRow('译文', st.selectedCue!.translation!.trim()),
          ],
          SizedBox(height: scale.dp(4)),
          _actionPill(key: const Key('ev_tv_learn_card_btn_ai'), node: _aiBtnNode, theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
            icon: EvIcons.spark, label: 'AI 语境讲解', primary: false, onPressed: () => unawaited(_learn.logic.requestAiExplain()),
            onKeyEvent: (_, e) => _handleDictKey(e, onUp: () => _focus(_saveBtnNode))),
        ],
      ]),
    );
  }

  Widget _buildSentenceBody(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, LearningState st) {
    final analysis = st.sentenceResult, cue = st.selectedCue, cueForeign = cue?.foreignText.trim() ?? '', cueZh = cue?.translation?.trim() ?? '';
    void triggerSentence() {
      if (cue != null) unawaited(_learn.logic.analyzeCueSentence(cue));
    }
    return Container(
      key: const Key('ev_tv_learn_card_sentence_box'),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(18)),
      decoration: BoxDecoration(color: isPaper ? _kPaperSubFill : _w(0.06), borderRadius: BorderRadius.circular(scale.dp(18)), border: Border.all(color: isPaper ? _kPaperBorder : _w(0.08))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (cueForeign.isNotEmpty) ...[
          Text(cueForeign, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: tokens.ink, height: 1.4)),
          if (cueZh.isNotEmpty) ...[SizedBox(height: scale.dp(6)), Text(cueZh, style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.76), height: 1.38))],
          SizedBox(height: scale.dp(14)),
        ],
        if (st.sentenceLoading)
          Text('正在拆解整句语法与地道表达…', key: const Key('ev_tv_learn_card_ai_loading'), style: theme.bodyStyle(scale.type.aux, color: tokens.accent, fontWeight: FontWeight.w500))
        else if (st.sentenceError != null) ...[
          Text(st.sentenceError!, key: const Key('ev_tv_learn_card_ai_error'), style: theme.bodyStyle(scale.type.aux, color: isPaper ? const Color(0xFFB53D2A) : const Color(0xFFFF9B8C), height: 1.38)),
          SizedBox(height: scale.dp(12)),
          _actionPill(key: const Key('ev_tv_learn_card_btn_ai'), node: _aiBtnNode, theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
            icon: EvIcons.refresh, label: '重试', primary: false, onPressed: triggerSentence,
            onKeyEvent: (_, e) => _handleDictKey(e, onUp: () => _focus(_tabSentenceNode))),
        ] else if (analysis != null) ...[
          if (analysis.structure.trim().isNotEmpty) ...[
            Text('语法结构', style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: tokens.accent)),
            SizedBox(height: scale.dp(4)),
            Text(analysis.structure.trim(), style: theme.bodyStyle(scale.type.body, color: tokens.ink, height: 1.42)),
          ],
          if (analysis.keyPhrases.isNotEmpty) ...[
            SizedBox(height: scale.dp(12)),
            Text('重点表达', style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: tokens.accent)),
            SizedBox(height: scale.dp(6)),
            for (final kp in analysis.keyPhrases.take(4))
              Padding(padding: EdgeInsets.only(bottom: scale.dp(4)),
                child: Text('${kp.phrase} · ${kp.meaning}', style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.ink : _w(0.88), height: 1.38))),
          ],
          if (analysis.notes.trim().isNotEmpty) ...[
            SizedBox(height: scale.dp(10)),
            Text(analysis.notes.trim(), style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.76), height: 1.38)),
          ],
        ] else
          _actionPill(key: const Key('ev_tv_learn_card_btn_ai'), node: _aiBtnNode, theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
            icon: EvIcons.spark, label: '生成整句精讲', primary: false, onPressed: triggerSentence,
            onKeyEvent: (_, e) => _handleDictKey(e, onUp: () => _focus(_tabSentenceNode))),
      ]),
    );
  }

  Widget _actionPill({
    required Key key, required FocusNode node, required EvTheme theme, required EvTvTokens tokens,
    required EvTvScale scale, required bool isPaper, required EvIconData icon, required String label,
    required bool primary, required VoidCallback onPressed, required FocusOnKeyEventCallback onKeyEvent,
  }) => EvTvFocusable(
    key: key, kind: EvTvFocusKind.button, enableScale: false, focusNode: node, semanticLabel: label,
    onActivity: widget.controller.reportActivity, onSelect: onPressed, onKeyEvent: onKeyEvent,
    builder: (_, focused) {
      final (bg, fg, border) = isPaper
          ? (focused ? (tokens.focusBg, tokens.focusFg, null) : primary ? (tokens.accent, _kWhite, null) : (_kWhite, tokens.ink, Border.all(color: _kPaperBorder)))
          : (focused ? (tokens.focusBg, tokens.focusFg, null) : primary ? (_w(0.18), _kWhite, Border.all(color: _w(0.28))) : (_w(0.12), _w(0.92), Border.all(color: _w(0.16))));
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(54),
        padding: EdgeInsets.symmetric(horizontal: scale.dp(20)),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: border, boxShadow: focused ? tokens.focusRing(scale) : null),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          EvIcon(icon, size: scale.type.icon(scale.type.aux), color: fg, forcePaper: isPaper),
          SizedBox(width: scale.dp(8)),
          Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
        ]),
      );
    },
  );

  Widget _metaTag(EvTheme theme, EvTvScale scale, String text, {required Color fg, required Color bg, required Color border}) => Container(
    padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(4)),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(8)), border: Border.all(color: border, width: math.max(1.0, scale.dp(1)))),
    child: Text(text, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: fg, height: 1.05)),
  );
}
