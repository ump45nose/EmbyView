import 'dart:async';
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

/// Inherited readiness channel provided by [PhonePageTransition] to its
/// incoming route so async pages can signal when their first-screen content
/// (such as a hero poster or first wall page) is ready to be revealed.
class PhoneRouteReadyScope extends InheritedWidget {
  const PhoneRouteReadyScope({
    super.key,
    required this.routeKey,
    required this.onReady,
    required super.child,
  });

  final Key routeKey;
  final ValueChanged<Key> onReady;

  /// Signals that the current incoming route's first-screen content is ready.
  /// Safe to call even when not inside a [PhonePageTransition] (no-op).
  static void markReady(BuildContext context) {
    final scope = context
        .getInheritedWidgetOfExactType<PhoneRouteReadyScope>();
    if (scope != null) {
      scope.onReady(scope.routeKey);
    }
  }

  @override
  bool updateShouldNotify(PhoneRouteReadyScope oldWidget) =>
      routeKey != oldWidget.routeKey || onReady != oldWidget.onReady;
}

/// Unified page transition host for [EvPhoneHost] mirroring `.view` in
/// `proto.css` (lines 172–175):
/// - Push: outgoing stays fully opaque (`1.0`) underneath while gently scaling
///   1→1.01 (`normal`), and incoming enters on top with opacity 0→1 (`slow`,
///   `soft`), translateY 12→0 & scale 0.992→1 (`stage`, `out`).
/// - Pop: incoming stays fully opaque (`1.0`) underneath while settling from
///   scale 1.01→1, and outgoing secondary drops down & fades out on top.
/// - SwitchTab: outgoing stays fully opaque (`1.0`) underneath while incoming
///   rises & fades in on top (`normal`, `soft`).
/// - Keeping the underlying layer opaque at `1.0` guarantees combined coverage
///   is always `1.0` on every frame (no dark/canvas bleed-through).
/// - When [waitForReady] is `true`, keeps the outgoing screen fully visible
///   (incoming mounted at opacity `0`) until the incoming page calls
///   [PhoneRouteReadyScope.markReady] or [readyTimeout] (default 300ms) elapses.
/// - When system animations are disabled, swaps immediately without ticking.
class PhonePageTransition extends StatefulWidget {
  const PhonePageTransition({
    super.key,
    required this.routeKey,
    required this.direction,
    required this.child,
    this.waitForReady = false,
    this.readyTimeout = const Duration(milliseconds: 300),
    this.preservedLayers = const {},
  });

  final Key routeKey;
  final PhoneRouteDirection direction;
  final Widget child;
  final bool waitForReady;
  final Duration readyTimeout;

  /// Layers to keep mounted offstage (with [Offstage] + [TickerMode] disabled +
  /// [ExcludeFocus]) whenever their key is neither the active [routeKey] nor
  /// the animating outgoing route. Callers should attach a stable [GlobalKey]
  /// to the preserved view so Flutter reparents its state without remounting.
  final Map<Key, Widget> preservedLayers;

  /// Computes the `(bottomOpacity, topOpacity)` pair for a given [direction]
  /// and normalized animation progress [t] in `[0, 1]`.
  /// Exposed for deterministic verification that combined coverage never dips
  /// below `1.0`.
  static ({double bottomOpacity, double topOpacity}) layerOpacities(
    PhoneRouteDirection direction,
    double t,
  ) {
    final clampedT = t.clamp(0.0, 1.0);
    return switch (direction) {
      PhoneRouteDirection.push => (
        bottomOpacity: 1.0,
        topOpacity: EvCurves.soft
            .transform((clampedT / 0.82).clamp(0.0, 1.0))
            .clamp(0.0, 1.0),
      ),
      PhoneRouteDirection.pop => (
        bottomOpacity: 1.0,
        topOpacity: (1.0 -
                EvCurves.soft.transform((clampedT / 0.78).clamp(0.0, 1.0)))
            .clamp(0.0, 1.0),
      ),
      PhoneRouteDirection.switchTab => (
        bottomOpacity: 1.0,
        topOpacity: EvCurves.soft.transform(clampedT).clamp(0.0, 1.0),
      ),
    };
  }

