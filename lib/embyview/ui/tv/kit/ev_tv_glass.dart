import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';

/// TV translucent glass or solid surface mirroring `.glass` / `.solid` in `tv.html`
/// without real-time `BackdropFilter` blur (uses calibrated gradient + specular top edge).
class EvTvGlass extends StatelessWidget {
  const EvTvGlass({
    super.key, required this.child, this.solid = false, this.opaqueSolid = false, this.dimmed = false, this.borderRadius,
    this.padding, this.color, this.borderColor, this.blurSigma, this.shadows,
  });

  final Widget child;
  final bool solid, opaqueSolid;
  final bool dimmed;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? color, borderColor;
  final double? blurSigma;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final isPaper = EvTheme.of(context).isPaper, scale = EvTvScale.of(context);
    final radius = borderRadius ?? BorderRadius.circular(scale.dp(16));
    final resolvedBorder = borderColor ?? (solid
        ? (isPaper ? const Color(0xFFDEDAD0) : const Color.fromRGBO(255, 255, 255, 0.10))
        : (isPaper
            ? Color.fromRGBO(216, 212, 198, dimmed ? 0.62 : 0.90)
            : Color.fromRGBO(255, 255, 255, dimmed ? 0.06 : 0.11)));

    final Gradient? gradient = color != null
        ? null
        : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: solid
                ? (isPaper
                    ? const [Color(0xFFFCFBF8), Color(0xFFF6F4EC)]
                    : opaqueSolid
                        ? const [Color(0xFF202027), Color(0xFF15151A)]
                        : const [Color.fromRGBO(32, 32, 39, 0.97), Color.fromRGBO(21, 21, 26, 0.97)])
                : (isPaper
                    ? [
                        Color.fromRGBO(252, 251, 248, dimmed ? 0.66 : 0.90),
                        Color.fromRGBO(242, 239, 230, dimmed ? 0.58 : 0.84),
                      ]
                    : [
                        Color.fromRGBO(42, 42, 50, dimmed ? 0.54 : 0.78),
                        Color.fromRGBO(22, 22, 28, dimmed ? 0.46 : 0.72),
                      ]),
          );

    final resolvedShadows = shadows ?? (solid
        ? [
            BoxShadow(
              color: Color.fromRGBO(0, 0, 0, isPaper ? 0.14 : 0.45),
              offset: Offset(0, scale.dp(8)),
              blurRadius: scale.dp(12),
            ),
          ]
        : (isPaper && !dimmed
            ? [
                BoxShadow(
                  color: const Color.fromRGBO(20, 20, 19, 0.06),
                  offset: Offset(0, scale.dp(2)),
                  blurRadius: scale.dp(8),
                ),
              ]
            : const <BoxShadow>[]));

    final topEdge = solid
        ? (isPaper ? const Color.fromRGBO(255, 255, 255, 0.65) : const Color.fromRGBO(255, 255, 255, 0.08))
        : (isPaper
            ? Color.fromRGBO(255, 255, 255, dimmed ? 0.42 : 0.78)
            : Color.fromRGBO(255, 255, 255, dimmed ? 0.06 : 0.14));
    final edgeInset = math.min(scale.dp(24), math.max(scale.dp(10), radius.topLeft.x * 0.5));

    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        gradient: gradient,
        borderRadius: radius,
        border: Border.all(color: resolvedBorder, width: 1),
        boxShadow: resolvedShadows.isEmpty ? null : resolvedShadows,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned(
            left: edgeInset,
            right: edgeInset,
            top: 1,
            height: 1,
            child: IgnorePointer(child: ColoredBox(color: topEdge)),
          ),
          if (padding != null) Padding(padding: padding!, child: child) else child,
        ],
      ),
    );
  }
}

