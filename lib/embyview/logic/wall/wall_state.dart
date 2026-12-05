import '../../contracts/common.dart';
import '../../contracts/media.dart';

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
  );
}
