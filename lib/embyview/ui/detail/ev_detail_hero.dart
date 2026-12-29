import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart' as playback_rules;
import 'package:moonfin/embyview/ui/detail/ev_theme_capsule.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_popover.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Detail page first-screen hero matching v2:
/// - Series leaves bottom `19.25rem` for episode strip; movie leaves `10.5rem` for collection/similar peek.
/// - Top cap at `5.75rem` with compact clamping below `860px` viewport height (never clips logo or slides under topbar).
/// - Primary button shows `第 S 季 第 E 集 · 剩 M 分钟` with embedded progress bar (no separate `继续观看` pill).
/// - Pre-play subtitle chip (`中文`) right next to Play / Version.
/// - Movie franchise link placed inline in the meta row (single mention).
/// - Synced pill-dot rotation + circular countdown ring.
class EvDetailHero extends StatefulWidget {
  const EvDetailHero({
    super.key,
    required this.detail,
    required this.people,
    this.seasonsCount,
    this.quality,
    this.nextUpSeasonNumber,
    this.nextUpEpisode,
    this.resumeLine,
    this.hasResumeProgress,
    this.subtitleChipLabel = '中文',
    this.showSubtitlePicker = true,
    this.subtitleButtonKey,
    this.onOpenSubtitlePicker,
    required this.backdropCount,
    required this.backdropIndex,
    required this.onSelectBackdrop,
    required this.canTrailer,
    required this.isTrailerClip,
    required this.trailerLive,
    this.trailerShortLabel,
    required this.countdownSeconds,
    required this.countdownTotalSeconds,
    required this.onToggleTrailer,
    required this.onPlay,
    this.onRestart,
    this.isFavorite = false,
    this.isPlayed = false,
    this.favoriteBusy = false,
    this.playedBusy = false,
    this.showDownload = true,
    this.downloadPhase = EvDownloadPhase.idle,
    this.downloadProgress = 0.0,
    this.downloadSizeLabel,
    this.onStartDownload,
    this.onDownloadingTap,
    this.onConfirmDeleteDownload,
    this.actionError,
    this.onDismissActionError,
    this.onToggleFavorite,
    this.onTogglePlayed,
    this.activeVersion,
    this.versionCount = 0,
    this.versionButtonKey,
    this.onOpenVersionPicker,
    this.onOpenCollection,
    this.onOpenPerson,
    this.playFocusNode,
    this.onUpToTopRight,
    this.onLeftAtStart,
    this.enableAnimations = true,
  });

  final MediaDetail detail;
  final List<PersonCredit> people;
  final int? seasonsCount;
  final MediaQuality? quality;
  final int? nextUpSeasonNumber;
  final EpisodeCard? nextUpEpisode;
  final String? resumeLine;
  final bool? hasResumeProgress;
  final String subtitleChipLabel;
  final bool showSubtitlePicker;
  final GlobalKey? subtitleButtonKey;
  final void Function(Rect anchorRect)? onOpenSubtitlePicker;
  final int backdropCount, backdropIndex, countdownSeconds, countdownTotalSeconds;
  final bool canTrailer, isTrailerClip, trailerLive;
  final String? trailerShortLabel;
  final bool isFavorite, isPlayed, favoriteBusy, playedBusy;
  final bool showDownload;
  final EvDownloadPhase downloadPhase;
  final double downloadProgress;
  final String? downloadSizeLabel;
  final VoidCallback? onStartDownload, onDownloadingTap, onConfirmDeleteDownload;
  final String? actionError;
  final VoidCallback? onDismissActionError;
  final ValueChanged<int> onSelectBackdrop;
  final VoidCallback onToggleTrailer;
  final void Function(PlayTarget target, CardArtwork art, Rect? origin) onPlay;
  final void Function(Rect? origin)? onRestart;
  final VoidCallback? onToggleFavorite, onTogglePlayed;
  final MediaVersion? activeVersion;
  final int versionCount;
  final GlobalKey? versionButtonKey;
  final void Function(Rect anchorRect)? onOpenVersionPicker;
  final ValueChanged<String>? onOpenCollection;
  final ValueChanged<PersonCredit>? onOpenPerson;
  final FocusNode? playFocusNode;
  final bool Function()? onUpToTopRight;
  final VoidCallback? onLeftAtStart;
  final bool enableAnimations;

  @override
  State<EvDetailHero> createState() => _EvDetailHeroState();
}

class _EvDetailHeroState extends State<EvDetailHero> {
  String? _failedLogoKey;

  @override
  void didUpdateWidget(EvDetailHero old) {
    super.didUpdateWidget(old);
    if (old.detail.card.id != widget.detail.card.id ||
        old.detail.card.art.logo?.cacheKey != widget.detail.card.art.logo?.cacheKey) {
      _failedLogoKey = null;
    }
  }

