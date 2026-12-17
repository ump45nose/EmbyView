import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

@immutable
class PhoneSearchGenreTile {
  const PhoneSearchGenreTile({
    required this.id,
    required this.name,
    this.thumb,
    this.more,
  });

  final String id;
  final String name;
  final ImageProvider<Object>? thumb;
  final WallQuery? more;
}

@immutable
class PhoneSearchPersonResult {
  const PhoneSearchPersonResult({
    required this.id,
    required this.name,
    required this.subtitle,
    this.portrait,
  });

  final String id;
  final String name;
  final String subtitle;
  final ImageProvider<Object>? portrait;
}

@immutable
class PhoneSearchMediaResult {
  const PhoneSearchMediaResult({
    required this.card,
    required this.zoneIcon,
    required this.metaLine,
    this.posterImage,
  });

  final MediaCard card;
  final EvIconData zoneIcon;
  final String metaLine;
  final ImageProvider<Object>? posterImage;
}

@immutable
class PhoneSearchBestMatch {
  const PhoneSearchBestMatch({
    required this.card,
    required this.zoneIcon,
    required this.metaLine,
    this.posterImage,
    this.preparingPlay = false,
    this.playError,
  });

  final MediaCard card;
  final EvIconData zoneIcon;
  final String metaLine;
  final ImageProvider<Object>? posterImage;
  final bool preparingPlay;
  final String? playError;
}

/// Immutable state for [PhoneSearchPage].
@immutable
class PhoneSearchState {
  const PhoneSearchState({
    this.query = '',
    this.loading = false,
    this.searched = true,
    this.errorTitle,
    this.errorDetails,
    this.recentQueries = const [],
    this.genresTitle = '类型',
    this.genres = const [],
    this.bestMatch,
    this.people = const [],
    this.mediaTotalCount = 0,
    this.mediaResults = const [],
    this.hasMore = false,
    this.loadingMore = false,
    this.downloadBadge = 2,
  });

  final String query;
  final bool loading;
  final bool searched;
  final String? errorTitle;
  final String? errorDetails;
  final List<String> recentQueries;
  final String genresTitle;
  final List<PhoneSearchGenreTile> genres;
  final PhoneSearchBestMatch? bestMatch;
  final List<PhoneSearchPersonResult> people;
  final int mediaTotalCount;
  final List<PhoneSearchMediaResult> mediaResults;
  final bool hasMore;
  final bool loadingMore;
  final int downloadBadge;

  bool get hasQuery => query.trim().isNotEmpty;
  bool get showingError => !loading && errorTitle != null;
  bool get hasAnyResults =>
      bestMatch != null || people.isNotEmpty || mediaResults.isNotEmpty;
  bool get showingEmpty =>
      hasQuery && searched && !loading && !showingError && !hasAnyResults;
}

/// Phone search page (default / results / loading / none / error).
/// Genre tiles display a movie/show Thumb with no icon, per design spec.
class PhoneSearchPage extends StatefulWidget {
  const PhoneSearchPage({
    super.key,
    required this.state,
    this.controller,
    this.focusNode,
    this.onSubmitted,
    this.onClearQuery,
    this.onVoiceSearch,
    this.onTapRecent,
    this.onTapGenre,
    this.onTapPerson,
    this.onTapMedia,
    this.onPlayBestMatch,
    this.onLoadMore,
    this.onRetry,
    this.onBack,
  });

  final PhoneSearchState state;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClearQuery;
  final VoidCallback? onVoiceSearch;
  final ValueChanged<String>? onTapRecent;
  final ValueChanged<PhoneSearchGenreTile>? onTapGenre;
  final ValueChanged<PhoneSearchPersonResult>? onTapPerson;
  final ValueChanged<MediaCard>? onTapMedia;
  final ValueChanged<MediaCard>? onPlayBestMatch;
  final VoidCallback? onLoadMore;
  final VoidCallback? onRetry;
  final VoidCallback? onBack;

  @override
  State<PhoneSearchPage> createState() => _PhoneSearchPageState();
}

class _PhoneSearchPageState extends State<PhoneSearchPage> {
  final ValueNotifier<double> _scrollOffsetNotifier = ValueNotifier<double>(0);

  bool _isShowingResults(PhoneSearchState s) =>
      s.hasQuery &&
      !s.loading &&
      !s.showingError &&
      !s.showingEmpty &&
      s.hasAnyResults;

