import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_edge_stop_group.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Option descriptor for [EvTvSegmented].
@immutable
class EvTvSegmentOption<T> {
  const EvTvSegmentOption({
    required this.value,
    required this.label,
    this.icon,
    this.key,
    this.enabled = true,
  });

  final T value;
  final String label;
  final EvIconData? icon;
  final Key? key;
  final bool enabled;
}

/// Horizontal segmented control mirroring `.seg` / `.lseg` in tv4.
///
/// Stops at left/right boundaries (returning [KeyEventResult.handled] without
/// leaking direction keys to outer [Focus] widgets) and exposes [onExitUp] /
/// [onExitDown] for vertical focus handoff.
class EvTvSegmented<T> extends StatelessWidget {
  const EvTvSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.expand = false,
    this.autofocus = false,
    this.focusNodes,
    this.onExitUp,
    this.onExitDown,
    this.onActivity,
  });

  final List<EvTvSegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool expand;
  final bool autofocus;
  final List<FocusNode>? focusNodes;
  final VoidCallback? onExitUp;
  final VoidCallback? onExitDown;
  final VoidCallback? onActivity;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final selectedIdx = options.indexWhere((o) => o.value == value);
    final initialIdx = selectedIdx >= 0 ? selectedIdx : 0;

    return Container(
      padding: EdgeInsets.all(scale.dp(4)),
      decoration: BoxDecoration(
        color: theme.fill2,
        borderRadius: BorderRadius.circular(scale.dp(14)),
        border: Border.all(
          color: theme.line,
          width: math.max(1.0, scale.dp(1)),
        ),
      ),
      child: EvTvEdgeStopGroup(
        itemCount: options.length,
        focusNodes: focusNodes,
        initialFocusIndex: initialIdx,
        spacingDu: 4.0,
        expandItems: expand,
        onExitUp: onExitUp,
        onExitDown: onExitDown,
        onActivity: onActivity,
        itemBuilder: (ctx, i, node) {
          final opt = options[i];
          final selected = opt.value == value;
          return EvTvFocusable(
            key: opt.key,
            kind: EvTvFocusKind.tab,
            focusNode: node,
            autofocus: autofocus && i == initialIdx,
            canRequestFocus: opt.enabled,
            enableScale: false,
            onSelect: opt.enabled ? () => onChanged(opt.value) : null,
            onActivity: onActivity,
            semanticLabel: opt.label,
            builder: (_, focused) {
              final alpha = opt.enabled ? 1.0 : 0.40;
              final rawBg = focused
                  ? tokens.focusBg
                  : (selected ? tokens.activeBg : const Color(0x00000000));
              final rawFg = focused
                  ? tokens.focusFg
                  : (selected ? tokens.activeFg : tokens.inkMuted);
              final bg = alpha < 1.0
                  ? rawBg.withValues(alpha: rawBg.a * alpha)
                  : rawBg;
              final fg = alpha < 1.0
                  ? rawFg.withValues(alpha: rawFg.a * alpha)
                  : rawFg;

              return AnimatedContainer(
                duration: EvDurations.fast,
                curve: EvCurves.out,
                constraints: BoxConstraints(minHeight: scale.dp(48)),
                padding: EdgeInsets.symmetric(
                  horizontal: scale.dp(18),
                  vertical: scale.dp(8),
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(scale.dp(10)),
                  boxShadow: focused ? tokens.focusRing(scale) : null,
                ),
                child: Row(
                  mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (opt.icon != null) ...[
                      EvIcon(opt.icon!, size: scale.type.icon(scale.type.body), color: fg),
                      SizedBox(width: scale.dp(8)),
                    ],
                    Text(
                      opt.label,
                      maxLines: 1,
                      softWrap: false,
                      style: theme.bodyStyle(
                        scale.type.body,
                        fontWeight: (focused || selected)
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fg,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
