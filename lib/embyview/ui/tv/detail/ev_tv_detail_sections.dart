import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

String formatTvSeasonLabel(SeasonSummary season, int index) {
  if (season.number != null) return season.number == 0 ? '特别篇' : '第 ${season.number} 季';
  final name = season.name.trim();
  if (name.isEmpty) return '第 ${index + 1} 季';
  final m = RegExp(r'^Season\s+(\d+)$', caseSensitive: false).firstMatch(name);
  if (m != null) return '第 ${m.group(1)} 季';
  return name.toLowerCase() == 'specials' ? '特别篇' : name;
}

/// Full-screen detail backdrop with Cinema & Paper gradient scrims matching `tv.html`.
class EvTvDetailBackdrop extends StatelessWidget {
  const EvTvDetailBackdrop({super.key, required this.plan});
  final ArtworkPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), bg = theme.bg, p = theme.isPaper;
    return RepaintBoundary(child: Stack(fit: StackFit.expand, children: [
      ColoredBox(color: bg),
      if (plan.layers.isNotEmpty) EvTvArtwork(key: const Key('ev_tv_detail_backdrop'), plan: plan, designWidth: 1920, overrideFit: BoxFit.cover, showFallbackTitle: false, deferDuringFastScroll: false),
      DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, stops: p ? const [0.0, 0.30, 0.64] : const [0.0, 0.28, 0.62], colors: [bg.withValues(alpha: p ? 0.96 : 0.92), bg.withValues(alpha: p ? 0.82 : 0.70), bg.withValues(alpha: 0.0)]))),
      DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: const [0.0, 0.30, 0.62], colors: [bg, bg.withValues(alpha: 0.90), bg.withValues(alpha: 0.0)]))),
    ]));
  }
}

/// ClearLogo (or display title fallback) + meta line + genuine media spec chips.
class EvTvDetailTitleAndMeta extends StatelessWidget {
  const EvTvDetailTitleAndMeta({
    super.key, required this.detail, required this.compact,
    this.seasonsCount = 0, this.totalEpisodes, this.quality, this.activeVersion,
  });

  final MediaDetail detail;
  final bool compact;
  final int seasonsCount;
  final int? totalEpisodes;
  final MediaQuality? quality;
  final MediaVersion? activeVersion;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), card = detail.card;
    final genreText = evTvDisplayGenres(card.genres);
    final runtime = card.kind != MediaKind.series && card.duration != null ? evTvFormatDuration(card.duration!) : '';
    final scoreColor = evTvScoreColor(theme), metaStyle = theme.bodyStyle(scale.bodyFont(22), color: theme.ink2);
    final chips = evTvSpecChips(
      card, qualityOverride: activeVersion?.toQuality() ?? quality,
      seasonsCount: seasonsCount, totalEpisodes: totalEpisodes ?? detail.episodeCount, includeRating: true,
    );

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      EvTvLogoOrTitle(
        logo: card.art.logo, title: card.title, titleKey: const Key('ev_tv_detail_title'),
        maxWidthDu: 560, maxHeightDu: compact ? 110 : 150, animateConstraints: true,
        titleStyle: theme.displayStyle(scale.displayFont(compact ? 42 : 54), color: theme.ink, height: 1.08),
      ),
      SizedBox(height: scale.dp(compact ? 16 : 22)),
      Wrap(
        key: const Key('ev_tv_detail_meta'), spacing: scale.dp(18), runSpacing: scale.dp(10), crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (card.score != null && card.score! > 0) Row(mainAxisSize: MainAxisSize.min, children: [
            EvIcon(EvIcons.star, size: scale.dp(21), color: scoreColor), SizedBox(width: scale.dp(5)),
            Text(card.score!.toStringAsFixed(1), style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w700, color: scoreColor)),
          ]),
          if (card.year != null) Text('${card.year}', style: metaStyle),
          if (genreText.isNotEmpty) Text(genreText, style: metaStyle),
          if (runtime.isNotEmpty) Text(runtime, style: metaStyle),
          for (final chip in chips) EvTvChip(label: chip.label, highlighted: chip.highlighted),
        ],
      ),
    ]);
  }
}

/// Focused episode title + 2-line overview shown above the episode rail.
class EvTvEpisodeSynopsis extends StatelessWidget {
  const EvTvEpisodeSynopsis({super.key, required this.episode});
  final EpisodeCard? episode;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), ep = episode;
    if (ep == null) return const SizedBox.shrink();
    final heading = ep.episodeNumber != null ? '第 ${ep.episodeNumber} 集 · ${ep.card.title}' : ep.card.title;
    final overview = ep.card.overview?.trim() ?? '';
    return AnimatedSwitcher(
      duration: EvDurations.fast, switchInCurve: EvCurves.out, switchOutCurve: EvCurves.soft,
      child: ConstrainedBox(
        key: ValueKey('ev_tv_ep_synopsis_${ep.card.id}'), constraints: BoxConstraints(maxWidth: scale.dp(1000)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(heading, key: const Key('ev_tv_detail_ep_title'), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.displayStyle(scale.displayFont(28), color: theme.ink, height: 1.2)),
          if (overview.isNotEmpty) ...[
            SizedBox(height: scale.dp(10)),
            Text(overview, key: const Key('ev_tv_detail_ep_overview'), maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.bodyFont(23), color: theme.ink2, height: 1.55)),
          ],
        ]),
      ),
    );
  }
}

