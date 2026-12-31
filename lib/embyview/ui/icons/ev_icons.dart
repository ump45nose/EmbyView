import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import '../../contracts/icon_catalog.dart';

export '../../contracts/icon_catalog.dart';

/// Inherited multiplier applied to [EvIcon] stroke widths within a subtree
/// (e.g. TV UI provides `1.25` at its root so strokes balance with larger
/// sofa-distance typography while Mac and phone stay at `1.0`).
class EvIconStrokeScope extends InheritedWidget {
  const EvIconStrokeScope({
    super.key,
    required this.strokeScale,
    required super.child,
  });

  final double strokeScale;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EvIconStrokeScope>()?.strokeScale ?? 1.0;

  @override
  bool updateShouldNotify(EvIconStrokeScope oldWidget) =>
      oldWidget.strokeScale != strokeScale;
}

/// Dual-style vector icon widget driven by [EvTheme.isPaper].
class EvIcon extends StatelessWidget {
  const EvIcon(
    this.icon, {
    super.key,
    this.size = 24,
    this.color,
    this.fillOpacity,
    this.active = true,
    this.accentColor,
    this.forcePaper,
    this.strokeScale,
  });

  final EvIconData icon;
  final double size;
  final Color? color, accentColor;
  final double? fillOpacity;
  final bool active;
  final bool? forcePaper;
  final double? strokeScale;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final isPaper = forcePaper ?? theme.isPaper;
    final strokeColor = color ?? IconTheme.of(context).color ?? theme.ink;
    final effectiveStrokeScale = strokeScale ?? EvIconStrokeScope.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: EvIconPainter(
          icon: icon,
          isPaper: isPaper,
          strokeColor: strokeColor,
          accentColor: accentColor ?? theme.brand,
          fillOpacity: fillOpacity ?? (active ? (isPaper ? 1.0 : 0.2) : 0.0),
          strokeScale: effectiveStrokeScale,
        ),
      ),
    );
  }
}

class EvIconPainter extends CustomPainter {
  EvIconPainter({
    required this.icon,
    required this.isPaper,
    required this.strokeColor,
    required this.accentColor,
    required this.fillOpacity,
    this.strokeScale = 1.0,
  });

  final EvIconData icon;
  final bool isPaper;
  final Color strokeColor, accentColor;
  final double fillOpacity;
  final double strokeScale;

  bool get isSolid => icon.solid;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    final scale = side / icon.viewBox;
    canvas.save();
    canvas.translate(
      (size.width - icon.viewBox * scale) / 2,
      (size.height - icon.viewBox * scale) / 2,
    );
    canvas.scale(scale, scale);

    if (icon.solid) {
      _paintSolid(canvas);
      canvas.restore();
      return;
    }

    final compiled = _IconCompiler.compile(icon, isPaper: isPaper);
    if (fillOpacity > 0 && compiled.fills.isNotEmpty) {
      final base = isPaper ? accentColor : strokeColor;
      final fillPaint = Paint()
        ..color = base.withValues(alpha: (base.a * fillOpacity).clamp(0.0, 1.0))
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;
      for (final path in compiled.fills) {
        canvas.drawPath(path, fillPaint);
      }
    }

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = (isPaper ? icon.doodleStrokeWidth : icon.cinemaStrokeWidth) * strokeScale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    for (final path in compiled.strokes) {
      canvas.drawPath(path, strokePaint);
    }

    if (compiled.dots.isNotEmpty) {
      final dotPaint = Paint()..color = strokeColor..style = PaintingStyle.fill..isAntiAlias = true;
      for (final (center, radius) in compiled.dots) {
        canvas.drawCircle(center, radius, dotPaint);
      }
    }

    if (compiled.solidFills.isNotEmpty) {
      final solidPaint = Paint()..color = strokeColor..style = PaintingStyle.fill..isAntiAlias = true;
      for (final path in compiled.solidFills) {
        canvas.drawPath(path, solidPaint);
      }
    }

