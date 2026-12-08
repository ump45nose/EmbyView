import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Horizontal row card archetypes from tv4 `proto.js` `layout()`.
enum EvTvRowCardKind {
  poster(baseRem: 11.0, aspectRatio: 2.0 / 3.0),
  landscape(baseRem: 17.0, aspectRatio: 16.0 / 9.0),
  episode(baseRem: 18.0, aspectRatio: 16.0 / 9.0),
  person(baseRem: 7.5, aspectRatio: 1.0);

  const EvTvRowCardKind({required this.baseRem, required this.aspectRatio});

  final double baseRem;
  final double aspectRatio;
}

/// Computes tv4-aligned horizontal row card metrics and hero height for any viewport size.
///
/// Mirrors `proto.js` `layout()` (`1rem = 24du`, `--g = 4.5rem`, `gap = 1.25rem`,
/// `--peek = 8.5rem`): fits `n` full cards plus a 1/4 peek of card `n + 1`.
@immutable
class EvTvRowCardLayout {
  const EvTvRowCardLayout._({
    required this.kind,
    required this.viewport,
    required this.rem,
    required this.gutter,
    required this.gap,
    required this.peek,
    required this.fullCount,
    required this.cardWidth,
    required this.cardHeight,
  });

  static const double remDu = 24.0;
  static const double gutterRem = 4.5;
  static const double gapRem = 1.25;
  static const double peekRem = 8.5;
  static const double minHeroRem = 22.0;

  static EvTvScale _scaleFor(Size viewport) => EvTvScale.fromViewport(viewport);

  /// Scaled `1rem` in logical pixels for [viewport].
  static double remForViewport(Size viewport) => _scaleFor(viewport).dp(remDu);

  /// Left/right horizontal row gutter (`4.5rem`) in logical pixels.
  static double gutterForViewport(Size viewport) => _scaleFor(viewport).dp(gutterRem * remDu);

  /// Next-row peek height (`8.5rem = 204du` at 1920x1080) in logical pixels.
  static double peekForViewport(Size viewport) => _scaleFor(viewport).dp(peekRem * remDu);

  /// Fixed first-screen hero height (`viewport.height - dp(204)`, floored at `22rem`).
  static double heroHeightForViewport(Size viewport) {
    final scale = _scaleFor(viewport);
    final h = scale.viewport.height;
    return math.max(scale.dp(minHeroRem * remDu), h - scale.dp(peekRem * remDu));
  }

  /// Computes horizontal row card width, height, count, gutter, and gap for [viewport].
  factory EvTvRowCardLayout.compute(Size viewport, EvTvRowCardKind kind) {
    final scale = _scaleFor(viewport);
    final w = scale.viewport.width;
    final h = scale.viewport.height;
    final rem = scale.dp(remDu);
    final gutter = scale.dp(gutterRem * remDu);
    final gap = scale.dp(gapRem * remDu);
    final peek = scale.dp(peekRem * remDu);
    final avail = math.max(1.0, w - gutter);
    final n = math.max(1, (avail / (kind.baseRem * rem + gap) - 0.25).round());
    final cardWidth = (avail - n * gap) / (n + 0.25);
    final cardHeight = cardWidth / kind.aspectRatio;
    return EvTvRowCardLayout._(
      kind: kind,
      viewport: Size(w, h),
      rem: rem,
      gutter: gutter,
      gap: gap,
      peek: peek,
      fullCount: n,
      cardWidth: cardWidth,
      cardHeight: cardHeight,
    );
  }

  factory EvTvRowCardLayout.of(EvTvScale scale, EvTvRowCardKind kind) =>
      EvTvRowCardLayout.compute(scale.viewport, kind);

  final EvTvRowCardKind kind;
  final Size viewport;
  final double rem;
  final double gutter;
  final double gap;
  final double peek;
  final int fullCount;
  final double cardWidth;
  final double cardHeight;

  double designWidthFor(EvTvScale scale) => cardWidth / scale.factor;
  double designHeightFor(EvTvScale scale) => cardHeight / scale.factor;
  double gapDuFor(EvTvScale scale) => gap / scale.factor;
}

