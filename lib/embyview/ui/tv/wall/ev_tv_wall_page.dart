import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/wall/ev_tv_wall_alpha.dart';
import 'package:moonfin/embyview/ui/tv/wall/ev_tv_wall_filter.dart';

/// TV Partition Wall page aligning with `.spec/mockups/tv.html` (`V.wall`).
class EvTvWallPage extends StatefulWidget {
  const EvTvWallPage({super.key, required this.route, this.pageSize = 48, this.maxCachedPages = 12});
  static const int columns = 8;
  final EvTvWallRoute route;
  final int pageSize, maxCachedPages;

  @override
  State<EvTvWallPage> createState() => _EvTvWallPageState();
}

enum _WallOverlayMode { none, filterMenu, voice }

class _EvTvWallPageState extends State<EvTvWallPage> {
  static const Duration _alphaSettleDelay = Duration(milliseconds: 600);

  final ScrollController _gridScroll = ScrollController();
  final GlobalKey<EvTvWallAlphaBarState> _alphaKey = GlobalKey<EvTvWallAlphaBarState>();
  final FocusScopeNode _bodyScope = FocusScopeNode(debugLabel: 'ev_tv_wall_body_scope');
  final List<FocusNode> _chipNodes = List.generate(6, (i) => FocusNode(debugLabel: 'ev_tv_wall_chip_$i'));
  final Map<int, FocusNode> _gridNodes = {};
  final LinkedHashMap<int, List<MediaCard>> _pages = LinkedHashMap();
  final Map<int, ValueNotifier<List<MediaCard>?>> _pageNotifiers = {};
  final Set<int> _inFlight = {};

  final ValueNotifier<MediaCard?> _focusedCard = ValueNotifier<MediaCard?>(null);
  final ValueNotifier<MediaCard?> _backdropCard = ValueNotifier<MediaCard?>(null);
  final ValueNotifier<String> _activeLetter = ValueNotifier<String>('A');
  final ValueNotifier<bool> _headerCollapsed = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _deferArtwork = ValueNotifier<bool>(false);

  EvTvScope? _scope;
  String? _boundSessionId;
  EmbyViewData? _boundData;
  late WallQuery _query;
  WallListing? _listing;
  WallFacets _facets = const WallFacets();
  bool _loading = true, _inFilterBar = false, _inAlphaBar = false;
  Object? _error;
  int _gen = 0, _focusedIdx = 0, _focusedRow = 0, _lastChip = 0;
  String? _pendingAlphaJump, _voiceBanner;
  _WallOverlayMode _overlay = _WallOverlayMode.none;
  EvTvWallFilterKind? _openFilter;
  Object? _modalToken;
  Timer? _alphaSettleTimer;

  int get _total => _listing?.info.total ?? 0;
  int get _rowCount => (_total + EvTvWallPage.columns - 1) ~/ EvTvWallPage.columns;
  Map<String, int> get _letterOffsets => _listing?.info.letterOffsets ?? const {};

  FocusNode _gridNode(int i) => _gridNodes.putIfAbsent(i, () => FocusNode(debugLabel: 'ev_tv_wall_item_$i'));

  ValueNotifier<List<MediaCard>?> _pageNotifier(int pIdx) =>
      _pageNotifiers.putIfAbsent(pIdx, () => ValueNotifier<List<MediaCard>?>(_pages[pIdx]));

  void _syncHeaderCollapsed() {
    final next = _focusedRow > 0 && !_inFilterBar;
    if (_headerCollapsed.value != next) _headerCollapsed.value = next;
  }

  MediaCard? _cardAt(int index) {
    if (index < 0 || index >= _total) return null;
    final list = _pages[index ~/ widget.pageSize], local = index % widget.pageSize;
    return (list == null || local >= list.length) ? null : list[local];
  }