    for (final (x, y, fs, text) in compiled.labels) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: strokeColor, fontSize: fs, fontWeight: FontWeight.w800, fontFamily: 'SF Pro Rounded', height: 1.0),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, y - tp.height * 0.85));
      tp.dispose();
    }
    canvas.restore();
  }

  void _paintSolid(Canvas canvas) {
    final p = Paint()..color = strokeColor..style = PaintingStyle.fill..isAntiAlias = true;
    switch (icon.spec) {
      case 'solid_play':
        canvas.drawPath(_solidPlayPath, p);
      case 'solid_pause':
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(6, 4.5, 4, 15), const Radius.circular(1.2)), p);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(14, 4.5, 4, 15), const Radius.circular(1.2)), p);
      case 'solid_prev':
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(5, 5, 2.5, 14), const Radius.circular(1)), p);
        canvas.drawPath(_solidPrevPath, p);
      case 'solid_next':
        canvas.drawPath(_solidNextPath, p);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(16.5, 5, 2.5, 14), const Radius.circular(1)), p);
      case 'solid_more':
        for (final cx in const [5.0, 12.0, 19.0]) {
          canvas.drawCircle(Offset(cx, 12), 2, p);
        }
      case 'solid_star':
        canvas.drawPath(_solidStarPath, p);
      case 'solid_screen_lock':
        _paintScreenLock(canvas, p, open: false);
      case 'solid_screen_unlock':
        _paintScreenLock(canvas, p, open: true);
    }
  }

  static void _paintScreenLock(Canvas canvas, Paint fill, {required bool open}) {
    canvas.save();
    if (open) {
      canvas
        ..translate(7.6, 8.8)
        ..rotate(-10 * math.pi / 180)
        ..translate(-7.6, -11);
    }
    final shackle = Path()
      ..moveTo(7.6, 12)
      ..lineTo(7.6, 7.9)
      ..arcToPoint(const Offset(16.4, 7.9), radius: const Radius.circular(4.4))
      ..relativeLineTo(0, open ? 1.5 : 3.1);
    canvas
      ..drawPath(
        shackle,
        Paint()
          ..color = fill.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
      )
      ..restore()
      ..drawPath(_lockBodyPath, fill);
  }

  static final Path _lockBodyPath = Path()
    ..fillType = PathFillType.evenOdd
    ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4.9, 10.6, 14.2, 10), const Radius.circular(2.8)))
    ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(11.05, 13.45, 1.9, 4.3), const Radius.circular(0.95)));

  static final Path _solidPlayPath = Path()
    ..moveTo(7, 4.8)..lineTo(7, 19.2)..cubicTo(7, 20.0, 7.9, 20.5, 8.6, 20.1)
    ..lineTo(19.9, 12.9)..cubicTo(20.5, 12.5, 20.5, 11.5, 19.9, 11.1)
    ..lineTo(8.6, 3.9)..cubicTo(7.9, 3.5, 7, 4.0, 7, 4.8)..close();

  static final Path _solidPrevPath = Path()
    ..moveTo(19, 6.2)..lineTo(19, 17.8)..cubicTo(19, 18.6, 18.1, 19.0, 17.5, 18.6)
    ..lineTo(9.2, 12.8)..cubicTo(8.7, 12.4, 8.7, 11.6, 9.2, 11.2)
    ..lineTo(17.5, 5.4)..cubicTo(18.1, 5.0, 19, 5.4, 19, 6.2)..close();

  static final Path _solidNextPath = Path()
    ..moveTo(5, 6.2)..lineTo(5, 17.8)..cubicTo(5, 18.6, 5.9, 19.0, 6.5, 18.6)
    ..lineTo(14.8, 12.8)..cubicTo(15.3, 12.4, 15.3, 11.6, 14.8, 11.2)
    ..lineTo(6.5, 5.4)..cubicTo(5.9, 5.0, 5, 5.4, 5, 6.2)..close();

  static final Path _solidStarPath = Path()
    ..moveTo(12, 2.8)..lineTo(14.7, 8.6)..lineTo(21.0, 9.3)..lineTo(16.3, 13.6)
    ..lineTo(17.6, 19.9)..lineTo(12.0, 16.7)..lineTo(6.4, 19.9)..lineTo(7.7, 13.6)
    ..lineTo(3.0, 9.3)..lineTo(9.3, 8.6)..close();

  @override
  bool shouldRepaint(EvIconPainter oldDelegate) =>
      oldDelegate.icon.key != icon.key ||
      oldDelegate.isPaper != isPaper ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.fillOpacity != fillOpacity ||
      oldDelegate.strokeScale != strokeScale;
}

