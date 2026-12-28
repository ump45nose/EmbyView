import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:path_parsing/path_parsing.dart';

const Color _kGlyphInk = Color(0xFFF5F5F7);
const double _kDeg = math.pi / 180;

class _PathSink extends PathProxy {
  _PathSink(this.path);

  final Path path;

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) =>
      path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void close() => path.close();
}

Path _svg(String data) {
  final path = Path();
  writeSvgPathDataToPath(data, _PathSink(path));
  return path;
}

Path _box(double x, double y, double w, double h, double r) =>
    Path()..addRRect(RRect.fromLTRBR(x, y, x + w, y + h, Radius.circular(r)));

Path _dot(double x, double y, double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

/// The rounded arrow of the double-tap wave, 20 by 22.
final Path phonePlayerWaveArrow = _svg(
  'M3 3.6v14.8c0 1 1 1.5 1.8 1L16.6 12c.7-.5.7-1.5 0-2L4.8 2.6C4 2.1 3 2.6 3 3.6z',
);

/// One shape of a glyph on the 24-unit grid: a stroke, a fill, or a fill with
/// a thin stroke that rounds its corners.
@immutable
class _Shape {
  const _Shape.line(this.path, [this.width]) : filled = false;
  const _Shape.solid(this.path, [this.width = 0]) : filled = true;

  final Path path;
  final double? width;
  final bool filled;

  /// With a [halo], only the outline is drawn, wider by that much.
  void paint(
    Canvas canvas,
    Paint paint,
    double defaultWidth, [
    double halo = 0,
  ]) {
    if (filled && halo == 0) {
      canvas.drawPath(path, paint..style = PaintingStyle.fill);
    }
    final stroke = (width ?? defaultWidth) + halo;
    if (stroke <= 0) return;
    canvas.drawPath(
      path,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
  }
}

/// The phone player's own icon set, drawn to one stroke weight. Kept apart from
/// the shared catalog because the player needs heavier, animated shapes.
class PhonePlayerGlyph {
  PhonePlayerGlyph._(this.key, this._shapes);

  static const double _stroke = 1.75;

  final String key;
  final List<_Shape> _shapes;

  static final back = PhonePlayerGlyph._('back', [
    _Shape.line(_svg('M14.8 4.8L7.6 12l7.2 7.2'), 2.2),
  ]);
  static final pip = PhonePlayerGlyph._('pip', [
    _Shape.line(_box(2.8, 4.6, 18.4, 14.8, 3)),
    _Shape.solid(_box(11.8, 11.2, 6.4, 5.2, 1.4)),
  ]);
  static final episodes = PhonePlayerGlyph._('episodes', [
    _Shape.line(_box(3, 8.2, 18, 12.2, 2.8)),
    _Shape.line(_svg('M5.8 5.2h12.4M8.4 2.6h7.2')),
    _Shape.solid(_svg('M10.3 11.7v5.2l4.3-2.6z'), 1),
  ]);
  static final chapters = PhonePlayerGlyph._('chapters', [
    _Shape.line(_svg('M9 6h11.5M9 12h11.5M9 18h11.5')),
    for (final y in const [6.0, 12.0, 18.0]) _Shape.solid(_dot(4, y, 1.4)),
  ]);
  static final people = PhonePlayerGlyph._('people', [
    _Shape.line(_dot(9, 8, 3.5)),
    _Shape.line(
      _svg(
        'M2.7 19.4c.5-3.5 3-5.6 6.3-5.6s5.8 2.1 6.3 5.6'
        'M15.7 4.9a3.3 3.3 0 0 1 0 6.2M18 14.3c1.9.8 3.1 2.5 3.4 5.1',
      ),
    ),
  ]);
  static final learning = PhonePlayerGlyph._('learning', [
    _Shape.line(_svg('M12 4.6L22 9.4 12 14.2 2 9.4z')),
    _Shape.line(
      _svg(
        'M6 11.6v4.7c1.5 1.7 3.6 2.5 6 2.5s4.5-.8 6-2.5v-4.7M22 9.4v5.4',
      ),
    ),
  ]);
  static final subtitles = PhonePlayerGlyph._('subtitles', [
    _Shape.line(_box(2.8, 4.6, 18.4, 14.8, 3)),
    _Shape.line(_svg('M6.6 11.6h4M13.6 11.6h3.8M6.6 15.3h6.8M16.4 15.3h1')),
  ]);

  /// Subtitles with one line covered over.
  static final mask = PhonePlayerGlyph._('mask', [
    _Shape.line(_box(2.8, 4.6, 18.4, 14.8, 3)),
    _Shape.line(_svg('M6.8 9.6h7.6')),
    _Shape.solid(_box(5.9, 12.6, 12.2, 3.6, 1.2)),
  ]);
  static final audio = PhonePlayerGlyph._('audio', [
    _Shape.line(_svg('M3.8 10v4M7.9 7v10M12 4v16M16.1 8v8M20.2 10.5v3')),
  ]);
  static final next = PhonePlayerGlyph._('next', [
    _Shape.solid(
      _svg(
        'M5 6.5v11c0 1.1 1.2 1.7 2.1 1.1l8.2-5.5c.8-.5.8-1.7 0-2.2'
        'L7.1 5.4C6.2 4.8 5 5.4 5 6.5z',
      ),
    ),
    _Shape.solid(_box(17, 5, 2.6, 14, 1.2)),
  ]);
  static final more = PhonePlayerGlyph._('more', [
    for (final x in const [5.4, 12.0, 18.6]) _Shape.solid(_dot(x, 12, 1.7)),
  ]);
  static final autoPause = PhonePlayerGlyph._('auto_pause', [
    _Shape.line(_svg('M3.6 6.6h16.8M3.6 12h7.6M3.6 17.4h7.6')),
    _Shape.solid(_box(14.6, 11.2, 2.3, 7.6, 1)),
    _Shape.solid(_box(18.7, 11.2, 2.3, 7.6, 1)),
  ]);
  static final peek = PhonePlayerGlyph._('peek', [
    _Shape.line(
      _svg(
        'M2.6 12C4.6 8.2 8 6 12 6s7.4 2.2 9.4 6c-2 3.8-5.4 6-9.4 6'
        'S4.6 15.8 2.6 12z',
      ),
    ),
    _Shape.line(_dot(12, 12, 2.9)),
  ]);
  static final vocab = PhonePlayerGlyph._('vocab', [
    _Shape.line(
      _svg(
        'M12 6.6C10 5.2 7.2 4.7 3.2 4.9v13.2c4-.2 6.8.3 8.8 1.7'
        ' 2-1.4 4.8-1.9 8.8-1.7V4.9c-4-.2-6.8.3-8.8 1.7zM12 6.6v13.2',
      ),
    ),
  ]);
  static final play = PhonePlayerGlyph._('play', [
    _Shape.solid(
      _svg(
        'M7 5.3v13.4c0 1.3 1.4 2.1 2.5 1.4l10.6-6.7c1-.6 1-2.2 0-2.8'
        'L9.5 3.9C8.4 3.2 7 4 7 5.3z',
      ),
    ),
  ]);
  static final pause = PhonePlayerGlyph._('pause', [
    _Shape.solid(_box(5.8, 4, 4.6, 16, 1.5)),
    _Shape.solid(_box(13.6, 4, 4.6, 16, 1.5)),
  ]);

  void _paint(Canvas canvas, Paint paint, double halo) {
    for (final shape in _shapes) {
      shape.paint(canvas, paint, _stroke, halo);
    }
  }
}

/// Draws on the 24-unit grid, first as two dark outlines so white strokes hold
/// on bright pictures, then in ink. The outlines stand in for a blurred shadow:
/// every frame drawn over the video repaints all glyphs, and on a phone a dozen
/// blurs take 45 ms of the thread the player also runs on.
abstract class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({super.repaint});

  Color get color;

  void draw(Canvas canvas, Paint paint, {double halo = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 24;
    Paint ink(Color color) => Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..save()
      ..translate(0, 0.5)
      ..scale(unit);
    for (final (width, alpha) in const [(3.0, 0.14), (1.4, 0.26)]) {
      draw(
        canvas,
        ink(Color.fromRGBO(0, 0, 0, alpha * color.a)),
        halo: width / unit,
      );
    }
    canvas
      ..restore()
      ..save()
      ..scale(unit);
    draw(canvas, ink(color));
    canvas.restore();
  }
}

class _StaticGlyphPainter extends _GlyphPainter {
  const _StaticGlyphPainter(this.glyph, this.color);

  final PhonePlayerGlyph glyph;
  @override
  final Color color;

  @override
  void draw(Canvas canvas, Paint paint, {double halo = 0}) =>
      glyph._paint(canvas, paint, halo);

  @override
  bool shouldRepaint(_StaticGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}

class PhonePlayerGlyphIcon extends StatelessWidget {
  const PhonePlayerGlyphIcon(
    this.glyph, {
    super.key,
    this.size = 26,
    this.color = _kGlyphInk,
  });

  final PhonePlayerGlyph glyph;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _StaticGlyphPainter(glyph, color),
  );
}

/// The ±10 s arrow. [turn] swings the arrow around the ring (0 at rest, 1 at the
/// far end of the swing); [digits] fades the 10 inside it.
class PhonePlayerSeekGlyph extends StatelessWidget {
  const PhonePlayerSeekGlyph({
    super.key,
    required this.forward,
    required this.turn,
    required this.digits,
    this.size = 44,
  });

  final bool forward;
  final Animation<double> turn;
  final Animation<double> digits;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SeekGlyphPainter(forward, turn, digits),
  );
}

class _SeekGlyphPainter extends _GlyphPainter {
  _SeekGlyphPainter(this.forward, this.turn, this.digits)
    : super(repaint: Listenable.merge([turn, digits]));

  final bool forward;
  final Animation<double> turn;
  final Animation<double> digits;

  static final _ring = _svg('M19.9 9.7A8.4 8.4 0 1 1 12 4.1');
  static final _head = _svg('M11.6 1.1v6L16.6 4.1z');
  static final _one = _svg('M8.2 10.9l1.7-1.2v5.7');
  static final _zero = _box(12.3, 9.7, 3.9, 5.7, 1.95);

  @override
  Color get color => _kGlyphInk;

  @override
  void draw(Canvas canvas, Paint paint, {double halo = 0}) {
    canvas.save();
    if (!forward) {
      canvas
        ..translate(24, 0)
        ..scale(-1, 1);
    }
    canvas
      ..translate(12, 12.5)
      ..rotate(62 * _kDeg * turn.value)
      ..translate(-12, -12.5);
    _Shape.line(_ring).paint(canvas, paint, 1.6, halo);
    _Shape.solid(_head, 1).paint(canvas, paint, 1.6, halo);
    canvas.restore();
    final alpha = digits.value.clamp(0.0, 1.0);
    if (alpha <= 0) return;
    paint.color = paint.color.withValues(alpha: paint.color.a * alpha);
    _Shape.line(_one).paint(canvas, paint, 1.7, halo);
    _Shape.line(_zero).paint(canvas, paint, 1.7, halo);
  }

  @override
  bool shouldRepaint(_SeekGlyphPainter old) =>
      old.forward != forward || old.turn != turn || old.digits != digits;
}

/// A padlock that opens and closes: [closed] 0 has the shackle lifted off the
/// body on one side, 1 has it seated.
class PhonePlayerLockGlyph extends StatelessWidget {
  const PhonePlayerLockGlyph({super.key, required this.closed, this.size = 26});

  final Animation<double> closed;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _LockGlyphPainter(closed),
  );
}

