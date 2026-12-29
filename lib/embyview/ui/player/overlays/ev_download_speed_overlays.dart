import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kLowSpeedThresholdBytesPerSec = 2 * 1024 * 1024;

/// Distinct status-aware color for the minimalist downward half-arrow icon,
/// visually separated from the numeric speed text (`pal.ink`) across both
/// Cinema and Paper themes.
Color evDownloadSpeedArrowColor(
  EvPanelPalette pal, {
  required int bytesPerSec,
  required PlaybackPhase phase,
}) {
  if (bytesPerSec <= 0) return pal.ink3;
  if (phase == PlaybackPhase.buffering ||
      bytesPerSec < _kLowSpeedThresholdBytesPerSec) {
    return pal.accent;
  }
  return const Color(0xFF7BE0A5);
}

/// Shared inner readout pairing a tinted downward half-arrow (`⇂`) with a
/// tabular-numeral speed string (e.g. `18.4 MB/s`, `680 KB/s`, `0 KB/s`).
class EvDownloadSpeedReadout extends StatelessWidget {
  const EvDownloadSpeedReadout({
    super.key,
    required this.bytesPerSec,
    required this.phase,
    required this.label,
    required this.iconSize,
    required this.fontSize,
    this.spacing = 4.0,
  });

  final int bytesPerSec;
  final PlaybackPhase phase;
  final String label;
  final double iconSize;
  final double fontSize;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final pal = EvPanelPalette.of(t);
    final arrowColor = evDownloadSpeedArrowColor(
      pal,
      bytesPerSec: bytesPerSec,
      phase: phase,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        EvIcon(
          EvIcons.halfArrowDown,
          size: iconSize,
          color: arrowColor,
          forcePaper: false,
        ),
        SizedBox(width: spacing),
        Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: t
              .bodyStyle(fontSize, fontWeight: FontWeight.w500, color: pal.ink)
              .copyWith(fontFeatures: _kTabular),
        ),
      ],
    );
  }
}

/// Top-right compact floating download-speed pill displayed when the OSD
/// control bar is collapsed and `DownloadSpeedDisplayMode.always` is active.
/// Rests at subtle opacity (0.78) and rises to 1.0 on hover; tapping toggles
/// the playback statistics popover.
class EvCollapsedDownloadSpeedPill extends StatefulWidget {
  const EvCollapsedDownloadSpeedPill({
    super.key,
    required this.visible,
    required this.bytesPerSec,
    required this.phase,
    this.panelOpen = false,
    this.onTap,
  });

  final bool visible;
  final int? bytesPerSec;
  final PlaybackPhase phase;
  final bool panelOpen;
  final VoidCallback? onTap;

  @override
  State<EvCollapsedDownloadSpeedPill> createState() =>
      _EvCollapsedDownloadSpeedPillState();
}

class _EvCollapsedDownloadSpeedPillState
    extends State<EvCollapsedDownloadSpeedPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(EvTheme.of(context));
    final speedBytes = widget.bytesPerSec;
    final label = evFormatDownloadSpeed(speedBytes);
    if (speedBytes == null || label == null) {
      return const SizedBox.shrink();
    }
    final show = widget.visible;
    final pillRadius = BorderRadius.circular(999);
    final bg = _hovered ? pal.glassHoverBg : pal.glassBg;

    final pillInner = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: s.rem(2.125),
      padding: EdgeInsets.symmetric(horizontal: s.rem(0.625)),
      decoration: BoxDecoration(
        color: s.isBig
            ? (_hovered ? const Color(0xF52A2A32) : const Color(0xF21A1A1F))
            : bg,
        borderRadius: pillRadius,
        border: Border.all(color: pal.glassBorder, width: 1),
      ),
      child: Center(
        widthFactor: 1,
        child: EvDownloadSpeedReadout(
          bytesPerSec: speedBytes,
          phase: widget.phase,
          label: label,
          iconSize: s.rem(0.9),
          fontSize: s.font(0.8125),
          spacing: s.rem(0.28),
        ),
      ),
    );
    final pill = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: pillRadius,
        boxShadow: pal.softShadow(s),
      ),
      child: s.isBig
          ? pillInner
          : ClipRRect(
              borderRadius: pillRadius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: pal.blurSigma,
                  sigmaY: pal.blurSigma,
                ),
                child: pillInner,
              ),
            ),
    );

    Widget interactive = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        key: const Key('ev_player_collapsed_speed_pill'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: pill,
      ),
    );

    if (Overlay.maybeOf(context) != null) {
      interactive = Tooltip(
        message: '播放统计 · 下载速度',
        waitDuration: const Duration(milliseconds: 350),
        preferBelow: true,
        verticalOffset: s.rem(1.6),
        padding: EdgeInsets.symmetric(
          horizontal: s.rem(0.65),
          vertical: s.rem(0.4),
        ),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(20, 20, 24, 0.94),
          borderRadius: BorderRadius.circular(s.rem(0.5)),
        ),
        textStyle: TextStyle(
          color: const Color(0xFFF5F5F7),
          fontSize: s.font(0.8125),
          fontWeight: FontWeight.w500,
          decoration: TextDecoration.none,
        ),
        child: interactive,
      );
    }

    return Align(
      alignment: Alignment.topRight,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 350),
        curve: const Cubic(0.2, 0.8, 0.2, 1.0),
        padding: EdgeInsets.only(
          top: s.rem(1.25),
          right: (widget.panelOpen ? s.rem(29.0) : 0.0) + s.rem(1.5),
        ),
        child: IgnorePointer(
          ignoring: !show,
          child: AnimatedOpacity(
            key: const Key('ev_player_collapsed_speed_opacity'),
            opacity: show ? (_hovered ? 1.0 : 0.78) : 0.0,
            duration: Duration(milliseconds: show ? 220 : 280),
            curve: Curves.ease,
            child: Semantics(
              button: true,
              label: '下载速度 $label',
              child: interactive,
            ),
          ),
        ),
      ),
    );
  }
}

