import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/detail/ev_theme_capsule.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_picker.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_port.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Full-bleed first-screen hero shared by the home page and zone pages.
///
/// Follows the "first row drives hero" model (no carousel, no pagination dots):
/// displays [active] (or [previewCard] while hovering/focusing a lower shelf
/// card) with a non-clipping title logo, metadata row, 2-line overview,
/// shared [resumeCaption] line, and [EvMediaActions] (`▶ ↺ ⓘ ♥ ⬇`).
class EvHero extends StatefulWidget {
  const EvHero({
    super.key,
    this.active,
    this.recommendations = const [],
    this.previewCard,
    this.isFavorite,
    this.onDetail,
    this.onPlay,
    this.onRestart,
    this.onToggleFavorite,
    this.onDownload,
    this.onOpenRail,
    this.onDownToLead,
    this.enableAnimations = true,
    this.playFocusNode,
  });

  /// Currently active hero recommendation (driven by the first shelf row).
  final HomeRecommendation? active;

  /// Fallback list when [active] is omitted (uses `.firstOrNull`).
  final List<HomeRecommendation> recommendations;

  /// Temporary preview card when hovering/focusing a card in a lower shelf.
  final MediaCard? previewCard;

  /// Optional optimistic favorite override for the displayed item.
  final bool? isFavorite;

  final VoidCallback? onDetail;
  final void Function(HomeRecommendation recommendation, Rect? origin)? onPlay;
  final void Function(HomeRecommendation recommendation, Rect? origin)? onRestart;
  final void Function(HomeRecommendation recommendation, bool favorite)? onToggleFavorite;
  final ValueChanged<HomeRecommendation>? onDownload;

  /// Called when pressing Left on `▶` to expand the left navigation rail.
  final VoidCallback? onOpenRail;

  /// Called when pressing Down from the hero actions to enter the first row.
  final VoidCallback? onDownToLead;

  final bool enableAnimations;
  final FocusNode? playFocusNode;

  @override
  State<EvHero> createState() => _EvHeroState();
}

class _EvHeroState extends State<EvHero> {
  final _versions = EvVersionPicker();
  String? _failedLogoKey;
  String? _initialStaggerCardId;
  bool _staggerConsumed = false;
  bool _longPressHandled = false;

  HomeRecommendation? get _displayed {
    final preview = widget.previewCard;
    if (preview != null) {
      return HomeRecommendation(
        card: preview,
        reason: RecommendationReason.daily,
      );
    }
    return widget.active ?? widget.recommendations.firstOrNull;
  }

  @override
  void didUpdateWidget(EvHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = (oldWidget.previewCard ??
            oldWidget.active?.card ??
            oldWidget.recommendations.firstOrNull?.card)
        ?.id;
    final newId = _displayed?.card.id;
    if (oldId != newId) _failedLogoKey = null;
  }

  void _handlePlay(HomeRecommendation rec, BuildContext btnContext) {
    final box = btnContext.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? (box.localToGlobal(Offset.zero) & box.size)
        : null;
    if (widget.onPlay != null) {
      widget.onPlay!(rec, origin);
      return;
    }
    final target = rec.resume?.target ?? PlayTarget(itemId: rec.card.id);
    unawaited(EvPlayer.open(context, target, origin: origin, art: rec.card.art));
  }

  void _handleRestart(HomeRecommendation rec, BuildContext btnContext) {
    final box = btnContext.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? (box.localToGlobal(Offset.zero) & box.size)
        : null;
    if (widget.onRestart != null) {
      widget.onRestart!(rec, origin);
      return;
    }
    final base = rec.resume?.target;
    final target = PlayTarget(
      itemId: base?.itemId ?? rec.card.id,
      startAt: Duration.zero,
      seriesId: base?.seriesId ?? rec.card.seriesId,
      seasonId: base?.seasonId ?? rec.card.seasonId,
      episodeNumber: base?.episodeNumber ?? rec.card.episodeNumber,
    );
    unawaited(EvPlayer.open(context, target, origin: origin, art: rec.card.art));
  }

  void _handleDetail(HomeRecommendation rec) {
    if (widget.onDetail != null) {
      widget.onDetail!();
      return;
    }
    EvScope.maybeOf(context)?.shell.openCard(rec.card);
  }

  bool _isOkKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.gameButtonA;

