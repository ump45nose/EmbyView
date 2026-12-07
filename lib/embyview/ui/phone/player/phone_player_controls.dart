import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';

/// Formats a playback duration as `M:SS` or `H:MM:SS`.
String formatPlayerTime(Duration d) {
  final totalSeconds = d.inSeconds.abs();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final secStr = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final minStr = minutes.toString().padLeft(2, '0');
    return '$hours:$minStr:$secStr';
  }
  return '$minutes:$secStr';
}

/// Formats a signed seek delta such as `+ 08:12` or `− 01:05`.
String formatSeekDelta(Duration delta) {
  final sign = delta.isNegative ? '−' : '+';
  final totalSeconds = delta.inSeconds.abs();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final minStr = minutes.toString().padLeft(2, '0');
  final secStr = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$sign $hours:$minStr:$secStr';
  }
  return '$sign $minStr:$secStr';
}

/// Formats playback speed label such as `1.0×`, `1.25×`, `1.5×`.
String formatSpeedLabel(double speed) {
  if ((speed - speed.roundToDouble()).abs() < 0.001) {
    return '${speed.toStringAsFixed(1)}×';
  }
  final s = speed.toStringAsFixed(2);
  if (s.endsWith('0')) {
    return '${s.substring(0, s.length - 1)}×';
  }
  return '$s×';
}

/// Cinema-dark overlay glass (`.oglass` in `phone.css`).
class PhonePlayerGlass extends StatelessWidget {
  const PhonePlayerGlass({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.width,
    this.height,
    this.padding,
    this.color = const Color.fromRGBO(28, 28, 33, 0.46),
  });

  final Widget child;
  final double borderRadius;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: radius,
            border: Border.all(
              color: const Color.fromRGBO(255, 255, 255, 0.10),
              width: 1,
            ),
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned(
                top: 0,
                left: 6,
                right: 6,
                height: 1,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.fromRGBO(255, 255, 255, 0.22),
                  ),
                ),
              ),
              if (padding != null)
                Padding(padding: padding!, child: child)
              else
                child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Gradient scrim behind player controls (`.pscrim`).
