import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';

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

/// Shrinks `session.videoSurface()` in-place to the bottom-left mini frame during credits.
class EvTvCreditsVideoFrame extends StatelessWidget {
  const EvTvCreditsVideoFrame({super.key, required this.creditsActive, this.nextEpisode, required this.child});
  final bool creditsActive;
  final MediaCard? nextEpisode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final miniW = scale.dp(691), miniH = miniW * 9 / 16;
    final left = creditsActive ? scale.safeHorizontal : 0.0, bottom = creditsActive ? scale.dp(96) : 0.0;
    final dur = creditsActive ? EvDurations.slow : EvDurations.medium;
    return LayoutBuilder(builder: (context, constraints) {
      final full = Offset.zero & constraints.biggest;
      final target = creditsActive
          ? Rect.fromLTWH(left, math.max(0.0, full.height - bottom - miniH), miniW, miniH)
          : full;
      return TweenAnimationBuilder<Rect?>(
        tween: RectTween(end: target),
        duration: dur,
        curve: EvCurves.out,
        child: child,
        builder: (_, rect, video) {
          final frame = rect!;
          final radius = scale.dp(28) * ((full.width - frame.width) / math.max(1.0, full.width - miniW)).clamp(0.0, 1.0);
          final rounded = RRect.fromRectAndRadius(frame, Radius.circular(radius));
          return Stack(fit: StackFit.expand, children: [
            // The native video surface occupies this exact rectangle. Never
            // paint the Flutter backdrop into it, including during animation.
            if (frame != full) ClipPath(
              clipper: _OutsideVideoFrame(rounded),
              child: Stack(fit: StackFit.expand, children: [
                EvTvCreditsBackdrop(visible: creditsActive, nextEpisode: nextEpisode),
                if (radius > 0)
                  Positioned.fromRect(rect: frame, child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      boxShadow: [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.60), offset: Offset(0, scale.dp(8)), blurRadius: scale.dp(12))],
                    ),
                  )),
              ]),
            ),
            Positioned.fromRect(
              key: const Key('ev_tv_credits_video_pos'),
              rect: frame,
              child: ClipRRect(
                key: const Key('ev_tv_credits_video_box'),
                borderRadius: BorderRadius.circular(radius),
                clipBehavior: radius > 0 ? Clip.antiAlias : Clip.none,
                child: Stack(fit: StackFit.expand, children: [
                  video!,
                  if (creditsActive)
                    Positioned(left: scale.dp(18), bottom: scale.dp(15), child: IgnorePointer(child: Container(
                      key: const Key('ev_tv_credits_mini_badge'),
                      padding: EdgeInsets.symmetric(horizontal: scale.dp(13), vertical: scale.dp(5)),
                      decoration: BoxDecoration(color: const Color.fromRGBO(0, 0, 0, 0.65), borderRadius: BorderRadius.circular(999)),
                      child: Text('片尾继续播放中', style: theme.bodyStyle(scale.auxFont(19), color: const Color(0xFFFFFFFF), height: 1.0)),
                    ))),
                ]),
              ),
            ),
          ]);
        },
      );
    });
  }
}

class _OutsideVideoFrame extends CustomClipper<Path> {
  const _OutsideVideoFrame(this.frame);
  final RRect frame;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addRRect(frame);

  @override
  bool shouldReclip(_OutsideVideoFrame oldClipper) => oldClipper.frame != frame;
}

/// Soft upscaled 64px backdrop behind the shrunken credits video (zero real-time blur).
class EvTvCreditsBackdrop extends StatelessWidget {
  const EvTvCreditsBackdrop({super.key, required this.visible, required this.nextEpisode});
  final bool visible;
  final MediaCard? nextEpisode;

