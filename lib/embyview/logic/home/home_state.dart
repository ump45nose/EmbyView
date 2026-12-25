import '../../contracts/accounts.dart';
import '../../contracts/common.dart';
import '../../contracts/media.dart';

/// 按分区首次出现的顺序展示。旧数据中没有对应分区的货架按下表顺序补在末尾。
List<({ZoneKind kind, HomeShelf shelf})> orderedHomeShelves(HomeData? home) {
  if (home == null) return const [];
  final byKind = {
    ZoneKind.movies: home.recentMovies,
    ZoneKind.series: home.series,
    ZoneKind.anime: home.anime,
    ZoneKind.documentaries: home.documentaries,
    ZoneKind.collections: home.collections,
  };
  final kinds = {for (final zone in home.zones) zone.kind, ...byKind.keys};
  return [
    for (final kind in kinds)
      if (byKind[kind] case final shelf? when shelf.items.isNotEmpty)
        (kind: kind, shelf: shelf),
  ];
}

/// 大图优先续看，其次推荐，最后取首排。推荐本身不占一排。
List<HomeRecommendation> homeHeroItems({
  required List<ResumeCard> continueWatching,
  required List<HomeRecommendation> recommendations,
  required Iterable<MediaCard> fallback,
}) {
  if (continueWatching.isNotEmpty) {
    return [
      for (final resume in continueWatching)
        HomeRecommendation(
          card: resume.card,
          reason: RecommendationReason.continueWatching,
          resume: resume,
        ),
    ];
  }
  if (recommendations.isNotEmpty) return recommendations;
  return [
    for (final card in fallback)
      HomeRecommendation(card: card, reason: RecommendationReason.daily),
  ];
}

const _keep = Object();

final class HomeState {
  HomeState({
    this.home,
    this.loading = true,
    this.error,
    this.emptyLibraries = false,
    this.stale = false,
    this.seriesSort = ShelfSort.added,
    required this.account,
    List<ZoneTile> zones = const [],
  }) : zones = List.unmodifiable(zones);

  final HomeData? home;
  final bool loading, emptyLibraries, stale;
  final Object? error;
  final ShelfSort seriesSort;
  final AccountSnapshot account;
  final List<ZoneTile> zones;

  late final shelves = orderedHomeShelves(home);
  late final heroItems = homeHeroItems(
    continueWatching: home?.continueWatching ?? const [],
    recommendations: home?.recommendations ?? const [],
    fallback: shelves.firstOrNull?.shelf.items ?? const [],
  );

  // 大图可来自推荐，但焦点只落在实际显示的续看或第一排货架。
  int get leadCount {
    final resumes = home?.continueWatching.length ?? 0;
    return resumes > 0 ? resumes : shelves.firstOrNull?.shelf.items.length ?? 0;
  }

  bool get isConnectionFailure => error != null && connectionFailure(error!);
  bool get showingError => error != null && (home == null || emptyLibraries);
  int get triedAddressCount => account.triedAddressCount > 0
      ? account.triedAddressCount
      : (account.addresses.isEmpty ? 1 : account.addresses.length);

  static bool connectionFailure(Object error) {
    if (error is! EmbyViewFailure) return true;
    if (error.code == 'network') return true;
    const nonConnectionCodes = {
      'unauthorized',
      'forbidden',
      'session_changed',
      'wall_changed',
      'zone_missing',
      'season_missing',
      'invalid_page',
      'unsupported_filter',
    };
    return !nonConnectionCodes.contains(error.code) && error.retryable;
  }

  HomeState copyWith({
    Object? home = _keep,
    bool? loading,
    Object? error = _keep,
    bool? emptyLibraries,
    bool? stale,
    ShelfSort? seriesSort,
    AccountSnapshot? account,
    List<ZoneTile>? zones,
  }) => HomeState(
    home: identical(home, _keep) ? this.home : home as HomeData?,
    loading: loading ?? this.loading,
    error: identical(error, _keep) ? this.error : error,
    emptyLibraries: emptyLibraries ?? this.emptyLibraries,
    stale: stale ?? this.stale,
    seriesSort: seriesSort ?? this.seriesSort,
    account: account ?? this.account,
    zones: zones ?? this.zones,
  );
}
