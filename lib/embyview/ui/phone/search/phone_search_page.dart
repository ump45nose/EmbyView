import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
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
  });

  final String id;
  final String name;
  final ImageProvider<Object>? thumb;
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
  });

  final MediaCard card;
  final EvIconData zoneIcon;
  final String metaLine;
}

/// Immutable state for [PhoneSearchPage].
@immutable
class PhoneSearchState {
  const PhoneSearchState({
    this.query = '',
    this.loading = false,
    this.recentQueries = const [],
    this.genres = const [],
    this.people = const [],
    this.mediaTotalCount = 0,
    this.mediaResults = const [],
    this.downloadBadge = 2,
  });

  final String query;
  final bool loading;
  final List<String> recentQueries;
  final List<PhoneSearchGenreTile> genres;
  final List<PhoneSearchPersonResult> people;
  final int mediaTotalCount;
  final List<PhoneSearchMediaResult> mediaResults;
  final int downloadBadge;

  bool get hasQuery => query.isNotEmpty;
  bool get showingEmpty => hasQuery && !loading && people.isEmpty && mediaResults.isEmpty;
}

/// Phone search page (default / results / loading / none).
/// Genre tiles display a movie/show Thumb with no icon, per design spec.
class PhoneSearchPage extends StatelessWidget {
  const PhoneSearchPage({
    super.key,
    required this.state,
    this.onClearQuery,
    this.onVoiceSearch,
    this.onTapRecent,
    this.onTapGenre,
    this.onTapPerson,
    this.onTapMedia,
    this.onSelectTab,
  });

  final PhoneSearchState state;
  final VoidCallback? onClearQuery;
  final VoidCallback? onVoiceSearch;
  final ValueChanged<String>? onTapRecent;
  final ValueChanged<PhoneSearchGenreTile>? onTapGenre;
  final ValueChanged<PhoneSearchPersonResult>? onTapPerson;
  final ValueChanged<MediaCard>? onTapMedia;
  final ValueChanged<PhoneTab>? onSelectTab;

  @override
  Widget build(BuildContext context) {
    final hasResults = state.hasQuery && !state.loading && !state.showingEmpty;
    return PhoneShellScaffold(
      currentTab: PhoneTab.search,
      onSelectTab: onSelectTab,
      downloadBadge: state.downloadBadge,
      bottomFadeHeight: hasResults ? 80 : 0,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!state.loading) const PhoneAmbient(),
          if (state.loading)
            _SearchLoadingBody(state: state)
          else if (!state.hasQuery)
            _SearchDefaultBody(
              state: state,
              onTapRecent: onTapRecent,
              onTapGenre: onTapGenre,
            )
          else if (state.showingEmpty)
            _SearchNoneBody(query: state.query)
          else
            _SearchResultsBody(
              state: state,
              onTapPerson: onTapPerson,
              onTapMedia: onTapMedia,
            ),
          Positioned(
            left: 16,
            right: 16,
            top: 44,
            child: _SearchBar(
              query: state.query,
              onClear: onClearQuery,
              onVoice: onVoiceSearch,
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
    this.onClear,
    this.onVoice,
  });

  final String query;
  final VoidCallback? onClear;
  final VoidCallback? onVoice;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Row(
      children: [
        Expanded(
          child: PhoneGlass(
            height: 52,
            borderRadius: 26,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                EvIcon(EvIcons.search, size: 22, color: theme.ink, active: false),
                const SizedBox(width: 10),
                Expanded(
                  child: query.isEmpty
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
                        ),
                ),
                if (query.isNotEmpty)
                  GestureDetector(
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
        const SizedBox(width: 10),
        PhoneIconButton(
          icon: EvIcons.mic,
          size: 52,
          iconSize: 22,
          semanticLabel: '语音输入',
          onTap: onVoice,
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
                    PhoneChip(
                      label: q,
                      onTap: () => onTapRecent?.call(q),
                    ),
                ],
              ),
            ),
          ],
          if (state.genres.isNotEmpty) ...[
            const PhoneListHeader(
              title: '类型',
              icon: EvIcons.grid,
              margin: EdgeInsets.fromLTRB(20, 28, 20, 12),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: GridView.builder(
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
  });

  final PhoneSearchState state;
  final ValueChanged<PhoneSearchPersonResult>? onTapPerson;
  final ValueChanged<MediaCard>? onTapMedia;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 116, bottom: PhoneMetrics.tabBarClearance),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.people.isNotEmpty) ...[
            const PhoneListHeader(
              title: '人物',
              margin: EdgeInsets.fromLTRB(20, 4, 20, 8),
            ),
            for (final person in state.people)
              GestureDetector(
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
                            const SizedBox(height: 2),
                            Text(
                              person.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PhoneText.meta(theme, size: 14),
                            ),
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
                behavior: HitTestBehavior.opaque,
                onTap: () => onTapMedia?.call(item.card),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
                  child: Row(
                    children: [
                      PhonePoster(
                        image: resolveArtworkImage(item.card.art.poster),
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
        ],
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