  @override
  Widget build(BuildContext context) {
    final ep = nextEpisode;
    final bg = ep == null ? null : (ep.art.landscape.layers.firstOrNull?.source ?? ep.art.stage.layers.firstOrNull?.source ?? ep.art.backdrops.firstOrNull ?? ep.art.poster.layers.firstOrNull?.source);
    return IgnorePointer(
      child: EvTvVisibilityFade(
        visible: visible && ep != null, duration: EvDurations.slow, curve: EvCurves.soft,
        child: RepaintBoundary(
          child: Stack(key: const Key('ev_tv_credits_backdrop'), fit: StackFit.expand, children: [
            const ColoredBox(color: Color(0xFF09090B)),
            if (bg != null) ClipRect(child: Transform.scale(scale: 1.15, child: Image(
              key: ValueKey('ev_tv_credits_bg_${bg.cacheKey}'),
              image: ResizeImage.resizeIfNeeded(64, null, bg.imageForWidth(64)),
              fit: BoxFit.cover, filterQuality: FilterQuality.low, errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ))),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.centerLeft, end: Alignment.centerRight, stops: [0, 0.55, 1],
              colors: [Color.fromRGBO(0, 0, 0, 0.58), Color.fromRGBO(0, 0, 0, 0.80), Color.fromRGBO(0, 0, 0, 0.88)],
            ))),
          ]),
        ),
      ),
    );
  }
}

