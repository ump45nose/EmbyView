import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'dart:ui' as ui show Image;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../../logic/player/chapter_label.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import 'phone_player_buttons.dart';
import 'phone_player_glyphs.dart';
import 'phone_player_metrics.dart';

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

/// Formats a signed seek delta such as `+8:12` or `−1:05`.
String formatSeekDelta(Duration delta) =>
    '${delta.isNegative ? '−' : '+'}${formatPlayerTime(delta)}';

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

String formatChapterDrawerLabel(String? raw, int index) {
  final label = chapterLabel(raw, index);
  return label.numbered ? label.title : '${index + 1} · ${label.title}';
}

/// One button of the bar as the page hands it over, already in screen order.
@immutable
class PhonePlayerBarButtonData {
  const PhonePlayerBarButtonData({
    required this.key,
    required this.semanticLabel,
    this.glyph,
    this.text,
    this.highlighted = false,
    this.active = false,
    this.onTap,
  }) : assert((glyph == null) != (text == null));

  final Key key;
  final String semanticLabel;

  /// What it shows: an icon, or for the speed its value.
  final PhonePlayerGlyph? glyph;
  final String? text;

  /// Its panel is open.
  final bool highlighted;

  /// Its feature is on.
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

/// Scrim behind player controls (`.pscrim`): darkest under the two bars, and
/// never clear in between, where the white center buttons sit on the picture.
class PhonePlayerScrim extends StatelessWidget {
  const PhonePlayerScrim({super.key, this.opacity = 1.0});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    // Faded through its own colors: an Opacity here is a second full screen to
    // compose for every frame of the fade.
    Color shade(double alpha) => Color.fromRGBO(0, 0, 0, alpha * opacity);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.28, 0.54, 1.0],
            colors: [shade(0.66), shade(0.38), shade(0.38), shade(0.80)],
          ),
        ),
      ),
    );
  }
}

/// Back, what is playing, and on the right when it ends and picture-in-picture.
class PhonePlayerTopBar extends StatelessWidget {
  const PhonePlayerTopBar({
    super.key,
    required this.title,
    this.logo,
    this.subtitle,
    this.endClock,
    this.pip,
    this.onBack,
  });

