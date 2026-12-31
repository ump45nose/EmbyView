import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/services.dart';

const _unset = Object();

final class SearchState {
  const SearchState({
    this.query = '',
    this.initials = '',
    this.activeQuery = '',
    this.resultQuery = '',
    this.composing = false,
    this.resultIsPreview = false,
    this.landing,
    this.results,
    this.people = const [],
    this.loadingLanding = false,
    this.searching = false,
    this.loadingMore = false,
    this.landingError,
    this.searchError,
    this.playingCardId,
    this.playError,
    this.playTarget,
    this.scrollOffset = 0.0,
    this.focusedItemKey,
  });
  final String query, initials, activeQuery, resultQuery;
  final bool composing, loadingLanding, searching, loadingMore;

  /// The current [results] came from a temporary query run while the input
  /// method still held an unfinished word.
  final bool resultIsPreview;
  final SearchLanding? landing;
  final SearchResults? results;
  final List<PersonCredit> people;
  final String? landingError, searchError, playingCardId, playError, focusedItemKey;
  final PlayTarget? playTarget;
  final double scrollOffset;

  bool get hasPreservedSession =>
      query.isNotEmpty ||
      initials.isNotEmpty ||
      activeQuery.isNotEmpty ||
      results != null ||
      landing != null;

  SearchState copyWith({
    String? query,
    String? initials,
    String? activeQuery,
    String? resultQuery,
    bool? composing,
    bool? resultIsPreview,
    Object? landing = _unset,
    Object? results = _unset,
    List<PersonCredit>? people,
    bool? loadingLanding,
    bool? searching,
    bool? loadingMore,
    Object? landingError = _unset,
    Object? searchError = _unset,
    Object? playingCardId = _unset,
    Object? playError = _unset,
    Object? playTarget = _unset,
    double? scrollOffset,
    Object? focusedItemKey = _unset,
  }) => SearchState(
    query: query ?? this.query,
    initials: initials ?? this.initials,
    activeQuery: activeQuery ?? this.activeQuery,
    resultQuery: resultQuery ?? this.resultQuery,
    composing: composing ?? this.composing,
    resultIsPreview: resultIsPreview ?? this.resultIsPreview,
    landing: identical(landing, _unset)
        ? this.landing
        : landing as SearchLanding?,
    results: identical(results, _unset)
        ? this.results
        : results as SearchResults?,
    people: people ?? this.people,
    loadingLanding: loadingLanding ?? this.loadingLanding,
    searching: searching ?? this.searching,
    loadingMore: loadingMore ?? this.loadingMore,
    landingError: identical(landingError, _unset)
        ? this.landingError
        : landingError as String?,
    searchError: identical(searchError, _unset)
        ? this.searchError
        : searchError as String?,
    playingCardId: identical(playingCardId, _unset)
        ? this.playingCardId
        : playingCardId as String?,
    playError: identical(playError, _unset)
        ? this.playError
        : playError as String?,
    playTarget: identical(playTarget, _unset)
        ? this.playTarget
        : playTarget as PlayTarget?,
    scrollOffset: scrollOffset ?? this.scrollOffset,
    focusedItemKey: identical(focusedItemKey, _unset)
        ? this.focusedItemKey
        : focusedItemKey as String?,
  );
}

/// Search state and actions for one account and optional zone.
/// State: query, activeQuery, resultQuery, composing, landing, results, people,
/// loadingLanding, searching, loadingMore, landingError, searchError,
/// playingCardId, playError and playTarget. Lists exposed here are snapshots.
/// Call loadLanding, updateInput (including composition-only changes), submit,
/// selectResult, loadMore and prepareBestMatch; observe state for outcomes.
/// searchNow performs an immediate search without history by default (retry);
/// pass recordHistory: true for initial query or a newly selected zone, to
/// record the unchanged committed query after 1.5 seconds. Create a new logic
/// for a different zone. takePlayTarget consumes a prepared target exactly once;
/// the caller opens it with the matching card artwork.
/// includeGenres opts in to a separate, best-effort update of landing.genres
/// after loadLanding has published the original recommendations and history.
final class SearchLogic extends ChangeNotifier {
  SearchLogic({
    required EmbyViewServices services,
    this.zoneId,
    this.supplementPeople = true,
    this.recordOnPause = true,
    this.includeGenres = false,
  }) : _data = services.data;
  final EmbyViewData? _data;
  final String? zoneId;
  final bool supplementPeople;
  final bool recordOnPause;
  final bool includeGenres;
  SearchState _state = const SearchState();
  SearchState get state => _state;
  Timer? _debounce, _history;
  int _searchGen = 0, _landingGen = 0, _playGen = 0;
  bool _disposed = false, _searched = false;
  String? _previewNavTerm;
  void _emit(SearchState s) {
    if (!_disposed) {
      _state = s;
      notifyListeners();
    }
  }

