import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/wall/wall_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';
import 'package:moonfin/embyview/ui/tv/wall/ev_tv_wall_alpha.dart';
import 'package:moonfin/embyview/ui/tv/wall/ev_tv_wall_filter.dart';

/// TV Poster Wall page aligned with tv4 (`b04-wall-movie.png`, `b05-wall-filter.png`).
class EvTvWallPage extends StatefulWidget {
  const EvTvWallPage({super.key, required this.route, this.pageSize = 48});
  static const int columns = 6;
  final EvTvWallRoute route;
  final int pageSize;

  @override
  State<EvTvWallPage> createState() => _EvTvWallPageState();
}

enum _WallPopover { none, sort, filter }

class _EvTvWallPageState extends State<EvTvWallPage> {
  static const Duration _alphaSettleDelay = Duration(milliseconds: 600);
  static const double _cardWidthDu = 262.0, _cardHeightDu = 393.0, _cardGapXDu = 28.0, _rowStrideDu = 508.0;
  static _EvTvWallPageState? _activeInstance;

  final ScrollController _gridScroll = ScrollController();
  final GlobalKey<EvTvWallAlphaBarState> _alphaKey = GlobalKey<EvTvWallAlphaBarState>();
  final FocusScopeNode _bodyScope = FocusScopeNode(debugLabel: 'ev_tv_wall_body_scope');
  final FocusNode _sortButtonNode = FocusNode(debugLabel: 'ev_tv_wall_sort_btn');
  final FocusNode _filterButtonNode = FocusNode(debugLabel: 'ev_tv_wall_filter_btn');
  final FocusNode _chromeFilterNode = FocusNode(debugLabel: 'ev_tv_wall_chrome_filter');
  final FocusNode _facetsRetryNode = FocusNode(debugLabel: 'ev_tv_wall_facets_retry');
  final Map<String, FocusNode> _appliedNodes = {};
  final Map<int, FocusNode> _gridNodes = {};
  final Map<int, ValueNotifier<List<MediaCard>?>> _pageNotifiers = {};

  final ValueNotifier<int> _shellVersion = ValueNotifier<int>(0);
  final ValueNotifier<MediaCard?> _backdropCard = ValueNotifier<MediaCard?>(null);
  final ValueNotifier<String> _activeLetter = ValueNotifier<String>('');
  final ValueNotifier<bool> _headerCollapsed = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _deferArtwork = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _showAlphaBubble = ValueNotifier<bool>(false);

  EvTvScope? _scope;
  EvTvRouteEntry? _wallEntry;
  EmbyViewServices? _boundServices;
  WallLogic? _logic;
  late WallQuery _initialQuery;
  WallQuery? _lastShellQuery;
  WallInfo? _lastInfo;
  WallFacets? _lastShellFacets;
  bool _lastShellFacetsLoading = false;
  EmbyViewFailure? _lastShellFacetsError, _lastShellError, _lastBlockingError;
  bool _wasLoading = true, _focusGridAfterLoad = true;
  int? _registeredLayerId, _appliedQaRunId;
  int _lastSyncedFilterCount = -1, _qaGen = 0, _focusedIdx = 0, _focusedRow = 0;
  bool _inHeader = false, _inAlphaBar = false, _popoverFromChrome = false, _pendingQaFilterAutoSelect = false;
  Object? _modalToken;
  _WallPopover _popover = _WallPopover.none;
  Timer? _alphaSettleTimer, _bubbleIdleTimer;

  WallQuery get _query => _logic?.state.query ?? _initialQuery;
  WallInfo? get _info => _logic?.state.info;
  WallFacets get _facets => _logic?.state.facets ?? const WallFacets();
  String? get _facetsError => _logic?.state.facetsError?.reason;
  bool get _loading => _logic?.state.loading ?? true;
  EmbyViewFailure? get _error => _logic?.state.error;
  EmbyViewFailure? get _page0Error {
    final s = _logic?.state;
    if (s == null || s.pages.isNotEmpty) return null;
    return s.pageErrors[0];
  }
  EmbyViewFailure? get _blockingError => _error ?? _page0Error;
  int get _total => _info?.total ?? 0;
  int get _rowCount => (_total + EvTvWallPage.columns - 1) ~/ EvTvWallPage.columns;
  Map<String, int> get _letterOffsets => _info?.letterOffsets ?? const {};
  bool get _showAlphaBar => _query.sort == WallSort.title && !_loading && _blockingError == null && _total > 0 && _letterOffsets.isNotEmpty;

  FocusNode _gridNode(int i) => _gridNodes.putIfAbsent(i, () => FocusNode(debugLabel: 'ev_tv_wall_item_$i'));
  FocusNode _appliedNode(String key) => _appliedNodes.putIfAbsent(key, () => FocusNode(debugLabel: 'ev_tv_wall_applied_$key'));
  ValueNotifier<List<MediaCard>?> _pageNotifier(int pIdx) =>
      _pageNotifiers.putIfAbsent(pIdx, () => ValueNotifier<List<MediaCard>?>(_logic?.state.pages[pIdx]));

  static void _registerQaPresets() {
    EvTvQa.registerPagePreset('b04-wall-movie', (run) => _activeInstance?._applyQaPresetIfNeeded(run));
    EvTvQa.registerPagePreset('b05-wall-filter', (run) => _activeInstance?._applyQaPresetIfNeeded(run));
  }

  @override
  void initState() {
    super.initState();
    _activeInstance = this;
    _initialQuery = widget.route.query;
    _registerQaPresets();
    EvTvQa.current.addListener(_onQaRunChanged);
    _applyInitialQaQueryOverride();
  }