typedef _DotRec = (Offset, double);
typedef _LblRec = (double, double, double, String);

class _CompiledIcon {
  const _CompiledIcon(this.fills, this.strokes, this.dots, this.labels, [this.solidFills = const []]);
  final List<Path> fills, strokes, solidFills;
  final List<_DotRec> dots;
  final List<_LblRec> labels;
}

abstract final class _IconCompiler {
  static final Map<(String, bool), _CompiledIcon> _cache = {};

  static _CompiledIcon compile(EvIconData icon, {required bool isPaper}) =>
      _cache.putIfAbsent(
        (icon.key, isPaper),
        () => isPaper
            ? _compileDoodle(icon.key, icon.spec, icon.viewBox)
            : _compileClean(icon.cinemaSpec ?? icon.spec),
      );

  static Path _star4Path(double cx, double cy, double r) {
    final k = r * 0.10625; // matches v2.html M19 1.8 C19.34 3.88 20.12 4.66 22.2 5 ...
    final c = r * 0.35;
    return Path()
      ..moveTo(cx, cy - r)
      ..cubicTo(cx + k, cy - c, cx + c, cy - k, cx + r, cy)
      ..cubicTo(cx + c, cy + k, cx + k, cy + c, cx, cy + r)
      ..cubicTo(cx - k, cy + c, cx - c, cy + k, cx - r, cy)
      ..cubicTo(cx - c, cy - k, cx - k, cy - c, cx, cy - r)
      ..close();
  }

  /// Rounded box open at top-right (M20.5 12v4.5a2.5 2.5 0 0 1-2.5 2.5H6a2.5 2.5 0 0 1-2.5-2.5v-9A2.5 2.5 0 0 1 6 5h8).
  static Path _openBoxTopRight() => Path()
    ..moveTo(20.5, 12)
    ..lineTo(20.5, 16.5)
    ..arcToPoint(const Offset(18, 19), radius: const Radius.circular(2.5))
    ..lineTo(6, 19)
    ..arcToPoint(const Offset(3.5, 16.5), radius: const Radius.circular(2.5))
    ..lineTo(3.5, 7.5)
    ..arcToPoint(const Offset(6, 5), radius: const Radius.circular(2.5))
    ..lineTo(14, 5);

  /// Rounded box open at bottom-right (M20.5 10.5v-3A2.5 2.5 0 0 0 18 5H6a2.5 2.5 0 0 0-2.5 2.5v9A2.5 2.5 0 0 0 6 19h4.5).
  static Path _openBoxBottomRight() => Path()
    ..moveTo(20.5, 10.5)
    ..lineTo(20.5, 7.5)
    ..arcToPoint(const Offset(18, 5), radius: const Radius.circular(2.5), clockwise: false)
    ..lineTo(6, 5)
    ..arcToPoint(const Offset(3.5, 7.5), radius: const Radius.circular(2.5), clockwise: false)
    ..lineTo(3.5, 16.5)
    ..arcToPoint(const Offset(6, 19), radius: const Radius.circular(2.5), clockwise: false)
    ..lineTo(10.5, 19);

  /// Lower mortarboard body (M6.5 11.9v4.3c1.6 1.4 3.4 2.1 5.5 2.1s3.9-.7 5.5-2.1v-4.3).
  static Path _learnCapBody() => Path()
    ..moveTo(6.5, 11.9)
    ..lineTo(6.5, 16.2)
    ..cubicTo(8.1, 17.6, 9.9, 18.3, 12.0, 18.3)
    ..cubicTo(14.1, 18.3, 15.9, 17.6, 17.5, 16.2)
    ..lineTo(17.5, 11.9);

