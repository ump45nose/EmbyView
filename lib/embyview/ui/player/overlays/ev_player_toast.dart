import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Player toast pill: top-centered by default, or positioned above the learning
/// subtitle (`bottomOffset != null`) in foreign-language learning mode.
class EvPlayerToast extends StatelessWidget {
  const EvPlayerToast({
    super.key,
    required this.visible,
    required this.message,
    this.icon,
    this.iconColor,
    this.actionLabel,
    this.onAction,
    this.bottomOffset,
  });

  final bool visible;
  final String message;
  final EvIconData? icon;
  final Color? iconColor;

  /// Optional single action (e.g. 撤销); only then does the toast take taps.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// When non-null, positions the toast above the bottom subtitle area instead of top.
  final double? bottomOffset;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final isPaper = theme.isPaper;
    final fgColor = isPaper ? const Color(0xFF141413) : const Color(0xFFF5F5F7);
    final resolvedIconColor = iconColor ??
        (icon == EvIcons.ok
            ? (isPaper ? const Color(0xFF5F7346) : const Color(0xFF7BE0A5))
            : (isPaper ? const Color(0xFF141413) : const Color(0xD9FFFFFF)));
    final pillRadius = BorderRadius.circular(999);

    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: pillRadius,
        boxShadow: [BoxShadow(offset: Offset(0, scale.rem(0.5)), blurRadius: scale.rem(2.0), color: Color.fromRGBO(0, 0, 0, isPaper ? 0.22 : 0.28))],
      ),
      child: ClipRRect(
        borderRadius: pillRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: isPaper ? 20 : 30, sigmaY: isPaper ? 20 : 30),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isPaper ? const Color(0xEBFAF9F5) : const Color(0x7528282E),
              borderRadius: pillRadius,
              border: Border.all(
                color: isPaper ? const Color(0x14141413) : const Color(0x14FFFFFF),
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
                        EvIcon(icon!, size: scale.rem(1.0625), color: resolvedIconColor),
                        SizedBox(width: scale.rem(0.5)),
                      ],
                      Flexible(
                        child: Text(
                          message, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                          style: theme.bodyStyle(scale.rem(0.875), fontWeight: FontWeight.w500, color: fgColor),
                        ),
                      ),
                      if (actionLabel != null && onAction != null) ...[
                        SizedBox(width: scale.rem(0.75)),
                        GestureDetector(
                          key: const Key('ev_player_toast_action'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onAction,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Text(
                              actionLabel!,
                              style: theme.bodyStyle(
                                scale.rem(0.875),
                                fontWeight: FontWeight.w700,
                                color: isPaper ? const Color(0xFFB5532F) : const Color(0xFF8AB4FF),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final isBottom = bottomOffset != null;
    return IgnorePointer(
      ignoring: !visible || actionLabel == null || onAction == null,
      child: Align(
        alignment: isBottom ? Alignment.bottomCenter : Alignment.topCenter,
        child: Padding(
          padding: isBottom
              ? EdgeInsets.only(bottom: bottomOffset!)
              : EdgeInsets.only(top: scale.rem(5.5)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: math.max(0.0, scale.size.width - scale.gutter * 2)),
            child: AnimatedOpacity(
              opacity: visible ? 1.0 : 0.0, duration: const Duration(milliseconds: 260), curve: EvCurves.soft,
              child: AnimatedContainer(
                key: const Key('ev_player_toast'),
                duration: const Duration(milliseconds: 260), curve: const Cubic(0.2, 0.8, 0.2, 1.0),
                transform: visible
                    ? Matrix4.identity()
                    : (Matrix4.translationValues(0.0, isBottom ? scale.rem(0.6) : -scale.rem(0.5), 0.0)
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
