import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:moonfin/embyview/ui/detail/ev_episode_card.dart';
import 'package:moonfin/embyview/ui/kit.dart';

const _kTabular = [FontFeature.tabularFigures()];

/// Series seasons selector (with inline watched progress), v2 AI season progress
/// trigger, season load error retry card, and auto-scrolling horizontal episode rail.
class EvDetailEpisodesSection extends StatefulWidget {
  const EvDetailEpisodesSection({
    super.key,
    required this.seriesId,
    required this.seriesTitle,
    required this.seasons,
    required this.selectedSeasonIndex,
    required this.seasonEpisodes,
    this.episodesBySeason = const {},
    this.seasonProgress,
    this.nextUpEpisodeId,
    this.seasonLoadError,
    this.onRetrySeason,
    required this.loadingEpisodes,
    required this.hideUnwatchedOverview,
    required this.subtitlesEnabled,
    required this.availabilityByEpisode,
    required this.activeSeasonJob,
    required this.completedJobEpisodeIds,
    required this.quotingSeason,
    this.subtitleError,
    this.onDismissSubtitleError,
    required this.onSelectSeason,
    required this.onRequestSeasonQuote,
    this.onOpenAiPopover,
    required this.onCancelSeasonJob,
    required this.onCancelEpisodeJob,
    required this.onPlayEpisode,
    this.onOpenEpisodeInfo,
    required this.onEpisodeHoverChanged,
    required this.onEpisodeFocusChanged,
  });

  final String seriesId, seriesTitle;
  final List<SeasonSummary> seasons;
  final int selectedSeasonIndex;
  final SeasonEpisodes? seasonEpisodes;
  final Map<String, SeasonEpisodes> episodesBySeason;
  final ({bool allWatched, String? progressLabel}) Function(SeasonSummary season)? seasonProgress;
  final String? nextUpEpisodeId;
  final String? seasonLoadError;
  final VoidCallback? onRetrySeason;
  final bool loadingEpisodes, hideUnwatchedOverview, subtitlesEnabled, quotingSeason;
  final Map<String, SubtitleAvailability> availabilityByEpisode;
  final SeasonJob? activeSeasonJob;
  final Set<String> completedJobEpisodeIds;
  final String? subtitleError;
  final VoidCallback? onDismissSubtitleError;
  final VoidCallback onRequestSeasonQuote;
  final void Function(Rect anchorRect)? onOpenAiPopover;
  final ValueChanged<int> onSelectSeason;
  final ValueChanged<String> onCancelSeasonJob;
  final void Function(String jobId, String episodeId) onCancelEpisodeJob;
  final void Function(EpisodeCard ep, Rect origin) onPlayEpisode;
  final void Function(EpisodeCard ep, Rect anchorRect)? onOpenEpisodeInfo;
  final void Function(EpisodeCard ep, bool active) onEpisodeHoverChanged, onEpisodeFocusChanged;

  static String formatSeasonName(SeasonSummary s) {
    final t = s.name.trim();
    return t.isEmpty ? '第 ${s.number ?? 1} 季' : t.replaceFirstMapped(RegExp(r'^季\s*(\d+)$'), (m) => '第 ${m[1]} 季');
  }

  static bool isJobActive(SeasonJob? job) =>
      job != null && job.episodes.any((e) => e.state == EpisodeJobState.queued || e.state == EpisodeJobState.reading || e.state == EpisodeJobState.transcribing || e.state == EpisodeJobState.translating);

  @override
  State<EvDetailEpisodesSection> createState() => _EvDetailEpisodesSectionState();
}

class _EvDetailEpisodesSectionState extends State<EvDetailEpisodesSection> {
  final _track = ScrollController();
  bool _hovered = false;
  double? _sliderFraction;
  double _sliderOffset = 0.0;
  String? _autoScrolledSeasonId;

