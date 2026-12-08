import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

enum EvTvButtonVariant { primary, secondary, icon }

/// TV pill / icon action button mirroring `.btn`, `.btn.pri`, `.btn.ico`, `.btn.fo`.
class EvTvButton extends StatelessWidget {
  const EvTvButton.primary({
    super.key, this.icon, required String this.label, this.secondaryLabel, this.progress,
    this.heightDu = 60.0, this.useLabelSize = false,
    this.focusNode, this.autofocus = false, this.onPressed, this.onFocusChange, this.onKeyEvent, this.onActivity,
  }) : variant = EvTvButtonVariant.primary, focusCaption = null;

  const EvTvButton.secondary({
    super.key, this.icon, required String this.label, this.secondaryLabel,
    this.heightDu = 60.0, this.useLabelSize = false,
    this.focusNode, this.autofocus = false, this.onPressed, this.onFocusChange, this.onKeyEvent, this.onActivity,
  }) : variant = EvTvButtonVariant.secondary, progress = null, focusCaption = null;

  const EvTvButton.icon({
    super.key, required EvIconData this.icon, this.focusCaption,
    this.heightDu = 60.0,
    this.focusNode, this.autofocus = false, this.onPressed, this.onFocusChange, this.onKeyEvent, this.onActivity,
  }) : variant = EvTvButtonVariant.icon, label = null, secondaryLabel = null, progress = null, useLabelSize = false;

  final EvTvButtonVariant variant;
  final EvIconData? icon;
  final String? label, secondaryLabel, focusCaption;
  final double? progress;
  final double heightDu;
  final bool useLabelSize;
  final FocusNode? focusNode;
  final bool autofocus;
  final VoidCallback? onPressed, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), enabled = onPressed != null;
    final isPrimary = variant == EvTvButtonVariant.primary, isIcon = variant == EvTvButtonVariant.icon;
    final h = scale.dp(heightDu);
    final labelSize = useLabelSize ? scale.type.label : scale.type.body;
    final secondarySize = useLabelSize ? scale.type.body : scale.type.aux;
    final iconSize = isIcon ? scale.type.iconButton(h) : scale.type.icon(labelSize);

    return EvTvFocusable(
      kind: EvTvFocusKind.button, focusNode: focusNode, autofocus: autofocus, canRequestFocus: enabled,
      onSelect: onPressed, onFocusChange: onFocusChange, onKeyEvent: onKeyEvent, onActivity: onActivity, semanticLabel: label ?? focusCaption,
      builder: (_, focused) {
        final inverted = isPrimary || focused;
        final alpha = enabled ? 1.0 : 0.45;
        final rawBg = focused
            ? tokens.focusBg
            : (isPrimary ? (theme.isPaper ? tokens.accent : tokens.focusBg) : theme.fill2);
        final rawFg = focused
            ? tokens.focusFg
            : (isPrimary ? (theme.isPaper ? const Color(0xFFFAF9F5) : tokens.focusFg) : theme.ink);
        final bg = alpha < 1.0 ? rawBg.withValues(alpha: rawBg.a * alpha) : rawBg;
        final fg = alpha < 1.0 ? rawFg.withValues(alpha: rawFg.a * alpha) : rawFg;
        final rawBorder = inverted ? null : (theme.isPaper ? const Color(0xFFE2DFD3) : const Color.fromRGBO(255, 255, 255, 0.08));
        final border = rawBorder != null && alpha < 1.0 ? rawBorder.withValues(alpha: rawBorder.a * alpha) : rawBorder;
        final pill = AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: h, width: isIcon ? h : null,
          padding: isIcon ? EdgeInsets.zero : EdgeInsets.symmetric(horizontal: scale.dp(useLabelSize ? 30 : 18)),
          decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(999),
            border: border != null ? Border.all(color: border, width: math.max(1.0, scale.dp(1))) : null,
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Stack(alignment: Alignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
              if (icon != null) EvIcon(icon!, size: iconSize, color: fg),
              if (icon != null && label != null) SizedBox(width: scale.dp(useLabelSize ? 10 : 9)),
              if (label != null)
                Flexible(
                  child: Text(label!, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(labelSize, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
                ),
              if (secondaryLabel != null && secondaryLabel!.isNotEmpty) ...[
                SizedBox(width: scale.dp(8)),
                Text(secondaryLabel!, maxLines: 1, softWrap: false,
                  style: theme.bodyStyle(secondarySize, fontWeight: FontWeight.w500, color: fg.withValues(alpha: fg.a * 0.66), height: 1.0)),
              ],
            ]),
            if (isPrimary && progress != null && !isIcon)
              Positioned(
                key: const Key('ev_tv_button_progress'),
                left: 0, right: 0, bottom: scale.dp(7), height: scale.dp(4),
                child: ClipRRect(borderRadius: BorderRadius.circular(scale.dp(2)), child: ColoredBox(
                  key: const Key('ev_tv_button_progress_track'),
                  color: theme.isPaper ? fg.withValues(alpha: 0.26) : const Color(0x28000000),
                  child: Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(
                    widthFactor: progress!.clamp(0.0, 1.0),
                    child: ColoredBox(key: const Key('ev_tv_button_progress_fill'), color: theme.priFg.withValues(alpha: 0.78)),
                  )),
                )),
              ),
          ]),
        );
        if (!isIcon || focusCaption == null || focusCaption!.isEmpty) return pill;
        final capHeight = scale.type.aux * 1.3;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          pill, SizedBox(height: scale.dp(8)),
          SizedBox(
            height: capHeight,
            child: EvTvVisibilityFade(
              visible: focused,
              child: Text(focusCaption!, maxLines: 1, softWrap: false,
                style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: theme.ink2)),
            ),
          ),
        ]);
      },
    );
  }
}
