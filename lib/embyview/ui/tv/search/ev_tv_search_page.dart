import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/search/ev_tv_search_pill_bar.dart';
import 'package:moonfin/embyview/ui/tv/search/ev_tv_search_top_match.dart';

class _SearchPersonEntry {
  const _SearchPersonEntry({required this.id, required this.name, this.role, this.character, this.avatar});

  final String id, name;
  final String? role, character;
  final ArtworkRef? avatar;

  String? get subtitle => (character?.trim().isNotEmpty == true) ? character!.trim() : role;
}

/// TV voice-first search page aligned with `tv4` (`b10-search` & `proto.js:1248-1300`).
class EvTvSearchPage extends StatefulWidget {
  const EvTvSearchPage({super.key, this.route = const EvTvSearchRoute(), this.onOpenItem, this.onOpenPerson});

  final EvTvSearchRoute route;
  final ValueChanged<MediaCard>? onOpenItem;
  final void Function(String personId, {String? name, String? roleHint})? onOpenPerson;

  @override
  State<EvTvSearchPage> createState() => _EvTvSearchPageState();
}

class _EvTvSearchPageState extends State<EvTvSearchPage> {
  static const _debounce = Duration(milliseconds: 220);
  static const _pageSize = 20;
  static const _gridCols = 6;
  static const _maxLandingShelves = 3;

  late final TextEditingController _queryCtrl = TextEditingController(text: widget.route.initialQuery ?? '');
  final ScrollController _scrollController = ScrollController();
  final FocusNode _fieldFocus = FocusNode(debugLabel: 'ev_tv_search_field');
  final FocusNode _clearFocus = FocusNode(debugLabel: 'ev_tv_search_clear');
  final FocusNode _topPlayFocus = FocusNode(debugLabel: 'ev_tv_search_top_play');
  final FocusNode _topDetailFocus = FocusNode(debugLabel: 'ev_tv_search_top_detail');
  final FocusNode _retryFocus = FocusNode(debugLabel: 'ev_tv_search_retry');
  final FocusNode _emptyActionFocus = FocusNode(debugLabel: 'ev_tv_search_empty_action');
  final List<FocusNode> _recentNodes = [];
  final List<EvTvHorizontalRailController> _landingRails = List.generate(
    _maxLandingShelves,
    (_) => EvTvHorizontalRailController(),
  );
  final Map<String, List<FocusNode>> _groupCardNodes = {};
  final Map<String, FocusNode> _groupMoreNodes = {};
  final EvTvHorizontalRailController _peopleRail = EvTvHorizontalRailController();

  EvTvScope? _scope;
  EmbyViewData? _boundData;
  String? _boundSessionId, _searchError, _landingError;
  VoiceInput? _boundVoice;
  Timer? _debounceTimer;
  SearchLanding? _landing;
  SearchResults? _results;
  List<_SearchPersonEntry> _peopleResults = const [];
  ArtworkPlan? _backdrop;
  String _activeQuery = '';
  String? _loadingMoreGroupId, _playingCardId, _playError;
  bool _searching = false, _loadingLanding = false, _searchedSinceLanding = false;
  bool _wasSearchActive = true;
  int _searchGen = 0, _landingGen = 0, _playRequest = 0;

  bool get _hasQuery => _activeQuery.isNotEmpty || _queryCtrl.text.trim().isNotEmpty;
  bool get _isSearchRouteActive => mounted && (_scope?.nav.current is EvTvSearchRoute);

  List<HomeShelf> get _landingShelves => (_landing?.shelves ?? const <HomeShelf>[])
      .where((s) => s.items.isNotEmpty)
      .take(_maxLandingShelves)
      .toList(growable: false);

  List<SearchGroup> get _mediaGroups {
    final res = _results;
    if (res == null) return const [];
    final bestId = res.bestMatch?.id;
    final out = <SearchGroup>[];
    for (final g in res.groups) {
      if (_isPeopleGroup(g)) continue;
      final items = bestId == null ? g.items : g.items.where((c) => c.id != bestId).toList(growable: false);
      if (items.isNotEmpty) {
        out.add(
          SearchGroup(libraryId: g.libraryId, name: g.name, items: items, total: g.total, nextOffset: g.nextOffset),
        );
      }
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    _queryCtrl.addListener(_onControllerTextChanged);
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context), first = _scope == null;
    final switched =
        !first && (_boundSessionId != scope.services.sessionId || !identical(_boundData, scope.services.data));
    if (!identical(_scope?.nav, scope.nav)) {
      _scope?.nav.removeListener(_onNavChanged);
      scope.nav.addListener(_onNavChanged);
    }
    _scope = scope;
    _bindVoice(scope.services.voice);
    if (first || switched) {
      _boundSessionId = scope.services.sessionId;
      _boundData = scope.services.data;
      if (switched) {
        _debounceTimer?.cancel();
        _searchGen++;
        _landingGen++;
        _playRequest++;
        _queryCtrl.clear();
        _activeQuery = '';
        _results = null;
        _peopleResults = const [];
        _landing = null;
        _backdrop = null;
        _searchError = _landingError = _playError = _playingCardId = _loadingMoreGroupId = null;
        _searchedSinceLanding = false;
      }
      final initial = _queryCtrl.text.trim();
      if (initial.isNotEmpty) {
        unawaited(_executeSearch(initial, focusFirstResult: false));
      } else {
        unawaited(_loadLanding());
      }
    }
  }

