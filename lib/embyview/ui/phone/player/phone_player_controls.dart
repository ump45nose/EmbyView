import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';
import 'dart:ui' as ui show Image;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';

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

/// Formats wall-clock finish time as `HH:MM 结束`.
String formatEndClock(DateTime now, Duration remaining) {
  final end = now.add(remaining);
  final hh = end.hour.toString().padLeft(2, '0');
  final mm = end.minute.toString().padLeft(2, '0');
  return '$hh:$mm 结束';
}

final RegExp _kGarbledChapterPattern = RegExp(
  r'[\uFFFD\x00-\x1F\x7F-\x9F]|\?\?|绗\?\s*\d+\s*绔\?|鑺\?',
);
final RegExp _kGenericChapterPattern = RegExp(
  r'^(?:'
  r'(?:chapter|ch\.?|part|scene)\s*[:：\-\.#]?\s*\d+'
  r'|第\s*\d+\s*章'
  r'|章节\s*[:：\-\.#]?\s*\d+'
  r'|\d+'
  r'|[\s\?\？\-\–\—\.\·\_:：#]+'
  r')$',
  caseSensitive: false,
);

bool _isLatin1MojibakeCandidate(String s) {
  var hasUtf8Pair = false;
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u > 0xFF) return false;
    if (u >= 0xC2 && u <= 0xF4 && i + 1 < units.length) {
      final next = units[i + 1];
      if (next >= 0x80 && next <= 0xBF) {
        hasUtf8Pair = true;
      }
    }
  }
  return hasUtf8Pair;
}

/// Cleans a raw Emby chapter name:
/// - Restores reversible UTF-8-decoded-as-Latin-1 mojibake.
/// - Returns `null` for empty or unrecoverable garbled names (e.g. U+FFFD,
///   C0/C1 control chars, or lossy UTF-8-decoded-as-GBK mojibake like
///   `绗?01 绔?`) so callers can fall back to `第 N 章`.
String? sanitizeChapterName(String? raw) {
  if (raw == null) return null;
  // Decode Latin-1 mojibake BEFORE trimming so UTF-8 trailing bytes like 0xA0
  // (e.g. '章' = E7 AB A0, where 0xA0 is Latin-1 NBSP) are not stripped by trim().
  if (_isLatin1MojibakeCandidate(raw)) {
    final bytes = Uint8List.fromList(raw.codeUnits);
    try {
      final decoded = utf8.decode(bytes, allowMalformed: false).trim();
      if (decoded.isNotEmpty && !_kGarbledChapterPattern.hasMatch(decoded)) {
        return decoded;
      }
    } catch (_) {}
  }

  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (_kGarbledChapterPattern.hasMatch(trimmed)) return null;
  return trimmed;
}

/// Formats a chapter label for both the chapter drawer and scrub preview:
/// - Restores recoverable mojibake;
/// - Generic/placeholder names (`Chapter 15`, `Chapter 015`, `第15章`, `第 15 章`,
///   `15`, empty, or punctuation/question-mark placeholders) -> `第 N 章`;
/// - Real chapter titles -> `N · 名字`.
String formatChapterDrawerLabel(String? raw, int index) {
  final clean = sanitizeChapterName(raw);
  if (clean == null || _kGenericChapterPattern.hasMatch(clean)) {
    return '第 ${index + 1} 章';
  }
  return '${index + 1} · $clean';
}

/// Pure presentation descriptor for a button in the phone player bottom bar.
/// Produced by [PhonePlayerPage] from the shared `playerBarButtons(...)` table.
@immutable
class PhonePlayerBarButtonData {
  const PhonePlayerBarButtonData({
    required this.key,
    required this.icon,
    required this.semanticLabel,
    this.label,
    this.primary = false,
    this.highlighted = false,
    this.active = false,
    this.onTap,
  });

  final Key key;
  final EvIconData icon;
  final String semanticLabel;
  final String? label;
  final bool primary;
  final bool highlighted;
  final bool active;
  final VoidCallback? onTap;
}

const Color _kPlayerGlassBg = Color.fromRGBO(30, 30, 36, 0.56);
const Color _kPlayerSolidBg = Color.fromRGBO(24, 24, 29, 0.96);
const Color _kPlayerAccent = Color(0xFFF3B48F);
const List<BoxShadow> _kPlayerGlassShadow = [
  BoxShadow(
    offset: Offset(0, 8),
    blurRadius: 32,
    color: Color.fromRGBO(0, 0, 0, 0.28),
  ),
];
const List<Shadow> _kPlayerTextShadow = [
  Shadow(
    offset: Offset(0, 1),
    blurRadius: 6,
    color: Color.fromRGBO(0, 0, 0, 0.50),
  ),
];

/// Cinema-dark overlay glass (`.island`, `.pround`, `.pmidp .cb`, `.pbuf`, `.pskip`).
/// Respects [EvTheme.blurEnabledOf]: renders real frosted glass ([BackdropFilter])
/// when enabled, and high-opacity solid surface when disabled so subtitles/video
/// never bleed through.
class PhonePlayerGlass extends StatelessWidget {
  const PhonePlayerGlass({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.width,
    this.height,
    this.padding,
    this.color = _kPlayerGlassBg,
    this.solidColor = _kPlayerSolidBg,
    this.blurSigma = 28.0,
    this.shadows = _kPlayerGlassShadow,
  });

  final Widget child;
  final double borderRadius;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final Color color;
  final Color solidColor;
  final double blurSigma;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final blurOn = EvTheme.blurEnabledOf(context);
    final radius = BorderRadius.circular(borderRadius);
    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: blurOn ? color : solidColor,
        borderRadius: radius,
        border: Border.all(
          color: const Color.fromRGBO(255, 255, 255, 0.08),
          width: 1,
        ),
      ),
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
    final clipped = ClipRRect(
      borderRadius: radius,
      child: blurOn
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: box,
            )
          : box,
    );
    if (shadows == null || shadows!.isEmpty) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadows,
      ),
      child: clipped,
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
              stops: [0.0, 0.28, 0.54, 1.0],
              colors: [
                Color.fromRGBO(0, 0, 0, 0.62),
                Color.fromRGBO(0, 0, 0, 0.0),
                Color.fromRGBO(0, 0, 0, 0.0),
                Color.fromRGBO(0, 0, 0, 0.80),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Unified top bar: back button + title logo (or title text).
/// Never fades out when paused on phone (G6).
class PhonePlayerTopBar extends StatelessWidget {
  const PhonePlayerTopBar({
    super.key,
    required this.title,
    this.logo,
    this.onBack,
  });

  final String title;
  final ImageProvider<Object>? logo;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final leftPad = math.max(36.0, pad.left + 8.0);
    final rightPad = math.max(36.0, pad.right + 8.0);
    return Padding(
      padding: EdgeInsets.fromLTRB(leftPad, 12, rightPad, 0),
      child: Row(
        children: [
          _PhoneIconActionButton(
            key: const Key('phone_player_back'),
            icon: EvIcons.left,
            label: '返回',
            iconSize: 26,
            hitSize: 48,
            onTap: onBack,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: logo != null
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 144,
                        maxHeight: 32,
                      ),
                      child: Image(
                        image: logo!,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        errorBuilder: (_, _, _) => _titleFallback(theme),
                      ),
                    )
                  : _titleFallback(theme),
            ),
          ),
        ],
      ),
    );
  }

  Widget _titleFallback(EvTheme theme) {
    return Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme
          .bodyStyle(
            18,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFFFFFFF),
            height: 1.2,
          )
          .copyWith(shadows: _kPlayerTextShadow),
    );
  }
}

