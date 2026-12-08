import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

String formatTvSeasonLabel(SeasonSummary season, int index) {
  if (season.number != null) {
    return season.number == 0 ? '特别篇' : '第 ${season.number} 季';
  }
  final name = season.name.trim();
  if (name.isEmpty) return '第 ${index + 1} 季';
  final m = RegExp(r'^Season\s+(\d+)$', caseSensitive: false).firstMatch(name);
  if (m != null) return '第 ${m.group(1)} 季';
  return name.toLowerCase() == 'specials' ? '特别篇' : name;
}

String formatTvVersionPillLabel(MediaVersion v) {
  final hdr = v.videoRange?.trim() ?? '';
  final codec = v.videoCodec?.trim().split(' ').first ?? '';
  final second = hdr.isNotEmpty && hdr.toUpperCase() != 'SDR' ? hdr : codec;
  return second.isNotEmpty && second != v.resolution ? '${v.resolution} · $second' : v.resolution;
}

/// Full-screen detail backdrop with Cinema & Paper gradient scrims (`b02`/`b06`/`b07`).
///
/// Paper theme applies a dark left vignette over the hero image so white
/// typography and ClearLogo remain legible, while smoothly blending the bottom
/// edge into `#FAF9F5` for lower-page sections.
class EvTvDetailBackdrop extends StatelessWidget {
  const EvTvDetailBackdrop({super.key, required this.plan});

