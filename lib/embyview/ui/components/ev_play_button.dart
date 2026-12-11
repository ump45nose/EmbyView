import 'dart:math' as math;

import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Primary circular play button with an outer resume progress ring (`.pbtn`).
/// Never expands inline text on focus/hover — remaining time belongs in
/// [tooltip] and [semanticLabel].
class EvPlayButton extends StatefulWidget {
  const EvPlayButton({
    super.key,
    this.progress = 0.0,
    this.tooltip,
    this.semanticLabel,
    this.onPressed,
    this.focusNode,
    this.onImage,
    this.previewFocused = false,
  });

  /// Playback progress in `[0.0, 1.0]`. `0.0` draws only the subtle outer track.
  final double progress;
  final String? tooltip;
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool? onImage;

  /// Static focus preview flag used by the component gallery.
  final bool previewFocused;

  @override
  State<EvPlayButton> createState() => _EvPlayButtonState();
}

class _EvPlayButtonState extends State<EvPlayButton> {
  FocusNode? _ownedNode;
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;
  bool _isHighlighted(BuildContext context) =>
      widget.previewFocused ||
      (_enabled &&
          (_hovered || (_focused && EvFocusModality.isKeyboardMode(context))));

  FocusNode get _node {
    final node = widget.focusNode ?? (_ownedNode ??= FocusNode(debugLabel: 'ev_play_button'));
    evMarkInteractiveFocusNode(node);
    return node;
  }

  @override
  void didUpdateWidget(EvPlayButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode == null && widget.focusNode != null) {
      _ownedNode?.dispose();
      _ownedNode = null;
    }
  }

  @override
  void dispose() {
    _ownedNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final onImage = widget.onImage ?? t.onImage;
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final coreSize = s.iconButtonSize;
    final ringGap = s.rem(s.isBig ? 0.25 : 0.3125);
    final outerSize = coreSize + ringGap * 2;
    final iconSize = s.rem(s.isBig ? 1.0625 : 1.375);
    final progress = widget.progress.clamp(0.0, 1.0);

    final trackColor = t.isPaper
        ? (onImage
            ? const Color.fromRGBO(255, 255, 255, 0.30)
            : const Color.fromRGBO(20, 20, 19, 0.16))
        : t.ink.withValues(alpha: 0.22);

    final haloColor = t.isPaper && !onImage
        ? const Color.fromRGBO(20, 20, 19, 0.16)
        : const Color.fromRGBO(255, 255, 255, 0.22);

    final highlighted = _isHighlighted(context);
    final scaleVal = _pressed
        ? 0.96
        : (highlighted ? 1.08 : 1.0);

    final visual = SizedBox(
      width: outerSize,
      height: outerSize,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _EvPlayRingPainter(
                  progress: progress,
                  ringColor: t.priBg,
                  trackColor: trackColor,
                  strokeWidth: 2.5,
                ),
              ),
            ),
          ),
          AnimatedScale(
            scale: scaleVal,
            duration: disableAnimations ? Duration.zero : EvDurations.normal,
            curve: _pressed ? EvCurves.soft : EvCurves.out,
            child: AnimatedContainer(
              duration: disableAnimations ? Duration.zero : EvDurations.normal,
              curve: EvCurves.out,
              width: coreSize,
              height: coreSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.priBg,
                boxShadow: highlighted
                    ? [
                        BoxShadow(
                          color: haloColor,
                          spreadRadius: s.rem(0.3125),
                          blurRadius: 0,
                        ),
                        BoxShadow(
                          offset: Offset(0, s.rem(0.5)),
                          blurRadius: s.rem(1.5),
                          color: const Color.fromRGBO(0, 0, 0, 0.28),
                        ),
                      ]
                    : null,
              ),
              child: Transform.translate(
                offset: Offset(s.rem(0.0625), 0),
                child: EvIcon(EvIcons.play, size: iconSize, color: t.priFg),
              ),
            ),
          ),
        ],
      ),
    );

    final label = widget.semanticLabel ?? widget.tooltip ?? (progress > 0 ? '继续播放' : '播放');
    Widget result = Semantics(
      button: true,
      enabled: _enabled,
      label: label,
      child: Focus(
        focusNode: _node,
        canRequestFocus: _enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!_enabled || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onPressed!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
            onTap: _enabled ? widget.onPressed : null,
            child: visual,
          ),
        ),
      ),
    );

    if (widget.tooltip != null &&
        widget.tooltip!.isNotEmpty &&
        Overlay.maybeOf(context) != null) {
      result = Tooltip(message: widget.tooltip!, child: result);
    }
    return result;
  }
}

class _EvPlayRingPainter extends CustomPainter {
  const _EvPlayRingPainter({
    required this.progress,
    required this.ringColor,
    required this.trackColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color ringColor;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final arcPaint = Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_EvPlayRingPainter old) =>
      old.progress != progress ||
      old.ringColor != ringColor ||
      old.trackColor != trackColor ||
      old.strokeWidth != strokeWidth;
}
