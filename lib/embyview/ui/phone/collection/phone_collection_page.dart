import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

@immutable
class PhoneCollectionEntry {
  const PhoneCollectionEntry({
    required this.card,
    required this.displayTitle,
    required this.metaLine,
    this.played = false,
    this.progress,
    this.overview = '',
    this.thumbImage,
  });

  final MediaCard card;
  final String displayTitle;
  final String metaLine;
  final bool played;
  final double? progress;
  final String overview;
  final ImageProvider<Object>? thumbImage;
}

/// Immutable state for [PhoneCollectionPage].
@immutable
class PhoneCollectionState {
  const PhoneCollectionState({
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.title = '',
    this.score,
    this.metaItems = const [],
    this.overview = '',
    this.backdrop,
    this.logo,
    this.entries = const [],
    this.nextActionLabel,
    this.allPlayedLabel,
    this.allPlayed = false,
    this.saving = false,
    this.actionError,
    this.downloadBadge = 2,
  });

  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final String title;
  final String? score;
  final List<String> metaItems;
  final String overview;
  final ImageProvider<Object>? backdrop;
  final ImageProvider<Object>? logo;
  final List<PhoneCollectionEntry> entries;
  final String? nextActionLabel;
  final String? allPlayedLabel;
  final bool allPlayed;
  final bool saving;
  final String? actionError;
  final int downloadBadge;

  bool get showingError => !loading && errorTitle != null;
}

/// Phone collection page: a full-height poster hero like home, then every film
/// in release order.
class PhoneCollectionPage extends StatelessWidget {
  const PhoneCollectionPage({
    super.key,
    required this.state,
    this.onBack,
    this.onShuffle,
    this.onPlayNext,
    this.onToggleAllPlayed,
    this.onTapEntry,
    this.onPlayEntry,
    this.onRetry,
  });

  final PhoneCollectionState state;
  final VoidCallback? onBack;
  final VoidCallback? onShuffle;
  final VoidCallback? onPlayNext;
  final VoidCallback? onToggleAllPlayed;
  final ValueChanged<MediaCard>? onTapEntry;
  final ValueChanged<MediaCard>? onPlayEntry;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (state.loading) {
      body = _CollectionLoadingBody(onBack: onBack);
    } else if (state.showingError) {
      body = _CollectionErrorBody(
        title: state.errorTitle!,
        details: state.errorDetails,
        onBack: onBack,
        onRetry: onRetry,
      );
    } else {
      body = _CollectionContentBody(
        state: state,
        onBack: onBack,
        onShuffle: onShuffle,
        onPlayNext: onPlayNext,
        onToggleAllPlayed: onToggleAllPlayed,
        onTapEntry: onTapEntry,
        onPlayEntry: onPlayEntry,
      );
    }

