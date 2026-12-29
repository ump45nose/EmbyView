import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/services.dart';
import 'wall_query.dart';
import 'wall_state.dart';

export 'wall_query.dart';
export 'wall_state.dart';

final class WallLogic extends ChangeNotifier {
  WallLogic({
    required EmbyViewServices services,
    required WallQuery initialQuery,
    this.pageSize = 60,
  }) : assert(pageSize > 0),
       _data = services.data,
       _state = WallState(query: initialQuery);

  WallLogic._sharing(WallLogic other)
    : pageSize = other.pageSize,
      _data = other._data,
      _state = other.state,
      _listing = other._listing {
    _recent.addAll(state.pages.keys);
  }

  /// A second reader of the same listing with its own page cache, so a list
  /// beside the wall can scroll elsewhere without evicting the wall's pages.
  /// The order is identical, random walls included.
  WallLogic share() => WallLogic._sharing(this);

  static const maxConcurrentPages = 3;
  static const maxCachedPages = 16;

  /// Accounts whose last answer was "nobody", so the next visit does not flash
  /// a placeholder row that then disappears.
  static final Expando<bool> _knownWithoutPeople = Expando();
  final int pageSize;
  final EmbyViewData? _data;
  WallState _state;
  WallState get state => _state;
  WallListing? _listing;
  int _generation = 0, _facetsGeneration = 0;
  int _quietTurn = 0, _peopleGeneration = 0;
  bool _disposed = false, _hasFacets = false, _hasPeople = false;
  final _queued = <int, Completer<void>>{};
  // Per-query deduplication is independent of physical request slots:
  // obsolete requests still consume capacity until their futures settle.
  final _inFlight = <int, Completer<void>>{};
  int _activePageRequests = 0;
  final _discard = <int>{};
  final _recent = <int>{};
  int? _focusPage;

