import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Shared focus colors across the unified component layer:
/// - Paper theme off-image: solid ink `#141413` background, `#FAF9F5` foreground.
/// - Cinema theme or on-image: solid white `#F5F5F7` background, `#0B0B0D` foreground.
({Color bg, Color fg, Color halo}) evComponentFocusColors(
  EvTheme theme, {
  bool? onImage,
}) {
  final effectiveOnImage = onImage ?? theme.onImage;
  if (theme.isPaper && !effectiveOnImage) {
    return (
      bg: const Color(0xFF141413),
      fg: const Color(0xFFFAF9F5),
      halo: const Color.fromRGBO(20, 20, 19, 0.16),
    );
  }
  return (
    bg: const Color(0xFFF5F5F7),
    fg: const Color(0xFF0B0B0D),
    halo: const Color.fromRGBO(255, 255, 255, 0.28),
  );
}

/// Counter-clockwise circular restart arrow with top-left gap, solid arrowhead,
/// and solid center play triangle (exact geometry from `proto.js` `DSPEC.restart`).
class EvRestartGlyph extends StatelessWidget {
  const EvRestartGlyph({
    super.key,
    required this.size,
    required this.color,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _EvRestartPainter(color: color),
    );
  }
}

class _EvRestartPainter extends CustomPainter {
  const _EvRestartPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Arc center (12, 12.5), radius 7.6, from -78 deg to 215 deg (sweep 293 deg).
    final rect = Rect.fromCircle(center: Offset(12 * s, 12.5 * s), radius: 7.6 * s);
    canvas.drawArc(
      rect,
      -78 * math.pi / 180,
      293 * math.pi / 180,
      false,
      stroke,
    );

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Solid arrowhead: M11.15 4.64 L14.33 2.76 L13.49 7.48 Z
    final arrow = Path()
      ..moveTo(11.15 * s, 4.64 * s)
      ..lineTo(14.33 * s, 2.76 * s)
      ..lineTo(13.49 * s, 7.48 * s)
      ..close();
    canvas.drawPath(arrow, fill);

    // Solid center play triangle: M10.4 9.6 L10.4 15.4 L15.2 12.5 Z
    final tri = Path()
      ..moveTo(10.4 * s, 9.6 * s)
      ..lineTo(10.4 * s, 15.4 * s)
      ..lineTo(15.2 * s, 12.5 * s)
      ..close();
    canvas.drawPath(tri, fill);
  }

  @override
  bool shouldRepaint(_EvRestartPainter old) => old.color != color;
}

/// Trash bin icon matching `proto.js` `DSPEC.trash`.
class EvTrashGlyph extends StatelessWidget {
  const EvTrashGlyph({
    super.key,
    required this.size,
    required this.color,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _EvTrashPainter(color: color),
    );
  }
}

class _EvTrashPainter extends CustomPainter {
  const _EvTrashPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Lid line: 4,6.5 -> 20,6.5
    canvas.drawLine(Offset(4 * s, 6.5 * s), Offset(20 * s, 6.5 * s), p);

    // Handle: 9,6.5 -> 9.6,3.8 -> 14.4,3.8 -> 15,6.5
    final handle = Path()
      ..moveTo(9 * s, 6.5 * s)
      ..lineTo(9.6 * s, 3.8 * s)
      ..lineTo(14.4 * s, 3.8 * s)
      ..lineTo(15 * s, 6.5 * s);
    canvas.drawPath(handle, p);

    // Bin body: 6.2,6.5 -> 7.2,20 -> 16.8,20 -> 17.8,6.5
    final bin = Path()
      ..moveTo(6.2 * s, 6.5 * s)
      ..lineTo(7.2 * s, 20 * s)
      ..lineTo(16.8 * s, 20 * s)
      ..lineTo(17.8 * s, 6.5 * s);
    canvas.drawPath(bin, p);

    // Ribs: (10,10 -> 10,16.5) and (14,10 -> 14,16.5)
    canvas.drawLine(Offset(10 * s, 10 * s), Offset(10 * s, 16.5 * s), p);
    canvas.drawLine(Offset(14 * s, 10 * s), Offset(14 * s, 16.5 * s), p);
  }

  @override
  bool shouldRepaint(_EvTrashPainter old) => old.color != color;
}

/// Heart icon supporting outline (unfavorited) and solid fill (favorited).
class EvHeartGlyph extends StatelessWidget {
  const EvHeartGlyph({
    super.key,
    required this.size,
    required this.color,
    this.filled = false,
  });

  final double size;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _EvHeartPainter(color: color, filled: filled),
    );
  }
}

class _EvHeartPainter extends CustomPainter {
  const _EvHeartPainter({required this.color, required this.filled});
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final heart = Path()
      ..moveTo(12 * s, 20.2 * s)
      ..cubicTo(5.6 * s, 15.6 * s, 3.2 * s, 11.4 * s, 3.6 * s, 8.2 * s)
      ..cubicTo(4.0 * s, 5.2 * s, 6.6 * s, 4.0 * s, 9.0 * s, 4.6 * s)
      ..cubicTo(10.5 * s, 5.0 * s, 11.5 * s, 6.1 * s, 12.0 * s, 7.2 * s)
      ..cubicTo(12.5 * s, 6.1 * s, 13.5 * s, 5.0 * s, 15.0 * s, 4.6 * s)
      ..cubicTo(17.4 * s, 4.0 * s, 20.0 * s, 5.2 * s, 20.4 * s, 8.2 * s)
      ..cubicTo(20.8 * s, 11.4 * s, 18.4 * s, 15.6 * s, 12.0 * s, 20.2 * s)
      ..close();

    if (filled) {
      canvas.drawPath(
        heart,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    }
    canvas.drawPath(
      heart,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.85 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_EvHeartPainter old) =>
      old.color != color || old.filled != filled;
}
