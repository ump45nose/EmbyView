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
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_solid_panel.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Shared circular countdown ring painter used by credits & 115 retry overlays.
class EvTvCountdownRingPainter extends CustomPainter {
  const EvTvCountdownRingPainter({required this.progress, required this.trackColor, required this.arcColor, required this.strokeWidth});
  final double progress, strokeWidth;
  final Color trackColor, arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2), r = math.max(1.0, (size.shortestSide - strokeWidth) / 2);
    canvas.drawCircle(c, r, Paint()..color = trackColor..style = PaintingStyle.stroke..strokeWidth = strokeWidth..isAntiAlias = true);
    if (progress > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * progress.clamp(0.0, 1.0), false,
        Paint()..color = arcColor..style = PaintingStyle.stroke..strokeWidth = strokeWidth..strokeCap = StrokeCap.round..isAntiAlias = true);
    }
  }

  @override
  bool shouldRepaint(EvTvCountdownRingPainter o) =>
      o.progress != progress || o.trackColor != trackColor || o.arcColor != arcColor || o.strokeWidth != strokeWidth;
}

/// Full-screen credits next-episode overlay: video remains full-screen underneath
/// (zero shrink/clip/blur) with a solid scrim veil and right-side next-episode card.
class EvTvCreditsOverlay extends StatefulWidget {
  const EvTvCreditsOverlay({
    super.key, required this.visible, required this.snapshot, required this.onPlayNext, required this.onStay,
    this.countdownDuration = const Duration(seconds: 5), this.autoTick = true, this.onActivity,
  });

  final bool visible, autoTick;
  final PlaybackSnapshot snapshot;
  final VoidCallback onPlayNext, onStay;
  final VoidCallback? onActivity;
  final Duration countdownDuration;

  @override
  State<EvTvCreditsOverlay> createState() => _EvTvCreditsOverlayState();
}

class _EvTvCreditsOverlayState extends State<EvTvCreditsOverlay> with TickerProviderStateMixin {
  late final _enter = AnimationController(vsync: this, duration: EvDurations.normal, reverseDuration: EvDurations.fast);
  late final _slide = CurvedAnimation(parent: _enter, curve: EvCurves.spring, reverseCurve: EvCurves.soft);
  late final _fade = CurvedAnimation(parent: _enter, curve: EvCurves.out, reverseCurve: EvCurves.soft);
  late final _ring = AnimationController(vsync: this, duration: widget.countdownDuration);
  final FocusNode _playFocus = FocusNode(debugLabel: 'ev_tv_credits_play_next');
  final FocusNode _stayFocus = FocusNode(debugLabel: 'ev_tv_credits_stay');
  bool _animating = false, _fired = false;

  bool get _active => widget.visible && widget.snapshot.nextEpisode != null;

  @override
  void initState() {
    super.initState();
    _enter.addStatusListener((s) { if ((s == AnimationStatus.completed || s == AnimationStatus.dismissed) && _animating && mounted) setState(() => _animating = false); });
    _ring.addStatusListener((s) { if (s == AnimationStatus.completed && _active && !_fired && mounted) { _fired = true; widget.onPlayNext(); } });
    if (_active) { _enter.value = 1.0; _startCountdown(); _focusPlayLater(); }
  }

  @override
  void didUpdateWidget(EvTvCreditsOverlay old) {
    super.didUpdateWidget(old);
    final wasActive = old.visible && old.snapshot.nextEpisode != null;
    if (old.countdownDuration != widget.countdownDuration) _ring.duration = widget.countdownDuration;
    if (!_active) { _ring.stop(); _fired = false; if (wasActive) { _animating = true; _enter.reverse(); } return; }
    if (!wasActive || old.snapshot.generation != widget.snapshot.generation || old.snapshot.nextEpisode?.id != widget.snapshot.nextEpisode?.id) {
      _animating = true; _enter.forward(from: 0); _startCountdown(); _focusPlayLater();
    } else if (old.autoTick != widget.autoTick) {
      widget.autoTick && !_fired ? _ring.forward() : _ring.stop();
    }
  }