/// Floating left-center lock button (shown while unlocked and controls visible,
/// including paused state).
class PhonePlayerLockButton extends StatelessWidget {
  const PhonePlayerLockButton({
    super.key,
    required this.onLock,
  });

  final VoidCallback? onLock;

  @override
  Widget build(BuildContext context) {
    final leftPad = math.max(16.0, MediaQuery.paddingOf(context).left + 8.0);
    return Positioned(
      left: leftPad,
      top: 0,
      bottom: 0,
      child: Center(
        child: _PhoneIconActionButton(
          key: const Key('phone_player_lock'),
          icon: EvIcons.lock,
          label: '锁定',
          iconSize: 26,
          hitSize: 48,
          onTap: onLock,
        ),
      ),
    );
  }
}

/// Minimum pixel spacing (in logical dp) between any two adjacent chapter
/// notches required to draw chapter ticks on the phone player progress bar.
const double kPhonePlayerMinChapterTickSpacingDp = 12.0;

/// Returns whether chapter ticks should be rendered for interior chapter
/// fractions (strictly in `(0, 1)`) within a progress bar of [trackWidth] dp.
///
/// If ANY two adjacent ticks are closer than [kPhonePlayerMinChapterTickSpacingDp],
/// returns `false` so the entire progress bar renders as one clean line.
bool shouldDrawPhonePlayerChapterTicks(
  List<double> chapterFractions,
  double trackWidth, {
  double minSpacingDp = kPhonePlayerMinChapterTickSpacingDp,
}) {
  if (trackWidth <= 0 || chapterFractions.isEmpty) return false;
  if (chapterFractions.length < 2) return true;
  final sorted = List<double>.of(chapterFractions)..sort();
  for (var i = 1; i < sorted.length; i++) {
    final gapDp = (sorted[i] - sorted[i - 1]) * trackWidth;
    if (gapDp + 1e-6 < minSpacingDp) return false;
  }
  return true;
}