/// Capsule season tabs bar with watched checkmark or `played / total` progress.
class EvTvSeasonTabsBar extends StatelessWidget {
  const EvTvSeasonTabsBar({
    super.key, required this.seasons, required this.selectedIndex, required this.episodesBySeason,
    required this.nodes, required this.dimmed, required this.onSelect, required this.onFocusChanged,
    this.onExitUp, this.onExitDown, this.onActivity,
  });

  final List<SeasonSummary> seasons;
  final int selectedIndex;
  final Map<String, SeasonEpisodes> episodesBySeason;
  final List<FocusNode> nodes;
  final bool dimmed;
  final ValueChanged<int> onSelect;
  final void Function(int index, bool focused) onFocusChanged;
  final VoidCallback? onExitUp, onActivity;
  final ValueChanged<int>? onExitDown;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    if (seasons.isEmpty) return const SizedBox.shrink();
    return RepaintBoundary(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal, clipBehavior: Clip.none,
        padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
        child: EvTvGlass(
          key: const Key('ev_tv_detail_season_tabs'), dimmed: dimmed, borderRadius: BorderRadius.circular(999), padding: EdgeInsets.all(scale.dp(5)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < seasons.length; i++) ...[
              if (i > 0) SizedBox(width: scale.dp(8)),
              _buildTab(theme, scale, i, seasons[i]),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _buildTab(EvTheme theme, EvTvScale scale, int i, SeasonSummary season) {
    final selected = i == selectedIndex, se = episodesBySeason[season.id];
    final total = se != null ? se.episodes.length : season.total;
    final played = se != null ? math.max(se.playedCount, se.episodes.where((e) => e.played == true).length) : 0;
    final allWatched = se != null && total > 0 && played >= total;
    final inProgress = se != null && total > 0 && played > 0 && played < total;
    final label = formatTvSeasonLabel(season, i);

    return EvTvFocusable(
      key: Key('ev_tv_season_tab_${season.id}'), kind: EvTvFocusKind.tab,
      focusNode: i < nodes.length ? nodes[i] : null,
      onSelect: () => onSelect(i), onFocusChange: (f) => onFocusChanged(i, f), onActivity: onActivity, semanticLabel: label,
      onKeyEvent: (_, e) {
        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
        if (a == EvTvAction.left && i > 0 && i - 1 < nodes.length) { nodes[i - 1].requestFocus(); return KeyEventResult.handled; }
        if (a == EvTvAction.right && i + 1 < seasons.length && i + 1 < nodes.length) { nodes[i + 1].requestFocus(); return KeyEventResult.handled; }
        if (a == EvTvAction.up && onExitUp != null) { onExitUp!(); return KeyEventResult.handled; }
        if (a == EvTvAction.down && onExitDown != null) { onExitDown!(i); return KeyEventResult.handled; }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) {
        final inv = selected || focused;
        final dimScale = (!focused && dimmed) ? 0.72 : 1.0;
        final rawBg = inv ? EvTvFocusStyle.invertedBg(theme) : const Color(0x00000000);
        final rawFg = inv ? EvTvFocusStyle.invertedFg(theme) : theme.ink2;
        final bg = dimScale < 1.0 && inv ? rawBg.withValues(alpha: rawBg.a * dimScale) : rawBg;
        final fg = dimScale < 1.0 ? rawFg.withValues(alpha: rawFg.a * dimScale) : rawFg;
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(48),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(22)), alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, maxLines: 1, softWrap: false,
              style: theme.bodyStyle(scale.auxFont(21), fontWeight: inv ? FontWeight.w700 : FontWeight.w500, color: fg, height: 1.0)),
            if (allWatched) ...[SizedBox(width: scale.dp(7)), EvIcon(EvIcons.check, size: scale.dp(18), color: fg)]
            else if (inProgress) ...[
              SizedBox(width: scale.dp(7)),
              Text('$played / $total', style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w500, color: fg.withValues(alpha: fg.a * 0.72), height: 1.0)),
            ],
          ]),
        );
      },
    );
  }
}

/// Section row title matching `.row h3` in `tv.html`.
class EvTvDetailRowHeader extends StatelessWidget {
  const EvTvDetailRowHeader({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
      child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text(title, style: theme.displayStyle(scale.displayFont(26), color: theme.ink, height: 1.1)),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          SizedBox(width: scale.dp(14)),
          Text(subtitle!, style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w500, color: theme.ink3)),
        ],
      ]),
    );
  }
}