/// Reports buffering only once it has lasted. A skip inside the buffer pauses
/// for about a quarter of a second; reacting to that only makes the loading
/// pill flash and the skip look like a stall.
class EvSustainedBuffering extends StatefulWidget {
  const EvSustainedBuffering({super.key, required this.buffering, required this.builder});

  static const patience = Duration(milliseconds: 400);

  final bool buffering;
  final Widget Function(BuildContext context, bool sustained) builder;

  @override
  State<EvSustainedBuffering> createState() => _EvSustainedBufferingState();
}

class _EvSustainedBufferingState extends State<EvSustainedBuffering> {
  Timer? _timer;
  bool _sustained = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(EvSustainedBuffering old) {
    super.didUpdateWidget(old);
    if (widget.buffering != old.buffering) _arm();
  }

  void _arm() {
    _timer?.cancel();
    _sustained = false;
    if (!widget.buffering) return;
    _timer = Timer(EvSustainedBuffering.patience, () {
      if (mounted) setState(() => _sustained = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _sustained);
}

/// Top-center mid-playback buffering pill reusing `EvPlayerToast` placement and
/// dual-theme frosted glass / paper styling.
class EvBufferingPill extends StatefulWidget {
  const EvBufferingPill({
    super.key,
    required this.visible,
    required this.displayMode,
    this.bytesPerSec,
    this.toastVisible = false,
  });

  final bool visible;
  final DownloadSpeedDisplayMode displayMode;
  final int? bytesPerSec;
  final bool toastVisible;

  @override
  State<EvBufferingPill> createState() => _EvBufferingPillState();
}

class _EvBufferingPillState extends State<EvBufferingPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSpin();
  }

  @override
  void didUpdateWidget(EvBufferingPill old) {
    super.didUpdateWidget(old);
    if (widget.visible != old.visible) {
      _syncSpin();
    }
  }

  void _syncSpin() {
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.visible && !disabled) {
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
    } else if (_spinCtrl.isAnimating) {
      _spinCtrl.stop();
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final pal = EvPanelPalette.of(theme);
    final speedLabel = widget.displayMode == DownloadSpeedDisplayMode.off
        ? null
        : evFormatDownloadSpeed(widget.bytesPerSec);
    final message = speedLabel != null ? '正在缓冲 · $speedLabel' : '正在缓冲';
    final cardRadius = BorderRadius.circular(scale.rem(1.125));

    final surfaceInner = DecoratedBox(
      decoration: BoxDecoration(
        color: scale.isBig ? const Color(0xF51A1A1F) : const Color(0x7528282E),
        borderRadius: cardRadius,
        border: Border.all(color: pal.glassBorder, width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: scale.rem(1.25),
          vertical: scale.rem(0.95),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: scale.rem(1.85),
              height: scale.rem(1.85),
              child: AnimatedBuilder(
                animation: _spinCtrl,
                builder: (_, _) => CustomPaint(
                  painter: _BufferingArcPainter(
                    progress: _spinCtrl.value,
                    trackColor: pal.line,
                    arcColor: pal.accent,
                  ),
                ),
              ),
            ),
            SizedBox(height: scale.rem(0.55)),
            Text(
              message,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: theme
                  .bodyStyle(
                    scale.font(0.875),
                    fontWeight: FontWeight.w500,
                    color: pal.ink,
                  )
                  .copyWith(fontFeatures: _kTabular),
            ),
          ],
        ),
      ),
    );
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: cardRadius,
        boxShadow: pal.softShadow(scale),
      ),
      child: scale.isBig
          ? surfaceInner
          : ClipRRect(
              borderRadius: cardRadius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: pal.blurSigma,
                  sigmaY: pal.blurSigma,
                ),
                child: surfaceInner,
              ),
            ),
    );

    return IgnorePointer(
      child: Align(
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.max(0.0, scale.size.width - scale.gutter * 2),
          ),
          child: AnimatedOpacity(
            key: const Key('ev_player_buffering_opacity'),
            opacity: widget.visible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 240),
            curve: EvCurves.soft,
            child: AnimatedContainer(
              key: const Key('ev_player_buffering_pill'),
              duration: const Duration(milliseconds: 240),
              curve: const Cubic(0.2, 0.8, 0.2, 1.0),
              transform: widget.visible
                  ? Matrix4.identity()
                  : Matrix4.diagonal3Values(0.94, 0.94, 1.0),
              transformAlignment: Alignment.center,
              child: surface,
            ),
          ),
        ),
      ),
    );
  }
}

class _BufferingArcPainter extends CustomPainter {
  const _BufferingArcPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.max(1.5, size.shortestSide * 0.12);
    final rect = Offset.zero & size;
    final deflated = rect.deflate(stroke / 2);
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..isAntiAlias = true;
    canvas.drawOval(deflated, trackPaint);

    final arcPaint = Paint()
      ..color = arcColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final startAngle = progress * math.pi * 2 - math.pi / 2;
    canvas.drawArc(deflated, startAngle, math.pi * 0.85, false, arcPaint);
  }

  @override
  bool shouldRepaint(_BufferingArcPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor;
}