  KeyEventResult _handleHeroKey(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent && _isOkKey(key)) {
      _longPressHandled = false;
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent && _isOkKey(key)) {
      if (!_longPressHandled) {
        _longPressHandled = true;
        final rec = _displayed;
        if (rec != null) _handleDetail(rec);
      }
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown && widget.onDownToLead != null) {
      widget.onDownToLead!();
      return KeyEventResult.handled;
    }
    // Keep ← / → strictly inside the action row (EvMediaActions already handles
    // internal movement and ← at ▶; consume any unhandled → at the end).
    if (key == LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scale = EvScale.of(context);
    final isBig = scale.isBig;
    final displayed = _displayed;
    final heroHeight = math.max(0.0, scale.vh(100) - scale.peek);

    return SizedBox(
      key: const Key('ev_hero'),
      height: heroHeight,
      width: double.infinity,
      child: EvOnImage(
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _handleHeroKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth > 0
                  ? constraints.maxWidth
                  : scale.size.width;
              final maxH = constraints.maxHeight > 0
                  ? constraints.maxHeight
                  : heroHeight;
              final bbW = math.min(
                math.min(
                  scale.rem(isBig ? 32.0 : 46.0),
                  maxW * (isBig ? 0.62 : 0.52),
                ),
                math.max(0.0, maxW - scale.gutter * 2),
              );
              final topSafe = scale.rem(isBig ? 1.5 : 2.0);
              final bottomPad = scale.rem(isBig ? 1.5 : 2.25);
              final availH = math.max(0.0, maxH - topSafe - bottomPad);

              return Stack(
                fit: StackFit.expand,
                children: [
                  if (displayed != null)
                    Positioned(
                      left: scale.gutter,
                      top: topSafe,
                      bottom: bottomPad,
                      width: bbW,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: AnimatedSwitcher(
                          duration: widget.enableAnimations
                              ? EvDurations.heroSwap
                              : Duration.zero,
                          switchInCurve: EvCurves.out,
                          switchOutCurve: EvCurves.soft,
                          layoutBuilder: (cur, prev) => Stack(
                            alignment: Alignment.bottomLeft,
                            children: [...prev, ?cur],
                          ),
                          child: _buildBillboard(
                            context,
                            displayed,
                            scale,
                            availH: availH,
                          ),
                        ),
                      ),
                    ),
                  if (!isBig)
                    Positioned(
                      right: scale.gutter,
                      bottom: scale.rem(2.5),
                      child: _buildBgmControl(context, scale),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBillboard(
    BuildContext context,
    HomeRecommendation rec,
    EvScale scale, {
    required double availH,
  }) {
    final theme = EvTheme.of(context);
    final isBig = scale.isBig;
    final card = rec.card;
    final isPreview =
        widget.previewCard != null && widget.previewCard!.id == card.id;
    final resLine = resumeCaption(rec.resume);
    if (_initialStaggerCardId == null) {
      _initialStaggerCardId = card.id;
    } else if (_initialStaggerCardId != card.id) {
      _staggerConsumed = true;
    }
    final stagger = widget.enableAnimations && !_staggerConsumed && _initialStaggerCardId == card.id;

    // Reserve enough vertical space for meta, overview, resume line, and
    // actions so the title logo never overflows or clips at the top.
    final reservedBelowLogo = scale.rem(isBig ? 11.5 : 15.0);
    final targetLogoH = scale.rem(isBig ? 4.5 : 11.0);
    final logoMaxH = availH > 0
        ? math.min(targetLogoH, math.max(scale.rem(2.5), availH - reservedBelowLogo))
        : targetLogoH;

    return Column(
      key: ValueKey<String>('ev_hero_bb_${card.id}_${isPreview ? 'p' : 'r'}'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EvStaggerRise(
          index: 0,
          enabled: stagger,
          child: _buildTitleArtwork(theme, scale, card, maxH: logoMaxH),
        ),
        SizedBox(height: scale.rem(isBig ? 0.625 : 1.25)),
        EvStaggerRise(
          index: 1,
          enabled: stagger,
          child: _buildMetaLine(theme, scale, card),
        ),
        if (card.overview != null && card.overview!.trim().isNotEmpty) ...[
          SizedBox(height: scale.rem(isBig ? 0.5 : 1.0)),
          EvStaggerRise(
            index: 2,
            enabled: stagger,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: scale.rem(isBig ? 28.0 : 38.0),
              ),
              child: Text(
                card.overview!.trim(),
                key: const Key('ev_hero_overview'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(
                  isBig ? scale.fontBody : scale.font(1.125),
                  color: theme.ink2,
                  height: isBig ? 1.45 : 1.62,
                ),
              ),
            ),
          ),
        ],
        if (resLine.isNotEmpty) ...[
          SizedBox(height: scale.rem(isBig ? 0.5 : 0.875)),
          EvStaggerRise(
            index: 2,
            enabled: stagger,
            child: Text(
              resLine,
              key: const Key('ev_hero_resume_line'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme
                  .bodyStyle(
                    isBig ? scale.fontLabel : scale.font(0.9375),
                    fontWeight: FontWeight.w600,
                    color: theme.ink2,
                  )
                  .copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
            ),
          ),
        ],
        SizedBox(height: scale.rem(isBig ? 0.875 : 1.5)),
        EvStaggerRise(
          index: 3,
          enabled: stagger,
          onComplete: () => _staggerConsumed = true,
          child: _buildActions(context, scale, rec, resLine),
        ),
      ],
    );
  }

  Widget _buildTitleArtwork(
    EvTheme theme,
    EvScale scale,
    MediaCard card, {
    required double maxH,
  }) {
    final isBig = scale.isBig;
    final logo = card.art.logo;
    final maxW = scale.rem(isBig ? 14.0 : 32.0);
    if (logo == null || _failedLogoKey == logo.cacheKey) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Align(
          alignment: Alignment.bottomLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: _wordmark(theme, scale, card.title),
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
            if (theme.glassBlur)
              ExcludeSemantics(
                child: IgnorePointer(
                  child: Transform.translate(
                    offset: Offset(0, scale.rem(0.25)),
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: ColorFiltered(
                        colorFilter: const ColorFilter.mode(
                          Color.fromRGBO(0, 0, 0, 0.40),
                          BlendMode.srcIn,
                        ),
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
              key: ValueKey<String>('ev_hero_logo_${logo.cacheKey}'),
              image: logo.image,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              frameBuilder: EvLateTitle.standIn(
                () => _wordmark(theme, scale, card.title),
              ),
              errorBuilder: (_, _, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _failedLogoKey != logo.cacheKey) {
                    setState(() => _failedLogoKey = logo.cacheKey);
                  }
                });
                return _wordmark(theme, scale, card.title);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _wordmark(EvTheme theme, EvScale scale, String title) => Text(
    title,
    key: const Key('ev_hero_wordmark'),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: theme.displayStyle(
      scale.isBig ? scale.rem(2.25) : scale.rem(theme.isPaper ? 4.5 : 4.75),
      color: theme.ink,
      height: theme.isPaper ? 1.12 : 1.06,
    ),
  );

  Widget _buildMetaLine(EvTheme theme, EvScale scale, MediaCard card) {
    final ts = theme.bodyStyle(
      scale.isBig ? scale.fontBody : scale.font(1.0625),
      fontWeight: FontWeight.w500,
      color: theme.ink2,
    );
    final bits = <Widget>[];
    void add(Widget w) {
      if (bits.isNotEmpty) {
        bits.add(
          SizedBox(
            width: 1,
            height: scale.rem(0.875),
            child: ColoredBox(color: theme.fill3),
          ),
        );
      }
      bits.add(w);
    }

    if (card.score != null && card.score! > 0) add(EvScoreBadge(score: card.score!));
    if (card.year != null) add(Text('${card.year}', style: ts));
    if (card.genres.isNotEmpty) add(Text(card.genres.take(2).join(' / '), style: ts));
    if (card.kind == MediaKind.movie &&
        card.duration != null &&
        card.duration! > Duration.zero) {
      add(Text(_formatDuration(card.duration!), style: ts));
    } else if (card.kind == MediaKind.series && (card.childCount ?? 0) > 0) {
      add(Text('${card.childCount} 季', style: ts));
    } else if (card.kind == MediaKind.collection && (card.childCount ?? 0) > 0) {
      add(Text('${card.childCount} 部', style: ts));
    }
    if (card.rating != null && card.rating!.trim().isNotEmpty) {
      add(Text(card.rating!.trim(), style: ts));
    }

    final badges = _qualityBadges(card.quality, scale);
    return Wrap(
      key: const Key('ev_hero_meta'),
      spacing: scale.rem(0.875),
      runSpacing: scale.rem(0.5),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...bits,
        if (badges.isNotEmpty)
          Wrap(
            spacing: scale.rem(0.5),
            runSpacing: scale.rem(0.375),
            crossAxisAlignment: WrapCrossAlignment.center,
            children: badges,
          ),
      ],
    );
  }

  List<Widget> _qualityBadges(MediaQuality? q, EvScale scale) {
    if (q == null) return const [];
    final specBadges = mediaSpecBadges(q);
    final res = q.resolution?.trim();
    final audio = q.audioLabel?.trim();
    return [
      if (specBadges.isNotEmpty)
        EvSpecBadgeRow(
          key: const Key('ev_hero_spec_badges'),
          badges: specBadges,
          onDark: true,
          spacing: scale.rem(0.5),
        ),
      if (res != null &&
          res.isNotEmpty &&
          res.toLowerCase() != '1080p' &&
          res.toLowerCase() != '720p' &&
          !specBadges.contains(MediaSpecBadge.uhd4k))
        EvNeutralSpecBadge(label: res, onDark: true),
      if (audio != null &&
          audio.isNotEmpty &&
          !specBadges.contains(MediaSpecBadge.dolbyAtmos))
        EvNeutralSpecBadge(label: audio, onDark: true),
    ];
  }

  Widget _buildActions(
    BuildContext context,
    EvScale scale,
    HomeRecommendation rec,
    String resLine,
  ) {
    final hasProgress = hasResumeProgress(rec.resume);
    final rawProgress = EvCard.resumeProgress(rec.resume);
    final progress = hasProgress ? (rawProgress ?? 0.01).clamp(0.01, 1.0) : 0.0;
    final fav = widget.isFavorite ?? (rec.card.favorite == true);
    final scope = EvScope.maybeOf(context);
    final supportsDownloads = scope?.services.supportsDownloads ?? true;
    final showDownload = supportsDownloads && rec.card.kind != MediaKind.collection;
    final dlTarget = rec.resume?.target ?? PlayTarget(itemId: rec.card.id);
    final canDirectDownload = rec.resume?.target != null ||
        rec.card.kind == MediaKind.movie ||
        rec.card.kind == MediaKind.episode;
    final dlPort = supportsDownloads ? evCurrentDownloadsPort() : null;

    Widget buildRow(BuildContext btnCtx) {
      final dlEntry = dlPort?.statusFor(dlTarget.itemId);
      return EvMediaActions(
        key: const Key('ev_hero_actions'),
        progress: progress,
        playTooltip: resLine.isNotEmpty ? resLine : (hasProgress ? '继续播放' : '播放'),
        playFocusNode: widget.playFocusNode,
        playButtonKey: const Key('ev_hero_play_btn'),
        onImage: true,
        isFavorite: fav,
        showDownload: showDownload,
        downloadPhase: evDownloadPhaseFor(dlEntry),
        downloadProgress: dlEntry?.progress ?? 0.0,
        downloadSizeLabel: evDownloadSizeLabel(dlEntry),
        onPlay: () => _handlePlay(rec, btnCtx),
        onRestart: hasProgress ? () => _handleRestart(rec, btnCtx) : null,
        onInfo: () => _handleDetail(rec),
        onToggleFavorite: (next) => widget.onToggleFavorite?.call(rec, next),
        onStartDownload: dlPort != null && canDirectDownload
            ? () => unawaited(_versions.download(context, scope?.services, dlTarget, dlPort.download))
            : (widget.onDownload != null ? () => widget.onDownload!(rec) : null),
        onDownloadingTap: scope?.shell.onOpenDownloads,
        onConfirmDeleteDownload: dlPort != null
            ? () => unawaited(dlPort.delete(dlTarget.itemId))
            : null,
        onLeftAtStart: widget.onOpenRail ??
            () => scope?.shell.navLogic?.expandRail(),
      );
    }

    if (dlPort == null) {
      return Builder(builder: buildRow);
    }
    return ListenableBuilder(
      listenable: dlPort,
      builder: (btnCtx, _) => buildRow(btnCtx),
    );
  }

  Widget _buildBgmControl(BuildContext context, EvScale scale) {
    final immersion = EvScope.maybeOf(context)?.immersion;
    if (immersion == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: immersion,
      builder: (_, _) {
        if (!immersion.isBrowseBgmPlaying) return const SizedBox.shrink();
        final title = immersion.activeThemeLabel ?? '背景音乐';
        final label = immersion.activeThemeIsPreset ? '背景音乐' : '主题曲';
        return EvThemeCapsule(
          key: const Key('ev_hero_bgm_capsule'),
          label: label,
          title: title,
          snapshot: immersion.snapshot,
          enableAnimations: widget.enableAnimations,
          onToggleMute: () =>
              unawaited(immersion.setThemeMuted(!immersion.snapshot.themeMuted)),
        );
      },
    );
  }

  static String _formatDuration(Duration d) {
    final mTotal = math.max(1, d.inMinutes), h = mTotal ~/ 60, m = mTotal % 60;
    return h == 0 ? '$m 分钟' : (m == 0 ? '$h 小时' : '$h 小时 $m 分');
  }
}
