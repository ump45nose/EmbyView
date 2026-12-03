import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Offscreen Skia (OpenGL ES) shader pre-warm for TV browsing & playback.
///
/// Compiles and links the gradient, rounded-clip, compact shadow blur,
/// textured image draw, color-filter tint, and text shaders used by Home,
/// Wall, Detail, and Player once during TV startup so interactive frames on
/// Mali-G52 do not stall on first-encounter shader compilation.
abstract final class EvTvShaderWarmup {
  static bool _scheduled = false;
  static bool _completed = false;

  static bool get isScheduled => _scheduled;
  static bool get isCompleted => _completed;

  /// Schedules a single offscreen shader warm-up on real Flutter bindings.
  /// No-ops under widget test bindings so tests never hang on `toImage`.
  static void schedule() {
    if (_scheduled || kIsWeb) return;
    final binding = WidgetsBinding.instance;
    if (binding is! WidgetsFlutterBinding) return;
    _scheduled = true;
    binding.addPostFrameCallback((_) => unawaited(warmUp()));
  }

  /// Rasterizes a small offscreen canvas covering the TV Skia shader set.
  static Future<void> warmUp() async {
    if (_completed || kIsWeb) return;
    if (WidgetsBinding.instance is! WidgetsFlutterBinding) return;
    ui.Image? sample;
    ui.Image? target;
    try {
      sample = await _buildSampleTexture();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, 256, 256));