  void _play(BuildContext ctx) {
    final playNode = widget.playFocusNode;
    if (playNode != null && playNode.canRequestFocus) {
      playNode.requestFocus();
    }
    final box = ctx.findRenderObject() as RenderBox?, d = widget.detail;
    final nextEp = widget.nextUpEpisode;
    final base = d.resume?.target ??
        d.playTarget ??
        (nextEp != null
            ? PlayTarget(
                itemId: nextEp.card.id,
                startAt: nextEp.resumePosition,
                seriesId: d.card.id,
                episodeNumber: nextEp.episodeNumber,
              )
            : PlayTarget(itemId: d.card.id));
    final versionId = widget.activeVersion?.id;
    final target = versionId != null && versionId.isNotEmpty
        ? PlayTarget(
            itemId: base.itemId,
            startAt: base.startAt ?? d.resume?.position,
            seriesId: base.seriesId,
            seasonId: base.seasonId,
            episodeNumber: base.episodeNumber,
            mediaSourceId: versionId,
            queueItemIds: base.queueItemIds,
          )
        : base;
    widget.onPlay(target, d.card.art, box != null && box.hasSize ? (box.localToGlobal(Offset.zero) & box.size) : null);
  }

  void _restart(BuildContext ctx) {
    final box = ctx.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? (box.localToGlobal(Offset.zero) & box.size) : null;
    if (widget.onRestart != null) {
      widget.onRestart!(origin);
      return;
    }
    final d = widget.detail;
    final base = d.resume?.target ?? d.playTarget ?? PlayTarget(itemId: d.card.id);
    widget.onPlay(
      PlayTarget(
        itemId: base.itemId,
        startAt: Duration.zero,
        seriesId: base.seriesId,
        seasonId: base.seasonId,
        episodeNumber: base.episodeNumber,
        mediaSourceId: widget.activeVersion?.id ?? base.mediaSourceId,
        queueItemIds: base.queueItemIds,
      ),
      d.card.art,
      origin,
    );
  }

  bool get _hasResume =>
      widget.hasResumeProgress ?? playback_rules.hasResumeProgress(widget.detail.resume);

  String get _resumeLine =>
      widget.resumeLine ?? playback_rules.resumeCaption(widget.detail.resume);

  double get _resumeFraction {
    final res = widget.detail.resume;
    if (res != null && playback_rules.hasResumeProgress(res)) {
      return EvCard.resumeProgress(res) ?? 0.0;
    }
    final epPos = widget.nextUpEpisode?.resumePosition;
    final epDur = widget.nextUpEpisode?.card.duration;
    if (epPos != null && epPos > Duration.zero && epDur != null && epDur > Duration.zero) {
      return (epPos.inMilliseconds / epDur.inMilliseconds).clamp(0.0, 1.0);
    }
    return 0.0;
  }

