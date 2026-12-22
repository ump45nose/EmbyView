import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../network/phone_wifi_ask_sheet.dart';
import '../shell/phone_shell.dart';

enum PhoneEpisodeDownloadState {
  none,
  queued,
  downloading,
  paused,
  waitingWifi,
  downloaded,
  failed,
}

@immutable
class PhoneDetailSeason {
  const PhoneDetailSeason({
    required this.id,
    required this.label,
    this.progressText,
    this.completed = false,
  });

  final String id;
  final String label;
  final String? progressText;
  final bool completed;
}

@immutable
class PhoneDetailEpisode {
  const PhoneDetailEpisode({
    required this.id,
    required this.number,
    required this.title,
    required this.meta,
    this.still,
    this.played = false,
    this.isCurrent = false,
    this.progress,
    this.downloadState = PhoneEpisodeDownloadState.none,
    this.downloadPercent = 0,
  });

  final String id;
  final int number;
  final String title;
  final String meta;
  final ImageProvider<Object>? still;
  final bool played;
  final bool isCurrent;
  final double? progress;
  final PhoneEpisodeDownloadState downloadState;
  final int downloadPercent;
}

@immutable
class PhoneDetailCastMember {
  const PhoneDetailCastMember({
    required this.id,
    required this.name,
    required this.role,
    this.portrait,
  });

  final String id;
  final String name;
  final String role;
  final ImageProvider<Object>? portrait;
}

enum PhoneDetailSubtitleMode { auto, track, off }

@immutable
class PhoneDetailSubtitleOption {
  const PhoneDetailSubtitleOption({
    required this.mode,
    this.streamIndex,
    required this.chipLabel,
    required this.label,
    this.selected = false,
  });

  final PhoneDetailSubtitleMode mode;
  final int? streamIndex;
  final String chipLabel;
  final String label;
  final bool selected;
}

@immutable
class PhoneDetailInfoRow {
  const PhoneDetailInfoRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;
}

@immutable
class PhoneWifiAskState {
  const PhoneWifiAskState({
    this.title = '正在用移动网络',
    this.subtitle = '设置 · 只在 Wi-Fi 播放',
    this.playAnywayLabel = '这次照样播 · 约 6.3 GB / 时',
    this.queueDownloadLabel = '加入下载 · 连上 Wi-Fi 再下',
  });

  final String title;
  final String subtitle;
  final String playAnywayLabel;
  final String queueDownloadLabel;
}

/// Immutable state for [PhoneDetailPage], aligned with shared `DetailState`.
@immutable
class PhoneDetailState {
  const PhoneDetailState({
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.card,
    this.backdrop,
    this.logo,
    this.tagline = '',
    this.score,
    this.metaLine = '',
    this.metaItems = const [],
    this.contentRating = '',
    this.techTags = const [],
    this.resumeLine = '',
    this.primaryProgress = 0,
    this.favorite = false,
    this.played = false,
    this.downloadPhase = EvDownloadPhase.idle,
    this.downloadProgress = 0,
    this.subtitleChipLabel = '中文',
    this.subtitleOptions = const [],
    this.overview = '',
    this.seasons = const [],
    this.selectedSeasonIndex = 0,
    this.nextUpIndexInSeason = -1,
    this.loadingEpisodes = false,
    this.episodes = const [],
    this.collection,
    this.collectionItems = const [],
    this.similar = const [],
    this.cast = const [],
    this.infoRows = const [],
    this.languageRows = const [],
    this.actionError,
    this.toastMessage,
    this.toastActionLabel,
    this.toastTone = PhoneNoticeTone.info,
    this.toastIcon,
    this.wifiAsk,
    this.downloadBadge = 0,
  });

  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final MediaCard? card;
  final ImageProvider<Object>? backdrop;
  final ImageProvider<Object>? logo;
  final String tagline;
  final String? score;
  final String metaLine;
  final List<String> metaItems;
  final String contentRating;
  final List<String> techTags;
  final String resumeLine;
  final double primaryProgress;
  final bool favorite;
  final bool played;
  final EvDownloadPhase downloadPhase;
  final double downloadProgress;
  final String subtitleChipLabel;
  final List<PhoneDetailSubtitleOption> subtitleOptions;
  final String overview;
  final List<PhoneDetailSeason> seasons;
  final int selectedSeasonIndex;
  final int nextUpIndexInSeason;
  final bool loadingEpisodes;
  final List<PhoneDetailEpisode> episodes;
  final CollectionMembership? collection;
  final List<MediaCard> collectionItems;
  final List<MediaCard> similar;
  final List<PhoneDetailCastMember> cast;
  final List<PhoneDetailInfoRow> infoRows;
  final List<PhoneDetailInfoRow> languageRows;
  final String? actionError;
  final String? toastMessage;
  final String? toastActionLabel;
  final PhoneNoticeTone toastTone;
  final EvIconData? toastIcon;
  final PhoneWifiAskState? wifiAsk;
  final int downloadBadge;

  bool get showingError => errorTitle != null;
  bool get isMovie => card?.kind == MediaKind.movie;
  bool get isSeries => card?.kind == MediaKind.series;
}

/// Phone media detail page (series / movie / loading / error / sheets).
class PhoneDetailPage extends StatefulWidget {
  const PhoneDetailPage({
    super.key,
    required this.state,
    this.initialScrollOffset = 0,
    this.onBack,
    this.onPlay,
    this.onRestart,
    this.onToggleFavorite,
    this.onTogglePlayed,
    this.onStartDownload,
    this.onDownloadingTap,
    this.onConfirmDeleteDownload,
    this.onSelectSubtitle,
    this.onSelectSeason,
    this.onTapEpisode,
    this.onDownloadEpisode,
    this.onTapCollection,
    this.onTapCard,
    this.onTapCast,
    this.onRetry,
    this.onWifiPlayAnyway,
    this.onWifiQueueDownload,
    this.onWifiCancel,
    this.onToastAction,
  });

