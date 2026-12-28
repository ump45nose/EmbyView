import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import 'phone_player_glyphs.dart';
import 'phone_player_metrics.dart';

/// Bare control on the picture: the glyph gives way under the finger, springs
/// back on release, and a soft circle spreads from the touch point.
class PhonePlayerIconButton extends StatefulWidget {
  const PhonePlayerIconButton({
    super.key,
    required this.label,
    required this.child,
    this.width = 48,
    this.height = 48,
    this.highlighted = false,
    this.onTap,
  });

  final String label;
  final Widget child;

  /// Null lets the button grow with its text; never narrower than 48.
  final double? width;
  final double height;

  /// Its panel is open.
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  State<PhonePlayerIconButton> createState() => _PhonePlayerIconButtonState();
}

class _PhonePlayerIconButtonState extends State<PhonePlayerIconButton>
    with TickerProviderStateMixin {
  late final AnimationController _press = AnimationController(vsync: this);
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  Offset _origin = Offset.zero;

  @override
  void dispose() {
    _press.dispose();
    _ripple.dispose();
    super.dispose();
  }

  void _down(TapDownDetails details) {
    if (widget.onTap == null || PhoneMotion.isDisabled(context)) return;
    _origin = details.localPosition;
    _press.animateTo(
      1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
    );
    _ripple.forward(from: 0);
  }

  void _release() {
    if (_press.value == 0 && !_press.isAnimating) return;
    _press.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _down,
        onTapUp: (_) => _release(),
        onTapCancel: _release,
        onTap: widget.onTap,
        child: CustomPaint(
          painter: _RipplePainter(_ripple, () => _origin),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48),
            child: SizedBox(
              width: widget.width,
              height: widget.height,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.fromRGBO(
                    245,
                    245,
                    247,
                    widget.highlighted ? 0.16 : 0,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Center(
                  widthFactor: widget.width == null ? 1 : null,
                  child: AnimatedBuilder(
                    animation: _press,
                    child: widget.child,
                    builder: (_, child) => Transform.scale(
                      scale: 1 - 0.12 * _press.value,
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RipplePainter extends CustomPainter {
  const _RipplePainter(this.progress, this.origin) : super(repaint: progress);

  final Animation<double> progress;
  final Offset Function() origin;

  @override
  void paint(Canvas canvas, Size size) {
    if (!progress.isAnimating) return;
    final t = Curves.easeOut.transform(progress.value);
    canvas.drawCircle(
      origin(),
      8 + (size.shortestSide * 0.65 - 8) * t,
      Paint()..color = Color.fromRGBO(255, 255, 255, 0.12 * (1 - t)),
    );
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.progress != progress;
}

/// Play and pause trade places: one shrinks away as the other grows in.
class PhonePlayerPlayPauseButton extends StatelessWidget {
  const PhonePlayerPlayPauseButton({
    super.key,
    required this.playing,
    this.onTap,
  });

  final bool playing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget face(PhonePlayerGlyph glyph, bool shown) => AnimatedScale(
      scale: shown ? 1 : 0.7,
      duration: PhoneMotion.resolve(context, EvDurations.fast),
      curve: EvCurves.spring,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: PhoneMotion.resolve(
          context,
          const Duration(milliseconds: 140),
        ),
        child: PhonePlayerGlyphIcon(glyph, size: 58),
      ),
    );
    return PhonePlayerIconButton(
      label: playing ? '暂停' : '播放',
      width: 80,
      height: 80,
      onTap: onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          face(PhonePlayerGlyph.pause, playing),
          face(PhonePlayerGlyph.play, !playing),
        ],
      ),
    );
  }
}

/// ±10 s. Each step swings the arrow and slides the running total out of the
/// ring; the 10 comes back once the taps stop.
class PhonePlayerSeekButton extends StatefulWidget {
  const PhonePlayerSeekButton({
    super.key,
    required this.forward,
    required this.steps,
    this.onTap,
  });

  final bool forward;

  /// Counts up by one for every step taken, from this button or a double tap.
  final int steps;
  final VoidCallback? onTap;

  @override
  State<PhonePlayerSeekButton> createState() => _PhonePlayerSeekButtonState();
}

class _PhonePlayerSeekButtonState extends State<PhonePlayerSeekButton>
    with TickerProviderStateMixin {
  late final AnimationController _swing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  late final Animation<double> _turn = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 32,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: const Cubic(0.3, 1.4, 0.5, 1))),
      weight: 68,
    ),
  ]).animate(_swing);

  /// 0: the 10 sits in the ring. 1: the total stands beside it.
  late final AnimationController _out = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 180),
  );
  late final Animation<double> _slide = CurvedAnimation(
    parent: _out,
    curve: EvCurves.osd,
  );
  late final Animation<double> _digits = ReverseAnimation(
    CurvedAnimation(parent: _out, curve: const Interval(0, 0.4)),
  );
  Timer? _settle;
  int _total = 0;

  /// Outlives [_total] by its own fade.
  String _shown = '';

  @override
  void didUpdateWidget(PhonePlayerSeekButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final added = widget.steps - oldWidget.steps;
    if (added <= 0) return;
    _total += added * 10;
    _shown = '${widget.forward ? '+' : '−'}$_total';
    if (PhoneMotion.isDisabled(context)) {
      _out.value = 1;
    } else {
      _swing.forward(from: 0);
      _out.forward();
    }
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 750), () {
      _total = 0;
      if (!mounted) return;
      if (PhoneMotion.isDisabled(context)) {
        _out.value = 0;
      } else {
        _out.reverse();
      }
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    _swing.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PhonePlayerIconButton(
      label: widget.forward ? '前进 10 秒' : '后退 10 秒',
      width: 64,
      height: 64,
      onTap: widget.onTap,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          PhonePlayerSeekGlyph(
            forward: widget.forward,
            turn: _turn,
            digits: _digits,
          ),
          Positioned(
            left: -28,
            right: -28,
            child: AnimatedBuilder(
              animation: _out,
              child: ExcludeSemantics(
                child: Text(
                  _shown,
                  key: Key(
                    widget.forward
                        ? 'phone_player_fwd_total'
                        : 'phone_player_back_total',
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: EvTheme.of(context)
                      .bodyStyle(
                        19,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFF5F5F7),
                        height: 1.2,
                      )
                      .copyWith(
                        fontFeatures: PhoneMetrics.tabularNums,
                        shadows: kPhonePlayerTextShadow,
                      ),
                ),
              ),
              builder: (_, child) {
                if (_out.isDismissed) return const SizedBox.shrink();
                return Opacity(
                  opacity: _out.value,
                  child: Transform.translate(
                    offset: Offset(
                      (widget.forward ? 56 : -56) * _slide.value,
                      0,
                    ),
                    child: child,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The one lock on the left edge. Tapping it seats the shackle where it is while
/// the other controls leave; it returns in the same place to be opened again.
class PhonePlayerLock extends StatefulWidget {
  const PhonePlayerLock({
    super.key,
    required this.locked,
    required this.visible,
    required this.onChanged,
  });

  final bool locked;
  final bool visible;
  final ValueChanged<bool>? onChanged;

  @override
  State<PhonePlayerLock> createState() => _PhonePlayerLockState();
}

class _PhonePlayerLockState extends State<PhonePlayerLock>
    with TickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: EvDurations.fast,
    value: widget.visible ? 1 : 0,
  );
  late final AnimationController _close = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: widget.locked ? 1 : 0,
  );
  late final Animation<double> _shackle = CurvedAnimation(
    parent: _close,
    curve: const Cubic(0.3, 1.5, 0.5, 1),
    reverseCurve: Curves.easeInOut,
  );

  @override
  void didUpdateWidget(PhonePlayerLock oldWidget) {
    super.didUpdateWidget(oldWidget);
    void run(AnimationController controller, bool on) {
      if (PhoneMotion.isDisabled(context)) {
        controller.value = on ? 1 : 0;
      } else if (on) {
        controller.forward();
      } else {
        controller.reverse();
      }
    }

    if (oldWidget.locked != widget.locked) run(_close, widget.locked);
    if (oldWidget.visible != widget.visible) run(_fade, widget.visible);
  }

  @override
  void dispose() {
    _fade.dispose();
    _close.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onChanged = widget.onChanged;
    return Positioned(
      left: PhonePlayerMetrics.sidePad(MediaQuery.paddingOf(context)) - 16,
      top: 0,
      bottom: 0,
      child: Center(
        child: IgnorePointer(
          ignoring: !widget.visible,
          child: AnimatedBuilder(
            animation: _fade,
            child: AnimatedBuilder(
              animation: _close,
              builder: (_, child) => DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.fromRGBO(24, 24, 30, 0.62 * _close.value),
                ),
                child: child,
              ),
              child: PhonePlayerIconButton(
                label: widget.locked ? '解锁' : '锁定',
                onTap: onChanged == null
                    ? null
                    : () => onChanged(!widget.locked),
                child: SizedBox.square(
                  key: Key(
                    widget.locked ? 'phone_player_unlock' : 'phone_player_lock',
                  ),
                  dimension: 48,
                  child: Center(child: PhonePlayerLockGlyph(closed: _shackle)),
                ),
              ),
            ),
            builder: (_, child) => !widget.visible && _fade.isDismissed
                ? const SizedBox.shrink()
                : Opacity(
                    opacity: EvCurves.soft.transform(_fade.value),
                    child: child,
                  ),
          ),
        ),
      ),
    );
  }
}