  /// Repeat arrows (M4 11V9a3 3 0 0 1 3-3h12l-3-3M20 13v2a3 3 0 0 1-3 3H5l3 3).
  static Path _repeatArrows() => Path()
    ..moveTo(4, 11)
    ..lineTo(4, 9)
    ..arcToPoint(const Offset(7, 6), radius: const Radius.circular(3))
    ..lineTo(19, 6)
    ..lineTo(16, 3)
    ..moveTo(20, 13)
    ..lineTo(20, 15)
    ..arcToPoint(const Offset(17, 18), radius: const Radius.circular(3))
    ..lineTo(5, 18)
    ..lineTo(8, 21);

  static _CompiledIcon _compileClean(String spec) {
    final fills = <Path>[], strokes = <Path>[], solidFills = <Path>[];
    final dots = <_DotRec>[];
    final labels = <_LblRec>[];
    for (final raw in spec.split('|')) {
      final parts = raw.trim().split(RegExp(r'\s+'));
      if (parts.isEmpty || parts.first.isEmpty) continue;
      final op = parts.first;
      if (op == 'petals') {
        for (final deg in const [0, 72, 144, 216, 288]) {
          final p = _rotatedPetal(deg * math.pi / 180);
          fills.add(p);
          strokes.add(p);
        }
        continue;
      }
      if (op == 'palette_shape') {
        final p = _palettePath();
        fills.add(p);
        strokes.add(p);
        continue;
      }
      if (op == 'openbox_tr') {
        strokes.add(_openBoxTopRight());
        continue;
      }
      if (op == 'openbox_br') {
        strokes.add(_openBoxBottomRight());
        continue;
      }
      if (op == 'learn_cap') {
        strokes.add(_learnCapBody());
        continue;
      }
      if (op == 'repeat_arrows') {
        strokes.add(_repeatArrows());
        continue;
      }
      if (op == 'star4') {
        final a = parts[1].split(',').map(double.parse).toList();
        solidFills.add(_star4Path(a[0], a[1], a[2]));
        continue;
      }
      if (op == 'lbl') {
        final a = parts[1].split(',');
        labels.add((double.parse(a[0]), double.parse(a[1]), double.parse(a[2]), a[3]));
        continue;
      }
      final nums = [for (final t in parts.skip(1)) t.split(',').map(double.parse).toList()];
      if ('pPFB'.contains(op)) {
        final p = _polyline([for (final n in nums) Offset(n[0], n[1])], closed: op != 'p');
        if (op == 'F' || op == 'B') fills.add(p);
        if (op != 'F') strokes.add(p);
      } else if (op == 's' || op == 'S') {
        final p = _smoothClosed([for (final n in nums) Offset(n[0], n[1])]);
        if (op == 'S') fills.add(p);
        strokes.add(p);
      } else if ('cCO'.contains(op)) {
        final n = nums.first;
        final p = Path()..addOval(Rect.fromCircle(center: Offset(n[0], n[1]), radius: n[2]));
        if (op != 'c') fills.add(p);
        if (op != 'O') strokes.add(p);
      } else if (op == 'a') {
        final n = nums.first;
        strokes.add(Path()..addArc(Rect.fromCircle(center: Offset(n[0], n[1]), radius: n[2]), n[3] * math.pi / 180, (n[4] - n[3]) * math.pi / 180));
      } else if (op == 'r' || op == 'R') {
        final n = nums.first;
        final rx = math.min(2.4, math.min(n[2] / 4, n[3] / 4));
        final p = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(n[0], n[1], n[2], n[3]), Radius.circular(rx)));
        if (op == 'R') fills.add(p);
        strokes.add(p);
      } else if (op == 'd') {
        dots.add((Offset(nums.first[0], nums.first[1]), 1.2));
      }
    }
    return _CompiledIcon(fills, strokes, dots, labels, solidFills);
  }

  static _CompiledIcon _compileDoodle(String name, String spec, double size) {
    var seed = 7;
    for (final ch in name.codeUnits) {
      seed = (seed * 31 + ch) % 2147483647;
    }
    double rnd() {
      seed = (seed * 16807) % 2147483647;
      return seed / 2147483647 - 0.5;
    }

    final k = size / 24.0, amp = 0.95 * k;
    Path poly(List<Offset> pts, {required bool closed, bool fill = false}) {
      final pp = closed ? [...pts, pts.first] : pts;
      var last = Offset(pp.first.dx + rnd() * amp * 0.5, pp.first.dy + rnd() * amp * 0.5);
      final path = Path()..moveTo(last.dx, last.dy);
      for (var i = 1; i < pp.length; i++) {
        final p = pp[i], dx = p.dx - last.dx, dy = p.dy - last.dy;
        final len = math.sqrt(dx * dx + dy * dy), sl = len == 0 ? 1.0 : len;
        final nx = -dy / sl, ny = dx / sl;
        final w = amp * math.min(1.0, sl / (7 * k)) * (fill ? 1.4 : 1.0);
        var end = Offset(p.dx + rnd() * amp * 0.35, p.dy + rnd() * amp * 0.35);
        if (closed && !fill && i == pp.length - 1) {
          end = Offset(p.dx + dx / sl * 1.4 * k, p.dy + dy / sl * 1.4 * k);
        }
        final o1 = rnd() * w, o2 = rnd() * w;
        path.cubicTo(
          last.dx + dx / 3 + nx * o1, last.dy + dy / 3 + ny * o1,
          last.dx + dx * 2 / 3 + nx * o2, last.dy + dy * 2 / 3 + ny * o2,
          end.dx, end.dy,
        );
        last = end;
      }
      if (fill) path.close();
      return path;
    }

    List<Offset> arcPts(double cx, double cy, double r, double a0, double a1, double jit) {
      final n = math.max(3, ((a1 - a0).abs() / 45).round());
      return List<Offset>.generate(n + 1, (i) {
        final a = (a0 + (a1 - a0) * i / n) * math.pi / 180;
        final rr = r * (1 + rnd() * jit);
        return Offset(cx + rr * math.cos(a), cy + rr * math.sin(a));
      });
    }

    List<Offset> rectPts(double x, double y, double w, double h) {
      final c = math.min(1.6 * k, math.min(w / 4, h / 4));
      return [
        Offset(x + c, y), Offset(x + w - c, y), Offset(x + w, y + c), Offset(x + w, y + h - c),
        Offset(x + w - c, y + h), Offset(x + c, y + h), Offset(x, y + h - c), Offset(x, y + c),
      ];
    }

    List<Offset> off(List<Offset> pts) => [for (final p in pts) Offset(p.dx + 0.75 * k, p.dy + 0.65 * k)];
    List<Offset> jit(List<Offset> pts) => [for (final p in pts) Offset(p.dx + rnd() * amp * 0.45, p.dy + rnd() * amp * 0.45)];

    final fills = <Path>[], strokes = <Path>[], solidFills = <Path>[];
    final dots = <_DotRec>[];
    final labels = <_LblRec>[];
    for (final raw in spec.split('|')) {
      final parts = raw.trim().split(RegExp(r'\s+'));
      if (parts.isEmpty || parts.first.isEmpty) continue;
      final op = parts.first;
      if (op == 'openbox_tr') {
        strokes.add(_openBoxTopRight());
        continue;
      }
      if (op == 'openbox_br') {
        strokes.add(_openBoxBottomRight());
        continue;
      }
      if (op == 'learn_cap') {
        strokes.add(_learnCapBody());
        continue;
      }
      if (op == 'repeat_arrows') {
        strokes.add(_repeatArrows());
        continue;
      }
      if (op == 'star4') {
        final a = parts[1].split(',').map(double.parse).toList();
        solidFills.add(_star4Path(a[0], a[1], a[2]));
        continue;
      }
      if (op == 'lbl') {
        final a = parts[1].split(',');
        labels.add((double.parse(a[0]), double.parse(a[1]), double.parse(a[2]), a[3]));
        continue;
      }
      final nums = [for (final t in parts.skip(1)) t.split(',').map(double.parse).toList()];
      if ('pPFB'.contains(op)) {
        final pts = [for (final n in nums) Offset(n[0], n[1])];
        if (op == 'F' || op == 'B') fills.add(poly(off(pts), closed: true, fill: true));
        if (op != 'F') strokes.add(poly(pts, closed: op != 'p'));
      } else if (op == 's' || op == 'S') {
        final pts = [for (final n in nums) Offset(n[0], n[1])];
        if (op == 'S') fills.add(_smoothClosed(off(jit(pts))));
        strokes.add(_smoothClosed(jit(pts)));
      } else if ('cCO'.contains(op)) {
        final n = nums.first;
        if (op != 'c') fills.add(_smoothOpen(arcPts(n[0] + 0.7 * k, n[1] + 0.6 * k, n[2], 0, 360, 0.1), close: true));
        if (op != 'O') {
          final st = rnd() * 360;
          strokes.add(_smoothOpen(arcPts(n[0], n[1], n[2], st, st + 385, 0.08)));
        }
      } else if (op == 'a') {
        final n = nums.first;
        strokes.add(_smoothOpen(arcPts(n[0], n[1], n[2], n[3], n[4], 0.06)));
      } else if (op == 'r' || op == 'R') {
        final n = nums.first;
        final rp = rectPts(n[0], n[1], n[2], n[3]);
        if (op == 'R') fills.add(poly(off(rp), closed: true, fill: true));
        strokes.add(poly(rp, closed: true));
      } else if (op == 'd') {
        final n = nums.first;
        dots.add((Offset(n[0] + rnd() * 0.3, n[1] + rnd() * 0.3), 1.15 * k));
      }
    }
    return _CompiledIcon(fills, strokes, dots, labels, solidFills);
  }

  static Path _polyline(List<Offset> pts, {required bool closed}) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      p.lineTo(pts[i].dx, pts[i].dy);
    }
    return closed ? (p..close()) : p;
  }

  static Path _smoothClosed(List<Offset> pts) {
    final n = pts.length, p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
      p.cubicTo(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6, p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6, p2.dx, p2.dy);
    }
    return p..close();
  }

  static Path _smoothOpen(List<Offset> pts, {bool close = false}) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = i + 2 < pts.length ? pts[i + 2] : p2;
      p.cubicTo(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6, p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6, p2.dx, p2.dy);
    }
    return close ? (p..close()) : p;
  }

  static Path _rotatedPetal(double rad) {
    final base = Path()
      ..moveTo(12, 12.2)..cubicTo(9.5, 10.2, 9.1, 7.0, 10.6, 4.7)
      ..lineTo(12, 6)..lineTo(13.4, 4.7)..cubicTo(14.9, 7.0, 14.5, 10.2, 12, 12.2)..close();
    final m = Matrix4.identity()
      ..multiply(Matrix4.translationValues(12, 12.4, 0))
      ..multiply(Matrix4.rotationZ(rad))
      ..multiply(Matrix4.translationValues(-12, -12.4, 0));
    return base.transform(m.storage);
  }

  static Path _palettePath() => Path()
    ..moveTo(12, 3)
    ..arcToPoint(const Offset(12, 21), radius: const Radius.circular(9), largeArc: true, clockwise: false)
    ..cubicTo(13.2, 21, 13.8, 20.2, 13.8, 19.2)..cubicTo(13.8, 18.7, 13.6, 18.3, 13.3, 18.0)
    ..cubicTo(13.0, 17.7, 12.8, 17.3, 12.8, 16.8)..cubicTo(12.8, 15.8, 13.6, 15.0, 14.6, 15.0)
    ..lineTo(16.7, 15.0)
    ..arcToPoint(const Offset(21, 10.7), radius: const Radius.circular(4.3), clockwise: false)
    ..cubicTo(21, 6.4, 17, 3, 12, 3)..close();
}