  bool _current(int token) => !_disposed && token == _searchGen;
  String _error(Object e, String fallback) =>
      e is EmbyViewFailure ? e.reason : fallback;
  void _cancelTimers() {
    _debounce?.cancel();
    _history?.cancel();
  }

  Future<void> loadLanding({bool silent = false}) async {
    if (_disposed || _data == null) return;
    final token = ++_landingGen;
    if (!silent) {
      _emit(state.copyWith(loadingLanding: true, landingError: null));
    }
    try {
      final l = await _data.searchLanding(zoneId: zoneId);
      if (_disposed || token != _landingGen) return;
      _emit(
        state.copyWith(
          landing: SearchLanding(
            recentTerms: List.unmodifiable(l.recentTerms),
            shelves: List.unmodifiable(
              l.shelves.map(
                (s) => HomeShelf(
                  id: s.id,
                  title: s.title,
                  items: List.unmodifiable(s.items),
                  more: s.more,
                  total: s.total,
                ),
              ),
            ),
          ),
          loadingLanding: false,
          landingError: null,
        ),
      );
      _searched = false;
      if (includeGenres) unawaited(_loadGenres(token));
    } catch (e) {
      if (!_disposed && token == _landingGen) {
        _emit(
          state.copyWith(
            loadingLanding: false,
            landingError: silent
                ? state.landingError
                : _error(e, '无法加载推荐内容，请重试。'),
          ),
        );
      }
    }
  }

  Future<void> _loadGenres(int token) async {
    if (_disposed || token != _landingGen) return;
    try {
      final genres = await _data!.searchGenres(zoneId: zoneId);
      if (_disposed || token != _landingGen) return;
      final landing = state.landing;
      if (landing == null || genres.isEmpty) return;
      _emit(
        state.copyWith(
          landing: SearchLanding(
            recentTerms: landing.recentTerms,
            shelves: landing.shelves,
            genres: List.unmodifiable(genres),
          ),
        ),
      );
    } catch (_) {
      // A slow or failed optional section must not affect the landing.
    }
  }

  Future<void> _record(String term) async {
    if (_disposed || state.composing || term.isEmpty || _data == null) return;
    try {
      await _data.recordSearchTerm(term);
    } catch (_) {
      /* Best effort. */
    }
  }

  void _scheduleHistory(String term) {
    _history?.cancel();
    _history = Timer(const Duration(milliseconds: 1500), () {
      if (!_disposed && !state.composing && state.query.trim() == term) {
        unawaited(_record(term));
      }
    });
  }

