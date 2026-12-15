import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';

/// Motion utilities shared across phone screens.
/// Always uses [EvCurves] and [EvDurations] tokens and respects system
/// "Remove animations" / accessible navigation settings.
abstract final class PhoneMotion {
  /// Returns `true` when the OS "Remove animations" / reduced-motion setting
  /// is enabled (`MediaQuery.disableAnimations`).
  ///
  /// Note: intentionally does NOT gate on `accessibleNavigation`, because
  /// Android marks `accessibleNavigation = true` whenever any accessibility
  /// service (autofill, UI automation, password manager) is active, which
  /// would otherwise disable all app animations.
  static bool isDisabled(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Resolves [duration] to [Duration.zero] when animations are disabled.
  static Duration resolve(BuildContext context, Duration duration) =>
      isDisabled(context) ? Duration.zero : duration;

  /// Paper theme uses standard ease-out without spring overshoot; cinema theme
  /// uses [EvCurves.spring] (`paper-cinema/references/build.md`).
  static Curve emphasizedCurve(BuildContext context) =>
      EvTheme.of(context).isPaper ? EvCurves.out : EvCurves.spring;
}

/// Navigation transition direction for [PhonePageTransition].
enum PhoneRouteDirection {
  /// Pushing a secondary route (detail, collection, person, search, settings...).
  push,

  /// Popping back to a previous route (back button or Android system back).
  pop,

  /// Switching top-level tabs or top-bar segments.
  switchTab,
}

/// Unified page transition host for [EvPhoneHost] mirroring `.view` in
/// `proto.css` (lines 172–175):
/// - Push: incoming opacity 0→1 (`slow`, `soft`), translateY 12→0 & scale
///   0.992→1 (`stage`, `out`); outgoing opacity 1→0 & scale 1→1.01 (`normal`).
/// - Pop: reverse of push (outgoing secondary drops down & fades on top while
///   underlying page settles from scale 1.01→1).
/// - SwitchTab: crisp crossfade + subtle rise (`normal`, `soft`).
/// - When system animations are disabled, swaps immediately without ticking.
class PhonePageTransition extends StatefulWidget {
  const PhonePageTransition({
    super.key,
    required this.routeKey,
    required this.direction,
    required this.child,
  });

  final Key routeKey;
  final PhoneRouteDirection direction;
  final Widget child;

  @override
  State<PhonePageTransition> createState() => _PhonePageTransitionState();
}

class _PhonePageTransitionState extends State<PhonePageTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Widget? _outgoing;
  Key? _outgoingKey;
  PhoneRouteDirection _activeDirection = PhoneRouteDirection.push;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: EvDurations.stage,
      value: 1.0,
    )..addStatusListener(_onStatusChanged);
  }

  void _onStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed && _outgoing != null) {
      if (mounted) {
        setState(() {
          _outgoing = null;
          _outgoingKey = null;
        });
      }
    }
  }

  @override
  void didUpdateWidget(PhonePageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.routeKey != oldWidget.routeKey) {
      if (PhoneMotion.isDisabled(context)) {
        _outgoing = null;
        _outgoingKey = null;
        _controller.value = 1.0;
        return;
      }
      _outgoing = oldWidget.child;
      _outgoingKey = oldWidget.routeKey;
      _activeDirection = widget.direction;
      _controller.duration = switch (_activeDirection) {
        PhoneRouteDirection.push => EvDurations.stage,
        PhoneRouteDirection.pop => EvDurations.medium,
        PhoneRouteDirection.switchTab => EvDurations.normal,
      };
      _controller.forward(from: 0.0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PhoneMotion.isDisabled(context) && _controller.isAnimating) {
      _controller.value = 1.0;
      _outgoing = null;
      _outgoingKey = null;
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  Widget _buildIncoming(Widget child, double t) {
    if (_outgoing == null || t >= 1.0) return child;
    switch (_activeDirection) {
      case PhoneRouteDirection.push:
        // Opacity reaches 1 over ~550-600ms (ratio ~0.82 of 700ms stage).
        final opT = EvCurves.soft.transform((t / 0.82).clamp(0.0, 1.0));
        final moveT = EvCurves.out.transform(t);
        final dy = 12.0 * (1.0 - moveT);
        final scale = 0.992 + 0.008 * moveT;
        return Opacity(
          opacity: opT.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      case PhoneRouteDirection.pop:
        final opT = EvCurves.soft.transform((t / 0.85).clamp(0.0, 1.0));
        final settleT = EvCurves.out.transform(t);
        final scale = 1.01 - 0.01 * settleT;
        return Opacity(
          opacity: opT.clamp(0.0, 1.0),
          child: Transform.scale(scale: scale, child: child),
        );
      case PhoneRouteDirection.switchTab:
        final opT = EvCurves.soft.transform(t);
        final dy = 6.0 * (1.0 - EvCurves.out.transform(t));
        return Opacity(
          opacity: opT.clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, dy), child: child),
        );
    }
  }

  Widget _buildOutgoing(Widget child, double t) {
    switch (_activeDirection) {
      case PhoneRouteDirection.push:
        // Outgoing finishes in 350ms (~0.5 of 700ms stage).
        final outT = EvCurves.soft.transform((t / 0.5).clamp(0.0, 1.0));
        final scale = 1.0 + 0.01 * outT;
        return Opacity(
          opacity: (1.0 - outT).clamp(0.0, 1.0),
          child: Transform.scale(scale: scale, child: child),
        );
      case PhoneRouteDirection.pop:
        final outT = EvCurves.soft.transform((t / 0.78).clamp(0.0, 1.0));
        final dy = 12.0 * outT;
        final scale = 1.0 - 0.008 * outT;
        return Opacity(
          opacity: (1.0 - outT).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      case PhoneRouteDirection.switchTab:
        final outT = EvCurves.soft.transform((t / 0.7).clamp(0.0, 1.0));
        return Opacity(
          opacity: (1.0 - outT).clamp(0.0, 1.0),
          child: child,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final incoming = KeyedSubtree(
      key: widget.routeKey,
      child: widget.child,
    );
    if (_outgoing == null) {
      return incoming;
    }

    final outgoingLayer = KeyedSubtree(
      key: _outgoingKey,
      child: TickerMode(
        enabled: false,
        child: IgnorePointer(child: _outgoing!),
      ),
    );

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final incomingAnim = _buildIncoming(incoming, t);
        final outgoingAnim = _buildOutgoing(outgoingLayer, t);
        // On pop, keep the exiting secondary route visually above the revealed
        // parent screen; on push/tab switch, incoming sits above outgoing.
        return Stack(
          fit: StackFit.expand,
          children: _activeDirection == PhoneRouteDirection.pop
              ? [incomingAnim, outgoingAnim]
              : [outgoingAnim, incomingAnim],
        );
      },
    );
  }
}

/// First-screen staggered rise entrance (`.st` / `@keyframes rise` in
/// `proto.css` lines 178–179): opacity 0→1, translateY 20px→0 over
/// [EvDurations.stage] with [EvCurves.out], delayed by
/// `staggerBase (120ms) + index * staggerStep (70ms)`.
///
/// Runs once on mount and stops its ticker immediately on completion, when
/// animations are disabled, or when [TickerMode] is disabled.
class PhoneStaggeredEntrance extends StatefulWidget {
  const PhoneStaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.enabled = true,
  });

  final int index;
  final Widget child;
  final bool enabled;

  @override
  State<PhoneStaggeredEntrance> createState() => _PhoneStaggeredEntranceState();
}

