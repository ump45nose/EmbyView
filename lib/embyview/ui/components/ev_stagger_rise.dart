import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';

/// Staggered upward rise entrance mirroring `.st` / `@keyframes rise` in
/// `mockups/proto/proto.css`:
/// - `translateY(1.25rem) -> 0` and `opacity: 0 -> 1` over `0.8s var(--out)`.
/// - Delay = `baseDelay + stepDelay * index` (default `120ms + 70ms * i`).
/// - Uses a single [AnimationController] with an [Interval] so delays respect
///   Flutter's `timeDilation` and never leave pending timers in tests.
/// - Plays once on mount; cached pages that stay alive do not replay.
class EvStaggerRise extends StatefulWidget {
  const EvStaggerRise({
    super.key,
    required this.index,
    required this.child,
    this.enabled = true,
    this.baseDelay = EvDurations.staggerBase,
    this.stepDelay = EvDurations.staggerStep,
    this.duration = EvDurations.rise,
    this.offsetRem = 1.25,
    this.curve = EvCurves.out,
    this.onComplete,
  });

  final int index;
  final Widget child;
  final bool enabled;
  final Duration baseDelay;
  final Duration stepDelay;
  final Duration duration;
  final double offsetRem;
  final Curve curve;
  final VoidCallback? onComplete;

  @override
  State<EvStaggerRise> createState() => _EvStaggerRiseState();
}

class _EvStaggerRiseState extends State<EvStaggerRise>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _progress;
  bool _started = false;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    final delayMs =
        widget.baseDelay.inMilliseconds +
        widget.stepDelay.inMilliseconds * widget.index.clamp(0, 32);
    final durMs = widget.duration.inMilliseconds.clamp(1, 10000);
    final totalMs = delayMs + durMs;
    final beginFraction = (delayMs / totalMs).clamp(0.0, 0.99);

    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
      value: widget.enabled ? 0.0 : 1.0,
    )..addStatusListener(_onStatus);
    _progress = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(beginFraction, 1.0, curve: widget.curve),
    );
    if (!widget.enabled) {
      _started = true;
      _completed = true;
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_completed) {
      _completed = true;
      widget.onComplete?.call();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.enabled || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _ctrl.value = 1.0;
      _completed = true;
      widget.onComplete?.call();
    } else {
      _ctrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_onStatus);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offsetPx = EvScale.of(context).rem(widget.offsetRem);
    return AnimatedBuilder(
      animation: _progress,
      builder: (_, child) {
        final t = _progress.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * offsetPx),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Simple one-shot fade-in entrance used for newly loaded poster wall cards
/// after the initial screen stagger has already played (0.3s soft).
class EvFadeIn extends StatefulWidget {
  const EvFadeIn({
    super.key,
    required this.child,
    this.enabled = true,
    this.duration = EvDurations.drawerOpen,
    this.curve = EvCurves.soft,
    this.onComplete,
  });

  final Widget child;
  final bool enabled;
  final Duration duration;
  final Curve curve;
  final VoidCallback? onComplete;

  @override
  State<EvFadeIn> createState() => _EvFadeInState();
}

class _EvFadeInState extends State<EvFadeIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  bool _started = false;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.enabled ? 0.0 : 1.0,
    )..addStatusListener(_onStatus);
    _opacity = CurvedAnimation(parent: _ctrl, curve: widget.curve);
    if (!widget.enabled) {
      _started = true;
      _completed = true;
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_completed) {
      _completed = true;
      widget.onComplete?.call();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.enabled || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _ctrl.value = 1.0;
      _completed = true;
      widget.onComplete?.call();
    } else {
      _ctrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_onStatus);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}
