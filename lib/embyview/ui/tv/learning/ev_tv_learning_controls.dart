import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/controls/ev_tv_player_controls.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';

/// Learning-mode left control islands plugged into W3.1's `learningControlsBuilder`:
/// `[上一句 / 复读 / 播放 / 下一句]` + `[句末停 / 遮罩(译文) / 偷看]`.
class EvTvLearningControls extends StatefulWidget {
  const EvTvLearningControls({
    super.key, required this.controller, required this.playFocusNode,
    required this.onExitUp, required this.onExitRight,
  });

  final EvTvPlayerController controller;
  final FocusNode playFocusNode;
  final VoidCallback onExitUp, onExitRight;

  @override
  State<EvTvLearningControls> createState() => _EvTvLearningControlsState();
}

class _EvTvLearningControlsState extends State<EvTvLearningControls> {
  late EvTvLearningController _learn;
  final _prevNode = FocusNode(debugLabel: 'ev_tv_learn_prev');
  final _repeatNode = FocusNode(debugLabel: 'ev_tv_learn_repeat');
  final _nextNode = FocusNode(debugLabel: 'ev_tv_learn_next');
  final _autoPauseNode = FocusNode(debugLabel: 'ev_tv_learn_autopause');
  final _maskNode = FocusNode(debugLabel: 'ev_tv_learn_mask');
  final _peekNode = FocusNode(debugLabel: 'ev_tv_learn_peek');

  List<FocusNode> get _order => [
    _prevNode, _repeatNode, widget.playFocusNode, _nextNode,
    _autoPauseNode, _maskNode, _peekNode,
  ];

  void _focusTail() { if (mounted && evTvFocusUsable(_peekNode)) _peekNode.requestFocus(); }

  @override
  void initState() {
    super.initState();
    _learn = EvTvLearningController.of(widget.controller)..attachHost();
    widget.controller.onRequestFocusLearningTail = _focusTail;
  }

  @override
  void didUpdateWidget(EvTvLearningControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      if (oldWidget.controller.onRequestFocusLearningTail == _focusTail) oldWidget.controller.onRequestFocusLearningTail = null;
      _learn.detachHost();
      _learn = EvTvLearningController.of(widget.controller)..attachHost();
      widget.controller.onRequestFocusLearningTail = _focusTail;
    }
  }

  @override
  void dispose() {
    if (widget.controller.onRequestFocusLearningTail == _focusTail) widget.controller.onRequestFocusLearningTail = null;
    _learn.detachHost();
    for (final n in [_prevNode, _repeatNode, _nextNode, _autoPauseNode, _maskNode, _peekNode]) { n.dispose(); }
    super.dispose();
  }

  KeyEventResult _handleKey(int idx, KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) widget.controller.pokeInteraction(suppressPauseCard: true);
    final action = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (action == EvTvAction.up) { if (event is KeyDownEvent) widget.onExitUp(); return KeyEventResult.handled; }
    if (action == EvTvAction.left) {
      if (idx > 0 && evTvFocusUsable(_order[idx - 1])) _order[idx - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.right) {
      if (idx + 1 < _order.length && evTvFocusUsable(_order[idx + 1])) { _order[idx + 1].requestFocus(); }
      else { widget.onExitRight(); }
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.playPause && event is KeyDownEvent) { unawaited(widget.controller.togglePlayPause()); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  Widget _btn(
    EvTheme theme, EvTvScale scale, int idx, String keyId, String semantic, EvIconData icon, {
    String? label, String? subLabel, bool accentOn = false, required VoidCallback onSelect,
  }) => evTvPlayerControlButton(
    theme, scale, key: Key(keyId), focusNode: _order[idx], semantic: semantic, icon: icon,
    label: label, subLabel: subLabel, minWidthDu: 56, hPadWithLabelDu: 14, accentOn: accentOn,
    onActivity: () => widget.controller.pokeInteraction(suppressPauseCard: true),
    onKeyEvent: (_, e) => _handleKey(idx, e), onSelect: onSelect,
  );

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([
        c.metaSnapshot, _learn.autoPause, _learn.maskMode, _learn.peeking,
        _learn.loopingCueId, _learn.singleRepeatEnabled,
      ]),
      builder: (_, _) {
        final phase = c.metaSnapshot.value.phase;
        final playing = phase != PlaybackPhase.paused && phase != PlaybackPhase.ended;
        final mask = _learn.maskMode.value;
        final maskSub = switch (mask) {
          LearningMaskMode.foreignOnly => '译文',
          LearningMaskMode.blind => '盲听',
          LearningMaskMode.bilingual => null,
        };
        final repeating = _learn.singleRepeatEnabled.value || _learn.loopingCueId.value != null;
        return Row(key: const Key('ev_tv_learn_controls'), mainAxisSize: MainAxisSize.min, children: [
          evTvPlayerControlIsland(scale, key: const Key('ev_tv_learn_island_transport'), children: [
            _btn(theme, scale, 0, 'ev_tv_learn_btn_prev_cue', '上一句', EvIcons.prev, onSelect: _learn.previousCue),
            _btn(theme, scale, 1, 'ev_tv_learn_btn_repeat', '单句复读', EvIcons.repeat, accentOn: repeating, onSelect: _learn.repeatCurrentCue),
            evTvPlayerPlayButton(scale, controller: c, focusNode: widget.playFocusNode, playing: playing, onKeyEvent: (_, e) => _handleKey(2, e)),
            _btn(theme, scale, 3, 'ev_tv_learn_btn_next_cue', '下一句', EvIcons.next, onSelect: _learn.nextCue),
          ]),
          SizedBox(width: scale.dp(10)),
          evTvPlayerControlIsland(scale, key: const Key('ev_tv_learn_island_tools'), children: [
            _btn(theme, scale, 4, 'ev_tv_learn_btn_autopause', '句末停', EvTvPlayerIcons.stopEnd, label: '句末停', accentOn: _learn.autoPause.value, onSelect: _learn.toggleAutoPause),
            _btn(theme, scale, 5, 'ev_tv_learn_btn_mask', '遮罩', EvIcons.mask, label: '遮罩', subLabel: maskSub, accentOn: mask != LearningMaskMode.bilingual, onSelect: _learn.cycleMaskMode),
            _btn(theme, scale, 6, 'ev_tv_learn_btn_peek', '偷看', EvIcons.eye, label: '偷看', accentOn: _learn.peeking.value, onSelect: _learn.togglePeeking),
          ]),
        ]);
      },
    );
  }
}