/// Code-drawn EmbyView app icon (Final E · Hand-drawn Play) ported from
/// `appIcon()` / `ICON_SPEC` in `.spec/mockups/proto.js`.
class EvAppIcon extends StatelessWidget {
  const EvAppIcon({
    super.key,
    this.size = 96,
    this.dark = false,
    this.showShadow = true,
  });

  final double size;
  final bool dark;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: EvAppIconPainter(dark: dark, showShadow: showShadow),
      ),
    );
  }
}

/// Painter for [EvAppIcon] matching the 1024x1024 Apple icon template canvas
/// (`rect(100, 100, 824, 824, rx: 186)` + `doodle('iconE', ICON_SPEC, 24, 1.3)`).
class EvAppIconPainter extends CustomPainter {
  const EvAppIconPainter({this.dark = false, this.showShadow = true});

  final bool dark;
  final bool showShadow;

  static const EvIconData iconSpec = EvIconData(
    'iconE',
    'c 12,12.4,8.4 | B 9.7,8 16.4,12.4 9.7,16.8 | p 19.8,2.6 19.8,5.4 | p 18.4,4 21.2,4',
    doodleStrokeWidth: 1.3,
  );

  static const Color lightBg = Color(0xFFD97757);
  static const Color lightEdge = Color(0xFFC4643F);
  static const Color lightInk = Color(0xFF141413);
  static const Color lightFill = Color(0xFFFAF9F5);