  @override
  void didUpdateWidget(PhoneSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldMode = (
      oldWidget.state.loading,
      oldWidget.state.showingError,
      oldWidget.state.showingEmpty,
      _isShowingResults(oldWidget.state),
    );
    final newMode = (
      widget.state.loading,
      widget.state.showingError,
      widget.state.showingEmpty,
      _isShowingResults(widget.state),
    );
    if (oldMode != newMode) {
      _scrollOffsetNotifier.value = 0;
    }
  }

  @override
  void dispose() {
    _scrollOffsetNotifier.dispose();
    super.dispose();
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      final next = n.metrics.pixels < 0 ? 0.0 : n.metrics.pixels;
      if ((next - _scrollOffsetNotifier.value).abs() > 0.5) {
        _scrollOffsetNotifier.value = next;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final showResults = _isShowingResults(state);
    final topInset = MediaQuery.paddingOf(context).top;
    final barTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;
    final shieldHeight =
        (barTop + 70.0) > (44.0 + 52.0 + 18.0) ? (barTop + 70.0) : (44.0 + 52.0 + 18.0);
    return PhoneShellScaffold(
      showTabBar: false,
      bottomFadeHeight: 0,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!state.loading) const PhoneAmbient(),
          if (state.loading)
            _SearchLoadingBody(state: state)
          else if (state.showingError)
            _SearchErrorBody(
              title: state.errorTitle!,
              details: state.errorDetails,
              onRetry: widget.onRetry,
            )
          else if (state.showingEmpty)
            _SearchNoneBody(query: state.query.trim())
          else if (showResults)
            NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: _SearchResultsBody(
                state: state,
                onTapPerson: widget.onTapPerson,
                onTapMedia: widget.onTapMedia,
                onPlayBestMatch: widget.onPlayBestMatch,
                onLoadMore: widget.onLoadMore,
              ),
            )
          else
            NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: _SearchDefaultBody(
                state: state,
                onTapRecent: widget.onTapRecent,
                onTapGenre: widget.onTapGenre,
              ),
            ),
          PhoneTopBarBackdropShield(
            scrollOffsetListenable: _scrollOffsetNotifier,
            rampStart: 4.0,
            rampDistance: 36.0,
            height: shieldHeight,
          ),
          Positioned(
            left: 16,
            right: 16,
            top: 44,
            child: _SearchBar(
              query: state.query,
              controller: widget.controller,
              focusNode: widget.focusNode,
              onBack: widget.onBack,
              onSubmitted: widget.onSubmitted,
              onClear: widget.onClearQuery,
              onVoice: widget.onVoiceSearch,
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.query,
    this.controller,
    this.focusNode,
    this.onBack,
    this.onSubmitted,
    this.onClear,
    this.onVoice,
  });

  final String query;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final VoidCallback? onBack;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final VoidCallback? onVoice;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final isInteractive = controller != null && focusNode != null;
    return Row(
      children: [
        if (onBack != null) ...[
          EvIconButton(
            key: const Key('ev_phone_search_back'),
            icon: EvIcons.left,
            size: PhoneMetrics.iconBtnSize,
            iconSize: 22,
            semanticLabel: '返回',
            onPressed: onBack,
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: isInteractive ? () => focusNode!.requestFocus() : null,
            child: PhoneGlass(
              height: 52,
              borderRadius: 26,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  EvIcon(EvIcons.search, size: 22, color: theme.ink, active: false),
                  const SizedBox(width: 10),
                  Expanded(
                    child: isInteractive
                        ? Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              if (query.isEmpty)
                                IgnorePointer(
                                  child: Text(
                                    '片名、演员、导演',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PhoneText.body(
                                      theme,
                                      size: 16,
                                      color: PhoneColors.faint(theme),
                                    ),
                                  ),
                                ),
                              EditableText(
                                key: const Key('ev_phone_search_input'),
                                controller: controller!,
                                focusNode: focusNode!,
                                style: PhoneText.body(theme, size: 16),
                                cursorColor: PhoneColors.brand(theme),
                                backgroundCursorColor: PhoneColors.muted(theme),
                                maxLines: 1,
                                textInputAction: TextInputAction.search,
                                onSubmitted: onSubmitted,
                              ),
                            ],
                          )
                        : (query.isEmpty
                              ? Text(
                                  '片名、演员、导演',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PhoneText.body(
                                    theme,
                                    size: 16,
                                    color: PhoneColors.faint(theme),
                                  ),
                                )
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        query,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PhoneText.body(theme, size: 16),
                                      ),
                                    ),
                                    Container(
                                      width: 2,
                                      height: 20,
                                      margin: const EdgeInsets.only(left: 1),
                                      color: PhoneColors.brand(theme),
                                    ),
                                  ],
                                )),
                  ),
                  if (query.isNotEmpty)
                    GestureDetector(
                      key: const Key('ev_phone_search_clear'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onClear,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: EvIcon(
                          EvIcons.x,
                          size: 18,
                          color: PhoneColors.mutedFg(theme),
                          active: false,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        EvIconButton(
          icon: EvIcons.mic,
          size: 52,
          iconSize: 22,
          semanticLabel: '语音输入',
          onPressed: onVoice,
        ),
      ],
    );
  }
}