class _LockGlyphPainter extends _GlyphPainter {
  const _LockGlyphPainter(this.closed) : super(repaint: closed);

  final Animation<double> closed;

  static final _body = _box(4.9, 10.6, 14.2, 10, 2.8);
  static final _keyhole = _svg('M12 14.4v2.4');

  @override
  Color get color => _kGlyphInk;

  @override
  void draw(Canvas canvas, Paint paint, {double halo = 0}) {
    final t = closed.value;
    canvas
      ..save()
      ..translate(7.6, 11 - 2.2 * (1 - t))
      ..rotate(-10 * _kDeg * (1 - t))
      ..translate(-7.6, -11);
    final reach = 1.5 + 1.6 * t.clamp(0.0, 1.0);
    final shackle = Path()
      ..moveTo(7.6, 12.4)
      ..lineTo(7.6, 7.9)
      ..arcToPoint(const Offset(16.4, 7.9), radius: const Radius.circular(4.4))
      ..relativeLineTo(0, reach);
    _Shape.line(shackle).paint(canvas, paint, 1.9, halo);
    canvas.restore();
    _Shape.solid(_body).paint(canvas, paint, 0, halo);
    if (halo > 0) return;
    paint.color = const Color(0xFF33343C);
    _Shape.line(_keyhole).paint(canvas, paint, 1.9);
  }

  @override
  bool shouldRepaint(_LockGlyphPainter old) => old.closed != closed;
}
