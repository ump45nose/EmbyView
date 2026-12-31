import 'dart:math' as math;

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../kit/phone_widgets.dart';
import 'phone_search_page.dart';

bool _isPeopleGroup(SearchGroup g) {
  final id = g.libraryId.toLowerCase();
  final name = g.name.toLowerCase();
  return const ['people', 'person', 'actors', 'cast'].contains(id) ||
      name.contains('人物') ||
      name.contains('演员') ||
      name.contains('people') ||
      name.contains('person');
}

EvIconData _zoneIconForCard(MediaCard card) => switch (card.kind) {
  MediaKind.series || MediaKind.episode => EvIcons.navTv,
  MediaKind.collection => EvIcons.navBox,
  MediaKind.movie => EvIcons.navMovie,
};

String _kindLabel(MediaKind kind) => switch (kind) {
  MediaKind.movie => '电影',
  MediaKind.series => '剧集',
  MediaKind.episode => '剧集',
  MediaKind.collection => '合集',
};

String _mediaMetaLine(MediaCard card) {
  final parts = <String>[_kindLabel(card.kind)];
  if (card.year != null && card.year! > 0) {
    parts.add('${card.year}');
  }
  return parts.join(' · ');
}

/// Pure mapping from shared search data/status fields to [PhoneSearchState].
PhoneSearchState mapPhoneSearchState({
  required String query,
  required String activeQuery,
  required String resultQuery,
  required bool composing,
  required SearchLanding? landing,
  required SearchResults? results,
  required List<PersonCredit> people,
  required bool loadingLanding,
  required bool searching,
  required bool loadingMore,
  required String? landingError,
  required String? searchError,
  required String? playingCardId,
  required String? playError,
  bool resultIsPreview = false,
  int downloadBadge = 0,
  double devicePixelRatio = 2.0,
}) {
  final trimmed = query.trim();
  final hasQuery = trimmed.isNotEmpty;
  final posterWidth = math.max(96, (64 * devicePixelRatio).round());
  final avatarWidth = math.max(96, (56 * devicePixelRatio).round());
  final thumbWidth = math.max(240, (170 * devicePixelRatio).round());

  if (!hasQuery) {
    final genreTiles = landing?.genres ?? const <SearchGenreTile>[];
    final List<PhoneSearchGenreTile> tiles;
    final String tilesTitle;
    if (genreTiles.isNotEmpty) {
      tilesTitle = '类型';
      tiles = [
        for (final g in genreTiles)
          PhoneSearchGenreTile(
            id: g.query.genreId ?? g.name,
            name: g.name,
            thumb: g.art?.imageForWidth(thumbWidth),
            more: g.query,
          ),
      ];
    } else {
      tilesTitle = '片库';
      tiles = [
        for (final shelf in landing?.shelves ?? const <HomeShelf>[])
          if (shelf.items.isNotEmpty)
            PhoneSearchGenreTile(
              id: shelf.id,
              name: shelf.title,
              thumb: resolveArtworkImage(
                    shelf.items.first.art.landscape,
                    physicalWidth: thumbWidth,
                  ) ??
                  shelf.items.first.art.backdrops.firstOrNull?.imageForWidth(
                    thumbWidth,
                  ) ??
                  resolveArtworkImage(
                    shelf.items.first.art.poster,
                    physicalWidth: thumbWidth,
                  ),
              more: shelf.more,
            ),
      ];
    }
    return PhoneSearchState(
      query: query,
      loading: false,
      searched: false,
      errorTitle: (landing == null && landingError != null) ? '推荐内容没加载出来' : null,
      errorDetails: (landing == null && landingError != null) ? landingError : null,
      recentQueries: landing?.recentTerms ?? const [],
      genresTitle: tilesTitle,
      genres: tiles,
      downloadBadge: downloadBadge,
    );
  }

  if (searching) {
    return PhoneSearchState(
      query: query,
      loading: true,
      searched: false,
      downloadBadge: downloadBadge,
    );
  }

  if (searchError != null && (results == null || resultQuery != activeQuery)) {
    return PhoneSearchState(
      query: query,
      loading: false,
      searched: false,
      errorTitle: '搜索没加载出来',
      errorDetails: searchError,
      downloadBadge: downloadBadge,
    );
  }

  // 组字期间只显示与输入框当前文字一致、且有结果的临时预览；
  // 没有结果时不显示「没有结果」，也不显示旧结果。
  final previewHits = results != null &&
      resultQuery == trimmed &&
      (results.bestMatch != null ||
          results.groups.any((g) => g.items.isNotEmpty));
  // 预览来的结果，输入框文字一变（例如选字上屏）立刻不可见、不可点，
  // 不等新查询发出；非预览的旧结果行为不变。
  final stalePreview = !composing && resultIsPreview && resultQuery != trimmed;
  final hasCommittedResults = results != null &&
      resultQuery.isNotEmpty &&
      !stalePreview &&
      (!composing || previewHits);

  final bestCard = hasCommittedResults ? results.bestMatch : null;
  final bestMatch = bestCard == null
      ? null
      : PhoneSearchBestMatch(
          card: bestCard,
          zoneIcon: _zoneIconForCard(bestCard),
          metaLine: _mediaMetaLine(bestCard),
          posterImage: resolveArtworkImage(
            bestCard.art.poster,
            physicalWidth: posterWidth,
          ),
          preparingPlay: playingCardId == bestCard.id,
          playError: playError,
        );

  final mappedPeople = <PhoneSearchPersonResult>[
    if (hasCommittedResults)
      for (final p in people)
        PhoneSearchPersonResult(
          id: p.id,
          name: p.name,
          subtitle: p.role.isNotEmpty ? evLocalizePersonRole(p.role) : (p.character ?? ''),
          portrait: p.avatar?.imageForWidth(avatarWidth),
        ),
  ];

  final mappedMedia = <PhoneSearchMediaResult>[];
  final seenIds = <String>{};
  var mediaTotal = 0;
  var hasMore = false;

  if (hasCommittedResults) {
    if (results.nextOffset != null) {
      hasMore = true;
    }
    for (final group in results.groups) {
      if (_isPeopleGroup(group)) continue;
      mediaTotal += group.total;
      if (group.nextOffset != null) {
        hasMore = true;
      }
      for (final card in group.items) {
        if (seenIds.add(card.id)) {
          mappedMedia.add(
            PhoneSearchMediaResult(
              card: card,
              zoneIcon: _zoneIconForCard(card),
              metaLine: _mediaMetaLine(card),
              posterImage: resolveArtworkImage(
                card.art.poster,
                physicalWidth: posterWidth,
              ),
            ),
          );
        }
      }
    }
    if (mediaTotal == 0) {
      mediaTotal = mappedMedia.length;
    }
  }

  // 组字期间的预览不能翻页（loadMore 在组字期间不可用），不显示「加载更多」。
  if (composing) hasMore = false;

  return PhoneSearchState(
    query: query,
    loading: false,
    searched: hasCommittedResults,
    recentQueries: landing?.recentTerms ?? const [],
    bestMatch: bestMatch,
    people: mappedPeople,
    mediaTotalCount: mediaTotal,
    mediaResults: mappedMedia,
    hasMore: hasMore,
    loadingMore: loadingMore,
    downloadBadge: downloadBadge,
  );
}