  @override void initState() { super.initState(); _query = widget.route.query; }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context), first = _scope == null;
    final changed = _boundSessionId != scope.services.sessionId || !identical(_boundData, scope.services.data);
    if (!identical(_scope?.holdScroll, scope.holdScroll)) {
      _scope?.holdScroll.removeListener(_onHoldScroll);
      scope.holdScroll.addListener(_onHoldScroll);
    }
    _scope = scope;
    if (first || changed) { _boundSessionId = scope.services.sessionId; _boundData = scope.services.data; unawaited(_reloadAll(refreshFacets: true)); }
  }

  @override
  void didUpdateWidget(EvTvWallPage old) {
    super.didUpdateWidget(old);
    if (!evTvSameWallQuery(old.route.query, widget.route.query)) {
      _query = widget.route.query; _voiceBanner = null; unawaited(_reloadAll(refreshFacets: true));
    }
  }

  void _onHoldScroll() {
    final hold = _scope?.holdScroll;
    if (!mounted || hold == null || hold.isFastScrolling || _deferArtwork.value) return;
    final settled = hold.settledStageItem;
    if (settled is MediaCard && _backdropCard.value?.id != settled.id && settled.id == _focusedCard.value?.id) {
      _backdropCard.value = settled;
    }
  }

  void _clearPageCache() {
    _pages.clear();
    _inFlight.clear();
    for (final n in _pageNotifiers.values) { n.value = null; }
  }

  Future<void> _reloadAll({bool refreshFacets = false, bool focusGridAfter = true}) async {
    final data = _scope?.services.data;
    if (data == null) { if (mounted) setState(() { _loading = false; _listing = null; _error = null; }); return; }
    final gen = ++_gen;
    _alphaSettleTimer?.cancel();
    _alphaSettleTimer = null;
    _deferArtwork.value = false;
    _clearPageCache();
    setState(() {
      _loading = true; _error = null;
      if (_pendingAlphaJump == null) { _focusedIdx = 0; _focusedRow = 0; _focusedCard.value = null; _syncHeaderCollapsed(); }
    });
    try {
      final listFut = data.openWall(_query);
      final facFut = refreshFacets ? data.wallFacets(_query).catchError((Object _) => _facets) : null;
      final listing = await listFut;
      final facets = facFut != null ? await facFut : _facets;
      if (!mounted || gen != _gen) return;
      _listing = listing; _facets = facets;

      var initIdx = 0;
      final jumpLetter = _pendingAlphaJump;
      _pendingAlphaJump = null;
      if (jumpLetter != null && listing.info.letterOffsets.containsKey(jumpLetter)) {
        initIdx = math.max(0, math.min(math.max(0, listing.info.total - 1), listing.info.letterOffsets[jumpLetter]!));
      }
      if (listing.info.total > 0) {
        final pIdx = initIdx ~/ widget.pageSize;
        final page = await listing.page(offset: pIdx * widget.pageSize, limit: widget.pageSize);
        if (!mounted || gen != _gen) return;
        _storePage(pIdx, page.items);
      }
      final initCard = _cardAt(initIdx);
      _focusedIdx = initIdx;
      _focusedRow = initIdx ~/ EvTvWallPage.columns;
      _focusedCard.value = initCard;
      _backdropCard.value = initCard;
      _activeLetter.value = jumpLetter ?? _letterForIndex(initIdx);
      _syncHeaderCollapsed();
      setState(() { _loading = false; _error = null; });
      if (initCard != null) _scope?.holdScroll.reportStageCandidate(initCard, immediate: true);
      if (listing.info.total > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _gen) return;
          if (jumpLetter != null) {
            _jumpScrollToRow(_focusedRow);
            if (_inAlphaBar) {
              final alpha = _alphaKey.currentState;
              if (alpha != null) {
                alpha.focusLetter(jumpLetter);
              } else {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && gen == _gen && _inAlphaBar) _alphaKey.currentState?.focusLetter(jumpLetter);
                });
              }
            }
          } else if (focusGridAfter && !_inAlphaBar && !_inFilterBar) {
            _focusGridIndex(initIdx);
          }
        });
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && gen == _gen && _bodyScope.canRequestFocus) _bodyScope.requestFocus();
        });
      }
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() { _loading = false; _error = e; _listing = null; });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && gen == _gen && _bodyScope.canRequestFocus) _bodyScope.requestFocus();
      });
    }
  }

  void _storePage(int pIdx, List<MediaCard> items) {
    _pages..remove(pIdx)..[pIdx] = items;
    _pageNotifiers[pIdx]?.value = items;
    final focusP = _focusedIdx ~/ widget.pageSize;
    while (_pages.length > widget.maxCachedPages) {
      final evicted = _pages.keys.firstWhere((k) => k != focusP, orElse: () => _pages.keys.first);
      _pages.remove(evicted);
      _pageNotifiers[evicted]?.value = null;
    }
  }

  void _ensurePage(int index) {
    if (index < 0 || index >= _total || _listing == null) return;
    final pIdx = index ~/ widget.pageSize;
    if (_pages.containsKey(pIdx) || _inFlight.contains(pIdx)) return;
    _inFlight.add(pIdx);
    final gen = _gen, listing = _listing!;
    unawaited(listing.page(offset: pIdx * widget.pageSize, limit: widget.pageSize).then((page) {
      _inFlight.remove(pIdx);
      if (!mounted || gen != _gen) return;
      _storePage(pIdx, page.items);
      final updated = _cardAt(_focusedIdx);
      if (updated != null && updated.id != _focusedCard.value?.id) {
        _focusedCard.value = updated;
        _scope?.holdScroll.reportStageCandidate(updated);
      }
    }).catchError((Object _) { _inFlight.remove(pIdx); }));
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
    final offsets = _letterOffsets;
    if (offsets.isEmpty) return kEvTvWallLetters.first;
    var best = kEvTvWallLetters.first, bestOff = -1;
    for (final e in offsets.entries) {
      if (e.value <= index && e.value >= bestOff && kEvTvWallLetters.contains(e.key)) { best = e.key; bestOff = e.value; }
    }
    return best;
  }

  double _rowStride(EvTvScale scale) => scale.dp(255 + 36);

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
    _inFilterBar = false;
    _inAlphaBar = false;
    _focusedIdx = target;
    _focusedRow = row;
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
    _inFilterBar = false;
    _inAlphaBar = false;
    _focusedIdx = index;
    _focusedRow = row;
    _syncHeaderCollapsed();
    if (_activeLetter.value != letter) _activeLetter.value = letter;
    if (card != null && _focusedCard.value?.id != card.id) _focusedCard.value = card;
    _ensurePage(index);
    _scrollRowIntoView(row);
    if (card != null) _scope?.holdScroll.reportStageCandidate(card);
  }

  KeyEventResult _handleGridKey(int index, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == null) return KeyEventResult.ignored;
    final row = index ~/ EvTvWallPage.columns, col = index % EvTvWallPage.columns;
    if (a == EvTvAction.left) { if (col > 0) _focusGridIndex(index - 1); return KeyEventResult.handled; }
    if (a == EvTvAction.right) {
      if (col == EvTvWallPage.columns - 1 || index == _total - 1) {
        _inAlphaBar = true;
        _alphaKey.currentState?.focusLetter(_activeLetter.value);
      } else { _focusGridIndex(index + 1); }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up) {
      if (row > 0) { _focusGridIndex(index - EvTvWallPage.columns); }
      else {
        _inFilterBar = true;
        _syncHeaderCollapsed();
        final c = _chipNodes[_lastChip.clamp(0, _chipNodes.length - 1)];
        if (c.canRequestFocus) c.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) { if (row + 1 < _rowCount) _focusGridIndex(math.min(index + EvTvWallPage.columns, _total - 1)); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  void _settleAlphaJump() {
    _alphaSettleTimer?.cancel();
    _alphaSettleTimer = null;
    if (!mounted) return;
    if (_deferArtwork.value) _deferArtwork.value = false;
    _ensureVisibleRowPages();
    final card = _cardAt(_focusedIdx);
    if (card != null) {
      if (_focusedCard.value?.id != card.id) _focusedCard.value = card;
      _scope?.holdScroll.reportStageCandidate(card);
    }
  }

  void _onAlphaLetterFocused(String letter) {
    _inAlphaBar = true;
    if (_activeLetter.value != letter) _activeLetter.value = letter;
    final offsets = _letterOffsets;
    if (offsets.containsKey(letter)) {
      final target = math.max(0, math.min(math.max(0, _total - 1), offsets[letter]!)), row = target ~/ EvTvWallPage.columns;
      // Defer artwork decodes during A-Z jumping: position immediately, load visible rows once settled.
      if (!_deferArtwork.value) _deferArtwork.value = true;
      _alphaSettleTimer?.cancel();
      _alphaSettleTimer = Timer(_alphaSettleDelay, _settleAlphaJump);
      _focusedIdx = target;
      _focusedRow = row;
      _syncHeaderCollapsed();
      _jumpScrollToRow(row);
      _ensurePage(target);
      final card = _cardAt(target);
      if (card != null) {
        _focusedCard.value = card;
      }
    } else if (offsets.isEmpty && _query.sort != WallSort.title) {
      _pendingAlphaJump = letter;
      _query = (scope: _query.scope, sort: WallSort.title, sortOrder: null, watched: _query.watched, genreId: _query.genreId, years: _query.years, technology: _query.technology);
      unawaited(_reloadAll(refreshFacets: false, focusGridAfter: false));
    }
  }

  void _openOverlay(_WallOverlayMode mode, int chipIdx, {EvTvWallFilterKind? filter}) {
    _lastChip = chipIdx;
    _closeOverlay(restoreFocus: false);
    setState(() { _overlay = mode; _openFilter = filter; });
    _modalToken = _scope?.nav.openModal(openerFocus: _chipNodes[chipIdx], onClose: () => _closeOverlay(restoreFocus: false, fromNav: true));
  }

  void _closeOverlay({bool restoreFocus = true, bool fromNav = false}) {
    final token = _modalToken; _modalToken = null;
    if (_overlay != _WallOverlayMode.none && mounted) setState(() { _overlay = _WallOverlayMode.none; _openFilter = null; });
    if (!fromNav && token != null) _scope?.nav.closeModal(token: token, restoreFocus: restoreFocus);
  }

  void _applyQuery(WallQuery next, {String? banner}) {
    _closeOverlay(restoreFocus: false); _query = next; _voiceBanner = banner; _inFilterBar = false;
    _syncHeaderCollapsed();
    unawaited(_reloadAll(refreshFacets: true));
  }

  void _handleVoiceSubmitted(String text) {
    _closeOverlay(restoreFocus: false);
    final parsed = parseVoiceWallFilter(text, _facets);
    if (parsed.hasStructuredFilter) {
      _applyQuery((
        scope: _query.scope, sort: parsed.sort ?? _query.sort, sortOrder: parsed.sort != null ? null : _query.sortOrder, watched: parsed.watched ?? _query.watched,
        genreId: parsed.genreId ?? _query.genreId, years: parsed.years ?? _query.years, technology: parsed.technology ?? _query.technology,
      ), banner: parsed.matchedLabels.join(' · '));
    } else if (parsed.fallbackKeyword != null) {
      _scope?.nav.push(EvTvSearchRoute(zoneId: widget.route.zoneId, initialQuery: parsed.fallbackKeyword));
    }
  }

  List<EvTvWallFilterOption> _optionsFor(EvTvWallFilterKind kind) {
    WallQuery withQ({WallSort? sort, WatchFilter? watched, Object? genreId = _keep, Object? years = _keep, Object? tech = _keep}) => (
      scope: _query.scope, sort: sort ?? _query.sort, sortOrder: sort != null ? null : _query.sortOrder, watched: watched ?? _query.watched,
      genreId: identical(genreId, _keep) ? _query.genreId : genreId as String?,
      years: identical(years, _keep) ? _query.years : years as YearRange?,
      technology: identical(tech, _keep) ? _query.technology : tech as TechFilter?,
    );
    return switch (kind) {
      EvTvWallFilterKind.sort => [
        for (final o in _facets.sorts.isNotEmpty ? _facets.sorts : [for (final s in WallSort.values) FacetOption(value: s, label: evTvWallSortLabel(s))])
          EvTvWallFilterOption(label: o.label, count: o.count, selected: _query.sort == o.value, onSelect: () => _applyQuery(withQ(sort: o.value))),
      ],
      EvTvWallFilterKind.genre => [
        EvTvWallFilterOption(label: '全部', selected: _query.genreId == null, onSelect: () => _applyQuery(withQ(genreId: null))),
        for (final o in _facets.genres)
          EvTvWallFilterOption(label: o.label, count: o.count, selected: _query.genreId == o.value, onSelect: () => _applyQuery(withQ(genreId: o.value))),
      ],
      EvTvWallFilterKind.year => [
        EvTvWallFilterOption(label: '全部', selected: _query.years == null, onSelect: () => _applyQuery(withQ(years: null))),
        for (final o in _facets.years)
          EvTvWallFilterOption(label: o.label, count: o.count, selected: evTvSameYearRange(_query.years, o.value), onSelect: () => _applyQuery(withQ(years: o.value))),
      ],
      EvTvWallFilterKind.watched => [
        for (final o in _facets.watched.isNotEmpty ? _facets.watched : [for (final w in WatchFilter.values) FacetOption(value: w, label: evTvWatchFilterLabel(w))])
          EvTvWallFilterOption(label: o.label, count: o.count, selected: _query.watched == o.value, onSelect: () => _applyQuery(withQ(watched: o.value))),
      ],
      EvTvWallFilterKind.technology => [
        EvTvWallFilterOption(label: '全部', selected: _query.technology == null, onSelect: () => _applyQuery(withQ(tech: null))),
        for (final o in _facets.technologies.isNotEmpty ? _facets.technologies : [for (final t in TechFilter.values) FacetOption(value: t, label: evTvTechFilterLabel(t))])
          EvTvWallFilterOption(label: o.label, count: o.count, selected: _query.technology == o.value, onSelect: () => _applyQuery(withQ(tech: o.value))),
      ],
    };
  }

  static const Object _keep = Object();

  String _focusedMeta(MediaCard c) {
    final genres = evTvDisplayGenres(c.genres), dur = c.duration != null ? evTvFormatDuration(c.duration!) : '';
    return [if (c.year != null) '${c.year}', if (genres.isNotEmpty) genres, if (c.score != null && c.score! > 0) c.score!.toStringAsFixed(1), if (dur.isNotEmpty) dur].join(' · ');
  }

  @override
  void dispose() {
    _alphaSettleTimer?.cancel();
    _closeOverlay(restoreFocus: false);
    _scope?.holdScroll.removeListener(_onHoldScroll);
    _gridScroll.dispose();
    _bodyScope.dispose();
    _focusedCard.dispose();
    _backdropCard.dispose();
    _activeLetter.dispose();
    _headerCollapsed.dispose();
    _deferArtwork.dispose();
    for (final n in _pageNotifiers.values) { n.dispose(); }
    for (final n in _chipNodes) { n.dispose(); }
    for (final n in _gridNodes.values) { n.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    final title = widget.route.title?.trim().isNotEmpty == true ? widget.route.title!.trim() : '片库';
    final unplayed = _facets.watched.where((w) => w.value == WatchFilter.unplayed).firstOrNull?.count;
    final countText = unplayed != null ? '$_total 部 · 未看 $unplayed' : '$_total 部';
    final gridBleed = scale.dp(24);
    final bodyWidget = EvTvArtworkGate(
      deferred: _deferArtwork,
      child: FocusScope(node: _bodyScope, child: _buildBody(theme, scale, scope, gridBleed)),
    );

    return ColoredBox(key: const Key('ev_tv_wall_page'), color: theme.bg, child: Stack(fit: StackFit.expand, children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: IgnorePointer(
            child: ValueListenableBuilder<MediaCard?>(
              valueListenable: _backdropCard,
              builder: (_, bgCard, _) {
                if (bgCard == null) return const SizedBox.shrink();
                return Stack(fit: StackFit.expand, children: [
                  AnimatedSwitcher(
                    duration: EvDurations.crossfade, switchInCurve: EvCurves.soft, switchOutCurve: EvCurves.soft,
                    child: ClipRect(
                      key: ValueKey('ev_tv_wall_bg_${bgCard.id}'),
                      child: Transform.scale(
                        scale: 1.08,
                        child: EvTvArtwork(
                          plan: evTvBackdropPlan(bgCard, fallbackPoster: true),
                          physicalWidthOverride: 64,
                          overrideFit: BoxFit.cover,
                          showFallbackTitle: false,
                        ),
                      ),
                    ),
                  ),
                  ColoredBox(color: theme.bg.withValues(alpha: theme.isPaper ? 0.86 : 0.78)),
                ]);
              },
            ),
          ),
        ),
      ),
      ValueListenableBuilder<bool>(
        valueListenable: _headerCollapsed,
        builder: (_, collapsed, _) => AnimatedPositioned(
          key: const Key('ev_tv_wall_header_pos'), duration: EvDurations.medium, curve: EvCurves.out,
          left: scale.safeHorizontal, right: scale.dp(210), top: scale.dp(collapsed ? 64 : 132),
          child: IgnorePointer(ignoring: collapsed, child: ExcludeFocus(excluding: collapsed, child: EvTvVisibilityFade(
            key: const Key('ev_tv_wall_header_opacity'), duration: EvDurations.medium, curve: EvCurves.out, visible: !collapsed,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text(title, style: theme.displayStyle(scale.displayFont(46), color: theme.ink, height: 1.0)),
                  SizedBox(width: scale.dp(18)),
                  Text(countText, key: const Key('ev_tv_wall_count'), style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink3)),
                ]),
                const Spacer(),
                Flexible(
                  child: ValueListenableBuilder<MediaCard?>(
                    valueListenable: _focusedCard,
                    builder: (_, focusedCard, _) {
                      if (focusedCard == null) return const SizedBox.shrink();
                      return Column(key: const Key('ev_tv_wall_focused_info'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(focusedCard.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.displayStyle(scale.displayFont(30), color: theme.ink, height: 1.08)),
                        SizedBox(height: scale.dp(6)),
                        Text(_focusedMeta(focusedCard), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
                      ]);
                    },
                  ),
                ),
              ]),
              SizedBox(height: scale.dp(22)),
              EvTvWallFilterBar(
                key: const Key('ev_tv_wall_filter_bar'), query: _query, facets: _facets, chipNodes: _chipNodes, voiceHint: _voiceBanner,
                onActivity: scope.reportActivity, onOpenFilter: (k) => _openOverlay(_WallOverlayMode.filterMenu, k.index, filter: k),
                onOpenVoiceFilter: () => _openOverlay(_WallOverlayMode.voice, 5), onExitUp: scope.requestTopBarFocus,
                onExitDown: () { if (_total > 0) _focusGridIndex(_focusedIdx % EvTvWallPage.columns); },
              ),
            ]),
          ))),
        ),
      ),
      ValueListenableBuilder<bool>(
        valueListenable: _headerCollapsed,
        child: ClipRect(key: const Key('ev_tv_wall_grid_clip'), child: bodyWidget),
        builder: (_, collapsed, gridChild) => AnimatedPositioned(
          key: const Key('ev_tv_wall_grid_pos'), duration: EvDurations.medium, curve: EvCurves.out,
          left: scale.safeHorizontal - gridBleed, right: scale.dp(210) - gridBleed, top: scale.dp(collapsed ? 120 : 292), bottom: 0,
          child: gridChild!,
        ),
      ),
      if (!_loading && _error == null && _total > 0)
        ValueListenableBuilder<bool>(
          valueListenable: _headerCollapsed,
          builder: (_, collapsed, _) => AnimatedPositioned(
            duration: EvDurations.medium, curve: EvCurves.out, right: scale.safeHorizontal, top: scale.dp(collapsed ? 154 : 292),
            child: RepaintBoundary(
              child: ValueListenableBuilder<String>(
                valueListenable: _activeLetter,
                builder: (_, activeLetter, _) => EvTvWallAlphaBar(
                  key: _alphaKey, letterOffsets: _letterOffsets, activeLetter: activeLetter,
                  onActivity: scope.reportActivity, onLetterFocused: _onAlphaLetterFocused,
                  onExitLeft: () { _settleAlphaJump(); _focusGridIndex(_focusedIdx, jumpScroll: true); },
                ),
              ),
            ),
          ),
        ),
      if (_overlay != _WallOverlayMode.none) ...[
        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _closeOverlay(restoreFocus: true),
          child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.36)))),
        if (_overlay == _WallOverlayMode.filterMenu && _openFilter != null)
          Positioned(left: scale.safeHorizontal, top: scale.dp(274), child: EvTvWallOptionMenu(
            title: switch (_openFilter!) {
              EvTvWallFilterKind.sort => '排序方式', EvTvWallFilterKind.genre => '类型', EvTvWallFilterKind.year => '年代',
              EvTvWallFilterKind.watched => '观看状态', EvTvWallFilterKind.technology => '画质与音效规格',
            },
            options: _optionsFor(_openFilter!), onActivity: scope.reportActivity, onDismiss: () => _closeOverlay(restoreFocus: true),
          )),
        if (_overlay == _WallOverlayMode.voice)
          Positioned.fill(child: EvTvWallVoiceOverlay(
            voice: scope.services.voice, onActivity: scope.reportActivity,
            onSubmitted: _handleVoiceSubmitted, onDismiss: () => _closeOverlay(restoreFocus: true),
          )),
      ],
    ]));
  }

  Widget _upToFilters(Widget child) => Focus(
    skipTraversal: true,
    onKeyEvent: (_, e) {
      if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.up) {
        _inFilterBar = true;
        _syncHeaderCollapsed();
        final c = _chipNodes[_lastChip.clamp(0, _chipNodes.length - 1)];
        if (c.canRequestFocus) c.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: child,
  );

  Widget _buildBody(EvTheme theme, EvTvScale scale, EvTvScope scope, double bleed) {
    if (_loading) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: bleed),
        child: Center(key: const Key('ev_tv_wall_loading'), child: Text('正在载入片单…', style: theme.bodyStyle(scale.bodyFont(24), color: theme.ink3))),
      );
    }
    if (_error != null) {
      final msg = _error is EmbyViewFailure ? (_error! as EmbyViewFailure).reason : '加载分区失败，请检查网络连接。';
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: bleed),
        child: _upToFilters(EvTvErrorCard(title: '分区加载失败', description: msg, onPrimaryAction: () => unawaited(_reloadAll(refreshFacets: true)))),
      );
    }
    if (_total <= 0) {
      final filtered = evTvHasActiveWallFilters(_query);
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: bleed),
        child: _upToFilters(EvTvEmptyState(
          title: filtered ? '没有符合筛选条件的影片' : '这个分区暂时没有影片',
          description: filtered ? '试试放宽筛选条件，或清除当前筛选查看全部分区影片。' : '去 Emby 服务器扫描媒体库后再回来看看。',
          actionLabel: filtered ? '清除筛选' : '重新加载', actionIcon: filtered ? EvIcons.x : EvIcons.refresh,
          onAction: filtered
              ? () => _applyQuery((scope: _query.scope, sort: _query.sort, sortOrder: _query.sortOrder, watched: WatchFilter.all, genreId: null, years: null, technology: null))
              : () => unawaited(_reloadAll(refreshFacets: true)),
        )),
      );
    }
    final stride = _rowStride(scale), cardW = scale.dp(170), cardH = scale.dp(255), gapX = scale.dp(30);
    return Stack(fit: StackFit.expand, children: [
      ListView.builder(
        key: const Key('ev_tv_wall_grid'), controller: _gridScroll, clipBehavior: Clip.none, physics: const NeverScrollableScrollPhysics(),
        scrollCacheExtent: ScrollCacheExtent.pixels(stride),
        padding: EdgeInsets.fromLTRB(bleed, scale.dp(24), bleed, scale.dp(120)), itemExtent: stride, itemCount: _rowCount,
        itemBuilder: (_, rowIdx) {
          final start = rowIdx * EvTvWallPage.columns, end = math.min(start + EvTvWallPage.columns, _total);
          if (!_deferArtwork.value) {
            _ensurePage(start);
            if (end - 1 > start) _ensurePage(end - 1);
          }
          return Align(alignment: Alignment.topLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var idx = start; idx < end; idx++) ...[if (idx > start) SizedBox(width: gapX), _buildCell(theme, scale, scope, idx, cardW, cardH)],
          ]));
        },
      ),
      ValueListenableBuilder<bool>(
        valueListenable: _headerCollapsed,
        builder: (_, collapsed, _) => collapsed
            ? Positioned(
                key: const Key('ev_tv_wall_grid_top_fade'),
                left: 0, right: 0, top: 0, height: scale.dp(28),
                child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0.0, 0.65, 1.0],
                  colors: [theme.bg, theme.bg.withValues(alpha: 0.45), theme.bg.withValues(alpha: 0.0)],
                )))),
              )
            : const SizedBox.shrink(),
      ),
    ]);
  }

  Widget _buildCell(EvTheme theme, EvTvScale scale, EvTvScope scope, int index, double w, double h) {
    final pIdx = index ~/ widget.pageSize, local = index % widget.pageSize, node = _gridNode(index);
    return ValueListenableBuilder<List<MediaCard>?>(
      valueListenable: _pageNotifier(pIdx),
      builder: (_, page, _) {
        final card = (page == null || local >= page.length) ? null : page[local];
        if (card == null) {
          return EvTvFocusable(
            key: Key('ev_tv_wall_card_$index'), kind: EvTvFocusKind.card, focusNode: node,
            onActivity: scope.reportActivity, onFocusChange: (f) { if (f) _onGridItemFocused(index); }, onKeyEvent: (_, e) => _handleGridKey(index, e),
            builder: (_, focused) => Container(width: w, height: h, decoration: BoxDecoration(
              color: theme.cardBg, borderRadius: BorderRadius.circular(scale.dp(14)), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null,
            )),
          );
        }
        final poster = card.art.poster.fallbackTitle.isNotEmpty
            ? card.art.poster
            : ArtworkPlan(layers: card.art.poster.layers, fallbackColor: card.art.poster.fallbackColor, fallbackTitle: card.title, stack: card.art.poster.stack);
        return EvTvCard.poster(
          key: Key('ev_tv_wall_card_$index'), artwork: poster, designWidth: 170, designHeight: 255, watched: card.played == true,
          fadeInArtwork: false, focusNode: node, onActivity: scope.reportActivity, onFocusChange: (f) { if (f) _onGridItemFocused(index); },
          onKeyEvent: (_, e) => _handleGridKey(index, e),
          onSelect: () => scope.nav.openCard(card),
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
