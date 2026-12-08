import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Full-row rounded focusable list item mirroring `.prow` / `.trk` in tv4.
///
/// Renders a single rounded (`dp(14)`) focus frame across the entire row. The
/// selected check mark is driven strictly by [selected] and stays independent
/// of focus state.
class EvTvRowTile extends StatelessWidget {
  const EvTvRowTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.icon,
    this.valueText,
    this.trailing,
    this.selected = false,
    this.showCheckWhenSelected = true,
    this.enabled = true,
    this.focusNode,
    this.autofocus = false,
    this.minHeightDu = 64.0,
    this.onPressed,
    this.onFocusChange,
    this.onKeyEvent,
    this.onActivity,
    this.semanticLabel,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final EvIconData? icon;
  final String? valueText;
  final Widget? trailing;
  final bool selected;
  final bool showCheckWhenSelected;
  final bool enabled;
  final FocusNode? focusNode;
  final bool autofocus;
  final double minHeightDu;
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
    final interactive = enabled && onPressed != null;

    return EvTvFocusable(
      kind: EvTvFocusKind.button,
      focusNode: focusNode,
      autofocus: autofocus,
      canRequestFocus: interactive,
      enableScale: false,
      onSelect: interactive ? onPressed : null,
      onFocusChange: onFocusChange,
      onKeyEvent: onKeyEvent,
      onActivity: onActivity,
      semanticLabel: semanticLabel ?? title,
      builder: (_, focused) {
        final alpha = enabled ? 1.0 : 0.45;
        final rawBg = focused
            ? tokens.focusBg
            : (selected ? tokens.activeBg : const Color(0x00000000));
        final rawFg = focused
            ? tokens.focusFg
            : (selected ? tokens.activeFg : tokens.ink);
        final rawSub = focused
            ? tokens.focusFg.withValues(alpha: 0.78)
            : (selected
                  ? tokens.activeFg.withValues(alpha: 0.78)
                  : tokens.inkMuted);
        final rawCheck = focused
            ? tokens.focusFg
            : (tokens.isPaper ? tokens.activeFg : tokens.accent);

        final bg = alpha < 1.0 ? rawBg.withValues(alpha: rawBg.a * alpha) : rawBg;
        final fg = alpha < 1.0 ? rawFg.withValues(alpha: rawFg.a * alpha) : rawFg;
        final sub = alpha < 1.0 ? rawSub.withValues(alpha: rawSub.a * alpha) : rawSub;
        final checkColor = alpha < 1.0
            ? rawCheck.withValues(alpha: rawCheck.a * alpha)
            : rawCheck;

        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          constraints: BoxConstraints(minHeight: scale.dp(minHeightDu)),
          padding: EdgeInsets.symmetric(
            horizontal: scale.dp(18),
            vertical: scale.dp(12),
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(scale.dp(14)),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                SizedBox(width: scale.dp(14)),
              ] else if (icon != null) ...[
                EvIcon(icon!, size: scale.type.icon(scale.type.label), color: fg),
                SizedBox(width: scale.dp(14)),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        scale.type.label,
                        fontWeight: (focused || selected)
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fg,
                        height: 1.15,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      SizedBox(height: scale.dp(4)),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          scale.type.aux,
                          color: sub,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (valueText != null && valueText!.isNotEmpty) ...[
                SizedBox(width: scale.dp(14)),
                Text(
                  valueText!,
                  maxLines: 1,
                  softWrap: false,
                  style: theme
                      .bodyStyle(scale.type.body, color: sub, height: 1.0)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
              if (trailing != null) ...[
                SizedBox(width: scale.dp(12)),
                trailing!,
              ],
              if (selected && showCheckWhenSelected) ...[
                SizedBox(width: scale.dp(12)),
                EvIcon(
                  EvIcons.check,
                  key: const Key('ev_tv_row_tile_check'),
                  size: scale.type.marker(scale.type.label),
                  color: checkColor,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
