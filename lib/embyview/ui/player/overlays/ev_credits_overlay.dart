import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Full-bleed player video frame container.
///
/// Under the unified player layout (A4-3), video always stays full-screen:
/// neither the side panel, bottom drawer, nor credits next-episode card
/// shrinks or clips the video frame.
class EvCreditsVideoFrame extends StatelessWidget {
  const EvCreditsVideoFrame({
    super.key,
    required this.creditsActive,
    required this.panelOpen,
    this.sheetOpen = false,
    this.transparent = false,
    required this.child,
    this.videoAspectRatio = 16 / 9,
    this.onTapMiniVideo,
  });

  final bool creditsActive;
  final bool panelOpen;
  final bool sheetOpen;
  final bool transparent;
  final Widget child;
  final double videoAspectRatio;
  final VoidCallback? onTapMiniVideo;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedPositioned(
          key: const ValueKey('ev_credits_video_frame_pos'),
          duration: const Duration(milliseconds: 300),
          curve: EvCurves.out,
          left: 0,
          top: 0,
          right: 0,
          bottom: 0,
          child: AnimatedContainer(
            key: const Key('ev_credits_video_frame_box'),
            duration: const Duration(milliseconds: 300),
            curve: EvCurves.out,
            transform: Matrix4.identity(),
            transformAlignment: Alignment.bottomLeft,
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: transparent ? const Color(0x00000000) : const Color(0xFF000000),
              borderRadius: BorderRadius.zero,
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}

/// Credits next-episode floating card anchored at bottom-right (`.nextup` in
/// `proto.css` lines 2536–2547). Video remains full-screen and subtitles shift
/// left of this card. Wrapped in [EvFocusFence] while visible so directional
/// keys stay inside the card.
class EvCreditsOverlay extends StatefulWidget {
  const EvCreditsOverlay({
    super.key,
    required this.visible,
    required this.snapshot,
    required this.onPlayNext,
    required this.onStay,
    this.returnFocusNode,
    this.countdownSeconds = 5,
    this.autoTick = true,
  });

  final bool visible;
  final PlaybackSnapshot snapshot;
  final VoidCallback onPlayNext;
  final VoidCallback onStay;
  final FocusNode? returnFocusNode;
  final int countdownSeconds;
  final bool autoTick;

  /// Width of the bottom-right next-episode card for the active viewport
  /// (`min(30rem, 34%)` per `proto.css` line 2538, enforced on both desktop and big-screen).
  static double cardWidth(EvScale s) =>
      math.min(s.rem(30.0), s.size.width * 0.34);

  /// Horizontal margin from the right edge of the viewport to the card.
  static double cardRightMargin(EvScale s) =>
      s.isBig ? s.rem(5.75) : s.rem(3.0);

  /// Right inset applied to subtitles while the credits card is visible so
  /// subtitles shift cleanly to the left of the card.
  static double subtitleRightOffset(EvScale s) =>
      cardWidth(s) + cardRightMargin(s) + s.rem(1.5);

  @override
  State<EvCreditsOverlay> createState() => _EvCreditsOverlayState();
}

class _EvCreditsOverlayState extends State<EvCreditsOverlay> {
  late int _remaining = math.max(0, widget.countdownSeconds);
  int _runId = 0;
  bool _fired = false;
  Timer? _tickTimer, _fireTimer;

  bool get _isActive => widget.visible && widget.snapshot.nextEpisode != null;

  @override
  void initState() {
    super.initState();
    if (_isActive) _startCountdown();
  }

  @override
  void didUpdateWidget(EvCreditsOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasActive = oldWidget.visible && oldWidget.snapshot.nextEpisode != null;
    if (!_isActive) {
      _cancelTimers();
      _fired = false;
      _remaining = math.max(0, widget.countdownSeconds);
      return;
    }
    final reset = !wasActive ||
        oldWidget.snapshot.generation != widget.snapshot.generation ||
        oldWidget.snapshot.nextEpisode?.id != widget.snapshot.nextEpisode?.id ||
        oldWidget.countdownSeconds != widget.countdownSeconds;
    if (reset) {
      _startCountdown();
    } else if (oldWidget.autoTick != widget.autoTick) {
      widget.autoTick ? (_fired ? null : _scheduleTicking()) : _cancelTimers();
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }

  void _cancelTimers() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _fireTimer?.cancel();
    _fireTimer = null;
  }

  void _startCountdown() {
    _cancelTimers();
    _fired = false;
    _runId++;
    _remaining = math.max(0, widget.countdownSeconds);
    if (widget.autoTick) _scheduleTicking();
  }

  void _scheduleTicking() {
    _cancelTimers();
    if (_remaining <= 0) return _scheduleAutoPlayNext();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !_isActive || _fired) return t.cancel();
      final next = math.max(0, _remaining - 1);
      setState(() => _remaining = next);
      if (next <= 0) {
        t.cancel();
        _tickTimer = null;
        _scheduleAutoPlayNext();
      }
    });
  }

  void _scheduleAutoPlayNext() {
    _fireTimer?.cancel();
    _fireTimer = Timer(const Duration(milliseconds: 500), () {
      _fireTimer = null;
      if (!mounted || !_isActive || _fired) return;
      _fired = true;
      widget.onPlayNext();
    });
  }

  void _handlePlayNextTap() {
    _cancelTimers();
    if (_fired) return;
    _fired = true;
    widget.onPlayNext();
  }

  void _handleStayTap() {
    _cancelTimers();
    _fired = true;
    widget.onStay();
  }

  ArtworkPlan? _pickBackdrop(CardArtwork art) {
    if (art.stage.layers.isNotEmpty) return art.stage;
    if (art.landscape.layers.isNotEmpty) return art.landscape;
    if (art.poster.layers.isNotEmpty) return art.poster;
    if (art.backdrops.isNotEmpty) {
      return ArtworkPlan(layers: [ArtworkLayer(source: art.backdrops.first, fit: ArtworkFit.cover)]);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final next = widget.snapshot.nextEpisode;
    final active = _isActive;
    final ringProgress = (_remaining / math.max(1, widget.countdownSeconds)).clamp(0.0, 1.0);
    final eyebrowSize = scale.font(0.875);
    final ringSize = scale.rem(scale.isBig ? 2.5 : 3.25);
    final backdrop = next != null ? _pickBackdrop(next.art) : null;
    final overview = next?.overview?.trim();
    final cardW = EvCreditsOverlay.cardWidth(scale);
    final rightMargin = EvCreditsOverlay.cardRightMargin(scale);
    final radiusVal = scale.rem(1.0);
    final topRadius = BorderRadius.vertical(top: Radius.circular(radiusVal));
    final bottomRadius = BorderRadius.vertical(bottom: Radius.circular(radiusVal));
    final cardRadius = BorderRadius.circular(radiusVal);

    Widget buildCard(MediaCard nextEp) {
      final infoBoxContent = Container(
        padding: EdgeInsets.fromLTRB(
          scale.rem(1.25),
          scale.rem(1.0),
          scale.rem(1.25),
          scale.rem(1.25),
        ),
        decoration: BoxDecoration(
          color: scale.isBig
              ? const Color(0xF5121214)
              : const Color.fromRGBO(18, 18, 20, 0.92),
          borderRadius: bottomRadius,
        ),
        child: EvOnImage(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nextEp.episodeNumber != null ? '下一集 · 第 ${nextEp.episodeNumber} 集' : '下一集',
                style: theme
                    .bodyStyle(
                      eyebrowSize,
                      fontWeight: FontWeight.w600,
                      color: const Color.fromRGBO(255, 255, 255, 0.62),
                    )
                    .copyWith(letterSpacing: eyebrowSize * 0.12),
              ),
              SizedBox(height: scale.rem(0.375)),
              Text(
                nextEp.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(
                  scale.font(1.25),
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFFFFFFF),
                  height: 1.25,
                ),
              ),
              if (overview != null && overview.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: scale.rem(0.375)),
                  child: Text(
                    overview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(
                      scale.font(0.9375),
                      color: const Color.fromRGBO(255, 255, 255, 0.78),
                      height: 1.5,
                    ),
                  ),
                ),
              SizedBox(height: scale.rem(1.0)),
              Wrap(
                spacing: scale.rem(scale.isBig ? 0.5 : 0.75),
                runSpacing: scale.rem(0.625),
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    key: const Key('ev_credits_countdown'),
                    width: ringSize,
                    height: ringSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(_runId),
                            tween: Tween(begin: 1.0, end: ringProgress),
                            duration: const Duration(seconds: 1),
                            curve: Curves.linear,
                            builder: (_, v, _) => CustomPaint(
                              painter: _CountdownRingPainter(
                                progress: v,
                                strokeWidth: scale.rem(0.16),
                              ),
                            ),
                          ),
                        ),
                        Text(
                          '$_remaining',
                          style: theme
                              .bodyStyle(
                                scale.font(scale.isBig ? 0.9375 : 1.125),
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFFFFFF),
                              )
                              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ],
                    ),
                  ),
                  EvFocusFenceSelected(
                    child: scale.isBig
                        ? EvInteractive(
                            key: const Key('ev_credits_play_next'),
                            label: '立即播放',
                            onTap: _handlePlayNextTap,
                            builder: (_, hov, foc) => Container(
                              height: scale.buttonHeight,
                              padding: EdgeInsets.symmetric(horizontal: scale.rem(0.9)),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF5F5F7),
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: foc
                                    ? [
                                        BoxShadow(
                                          spreadRadius: scale.rem(0.18),
                                          color: const Color.fromRGBO(255, 255, 255, 0.35),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: scale.rem(0.35),
                                children: [
                                  EvIcon(EvIcons.play, size: scale.rem(1.0), color: const Color(0xFF0B0B0D), active: true),
                                  Text(
                                    '立即播放',
                                    style: theme.bodyStyle(
                                      scale.font(0.9375),
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF0B0B0D),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : EvButton.primary(
                            key: const Key('ev_credits_play_next'),
                            icon: EvIcons.play,
                            label: '立即播放',
                            onPressed: _handlePlayNextTap,
                          ),
                  ),
                  if (scale.isBig)
                    EvInteractive(
                      key: const Key('ev_credits_stay'),
                      label: '看完片尾',
                      onTap: _handleStayTap,
                      builder: (_, hov, foc) => Container(
                        height: scale.buttonHeight,
                        padding: EdgeInsets.symmetric(horizontal: scale.rem(0.9)),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: foc
                              ? const Color(0xFFF5F5F7)
                              : (hov
                                  ? const Color.fromRGBO(255, 255, 255, 0.22)
                                  : const Color.fromRGBO(255, 255, 255, 0.14)),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '看完片尾',
                          style: theme.bodyStyle(
                            scale.font(0.9375),
                            fontWeight: FontWeight.w600,
                            color: foc
                                ? const Color(0xFF0B0B0D)
                                : const Color(0xFFF5F5F7),
                          ),
                        ),
                      ),
                    )
                  else
                    EvButton.ghost(
                      key: const Key('ev_credits_stay'),
                      label: '看完片尾',
                      onPressed: _handleStayTap,
                    ),
                ],
              ),
            ],
          ),
        ),
      );

      Widget card = Container(
        key: const Key('ev_credits_card'),
        width: cardW,
        decoration: BoxDecoration(
          borderRadius: cardRadius,
          border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.12)),
          boxShadow: [
            BoxShadow(
              offset: Offset(0, scale.rem(0.75)),
              blurRadius: scale.rem(2.5),
              color: const Color.fromRGBO(0, 0, 0, 0.55),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: cardRadius,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: topRadius,
                  child: backdrop != null
                      ? EvArtwork(
                          plan: backdrop,
                          overrideFit: BoxFit.cover,
                          animateFade: false,
                          showFallbackTitle: false,
                        )
                      : const ColoredBox(color: Color(0xFF18181D)),
                ),
              ),
              if (scale.isBig)
                infoBoxContent
              else
                ClipRRect(
                  borderRadius: bottomRadius,
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                    child: infoBoxContent,
                  ),
                ),
            ],
          ),
        ),
      );

      if (active) {
        card = EvFocusFence(
          key: const ValueKey('ev_credits_focus_fence'),
          onDismiss: _handleStayTap,
          returnFocusNode: widget.returnFocusNode,
          debugLabel: 'ev_credits_card',
          child: card,
        );
      }
      return card;
    }

    return Stack(
      key: const Key('ev_player_credits_overlay'),
      fit: StackFit.expand,
      children: [
        if (next != null)
          Positioned(
            right: rightMargin,
            bottom: scale.rem(1.75),
            width: cardW,
            child: ExcludeFocus(
              excluding: !active,
              child: IgnorePointer(
                ignoring: !active,
                child: AnimatedSlide(
                  offset: active ? Offset.zero : const Offset(0, 0.08),
                  duration: const Duration(milliseconds: 600),
                  curve: EvCurves.out,
                  child: AnimatedOpacity(
                    opacity: active ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 500),
                    curve: EvCurves.soft,
                    child: buildCard(next),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  const _CountdownRingPainter({required this.progress, required this.strokeWidth});

  final double progress, strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(0.0, (size.shortestSide - strokeWidth) / 2);
    if (radius <= 0) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.drawCircle(center, radius, p..color = const Color.fromRGBO(255, 255, 255, 0.2));
    final clamped = progress.clamp(0.0, 1.0);
    if (clamped > 0) {
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), -math.pi / 2, 2 * math.pi * clamped, false, p..color = const Color(0xFFFFFFFF));
    }
  }

  @override
  bool shouldRepaint(_CountdownRingPainter old) => old.progress != progress || old.strokeWidth != strokeWidth;
}