Widget _tvPill(
  BuildContext context, {
  String label = '',
  Widget? child,
  required double heightDu,
  required double padDu,
  required double radiusDu,
  double? minWidthDu,
  bool filled = false,
  bool secondary = false,
}) {
  final theme = EvTheme.of(context), scale = EvTvScale.of(context);
  final fg = filled ? theme.bg : (secondary ? theme.ink2 : theme.ink);
  final content = child ??
      Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w700, color: fg, height: 1.0),
      );
  return Container(
    constraints: minWidthDu != null ? BoxConstraints(minWidth: scale.dp(minWidthDu)) : null,
    height: scale.dp(heightDu),
    padding: EdgeInsets.symmetric(horizontal: scale.dp(padDu)),
    decoration: BoxDecoration(
      color: filled ? theme.ink : const Color(0x00000000),
      borderRadius: BorderRadius.circular(scale.dp(radiusDu)),
      border: filled ? null : Border.all(color: theme.ink4, width: math.max(1.0, scale.dp(1.5))),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [content],
    ),
  );
}

/// Media specification badge mirroring `.chip` / `.chip.hl` in `tv.html`.
class EvTvChip extends StatelessWidget {
  const EvTvChip({super.key, required this.label, this.highlighted = false});
  final String label;
  final bool highlighted;
  @override
  Widget build(BuildContext context) => _tvPill(context, label: label, heightDu: 30, padDu: 10, radiusDu: 6, filled: highlighted);
}

/// Remote key hint pill mirroring `.key` in `tv.html`.
class EvTvKeyCap extends StatelessWidget {
  const EvTvKeyCap({super.key, this.label = '', this.child});
  final String label;
  final Widget? child;

  Widget _triangle(double angle, EvTvScale scale, Color fg, {Key? key, double sizeDu = 13}) {
    final icon = EvIcon(EvIcons.play, size: scale.dp(sizeDu), color: fg);
    return angle == 0 ? KeyedSubtree(key: key, child: icon) : Transform.rotate(key: key, angle: angle, child: icon);
  }

  Widget? _resolveGlyph(EvTheme theme, EvTvScale scale) {
    if (child != null) return child;
    final fg = theme.ink2;
    if (label == '▶❚❚') {
      final barW = math.max(1.5, scale.dp(2.5));
      final barH = scale.dp(12);
      return Row(
        key: const Key('ev_tv_keycap_play_pause_glyph'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          EvIcon(EvIcons.play, size: scale.dp(14), color: fg),
          SizedBox(width: scale.dp(3)),
          Container(width: barW, height: barH, decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(scale.dp(1)))),
          SizedBox(width: scale.dp(2.5)),
          Container(width: barW, height: barH, decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(scale.dp(1)))),
        ],
      );
    }
    return switch (label) {
      '▶' => EvIcon(EvIcons.play, key: const Key('ev_tv_keycap_right_glyph'), size: scale.dp(14), color: fg),
      '◀' => _triangle(math.pi, scale, fg, key: const Key('ev_tv_keycap_left_glyph'), sizeDu: 14),
      '▲' => _triangle(-math.pi / 2, scale, fg, key: const Key('ev_tv_keycap_up_glyph'), sizeDu: 14),
      '▼' => _triangle(math.pi / 2, scale, fg, key: const Key('ev_tv_keycap_down_glyph'), sizeDu: 14),
      '◀ ▶' || '◀▶' => Row(
        key: const Key('ev_tv_keycap_lr_glyph'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _triangle(math.pi, scale, fg),
          SizedBox(width: scale.dp(6)),
          _triangle(0, scale, fg),
        ],
      ),
      '▲ ▼' || '▲▼' => Row(
        key: const Key('ev_tv_keycap_ud_glyph'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _triangle(-math.pi / 2, scale, fg),
          SizedBox(width: scale.dp(6)),
          _triangle(math.pi / 2, scale, fg),
        ],
      ),
      '▼ / 返回' => Row(
        key: const Key('ev_tv_keycap_down_back_glyph'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _triangle(math.pi / 2, scale, fg),
          SizedBox(width: scale.dp(5)),
          Text(
            '/ 返回',
            maxLines: 1,
            softWrap: false,
            style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w700, color: fg, height: 1.0),
          ),
        ],
      ),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return _tvPill(
      context,
      label: label,
      child: _resolveGlyph(theme, scale),
      heightDu: 32,
      padDu: 8,
      radiusDu: 16,
      minWidthDu: 32,
      secondary: true,
    );
  }
}
