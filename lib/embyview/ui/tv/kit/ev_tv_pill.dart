import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// TV pill button / selectable chip mirroring `.cb` and `.lchip` in tv4.
///
/// Focus and selected colors come exclusively from [EvTvTokens]. Width adapts
/// to content without truncating labels (e.g. `0.75×`).
class EvTvPill extends StatelessWidget {
  const EvTvPill({
    super.key,
    required this.label,
    this.icon,
    this.trailing,
    this.selected = false,
    this.accent = false,
    this.focusNode,
    this.autofocus = false,
    this.enableScale = true,
    this.minHeightDu = 56.0,
    this.horizontalPaddingDu = 22.0,
    this.onPressed,
    this.onFocusChange,
    this.onKeyEvent,
    this.onActivity,
    this.semanticLabel,
  });

  final String label;
  final EvIconData? icon;
  final Widget? trailing;
  final bool selected;
  final bool accent;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enableScale;
  final double minHeightDu;
  final double horizontalPaddingDu;
  final VoidCallback? onPressed;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;
  final VoidCallback? onActivity;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final enabled = onPressed != null;

    return EvTvFocusable(
      kind: EvTvFocusKind.button,
      focusNode: focusNode,
      autofocus: autofocus,
      canRequestFocus: enabled,
      enableScale: enableScale,
      onSelect: onPressed,
      onFocusChange: onFocusChange,
      onKeyEvent: onKeyEvent,
      onActivity: onActivity,
      semanticLabel: semanticLabel ?? label,
      builder: (_, focused) {
        final alpha = enabled ? 1.0 : 0.45;
        final rawBg = focused
            ? tokens.focusBg
            : (selected ? tokens.activeBg : theme.fill2);
        final rawFg = focused
            ? tokens.focusFg
            : (selected ? tokens.activeFg : (accent ? tokens.accent : tokens.ink));
        final bg = alpha < 1.0 ? rawBg.withValues(alpha: rawBg.a * alpha) : rawBg;
        final fg = alpha < 1.0 ? rawFg.withValues(alpha: rawFg.a * alpha) : rawFg;

        final Border? border;
        if (focused) {
          border = null;
        } else if (selected) {
          border = tokens.isPaper
              ? null
              : Border.all(
                  color: tokens.ink.withValues(alpha: 0.18 * alpha),
                  width: math.max(1.0, scale.dp(1)),
                );
        } else {
          border = Border.all(
            color: theme.line.withValues(alpha: theme.line.a * alpha),
            width: math.max(1.0, scale.dp(1)),
          );
        }

        final textStyle = theme
            .bodyStyle(
              scale.type.label,
              fontWeight: (focused || selected) ? FontWeight.w600 : FontWeight.w500,
              color: fg,
              height: 1.0,
            )
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          constraints: BoxConstraints(minHeight: scale.dp(minHeightDu)),
          padding: EdgeInsets.symmetric(
            horizontal: scale.dp(horizontalPaddingDu),
            vertical: scale.dp(8),
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: border,
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                EvIcon(icon!, size: scale.type.icon(scale.type.label), color: fg),
                SizedBox(width: scale.dp(10)),
              ],
              Text(label, maxLines: 1, softWrap: false, style: textStyle),
              if (trailing != null) ...[
                SizedBox(width: scale.dp(10)),
                DefaultTextStyle.merge(
                  style: theme.bodyStyle(
                    scale.type.aux,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    height: 1.0,
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(color: fg, size: scale.type.marker(scale.type.label)),
                    child: trailing!,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
