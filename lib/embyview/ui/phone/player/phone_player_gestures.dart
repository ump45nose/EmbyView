import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapSlop;
import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import 'phone_player_controls.dart';

/// HUD state for gesture feedback (double-tap ripple arc + volume/brightness bar).
@immutable
class PhonePlayerGestureHudState {
  const PhonePlayerGestureHudState({
    this.seekDeltaSeconds,
    this.volumeLevel,
    this.brightnessLevel,
  });

  /// Non-null when showing left (`< 0`) or right (`> 0`) double-tap seek arc.
  final int? seekDeltaSeconds;

  /// Non-null (0.0..1.0) when showing the right vertical volume bar.
  final double? volumeLevel;

  /// Non-null (0.0..1.0) when showing the left vertical brightness bar.
  final double? brightnessLevel;

  bool get isEmpty =>
      seekDeltaSeconds == null && volumeLevel == null && brightnessLevel == null;
}

/// Renders the visual gesture HUD overlays (`U3-gesture`):
/// - Left or right double-tap semi-circle ripple with `−10 秒` / `+10 秒`.
/// - Right vertical volume bar or left vertical brightness bar.
class PhonePlayerGestureHud extends StatelessWidget {
  const PhonePlayerGestureHud({
    super.key,
    required this.state,
  });

  final PhonePlayerGestureHudState state;

  @override
  Widget build(BuildContext context) {
    if (state.isEmpty) return const SizedBox.shrink();
    final theme = EvTheme.of(context);
    final seek = state.seekDeltaSeconds;
    final isLeftSeek = seek != null && seek < 0;

    return IgnorePointer(
      child: Stack(
        key: const Key('phone_player_gesture_hud'),
        fit: StackFit.expand,
        children: [
          const Positioned.fill(child: PhonePlayerScrim(opacity: 0.40)),
          if (seek != null) ...[
            Positioned(
              left: isLeftSeek ? -190 : null,
              right: isLeftSeek ? null : -190,
              top: -60,
              width: 470,
              height: 510,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.fromRGBO(255, 255, 255, 0.14),
                ),
              ),
            ),
            Positioned(
              left: isLeftSeek ? 80 : null,
              right: isLeftSeek ? null : 80,
              top: 0,
              bottom: 0,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvIcon(
                      isLeftSeek ? EvIcons.back10 : EvIcons.fwd10,
                      size: 40,
                      color: const Color(0xFFF5F5F7),
                      forcePaper: false,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isLeftSeek ? '−${seek.abs()} 秒' : '+$seek 秒',
                      key: const Key('phone_player_double_tap_label'),
                      style: theme
                          .bodyStyle(
                            17,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFFF5F5F7),
                          )
                          .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (state.volumeLevel != null)
            Positioned(
              right: 40,
              top: 105,
              child: _VerticalLevelBar(
                key: const Key('phone_player_volume_bar'),
                level: state.volumeLevel!,
                icon: state.volumeLevel! <= 0.001 ? EvIcons.mute : EvIcons.vol,
              ),
            ),
          if (state.brightnessLevel != null)
            Positioned(
              left: 40,
              top: 105,
              child: _VerticalLevelBar(
                key: const Key('phone_player_brightness_bar'),
                level: state.brightnessLevel!,
                icon: EvIcons.sun,
              ),
            ),
        ],
      ),
    );
  }
}

class _VerticalLevelBar extends StatelessWidget {
  const _VerticalLevelBar({
    super.key,
    required this.level,
    required this.icon,
  });

  final double level;
  final EvIconData icon;

