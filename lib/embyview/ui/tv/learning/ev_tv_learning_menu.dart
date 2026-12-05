import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kPaperBorder = Color(0xFFE8E6DC);
const _kPaperSubFill = Color(0xFFF0EEE6);
const _kPaperClearMuted = Color(0xFF66655F);
const _kWhite = Color(0xFFFFFFFF);
const _kClear = Color(0x00000000);
Color _w(double a) => Color.fromRGBO(255, 255, 255, a);

enum _LeftLearnTab { dialogue, vocab }

/// Legacy compatibility stub retained for callers referencing [EvTvLearningMenuContent].
class EvTvLearningMenuContent extends StatelessWidget {
  const EvTvLearningMenuContent({super.key, required this.controller, required this.onDismiss});
  final EvTvPlayerController controller;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Left-side TV Foreign Language Learning floating panel (`p13`, `p14`, `672 du` wide).
/// High-opacity solid surface (`EvTvTokens.solid`), zero `BackdropFilter`,
/// full Paper dark-ink focus (`#141413` / `#FAF9F5`), and horizontal edge clamping.
class EvTvLeftLearningPanel extends StatefulWidget {
  const EvTvLeftLearningPanel({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvLeftLearningPanel> createState() => _EvTvLeftLearningPanelState();
}

class _EvTvLeftLearningPanelState extends State<EvTvLeftLearningPanel> with SingleTickerProviderStateMixin {
  late EvTvLearningController _learn;
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_left_panel_scope');
  final _toggleFocus = FocusNode(debugLabel: 'ev_tv_left_learn_toggle');
  final _maskNodes = [
    FocusNode(debugLabel: 'ev_tv_left_mask_bilingual'),
    FocusNode(debugLabel: 'ev_tv_left_mask_foreignOnly'),
    FocusNode(debugLabel: 'ev_tv_left_mask_blind'),
  ];
  final _chipNodes = [
    FocusNode(debugLabel: 'ev_tv_left_chip_repeat'),
    FocusNode(debugLabel: 'ev_tv_left_chip_autopause'),
    FocusNode(debugLabel: 'ev_tv_left_chip_lookup_pause'),
  ];
  final _dlgTabFocus = FocusNode(debugLabel: 'ev_tv_left_tab_dlg');
  final _vocabTabFocus = FocusNode(debugLabel: 'ev_tv_left_tab_vocab');
  final _followFocus = FocusNode(debugLabel: 'ev_tv_left_follow_toggle');
  final _voiceBtnFocus = FocusNode(debugLabel: 'ev_tv_left_dlg_voice_btn');
  final _inputFocus = FocusNode(debugLabel: 'ev_tv_left_dlg_input');
  final _clearBtnFocus = FocusNode(debugLabel: 'ev_tv_left_dlg_clear_btn');
  final _chooseSubsFocus = FocusNode(debugLabel: 'ev_tv_left_btn_choose_subs');
  final _onlineSubsFocus = FocusNode(debugLabel: 'ev_tv_left_btn_online_subs');
  final _vocabAllFocus = FocusNode(debugLabel: 'ev_tv_left_vocab_all_btn');

  final List<FocusNode> _cueNodes = [];
  final List<FocusNode> _vocabNodes = [];
  final _queryCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  late final _anim = AnimationController(vsync: this, duration: EvDurations.normal);
  late final _curve = CurvedAnimation(parent: _anim, curve: EvCurves.out);
  bool _animating = true;

  _LeftLearnTab _tab = _LeftLearnTab.dialogue;
  bool _follow = true;
  bool _voiceListening = false;
  int _lastWindowStart = 0;
  int? _frozenWindowStart;
  StreamSubscription<VoiceSnapshot>? _voiceSub;
  int? _voiceRev;

  @override
  void initState() {
    super.initState();
    _learn = EvTvLearningController.of(widget.controller)..attachHost();
    final qaCase = EvTvQa.current.value?.launch.caseId;
    if (qaCase == 'p13-left-learn-cinema' || qaCase == 'p14-left-learn-paper') {
      _learn.setSingleRepeat(true, announce: false);
    }
    _queryCtrl.addListener(_onQueryChanged);
    _anim.addStatusListener(_onAnimStatus);
    _anim.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && evTvFocusUsable(_toggleFocus)) _toggleFocus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(EvTvLeftLearningPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _learn.detachHost();
      _learn = EvTvLearningController.of(widget.controller)..attachHost();
    }
  }

  void _onAnimStatus(AnimationStatus status) {
    if (mounted && status == AnimationStatus.completed && _animating) {
      setState(() => _animating = false);
    }
  }

  void _onQueryChanged() {
    if (!mounted) return;
    _frozenWindowStart = null;
    setState(() {});
  }

  @override
  void dispose() {
    _stopVoice();
    _queryCtrl.removeListener(_onQueryChanged);
    _queryCtrl.dispose();
    _scrollCtrl.dispose();
    _anim.removeStatusListener(_onAnimStatus);
    _curve.dispose();
    _anim.dispose();
    _learn.detachHost();
    for (final n in [
      _toggleFocus, ..._maskNodes, ..._chipNodes,
      _dlgTabFocus, _vocabTabFocus, _followFocus,
      _voiceBtnFocus, _inputFocus, _clearBtnFocus,
      _chooseSubsFocus, _onlineSubsFocus, _vocabAllFocus,
      ..._cueNodes, ..._vocabNodes,
    ]) {
      n.dispose();
    }
    _scope.dispose();
    super.dispose();
  }

  void _focus(FocusNode node) {
    if (evTvFocusUsable(node)) node.requestFocus();
  }

  void _focusActiveMask() {
    final idx = switch (_learn.maskMode.value) {
      LearningMaskMode.bilingual => 0,
      LearningMaskMode.foreignOnly => 1,
      LearningMaskMode.blind => 2,
    };
    _focus(_maskNodes[idx]);
  }

  void _focusActiveSubTab() => _focus(_tab == _LeftLearnTab.dialogue ? _dlgTabFocus : _vocabTabFocus);

  void _focusLowerContent() {
    if (_tab == _LeftLearnTab.dialogue) {
      if (_learn.cues.value.isEmpty) {
        _focus(_chooseSubsFocus);
      } else {
        _focus(_voiceBtnFocus);
      }
      return;
    }
    if (_vocabNodes.isNotEmpty) {
      _focus(_vocabNodes.first);
    } else {
      _focus(_vocabAllFocus);
    }
  }

  KeyEventResult _handleKey(
    KeyEvent e, {
    VoidCallback? onUp,
    VoidCallback? onDown,
    VoidCallback? onLeft,
    VoidCallback? onRight,
    bool clampHorizontal = true,
  }) {
    if (e is KeyDownEvent || e is KeyRepeatEvent) widget.controller.reportActivity();
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.back && e is KeyDownEvent) {
      widget.controller.back();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up) {
      onUp?.call();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      onDown?.call();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left) {
      onLeft?.call();
      return clampHorizontal ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (a == EvTvAction.right) {
      onRight?.call();
      return clampHorizontal ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _toggleVoiceSearch() async {
    final voice = _learn.voice;
    if (voice == null) {
      widget.controller.showToast('当前设备不支持语音搜索', icon: EvIcons.warn);
      return;
    }
    if (_voiceListening) {
      _stopVoice();
      return;
    }
    _voiceListening = true;
    _voiceRev = voice.snapshot.revision;
    if (mounted) setState(() {});
    _voiceSub = voice.changes.listen((snap) {
      if (!mounted || snap.revision == _voiceRev) return;
      _voiceRev = snap.revision;
      final spoken = (snap.finalText ?? snap.partialText).trim();
      if (spoken.isNotEmpty) {
        _queryCtrl.text = spoken;
      }
      if (snap.phase != VoicePhase.listening) {
        _stopVoice(cancelVoice: false);
      }
    });
    try {
      await voice.start(localeId: _learn.foreignLanguageHint ?? 'en-US');
    } catch (_) {
      _stopVoice(cancelVoice: false);
    }
  }

  void _stopVoice({bool cancelVoice = true}) {
    unawaited(_voiceSub?.cancel());
    _voiceSub = null;
    if (cancelVoice && _voiceListening) {
      unawaited(_learn.voice?.stop().catchError((_) {}));
    }
    if (_voiceListening) {
      _voiceListening = false;
      if (mounted) setState(() {});
    }
  }

  Widget _txt(
    EvTheme theme,
    double size,
    String text, {
    required Color color,
    FontWeight weight = FontWeight.w400,
    double? height,
    int? maxLines = 1,
    bool ellipsis = false,
    bool softWrap = true,
    bool tabular = false,
    Key? key,
  }) {
    var st = theme.bodyStyle(size, fontWeight: weight, color: color, height: height);
    if (tabular) st = st.copyWith(fontFeatures: _kTabular);
    return Text(
      text,
      key: key,
      maxLines: maxLines,
      softWrap: softWrap,
      overflow: ellipsis ? TextOverflow.ellipsis : null,
      style: st,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final isPaper = tokens.isPaper;
    final radius = scale.dp(42);
    final panelBorder = isPaper ? const Color(0xFFDEDAD0) : _w(0.10);

    final panelBody = RepaintBoundary(
      child: DecoratedBox(
        key: const Key('ev_tv_left_panel'),
        decoration: BoxDecoration(
          color: tokens.solid,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: panelBorder, width: 1),
          boxShadow: [
            BoxShadow(
              color: Color.fromRGBO(0, 0, 0, isPaper ? 0.14 : 0.45),
              offset: Offset(0, scale.dp(12)),
              blurRadius: scale.dp(24),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: FocusScope(
            node: _scope,
            autofocus: true,
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.controller.learningMode,
                widget.controller.metaSnapshot,
                _learn.maskMode,
                _learn.singleRepeatEnabled,
                _learn.loopingCueId,
                _learn.autoPause,
                _learn.pauseOnLookup,
                _learn.cues,
                _learn.activeCueIndex,
                _learn.vocabVersion,
              ]),
              builder: (ctx, _) => Padding(
                padding: EdgeInsets.fromLTRB(scale.dp(24), scale.dp(24), scale.dp(24), scale.dp(20)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(theme, tokens, scale, isPaper),
                    SizedBox(height: scale.dp(16)),
                    _buildBanner(theme, tokens, scale, isPaper),
                    SizedBox(height: scale.dp(14)),
                    _buildMaskSegment(theme, tokens, scale, isPaper),
                    SizedBox(height: scale.dp(12)),
                    _buildToggleChips(theme, tokens, scale, isPaper),
                    SizedBox(height: scale.dp(16)),
                    _buildSubTabs(theme, tokens, scale, isPaper),
                    SizedBox(height: scale.dp(12)),
                    Expanded(
                      child: _tab == _LeftLearnTab.dialogue
                          ? _buildDialogueTab(theme, tokens, scale, isPaper)
                          : _buildVocabTab(theme, tokens, scale, isPaper),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Positioned(
      key: const Key('ev_tv_left_panel_pos'),
      left: scale.dp(28),
      top: scale.dp(24),
      bottom: scale.dp(24),
      width: scale.dp(EvTvPlayerController.kLeftPanelWidthDu),
      child: !_animating
          ? panelBody
          : AnimatedBuilder(
              animation: _anim,
              builder: (_, child) => Transform.translate(
                offset: Offset(-scale.dp(40) * (1.0 - _curve.value), 0),
                child: child,
              ),
              child: panelBody,
            ),
    );
  }

  Widget _buildHeader(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) => Row(
    children: [
      EvIcon(EvIcons.book, size: scale.dp(30), color: isPaper ? tokens.accent : tokens.ink, forcePaper: isPaper),
      SizedBox(width: scale.dp(12)),
      Expanded(
        child: Text(
          '外语学习',
          key: const Key('ev_tv_left_panel_title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.1),
        ),
      ),
    ],
  );

  Widget _buildBanner(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    final inLearn = widget.controller.learningMode.value;
    final bg = isPaper ? const Color(0xFFF5F3EC) : _w(0.06);
    final border = isPaper ? _kPaperBorder : _w(0.14);
    final text = inLearn ? '已开启 · ◄ ► 换句  ▲ 查词  菜单键更多' : '开启学习模式，逐词查词与盲听';
    return Container(
      key: const Key('ev_tv_left_learn_banner'),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(12)),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(scale.dp(20)),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          EvIcon(EvIcons.book, size: scale.dp(24), color: isPaper ? tokens.accent : _w(0.76), forcePaper: isPaper),
          SizedBox(width: scale.dp(12)),
          Expanded(
            child: _txt(
              theme,
              scale.type.aux,
              text,
              color: isPaper ? tokens.ink : _w(0.92),
              weight: FontWeight.w500,
              maxLines: 2,
              height: 1.25,
            ),
          ),
          SizedBox(width: scale.dp(12)),
          EvTvFocusable(
            key: const Key('ev_tv_left_learn_toggle'),
            kind: EvTvFocusKind.button,
            enableScale: false,
            focusNode: _toggleFocus,
            semanticLabel: inLearn ? '退出外语学习' : '开启外语学习',
            onActivity: widget.controller.reportActivity,
            onSelect: () => widget.controller.setLearningMode(!inLearn),
            onKeyEvent: (_, e) => _handleKey(e, onDown: _focusActiveMask),
            builder: (_, focused) {
              final (btnBg, btnFg, btnBorder) = isPaper
                  ? (focused
                      ? (tokens.focusBg, tokens.focusFg, null)
                      : inLearn
                          ? (_kWhite, tokens.ink, Border.all(color: _kPaperBorder))
                          : (tokens.accent, _kWhite, null))
                  : (focused
                      ? (_w(0.20), _kWhite, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                      : inLearn
                          ? (_w(0.12), _kWhite, Border.all(color: _w(0.22)))
                          : (_kWhite, const Color(0xFF0B0B0D), null));
              return AnimatedContainer(
                duration: EvDurations.fast,
                curve: EvCurves.out,
                height: scale.dp(50),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(20)),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: btnBg,
                  borderRadius: BorderRadius.circular(999),
                  border: btnBorder,
                ),
                child: _txt(theme, scale.type.aux, inLearn ? '退出' : '开启',
                    color: btnFg, weight: FontWeight.w600, height: 1.0, softWrap: false),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMaskSegment(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    const modes = [
      (LearningMaskMode.bilingual, '双语显示', 'ev_tv_left_mask_bilingual'),
      (LearningMaskMode.foreignOnly, '仅外语', 'ev_tv_left_mask_foreignOnly'),
      (LearningMaskMode.blind, '盲听', 'ev_tv_left_mask_blind'),
    ];
    final cur = _learn.maskMode.value;
    return Container(
      key: const Key('ev_tv_left_learn_mask_seg'),
      padding: EdgeInsets.all(scale.dp(5)),
      decoration: BoxDecoration(
        color: isPaper ? _kPaperSubFill : _w(0.08),
        borderRadius: BorderRadius.circular(scale.dp(18)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < modes.length; i++) ...[
            if (i > 0) SizedBox(width: scale.dp(4)),
            Expanded(
              child: EvTvFocusable(
                key: Key(modes[i].$3),
                kind: EvTvFocusKind.tab,
                enableScale: false,
                focusNode: _maskNodes[i],
                semanticLabel: modes[i].$2,
                onActivity: widget.controller.reportActivity,
                onSelect: () => _learn.setMaskMode(modes[i].$1),
                onKeyEvent: (_, e) => _handleKey(
                  e,
                  onUp: () => _focus(_toggleFocus),
                  onDown: () => _focus(_chipNodes[0]),
                  onLeft: () { if (i > 0) _focus(_maskNodes[i - 1]); },
                  onRight: () { if (i + 1 < modes.length) _focus(_maskNodes[i + 1]); },
                ),
                builder: (_, focused) {
                  final active = cur == modes[i].$1;
                  final (bg, fg, border) = isPaper
                      ? (focused
                          ? (tokens.focusBg, tokens.focusFg, null)
                          : active
                              ? (_kWhite, tokens.ink, Border.all(color: _kPaperBorder))
                              : (_kClear, tokens.inkMuted, null))
                      : (focused
                          ? (_w(0.22), _kWhite, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                          : active
                              ? (_w(0.18), _kWhite, null)
                              : (_kClear, _w(0.68), null));
                  return AnimatedContainer(
                    duration: EvDurations.fast,
                    curve: EvCurves.out,
                    height: scale.dp(48),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(scale.dp(14)),
                      border: border,
                    ),
                    child: _txt(
                      theme,
                      scale.type.aux,
                      modes[i].$2,
                      color: fg,
                      weight: (active || focused) ? FontWeight.w600 : FontWeight.w500,
                      height: 1.05,
                      softWrap: false,
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildToggleChips(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    final repeating = _learn.singleRepeatEnabled.value || _learn.loopingCueId.value != null;
    final specs = [
      ('ev_tv_left_chip_repeat', EvIcons.repeat, '单句复读', repeating, _learn.toggleSingleRepeat),
      ('ev_tv_left_chip_autopause', EvTvPlayerIcons.stopEnd, '句末暂停', _learn.autoPause.value, _learn.toggleAutoPause),
      ('ev_tv_left_chip_lookup_pause', EvIcons.search, '查词暂停', _learn.pauseOnLookup.value, _learn.togglePauseOnLookup),
    ];
    return Row(
      key: const Key('ev_tv_left_learn_chips'),
      children: [
        for (var i = 0; i < specs.length; i++) ...[
          if (i > 0) SizedBox(width: scale.dp(10)),
          Expanded(
            child: EvTvFocusable(
              key: Key(specs[i].$1),
              kind: EvTvFocusKind.button,
              enableScale: false,
              focusNode: _chipNodes[i],
              semanticLabel: specs[i].$3,
              onActivity: widget.controller.reportActivity,
              onSelect: specs[i].$5,
              onKeyEvent: (_, e) => _handleKey(
                e,
                onUp: _focusActiveMask,
                onDown: _focusActiveSubTab,
                onLeft: () { if (i > 0) _focus(_chipNodes[i - 1]); },
                onRight: () { if (i + 1 < specs.length) _focus(_chipNodes[i + 1]); },
              ),
              builder: (_, focused) {
                final on = specs[i].$4;
                final (bg, fg, border) = isPaper
                    ? (focused
                        ? (tokens.focusBg, tokens.focusFg, null)
                        : on
                            ? (tokens.accent, _kWhite, null)
                            : (_kWhite, tokens.ink, Border.all(color: _kPaperBorder)))
                    : (focused
                        ? (on ? _kWhite : _w(0.20), on ? const Color(0xFF0B0B0D) : _kWhite,
                            Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                        : on
                            ? (_kWhite, const Color(0xFF0B0B0D), null)
                            : (_w(0.10), _w(0.86), null));
                return AnimatedContainer(
                  duration: EvDurations.fast,
                  curve: EvCurves.out,
                  height: scale.dp(52),
                  padding: EdgeInsets.symmetric(horizontal: scale.dp(10)),
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: border),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      EvIcon(specs[i].$2, size: scale.dp(20), color: fg, forcePaper: false),
                      SizedBox(width: scale.dp(6)),
                      Flexible(
                        child: _txt(
                          theme,
                          scale.type.aux,
                          specs[i].$3,
                          color: fg,
                          weight: (on || focused) ? FontWeight.w600 : FontWeight.w500,
                          height: 1.05,
                          ellipsis: true,
                          softWrap: false,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSubTabs(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    final cueCount = _learn.cues.value.length;
    final itemId = widget.controller.snapshot.value.target.itemId;
    final vocabCount = _learn.vocab.where((v) => v.itemId == itemId).length;
    final divider = isPaper ? _kPaperBorder : _w(0.12);

    Widget tabBtn(Key key, FocusNode node, String label, _LeftLearnTab target, int pos) {
      final active = _tab == target;
      return EvTvFocusable(
        key: key,
        kind: EvTvFocusKind.tab,
        enableScale: false,
        focusNode: node,
        semanticLabel: label,
        onActivity: widget.controller.reportActivity,
        onSelect: () => setState(() => _tab = target),
        onKeyEvent: (_, e) => _handleKey(
          e,
          onUp: () => _focus(_chipNodes[0]),
          onDown: _focusLowerContent,
          onLeft: () { if (pos == 1) _focus(_dlgTabFocus); },
          onRight: () => _focus(pos == 0 ? _vocabTabFocus : _followFocus),
        ),
        builder: (_, focused) {
          final bg = focused ? (isPaper ? tokens.focusBg : _w(0.16)) : _kClear;
          final fg = focused
              ? (isPaper ? tokens.focusFg : _kWhite)
              : (active ? tokens.ink : (isPaper ? tokens.inkMuted : _w(0.62)));
          final underline = active && !focused ? (isPaper ? tokens.accent : _kWhite) : _kClear;
          return Container(
            padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(8)),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: focused ? BorderRadius.circular(scale.dp(10)) : null,
              border: focused
                  ? (isPaper ? null : Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                  : Border(bottom: BorderSide(color: underline, width: scale.dp(3))),
            ),
            child: _txt(theme, scale.type.aux, label,
                color: fg, weight: (active || focused) ? FontWeight.w600 : FontWeight.w500, height: 1.1, softWrap: false),
          );
        },
      );
    }

    return Container(
      key: const Key('ev_tv_left_learn_subtabs'),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: divider))),
      child: Row(
        children: [
          tabBtn(const Key('ev_tv_left_tab_dlg'), _dlgTabFocus, '全片对白 ($cueCount)', _LeftLearnTab.dialogue, 0),
          SizedBox(width: scale.dp(8)),
          tabBtn(const Key('ev_tv_left_tab_vocab'), _vocabTabFocus, '本片生词 ($vocabCount)', _LeftLearnTab.vocab, 1),
          const Spacer(),
          EvTvFocusable(
            key: const Key('ev_tv_left_follow_toggle'),
            kind: EvTvFocusKind.button,
            enableScale: false,
            focusNode: _followFocus,
            semanticLabel: _follow ? '跟随' : '未跟随',
            onActivity: widget.controller.reportActivity,
            onSelect: () => setState(() {
              _follow = !_follow;
              if (_follow) _frozenWindowStart = null;
            }),
            onKeyEvent: (_, e) => _handleKey(
              e,
              onUp: () => _focus(_chipNodes[2]),
              onDown: _focusLowerContent,
              onLeft: () => _focus(_vocabTabFocus),
            ),
            builder: (_, focused) {
              final bg = focused ? (isPaper ? tokens.focusBg : _w(0.18)) : _kClear;
              final fg = focused
                  ? (isPaper ? tokens.focusFg : _kWhite)
                  : (_follow ? (isPaper ? tokens.accent : tokens.ink) : (isPaper ? tokens.inkMuted : _w(0.55)));
              return Container(
                padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(8)),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(scale.dp(10)),
                  border: focused && !isPaper ? Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))) : null,
                ),
                child: _txt(theme, scale.type.aux, _follow ? '跟随' : '未跟随',
                    color: fg, weight: FontWeight.w600, height: 1.1, softWrap: false),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDialogueTab(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    final allCues = _learn.cues.value;
    if (allCues.isEmpty) {
      evTvResizeFocusNodes(_cueNodes, 0, 'ev_tv_left_cue');
      _frozenWindowStart = null;
      return _buildNoDialogueEmpty(theme, tokens, scale, isPaper);
    }

    final q = _queryCtrl.text.trim();
    final qLow = q.toLowerCase();
    final filtered = qLow.isEmpty
        ? allCues
        : [
            for (final c in allCues)
              if (c.foreignText.toLowerCase().contains(qLow) ||
                  (c.translation?.toLowerCase().contains(qLow) ?? false))
                c,
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSearchBar(theme, tokens, scale, isPaper, hasItems: filtered.isNotEmpty),
        SizedBox(height: scale.dp(12)),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: _txt(
                    theme,
                    scale.type.body,
                    '没有匹配「$q」的台词',
                    key: const Key('ev_tv_left_dlg_nomatch'),
                    color: isPaper ? tokens.inkMuted : _w(0.62),
                    maxLines: 2,
                  ),
                )
              : _buildDialogueList(theme, tokens, scale, isPaper, filtered),
        ),
      ],
    );
  }

  Widget _buildNoDialogueEmpty(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    Widget actionBtn(
      Key key,
      FocusNode node,
      String label, {
      EvIconData? icon,
      required bool primary,
      required VoidCallback onSelect,
      VoidCallback? onLeft,
      VoidCallback? onRight,
    }) => Expanded(
      child: EvTvFocusable(
        key: key,
        kind: EvTvFocusKind.button,
        enableScale: false,
        focusNode: node,
        semanticLabel: label,
        onActivity: widget.controller.reportActivity,
        onSelect: onSelect,
        onKeyEvent: (_, e) => _handleKey(e, onUp: _focusActiveSubTab, onLeft: onLeft, onRight: onRight),
        builder: (_, focused) {
          final (bg, fg, border) = isPaper
              ? (focused
                  ? (tokens.focusBg, tokens.focusFg, null)
                  : primary
                      ? (tokens.accent, _kWhite, null)
                      : (_kWhite, tokens.ink, Border.all(color: _kPaperBorder)))
              : (focused
                  ? (tokens.focusBg, tokens.focusFg, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                  : primary
                      ? (_kWhite, const Color(0xFF0B0B0D), null)
                      : (_w(0.12), _kWhite, null));
          return Container(
            height: scale.dp(56),
            padding: EdgeInsets.symmetric(horizontal: scale.dp(12)),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: border),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  EvIcon(icon, size: scale.dp(20), color: fg, forcePaper: false),
                  SizedBox(width: scale.dp(6)),
                ],
                Flexible(
                  child: _txt(theme, scale.type.aux, label,
                      color: fg, weight: FontWeight.w600, height: 1.05, ellipsis: true, softWrap: false),
                ),
              ],
            ),
          );
        },
      ),
    );

    return Center(
      child: Container(
        key: const Key('ev_tv_left_dlg_empty'),
        padding: EdgeInsets.all(scale.dp(24)),
        decoration: BoxDecoration(
          color: isPaper ? _kWhite : _w(0.05),
          borderRadius: BorderRadius.circular(scale.dp(22)),
          border: Border.all(color: isPaper ? _kPaperBorder : _w(0.10)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.cc, size: scale.dp(36), color: isPaper ? tokens.inkMuted : _w(0.60), forcePaper: isPaper),
            SizedBox(height: scale.dp(12)),
            _txt(theme, scale.type.body, '当前字幕轨没有可解析的文本对白',
                color: tokens.ink, weight: FontWeight.w600, maxLines: 2),
            SizedBox(height: scale.dp(8)),
            _txt(theme, scale.type.aux, '可切换为 SRT / ASS 文本字幕，或在线搜索外挂字幕。',
                color: isPaper ? tokens.inkMuted : _w(0.62), maxLines: 2, height: 1.3),
            SizedBox(height: scale.dp(20)),
            Row(
              children: [
                actionBtn(
                  const Key('ev_tv_left_btn_choose_subs'),
                  _chooseSubsFocus,
                  '选择字幕轨',
                  primary: false,
                  onLeft: null,
                  onRight: () => _focus(_onlineSubsFocus),
                  onSelect: () => widget.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)),
                ),
                SizedBox(width: scale.dp(12)),
                actionBtn(
                  const Key('ev_tv_left_btn_online_subs'),
                  _onlineSubsFocus,
                  '在线搜索字幕',
                  icon: EvIcons.search,
                  primary: true,
                  onLeft: () => _focus(_chooseSubsFocus),
                  onRight: null,
                  onSelect: () => widget.controller.open(
                    const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, {required bool hasItems}) {
    void downToList() {
      if (hasItems && _cueNodes.isNotEmpty) _focus(_cueNodes.first);
    }

    return Container(
      key: const Key('ev_tv_left_dlg_search_bar'),
      height: scale.dp(60),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(8)),
      decoration: BoxDecoration(
        color: isPaper ? _kPaperSubFill : _w(0.08),
        borderRadius: BorderRadius.circular(scale.dp(16)),
        border: Border.all(color: isPaper ? _kPaperBorder : _w(0.12)),
      ),
      child: Row(
        children: [
          EvTvFocusable(
            key: const Key('ev_tv_left_dlg_voice_btn'),
            kind: EvTvFocusKind.button,
            enableScale: false,
            focusNode: _voiceBtnFocus,
            semanticLabel: _voiceListening ? '停止语音' : '语音搜索',
            onActivity: widget.controller.reportActivity,
            onSelect: () => unawaited(_toggleVoiceSearch()),
            onKeyEvent: (_, e) => _handleKey(
              e,
              onUp: _focusActiveSubTab,
              onDown: downToList,
              onRight: () => _focus(_inputFocus),
            ),
            builder: (_, focused) {
              final (bg, fg) = isPaper
                  ? (focused ? (tokens.focusBg, tokens.focusFg) : (_kWhite, tokens.ink))
                  : (focused ? (_kWhite, const Color(0xFF0B0B0D)) : (_w(0.14), _kWhite));
              return Container(
                height: scale.dp(44),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(14)),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(12))),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvIcon(EvIcons.mic, size: scale.dp(20), color: fg, forcePaper: false),
                    SizedBox(width: scale.dp(6)),
                    _txt(theme, scale.type.aux, _voiceListening ? '聆听中' : '语音',
                        color: fg, weight: FontWeight.w600, height: 1.0, softWrap: false),
                  ],
                ),
              );
            },
          ),
          SizedBox(width: scale.dp(10)),
          Expanded(
            child: Focus(
              onKeyEvent: (_, e) {
                final a = EvTvGamepadMapper.resolveEvent(e, isEditingText: true, allowRepeat: true);
                if (a == EvTvAction.up) { _focusActiveSubTab(); return KeyEventResult.handled; }
                if (a == EvTvAction.down) { downToList(); return KeyEventResult.handled; }
                if (a == EvTvAction.left && _queryCtrl.selection.baseOffset <= 0) {
                  _focus(_voiceBtnFocus);
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.right && _queryCtrl.selection.baseOffset >= _queryCtrl.text.length) {
                  _focus(_clearBtnFocus);
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.back && e is KeyDownEvent) {
                  widget.controller.back();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (_queryCtrl.text.isEmpty)
                    IgnorePointer(
                      child: _txt(
                        theme,
                        scale.type.aux,
                        '说出或输入台词、单词...',
                        color: isPaper ? _kPaperClearMuted : _w(0.48),
                        ellipsis: true,
                      ),
                    ),
                  EditableText(
                    key: const Key('ev_tv_left_dlg_input'),
                    controller: _queryCtrl,
                    focusNode: _inputFocus,
                    style: theme.bodyStyle(scale.type.aux, color: tokens.ink, height: 1.2),
                    cursorColor: tokens.accent,
                    backgroundCursorColor: tokens.inkMuted,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          ),
          EvTvFocusable(
            key: const Key('ev_tv_left_dlg_clear_btn'),
            kind: EvTvFocusKind.button,
            enableScale: false,
            focusNode: _clearBtnFocus,
            semanticLabel: '清空搜索',
            onActivity: widget.controller.reportActivity,
            onSelect: () => _queryCtrl.clear(),
            onKeyEvent: (_, e) => _handleKey(
              e,
              onUp: _focusActiveSubTab,
              onDown: downToList,
              onLeft: () => _focus(_inputFocus),
            ),
            builder: (_, focused) => Container(
              width: scale.dp(44),
              height: scale.dp(44),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: focused ? tokens.focusBg : _kClear,
                borderRadius: BorderRadius.circular(scale.dp(12)),
              ),
              child: EvIcon(
                EvIcons.x,
                size: scale.dp(20),
                color: focused ? tokens.focusFg : (isPaper ? _kPaperClearMuted : _w(0.72)),
                forcePaper: false,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDialogueList(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    bool isPaper,
    List<BilingualCue> list,
  ) {
    final activeId = _learn.displayCue.value?.id;
    final curIdx = activeId == null ? 0 : math.max(0, list.indexWhere((c) => c.id == activeId));
    final anyFocused = _cueNodes.any((n) => n.hasFocus);
    if (!anyFocused && _follow) _frozenWindowStart = null;
    final maxStart = math.max(0, list.length - 1);
    final startIdx = ((anyFocused || !_follow) && _frozenWindowStart != null)
        ? _frozenWindowStart!.clamp(0, maxStart)
        : math.max(0, curIdx - 2).clamp(0, maxStart);
    _lastWindowStart = startIdx;
    final window = list.sublist(startIdx, math.min(list.length, startIdx + 16));
    evTvResizeFocusNodes(_cueNodes, window.length, 'ev_tv_left_cue');

    final mask = _learn.maskMode.value;
    final loopingId = _learn.loopingCueId.value;
    final repeating = _learn.singleRepeatEnabled.value || loopingId != null;

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        key: const Key('ev_tv_left_dlg_list'),
        controller: _scrollCtrl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < window.length; i++) () {
              final cue = window[i];
              final isCur = cue.id == activeId;
              final isLoop = isCur && repeating && (loopingId == null || loopingId == cue.id);
              return Padding(
                padding: EdgeInsets.only(bottom: scale.dp(10)),
                child: EvTvFocusable(
                  key: Key('ev_tv_left_dlg_slot_$i'),
                  kind: EvTvFocusKind.button,
                  enableScale: false,
                  focusNode: _cueNodes[i],
                  semanticLabel: '${evTvFormatCueTime(cue.start)} ${cue.foreignText}',
                  onActivity: widget.controller.reportActivity,
                  onFocusChange: (f) {
                    if (f) {
                      _frozenWindowStart ??= _lastWindowStart;
                    } else if (_follow && !_cueNodes.any((n) => n.hasFocus)) {
                      _frozenWindowStart = null;
                    }
                  },
                  onSelect: () => _learn.jumpToCueById(cue.id),
                  onKeyEvent: (_, e) => _handleKey(
                    e,
                    onUp: () => _focus(i == 0 ? _voiceBtnFocus : _cueNodes[i - 1]),
                    onDown: () { if (i + 1 < _cueNodes.length) _focus(_cueNodes[i + 1]); },
                  ),
                  builder: (_, focused) {
                    final (bg, border, timeFg, enFg, zhFg) = isPaper
                        ? (focused
                            ? (tokens.focusBg, null, const Color.fromRGBO(250, 249, 245, 0.78), tokens.focusFg, const Color.fromRGBO(250, 249, 245, 0.78))
                            : isCur
                                ? (const Color(0xFFF6ECE5), Border.all(color: const Color(0xFFE5C4B5)), tokens.accent, tokens.ink, tokens.inkMuted)
                                : (_kWhite, Border.all(color: _kPaperBorder), _kPaperClearMuted, tokens.ink, tokens.inkMuted))
                        : (focused
                            ? (_w(0.16), Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))), _w(0.85), _kWhite, _w(0.78))
                            : isCur
                                ? (_w(0.10), Border.all(color: _w(0.24)), _kWhite, _kWhite, _w(0.75))
                                : (_w(0.05), Border.all(color: _w(0.08)), _w(0.55), _w(0.92), _w(0.60)));
                    return Container(
                      key: Key('ev_tv_left_dlg_cue_${cue.id}'),
                      padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(12)),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(scale.dp(16)),
                        border: border,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              _txt(theme, scale.type.aux, evTvFormatCueTime(cue.start),
                                  color: timeFg, weight: isCur ? FontWeight.w700 : FontWeight.w500, tabular: true),
                              if (isLoop) ...[
                                SizedBox(width: scale.dp(10)),
                                Container(
                                  key: const Key('ev_tv_left_cue_looping_tag'),
                                  padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(2)),
                                  decoration: BoxDecoration(
                                    color: focused
                                        ? (isPaper ? const Color.fromRGBO(250, 249, 245, 0.18) : _w(0.22))
                                        : (isPaper ? const Color(0xFFEDD6CA) : _w(0.16)),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: _txt(
                                    theme,
                                    scale.type.aux,
                                    '复读中',
                                    color: focused ? (isPaper ? tokens.focusFg : _kWhite) : (isPaper ? tokens.accent : _kWhite),
                                    weight: FontWeight.w600,
                                    height: 1.05,
                                    softWrap: false,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          SizedBox(height: scale.dp(6)),
                          if (mask == LearningMaskMode.blind)
                            _txt(theme, scale.type.aux, '盲听已隐藏原文（按 OK 跳转该句）',
                                color: zhFg, maxLines: 2, height: 1.3)
                          else ...[
                            _buildForeignText(theme, scale, cue.foreignText, enFg, isPaper, focused),
                            if (mask == LearningMaskMode.bilingual && (cue.translation?.trim().isNotEmpty ?? false)) ...[
                              SizedBox(height: scale.dp(4)),
                              _txt(theme, scale.type.aux, cue.translation!.trim(),
                                  color: zhFg, maxLines: 2, ellipsis: true, height: 1.3),
                            ],
                          ],
                        ],
                      ),
                    );
                  },
                ),
              );
            }(),
          ],
        ),
      ),
    );
  }

  Widget _buildForeignText(EvTheme theme, EvTvScale scale, String text, Color fg, bool isPaper, bool focused) {
    final base = theme.bodyStyle(scale.type.body, color: fg, fontWeight: FontWeight.w500, height: 1.3);
    final tokens = tokenizeLearningText(text);
    final underlineColor = focused ? fg : (isPaper ? const Color(0xFFB5532F) : _w(0.55));
    return Text.rich(
      TextSpan(
        children: [
          for (final tok in tokens)
            TextSpan(
              text: tok.text,
              style: tok.isWord && _learn.isWordSaved(tok.lookupWord ?? tok.text)
                  ? base.copyWith(decoration: TextDecoration.underline, decorationColor: underlineColor)
                  : base,
            ),
        ],
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildVocabTab(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) {
    final itemId = widget.controller.snapshot.value.target.itemId;
    final list = _learn.vocab.where((v) => v.itemId == itemId).toList();
    evTvResizeFocusNodes(_vocabNodes, list.length * 3, 'ev_tv_left_vocab_act');

    Widget iconBtn(
      Key key,
      int nodeIdx,
      EvIconData icon,
      String semantic, {
      required int row,
      required int col,
      required VoidCallback onSelect,
    }) => EvTvFocusable(
      key: key,
      kind: EvTvFocusKind.button,
      enableScale: false,
      focusNode: _vocabNodes[nodeIdx],
      semanticLabel: semantic,
      onActivity: widget.controller.reportActivity,
      onSelect: onSelect,
      onKeyEvent: (_, e) => _handleKey(
        e,
        onUp: () => _focus(row == 0 ? _vocabTabFocus : _vocabNodes[(row - 1) * 3 + col]),
        onDown: () => _focus(row + 1 < list.length ? _vocabNodes[(row + 1) * 3 + col] : _vocabAllFocus),
        onLeft: () { if (col > 0) _focus(_vocabNodes[row * 3 + col - 1]); },
        onRight: () { if (col < 2) _focus(_vocabNodes[row * 3 + col + 1]); },
      ),
      builder: (_, focused) {
        final (bg, fg) = isPaper
            ? (focused ? (tokens.focusBg, tokens.focusFg) : (_kPaperSubFill, tokens.ink))
            : (focused ? (_kWhite, const Color(0xFF0B0B0D)) : (_w(0.10), _kWhite));
        return Container(
          width: scale.dp(46),
          height: scale.dp(46),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(12))),
          child: EvIcon(icon, size: scale.dp(20), color: fg, forcePaper: false),
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: _txt(
                    theme,
                    scale.type.body,
                    '本片还没有收藏生词',
                    key: const Key('ev_tv_left_vocab_empty'),
                    color: isPaper ? tokens.inkMuted : _w(0.60),
                  ),
                )
              : ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                  child: SingleChildScrollView(
                    key: const Key('ev_tv_left_vocab_list'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var r = 0; r < list.length; r++) () {
                          final v = list[r];
                          final meta = [
                            if (v.phonetic.trim().isNotEmpty) v.phonetic.trim(),
                            if (v.partOfSpeech.trim().isNotEmpty) v.partOfSpeech.trim(),
                            if (v.meaning.trim().isNotEmpty) v.meaning.trim(),
                          ].join(' · ');
                          return Container(
                            key: Key('ev_tv_left_vocab_row_${v.id}'),
                            margin: EdgeInsets.only(bottom: scale.dp(10)),
                            padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(12)),
                            decoration: BoxDecoration(
                              color: isPaper ? _kWhite : _w(0.06),
                              borderRadius: BorderRadius.circular(scale.dp(16)),
                              border: Border.all(color: isPaper ? _kPaperBorder : _w(0.10)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _txt(theme, scale.type.body, v.word,
                                          color: tokens.ink, weight: FontWeight.w600, ellipsis: true),
                                      if (meta.isNotEmpty) ...[
                                        SizedBox(height: scale.dp(4)),
                                        _txt(theme, scale.type.aux, meta,
                                            color: isPaper ? tokens.inkMuted : _w(0.65), ellipsis: true),
                                      ],
                                    ],
                                  ),
                                ),
                                SizedBox(width: scale.dp(10)),
                                iconBtn(
                                  Key('ev_tv_left_vocab_speak_${v.id}'),
                                  r * 3,
                                  EvIcons.vol,
                                  '发音 ${v.word}',
                                  row: r,
                                  col: 0,
                                  onSelect: () => unawaited(_learn.speakWord(v.word)),
                                ),
                                SizedBox(width: scale.dp(8)),
                                iconBtn(
                                  Key('ev_tv_left_vocab_jump_${v.id}'),
                                  r * 3 + 1,
                                  EvIcons.play,
                                  '跳转片段 ${v.word}',
                                  row: r,
                                  col: 1,
                                  onSelect: () => evTvJumpToVocabClip(context, widget.controller, v),
                                ),
                                SizedBox(width: scale.dp(8)),
                                iconBtn(
                                  Key('ev_tv_left_vocab_del_${v.id}'),
                                  r * 3 + 2,
                                  EvIcons.x,
                                  '移出生词本 ${v.word}',
                                  row: r,
                                  col: 2,
                                  onSelect: () {
                                    final svc = _learn.learning;
                                    if (svc != null) unawaited(svc.removeVocab(v.id));
                                  },
                                ),
                              ],
                            ),
                          );
                        }(),
                      ],
                    ),
                  ),
                ),
        ),
        SizedBox(height: scale.dp(12)),
        EvTvFocusable(
          key: const Key('ev_tv_left_vocab_all_btn'),
          kind: EvTvFocusKind.button,
          enableScale: false,
          focusNode: _vocabAllFocus,
          semanticLabel: '查看全部生词',
          onActivity: widget.controller.reportActivity,
          onSelect: _learn.openVocab,
          onKeyEvent: (_, e) => _handleKey(
            e,
            onUp: () => _focus(list.isNotEmpty ? _vocabNodes[(list.length - 1) * 3] : _vocabTabFocus),
          ),
          builder: (_, focused) {
            final (bg, fg, border) = isPaper
                ? (focused
                    ? (tokens.focusBg, tokens.focusFg, null)
                    : (_kWhite, tokens.ink, Border.all(color: _kPaperBorder)))
                : (focused
                    ? (tokens.focusBg, tokens.focusFg, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                    : (_w(0.10), _kWhite, null));
            return Container(
              height: scale.dp(56),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(16)), border: border),
              child: _txt(theme, scale.type.body, '查看全部生词 →',
                  color: fg, weight: FontWeight.w600, height: 1.05, softWrap: false),
            );
          },
        ),
      ],
    );
  }
}