/// Right-side next-episode panel with linear 5s countdown ring, 「立即播放」 & 「看完片尾」.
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
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    widget.onActivity?.call();
    final a = EvTvGamepadMapper.resolveEvent(event);
    if (a == EvTvAction.right && primary && evTvFocusUsable(_stayFocus)) { _stayFocus.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.left && !primary && evTvFocusUsable(_playFocus)) { _playFocus.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { _dismissStay(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() { _enter.dispose(); _ring.dispose(); _playFocus.dispose(); _stayFocus.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final next = widget.snapshot.nextEpisode;
    if ((!_active && !_animating) || next == null) return const SizedBox.shrink();
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final epNum = next.episodeNumber, rawTitle = next.title.trim();
    final heading = (epNum != null && epNum > 0)
        ? (rawTitle.isNotEmpty && !evIsGenericEpisodeTitle(rawTitle, episodeNumber: epNum) ? '第 $epNum 集 · $rawTitle' : '第 $epNum 集')
        : rawTitle;
    final still = next.art.landscape.layers.isNotEmpty ? next.art.landscape
        : next.art.stage.layers.isNotEmpty ? next.art.stage
        : next.art.backdrops.isNotEmpty ? ArtworkPlan(layers: [ArtworkLayer(source: next.art.backdrops.first, fit: ArtworkFit.cover)], fallbackTitle: next.title)
        : next.art.poster;
    final overview = next.overview?.trim() ?? '';
    final durText = next.duration != null && next.duration! > Duration.zero ? evTvFormatDuration(next.duration!) : '';
    final ringSz = scale.dp(39), totalSec = math.max(1, (widget.countdownDuration.inMilliseconds / 1000).ceil());

    List<BoxShadow> ringShadows() => [
      BoxShadow(color: const Color.fromRGBO(255, 255, 255, 0.30), spreadRadius: scale.dp(5)),
      BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.45), offset: Offset(0, scale.dp(6)), blurRadius: scale.dp(12)),
    ];

    final panel = RepaintBoundary(
      child: Column(key: const Key('ev_tv_credits_overlay'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('下一集', key: const Key('ev_tv_credits_kicker'),
          style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w700, color: const Color(0xFFF3B48F)).copyWith(letterSpacing: scale.dp(2.4))),
        SizedBox(height: scale.dp(16)),
        EvTvArtwork(plan: still, designWidth: 540, width: scale.dp(540), height: scale.dp(540) * 9 / 16,
          borderRadius: BorderRadius.circular(scale.dp(20)), overrideFit: BoxFit.cover, deferDuringFastScroll: false, fadeIn: false, showFallbackTitle: false),
        SizedBox(height: scale.dp(22)),
        Text(heading, key: const Key('ev_tv_credits_title'), maxLines: 2, overflow: TextOverflow.ellipsis,
          style: theme.displayStyle(scale.displayFont(38), color: const Color(0xFFFFFFFF), height: 1.15)),
        if (overview.isNotEmpty) ...[
          SizedBox(height: scale.dp(12)),
          Text(overview, key: const Key('ev_tv_credits_overview'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.bodyFont(23), color: const Color.fromRGBO(255, 255, 255, 0.78), height: 1.55)),
        ],
        if (durText.isNotEmpty) ...[
          SizedBox(height: scale.dp(8)),
          Text(durText, style: theme.bodyStyle(scale.auxFont(20), color: const Color.fromRGBO(255, 255, 255, 0.60))),
        ],
        SizedBox(height: scale.dp(24)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          EvTvFocusable(
            key: const Key('ev_tv_credits_play_next'), kind: EvTvFocusKind.button, focusNode: _playFocus,
            semanticLabel: '立即播放下一集', onActivity: widget.onActivity, onKeyEvent: (n, e) => _handleKey(true, n, e),
            onSelect: () => _trigger(widget.onPlayNext),
            builder: (_, focused) => AnimatedContainer(
              duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(60), padding: EdgeInsets.only(left: scale.dp(13), right: scale.dp(24)),
              decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(999), boxShadow: focused ? ringShadows() : null),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(key: const Key('ev_tv_credits_countdown_ring'), width: ringSz, height: ringSz, child: AnimatedBuilder(
                  animation: _ring,
                  builder: (_, _) {
                    final p = (1.0 - _ring.value).clamp(0.0, 1.0), secs = (p * totalSec).ceil().clamp(0, totalSec);
                    return Stack(alignment: Alignment.center, children: [
                      CustomPaint(size: Size.square(ringSz), painter: EvTvCountdownRingPainter(progress: p, trackColor: const Color.fromRGBO(11, 11, 13, 0.20), arcColor: const Color(0xFF0B0B0D), strokeWidth: math.max(2.0, scale.dp(3.4)))),
                      Text('$secs', key: const Key('ev_tv_credits_countdown_value'), style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w700, color: const Color(0xFF0B0B0D), height: 1.0).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    ]);
                  },
                )),
                SizedBox(width: scale.dp(10)),
                Text('立即播放', style: theme.bodyStyle(scale.bodyFont(23), fontWeight: FontWeight.w700, color: const Color(0xFF0B0B0D), height: 1.0)),
              ]),
            ),
          ),
          SizedBox(width: scale.dp(14)),
          EvTvFocusable(
            key: const Key('ev_tv_credits_stay'), kind: EvTvFocusKind.button, focusNode: _stayFocus,
            semanticLabel: '看完片尾', onActivity: widget.onActivity, onKeyEvent: (n, e) => _handleKey(false, n, e),
            onSelect: _dismissStay,
            builder: (_, focused) => AnimatedContainer(
              duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(60), padding: EdgeInsets.symmetric(horizontal: scale.dp(24)),
              decoration: BoxDecoration(color: focused ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.16), borderRadius: BorderRadius.circular(999), boxShadow: focused ? ringShadows() : null),
              child: Center(child: Text('看完片尾', style: theme.bodyStyle(scale.bodyFont(23), fontWeight: FontWeight.w600, color: focused ? const Color(0xFF0B0B0D) : const Color(0xFFFFFFFF), height: 1.0))),
            ),
          ),
        ]),
      ]),
    );

    final content = !_animating ? panel : IgnorePointer(
      ignoring: !_active,
      child: AnimatedBuilder(animation: _enter, builder: (_, c) => FadeTransition(
        opacity: _fade, child: Transform.translate(offset: Offset(scale.dp(32) * (1 - _slide.value), scale.dp(18) * (1 - _slide.value)), child: c),
      ), child: panel),
    );
    return Positioned(left: scale.dp(915), right: scale.safeHorizontal, bottom: scale.dp(96), child: content);
  }
}