  void _rebuildLogic(EmbyViewServices services, {WallQuery? query}) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _lastShellQuery = null;
    _lastInfo = null;
    _lastShellFacets = null;
    _lastShellFacetsLoading = false;
    _lastShellFacetsError = null;
    _lastShellError = null;
    _lastBlockingError = null;
    _wasLoading = true;
    for (final n in _pageNotifiers.values) { n.value = null; }
    final logic = WallLogic(
      services: services,
      initialQuery: query ?? _initialQuery,
      pageSize: widget.pageSize,
    );
    logic.addListener(_onLogicChanged);
    _logic = logic;
  }

  void _onLogicChanged() {
    final logic = _logic;
    if (!mounted || logic == null) return;
    final state = logic.state;
    _syncTopBarActions();
    if (_pendingQaFilterAutoSelect && !state.facetsLoading) {
      _tryCompleteQaFilterPreset();
    }
    for (final entry in _pageNotifiers.entries) {
      final next = state.pages[entry.key];
      if (!identical(entry.value.value, next)) entry.value.value = next;
    }
    final page0Error = state.pages.isEmpty ? state.pageErrors[0] : null;
    final blockingError = state.error ?? page0Error;
    final shellChanged =
        _lastShellQuery == null ||
        !sameWallQuery(_lastShellQuery!, state.query) ||
        !identical(_lastInfo, state.info) ||
        !identical(_lastShellFacets, state.facets) ||
        _lastShellFacetsLoading != state.facetsLoading ||
        _lastShellFacetsError != state.facetsError ||
        _wasLoading != state.loading ||
        _lastShellError != state.error ||
        _lastBlockingError != blockingError;
    final becameError = blockingError != null && _lastBlockingError == null;
    final recoveredFromPage0Error = _lastBlockingError != null && blockingError == null && state.error == null && state.info != null && identical(state.info, _lastInfo);
    final infoChanged = state.info != null && !identical(state.info, _lastInfo);
    _lastShellQuery = state.query;
    _lastShellFacets = state.facets;
    _lastShellFacetsLoading = state.facetsLoading;
    _lastShellFacetsError = state.facetsError;
    _wasLoading = state.loading;
    _lastShellError = state.error;
    _lastBlockingError = blockingError;
    if (shellChanged) _shellVersion.value++;

    if (becameError) {
      if (_popover == _WallPopover.none) {
        final gen = _qaGen;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && gen == _qaGen && _popover == _WallPopover.none && _bodyScope.canRequestFocus) _bodyScope.requestFocus();
        });
      }
      return;
    }
    if (recoveredFromPage0Error && state.info!.total > 0 && _popover == _WallPopover.none && !_inAlphaBar && !_inHeader) {
      final gen = _qaGen;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && gen == _qaGen && _popover == _WallPopover.none && !_inAlphaBar && !_inHeader) _focusGridIndex(0);
      });
    }
    if (infoChanged) {
      _lastInfo = state.info;
      _focusedIdx = 0;
      _focusedRow = 0;
      _activeLetter.value = _letterForIndex(0);
      _syncHeaderCollapsed();
      final gen = _qaGen;
      if (state.info!.total > 0) {
        if (_focusGridAfterLoad && _popover == _WallPopover.none && !_inAlphaBar && !_inHeader) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && gen == _qaGen && _blockingError == null && _popover == _WallPopover.none && !_inAlphaBar && !_inHeader) _focusGridIndex(0);
          });
        }
      } else if (_popover == _WallPopover.none) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && gen == _qaGen && _popover == _WallPopover.none && _bodyScope.canRequestFocus) _bodyScope.requestFocus();
        });
      }
    }
    if (state.pages.isNotEmpty) {
      final initCard = logic.cardAt(0);
      if (_backdropCard.value == null && initCard != null) {
        _backdropCard.value = initCard;
        _scope?.holdScroll.reportStageCandidate(initCard, immediate: true);
      } else {
        final updated = logic.cardAt(_focusedIdx);
        if (updated != null) _scope?.holdScroll.reportStageCandidate(updated);
      }
    }
  }

  void _applyInitialQaQueryOverride() {
    final run = EvTvQa.current.value;
    if (run == null || run.ended || !run.spec.visualOnly) return;
    final id = run.launch.caseId;
    if (id != 'b04-wall-movie' && id != 'b05-wall-filter') return;
    _appliedQaRunId = run.runId;
    _initialQuery = (scope: _initialQuery.scope, sort: WallSort.title, sortOrder: WallSortOrder.ascending,
        watched: _initialQuery.watched, genreId: _initialQuery.genreId, years: _initialQuery.years, technology: _initialQuery.technology);
    if (id == 'b05-wall-filter') _pendingQaFilterAutoSelect = true;
  }

  void _onQaRunChanged() {
    if (!mounted) return;
    final run = EvTvQa.current.value;
    if (run != null) _applyQaPresetIfNeeded(run);
  }

  void _applyQaPresetIfNeeded(EvTvQaRun run) {
    if (!mounted || run.ended || !run.spec.visualOnly) return;
    final id = run.launch.caseId;
    if ((id != 'b04-wall-movie' && id != 'b05-wall-filter') || _appliedQaRunId == run.runId) return;
    _appliedQaRunId = run.runId;
    final q = _query;
    final nextQuery = (scope: q.scope, sort: WallSort.title, sortOrder: WallSortOrder.ascending,
        watched: q.watched, genreId: q.genreId, years: q.years, technology: q.technology);
    if (id == 'b05-wall-filter') _pendingQaFilterAutoSelect = true;
    final logic = _logic;
    if (logic == null) {
      _initialQuery = nextQuery;
      return;
    }
    if (!sameWallQuery(q, nextQuery)) {
      _focusGridAfterLoad = id != 'b05-wall-filter';
      _backdropCard.value = null;
      _focusedIdx = 0;
      _focusedRow = 0;
      _syncHeaderCollapsed();
      unawaited(logic.applyQuery(nextQuery));
    } else if (_pendingQaFilterAutoSelect && !logic.state.facetsLoading) {
      _tryCompleteQaFilterPreset();
    }
  }

  void _tryCompleteQaFilterPreset() {
    if (!_pendingQaFilterAutoSelect || !mounted) return;
    final run = EvTvQa.current.value;
    _pendingQaFilterAutoSelect = false;
    if (run == null || run.ended || !run.spec.visualOnly || run.launch.caseId != 'b05-wall-filter') return;
    final logic = _logic;
    final q = _query;
    if (logic != null && q.genreId == null && _facets.genres.isNotEmpty) {
      _focusGridAfterLoad = false;
      _backdropCard.value = null;
      _focusedIdx = 0;
      _focusedRow = 0;
      _syncHeaderCollapsed();
      unawaited(logic.applyQuery((scope: q.scope, sort: WallSort.title, sortOrder: WallSortOrder.ascending,
          watched: q.watched, genreId: _facets.genres.first.value, years: q.years, technology: q.technology)));
    }
    _syncTopBarActions(force: true);
    if (_popover != _WallPopover.filter) _openPopover(_WallPopover.filter, opener: _chromeFilterNode, fromChrome: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context), first = _scope == null;
    final changed = !identical(_boundServices, scope.services);
    if (!identical(_scope?.holdScroll, scope.holdScroll)) {
      _scope?.holdScroll.removeListener(_onHoldScroll);
      scope.holdScroll.addListener(_onHoldScroll);
    }
    _scope = scope;
    _wallEntry = scope.nav.stack.where((e) => e.route is EvTvWallRoute && e.route.routeKey == widget.route.routeKey).lastOrNull;
    if (first || changed) {
      _boundServices = scope.services;
      _rebuildLogic(scope.services, query: first ? _initialQuery : _query);
      _syncTopBarActions(force: true);
      unawaited(_startReload(reuseFacets: false, focusGridAfter: !_pendingQaFilterAutoSelect));
    } else {
      _syncTopBarActions();
    }
  }

  @override
  void didUpdateWidget(EvTvWallPage old) {
    super.didUpdateWidget(old);
    if (old.pageSize != widget.pageSize && _boundServices != null) {
      _closePopover(restoreFocus: false);
      _initialQuery = widget.route.query;
      _rebuildLogic(_boundServices!, query: widget.route.query);
      _syncTopBarActions(force: true);
      unawaited(_startReload(reuseFacets: false));
    } else if (!sameWallQuery(old.route.query, widget.route.query)) {
      _closePopover(restoreFocus: false);
      _initialQuery = widget.route.query;
      _focusGridAfterLoad = true;
      _backdropCard.value = null;
      _focusedIdx = 0;
      _focusedRow = 0;
      _syncHeaderCollapsed();
      unawaited(_logic?.applyQuery(widget.route.query));
      _syncTopBarActions(force: true);
    }
  }

  void _syncTopBarActions({bool force = false}) {
    final nav = _scope?.nav, entry = _wallEntry;
    if (nav == null || entry == null || !mounted) return;
    final count = evTvWallActiveFilterCount(_query);
    if (!force && _registeredLayerId == entry.id && _lastSyncedFilterCount == count) return;
    _registeredLayerId = entry.id;
    _lastSyncedFilterCount = count;
    final actions = <Widget>[
      EvTvWallTopBarFilterButton(
        key: const Key('ev_tv_wall_chrome_filter_button'), focusNode: _chromeFilterNode, filterCount: count,
        onPressed: () => _openPopover(_WallPopover.filter, opener: _chromeFilterNode, fromChrome: true), onActivity: _scope?.reportActivity,
      ),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _registeredLayerId == entry.id) nav.setTopBarActions(entry.id, actions, focusNodes: [_chromeFilterNode]);
    });
  }

  void _clearTopBarActions() {
    final id = _registeredLayerId;
    _registeredLayerId = null;
    if (id != null) _scope?.nav.clearTopBarActions(id);
  }

  ZoneTile? get _matchedZone {
    final s = _query.scope;
    if (s is! ZoneWallScope) return null;
    return _scope?.nav.zones.where((z) => z.id == s.zoneId).firstOrNull;
  }

  String get _resolvedTitle {
    final explicit = widget.route.title?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final zone = _matchedZone;
    if (zone != null) return zone.name;
    return switch (_query.scope) {
      FavoritesWallScope() => '收藏',
      ZoneWallScope(:final zoneId) => zoneId,
      FeatureWallScope(:final feature) => feature == HomeFeature.shortHighRated ? '100 分钟以内的高分电影' : '4K 杜比视界',
      GenreWallScope(:final genreId, :final name) => (name != null && name.trim().isNotEmpty) ? name.trim() : genreId,
      StudioWallScope(:final studioId, :final name) => (name != null && name.trim().isNotEmpty) ? name.trim() : studioId,
    };
  }

  String get _resolvedUnit => _matchedZone?.unit ?? '部';
  String _sortLabel() => _facets.sorts.where((o) => o.value == _query.sort).firstOrNull?.label ?? evTvWallSortLabel(_query.sort);

  List<({String key, String label, EvIconData icon, VoidCallback remove})> _appliedChips() {
    WallQuery without({bool watched = false, bool genre = false, bool years = false, bool tech = false}) => (
      scope: _query.scope, sort: _query.sort, sortOrder: _query.sortOrder,
      watched: watched ? WatchFilter.all : _query.watched, genreId: genre ? null : _query.genreId,
      years: years ? null : _query.years, technology: tech ? null : _query.technology,
    );
    return [
      if (_query.watched != WatchFilter.all) (
        key: 'watched', label: _facets.watched.where((o) => o.value == _query.watched).firstOrNull?.label ?? evTvWatchFilterLabel(_query.watched),
        icon: evTvWatchFilterIcon(_query.watched), remove: () => _applyQuery(without(watched: true)),
      ),
      if (_query.genreId != null) () {
        final label = _facets.genres.where((o) => o.value == _query.genreId).firstOrNull?.label ?? _query.genreId!;
        return (key: 'genre', label: label, icon: evTvWallGenreIcon(label), remove: () => _applyQuery(without(genre: true)));
      }(),
      if (_query.years != null) (
        key: 'years', label: _facets.years.where((o) => evTvSameYearRange(o.value, _query.years)).firstOrNull?.label ?? evTvYearRangeLabel(_query.years!),
        icon: EvIcons.calendar, remove: () => _applyQuery(without(years: true)),
      ),
      if (_query.technology != null) (
        key: 'technology', label: _facets.technologies.where((o) => o.value == _query.technology).firstOrNull?.label ?? evTvTechFilterLabel(_query.technology!),
        icon: evTvTechFilterIcon(_query.technology!), remove: () => _applyQuery(without(tech: true)),
      ),
    ];
  }

  void _syncHeaderCollapsed() {
    final next = _focusedRow > 0 && !_inHeader && _popover == _WallPopover.none;
    if (_headerCollapsed.value != next) _headerCollapsed.value = next;
  }

  MediaCard? _cardAt(int index) => _logic?.cardAt(index);

  void _onHoldScroll() {
    final hold = _scope?.holdScroll;
    if (!mounted || hold == null || hold.isFastScrolling || _deferArtwork.value) return;
    final settled = hold.settledStageItem;
    if (settled is MediaCard && _backdropCard.value?.id != settled.id) _backdropCard.value = settled;
  }

  Future<bool> _resolveQaMovieZoneIfNeeded(WallLogic logic, int gen) async {
    final run = EvTvQa.current.value;
    if (run == null || run.ended || !run.spec.visualOnly) return false;
    final id = run.launch.caseId;
    if (id != 'b04-wall-movie' && id != 'b05-wall-filter') return false;
    final q = logic.state.query;
    final scope = q.scope;
    if (scope is! ZoneWallScope || scope.zoneId != 'movie') return false;
    var zones = _scope?.nav.zones ?? const <ZoneTile>[];
    if (zones.isEmpty) {
      zones = await logic.loadZones();
      if (!mounted || gen != _qaGen || !identical(_logic, logic)) return false;
      if (zones.isNotEmpty) _scope?.nav.setZones(zones);
    }
    var resolvedId = run.launch.itemId?.trim();
    ZoneTile? target;
    if (resolvedId != null && resolvedId.isNotEmpty) {
      target = zones.where((z) => z.id == resolvedId).firstOrNull;
    } else if (zones.isNotEmpty) {
      target = zones.where((z) =>
        z.id.toLowerCase() == 'movie' ||
        z.name.contains('电影') ||
        z.name.toLowerCase().contains('movie'),
      ).firstOrNull ?? zones.first;
      resolvedId = target.id;
    }
    if (resolvedId != null && resolvedId.isNotEmpty && resolvedId != scope.zoneId) {
      final nextQuery = (
        scope: WallScope.zone(resolvedId),
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: q.watched,
        genreId: q.genreId,
        years: q.years,
        technology: q.technology,
      );
      final nav = _scope?.nav;
      if (nav != null && widget.route.zoneId != resolvedId && nav.stack.length > 1) {
        final nextRoute = EvTvWallRoute(
          nextQuery,
          zoneId: resolvedId,
          title: target?.name ?? widget.route.title,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _qaGen) return;
          nav.selectTopTab(nextRoute);
        });
        return true;
      }
      await logic.applyQuery(nextQuery);
      return true;
    }
    return false;
  }

  Future<void> _startReload({bool reuseFacets = false, bool focusGridAfter = true}) async {
    final logic = _logic;
    if (logic == null) return;
    final gen = ++_qaGen;
    _alphaSettleTimer?.cancel();
    _alphaSettleTimer = null;
    _deferArtwork.value = false;
    _focusGridAfterLoad = focusGridAfter;
    _focusedIdx = 0;
    _focusedRow = 0;
    _backdropCard.value = null;
    _lastInfo = null;
    _syncHeaderCollapsed();
    final replaced = await _resolveQaMovieZoneIfNeeded(logic, gen);
    if (replaced || !mounted || gen != _qaGen || !identical(_logic, logic)) return;
    await logic.reload(reuseFacets: reuseFacets);
  }

  void _retryFacets() => unawaited(_logic?.retryFacets());

  void _ensurePage(int index) {
    final logic = _logic;
    if (logic == null || index < 0 || index >= _total) return;
    final pIdx = index ~/ widget.pageSize;
    if (logic.state.pageErrors.containsKey(pIdx)) {
      if (pIdx == 0 && logic.state.pages.isEmpty) return;
      scheduleMicrotask(() {
        if (mounted && identical(_logic, logic) && logic.state.pageErrors.containsKey(pIdx)) {
          unawaited(logic.retryPage(pIdx));
        }
      });
      return;
    }
    logic.requestPage(pIdx);
  }

  void _ensureVisibleRowPages() {
    if (!_gridScroll.hasClients || !mounted || _total <= 0) return;
    final stride = _rowStride(EvTvScale.of(context));
    if (stride <= 0) return;
    final pos = _gridScroll.position;
    final firstRow = math.max(0, (pos.pixels / stride).floor() - 1);
    final lastRow = math.min(_rowCount - 1, ((pos.pixels + pos.viewportDimension) / stride).ceil() + 1);
    for (var r = firstRow; r <= lastRow; r++) {
      final start = r * EvTvWallPage.columns, end = math.min(start + EvTvWallPage.columns, _total);
      _ensurePage(start);
      if (end - 1 > start) _ensurePage(end - 1);
    }
  }

  String _letterForIndex(int index) {
    final letters = evTvWallLettersForOrder(descending: _query.effectiveSortOrder == WallSortOrder.descending);
    final letter = _logic?.letterForIndex(index) ?? '';
    if (letter.isNotEmpty && letters.contains(letter)) return letter;
    return letters.where(_letterOffsets.containsKey).firstOrNull ?? letters.first;
  }

  double _rowStride(EvTvScale scale) => scale.dp(_rowStrideDu);

  void _jumpScrollToRow(int row) {
    if (!_gridScroll.hasClients || !mounted) return;
    _gridScroll.jumpTo((row * _rowStride(EvTvScale.of(context))).clamp(0.0, _gridScroll.position.maxScrollExtent));
  }

  void _scrollRowIntoView(int row, {bool jump = false}) {
    if (!_gridScroll.hasClients || !mounted) return;
    final scale = EvTvScale.of(context), stride = _rowStride(scale), pos = _gridScroll.position;
    final top = row * stride, bottom = top + stride;
    double? target;
    if (row == 0) { target = 0.0; }
    else if (jump) { target = top.clamp(0.0, pos.maxScrollExtent); }
    else if (top < pos.pixels) { target = top.clamp(0.0, pos.maxScrollExtent); }
    else if (bottom > pos.pixels + pos.viewportDimension) { target = (bottom - pos.viewportDimension + scale.dp(24)).clamp(0.0, pos.maxScrollExtent); }
    if (target == null || (target - pos.pixels).abs() < 1.0) return;
    if (jump || (_scope?.holdScroll.isFastScrolling ?? false)) { _gridScroll.jumpTo(target); }
    else { unawaited(_gridScroll.animateTo(target, duration: EvDurations.normal, curve: EvCurves.out)); }
  }

  void _focusGridIndex(int index, {bool jumpScroll = false}) {
    if (_total <= 0 || !mounted) return;
    final target = math.max(0, math.min(_total - 1, index)), row = target ~/ EvTvWallPage.columns;
    _inHeader = false; _inAlphaBar = false; _focusedIdx = target; _focusedRow = row;
    _syncHeaderCollapsed();
    _ensurePage(target);
    if (_gridNodes.length > 120) {
      for (final k in _gridNodes.entries.where((e) => (e.key - target).abs() > 48 && !e.value.hasFocus).map((e) => e.key).toList()) {
        _gridNodes.remove(k)?.dispose();
      }
    }
    _scrollRowIntoView(row, jump: jumpScroll);
    final node = _gridNode(target);
    if (evTvFocusUsable(node)) { node.requestFocus(); return; }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollRowIntoView(row, jump: true);
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_gridNode(target))) _gridNode(target).requestFocus(); });
    });
  }

  void _onGridItemFocused(int index) {
    final row = index ~/ EvTvWallPage.columns, card = _cardAt(index), letter = _letterForIndex(index);
    _inHeader = false; _inAlphaBar = false; _focusedIdx = index; _focusedRow = row;
    _syncHeaderCollapsed();
    if (_activeLetter.value != letter) _activeLetter.value = letter;
    _ensurePage(index);
    _scrollRowIntoView(row);
    if (card != null) _scope?.holdScroll.reportStageCandidate(card);
  }

  void _focusHeaderOrApplied({bool preferApplied = true}) {
    _inHeader = true;
    _syncHeaderCollapsed();
    if (preferApplied) {
      final applied = _appliedChips();
      if (applied.isNotEmpty && _appliedNode(applied.first.key).canRequestFocus) { _appliedNode(applied.first.key).requestFocus(); return; }
    }
    if (_sortButtonNode.canRequestFocus) { _sortButtonNode.requestFocus(); } else { _scope?.requestTopBarFocus(); }
  }

  KeyEventResult _handleGridKey(int index, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == null) return KeyEventResult.ignored;
    final row = index ~/ EvTvWallPage.columns, col = index % EvTvWallPage.columns;
    if (a == EvTvAction.left) { if (col > 0) _focusGridIndex(index - 1); return KeyEventResult.handled; }
    if (a == EvTvAction.right) {
      if (col == EvTvWallPage.columns - 1 || index == _total - 1) {
        if (_showAlphaBar && (_alphaKey.currentState?.focusLetter(_activeLetter.value) ?? false)) _inAlphaBar = true;
      } else { _focusGridIndex(index + 1); }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up) { row > 0 ? _focusGridIndex(index - EvTvWallPage.columns) : _focusHeaderOrApplied(preferApplied: true); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { if (row + 1 < _rowCount) _focusGridIndex(math.min(index + EvTvWallPage.columns, _total - 1)); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleToolKey({required bool isSort, required KeyEvent event}) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.left) { if (!isSort && _sortButtonNode.canRequestFocus) _sortButtonNode.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right) { if (isSort && _filterButtonNode.canRequestFocus) _filterButtonNode.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.up) {
      if (_facetsError != null && _facetsRetryNode.canRequestFocus) { _facetsRetryNode.requestFocus(); } else { _scope?.requestTopBarFocus(); }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      final applied = _appliedChips();
      if (applied.isNotEmpty && _appliedNode(applied.first.key).canRequestFocus) { _appliedNode(applied.first.key).requestFocus(); }
      else if (_total > 0) { _focusGridIndex(_focusedIdx % EvTvWallPage.columns); }
      else if (_bodyScope.canRequestFocus) { _bodyScope.requestFocus(); }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleAppliedChipKey(int idx, List<({String key, String label, EvIconData icon, VoidCallback remove})> chips, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.left) { if (idx > 0) _appliedNode(chips[idx - 1].key).requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right) { if (idx + 1 < chips.length) _appliedNode(chips[idx + 1].key).requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.up) { if (_sortButtonNode.canRequestFocus) _sortButtonNode.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) {
      if (_total > 0) { _focusGridIndex(_focusedIdx % EvTvWallPage.columns); }
      else if (_bodyScope.canRequestFocus) { _bodyScope.requestFocus(); }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _settleAlphaJump() {
    _alphaSettleTimer?.cancel(); _alphaSettleTimer = null;
    if (!mounted) return;
    if (_deferArtwork.value) _deferArtwork.value = false;
    _ensureVisibleRowPages();
    final card = _cardAt(_focusedIdx);
    if (card != null) _scope?.holdScroll.reportStageCandidate(card);
  }

  void _pulseAlphaBubble() {
    if (!_showAlphaBubble.value) _showAlphaBubble.value = true;
    _bubbleIdleTimer?.cancel();
    _bubbleIdleTimer = Timer(const Duration(milliseconds: 1100), () {
      _bubbleIdleTimer = null;
      if (mounted && !_inAlphaBar && _showAlphaBubble.value) _showAlphaBubble.value = false;
    });
  }

  void _onAlphaLetterFocused(String letter) {
    _inAlphaBar = true;
    if (_activeLetter.value != letter) _activeLetter.value = letter;
    _pulseAlphaBubble();
    final targetRaw = _logic?.indexForLetter(letter);
    if (targetRaw == null) return;
    final target = math.max(0, math.min(math.max(0, _total - 1), targetRaw)), row = target ~/ EvTvWallPage.columns;
    if (!_deferArtwork.value) _deferArtwork.value = true;
    _alphaSettleTimer?.cancel();
    _alphaSettleTimer = Timer(_alphaSettleDelay, _settleAlphaJump);
    _focusedIdx = target; _focusedRow = row;
    _syncHeaderCollapsed();
    _jumpScrollToRow(row);
    _ensurePage(target);
  }

  void _openPopover(_WallPopover mode, {required FocusNode opener, bool fromChrome = false}) {
    if (_popover == mode && _popoverFromChrome == fromChrome) { _closePopover(restoreFocus: true); return; }
    _closePopover(restoreFocus: false);
    setState(() { _popover = mode; _popoverFromChrome = fromChrome; _syncHeaderCollapsed(); });
    _modalToken = _scope?.nav.openModal(openerFocus: opener, onClose: () => _closePopover(restoreFocus: false, fromNav: true));
  }

  void _closePopover({bool restoreFocus = true, bool fromNav = false}) {
    final token = _modalToken, wasFilter = _popover == _WallPopover.filter;
    _modalToken = null;
    if (_popover != _WallPopover.none && mounted) setState(() { _popover = _WallPopover.none; _popoverFromChrome = false; _syncHeaderCollapsed(); });
    final focusEmptyClear = restoreFocus && wasFilter && !_loading && _error == null && _total == 0 && hasActiveWallFilters(_query);
    if (!fromNav && token != null) _scope?.nav.closeModal(token: token, restoreFocus: restoreFocus && !focusEmptyClear);
    if (focusEmptyClear) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _bodyScope.canRequestFocus) _bodyScope.requestFocus(); });
  }

  void _applyQuery(WallQuery next, {bool keepPopoverOpen = false}) {
    final logic = _logic;
    if (logic == null || sameWallQuery(_query, next)) return;
    if (!keepPopoverOpen) _closePopover(restoreFocus: false);
    _alphaSettleTimer?.cancel();
    _alphaSettleTimer = null;
    _deferArtwork.value = false;
    _focusGridAfterLoad = !keepPopoverOpen;
    _focusedIdx = 0;
    _focusedRow = 0;
    _backdropCard.value = null;
    _lastInfo = null;
    _syncHeaderCollapsed();
    unawaited(logic.applyQuery(next));
    _syncTopBarActions(force: true);
  }

  void _selectSort(WallSort sort) {
    final logic = _logic;
    if (logic == null) return;
    final q = _query;
    if (sort == q.sort && !sort.supportsOrder) return;
    _alphaSettleTimer?.cancel();
    _alphaSettleTimer = null;
    _deferArtwork.value = false;
    _focusGridAfterLoad = false;
    _focusedIdx = 0;
    _focusedRow = 0;
    _backdropCard.value = null;
    _lastInfo = null;
    _syncHeaderCollapsed();
    unawaited(logic.selectSort(sort));
  }

  void _clearAllFilters({bool keepPopoverOpen = false}) {
    final logic = _logic;
    if (logic == null || !hasActiveWallFilters(_query)) return;
    if (!keepPopoverOpen) _closePopover(restoreFocus: false);
    _alphaSettleTimer?.cancel();
    _alphaSettleTimer = null;
    _deferArtwork.value = false;
    _focusGridAfterLoad = !keepPopoverOpen;
    _focusedIdx = 0;
    _focusedRow = 0;
    _backdropCard.value = null;
    _lastInfo = null;
    _syncHeaderCollapsed();
    unawaited(logic.resetFilters());
    _syncTopBarActions(force: true);
  }

  String _cardSubtitle(MediaCard card) {
    if (card.kind == MediaKind.collection && card.childCount != null) return '${card.childCount} 部';
    return [
      if (card.year != null) '${card.year}',
      if (_query.sort == WallSort.score && card.score != null && card.score! > 0) '★ ${card.score!.toStringAsFixed(1)}'
      else if (card.genres.isNotEmpty) card.genres.first,
    ].join(' · ');
  }

  @override
  void dispose() {
    if (identical(_activeInstance, this)) _activeInstance = null;
    EvTvQa.current.removeListener(_onQaRunChanged);
    _clearTopBarActions();
    _alphaSettleTimer?.cancel();
    _bubbleIdleTimer?.cancel();
    final token = _modalToken;
    _modalToken = null;
    _popover = _WallPopover.none;
    if (token != null) _scope?.nav.closeModal(token: token, restoreFocus: false);
    _scope?.holdScroll.removeListener(_onHoldScroll);
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _gridScroll.dispose(); _bodyScope.dispose(); _sortButtonNode.dispose(); _filterButtonNode.dispose();
    _chromeFilterNode.dispose(); _facetsRetryNode.dispose(); _shellVersion.dispose(); _backdropCard.dispose(); _activeLetter.dispose();
    _headerCollapsed.dispose(); _deferArtwork.dispose(); _showAlphaBubble.dispose();
    for (final n in _appliedNodes.values) { n.dispose(); }
    for (final n in _pageNotifiers.values) { n.dispose(); }
    for (final n in _gridNodes.values) { n.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    return ListenableBuilder(
      listenable: _shellVersion,
      builder: (context, _) {
        final applied = _appliedChips(), filterCount = activeWallFilterCount(_query), gridBleed = scale.dp(24);
        final headerTopDu = _facetsError != null ? 182.0 : 124.0;
        final gridTopExpandedDu = headerTopDu + (applied.isNotEmpty ? 142.0 : 84.0);
        final gridTopCollapsedDu = _facetsError != null ? 160.0 : 100.0;
        final countText = _loading ? '加载中…' : (_blockingError != null ? '' : '$_total $_resolvedUnit');
        final bodyWidget = EvTvArtworkGate(deferred: _deferArtwork, child: FocusScope(node: _bodyScope, child: _buildBody(theme, tokens, scale, scope, gridBleed)));

        return ColoredBox(
          key: const Key('ev_tv_wall_page'), color: theme.bg,
          child: Stack(fit: StackFit.expand, children: [
            Positioned.fill(key: const ValueKey('ev_tv_wall_backdrop_pos'), child: RepaintBoundary(child: IgnorePointer(child: ValueListenableBuilder<MediaCard?>(
              valueListenable: _backdropCard,
              builder: (_, bgCard, _) {
                if (bgCard == null) return const SizedBox.shrink();
                return Stack(fit: StackFit.expand, children: [
                  AnimatedSwitcher(
                    duration: EvDurations.crossfade, switchInCurve: EvCurves.soft, switchOutCurve: EvCurves.soft,
                    child: ClipRect(key: ValueKey('ev_tv_wall_bg_${bgCard.id}'), child: Transform.scale(scale: 1.08,
                        child: EvTvArtwork(plan: evTvBackdropPlan(bgCard, fallbackPoster: true), physicalWidthOverride: 64, overrideFit: BoxFit.cover, showFallbackTitle: false))),
                  ),
                  ColoredBox(color: theme.bg.withValues(alpha: theme.isPaper ? 0.88 : 0.80)),
                ]);
              },
            )))),
            if (_facetsError != null)
              Positioned(key: const ValueKey('ev_tv_wall_facets_banner_pos'), left: scale.safeHorizontal, right: scale.dp(104), top: scale.dp(112), child: _buildFacetsBanner(theme, tokens, scale, scope)),
            ValueListenableBuilder<bool>(
              valueListenable: _headerCollapsed,
              builder: (_, collapsed, _) => AnimatedPositioned(
                key: const Key('ev_tv_wall_header_pos'), duration: EvDurations.medium, curve: EvCurves.out,
                left: scale.safeHorizontal, right: scale.dp(104), top: scale.dp(collapsed ? headerTopDu - 64 : headerTopDu),
                child: IgnorePointer(ignoring: collapsed, child: ExcludeFocus(excluding: collapsed, child: EvTvVisibilityFade(
                  key: const Key('ev_tv_wall_header_opacity'), duration: EvDurations.medium, curve: EvCurves.out, visible: !collapsed,
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                        Flexible(child: Text(_resolvedTitle, key: const Key('ev_tv_wall_title'), maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: theme.displayStyle(scale.display(64), color: theme.ink, height: 1.0))),
                        if (countText.isNotEmpty) ...[
                          SizedBox(width: scale.dp(20)),
                          Text(countText, key: const Key('ev_tv_wall_count'), maxLines: 1, softWrap: false,
                              style: theme.bodyStyle(scale.type.label, color: theme.ink3, height: 1.0).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                        ],
                      ])),
                      SizedBox(width: scale.dp(20)),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        EvTvWallSortButton(
                          key: const Key('ev_tv_wall_sort_button'), focusNode: _sortButtonNode, sort: _query.sort, sortOrder: _query.effectiveSortOrder,
                          label: _sortLabel(), open: _popover == _WallPopover.sort,
                          onPressed: () => _openPopover(_WallPopover.sort, opener: _sortButtonNode),
                          onKeyEvent: (_, e) => _handleToolKey(isSort: true, event: e), onActivity: scope.reportActivity,
                        ),
                        SizedBox(width: scale.dp(12)),
                        EvTvWallFilterButton(
                          key: const Key('ev_tv_wall_filter_button'), focusNode: _filterButtonNode, filterCount: filterCount,
                          open: _popover == _WallPopover.filter && !_popoverFromChrome,
                          onPressed: () => _openPopover(_WallPopover.filter, opener: _filterButtonNode),
                          onKeyEvent: (_, e) => _handleToolKey(isSort: false, event: e), onActivity: scope.reportActivity,
                        ),
                      ]),
                    ]),
                    if (applied.isNotEmpty) ...[
                      SizedBox(height: scale.dp(16)),
                      SingleChildScrollView(
                        key: const Key('ev_tv_wall_applied_bar'), scrollDirection: Axis.horizontal, clipBehavior: Clip.none, physics: const NeverScrollableScrollPhysics(),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          for (var i = 0; i < applied.length; i++) ...[
                            if (i > 0) SizedBox(width: scale.dp(10)),
                            EvTvWallAppliedChip(
                              key: Key('ev_tv_wall_applied_${applied[i].key}'), focusNode: _appliedNode(applied[i].key),
                              icon: applied[i].icon, label: applied[i].label, onRemove: applied[i].remove,
                              onKeyEvent: (_, e) => _handleAppliedChipKey(i, applied, e), onActivity: scope.reportActivity,
                            ),
                          ],
                        ]),
                      ),
                    ],
                  ]),
                ))),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _headerCollapsed,
              child: ClipRect(key: const Key('ev_tv_wall_grid_clip'), child: bodyWidget),
              builder: (_, collapsed, gridChild) => AnimatedPositioned(
                key: const Key('ev_tv_wall_grid_pos'), duration: EvDurations.medium, curve: EvCurves.out,
                left: scale.safeHorizontal - gridBleed, right: scale.dp(104) - gridBleed,
                top: scale.dp(collapsed ? gridTopCollapsedDu : gridTopExpandedDu), bottom: 0, child: gridChild!,
              ),
            ),
            if (_showAlphaBar)
              Positioned(
                key: const ValueKey('ev_tv_wall_alpha_bar_pos'),
                right: scale.dp(24), top: scale.dp(108), bottom: scale.dp(24),
                child: Center(child: RepaintBoundary(child: ValueListenableBuilder<String>(
                  valueListenable: _activeLetter,
                  builder: (_, activeLetter, _) => ValueListenableBuilder<bool>(
                    valueListenable: _showAlphaBubble,
                    builder: (_, showBubble, _) => EvTvWallAlphaBar(
                      key: _alphaKey, letterOffsets: _letterOffsets, activeLetter: activeLetter,
                      descending: _query.effectiveSortOrder == WallSortOrder.descending, showBubble: showBubble,
                      onActivity: scope.reportActivity, onLetterFocused: _onAlphaLetterFocused,
                      onExitLeft: () { _inAlphaBar = false; _showAlphaBubble.value = false; _settleAlphaJump(); _focusGridIndex(_focusedIdx, jumpScroll: true); },
                    ),
                  ),
                ))),
              ),
            if (_popover != _WallPopover.none) ...[
              Positioned.fill(
                key: const ValueKey('ev_tv_wall_popover_scrim_pos'),
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _closePopover(restoreFocus: true), child: ColoredBox(color: tokens.scrim)),
              ),
              if (_popover == _WallPopover.sort)
                Positioned(
                  key: const ValueKey('ev_tv_wall_sort_popover_pos'),
                  right: scale.dp(104), top: scale.dp(headerTopDu + 72),
                  child: EvTvWallSortPopover(
                    currentSort: _query.sort, currentOrder: _query.effectiveSortOrder, options: _facets.sorts,
                    onSelectSort: _selectSort, onDismiss: () => _closePopover(restoreFocus: true), onActivity: scope.reportActivity,
                  ),
                ),
              if (_popover == _WallPopover.filter)
                Positioned(
                  key: const ValueKey('ev_tv_wall_filter_popover_pos'),
                  right: scale.dp(104), top: scale.dp(_popoverFromChrome ? 116 : headerTopDu + 72),
                  child: EvTvWallFilterPopover(
                    query: _query, facets: _facets, total: _total, unit: _resolvedUnit, loading: _loading,
                    onQueryChanged: (next) => _applyQuery(next, keepPopoverOpen: true),
                    onClearFilters: () => _clearAllFilters(keepPopoverOpen: true),
                    onDismiss: () => _closePopover(restoreFocus: true), onActivity: scope.reportActivity,
                  ),
                ),
            ],
          ]),
        );
      },
    );
  }

  Widget _buildFacetsBanner(EvTheme theme, EvTvTokens tokens, EvTvScale scale, EvTvScope scope) => EvTvGlass(
    key: const Key('ev_tv_wall_facets_banner'), solid: true, borderRadius: BorderRadius.circular(scale.dp(16)),
    padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(10)),
    child: Row(children: [
      EvIcon(EvIcons.warn, size: scale.type.icon(scale.type.body), color: evTvWarnColor(theme)),
      SizedBox(width: scale.dp(12)),
      Expanded(child: Text(_facetsError!, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.body, color: tokens.ink, height: 1.1))),
      SizedBox(width: scale.dp(16)),
      EvTvPill(
        key: const Key('ev_tv_wall_facets_retry'), label: '重试', icon: EvIcons.refresh, focusNode: _facetsRetryNode,
        minHeightDu: 46, horizontalPaddingDu: 18, onActivity: scope.reportActivity, onPressed: _retryFacets,
        onKeyEvent: (_, e) {
          final a = EvTvGamepadMapper.resolveEvent(e);
          if (a == EvTvAction.up) { scope.requestTopBarFocus(); return KeyEventResult.handled; }
          if (a == EvTvAction.down) { if (_sortButtonNode.canRequestFocus) _sortButtonNode.requestFocus(); return KeyEventResult.handled; }
          return KeyEventResult.ignored;
        },
      ),
    ]),
  );

  Widget _upToHeaderOrTopBar(Widget child, {required bool goDirectlyToTopBar}) => Focus(
    skipTraversal: true,
    onKeyEvent: (_, e) {
      if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.up) {
        goDirectlyToTopBar ? _scope?.requestTopBarFocus() : _focusHeaderOrApplied(preferApplied: true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: child,
  );

  Widget _buildBody(EvTheme theme, EvTvTokens tokens, EvTvScale scale, EvTvScope scope, double bleed) {
    if (_loading) return _buildSkeletonGrid(theme, scale, bleed);
    if (_blockingError != null) {
      final isWallError = _error != null;
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: bleed),
        child: _upToHeaderOrTopBar(
          EvTvStateBlock.error(
            key: const Key('ev_tv_wall_error'),
            failure: _blockingError!,
            title: '加载海报墙失败',
            retryLabel: '重试',
            autofocusPrimary: _popover == _WallPopover.none,
            onRetry: () => isWallError ? unawaited(_startReload(reuseFacets: false)) : unawaited(_logic?.retryPage(0)),
          ),
          goDirectlyToTopBar: true,
        ),
      );
    }
    if (_total <= 0) {
      final filtered = hasActiveWallFilters(_query);
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: bleed),
        child: _upToHeaderOrTopBar(
          EvTvStateBlock.empty(
            key: Key(filtered ? 'ev_tv_wall_empty_filtered' : 'ev_tv_wall_empty_library'),
            title: filtered ? '没有符合条件的$_resolvedTitle' : '$_resolvedTitle暂时没有内容',
            description: filtered ? '试试放宽筛选条件，或清除全部筛选查看完整片库' : '向片库添加影片后会在这里展示',
            autofocusPrimary: _popover == _WallPopover.none,
            action: EvTvStateAction(
              key: Key(filtered ? 'ev_tv_wall_clear_all_filters' : 'ev_tv_wall_reload_empty'),
              label: filtered ? '清除全部筛选' : '重新加载', icon: filtered ? EvIcons.retry : EvIcons.refresh,
              onPressed: filtered ? _clearAllFilters : () => unawaited(_startReload(reuseFacets: false)),
            ),
          ),
          goDirectlyToTopBar: false,
        ),
      );
    }

    final stride = _rowStride(scale), cardW = scale.dp(_cardWidthDu), cardH = scale.dp(_cardHeightDu), gapX = scale.dp(_cardGapXDu);
    return Stack(fit: StackFit.expand, children: [
      ListView.builder(
        key: const Key('ev_tv_wall_grid'), controller: _gridScroll, clipBehavior: Clip.none, physics: const NeverScrollableScrollPhysics(),
        scrollCacheExtent: ScrollCacheExtent.pixels(stride), padding: EdgeInsets.fromLTRB(bleed, scale.dp(34), bleed, scale.dp(120)),
        itemExtent: stride, itemCount: _rowCount,
        itemBuilder: (_, rowIdx) {
          final start = rowIdx * EvTvWallPage.columns, end = math.min(start + EvTvWallPage.columns, _total);
          if (!_deferArtwork.value) { _ensurePage(start); if (end - 1 > start) _ensurePage(end - 1); }
          return Align(alignment: Alignment.topLeft, child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var idx = start; idx < end; idx++) ...[if (idx > start) SizedBox(width: gapX), _buildCell(theme, tokens, scale, scope, idx, cardW, cardH)],
          ]));
        },
      ),
      ValueListenableBuilder<bool>(
        valueListenable: _headerCollapsed,
        builder: (_, collapsed, _) => collapsed
            ? Positioned(
                key: const Key('ev_tv_wall_grid_top_fade'), left: 0, right: 0, top: 0, height: scale.dp(28),
                child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0.0, 0.65, 1.0],
                  colors: [theme.bg, theme.bg.withValues(alpha: 0.45), theme.bg.withValues(alpha: 0.0)],
                )))),
              )
            : const SizedBox.shrink(),
      ),
    ]);
  }

  Widget _buildSkeletonGrid(EvTheme theme, EvTvScale scale, double bleed) {
    final cardW = scale.dp(_cardWidthDu), cardH = scale.dp(_cardHeightDu), gapX = scale.dp(_cardGapXDu);
    final fill = theme.isPaper ? const Color(0xFFE7E4DA) : theme.fill;
    return Padding(
      key: const Key('ev_tv_wall_skeleton'), padding: EdgeInsets.fromLTRB(bleed, scale.dp(34), bleed, 0),
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var r = 0; r < 2; r++) ...[
            if (r > 0) SizedBox(height: scale.dp(32)),
            Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var c = 0; c < EvTvWallPage.columns; c++) ...[
                if (c > 0) SizedBox(width: gapX),
                SizedBox(width: cardW, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(width: cardW, height: cardH, decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(scale.dp(14)))),
                  SizedBox(height: scale.dp(12)),
                  Container(width: cardW * 0.72, height: scale.dp(22), decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(scale.dp(6)))),
                  SizedBox(height: scale.dp(8)),
                  Container(width: cardW * 0.48, height: scale.dp(18), decoration: BoxDecoration(color: fill.withValues(alpha: fill.a * 0.7), borderRadius: BorderRadius.circular(scale.dp(6)))),
                ])),
              ],
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _buildCell(EvTheme theme, EvTvTokens tokens, EvTvScale scale, EvTvScope scope, int index, double w, double h) {
    final pIdx = index ~/ widget.pageSize, local = index % widget.pageSize, node = _gridNode(index);
    return ValueListenableBuilder<List<MediaCard>?>(
      valueListenable: _pageNotifier(pIdx),
      builder: (_, page, _) {
        final card = (page == null || local >= page.length) ? null : page[local];
        if (card == null) {
          return EvTvFocusable(
            key: Key('ev_tv_wall_card_$index'), kind: EvTvFocusKind.card, focusNode: node, onActivity: scope.reportActivity,
            onFocusChange: (f) { if (f) _onGridItemFocused(index); }, onKeyEvent: (_, e) => _handleGridKey(index, e),
            builder: (_, focused) => Container(width: w, height: h, decoration: BoxDecoration(
              color: theme.cardBg, borderRadius: BorderRadius.circular(scale.dp(14)), boxShadow: focused ? tokens.focusRing(scale) : null,
            )),
          );
        }
        final poster = card.art.poster.fallbackTitle.isNotEmpty
            ? card.art.poster
            : ArtworkPlan(layers: card.art.poster.layers, fallbackColor: card.art.poster.fallbackColor, fallbackTitle: card.title, stack: card.art.poster.stack);
        return EvTvCard.poster(
          key: Key('ev_tv_wall_card_$index'), artwork: poster, title: card.title, subtitle: _cardSubtitle(card),
          designWidth: _cardWidthDu, designHeight: _cardHeightDu, watched: card.played == true, fadeInArtwork: false,
          focusNode: node, onActivity: scope.reportActivity, onFocusChange: (f) { if (f) _onGridItemFocused(index); },
          onKeyEvent: (_, e) => _handleGridKey(index, e), onSelect: () => scope.nav.openCard(card),
          onPlay: () {
            final opener = scope.services.openPlayer;
            if (opener != null && (card.kind == MediaKind.movie || card.kind == MediaKind.episode)) {
              unawaited(opener(context, PlayTarget(itemId: card.id), art: card.art));
            } else { scope.nav.openCard(card); }
          },
        );
      },
    );
  }
}
