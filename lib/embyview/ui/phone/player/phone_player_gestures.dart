import 'dart:async';
import 'dart:math' show Point, Rectangle;

import 'package:flutter/gestures.dart'
    show GestureBinding, HitTestEntry, kDoubleTapSlop, kTouchSlop;
import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import 'phone_player_controls.dart';
import 'phone_player_gesture_machine.dart';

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
    required this.buffering,
    this.progressBarRect,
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

  final bool buffering;

  /// Sample the animated bar only at pointer-down.
  final Rect? Function()? progressBarRect;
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
      PhonePlayerGestureLayerState();
}

Point<double> _point(Offset offset) => Point(offset.dx, offset.dy);

/// Same footprint as the former IgnorePointer. Only a nearby second press
/// passes through the floating controls to the gesture layer underneath.
class PhonePlayerControlHitTest extends SingleChildRenderObjectWidget {
  const PhonePlayerControlHitTest({
    super.key,
    required this.layer,
    required super.child,
  });

  final GlobalKey<PhonePlayerGestureLayerState> layer;

  @override
  RenderControlHitTest createRenderObject(BuildContext context) =>
      RenderControlHitTest(layer);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderControlHitTest renderObject,
  ) {
    renderObject.gestureKey = layer;
  }
}

class RenderControlHitTest extends RenderProxyBox {
  RenderControlHitTest(this.gestureKey);

  GlobalKey<PhonePlayerGestureLayerState> gestureKey;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final state = gestureKey.currentState;
    if (state != null &&
        state._machine.route(_point(position), state._ms) ==
            PlayerGestureAction.capture) {
      return false;
    }
    return super.hitTest(result, position: position);
  }

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent) {
      gestureKey.currentState?._down(event, control: true);
    }
  }
}

class PhonePlayerGestureLayerState extends State<PhonePlayerGestureLayer> {
  // Flutter supplies a monotonic stopwatch in the app and injects the same
  // simulated clock as Timer and pump() in widget tests.
  final _elapsed = GestureBinding.instance.samplingClock.stopwatch()..start();
  int get _ms => _elapsed.elapsedMilliseconds;
  late final _machine = PlayerGestureMachine(
    doubleTapSlop: kDoubleTapSlop,
    touchSlop: kTouchSlop,
    locked: widget.locked,
    seekable: widget.duration.inMilliseconds > 0,
  );
  Timer? _windowTimer;
  int _accumulatedSeek = 0;
  Timer? _seekHudTimer;
  Timer? _barHudTimer;
  Duration _scrubStartPos = Duration.zero;
  Duration _scrubCurrentPos = Duration.zero;
  double _scrubAccumDx = 0;
  double _verticalLevel = 0.5;

