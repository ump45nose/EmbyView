import '../../contracts/common.dart';
import '../../contracts/media.dart';
import 'wall_query.dart';

const _unchanged = Object();

final class WallState {
  WallState({
    required this.query,
    this.info,
    this.facets = const WallFacets(),
    this.facetsLoading = false,
    this.facetsError,
    Map<int, List<MediaCard>> pages = const {},
    Map<int, EmbyViewFailure> pageErrors = const {},
    this.loading = true,
    this.error,
    this.people = const [],
    this.peopleLoading = false,
    this.peopleError,
  }) : pages = Map.unmodifiable(pages),
       pageErrors = Map.unmodifiable(pageErrors);

  final WallQuery query;
  final WallInfo? info;
  final WallFacets facets;
  final bool facetsLoading;
  final EmbyViewFailure? facetsError;
  final Map<int, List<MediaCard>> pages;
  final Map<int, EmbyViewFailure> pageErrors;
  final bool loading;
  final EmbyViewFailure? error;

  /// Favorite actors and directors, read only for the favorites wall.
  final List<PersonCredit> people;

  /// True only until the first answer; later refreshes keep the shown row.
  final bool peopleLoading;
  final EmbyViewFailure? peopleError;

  /// The row steps aside while filters narrow the titles below it.
  bool get showsPeople =>
      query.scope is FavoritesWallScope &&
      !hasActiveWallFilters(query) &&
      error == null &&
      (people.isNotEmpty || peopleLoading);

  /// The favorites wall as a whole; having no titles here means nothing was
  /// saved yet, as opposed to filters matching nothing.
  bool get isUnfilteredFavorites =>
      query.scope is FavoritesWallScope && !hasActiveWallFilters(query);

  WallState copyWith({
    WallQuery? query,
    Object? info = _unchanged,
    WallFacets? facets,
    bool? facetsLoading,
    Object? facetsError = _unchanged,
    Map<int, List<MediaCard>>? pages,
    Map<int, EmbyViewFailure>? pageErrors,
    bool? loading,
    Object? error = _unchanged,
    List<PersonCredit>? people,
    bool? peopleLoading,
    Object? peopleError = _unchanged,
  }) => WallState(
    query: query ?? this.query,
    info: identical(info, _unchanged) ? this.info : info as WallInfo?,
    facets: facets ?? this.facets,
    facetsLoading: facetsLoading ?? this.facetsLoading,
    facetsError: identical(facetsError, _unchanged)
        ? this.facetsError
        : facetsError as EmbyViewFailure?,
    pages: pages ?? this.pages,
    pageErrors: pageErrors ?? this.pageErrors,
    loading: loading ?? this.loading,
    error: identical(error, _unchanged)
        ? this.error
        : error as EmbyViewFailure?,
    people: people ?? this.people,
    peopleLoading: peopleLoading ?? this.peopleLoading,
    peopleError: identical(peopleError, _unchanged)
        ? this.peopleError
        : peopleError as EmbyViewFailure?,
  );
}