/// Unified rectangular TV media card: Thumb (`320x180`), Poster (`200x300`), Episode (`320x180`).
class EvTvCard extends StatelessWidget {
  const EvTvCard.thumb({
    super.key, required this.artwork, this.title, this.subtitle, this.progress,
    this.tag, this.watched = false, this.showLabelsOnlyWhenFocused = false, this.fadeInArtwork = true,
    this.designWidth = 320, this.designHeight = 180, this.focusNode,
    this.autofocus = false, this.onSelect, this.onPlay, this.onFocusChange, this.onKeyEvent, this.onActivity,
  }) : episodeNumberLabel = null, _overrideFit = null, _aspectRatio = null;

  const EvTvCard.poster({
    super.key, required this.artwork, this.title, this.subtitle,
    this.watched = false, this.showLabelsOnlyWhenFocused = false, this.fadeInArtwork = true,
    this.designWidth = 200, this.designHeight = 300, this.focusNode,
    this.autofocus = false, this.onSelect, this.onPlay, this.onFocusChange, this.onKeyEvent, this.onActivity,
  }) : episodeNumberLabel = null, progress = null, tag = null,
       _overrideFit = null, _aspectRatio = designWidth / designHeight;

  const EvTvCard.episode({
    super.key, required ArtworkPlan still, required String this.title,
    this.episodeNumberLabel, this.subtitle, this.tag, this.watched = false, this.fadeInArtwork = true,
    this.progress, this.designWidth = 320, this.designHeight = 180, this.focusNode,
    this.autofocus = false, this.onSelect, this.onPlay, this.onFocusChange, this.onKeyEvent, this.onActivity,
  }) : artwork = still, showLabelsOnlyWhenFocused = false,
       _overrideFit = BoxFit.cover, _aspectRatio = null;

  final ArtworkPlan artwork;
  final String? title, episodeNumberLabel, subtitle, tag;
  final double? progress, _aspectRatio;
  final bool watched, showLabelsOnlyWhenFocused, fadeInArtwork, autofocus;
  final double designWidth, designHeight;
  final BoxFit? _overrideFit;
  final FocusNode? focusNode;
  final VoidCallback? onSelect, onPlay, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  Widget? _overlay(EvTheme theme, EvTvScale scale) {
    final hasTag = tag != null && tag!.isNotEmpty;
    if (!hasTag && !watched && progress == null) return null;
    return Stack(fit: StackFit.expand, children: [
      if (hasTag) Positioned(left: scale.dp(12), top: scale.dp(12), child: Container(
        height: scale.dp(36), padding: EdgeInsets.symmetric(horizontal: scale.dp(12)),
        decoration: BoxDecoration(color: const Color(0xFFF5F5F7), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          EvIcon(EvIcons.play, size: scale.type.icon(scale.type.aux), color: const Color(0xFF0B0B0D)), SizedBox(width: scale.dp(5)),
          Text(tag!, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: const Color(0xFF0B0B0D), height: 1.0)),
        ]),
      )),
      if (watched) Positioned(right: scale.dp(11), top: scale.dp(11), child: Container(
        width: scale.dp(32), height: scale.dp(32), alignment: Alignment.center,
        decoration: const BoxDecoration(color: Color.fromRGBO(0, 0, 0, 0.55), shape: BoxShape.circle),
        child: EvIcon(EvIcons.check, size: scale.type.marker(scale.type.aux), color: const Color(0xFFFFFFFF)),
      )),
      if (progress != null) Positioned(left: scale.dp(14), right: scale.dp(14), bottom: scale.dp(13), height: scale.dp(5), child: ClipRRect(
        borderRadius: BorderRadius.circular(scale.dp(3)),
        child: ColoredBox(color: const Color.fromRGBO(255, 255, 255, 0.30), child: Align(alignment: Alignment.centerLeft,
          child: FractionallySizedBox(widthFactor: progress!.clamp(0.0, 1.0), child: const ColoredBox(color: Color(0xFFFFFFFF))))),
      )),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final w = scale.dp(designWidth), h = scale.dp(designHeight), radius = BorderRadius.circular(scale.dp(14));
    final hasTitle = title != null && title!.isNotEmpty, hasEp = episodeNumberLabel != null && episodeNumberLabel!.isNotEmpty;
    final hasSub = subtitle != null && subtitle!.isNotEmpty;

    return EvTvFocusable(
      kind: EvTvFocusKind.card, focusNode: focusNode, autofocus: autofocus,
      onSelect: onSelect, onPlay: onPlay, onFocusChange: onFocusChange, onKeyEvent: onKeyEvent, onActivity: onActivity,
      semanticLabel: hasEp && hasTitle ? '$episodeNumberLabel $title' : title,
      builder: (_, focused) {
        final showText = !showLabelsOnlyWhenFocused || focused;
        final titleStyle = theme.bodyStyle(scale.type.body, fontWeight: focused ? FontWeight.w600 : FontWeight.w500, color: focused ? theme.ink : theme.ink2, height: 1.15);
        Widget? labels;
        if (hasTitle || hasSub) {
          final col = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (hasTitle) ...[
              SizedBox(height: scale.dp(8)),
              hasEp
                  ? Text.rich(TextSpan(children: [
                      TextSpan(text: '$episodeNumberLabel  ', style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: theme.ink3, height: 1.15)),
                      TextSpan(text: title, style: titleStyle),
                    ]), maxLines: 1, overflow: TextOverflow.ellipsis)
                  : Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
            ],
            if (hasSub) ...[
              SizedBox(height: scale.dp(2)),
              Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: theme.ink3, height: 1.15)),
            ],
          ]);
          labels = showLabelsOnlyWhenFocused ? EvTvVisibilityFade(visible: showText, child: col) : col;
        }
        return SizedBox(
          width: w,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: w, height: h,
              decoration: BoxDecoration(color: theme.cardBg, borderRadius: radius, boxShadow: focused ? tokens.focusRing(scale) : null),
              child: EvTvArtwork(
                plan: artwork, width: w, height: h, designWidth: designWidth, aspectRatio: _aspectRatio,
                borderRadius: radius, overrideFit: _overrideFit, showFallbackTitle: showLabelsOnlyWhenFocused || !hasTitle,
                fadeIn: fadeInArtwork, overlay: _overlay(theme, scale),
              ),
            ),
            ?labels,
          ]),
        );
      },
    );
  }
}

