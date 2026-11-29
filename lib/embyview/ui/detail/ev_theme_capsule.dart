import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Compact frosted theme / BGM capsule placed inside [EvTopBar] rightActions
/// matching `.theme-cap` in v2: music icon + animated 4-bar EQ + round mute button.
class EvThemeCapsule extends StatefulWidget {
  const EvThemeCapsule({
    super.key,
    required this.title,
    required this.snapshot,
    required this.onToggleMute,
    this.label = '主题曲',
    this.enableAnimations = true,
  });
  final String title;
  final String label;
  final ImmersionSnapshot snapshot;
  final VoidCallback onToggleMute;
  final bool enableAnimations;
  @override State<EvThemeCapsule> createState() => _EvThemeCapsuleState();
}

class _EvThemeCapsuleState extends State<EvThemeCapsule> with SingleTickerProviderStateMixin {
  late final _eq = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
  bool _muteHov = false, _noAnim = false;
  bool get _runEq => widget.enableAnimations && !_noAnim && !widget.snapshot.themeMuted;

  void _sync() {
    if (_runEq) {
      if (!_eq.isAnimating) _eq.repeat();
    } else if (_eq.isAnimating) {
      _eq.stop();
    }
  }

  @override void initState() { super.initState(); _sync(); }
  @override void didChangeDependencies() { super.didChangeDependencies(); _noAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false; _sync(); }
  @override void didUpdateWidget(EvThemeCapsule old) { super.didUpdateWidget(old); if (old.snapshot.themeMuted != widget.snapshot.themeMuted || old.enableAnimations != widget.enableAnimations) _sync(); }
  @override void dispose() { _eq.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), muted = widget.snapshot.themeMuted;
    final accent = t.isPaper ? const Color(0xFFB5532F) : const Color(0xFFF3B48F);
    final muteBtnSize = s.rem(1.9);
    const freqs = [2.4, 1.9, 2.9, 1.7];
    const phases = [0.0, 0.35, 0.18, 0.55];
    const rest = [0.40, 0.90, 0.60, 0.75];

    Widget capsule = EvGlass(
      key: const Key('ev_detail_theme_capsule'),
      borderRadius: BorderRadius.circular(999),
      padding: EdgeInsets.fromLTRB(s.rem(0.85), 0, s.rem(0.45), 0),
      child: SizedBox(
        height: s.rem(2.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.music, size: s.rem(1.1), color: t.ink2),
            SizedBox(width: s.rem(0.55)),
            SizedBox(
              key: const Key('ev_detail_theme_ring'),
              height: s.rem(0.9),
              child: AnimatedBuilder(
                animation: _eq,
                builder: (_, _) {
                  final h = s.rem(0.9);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(width: 2),
                        Container(
                          width: 3,
                          decoration: BoxDecoration(
                            color: muted ? t.ink3 : accent,
                            borderRadius: BorderRadius.circular(1.5),
                          ),
                          height: muted
                              ? h * 0.25
                              : (_runEq
                                  ? h * (0.30 + 0.70 * (0.5 + 0.5 * math.sin((_eq.value * freqs[i] + phases[i]) * 2 * math.pi)))
                                  : h * rest[i]),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
            SizedBox(width: s.rem(0.55)),
            Semantics(
              button: true,
              label: muted ? '取消静音' : '静音',
              child: Focus(
                onKeyEvent: (_, e) {
                  if (!evIsActivateKey(e)) return KeyEventResult.ignored;
                  widget.onToggleMute();
                  return KeyEventResult.handled;
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _muteHov = true),
                  onExit: (_) => setState(() => _muteHov = false),
                  child: GestureDetector(
                    key: const Key('ev_detail_theme_mute'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggleMute,
                    child: AnimatedContainer(
                      duration: EvDurations.fast,
                      curve: EvCurves.soft,
                      width: muteBtnSize,
                      height: muteBtnSize,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _muteHov ? t.fill3 : t.fill2,
                      ),
                      child: EvIcon(muted ? EvIcons.mute : EvIcons.vol, size: s.rem(0.95), color: t.ink),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (Overlay.maybeOf(context) != null) {
      capsule = Tooltip(
        message: widget.label,
        waitDuration: const Duration(milliseconds: 350),
        preferBelow: true,
        child: capsule,
      );
    }
    return capsule;
  }
}

/// Circular progress ring shared by countdown and progress indicators.
class EvRingProgressPainter extends CustomPainter {
  const EvRingProgressPainter({required this.progress, required this.trackColor, required this.progressColor, required this.strokeWidth});
  final double progress, strokeWidth;
  final Color trackColor, progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2), r = math.max(0.0, size.shortestSide / 2 - strokeWidth / 2);
    canvas.drawCircle(c, r, Paint()..color = trackColor..style = PaintingStyle.stroke..strokeWidth = strokeWidth);
    final sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    if (sweep > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, sweep, false,
          Paint()..color = progressColor..style = PaintingStyle.stroke..strokeWidth = strokeWidth..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(EvRingProgressPainter o) =>
      o.progress != progress || o.trackColor != trackColor || o.progressColor != progressColor || o.strokeWidth != strokeWidth;
}