  static const Color darkBg = Color(0xFF1F1E1C);
  static const Color darkEdge = Color(0xFF33312D);
  static const Color darkInk = Color(0xFFFAF9F5);
  static const Color darkFill = Color(0xFFD97757);

  static final RRect _baseRRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(100, 100, 824, 824),
    const Radius.circular(186),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    final scale = side / 1024.0;
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.scale(scale, scale);

    final bg = dark ? darkBg : lightBg;
    final edge = dark ? darkEdge : lightEdge;
    final ink = dark ? darkInk : lightInk;
    final fill = dark ? darkFill : lightFill;

    if (showShadow) {
      final shadowPaint = Paint()
        ..color = const Color.fromRGBO(0, 0, 0, 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 42);
      canvas.drawRRect(_baseRRect.shift(const Offset(0, 32)), shadowPaint);
    }

    canvas.drawRRect(
      _baseRRect,
      Paint()
        ..color = bg
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.drawRRect(
      _baseRRect,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..isAntiAlias = true,
    );

    final compiled = _IconCompiler.compile(iconSpec, isPaper: true);
    canvas.save();
    canvas.translate(212, 206);
    canvas.scale(25.0, 25.0);

    final fillPaint = Paint()
      ..color = fill
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    for (final path in compiled.fills) {
      canvas.drawPath(path, fillPaint);
    }

    final strokePaint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = iconSpec.doodleStrokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    for (final path in compiled.strokes) {
      canvas.drawPath(path, strokePaint);
    }

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(EvAppIconPainter oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.showShadow != showShadow;
}

class _FloaterSpec {
  const _FloaterSpec(this.icon, this.left, this.top, this.sizeRem, this.deg);
  final EvIconData icon;
  final double left, top, sizeRem, deg;
}

/// Brand radial glow background with gently floating library icons, ported from
/// `.brandbg`, `.brandbg.calm`, and `floaters()` in `.spec/mockups/proto.css`.
class EvBrandBackground extends StatefulWidget {
  const EvBrandBackground({
    super.key,
    this.calm = false,
    this.showFloaters,
    this.child,
  });

  /// Calm mode omits colorful glows and floating icons (used by empty/error states).
  final bool calm;

  /// Explicit override for floating icons; defaults to `!calm`.
  final bool? showFloaters;

  final Widget? child;

  static const List<_FloaterSpec> _floaters = [
    _FloaterSpec(EvIcons.navAnime, 0.05, 0.13, 6.0, -12),
    _FloaterSpec(EvIcons.navMovie, 0.14, 0.56, 4.5, 8),
    _FloaterSpec(EvIcons.navTv, 0.22, 0.84, 5.5, -6),
    _FloaterSpec(EvIcons.navDoc, 0.24, 0.30, 3.5, 14),
    _FloaterSpec(EvIcons.navBox, 0.79, 0.12, 5.5, 10),
    _FloaterSpec(EvIcons.star, 0.89, 0.42, 4.0, -10),
    _FloaterSpec(EvIcons.music, 0.74, 0.72, 6.0, 6),
    _FloaterSpec(EvIcons.ghost, 0.91, 0.83, 3.5, -14),
    _FloaterSpec(EvIcons.rocket, 0.62, 0.05, 3.5, -4),
    _FloaterSpec(EvIcons.heart, 0.36, 0.90, 3.5, 12),
  ];

  @override
  State<EvBrandBackground> createState() => _EvBrandBackgroundState();
}

class _EvBrandBackgroundState extends State<EvBrandBackground>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;

  bool get _hasFloaters => widget.showFloaters ?? !widget.calm;

  void _syncController(bool disableAnimations) {
    if (_hasFloaters && !disableAnimations) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 32),
      )..repeat();
    } else {
      _ctrl?.dispose();
      _ctrl = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController(MediaQuery.disableAnimationsOf(context));
  }

  @override
  void didUpdateWidget(EvBrandBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController(MediaQuery.disableAnimationsOf(context));
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final hasFloaters = _hasFloaters;

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _BrandGlowPainter(isPaper: t.isPaper, calm: widget.calm, bg: t.bg, fg: t.fg),
                ),
                if (hasFloaters)
                  LayoutBuilder(
                    builder: (_, constraints) {
                      final w = constraints.maxWidth;
                      final h = constraints.maxHeight;
                      final drift = s.rem(1.5);
                      final opacity = t.isPaper ? 0.17 : 0.07;
                      return Stack(
                        children: [
                          for (var i = 0; i < EvBrandBackground._floaters.length; i++)
                            _buildFloater(EvBrandBackground._floaters[i], i, w, h, drift, opacity, t, s),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
        if (widget.child != null) widget.child!,
      ],
    );
  }

  Widget _buildFloater(
    _FloaterSpec spec,
    int index,
    double width,
    double height,
    double drift,
    double opacity,
    EvTheme t,
    EvScale s,
  ) {
    final iconSize = s.rem(spec.sizeRem);
    final iconChild = Opacity(
      opacity: opacity,
      child: Transform.rotate(
        angle: spec.deg * math.pi / 180,
        child: EvIcon(spec.icon, size: iconSize, color: t.ink, active: false),
      ),
    );
    final ctrl = _ctrl;
    return Positioned(
      left: width * spec.left,
      top: height * spec.top,
      child: ctrl == null
          ? iconChild
          : AnimatedBuilder(
              animation: ctrl,
              child: iconChild,
              builder: (_, child) {
                // 32s full cycle = 16s up + 16s down, staggered by -2.3s per icon.
                final phase = (ctrl.value + (index * 2.3 / 32.0)) % 1.0;
                final wave = 0.5 - 0.5 * math.cos(phase * math.pi * 2);
                return Transform.translate(
                  offset: Offset(0, -drift * wave),
                  child: child,
                );
              },
            ),
    );
  }
}