  @override
  State<PhonePageTransition> createState() => _PhonePageTransitionState();
}

class _PhonePageTransitionState extends State<PhonePageTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  GlobalKey _incomingGlobalKey = GlobalKey();
  Widget? _outgoing;
  Key? _outgoingKey;
  PhoneRouteDirection _activeDirection = PhoneRouteDirection.push;
  bool _holdingForReady = false;
  Timer? _readyTimer;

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

  void _startPendingTransition() {
    _readyTimer?.cancel();
    _readyTimer = null;
    if (!_holdingForReady || !mounted) return;
    _holdingForReady = false;
    _controller.forward(from: 0.0);
  }

  void _onIncomingReady(Key readyRouteKey) {
    if (!_holdingForReady || readyRouteKey != widget.routeKey) return;
    _startPendingTransition();
  }

  @override
  void didUpdateWidget(PhonePageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.routeKey != oldWidget.routeKey) {
      _readyTimer?.cancel();
      _readyTimer = null;
      _holdingForReady = false;
      if (PhoneMotion.isDisabled(context)) {
        _outgoing = null;
        _outgoingKey = null;
        _incomingGlobalKey = GlobalKey();
        _controller.value = 1.0;
        return;
      }
      _outgoing = KeyedSubtree(
        key: _incomingGlobalKey,
        child: oldWidget.child,
      );
      _outgoingKey = oldWidget.routeKey;
      _incomingGlobalKey = GlobalKey();
      _activeDirection = widget.direction;
      _controller.duration = switch (_activeDirection) {
        PhoneRouteDirection.push => EvDurations.stage,
        PhoneRouteDirection.pop => EvDurations.medium,
        PhoneRouteDirection.switchTab => EvDurations.normal,
      };
      if (widget.waitForReady &&
          _activeDirection != PhoneRouteDirection.pop) {
        _holdingForReady = true;
        _controller.value = 0.0;
        _readyTimer = Timer(widget.readyTimeout, _startPendingTransition);
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PhoneMotion.isDisabled(context) &&
        (_controller.isAnimating || _holdingForReady)) {
      _readyTimer?.cancel();
      _readyTimer = null;
      _holdingForReady = false;
      _controller.value = 1.0;
      _outgoing = null;
      _outgoingKey = null;
    }
  }

  @override
  void dispose() {
    _readyTimer?.cancel();
    _controller.removeStatusListener(_onStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  Widget _buildIncoming(Widget child, double t) {
    if (_outgoing == null || t >= 1.0) return child;
    final opacities = PhonePageTransition.layerOpacities(_activeDirection, t);
    switch (_activeDirection) {
      case PhoneRouteDirection.push:
        // Incoming sits on top: opacity 0→1 (~574ms), translateY 12→0, scale 0.992→1.
        final moveT = EvCurves.out.transform(t);
        final dy = 12.0 * (1.0 - moveT);
        final scale = 0.992 + 0.008 * moveT;
        return Opacity(
          key: const Key('ev_phone_transition_top_opacity'),
          opacity: opacities.topOpacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      case PhoneRouteDirection.pop:
        // Incoming sits underneath: stays 100% opaque while settling 1.01→1.0.
        final settleT = EvCurves.out.transform(t);
        final scale = 1.01 - 0.01 * settleT;
        return Transform.scale(scale: scale, child: child);
      case PhoneRouteDirection.switchTab:
        // Incoming sits on top: opacity 0→1 with subtle 6px rise.
        final dy = 6.0 * (1.0 - EvCurves.out.transform(t));
        return Opacity(
          key: const Key('ev_phone_transition_top_opacity'),
          opacity: opacities.topOpacity,
          child: Transform.translate(offset: Offset(0, dy), child: child),
        );
    }
  }

  Widget _buildOutgoing(Widget child, double t) {
    final opacities = PhonePageTransition.layerOpacities(_activeDirection, t);
    switch (_activeDirection) {
      case PhoneRouteDirection.push:
        // Outgoing sits underneath: stays 100% opaque while gently scaling 1→1.01.
        final outT = EvCurves.soft.transform((t / 0.5).clamp(0.0, 1.0));
        final scale = 1.0 + 0.01 * outT;
        return Transform.scale(scale: scale, child: child);
      case PhoneRouteDirection.pop:
        // Outgoing sits on top: fades 1→0 while dropping 0→12 and scaling 1→0.992.
        final outT = EvCurves.soft.transform((t / 0.78).clamp(0.0, 1.0));
        final dy = 12.0 * outT;
        final scale = 1.0 - 0.008 * outT;
        return Opacity(
          key: const Key('ev_phone_transition_top_opacity'),
          opacity: opacities.topOpacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      case PhoneRouteDirection.switchTab:
        // Outgoing sits underneath: stays 100% opaque until covered by incoming.
        return child;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = EvTheme.of(context).bg;
    final incoming = KeyedSubtree(
      key: widget.routeKey,
      child: PhoneRouteReadyScope(
        routeKey: widget.routeKey,
        onReady: _onIncomingReady,
        child: ColoredBox(
          color: bg,
          child: KeyedSubtree(
            key: _incomingGlobalKey,
            child: widget.child,
          ),
        ),
      ),
    );

    final outgoingLayer = _outgoing == null
        ? null
        : KeyedSubtree(
            key: _outgoingKey,
            child: ColoredBox(
              color: bg,
              child: TickerMode(
                enabled: false,
                child: IgnorePointer(child: _outgoing!),
              ),
            ),
          );

    final offstagePreserved = <Widget>[
      for (final entry in widget.preservedLayers.entries)
        if (entry.key != widget.routeKey && entry.key != _outgoingKey)
          KeyedSubtree(
            key: ValueKey(('phone_preserved', entry.key)),
            child: Offstage(
              offstage: true,
              child: TickerMode(
                enabled: false,
                child: ExcludeFocus(
                  excluding: true,
                  child: entry.value,
                ),
              ),
            ),
          ),
    ];

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (outgoingLayer == null) {
          // Keep the same Stack parent so incoming never unmounts/remounts
          // when the transition completes and clears _outgoing.
          return Stack(
            fit: StackFit.expand,
            children: [...offstagePreserved, incoming],
          );
        }
        final t = _controller.value;
        // Block taps on the incoming route while waiting for readiness or
        // animating in so an invisible (opacity 0) incoming page cannot receive
        // accidental clicks; outgoingLayer is already wrapped in IgnorePointer.
        final incomingAnim = IgnorePointer(
          child: _buildIncoming(incoming, t),
        );
        final outgoingAnim = _buildOutgoing(outgoingLayer, t);
        // On pop, keep the exiting secondary route visually above the revealed
        // parent screen; on push/tab switch, incoming sits above outgoing.
        return Stack(
          fit: StackFit.expand,
          children: _activeDirection == PhoneRouteDirection.pop
              ? [...offstagePreserved, incomingAnim, outgoingAnim]
              : [...offstagePreserved, outgoingAnim, incomingAnim],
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

/// Subtle tactile press-scale feedback (`.btn:active { transform: scale(.97) }`,
/// `.seg button:active { transform: scale(.96) }`) using a passive [Listener] so
/// it never interferes with gesture arenas, scrollables, or tap callbacks.
class PhonePressScale extends StatefulWidget {
  const PhonePressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.96,
    this.enabled = true,
    this.pressDuration = const Duration(milliseconds: 100),
    this.releaseDuration = const Duration(milliseconds: 220),
    this.releaseCurve,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;
  final Duration pressDuration;
  final Duration releaseDuration;
  final Curve? releaseCurve;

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
        duration: _pressed ? widget.pressDuration : widget.releaseDuration,
        curve: _pressed
            ? EvCurves.soft
            : (widget.releaseCurve ?? EvCurves.spring),
        child: widget.child,
      ),
    );
  }
}

/// Settings pane enter/leave transition mirroring `.pane.enter` / `.pane.leave`
/// in `proto.css` (lines 896–899):
/// - Enter: `200ms`, `EvCurves.out`, fade in while rising from `+1.5%` Y.
/// - Leave: `140ms`, `EvCurves.soft`, fade out (`IgnorePointer`).
/// Runs regardless of `glassBlur`; swaps immediately when system animations are
/// disabled (`PhoneMotion.isDisabled`).
class PhoneSettingsPaneTransition extends StatefulWidget {
  const PhoneSettingsPaneTransition({
    super.key,
    required this.paneKey,
    required this.child,
  });

  final Key paneKey;
  final Widget child;

  static const Duration enterDuration = Duration(milliseconds: 200);
  static const Duration leaveDuration = Duration(milliseconds: 140);
  static const double enterOffsetFraction = 0.015;

  @override
  State<PhoneSettingsPaneTransition> createState() =>
      _PhoneSettingsPaneTransitionState();
}

class _PhoneSettingsPaneTransitionState
    extends State<PhoneSettingsPaneTransition>
    with TickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final AnimationController _leaveCtrl;
  GlobalKey _activeGlobalKey = GlobalKey();
  Widget? _leaving;
  Key? _leavingKey;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: PhoneSettingsPaneTransition.enterDuration,
      value: 1.0,
    );
    _leaveCtrl = AnimationController(
      vsync: this,
      duration: PhoneSettingsPaneTransition.leaveDuration,
      value: 1.0,
    )..addStatusListener(_onLeaveStatus);
  }

  void _onLeaveStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _leaving != null && mounted) {
      setState(() {
        _leaving = null;
        _leavingKey = null;
      });
    }
  }

  @override
  void didUpdateWidget(PhoneSettingsPaneTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.paneKey != oldWidget.paneKey) {
      if (PhoneMotion.isDisabled(context)) {
        _leaving = null;
        _leavingKey = null;
        _activeGlobalKey = GlobalKey();
        _enterCtrl.value = 1.0;
        _leaveCtrl.value = 1.0;
        return;
      }
      _leaving = KeyedSubtree(
        key: _activeGlobalKey,
        child: oldWidget.child,
      );
      _leavingKey = oldWidget.paneKey;
      _activeGlobalKey = GlobalKey();
      _enterCtrl.forward(from: 0.0);
      _leaveCtrl.forward(from: 0.0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PhoneMotion.isDisabled(context) &&
        (_enterCtrl.isAnimating || _leaveCtrl.isAnimating)) {
      _enterCtrl.value = 1.0;
      _leaveCtrl.value = 1.0;
      _leaving = null;
      _leavingKey = null;
    }
  }

  @override
  void dispose() {
    _leaveCtrl.removeStatusListener(_onLeaveStatus);
    _enterCtrl.dispose();
    _leaveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bg = EvTheme.of(context).bg;
    final active = KeyedSubtree(
      key: widget.paneKey,
      child: KeyedSubtree(
        key: _activeGlobalKey,
        child: widget.child,
      ),
    );
    final leaving = _leaving;
    return ColoredBox(
      color: bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (leaving != null)
            AnimatedBuilder(
              key: ValueKey(('settings_pane_leave', _leavingKey)),
              animation: _leaveCtrl,
              child: IgnorePointer(
                child: TickerMode(enabled: false, child: leaving),
              ),
              builder: (context, child) {
                final outT = EvCurves.soft.transform(_leaveCtrl.value);
                return Opacity(
                  opacity: (1.0 - outT).clamp(0.0, 1.0),
                  child: child,
                );
              },
            ),
          AnimatedBuilder(
            animation: _enterCtrl,
            child: active,
            builder: (context, child) {
              if (_enterCtrl.value >= 1.0) return child!;
              final inT = EvCurves.out.transform(_enterCtrl.value);
              return Opacity(
                key: const Key('ev_phone_settings_pane_enter'),
                opacity: inT.clamp(0.0, 1.0),
                child: FractionalTranslation(
                  translation: Offset(
                    0,
                    PhoneSettingsPaneTransition.enterOffsetFraction *
                        (1.0 - inT),
                  ),
                  child: child,
                ),
              );
            },
          ),
        ],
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