  final ArtworkPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final bg = theme.bg;
    final p = theme.isPaper;
    final baseBg = p ? const Color(0xFF1F1E1C) : bg;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: baseBg),
          if (plan.layers.isNotEmpty)
            EvTvArtwork(
              key: const Key('ev_tv_detail_backdrop'),
              plan: plan,
              designWidth: 1920,
              overrideFit: BoxFit.cover,
              showFallbackTitle: false,
              deferDuringFastScroll: false,
            ),
          // Left dark scrim so hero white typography stays crisp in both themes.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: p ? const [0.0, 0.46, 0.80] : const [0.0, 0.34, 0.68],
                colors: p
                    ? const [
                        Color.fromRGBO(20, 20, 19, 0.88),
                        Color.fromRGBO(20, 20, 19, 0.58),
                        Color.fromRGBO(20, 20, 19, 0.0),
                      ]
                    : [bg.withValues(alpha: 0.92), bg.withValues(alpha: 0.64), bg.withValues(alpha: 0.0)],
              ),
            ),
          ),
          // Top subtle scrim for top-left back button contrast.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.22],
                colors: [Color.fromRGBO(9, 9, 11, 0.52), Color.fromRGBO(9, 9, 11, 0.0)],
              ),
            ),
          ),
          // Bottom smooth transition into page background (#FAF9F5 in Paper, #09090B in Cinema).
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                stops: p ? const [0.0, 0.22, 0.48] : const [0.0, 0.26, 0.56],
                colors: [
                  bg,
                  bg.withValues(alpha: p ? 0.88 : 0.86),
                  bg.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// First-screen ClearLogo (scaled down & safely offset below back button),
/// optional tagline, meta line, quality capsules, and optional collection link.
class EvTvDetailTitleAndMeta extends StatelessWidget {
  const EvTvDetailTitleAndMeta({
    super.key,
    required this.detail,
    this.seasonsCount = 0,
    this.totalEpisodes,
    this.quality,
    this.activeVersion,
    this.collectionLinkFocusNode,
    this.onOpenCollection,
    this.onCollectionLinkKeyEvent,
    this.onActivity,
  });

  final MediaDetail detail;
  final int seasonsCount;
  final int? totalEpisodes;
  final MediaQuality? quality;
  final MediaVersion? activeVersion;
  final FocusNode? collectionLinkFocusNode;
  final VoidCallback? onOpenCollection, onActivity;
  final FocusOnKeyEventCallback? onCollectionLinkKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final onImage = theme.toOnImage();
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final card = detail.card;
    final tagline = detail.tagline?.trim() ?? '';
    final genreText = evTvDisplayGenres(card.genres);
    final runtime = card.kind != MediaKind.series && card.duration != null ? '${card.duration!.inMinutes} 分钟' : '';
    final sc = seasonsCount > 0 ? seasonsCount : (card.childCount ?? 0);
    final ec = totalEpisodes ?? detail.episodeCount ?? 0;
    final seriesSpan = card.kind == MediaKind.series
        ? (sc > 0 && ec > 0
              ? '$sc 季 · $ec 集'
              : sc > 0
              ? '$sc 季'
              : ec > 0
              ? '$ec 集'
              : '')
        : '';
    final rating = card.rating?.trim().replaceFirst(RegExp(r'^[A-Z]+:'), '') ?? '';
    final scoreColor = evTvScoreColor(onImage);
    final metaStyle = theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w500, color: onImage.ink2, height: 1.15);
    final chips = evTvSpecChips(
      card,
      qualityOverride: activeVersion?.toQuality() ?? quality,
      includeSeriesSpan: seriesSpan.isEmpty,
    );
    final coll = card.kind != MediaKind.series ? detail.collection : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EvTvLogoOrTitle(
          logo: card.art.logo,
          title: card.title,
          logoKey: const Key('ev_tv_detail_logo'),
          titleKey: const Key('ev_tv_detail_title'),
          maxWidthDu: 600,
          maxHeightDu: 180,
          paperShadow: false,
          titleStyle: theme.displayStyle(scale.display(86), color: onImage.ink, height: 1.05),
        ),
        if (tagline.isNotEmpty) ...[
          SizedBox(height: scale.dp(14)),
          Text(
            tagline,
            key: const Key('ev_tv_detail_tagline'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.displayStyle(scale.dp(40), color: onImage.ink, height: 1.25).copyWith(fontWeight: FontWeight.w600),
          ),
        ],
        SizedBox(height: scale.dp(16)),
        EvTvSingleLineRow(
          key: const Key('ev_tv_detail_meta'),
          spacing: scale.dp(20),
          items: [
            if (card.score != null && card.score! > 0)
              EvTvSingleLineItem(
                priority: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    EvIcon(EvIcons.star, size: scale.type.star(scale.type.label), color: scoreColor),
                    SizedBox(width: scale.dp(6)),
                    Text(
                      card.score!.toStringAsFixed(1),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        scale.type.label,
                        fontWeight: FontWeight.w700,
                        color: scoreColor,
                        height: 1.05,
                      ),
                    ),
                  ],
                ),
              ),
            if (card.year != null)
              EvTvSingleLineItem(
                priority: 1,
                child: Text('${card.year}', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle),
              ),
            if (genreText.isNotEmpty)
              EvTvSingleLineItem(
                priority: 0,
                child: Text(genreText, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle),
              ),
            if (runtime.isNotEmpty)
              EvTvSingleLineItem(
                priority: 1,
                child: Text(runtime, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle),
              ),
            if (seriesSpan.isNotEmpty)
              EvTvSingleLineItem(
                priority: 2,
                child: Text(seriesSpan, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle),
              ),
            if (rating.isNotEmpty)
              EvTvSingleLineItem(
                priority: -1,
                child: Text(rating, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle),
              ),
          ],
        ),
        if (chips.isNotEmpty || coll != null) ...[
          SizedBox(height: scale.dp(12)),
          EvTvSingleLineRow(
            key: const Key('ev_tv_detail_badges'),
            spacing: scale.dp(12),
            items: [
              for (final chip in chips) EvTvSingleLineItem(child: _buildQualityBadge(theme, scale, chip)),
              if (coll != null && onOpenCollection != null)
                EvTvSingleLineItem(
                  pinned: true,
                  child: EvTvFocusable(
                    key: const Key('ev_tv_detail_coll_link'),
                    kind: EvTvFocusKind.button,
                    focusNode: collectionLinkFocusNode,
                    onSelect: onOpenCollection,
                    onKeyEvent: onCollectionLinkKeyEvent,
                    onActivity: onActivity,
                    semanticLabel: '${coll.displayName} 第 ${coll.position} 部',
                    builder: (_, focused) => AnimatedContainer(
                      duration: EvDurations.fast,
                      curve: EvCurves.out,
                      padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(6)),
                      decoration: BoxDecoration(
                        color: focused ? tokens.focusBg : const Color.fromRGBO(255, 255, 255, 0.14),
                        borderRadius: BorderRadius.circular(scale.dp(10)),
                        boxShadow: focused ? tokens.focusRing(scale) : null,
                      ),
                      child: Text(
                        '${coll.displayName} · 第 ${coll.position} 部 ›',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          scale.type.aux,
                          fontWeight: FontWeight.w600,
                          color: focused ? tokens.focusFg : onImage.ink,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildQualityBadge(EvTheme theme, EvTvScale scale, EvTvSpecChip chip) {
    final isDv = chip.label.contains('杜比') || chip.label.toUpperCase().contains('DOLBY');
    return Container(
      key: Key('ev_tv_detail_chip_${chip.label}'),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(4)),
      decoration: BoxDecoration(
        color: isDv
            ? const Color(0xFF6B46C1)
            : (chip.highlighted
                  ? const Color.fromRGBO(255, 255, 255, 0.20)
                  : const Color.fromRGBO(255, 255, 255, 0.10)),
        borderRadius: BorderRadius.circular(scale.dp(8)),
        border: isDv
            ? null
            : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.28), width: math.max(1.0, scale.dp(1))),
      ),
      child: Text(
        chip.label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: theme.bodyStyle(
          scale.type.aux,
          fontWeight: FontWeight.w700,
          color: const Color(0xFFFFFFFF),
          height: 1.05,
        ),
      ),
    );
  }
}

/// Capsule season tabs bar with watched checkmark or `played / total` progress
/// and right-aligned whole-season AI Chinese subtitle pill (`b06`, `C3.2.3`).
class EvTvSeasonTabsBar extends StatelessWidget {
  const EvTvSeasonTabsBar({
    super.key,
    required this.seasons,
    required this.selectedIndex,
    required this.episodesBySeason,
    required this.nodes,
    required this.onSelect,
    required this.onFocusChanged,
    this.aiButtonLabel,
    this.aiButtonIcon,
    this.aiButtonProgress,
    this.aiButtonEnabled = true,
    this.aiButtonFocusNode,
    this.onAiButtonPressed,
    this.onAiButtonFocusChange,
    this.onExitUp,
    this.onExitDown,
    this.onActivity,
  });

  final List<SeasonSummary> seasons;
  final int selectedIndex;
  final Map<String, SeasonEpisodes> episodesBySeason;
  final List<FocusNode> nodes;
  final ValueChanged<int> onSelect;
  final void Function(int index, bool focused) onFocusChanged;
  final String? aiButtonLabel;
  final EvIconData? aiButtonIcon;
  final double? aiButtonProgress;
  final bool aiButtonEnabled;
  final FocusNode? aiButtonFocusNode;
  final VoidCallback? onAiButtonPressed, onExitUp, onActivity;
  final ValueChanged<bool>? onAiButtonFocusChange;
  final ValueChanged<int>? onExitDown;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    if (seasons.isEmpty) return const SizedBox.shrink();

    final hasAi = aiButtonLabel != null && aiButtonLabel!.isNotEmpty;
    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Container(
                key: const Key('ev_tv_detail_season_tabs'),
                padding: EdgeInsets.all(scale.dp(5)),
                decoration: BoxDecoration(
                  color: tokens.isPaper ? theme.fill2 : const Color.fromRGBO(24, 24, 29, 0.78),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: tokens.isPaper ? theme.line : const Color.fromRGBO(255, 255, 255, 0.12)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < seasons.length; i++) ...[
                      if (i > 0) SizedBox(width: scale.dp(6)),
                      _buildTab(theme, tokens, scale, i, seasons[i], hasAi),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (hasAi) ...[SizedBox(width: scale.dp(20)), _buildAiPill(theme, tokens, scale)],
        ],
      ),
    );
  }

  Widget _buildTab(EvTheme theme, EvTvTokens tokens, EvTvScale scale, int i, SeasonSummary season, bool hasAi) {
    final selected = i == selectedIndex;
    final se = episodesBySeason[season.id];
    final total = se != null ? se.episodes.length : season.total;
    final played = se != null ? math.max(se.playedCount, se.episodes.where((e) => e.played == true).length) : 0;
    final allWatched = se != null && total > 0 && played >= total;
    final inProgress = se != null && total > 0 && played > 0 && played < total;
    final label = formatTvSeasonLabel(season, i);

    return EvTvFocusable(
      key: Key('ev_tv_season_tab_${season.id}'),
      kind: EvTvFocusKind.tab,
      focusNode: i < nodes.length ? nodes[i] : null,
      onSelect: () => onSelect(i),
      onFocusChange: (f) => onFocusChanged(i, f),
      onActivity: onActivity,
      semanticLabel: label,
      onKeyEvent: (_, e) {
        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
        if (a == EvTvAction.left) {
          if (i > 0 && i - 1 < nodes.length) nodes[i - 1].requestFocus();
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.right) {
          if (i + 1 < seasons.length && i + 1 < nodes.length) {
            nodes[i + 1].requestFocus();
          } else if (hasAi && evTvFocusUsable(aiButtonFocusNode)) {
            aiButtonFocusNode!.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.up && onExitUp != null) {
          onExitUp!();
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.down && onExitDown != null) {
          onExitDown!(i);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (selected ? tokens.activeBg : const Color(0x00000000));
        final fg = focused ? tokens.focusFg : (selected ? tokens.activeFg : tokens.inkMuted);
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: scale.dp(56),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: theme.bodyStyle(
                  scale.type.body,
                  fontWeight: (selected || focused) ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                  height: 1.0,
                ),
              ),
              if (allWatched) ...[
                SizedBox(width: scale.dp(8)),
                EvIcon(EvIcons.check, size: scale.type.marker(scale.type.body), color: focused ? fg : evTvOkColor(theme)),
              ] else if (inProgress) ...[
                SizedBox(width: scale.dp(8)),
                Text(
                  '$played / $total',
                  style: theme.bodyStyle(
                    scale.type.aux,
                    fontWeight: FontWeight.w500,
                    color: fg.withValues(alpha: fg.a * 0.78),
                    height: 1.0,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildAiPill(EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    return EvTvFocusable(
      key: const Key('ev_tv_detail_ai_season_btn'),
      kind: EvTvFocusKind.button,
      focusNode: aiButtonFocusNode,
      canRequestFocus: aiButtonEnabled,
      onSelect: aiButtonEnabled ? onAiButtonPressed : null,
      onFocusChange: onAiButtonFocusChange,
      onActivity: onActivity,
      semanticLabel: aiButtonLabel,
      onKeyEvent: (_, e) {
        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
        if (a == EvTvAction.left && nodes.isNotEmpty) {
          final last = nodes.last;
          if (evTvFocusUsable(last)) last.requestFocus();
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.right) return KeyEventResult.handled;
        if (a == EvTvAction.up && onExitUp != null) {
          onExitUp!();
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.down && onExitDown != null) {
          onExitDown!(selectedIndex);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) {
        final alpha = aiButtonEnabled ? 1.0 : 0.50;
        final rawBg = focused
            ? tokens.focusBg
            : (tokens.isPaper ? theme.fill2 : const Color.fromRGBO(24, 24, 29, 0.80));
        final rawFg = focused ? tokens.focusFg : tokens.ink;
        final bg = alpha < 1.0 ? rawBg.withValues(alpha: rawBg.a * alpha) : rawBg;
        final fg = alpha < 1.0 ? rawFg.withValues(alpha: rawFg.a * alpha) : rawFg;
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: scale.dp(56),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: focused
                ? null
                : Border.all(color: tokens.isPaper ? theme.line : const Color.fromRGBO(255, 255, 255, 0.14)),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvIcon(aiButtonIcon ?? EvIcons.aisub, size: scale.type.icon(scale.type.aux), color: fg),
                  SizedBox(width: scale.dp(10)),
                  Text(
                    aiButtonLabel!,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: fg, height: 1.0),
                  ),
                ],
              ),
              if (aiButtonProgress != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: scale.dp(4),
                  height: scale.dp(3),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(scale.dp(2)),
                    child: ColoredBox(
                      color: fg.withValues(alpha: 0.25),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: aiButtonProgress!.clamp(0.0, 1.0),
                          child: ColoredBox(color: tokens.accent),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Section row title (`48 du` title + optional `28 du` subtitle + optional right action).
class EvTvDetailRowHeader extends StatelessWidget {
  const EvTvDetailRowHeader({super.key, required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, scale.dp(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(title, style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.1)),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            SizedBox(width: scale.dp(16)),
            Text(
              subtitle!,
              style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: tokens.inkMuted),
            ),
          ],
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// Lower-page 3-column facts (`信息 / 语言 / 规格`) + expandable `轨道` grid (`C3.2.4`).
class EvTvDetailFactsSection extends StatelessWidget {
  const EvTvDetailFactsSection({
    super.key,
    required this.detail,
    required this.streams,
    required this.activeVersion,
    required this.quality,
    required this.expanded,
    required this.toggleFocusNode,
    required this.onToggleTracks,
    this.onExitUp,
    this.onActivity,
  });

  final MediaDetail detail;
  final List<MediaStreamDetail> streams;
  final MediaVersion? activeVersion;
  final MediaQuality? quality;
  final bool expanded;
  final FocusNode toggleFocusNode;
  final VoidCallback onToggleTracks;
  final VoidCallback? onExitUp, onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final videos = streams.where((s) => s.type == MediaStreamType.video).toList();
    final audios = streams.where((s) => s.type == MediaStreamType.audio).toList();
    final subs = streams.where((s) => s.type == MediaStreamType.subtitle).toList();

    final genresText = detail.card.genres.isNotEmpty ? detail.card.genres.take(4).join(' · ') : '—';
    final studiosText = detail.studios.isNotEmpty ? detail.studios.take(3).join(' · ') : '—';
    final a0 = audios.firstOrNull;
    final audioSummary = a0 != null
        ? [
            if (a0.language?.isNotEmpty == true) a0.language!,
            if (a0.codec?.isNotEmpty == true) a0.codec!.toUpperCase(),
            if (a0.channelLayout?.isNotEmpty == true) a0.channelLayout!,
          ].join(' · ')
        : (activeVersion?.audioLabel ?? quality?.audioLabel ?? '—');
    final subSummary = subs.isNotEmpty
        ? subs.map((s) => s.title ?? s.language ?? '字幕 #${s.index}').take(4).join('、')
        : (detail.embeddedSubtitleLanguages.isNotEmpty ? detail.embeddedSubtitleLanguages.take(4).join('、') : '—');
    final v0 = videos.firstOrNull;
    final res = activeVersion?.resolution ?? quality?.resolution ?? '—';
    final codec = activeVersion?.videoCodec ?? v0?.codec?.toUpperCase() ?? 'HEVC';
    final range = activeVersion?.videoRange ?? quality?.videoRange ?? 'SDR';
    final fps = v0?.frameRate != null ? '${v0!.frameRate!.toStringAsFixed(v0.frameRate! % 1 == 0 ? 0 : 3)} fps' : null;
    final videoSummary = [res, codec, range, ?fps].join(' · ');
    final origin = (activeVersion?.origin ?? quality?.origin) == MediaOrigin.direct115 ? '115 直连' : '本地片库';
    final fileSummary = [
      if (activeVersion?.formattedSizeGb.isNotEmpty == true) activeVersion!.formattedSizeGb,
      origin,
    ].join(' · ');
    final countsText = '${videos.length} 视频 · ${audios.length} 音频 · ${subs.length} 字幕';

    Widget colBlock(String heading, List<(String, Widget)> rows) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(heading, style: theme.displayStyle(scale.type.label, color: tokens.ink, height: 1.15)),
          SizedBox(height: scale.dp(14)),
          for (final (k, v) in rows) ...[
            Padding(
              padding: EdgeInsets.only(bottom: scale.dp(10)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: scale.dp(92),
                    child: Text(k, style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted, height: 1.35)),
                  ),
                  Expanded(child: v),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    Widget valText(String t) => Text(
      t,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.bodyStyle(scale.type.aux, color: tokens.ink, height: 1.35),
    );

    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);
    return Padding(
      key: const Key('ev_tv_detail_facts'),
      padding: EdgeInsets.fromLTRB(gutter, scale.dp(24), gutter, scale.dp(48)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 1, color: theme.line),
          SizedBox(height: scale.dp(28)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              colBlock('信息', [('类型', valText(genresText)), ('出品', valText(studiosText))]),
              SizedBox(width: scale.dp(36)),
              colBlock('语言', [('音频', valText(audioSummary)), ('字幕', valText(subSummary))]),
              SizedBox(width: scale.dp(36)),
              colBlock('规格', [
                ('视频', valText(videoSummary)),
                ('文件', valText(fileSummary)),
                (
                  '轨道',
                  Align(
                    alignment: Alignment.centerLeft,
                    child: EvTvFocusable(
                      key: const Key('ev_tv_detail_tracks_toggle'),
                      kind: EvTvFocusKind.button,
                      focusNode: toggleFocusNode,
                      onActivity: onActivity,
                      onKeyEvent: (_, e) {
                        final a = EvTvGamepadMapper.resolveEvent(e);
                        if (a == EvTvAction.up && onExitUp != null) {
                          onExitUp!();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      onSelect: onToggleTracks,
                      semanticLabel: expanded ? '收起轨道' : countsText,
                      builder: (_, focused) {
                        final bg = focused ? tokens.focusBg : theme.fill2;
                        final fg = focused ? tokens.focusFg : tokens.ink;
                        return AnimatedContainer(
                          duration: EvDurations.fast,
                          curve: EvCurves.out,
                          padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(6)),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(999),
                            border: focused ? null : Border.all(color: theme.line),
                            boxShadow: focused ? tokens.focusRing(scale) : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  expanded ? '收起轨道' : countsText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.bodyStyle(
                                    scale.type.aux,
                                    fontWeight: FontWeight.w600,
                                    color: fg,
                                    height: 1.05,
                                  ),
                                ),
                              ),
                              SizedBox(width: scale.dp(8)),
                              EvIcon(expanded ? EvIcons.arrowUp : EvIcons.down, size: scale.type.marker(scale.type.aux), color: fg),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ]),
            ],
          ),
          if (expanded) ...[
            SizedBox(height: scale.dp(24)),
            _buildTracksGrid(theme, tokens, scale, videos, audios, subs, origin),
          ],
        ],
      ),
    );
  }

  Widget _buildTracksGrid(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    List<MediaStreamDetail> videos,
    List<MediaStreamDetail> audios,
    List<MediaStreamDetail> subs,
    String origin,
  ) {
    Widget streamCard(String kind, MediaStreamDetail s) {
      final rows = <(String, String)>[
        if (s.language?.isNotEmpty == true) ('语言', s.language!),
        if (s.codec?.isNotEmpty == true) ('编码', s.codec!.toUpperCase()),
        if (s.width != null && s.height != null) ('分辨率', '${s.width}×${s.height}'),
        if (s.channelLayout?.isNotEmpty == true) ('声道', s.channelLayout!),
        if (s.bitrateBps != null && s.bitrateBps! > 0) ('码率', '${(s.bitrateBps! / 1000000).toStringAsFixed(1)} Mbps'),
        if (s.bitDepth != null) ('位深', '${s.bitDepth} bit'),
        if (s.type == MediaStreamType.subtitle) ('来源', s.isExternal ? 'NAS 外挂' : '内嵌'),
      ];
      return Container(
        width: scale.dp(540),
        padding: EdgeInsets.all(scale.dp(20)),
        decoration: BoxDecoration(
          color: theme.fill,
          borderRadius: BorderRadius.circular(scale.dp(16)),
          border: Border.all(color: theme.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.title?.isNotEmpty == true ? s.title! : '$kind #${s.index}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: tokens.ink),
                  ),
                ),
                SizedBox(width: scale.dp(12)),
                Text('$kind #${s.index}', style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted)),
              ],
            ),
            if (rows.isNotEmpty) ...[
              SizedBox(height: scale.dp(10)),
              Wrap(
                spacing: scale.dp(20),
                runSpacing: scale.dp(6),
                children: [
                  for (final (k, v) in rows)
                    Text('$k：$v', style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted)),
                ],
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      key: const Key('ev_tv_detail_media_info'),
      padding: EdgeInsets.all(scale.dp(24)),
      decoration: BoxDecoration(
        color: theme.fill2,
        borderRadius: BorderRadius.circular(scale.dp(20)),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('媒体信息', style: theme.displayStyle(scale.type.label, color: tokens.ink)),
              SizedBox(width: scale.dp(16)),
              Text(
                origin,
                style: theme.bodyStyle(scale.type.aux, color: tokens.accent, fontWeight: FontWeight.w600),
              ),
              if (activeVersion?.fileName?.isNotEmpty == true) ...[
                SizedBox(width: scale.dp(16)),
                Expanded(
                  child: Text(
                    activeVersion!.fileName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: scale.dp(18)),
          Wrap(
            spacing: scale.dp(18),
            runSpacing: scale.dp(18),
            children: [
              for (final s in videos) streamCard('视频', s),
              for (final s in audios) streamCard('音频', s),
              for (final s in subs) streamCard('字幕', s),
              if (videos.isEmpty && audios.isEmpty && subs.isEmpty)
                Text('当前条目暂无详细轨道数据', style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted)),
            ],
          ),
        ],
      ),
    );
  }
}