class _BrandGlowPainter extends CustomPainter {
  const _BrandGlowPainter({
    required this.isPaper,
    required this.calm,
    required this.bg,
    required this.fg,
  });

  final bool isPaper, calm;
  final Color bg, fg;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = bg);

    void drawGlow(double cxFrac, double cyFrac, double rxFrac, double ryFrac, Color color) {
      final cx = size.width * cxFrac;
      final cy = size.height * cyFrac;
      final rx = size.width * rxFrac;
      final ry = size.height * ryFrac;
      if (rx <= 0 || ry <= 0) return;
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(1.0, ry / rx);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
          stops: const [0.0, 0.70],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: rx));
      canvas.drawCircle(Offset.zero, rx, paint);
      canvas.restore();
    }

    if (calm) {
      if (!isPaper) {
        drawGlow(0.50, 0.30, 0.70, 0.70, fg.withValues(alpha: 0.05));
      }
      return;
    }

    if (isPaper) {
      drawGlow(0.16, 0.20, 0.60, 0.70, const Color.fromRGBO(217, 119, 87, 0.13));
      drawGlow(0.86, 0.82, 0.55, 0.65, const Color.fromRGBO(106, 155, 204, 0.10));
    } else {
      drawGlow(0.16, 0.20, 0.60, 0.70, const Color.fromRGBO(217, 119, 87, 0.24));
      drawGlow(0.86, 0.82, 0.55, 0.65, const Color.fromRGBO(127, 167, 255, 0.16));
      drawGlow(0.72, 0.08, 0.40, 0.50, const Color.fromRGBO(183, 166, 255, 0.10));
    }
  }

  @override
  bool shouldRepaint(_BrandGlowPainter oldDelegate) =>
      oldDelegate.isPaper != isPaper ||
      oldDelegate.calm != calm ||
      oldDelegate.bg != bg ||
      oldDelegate.fg != fg;
}