  /// [previewWhileComposing]: while the input method still holds an unfinished
  /// word (`composing`), run a debounced temporary query so the results can be
  /// previewed. It never commits: the query is not recorded in history, the
  /// input and the composing state are left to the input method, and any later
  /// input drops an older request, so a stale preview cannot replace newer
  /// results. Letters typed with a pinyin keyboard look the same as an English
  /// word, so a pinyin syllable may also trigger one preview query.
  void updateInput(
    String value, {
    bool composing = false,
    bool previewWhileComposing = false,
  }) {
    if (_disposed) return;
    final term = value.trim();
    final navTerm = _previewNavTerm;
    if (navTerm != null) {
      if (!composing && term == navTerm) {
        // Leaving the page from a preview unfocuses the field, and the input
        // method then ends composing with the same text. That is not new
        // input: no query, no history, and it must not cancel the playback or
        // navigation that the tap just started.
        _emit(state.copyWith(query: value, composing: false));
        return;
      }
      _previewNavTerm = null; // any real edit ends the marker
    }
    _cancelTimers();
    ++_searchGen;
    ++_playGen;
    final queryChanged = value != state.query || state.initials.isNotEmpty;
    _emit(
      state.copyWith(
        query: value,
        initials: '',
        composing: composing,
        searching: composing ? false : state.searching,
        loadingMore: false,
        playingCardId: null,
        playError: null,
        playTarget: null,
        scrollOffset: queryChanged ? 0.0 : state.scrollOffset,
        focusedItemKey: queryChanged ? null : state.focusedItemKey,
      ),
    );
    if (composing) {
      if (previewWhileComposing && term.isNotEmpty) {
        _debounce = Timer(
          const Duration(milliseconds: 300),
          () => unawaited(_search(term, allowComposing: true)),
        );
      }
      return;
    }
    if (term.isEmpty) {
      _emit(
        state.copyWith(
          activeQuery: '',
          searching: false,
          resultQuery: '',
          results: null,
          people: const [],
          searchError: null,
        ),
      );
      if (state.landing == null && !state.loadingLanding) {
        unawaited(loadLanding());
      } else if (_searched) {
        unawaited(loadLanding(silent: true));
      }
      return;
    }
    if (recordOnPause) _scheduleHistory(term);
    _debounce = Timer(
      const Duration(milliseconds: 180),
      () => unawaited(_search(term)),
    );
  }

  Future<void> submit([String? value]) async {
    if (_disposed || state.composing) return;
    _cancelTimers();
    final term = (value ?? state.query).trim();
    if (term.isEmpty) {
      updateInput('');
      return;
    }
    final queryChanged = term != state.activeQuery || state.initials.isNotEmpty;
    _emit(
      state.copyWith(
        query: value ?? state.query,
        initials: '',
        scrollOffset: queryChanged ? 0.0 : state.scrollOffset,
        focusedItemKey: queryChanged ? null : state.focusedItemKey,
      ),
    );
    unawaited(_record(term));
    await _search(term);
  }

  /// Updates the TV/big-screen A–Z initials query and resets scroll/focus state.
  void setInitials(String value) {
    if (_disposed) return;
    if (value == state.initials && state.query.isEmpty) return;
    _emit(
      state.copyWith(
        query: '',
        initials: value,
        scrollOffset: 0.0,
        focusedItemKey: null,
      ),
    );
  }

  /// Persists the current scroll offset silently for restoration after returning
  /// from a detail page.
  void saveScrollOffset(double offset) {
    if (_disposed) return;
    _state = _state.copyWith(scrollOffset: offset);
  }

  /// Persists the focused result key silently for restoration after returning
  /// from a detail page.
  void saveFocusedItem(String? itemKey) {
    if (_disposed) return;
    _state = _state.copyWith(focusedItemKey: itemKey);
  }

  /// Search immediately. Use [recordHistory] for an initial committed query;
  /// retries leave it false and preserve any pending history timer. A retry
  /// can search during composition, without recording or changing the input.
  Future<void> searchNow(String value, {bool recordHistory = false}) async {
    if (_disposed || (state.composing && recordHistory)) return;
    _debounce?.cancel();
    final term = value.trim();
    if (term.isEmpty) {
      updateInput('');
      return;
    }
    if (!state.composing) _emit(state.copyWith(query: value));
    if (recordHistory) _scheduleHistory(term);
    await _search(term, allowComposing: !recordHistory);
  }

  /// Call before leaving the page from a result tapped while the input method
  /// still holds an unfinished word (a preview). The word is not committed:
  /// it is not recorded in history and not queried again.
  void beginPreviewNavigation() {
    if (_disposed || !state.composing) return;
    _debounce?.cancel();
    _history?.cancel();
    _previewNavTerm = state.query.trim();
  }

  Future<void> selectResult() async {
    if (_disposed || state.composing || state.resultQuery.isEmpty) return;
    if (_previewNavTerm != null && state.query.trim() == _previewNavTerm) return;
    if (state.query.trim() == state.resultQuery) _history?.cancel();
    await _record(state.resultQuery);
  }

