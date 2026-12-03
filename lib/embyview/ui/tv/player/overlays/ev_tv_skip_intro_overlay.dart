import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';

/// Bottom-right 「跳过片头」 pill mirroring `.pv-skip` (auto-focuses, unmounts when hidden).
class EvTvSkipIntroOverlay extends StatefulWidget {
  const EvTvSkipIntroOverlay({super.key, required this.controller, this.onWakeControls});
  final EvTvPlayerController controller;
  final VoidCallback? onWakeControls;

  @override
  State<EvTvSkipIntroOverlay> createState() => _EvTvSkipIntroOverlayState();
}

class _EvTvSkipIntroOverlayState extends State<EvTvSkipIntroOverlay> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: EvDurations.normal, reverseDuration: EvDurations.fast);
  late final _slide = CurvedAnimation(parent: _anim, curve: EvCurves.spring, reverseCurve: EvCurves.soft);
  late final _fade = CurvedAnimation(parent: _anim, curve: EvCurves.out, reverseCurve: EvCurves.soft);
  final GlobalKey _pillKey = GlobalKey();
  final FocusNode _focus = FocusNode(debugLabel: 'ev_tv_skip_intro_btn');
  bool _visible = false, _animating = false;

  bool _shouldShow() {
    final c = widget.controller;
    return c.metaSnapshot.value.canSkipIntro && !c.isCreditsActive && !c.isOpeningOverlayActive && !c.hasOpenMenu && !c.hasOpenDrawer;
  }

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener(_onStatus);
    _attach(widget.controller);
    _sync(initial: true);
  }

  @override
  void didUpdateWidget(EvTvSkipIntroOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) { _detach(old.controller); _attach(widget.controller); _sync(); }
  }

  void _attach(EvTvPlayerController c) { c.metaSnapshot.addListener(_sync); c.creditsState.addListener(_sync); c.openingState.addListener(_sync); c.activeMenu.addListener(_sync); c.activeDrawer.addListener(_sync); }
  void _detach(EvTvPlayerController c) {
    if (c.isDisposed) return;
    c.metaSnapshot.removeListener(_sync); c.creditsState.removeListener(_sync); c.openingState.removeListener(_sync); c.activeMenu.removeListener(_sync); c.activeDrawer.removeListener(_sync);
  }
  void _onStatus(AnimationStatus s) { if ((s == AnimationStatus.completed || s == AnimationStatus.dismissed) && _animating && mounted) setState(() => _animating = false); }

  void _sync({bool initial = false}) {
    final next = _shouldShow();
    if (next == _visible && !initial) return;
    _visible = next;
    if (initial) { _anim.value = next ? 1.0 : 0.0; _animating = false; }
    else { _animating = true; next ? _anim.forward() : _anim.reverse(); if (mounted) setState(() {}); }
    if (next) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = widget.controller;
        if (mounted && _visible && !c.hasOpenMenu && !c.hasOpenDrawer && !c.scrubFocused.value && !c.isCreditsActive && evTvFocusUsable(_focus)) {
          _focus.requestFocus();
        }
      });
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final a = EvTvGamepadMapper.resolveEvent(event), c = widget.controller;
    if (a == EvTvAction.up || a == EvTvAction.down || a == EvTvAction.left || a == EvTvAction.right) {
      c.controlsVisible.value ? c.onRequestFocusButton?.call(c.lastControlButtonId) : widget.onWakeControls?.call();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.playPause) { unawaited(c.togglePlayPause()); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _anim.removeStatusListener(_onStatus);
    _anim.dispose(); _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible && !_animating) return const SizedBox.shrink();
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: widget.controller.controlsVisible,
      builder: (_, controlsVis, _) {
        final pill = RepaintBoundary(
          key: _pillKey,
          child: EvTvFocusable(
            key: const Key('ev_tv_player_skip_intro'), kind: EvTvFocusKind.button, focusNode: _focus,
            semanticLabel: '跳过片头', onActivity: widget.controller.reportActivity, onKeyEvent: _handleKey,
            onSelect: () => unawaited(widget.controller.skipIntro()),
            builder: (_, focused) => AnimatedContainer(
              duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(68), padding: EdgeInsets.symmetric(horizontal: scale.dp(30)),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  if (focused) BoxShadow(color: const Color.fromRGBO(255, 255, 255, 0.30), spreadRadius: scale.dp(5)),
                  BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.60), offset: Offset(0, scale.dp(8)), blurRadius: scale.dp(12)),
                ],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                EvIcon(EvTvPlayerIcons.skip, size: scale.dp(28), color: const Color(0xFF0B0B0D), forcePaper: false),
                SizedBox(width: scale.dp(12)),
                Text('跳过片头', style: theme.bodyStyle(scale.bodyFont(25), fontWeight: FontWeight.w700, color: const Color(0xFF0B0B0D), height: 1.0)),
                SizedBox(width: scale.dp(9)),
                Text('OK', style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: const Color.fromRGBO(11, 11, 13, 0.50), height: 1.0)),
              ]),
            ),
          ),
        );
        final content = !_animating ? pill : IgnorePointer(
          ignoring: !_visible,
          child: AnimatedBuilder(
            animation: _anim,
            builder: (_, c) => Transform.translate(offset: Offset(scale.dp(28) * (1 - _slide.value), scale.dp(18) * (1 - _slide.value)), child: c),
            child: FadeTransition(opacity: _fade, child: pill),
          ),
        );
        return AnimatedPositioned(duration: EvDurations.normal, curve: EvCurves.out, right: scale.safeHorizontal, bottom: scale.dp(controlsVis ? 245 : 100), child: content);
      },
    );
  }
}
