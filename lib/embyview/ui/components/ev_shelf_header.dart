import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/components/ev_component_glyphs.dart';
import 'package:moonfin/embyview/ui/theme/ev_controls.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Shared shelf header (`.row h2`):
/// Serif/display title + optional muted subtitle or green `+N` new badge on the
/// left; horizontal position slider + always-visible 「查看全部」 action aligned
/// on the same baseline/row on the right.
class EvShelfHeader extends StatelessWidget {
  const EvShelfHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.newBadge,
    this.sliderOffset = 0.0,
    this.sliderFraction,
    this.showAllLabel = '查看全部',
    this.onShowAll,
    this.showAllFocusNode,
  });

  final String title;
  final String? subtitle;

  /// Green badge text such as `'+3 新'`.
  final String? newBadge;

  /// Normalized start position of the slider thumb in `[0.0, 1.0]`.
  final double sliderOffset;

  /// Normalized width of the visible window in `(0.0, 1.0]`. When null, the
  /// position slider is omitted.
  final double? sliderFraction;

  final String showAllLabel;
  final VoidCallback? onShowAll;
  final FocusNode? showAllFocusNode;

  static const Color newBadgeCinema = Color(0xFF30D158);
  static const Color newBadgePaper = Color(0xFF4B8A3A);

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);

    final titleSize = s.isBig ? s.fontTitle : s.font(1.375);
    final titleStyle = t.isPaper
        ? t.serifStyle(titleSize, fontWeight: FontWeight.w500, color: t.ink)
        : t.shelfStyle(titleSize, color: t.ink);

    final hasSlider = sliderFraction != null && sliderFraction! > 0;
    final thumbFrac = (sliderFraction ?? 0.35).clamp(0.08, 1.0);
    final thumbStart = sliderOffset.clamp(0.0, (1.0 - thumbFrac).clamp(0.0, 1.0));

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.hasBoundedWidth && constraints.maxWidth > 0
            ? constraints.maxWidth
            : s.size.width;
        final sliderW = hasSlider
            ? (maxW * 0.25).clamp(s.rem(4.0), s.rem(s.isBig ? 14.0 : 24.0))
            : 0.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                    ),
                    if (newBadge != null && newBadge!.isNotEmpty) ...[
                      SizedBox(width: s.rem(0.625)),
                      Text(
                        newBadge!,
                        maxLines: 1,
                        softWrap: false,
                        style: t.bodyStyle(
                          s.fontAux,
                          fontWeight: FontWeight.w600,
                          color: t.isPaper ? newBadgePaper : newBadgeCinema,
                        ),
                      ),
                    ],
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      SizedBox(width: s.rem(0.625)),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        softWrap: false,
                        style: t.bodyStyle(s.fontAux, color: t.ink3),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (hasSlider || showAllLabel.isNotEmpty)
              SizedBox(width: s.rem(1.0)),
            if (hasSlider)
              EvShelfHeaderSlider(
                key: const ValueKey('ev_shelf_header_slider'),
                width: sliderW,
                offset: thumbStart,
                fraction: thumbFrac,
              ),
            if (hasSlider && showAllLabel.isNotEmpty) SizedBox(width: s.rem(0.5)),
            if (showAllLabel.isNotEmpty)
              _EvShelfMoreButton(
                key: const ValueKey('ev_shelf_more'),
                label: showAllLabel,
                onPressed: onShowAll,
                focusNode: showAllFocusNode,
              ),
          ],
        );
      },
    );
  }
}

class EvShelfHeaderSlider extends StatelessWidget {
  const EvShelfHeaderSlider({
    super.key,
    required this.width,
    required this.offset,
    required this.fraction,
  });

  final double width;
  final double offset;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final thumbFrac = fraction.clamp(0.08, 1.0);
    final thumbStart = offset.clamp(0.0, (1.0 - thumbFrac).clamp(0.0, 1.0));
    return Container(
      width: width,
      height: 4,
      decoration: BoxDecoration(
        color: t.fill2,
        borderRadius: BorderRadius.circular(99),
      ),
      child: LayoutBuilder(
        builder: (_, sliderConstraints) {
          final w = sliderConstraints.maxWidth;
          return Stack(
            children: [
              Positioned(
                left: w * thumbStart,
                top: 0,
                bottom: 0,
                width: w * thumbFrac,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.ink2,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EvShelfMoreButton extends StatelessWidget {
  const _EvShelfMoreButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.focusNode,
  });

  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final focus = evComponentFocusColors(t);

    return EvInteractive(
      label: label,
      focusNode: focusNode,
      onTap: onPressed,
      builder: (_, hovered, focused) {
        final bg = focused
            ? focus.bg
            : (hovered ? t.fill : evTransparent);
        final fg = focused
            ? focus.fg
            : (hovered ? t.ink : t.ink3);
        return Container(
          height: s.tapHeight(s.isBig ? 1.75 : 2.0),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.75)),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: t.bodyStyle(
              s.isBig ? s.fontAux : s.font(0.875),
              fontWeight: FontWeight.w500,
              color: fg,
            ),
          ),
        );
      },
    );
  }
}
