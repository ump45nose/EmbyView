import 'dart:async';
import 'dart:math' as math show max;
import 'dart:math' show Point, Rectangle;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show GestureBinding, HitTestEntry, kDoubleTapSlop, kTouchSlop;
import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import 'phone_player_controls.dart';
import 'phone_player_gesture_machine.dart';
import 'phone_player_glyphs.dart';
import 'phone_player_metrics.dart';

/// Speaker icon with a single sound wave for low volume (`0 < level < 0.5`).
const EvIconData kPhoneVolLowIcon = EvIconData(
  'vol_low',
  'B 3.8,9.4 7.4,9.4 12,5.4 12,18.6 7.4,14.6 3.8,14.6 | a 12.5,12,4,-45,45',
);

/// Maps a normalized `[0.0, 1.0]` volume level to mute / low / high icons.
EvIconData phoneVolumeIconForLevel(double level) {
  if (level <= 0.001) return EvIcons.mute;
  if (level < 0.5) return kPhoneVolLowIcon;
  return EvIcons.vol;
}

/// Discrete system media volume state (e.g. Android `STREAM_MUSIC` 0..15).
@immutable
class PhoneVolumeState {
  const PhoneVolumeState({
    required this.current,
    required this.max,
    this.min = 0,
  });

  final int current;
  final int max;
  final int min;

  int get steps => (max - min) > 0 ? (max - min) : 1;

  double get fraction => ((current - min) / steps).clamp(0.0, 1.0);

  /// Snaps a normalized `[0.0, 1.0]` drag value to the nearest hardware step.
  int snapIndex(double normalized) {
    final clamped = normalized.clamp(0.0, 1.0);
    return (min + (clamped * steps).round()).clamp(min, max);
  }

  double snapFraction(double normalized) =>
      ((snapIndex(normalized) - min) / steps).clamp(0.0, 1.0);

  PhoneVolumeState withIndex(int index) => PhoneVolumeState(
        current: index.clamp(min, max),
        max: max,
        min: min,
      );

  @override
  bool operator ==(Object other) =>
      other is PhoneVolumeState &&
      other.current == current &&
      other.max == max &&
      other.min == min;

  @override
  int get hashCode => Object.hash(current, max, min);
}

/// HUD state for gesture feedback (double-tap ripple + volume/brightness bar).
@immutable
class PhonePlayerGestureHudState {
  const PhonePlayerGestureHudState({
    this.seekDeltaSeconds,
    this.seekSerial = 0,
    this.seekOrigin = Offset.zero,
    this.volumeLevel,
    this.brightnessLevel,
  });

  /// Non-null while double taps to the left (`< 0`) or right (`> 0`) add up.
  final int? seekDeltaSeconds;

  /// Goes up with every double tap, so equal states still start a new ripple.
  final int seekSerial;

  /// Where the finger landed.
  final Offset seekOrigin;

  /// Non-null (0.0..1.0) when showing the right vertical volume bar.
  final double? volumeLevel;

  /// Non-null (0.0..1.0) when showing the left vertical brightness bar.
  final double? brightnessLevel;

  bool get isEmpty =>
      seekDeltaSeconds == null && volumeLevel == null && brightnessLevel == null;
}

/// Renders the visual gesture HUD overlays (`U3-gesture`):
/// - A double-tap ripple spreading from the finger, see [_SeekWave].
/// - Right vertical volume capsule or left vertical brightness capsule
///   (6dp × 160dp, full pill, icon 12dp above, 120ms fade-in, 250ms fade-out).
class PhonePlayerGestureHud extends StatefulWidget {
  const PhonePlayerGestureHud({
    super.key,
    required this.state,
    this.showSeekLabel = true,
  });

  final PhonePlayerGestureHudState state;

  /// Off while the controls are up: their own ±10 s button tells the total.
  final bool showSeekLabel;