  @override
  void didUpdateWidget(EvTvSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route.zoneId == widget.route.zoneId) return;
    _debounceTimer?.cancel();
    _playRequest++;
    _playingCardId = _playError = _loadingMoreGroupId = null;
    _landing = null;
    _results = null;
    _peopleResults = const [];
    _searchError = _landingError = null;
    final q = _queryCtrl.text.trim();
    unawaited(q.isNotEmpty ? _executeSearch(q, focusFirstResult: false) : _loadLanding());
  }

  void _onControllerTextChanged() {
    if (mounted) setState(() {});
  }

  void _onScroll() {
    if (!_scrollController.hasClients || !mounted) return;
    final hide = _scrollController.offset > EvTvScale.of(context).dp(72);
    _scope?.nav.setTopBarHidden(hide);
  }

  void _bindVoice(VoiceInput? voice) {
    if (identical(_boundVoice, voice)) return;
    _cancelVoiceIfActive(_boundVoice);
    _boundVoice = voice;
  }

  void _cancelVoiceIfActive([VoiceInput? target]) {
    final v = target ?? _boundVoice;
    if (v != null && (v.snapshot.phase == VoicePhase.listening || v.snapshot.phase == VoicePhase.finishing)) {
      unawaited(v.cancel());
    }
  }

  void _onNavChanged() {
    if (!mounted) return;
    final active = _isSearchRouteActive;
    if (_wasSearchActive && !active) _cancelVoiceIfActive();
    _wasSearchActive = active;
  }

  Future<void> _loadLanding({bool silent = false}) async {
    final data = _boundData;
    if (data == null) return;
    final gen = ++_landingGen;
    if (!silent && mounted) {
      setState(() {
        _loadingLanding = true;
        _landingError = null;
      });
    }
    try {
      final landing = await data.searchLanding(zoneId: widget.route.zoneId);
      if (!mounted || gen != _landingGen) return;
      _syncRecentNodes(landing.recentTerms.length);
      ArtworkPlan? bg = _backdrop;
      if (bg == null) {
        for (final s in landing.shelves) {
          for (final c in s.items) {
            final p = evTvBackdropPlan(c);
            if (p.layers.isNotEmpty) {
              bg = p;
              break;
            }
          }
          if (bg != null) break;
        }
      }
      setState(() {
        _landing = landing;
        _backdrop = bg;
        _loadingLanding = false;
        _landingError = null;
        _searchedSinceLanding = false;
      });
    } catch (e) {
      if (!mounted || gen != _landingGen) return;
      setState(() {
        _loadingLanding = false;
        if (!silent) {
          _landingError = e is EmbyViewFailure ? e.reason : '检查服务器连接后重试';
        }
      });
      if (!silent && !_hasQuery && _isSearchRouteActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_hasQuery && _landingError != null && evTvFocusUsable(_retryFocus)) {
            _retryFocus.requestFocus();
          }
        });
      }
    }
  }

  void _syncRecentNodes(int count) {
    while (_recentNodes.length < count) {
      _recentNodes.add(FocusNode(debugLabel: 'ev_tv_search_recent_${_recentNodes.length}'));
    }
    while (_recentNodes.length > count) {
      _recentNodes.removeLast().dispose();
    }
  }

  List<FocusNode> _nodesForGroup(String libraryId, int count) {
    final list = _groupCardNodes.putIfAbsent(libraryId, () => <FocusNode>[]);
    while (list.length < count) {
      list.add(FocusNode(debugLabel: 'ev_tv_search_card_${libraryId}_${list.length}'));
    }
    while (list.length > count) {
      list.removeLast().dispose();
    }
    return list;
  }

  FocusNode _moreNodeForGroup(String libraryId) =>
      _groupMoreNodes.putIfAbsent(libraryId, () => FocusNode(debugLabel: 'ev_tv_search_more_$libraryId'));

  void _returnToLanding() {
    _searchGen++;
    _playRequest++;
    setState(() {
      _activeQuery = '';
      _results = null;
      _peopleResults = const [];
      _searching = false;
      _searchError = null;
      _loadingMoreGroupId = null;
      _playingCardId = null;
      _playError = null;
    });
    if (_landing == null && !_loadingLanding) {
      unawaited(_loadLanding());
    } else if (_searchedSinceLanding) {
      unawaited(_loadLanding(silent: true));
    }
  }

  void _onQueryChanged(String value) {
    _debounceTimer?.cancel();
    final term = value.trim();
    if (term.isEmpty) {
      _returnToLanding();
      return;
    }
    setState(() {
      _playRequest++;
      _playingCardId = null;
      _playError = null;
    });
    _debounceTimer = Timer(_debounce, () => unawaited(_executeSearch(term, focusFirstResult: false)));
  }

  void _onQuerySubmitted(String value) {
    _debounceTimer?.cancel();
    final term = value.trim();
    if (term.isEmpty) {
      _clearQuery();
      return;
    }
    unawaited(_recordTerm(term));
    unawaited(_executeSearch(term, focusFirstResult: true));
  }

  void _pickRecent(String term) {
    _cancelVoiceIfActive();
    _queryCtrl.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    _onQuerySubmitted(term);
  }

  void _clearQuery() {
    _debounceTimer?.cancel();
    _cancelVoiceIfActive();
    _queryCtrl.clear();
    _returnToLanding();
    _focusSearchField();
  }

  static bool _isPeopleGroup(SearchGroup g) {
    final id = g.libraryId.toLowerCase(), n = g.name.toLowerCase();
    return id == 'people' ||
        id == 'person' ||
        id == 'actors' ||
        id == 'cast' ||
        n.contains('人物') ||
        n.contains('演员') ||
        n.contains('people') ||
        n.contains('person');
  }

  List<_SearchPersonEntry> _extractPeopleFromGroups(List<SearchGroup> groups) {
    final people = <_SearchPersonEntry>[];
    final seen = <String>{};
    for (final g in groups) {
      if (!_isPeopleGroup(g)) continue;
      for (final c in g.items) {
        if (!seen.add(c.id)) continue;
        final av = c.art.poster.layers.firstOrNull?.source ?? c.art.landscape.layers.firstOrNull?.source;
        people.add(
          _SearchPersonEntry(
            id: c.id,
            name: c.title,
            role: c.rating ?? c.seriesName,
            character: c.overview,
            avatar: av,
          ),
        );
      }
    }
    return people;
  }

  Future<void> _executeSearch(String term, {bool focusFirstResult = true}) async {
    final data = _boundData;
    if (data == null) return;
    final gen = ++_searchGen;
    setState(() {
      _playRequest++;
      _playingCardId = null;
      _playError = null;
      _loadingMoreGroupId = null;
      _activeQuery = term;
      _searching = true;
      _searchError = null;
    });
    try {
      final res = await data.search(term, zoneId: widget.route.zoneId, offset: 0, limit: _pageSize);
      if (!mounted || gen != _searchGen) return;

      final people = _extractPeopleFromGroups(res.groups);
      final seenPeople = {for (final p in people) p.id};
      final seedCards = <MediaCard>[
        if (res.bestMatch != null) res.bestMatch!,
        for (final g in res.groups)
          if (!_isPeopleGroup(g)) ...g.items,
      ];

      if (people.isEmpty && seedCards.isNotEmpty) {
        final needle = term.toLowerCase();
        final matched = <_SearchPersonEntry>[];
        final fallback = <_SearchPersonEntry>[];
        for (final card in seedCards.take(3)) {
          try {
            final credits = await data.people(card.id);
            if (!mounted || gen != _searchGen) return;
            for (final cr in credits) {
              final entry = _SearchPersonEntry(
                id: cr.id,
                name: cr.name,
                role: cr.role,
                character: cr.character,
                avatar: cr.avatar,
              );
              if (cr.name.toLowerCase().contains(needle)) {
                matched.add(entry);
              } else if (fallback.length < 10) {
                fallback.add(entry);
              }
            }
          } catch (_) {}
        }
        for (final p in [...matched, ...fallback]) {
          if (seenPeople.add(p.id)) people.add(p);
          if (people.length >= 12) break;
        }
      }

      final nextBg = seedCards.isNotEmpty ? evTvBackdropPlan(seedCards.first) : null;
      setState(() {
        _results = res;
        _peopleResults = List.unmodifiable(people);
        if (nextBg != null && nextBg.layers.isNotEmpty) _backdrop = nextBg;
        _searching = false;
        _searchError = null;
        _searchedSinceLanding = true;
      });
      if (focusFirstResult && _isSearchRouteActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _searchGen || !_isSearchRouteActive) return;
          _focusFirstQueryResult();
        });
      }
    } catch (e) {
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searching = false;
        _results = null;
        _peopleResults = const [];
        _searchError = e is EmbyViewFailure ? e.reason : '搜索失败，请稍后重试。';
      });
      if (_isSearchRouteActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && gen == _searchGen && _searchError != null && evTvFocusUsable(_retryFocus)) {
            _retryFocus.requestFocus();
          }
        });
      }
    }
  }

  Future<void> _loadMore(String libraryId, int nextOffset) async {
    final data = _boundData, cur = _results;
    if (data == null || cur == null || _loadingMoreGroupId != null || _activeQuery.isEmpty) {
      return;
    }
    final gen = _searchGen;
    final prevGroup = _mediaGroups.where((g) => g.libraryId == libraryId).firstOrNull;
    final prevCount = prevGroup?.items.length ?? 0;
    setState(() => _loadingMoreGroupId = libraryId);
    try {
      final more = await data.search(_activeQuery, zoneId: widget.route.zoneId, offset: nextOffset, limit: _pageSize);
      if (!mounted || gen != _searchGen) return;

      SearchGroup makeGroup(String id, String name, List<MediaCard> items, int total, int? next) => SearchGroup(
        libraryId: id,
        name: name,
        items: items,
        total: total,
        nextOffset: items.length < total ? next : null,
      );

      final byLib = <String, SearchGroup>{
        for (final g in cur.groups)
          g.libraryId: makeGroup(
            g.libraryId,
            g.name,
            g.items,
            g.total,
            g.libraryId == libraryId ? more.nextOffset : g.nextOffset,
          ),
      };
      final order = <String>[for (final g in cur.groups) g.libraryId];
      for (final inc in more.groups) {
        final ex = byLib[inc.libraryId];
        final next = inc.nextOffset ?? more.nextOffset;
        if (ex == null) {
          byLib[inc.libraryId] = makeGroup(inc.libraryId, inc.name, inc.items, inc.total, next);
          order.add(inc.libraryId);
          continue;
        }
        final seen = {for (final c in ex.items) c.id};
        final merged = [
          ...ex.items,
          for (final c in inc.items)
            if (seen.add(c.id)) c,
        ];
        byLib[inc.libraryId] = makeGroup(
          ex.libraryId,
          ex.name.isNotEmpty ? ex.name : inc.name,
          merged,
          math.max(ex.total, inc.total),
          next,
        );
      }

      setState(() {
        _results = SearchResults(
          bestMatch: cur.bestMatch ?? more.bestMatch,
          groups: [for (final id in order) byLib[id]!],
          total: math.max(cur.total, more.total),
          nextOffset: more.nextOffset,
        );
        _loadingMoreGroupId = null;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _searchGen) return;
        final updated = _mediaGroups.where((g) => g.libraryId == libraryId).firstOrNull;
        if (updated == null) return;
        final nodes = _nodesForGroup(libraryId, updated.items.length);
        if (updated.items.length > prevCount && evTvFocusUsable(nodes[prevCount])) {
          nodes[prevCount].requestFocus();
          return;
        }
        final moreNode = _groupMoreNodes[libraryId];
        if (moreNode != null && evTvFocusUsable(moreNode)) {
          moreNode.requestFocus();
          return;
        }
        if (nodes.isNotEmpty && evTvFocusUsable(nodes.last)) {
          nodes.last.requestFocus();
        }
      });
    } catch (_) {
      if (!mounted || gen != _searchGen) return;
      setState(() => _loadingMoreGroupId = null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final moreNode = _groupMoreNodes[libraryId];
        if (mounted && moreNode != null && evTvFocusUsable(moreNode)) {
          moreNode.requestFocus();
        }
      });
    }
  }

  Future<void> _recordTerm(String term) async {
    final data = _boundData;
    if (data == null || term.isEmpty) return;
    try {
      await data.recordSearchTerm(term);
    } catch (_) {
      /* History is best effort. */
    }
  }

  void _openMedia(MediaCard card) {
    unawaited(_recordTerm(_activeQuery));
    _cancelVoiceIfActive();
    if (_playingCardId != null) {
      setState(() {
        _playRequest++;
        _playingCardId = null;
      });
    }
    if (widget.onOpenItem != null) {
      widget.onOpenItem!(card);
      return;
    }
    final nav = _scope?.nav;
    if (nav == null) return;
    if (card.kind == MediaKind.episode && card.seriesId?.isNotEmpty == true) {
      nav.push(EvTvDetailRoute(card.seriesId!));
      return;
    }
    nav.openCard(card);
  }

  void _openPerson(_SearchPersonEntry p) {
    unawaited(_recordTerm(_activeQuery));
    _cancelVoiceIfActive();
    if (widget.onOpenPerson != null) {
      widget.onOpenPerson!(p.id, name: p.name, roleHint: p.role);
      return;
    }
    _scope?.nav.push(EvTvPersonRoute(p.id, name: p.name, roleHint: p.role));
  }

  Future<void> _playBestMatch(MediaCard card) async {
    _cancelVoiceIfActive();
    final data = _boundData;
    final opener = _scope?.services.openPlayer;
    if (opener == null) {
      _openMedia(card);
      return;
    }
    final searchGen = _searchGen;
    final request = ++_playRequest;
    setState(() {
      _playingCardId = card.kind == MediaKind.series ? card.id : null;
      _playError = null;
    });
    bool current() => mounted && request == _playRequest && searchGen == _searchGen && identical(data, _boundData);
    try {
      var target = PlayTarget(itemId: card.id);
      if (card.kind == MediaKind.series) {
        if (data == null) return;
        final detail = await data.detail(card.id);
        if (!current()) return;
        final episode = detail.resume?.target ?? detail.playTarget;
        if (episode == null || episode.itemId == card.id) {
          throw const EmbyViewFailure('没有可播放的分集。');
        }
        target = episode;
      }
      if (!mounted || !current()) return;
      await opener(context, target, art: card.art);
    } catch (error) {
      if (current()) {
        setState(() {
          _playError = error is EmbyViewFailure ? error.reason : '起播失败，请稍后重试。';
        });
      }
    } finally {
      if (mounted && request == _playRequest) {
        setState(() => _playingCardId = null);
      }
    }
  }

  void _focusSearchField() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      unawaited(_scrollController.animateTo(0, duration: EvDurations.fast, curve: EvCurves.out));
    }
    _scope?.nav.setTopBarHidden(false);
    if (_fieldFocus.canRequestFocus) _fieldFocus.requestFocus();
  }

  void _focusFirstContentBelowField() {
    if (!_hasQuery) {
      if (_recentNodes.isNotEmpty && evTvFocusUsable(_recentNodes.first)) {
        _recentNodes.first.requestFocus();
        return;
      }
      if (_landingShelves.isNotEmpty) {
        _landingRails[0].focusRemembered();
        return;
      }
      if (_landingError != null && evTvFocusUsable(_retryFocus)) {
        _retryFocus.requestFocus();
      }
      return;
    }
    _focusFirstQueryResult();
  }

  void _focusFirstQueryResult() {
    if (_searchError != null && _results == null) {
      if (evTvFocusUsable(_retryFocus)) _retryFocus.requestFocus();
      return;
    }
    final res = _results;
    if (res == null) return;
    if (res.bestMatch != null && evTvFocusUsable(_topPlayFocus)) {
      _topPlayFocus.requestFocus();
      return;
    }
    final groups = _mediaGroups;
    if (groups.isNotEmpty) {
      final nodes = _nodesForGroup(groups.first.libraryId, groups.first.items.length);
      if (nodes.isNotEmpty && evTvFocusUsable(nodes.first)) {
        nodes.first.requestFocus();
        return;
      }
    }
    if (_peopleResults.isNotEmpty) {
      _peopleRail.focusRemembered();
      return;
    }
    if (evTvFocusUsable(_emptyActionFocus)) {
      _emptyActionFocus.requestFocus();
    }
  }

  void _focusAboveGroup(int groupIndex, List<SearchGroup> groups) {
    if (groupIndex > 0) {
      final prev = groups[groupIndex - 1];
      if (_groupHasMore(prev)) {
        final moreNode = _moreNodeForGroup(prev.libraryId);
        if (evTvFocusUsable(moreNode)) {
          moreNode.requestFocus();
          return;
        }
      }
      final prevNodes = _nodesForGroup(prev.libraryId, prev.items.length);
      if (prevNodes.isNotEmpty && evTvFocusUsable(prevNodes.last)) {
        prevNodes.last.requestFocus();
        return;
      }
    }
    if (_results?.bestMatch != null && evTvFocusUsable(_topPlayFocus)) {
      _topPlayFocus.requestFocus();
      return;
    }
    _focusSearchField();
  }

  void _focusBelowGroup(int groupIndex, List<SearchGroup> groups, {bool skipOwnMore = false}) {
    final cur = groups[groupIndex];
    if (!skipOwnMore && _groupHasMore(cur)) {
      final moreNode = _moreNodeForGroup(cur.libraryId);
      if (evTvFocusUsable(moreNode)) {
        moreNode.requestFocus();
        return;
      }
    }
    if (groupIndex + 1 < groups.length) {
      final next = groups[groupIndex + 1];
      final nextNodes = _nodesForGroup(next.libraryId, next.items.length);
      if (nextNodes.isNotEmpty && evTvFocusUsable(nextNodes.first)) {
        nextNodes.first.requestFocus();
        return;
      }
    }
    if (_peopleResults.isNotEmpty) {
      _peopleRail.focusRemembered();
    }
  }

  bool _groupHasMore(SearchGroup g) => g.items.length < g.total && (g.nextOffset ?? _results?.nextOffset) != null;

  void _ensureVisible(FocusNode node) {
    final ctx = node.context;
    if (ctx == null) return;
    unawaited(Scrollable.ensureVisible(ctx, alignment: 0.36, duration: EvDurations.fast, curve: EvCurves.out));
  }

  String _cardSubtitle(MediaCard card) {
    final parts = <String>[
      if (card.year != null) '${card.year}',
      if (card.kind == MediaKind.collection && (card.childCount ?? 0) > 0)
        '${card.childCount} 部'
      else if (card.kind == MediaKind.series && (card.childCount ?? 0) > 0)
        '${card.childCount} 季'
      else if (card.score != null && card.score! > 0)
        '★ ${card.score!.toStringAsFixed(1)}',
    ];
    return parts.join(' · ');
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _cancelVoiceIfActive();
    _scope?.nav.removeListener(_onNavChanged);
    _queryCtrl
      ..removeListener(_onControllerTextChanged)
      ..dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _fieldFocus.dispose();
    _clearFocus.dispose();
    _topPlayFocus.dispose();
    _topDetailFocus.dispose();
    _retryFocus.dispose();
    _emptyActionFocus.dispose();
    for (final n in _recentNodes) {
      n.dispose();
    }
    for (final r in _landingRails) {
      r.dispose();
    }
    for (final list in _groupCardNodes.values) {
      for (final n in list) {
        n.dispose();
      }
    }
    for (final n in _groupMoreNodes.values) {
      n.dispose();
    }
    _peopleRail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    final bg = theme.bg;
    return ColoredBox(
      key: const Key('ev_tv_search_page'),
      color: bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_backdrop?.layers.isNotEmpty == true)
            RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRect(
                    child: Transform.scale(
                      scale: 1.08,
                      child: EvTvArtwork(
                        plan: _backdrop!,
                        physicalWidthOverride: 64,
                        overrideFit: BoxFit.cover,
                        showFallbackTitle: false,
                        deferDuringFastScroll: false,
                      ),
                    ),
                  ),
                  ColoredBox(color: bg.withValues(alpha: theme.isPaper ? 0.88 : 0.76)),
                ],
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                stops: const [0.0, 0.38, 0.78],
                colors: [bg, bg.withValues(alpha: 0.92), bg.withValues(alpha: 0.0)],
              ),
            ),
          ),
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              key: const Key('ev_tv_search_scroller'),
              controller: _scrollController,
              padding: EdgeInsets.only(top: scale.dp(152), bottom: scale.dp(88)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSearchBar(theme, scale, scope),
                  _hasQuery ? _buildResultsArea(theme, scale, scope) : _buildLandingArea(theme, scale, scope),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(EvTheme theme, EvTvScale scale, EvTvScope scope) => EvTvSearchPillBar(
    key: const Key('ev_tv_search_voice_field'),
    controller: _queryCtrl,
    voiceFocusNode: _fieldFocus,
    clearFocusNode: _clearFocus,
    voice: scope.services.voice,
    hintText: '电影、剧集、番剧、演员',
    onChanged: _onQueryChanged,
    onSubmitted: _onQuerySubmitted,
    onClear: _clearQuery,
    onExitUp: scope.requestTopBarFocus,
    onExitDown: _focusFirstContentBelowField,
    onActivity: scope.reportActivity,
  );

  Widget _buildLandingArea(EvTheme theme, EvTvScale scale, EvTvScope scope) {
    if (_loadingLanding && _landing == null) {
      return _buildPosterShelfSkeleton(theme, scale, key: const Key('ev_tv_search_landing_skeleton'));
    }
    if (_landingError != null && _landing == null) {
      return _buildStateMessage(
        theme,
        scale,
        scope,
        key: const Key('ev_tv_search_landing_error'),
        icon: EvIcons.nowifi,
        title: '无法加载推荐内容，请重试。',
        description: _landingError!,
        actionKey: const Key('ev_tv_search_retry_btn'),
        actionLabel: '重试',
        actionFocusNode: _retryFocus,
        onAction: () => unawaited(_loadLanding()),
      );
    }
    final landing = _landing;
    if (landing == null) return const SizedBox.shrink();

    final recent = landing.recentTerms;
    final shelves = _landingShelves;
    return Column(
      key: const Key('ev_tv_search_landing'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recent.isNotEmpty) _buildRecentRow(theme, scale, scope, recent) else SizedBox(height: scale.dp(44)),
        for (var sIdx = 0; sIdx < shelves.length; sIdx++) ...[
          if (sIdx > 0) SizedBox(height: scale.dp(20)),
          _buildLandingShelf(theme, scale, scope, shelves[sIdx], sIdx, shelves.length),
        ],
      ],
    );
  }

  Widget _buildRecentRow(EvTheme theme, EvTvScale scale, EvTvScope scope, List<String> terms) {
    final tokens = EvTvTokens.of(context);
    _syncRecentNodes(terms.length);
    return Padding(
      key: const Key('ev_tv_search_recent_row'),
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(28), scale.safeHorizontal, scale.dp(40)),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: scale.dp(16),
        runSpacing: scale.dp(14),
        children: [
          for (var i = 0; i < terms.length; i++)
            EvTvFocusable(
              key: Key('ev_tv_search_recent_$i'),
              kind: EvTvFocusKind.button,
              focusNode: _recentNodes[i],
              onActivity: scope.reportActivity,
              onSelect: () => _pickRecent(terms[i]),
              semanticLabel: terms[i],
              onKeyEvent: (_, e) {
                final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                if (a == EvTvAction.left) {
                  if (i > 0) _recentNodes[i - 1].requestFocus();
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.right) {
                  if (i + 1 < terms.length) _recentNodes[i + 1].requestFocus();
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.up) {
                  _focusSearchField();
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.down) {
                  if (_landingShelves.isNotEmpty) _landingRails[0].focusRemembered();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              builder: (_, focused) => AnimatedContainer(
                duration: EvDurations.fast,
                curve: EvCurves.out,
                constraints: BoxConstraints(minHeight: scale.dp(56)),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(24), vertical: scale.dp(10)),
                decoration: BoxDecoration(
                  color: focused ? tokens.focusBg : (theme.isPaper ? const Color(0xFFFFFFFF) : theme.fill),
                  borderRadius: BorderRadius.circular(999),
                  border: focused ? null : Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
                  boxShadow: focused ? tokens.focusRing(scale) : null,
                ),
                child: Text(
                  terms[i],
                  maxLines: 1,
                  softWrap: false,
                  style: theme.bodyStyle(
                    scale.type.body,
                    fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                    color: focused ? tokens.focusFg : theme.ink2,
                    height: 1.0,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLandingShelf(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    HomeShelf shelf,
    int shelfIndex,
    int shelfCount,
  ) {
    final total = shelf.total ?? shelf.items.length;
    return Column(
      key: ValueKey<String>('ev_tv_search_landing_shelf_${shelf.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(shelf.title, style: theme.shelfStyle(scale.type.title, color: theme.ink)),
              SizedBox(width: scale.dp(16)),
              Text(
                '$total',
                style: theme
                    .bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: theme.ink3)
                    .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ),
        EvTvHorizontalRail(
          key: ValueKey<String>('ev_tv_search_landing_rail_${shelf.id}'),
          controller: _landingRails[shelfIndex],
          itemCount: shelf.items.length,
          itemExtent: scale.dp(248),
          itemSpacing: scale.dp(32),
          height: scale.dp(470),
          onExitUp: () {
            if (shelfIndex > 0) {
              _landingRails[shelfIndex - 1].focusRemembered();
            } else if (_recentNodes.isNotEmpty && evTvFocusUsable(_recentNodes.first)) {
              _recentNodes.first.requestFocus();
            } else {
              _focusSearchField();
            }
          },
          onExitDown: shelfIndex + 1 < shelfCount ? () => _landingRails[shelfIndex + 1].focusRemembered() : null,
          itemBuilder: (_, i, node, _) {
            final card = shelf.items[i];
            return EvTvCard.poster(
              key: ValueKey<String>('ev_tv_search_landing_${shelf.id}_${card.id}'),
              artwork: card.art.poster.layers.isNotEmpty ? card.art.poster : card.art.landscape,
              title: card.title,
              subtitle: _cardSubtitle(card),
              watched: card.played == true,
              showLabelsOnlyWhenFocused: true,
              designWidth: 248,
              designHeight: 372,
              focusNode: node,
              onActivity: scope.reportActivity,
              onFocusChange: (f) {
                if (f) _ensureVisible(node);
              },
              onSelect: () => _openMedia(card),
              onPlay: () => unawaited(_playBestMatch(card)),
            );
          },
        ),
      ],
    );
  }

  Widget _buildResultsArea(EvTheme theme, EvTvScale scale, EvTvScope scope) {
    if (_searching && _results == null) {
      return Column(
        key: const Key('ev_tv_search_loading'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(top: scale.dp(44)),
            child: Center(
              child: Text('正在搜索“$_activeQuery”…', style: theme.bodyStyle(scale.type.body, color: theme.ink3)),
            ),
          ),
          _buildPosterShelfSkeleton(theme, scale),
        ],
      );
    }
    if (_searchError != null && _results == null) {
      return _buildStateMessage(
        theme,
        scale,
        scope,
        key: const Key('ev_tv_search_error'),
        icon: EvIcons.nowifi,
        title: '搜索失败，请重试。',
        description: _searchError!,
        actionKey: const Key('ev_tv_search_retry_btn'),
        actionLabel: '重试',
        actionFocusNode: _retryFocus,
        onAction: () => unawaited(_executeSearch(_activeQuery, focusFirstResult: true)),
      );
    }
    final res = _results;
    if (res == null) return const SizedBox.shrink();

    final groups = _mediaGroups;
    if (res.bestMatch == null && groups.isEmpty && _peopleResults.isEmpty) {
      return _buildStateMessage(
        theme,
        scale,
        scope,
        key: const Key('ev_tv_empty_state'),
        icon: EvIcons.illEmpty,
        title: '没有找到“$_activeQuery”',
        description: '换个片名、原名或演员试试',
        actionKey: const Key('ev_tv_search_empty_action'),
        actionLabel: '重新搜索',
        actionFocusNode: _emptyActionFocus,
        onAction: _focusSearchField,
      );
    }

    return Column(
      key: const Key('ev_tv_search_results'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (res.bestMatch != null) ...[
          _buildSectionHeading(theme, scale, '最佳匹配'),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
            child: EvTvSearchTopMatch(
              card: res.bestMatch!,
              query: _activeQuery,
              playFocusNode: _topPlayFocus,
              detailFocusNode: _topDetailFocus,
              playing: _playingCardId == res.bestMatch!.id,
              playError: _playError,
              onPlay: () => unawaited(_playBestMatch(res.bestMatch!)),
              onOpenDetail: () => _openMedia(res.bestMatch!),
              onActivity: scope.reportActivity,
              onExitUp: _focusSearchField,
              onExitDown: () {
                if (groups.isNotEmpty) {
                  final nodes = _nodesForGroup(groups.first.libraryId, groups.first.items.length);
                  if (nodes.isNotEmpty && evTvFocusUsable(nodes.first)) {
                    nodes.first.requestFocus();
                  }
                } else if (_peopleResults.isNotEmpty) {
                  _peopleRail.focusRemembered();
                }
              },
            ),
          ),
        ],
        for (var gIdx = 0; gIdx < groups.length; gIdx++) ...[
          _buildSectionHeading(theme, scale, groups[gIdx].name, count: groups[gIdx].total),
          _buildGroupGrid(theme, scale, scope, groups[gIdx], gIdx, groups),
        ],
        if (_peopleResults.isNotEmpty) ...[
          _buildSectionHeading(theme, scale, '人物', count: _peopleResults.length),
          _buildPeopleRow(scale, scope, groups),
        ],
      ],
    );
  }

  Widget _buildSectionHeading(EvTheme theme, EvTvScale scale, String title, {int? count}) => Padding(
    padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(44), scale.safeHorizontal, scale.dp(22)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(title, style: theme.shelfStyle(scale.type.title, color: theme.ink)),
        if (count != null) ...[
          SizedBox(width: scale.dp(16)),
          Text(
            '$count',
            style: theme
                .bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: theme.ink3)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ],
    ),
  );

  Widget _buildGroupGrid(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    SearchGroup group,
    int groupIndex,
    List<SearchGroup> allGroups,
  ) {
    final nodes = _nodesForGroup(group.libraryId, group.items.length);
    final totalRows = (group.items.length / _gridCols).ceil();
    final hasMore = _groupHasMore(group);
    final nextOffset = group.nextOffset ?? _results?.nextOffset;
    final moreBusy = _loadingMoreGroupId == group.libraryId;

    return Padding(
      key: Key('ev_tv_search_group_${group.libraryId}'),
      padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: scale.dp(32),
            runSpacing: scale.dp(36),
            children: [
              for (var i = 0; i < group.items.length; i++)
                () {
                  final card = group.items[i];
                  final row = i ~/ _gridCols, col = i % _gridCols;
                  return EvTvCard.poster(
                    key: ValueKey<String>('ev_tv_search_card_${group.libraryId}_${card.id}'),
                    artwork: card.art.poster.layers.isNotEmpty ? card.art.poster : card.art.landscape,
                    title: card.title,
                    subtitle: _cardSubtitle(card),
                    watched: card.played == true,
                    showLabelsOnlyWhenFocused: false,
                    designWidth: 248,
                    designHeight: 372,
                    focusNode: nodes[i],
                    onActivity: scope.reportActivity,
                    onFocusChange: (f) {
                      if (f) _ensureVisible(nodes[i]);
                    },
                    onSelect: () => _openMedia(card),
                    onPlay: () => unawaited(_playBestMatch(card)),
                    onKeyEvent: (_, e) {
                      final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                      if (a == EvTvAction.left) {
                        if (col > 0 && evTvFocusUsable(nodes[i - 1])) nodes[i - 1].requestFocus();
                        return KeyEventResult.handled;
                      }
                      if (a == EvTvAction.right) {
                        if (col + 1 < _gridCols && i + 1 < nodes.length && evTvFocusUsable(nodes[i + 1])) {
                          nodes[i + 1].requestFocus();
                        }
                        return KeyEventResult.handled;
                      }
                      if (a == EvTvAction.up) {
                        if (row > 0) {
                          final target = i - _gridCols;
                          if (evTvFocusUsable(nodes[target])) nodes[target].requestFocus();
                        } else {
                          _focusAboveGroup(groupIndex, allGroups);
                        }
                        return KeyEventResult.handled;
                      }
                      if (a == EvTvAction.down) {
                        if (row + 1 < totalRows) {
                          final target = math.min(i + _gridCols, nodes.length - 1);
                          if (evTvFocusUsable(nodes[target])) nodes[target].requestFocus();
                        } else {
                          _focusBelowGroup(groupIndex, allGroups);
                        }
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                  );
                }(),
            ],
          ),
          if (hasMore && nextOffset != null) ...[
            SizedBox(height: scale.dp(28)),
            EvTvButton.secondary(
              key: Key('ev_tv_search_more_${group.libraryId}'),
              label: moreBusy ? '正在加载…' : '加载更多',
              focusNode: _moreNodeForGroup(group.libraryId),
              onActivity: scope.reportActivity,
              onFocusChange: (f) {
                if (f) _ensureVisible(_moreNodeForGroup(group.libraryId));
              },
              onPressed: moreBusy ? null : () => unawaited(_loadMore(group.libraryId, nextOffset)),
              onKeyEvent: (_, e) {
                final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                if (a == EvTvAction.left || a == EvTvAction.right) {
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.up) {
                  final lastRowStart = (totalRows - 1) * _gridCols;
                  if (lastRowStart < nodes.length && evTvFocusUsable(nodes[lastRowStart])) {
                    nodes[lastRowStart].requestFocus();
                  }
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.down) {
                  _focusBelowGroup(groupIndex, allGroups, skipOwnMore: true);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPeopleRow(EvTvScale scale, EvTvScope scope, List<SearchGroup> groups) => EvTvHorizontalRail(
    key: const Key('ev_tv_search_rail_people'),
    controller: _peopleRail,
    itemCount: _peopleResults.length,
    itemExtent: scale.dp(152),
    itemSpacing: scale.dp(32),
    height: scale.dp(270),
    onExitUp: () {
      if (groups.isNotEmpty) {
        final last = groups.last;
        if (_groupHasMore(last)) {
          final moreNode = _moreNodeForGroup(last.libraryId);
          if (evTvFocusUsable(moreNode)) {
            moreNode.requestFocus();
            return;
          }
        }
        final nodes = _nodesForGroup(last.libraryId, last.items.length);
        if (nodes.isNotEmpty && evTvFocusUsable(nodes.last)) {
          nodes.last.requestFocus();
          return;
        }
      }
      if (_results?.bestMatch != null && evTvFocusUsable(_topPlayFocus)) {
        _topPlayFocus.requestFocus();
        return;
      }
      _focusSearchField();
    },
    itemBuilder: (_, i, node, _) {
      final p = _peopleResults[i];
      return EvTvPersonCard(
        key: Key('ev_tv_search_person_${p.id}'),
        name: p.name,
        role: p.subtitle,
        avatar: p.avatar,
        focusNode: node,
        onActivity: scope.reportActivity,
        onFocusChange: (f) {
          if (f) _ensureVisible(node);
        },
        onSelect: () => _openPerson(p),
      );
    },
  );

  Widget _buildPosterShelfSkeleton(EvTheme theme, EvTvScale scale, {Key? key}) {
    final block = theme.fill2;
    return Padding(
      key: key,
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(52), scale.safeHorizontal, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: scale.dp(180),
            height: scale.dp(42),
            decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(scale.dp(10))),
          ),
          SizedBox(height: scale.dp(24)),
          Row(
            children: [
              for (var i = 0; i < _gridCols; i++) ...[
                if (i > 0) SizedBox(width: scale.dp(32)),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(scale.dp(14))),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStateMessage(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope, {
    required Key key,
    required EvIconData icon,
    required String title,
    required String description,
    required Key actionKey,
    required String actionLabel,
    required FocusNode actionFocusNode,
    required VoidCallback onAction,
  }) => Padding(
    key: key,
    padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(88), scale.safeHorizontal, scale.dp(48)),
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: scale.dp(880)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: scale.dp(96),
              height: scale.dp(96),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.fill,
                borderRadius: BorderRadius.circular(scale.dp(24)),
                border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
              ),
              child: EvIcon(icon, size: scale.dp(48), color: theme.ink2),
            ),
            SizedBox(height: scale.dp(24)),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.displayStyle(scale.type.title, color: theme.ink, height: 1.2),
            ),
            SizedBox(height: scale.dp(12)),
            Text(
              description,
              textAlign: TextAlign.center,
              style: theme.bodyStyle(scale.type.body, color: theme.ink3, height: 1.5),
            ),
            SizedBox(height: scale.dp(32)),
            EvTvButton.primary(
              key: actionKey,
              label: actionLabel,
              focusNode: actionFocusNode,
              onPressed: onAction,
              onActivity: scope.reportActivity,
              onKeyEvent: (_, e) {
                final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                if (a == EvTvAction.up) {
                  _focusSearchField();
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.left || a == EvTvAction.right || a == EvTvAction.down) {
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
            ),
          ],
        ),
      ),
    ),
  );
}