  ArtworkPlan? _paperBackdropPlan() {
    final art = widget.detail.card.art;
    if (art.backdrops.isNotEmpty) {
      final idx = widget.backdropIndex.clamp(0, art.backdrops.length - 1);
      return ArtworkPlan(
        layers: [ArtworkLayer(source: art.backdrops[idx], fit: ArtworkFit.cover)],
        fallbackColor: art.stage.fallbackColor,
      );
    }
    if (art.stage.layers.isNotEmpty) {
      return ArtworkPlan(
        layers: [for (final l in art.stage.layers) ArtworkLayer(source: l.source, fit: ArtworkFit.cover, blurred: l.blurred)],
        fallbackColor: art.stage.fallbackColor,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return EvGutterScope.quiet(
      child: Builder(
        builder: (context) {
          final outerTheme = EvTheme.of(context);
          final isPaper = outerTheme.isPaper;
          final s = EvScale.of(context);
    final isBig = s.isBig;
    final isSeries = widget.detail.card.kind == MediaKind.series;
    final isBigMovie = isBig && widget.detail.card.kind == MediaKind.movie;
    final stripReserve = isBig
        // Series: season tabs + one whole episode still stay on the first screen.
        ? (isSeries ? s.rem(12.0) : (isBigMovie ? s.rem(9.25) : s.peek))
        : (isSeries ? s.rem(19.25) : s.rem(10.5));
    final heroH = math.max(s.rem(isBig ? 18.0 : 22.0), s.vh(100) - stripReserve);
    final compactH = s.size.height <= 860;
    final paperPlan = isPaper ? _paperBackdropPlan() : null;

    return SizedBox(
      key: const Key('ev_detail_hero'),
      height: heroH,
      width: double.infinity,
      child: EvOnImage(
        enabled: !isPaper,
        child: LayoutBuilder(builder: (ctx, c) {
          final t = EvTheme.of(ctx), maxW = c.maxWidth > 0 ? c.maxWidth : s.size.width;
          final maxH = c.maxHeight > 0 ? c.maxHeight : heroH;
          final infoW = isBig
              ? math.min(maxW * 0.62, math.max(0.0, maxW - s.gutter * 2))
              : math.min(math.min(s.rem(44), maxW * 0.50), math.max(0.0, maxW - s.gutter * 2));
          // The action row may run past the text column: it stays on one line.
          final actionsW = math.max(
            infoW,
            isBig ? maxW - s.gutter * 2 : math.min(s.rem(52), maxW * 0.62),
          );
          final topPad = s.rem(isBig ? 1.5 : 5.75);
          final bottomPad = s.rem(isBigMovie ? 1.0 : (isBig ? 0.75 : 1.25));
          final availH = math.max(0.0, maxH - topPad - bottomPad);
          return Stack(
            fit: StackFit.expand,
            children: [
              if (isPaper) ...[
                Positioned.fill(child: ColoredBox(color: t.bg)),
                if (paperPlan != null)
                  Positioned(
                    key: const Key('ev_detail_paper_artwork'),
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: maxW * 0.58,
                    child: IgnorePointer(
                      child: Stack(
                        fit: StackFit.expand,
                        clipBehavior: Clip.none,
                        children: [
                          EvArtwork(
                            plan: paperPlan,
                            overrideFit: BoxFit.cover,
                            animateFade: false,
                            showFallbackTitle: false,
                          ),
                          // The fades bleed 1px past the picture: on fractional
                          // edges the still would otherwise show as a hairline.
                          Positioned.fill(
                            left: -1,
                            bottom: -1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  stops: const [0.0, 0.38],
                                  colors: [t.bg, t.bg.withValues(alpha: 0.0)],
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            left: -1,
                            bottom: -1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  stops: const [0.0, 0.26],
                                  colors: [t.bg, t.bg.withValues(alpha: 0.0)],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              Positioned(
                left: s.gutter,
                top: topPad,
                bottom: bottomPad,
                width: actionsW,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: _buildInfo(ctx, t, s, compactH: compactH, availH: availH, textW: infoW),
                ),
              ),
              if (widget.canTrailer)
                Positioned(
                  right: s.gutter,
                  top: isBig ? s.rem(2.25) : null,
                  bottom: isBig ? null : s.rem(1.5),
                  child: EvOnImage(
                    enabled: true,
                    child: Builder(builder: (ctlCtx) => _buildBgCtl(EvTheme.of(ctlCtx), s)),
                  ),
                ),
            ],
          );
        }),
      ),
    );
        },
      ),
    );
  }

  Widget _buildInfo(
    BuildContext ctx,
    EvTheme t,
    EvScale s, {
    required bool compactH,
    required double availH,
    required double textW,
  }) {
    final d = widget.detail, card = d.card;
    final isBig = s.isBig;
    final isSeries = card.kind == MediaKind.series;
    final isBigSeries = isBig && isSeries;
    final gap = s.rem(isBig ? 0.65 : (compactH ? 0.85 : 1.05));
    List<PersonCredit> byRole(List<String> keys, int cap) =>
        widget.people.where((p) => keys.contains(p.role.trim().toLowerCase()) && p.name.trim().isNotEmpty).take(cap).toList();
    final dirs = isBig ? const <PersonCredit>[] : byRole(const ['director', '导演'], 2);
    final acts = isBig ? const <PersonCredit>[] : byRole(const ['actor', '主演', '演员'], 4);
    final credLbl = t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: t.ink2, height: 1.5);
    final sepStyle = t.bodyStyle(s.font(0.9375), color: t.ink3, height: 1.5);
    final resLine = _resumeLine;

    final showTagline = !isBigSeries && (d.tagline?.trim().isNotEmpty ?? false);

    // Dynamically cap logo height so it never overflows or clips at the top.
    final reservedBelowLogo = s.rem(isBig ? 10.5 : (compactH ? 13.0 : 14.5)) +
        (isBigSeries && resLine.isNotEmpty ? s.rem(2.2) : 0.0) +
        (isBig && showTagline ? s.rem(2.1) : 0.0);
    final targetLogoH = s.rem(isBig ? 4.5 : (compactH ? 6.0 : 7.5));
    final logoMaxH = availH > 0
        ? math.min(targetLogoH, math.max(s.rem(2.5), availH - reservedBelowLogo))
        : targetLogoH;

    final actions = EvStaggerRise(
      key: ValueKey('ev_detail_stagger_actions_${card.id}'),
      index: 3,
      enabled: widget.enableAnimations,
      child: _buildActions(t, s),
    );
    final title = EvStaggerRise(
      key: ValueKey('ev_detail_stagger_title_${card.id}'),
      index: 0,
      enabled: widget.enableAnimations,
      child: _buildTitleArt(t, s, card, compactH: compactH, maxH: logoMaxH),
    );
    // Ultra-wide windows leave too little height for a two-line overview.
    final overviewLines = isBigSeries && availH < s.rem(16.5) ? 1 : (isBig || compactH ? 2 : 3);
    final rows = <Widget>[
      if (isBigSeries)
        // Laid out last: the title shrinks before it pushes the buttons out.
        Flexible(
          child: ConstrainedBox(constraints: BoxConstraints(maxWidth: textW), child: title),
        )
      else
        title,
      if (showTagline)
        // Laid out last: the tagline gives way before it pushes the buttons out.
        Flexible(
          child: LayoutBuilder(
            builder: (_, box) {
              final style = t
                  .displayStyle(s.font(isBig ? 1.0625 : 1.2), color: t.ink, height: 1.35)
                  .copyWith(fontWeight: FontWeight.w600);
              final lineH = MediaQuery.textScalerOf(ctx).scale(style.fontSize!) * style.height!;
              if (box.maxHeight < gap + lineH + 1) return const SizedBox.shrink();
              return Padding(
                padding: EdgeInsets.only(top: gap),
                child: EvStaggerRise(
                  key: ValueKey('ev_detail_stagger_tagline_${card.id}'),
                  index: 1,
                  enabled: widget.enableAnimations,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: textW),
                    child: Text(
                      d.tagline!.trim(),
                      key: const Key('ev_detail_tagline'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      SizedBox(height: gap),
      EvStaggerRise(
        key: ValueKey('ev_detail_stagger_meta_${card.id}'),
        index: 1,
        enabled: widget.enableAnimations,
        child: _buildMetaLine(t, s, card),
      ),
      if (card.overview?.trim().isNotEmpty ?? false) ...[
        SizedBox(height: gap),
        EvStaggerRise(
          key: ValueKey('ev_detail_stagger_overview_${card.id}'),
          index: 2,
          enabled: widget.enableAnimations,
          child: _buildOverview(ctx, t, s, card.overview!.trim(), maxLines: overviewLines),
        ),
      ],
      if (isSeries && resLine.isNotEmpty) ...[
        SizedBox(height: s.rem(isBig ? 0.5 : 0.75)),
        EvStaggerRise(
          key: ValueKey('ev_detail_stagger_resume_${card.id}'),
          index: 2,
          enabled: widget.enableAnimations,
          child: Text(
            resLine,
            key: const Key('ev_detail_resume_line'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t
                .bodyStyle(
                  isBig ? s.fontLabel : s.font(0.9375),
                  fontWeight: FontWeight.w600,
                  color: t.ink2,
                )
                .copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
          ),
        ),
      ],
      SizedBox(height: gap),
      actions,
      if (widget.actionError?.isNotEmpty ?? false) ...[
        SizedBox(height: s.rem(0.65)),
        EvGlass(
          key: const Key('ev_detail_action_error'),
          solid: true,
          borderRadius: BorderRadius.circular(s.rem(0.625)),
          borderColor: const Color.fromRGBO(229, 72, 77, 0.55),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.875), vertical: s.rem(0.4375)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.actionError!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w500, color: t.ink),
                ),
              ),
              if (widget.onDismissActionError != null) ...[
                SizedBox(width: s.rem(0.5)),
                Semantics(
                  button: true,
                  label: '关闭错误提示',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const Key('ev_detail_action_error_dismiss'),
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onDismissActionError,
                      child: Padding(
                        padding: EdgeInsets.all(s.rem(0.125)),
                        child: EvIcon(EvIcons.x, size: s.rem(0.875), color: t.ink2),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
      if (dirs.isNotEmpty || acts.isNotEmpty) ...[
        SizedBox(height: gap),
        Builder(
          builder: (_) {
            final seenIds = <String, int>{};
            Key creditKey(String id) {
              final count = (seenIds[id] ?? 0) + 1;
              seenIds[id] = count;
              return Key(
                count == 1 ? 'ev_detail_credit_$id' : 'ev_detail_credit_${id}_$count',
              );
            }
            return Wrap(
              key: const Key('ev_detail_credits'),
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: s.rem(0.2),
              children: [
                if (dirs.isNotEmpty) ...[
                  Padding(padding: EdgeInsets.only(right: s.rem(0.45)), child: Text('导演', style: credLbl)),
                  for (var i = 0; i < dirs.length; i++) ...[
                    if (i > 0) Text('、', style: sepStyle),
                    _EvPersonNameLink(
                      key: creditKey(dirs[i].id),
                      person: dirs[i],
                      onTap: widget.onOpenPerson != null ? () => widget.onOpenPerson!(dirs[i]) : null,
                    ),
                  ],
                ],
                if (dirs.isNotEmpty && acts.isNotEmpty) SizedBox(width: s.rem(1.25)),
                if (acts.isNotEmpty) ...[
                  Padding(padding: EdgeInsets.only(right: s.rem(0.45)), child: Text('主演', style: credLbl)),
                  for (var i = 0; i < acts.length; i++) ...[
                    if (i > 0) Text('、', style: sepStyle),
                    _EvPersonNameLink(
                      key: creditKey(acts[i].id),
                      person: acts[i],
                      onTap: widget.onOpenPerson != null ? () => widget.onOpenPerson!(acts[i]) : null,
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final row in rows)
          row is Flexible || identical(row, actions)
              ? row
              : ConstrainedBox(constraints: BoxConstraints(maxWidth: textW), child: row),
      ],
    );
  }

  Widget _buildOverview(BuildContext ctx, EvTheme t, EvScale s, String overview, {required int maxLines}) {
    final isBig = s.isBig;
    final maxWLimit = s.rem(isBig ? 30 : 40);
    final style = t.bodyStyle(
      isBig ? s.fontBody : s.font(1.0),
      color: t.ink2,
      height: isBig ? 1.5 : 1.65,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWLimit),
      child: LayoutBuilder(
        builder: (layoutCtx, constraints) {
          final maxW = constraints.hasBoundedWidth && constraints.maxWidth > 0 ? constraints.maxWidth : maxWLimit;
          final painter = TextPainter(
            text: TextSpan(text: overview, style: style),
            maxLines: maxLines,
            textDirection: Directionality.of(layoutCtx),
            textScaler: MediaQuery.textScalerOf(layoutCtx),
          )..layout(maxWidth: maxW);
          final truncated = painter.didExceedMaxLines;
          final preview = Text(
            overview,
            key: const Key('ev_detail_overview'),
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
          if (!truncated) return preview;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openOverviewDialog(overview),
                  child: preview,
                ),
              ),
              SizedBox(height: s.rem(0.3)),
              Focus(
                onKeyEvent: (_, event) {
                  if (evIsActivateKey(event)) {
                    _openOverviewDialog(overview);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Semantics(
                  button: true,
                  label: '展开全部简介',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const Key('ev_detail_overview_expand'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _openOverviewDialog(overview),
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: s.rem(0.1)),
                        child: Text(
                          '展开全部',
                          style: t.bodyStyle(s.fontBody, fontWeight: FontWeight.w600, color: t.ink),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openOverviewDialog(String overview) {
    final hostTheme = EvTheme.of(context);
    final d = widget.detail;
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭简介',
      transitionDuration: EvDurations.fast,
      barrierColor: hostTheme.isPaper
          ? const Color.fromRGBO(250, 249, 245, 0.65)
          : const Color.fromRGBO(0, 0, 0, 0.55),
      pageBuilder: (dialogCtx, _, _) => _EvOverviewDialog(
        title: d.card.title,
        tagline: d.tagline?.trim(),
        overview: overview,
      ),
    );
  }

  Widget _buildTitleArt(
    EvTheme t,
    EvScale s,
    MediaCard card, {
    required bool compactH,
    required double maxH,
  }) {
    final isBig = s.isBig;
    final logo = card.art.logo;
    final maxW = s.rem(isBig ? 14.0 : 25.0);
    final wmStyle = t.displayStyle(
      s.font(isBig ? 2.25 : (compactH ? 3.1 : 3.6)),
      color: t.ink,
      height: 1.06,
    );
    Widget wordmark(int maxLines) => Text(
      card.title,
      key: const Key('ev_detail_wordmark'),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: wmStyle,
    );
    // One whole line with an ellipsis beats a second line cut in half.
    Widget wm() => isBig && card.kind == MediaKind.series
        ? LayoutBuilder(
            builder: (ctx, box) {
              final lineH = MediaQuery.textScalerOf(ctx).scale(wmStyle.fontSize!) * wmStyle.height!;
              return wordmark(box.maxHeight < lineH * 2 ? 1 : 2);
            },
          )
        : wordmark(2);
    if (t.isPaper || logo == null || _failedLogoKey == logo.cacheKey) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Align(
          alignment: Alignment.bottomLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: wm(),
        ),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
      child: Align(
        alignment: Alignment.bottomLeft,
        widthFactor: 1,
        heightFactor: 1,
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [
            if (!t.isPaper && t.glassBlur)
              ExcludeSemantics(
                child: IgnorePointer(
                  child: Transform.translate(
                    offset: Offset(0, s.rem(0.25)),
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: ColorFiltered(
                        colorFilter: const ColorFilter.mode(Color.fromRGBO(0, 0, 0, 0.45), BlendMode.srcIn),
                        child: Image(
                          image: logo.image,
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomLeft,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Image(
              key: ValueKey<String>('ev_detail_logo_${logo.cacheKey}'),
              image: logo.image,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              frameBuilder: EvLateTitle.standIn(wm),
              errorBuilder: (_, _, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _failedLogoKey != logo.cacheKey) setState(() => _failedLogoKey = logo.cacheKey);
                });
                return wm();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetaLine(EvTheme t, EvScale s, MediaCard card) {
    final isBig = s.isBig;
    final metaFont = isBig ? s.fontBody : s.font(1.0);
    final ts = t.bodyStyle(metaFont, fontWeight: FontWeight.w500, color: t.ink2);
    final items = <Widget>[];
    if (card.score != null && card.score! > 0) {
      items.add(
        Text(
          '★ ${card.score!.toStringAsFixed(1)}',
          style: t.bodyStyle(metaFont, fontWeight: FontWeight.w700, color: const Color(0xFFF5C451)),
        ),
      );
    }
    if (card.year != null) items.add(Text('${card.year}', style: ts));
    if (card.genres.isNotEmpty) items.add(Text(card.genres.take(3).join(' / '), style: ts));
    final runtime = playback_rules.runtimeLabel(card.duration);
    if (card.kind == MediaKind.movie && runtime != null) {
      items.add(Text(runtime, style: ts));
      if (_hasResume && _resumeLine.isNotEmpty) {
        items.add(
          Text(
            _resumeLine,
            key: const Key('ev_detail_movie_remaining'),
            style: t
                .bodyStyle(metaFont, fontWeight: FontWeight.w600, color: t.ink)
                .copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
          ),
        );
      }
    } else if (card.kind == MediaKind.series) {
      final sc = widget.seasonsCount ?? card.childCount, ec = widget.detail.episodeCount;
      final parts = [if (sc != null && sc > 0) '$sc 季', if (ec != null && ec > 0) '$ec 集'];
      if (parts.isNotEmpty) items.add(Text(parts.join(' · '), style: ts));
    } else if (card.kind == MediaKind.collection) {
      final n = widget.detail.collectionItems.isNotEmpty ? widget.detail.collectionItems.length : card.childCount;
      if (n != null && n > 0) items.add(Text('$n 部', style: ts));
    }
    if (card.rating?.trim().isNotEmpty ?? false) items.add(Text(card.rating!.trim(), style: ts));

    final q = widget.quality ?? card.quality;
    final activeVer = widget.activeVersion;
    final hasVersionButton = widget.versionCount > 1 && activeVer != null;
    final allSpecBadges = activeVer != null
        ? loadingSpecBadges(activeVer)
        : (q != null ? mediaSpecBadges(q) : const <MediaSpecBadge>[]);
    // When the version selector button is shown, it already displays resolution
    // and video range badges; keep only audio spec badges in the info row.
    final specBadges = hasVersionButton
        ? [for (final b in allSpecBadges) if (b == MediaSpecBadge.dolbyAtmos) b]
        : allSpecBadges;
    final onDark = !t.isPaper || t.onImage;
    if (specBadges.isNotEmpty) {
      items.add(
        EvSpecBadgeRow(
          key: const Key('ev_detail_spec_badges'),
          badges: specBadges,
          onDark: onDark,
          spacing: s.rem(0.5),
        ),
      );
    }
    final res = q?.resolution?.trim();
    if (!hasVersionButton &&
        res != null &&
        res.isNotEmpty &&
        !allSpecBadges.contains(MediaSpecBadge.uhd4k)) {
      items.add(EvNeutralSpecBadge(label: res, onDark: onDark));
    }
    final aud = (activeVer?.audioLabel ?? q?.audioLabel)?.trim();
    if (aud != null && aud.isNotEmpty && !allSpecBadges.contains(MediaSpecBadge.dolbyAtmos)) {
      items.add(EvNeutralSpecBadge(label: aud, onDark: onDark));
    }

    // Inline movie franchise/collection link (single mention per v2 spec)
    final col = widget.detail.collection;
    if (col != null) {
      items.add(
        EvInteractive(
          key: const Key('ev_detail_collection_link'),
          label: '${col.displayName} · 第 ${col.position} 部',
          onTap: widget.onOpenCollection != null ? () => widget.onOpenCollection!(col.id) : null,
          builder: (_, hov, _) => Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: hov ? t.ink : t.line, width: 1)),
            ),
            child: Text(
              '${col.displayName} · 第 ${col.position} 部',
              style: t.bodyStyle(metaFont, fontWeight: FontWeight.w500, color: t.ink),
            ),
          ),
        ),
      );
    }

    return Wrap(
      key: const Key('ev_detail_meta'),
      spacing: s.rem(0.85),
      runSpacing: s.rem(0.4),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }

  Widget _buildActions(EvTheme t, EvScale s) {
    final isBig = s.isBig;
    final onImage = !t.isPaper;
    final hasResume = _hasResume;
    final resLine = _resumeLine;
    final playProgress = hasResume ? _resumeFraction : 0.0;
    final playTooltip = resLine.isNotEmpty ? resLine : '播放';

    return Wrap(
      key: const Key('ev_detail_actions'),
      spacing: s.rem(isBig ? 0.5 : 0.625),
      runSpacing: s.rem(0.5),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Focus(
          skipTraversal: true,
          canRequestFocus: false,
          onKeyEvent: (_, e) {
            if (e is! KeyDownEvent) return KeyEventResult.ignored;
            final dir = EvKeyMapper.directionFor(e.logicalKey);
            if (dir == TraversalDirection.up && widget.onUpToTopRight != null) {
              return widget.onUpToTopRight!()
                  ? KeyEventResult.handled
                  : KeyEventResult.ignored;
            }
            if (dir == TraversalDirection.left && widget.onLeftAtStart != null) {
              widget.onLeftAtStart!();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Builder(
            builder: (c) => EvPlayButton(
              key: const Key('ev_detail_play_btn'),
              focusNode: widget.playFocusNode,
              progress: playProgress,
              tooltip: playTooltip,
              semanticLabel: playTooltip,
              onImage: onImage,
              onPressed: () => _play(c),
            ),
          ),
        ),
        if (hasResume)
          Builder(
            builder: (c) => EvIconButton.restart(
              key: const Key('ev_detail_restart_btn'),
              onImage: onImage,
              onPressed: () => _restart(c),
            ),
          ),
        if (widget.versionCount > 1 && widget.activeVersion != null)
          Builder(
            key: widget.versionButtonKey,
            builder: (c) => EvVersionButton(
              key: const Key('ev_detail_version_btn'),
              activeVersion: widget.activeVersion!,
              totalCount: widget.versionCount,
              onPressed: () {
                final box = c.findRenderObject() as RenderBox?;
                final rect = box != null && box.hasSize
                    ? (box.localToGlobal(Offset.zero) & box.size)
                    : Rect.fromLTWH(s.gutter, s.vh(68), s.rem(14), s.rem(3.0));
                widget.onOpenVersionPicker?.call(rect);
              },
            ),
          ),
        if (widget.showSubtitlePicker && widget.onOpenSubtitlePicker != null)
          Builder(
            key: widget.subtitleButtonKey,
            builder: (c) => _EvSubtitleChipButton(
              key: const Key('ev_detail_sub_btn'),
              label: widget.subtitleChipLabel,
              onPressed: () {
                final box = c.findRenderObject() as RenderBox?;
                final rect = box != null && box.hasSize
                    ? (box.localToGlobal(Offset.zero) & box.size)
                    : Rect.fromLTWH(s.gutter + s.rem(12), s.vh(68), s.rem(8), s.rem(3.0));
                widget.onOpenSubtitlePicker!(rect);
              },
            ),
          ),
        EvToggleIconButton.favorite(
          key: const Key('ev_detail_favorite_btn'),
          value: widget.isFavorite,
          onImage: onImage,
          onChanged: widget.favoriteBusy || widget.onToggleFavorite == null
              ? null
              : (_) => widget.onToggleFavorite!(),
        ),
        EvToggleIconButton.watched(
          key: const Key('ev_detail_played_btn'),
          value: widget.isPlayed,
          onImage: onImage,
          onChanged: widget.playedBusy || widget.onTogglePlayed == null
              ? null
              : (_) => widget.onTogglePlayed!(),
        ),
        if (widget.showDownload)
          EvDownloadButton(
            key: const Key('ev_detail_download_btn'),
            phase: widget.downloadPhase,
            progress: widget.downloadProgress,
            sizeLabel: widget.downloadSizeLabel,
            onImage: onImage,
            onStartDownload: widget.onStartDownload,
            onDownloadingTap: widget.onDownloadingTap,
            onConfirmDelete: widget.onConfirmDeleteDownload,
          ),
        if (evCanDelete(context, widget.detail.card))
          EvDeleteMarkButton(
            key: const Key('ev_detail_delete_btn'),
            card: widget.detail.card,
            onImage: onImage,
          ),
      ],
    );
  }

  Widget _buildBgCtl(EvTheme t, EvScale s) {
    final trText = widget.trailerLive
        ? (widget.isTrailerClip
            ? '预告片'
            : (widget.trailerShortLabel ?? '正片片段'))
        : '${widget.countdownSeconds} 秒后播放${widget.isTrailerClip ? '预告' : '片段'}';
    final ringP = widget.trailerLive
        ? 1.0
        : (widget.countdownTotalSeconds > 0
            ? (1.0 - widget.countdownSeconds / widget.countdownTotalSeconds).clamp(0.0, 1.0)
            : 0.0);

    return Row(
      key: const Key('ev_detail_bgctl'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.canTrailer)
          Semantics(
            button: true,
            label: widget.trailerLive ? '$trText，点击停止' : trText,
            child: Focus(
              onKeyEvent: (_, e) {
                if (!evIsActivateKey(e)) return KeyEventResult.ignored;
                widget.onToggleTrailer();
                return KeyEventResult.handled;
              },
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: const Key('ev_detail_trailer_btn'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onToggleTrailer,
                  child: EvGlass(
                    borderRadius: BorderRadius.circular(999),
                    padding: EdgeInsets.fromLTRB(s.rem(0.45), 0, s.rem(0.9), 0),
                    child: SizedBox(
                      height: s.rem(2.25),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: s.rem(0.55),
                        children: [
                          if (widget.trailerLive)
                            SizedBox(
                              key: const Key('ev_detail_trailer_stop'),
                              width: s.rem(1.4),
                              height: s.rem(1.4),
                              child: Center(
                                child: Container(
                                  width: s.rem(0.625),
                                  height: s.rem(0.625),
                                  decoration: BoxDecoration(
                                    color: t.ink,
                                    borderRadius: BorderRadius.circular(s.rem(0.125)),
                                  ),
                                ),
                              ),
                            )
                          else
                            SizedBox(
                              key: const Key('ev_detail_trailer_ring'),
                              width: s.rem(1.4),
                              height: s.rem(1.4),
                              child: CustomPaint(
                                painter: EvRingProgressPainter(
                                  progress: ringP,
                                  trackColor: t.ink.withValues(alpha: 0.25),
                                  progressColor: t.ink,
                                  strokeWidth: 2.2,
                                ),
                              ),
                            ),
                          Text(
                            trText,
                            style: t.bodyStyle(
                              s.font(0.875),
                              fontWeight: FontWeight.w500,
                              color: widget.trailerLive ? t.ink : t.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _EvSubtitleChipButton extends StatefulWidget {
  const _EvSubtitleChipButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  State<_EvSubtitleChipButton> createState() => _EvSubtitleChipButtonState();
}

class _EvSubtitleChipButtonState extends State<_EvSubtitleChipButton> {
  bool _hovered = false, _focused = false, _pressed = false;
  bool get _hi => _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final radius = BorderRadius.circular(t.isPaper ? s.rem(0.625) : 999.0);
    final Color fgColor;
    final Color bgColor;
    final Color borderColor;
    List<BoxShadow>? shadows;
    var useGlass = false;

    if (t.isPaper && t.onImage) {
      fgColor = Colors.white;
      bgColor = Color.fromRGBO(255, 255, 255, _hi ? 0.24 : 0.14);
      borderColor = const Color.fromRGBO(255, 255, 255, 0.28);
      useGlass = true;
    } else if (t.isPaper) {
      fgColor = t.ink;
      bgColor = _hi ? const Color(0xFFF0EEE6) : Colors.white;
      borderColor = const Color(0xFFD1CFC5);
    } else {
      fgColor = t.ink;
      bgColor = _hi ? t.fill3 : t.glass;
      borderColor = t.glassBorder;
      shadows = t.glassShadow;
      useGlass = !_hi;
    }

    final inner = SizedBox(
      height: s.buttonHeight,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: s.rem(0.45),
          children: [
            EvIcon(EvIcons.cc, size: s.rem(1.125), color: fgColor),
            Text(
              widget.label,
              maxLines: 1,
              style: t.bodyStyle(s.fontBody, fontWeight: FontWeight.w600, color: fgColor),
            ),
            EvIcon(EvIcons.down, size: s.rem(0.875), color: fgColor.withValues(alpha: fgColor.a * 0.6)),
          ],
        ),
      ),
    );

    final surface = useGlass
        ? EvGlass(
            borderRadius: radius,
            color: bgColor,
            borderColor: borderColor,
            shadows: shadows,
            blurSigma: t.isPaper ? 20 : null,
            child: inner,
          )
        : AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.soft,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: radius,
              border: Border.all(color: borderColor),
              boxShadow: shadows,
            ),
            child: inner,
          );

    return Semantics(
      button: true,
      label: '选择字幕，当前 ${widget.label}',
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onPressed();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() { _hovered = false; _pressed = false; }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onPressed,
            child: AnimatedScale(
              scale: _pressed ? 0.94 : _hi ? 1.03 : 1.0,
              duration: EvDurations.normal,
              curve: EvCurves.spring,
              child: surface,
            ),
          ),
        ),
      ),
    );
  }
}

class _EvOverviewDialog extends StatelessWidget {
  const _EvOverviewDialog({
    required this.title,
    this.tagline,
    required this.overview,
  });

  final String title;
  final String? tagline;
  final String overview;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final maxH = math.max(s.rem(18), s.vh(68));
    return Center(
      child: Padding(
        padding: EdgeInsets.all(s.rem(2)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: s.rem(38), maxHeight: maxH),
          child: EvGlass(
            key: const Key('ev_detail_overview_dialog'),
            solid: true,
            borderRadius: BorderRadius.circular(s.rem(1.25)),
            padding: EdgeInsets.all(s.rem(1.5)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.shelfStyle(s.font(1.25))),
                    ),
                    SizedBox(width: s.rem(0.75)),
                    EvButton.ghost(
                      key: const Key('ev_detail_overview_dialog_close'),
                      icon: EvIcons.x,
                      small: true,
                      round: true,
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                if (tagline != null && tagline!.isNotEmpty) ...[
                  SizedBox(height: s.rem(0.5)),
                  Text(tagline!, style: t.serifStyle(s.font(1.0625), fontStyle: FontStyle.italic, color: t.ink3, height: 1.5)),
                ],
                SizedBox(height: s.rem(1)),
                Flexible(
                  child: SingleChildScrollView(
                    child: Text(
                      overview,
                      key: const Key('ev_detail_overview_dialog_text'),
                      style: t.bodyStyle(s.font(1.0625), color: t.ink2, height: 1.75),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EvPersonNameLink extends StatefulWidget {
  const _EvPersonNameLink({super.key, required this.person, this.onTap});
  final PersonCredit person;
  final VoidCallback? onTap;
  @override
  State<_EvPersonNameLink> createState() => _EvPersonNameLinkState();
}

class _EvPersonNameLinkState extends State<_EvPersonNameLink> {
  bool _hovered = false, _focused = false;
  bool get _hi => _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final clickable = widget.onTap != null;
    final style = t.bodyStyle(s.font(0.9375), color: _hi && clickable ? t.ink : t.ink3, height: 1.5).copyWith(
      decoration: _hi && clickable ? TextDecoration.underline : TextDecoration.none,
      decorationColor: t.ink2,
    );
    if (!clickable) return Text(widget.person.name, style: style);
    return Semantics(
      button: true,
      label: widget.person.name,
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, event) {
          if (!evIsActivateKey(event)) return KeyEventResult.ignored;
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Text(widget.person.name, style: style),
          ),
        ),
      ),
    );
  }
}