  @override
  State<PhonePlayerGestureHud> createState() => _PhonePlayerGestureHudState();
}

class _PhonePlayerGestureHudState extends State<PhonePlayerGestureHud>
    with SingleTickerProviderStateMixin {
  // Outlives the seek itself so the wave can fade out.
  PhonePlayerGestureHudState? _wave;

  late final AnimationController _levelFadeCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    reverseDuration: const Duration(milliseconds: 250),
  );

  bool _lastIsBrightness = false;
  double _lastLevel = 0.0;
  bool _hasRenderedLevel = false;

  bool get _hasActiveLevel =>
      widget.state.volumeLevel != null || widget.state.brightnessLevel != null;

  @override
  void initState() {
    super.initState();
    _syncLevelState(animate: false);
    if (widget.state.seekDeltaSeconds != null) _wave = widget.state;
  }

  @override
  void didUpdateWidget(PhonePlayerGestureHud oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLevelState(animate: true);
    if (widget.state.seekDeltaSeconds != null) _wave = widget.state;
  }

  void _syncLevelState({required bool animate}) {
    final vol = widget.state.volumeLevel;
    final bri = widget.state.brightnessLevel;
    final disabled = animate && mounted && PhoneMotion.isDisabled(context);

    if (bri != null) {
      _lastIsBrightness = true;
      _lastLevel = bri;
      _hasRenderedLevel = true;
      if (!animate || disabled) {
        _levelFadeCtrl.value = 1.0;
      } else if (_levelFadeCtrl.status != AnimationStatus.forward &&
          _levelFadeCtrl.value < 1.0) {
        _levelFadeCtrl.forward();
      }
    } else if (vol != null) {
      _lastIsBrightness = false;
      _lastLevel = vol;
      _hasRenderedLevel = true;
      if (!animate || disabled) {
        _levelFadeCtrl.value = 1.0;
      } else if (_levelFadeCtrl.status != AnimationStatus.forward &&
          _levelFadeCtrl.value < 1.0) {
        _levelFadeCtrl.forward();
      }
    } else if (_hasRenderedLevel) {
      if (!animate || disabled) {
        _levelFadeCtrl.value = 0.0;
      } else if (_levelFadeCtrl.status != AnimationStatus.reverse &&
          _levelFadeCtrl.value > 0.0) {
        _levelFadeCtrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _levelFadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wave = _wave;
    final showLevel = _hasRenderedLevel &&
        (_hasActiveLevel || !_levelFadeCtrl.isDismissed);
    if (wave == null && !showLevel) return const SizedBox.shrink();

    return IgnorePointer(
      child: Stack(
        key: const Key('phone_player_gesture_hud'),
        fit: StackFit.expand,
        children: [
          if (wave != null)
            _SeekWave(
              key: ValueKey(wave.seekDeltaSeconds! < 0),
              seconds: wave.seekDeltaSeconds!,
              serial: wave.seekSerial,
              origin: wave.seekOrigin,
              active: widget.state.seekDeltaSeconds != null,
              showLabel: widget.showSeekLabel,
              onGone: () => setState(() => _wave = null),
            ),
          if (showLevel)
            Positioned(
              left: _lastIsBrightness ? 32 : null,
              right: _lastIsBrightness ? null : 32,
              top: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: _levelFadeCtrl,
                builder: (_, child) {
                  if (!_hasActiveLevel && _levelFadeCtrl.isDismissed) {
                    return const SizedBox.shrink();
                  }
                  return Opacity(
                    opacity: _levelFadeCtrl.value.clamp(0.0, 1.0),
                    child: child,
                  );
                },
                child: Center(
                  child: _VerticalLevelBar(
                    key: _lastIsBrightness
                        ? const Key('phone_player_brightness_bar')
                        : const Key('phone_player_volume_bar'),
                    level: _lastLevel,
                    icon: _lastIsBrightness
                        ? EvIcons.sun
                        : phoneVolumeIconForLevel(_lastLevel),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Double-tap feedback on one side of the screen: a faint field, a circle
/// spreading from the finger for each tap, three arrows lighting up in turn and
/// the seconds added so far.
class _SeekWave extends StatefulWidget {
  const _SeekWave({
    super.key,
    required this.seconds,
    required this.serial,
    required this.origin,
    required this.active,
    required this.showLabel,
    required this.onGone,
  });

  final int seconds;
  final int serial;
  final Offset origin;
  final bool active;
  final bool showLabel;
  final VoidCallback onGone;

  @override
  State<_SeekWave> createState() => _SeekWaveState();
}

class _SeekWaveState extends State<_SeekWave> with TickerProviderStateMixin {
  late final AnimationController _field = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 80),
    reverseDuration: const Duration(milliseconds: 320),
  )..addStatusListener((status) {
    if (status == AnimationStatus.dismissed && !widget.active) widget.onGone();
  });
  late final AnimationController _arrows = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  );
  final _ripples = <({Offset origin, AnimationController spread})>[];
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _tap();
  }

  @override
  void didUpdateWidget(_SeekWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && widget.serial != oldWidget.serial) _tap();
    if (!widget.active && oldWidget.active) {
      // With animations off this waits a frame: the parent is still building.
      PhoneMotion.isDisabled(context)
          ? WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !widget.active) _field.value = 0;
            })
          : _field.reverse();
    }
  }

  void _tap() {
    if (PhoneMotion.isDisabled(context)) {
      _field.value = 1;
      return;
    }
    _field.forward();
    _arrows.forward(from: 0);
    final spread = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    final ripple = (origin: widget.origin, spread: spread);
    _ripples.add(ripple);
    spread.forward().then((_) {
      if (!mounted) return;
      setState(() => _ripples.remove(ripple));
      spread.dispose();
    });
  }

  @override
  void dispose() {
    for (final ripple in _ripples) {
      ripple.spread.dispose();
    }
    _field.dispose();
    _arrows.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.seconds < 0;
    return FadeTransition(
      opacity: _field,
      child: CustomPaint(
        painter: _WavePainter(left: left, ripples: List.of(_ripples)),
        child: !widget.showLabel
            ? null
            : Align(
                alignment: left ? Alignment.centerLeft : Alignment.centerRight,
                child: FractionallySizedBox(
                  widthFactor: _WavePainter.widthFactor,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.flip(
                        flipX: left,
                        child: CustomPaint(
                          size: const Size(64, 22),
                          painter: _SeekArrowsPainter(_arrows),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${widget.seconds.abs()} 秒',
                        key: const Key('phone_player_double_tap_label'),
                        style: EvTheme.of(context)
                            .bodyStyle(
                              19,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFF5F5F7),
                            )
                            .copyWith(
                              fontFeatures: PhoneMetrics.tabularNums,
                              shadows: kPhonePlayerTextShadow,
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

class _WavePainter extends CustomPainter {
  _WavePainter({required this.left, required this.ripples})
    : super(repaint: Listenable.merge([for (final r in ripples) r.spread]));

  static const double widthFactor = 0.4;

  final bool left;
  final List<({Offset origin, AnimationController spread})> ripples;

  @override
  void paint(Canvas canvas, Size size) {
    // Half an ellipse standing on the screen edge.
    final field = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset(left ? 0 : size.width, size.height / 2),
          width: size.width * widthFactor * 2,
          height: size.height * 1.8,
        ),
      );
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..clipPath(field)
      ..drawPaint(Paint()..color = const Color.fromRGBO(255, 255, 255, 0.07));
    for (final ripple in ripples) {
      final t = const Cubic(0.2, 0.6, 0.3, 1).transform(ripple.spread.value);
      canvas.drawCircle(
        ripple.origin,
        10 + size.height * t,
        Paint()..color = Color.fromRGBO(255, 255, 255, 0.16 * (1 - t)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.left != left || !listEquals(old.ripples, ripples);
}

class _SeekArrowsPainter extends CustomPainter {
  const _SeekArrowsPainter(this.run) : super(repaint: run);

  final Animation<double> run;

  // Each arrow lights for 420 ms, 110 ms after the one before.
  static const double _light = 420 / 640;
  static const double _step = 110 / 640;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final t = ((run.value - i * _step) / _light).clamp(0.0, 1.0);
      final glow = t < 0.4 ? t / 0.4 : (1 - t) / 0.6;
      canvas.drawPath(
        phonePlayerWaveArrow.shift(Offset(i * 22.0, 0)),
        Paint()..color = Color.fromRGBO(255, 255, 255, 0.28 + 0.72 * glow),
      );
    }
  }

  @override
  bool shouldRepaint(_SeekArrowsPainter old) => old.run != run;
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PhonePlayerShadowedIcon(
          icon: icon,
          size: 22,
          color: const Color(0xFFFFFFFF),
        ),
        const SizedBox(height: 12),
        Container(
          width: 6,
          height: 160,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            boxShadow: const [
              BoxShadow(
                offset: Offset(0, 1),
                blurRadius: 6,
                color: Color.fromRGBO(0, 0, 0, 0.45),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(
                  color: Color.fromRGBO(255, 255, 255, 0.25),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: clamped,
                    widthFactor: 1.0,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.all(Radius.circular(3)),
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
    this.panelOpen = false,
    required this.currentPosition,
    required this.duration,
    required this.currentVolume,
    this.volumeState,
    this.readVolumeState,
    required this.currentBrightness,
    this.readBrightness,
    required this.onTap,
    this.onRevertTap,
    this.onPointerDown,
    required this.buffering,
    this.progressBarRect,
    required this.onSeekBy,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    this.onScrubCancel,
    required this.onVolumeChanged,
    this.onVolumeStepChanged,
    required this.onBrightnessChanged,
    required this.onHudChanged,
  });

  final bool locked;
  final bool scrubbing;
  final bool panelOpen;
  final Duration currentPosition;
  final Duration duration;
  final double currentVolume;
  final PhoneVolumeState? volumeState;

  /// Optional live getter so a vertical drag that starts shortly after
  /// [onPointerDown] immediately uses freshly fetched hardware volume without
  /// waiting for a widget rebuild.
  final PhoneVolumeState? Function()? readVolumeState;
  final double currentBrightness;

  /// Optional live getter for freshly fetched window/system brightness.
  final double Function()? readBrightness;
  final VoidCallback onTap;

  /// Called when a second tap lands within the double-tap window, reverting
  /// the optimistic single-tap toggle emitted on tap 1.
  final VoidCallback? onRevertTap;

  /// Called on pointer down so the page can refresh real hardware volume and
  /// brightness before the 24dp vertical gesture threshold is reached.
  final VoidCallback? onPointerDown;

  final bool buffering;

  /// Sample the animated bar only at pointer-down.
  final Rect? Function()? progressBarRect;
  final ValueChanged<Duration> onSeekBy;
  final ValueChanged<Duration> onScrubStart;
  final ValueChanged<Duration> onScrubUpdate;
  final ValueChanged<Duration> onScrubEnd;
  final VoidCallback? onScrubCancel;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<PhoneVolumeState>? onVolumeStepChanged;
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
    panelOpen: widget.panelOpen,
  );
  Timer? _windowTimer;
  int _accumulatedSeek = 0;
  int _seekSerial = 0;
  Timer? _seekHudTimer;
  Timer? _barHudTimer;
  Duration _scrubStartPos = Duration.zero;
  Duration _scrubCurrentPos = Duration.zero;
  double _scrubAccumDx = 0;
  double _verticalLevel = 0.5;
  int? _lastAppliedVolumeIndex;

  @override
  void didUpdateWidget(PhonePlayerGestureLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locked != widget.locked) {
      _machine.lockChanged(widget.locked);
    }
    if (oldWidget.panelOpen != widget.panelOpen) {
      _machine.panelOpenChanged(widget.panelOpen);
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
    if (!control) {
      widget.onPointerDown?.call();
    }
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
        _handleDoubleTap(
          action == PlayerGestureAction.revertBack ? -10 : 10,
          event.localPosition,
        );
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
        final latestVolumeState =
            widget.readVolumeState?.call() ?? widget.volumeState;
        final latestBrightness =
            widget.readBrightness?.call() ?? widget.currentBrightness;
        if (starting) {
          _barHudTimer?.cancel();
          _lastAppliedVolumeIndex = null;
          _verticalLevel = brightness
              ? latestBrightness
              : (latestVolumeState?.fraction ?? widget.currentVolume);
        }
        final dy = starting ? _machine.initialDragDelta : event.localDelta.dy;
        _verticalLevel =
            (_verticalLevel - dy / (size.height * 0.65)).clamp(0.0, 1.0);
        if (brightness) {
          widget.onBrightnessChanged(_verticalLevel);
          _emitHud(brightnessLevel: _verticalLevel);
        } else {
          final base = latestVolumeState ??
              PhoneVolumeState(
                current: (widget.currentVolume * 15).round(),
                max: 15,
              );
          final snappedIndex = base.snapIndex(_verticalLevel);
          final snappedState = base.withIndex(snappedIndex);
          if (starting || snappedIndex != _lastAppliedVolumeIndex) {
            _lastAppliedVolumeIndex = snappedIndex;
            widget.onVolumeStepChanged?.call(snappedState);
            widget.onVolumeChanged(snappedState.fraction);
          }
          _emitHud(volumeLevel: snappedState.fraction);
        }
      case PlayerGestureAction.endLevel:
        _lastAppliedVolumeIndex = null;
        _barHudTimer?.cancel();
        _barHudTimer = Timer(const Duration(milliseconds: 600), () {
          if (mounted) _emitHud();
        });
    }
  }

  void _emitHud({
    int? seekDeltaSeconds,
    Offset seekOrigin = Offset.zero,
    double? volumeLevel,
    double? brightnessLevel,
  }) {
    widget.onHudChanged(
      PhonePlayerGestureHudState(
        seekDeltaSeconds: seekDeltaSeconds,
        seekSerial: _seekSerial,
        seekOrigin: seekOrigin,
        volumeLevel: volumeLevel,
        brightnessLevel: brightnessLevel,
      ),
    );
  }

  void _handleDoubleTap(int step, Offset origin) {
    final sameDirection = _accumulatedSeek.sign == step.sign;
    _accumulatedSeek = sameDirection ? _accumulatedSeek + step : step;

    widget.onSeekBy(Duration(seconds: step));
    _seekSerial++;
    _emitHud(seekDeltaSeconds: _accumulatedSeek, seekOrigin: origin);

    _seekHudTimer?.cancel();
    _seekHudTimer = Timer(const Duration(milliseconds: 720), () {
      _accumulatedSeek = 0;
      if (mounted) _emitHud();
    });
  }

  @override
  Widget build(BuildContext context) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final padding = MediaQuery.paddingOf(context);
    final gestureInsets = MediaQuery.systemGestureInsetsOf(context);
    final safeArea = PlayerVerticalSafeArea(
      top: math.max(
        math.max(viewPadding.top, padding.top) + 48.0,
        gestureInsets.top,
      ),
      bottom: math.max(
        math.max(viewPadding.bottom, padding.bottom) + 96.0,
        gestureInsets.bottom,
      ),
      left: gestureInsets.left + 16.0,
      right: gestureInsets.right + 16.0,
    );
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
              height: size.height,
              safeArea: safeArea,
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