class _PhoneStaggeredEntranceState extends State<PhoneStaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final int _delayMs;
  late final int _totalMs;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _delayMs =
        EvDurations.staggerBase.inMilliseconds +
        widget.index * EvDurations.staggerStep.inMilliseconds;
    _totalMs = _delayMs + EvDurations.stage.inMilliseconds;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _totalMs),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = !widget.enabled || PhoneMotion.isDisabled(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (disabled || !tickerEnabled) {
      if (_controller.isAnimating) _controller.stop();
      _controller.value = 1.0;
      _started = true;
      return;
    }
    if (!_started) {
      _started = true;
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || PhoneMotion.isDisabled(context)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final elapsedMs = _controller.value * _totalMs;
        final raw = ((elapsedMs - _delayMs) / EvDurations.stage.inMilliseconds)
            .clamp(0.0, 1.0);
        if (raw >= 1.0) return child!;
        final eased = EvCurves.out.transform(raw);
        return Opacity(
          opacity: eased.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 20.0 * (1.0 - eased)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Subtle tactile press-scale feedback (`.btn:active { transform: scale(.96) }`)
/// using a passive [Listener] so it never interferes with gesture arenas,
/// scrollables, or tap callbacks.
class PhonePressScale extends StatefulWidget {
  const PhonePressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.96,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<PhonePressScale> createState() => _PhonePressScaleState();
}

class _PhonePressScaleState extends State<PhonePressScale> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (_pressed == next || !mounted) return;
    setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || PhoneMotion.isDisabled(context)) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: EvDurations.fast,
        curve: _pressed ? EvCurves.soft : PhoneMotion.emphasizedCurve(context),
        child: widget.child,
      ),
    );
  }
}

/// Morph entrance (`@keyframes morph`: scale 0.4→1 + slight rotation) triggered
/// whenever [trigger] changes after initial mount. Used for favorite / watched
/// / download state changes and player play/pause glyph morphing.
class PhoneMorphTransition extends StatefulWidget {
  const PhoneMorphTransition({
    super.key,
    required this.trigger,
    required this.child,
    this.fromScale = 0.4,
    this.fromAngleRadians = -math.pi / 4,
    this.duration = EvDurations.medium,
  });

  final Object? trigger;
  final Widget child;
  final double fromScale;
  final double fromAngleRadians;
  final Duration duration;

  @override
  State<PhoneMorphTransition> createState() => _PhoneMorphTransitionState();
}

class _PhoneMorphTransitionState extends State<PhoneMorphTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(PhoneMorphTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger) {
      if (PhoneMotion.isDisabled(context)) {
        _controller.value = 1.0;
      } else {
        _controller.duration = widget.duration;
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (PhoneMotion.isDisabled(context)) return widget.child;
    final curve = PhoneMotion.emphasizedCurve(context);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        if (_controller.value >= 1.0) return child!;
        final t = curve.transform(_controller.value);
        final scale = widget.fromScale + (1.0 - widget.fromScale) * t;
        final angle = widget.fromAngleRadians * (1.0 - t);
        final opacity = (_controller.value * 2.5).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
    );
  }
}