  void _emit(WallState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  bool _current(int gen) => !_disposed && gen == _generation;

  Future<void> applyQuery(WallQuery next) async {
    if (_disposed || sameWallQuery(state.query, next)) return;
    final previous = state.query;
    final reuse =
        (_hasFacets || state.facetsLoading) &&
        state.facetsError == null &&
        sameWallQuery(previous, (
          scope: next.scope,
          sort: previous.sort,
          sortOrder: previous.sortOrder,
          watched: next.watched,
          genreId: next.genreId,
          years: next.years,
          technology: next.technology,
        ));
    await _reload(next, reuseFacets: reuse);
  }

  Future<void> reload({bool reuseFacets = false}) =>
      _reload(state.query, reuseFacets: reuseFacets, reloadPeople: true);

  /// Re-reads the current listing and the cached pages near the viewport while
  /// the old ones stay on screen, then swaps them in one step. Used when a kept
  /// wall is shown again; a failure leaves the shown content untouched. A
  /// random wall is left alone, since re-reading would reshuffle it.
  Future<void> refreshQuietly() async {
    final data = _data;
    if (_disposed || data == null || state.loading) return;
    if (_listing == null) return reload();
    unawaited(refreshPeople());
    final query = state.query;
    if (query.sort == WallSort.random) return;
    final gen = _generation;
    final turn = ++_quietTurn;
    bool current() => _current(gen) && turn == _quietTurn;
    try {
      final listing = await data.openWall(query);
      if (!current()) return;
      final total = listing.info.total;
      Iterable<int> shownPages() {
        final focus = _focusPage ?? 0;
        return state.pages.keys.where(
          (p) => (p - focus).abs() <= 1 && p * pageSize < total,
        );
      }

      final wanted = shownPages().toList();
      final fresh = Map<int, List<MediaCard>>.fromEntries(
        await Future.wait([
          for (final p in wanted)
            listing
                .page(
                  offset: p * pageSize,
                  limit: math.min(pageSize, total - p * pageSize),
                )
                .then(
                  (page) =>
                      MapEntry(p, List<MediaCard>.unmodifiable(page.items)),
                ),
        ]),
      );
      if (!current()) return;
      // Scrolled on meanwhile: pages that arrived since then are just as new.
      final pages = {
        for (final p in shownPages()) p: state.pages[p]!,
        ...fresh,
      };
      final focus = _focusPage;
      final pending = {..._queued.keys, ..._inFlight.keys};
      ++_generation;
      _clearRequests();
      _focusPage = focus;
      _recent.addAll(pages.keys);
      _listing = listing;
      _emit(
        state.copyWith(
          info: WallInfo(
            total: total,
            letterOffsets: Map.unmodifiable(listing.info.letterOffsets),
          ),
          pages: pages,
          pageErrors: const {},
          error: null,
        ),
      );
      if (pages.isEmpty) requestPage(0);
      pending.forEach(requestPage);
    } catch (_) {
      // The shown wall is still valid; the next visit tries again.
    }
  }

  /// Re-reads the favorite people while the shown row stays on screen, e.g.
  /// after returning from a person page. A failure leaves the row untouched.
  Future<void> refreshPeople() async {
    final data = _data;
    if (_disposed ||
        data == null ||
        state.query.scope is! FavoritesWallScope ||
        state.peopleLoading ||
        !_hasPeople) {
      return;
    }
    await _loadPeople(data, quiet: true);
  }

  Future<void> retryPeople() async {
    final data = _data;
    if (_disposed || data == null || state.peopleLoading) return;
    _emit(state.copyWith(peopleLoading: true, peopleError: null));
    await _loadPeople(data);
  }

  Future<void> _loadPeople(EmbyViewData data, {bool quiet = false}) async {
    final gen = ++_peopleGeneration;
    try {
      final people = await data.favoritePeople();
      if (_disposed || gen != _peopleGeneration) return;
      _hasPeople = true;
      _knownWithoutPeople[data] = people.isEmpty;
      _emit(
        state.copyWith(
          people: List.unmodifiable(people),
          peopleLoading: false,
          peopleError: null,
        ),
      );
    } catch (e) {
      if (_disposed || gen != _peopleGeneration || quiet) return;
      _emit(
        state.copyWith(
          peopleLoading: false,
          peopleError: _failure(e, '收藏的人物加载失败，请重试'),
        ),
      );
    }
  }

  Future<void> _reload(
    WallQuery query, {
    required bool reuseFacets,
    bool reloadPeople = false,
  }) async {
    if (_disposed) return;
    final gen = ++_generation;
    _listing = null;
    _clearRequests();
    if (!reuseFacets) {
      ++_facetsGeneration;
      _hasFacets = false;
    }
    final facetGen = _facetsGeneration;
    final data = _data;
    // Sorting and filtering change the titles only, so the people stay.
    final samePeople =
        query.scope is FavoritesWallScope &&
        state.query.scope is FavoritesWallScope;
    final loadPeople =
        query.scope is FavoritesWallScope &&
        (data?.supportsFavoritePeople ?? false) &&
        (reloadPeople || !samePeople);
    if (!samePeople) {
      ++_peopleGeneration;
      _hasPeople = false;
    }
    _emit(
      WallState(
        query: query,
        loading: data != null,
        facets: reuseFacets ? state.facets : const WallFacets(),
        facetsLoading: reuseFacets ? state.facetsLoading : data != null,
        facetsError: reuseFacets ? state.facetsError : null,
        people: samePeople ? state.people : const [],
        peopleLoading: loadPeople
            ? _knownWithoutPeople[data!] != true
            : samePeople && state.peopleLoading,
        peopleError: samePeople && !loadPeople ? state.peopleError : null,
      ),
    );
    if (data == null || _disposed) return;
    await Future.wait([
      if (_current(gen)) _loadListing(data, query, gen),
      if (!reuseFacets && facetGen == _facetsGeneration)
        _loadFacets(data, query, facetGen),
      if (loadPeople && !_disposed) _loadPeople(data),
    ]);
  }

  Future<void> _loadListing(EmbyViewData data, WallQuery query, int gen) async {
    try {
      final listing = await data.openWall(query);
      if (!_current(gen)) return;
      final info = WallInfo(
        total: listing.info.total,
        letterOffsets: Map.unmodifiable(listing.info.letterOffsets),
      );
      _listing = listing;
      _emit(state.copyWith(info: info, loading: false, error: null));
      // The first page is the initial viewport; subsequent prefetch is UI-owned.
      if (_current(gen)) requestPage(0);
    } catch (e) {
      if (_current(gen)) {
        _emit(
          state.copyWith(loading: false, error: _failure(e, '加载海报墙失败，请重试')),
        );
      }
    }
  }

  Future<void> _loadFacets(EmbyViewData data, WallQuery query, int gen) async {
    try {
      final f = await data.wallFacets(query);
      if (_disposed || gen != _facetsGeneration) return;
      _hasFacets = true;
      _emit(
        state.copyWith(
          facetsLoading: false,
          facetsError: null,
          facets: WallFacets(
            sorts: List.unmodifiable(f.sorts),
            watched: List.unmodifiable(f.watched),
            genres: List.unmodifiable(f.genres),
            years: List.unmodifiable(f.years),
            technologies: List.unmodifiable(f.technologies),
          ),
        ),
      );
    } catch (e) {
      if (_disposed || gen != _facetsGeneration) return;
      _hasFacets = false;
      _emit(
        state.copyWith(
          facetsLoading: false,
          facetsError: _failure(e, '筛选项加载失败，请重试'),
        ),
      );
    }
  }

  Future<void> retryFacets() async {
    final data = _data;
    if (_disposed || data == null || state.facetsLoading) return;
    final gen = ++_facetsGeneration;
    _emit(state.copyWith(facetsLoading: true, facetsError: null));
    if (!_disposed && gen == _facetsGeneration) {
      await _loadFacets(data, state.query, gen);
    }
  }

  void requestPage(int pageIndex) => unawaited(_request(pageIndex));

  Future<void> retryPage(int pageIndex) async {
    if (_disposed) return;
    if (state.pageErrors[pageIndex]?.code == 'wall_changed') {
      // The server-side listing is no longer valid; reopen as Mac does.
      await reload();
      return;
    }
    await _request(pageIndex, retry: true);
  }

  Future<void> _request(int index, {bool retry = false}) {
    if (_disposed ||
        _listing == null ||
        index < 0 ||
        index * pageSize >= state.info!.total) {
      return Future.value();
    }
    if (state.pages.containsKey(index)) {
      _recent
        ..remove(index)
        ..add(index);
      return Future.value();
    }
    if (_inFlight.containsKey(index)) {
      _discard.remove(index);
      return _inFlight[index]!.future;
    }
    if (_queued.containsKey(index)) return _queued[index]!.future;
    if (!retry && state.pageErrors.containsKey(index)) return Future.value();
    final done = Completer<void>();
    _queued[index] = done;
    // Visible cards may request pages during build; defer network work.
    scheduleMicrotask(_drain);
    return done.future;
  }

  int _nextQueuedPage() {
    final focus = _focusPage;
    if (focus == null || _queued.length <= 1) return _queued.keys.first;
    var best = _queued.keys.first;
    var bestDist = (best - focus).abs();
    for (final p in _queued.keys) {
      final dist = (p - focus).abs();
      if (dist < bestDist) {
        best = p;
        bestDist = dist;
      }
    }
    return best;
  }

  void _drain() {
    final listing = _listing;
    if (_disposed || listing == null) return;
    final gen = _generation;
    while (_current(gen) &&
        _queued.isNotEmpty &&
        _activePageRequests < maxConcurrentPages) {
      final index = _nextQueuedPage();
      final done = _queued.remove(index)!;
      _inFlight[index] = done;
      ++_activePageRequests;
      unawaited(_fetch(listing, index, gen, done));
    }
  }

  Future<void> _fetch(
    WallListing listing,
    int index,
    int gen,
    Completer<void> done,
  ) async {
    try {
      final offset = index * pageSize;
      final page = await listing.page(
        offset: offset,
        limit: math.min(pageSize, listing.info.total - offset),
      );
      if (!_current(gen) || _discard.contains(index)) return;
      final pages = {
        ...state.pages,
        index: List<MediaCard>.unmodifiable(page.items),
      };
      _recent
        ..remove(index)
        ..add(index);
      while (pages.length > maxCachedPages) {
        final victim = _recent.first;
        _recent.remove(victim);
        pages.remove(victim);
      }
      final errors = {...state.pageErrors}..remove(index);
      _inFlight.remove(index);
      _emit(state.copyWith(pages: pages, pageErrors: errors));
    } catch (e) {
      if (_current(gen) && !_discard.contains(index)) {
        _inFlight.remove(index);
        _emit(
          state.copyWith(
            pageErrors: {
              ...state.pageErrors,
              index: _failure(e, '部分内容加载失败，请重试'),
            },
          ),
        );
      }
    } finally {
      --_activePageRequests;
      if (!done.isCompleted) done.complete();
      if (_current(gen)) {
        if (identical(_inFlight[index], done)) {
          _inFlight.remove(index);
        }
        _discard.remove(index);
      }
      // Completion of an obsolete request can unblock the current query.
      _drain();
    }
  }

  void keepPagesNear(int pageIndex, {int radius = 3}) {
    if (_disposed || pageIndex < 0 || radius < 0) return;
    _focusPage = pageIndex;
    bool far(int p) => (p - pageIndex).abs() > radius;
    for (final p in _queued.keys.where(far).toList()) {
      _queued.remove(p)!.complete();
    }
    _discard.addAll(_inFlight.keys.where(far));
    _recent.removeWhere(far);
    final pages = {...state.pages}..removeWhere((p, _) => far(p));
    final errors = {...state.pageErrors}..removeWhere((p, _) => far(p));
    if (pages.length != state.pages.length ||
        errors.length != state.pageErrors.length) {
      _emit(state.copyWith(pages: pages, pageErrors: errors));
    }
  }

  int? indexForLetter(String letter) => state.info?.letterOffsets[letter];

  String letterForIndex(int index) {
    final offsets = state.info?.letterOffsets;
    if (offsets == null || offsets.isEmpty) return '';
    final sorted = offsets.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return sorted
        .lastWhere((e) => e.value <= index, orElse: () => sorted.first)
        .key;
  }

  MediaCard? cardAt(int index) {
    if (index < 0) return null;
    final items = state.pages[index ~/ pageSize];
    final local = index % pageSize;
    return items != null && local < items.length ? items[local] : null;
  }

  /// Where a title sits, when its page is loaded or the order is fixed.
  int? indexOf(String itemId) {
    for (final MapEntry(key: page, value: cards) in state.pages.entries) {
      final local = cards.indexWhere((card) => card.id == itemId);
      if (local >= 0) return page * pageSize + local;
    }
    final listing = _listing;
    return listing is OrderedWallListing ? listing.indexOf(itemId) : null;
  }

  static const maxQueuedTitles = 20;

  /// What playing the title at [index] from the pick list opens: a film goes
  /// on to the films listed after it, as far as they are loaded. [skip] leaves
  /// out titles already marked for deletion.
  PlayTarget? playTargetAt(int index, {bool Function(MediaCard card)? skip}) {
    final first = cardAt(index);
    if (first == null || first.kind == MediaKind.collection) return null;
    if (first.kind != MediaKind.movie) return PlayTarget(itemId: first.id);
    final queue = [first.id];
    for (var i = index + 1; queue.length < maxQueuedTitles; i++) {
      final card = cardAt(i);
      if (card == null) break;
      if (card.kind == MediaKind.movie && !(skip?.call(card) ?? false)) queue.add(card.id);
    }
    return PlayTarget(itemId: first.id, queueItemIds: queue);
  }

  Future<void> selectSort(WallSort sort) {
    final q = state.query;
    if (sort == q.sort && !sort.supportsOrder) return Future.value();
    final order = sort != q.sort
        ? sort.defaultOrder
        : q.effectiveSortOrder == WallSortOrder.ascending
        ? WallSortOrder.descending
        : WallSortOrder.ascending;
    return applyQuery((
      scope: q.scope,
      sort: sort,
      sortOrder: order,
      watched: q.watched,
      genreId: q.genreId,
      years: q.years,
      technology: q.technology,
    ));
  }

  Future<void> resetFilters() {
    final q = state.query;
    return applyQuery((
      scope: q.scope,
      sort: q.sort,
      sortOrder: q.sortOrder,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    ));
  }

  /// Fetches the zone catalog on demand (e.g. TV QA preset zone resolution).
  Future<List<ZoneTile>> loadZones() async {
    final data = _data;
    if (_disposed || data == null) return const [];
    try {
      return await data.zones();
    } catch (_) {
      return const [];
    }
  }

  void _clearRequests() {
    for (final done in [..._queued.values, ..._inFlight.values]) {
      if (!done.isCompleted) done.complete();
    }
    _queued.clear();
    _inFlight.clear();
    _discard.clear();
    _recent.clear();
    _focusPage = null;
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    ++_facetsGeneration;
    ++_peopleGeneration;
    _clearRequests();
    super.dispose();
  }
}

EmbyViewFailure _failure(Object e, String fallback) =>
    e is EmbyViewFailure ? e : EmbyViewFailure(fallback, retryable: true);