  @override
  void initState() {
    super.initState();
    _track.addListener(_syncHeaderSlider);
    _scheduleAutoScrollToNextUp();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncHeaderSlider());
  }

  void _syncHeaderSlider() {
    if (!mounted || !_track.hasClients) return;
    final pos = _track.position;
    if (!pos.hasContentDimensions || !pos.hasViewportDimension) return;
    final max = pos.maxScrollExtent;
    final vw = pos.viewportDimension;
    if (max <= 1.0 || vw <= 0) {
      if (_sliderFraction != null) {
        setState(() {
          _sliderFraction = null;
          _sliderOffset = 0.0;
        });
      }
      return;
    }
    final frac = (vw / (vw + max)).clamp(0.08, 1.0);
    final ratio = (pos.pixels / max).clamp(0.0, 1.0);
    final off = ratio * (1.0 - frac);
    if (_sliderFraction == null ||
        (_sliderFraction! - frac).abs() > 0.005 ||
        (_sliderOffset - off).abs() > 0.005) {
      setState(() {
        _sliderFraction = frac;
        _sliderOffset = off;
      });
    }
  }

  @override
  void didUpdateWidget(EvDetailEpisodesSection old) {
    super.didUpdateWidget(old);
    final curSeasonId = widget.seasonEpisodes?.season.id;
    if (old.selectedSeasonIndex != widget.selectedSeasonIndex ||
        old.seasonEpisodes?.season.id != curSeasonId ||
        old.nextUpEpisodeId != widget.nextUpEpisodeId) {
      if (old.selectedSeasonIndex != widget.selectedSeasonIndex) {
        _autoScrolledSeasonId = null;
      }
      _scheduleAutoScrollToNextUp();
    }
  }

  @override
  void dispose() {
    _track
      ..removeListener(_syncHeaderSlider)
      ..dispose();
    super.dispose();
  }

  String? _resolveNextUpId(List<EpisodeCard> eps) {
    if (eps.isEmpty) return null;
    if (widget.nextUpEpisodeId != null && eps.any((e) => e.card.id == widget.nextUpEpisodeId)) {
      return widget.nextUpEpisodeId;
    }
    final inProgress = eps.where((e) => (e.resumePosition ?? Duration.zero) > Duration.zero && e.played != true).firstOrNull;
    if (inProgress != null) return inProgress.card.id;
    final firstUnwatched = eps.where((e) => e.played != true).firstOrNull;
    return firstUnwatched?.card.id;
  }

  void _scheduleAutoScrollToNextUp() {
    final se = widget.seasonEpisodes;
    if (se == null || se.episodes.isEmpty) return;
    if (_autoScrolledSeasonId == se.season.id) return;
    final nextId = _resolveNextUpId(se.episodes);
    final idx = nextId != null ? se.episodes.indexWhere((e) => e.card.id == nextId) : 0;
    _autoScrolledSeasonId = se.season.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_track.hasClients || !_track.position.hasContentDimensions) return;
      final s = EvScale.of(context);
      final cardW = s.isBig ? s.episodeCardWidth : s.rem(17.0);
      final gap = s.isBig ? s.cardGap : s.rem(1.1);
      // Show previous watched episode peeking on the left when idx > 0.
      final targetIdx = math.max(0, idx - 1);
      final offset = (targetIdx * (cardW + gap)).clamp(0.0, _track.position.maxScrollExtent);
      if ((offset - _track.offset).abs() > 1.0) {
        _track.jumpTo(offset);
      }
    });
  }

  static const _aiDone = EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.completeAi, label: 'AI 中字', tooltip: 'AI 中文字幕已就绪');

  EvEpisodeSubtitleBadge _badgeFor(EpisodeCard ep) {
    if (!widget.subtitlesEnabled) return EvEpisodeSubtitleBadge.none;
    final ej = widget.activeSeasonJob?.episodes.where((e) => e.episodeId == ep.card.id).firstOrNull;
    if (ej != null && ej.state != EpisodeJobState.cancelled) {
      return switch (ej.state) {
        EpisodeJobState.queued => EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.queued, label: '排队中', tooltip: ej.waitingReason ?? '排队等待生成 AI 中字', cancellable: true),
        EpisodeJobState.reading => const EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.processing, label: '读取中', tooltip: '正在读取剧集音频', cancellable: true),
        EpisodeJobState.transcribing => const EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.processing, label: '听写中', tooltip: '正在听写对白', cancellable: true),
        EpisodeJobState.translating => const EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.processing, label: '翻译中', tooltip: '正在翻译为简体中文', cancellable: true),
        EpisodeJobState.completed => _aiDone,
        EpisodeJobState.failed => EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.failed, label: '失败', tooltip: ej.failure?.reason ?? '生成失败'),
        EpisodeJobState.cancelled => EvEpisodeSubtitleBadge.none,
      };
    }
    if (widget.completedJobEpisodeIds.contains(ep.card.id)) return _aiDone;
    final av = widget.availabilityByEpisode[ep.card.id];
    if (av == null) return EvEpisodeSubtitleBadge.none;
    return switch (av.chinese) {
      ChineseSubtitleState.complete => av.hasAiChinese == true
          ? _aiDone
          : const EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.completeChinese, label: '中字', tooltip: '中文字幕已就绪'),
      ChineseSubtitleState.partial => EvEpisodeSubtitleBadge(kind: EvEpisodeSubtitleBadgeKind.partial, label: '部分字幕', tooltip: av.reason ?? '仅覆盖部分时段，未完整覆盖本集'),
      ChineseSubtitleState.canGenerate || ChineseSubtitleState.unknown => EvEpisodeSubtitleBadge.none,
    };
  }

  int _completeCount(List<EpisodeCard> eps) {
    final doneIds = <String>{
      ...widget.completedJobEpisodeIds,
      for (final ej in widget.activeSeasonJob?.episodes ?? const <EpisodeJob>[])
        if (ej.state == EpisodeJobState.completed) ej.episodeId,
    };
    return eps.where((ep) => doneIds.contains(ep.card.id) || widget.availabilityByEpisode[ep.card.id]?.chinese == ChineseSubtitleState.complete).length;
  }

  void _ensureVisible(int i, double w, double gap, double gutter, double vw) {
    if (!_track.hasClients || !_track.position.hasContentDimensions) return;
    final pos = _track.position, l = gutter + i * (w + gap), r = l + w;
    final step = w + gap;
    // Snap to a card edge so the first visible card lines up with the title.
    final target = l - gutter < pos.pixels
        ? (l - gutter).clamp(0.0, pos.maxScrollExtent)
        : (r + gutter > pos.pixels + vw
            ? (((r + gutter - vw) / step - 0.01).ceil() * step).clamp(0.0, pos.maxScrollExtent)
            : null);
    if (target != null && (target - pos.pixels).abs() > 0.5) {
      _track.animateTo(target, duration: EvDurations.normal, curve: EvCurves.out);
    }
  }

  void _scrollRight(double step) {
    if (!_track.hasClients || !_track.position.hasContentDimensions) return;
    final target = (_track.offset + step).clamp(0.0, _track.position.maxScrollExtent);
    _track.animateTo(target, duration: const Duration(milliseconds: 320), curve: EvCurves.out);
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), g = s.gutter;
    final se = widget.seasonEpisodes, eps = se?.episodes ?? const <EpisodeCard>[];
    final job = widget.activeSeasonJob, active = EvDetailEpisodesSection.isJobActive(job);
    final nextUpId = _resolveNextUpId(eps);
    final hasError = widget.seasonLoadError != null && widget.seasonLoadError!.isNotEmpty && eps.isEmpty && !widget.loadingEpisodes;
    final curSeason = widget.seasons.isNotEmpty
        ? widget.seasons[widget.selectedSeasonIndex.clamp(0, widget.seasons.length - 1)]
        : null;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        key: const Key('ev_detail_episodes_section'),
        padding: EdgeInsets.only(bottom: s.rem(1.25)),
        child: LayoutBuilder(builder: (ctx, c) {
          final vw = c.hasBoundedWidth && c.maxWidth > 0 ? c.maxWidth : s.size.width;
          final rowInnerW = math.max(0.0, vw - g * 2);
          final hasSlider = !hasError && !(widget.loadingEpisodes && eps.isEmpty) && _sliderFraction != null && _sliderFraction! > 0;
          final sliderW = hasSlider
              ? (rowInnerW * 0.25).clamp(s.rem(4.0), s.rem(s.isBig ? 14.0 : 24.0))
              : 0.0;
          final cardW = s.isBig ? s.episodeCardWidth : s.rem(17.0);
          final gap = s.isBig ? s.cardGap : s.rem(1.1);

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Season header row: glass pill of season tabs with inline progress + right position slider & AI pill
              Padding(
                padding: EdgeInsets.symmetric(horizontal: g),
                child: SizedBox(
                  height: s.rem(2.75),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(ctx).copyWith(scrollbars: false),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: EvGlass(
                                borderRadius: BorderRadius.circular(999),
                                padding: EdgeInsets.all(s.rem(0.25)),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: s.rem(0.25),
                                  children: [
                                    for (var i = 0; i < widget.seasons.length; i++)
                                      _buildSeasonTab(widget.seasons[i], i),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (hasSlider) ...[
                        SizedBox(width: s.rem(1.0)),
                        EvShelfHeaderSlider(
                          key: const ValueKey('ev_shelf_header_slider'),
                          width: sliderW,
                          offset: _sliderOffset,
                          fraction: _sliderFraction!,
                          controller: _track,
                        ),
                      ],
                      if (widget.subtitlesEnabled && !hasError) ...[
                        SizedBox(width: s.rem(0.75)),
                        _AiSeasonPill(
                          complete: _completeCount(eps),
                          epTotal: eps.length,
                          job: job,
                          active: active,
                          quoting: widget.quotingSeason,
                          onTapWithAnchor: (rect) {
                            if (active && widget.onOpenAiPopover != null) {
                              widget.onOpenAiPopover!(rect);
                            } else if (active && job != null) {
                              widget.onCancelSeasonJob(job.id);
                            } else {
                              widget.onRequestSeasonQuote();
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (widget.subtitleError?.isNotEmpty ?? false)
                Padding(
                  padding: EdgeInsets.fromLTRB(g, s.rem(0.5), g, 0),
                  child: EvGlass(
                    key: const Key('ev_detail_sub_error'),
                    solid: true,
                    borderRadius: BorderRadius.circular(s.rem(0.75)),
                    padding: EdgeInsets.symmetric(horizontal: s.rem(1), vertical: s.rem(0.5)),
                    child: Row(
                      children: [
                        Expanded(child: Text(widget.subtitleError!, style: t.bodyStyle(s.font(0.875), color: t.ink))),
                        if (widget.onDismissSubtitleError != null)
                          EvButton.ghost(label: '关闭', small: true, glass: false, onPressed: widget.onDismissSubtitleError),
                      ],
                    ),
                  ),
                ),
              if (hasError)
                _buildErrorCard(t, s, g, curSeason)
              else if (widget.loadingEpisodes && eps.isEmpty)
                EvShelfSkeleton(style: EvCardStyle.landscape, count: 5, baseRem: s.isBig ? null : 17.0)
              else ...[
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    NotificationListener<ScrollMetricsNotification>(
                      onNotification: (_) {
                        WidgetsBinding.instance.addPostFrameCallback((_) => _syncHeaderSlider());
                        return false;
                      },
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(ctx).copyWith(scrollbars: false),
                        child: SingleChildScrollView(
                          key: const Key('ev_detail_episodes_track'),
                          controller: _track,
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          padding: EdgeInsets.fromLTRB(g, s.rem(1.0), g, s.rem(1.25)),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < eps.length; i++) ...[
                                if (i > 0) SizedBox(width: gap),
                                EvEpisodeCard(
                                  key: Key('ev_episode_card_${eps[i].card.id}'),
                                  card: eps[i].card,
                                  episode: eps[i],
                                  seriesTitle: widget.seriesTitle,
                                  width: cardW,
                                  isNextUp: eps[i].card.id == nextUpId,
                                  hideUnwatchedOverview: widget.hideUnwatchedOverview,
                                  subtitleBadge: _badgeFor(eps[i]),
                                  accentColor: t.tv,
                                  onActivateWithOrigin: (o) => widget.onPlayEpisode(eps[i], o),
                                  onOpenInfo: widget.onOpenEpisodeInfo != null
                                      ? (rect) => widget.onOpenEpisodeInfo!(eps[i], rect)
                                      : null,
                                  onHoverChanged: (h) => widget.onEpisodeHoverChanged(eps[i], h),
                                  onFocusChanged: (f) {
                                    if (f) _ensureVisible(i, cardW, gap, g, vw);
                                    widget.onEpisodeFocusChanged(eps[i], f);
                                  },
                                  onCancelSubtitleJob: active && job != null ? () => widget.onCancelEpisodeJob(job.id, eps[i].card.id) : null,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_hovered && eps.length > 4)
                      Positioned(
                        right: s.rem(1.5),
                        top: s.rem(4.5),
                        child: EvInteractive(
                          label: '向右查看更多剧集',
                          onTap: () => _scrollRight((cardW + gap) * 2),
                          builder: (_, hov, _) => EvGlass(
                            borderRadius: BorderRadius.circular(999),
                            color: hov ? t.fill3 : null,
                            child: SizedBox(
                              width: s.rem(2.5),
                              height: s.rem(2.5),
                              child: Center(child: EvIcon(EvIcons.right, size: s.rem(1.1), color: t.ink)),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          );
        }),
      ),
    );
  }

  Widget _buildSeasonTab(SeasonSummary season, int index) {
    final selected = index == widget.selectedSeasonIndex;
    final loaded = widget.episodesBySeason[season.id] ??
        (widget.seasonEpisodes?.season.id == season.id ? widget.seasonEpisodes : null);
    final prog = widget.seasonProgress != null
        ? widget.seasonProgress!(season)
        : seasonWatchProgress(season, current: selected, loaded: loaded);

    return _SeasonTab(
      key: Key('ev_detail_season_tab_${season.id}'),
      label: EvDetailEpisodesSection.formatSeasonName(season),
      selected: selected,
      allWatched: prog.allWatched,
      progressLabel: prog.progressLabel,
      onTap: () => widget.onSelectSeason(index),
    );
  }

  Widget _buildErrorCard(EvTheme t, EvScale s, double g, SeasonSummary? season) {
    final title = season != null ? '${EvDetailEpisodesSection.formatSeasonName(season)}加载失败' : '剧集加载失败';
    final warnColor = t.isPaper ? const Color(0xFFB56B12) : const Color(0xFFF0B35C);
    return Padding(
      key: const Key('ev_detail_season_error_card'),
      padding: EdgeInsets.fromLTRB(g, s.rem(1.0), g, s.rem(1.25)),
      child: CustomPaint(
        painter: _DashedBorderPainter(color: t.line, radius: s.rem(t.isPaper ? 0.5 : 0.75)),
        child: Container(
          height: s.rem(9.6),
          padding: EdgeInsets.symmetric(horizontal: s.rem(2.0)),
          child: Row(
            children: [
              EvIcon(EvIcons.warn, size: s.rem(1.6), color: warnColor),
              SizedBox(width: s.rem(1.0)),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.bodyStyle(s.font(1.0), fontWeight: FontWeight.w600, color: t.ink)),
                    SizedBox(height: s.rem(0.25)),
                    Text(
                      widget.seasonLoadError!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStyle(s.font(0.875), color: t.ink3),
                    ),
                  ],
                ),
              ),
              if (widget.onRetrySeason != null) ...[
                SizedBox(width: s.rem(1.0)),
                EvButton.ghost(
                  key: const Key('ev_detail_season_retry_btn'),
                  icon: EvIcons.retry,
                  label: '重试',
                  small: true,
                  onPressed: widget.onRetrySeason,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final path = Path()..addRRect(rr);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = math.min(dist + dash, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color || old.radius != radius;
}

class _SeasonTab extends StatefulWidget {
  const _SeasonTab({
    super.key,
    required this.label,
    required this.selected,
    this.allWatched = false,
    this.progressLabel,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final bool allWatched;
  final String? progressLabel;
  final VoidCallback onTap;

  @override
  State<_SeasonTab> createState() => _SeasonTabState();
}

class _SeasonTabState extends State<_SeasonTab> {
  bool _hov = false, _foc = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final priBg = t.isPaper ? const Color(0xFFB5532F) : const Color(0xFFF5F5F7);
    final priFg = t.isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);
    final okColor = t.isPaper ? const Color(0xFF5F7346) : const Color(0xFF7FD3A6);
    final fg = widget.selected ? priFg : (_hov || _foc ? t.ink : t.ink2);

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: Focus(
        onFocusChange: (v) => setState(() => _foc = v),
        onKeyEvent: (_, e) {
          if (!evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hov = true),
          onExit: (_) => setState(() => _hov = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              height: s.rem(2.25),
              padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.selected ? priBg : (_hov ? t.fill2 : const Color(0x00000000)),
                borderRadius: BorderRadius.circular(999),
                border: _foc ? Border.all(color: t.focusColor, width: 1.5) : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: s.rem(0.4),
                children: [
                  Text(
                    widget.label,
                    style: t.bodyStyle(s.fontBody, fontWeight: FontWeight.w500, color: fg),
                  ),
                  if (widget.allWatched)
                    EvIcon(EvIcons.check, size: s.rem(0.9), color: widget.selected ? priFg : okColor)
                  else if (widget.progressLabel != null)
                    Text(
                      widget.progressLabel!,
                      style: t
                          .bodyStyle(
                            s.fontAux,
                            fontWeight: FontWeight.w500,
                            color: widget.selected ? priFg.withValues(alpha: 0.65) : t.ink3,
                          )
                          .copyWith(fontFeatures: _kTabular),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AiSeasonPill extends StatefulWidget {
  const _AiSeasonPill({
    required this.complete,
    required this.epTotal,
    required this.job,
    required this.active,
    required this.quoting,
    required this.onTapWithAnchor,
  });

  final int complete, epTotal;
  final SeasonJob? job;
  final bool active, quoting;
  final void Function(Rect anchorRect) onTapWithAnchor;

  @override
  State<_AiSeasonPill> createState() => _AiSeasonPillState();
}

class _AiSeasonPillState extends State<_AiSeasonPill> {
  final _btnKey = GlobalKey();
  bool _hov = false, _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final accent = t.isPaper ? const Color(0xFFB5532F) : const Color(0xFFF3B48F);
    final total = widget.active && (widget.job?.total ?? 0) > 0 ? widget.job!.total : widget.epTotal;
    final done = widget.active && widget.job != null ? widget.job!.completedCount : widget.complete;
    final prog = total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0;
    final allDone = !widget.active && total > 0 && done >= total;

    final String label;
    if (widget.active) {
      label = 'AI 中字 $done / $total';
    } else if (widget.quoting) {
      label = '估算中…';
    } else if (allDone) {
      label = 'AI 中字已就绪';
    } else if (total > 0 && done > 0) {
      label = 'AI 中字 $done / $total';
    } else {
      label = 'AI 中字';
    }

    return Semantics(
      button: true,
      label: label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hov = true),
        onExit: (_) => setState(() {
          _hov = false;
          _pressed = false;
        }),
        child: GestureDetector(
          key: const Key('ev_detail_ai_season_btn'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.quoting
              ? null
              : () {
                  final box = _btnKey.currentContext?.findRenderObject() as RenderBox?;
                  final rect = box != null && box.hasSize
                      ? (box.localToGlobal(Offset.zero) & box.size)
                      : Rect.fromLTWH(s.size.width - s.rem(16), s.vh(68), s.rem(12), s.rem(2.25));
                  widget.onTapWithAnchor(rect);
                },
          child: AnimatedScale(
            scale: _pressed ? 0.94 : 1.0,
            duration: EvDurations.normal,
            curve: EvCurves.spring,
            child: EvGlass(
              key: _btnKey,
              borderRadius: BorderRadius.circular(999),
              color: _hov ? t.fill3 : null,
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.9)),
              child: SizedBox(
                height: s.rem(2.25),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: s.rem(0.5),
                  children: [
                    EvIcon(allDone ? EvIcons.ok : EvIcons.aisub, size: s.rem(1.1), color: widget.active ? accent : t.ink2),
                    Text(
                      label,
                      style: t
                          .bodyStyle(s.font(0.875), fontWeight: FontWeight.w600, color: t.ink2)
                          .copyWith(fontFeatures: _kTabular),
                    ),
                    if (widget.active)
                      ClipRRect(
                        key: const Key('ev_detail_ai_progress_bar'),
                        borderRadius: BorderRadius.circular(2),
                        child: SizedBox(
                          width: s.rem(4.5),
                          height: 4,
                          child: Stack(
                            children: [
                              Positioned.fill(child: ColoredBox(color: t.fill2)),
                              FractionallySizedBox(
                                widthFactor: prog,
                                child: ColoredBox(color: accent),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Modal confirmation dialog displaying [SeasonQuote] cost estimate & [BudgetState].
class EvSeasonQuoteDialog extends StatefulWidget {
  const EvSeasonQuoteDialog({super.key, required this.quote, required this.onConfirm});
  final SeasonQuote quote;
  final Future<void> Function(SeasonQuote quote) onConfirm;
  @override State<EvSeasonQuoteDialog> createState() => _EvSeasonQuoteDialogState();
}

class _EvSeasonQuoteDialogState extends State<EvSeasonQuoteDialog> {
  bool _submitting = false;
  String? _error;

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() { _submitting = true; _error = null; });
    try { await widget.onConfirm(widget.quote); if (mounted) Navigator.of(context).pop(true); }
    catch (e) { if (mounted) setState(() { _submitting = false; _error = e is EmbyViewFailure ? e.reason : '$e'; }); }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), q = widget.quote;
    final usd = q.estimatedCostMicros <= 0 ? '\$0.00' : (q.estimatedCostMicros < 10000 ? '< \$0.01' : '\$${(q.estimatedCostMicros / 1e6).toStringAsFixed(2)}');
    final (bLbl, bCol) = switch (q.budget) {
      BudgetState.available => ('预算可用', t.isPaper ? const Color(0xFF5F7346) : const Color(0xFF4FBF7F)),
      BudgetState.exceeded => ('已超出本月预算', const Color(0xFFE5484D)),
      BudgetState.missingCredentials => ('缺少所需 API 密钥', const Color(0xFFE3A03C)),
      BudgetState.unknown => ('无法确认本月预算', const Color(0xFFE3A03C)),
    };
    Widget row(String k, String v, {Color? c}) => Container(
      padding: EdgeInsets.symmetric(vertical: s.rem(0.5625)),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.line))),
      child: Row(children: [
        SizedBox(width: s.rem(6), child: Text(k, style: t.bodyStyle(s.font(0.9375), color: t.ink3))),
        Expanded(child: Text(v, textAlign: TextAlign.right, style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w600, color: c ?? t.ink))),
      ]),
    );

    return Center(child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: s.rem(30)),
      child: EvGlass(
        key: const Key('ev_season_quote_dialog'), solid: true, borderRadius: BorderRadius.circular(s.rem(1.25)), padding: EdgeInsets.all(s.rem(1.5)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [EvIcon(EvIcons.aisub, size: s.rem(1.5), color: t.ink), SizedBox(width: s.rem(0.625)), Expanded(child: Text('AI 中字 · 整季费用估算', style: t.shelfStyle(s.font(1.25))))]),
          SizedBox(height: s.rem(0.375)), Text(q.seasonName, style: t.bodyStyle(s.font(0.9375), color: t.ink3)), SizedBox(height: s.rem(1.25)),
          row('待生成集数', '${q.pendingCount} 集（已有完整中字 ${q.completedCount} 集）'),
          row('预估费用', usd), row('预算状态', bLbl, c: bCol),
          if (q.reason?.trim().isNotEmpty ?? false) ...[SizedBox(height: s.rem(0.625)), Text(q.reason!.trim(), key: const Key('ev_season_quote_reason'), style: t.bodyStyle(s.font(0.875), color: t.ink3, height: 1.5))],
          if (_error != null) ...[SizedBox(height: s.rem(0.75)), Text(_error!, style: t.bodyStyle(s.font(0.875), color: const Color(0xFFE5484D)))],
          SizedBox(height: s.rem(1.5)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            EvButton.ghost(key: const Key('ev_season_quote_cancel'), label: '取消', small: true, onPressed: _submitting ? null : () => Navigator.of(context).pop(false)),
            SizedBox(width: s.rem(0.75)),
            EvButton.primary(key: const Key('ev_season_quote_confirm'), label: _submitting ? '提交中…' : '确认生成', small: true, onPressed: (q.budget == BudgetState.available && q.pendingCount > 0 && !_submitting) ? _submit : null),
          ]),
        ]),
      ),
    ));
  }
}