  final String title;
  final ImageProvider<Object>? logo;
  final String? subtitle;
  final String? endClock;
  final PhonePlayerBarButtonData? pip;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final side = PhonePlayerMetrics.sidePad(MediaQuery.paddingOf(context));
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    final aux = theme
        .bodyStyle(
          14,
          color: const Color.fromRGBO(245, 245, 247, 0.78),
          height: 1.35,
        )
        .copyWith(
          fontFeatures: PhoneMetrics.tabularNums,
          shadows: kPhonePlayerTextShadow,
        );
    final name = Text(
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
          .copyWith(shadows: kPhonePlayerTextShadow),
    );
    return Padding(
      // The glyphs sit inside 48 dp targets; pull those out so the glyphs, not
      // the targets, line up with the timeline below.
      padding: EdgeInsets.fromLTRB(
        side - 18,
        12,
        side - (pip == null ? 0 : 13),
        0,
      ),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            PhonePlayerIconButton(
              key: const Key('phone_player_back'),
              label: '返回',
              onTap: onBack,
              child: PhonePlayerGlyphIcon(PhonePlayerGlyph.back),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (logo != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 160,
                        maxHeight: hasSubtitle ? 26 : 34,
                      ),
                      child: Image(
                        image: logo!,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        errorBuilder: (_, _, _) => name,
                      ),
                    )
                  else
                    name,
                  if (hasSubtitle)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: aux,
                    ),
                ],
              ),
            ),
            if (endClock != null) ...[
              const SizedBox(width: 16),
              Text(endClock!, maxLines: 1, softWrap: false, style: aux),
            ],
            if (pip != null) ...[
              const SizedBox(width: 6),
              _BarButton(pip!),
            ],
          ],
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton(this.data);

  final PhonePlayerBarButtonData data;

  @override
  Widget build(BuildContext context) {
    final color = data.active ? _kPlayerAccent : const Color(0xFFF5F5F7);
    final glyph = data.glyph;
    return PhonePlayerIconButton(
      key: data.key,
      label: data.semanticLabel,
      width: glyph == null ? null : 48,
      highlighted: data.highlighted,
      onTap: data.onTap,
      child: glyph != null
          ? PhonePlayerGlyphIcon(glyph, color: color)
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                data.text!,
                maxLines: 1,
                softWrap: false,
                style: EvTheme.of(context)
                    .bodyStyle(
                      17,
                      fontWeight: FontWeight.w600,
                      color: color,
                      height: 1.2,
                    )
                    .copyWith(
                      fontFeatures: PhoneMetrics.tabularNums,
                      shadows: kPhonePlayerTextShadow,
                    ),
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

/// The timeline: touch or drag anywhere along it to seek.
class PhonePlayerProgressBar extends StatefulWidget {
  const PhonePlayerProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.bufferedUntil,
    this.introRange,
    this.chapters = const [],
    this.scrubbing = false,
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

  /// A drag is under way somewhere: the bar thickens and its knob grows.
  final bool scrubbing;
  final ValueChanged<Duration>? onTapSeek;
  final ValueChanged<Duration>? onScrubStart;
  final ValueChanged<Duration>? onScrubUpdate;
  final ValueChanged<Duration>? onScrubEnd;

  @override
  State<PhonePlayerProgressBar> createState() => _PhonePlayerProgressBarState();
}

class _PhonePlayerProgressBarState extends State<PhonePlayerProgressBar>
    with SingleTickerProviderStateMixin {
  bool _dragging = false;
  Duration _dragTarget = Duration.zero;

  /// 0 at rest, 1 while dragging.
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncGrow();
  }

  @override
  void didUpdateWidget(PhonePlayerProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncGrow();
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  void _syncGrow() {
    final active = _dragging || widget.scrubbing;
    if (PhoneMotion.isDisabled(context)) {
      _grow.value = active ? 1 : 0;
    } else if (active) {
      _grow.forward();
    } else {
      _grow.reverse();
    }
  }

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
    _syncGrow();
    widget.onScrubEnd?.call(_dragTarget);
  }

  @override
  Widget build(BuildContext context) {
    final posFrac = _fraction(_dragging ? _dragTarget : widget.position);
    final bufFrac = math.max(posFrac, _fraction(widget.bufferedUntil));
    final intro = widget.introRange;
    final introStart = intro == null ? 0.0 : _fraction(intro.start);
    final introEnd = intro == null ? 0.0 : _fraction(intro.end);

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
            _syncGrow();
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
            height: PhonePlayerMetrics.timelineHeight,
            child: AnimatedBuilder(
              animation: _grow,
              builder: (context, _) {
                final height = 4 + 4 * Curves.easeOut.transform(_grow.value);
                Widget segment(double from, double to, Color color) =>
                    Positioned(
                      left: width * from,
                      width: width * math.max(0.0, to - from),
                      height: height,
                      child: ColoredBox(color: color),
                    );
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    SizedBox(
                      width: width,
                      height: height,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Stack(
                          children: [
                            segment(
                              0,
                              1,
                              const Color.fromRGBO(255, 255, 255, 0.24),
                            ),
                            segment(
                              0,
                              bufFrac,
                              const Color.fromRGBO(255, 255, 255, 0.30),
                            ),
                            segment(
                              introStart,
                              introEnd,
                              const Color(0xFFD97757),
                            ),
                            segment(0, posFrac, const Color(0xFFFFFFFF)),
                            if (showChapterTicks)
                              for (var i = 0; i < chapterFracs.length; i++)
                                Positioned(
                                  key: Key('phone_player_chapter_notch_$i'),
                                  left: width * chapterFracs[i] - 1.5,
                                  width: 3,
                                  height: height,
                                  child: const ColoredBox(
                                    color: Color.fromRGBO(0, 0, 0, 0.60),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: width * posFrac - 7,
                      child: Transform.scale(
                        scale: 1 + 0.5 * EvCurves.spring.transform(_grow.value),
                        child: const SizedBox.square(
                          dimension: 14,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFFFFFFFF),
                              boxShadow: [
                                BoxShadow(
                                  offset: Offset(0, 1),
                                  blurRadius: 5,
                                  color: Color.fromRGBO(0, 0, 0, 0.45),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// Time played, the bar, time left. The two times hold the width of the longest
/// they can get, so the bar never shifts as the digits change.
class PhonePlayerTimeline extends StatelessWidget {
  const PhonePlayerTimeline({
    super.key,
    required this.position,
    required this.duration,
    required this.bar,
  });

  final Duration position;
  final Duration duration;
  final Widget bar;

  static const double _gap = 14;

  static TextStyle _style(BuildContext context) => EvTheme.of(context)
      .bodyStyle(
        14,
        fontWeight: FontWeight.w500,
        color: const Color(0xFFF5F5F7),
        height: 1.35,
      )
      .copyWith(
        fontFeatures: PhoneMetrics.tabularNums,
        shadows: kPhonePlayerTextShadow,
      );

  static double _widthOf(BuildContext context, String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text.replaceAll(RegExp('[0-9]'), '0'),
        style: _style(context),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  /// Where the bar starts and ends, measured from the timeline's own edges.
  static ({double left, double right}) barInsets(
    BuildContext context,
    Duration duration,
  ) {
    final total = formatPlayerTime(duration);
    return (
      left: _widthOf(context, total) + _gap,
      right: _widthOf(context, '-$total') + _gap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final insets = barInsets(context, duration);
    final remaining = duration > position ? duration - position : Duration.zero;
    Widget time(String text, double width, TextAlign align) => SizedBox(
      width: width - _gap,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        textAlign: align,
        style: _style(context),
      ),
    );
    return SizedBox(
      height: PhonePlayerMetrics.timelineHeight,
      child: Row(
        children: [
          time(formatPlayerTime(position), insets.left, TextAlign.left),
          const SizedBox(width: _gap),
          Expanded(child: bar),
          const SizedBox(width: _gap),
          time('-${formatPlayerTime(remaining)}', insets.right, TextAlign.right),
        ],
      ),
    );
  }
}

/// The landscape controls. While [scrubbing] everything but the scrim leaves and
/// [PhonePlayerSeekOverlay] draws the timeline in the same place; the bar here
/// stays mounted because it owns the finger that is dragging.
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
    this.entrance = kAlwaysCompleteAnimation,
    this.leftButtons = const [],
    this.rightButtons = const [],
    this.pip,
    this.showCenterControls = true,
    this.loading = false,
    this.scrubbing = false,
    this.scrim = true,
    this.seekBackSteps = 0,
    this.seekForwardSteps = 0,
    this.chapters = const [],
    this.introRange,
    this.progressBarKey,
    this.now,
    this.onBack,
    this.onTogglePlayPause,
    this.onSeekBack10,
    this.onSeekForward10,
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

  /// Runs 0 to 1 as the controls come in; the bars settle into place with it.
  final Animation<double> entrance;
  final List<PhonePlayerBarButtonData> leftButtons;
  final List<PhonePlayerBarButtonData> rightButtons;
  final PhonePlayerBarButtonData? pip;
  final bool showCenterControls;

  /// The ring takes the place of play/pause. The seek buttons stay: taps in a
  /// row have to keep landing while the first of them is still loading.
  final bool loading;
  final bool scrubbing;

  /// False where the page draws [PhonePlayerScrim] itself, below the subtitles.
  final bool scrim;

  /// See [PhonePlayerSeekButton.steps].
  final int seekBackSteps;
  final int seekForwardSteps;
  final List<ChapterMark> chapters;
  final TimeRange? introRange;
  final GlobalKey? progressBarKey;
  final DateTime? now;
  final VoidCallback? onBack;
  final VoidCallback? onTogglePlayPause;
  final VoidCallback? onSeekBack10;
  final VoidCallback? onSeekForward10;
  final ValueChanged<Duration>? onTapSeek;
  final ValueChanged<Duration>? onScrubStart;
  final ValueChanged<Duration>? onScrubUpdate;
  final ValueChanged<Duration>? onScrubEnd;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final side = PhonePlayerMetrics.sidePad(safe);
    final remaining = duration > position ? duration - position : Duration.zero;
    Widget leaves(Widget child) => AnimatedOpacity(
      opacity: scrubbing ? 0 : 1,
      duration: PhoneMotion.resolve(context, const Duration(milliseconds: 140)),
      child: child,
    );

    return Stack(
      key: const Key('phone_player_controls'),
      fit: StackFit.expand,
      children: [
        if (scrim) const Positioned.fill(child: PhonePlayerScrim()),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: leaves(
            _OsdSlide(
              entrance: entrance,
              dy: -8,
              child: PhonePlayerTopBar(
                title: title,
                logo: logo,
                subtitle: episodeMeta,
                endClock: duration > Duration.zero
                    ? formatEndClock(now ?? DateTime.now(), remaining)
                    : null,
                pip: pip,
                onBack: onBack,
              ),
            ),
          ),
        ),
        Center(
          child: leaves(
            _CenterControlsFadeSlot(
              visible: showCenterControls,
              child: Row(
                key: const Key('phone_player_center_controls'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhonePlayerSeekButton(
                    key: const Key('phone_player_back10'),
                    forward: false,
                    steps: seekBackSteps,
                    onTap: onSeekBack10,
                  ),
                  const SizedBox(width: 52),
                  Visibility(
                    visible: !loading,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: PhonePlayerPlayPauseButton(
                      key: const Key('phone_player_play_pause'),
                      playing: isPlaying,
                      onTap: onTogglePlayPause,
                    ),
                  ),
                  const SizedBox(width: 52),
                  PhonePlayerSeekButton(
                    key: const Key('phone_player_fwd10'),
                    forward: true,
                    steps: seekForwardSteps,
                    onTap: onSeekForward10,
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: PhonePlayerMetrics.bottomPadFor(safe.bottom),
          child: _OsdSlide(
            entrance: entrance,
            dy: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: Opacity(
                    opacity: scrubbing ? 0 : 1,
                    child: PhonePlayerTimeline(
                      position: position,
                      duration: duration,
                      bar: KeyedSubtree(
                        key: progressBarKey,
                        child: PhonePlayerProgressBar(
                          position: position,
                          duration: duration,
                          bufferedUntil: bufferedUntil,
                          introRange: introRange,
                          chapters: chapters,
                          scrubbing: scrubbing,
                          onTapSeek: onTapSeek,
                          onScrubStart: onScrubStart,
                          onScrubUpdate: onScrubUpdate,
                          onScrubEnd: onScrubEnd,
                        ),
                      ),
                    ),
                  ),
                ),
                leaves(
                  Padding(
                    // Pulled out so the glyphs line up with the timeline.
                    padding: EdgeInsets.only(left: side - 14, right: side - 16),
                    child: SizedBox(
                      height: PhonePlayerMetrics.buttonRowHeight,
                      child: Row(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                spacing: 6,
                                children: [
                                  for (final button in leftButtons)
                                    _BarButton(button),
                                ],
                              ),
                            ),
                          ),
                          for (final button in rightButtons) ...[
                            const SizedBox(width: 6),
                            _BarButton(button),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OsdSlide extends StatelessWidget {
  const _OsdSlide({
    required this.entrance,
    required this.dy,
    required this.child,
  });

  final Animation<double> entrance;
  final double dy;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: entrance,
    child: child,
    builder: (_, child) => Transform.translate(
      offset: Offset(0, dy * (1 - EvCurves.osd.transform(entrance.value))),
      child: child,
    ),
  );
}

class _CenterControlsFadeSlot extends StatefulWidget {
  const _CenterControlsFadeSlot({
    required this.visible,
    required this.child,
  });

  final bool visible;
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
      if (PhoneMotion.isDisabled(context)) {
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

/// Vector icon over a dark copy of itself (no blur, see the glyphs) for bare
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
          child: EvIcon(
            icon,
            size: size,
            color: const Color.fromRGBO(0, 0, 0, 0.45),
            forcePaper: false,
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

/// The skip-intro pill, which rides above the controls when they are up, or the
/// next-episode card at the end.
class PhonePlayerFloatingPrompt extends StatelessWidget {
  const PhonePlayerFloatingPrompt({
    super.key,
    this.controlsVisible = false,
    required this.showSkipIntro,
    required this.showCreditsNext,
    required this.creditsSecondsLeft,
    required this.creditsProgress,
    this.nextEpisode,
    this.onSkipIntro,
    this.onPlayNext,
    this.onDismissCredits,
  });

  final bool controlsVisible;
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
    final safe = MediaQuery.paddingOf(context);
    return AnimatedPositioned(
      duration: PhoneMotion.resolve(context, const Duration(milliseconds: 240)),
      curve: EvCurves.osd,
      right: PhonePlayerMetrics.sidePad(safe),
      bottom: controlsVisible ? PhonePlayerMetrics.barTop(safe) + 10 : 24,
      child: PhonePlayerSkipIntroPill(
        key: const Key('phone_player_skip_intro'),
        onTap: onSkipIntro,
      ),
    );
  }
}

/// What shows while a finger is choosing a new position: the picture there, its
/// time, and the timeline where it already was.
class PhonePlayerSeekOverlay extends StatelessWidget {
  const PhonePlayerSeekOverlay({
    super.key,
    required this.targetPosition,
    required this.delta,
    required this.duration,
    required this.bufferedUntil,
    this.chapters = const [],
    this.introRange,
    this.thumbnail,
    this.barInPlace = false,
  });

  final Duration targetPosition;
  final Duration delta;
  final Duration duration;
  final Duration bufferedUntil;
  final List<ChapterMark> chapters;
  final TimeRange? introRange;
  final ImageProvider<Object>? thumbnail;

  /// The controls were up, so the timeline is already on screen: take over from
  /// it at once instead of fading in.
  final bool barInPlace;

  static const double _previewWidth = 208;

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
    final safe = MediaQuery.paddingOf(context);
    final side = PhonePlayerMetrics.sidePad(safe);
    final fraction = duration.inMilliseconds > 0
        ? (targetPosition.inMilliseconds / duration.inMilliseconds).clamp(
            0.0,
            1.0,
          )
        : 0.0;
    final chapter = _chapterTitleAt(targetPosition);
    final bar = PhonePlayerTimeline.barInsets(context, duration);
    final timeline = PhonePlayerTimeline(
      position: targetPosition,
      duration: duration,
      bar: PhonePlayerProgressBar(
        position: targetPosition,
        duration: duration,
        bufferedUntil: bufferedUntil,
        introRange: introRange,
        chapters: chapters,
        scrubbing: true,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final barLeft = side + bar.left;
        final barWidth = math.max(0.0, width - side - bar.right - barLeft);
        final previewLeft = (barLeft + barWidth * fraction - _previewWidth / 2)
            .clamp(side, math.max(side, width - side - _previewWidth))
            .toDouble();
        final small = theme
            .bodyStyle(
              15,
              fontWeight: FontWeight.w500,
              color: const Color.fromRGBO(245, 245, 247, 0.78),
              height: 1.3,
            )
            .copyWith(
              fontFeatures: PhoneMetrics.tabularNums,
              shadows: kPhonePlayerTextShadow,
            );

        return IgnorePointer(
          child: Stack(
            key: const Key('phone_player_seek_overlay'),
            fit: StackFit.expand,
            children: [
              _Appear(
                duration: const Duration(milliseconds: 150),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.12)),
                    if (!barInPlace) const PhonePlayerScrim(),
                  ],
                ),
              ),
              Positioned(
                left: side,
                right: side,
                bottom:
                    PhonePlayerMetrics.bottomPadFor(safe.bottom) +
                    PhonePlayerMetrics.buttonRowHeight,
                child: barInPlace
                    ? timeline
                    : _Appear(
                        duration: const Duration(milliseconds: 150),
                        child: timeline,
                      ),
              ),
              Positioned(
                left: previewLeft,
                width: _previewWidth,
                bottom: PhonePlayerMetrics.barTop(safe) + 4,
                child: _Appear(
                  duration: const Duration(milliseconds: 220),
                  rise: 10,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (thumbnail != null)
                        Container(
                          key: const Key('phone_player_seek_thumb'),
                          width: _previewWidth,
                          height: _previewWidth * 9 / 16,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: const [
                              BoxShadow(
                                offset: Offset(0, 8),
                                blurRadius: 24,
                                color: Color.fromRGBO(0, 0, 0, 0.50),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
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
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              formatPlayerTime(targetPosition),
                              style: theme
                                  .bodyStyle(
                                    26,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFF5F5F7),
                                    height: 1.3,
                                  )
                                  .copyWith(
                                    fontFeatures: PhoneMetrics.tabularNums,
                                    shadows: kPhonePlayerTextShadow,
                                  ),
                            ),
                            const SizedBox(width: 8),
                            Text(formatSeekDelta(delta), style: small),
                          ],
                        ),
                      ),
                      if (chapter != null)
                        Text(
                          chapter,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Fades its child in once, optionally rising and growing into place.
class _Appear extends StatelessWidget {
  const _Appear({required this.duration, required this.child, this.rise = 0});

  final Duration duration;
  final double rise;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (PhoneMotion.isDisabled(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      child: child,
      builder: (_, t, child) {
        final faded = Opacity(opacity: t, child: child);
        if (rise == 0) return faded;
        final settle = EvCurves.spring.transform(t);
        return Transform.translate(
          offset: Offset(0, rise * (1 - settle)),
          child: Transform.scale(
            scale: 0.94 + 0.06 * settle,
            alignment: Alignment.bottomCenter,
            child: faded,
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
    // The ring itself is centered, level with the seek buttons beside it; the
    // line hangs below.
    final ring = Center(
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          PhonePlayerSpinner(animate: animate, covered: covered),
          Positioned(
            top: PhonePlayerSpinner.size + 14,
            left: -80,
            right: -80,
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: EvTheme.of(context)
                  .bodyStyle(
                    15,
                    color: showBackdrop
                        ? const Color.fromRGBO(235, 235, 245, 0.80)
                        : const Color(0xFFF5F5F7),
                  )
                  .copyWith(
                    fontFeatures: PhoneMetrics.tabularNums,
                    shadows: showBackdrop ? null : kPhonePlayerTextShadow,
                  ),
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