      // 1. Opaque & translucent solid fills (backgrounds, progress tracks, scrims).
      canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 256, 256), ui.Paint()..color = const ui.Color(0xFF0B0B0D));
      canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 256, 128), ui.Paint()..color = const ui.Color(0x700B0B0D));

      // 2. Linear gradients (stage scrims, glass surfaces, wall/player gradients).
      final hGrad = ui.Paint()
        ..shader = ui.Gradient.linear(
          const ui.Offset(0, 0),
          const ui.Offset(256, 0),
          const [ui.Color(0xEB0B0B0D), ui.Color(0xB30B0B0D), ui.Color(0x000B0B0D)],
          const [0.0, 0.30, 0.64],
        );
      canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 256, 128), hGrad);

      final vGrad = ui.Paint()
        ..shader = ui.Gradient.linear(
          const ui.Offset(0, 256),
          const ui.Offset(0, 0),
          const [ui.Color(0xFF0B0B0D), ui.Color(0xE60B0B0D), ui.Color(0x000B0B0D)],
          const [0.0, 0.30, 0.62],
        );
      canvas.drawRect(const ui.Rect.fromLTWH(0, 128, 256, 128), vGrad);

      // 3. Radial gradient (artwork fallback card tint glow).
      final radial = ui.Paint()
        ..shader = ui.Gradient.radial(
          const ui.Offset(24, 232),
          140,
          const [ui.Color(0x80D97757), ui.Color(0x00D97757)],
          const [0.0, 0.65],
        );
      canvas.drawRect(const ui.Rect.fromLTWH(0, 128, 128, 128), radial);

      // 4. Rounded rect glass fill + stroke border + compact shadow blur (<= 12).
      final rrect = ui.RRect.fromRectAndRadius(const ui.Rect.fromLTWH(20, 20, 100, 64), const ui.Radius.circular(14));
      canvas.drawRRect(
        rrect.shift(const ui.Offset(0, 8)),
        ui.Paint()
          ..color = const ui.Color(0x8C000000)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 6.0),
      );
      canvas.drawRRect(
        rrect,
        ui.Paint()
          ..shader = ui.Gradient.linear(
            const ui.Offset(20, 20),
            const ui.Offset(20, 84),
            const [ui.Color(0xC72A2A32), ui.Color(0xB816161C)],
          ),
      );
      canvas.drawRRect(
        rrect,
        ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = const ui.Color(0xFFFFFFFF),
      );

      // 5. Circular avatar shadow + oval clipped texture draw.
      const circleCenter = ui.Offset(196, 52);
      canvas.drawCircle(
        circleCenter.translate(0, 6),
        28,
        ui.Paint()
          ..color = const ui.Color(0x73000000)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 6.0),
      );
      canvas.save();
      canvas.clipPath(ui.Path()..addOval(ui.Rect.fromCircle(center: circleCenter, radius: 28)));
      canvas.drawImageRect(
        sample,
        const ui.Rect.fromLTWH(0, 0, 16, 16),
        ui.Rect.fromCircle(center: circleCenter, radius: 28),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      canvas.restore();

      // 6. RRect clipped texture draws (medium & low bilinear upscale + srcIn logo shadow).
      const src = ui.Rect.fromLTWH(0, 0, 16, 16);
      final cardRect = ui.RRect.fromRectAndRadius(const ui.Rect.fromLTWH(20, 108, 96, 64), const ui.Radius.circular(12));
      canvas.save();
      canvas.clipRRect(cardRect);
      canvas.drawImageRect(sample, src, cardRect.outerRect, ui.Paint()..filterQuality = ui.FilterQuality.medium);
      canvas.drawImageRect(sample, src, cardRect.outerRect, ui.Paint()..filterQuality = ui.FilterQuality.low);
      canvas.restore();

      canvas.drawImageRect(
        sample,
        src,
        const ui.Rect.fromLTWH(136, 108, 84, 40),
        ui.Paint()
          ..filterQuality = ui.FilterQuality.medium
          ..colorFilter = const ui.ColorFilter.mode(ui.Color(0x9E141413), ui.BlendMode.srcIn),
      );

      // 7. Transient alpha layer (brief crossfade / FadeTransition shader).
      canvas.saveLayer(const ui.Rect.fromLTWH(136, 156, 84, 44), ui.Paint()..color = const ui.Color(0x88FFFFFF));
      canvas.drawImageRect(sample, src, const ui.Rect.fromLTWH(136, 156, 84, 44), ui.Paint()..filterQuality = ui.FilterQuality.medium);
      canvas.restore();

      // Return to a retained wall/home: focused artwork is rasterized under
      // a scaled rounded clip with a dark gradient and thin focused border.
      canvas.save();
      canvas.translate(8, 4);
      canvas.scale(1.06, 1.06);
      canvas.clipRRect(cardRect);
      canvas.drawImageRect(sample, src, cardRect.outerRect, ui.Paint()..filterQuality = ui.FilterQuality.medium);
      canvas.drawRRect(cardRect, ui.Paint()..shader = ui.Gradient.linear(
        cardRect.outerRect.topLeft, cardRect.outerRect.bottomLeft,
        const [ui.Color(0x00000000), ui.Color(0xA6000000)],
      ));
      canvas.drawRRect(cardRect, ui.Paint()..style = ui.PaintingStyle.stroke..strokeWidth = 2..color = const ui.Color(0xFFFFFFFF));
      canvas.restore();

      // Artwork arriving after a restored stage: clipped bilinear image
      // crossfade composited with a source-in logo tint on the same layer.
      canvas.save();
      canvas.clipRRect(cardRect);
      canvas.saveLayer(cardRect.outerRect, ui.Paint()..color = const ui.Color(0xCCFFFFFF));
      canvas.drawImageRect(sample, src, cardRect.outerRect, ui.Paint()..filterQuality = ui.FilterQuality.medium);
      canvas.drawImageRect(sample, src, const ui.Rect.fromLTWH(28, 132, 72, 25), ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..colorFilter = const ui.ColorFilter.mode(ui.Color(0x9E141413), ui.BlendMode.srcIn));
      canvas.restore();
      canvas.restore();

      // 8. Text / glyph shader (plain + shadowed).
      final pb = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: 18))
        ..pushStyle(ui.TextStyle(color: const ui.Color(0xFFFFFFFF), shadows: const [ui.Shadow(offset: ui.Offset(0, 2), blurRadius: 8, color: ui.Color(0x99000000))]))
        ..addText('EmbyView 影院');
      final paragraph = pb.build()..layout(const ui.ParagraphConstraints(width: 220));
      canvas.drawParagraph(paragraph, const ui.Offset(20, 206));
      paragraph.dispose();

      final picture = recorder.endRecording();
      try {
        target = await picture.toImage(256, 256);
      } finally {
        picture.dispose();
      }
      _completed = true;
    } catch (_) {
      // Never block app startup on warmup failure.
    } finally {
      target?.dispose();
      sample?.dispose();
    }
  }

  static Future<ui.Image> _buildSampleTexture() async {
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec, const ui.Rect.fromLTWH(0, 0, 16, 16));
    c.drawRect(
      const ui.Rect.fromLTWH(0, 0, 16, 16),
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset.zero,
          const ui.Offset(16, 16),
          const [ui.Color(0xFFD97757), ui.Color(0xFF2B4C7E)],
        ),
    );
    final pic = rec.endRecording();
    try {
      return await pic.toImage(16, 16);
    } finally {
      pic.dispose();
    }
  }
}
