import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Colors, Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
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
    required this.countdownSeconds,
    required this.countdownTotalSeconds,
    required this.onToggleTrailer,
    required this.onPlay,
    this.isFavorite = false,
    this.isPlayed = false,
    this.favoriteBusy = false,
    this.playedBusy = false,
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
  });

  final MediaDetail detail;
  final List<PersonCredit> people;
  final int? seasonsCount;
  final MediaQuality? quality;
  final int? nextUpSeasonNumber;
  final EpisodeCard? nextUpEpisode;
  final String subtitleChipLabel;
  final bool showSubtitlePicker;
  final GlobalKey? subtitleButtonKey;
  final void Function(Rect anchorRect)? onOpenSubtitlePicker;
  final int backdropCount, backdropIndex, countdownSeconds, countdownTotalSeconds;
  final bool canTrailer, isTrailerClip, trailerLive;
  final bool isFavorite, isPlayed, favoriteBusy, playedBusy;
  final String? actionError;
  final VoidCallback? onDismissActionError;
  final ValueChanged<int> onSelectBackdrop;
  final VoidCallback onToggleTrailer;
  final void Function(PlayTarget target, CardArtwork art, Rect? origin) onPlay;
  final VoidCallback? onToggleFavorite, onTogglePlayed;
  final MediaVersion? activeVersion;
  final int versionCount;
  final GlobalKey? versionButtonKey;
  final void Function(Rect anchorRect)? onOpenVersionPicker;
  final ValueChanged<String>? onOpenCollection;
  final ValueChanged<PersonCredit>? onOpenPerson;
  final FocusNode? playFocusNode;
  final bool Function()? onUpToTopRight;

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
    final outerTheme = EvTheme.of(context);
    final isPaper = outerTheme.isPaper;
    final s = EvScale.of(context);
    final isSeries = widget.detail.card.kind == MediaKind.series;
    final stripReserve = isSeries ? s.rem(19.25) : s.rem(10.5);
    final heroH = math.max(s.rem(22.0), s.vh(100) - stripReserve);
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
          final infoW = math.min(math.min(s.rem(44), maxW * 0.50), math.max(0.0, maxW - s.gutter * 2));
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
                    width: maxW * 0.66,
                    child: IgnorePointer(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          EvArtwork(
                            plan: paperPlan,
                            overrideFit: BoxFit.cover,
                            animateFade: false,
                            showFallbackTitle: false,
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                stops: const [0.0, 0.38],
                                colors: [t.bg, t.bg.withValues(alpha: 0.0)],
                              ),
                            ),
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                stops: const [0.0, 0.26],
                                colors: [t.bg, t.bg.withValues(alpha: 0.0)],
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
                top: s.rem(5.75),
                bottom: s.rem(1.25),
                width: infoW,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    reverse: true,
                    child: _buildInfo(ctx, t, s, compactH: compactH),
                  ),
                ),
              ),
              if (widget.backdropCount > 1 || widget.canTrailer)
                Positioned(
                  right: s.gutter,
                  bottom: s.rem(1.5),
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
  }

  Widget _buildInfo(BuildContext ctx, EvTheme t, EvScale s, {required bool compactH}) {
    final d = widget.detail, card = d.card;
    final gap = s.rem(compactH ? 0.85 : 1.05);
    List<PersonCredit> byRole(List<String> keys, int cap) =>
        widget.people.where((p) => keys.contains(p.role.trim().toLowerCase()) && p.name.trim().isNotEmpty).take(cap).toList();
    final dirs = byRole(const ['director', '导演'], 2), acts = byRole(const ['actor', '主演', '演员'], 4);
    final credLbl = t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: t.ink2, height: 1.5);
    final sepStyle = t.bodyStyle(s.font(0.9375), color: t.ink3, height: 1.5);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTitleArt(t, s, card, compactH: compactH),
        if (d.tagline?.trim().isNotEmpty ?? false) ...[
          SizedBox(height: gap),
          Text(
            d.tagline!.trim(),
            key: const Key('ev_detail_tagline'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.displayStyle(s.rem(1.2), color: t.ink, height: 1.35).copyWith(fontWeight: FontWeight.w600),
          ),
        ],
        SizedBox(height: gap),
        _buildMetaLine(t, s, card),
        if (card.overview?.trim().isNotEmpty ?? false) ...[
          SizedBox(height: gap),
          _buildOverview(ctx, t, s, card.overview!.trim(), maxLines: compactH ? 2 : 3),
        ],
        SizedBox(height: gap),
        _buildActions(t, s),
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
          Wrap(
            key: const Key('ev_detail_credits'),
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: s.rem(0.2),
            children: [
              if (dirs.isNotEmpty) ...[
                Padding(padding: EdgeInsets.only(right: s.rem(0.45)), child: Text('导演', style: credLbl)),
                for (var i = 0; i < dirs.length; i++) ...[
                  if (i > 0) Text('、', style: sepStyle),
                  _EvPersonNameLink(
                    key: Key('ev_detail_credit_${dirs[i].id}'),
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
                    key: Key('ev_detail_credit_${acts[i].id}'),
                    person: acts[i],
                    onTap: widget.onOpenPerson != null ? () => widget.onOpenPerson!(acts[i]) : null,
                  ),
                ],
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildOverview(BuildContext ctx, EvTheme t, EvScale s, String overview, {required int maxLines}) {
    final style = t.bodyStyle(s.rem(1.0), color: t.ink2, height: 1.65);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: s.rem(40)),
      child: LayoutBuilder(
        builder: (layoutCtx, constraints) {
          final maxW = constraints.hasBoundedWidth && constraints.maxWidth > 0 ? constraints.maxWidth : s.rem(40);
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
                          style: t.bodyStyle(s.rem(0.9375), fontWeight: FontWeight.w600, color: t.ink),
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

  Widget _buildTitleArt(EvTheme t, EvScale s, MediaCard card, {required bool compactH}) {
    final logo = card.art.logo;
    final maxH = s.rem(compactH ? 6.0 : 7.5);
    Widget wm() => Text(
      card.title,
      key: const Key('ev_detail_wordmark'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: t.displayStyle(s.rem(compactH ? 3.1 : 3.6), color: t.ink, height: 1.06),
    );
    if (logo == null || _failedLogoKey == logo.cacheKey) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Align(alignment: Alignment.bottomLeft, child: wm()),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: s.rem(25), maxHeight: maxH),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [
            if (!t.isPaper)
              ExcludeSemantics(
                child: IgnorePointer(
                  child: Transform.translate(
                    offset: Offset(0, s.rem(0.3)),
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
    final ts = t.bodyStyle(s.rem(1.0), fontWeight: FontWeight.w500, color: t.ink2);
    final items = <Widget>[];
    if (card.score != null && card.score! > 0) {
      items.add(
        Text(
          '★ ${card.score!.toStringAsFixed(1)}',
          style: t.bodyStyle(s.rem(1.0), fontWeight: FontWeight.w700, color: const Color(0xFFF5C451)),
        ),
      );
    }
    if (card.year != null) items.add(Text('${card.year}', style: ts));
    if (card.genres.isNotEmpty) items.add(Text(card.genres.take(3).join(' / '), style: ts));
    if (card.kind == MediaKind.movie && card.duration != null && card.duration! > Duration.zero) {
      items.add(Text('${math.max(1, card.duration!.inMinutes)} 分钟', style: ts));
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
    final res = q?.resolution?.trim(), rng = q?.videoRange?.trim(), aud = q?.audioLabel?.trim();
    if (rng != null && rng.isNotEmpty) {
      final isDv = rng.toLowerCase().contains('dolby') || rng.contains('杜比');
      items.add(EvQualityBadge(label: isDv ? 'DOLBY VISION' : rng, kind: isDv ? EvQualityBadgeKind.dolbyVision : EvQualityBadgeKind.standard));
    }
    if (res != null && res.isNotEmpty) items.add(EvQualityBadge(label: res));
    if (aud != null && aud.isNotEmpty) items.add(EvQualityBadge(label: aud));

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
              style: t.bodyStyle(s.rem(1.0), fontWeight: FontWeight.w500, color: t.ink),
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
    final d = widget.detail, res = d.resume;
    final isSeries = d.card.kind == MediaKind.series;

    String pri;
    String? sec;
    double? prog;

    if (isSeries) {
      final targetEpNum = res?.target.episodeNumber ?? d.playTarget?.episodeNumber ?? widget.nextUpEpisode?.episodeNumber;
      final targetSeasonNum = widget.nextUpSeasonNumber ?? res?.card.seasonNumber ?? widget.nextUpEpisode?.card.seasonNumber;
      if (targetSeasonNum != null && targetEpNum != null) {
        pri = '第 $targetSeasonNum 季 第 $targetEpNum 集';
      } else if (targetEpNum != null) {
        pri = '第 $targetEpNum 集';
      } else {
        pri = '播放';
      }
      final resPos = res?.position ?? widget.nextUpEpisode?.resumePosition;
      final resDur = res?.duration ?? widget.nextUpEpisode?.card.duration;
      if (resPos != null && resPos > Duration.zero && resDur != null && resDur > Duration.zero) {
        final rem = resDur > resPos ? resDur - resPos : Duration.zero;
        sec = '· 剩 ${math.max(1, rem.inMinutes)} 分钟';
        prog = (resPos.inMilliseconds / resDur.inMilliseconds).clamp(0.0, 1.0);
      }
    } else {
      pri = '播放';
      final tot = res?.duration ?? d.card.duration;
      if (res != null && res.position > Duration.zero && tot != null && tot > Duration.zero) {
        final rem = tot > res.position ? tot - res.position : Duration.zero;
        sec = '· 剩 ${math.max(1, rem.inMinutes)} 分钟';
        prog = EvCard.resumeProgress(res);
      }
    }

    return Wrap(
      spacing: s.rem(0.65),
      runSpacing: s.rem(0.5),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Focus(
          skipTraversal: true,
          canRequestFocus: false,
          onKeyEvent: (_, e) {
            if (widget.onUpToTopRight == null) return KeyEventResult.ignored;
            if (e is KeyDownEvent &&
                EvKeyMapper.directionFor(e.logicalKey) == TraversalDirection.up) {
              return widget.onUpToTopRight!()
                  ? KeyEventResult.handled
                  : KeyEventResult.ignored;
            }
            return KeyEventResult.ignored;
          },
          child: Builder(
            builder: (c) => EvButton.primary(
              key: const Key('ev_detail_play_btn'),
              focusNode: widget.playFocusNode,
              icon: EvIcons.play,
              label: pri,
              secondaryLabel: sec,
              progress: prog,
              onPressed: () => _play(c),
            ),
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
        _EvDetailActionButton(
          key: const Key('ev_detail_favorite_btn'),
          icon: widget.isFavorite ? EvIcons.star : EvIcons.plus,
          tooltip: widget.isFavorite ? '已加入片单' : '加入片单',
          active: widget.isFavorite,
          busy: widget.favoriteBusy,
          kind: _EvDetailActionKind.favorite,
          onPressed: widget.onToggleFavorite,
        ),
        _EvDetailActionButton(
          key: const Key('ev_detail_played_btn'),
          icon: EvIcons.check,
          tooltip: widget.isPlayed ? '已看' : '标为已看',
          active: widget.isPlayed,
          busy: widget.playedBusy,
          kind: _EvDetailActionKind.played,
          onPressed: widget.onTogglePlayed,
        ),
      ],
    );
  }

  Widget _buildBgCtl(EvTheme t, EvScale s) {
    final hasDots = widget.backdropCount > 1;
    final trText = widget.trailerLive
        ? (widget.isTrailerClip ? '预告片播放中 · 点此停止' : '正片片段 · 点此停止')
        : '${widget.countdownSeconds} 秒后播放${widget.isTrailerClip ? '预告' : '片段'}';
    final ringP = widget.trailerLive
        ? 1.0
        : (widget.countdownTotalSeconds > 0
            ? (1.0 - widget.countdownSeconds / widget.countdownTotalSeconds).clamp(0.0, 1.0)
            : 0.0);
    final liveBg = t.isPaper ? const Color(0xFFB5532F) : t.indBg;
    final liveFg = t.isPaper ? const Color(0xFFFFFFFF) : t.indFg;

    return Row(
      key: const Key('ev_detail_bgctl'),
      mainAxisSize: MainAxisSize.min,
      spacing: s.rem(0.9),
      children: [
        if (hasDots)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: s.rem(0.4),
            children: [
              for (var i = 0; i < widget.backdropCount; i++)
                Semantics(
                  button: true,
                  selected: i == widget.backdropIndex,
                  label: '第 ${i + 1} 张剧照',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: Key('ev_detail_bg_dot_$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onSelectBackdrop(i),
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: s.rem(0.4)),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          curve: EvCurves.out,
                          width: i == widget.backdropIndex ? s.rem(1.4) : s.rem(0.45),
                          height: s.rem(0.45),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: t.ink.withValues(alpha: 0.35),
                          ),
                          child: i == widget.backdropIndex
                              ? FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: widget.canTrailer && !widget.trailerLive ? ringP.clamp(0.12, 1.0) : 1.0,
                                  child: ColoredBox(color: t.ink),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (widget.canTrailer)
          Semantics(
            button: true,
            label: trText,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: const Key('ev_detail_trailer_btn'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onToggleTrailer,
                child: EvGlass(
                  borderRadius: BorderRadius.circular(999),
                  color: widget.trailerLive ? liveBg : null,
                  padding: EdgeInsets.fromLTRB(s.rem(0.4), 0, s.rem(0.9), 0),
                  child: SizedBox(
                    height: s.rem(2.25),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: s.rem(0.55),
                      children: [
                        SizedBox(
                          key: const Key('ev_detail_trailer_ring'),
                          width: s.rem(1.4),
                          height: s.rem(1.4),
                          child: CustomPaint(
                            painter: EvRingProgressPainter(
                              progress: ringP,
                              trackColor: widget.trailerLive ? liveFg.withValues(alpha: 0.25) : t.ink.withValues(alpha: 0.25),
                              progressColor: widget.trailerLive ? liveFg : t.ink,
                              strokeWidth: 2.2,
                            ),
                          ),
                        ),
                        Text(
                          trText,
                          style: t.bodyStyle(
                            s.rem(0.875),
                            fontWeight: FontWeight.w500,
                            color: widget.trailerLive ? liveFg : t.ink2,
                          ),
                        ),
                      ],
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
    final radius = BorderRadius.circular(999);
    final Color fgColor;
    final Color bgColor;
    final Color borderColor;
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
      bgColor = _hi ? t.fill3 : t.fill2;
      borderColor = t.glassBorder;
      useGlass = !_hi;
    }

    final inner = SizedBox(
      height: s.rem(3.0),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: s.rem(1.15)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: s.rem(0.45),
          children: [
            EvIcon(EvIcons.cc, size: s.rem(1.15), color: fgColor),
            Text(
              widget.label,
              maxLines: 1,
              style: t.bodyStyle(s.rem(1.0), fontWeight: FontWeight.w600, color: fgColor),
            ),
            EvIcon(EvIcons.down, size: s.rem(0.9), color: fgColor.withValues(alpha: fgColor.a * 0.6)),
          ],
        ),
      ),
    );

    final surface = useGlass
        ? EvGlass(borderRadius: radius, color: bgColor, borderColor: borderColor, blurSigma: t.isPaper ? 20 : null, child: inner)
        : AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.soft,
            decoration: BoxDecoration(color: bgColor, borderRadius: radius, border: Border.all(color: borderColor)),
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

enum _EvDetailActionKind { favorite, played }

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

class _EvDetailActionButton extends StatefulWidget {
  const _EvDetailActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.busy,
    required this.kind,
    required this.onPressed,
  });

  final EvIconData icon;
  final String tooltip;
  final bool active;
  final bool busy;
  final _EvDetailActionKind kind;
  final VoidCallback? onPressed;

  @override
  State<_EvDetailActionButton> createState() => _EvDetailActionButtonState();
}

class _EvDetailActionButtonState extends State<_EvDetailActionButton> {
  bool _hovered = false, _focused = false, _pressed = false;
  bool get _enabled => widget.onPressed != null;
  bool get _interactive => _enabled && !widget.busy;
  bool get _highlighted => _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final size = s.rem(3.0);
    final radius = BorderRadius.circular(999.0);

    final Color bg;
    final Color fg;
    Color? border;
    List<BoxShadow>? shadows;
    var useGlass = false;

    if (widget.active) {
      if (widget.kind == _EvDetailActionKind.favorite) {
        bg = _highlighted ? const Color(0xFFFFFFFF) : t.indBg;
        fg = t.isPaper ? const Color(0xFFB5532F) : t.indFg;
        border = t.isPaper ? const Color.fromRGBO(255, 255, 255, 0.45) : null;
      } else {
        bg = _highlighted ? (t.isPaper ? const Color(0xFFCC6848) : const Color(0xFFE08566)) : t.brand;
        fg = Colors.white;
        border = Color.fromRGBO(255, 255, 255, t.isPaper ? 0.30 : 0.22);
      }
    } else if (t.isPaper && t.onImage) {
      fg = Colors.white;
      bg = Color.fromRGBO(255, 255, 255, _highlighted ? 0.24 : 0.14);
      border = const Color.fromRGBO(255, 255, 255, 0.28);
      useGlass = true;
    } else if (t.isPaper) {
      fg = t.ink;
      bg = _highlighted ? t.fill2 : t.glassSolid;
      border = const Color(0xFFD1CFC5);
    } else {
      fg = t.ink;
      bg = _highlighted ? t.fill3 : t.fill2;
      border = t.glassBorder;
      shadows = t.glassShadow;
      useGlass = !_highlighted;
    }

    final body = SizedBox(
      width: size,
      height: size,
      child: Center(child: EvIcon(widget.icon, size: s.rem(1.125), color: fg)),
    );

    final surface = useGlass
        ? EvGlass(borderRadius: radius, color: bg, borderColor: border, shadows: shadows, blurSigma: t.isPaper ? 20 : null, child: body)
        : AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.soft,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: border != null ? Border.all(color: border, width: 1) : null,
              boxShadow: shadows,
            ),
            child: body,
          );

    Widget button = Focus(
      canRequestFocus: _enabled,
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (_, event) {
        if (!_interactive || !evIsActivateKey(event)) return KeyEventResult.ignored;
        widget.onPressed!();
        return KeyEventResult.handled;
      },
      child: MouseRegion(
        cursor: _interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() { _hovered = false; _pressed = false; }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _interactive ? (_) => setState(() => _pressed = true) : null,
          onTapUp: _interactive ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: _interactive ? () => setState(() => _pressed = false) : null,
          onTap: _interactive ? widget.onPressed : null,
          child: AnimatedScale(
            scale: !_interactive ? 1.0 : _pressed ? 0.94 : _highlighted ? 1.04 : 1.0,
            duration: EvDurations.normal,
            curve: EvCurves.spring,
            child: Opacity(opacity: _enabled ? 1.0 : 0.45, child: surface),
          ),
        ),
      ),
    );
    if (Overlay.maybeOf(context) != null) {
      button = Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 350),
        child: button,
      );
    }
    return Semantics(button: true, toggled: widget.active, enabled: _interactive, label: widget.tooltip, child: button);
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