  static bool _peopleGroup(SearchGroup g) {
    final id = g.libraryId.toLowerCase(), name = g.name.toLowerCase();
    return const ['people', 'person', 'actors', 'cast'].contains(id) ||
        name.contains('人物') ||
        name.contains('演员') ||
        name.contains('people') ||
        name.contains('person');
  }

  List<PersonCredit> _directPeople(SearchResults result) {
    final people = <PersonCredit>[], seen = <String>{};
    void add(PersonCredit p) {
      if (seen.add(p.id)) people.add(p);
    }

    for (final group in result.groups.where(_peopleGroup)) {
      for (final c in group.items) {
        add(
          PersonCredit(
            id: c.id,
            name: c.title,
            role: c.rating ?? c.seriesName ?? '',
            character: c.overview,
            avatar:
                c.art.poster.layers.firstOrNull?.source ??
                c.art.landscape.layers.firstOrNull?.source,
          ),
        );
      }
    }
    return List.unmodifiable(people);
  }

  Future<void> _supplementPeople(
    SearchResults result,
    String term,
    int token,
  ) async {
    final people = <PersonCredit>[], seen = <String>{};
    void add(PersonCredit p) {
      if (seen.add(p.id)) people.add(p);
    }

    final media = <MediaCard>[], ids = <String>{};
    if (result.bestMatch case final card?) {
      if (ids.add(card.id)) media.add(card);
    }
    for (final g in result.groups.where((g) => !_peopleGroup(g))) {
      for (final c in g.items) {
        if (ids.add(c.id)) media.add(c);
      }
    }
    final matched = <PersonCredit>[], fallback = <PersonCredit>[];
    for (final card in media.take(3)) {
      if (!_current(token)) return;
      try {
        final credits = await _data!.people(card.id);
        if (!_current(token)) return;
        for (final p in credits) {
          if (p.name.toLowerCase().contains(term.toLowerCase())) {
            matched.add(p);
          } else if (fallback.length < 10) {
            fallback.add(p);
          }
        }
      } catch (_) {
        /* Credits are optional. */
      }
    }
    for (final p in [...matched, ...fallback]) {
      add(p);
      if (people.length >= 12) break;
    }
    if (_current(token) && people.isNotEmpty) {
      _emit(state.copyWith(people: List.unmodifiable(people)));
    }
  }

  SearchResults _snapshot(SearchResults r) => SearchResults(
    bestMatch: r.bestMatch,
    groups: List.unmodifiable(
      r.groups.map(
        (g) => SearchGroup(
          libraryId: g.libraryId,
          name: g.name,
          items: List.unmodifiable(g.items),
          total: g.total,
          nextOffset: g.nextOffset,
        ),
      ),
    ),
    total: r.total,
    nextOffset: r.nextOffset,
  );
  Future<void> _search(String term, {bool allowComposing = false}) async {
    if (_disposed || _data == null || (state.composing && !allowComposing)) {
      return;
    }
    final token = ++_searchGen;
    ++_playGen;
    _emit(
      state.copyWith(
        activeQuery: term,
        searching: true,
        loadingMore: false,
        searchError: null,
        playingCardId: null,
        playError: null,
        playTarget: null,
      ),
    );
    try {
      final result = _snapshot(
        await _data.search(term, zoneId: zoneId, offset: 0, limit: 20),
      );
      if (!_current(token)) return;
      final people = _directPeople(result);
      _searched = true;
      _emit(
        state.copyWith(
          resultQuery: term,
          resultIsPreview: state.composing,
          results: result,
          people: people,
          searching: false,
        ),
      );
      if (supplementPeople && people.isEmpty) {
        unawaited(_supplementPeople(result, term, token));
      }
    } catch (e) {
      if (_current(token)) {
        _emit(
          state.copyWith(searching: false, searchError: _error(e, '搜索失败，请重试。')),
        );
      }
    }
  }

