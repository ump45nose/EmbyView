import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';

/// Bottom-right 「跳过片头」 pill mirroring `.pskip` in tv4.
///
/// Driven exclusively by `controller.introPrompt` and `controller.surface`:
/// - `surface == none`: visible, auto-focused, shows `[OK]` badge.
/// - `surface == bottomBar || scrub`: visible above controls, hides `[OK]`,
///   and never steals focus.
/// - Other surfaces (`locked`, popups, drawers, side panels, modals): hidden.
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
  EvTvSurfaceKind _lastSurfaceKind = EvTvSurfaceKind.none;

  bool _shouldShow() {
    final c = widget.controller;
    if (!c.introPrompt.value || c.isCreditsActive || c.isOpeningOverlayActive || c.learningModalActive.value) {
      return false;
    }
    final kind = c.surface.value.kind;
    return kind == EvTvSurfaceKind.none ||
        kind == EvTvSurfaceKind.bottomBar ||
        kind == EvTvSurfaceKind.scrub;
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
    if (!identical(old.controller, widget.controller)) {
      _detach(old.controller);
      _attach(widget.controller);
      _sync();
    }
  }

  void _attach(EvTvPlayerController c) {
    c.skipIntroFocusNode = _focus;
    c.introPrompt.addListener(_sync);
    c.surface.addListener(_sync);
    c.creditsState.addListener(_sync);
    c.openingState.addListener(_sync);
    c.learningModalActive.addListener(_sync);
  }

  void _detach(EvTvPlayerController c) {
    if (identical(c.skipIntroFocusNode, _focus)) {
      c.skipIntroFocusNode = null;
    }
    if (c.isDisposed) return;
    c.introPrompt.removeListener(_sync);
    c.surface.removeListener(_sync);
    c.creditsState.removeListener(_sync);
    c.openingState.removeListener(_sync);
    c.learningModalActive.removeListener(_sync);
  }

  void _onStatus(AnimationStatus s) {
    if ((s == AnimationStatus.completed || s == AnimationStatus.dismissed) && _animating && mounted) {
      setState(() => _animating = false);
    }
  }

  void _requestFocusIfEligible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        final c = widget.controller;
        if (mounted &&
            _visible &&
            c.introPrompt.value &&
            c.surface.value.isNone &&
            !c.isCreditsActive &&
            !c.isOpeningOverlayActive &&
            evTvFocusUsable(_focus)) {
          _focus.requestFocus();
        }
      });
    });
  }

  void _sync({bool initial = false}) {
    final c = widget.controller;
    final next = _shouldShow();
    final kind = c.surface.value.kind;
    final surfaceChanged = kind != _lastSurfaceKind;
    _lastSurfaceKind = kind;

    if (next == _visible && !initial) {
      if (surfaceChanged) {
        if (!c.surface.value.isNone && _focus.hasFocus) {
          _focus.unfocus();
        } else if (next && c.surface.value.isNone) {
          _requestFocusIfEligible();
        }
        if (mounted) setState(() {});
      }
      return;
    }
    _visible = next;
    if (initial) {
      _anim.value = next ? 1.0 : 0.0;
      _animating = false;
    } else {
      _animating = true;
      next ? _anim.forward() : _anim.reverse();
      if (mounted) setState(() {});
    }
    if (next && c.surface.value.isNone) {
      _requestFocusIfEligible();
    } else if (_focus.hasFocus) {
      _focus.unfocus();
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final a = EvTvGamepadMapper.resolveEvent(event), c = widget.controller;
    if (a == EvTvAction.back) {
      c.dismissIntroPrompt();
      c.onRequestFocusRoot?.call();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.playPause) {
      unawaited(c.togglePlayPause());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _anim.removeStatusListener(_onStatus);
    _anim.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible && !_animating) return const SizedBox.shrink();
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final surfKind = widget.controller.surface.value.kind;
    final showOk = surfKind == EvTvSurfaceKind.none;
    final controlsVis = surfKind == EvTvSurfaceKind.scrub ||
        surfKind == EvTvSurfaceKind.bottomBar ||
        surfKind == EvTvSurfaceKind.bottomPopup;

    final pill = RepaintBoundary(
      key: _pillKey,
      child: EvTvFocusable(
        key: const Key('ev_tv_player_skip_intro'),
        kind: EvTvFocusKind.button,
        focusNode: _focus,
        canRequestFocus: showOk,
        semanticLabel: '跳过片头',
        onActivity: widget.controller.reportActivity,
        onKeyEvent: _handleKey,
        onSelect: () => unawaited(widget.controller.skipIntro()),
        builder: (_, focused) {
          final isFocused = focused && showOk;
          final bg = tokens.glass;
          final fg = tokens.ink;
          final borderColor = tokens.isPaper
              ? theme.line
              : const Color.fromRGBO(255, 255, 255, 0.22);
          final kbdBg = tokens.isPaper
              ? tokens.ink.withValues(alpha: 0.10)
              : const Color.fromRGBO(255, 255, 255, 0.16);

          return AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.out,
            height: scale.dp(68),
            padding: EdgeInsets.only(
              left: scale.dp(24),
              right: scale.dp(showOk ? 14 : 24),
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: isFocused ? null : Border.all(color: borderColor, width: math.max(1.0, scale.dp(1.5))),
              boxShadow: isFocused
                  ? tokens.focusRing(scale)
                  : [
                      BoxShadow(
                        color: const Color.fromRGBO(0, 0, 0, 0.45),
                        offset: Offset(0, scale.dp(8)),
                        blurRadius: scale.dp(12),
                      ),
                    ],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              EvIcon(EvTvPlayerIcons.skip, size: scale.type.icon(scale.type.body), color: fg, forcePaper: tokens.isPaper),
              SizedBox(width: scale.dp(12)),
              Text(
                '跳过片头',
                style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg, height: 1.0),
              ),
              if (showOk) ...[
                SizedBox(width: scale.dp(12)),
                Container(
                  key: const Key('ev_tv_player_skip_intro_ok'),
                  padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(6)),
                  decoration: BoxDecoration(
                    color: kbdBg,
                    borderRadius: BorderRadius.circular(scale.dp(10)),
                  ),
                  child: Text(
                    'OK',
                    style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: fg, height: 1.0),
                  ),
                ),
              ],
            ]),
          );
        },
      ),
    );

    final content = !_animating
        ? pill
        : IgnorePointer(
            ignoring: !_visible,
            child: AnimatedBuilder(
              animation: _anim,
              builder: (_, c) => Transform.translate(
                offset: Offset(scale.dp(28) * (1 - _slide.value), scale.dp(18) * (1 - _slide.value)),
                child: c,
              ),
              child: FadeTransition(opacity: _fade, child: pill),
            ),
          );

    return AnimatedPositioned(
      duration: EvDurations.normal,
      curve: EvCurves.out,
      right: scale.safeHorizontal,
      bottom: scale.dp(controlsVis ? 245 : 88),
      child: content,
    );
  }
}
