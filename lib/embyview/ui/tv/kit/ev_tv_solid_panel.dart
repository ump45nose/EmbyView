import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Placement side for [EvTvSolidPanel], controlling corner radius per tv4
/// `.panel` (left/right), `.pdrawer` (top), `.ppop` (bottom), and modal cards.
enum EvTvPanelSide { left, right, top, bottom, center }

/// High-opacity solid TV overlay surface with zero real-time blur.
///
/// Always uses [EvTvTokens.solid] so hardware pass-through video surfaces
/// (e.g. Sony X90L `SIDEBAND`) never pay GPU blur cost or flash black.
class EvTvSolidPanel extends StatelessWidget {
  const EvTvSolidPanel({
    super.key,
    required this.side,
    required this.child,
    this.padding,
    this.width,
    this.height,
    this.constraints,
    this.borderRadius,
    this.clipBehavior = Clip.antiAlias,
  });

  final EvTvPanelSide side;
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final BorderRadiusGeometry? borderRadius;
  final Clip clipBehavior;

  static BorderRadius radiusForSide(EvTvPanelSide side, EvTvScale scale) =>
      switch (side) {
        EvTvPanelSide.left ||
        EvTvPanelSide.right =>
          BorderRadius.circular(scale.dp(28)),
        EvTvPanelSide.top => BorderRadius.circular(scale.dp(20)),
        EvTvPanelSide.bottom => BorderRadius.circular(scale.dp(16)),
        EvTvPanelSide.center => BorderRadius.circular(scale.dp(24)),
      };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final resolvedRadius = borderRadius ?? radiusForSide(side, scale);
    final borderColor = tokens.isPaper
        ? theme.line
        : tokens.ink.withValues(alpha: 0.08);
    final shadowColor = tokens.isPaper
        ? const Color.fromRGBO(20, 20, 19, 0.14)
        : const Color.fromRGBO(0, 0, 0, 0.42);

    return Container(
      width: width,
      height: height,
      constraints: constraints,
      padding: padding,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: tokens.solid,
        borderRadius: resolvedRadius,
        border: Border.all(
          color: borderColor,
          width: math.max(1.0, scale.dp(1)),
        ),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            offset: Offset(0, scale.dp(12)),
            blurRadius: scale.dp(32),
          ),
        ],
      ),
      child: DefaultTextStyle.merge(
        style: theme.bodyStyle(scale.type.body, color: tokens.ink),
        child: child,
      ),
    );
  }
}