class _SearchDefaultBody extends StatelessWidget {
  const _SearchDefaultBody({
    required this.state,
    this.onTapRecent,
    this.onTapGenre,
  });

  final PhoneSearchState state;
  final ValueChanged<String>? onTapRecent;
  final ValueChanged<PhoneSearchGenreTile>? onTapGenre;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);

    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 120, bottom: PhoneMetrics.tabBarClearance),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.recentQueries.isNotEmpty) ...[
            const PhoneListHeader(
              title: '最近',
              icon: EvIcons.clock,
              margin: EdgeInsets.fromLTRB(20, 4, 20, 12),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in state.recentQueries)
                    EvChip(
                      key: Key('ev_phone_search_recent_$q'),
                      label: q,
                      onPressed: () => onTapRecent?.call(q),
                    ),
                ],
              ),
            ),
          ],
          if (state.genres.isNotEmpty) ...[
            PhoneListHeader(
              title: state.genresTitle,
              icon: EvIcons.grid,
              margin: EdgeInsets.fromLTRB(
                20,
                state.recentQueries.isEmpty ? 4 : 28,
                20,
                12,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: GridView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 10,
                  childAspectRatio: 16 / 9,
                ),
                itemCount: state.genres.length,
                itemBuilder: (context, index) {
                  final g = state.genres[index];
                  return GestureDetector(
                    onTap: () => onTapGenre?.call(g),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(r),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: PhoneColors.secondary(theme)),
                          if (g.thumb != null)
                            Image(
                              image: g.thumb!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0.35, 1.0],
                                colors: [
                                  Color(0x00000000),
                                  Color.fromRGBO(0, 0, 0, 0.78),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 12,
                            bottom: 9,
                            child: Text(
                              g.name,
                              style: PhoneText.body(
                                theme,
                                size: 18,
                                weight: FontWeight.w600,
                                color: const Color(0xFFFFFFFF),
                              ).copyWith(
                                shadows: const [
                                  Shadow(
                                    offset: Offset(0, 1),
                                    blurRadius: 6,
                                    color: Color.fromRGBO(0, 0, 0, 0.50),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SearchResultsBody extends StatelessWidget {
  const _SearchResultsBody({
    required this.state,
    this.onTapPerson,
    this.onTapMedia,
    this.onPlayBestMatch,
    this.onLoadMore,
  });

  final PhoneSearchState state;
  final ValueChanged<PhoneSearchPersonResult>? onTapPerson;
  final ValueChanged<MediaCard>? onTapMedia;
  final ValueChanged<MediaCard>? onPlayBestMatch;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final best = state.bestMatch;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (state.hasMore &&
            !state.loadingMore &&
            onLoadMore != null &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 240) {
          onLoadMore!();
        }
        return false;
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 116, bottom: PhoneMetrics.tabBarClearance),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (best != null) ...[
              const PhoneListHeader(
                title: '最佳匹配',
                margin: EdgeInsets.fromLTRB(20, 4, 20, 8),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GestureDetector(
                  key: Key('ev_phone_search_best_${best.card.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTapMedia?.call(best.card),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PhoneColors.secondary(theme),
                      borderRadius: BorderRadius.circular(
                        PhoneMetrics.cardRadius(theme),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            PhonePoster(
                              image: best.posterImage ??
                                  resolveArtworkImage(best.card.art.poster),
                              fallbackTitle: best.card.title,
                              width: 64,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    best.card.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: PhoneText.body(
                                      theme,
                                      size: 17,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      PhoneZoneIcon(
                                        best.zoneIcon,
                                        size: 16,
                                        color: PhoneColors.mutedFg(theme),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          best.metaLine,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PhoneText.meta(theme, size: 14),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (best.card.kind != MediaKind.collection &&
                                      onPlayBestMatch != null) ...[
                                    const SizedBox(height: 10),
                                    PhoneButton(
                                      key: const Key('ev_phone_search_best_play'),
                                      label: best.preparingPlay ? '准备播放…' : '立即播放',
                                      icon: EvIcons.play,
                                      iconSize: 16,
                                      height: 38,
                                      style: PhoneButtonStyle.primary,
                                      onTap: best.preparingPlay
                                          ? null
                                          : () => onPlayBestMatch!(best.card),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (best.playError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            best.playError!,
                            style: PhoneText.body(
                              theme,
                              size: 14,
                              color: PhoneColors.brand(theme),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (state.people.isNotEmpty) ...[
              const PhoneListHeader(
                title: '人物',
                margin: EdgeInsets.fromLTRB(20, 4, 20, 8),
              ),
              for (final person in state.people)
                GestureDetector(
                  key: Key('ev_phone_search_person_${person.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTapPerson?.call(person),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                    child: Row(
                      children: [
                        ClipOval(
                          child: Container(
                            width: 56,
                            height: 56,
                            color: PhoneColors.muted(theme),
                            child: person.portrait != null
                                ? Image(
                                    image: person.portrait!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Center(
                                      child: EvIcon(
                                        EvIcons.user,
                                        size: 28,
                                        color: PhoneColors.mutedFg(theme),
                                        active: false,
                                      ),
                                    ),
                                  )
                                : Center(
                                    child: EvIcon(
                                      EvIcons.user,
                                      size: 28,
                                      color: PhoneColors.mutedFg(theme),
                                      active: false,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                person.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PhoneText.body(theme, size: 17, weight: FontWeight.w600),
                              ),
                              if (person.subtitle.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  person.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PhoneText.meta(theme, size: 14),
                                ),
                              ],
                            ],
                          ),
                        ),
                        EvIcon(
                          EvIcons.right,
                          size: 18,
                          color: PhoneColors.mutedFg(theme),
                          active: false,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            if (state.mediaResults.isNotEmpty) ...[
              PhoneListHeader(
                title: '影片',
                count: '${state.mediaTotalCount > 0 ? state.mediaTotalCount : state.mediaResults.length}',
                margin: const EdgeInsets.fromLTRB(20, 18, 20, 4),
              ),
              for (final item in state.mediaResults)
                GestureDetector(
                  key: Key('ev_phone_search_media_${item.card.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTapMedia?.call(item.card),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
                    child: Row(
                      children: [
                        PhonePoster(
                          image: item.posterImage ??
                              resolveArtworkImage(item.card.art.poster),
                          fallbackTitle: item.card.title,
                          width: 60,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.card.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PhoneText.body(theme, size: 17, weight: FontWeight.w600),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  PhoneZoneIcon(
                                    item.zoneIcon,
                                    size: 16,
                                    color: PhoneColors.mutedFg(theme),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      item.metaLine,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PhoneText.meta(theme, size: 14),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            if (state.hasMore)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: PhoneButton(
                  key: const Key('ev_phone_search_load_more'),
                  label: state.loadingMore ? '加载中…' : '加载更多',
                  height: 44,
                  expand: true,
                  style: PhoneButtonStyle.secondary,
                  onTap: state.loadingMore ? null : onLoadMore,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchLoadingBody extends StatelessWidget {
  const _SearchLoadingBody({required this.state});

  final PhoneSearchState state;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        for (var i = 0; i < 6; i++)
          Positioned(
            left: 20,
            top: 128.0 + i * 104,
            child: const Row(
              children: [
                PhoneSkeleton(width: 60, height: 90, borderRadius: 6),
                SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PhoneSkeleton(width: 150, height: 17, borderRadius: 6),
                    SizedBox(height: 8),
                    PhoneSkeleton(width: 90, height: 14, borderRadius: 6),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SearchNoneBody extends StatelessWidget {
  const _SearchNoneBody({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 260,
          child: PhoneEmptyState(
            illustration: EvIcons.illEmpty,
            illustrationSize: 96,
            title: '没找到「$query」',
            message: '片名 · 演员 · 导演 都没有',
          ),
        ),
      ],
    );
  }
}

class _SearchErrorBody extends StatelessWidget {
  const _SearchErrorBody({
    required this.title,
    this.details,
    this.onRetry,
  });

  final String title;
  final String? details;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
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
                  key: const Key('ev_phone_search_retry'),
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