  void _startCountdown() {
    _fired = false; _ring.value = 0;
    if (!widget.autoTick) return;
    if (widget.countdownDuration <= Duration.zero) { scheduleMicrotask(() { if (mounted && _active && !_fired) { _fired = true; widget.onPlayNext(); } }); }
    else { _ring.forward(from: 0); }
  }

  void _focusPlayLater() => WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _active && evTvFocusUsable(_playFocus)) _playFocus.requestFocus(); });
  void _trigger(VoidCallback cb) { if (_fired) return; _fired = true; _ring.stop(); cb(); }
  void _dismissStay() { _ring.stop(); widget.onStay(); }

  KeyEventResult _handleKey(bool primary, FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    widget.onActivity?.call();
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.right) {
      if (primary && evTvFocusUsable(_stayFocus)) _stayFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left) {
      if (!primary && evTvFocusUsable(_playFocus)) _playFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up || a == EvTvAction.down) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back && event is KeyDownEvent) {
      _dismissStay();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() { _enter.dispose(); _ring.dispose(); _playFocus.dispose(); _stayFocus.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final next = widget.snapshot.nextEpisode;
    if ((!_active && !_animating) || next == null) return const SizedBox.shrink();
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final epNum = next.episodeNumber, rawTitle = next.title.trim();
    final kicker = (epNum != null && epNum > 0) ? '下一集 · 第 $epNum 集' : '下一集';
    final heading = rawTitle.isNotEmpty
        ? rawTitle
        : ((epNum != null && epNum > 0) ? '第 $epNum 集' : '下一集');
    final overview = next.overview?.trim() ?? '';
    final durText = next.duration != null && next.duration! > Duration.zero ? evTvFormatDuration(next.duration!) : '';
    final ringSz = scale.dp(72), totalSec = math.max(1, (widget.countdownDuration.inMilliseconds / 1000).ceil());
    final ringTrack = tokens.isPaper ? tokens.ink.withValues(alpha: 0.16) : const Color.fromRGBO(255, 255, 255, 0.22);
    final ringArc = tokens.ink;
    final unfocusedBg = theme.fill2;
    final unfocusedBorder = tokens.isPaper ? theme.line : const Color.fromRGBO(255, 255, 255, 0.12);

    final panel = RepaintBoundary(
      child: EvTvSolidPanel(
        side: EvTvPanelSide.center,
        width: scale.dp(820),
        padding: EdgeInsets.all(scale.dp(40)),
        child: Column(
          key: const Key('ev_tv_credits_overlay'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              kicker,
              key: const Key('ev_tv_credits_kicker'),
              style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: tokens.accent),
            ),
            SizedBox(height: scale.dp(14)),
            Text(
              heading,
              key: const Key('ev_tv_credits_title'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: tokens.isPaper
                  ? theme.serifStyle(scale.type.title, fontWeight: FontWeight.w500, color: tokens.ink, height: 1.15)
                  : theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.15),
            ),
            if (overview.isNotEmpty) ...[
              SizedBox(height: scale.dp(16)),
              Text(
                overview,
                key: const Key('ev_tv_credits_overview'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted, height: 1.5),
              ),
            ],
            if (durText.isNotEmpty) ...[
              SizedBox(height: scale.dp(10)),
              Text(
                durText,
                style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted),
              ),
            ],
            SizedBox(height: scale.dp(32)),
            Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                key: const Key('ev_tv_credits_countdown_ring'),
                width: ringSz,
                height: ringSz,
                child: AnimatedBuilder(
                  animation: _ring,
                  builder: (_, _) {
                    final p = (1.0 - _ring.value).clamp(0.0, 1.0), secs = (p * totalSec).ceil().clamp(0, totalSec);
                    return Stack(alignment: Alignment.center, children: [
                      CustomPaint(
                        size: Size.square(ringSz),
                        painter: EvTvCountdownRingPainter(
                          progress: p,
                          trackColor: ringTrack,
                          arcColor: ringArc,
                          strokeWidth: math.max(2.5, scale.dp(4)),
                        ),
                      ),
                      Text(
                        '$secs',
                        key: const Key('ev_tv_credits_countdown_value'),
                        style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w700, color: tokens.ink, height: 1.0)
                            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ]);
                  },
                ),
              ),
              SizedBox(width: scale.dp(20)),
              EvTvFocusable(
                key: const Key('ev_tv_credits_play_next'),
                kind: EvTvFocusKind.button,
                focusNode: _playFocus,
                autofocus: _active,
                semanticLabel: '立即播放下一集',
                onActivity: widget.onActivity,
                onKeyEvent: (n, e) => _handleKey(true, n, e),
                onSelect: () => _trigger(widget.onPlayNext),
                builder: (_, focused) => AnimatedContainer(
                  duration: EvDurations.fast,
                  curve: EvCurves.out,
                  height: scale.dp(72),
                  padding: EdgeInsets.symmetric(horizontal: scale.dp(28)),
                  decoration: BoxDecoration(
                    color: focused ? tokens.focusBg : unfocusedBg,
                    borderRadius: BorderRadius.circular(999),
                    border: focused ? null : Border.all(color: unfocusedBorder, width: math.max(1.0, scale.dp(1.5))),
                    boxShadow: focused ? tokens.focusRing(scale) : null,
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    EvIcon(EvIcons.play, size: scale.type.icon(scale.type.label), color: focused ? tokens.focusFg : tokens.ink, forcePaper: tokens.isPaper),
                    SizedBox(width: scale.dp(10)),
                    Text(
                      '立即播放',
                      style: theme.bodyStyle(
                        scale.type.label,
                        fontWeight: FontWeight.w700,
                        color: focused ? tokens.focusFg : tokens.ink,
                        height: 1.0,
                      ),
                    ),
                  ]),
                ),
              ),
              SizedBox(width: scale.dp(18)),
              EvTvFocusable(
                key: const Key('ev_tv_credits_stay'),
                kind: EvTvFocusKind.button,
                focusNode: _stayFocus,
                semanticLabel: '看完片尾',
                onActivity: widget.onActivity,
                onKeyEvent: (n, e) => _handleKey(false, n, e),
                onSelect: _dismissStay,
                builder: (_, focused) => AnimatedContainer(
                  duration: EvDurations.fast,
                  curve: EvCurves.out,
                  height: scale.dp(72),
                  padding: EdgeInsets.symmetric(horizontal: scale.dp(28)),
                  decoration: BoxDecoration(
                    color: focused ? tokens.focusBg : unfocusedBg,
                    borderRadius: BorderRadius.circular(999),
                    border: focused ? null : Border.all(color: unfocusedBorder, width: math.max(1.0, scale.dp(1.5))),
                    boxShadow: focused ? tokens.focusRing(scale) : null,
                  ),
                  child: Center(
                    child: Text(
                      '看完片尾',
                      style: theme.bodyStyle(
                        scale.type.label,
                        fontWeight: FontWeight.w600,
                        color: focused ? tokens.focusFg : tokens.ink,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );

    final animatedPanel = !_animating
        ? panel
        : IgnorePointer(
            ignoring: !_active,
            child: AnimatedBuilder(
              animation: _enter,
              builder: (_, c) => FadeTransition(
                opacity: _fade,
                child: Transform.translate(
                  offset: Offset(scale.dp(32) * (1 - _slide.value), scale.dp(18) * (1 - _slide.value)),
                  child: c,
                ),
              ),
              child: panel,
            ),
          );

    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: FadeTransition(
              opacity: _fade,
              child: ColoredBox(
                key: const Key('ev_tv_credits_scrim'),
                color: tokens.scrim,
              ),
            ),
          ),
          Positioned(
            top: 0,
            bottom: 0,
            right: scale.safeHorizontal,
            child: Center(child: animatedPanel),
          ),
        ],
      ),
    );
  }
}