  @override
  Widget build(BuildContext context) {
    final clamped = level.clamp(0.0, 1.0);
    final iconColor = clamped >= 0.24
        ? const Color(0xFF111111)
        : const Color(0xFFF5F5F7);
    return PhonePlayerGlass(
      width: 44,
      height: 180,
      borderRadius: 22,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: clamped,
              widthFactor: 1.0,
              child: const ColoredBox(
                color: Color.fromRGBO(255, 255, 255, 0.90),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: EvIcon(
                icon,
                size: 22,
                color: iconColor,
                forcePaper: false,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive touch gesture layer for the phone landscape player.
/// Handles:
/// - Single tap (toggle controls, or show unlock hint when locked)
/// - Double tap left/right half (±10s with rapid accumulation)
/// - Horizontal drag (scrub target, commit seek on release)
/// - Vertical drag left half (brightness) / right half (volume)
class PhonePlayerGestureLayer extends StatefulWidget {
  const PhonePlayerGestureLayer({
    super.key,
    required this.locked,
    this.scrubbing = false,
    required this.currentPosition,
    required this.duration,
    required this.currentVolume,
    required this.currentBrightness,
    required this.onTap,
    this.onRevertTap,
    required this.onSeekBy,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    this.onScrubCancel,
    required this.onVolumeChanged,
    required this.onBrightnessChanged,
    required this.onHudChanged,
  });

  final bool locked;
  final bool scrubbing;
  final Duration currentPosition;
  final Duration duration;
  final double currentVolume;
  final double currentBrightness;
  final VoidCallback onTap;

  /// Called when a second tap lands within the double-tap window, reverting
  /// the optimistic single-tap toggle emitted on tap 1.
  final VoidCallback? onRevertTap;
  final ValueChanged<Duration> onSeekBy;
  final ValueChanged<Duration> onScrubStart;
  final ValueChanged<Duration> onScrubUpdate;
  final ValueChanged<Duration> onScrubEnd;
  final VoidCallback? onScrubCancel;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<double> onBrightnessChanged;
  final ValueChanged<PhonePlayerGestureHudState> onHudChanged;

  @override
  State<PhonePlayerGestureLayer> createState() =>
      _PhonePlayerGestureLayerState();
}

class _PhonePlayerGestureLayerState extends State<PhonePlayerGestureLayer> {
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);

  Offset? _lastTapPos;
  bool _tap1WasReversible = false;
  Timer? _doubleTapResetTimer;
  int _accumulatedSeek = 0;
  Timer? _seekHudTimer;
  Timer? _barHudTimer;

  // Horizontal scrub drag state
  bool _horizontalDragging = false;
  Duration _scrubStartPos = Duration.zero;
  Duration _scrubCurrentPos = Duration.zero;
  double _scrubAccumDx = 0;

  // Vertical drag state
  bool _verticalDragging = false;
  bool _verticalIsLeft = false;
  double _verticalLevel = 0.5;

  @override
  void didUpdateWidget(PhonePlayerGestureLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrubbing && !widget.scrubbing) {
      _horizontalDragging = false;
    }
    if (!oldWidget.scrubbing && widget.scrubbing && _verticalDragging) {
      _verticalDragging = false;
      _barHudTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _doubleTapResetTimer?.cancel();
    _seekHudTimer?.cancel();
    _barHudTimer?.cancel();
    super.dispose();
  }

  void _clearPendingTap() {
    _doubleTapResetTimer?.cancel();
    _doubleTapResetTimer = null;
    _lastTapPos = null;
    _tap1WasReversible = false;
  }

  void _emitHud({
    int? seekDeltaSeconds,
    double? volumeLevel,
    double? brightnessLevel,
  }) {
    widget.onHudChanged(
      PhonePlayerGestureHudState(
        seekDeltaSeconds: seekDeltaSeconds,
        volumeLevel: volumeLevel,
        brightnessLevel: brightnessLevel,
      ),
    );
  }

  void _handleTapUp(TapUpDetails details, double width) {
    if (widget.scrubbing) return;
    final pos = details.localPosition;
    final lastPos = _lastTapPos;
    final withinWindow = _doubleTapResetTimer != null &&
        lastPos != null &&
        (pos - lastPos).distance <= kDoubleTapSlop;

    if (withinWindow) {
      final shouldRevert = _tap1WasReversible;
      _clearPendingTap();
      if (shouldRevert) {
        widget.onRevertTap?.call();
      }
      if (!widget.locked) {
        _handleDoubleTap(width, pos);
      }
      return;
    }

    _clearPendingTap();
    _lastTapPos = pos;
    _tap1WasReversible = true;
    _doubleTapResetTimer = Timer(_doubleTapWindow, _clearPendingTap);
    widget.onTap();
  }

  void _handleDoubleTap(double width, Offset position) {
    if (widget.locked || widget.scrubbing) return;
    final dx = position.dx;
    final isLeft = dx < width / 2;
    final step = isLeft ? -10 : 10;
    final sameDirection =
        (_accumulatedSeek < 0 && isLeft) || (_accumulatedSeek > 0 && !isLeft);
    _accumulatedSeek = sameDirection ? _accumulatedSeek + step : step;

    widget.onSeekBy(Duration(seconds: step));
    _emitHud(seekDeltaSeconds: _accumulatedSeek);

    _seekHudTimer?.cancel();
    _seekHudTimer = Timer(const Duration(milliseconds: 900), () {
      _accumulatedSeek = 0;
      if (mounted) _emitHud();
    });
  }

  void _handleHorizontalStart(DragStartDetails details) {
    if (widget.locked || widget.scrubbing || widget.duration.inMilliseconds <= 0) {
      return;
    }
    _clearPendingTap();
    _horizontalDragging = true;
    _scrubStartPos = widget.currentPosition;
    _scrubCurrentPos = widget.currentPosition;
    _scrubAccumDx = 0;
    widget.onScrubStart(_scrubCurrentPos);
  }

  void _handleHorizontalUpdate(DragUpdateDetails details, double width) {
    if (!_horizontalDragging ||
        widget.locked ||
        widget.duration.inMilliseconds <= 0 ||
        width <= 0) {
      return;
    }
    _scrubAccumDx += details.delta.dx;
    // Full width drag scrubs up to 180 seconds (or full duration if shorter).
    final maxSpanMs = widget.duration.inMilliseconds < 180000
        ? widget.duration.inMilliseconds
        : 180000;
    final deltaMs = (_scrubAccumDx / width * maxSpanMs).round();
    final targetMs = (_scrubStartPos.inMilliseconds + deltaMs)
        .clamp(0, widget.duration.inMilliseconds);
    _scrubCurrentPos = Duration(milliseconds: targetMs);
    widget.onScrubUpdate(_scrubCurrentPos);
  }

  void _handleHorizontalEnd(DragEndDetails details) {
    if (!_horizontalDragging) return;
    _horizontalDragging = false;
    if (widget.locked || widget.duration.inMilliseconds <= 0) {
      widget.onScrubCancel?.call();
      return;
    }
    widget.onScrubEnd(_scrubCurrentPos);
  }

  void _handleVerticalStart(DragStartDetails details, double width) {
    if (widget.locked || widget.scrubbing) return;
    _clearPendingTap();
    _verticalDragging = true;
    _barHudTimer?.cancel();
    _verticalIsLeft = details.localPosition.dx < width / 2;
    _verticalLevel =
        _verticalIsLeft ? widget.currentBrightness : widget.currentVolume;
    if (_verticalIsLeft) {
      _emitHud(brightnessLevel: _verticalLevel);
    } else {
      _emitHud(volumeLevel: _verticalLevel);
    }
  }

  void _handleVerticalUpdate(DragUpdateDetails details, double height) {
    if (!_verticalDragging || widget.locked || widget.scrubbing || height <= 0) {
      return;
    }
    final sensitivity = height * 0.65;
    _verticalLevel = (_verticalLevel - details.delta.dy / sensitivity)
        .clamp(0.0, 1.0);
    if (_verticalIsLeft) {
      widget.onBrightnessChanged(_verticalLevel);
      _emitHud(brightnessLevel: _verticalLevel);
    } else {
      widget.onVolumeChanged(_verticalLevel);
      _emitHud(volumeLevel: _verticalLevel);
    }
  }

  void _handleVerticalEnd(DragEndDetails details) {
    if (!_verticalDragging) return;
    _verticalDragging = false;
    if (widget.locked || widget.scrubbing) return;
    _barHudTimer?.cancel();
    _barHudTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) _emitHud();
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        return GestureDetector(
          key: const Key('phone_player_gesture_layer'),
          behavior: HitTestBehavior.translucent,
          onTapUp: (d) => _handleTapUp(d, width),
          onHorizontalDragStart: _handleHorizontalStart,
          onHorizontalDragUpdate: (d) => _handleHorizontalUpdate(d, width),
          onHorizontalDragEnd: _handleHorizontalEnd,
          onHorizontalDragCancel: () => _handleHorizontalEnd(DragEndDetails()),
          onVerticalDragStart: (d) => _handleVerticalStart(d, width),
          onVerticalDragUpdate: (d) => _handleVerticalUpdate(d, height),
          onVerticalDragEnd: _handleVerticalEnd,
          onVerticalDragCancel: () => _handleVerticalEnd(DragEndDetails()),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}