  final PhoneDetailState state;
  final double initialScrollOffset;
  final VoidCallback? onBack;
  final VoidCallback? onPlay;
  final VoidCallback? onRestart;
  final ValueChanged<bool>? onToggleFavorite;
  final ValueChanged<bool>? onTogglePlayed;
  final VoidCallback? onStartDownload;
  final VoidCallback? onDownloadingTap;
  final VoidCallback? onConfirmDeleteDownload;
  final ValueChanged<PhoneDetailSubtitleOption>? onSelectSubtitle;
  final ValueChanged<int>? onSelectSeason;
  final ValueChanged<PhoneDetailEpisode>? onTapEpisode;
  final ValueChanged<PhoneDetailEpisode>? onDownloadEpisode;
  final VoidCallback? onTapCollection;
  final ValueChanged<MediaCard>? onTapCard;
  final ValueChanged<PhoneDetailCastMember>? onTapCast;
  final VoidCallback? onRetry;
  final VoidCallback? onWifiPlayAnyway;
  final VoidCallback? onWifiQueueDownload;
  final VoidCallback? onWifiCancel;
  final VoidCallback? onToastAction;

  @override
  State<PhoneDetailPage> createState() => _PhoneDetailPageState();
}

class _PhoneDetailPageState extends State<PhoneDetailPage> {
  bool _subtitleSheetOpen = false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final Widget body;
    if (state.loading) {
      body = _DetailLoadingBody(onBack: widget.onBack);
    } else if (state.showingError) {
      body = _DetailErrorBody(
        title: state.errorTitle ?? '详情没加载出来',
        details: state.errorDetails,
        onBack: widget.onBack,
        onRetry: widget.onRetry,
      );
    } else {
      body = _DetailContentBody(
        state: state,
        initialScrollOffset: widget.initialScrollOffset,
        onBack: widget.onBack,
        onPlay: widget.onPlay,
        onRestart: widget.onRestart,
        onToggleFavorite: widget.onToggleFavorite,
        onTogglePlayed: widget.onTogglePlayed,
        onStartDownload: widget.onStartDownload,
        onDownloadingTap: widget.onDownloadingTap,
        onConfirmDeleteDownload: widget.onConfirmDeleteDownload,
        onOpenSubtitles: widget.onSelectSubtitle == null
            ? null
            : () => setState(() => _subtitleSheetOpen = true),
        onSelectSeason: widget.onSelectSeason,
        onTapEpisode: widget.onTapEpisode,
        onDownloadEpisode: widget.onDownloadEpisode,
        onTapCollection: widget.onTapCollection,
        onTapCard: widget.onTapCard,
        onTapCast: widget.onTapCast,
      );
    }

    Widget? sheetContent;
    VoidCallback? sheetDismiss;
    if (state.wifiAsk != null) {
      sheetDismiss = widget.onWifiCancel;
      sheetContent = _WifiAskSheetContent(
        ask: state.wifiAsk!,
        onPlayAnyway: widget.onWifiPlayAnyway,
        onQueueDownload: widget.onWifiQueueDownload,
        onCancel: widget.onWifiCancel,
      );
    } else if (_subtitleSheetOpen) {
      sheetDismiss = () => setState(() => _subtitleSheetOpen = false);
      sheetContent = _SubtitleSheetContent(
        options: state.subtitleOptions,
        onSelect: (sel) {
          setState(() => _subtitleSheetOpen = false);
          widget.onSelectSubtitle?.call(sel);
        },
      );
    }

    Widget? overlay;
    if (sheetContent != null) {
      overlay = PhoneBottomSheetHost(
        onDismiss: sheetDismiss,
        child: sheetContent,
      );
    } else if (state.toastMessage != null) {
      overlay = Positioned(
        left: 20,
        right: 20,
        bottom: 24,
        child: Center(
          child: PhoneNoticePill(
            message: state.toastMessage!,
            tone: state.toastTone,
            icon: state.toastIcon,
            actionLabel: state.toastActionLabel,
            onAction: widget.onToastAction,
          ),
        ),
      );
    } else if (state.actionError != null) {
      overlay = Positioned(
        left: 20,
        right: 20,
        bottom: 28,
        child: _ActionErrorBanner(message: state.actionError!),
      );
    } else {
      // Keep PhoneBottomSheetHost mounted so closing a sheet plays its reverse
      // slide-down & scrim-fade animation before unmounting.
      overlay = PhoneBottomSheetHost(
        onDismiss: sheetDismiss,
        child: null,
      );
    }

    final theme = EvTheme.of(context);
    return PhoneShellScaffold(
      showTabBar: false,
      bottomFadeHeight: 0,
      hasDarkTopBackdrop:
          !theme.isPaper &&
          !state.loading &&
          !state.showingError &&
          state.backdrop != null,
      overlay: overlay,
      body: body,
    );
  }
}

class _DetailContentBody extends StatefulWidget {
  const _DetailContentBody({
    required this.state,
    this.initialScrollOffset = 0,
    this.onBack,
    this.onPlay,
    this.onRestart,
    this.onToggleFavorite,
    this.onTogglePlayed,
    this.onStartDownload,
    this.onDownloadingTap,
    this.onConfirmDeleteDownload,
    this.onOpenSubtitles,
    this.onSelectSeason,
    this.onTapEpisode,
    this.onDownloadEpisode,
    this.onTapCollection,
    this.onTapCard,
    this.onTapCast,
  });