/// Circular Person card (`140x140` du) mirroring `.card.person`.
class EvTvPersonCard extends StatelessWidget {
  const EvTvPersonCard({
    super.key, required this.name, this.role, this.avatar, this.designDiameter = 140,
    this.focusNode, this.autofocus = false, this.onSelect, this.onFocusChange, this.onKeyEvent, this.onActivity,
  });

  final String name;
  final String? role;
  final ArtworkRef? avatar;
  final double designDiameter;
  final FocusNode? focusNode;
  final bool autofocus;
  final VoidCallback? onSelect, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), d = scale.dp(designDiameter);
    final initial = name.trim().isNotEmpty ? name.trim().characters.first.toUpperCase() : '?';
    return EvTvFocusable(
      kind: EvTvFocusKind.card, focusNode: focusNode, autofocus: autofocus,
      onSelect: onSelect, onFocusChange: onFocusChange, onKeyEvent: onKeyEvent, onActivity: onActivity, semanticLabel: name,
      builder: (_, focused) => SizedBox(
        width: d,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: d, height: d,
            decoration: BoxDecoration(color: theme.cardBg, shape: BoxShape.circle, boxShadow: focused ? tokens.focusRing(scale) : null),
            child: ClipOval(child: avatar != null
                ? EvTvArtwork.ref(source: avatar, width: d, height: d, designWidth: designDiameter)
                : Center(child: Text(initial, style: theme.displayStyle(scale.display(48), color: theme.ink3)))),
          ),
          SizedBox(height: scale.dp(8)),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
            style: theme.bodyStyle(scale.type.aux, fontWeight: focused ? FontWeight.w600 : FontWeight.w500, color: focused ? theme.ink : theme.ink2, height: 1.1)),
          if (role != null && role!.isNotEmpty) ...[
            SizedBox(height: scale.dp(2)),
            Text(role!, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: theme.bodyStyle(scale.type.aux, color: theme.ink3, height: 1.1)),
          ],
        ]),
      ),
    );
  }
}