/// Interactive progress bar with chapter segments, intro highlight, buffer fill, and knob.
class PhonePlayerProgressBar extends StatefulWidget {
  const PhonePlayerProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.bufferedUntil,
    this.introRange,
    this.chapters = const [],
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
  final List<ChapterMark> chapters;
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
    setState(() => _dragging = false);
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
        final chapterFracs = <double>[
          for (final ch in widget.chapters)
            if (ch.start > Duration.zero &&
                widget.duration > Duration.zero &&
                ch.start < widget.duration)
              _fraction(ch.start),
        ];
        final showChapterTicks = shouldDrawPhonePlayerChapterTicks(
          chapterFracs,
          width,
        );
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
            setState(() {
              _dragging = true;
              _dragTarget = _positionForDx(d.localPosition.dx, width);
            });
            widget.onScrubStart?.call(_dragTarget);
          },
          onHorizontalDragUpdate: (d) {
            if (!_dragging) return;
            setState(() {
              _dragTarget = _positionForDx(d.localPosition.dx, width);
            });
            widget.onScrubUpdate?.call(_dragTarget);
          },
          onHorizontalDragEnd: (_) => _finishDrag(),
          onHorizontalDragCancel: _finishDrag,
          child: SizedBox(
            height: 26,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: [
                // Background track (5px -> 8px while scrubbing, proto.css:1121-1122)
                AnimatedContainer(
                  duration: PhoneMotion.resolve(
                    context,
                    const Duration(milliseconds: 150),
                  ),
                  height: _dragging ? 8 : 5,
                  width: width,
                  decoration: BoxDecoration(
                    color: const Color.fromRGBO(255, 255, 255, 0.22),
                    borderRadius: BorderRadius.circular(4),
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
                      height: _dragging ? 10 : 7,
                      decoration: BoxDecoration(
                        color: const Color.fromRGBO(217, 119, 87, 0.72),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                // Buffered bar
                AnimatedContainer(
                  duration: PhoneMotion.resolve(
                    context,
                    const Duration(milliseconds: 150),
                  ),
                  height: _dragging ? 8 : 5,
                  width: width * bufFrac,
                  decoration: BoxDecoration(
                    color: const Color.fromRGBO(255, 255, 255, 0.30),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                // Current progress bar
                AnimatedContainer(
                  duration: PhoneMotion.resolve(
                    context,
                    const Duration(milliseconds: 150),
                  ),
                  height: _dragging ? 8 : 5,
                  width: width * posFrac,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                // Chapter notches (omitted entirely when min adjacent spacing < 12dp)
                if (showChapterTicks)
                  for (var i = 0; i < chapterFracs.length; i++)
                    Positioned(
                      key: Key('phone_player_chapter_notch_$i'),
                      left: (width * chapterFracs[i] - 1.5)
                          .clamp(2.0, math.max(2.0, width - 5.0)),
                      child: SizedBox(
                        width: 3,
                        height: _dragging ? 10 : 7,
                        child: const ColoredBox(
                          color: Color.fromRGBO(0, 0, 0, 0.55),
                        ),
                      ),
                    ),
                // Knob (1rem = 16px, white halo 0 0 0 .3rem rgba(255,255,255,.18))
                if (widget.showKnob)
                  Positioned(
                    left: (width * posFrac - 8).clamp(0.0, math.max(0.0, width - 16)),
                    child: AnimatedScale(
                      scale: _dragging ? 1.2 : 1.0,
                      duration: PhoneMotion.resolve(
                        context,
                        const Duration(milliseconds: 150),
                      ),
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFFFFFFFF),
                          boxShadow: [
                            BoxShadow(
                              spreadRadius: 4.5,
                              blurRadius: 0,
                              color: Color.fromRGBO(255, 255, 255, 0.18),
                            ),
                            BoxShadow(
                              offset: Offset(0, 1),
                              blurRadius: 6,
                              color: Color.fromRGBO(0, 0, 0, 0.40),
                            ),
                          ],
                        ),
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

/// Unified landscape phone controls overlay (G3 + G6 + W1.4).
class PhonePlayerControlsOverlay extends StatelessWidget {
  const PhonePlayerControlsOverlay({
    super.key,
    required this.title,
    this.logo,
    this.episodeMeta,
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.bufferedUntil,
    this.leftButtons = const [],
    this.rightButtons = const [],
    this.showCenterControls = true,
    this.loading = false,
    this.chapters = const [],
    this.introRange,
    this.showSkipIntro = false,
    this.progressBarKey,
    this.now,
    this.onBack,
    this.onLock,
    this.onTogglePlayPause,
    this.onSeekBack10,
    this.onSeekForward10,
    this.onSkipIntro,
    this.onTapSeek,
    this.onScrubStart,
    this.onScrubUpdate,
    this.onScrubEnd,
  });

  final String title;
  final ImageProvider<Object>? logo;
  final String? episodeMeta;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final Duration bufferedUntil;
  final List<PhonePlayerBarButtonData> leftButtons;
  final List<PhonePlayerBarButtonData> rightButtons;
  final bool showCenterControls;

  /// The loading card sits where the center buttons are, so they leave at once.
  final bool loading;
  final List<ChapterMark> chapters;
  final TimeRange? introRange;
  final bool showSkipIntro;
  final GlobalKey? progressBarKey;
  final DateTime? now;
  final VoidCallback? onBack;
  final VoidCallback? onLock;
  final VoidCallback? onTogglePlayPause;
  final VoidCallback? onSeekBack10;
  final VoidCallback? onSeekForward10;
  final VoidCallback? onSkipIntro;
  final ValueChanged<Duration>? onTapSeek;
  final ValueChanged<Duration>? onScrubStart;
  final ValueChanged<Duration>? onScrubUpdate;
  final ValueChanged<Duration>? onScrubEnd;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final remaining = duration > position ? duration - position : Duration.zero;
    final clockNow = now ?? DateTime.now();
    final elapsedText = formatPlayerTime(position);
    final rightTimeText =
        '-${formatPlayerTime(remaining)} · ${formatEndClock(clockNow, remaining)}';
    final horizPad = math.max(36.0, math.max(pad.left, pad.right) + 8.0);
    final bottomPad = math.max(6.0, pad.bottom + 4.0);
    const centerGap = 48.0;

    // Split right buttons into media island (.island.side: speed/sub/audio) and
    // PiP island (.island.mac: pip) matching proto.css:3134 & proto.js:2312-2317.
    final mediaRightButtons = <PhonePlayerBarButtonData>[];
    final pipRightButtons = <PhonePlayerBarButtonData>[];
    for (final btn in rightButtons) {
      if (btn.key == const Key('phone_player_pip')) {
        pipRightButtons.add(btn);
      } else {
        mediaRightButtons.add(btn);
      }
    }

    return Stack(
      key: const Key('phone_player_controls'),
      fit: StackFit.expand,
      children: [
        const Positioned.fill(child: PhonePlayerScrim()),
        // Top bar (back + title logo), slides -10px -> 0 on entrance (proto.css:1094)
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: _OsdSlideIn(
            dy: -10.0,
            child: PhonePlayerTopBar(
              title: title,
              logo: logo,
              onBack: onBack,
            ),
          ),
        ),
        // Floating left-center lock button
        PhonePlayerLockButton(onLock: onLock),
        // Center transport controls (-10 ▶ +10) at top: 44% (proto.css:3309).
        // Single-instance fade slot avoids AnimatedSwitcher duplicate-key errors
        // on rapid popover toggles. Next-episode ⏭ lives solely in the bottom-left bar.
        Align(
          alignment: const Alignment(0, -0.12),
          child: _CenterControlsFadeSlot(
            visible: showCenterControls && !loading,
            instant: loading,
            child: Row(
              key: const Key('phone_player_center_controls'),
              mainAxisSize: MainAxisSize.min,
              children: [
                _PhoneIconActionButton(
                  key: const Key('phone_player_back10'),
                  icon: EvIcons.back10,
                  label: '后退 10 秒',
                  iconSize: 36,
                  hitSize: 56,
                  onTap: onSeekBack10,
                ),
                const SizedBox(width: centerGap),
                _PhoneIconActionButton(
                  key: const Key('phone_player_play_pause'),
                  icon: isPlaying ? EvIcons.pause : EvIcons.play,
                  label: isPlaying ? '暂停' : '播放',
                  iconSize: 48,
                  hitSize: 64,
                  crossfade: true,
                  onTap: onTogglePlayPause,
                ),
                const SizedBox(width: centerGap),
                _PhoneIconActionButton(
                  key: const Key('phone_player_fwd10'),
                  icon: EvIcons.fwd10,
                  label: '前进 10 秒',
                  iconSize: 36,
                  hitSize: 56,
                  onTap: onSeekForward10,
                ),
              ],
            ),
          ),
        ),
        // Skip intro pill above bottom bar (no keyboard hint on phone)
        if (showSkipIntro)
          Positioned(
            right: horizPad,
            bottom: bottomPad + 106,
            child: PhonePlayerSkipIntroPill(
              key: const Key('phone_player_skip_intro'),
              onTap: onSkipIntro,
            ),
          ),
        // Bottom single control bar: meta/time -> progress -> frosted glass islands
        Positioned(
          left: horizPad,
          right: horizPad,
          bottom: bottomPad,
          child: _OsdSlideIn(
            dy: 12.0,
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1: episode meta (left) + elapsed / remaining · end time (right)
              Row(
                children: [
                  if (episodeMeta != null && episodeMeta!.isNotEmpty)
                    Expanded(
                      child: Text(
                        episodeMeta!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme
                            .bodyStyle(
                              14,
                              fontWeight: FontWeight.w500,
                              color: const Color.fromRGBO(245, 245, 247, 0.90),
                            )
                            .copyWith(shadows: _kPlayerTextShadow),
                      ),
                    )
                  else
                    const Spacer(),
                  const SizedBox(width: 12),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: elapsedText),
                        const TextSpan(
                          text: ' / ',
                          style: TextStyle(
                            color: Color.fromRGBO(255, 255, 255, 0.50),
                          ),
                        ),
                        TextSpan(text: rightTimeText),
                      ],
                    ),
                    maxLines: 1,
                    softWrap: false,
                    style: theme
                        .bodyStyle(
                          14,
                          color: const Color.fromRGBO(255, 255, 255, 0.80),
                        )
                        .copyWith(
                          fontFeatures: PhoneMetrics.tabularNums,
                          shadows: _kPlayerTextShadow,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              // Row 2: progress bar
              KeyedSubtree(
                key: progressBarKey,
                child: PhonePlayerProgressBar(
                  position: position,
                  duration: duration,
                  bufferedUntil: bufferedUntil,
                  introRange: introRange,
                  chapters: chapters,
                  onTapSeek: onTapSeek,
                  onScrubStart: onScrubStart,
                  onScrubUpdate: onScrubUpdate,
                  onScrubEnd: onScrubEnd,
                ),
              ),
              const SizedBox(height: 2),
              // Row 3: unified flat button bar (proto.css:2523, 2526, 2719:
              // .island.one/.side/.mac have background:none; frosted glass is
              // on top-back, lock, center circles, buffering card, skip pill,
              // popups, drawers & side panel).
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final btn in leftButtons) ...[
                            EvPlayerBarButton(
                              key: btn.key,
                              icon: btn.icon,
                              label: btn.label,
                              semanticLabel: btn.semanticLabel,
                              primary: btn.primary,
                              highlighted: btn.highlighted,
                              active: btn.active,
                              activeAccent: _kPlayerAccent,
                              onPressed: btn.onTap,
                            ),
                            const SizedBox(width: 2),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (mediaRightButtons.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final btn in mediaRightButtons) ...[
                          EvPlayerBarButton(
                            key: btn.key,
                            icon: btn.icon,
                            label: btn.label,
                            semanticLabel: btn.semanticLabel,
                            primary: btn.primary,
                            highlighted: btn.highlighted,
                            active: btn.active,
                            activeAccent: _kPlayerAccent,
                            onPressed: btn.onTap,
                          ),
                          const SizedBox(width: 2),
                        ],
                      ],
                    ),
                  ],
                  if (pipRightButtons.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final btn in pipRightButtons)
                          EvPlayerBarButton(
                            key: btn.key,
                            icon: btn.icon,
                            label: btn.label,
                            semanticLabel: btn.semanticLabel,
                            primary: btn.primary,
                            highlighted: btn.highlighted,
                            active: btn.active,
                            activeAccent: _kPlayerAccent,
                            onPressed: btn.onTap,
                          ),
                      ],
                    ),
                  ],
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

class _OsdSlideIn extends StatelessWidget {
  const _OsdSlideIn({required this.dy, required this.child});

  final double dy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (PhoneMotion.isDisabled(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 1.0, end: 0.0),
      duration: EvDurations.normal,
      curve: EvCurves.osd,
      child: child,
      builder: (_, t, c) => Transform.translate(
        offset: Offset(0, dy * t),
        child: c,
      ),
    );
  }
}

class _CenterControlsFadeSlot extends StatefulWidget {
  const _CenterControlsFadeSlot({
    required this.visible,
    required this.child,
    this.instant = false,
  });

  final bool visible;
  final bool instant;
  final Widget child;

  @override
  State<_CenterControlsFadeSlot> createState() =>
      _CenterControlsFadeSlotState();
}

class _CenterControlsFadeSlotState extends State<_CenterControlsFadeSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: EvDurations.fast,
      value: widget.visible ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(_CenterControlsFadeSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      if (widget.instant || PhoneMotion.isDisabled(context)) {
        _ctrl.value = widget.visible ? 1.0 : 0.0;
      } else if (widget.visible) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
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
    return IgnorePointer(
      ignoring: !widget.visible,
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (_, child) {
          if (!widget.visible && _ctrl.isDismissed) {
            return const SizedBox.shrink(
              key: ValueKey('phone_player_center_hidden'),
            );
          }
          final opacity = EvCurves.soft.transform(_ctrl.value).clamp(0.0, 1.0);
          return Opacity(opacity: opacity, child: child);
        },
      ),
    );
  }
}

/// Soft drop-shadowed vector icon (`0 1dp 6dp rgba(0,0,0,.55)`) for bare
/// icon-only player controls so white glyphs stay crisp over bright frames.
class PhonePlayerShadowedIcon extends StatelessWidget {
  const PhonePlayerShadowedIcon({
    super.key,
    required this.icon,
    required this.size,
    this.color = const Color(0xFFFFFFFF),
  });

  final EvIconData icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Transform.translate(
          offset: const Offset(0, 1),
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 3.0, sigmaY: 3.0),
            child: EvIcon(
              icon,
              size: size,
              color: const Color.fromRGBO(0, 0, 0, 0.55),
              forcePaper: false,
            ),
          ),
        ),
        EvIcon(
          icon,
          size: size,
          color: color,
          forcePaper: false,
        ),
      ],
    );
  }
}