  final PhoneDetailState state;
  final double initialScrollOffset;
  final VoidCallback? onBack;
  final VoidCallback? onPlay;
  final VoidCallback? onRestart;
  final ValueChanged<bool>? onToggleFavorite;
  final ValueChanged<bool>? onTogglePlayed;
  final VoidCallback? onStartDownload;
  final VoidCallback? onDownloadingTap;
  final VoidCallback? onConfirmDeleteDownload;
  final VoidCallback? onOpenSubtitles;
  final ValueChanged<int>? onSelectSeason;
  final ValueChanged<PhoneDetailEpisode>? onTapEpisode;
  final ValueChanged<PhoneDetailEpisode>? onDownloadEpisode;
  final VoidCallback? onTapCollection;
  final ValueChanged<MediaCard>? onTapCard;
  final ValueChanged<PhoneDetailCastMember>? onTapCast;

  @override
  State<_DetailContentBody> createState() => _DetailContentBodyState();
}

class _DetailContentBodyState extends State<_DetailContentBody> {
  late final ScrollController _scrollController;
  late final ValueNotifier<double> _scrollOffsetNotifier;
  bool _overHeroBackdrop = true;
  bool _overviewExpanded = false;

  @override
  void initState() {
    super.initState();
    _scrollOffsetNotifier = ValueNotifier<double>(widget.initialScrollOffset);
    _overHeroBackdrop = widget.initialScrollOffset < 56.0;
    _scrollController = ScrollController(
      initialScrollOffset: widget.initialScrollOffset,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _scrollOffsetNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final screenH = MediaQuery.sizeOf(context).height;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final backTop = math.max(PhoneMetrics.topBarPaddingTop, topInset + 8.0);
    final hasDarkTopBackdrop =
        !theme.isPaper && state.backdrop != null && _overHeroBackdrop;

    // Match `proto.css` `#app.phone .dx-hero` (`40%` for movies, `30%` for
    // series) so the title logo sits below big poster typography and "相似推荐"
    // lands near ~76% of full screen height, while series still reveals seasons
    // and the first episode row on the initial screen.
    final minSpacer = backTop + 56.0;
    final topSpacer = state.isSeries
        ? math.max(minSpacer, screenH * 0.30)
        : math.max(minSpacer, screenH * 0.40);

    final showOverviewToggle =
        state.overview.length > 48 || state.overview.contains('\n');
    final hasProgress = state.primaryProgress > 0;
    final actionGap = hasProgress ? 6.0 : 8.0;

    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: hasDarkTopBackdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PhonePosterBackdrop(
            image: state.backdrop,
            scrollOffsetListenable: _scrollOffsetNotifier,
            paperTopBrightenFraction: 0.14,
            paperFadeStart: 0.24,
            paperFadeEnd: 0.44,
            cinemaFadeStart: 0.30,
            cinemaFadeEnd: 0.68,
          ),
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollUpdateNotification && n.metrics.axis == Axis.vertical) {
                final next = math.max(0.0, n.metrics.pixels);
                if ((next - _scrollOffsetNotifier.value).abs() > 0.5) {
                  _scrollOffsetNotifier.value = next;
                  final over = next < 56.0;
                  if (over != _overHeroBackdrop) {
                    setState(() => _overHeroBackdrop = over);
                  }
                }
              }
              return false;
            },
            child: SingleChildScrollView(
              key: const Key('ev_phone_detail_scroll'),
              controller: _scrollController,
              padding: EdgeInsets.only(bottom: 48 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: topSpacer),
                  // Title / Logo + Meta + Overview + Resume + Action row
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PhoneMetrics.pagePadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PhoneStaggeredEntrance(
                          index: 0,
                          child: _DetailTitleBlock(
                            title: state.card?.title ?? '',
                            logo: state.logo,
                          ),
                        ),
                        if (state.tagline.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          PhoneStaggeredEntrance(
                            index: 1,
                            child: Text(
                              state.tagline,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: PhoneText.body(
                                theme,
                                size: 15,
                                weight: FontWeight.w500,
                                color: theme.ink,
                              ),
                            ),
                          ),
                        ],
                        if (state.score != null || state.metaItems.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          PhoneStaggeredEntrance(
                            index: 1,
                            child: _DetailMetaLine(
                              score: state.score,
                              items: state.metaItems,
                            ),
                          ),
                        ],
                        if (state.contentRating.isNotEmpty ||
                            state.techTags.isNotEmpty ||
                            state.collection != null) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (state.contentRating.isNotEmpty)
                                Text(
                                  state.contentRating,
                                  style: PhoneText.body(
                                    theme,
                                    size: 14,
                                    weight: FontWeight.w500,
                                    color: PhoneColors.subtle(theme),
                                  ),
                                ),
                              for (final tag in state.techTags) PhoneTag(tag),
                              if (state.collection != null)
                                GestureDetector(
                                  key: const Key('ev_phone_detail_collection_link'),
                                  onTap: widget.onTapCollection,
                                  child: Text(
                                    '${state.collection!.displayName} · 第 ${state.collection!.position} 部',
                                    style: PhoneText.body(
                                      theme,
                                      size: 14,
                                      weight: FontWeight.w500,
                                      color: theme.ink,
                                    ).copyWith(
                                      decoration: TextDecoration.underline,
                                      decorationColor: PhoneColors.mutedFg(theme),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (state.overview.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            state.overview,
                            key: const Key('ev_phone_detail_overview'),
                            maxLines: _overviewExpanded ? null : 2,
                            overflow: _overviewExpanded
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: PhoneText.body(
                              theme,
                              size: 15,
                              color: PhoneColors.subtle(theme),
                              height: 1.48,
                            ),
                          ),
                          if (showOverviewToggle) ...[
                            const SizedBox(height: 4),
                            GestureDetector(
                              key: const Key('ev_phone_detail_overview_toggle'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(
                                () => _overviewExpanded = !_overviewExpanded,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Text(
                                  _overviewExpanded ? '收起' : '展开全部',
                                  style: PhoneText.body(
                                    theme,
                                    size: 14,
                                    weight: FontWeight.w600,
                                    color: theme.ink,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                        if (state.isSeries && state.resumeLine.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            state.resumeLine,
                            key: const Key('ev_phone_detail_resume_line'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PhoneText.body(
                              theme,
                              size: 15,
                              weight: FontWeight.w600,
                              color: theme.ink,
                              tabular: true,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        // Single-row unified action bar: ▶ [↺] ♥ ✓ ⬇ + Subtitle capsule
                        PhoneStaggeredEntrance(
                          index: 3,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            clipBehavior: Clip.none,
                            child: Row(
                              key: const Key('ev_phone_detail_actions'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                EvPlayButton(
                                  key: const Key('ev_phone_detail_play'),
                                  progress: state.primaryProgress,
                                  onImage: !theme.isPaper,
                                  onPressed: widget.onPlay,
                                ),
                                if (hasProgress) ...[
                                  SizedBox(width: actionGap),
                                  EvIconButton.restart(
                                    key: const Key('ev_phone_detail_restart'),
                                    onImage: !theme.isPaper,
                                    onPressed: widget.onRestart,
                                  ),
                                ],
                                SizedBox(width: actionGap),
                                PhoneMorphTransition(
                                  trigger: state.favorite,
                                  child: EvToggleIconButton.favorite(
                                    key: const Key('ev_phone_detail_fav'),
                                    value: state.favorite,
                                    onImage: !theme.isPaper,
                                    onChanged: widget.onToggleFavorite,
                                  ),
                                ),
                                SizedBox(width: actionGap),
                                PhoneMorphTransition(
                                  trigger: state.played,
                                  child: EvToggleIconButton.watched(
                                    key: const Key('ev_phone_detail_watched'),
                                    value: state.played,
                                    onImage: !theme.isPaper,
                                    onChanged: widget.onTogglePlayed,
                                  ),
                                ),
                                SizedBox(width: actionGap),
                                PhoneMorphTransition(
                                  trigger: state.downloadPhase,
                                  fromScale: 0.72,
                                  fromAngleRadians: 0,
                                  child: EvDownloadButton(
                                    key: const Key('ev_phone_detail_download'),
                                    phase: state.downloadPhase,
                                    progress: state.downloadProgress,
                                    onImage: !theme.isPaper,
                                    onStartDownload: widget.onStartDownload,
                                    onDownloadingTap: widget.onDownloadingTap,
                                    onConfirmDelete:
                                        widget.onConfirmDeleteDownload,
                                  ),
                                ),
                                SizedBox(width: actionGap),
                                PhonePressScale(
                                  child: _SubtitleCapsule(
                                    key: const Key('ev_phone_detail_subtitle'),
                                    label: state.subtitleChipLabel,
                                    onTap: widget.onOpenSubtitles,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Series: Season tabs + Horizontal episode rail
                  if (state.seasons.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _SeasonTabBar(
                      seasons: state.seasons,
                      selectedIndex: state.selectedSeasonIndex,
                      onSelect: widget.onSelectSeason,
                    ),
                  ],
                  if (state.seasons.isNotEmpty || state.episodes.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    if (state.loadingEpisodes && state.episodes.isEmpty)
                      SizedBox(
                        height: 204,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: PhoneMetrics.pagePadding,
                          ),
                          itemCount: 2,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (_, _) => const SizedBox(
                            width: 264,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                PhoneSkeleton(
                                  width: 264,
                                  height: 148,
                                  borderRadius: 12,
                                ),
                                SizedBox(height: 10),
                                PhoneSkeleton(
                                  width: 160,
                                  height: 16,
                                  borderRadius: 6,
                                ),
                                SizedBox(height: 6),
                                PhoneSkeleton(
                                  width: 90,
                                  height: 14,
                                  borderRadius: 6,
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (state.episodes.isNotEmpty)
                      _EpisodeHorizontalRail(
                        seasonKey: state.seasons.isNotEmpty
                            ? state.seasons[state.selectedSeasonIndex].id
                            : 'default',
                        episodes: state.episodes,
                        nextUpIndex: state.nextUpIndexInSeason,
                        onTapEpisode: widget.onTapEpisode,
                        onDownloadEpisode: widget.onDownloadEpisode,
                      ),
                  ],

                  // Collection row (for movies belonging to a series/collection)
                  if (state.collectionItems.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    _CollectionShelfSection(
                      collection: state.collection,
                      items: state.collectionItems,
                      currentItemId: state.card?.id,
                      onTapAll: widget.onTapCollection,
                      onTapCard: widget.onTapCard,
                    ),
                  ],

                  // Similar recommendations
                  if (state.similar.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    const PhoneSectionHeader(
                      title: '相似推荐',
                      showChevron: false,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 214,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: PhoneMetrics.pagePadding,
                        ),
                        itemCount: state.similar.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final item = state.similar[index];
                          final sub = [
                            if (item.year != null && item.year! > 0)
                              '${item.year}',
                            if (item.genres.isNotEmpty) item.genres.first,
                          ].join(' · ');
                          return GestureDetector(
                            onTap: () => widget.onTapCard?.call(item),
                            child: SizedBox(
                              width: 112,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  PhonePoster(
                                    image: resolveArtworkImage(
                                      item.art.poster,
                                      physicalWidth:
                                          (112 *
                                                  MediaQuery.devicePixelRatioOf(
                                                    context,
                                                  ))
                                              .round(),
                                    ),
                                    fallbackTitle: item.title,
                                    fallbackColor: item.art.poster.fallbackColor,
                                    width: 112,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PhoneText.body(
                                      theme,
                                      size: 14,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  if (sub.isNotEmpty)
                                    Text(
                                      sub,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PhoneText.meta(theme, size: 14),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],

                  // Cast & Crew (director and actors appear ONLY once here)
                  if (state.cast.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    const PhoneSectionHeader(
                      title: '演职员',
                      showChevron: false,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 136,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: PhoneMetrics.pagePadding,
                        ),
                        itemCount: state.cast.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final member = state.cast[index];
                          return GestureDetector(
                            onTap: () => widget.onTapCast?.call(member),
                            child: SizedBox(
                              width: 80,
                              child: Column(
                                children: [
                                  ClipOval(
                                    child: Container(
                                      width: 80,
                                      height: 80,
                                      color: PhoneColors.muted(theme),
                                      child: member.portrait != null
                                          ? Image(
                                              image: member.portrait!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => Center(
                                                child: EvIcon(
                                                  EvIcons.user,
                                                  size: 32,
                                                  color: PhoneColors.mutedFg(
                                                    theme,
                                                  ),
                                                  active: false,
                                                ),
                                              ),
                                            )
                                          : Center(
                                              child: EvIcon(
                                                EvIcons.user,
                                                size: 32,
                                                color: PhoneColors.mutedFg(theme),
                                                active: false,
                                              ),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    member.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: PhoneText.body(
                                      theme,
                                      size: 14,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    member.role,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: PhoneText.meta(theme, size: 14),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],

                  // Info table
                  if (state.infoRows.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    _DetailInfoTable(title: '信息', rows: state.infoRows),
                  ],
                  if (state.languageRows.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _DetailInfoTable(title: '语言', rows: state.languageRows),
                  ],
                ],
              ),
            ),
          ),
          // Status bar shield on scroll
          PhoneStatusBarShield(scrollOffsetListenable: _scrollOffsetNotifier),
          // Floating back button
          Positioned(
            left: PhoneMetrics.topBarPaddingHorizontal,
            top: backTop,
            child: _DetailBackButton(onBack: widget.onBack),
          ),
        ],
      ),
    );
  }
}

class _DetailBackButton extends StatelessWidget {
  const _DetailBackButton({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return EvIconButton(
      key: const Key('ev_phone_detail_back'),
      icon: EvIcons.left,
      size: PhoneMetrics.iconBtnSize,
      iconSize: 22,
      semanticLabel: '返回',
      onImage: !theme.isPaper,
      onPressed: onBack,
    );
  }
}

class _DetailTitleBlock extends StatelessWidget {
  const _DetailTitleBlock({
    required this.title,
    this.logo,
  });

  final String title;
  final ImageProvider<Object>? logo;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    if (!theme.isPaper && logo != null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260, maxHeight: 74),
        child: Image(
          image: logo!,
          height: 68,
          fit: BoxFit.contain,
          alignment: Alignment.bottomLeft,
          errorBuilder: (_, _, _) => Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: PhoneText.title(theme, size: 30),
          ),
        ),
      );
    }
    return Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: PhoneText.title(theme, size: theme.isPaper ? 32 : 30),
    );
  }
}

class _DetailMetaLine extends StatelessWidget {
  const _DetailMetaLine({
    this.score,
    this.items = const [],
  });

  final String? score;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final starColor = const Color(0xFFF5B73B);
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (score != null && score!.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(EvIcons.star, size: 14, color: starColor, active: false),
              const SizedBox(width: 4),
              Text(
                score!,
                style: PhoneText.body(
                  theme,
                  size: 15,
                  weight: FontWeight.w700,
                  color: starColor,
                  tabular: true,
                ),
              ),
            ],
          ),
        for (final item in items)
          Text(
            item,
            style: PhoneText.body(
              theme,
              size: 15,
              color: PhoneColors.subtle(theme),
              tabular: true,
            ),
          ),
      ],
    );
  }
}

/// Subtitle pill button matching `EvIconButton` geometry (44pt height, no dropdown chevron).
class _SubtitleCapsule extends StatelessWidget {
  const _SubtitleCapsule({
    super.key,
    required this.label,
    this.onTap,
  });

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final radius = BorderRadius.circular(theme.isPaper ? 10 : 22);
    final bg = theme.isPaper
        ? const Color(0xFFFFFFFF)
        : theme.glass;
    final border = theme.isPaper
        ? const Color(0xFFD1CFC5)
        : theme.glassBorder;
    return Semantics(
      button: true,
      label: '字幕 $label',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: PhoneMetrics.iconBtnSize,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: radius,
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(EvIcons.cc, size: 18, color: theme.ink, active: false),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: PhoneText.body(
                  theme,
                  size: 15,
                  weight: FontWeight.w500,
                  color: theme.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Season tab bar showing S1, S2, … (or original name for specials).
/// Fits 5 seasons in one row; fades left/right edges when scrollable and
/// automatically centers the active season tab.
class _SeasonTabBar extends StatefulWidget {
  const _SeasonTabBar({
    required this.seasons,
    required this.selectedIndex,
    this.onSelect,
  });

  final List<PhoneDetailSeason> seasons;
  final int selectedIndex;
  final ValueChanged<int>? onSelect;

  @override
  State<_SeasonTabBar> createState() => _SeasonTabBarState();
}

class _SeasonTabBarState extends State<_SeasonTabBar> {
  final ScrollController _controller = ScrollController();
  late List<GlobalKey> _itemKeys;
  bool _fadeLeft = false;
  bool _fadeRight = false;

  @override
  void initState() {
    super.initState();
    _itemKeys = List.generate(widget.seasons.length, (_) => GlobalKey());
    _controller.addListener(_updateFades);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _centerSelected(animate: false);
      _updateFades();
    });
  }

  @override
  void didUpdateWidget(_SeasonTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seasons.length != widget.seasons.length) {
      _itemKeys = List.generate(widget.seasons.length, (_) => GlobalKey());
    }
    if (oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.seasons.length != widget.seasons.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _centerSelected(animate: oldWidget.seasons.length == widget.seasons.length);
        _updateFades();
      });
    }
  }

  void _updateFades() {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final left = pos.pixels > 2;
    final right = pos.maxScrollExtent - pos.pixels > 2;
    if (left != _fadeLeft || right != _fadeRight) {
      setState(() {
        _fadeLeft = left;
        _fadeRight = right;
      });
    }
  }

  void _centerSelected({required bool animate}) {
    if (!mounted ||
        !_controller.hasClients ||
        widget.selectedIndex < 0 ||
        widget.selectedIndex >= _itemKeys.length) {
      return;
    }
    final maxExtent = _controller.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    final viewport = _controller.position.viewportDimension;
    double target;
    final itemBox =
        _itemKeys[widget.selectedIndex].currentContext?.findRenderObject()
            as RenderBox?;
    final trackBox = context.findRenderObject() as RenderBox?;
    if (itemBox != null && trackBox != null && itemBox.hasSize) {
      // Compute horizontal position within the season strip without touching
      // any ancestor vertical Scrollable (never call Scrollable.ensureVisible).
      final itemLeftInViewport = itemBox
          .localToGlobal(Offset.zero, ancestor: trackBox)
          .dx;
      final itemCenterInContent =
          _controller.offset + itemLeftInViewport + itemBox.size.width / 2;
      target = (itemCenterInContent - viewport / 2).clamp(0.0, maxExtent);
    } else {
      const approxItemWidth = 68.0;
      target = (widget.selectedIndex * approxItemWidth -
              (viewport - approxItemWidth) / 2)
          .clamp(0.0, maxExtent);
    }
    if ((target - _controller.offset).abs() < 1.0) return;
    if (animate) {
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutQuart,
      );
    } else {
      _controller.jumpTo(target);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_updateFades);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final trackBg = theme.isPaper
        ? const Color(0xFFFFFFFF)
        : const Color.fromRGBO(255, 255, 255, 0.08);
    final trackBorder = theme.isPaper
        ? const Color(0xFFE8E6DC)
        : theme.line;

    Widget list = SingleChildScrollView(
      key: const Key('ev_phone_detail_seasons'),
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < widget.seasons.length; i++)
            _SeasonTabItem(
              key: _itemKeys[i],
              season: widget.seasons[i],
              selected: i == widget.selectedIndex,
              onTap: () => widget.onSelect?.call(i),
            ),
        ],
      ),
    );

    if (_fadeLeft || _fadeRight) {
      list = ShaderMask(
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          stops: const [0.0, 0.08, 0.92, 1.0],
          colors: [
            _fadeLeft ? const Color(0x00000000) : const Color(0xFFFFFFFF),
            const Color(0xFFFFFFFF),
            const Color(0xFFFFFFFF),
            _fadeRight ? const Color(0x00000000) : const Color(0xFFFFFFFF),
          ],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: list,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          decoration: BoxDecoration(
            color: trackBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: trackBorder, width: 1),
            boxShadow: theme.isPaper
                ? const [
                    BoxShadow(
                      offset: Offset(0, 2),
                      blurRadius: 10,
                      color: Color.fromRGBO(20, 20, 19, 0.05),
                    ),
                  ]
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: list,
        ),
      ),
    );
  }
}

class _SeasonTabItem extends StatelessWidget {
  const _SeasonTabItem({
    super.key,
    required this.season,
    required this.selected,
    this.onTap,
  });

  final PhoneDetailSeason season;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final fg = selected ? theme.indFg : theme.ink2;
    final bg = selected ? theme.indBg : const Color(0x00000000);
    final checkColor = PhoneColors.success(theme);

    return Semantics(
      button: true,
      selected: selected,
      label: season.label,
      child: GestureDetector(
        key: Key('ev_phone_season_tab_${season.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutQuart,
          constraints: const BoxConstraints(minWidth: 64),
          height: 36,
          padding: EdgeInsets.symmetric(
            horizontal: selected && season.progressText != null ? 14 : 12,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                season.label,
                maxLines: 1,
                softWrap: false,
                style: PhoneText.body(
                  theme,
                  size: 15,
                  weight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                  tabular: true,
                ),
              ),
              if (season.completed) ...[
                const SizedBox(width: 4),
                EvIcon(
                  EvIcons.check,
                  size: 13,
                  color: selected ? fg : checkColor,
                  active: false,
                ),
              ] else if (selected && season.progressText != null) ...[
                const SizedBox(width: 6),
                Text(
                  season.progressText!,
                  maxLines: 1,
                  softWrap: false,
                  style: PhoneText.body(
                    theme,
                    size: 14,
                    weight: FontWeight.w400,
                    color: fg.withValues(alpha: 0.72),
                    tabular: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal episode rail that scrolls the next-up episode to be the first
/// fully visible card on the left.
class _EpisodeHorizontalRail extends StatefulWidget {
  const _EpisodeHorizontalRail({
    required this.seasonKey,
    required this.episodes,
    required this.nextUpIndex,
    this.onTapEpisode,
    this.onDownloadEpisode,
  });

  final String seasonKey;
  final List<PhoneDetailEpisode> episodes;
  final int nextUpIndex;
  final ValueChanged<PhoneDetailEpisode>? onTapEpisode;
  final ValueChanged<PhoneDetailEpisode>? onDownloadEpisode;

  static const double cardWidth = 264.0;
  static const double cardGap = 12.0;

  @override
  State<_EpisodeHorizontalRail> createState() => _EpisodeHorizontalRailState();
}

class _EpisodeHorizontalRailState extends State<_EpisodeHorizontalRail> {
  final ScrollController _controller = ScrollController();
  String? _scrolledKey;

  @override
  void initState() {
    super.initState();
    _scheduleScrollToNextUp();
  }

  @override
  void didUpdateWidget(_EpisodeHorizontalRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seasonKey != widget.seasonKey ||
        oldWidget.nextUpIndex != widget.nextUpIndex ||
        oldWidget.episodes.length != widget.episodes.length) {
      _scheduleScrollToNextUp();
    }
  }

  void _scheduleScrollToNextUp() {
    final sig = '${widget.seasonKey}:${widget.nextUpIndex}:${widget.episodes.length}';
    if (_scrolledKey == sig) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      _scrolledKey = sig;
      final idx = widget.nextUpIndex;
      final target = idx > 0
          ? (idx * (_EpisodeHorizontalRail.cardWidth + _EpisodeHorizontalRail.cardGap))
              .clamp(0.0, _controller.position.maxScrollExtent)
          : 0.0;
      _controller.jumpTo(target);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 212,
      child: ListView.separated(
        key: const Key('ev_phone_detail_episodes'),
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
        itemCount: widget.episodes.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: _EpisodeHorizontalRail.cardGap),
        itemBuilder: (context, index) {
          final ep = widget.episodes[index];
          return _EpisodeCard(
            episode: ep,
            width: _EpisodeHorizontalRail.cardWidth,
            onTap: () => widget.onTapEpisode?.call(ep),
            onDownload: () => widget.onDownloadEpisode?.call(ep),
          );
        },
      ),
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  const _EpisodeCard({
    required this.episode,
    required this.width,
    this.onTap,
    this.onDownload,
  });

  final PhoneDetailEpisode episode;
  final double width;
  final VoidCallback? onTap;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);
    final nextBadgeBg = theme.isPaper ? theme.priBg : const Color(0xFFFFFFFF);
    final nextBadgeFg = theme.isPaper ? theme.priFg : const Color(0xFF0B0B0D);

    final Widget dlIcon = switch (episode.downloadState) {
      PhoneEpisodeDownloadState.downloaded => EvIcon(
        EvIcons.ok,
        size: 18,
        color: PhoneColors.success(theme),
        active: false,
      ),
      PhoneEpisodeDownloadState.downloading => SizedBox(
        width: 22,
        height: 22,
        child: CustomPaint(
          painter: _EpisodeRingPainter(
            progress: (episode.downloadPercent / 100.0).clamp(0.0, 1.0),
            trackColor: const Color.fromRGBO(255, 255, 255, 0.30),
            arcColor: const Color(0xFFFFFFFF),
          ),
        ),
      ),
      PhoneEpisodeDownloadState.paused => EvIcon(
        EvIcons.play,
        size: 14,
        color: const Color(0xFFFFFFFF),
        active: false,
      ),
      PhoneEpisodeDownloadState.waitingWifi => EvIcon(
        EvIcons.wifi,
        size: 16,
        color: PhoneColors.warning(theme),
        active: false,
      ),
      PhoneEpisodeDownloadState.queued => EvIcon(
        EvIcons.clock,
        size: 16,
        color: const Color(0xFFFFFFFF),
        active: false,
      ),
      PhoneEpisodeDownloadState.failed => EvIcon(
        EvIcons.refresh,
        size: 16,
        color: PhoneColors.destructive(theme),
        active: false,
      ),
      PhoneEpisodeDownloadState.none => EvIcon(
        EvIcons.download,
        size: 16,
        color: const Color(0xFFFFFFFF),
        active: false,
      ),
    };

    return GestureDetector(
      key: Key('ev_phone_ep_card_${episode.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              decoration: episode.isCurrent
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(r + 2),
                      border: Border.all(
                        color: theme.ink.withValues(alpha: 0.85),
                        width: 1.5,
                      ),
                    )
                  : null,
              padding: episode.isCurrent ? const EdgeInsets.all(1.5) : null,
              child: Stack(
                children: [
                  PhoneThumb(
                    image: episode.still,
                    fallbackTitle: '${episode.number} · ${episode.title}',
                    width: width,
                    played: episode.played,
                    progress: episode.progress,
                  ),
                  if (episode.isCurrent)
                    Positioned(
                      left: 10,
                      bottom: episode.progress != null && episode.progress! > 0
                          ? 18
                          : 10,
                      child: Container(
                        key: const Key('ev_phone_ep_next_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: nextBadgeBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            EvIcon(
                              resolvePhoneIcon(
                                EvIcons.play,
                                isPaper: theme.isPaper,
                              ),
                              size: 12,
                              color: nextBadgeFg,
                              active: false,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '下一集',
                              style: PhoneText.body(
                                theme,
                                size: 14,
                                weight: FontWeight.w600,
                                color: nextBadgeFg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    right: 8,
                    bottom: episode.progress != null && episode.progress! > 0
                        ? 18
                        : 10,
                    child: GestureDetector(
                      key: Key('ev_phone_ep_dl_${episode.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onDownload,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromRGBO(11, 11, 13, 0.56),
                        ),
                        alignment: Alignment.center,
                        child: dlIcon,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${episode.number} · ${episode.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(
                theme,
                size: 16,
                weight: FontWeight.w600,
                tabular: true,
              ),
            ),
            if (episode.meta.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                episode.meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PhoneText.meta(
                  theme,
                  size: 14,
                  color: episode.isCurrent
                      ? PhoneColors.subtle(theme)
                      : PhoneColors.mutedFg(theme),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CollectionShelfSection extends StatelessWidget {
  const _CollectionShelfSection({
    required this.collection,
    required this.items,
    required this.currentItemId,
    this.onTapAll,
    this.onTapCard,
  });

  final CollectionMembership? collection;
  final List<MediaCard> items;
  final String? currentItemId;
  final VoidCallback? onTapAll;
  final ValueChanged<MediaCard>? onTapCard;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final title = collection != null ? '${collection!.displayName}系列' : '所属系列';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.section(theme),
                      ),
                    ),
                    if (collection != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: PhoneColors.secondary(theme),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '第 ${collection!.position} / ${collection!.total} 部',
                          style: PhoneText.meta(theme, size: 14),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onTapAll != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapAll,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '查看全部',
                        style: PhoneText.meta(theme, size: 14),
                      ),
                      const SizedBox(width: 2),
                      EvIcon(
                        EvIcons.right,
                        size: 14,
                        color: PhoneColors.mutedFg(theme),
                        active: false,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 174,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: PhoneMetrics.pagePadding,
            ),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final isCurrent = item.id == currentItemId;
              return GestureDetector(
                onTap: isCurrent ? null : () => onTapCard?.call(item),
                child: Stack(
                  children: [
                    Container(
                      decoration: isCurrent
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                PhoneMetrics.posterRadius(theme) + 2,
                              ),
                              border: Border.all(
                                color: theme.ink,
                                width: 2,
                              ),
                            )
                          : null,
                      child: PhonePoster(
                        image: resolveArtworkImage(
                          item.art.poster,
                          physicalWidth:
                              (112 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                        ),
                        fallbackTitle: item.title,
                        fallbackColor: item.art.poster.fallbackColor,
                        width: 112,
                      ),
                    ),
                    if (isCurrent)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.indBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '本片',
                            style: PhoneText.body(
                              theme,
                              size: 14,
                              weight: FontWeight.w600,
                              color: theme.indFg,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DetailInfoTable extends StatelessWidget {
  const _DetailInfoTable({
    required this.title,
    required this.rows,
  });

  final String title;
  final List<PhoneDetailInfoRow> rows;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: PhoneText.section(theme)),
          const SizedBox(height: 10),
          Container(height: 1, color: theme.line),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Container(height: 1, color: theme.line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      rows[i].label,
                      style: PhoneText.meta(theme, size: 15),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      rows[i].value,
                      style: PhoneText.body(theme, size: 15),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SubtitleSheetContent extends StatelessWidget {
  const _SubtitleSheetContent({
    required this.options,
    required this.onSelect,
  });

  final List<PhoneDetailSubtitleOption> options;
  final ValueChanged<PhoneDetailSubtitleOption> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('开播字幕', style: PhoneText.section(theme)),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) Container(height: 1, color: theme.line),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(options[i]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              options[i].label,
                              style: PhoneText.body(
                                theme,
                                size: 16,
                                weight: options[i].selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          PhoneRadio(selected: options[i].selected),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EpisodeRingPainter extends CustomPainter {
  const _EpisodeRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.4;
    final rect = Offset.zero & size;
    final paintRect = rect.deflate(stroke / 2);
    canvas.drawOval(
      paintRect,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (progress > 0) {
      canvas.drawArc(
        paintRect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..color = arcColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_EpisodeRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor;
}

class _DetailLoadingBody extends StatelessWidget {
  const _DetailLoadingBody({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const PhoneAmbient(),
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: _DetailBackButton(onBack: onBack),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 260,
          child: PhoneSkeleton(width: 200, height: 52, borderRadius: 8),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 326,
          child: PhoneSkeleton(width: 260, height: 16, borderRadius: 6),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: 360,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhoneSkeleton(width: 340, height: 14, borderRadius: 6),
              SizedBox(height: 8),
              PhoneSkeleton(width: 260, height: 14, borderRadius: 6),
            ],
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 416,
          child: Row(
            children: [
              PhoneSkeleton(width: 52, height: 52, borderRadius: 26),
              SizedBox(width: 10),
              PhoneSkeleton(width: 44, height: 44, borderRadius: 22),
              SizedBox(width: 10),
              PhoneSkeleton(width: 44, height: 44, borderRadius: 22),
              SizedBox(width: 10),
              PhoneSkeleton(width: 44, height: 44, borderRadius: 22),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailErrorBody extends StatelessWidget {
  const _DetailErrorBody({
    required this.title,
    this.details,
    this.onBack,
    this.onRetry,
  });

  final String title;
  final String? details;
  final VoidCallback? onBack;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const PhoneAmbient(),
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: _DetailBackButton(onBack: onBack),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 250,
          child: PhoneEmptyState(
            illustration: EvIcons.illPlug,
            illustrationSize: 96,
            title: title,
            message: details,
            actions: [
              PhoneButton(
                label: '重试',
                icon: EvIcons.refresh,
                style: PhoneButtonStyle.primary,
                onTap: onRetry,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WifiAskSheetContent extends StatelessWidget {
  const _WifiAskSheetContent({
    required this.ask,
    this.onPlayAnyway,
    this.onQueueDownload,
    this.onCancel,
  });

  final PhoneWifiAskState ask;
  final VoidCallback? onPlayAnyway;
  final VoidCallback? onQueueDownload;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return PhoneWifiAskSheetContent(
      data: PhoneWifiAskSheetData(
        title: ask.title,
        subtitle: ask.subtitle,
        playAnywayLabel: ask.playAnywayLabel,
        queueDownloadLabel: ask.queueDownloadLabel,
      ),
      onPlayAnyway: onPlayAnyway,
      onQueueDownload: onQueueDownload,
      onCancel: onCancel,
    );
  }
}

class _ActionErrorBanner extends StatelessWidget {
  const _ActionErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final danger = PhoneColors.destructive(theme);
    return PhoneGlass(
      borderRadius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          EvIcon(EvIcons.alert, size: 18, color: danger, active: false),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(theme, size: 14),
            ),
          ),
        ],
      ),
    );
  }
}