    return PhoneShellScaffold(
      showTabBar: false,
      bottomFadeHeight: 0,
      overlay: state.actionError != null
          ? Positioned(
              left: 20,
              right: 20,
              bottom: 24,
              child: Center(
                child: PhoneGlass(
                  borderRadius: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Builder(
                    builder: (ctx) => Text(
                      state.actionError!,
                      style: PhoneText.body(EvTheme.of(ctx), size: 14),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: body,
    );
  }
}

class _CollectionContentBody extends StatefulWidget {
  const _CollectionContentBody({
    required this.state,
    this.onBack,
    this.onShuffle,
    this.onPlayNext,
    this.onToggleAllPlayed,
    this.onTapEntry,
    this.onPlayEntry,
  });

  final PhoneCollectionState state;
  final VoidCallback? onBack;
  final VoidCallback? onShuffle;
  final VoidCallback? onPlayNext;
  final VoidCallback? onToggleAllPlayed;
  final ValueChanged<MediaCard>? onTapEntry;
  final ValueChanged<MediaCard>? onPlayEntry;

  @override
  State<_CollectionContentBody> createState() => _CollectionContentBodyState();
}

class _CollectionContentBodyState extends State<_CollectionContentBody> {
  /// The hero fills the first screen down to a peek of the film list.
  static const double _heroFraction = 0.90;

  /// Longer series scroll sideways instead of stretching the page.
  static const int _maxStackedFilms = 6;

  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();
  bool _overHeroBackdrop = true;

  @override
  void initState() {
    super.initState();
    _scrollOffset.addListener(_onScrollOffsetChanged);
  }

  void _onScrollOffsetChanged() {
    final over = _scrollOffset.value < 56.0;
    if (over != _overHeroBackdrop && mounted) {
      setState(() => _overHeroBackdrop = over);
    }
  }

  @override
  void dispose() {
    _scrollOffset.removeListener(_onScrollOffsetChanged);
    _scrollOffset.dispose();
    super.dispose();
  }

  List<Widget> _buildFilms(List<PhoneCollectionEntry> entries) {
    Widget film(int i, {double? width}) => _CollectionFilm(
          index: i + 1,
          entry: entries[i],
          width: width,
          onTap: () => widget.onTapEntry?.call(entries[i].card),
          onPlay: widget.onPlayEntry == null
              ? null
              : () => widget.onPlayEntry!.call(entries[i].card),
        );
    if (entries.length <= _maxStackedFilms) {
      return [
        for (var i = 0; i < entries.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              PhoneMetrics.pagePadding,
              0,
              PhoneMetrics.pagePadding,
              24,
            ),
            child: film(i),
          ),
      ];
    }
    return [
      SingleChildScrollView(
        key: const Key('ev_phone_collection_track'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) const SizedBox(width: 16),
              film(i, width: 288),
            ],
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final screenH = MediaQuery.sizeOf(context).height;
    final backTop = math.max(PhoneMetrics.topBarPaddingTop, topInset + 8.0);
    final hasActions =
        state.nextActionLabel != null || state.allPlayedLabel != null;
    final hasDarkTopBackdrop =
        !theme.isPaper && state.backdrop != null && _overHeroBackdrop;
    final pillRadius = BorderRadius.circular(theme.isPaper ? 10 : 22);
    final pillBg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.glass;
    final pillBorder = theme.isPaper ? const Color(0xFFD1CFC5) : theme.glassBorder;

    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: hasDarkTopBackdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PhonePosterBackdrop(
            image: state.backdrop,
            scrollOffsetListenable: _scrollOffset,
            paperFadeStart: 0.36,
            paperFadeEnd: 0.68,
            cinemaFadeStart: 0.38,
            cinemaFadeEnd: 0.76,
          ),
          PhoneScrollOffsetObserver(
            tracker: _scrollOffset,
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom:
                    PhoneMetrics.tabBarClearance +
                    MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(minHeight: screenH * _heroFraction),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: backTop + 56),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: PhoneMetrics.pagePadding,
                          ),
                          child: _CollectionHeroInfo(state: state),
                        ),
                        if (hasActions) ...[
                          const SizedBox(height: 16),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PhoneMetrics.pagePadding,
                            ),
                            child: Row(
                              children: [
                                if (state.nextActionLabel != null) ...[
                                  EvPlayButton(
                                    key: const Key('ev_phone_collection_play_next'),
                                    onImage: !theme.isPaper,
                                    onPressed: widget.onPlayNext,
                                  ),
                                  const SizedBox(width: 10),
                                  GestureDetector(
                                    key: const Key('ev_phone_collection_next'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: widget.onPlayNext,
                                    child: Container(
                                      height: PhoneMetrics.iconBtnSize,
                                      padding: const EdgeInsets.symmetric(horizontal: 16),
                                      decoration: BoxDecoration(
                                        color: pillBg,
                                        borderRadius: pillRadius,
                                        border: Border.all(color: pillBorder, width: 1),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          EvIcon(
                                            EvIcons.stack,
                                            size: 18,
                                            color: theme.ink,
                                            active: false,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            state.nextActionLabel!,
                                            style: PhoneText.body(
                                              theme,
                                              size: 15,
                                              weight: FontWeight.w600,
                                              color: theme.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                if (state.nextActionLabel != null &&
                                    state.allPlayedLabel != null)
                                  const SizedBox(width: 10),
                                if (state.allPlayedLabel != null)
                                  PhoneMorphTransition(
                                    trigger: state.allPlayed,
                                    child: EvToggleIconButton.watched(
                                      key: const Key('ev_phone_collection_all_played'),
                                      value: state.allPlayed,
                                      tooltip: state.saving
                                          ? '处理中…'
                                          : state.allPlayedLabel!,
                                      onImage: !theme.isPaper,
                                      onChanged: state.saving
                                          ? null
                                          : (_) => widget.onToggleAllPlayed?.call(),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (state.entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 64),
                      child: PhoneEmptyState(
                        illustration: EvIcons.illEmpty,
                        illustrationSize: 88,
                        title: '这个合集里还没有影片',
                      ),
                    )
                  else ...[
                    const PhoneSectionHeader(title: '按上映顺序', showChevron: false),
                    const SizedBox(height: 12),
                    ..._buildFilms(state.entries),
                  ],
                ],
              ),
            ),
          ),
          PhoneTopBarBackdropShield(scrollOffsetListenable: _scrollOffset),
          Positioned(
            left: PhoneMetrics.topBarPaddingHorizontal,
            right: PhoneMetrics.topBarPaddingHorizontal,
            top: backTop,
            child: Row(
              children: [
                PhoneBackButton(
                  key: const Key('ev_phone_collection_back'),
                  onPressed: widget.onBack,
                ),
                const Spacer(),
                if (state.entries.isNotEmpty)
                  PhoneRoundButton(
                    key: const Key('ev_phone_collection_shuffle'),
                    icon: EvIcons.shuffle,
                    semanticLabel: '随机播放',
                    onPressed: widget.onShuffle,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionHeroInfo extends StatelessWidget {
  const _CollectionHeroInfo({required this.state});

  final PhoneCollectionState state;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final wordmark = Text(
      state.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: PhoneText.title(theme, size: 32),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!theme.isPaper && state.logo != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260, maxHeight: 80),
            child: Image(
              image: state.logo!,
              height: 76,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
              errorBuilder: (_, _, _) => wordmark,
            ),
          )
        else
          wordmark,
        if (state.score != null || state.metaItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          PhoneHeroMetaRow(score: state.score, items: state.metaItems),
        ],
        if (state.overview.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            state.overview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: PhoneText.body(
              theme,
              size: 15,
              color: PhoneColors.subtle(theme),
              height: 1.5,
            ),
          ),
        ],
        if (state.entries.length > 1) ...[
          const SizedBox(height: 16),
          _CollectionProgress(entries: state.entries),
        ],
      ],
    );
  }
}

/// One segment per film: filled when watched, partly filled while in progress.
/// Too many films for readable segments fall back to one continuous bar.
class _CollectionProgress extends StatelessWidget {
  const _CollectionProgress({required this.entries});

  final List<PhoneCollectionEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final fill = theme.isPaper ? const Color(0xFFD97757) : theme.ink;
    final track = theme.isPaper
        ? const Color.fromRGBO(20, 20, 19, 0.12)
        : const Color.fromRGBO(255, 255, 255, 0.22);
    final gap = entries.length > 20 ? 2.0 : 4.0;
    double fraction(PhoneCollectionEntry e) =>
        e.played ? 1.0 : (e.progress ?? 0.0).clamp(0.0, 1.0);
    Widget bar(double value) => ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: Container(
        height: 5,
        color: track,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value,
          heightFactor: 1,
          child: ColoredBox(color: fill),
        ),
      ),
    );
    return Semantics(
      label: '已看 ${entries.where((e) => e.played).length} / ${entries.length} 部',
      child: LayoutBuilder(
        key: const Key('ev_phone_collection_progress'),
        builder: (context, constraints) {
          final segment =
              (constraints.maxWidth - gap * (entries.length - 1)) /
              entries.length;
          if (segment < 3) {
            final done = entries.fold<double>(0, (sum, e) => sum + fraction(e));
            return bar(done / entries.length);
          }
          return Row(
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(child: bar(fraction(entries[i]))),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CollectionFilm extends StatelessWidget {
  const _CollectionFilm({
    required this.index,
    required this.entry,
    this.width,
    this.onTap,
    this.onPlay,
  });

  final int index;
  final PhoneCollectionEntry entry;
  final double? width;
  final VoidCallback? onTap;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      key: Key('ev_phone_collection_entry_${entry.card.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 60,
              child: Text(
                index.toString().padLeft(2, '0'),
                maxLines: 1,
                softWrap: false,
                style: PhoneText.title(
                  theme,
                  size: 40,
                  color: PhoneColors.faint(theme),
                ).copyWith(height: 1, fontFeatures: PhoneMetrics.tabularNums),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PhoneThumb(
                    image: entry.thumbImage,
                    fallbackTitle: entry.displayTitle,
                    fallbackColor: entry.card.art.landscape.fallbackColor,
                    played: entry.played,
                    progress: entry.progress,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PhoneText.body(
                                theme,
                                size: 16,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              entry.metaLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PhoneText.meta(theme, size: 14),
                            ),
                          ],
                        ),
                      ),
                      if (onPlay != null) ...[
                        const SizedBox(width: 8),
                        EvIconButton(
                          key: Key('ev_phone_collection_play_${entry.card.id}'),
                          icon: EvIcons.play,
                          size: 36,
                          iconSize: 16,
                          semanticLabel: '播放 ${entry.displayTitle}',
                          onPressed: onPlay,
                        ),
                      ],
                    ],
                  ),
                  if (entry.overview.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      entry.overview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.body(
                        theme,
                        size: 14,
                        color: PhoneColors.subtle(theme),
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionLoadingBody extends StatelessWidget {
  const _CollectionLoadingBody({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    return Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: PhoneSkeleton(height: screenH * 0.52, borderRadius: 0),
        ),
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: math.max(
            PhoneMetrics.topBarPaddingTop,
            MediaQuery.paddingOf(context).top + 8.0,
          ),
          child: PhoneBackButton(onPressed: onBack),
        ),
        Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: screenH * 0.58,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhoneSkeleton(width: 220, height: 34, borderRadius: 8),
              SizedBox(height: 14),
              PhoneSkeleton(width: 240, height: 18, borderRadius: 6),
              SizedBox(height: 14),
              PhoneSkeleton(height: 16, borderRadius: 6),
              SizedBox(height: 8),
              PhoneSkeleton(width: 260, height: 16, borderRadius: 6),
              SizedBox(height: 24),
              PhoneSkeleton(width: 220, height: 48, borderRadius: 24),
            ],
          ),
        ),
      ],
    );
  }
}

class _CollectionErrorBody extends StatelessWidget {
  const _CollectionErrorBody({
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
      fit: StackFit.expand,
      children: [
        const PhoneAmbient(),
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: PhoneBackButton(
            onPressed: onBack,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 240,
          child: PhoneEmptyState(
            illustration: EvIcons.illPlug,
            illustrationSize: 96,
            title: title,
            message: details,
            actions: [
              if (onRetry != null)
                PhoneButton(
                  key: const Key('ev_phone_collection_retry'),
                  label: '重试',
                  icon: EvIcons.retry,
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