/// Bare white icon action button (no circular glass fill/border) with:
/// - Transparent hit target >= 48dp;
/// - Press scale 0.88 (120ms) + spring rebound on release;
/// - 250ms white 12% circular ripple expanding from the tap-down point, no
///   residual background;
/// - Optional 150ms crossfade + slight scale when [icon] swaps (play/pause).
class _PhoneIconActionButton extends StatefulWidget {
  const _PhoneIconActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.iconSize,
    required this.hitSize,
    this.crossfade = false,
    this.onTap,
  }) : assert(hitSize >= 48.0);

  final EvIconData icon;
  final String label;
  final double iconSize;
  final double hitSize;
  final bool crossfade;
  final VoidCallback? onTap;

  @override
  State<_PhoneIconActionButton> createState() => _PhoneIconActionButtonState();
}

class _PhoneIconActionButtonState extends State<_PhoneIconActionButton>
    with TickerProviderStateMixin {
  late final AnimationController _scaleCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    reverseDuration: const Duration(milliseconds: 220),
  );
  late final AnimationController _rippleCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  Offset _rippleOrigin = Offset.zero;

  @override
  void dispose() {
    _scaleCtrl.dispose();
    _rippleCtrl.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    if (widget.onTap == null) return;
    _rippleOrigin = details.localPosition;
    if (PhoneMotion.isDisabled(context)) return;
    _scaleCtrl.animateTo(
      1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
    _rippleCtrl.forward(from: 0.0);
  }

  void _handleRelease() {
    if (PhoneMotion.isDisabled(context)) {
      _scaleCtrl.value = 0.0;
      return;
    }
    _scaleCtrl.animateTo(
      0.0,
      duration: const Duration(milliseconds: 220),
      curve: EvCurves.spring,
    );
  }

  @override
  Widget build(BuildContext context) {
    final disabled = PhoneMotion.isDisabled(context);
    Widget glyph = PhonePlayerShadowedIcon(
      key: ValueKey<String>(widget.icon.key),
      icon: widget.icon,
      size: widget.iconSize,
    );
    if (widget.crossfade) {
      glyph = AnimatedSwitcher(
        duration: disabled ? Duration.zero : const Duration(milliseconds: 150),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) {
          final scale = Tween<double>(begin: 0.86, end: 1.0).animate(animation);
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: scale, child: child),
          );
        },
        child: glyph,
      );
    }

    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _handleTapDown,
        onTapUp: (_) => _handleRelease(),
        onTapCancel: _handleRelease,
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.hitSize,
          height: widget.hitSize,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _rippleCtrl,
                    builder: (_, _) {
                      if (!_rippleCtrl.isAnimating &&
                          _rippleCtrl.value == 0.0) {
                        return const SizedBox.shrink();
                      }
                      if (_rippleCtrl.isCompleted) {
                        return const SizedBox.shrink();
                      }
                      return CustomPaint(
                        painter: _PressRipplePainter(
                          origin: _rippleOrigin,
                          progress: _rippleCtrl.value,
                          maxRadius: widget.hitSize * 0.65,
                        ),
                      );
                    },
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: _scaleCtrl,
                child: glyph,
                builder: (_, child) {
                  final scale = 1.0 - 0.12 * _scaleCtrl.value;
                  return Transform.scale(scale: scale, child: child);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PressRipplePainter extends CustomPainter {
  const _PressRipplePainter({
    required this.origin,
    required this.progress,
    required this.maxRadius,
  });

  final Offset origin;
  final double progress;
  final double maxRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeOut.transform(progress.clamp(0.0, 1.0));
    final opacity = (0.12 * (1.0 - t)).clamp(0.0, 0.12);
    if (opacity <= 0.001) return;
    final radius = 8.0 + (maxRadius - 8.0) * t;
    final paint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, opacity)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(origin, radius, paint);
  }

  @override
  bool shouldRepaint(_PressRipplePainter oldDelegate) =>
      oldDelegate.origin != origin ||
      oldDelegate.progress != progress ||
      oldDelegate.maxRadius != maxRadius;
}

