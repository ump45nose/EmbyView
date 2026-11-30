import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

/// Player toast pill displayed near the top center of the player surface.
class EvPlayerToast extends StatelessWidget {
  const EvPlayerToast({
    super.key,
    required this.visible,
    required this.message,
    this.icon,
    this.iconColor,
  });

  final bool visible;
  final String message;
  final EvIconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final pal = EvPanelPalette.of(theme);
    final isPaper = pal.isPaper;
    final fgColor = pal.ink;
    final resolvedIconColor = iconColor ??
        (icon == EvIcons.ok
            ? (isPaper ? const Color(0xFF5F7346) : const Color(0xFF7BE0A5))
            : (isPaper ? pal.ink : const Color(0xD9FFFFFF)));
    final pillRadius = BorderRadius.circular(999);

    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: pillRadius,
        boxShadow: pal.softShadow(scale),
      ),
      child: ClipRRect(
        borderRadius: pillRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: pal.blurSigma, sigmaY: pal.blurSigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isPaper ? pal.glassBg : const Color(0x7528282E),
              borderRadius: pillRadius,
              border: Border.all(
                color: pal.glassBorder,
                width: 1,
              ),
            ),
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                if (!isPaper)
                  const Positioned(left: 16, right: 16, top: 0, height: 1, child: ColoredBox(color: Color(0x24FFFFFF))),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: scale.rem(1.0), vertical: scale.rem(0.5625)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        EvIcon(icon!, size: scale.rem(1.0625), color: resolvedIconColor, forcePaper: false),
                        SizedBox(width: scale.rem(0.5)),
                      ],
                      Flexible(
                        child: Text(
                          message, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                          style: theme.bodyStyle(scale.rem(0.875), fontWeight: FontWeight.w500, color: fgColor),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: scale.rem(5.5)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: math.max(0.0, scale.size.width - scale.gutter * 2)),
            child: AnimatedOpacity(
              opacity: visible ? 1.0 : 0.0, duration: const Duration(milliseconds: 260), curve: EvCurves.soft,
              child: AnimatedContainer(
                key: const Key('ev_player_toast'),
                duration: const Duration(milliseconds: 260), curve: const Cubic(0.2, 0.8, 0.2, 1.0),
                transform: visible
                    ? Matrix4.identity()
                    : (Matrix4.translationValues(0.0, -scale.rem(0.5), 0.0)
                        ..multiply(Matrix4.diagonal3Values(0.96, 0.96, 1.0))),
                transformAlignment: Alignment.center,
                child: surface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