  @override
  void didUpdateWidget(PhonePlayerGestureLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locked != widget.locked) {
      _machine.lockChanged(widget.locked);
    }
    if (oldWidget.buffering != widget.buffering) {
      _machine.bufferingChanged(widget.buffering);
    }
    if ((oldWidget.duration.inMilliseconds > 0) !=
        (widget.duration.inMilliseconds > 0)) {
      _machine.seekableChanged(widget.duration.inMilliseconds > 0);
    }
    // The page already owns cancellation on session changes, and a physical
    // bar drag takes priority over an in-flight screen gesture.
    if (oldWidget.scrubbing != widget.scrubbing &&
        widget.scrubbing != _machine.scrubbing) {
      _machine.interrupt();
    }
    _syncWindow();
  }

  void pipChanged(bool inPip) {
    _machine.pipChanged(inPip);
    _syncWindow();
  }

  @override
  void dispose() {
    _machine.dispose();
    _syncWindow();
    _seekHudTimer?.cancel();
    _barHudTimer?.cancel();
    super.dispose();
  }

  void _syncWindow() {
    if (_machine.phase != PlayerGesturePhase.waiting) {
      _windowTimer?.cancel();
      _windowTimer = null;
    } else {
      _windowTimer ??= Timer(PlayerGestureMachine.window, () {
        _windowTimer = null;
        _machine.timeout();
      });
    }
  }

  void _down(PointerDownEvent event, {bool control = false}) {
    if (widget.scrubbing) return;
    final rect = control
        ? null
        : widget.progressBarRect?.call()?.shift(
            event.localPosition - event.position,
          );
    _machine.down(
      event.pointer,
      _point(event.localPosition),
      _ms,
      control: control,
      bar: rect == null
          ? null
          : Rectangle(rect.left, rect.top, rect.width, rect.height),
    );
    _syncWindow();
  }

  void _apply(PlayerGestureAction action, PointerEvent event, Size size) {
    _syncWindow();
    switch (action) {
      case PlayerGestureAction.none:
      case PlayerGestureAction.capture:
      case PlayerGestureAction.pass:
        return;
      case PlayerGestureAction.toggle:
        widget.onTap();
      case PlayerGestureAction.revert:
        widget.onRevertTap?.call();
      case PlayerGestureAction.revertBack:
      case PlayerGestureAction.revertForward:
        widget.onRevertTap?.call();
        _handleDoubleTap(action == PlayerGestureAction.revertBack ? -10 : 10);
      case PlayerGestureAction.startBar:
      case PlayerGestureAction.updateBar:
        final bar = _machine.activeBar!;
        final fraction = ((event.localPosition.dx - bar.left) / bar.width)
            .clamp(0.0, 1.0);
        _scrubCurrentPos = Duration(
          milliseconds: (widget.duration.inMilliseconds * fraction).round(),
        );
        if (action == PlayerGestureAction.startBar) {
          widget.onScrubStart(_scrubCurrentPos);
        } else {
          widget.onScrubUpdate(_scrubCurrentPos);
        }
      case PlayerGestureAction.startHorizontal:
      case PlayerGestureAction.updateHorizontal:
        final starting = action == PlayerGestureAction.startHorizontal;
        if (starting) {
          _scrubStartPos = widget.currentPosition;
          _scrubAccumDx = _machine.initialDragDelta;
        } else {
          _scrubAccumDx += event.localDelta.dx;
        }
        final duration = widget.duration.inMilliseconds;
        final span = duration.clamp(0, 180000);
        final delta = (_scrubAccumDx / size.width * span).round();
        _scrubCurrentPos = Duration(
          milliseconds: (_scrubStartPos.inMilliseconds + delta).clamp(
            0,
            duration,
          ),
        );
        if (starting) {
          widget.onScrubStart(_scrubCurrentPos);
        } else {
          widget.onScrubUpdate(_scrubCurrentPos);
        }
      case PlayerGestureAction.commit:
        widget.onScrubEnd(_scrubCurrentPos);
      case PlayerGestureAction.cancelScrub:
        widget.onScrubCancel?.call();
      case PlayerGestureAction.startBrightness:
      case PlayerGestureAction.startVolume:
      case PlayerGestureAction.brightness:
      case PlayerGestureAction.volume:
        final starting = action == PlayerGestureAction.startBrightness ||
            action == PlayerGestureAction.startVolume;
        final brightness = action == PlayerGestureAction.startBrightness ||
            action == PlayerGestureAction.brightness;
        if (starting) {
          _barHudTimer?.cancel();
          _verticalLevel =
              brightness ? widget.currentBrightness : widget.currentVolume;
        }
        final dy = starting ? _machine.initialDragDelta : event.localDelta.dy;
        _verticalLevel =
            (_verticalLevel - dy / (size.height * 0.65)).clamp(0.0, 1.0);
        if (brightness) {
          widget.onBrightnessChanged(_verticalLevel);
          _emitHud(brightnessLevel: _verticalLevel);
        } else {
          widget.onVolumeChanged(_verticalLevel);
          _emitHud(volumeLevel: _verticalLevel);
        }
      case PlayerGestureAction.endLevel:
        _barHudTimer?.cancel();
        _barHudTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted) _emitHud();
        });
    }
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

  void _handleDoubleTap(int step) {
    final sameDirection = _accumulatedSeek.sign == step.sign;
    _accumulatedSeek = sameDirection ? _accumulatedSeek + step : step;

    widget.onSeekBy(Duration(seconds: step));
    _emitHud(seekDeltaSeconds: _accumulatedSeek);

    _seekHudTimer?.cancel();
    _seekHudTimer = Timer(const Duration(milliseconds: 900), () {
      _accumulatedSeek = 0;
      if (mounted) _emitHud();
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: (event) => _apply(
            _machine.move(
              event.pointer,
              _point(event.localPosition),
              width: size.width,
            ),
            event,
            size,
          ),
          onPointerUp: (event) => _apply(
            _machine.up(
              event.pointer,
              _point(event.localPosition),
              _ms,
              width: size.width,
            ),
            event,
            size,
          ),
          onPointerCancel: (event) =>
              _apply(_machine.cancel(event.pointer), event, size),
          child: Semantics(
            key: const Key('phone_player_gesture_layer'),
            onTap: widget.onTap,
            child: const SizedBox.expand(),
          ),
        );
      },
    );
  }
}