/// Left / right frosted seek-feedback bubbles mirroring `.seekfx` (`proto.css:1182`,
/// 7rem = 112px on landscape phone, 700ms `EvCurves.out`).
class PhonePlayerSeekFxOverlay extends StatefulWidget {
  const PhonePlayerSeekFxOverlay({
    super.key,
    required this.leftNonce,
    required this.rightNonce,
    this.leftLabel = '-10 秒',
    this.rightLabel = '+10 秒',
  });

  final int leftNonce;
  final int rightNonce;
  final String leftLabel;
  final String rightLabel;

  @override
  State<PhonePlayerSeekFxOverlay> createState() =>
      _PhonePlayerSeekFxOverlayState();
}

class _PhonePlayerSeekFxOverlayState extends State<PhonePlayerSeekFxOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _leftCtrl = AnimationController(
    vsync: this,
    duration: EvDurations.stage,
  );
  late final AnimationController _rightCtrl = AnimationController(
    vsync: this,
    duration: EvDurations.stage,
  );

  @override
  void didUpdateWidget(PhonePlayerSeekFxOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (PhoneMotion.isDisabled(context)) return;
    if (widget.leftNonce > oldWidget.leftNonce) _leftCtrl.forward(from: 0.0);
    if (widget.rightNonce > oldWidget.rightNonce) _rightCtrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _leftCtrl.dispose();
    _rightCtrl.dispose();
    super.dispose();
  }

  Widget _buildBubble(
    Key key,
    AnimationController ctrl,
    EvIconData icon,
    String label,
    EvTheme theme,
  ) {
    const diameter = 112.0; // 7rem on landscape phone (proto.css:3136)
    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        EvIcon(
          icon,
          size: 30,
          color: const Color(0xFFFFFFFF),
          forcePaper: false,
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: theme.bodyStyle(
            15,
            fontWeight: FontWeight.w600,
            color: const Color(0xFFFFFFFF),
          ),
        ),
      ],
    );
    return KeyedSubtree(
      key: key,
      child: AnimatedBuilder(
        animation: ctrl,
        child: inner,
        builder: (_, child) {
          if (!ctrl.isAnimating) return const SizedBox.shrink();
          final double opacity;
          final double scale;
          if (ctrl.value <= 0.3) {
            final u = EvCurves.out.transform((ctrl.value / 0.3).clamp(0.0, 1.0));
            opacity = u;
            scale = 0.7 + 0.3 * u;
          } else {
            final u = EvCurves.out.transform(
              ((ctrl.value - 0.3) / 0.7).clamp(0.0, 1.0),
            );
            opacity = 1.0 - u;
            scale = 1.0 + 0.1 * u;
          }
          final blurOn = EvTheme.blurEnabledOf(context);
          final bubble = Container(
            width: diameter,
            height: diameter,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: blurOn
                  ? const Color.fromRGBO(255, 255, 255, 0.14)
                  : const Color(0xEB1A1A1F),
            ),
            child: child,
          );
          return Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: scale,
              child: ClipOval(
                child: blurOn
                    ? BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: bubble,
                      )
                    : bubble,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final edge = MediaQuery.sizeOf(context).width * 0.12;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: edge,
            top: 0,
            bottom: 0,
            child: Center(
              child: _buildBubble(
                const Key('phone_player_seekfx_left'),
                _leftCtrl,
                EvIcons.back10,
                widget.leftLabel,
                theme,
              ),
            ),
          ),
          Positioned(
            right: edge,
            top: 0,
            bottom: 0,
            child: Center(
              child: _buildBubble(
                const Key('phone_player_seekfx_right'),
                _rightCtrl,
                EvIcons.fwd10,
                widget.rightLabel,
                theme,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Glass pill for「跳过片头」(no keyboard shortcut badge on phone).
class PhonePlayerSkipIntroPill extends StatelessWidget {
  const PhonePlayerSkipIntroPill({
    super.key,
    this.onTap,
  });

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Semantics(
      button: true,
      label: '跳过片头',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: PhonePlayerGlass(
          height: 44,
          borderRadius: 22,
          color: const Color.fromRGBO(28, 28, 33, 0.72),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EvIcon(
                EvIcons.next,
                size: 18,
                color: Color(0xFFF5F5F7),
                forcePaper: false,
              ),
              const SizedBox(width: 8),
              Text(
                '跳过片头',
                style: theme.bodyStyle(
                  15,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFF5F5F7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom-right credits next-episode card matching `playcredits` in the unified design.
/// Video stays full-screen (no shrinking); subtitles shift left.
class PhonePlayerCreditsCard extends StatelessWidget {
  const PhonePlayerCreditsCard({
    super.key,
    required this.nextEpisode,
    required this.secondsLeft,
    required this.progress,
    this.onPlayNext,
    this.onDismiss,
  });

  final MediaCard? nextEpisode;
  final int secondsLeft;
  final double progress;
  final VoidCallback? onPlayNext;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final thumb = resolveBackdropProvider(nextEpisode?.art);
    final epNum = nextEpisode?.episodeNumber;
    final header = epNum != null ? '下一集 · 第 $epNum 集' : '下一集';
    final title = nextEpisode?.title ?? '继续播放下一集';
    final overview = nextEpisode?.overview?.trim();

    return PhonePlayerGlass(
      key: const Key('phone_player_credits_card'),
      width: 296,
      borderRadius: 18,
      color: const Color.fromRGBO(26, 26, 31, 0.82),
      solidColor: const Color.fromRGBO(22, 22, 26, 0.96),
      shadows: const [
        BoxShadow(
          offset: Offset(0, 12),
          blurRadius: 32,
          color: Color.fromRGBO(0, 0, 0, 0.55),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (thumb != null)
            SizedBox(
              height: 118,
              child: Image(
                image: thumb,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const ColoredBox(color: Color(0xFF1C1C21)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  header,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(
                    14,
                    color: const Color.fromRGBO(235, 235, 245, 0.68),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(
                    17,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFF5F5F7),
                  ),
                ),
                if (overview != null && overview.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    overview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.68),
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    // Countdown ring badge
                    SizedBox(
                      width: 30,
                      height: 30,
                      child: CustomPaint(
                        painter: _CountdownRingPainter(progress: progress),
                        child: Center(
                          child: Text(
                            '$secondsLeft',
                            style: theme
                                .bodyStyle(
                                  14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFFF5F5F7),
                                )
                                .copyWith(
                                  fontFeatures: PhoneMetrics.tabularNums,
                                ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Primary next episode button
                    Expanded(
                      child: Semantics(
                        button: true,
                        label: '下一集',
                        child: GestureDetector(
                          key: const Key('phone_player_next_episode'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onPlayNext,
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F5F7),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const EvIcon(
                                  EvIcons.play,
                                  size: 16,
                                  color: Color(0xFF0B0B0D),
                                  forcePaper: false,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '下一集',
                                  style: theme.bodyStyle(
                                    15,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF0B0B0D),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (onDismiss != null) ...[
                      const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        label: '看完片尾',
                        child: GestureDetector(
                          key: const Key('phone_player_dismiss_credits'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onDismiss,
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: const Color.fromRGBO(255, 255, 255, 0.10),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: const Color.fromRGBO(255, 255, 255, 0.14),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '看完片尾',
                              style: theme.bodyStyle(
                                14,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFFF5F5F7),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  const _CountdownRingPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 1.5;
    final bg = Paint()
      ..color = const Color.fromRGBO(255, 255, 255, 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, radius, bg);

    final fg = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final sweep = (1.0 - progress.clamp(0.0, 1.0)) * math.pi * 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      fg,
    );
  }

  @override
  bool shouldRepaint(_CountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Floating skip-intro pill or credits next-episode card when main controls are hidden.
class PhonePlayerFloatingPrompt extends StatelessWidget {
  const PhonePlayerFloatingPrompt({
    super.key,
    required this.showSkipIntro,
    required this.showCreditsNext,
    required this.creditsSecondsLeft,
    required this.creditsProgress,
    this.nextEpisode,
    this.onSkipIntro,
    this.onPlayNext,
    this.onDismissCredits,
  });

  final bool showSkipIntro;
  final bool showCreditsNext;
  final int creditsSecondsLeft;
  final double creditsProgress;
  final MediaCard? nextEpisode;
  final VoidCallback? onSkipIntro;
  final VoidCallback? onPlayNext;
  final VoidCallback? onDismissCredits;

  @override
  Widget build(BuildContext context) {
    if (!showSkipIntro && !showCreditsNext) return const SizedBox.shrink();
    if (showCreditsNext) {
      return Positioned(
        right: 20,
        bottom: 18,
        child: PhonePlayerCreditsCard(
          nextEpisode: nextEpisode,
          secondsLeft: creditsSecondsLeft,
          progress: creditsProgress,
          onPlayNext: onPlayNext,
          onDismiss: onDismissCredits,
        ),
      );
    }
    return Positioned(
      right: 24,
      bottom: 24,
      child: PhonePlayerSkipIntroPill(
        key: const Key('phone_player_skip_intro'),
        onTap: onSkipIntro,
      ),
    );
  }
}

/// Scrubbing / seeking preview overlay matching `playA:p` in the unified design:
/// floating 16:9 thumbnail above scrub position + target time & chapter name,
/// bottom progress bar, center transport buttons hidden.
class PhonePlayerSeekOverlay extends StatelessWidget {
  const PhonePlayerSeekOverlay({
    super.key,
    required this.title,
    this.logo,
    this.episodeMeta,
    required this.targetPosition,
    required this.delta,
    required this.duration,
    required this.bufferedUntil,
    this.chapters = const [],
    this.introRange,
    this.thumbnail,
    this.now,
    this.onBack,
  });

  final String title;
  final ImageProvider<Object>? logo;
  final String? episodeMeta;
  final Duration targetPosition;
  final Duration delta;
  final Duration duration;
  final Duration bufferedUntil;
  final List<ChapterMark> chapters;
  final TimeRange? introRange;
  final ImageProvider<Object>? thumbnail;
  final DateTime? now;
  final VoidCallback? onBack;

  String? _chapterTitleAt(Duration pos) {
    if (chapters.isEmpty) return null;
    var index = -1;
    Duration? best;
    for (var i = 0; i < chapters.length; i++) {
      final start = chapters[i].start;
      if (start <= pos && (best == null || start >= best)) {
        best = start;
        index = i;
      }
    }
    if (index < 0) return null;
    return formatChapterDrawerLabel(chapters[index].name, index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final remaining =
        duration > targetPosition ? duration - targetPosition : Duration.zero;
    final clockNow = now ?? DateTime.now();
    final timeSummary =
        '${formatPlayerTime(targetPosition)} / -${formatPlayerTime(remaining)} · ${formatEndClock(clockNow, remaining)}';
    final frac = duration.inMilliseconds > 0
        ? (targetPosition.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final chapterTitle = _chapterTitleAt(targetPosition);
    final horizPad = math.max(24.0, math.max(pad.left, pad.right) + 8.0);
    final bottomPad = math.max(14.0, pad.bottom + 8.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const thumbW = 200.0;
        const thumbH = 112.0;
        final trackW = math.max(0.0, width - horizPad * 2);
        final previewW = math.max(thumbW, 220.0);
        final previewLeft = (horizPad + trackW * frac - previewW / 2)
            .clamp(horizPad, math.max(horizPad, width - horizPad - previewW))
            .toDouble();

        return IgnorePointer(
          child: Stack(
            key: const Key('phone_player_seek_overlay'),
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.34)),
              const Positioned.fill(child: PhonePlayerScrim()),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: PhonePlayerTopBar(
                  title: title,
                  logo: logo,
                  onBack: onBack,
                ),
              ),
              // Floating preview card + target time + chapter / delta above scrub bar
              Positioned(
                left: previewLeft,
                bottom: bottomPad + 66,
                width: previewW,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (thumbnail != null)
                      Container(
                        key: const Key('phone_player_seek_thumb'),
                        width: thumbW,
                        height: thumbH,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFFFFFFFF),
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              offset: Offset(0, 8),
                              blurRadius: 24,
                              color: Color.fromRGBO(0, 0, 0, 0.55),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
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
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formatPlayerTime(targetPosition),
                          style: theme
                              .bodyStyle(
                                15,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFF5F5F7),
                              )
                              .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            chapterTitle ?? formatSeekDelta(delta),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme
                                .bodyStyle(
                                  14,
                                  color: const Color.fromRGBO(235, 235, 245, 0.78),
                                )
                                .copyWith(
                                  fontFeatures: PhoneMetrics.tabularNums,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Bottom progress bar + meta/time row
              Positioned(
                left: horizPad,
                right: horizPad,
                bottom: bottomPad,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (episodeMeta != null && episodeMeta!.isNotEmpty)
                          Expanded(
                            child: Text(
                              episodeMeta!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyStyle(
                                14,
                                fontWeight: FontWeight.w500,
                                color: const Color.fromRGBO(245, 245, 247, 0.88),
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        const SizedBox(width: 12),
                        Text(
                          timeSummary,
                          maxLines: 1,
                          softWrap: false,
                          style: theme
                              .bodyStyle(
                                14,
                                color: const Color.fromRGBO(235, 235, 245, 0.82),
                              )
                              .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    PhonePlayerProgressBar(
                      position: targetPosition,
                      duration: duration,
                      bufferedUntil: bufferedUntil,
                      introRange: introRange,
                      chapters: chapters,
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
class PhonePlayerBlurredBackdrop extends StatelessWidget {
  const PhonePlayerBlurredBackdrop({
    super.key,
    this.backdrop,
    required this.dimAlpha,
  });

  final ImageProvider<Object>? backdrop;
  final double dimAlpha;

  static const Color _fill = Color(0xFF0E0E12);

  @override
  Widget build(BuildContext context) {
    final image = backdrop;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image == null)
            const ColoredBox(color: _fill)
          else if (EvTheme.blurEnabledOf(context))
            _BlurredOnceImage(image: image, fallbackColor: _fill)
          else
            Image(
              image: image,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(color: _fill),
            ),
          ColoredBox(color: Color.fromRGBO(0, 0, 0, dimAlpha)),
        ],
      ),
    );
  }
}

/// A cover image blurred a single time into a small bitmap and then stretched.
/// A live full-screen blur would be recomputed for every spinner frame, just
/// when the decoder is starting and the GPU has nothing to spare.
class _BlurredOnceImage extends StatefulWidget {
  const _BlurredOnceImage({required this.image, required this.fallbackColor});

  final ImageProvider<Object> image;
  final Color fallbackColor;

  @override
  State<_BlurredOnceImage> createState() => _BlurredOnceImageState();
}

class _BlurredOnceImageState extends State<_BlurredOnceImage> {
  /// Detail finer than the blur is thrown away anyway, so a small bitmap looks
  /// the same; this matches a blur of 30 dp on a landscape phone.
  static const int _width = 192;
  static const double _sigma = 6;

  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: (_, _) {},
  );
  ui.Image? _blurred;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_BlurredOnceImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  void _resolve() {
    final next = ResizeImage(
      widget.image,
      width: _width,
    ).resolve(createLocalImageConfiguration(context));
    if (next.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = next..addListener(_listener);
  }

  void _onImage(ImageInfo info, bool _) {
    final source = info.image;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(
      source,
      Offset.zero,
      Paint()
        ..imageFilter = ImageFilter.blur(
          sigmaX: _sigma,
          sigmaY: _sigma,
          tileMode: TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final blurred = picture.toImageSync(source.width, source.height);
    picture.dispose();
    info.dispose();
    if (!mounted) {
      blurred.dispose();
      return;
    }
    final previous = _blurred;
    setState(() => _blurred = blurred);
    previous?.dispose();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _blurred?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blurred = _blurred;
    if (blurred == null) return ColoredBox(color: widget.fallbackColor);
    return RawImage(
      image: blurred,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
  }
}

/// Circular loading spinner.
///
/// On Android the ring is drawn by the platform on a thread of its own (see
/// [_syncNative]). Elsewhere, and whenever something of ours lies over it, a
/// static ring is turned here in small steps.
class PhonePlayerSpinner extends StatefulWidget {
  const PhonePlayerSpinner({
    super.key,
    this.animate = true,
    this.covered = false,
  });

  final bool animate;

  /// A panel or prompt of the player lies over the ring. The platform's ring
  /// sits on top of everything Flutter draws, so it has to step aside.
  final bool covered;

  static const double size = 40;
  static const double strokeWidth = 3;

  @override
  State<PhonePlayerSpinner> createState() => _PhonePlayerSpinnerState();
}

class _PhonePlayerSpinnerState extends State<PhonePlayerSpinner> {
  static const _period = Duration(milliseconds: 800);
  static const _step = Duration(milliseconds: 33);
  static const _channel = MethodChannel('embyview/phone_player_ring');

  /// Number of the last call made to the platform, by any spinner. A new one can
  /// take over before the old one is disposed, and must not lose its ring to
  /// that; nor may the answer to an older call be taken for the last one's.
  static int _lastCall = 0;

  final _turns = ValueNotifier<double>(0);
  final _clock = Stopwatch();
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  Animation<double>? _route;
  Rect? _nativeRect;

  /// The call this spinner's ring on the platform came from; 0 for none.
  int _nativeCall = 0;
  bool _nativeUp = false;
  bool _nativeMissing = false;
  bool _hidden = false;

  bool get _running =>
      widget.animate &&
      !PhoneMotion.isDisabled(context) &&
      TickerMode.valuesOf(context).enabled;

  bool get _wantsNative =>
      _running &&
      !_nativeMissing &&
      !_hidden &&
      !widget.covered &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      (ModalRoute.isCurrentOf(context) ?? true) &&
      (_route?.isCompleted ?? true);

  double get _turnsNow =>
      (_clock.elapsedMicroseconds / _period.inMicroseconds) % 1.0;

  @override
  void initState() {
    super.initState();
    // The window's surface, and the ring on it, do not outlive the app's stay
    // in the foreground.
    _lifecycle = AppLifecycleListener(
      onHide: () => _setHidden(true),
      onShow: () => _setHidden(false),
    );
  }

  void _setHidden(bool hidden) => setState(() {
    _hidden = hidden;
    _sync();
  });

  void _sync() {
    if (_running) {
      _clock.start();
    } else {
      _clock.stop();
    }
    _syncNative();
    _syncTimer();
  }

  // Stepped by a timer, not a ticker. The video view makes Flutter draw on the
  // platform's main thread; a ticker asks for the next frame before this one is
  // out, and when a frame takes longer than a refresh the window never gets its
  // turn to show any of them: the ring stands still while we draw it.
  void _syncTimer() {
    if (!_running || _nativeUp) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(_step, (_) {
      if (!SchedulerBinding.instance.framesEnabled) return;
      _turns.value = _turnsNow;
    });
  }

  /// Hands the ring to the platform, or takes it back. The main thread is
  /// busiest exactly while a file opens, and the platform's ring turns without
  /// it.
  void _syncNative() {
    if (!_wantsNative) {
      _dropNative();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _wantsNative) unawaited(_showNative());
    });
  }

  Future<void> _showNative() async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final dpr = View.of(context).devicePixelRatio;
    final rect = Rect.fromPoints(
      box.localToGlobal(Offset.zero) * dpr,
      box.localToGlobal(box.size.bottomRight(Offset.zero)) * dpr,
    );
    if (_nativeCall == _lastCall && rect == _nativeRect) return;
    final call = _nativeCall = ++_lastCall;
    _nativeRect = rect;
    var up = false;
    try {
      up =
          await _channel.invokeMethod<bool>('show', {
            'left': rect.left.round(),
            'top': rect.top.round(),
            'size': rect.width.round(),
            'turns': _turnsNow,
          }) ??
          false;
    } on Object {
      // Not on this platform.
    }
    if (call != _nativeCall || call != _lastCall || !mounted) return;
    if (!up) {
      _nativeCall = 0;
      _nativeMissing = true;
    }
    if (up == _nativeUp) return;
    setState(() => _setNativeUp(up));
    _syncTimer();
  }

  void _setNativeUp(bool up) {
    // Our own ring stood still meanwhile: carry on from where the other one is.
    if (_nativeUp && !up) _turns.value = _turnsNow;
    _nativeUp = up;
  }

  void _dropNative() {
    _setNativeUp(false);
    _nativeRect = null;
    final ours = _nativeCall != 0 && _nativeCall == _lastCall;
    _nativeCall = 0;
    if (!ours) return;
    _lastCall++;
    unawaited(_channel.invokeMethod<void>('hide').catchError((Object _) {}));
  }

  void _onRouteStatus(AnimationStatus _) {
    if (mounted) setState(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A turned screen moves the ring.
    MediaQuery.sizeOf(context);
    final route = ModalRoute.of(context)?.animation;
    if (route != _route) {
      _route?.removeStatusListener(_onRouteStatus);
      _route = route?..addStatusListener(_onRouteStatus);
    }
    _sync();
  }

  @override
  void didUpdateWidget(PhonePlayerSpinner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _route?.removeStatusListener(_onRouteStatus);
    _lifecycle.dispose();
    _dropNative();
    _timer?.cancel();
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const box = Size.square(PhonePlayerSpinner.size);
    if (_nativeUp) return SizedBox.fromSize(size: box);
    return RepaintBoundary(
      child: ValueListenableBuilder<double>(
        valueListenable: _turns,
        builder: (_, turns, child) =>
            Transform.rotate(angle: turns * 2 * math.pi, child: child),
        child: const CustomPaint(size: box, painter: _SpinnerPainter()),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  const _SpinnerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = PhonePlayerSpinner.strokeWidth;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - strokeWidth / 2;
    final paint = Paint()
      ..color = const Color(0x33FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, paint);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 0.55,
      false,
      paint
        ..color = const Color(0xFFFFFFFF)
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter oldDelegate) => false;
}

/// Buffering / opening overlay: the white ring with a line under it.
/// - Pre-first-frame (`showBackdrop: true`): on the blurred backdrop, with the
///   top bar.
/// - Mid-playback (`showBackdrop: false`): on the picture, with no card, just
///   enough shade around it to read on a bright scene.
class PhonePlayerLoadingOverlay extends StatelessWidget {
  const PhonePlayerLoadingOverlay({
    super.key,
    required this.title,
    this.logo,
    this.bufferPercent,
    this.backdrop,
    this.showBackdrop = true,
    this.covered = false,
    this.animate = true,
    this.onBack,
  });

  final String title;
  final ImageProvider<Object>? logo;
  final int? bufferPercent;
  final ImageProvider<Object>? backdrop;
  final bool showBackdrop;

  /// See [PhonePlayerSpinner.covered].
  final bool covered;
  final bool animate;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final percent = bufferPercent;
    // Nothing has arrived yet: a number standing at zero looks stuck.
    final label = percent == null || percent <= 0
        ? '缓冲中…'
        : percent >= 100
        ? '马上开始'
        : '缓冲 $percent%';
    final ring = Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhonePlayerSpinner(animate: animate, covered: covered),
          const SizedBox(height: 14),
          Text(
            label,
            style: EvTheme.of(context)
                .bodyStyle(
                  15,
                  color: showBackdrop
                      ? const Color.fromRGBO(235, 235, 245, 0.80)
                      : const Color(0xFFF5F5F7),
                )
                .copyWith(
                  fontFeatures: PhoneMetrics.tabularNums,
                  shadows: showBackdrop ? null : _kPlayerTextShadow,
                ),
          ),
        ],
      ),
    );
    if (!showBackdrop) {
      return IgnorePointer(
        key: const Key('phone_player_loading'),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Center(
              child: SizedBox.square(
                dimension: 260,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        Color.fromRGBO(0, 0, 0, 0.55),
                        Color.fromRGBO(0, 0, 0, 0.36),
                        Color.fromRGBO(0, 0, 0, 0),
                      ],
                      stops: [0, 0.4, 1],
                    ),
                  ),
                ),
              ),
            ),
            ring,
          ],
        ),
      );
    }
    return Stack(
      key: const Key('phone_player_loading'),
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: PhonePlayerBlurredBackdrop(backdrop: backdrop, dimAlpha: 0.55),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: PhonePlayerTopBar(
            title: title,
            logo: logo,
            onBack: onBack,
          ),
        ),
        ring,
      ],
    );
  }
}

/// Playback failure overlay.
class PhonePlayerErrorOverlay extends StatelessWidget {
  const PhonePlayerErrorOverlay({
    super.key,
    required this.title,
    this.logo,
    required this.reason,
    this.backdrop,
    this.onRetry,
    this.onBack,
  });

  final String title;
  final ImageProvider<Object>? logo;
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
            logo: logo,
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

/// Lock-screen unlock button shown on the left-center when screen is locked and tapped.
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
    final leftPad = math.max(18.0, MediaQuery.paddingOf(context).left + 6.0);
    return Positioned(
      left: leftPad,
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
              width: 48,
              height: 48,
              borderRadius: 24,
              color: Color.fromRGBO(28, 28, 33, 0.68),
              child: Center(
                child: EvIcon(
                  EvIcons.lock,
                  size: 22,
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

/// Resolves an [ImageProvider] from [CardArtwork] for blurred backdrops / episode thumbs.
ImageProvider<Object>? resolveBackdropProvider(CardArtwork? art) {
  if (art == null) return null;
  if (art.backdrops.isNotEmpty) return art.backdrops.first.image;
  if (art.stage.layers.isNotEmpty) return art.stage.layers.first.source.image;
  if (art.landscape.layers.isNotEmpty) {
    return art.landscape.layers.first.source.image;
  }
  if (art.poster.layers.isNotEmpty) return art.poster.layers.first.source.image;
  return null;
}

/// Resolves a title logo [ImageProvider] from [CardArtwork] if available.
ImageProvider<Object>? resolveLogoProvider(CardArtwork? art) {
  if (art == null) return null;
  return art.logo?.image;
}