  Future<void> loadMore(int offset) async {
    final cur = state.results, data = _data;
    if (_disposed ||
        data == null ||
        cur == null ||
        state.loadingMore ||
        state.searching ||
        state.composing ||
        state.activeQuery.isEmpty ||
        state.query.trim() != state.activeQuery ||
        state.resultQuery != state.activeQuery) {
      return;
    }
    final token = _searchGen;
    _emit(state.copyWith(loadingMore: true));
    try {
      final more = await data.search(
        state.activeQuery,
        zoneId: zoneId,
        offset: offset,
        limit: 20,
      );
      if (!_current(token)) return;
      SearchGroup group(
        String id,
        String name,
        List<MediaCard> items,
        int total,
        int? next,
      ) => SearchGroup(
        libraryId: id,
        name: name,
        items: items,
        total: total,
        nextOffset: items.length < total ? next : null,
      );
      final byId = <String, SearchGroup>{
        for (final g in cur.groups)
          g.libraryId: group(
            g.libraryId,
            g.name,
            g.items,
            g.total,
            more.nextOffset,
          ),
      };
      final order = [for (final g in cur.groups) g.libraryId];
      for (final incoming in more.groups) {
        final existing = byId[incoming.libraryId],
            next = incoming.nextOffset ?? more.nextOffset;
        if (existing == null) {
          byId[incoming.libraryId] = group(
            incoming.libraryId,
            incoming.name,
            incoming.items,
            incoming.total,
            next,
          );
          order.add(incoming.libraryId);
          continue;
        }
        final seen = {for (final c in existing.items) c.id};
        byId[incoming.libraryId] = group(
          existing.libraryId,
          existing.name.isNotEmpty ? existing.name : incoming.name,
          [
            ...existing.items,
            for (final c in incoming.items)
              if (seen.add(c.id)) c,
          ],
          math.max(existing.total, incoming.total),
          next,
        );
      }
      final result = _snapshot(
        SearchResults(
          bestMatch: cur.bestMatch ?? more.bestMatch,
          groups: [for (final id in order) byId[id]!],
          total: math.max(cur.total, more.total),
          nextOffset: more.nextOffset,
        ),
      );
      if (_current(token)) {
        _emit(state.copyWith(results: result, loadingMore: false));
      }
    } catch (_) {
      if (_current(token)) _emit(state.copyWith(loadingMore: false));
    }
  }

  Future<void> prepareBestMatch(MediaCard card) async {
    if (_disposed) return;
    unawaited(selectResult());
    final token = ++_playGen, searchToken = _searchGen;
    _emit(
      state.copyWith(
        playingCardId: card.kind == MediaKind.series ? card.id : null,
        playError: null,
        playTarget: null,
      ),
    );
    bool current() =>
        !_disposed && token == _playGen && searchToken == _searchGen;
    try {
      var target = PlayTarget(itemId: card.id);
      if (card.kind == MediaKind.series) {
        if (_data == null) {
          throw const EmbyViewFailure('无法加载可播放分集，请重试。');
        }
        final detail = await _data.detail(card.id);
        if (!current()) return;
        final episode = detail.resume?.target ?? detail.playTarget;
        if (episode == null || episode.itemId == card.id) {
          throw const EmbyViewFailure('没有可播放的分集。');
        }
        target = episode;
      }
      if (current()) {
        _emit(state.copyWith(playTarget: target, playingCardId: null));
      }
    } catch (e) {
      if (current()) {
        _emit(
          state.copyWith(
            playError: _error(e, '无法加载可播放分集，请重试。'),
            playingCardId: null,
          ),
        );
      }
    }
  }

  /// Returns the pending playback target once and clears it from state.
  PlayTarget? takePlayTarget() {
    if (_disposed) return null;
    final target = state.playTarget;
    if (target != null) _emit(state.copyWith(playTarget: null));
    return target;
  }

  /// Invalidates any in-flight best-match playback preparation and clears its state.
  void cancelPlay() {
    if (_disposed) return;
    ++_playGen;
    if (state.playingCardId != null ||
        state.playTarget != null ||
        state.playError != null) {
      _emit(
        state.copyWith(playingCardId: null, playTarget: null, playError: null),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelTimers();
    ++_searchGen;
    ++_landingGen;
    ++_playGen;
    super.dispose();
  }
}