class PhonePlayerScrim extends StatelessWidget {
  const PhonePlayerScrim({super.key, this.opacity = 1.0});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.0, 0.30, 0.58, 1.0],
              colors: [
                Color.fromRGBO(0, 0, 0, 0.62),
                Color.fromRGBO(0, 0, 0, 0.0),
                Color.fromRGBO(0, 0, 0, 0.0),
                Color.fromRGBO(0, 0, 0, 0.72),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Top bar with back button, title/subtitle, and optional right action icons (`.ptop`).
class PhonePlayerTopBar extends StatelessWidget {
  const PhonePlayerTopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.showActions = true,
    this.onBack,
    this.onSubtitles,
    this.onAudio,
    this.onPip,
    this.onLock,
    this.onMore,
  });

  final String title;
  final String? subtitle;
  final bool showActions;
  final VoidCallback? onBack;
  final VoidCallback? onSubtitles;
  final VoidCallback? onAudio;
  final VoidCallback? onPip;
  final VoidCallback? onLock;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 28, 0),
      child: Row(
        children: [
          _PlayerIconBtn(
            key: const Key('phone_player_back'),
            icon: EvIcons.left,
            label: '返回',
            onTap: onBack,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(
                    16,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFF5F5F7),
                    height: 1.25,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(
                      14,
                      fontWeight: FontWeight.w400,
                      color: const Color.fromRGBO(235, 235, 245, 0.70),
                      height: 1.25,
                    ),
                  ),
              ],
            ),
          ),
          if (showActions) ...[
            const SizedBox(width: 8),
            _PlayerIconBtn(
              key: const Key('phone_player_cc'),
              icon: EvIcons.cc,
              label: '字幕',
              onTap: onSubtitles,
            ),
            const SizedBox(width: 8),
            _PlayerIconBtn(
              key: const Key('phone_player_audio'),
              icon: EvIcons.audio,
              label: '音轨',
              onTap: onAudio,
            ),
            const SizedBox(width: 8),
            _PlayerIconBtn(
              key: const Key('phone_player_pip'),
              icon: EvIcons.pipPhone,
              label: '画中画',
              onTap: onPip,
            ),
            const SizedBox(width: 8),
            _PlayerIconBtn(
              key: const Key('phone_player_lock'),
              icon: EvIcons.lock,
              label: '锁定',
              onTap: onLock,
            ),
            const SizedBox(width: 8),
            _PlayerIconBtn(
              key: const Key('phone_player_more'),
              icon: EvIcons.more,
              label: '更多',
              onTap: onMore,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayerIconBtn extends StatelessWidget {
  const _PlayerIconBtn({
    super.key,
    required this.icon,
    required this.label,
    this.size = 44,
    this.iconSize = 24,
    this.onTap,
  });

  final EvIconData icon;
  final String label;
  final double size;
  final double iconSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: EvIcon(
              icon,
              size: iconSize,
              color: const Color(0xFFFFFFFF),
              forcePaper: false,
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive progress bar with intro segment highlight, buffer fill, and knob (`.pbar`).
class PhonePlayerProgressBar extends StatefulWidget {
  const PhonePlayerProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.bufferedUntil,
    this.introRange,
    this.showKnob = true,
    this.onTapSeek,
    this.onScrubStart,
    this.onScrubUpdate,
    this.onScrubEnd,
  });

  final Duration position;
  final Duration duration;
  final Duration bufferedUntil;
  final TimeRange? introRange;
  final bool showKnob;
  final ValueChanged<Duration>? onTapSeek;
  final ValueChanged<Duration>? onScrubStart;
  final ValueChanged<Duration>? onScrubUpdate;
  final ValueChanged<Duration>? onScrubEnd;

  @override
  State<PhonePlayerProgressBar> createState() => _PhonePlayerProgressBarState();
}

class _PhonePlayerProgressBarState extends State<PhonePlayerProgressBar> {
  bool _dragging = false;
  Duration _dragTarget = Duration.zero;

  double _fraction(Duration d) {
    if (widget.duration.inMilliseconds <= 0) return 0;
    return (d.inMilliseconds / widget.duration.inMilliseconds).clamp(0.0, 1.0);
  }

  Duration _positionForDx(double dx, double width) {
    if (width <= 0 || widget.duration.inMilliseconds <= 0) return Duration.zero;
    final frac = (dx / width).clamp(0.0, 1.0);
    return Duration(
      milliseconds: (widget.duration.inMilliseconds * frac).round(),
    );
  }

  void _finishDrag() {
    if (!_dragging) return;
    _dragging = false;
    widget.onScrubEnd?.call(_dragTarget);
  }

  @override
  Widget build(BuildContext context) {
    final displayPos = _dragging ? _dragTarget : widget.position;
    final posFrac = _fraction(displayPos);
    final bufFrac = math.max(posFrac, _fraction(widget.bufferedUntil));
    final introStartFrac =
        widget.introRange == null ? null : _fraction(widget.introRange!.start);
    final introEndFrac =
        widget.introRange == null ? null : _fraction(widget.introRange!.end);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          key: const Key('phone_player_progress_bar'),
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            if (_dragging) return;
            final target = _positionForDx(d.localPosition.dx, width);
            if (widget.onTapSeek != null) {
              widget.onTapSeek!(target);
            } else {
              widget.onScrubEnd?.call(target);
            }
          },
          onHorizontalDragStart: (d) {
            _dragging = true;
            _dragTarget = _positionForDx(d.localPosition.dx, width);
            widget.onScrubStart?.call(_dragTarget);
          },
          onHorizontalDragUpdate: (d) {
            if (!_dragging) return;
            _dragTarget = _positionForDx(d.localPosition.dx, width);
            widget.onScrubUpdate?.call(_dragTarget);
          },
          onHorizontalDragEnd: (_) => _finishDrag(),
          onHorizontalDragCancel: _finishDrag,
          child: SizedBox(
            height: 28,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: [
                // Background track
                Container(
                  height: 5,
                  width: width,
                  decoration: BoxDecoration(
                    color: const Color.fromRGBO(255, 255, 255, 0.28),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                // Intro highlight segment
                if (introStartFrac != null &&
                    introEndFrac != null &&
                    introEndFrac > introStartFrac)
                  Positioned(
                    left: width * introStartFrac,
                    width: math.max(4, width * (introEndFrac - introStartFrac)),
                    child: Container(
                      height: 11,
                      decoration: BoxDecoration(
                        color: const Color.fromRGBO(255, 200, 120, 0.55),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                // Buffered bar
                Container(
                  height: 5,
                  width: width * bufFrac,
                  decoration: BoxDecoration(
                    color: const Color.fromRGBO(255, 255, 255, 0.36),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                // Current progress bar
                Container(
                  height: 5,
                  width: width * posFrac,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                // Knob
                if (widget.showKnob)
                  Positioned(
                    left: (width * posFrac - 8).clamp(0.0, math.max(0.0, width - 16)),
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFFFFFFFF),
                        boxShadow: [
                          BoxShadow(
                            offset: Offset(0, 1),
                            blurRadius: 6,
                            color: Color.fromRGBO(0, 0, 0, 0.40),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Main playback controls overlay matching `U3-controls`.
class PhonePlayerControlsOverlay extends StatelessWidget {
  const PhonePlayerControlsOverlay({
    super.key,
    required this.title,
    this.subtitle,
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.bufferedUntil,
    required this.playbackSpeed,
    this.introRange,
    this.showSkipIntro = false,
    this.showCreditsNext = false,
    this.creditsSecondsLeft = 5,
    this.creditsProgress = 0.0,
    this.onBack,
    this.onSubtitles,
    this.onAudio,
    this.onPip,
    this.onLock,
    this.onMore,
    this.onTogglePlayPause,
    this.onSeekBack10,
    this.onSeekForward10,
    this.onSpeedTap,
    this.onSkipIntro,
    this.onPlayNext,
    this.onDismissCredits,
    this.onTapSeek,
    this.onScrubStart,
    this.onScrubUpdate,
    this.onScrubEnd,
  });

  final String title;
  final String? subtitle;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final Duration bufferedUntil;
  final double playbackSpeed;
  final TimeRange? introRange;
  final bool showSkipIntro;
  final bool showCreditsNext;
  final int creditsSecondsLeft;
  final double creditsProgress;
  final VoidCallback? onBack;
  final VoidCallback? onSubtitles;
  final VoidCallback? onAudio;
  final VoidCallback? onPip;
  final VoidCallback? onLock;
  final VoidCallback? onMore;
  final VoidCallback? onTogglePlayPause;
  final VoidCallback? onSeekBack10;
  final VoidCallback? onSeekForward10;
  final VoidCallback? onSpeedTap;
  final VoidCallback? onSkipIntro;
  final VoidCallback? onPlayNext;
  final VoidCallback? onDismissCredits;
  final ValueChanged<Duration>? onTapSeek;
  final ValueChanged<Duration>? onScrubStart;
  final ValueChanged<Duration>? onScrubUpdate;
  final ValueChanged<Duration>? onScrubEnd;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final remaining = duration > position ? duration - position : Duration.zero;
    return Stack(
      key: const Key('phone_player_controls'),
      fit: StackFit.expand,
      children: [
        const Positioned.fill(child: PhonePlayerScrim()),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: PhonePlayerTopBar(
            title: title,
            subtitle: subtitle,
            onBack: onBack,
            onSubtitles: onSubtitles,
            onAudio: onAudio,
            onPip: onPip,
            onLock: onLock,
            onMore: onMore,
          ),
        ),
        // Center transport controls (.pmid)
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PlayerIconBtn(
                key: const Key('phone_player_back10'),
                icon: EvIcons.back10,
                label: '后退 10 秒',
                size: 56,
                iconSize: 34,
                onTap: onSeekBack10,
              ),
              const SizedBox(width: 56),
              Semantics(
                button: true,
                label: isPlaying ? '暂停' : '播放',
                child: GestureDetector(
                  key: const Key('phone_player_play_pause'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onTogglePlayPause,
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF8F5B38),
                      border: Border.all(
                        color: const Color.fromRGBO(255, 255, 255, 0.16),
                        width: 1,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          offset: Offset(0, 4),
                          blurRadius: 16,
                          color: Color.fromRGBO(0, 0, 0, 0.35),
                        ),
                      ],
                    ),
                    child: Center(
                      child: EvIcon(
                        isPlaying ? EvIcons.pause : EvIcons.play,
                        size: 34,
                        color: const Color(0xFFFFFFFF),
                        forcePaper: false,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 56),
              _PlayerIconBtn(
                key: const Key('phone_player_fwd10'),
                icon: EvIcons.fwd10,
                label: '前进 10 秒',
                size: 56,
                iconSize: 34,
                onTap: onSeekForward10,
              ),
            ],
          ),
        ),
        // Bottom controls (.pbot)
        Positioned(
          left: 28,
          right: 28,
          bottom: math.max(16.0, MediaQuery.paddingOf(context).bottom + 10.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Semantics(
                    button: true,
                    label: '倍速 ${formatSpeedLabel(playbackSpeed)}',
                    child: GestureDetector(
                      key: const Key('phone_player_speed_pill'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onSpeedTap,
                      child: PhonePlayerGlass(
                        height: 44,
                        borderRadius: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Center(
                          child: Text(
                            formatSpeedLabel(playbackSpeed),
                            style: theme
                                .bodyStyle(
                                  15,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFFF5F5F7),
                                )
                                .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (showSkipIntro) ...[
                    const SizedBox(width: 10),
                    PhonePlayerActionPill(
                      key: const Key('phone_player_skip_intro'),
                      label: '跳过片头',
                      onTap: onSkipIntro,
                    ),
                  ] else if (showCreditsNext) ...[
                    const SizedBox(width: 10),
                    if (onDismissCredits != null) ...[
                      Semantics(
                        button: true,
                        label: '取消自动播放下一集',
                        child: GestureDetector(
                          key: const Key('phone_player_dismiss_credits'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onDismissCredits,
                          child: const PhonePlayerGlass(
                            width: 44,
                            height: 44,
                            borderRadius: 22,
                            child: Center(
                              child: EvIcon(
                                EvIcons.x,
                                size: 18,
                                color: Color(0xFFF5F5F7),
                                forcePaper: false,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    PhonePlayerActionPill(
                      key: const Key('phone_player_next_episode'),
                      label: '下一集 · $creditsSecondsLeft',
                      progress: creditsProgress,
                      onTap: onPlayNext,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              PhonePlayerProgressBar(
                position: position,
                duration: duration,
                bufferedUntil: bufferedUntil,
                introRange: introRange,
                onTapSeek: onTapSeek,
                onScrubStart: onScrubStart,
                onScrubUpdate: onScrubUpdate,
                onScrubEnd: onScrubEnd,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    formatPlayerTime(position),
                    style: theme
                        .bodyStyle(
                          14,
                          color: const Color.fromRGBO(235, 235, 245, 0.80),
                        )
                        .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                  ),
                  Text(
                    '−${formatPlayerTime(remaining)}',
                    style: theme
                        .bodyStyle(
                          14,
                          color: const Color.fromRGBO(235, 235, 245, 0.80),
                        )
                        .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// White action pill used for「跳过片头」and「下一集 · 5」.
class PhonePlayerActionPill extends StatelessWidget {
  const PhonePlayerActionPill({
    super.key,
    required this.label,
    this.progress,
    this.onTap,
  });

  final String label;
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Container(
            height: 44,
            color: const Color(0xFFF5F5F7),
            child: Stack(
              children: [
                if (progress != null)
                  Positioned.fill(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress!.clamp(0.0, 1.0),
                        child: const ColoredBox(
                          color: Color.fromRGBO(0, 0, 0, 0.12),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: theme
                              .bodyStyle(
                                15,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF0B0B0D),
                              )
                              .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                        ),
                        const SizedBox(width: 8),
                        const EvIcon(
                          EvIcons.next,
                          size: 18,
                          color: Color(0xFF0B0B0D),
                          forcePaper: false,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating skip-intro or next-episode pill shown even when main controls are hidden.
class PhonePlayerFloatingPrompt extends StatelessWidget {
  const PhonePlayerFloatingPrompt({
    super.key,
    required this.showSkipIntro,
    required this.showCreditsNext,
    required this.creditsSecondsLeft,
    required this.creditsProgress,
    this.onSkipIntro,
    this.onPlayNext,
    this.onDismissCredits,
  });

  final bool showSkipIntro;
  final bool showCreditsNext;
  final int creditsSecondsLeft;
  final double creditsProgress;
  final VoidCallback? onSkipIntro;
  final VoidCallback? onPlayNext;
  final VoidCallback? onDismissCredits;

  @override
  Widget build(BuildContext context) {
    if (!showSkipIntro && !showCreditsNext) return const SizedBox.shrink();
    return Positioned(
      right: 28,
      bottom: 24,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showCreditsNext && onDismissCredits != null) ...[
            Semantics(
              button: true,
              label: '取消自动播放下一集',
              child: GestureDetector(
                key: const Key('phone_player_dismiss_credits'),
                behavior: HitTestBehavior.opaque,
                onTap: onDismissCredits,
                child: const PhonePlayerGlass(
                  width: 44,
                  height: 44,
                  borderRadius: 22,
                  child: Center(
                    child: EvIcon(
                      EvIcons.x,
                      size: 18,
                      color: Color(0xFFF5F5F7),
                      forcePaper: false,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (showSkipIntro)
            PhonePlayerActionPill(
              key: const Key('phone_player_skip_intro'),
              label: '跳过片头',
              onTap: onSkipIntro,
            )
          else if (showCreditsNext)
            PhonePlayerActionPill(
              key: const Key('phone_player_next_episode'),
              label: '下一集 · $creditsSecondsLeft',
              progress: creditsProgress,
              onTap: onPlayNext,
            ),
        ],
      ),
    );
  }
}

/// Scrubbing / seeking overlay matching `U3-seek`.
class PhonePlayerSeekOverlay extends StatelessWidget {
  const PhonePlayerSeekOverlay({
    super.key,
    required this.title,
    this.subtitle,
    required this.targetPosition,
    required this.delta,
    required this.duration,
    required this.bufferedUntil,
    this.introRange,
    this.thumbnail,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final Duration targetPosition;
  final Duration delta;
  final Duration duration;
  final Duration bufferedUntil;
  final TimeRange? introRange;
  final ImageProvider<Object>? thumbnail;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final remaining =
        duration > targetPosition ? duration - targetPosition : Duration.zero;
    final frac = duration.inMilliseconds > 0
        ? (targetPosition.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const barInset = 28.0;
        const thumbW = 176.0;
        const thumbH = 99.0;
        final trackW = math.max(0.0, width - barInset * 2);
        final thumbLeft = (barInset + trackW * frac - thumbW / 2)
            .clamp(barInset, math.max(barInset, width - barInset - thumbW))
            .toDouble();

        return IgnorePointer(
          child: Stack(
            key: const Key('phone_player_seek_overlay'),
            fit: StackFit.expand,
            children: [
            const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.40)),
            const Positioned.fill(child: PhonePlayerScrim()),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: PhonePlayerTopBar(
                title: title,
                subtitle: subtitle,
                showActions: false,
                onBack: onBack,
              ),
            ),
            // Large centered target time + delta
            Positioned(
              left: 0,
              right: 0,
              top: 108,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatPlayerTime(targetPosition),
                    style: theme
                        .bodyStyle(
                          44,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFF5F5F7),
                          height: 1.0,
                        )
                        .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatSeekDelta(delta),
                    style: theme
                        .bodyStyle(
                          17,
                          fontWeight: FontWeight.w400,
                          color: const Color.fromRGBO(235, 235, 245, 0.80),
                        )
                        .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                  ),
                ],
              ),
            ),
            // Thumbnail preview card above progress knob
            if (thumbnail != null)
              Positioned(
                left: thumbLeft,
                bottom: 70,
                width: thumbW,
                height: thumbH,
                child: Container(
                  key: const Key('phone_player_seek_thumb'),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFFFFFF), width: 2),
                    boxShadow: const [
                      BoxShadow(
                        offset: Offset(0, 8),
                        blurRadius: 24,
                        color: Color.fromRGBO(0, 0, 0, 0.50),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image(
                      image: thumbnail!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const ColoredBox(
                        color: Color(0xFF1C1C21),
                      ),
                    ),
                  ),
                ),
              ),
            // Bottom progress bar
            Positioned(
              left: 28,
              right: 28,
              bottom: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhonePlayerProgressBar(
                    position: targetPosition,
                    duration: duration,
                    bufferedUntil: bufferedUntil,
                    introRange: introRange,
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        formatPlayerTime(targetPosition),
                        style: theme
                            .bodyStyle(
                              14,
                              color: const Color.fromRGBO(235, 235, 245, 0.80),
                            )
                            .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                      ),
                      Text(
                        '−${formatPlayerTime(remaining)}',
                        style: theme
                            .bodyStyle(
                              14,
                              color: const Color.fromRGBO(235, 235, 245, 0.80),
                            )
                            .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        );
      },
    );
  }
}

/// Blurred backdrop helper for loading and error overlays.
/// Blurred backdrop + dark scrim matching `U3-loading` / `U3-error` / `U6-wifi-only`.
class PhonePlayerBlurredBackdrop extends StatelessWidget {
  const PhonePlayerBlurredBackdrop({
    super.key,
    this.backdrop,
    required this.dimAlpha,
  });

  final ImageProvider<Object>? backdrop;
  final double dimAlpha;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (backdrop != null)
          Transform.scale(
            scale: 1.1,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: Image(
                image: backdrop!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF0E0E12)),
              ),
            ),
          )
        else
          const ColoredBox(color: Color(0xFF0E0E12)),
        ColoredBox(color: Color.fromRGBO(0, 0, 0, dimAlpha)),
      ],
    );
  }
}

/// Circular loading spinner matching `.spin` (40×40, 3px stroke).
class PhonePlayerSpinner extends StatefulWidget {
  const PhonePlayerSpinner({super.key, this.animate = true});

  final bool animate;

  @override
  State<PhonePlayerSpinner> createState() => _PhonePlayerSpinnerState();
}

class _PhonePlayerSpinnerState extends State<PhonePlayerSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    if (widget.animate) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(PhonePlayerSpinner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate != oldWidget.animate) {
      if (widget.animate) {
        _ctrl.repeat();
      } else {
        _ctrl.stop();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) => CustomPaint(
        size: const Size(40, 40),
        painter: _SpinnerPainter(progress: widget.animate ? _ctrl.value : 0.0),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  const _SpinnerPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 1.5;
    final trackPaint = Paint()
      ..color = const Color.fromRGBO(255, 255, 255, 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final startAngle = -math.pi / 2 + progress * math.pi * 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      math.pi * 0.55,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Buffering / opening overlay matching `U3-loading`.
class PhonePlayerLoadingOverlay extends StatelessWidget {
  const PhonePlayerLoadingOverlay({
    super.key,
    required this.title,
    this.subtitle,
    this.bufferPercent,
    this.backdrop,
    this.showBackdrop = true,
    this.animate = true,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final int? bufferPercent;
  final ImageProvider<Object>? backdrop;
  final bool showBackdrop;
  final bool animate;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final label = bufferPercent != null ? '缓冲 $bufferPercent%' : '缓冲中…';
    return Stack(
      key: const Key('phone_player_loading'),
      fit: StackFit.expand,
      children: [
        if (showBackdrop)
          Positioned.fill(
            child: PhonePlayerBlurredBackdrop(backdrop: backdrop, dimAlpha: 0.55),
          )
        else
          const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.35)),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: PhonePlayerTopBar(
            title: title,
            subtitle: subtitle,
            showActions: false,
            onBack: onBack,
          ),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PhonePlayerSpinner(animate: animate),
              const SizedBox(height: 14),
              Text(
                label,
                style: theme
                    .bodyStyle(
                      15,
                      color: const Color.fromRGBO(235, 235, 245, 0.80),
                    )
                    .copyWith(fontFeatures: PhoneMetrics.tabularNums),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Playback failure overlay matching `U3-error`.
class PhonePlayerErrorOverlay extends StatelessWidget {
  const PhonePlayerErrorOverlay({
    super.key,
    required this.title,
    this.subtitle,
    required this.reason,
    this.backdrop,
    this.onRetry,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final String reason;
  final ImageProvider<Object>? backdrop;
  final VoidCallback? onRetry;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Stack(
      key: const Key('phone_player_error'),
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: PhonePlayerBlurredBackdrop(backdrop: backdrop, dimAlpha: 0.60),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: PhonePlayerTopBar(
            title: title,
            subtitle: subtitle,
            showActions: false,
            onBack: onBack,
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const EvIcon(
                  EvIcons.alert,
                  size: 40,
                  color: Color(0xFFFF453A),
                  forcePaper: false,
                ),
                const SizedBox(height: 10),
                Text(
                  '播放失败',
                  style: theme.bodyStyle(
                    20,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFF5F5F7),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  reason,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme
                      .bodyStyle(
                        15,
                        color: const Color.fromRGBO(235, 235, 245, 0.70),
                      )
                      .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      button: true,
                      label: '重试',
                      child: GestureDetector(
                        key: const Key('phone_player_retry'),
                        behavior: HitTestBehavior.opaque,
                        onTap: onRetry,
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F5F7),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const EvIcon(
                                EvIcons.refresh,
                                size: 20,
                                color: Color(0xFF0B0B0D),
                                forcePaper: false,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '重试',
                                style: theme.bodyStyle(
                                  16,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF0B0B0D),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Semantics(
                      button: true,
                      label: '回详情',
                      child: GestureDetector(
                        key: const Key('phone_player_back_detail'),
                        behavior: HitTestBehavior.opaque,
                        onTap: onBack,
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          decoration: BoxDecoration(
                            color: const Color.fromRGBO(255, 255, 255, 0.14),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const EvIcon(
                                EvIcons.left,
                                size: 20,
                                color: Color(0xFFF5F5F7),
                                forcePaper: false,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '回详情',
                                style: theme.bodyStyle(
                                  16,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFFF5F5F7),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lock-screen unlock button shown on the left when screen is locked and tapped.
class PhonePlayerLockOverlay extends StatelessWidget {
  const PhonePlayerLockOverlay({
    super.key,
    required this.visible,
    required this.onUnlock,
  });

  final bool visible;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    return Positioned(
      left: 28,
      top: 0,
      bottom: 0,
      child: Center(
        child: Semantics(
          button: true,
          label: '解锁',
          child: GestureDetector(
            key: const Key('phone_player_unlock'),
            behavior: HitTestBehavior.opaque,
            onTap: onUnlock,
            child: const PhonePlayerGlass(
              width: 52,
              height: 52,
              borderRadius: 26,
              child: Center(
                child: EvIcon(
                  EvIcons.lock,
                  size: 24,
                  color: Color(0xFFFFFFFF),
                  forcePaper: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Resolves an [ImageProvider] from [CardArtwork] for blurred backdrops.
/// Prefers Backdrop (`backdrops` / `stage`), then Primary (`landscape` / `poster`).
ImageProvider<Object>? resolveBackdropProvider(CardArtwork? art) {
  if (art == null) return null;
  if (art.backdrops.isNotEmpty) return art.backdrops.first.image;
  if (art.stage.layers.isNotEmpty) return art.stage.layers.first.source.image;
  if (art.landscape.layers.isNotEmpty) return art.landscape.layers.first.source.image;
  if (art.poster.layers.isNotEmpty) return art.poster.layers.first.source.image;
  return null;
}
