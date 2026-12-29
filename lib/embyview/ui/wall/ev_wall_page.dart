import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/home/featured_wall_logic.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/logic/wall/wall_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/wall/ev_alpha_bar.dart';
import 'package:moonfin/embyview/ui/wall/ev_pick_list.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_filter_popover.dart';

/// Deterministic grid geometry for [EvWallPage], shared by rendering, alpha-bar
/// jump offsets, and performance tests.
@immutable
class EvWallGridMetrics {
  const EvWallGridMetrics({
    required this.crossAxisCount, required this.itemWidth, required this.itemHeight,
    required this.crossAxisSpacing, required this.mainAxisSpacing, required this.gridTopOffset,
  });

  final int crossAxisCount;
  final double itemWidth, itemHeight, crossAxisSpacing, mainAxisSpacing, gridTopOffset;

  double get posterHeight => itemWidth * 1.5;
  double get rowStride => itemHeight + mainAxisSpacing;

  /// Scroll offset aligning [itemIndex]'s row [leadOffset] below the viewport top.
  double scrollOffsetForIndex(int itemIndex, {double leadOffset = 0.0}) {
    if (itemIndex <= 0 || crossAxisCount <= 0) return 0.0;
    return math.max(0.0, gridTopOffset + (itemIndex ~/ crossAxisCount) * rowStride - leadOffset);
  }

  /// First item index in the row at [scrollOffset + probeOffset].
  int firstVisibleIndex(double scrollOffset, {double probeOffset = 0.0}) {
    final y = scrollOffset + probeOffset - gridTopOffset;
    return (y <= 0 || rowStride <= 0) ? 0 : (y / rowStride).floor() * crossAxisCount;
  }

  /// Mirrors `.grid` in `mockups/proto/proto.css` (R6 tight spacing):
  /// - Desktop: `minmax(10.5rem, 1fr)`, `row-gap: 0.625rem`, `col-gap: 1.5rem`,
  ///   label allowance `2.475rem` (first-row top `106.4pt`, stride `351pt` @ 1728w).
  /// - Big screen: `minmax(8rem, 1fr)` (via [EvScale.wallMinTileWidth]),
  ///   `row-gap: 0.4rem`, `col-gap: 1.0rem`, label allowance `2.65rem` (5 columns @ 1920w).
  /// - Phone: `minmax(6.5rem, 1fr)` (unchanged).
  static EvWallGridMetrics compute({
    required double viewportWidth, required EvScale scale, required double gridTopOffset,
  }) {
    final crossGap = scale.isBig
        ? scale.rem(1.0)
        : (scale.isPhone ? scale.rem(0.75) : scale.rem(1.5));
    final mainGap = scale.isBig
        ? scale.rem(0.4)
        : (scale.isPhone ? scale.rem(1.25) : scale.rem(0.45));
    final minW = (scale.isBig || scale.isPhone) ? scale.wallMinTileWidth : scale.rem(10.5);
    final labelAllowance = scale.isBig
        ? scale.rem(2.65)
        : (scale.isPhone ? scale.rem(3.5) : scale.rem(2.65));
    final contentW = math.max(minW, viewportWidth - scale.gutter * 2);
    final cols = math.max(1, ((contentW + crossGap) / (minW + crossGap)).floor());
    final itemW = (contentW - (cols - 1) * crossGap) / cols;
    return EvWallGridMetrics(
      crossAxisCount: cols, itemWidth: itemW, itemHeight: itemW * 1.5 + labelAllowance,
      crossAxisSpacing: crossGap, mainAxisSpacing: mainGap, gridTopOffset: gridTopOffset,
    );
  }
}

/// Full-library poster wall supporting 10,000+ lazily paged items, dynamic
/// [WallFacets] sort/filter popover, empty state, and A–Z index bar.
class EvWallPage extends StatefulWidget {
  const EvWallPage({
    super.key, required this.initialQuery, this.title, this.unit,
    this.pageSize = defaultPageSize,
    this.scrollController, this.onOpenItem, this.onPlayItem,
    this.windowDragBuilder,
  });

  /// Default page size (divisible by 2, 3, 4, 5, 6, 10, 12 grid columns).
  static const int defaultPageSize = 60;

  final WallQuery initialQuery;
  final String? title, unit;
  final int pageSize;
  final ScrollController? scrollController;
  final ValueChanged<MediaCard>? onOpenItem, onPlayItem;
  final WidgetBuilder? windowDragBuilder;

  @override
  State<EvWallPage> createState() => _EvWallPageState();
}

enum _WallPopover { none, sort, filter }

class _EvWallPageState extends State<EvWallPage> {
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _headerKey = GlobalKey();
  final GlobalKey _sortButtonKey = GlobalKey();
  final GlobalKey _filterButtonKey = GlobalKey();
  final FocusNode _sortFocusNode = FocusNode(debugLabel: 'ev_wall_sort_focus');
  final FocusNode _filterFocusNode = FocusNode(debugLabel: 'ev_wall_filter_focus');
  final FocusNode _errorRetryFocusNode = FocusNode(debugLabel: 'ev_wall_error_retry');
  final FocusNode _peopleFocusNode = FocusNode(
    debugLabel: 'ev_wall_people', canRequestFocus: false, skipTraversal: true,
  );
  final FocusNode _pickFocusNode = FocusNode(debugLabel: 'ev_wall_pick_focus');
  final GlobalKey<EvPickListState> _pickListKey = GlobalKey();
  FocusNode? _pickReturnFocus;
  bool _pickListOpen = false;
  late ScrollController _scrollController;
  late bool _ownsScrollController;

  Timer? _scrollIdleTimer;
  Timer? _hoverDwellTimer;

  final ValueNotifier<String> _activeLetter = ValueNotifier<String>('');
  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  final ValueNotifier<double> _headerStuckProgress = ValueNotifier<double>(0.0);
  double _headerFadeSpan = 56.0;

  EvScope? _scope;
  ValueNotifier<int>? _shellMenuSignal;
  EvStageController? _guardedStage;
  EmbyViewServices? _boundServices;
  WallLogic? _logic;
  WallInfo? _lastInfo;
  EmbyViewFailure? _lastError;
  int? _lastCenterPage;
  (int, int)? _lastVisiblePages;
  double _lastScrollOffset = 0.0;
  bool _scrollingUp = false;
  bool _stageSeeded = false;
  bool _hadCards = false;
  bool _enteredCards = false;
  bool _wasVisible = true;
  bool _initialStaggerConsumed = false;
  final Set<String> _animatedCardIds = <String>{};

  _WallPopover _openPopover = _WallPopover.none;
  bool _suppressScrollLetterSync = false;
  double? _measuredHeaderHeight, _lastViewportWidth;
  EvWallGridMetrics? _lastMetrics;
  double _lastLeadOffset = 0.0;
  MediaCard? _pendingHoverCard;

  @override
  void initState() {
    super.initState();
    _ownsScrollController = widget.scrollController == null;
    _scrollController = widget.scrollController ?? ScrollController();
    _scrollController.addListener(_handleScroll);
  }

  void _rebuildLogic(EmbyViewServices services, {WallQuery? query}) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _scrollIdleTimer?.cancel();
    _scrollIdleTimer = null;
    _hoverDwellTimer?.cancel();
    _hoverDwellTimer = null;
    _pendingHoverCard = null;
    _stageSeeded = false;
    _initialStaggerConsumed = false;
    _animatedCardIds.clear();
    _lastInfo = null;
    _lastError = null;
    _lastCenterPage = null;
    _lastVisiblePages = null;
    _lastScrollOffset = 0.0;
    _scrollingUp = false;
    _activeLetter.value = '';
    _scrolling.value = false;
    final logic = WallLogic(
      services: services,
      initialQuery: query ?? widget.initialQuery,
      pageSize: widget.pageSize,
    );
    logic.addListener(_onLogicChanged);
    _logic = logic;
  }

  void _syncNavWallQuery(WallQuery query) {
    final nav = _scope?.shell.navLogic;
    if (nav == null) return;
    final cur = nav.state.current;
    final matchesScope = switch ((cur, query.scope)) {
      (NavFavorites(), FavoritesWallScope()) => true,
      (NavWall(query: final cq), _) => sameWallScope(cq.scope, query.scope),
      _ => false,
    };
    if (!matchesScope) return;
    if (cur is NavWall && sameWallQuery(cur.query, query)) return;
    if (cur is NavFavorites && sameWallQuery(cur.query, query)) return;
    nav.updateWallQuery(query, title: widget.title);
  }

  void _onLogicChanged() {
    final logic = _logic;
    if (!mounted || logic == null) return;
    final state = logic.state;
    _syncNavWallQuery(state.query);
    if (!identical(state.info, _lastInfo)) {
      _lastInfo = state.info;
      _stageSeeded = false;
      _activeLetter.value = state.info != null ? logic.letterForIndex(0) : '';
    }
    if (_openPopover == _WallPopover.sort && state.facets.sorts.isEmpty) {
      setState(() => _openPopover = _WallPopover.none);
    }
    final errorChanged = !identical(state.error, _lastError);
    _lastError = state.error;
    if (errorChanged && state.error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_logic?.state.error != null &&
            _openPopover == _WallPopover.none &&
            _errorRetryFocusNode.context != null &&
            _errorRetryFocusNode.canRequestFocus) {
          _errorRetryFocusNode.requestFocus();
        }
      });
    }
    // The page after it is requested alongside and may well arrive first.
    if (!_hadCards && (state.pages[0]?.isNotEmpty ?? false)) {
      _hadCards = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && evFocusAwaitsPage(context)) _focusFirstCard();
      });
    }
    // Nothing but people to start from.
    if (!_hadCards && state.info?.total == 0 && state.showsPeople && state.people.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && evFocusAwaitsPage(context)) _focusFirstCard();
      });
    }
    if (_peopleFocusNode.hasFocus && !state.showsPeople) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _sortFocusNode.context != null) _sortFocusNode.requestFocus();
      });
    }
    if (!_stageSeeded && state.pages.isNotEmpty) {
      for (final page in state.pages.values) {
        for (final item in page) {
          if (item.art.stage.layers.isNotEmpty) {
            _stageSeeded = true;
            _scope?.stage
              ?..setMode(EvStageMode.ambient)
              ..setBaseBackdrop(item.art.stage);
            break;
          }
        }
        if (_stageSeeded) break;
      }
    }
  }

  /// The page's starting point for a remote. Later presses of ↓ in the top bar
  /// go to the nearest card instead.
  bool _focusFirstCard() {
    if (!mounted || _enteredCards) return false;
    final state = _logic?.state;
    final onlyPeople = state != null && state.info?.total == 0 && state.showsPeople;
    for (final node in FocusScope.of(context).traversalDescendants) {
      if (!node.canRequestFocus || node.skipTraversal) continue;
      final card = node.context;
      if (onlyPeople
          ? card?.findAncestorWidgetOfExactType<EvFavoritePeopleRow>() == null
          : card?.findAncestorWidgetOfExactType<EvCard>() == null) {
        continue;
      }
      if (card!.findAncestorStateOfType<_EvWallPageState>() != this) continue;
      if (node.rect.top < 0) continue;
      _enteredCards = true;
      node.requestFocus();
      return true;
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context);
    final first = _scope == null;
    final shellChanged = _scope != null && !identical(_scope!.shell, scope.shell);
    final servicesChanged = !identical(_boundServices, scope.services);
    if (shellChanged) {
      _scope!.shell.unregisterWallScrollHooks(this);
      _scope!.shell.unregisterPrimaryActionFocus(this);
      _scope!.shell.unregisterPickList(this);
    }
    _scope = scope;
    final visible = TickerMode.valuesOf(context).enabled;
    // Someone may have been removed on the person page just closed.
    if (visible && !_wasVisible && !servicesChanged) unawaited(_logic?.refreshPeople());
    _wasVisible = visible;
    // Walls stay mounted behind other pages; only the one on screen answers.
    if (visible) {
      scope.shell.registerPickList(this, toggle: _togglePickList, mark: _markInPickList);
    } else {
      scope.shell.unregisterPickList(this);
    }
    if (first || shellChanged) {
      scope.shell.registerPrimaryActionFocus(this, _focusFirstCard);
      scope.shell.registerWallScrollHooks(
        this,
        isAtTop: _isWallAtTop,
        scrollToTop: _scrollWallToTop,
      );
    }
    if (!identical(_guardedStage, scope.stage)) {
      _guardedStage?.removeListener(_enforceAmbientStage);
      _guardedStage = scope.stage;
      _guardedStage!.addListener(_enforceAmbientStage);
    }
    final menuSignal = EvShellMenuSignal.maybeOf(context);
    if (!identical(_shellMenuSignal, menuSignal)) {
      _shellMenuSignal?.removeListener(_handleShellMenuSignal);
      _shellMenuSignal = menuSignal;
      _shellMenuSignal?.addListener(_handleShellMenuSignal);
    }
    if (first) {
      _boundServices = scope.services;
      _rebuildLogic(scope.services);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        scope.immersion.onCardHoverEnd();
        scope.stage
          ..setMode(EvStageMode.ambient)
          ..setScrollProgress(0.0)
          ..setVeilLifted(false)
          ..setAmbientColor(null);
        _syncShellChrome();
      });
      unawaited(_logic!.reload());
    } else if (servicesChanged) {
      _boundServices = scope.services;
      _rebuildLogic(scope.services, query: _logic?.state.query ?? widget.initialQuery);
      unawaited(_logic!.reload());
    }
  }

  void _handleShellMenuSignal() {
    if (!mounted) return;
    if (_scope?.shell.current is! EvWallDestination) return;
    if (EvKeyMapper.isTextInputFocused()) return;
    _toggleFilterPopover();
  }

  void _enforceAmbientStage() {
    if (!mounted) return;
    final scope = _scope;
    if (scope == null || scope.shell.current is! EvWallDestination) return;
    if (scope.stage.mode == EvStageMode.hero) {
      scope.stage
        ..setMode(EvStageMode.ambient)
        ..setScrollProgress(0.0)
        ..setAmbientColor(null);
    }
  }

  @override
  void didUpdateWidget(EvWallPage old) {
    super.didUpdateWidget(old);
    if (old.scrollController != widget.scrollController) {
      _scrollController.removeListener(_handleScroll);
      if (_ownsScrollController) _scrollController.dispose();
      _ownsScrollController = widget.scrollController == null;
      _scrollController = widget.scrollController ?? ScrollController();
      _scrollController.addListener(_handleScroll);
    }
    if (old.pageSize != widget.pageSize && _boundServices != null) {
      _rebuildLogic(_boundServices!, query: widget.initialQuery);
      unawaited(_logic!.reload());
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _syncShellChrome(); });
    } else if (!sameWallQuery(old.initialQuery, widget.initialQuery)) {
      _applyQuery(widget.initialQuery, deferChrome: true);
    } else if (old.title != widget.title || old.unit != widget.unit) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _syncShellChrome(); });
    }
  }

  bool _isWallAtTop() => !_scrollController.hasClients || _scrollController.offset <= 400.0;

  void _scrollWallToTop() {
    if (!mounted) return;
    void focusSort() {
      if (!mounted) return;
      if (_sortFocusNode.context != null && _sortFocusNode.canRequestFocus) {
        _sortFocusNode.requestFocus();
      } else if (_filterFocusNode.context != null && _filterFocusNode.canRequestFocus) {
        _filterFocusNode.requestFocus();
      } else if (_errorRetryFocusNode.context != null && _errorRetryFocusNode.canRequestFocus) {
        _errorRetryFocusNode.requestFocus();
      }
    }
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      unawaited(
        _scrollController
            .animateTo(
              0.0,
              duration: EvDurations.medium,
              curve: EvCurves.out,
            )
            .whenComplete(() {
              WidgetsBinding.instance.addPostFrameCallback((_) => focusSort());
            }),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => focusSort());
  }

  @override
  void dispose() {
    _scope?.shell.unregisterWallScrollHooks(this);
    _scope?.shell.unregisterPrimaryActionFocus(this);
    _scope?.shell.unregisterPickList(this);
    _pickFocusNode.dispose();
    _sortFocusNode.dispose();
    _filterFocusNode.dispose();
    _errorRetryFocusNode.dispose();
    _peopleFocusNode.dispose();
    _guardedStage?.removeListener(_enforceAmbientStage);
    _guardedStage = null;
    _shellMenuSignal?.removeListener(_handleShellMenuSignal);
    _shellMenuSignal = null;
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _scrollIdleTimer?.cancel();
    _hoverDwellTimer?.cancel();
    _scrollController.removeListener(_handleScroll);
    if (_ownsScrollController) _scrollController.dispose();
    _activeLetter.dispose();
    _scrolling.dispose();
    _headerStuckProgress.dispose();
    super.dispose();
  }

  ZoneTile? _matchedZone(WallQuery query) {
    final s = query.scope;
    if (s is! ZoneWallScope) return null;
    for (final z in _scope?.shell.zones ?? const <ZoneTile>[]) {
      if (z.id == s.zoneId) return z;
    }
    return null;
  }

  String _resolvedTitle(WallQuery query) {
    if (widget.title != null && widget.title!.trim().isNotEmpty) return widget.title!.trim();
    final zone = _matchedZone(query);
    if (zone != null) return zone.name;
    return switch (query.scope) {
      FavoritesWallScope() => '收藏',
      ZoneWallScope(:final zoneId) => zoneId,
      FeatureWallScope(:final feature) => featuredWallTitle(feature),
      GenreWallScope(:final genreId, :final name) => (name != null && name.trim().isNotEmpty) ? name.trim() : genreId,
      StudioWallScope(:final studioId, :final name) => (name != null && name.trim().isNotEmpty) ? name.trim() : studioId,
    };
  }

  String _resolvedUnit(WallQuery query) => widget.unit ?? _matchedZone(query)?.unit ?? '部';
  bool _showAlphaBar(WallState state) =>
      state.query.sort == WallSort.title &&
      !state.loading &&
      state.error == null &&
      (state.info?.total ?? 0) > 0 &&
      (state.info?.letterOffsets.isNotEmpty ?? false);

  void _syncShellChrome() {
    final scope = _scope, logic = _logic;
    if (scope == null || logic == null || !mounted) return;
    if (scope.shell.current is! EvWallDestination) return;
    final hasPrevious = scope.shell.canPop || (Navigator.maybeOf(context)?.canPop() ?? false);
    scope.shell.updateChrome(
      showBack: hasPrevious,
      clearTitlePlate: true,
      rightActions: const [],
    );
  }

  void _prepareQueryChange() {
    _measuredHeaderHeight = null;
    _lastCenterPage = null;
    _lastVisiblePages = null;
    _lastScrollOffset = 0.0;
    _scrollingUp = false;
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _suppressScrollLetterSync = true;
      _scrollController.jumpTo(0.0);
      _suppressScrollLetterSync = false;
    }
  }

  void _applyQuery(WallQuery next, {bool deferChrome = false}) {
    final logic = _logic;
    if (logic == null || sameWallQuery(logic.state.query, next)) return;
    _initialStaggerConsumed = true;
    _animatedCardIds.clear();
    _prepareQueryChange();
    unawaited(logic.applyQuery(next));
    _syncNavWallQuery(next);
    if (deferChrome) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncShellChrome();
      });
    } else {
      _syncShellChrome();
    }
  }

  void _resetFilters() {
    final logic = _logic;
    if (logic == null || !hasActiveWallFilters(logic.state.query)) return;
    _initialStaggerConsumed = true;
    _animatedCardIds.clear();
    _prepareQueryChange();
    unawaited(logic.resetFilters());
    _syncShellChrome();
  }

  (int firstPage, int lastPage) _visiblePageRange({double extraViewports = 1.0}) {
    final metrics = _lastMetrics;
    final total = _logic?.state.info?.total ?? 0;
    if (metrics == null || total <= 0) return (0, 0);
    final maxPage = (total - 1) ~/ widget.pageSize;
    if (!_scrollController.hasClients) return (0, math.min(maxPage, 1));
    final pos = _scrollController.position;
    final offset = pos.pixels;
    final vh = pos.hasViewportDimension && pos.viewportDimension > 0 ? pos.viewportDimension : 900.0;
    final pad = vh * extraViewports;
    final firstIdx = metrics.firstVisibleIndex(math.max(0.0, offset - pad));
    final lastIdx = metrics.firstVisibleIndex(offset + vh + pad) + metrics.crossAxisCount;
    return (
      (firstIdx ~/ widget.pageSize).clamp(0, maxPage),
      (lastIdx ~/ widget.pageSize).clamp(0, maxPage),
    );
  }

  void _retryBannerError() {
    final logic = _logic;
    if (logic == null) return;
    final state = logic.state;
    if (state.pageErrors.values.any((e) => e.code == 'wall_changed')) {
      unawaited(logic.reload());
      return;
    }
    if (state.facetsError != null) {
      unawaited(logic.retryFacets());
    }
    if (state.peopleError != null) {
      unawaited(logic.retryPeople());
    } else {
      // A silent refresh may have failed along with whatever raised the banner.
      unawaited(logic.refreshPeople());
    }
    if (state.pageErrors.isNotEmpty) {
      final pages = state.pageErrors.keys.toList()..sort();
      for (final p in pages) {
        unawaited(logic.retryPage(p));
      }
    }
  }

  void _handleScroll() {
    final logic = _logic;
    if (!mounted || !_scrollController.hasClients || logic == null) return;
    if (_scrollController.positions.length != 1) return;
    final offset = _scrollController.offset;
    final stuck = _headerFadeSpan > 0 ? (offset / _headerFadeSpan).clamp(0.0, 1.0) : 0.0;
    if ((stuck - _headerStuckProgress.value).abs() > 0.001) {
      _headerStuckProgress.value = stuck;
    }
    if (!_initialStaggerConsumed && offset > 20.0) {
      _initialStaggerConsumed = true;
    }
    if (offset != _lastScrollOffset) {
      _scrollingUp = offset < _lastScrollOffset;
      _lastScrollOffset = offset;
    }
    // Sticky wall header owns the top veil; keep EvTopBar's backdrop off so
    // it does not blur over the pinned title and sort/filter toolbar.
    if (_scope?.shell.topFade != 0.0) {
      _scope?.shell.setScrollOffset(0.0);
    }
    final state = logic.state;
    final total = state.info?.total ?? 0;
    if (total > 0) {
      final (firstP, lastP) = _visiblePageRange(extraViewports: 0.0);
      final centerP = (firstP + lastP) ~/ 2;
      if (centerP != _lastCenterPage) {
        _lastCenterPage = centerP;
        final radius = math.max(3, (lastP - firstP + 1) ~/ 2 + 1);
        logic.keepPagesNear(centerP, radius: radius);
      }
      final range = (firstP, lastP);
      if (range != _lastVisiblePages) {
        _lastVisiblePages = range;
        if (state.pages.containsKey(firstP) || state.pages.containsKey(lastP)) {
          final maxPage = (total - 1) ~/ widget.pageSize;
          if (_scrollingUp || lastP >= maxPage) {
            if (firstP > 0) logic.requestPage(firstP - 1);
          } else {
            logic.requestPage(lastP + 1);
          }
        }
      }
    }
    if (!_showAlphaBar(state)) return;
    _markScrolling(const Duration(milliseconds: 900));
    if (_suppressScrollLetterSync) return;
    final metrics = _lastMetrics;
    if (metrics == null) return;
    final next = offset <= 1.0
        ? logic.letterForIndex(0)
        : logic.letterForIndex(metrics.firstVisibleIndex(offset, probeOffset: _lastLeadOffset + metrics.rowStride * 0.35));
    if (next != _activeLetter.value) _activeLetter.value = next;
  }

  void _markScrolling(Duration hold) {
    if (!_scrolling.value) _scrolling.value = true;
    _scrollIdleTimer?.cancel();
    _scrollIdleTimer = Timer(hold, () {
      _scrollIdleTimer = null;
      if (mounted && _scrolling.value) _scrolling.value = false;
    });
  }

  void _jumpToLetter(String letter) {
    final logic = _logic;
    final idx = logic?.indexForLetter(letter), metrics = _lastMetrics;
    if (logic == null || idx == null || metrics == null || !_scrollController.hasClients) return;
    final target = metrics.scrollOffsetForIndex(idx, leadOffset: _lastLeadOffset)
        .clamp(0.0, _scrollController.position.maxScrollExtent);
    _activeLetter.value = letter;
    _markScrolling(const Duration(milliseconds: 1200));
    _suppressScrollLetterSync = true;
    _scrollController.jumpTo(target);
    _suppressScrollLetterSync = false;
    logic.requestPage(idx ~/ widget.pageSize);
  }

  void _togglePickList() {
    if (_pickListOpen) return _closePickList();
    if ((_logic?.state.info?.total ?? 0) == 0) return;
    _pickReturnFocus = FocusManager.instance.primaryFocus;
    setState(() {
      _openPopover = _WallPopover.none;
      _pickListOpen = true;
    });
  }

  void _closePickList() {
    if (!_pickListOpen) return;
    setState(() => _pickListOpen = false);
    final back = _pickReturnFocus;
    _pickReturnFocus = null;
    final usable = back != null && back is! FocusScopeNode && back.canRequestFocus && (back.context?.mounted ?? false);
    (usable ? back : _pickFocusNode).requestFocus();
  }

  bool _markInPickList() {
    final list = _pickListOpen ? _pickListKey.currentState : null;
    list?.markSelected();
    return list != null;
  }

  /// The list starts at what the wall is showing.
  int _firstShownIndex() {
    final metrics = _lastMetrics;
    if (metrics == null || !_scrollController.hasClients) return 0;
    return metrics.firstVisibleIndex(
      _scrollController.offset,
      probeOffset: _lastLeadOffset + metrics.rowStride * 0.35,
    );
  }

  void _toggleSortMenu() {
    if (_openPopover == _WallPopover.sort) {
      _closePopover();
      return;
    }
    if ((_logic?.state.facets.sorts ?? const []).isEmpty) return;
    setState(() => _openPopover = _WallPopover.sort);
  }

  void _toggleFilterPopover() => setState(() {
    _openPopover = _openPopover == _WallPopover.filter ? _WallPopover.none : _WallPopover.filter;
  });

  void _closePopover() {
    if (_openPopover != _WallPopover.none) {
      setState(() {
        _openPopover = _WallPopover.none;
      });
    }
  }

  void _selectSort(WallSort sort) {
    final logic = _logic;
    if (logic == null) return;
    final q = logic.state.query;
    if (sort == q.sort && !sort.supportsOrder) return;
    _prepareQueryChange();
    unawaited(logic.selectSort(sort));
  }

  ({double right, double top}) _popoverAnchor({
    required GlobalKey buttonKey,
    required bool scrolledPast,
    required double gutter,
    required EvScale scale,
    required double viewportWidth,
  }) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final btnBox = buttonKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox != null && btnBox != null && stackBox.hasSize && btnBox.hasSize) {
      final topLeft = btnBox.localToGlobal(Offset.zero, ancestor: stackBox);
      final right = (stackBox.size.width - (topLeft.dx + btnBox.size.width))
          .clamp(scale.rem(1.0), math.max(scale.rem(1.0), stackBox.size.width - scale.rem(13.0)))
          .toDouble();
      final top = (topLeft.dy + btnBox.size.height + scale.rem(0.5))
          .clamp(scale.rem(4.25), stackBox.size.height)
          .toDouble();
      return (right: right, top: top);
    }
    final stuckRight = scale.rem(scale.isBig ? 10.25 : 11.25);
    return (right: stuckRight, top: scale.rem(scale.isBig ? 4.5 : 4.75));
  }

  void _onCardHover(MediaCard card, bool hovering) {
    if (hovering) {
      _pendingHoverCard = card;
      _hoverDwellTimer?.cancel();
      _hoverDwellTimer = Timer(const Duration(milliseconds: 500), () {
        _hoverDwellTimer = null;
        if (mounted && _pendingHoverCard != null) {
          _scope?.stage.setBaseBackdrop(_pendingHoverCard!.art.stage);
        }
      });
    } else if (_pendingHoverCard?.id == card.id) {
      _pendingHoverCard = null;
      _hoverDwellTimer?.cancel();
      _hoverDwellTimer = null;
    }
  }

  void _openCard(MediaCard card, Rect origin) {
    if (widget.onOpenItem != null) { widget.onOpenItem!(card); return; }
    final shell = _scope?.shell;
    if (shell != null && (shell.onOpenDetail != null || shell.onOpenCollection != null)) {
      shell.openCard(card);
      return;
    }
    _playCard(card, origin: origin);
  }

  void _playCard(MediaCard card, {Rect? origin}) {
    if (widget.onPlayItem != null) { widget.onPlayItem!(card); return; }
    unawaited(EvPlayer.open(context, PlayTarget(itemId: card.id), origin: origin, art: card.art));
  }

  String _sortLabel(WallState state) =>
      state.facets.sorts.where((o) => o.value == state.query.sort).firstOrNull?.label ??
      const ['标题', '最近添加', '年份', '评分', '随机'][state.query.sort.index];

  List<({String key, String label, EvIconData icon, VoidCallback remove})> _appliedChips(WallState state) {
    final q = state.query, facets = state.facets;
    WallQuery without({bool watched = false, bool genre = false, bool years = false, bool tech = false}) => (
      scope: q.scope, sort: q.sort, sortOrder: q.sortOrder,
      watched: watched ? WatchFilter.all : q.watched,
      genreId: genre ? null : q.genreId,
      years: years ? null : q.years,
      technology: tech ? null : q.technology,
    );
    return [
      if (q.watched != WatchFilter.all) (
        key: 'watched',
        label: facets.watched.where((o) => o.value == q.watched).firstOrNull?.label ??
            const ['全部', '未看', '已看', '收藏'][q.watched.index],
        icon: evWallWatchFilterIcon(q.watched),
        remove: () => _applyQuery(without(watched: true)),
      ),
      if (q.genreId != null)
        if (resolveWallGenreLabel(
          q.genreId!,
          facets.genres,
          fallbackGenres: switch (q.scope) {
            ZoneWallScope(:final zoneId) =>
              _scope?.shell.navLogic?.state.rails[zoneId]?.genres ?? const [],
            GenreWallScope(:final genreId, :final name) when name != null && name.isNotEmpty =>
              [NamedRef(id: genreId, name: name)],
            _ => const [],
          },
          wallTitle: widget.title,
          facetsLoading: state.facetsLoading,
        ) case final label?) (
          key: 'genre',
          label: label,
          icon: evWallGenreIcon(label),
          remove: () => _applyQuery(without(genre: true)),
        ),
      if (q.years != null) (
        key: 'years',
        label: facets.years.where((o) => sameYearRange(o.value, q.years)).firstOrNull?.label ??
            (q.years!.from == q.years!.to ? '${q.years!.from}' : '${q.years!.from ?? ''}–${q.years!.to ?? ''}'),
        icon: EvIcons.calendar,
        remove: () => _applyQuery(without(years: true)),
      ),
      if (q.technology != null) (
        key: 'technology',
        label: facets.technologies.where((o) => o.value == q.technology).firstOrNull?.label ??
            const ['4K', '杜比视界', 'HDR', '5.1'][q.technology!.index],
        icon: evWallTechFilterIcon(q.technology!),
        remove: () => _applyQuery(without(tech: true)),
      ),
    ];
  }

  String _cardSubtitle(MediaCard card, WallQuery query) {
    if (card.kind == MediaKind.collection) return '';
    if (query.sort == WallSort.score && card.score != null) {
      return '★ ${card.score!.toStringAsFixed(1)}';
    }
    return card.year != null ? '${card.year}' : '';
  }

  void _captureHeaderHeight() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.size.height > 0 &&
        (_measuredHeaderHeight == null || (_measuredHeaderHeight! - box.size.height).abs() > 0.5)) {
      setState(() => _measuredHeaderHeight = box.size.height);
    }
  });

  @override
  Widget build(BuildContext context) {
    final logic = _logic!;

    return EvGutterScope.quiet(
      child: ListenableBuilder(
        listenable: logic,
        builder: (context, _) {
          final theme = EvTheme.of(context), scale = EvScale.of(context), gutter = scale.gutter;
        final state = logic.state;
        final query = state.query;
        final total = state.info?.total ?? 0;
        final letterOffsets = state.info?.letterOffsets ?? const <String, int>{};
        final filterCount = activeWallFilterCount(query), applied = _appliedChips(state);
        final stickyExtent = scale.rem(scale.isBig ? 4.0 : 4.25);
        _headerFadeSpan = scale.rem(3.5);
        final showsPeople = state.showsPeople;
        final peopleHeight = showsPeople
            ? EvFavoritePeopleMetrics.of(context, people: state.people).height
            : 0.0;
        final bannerError = state.pageErrors.values.firstOrNull?.reason ??
            state.facetsError?.reason ?? state.peopleError?.reason;
        final showsBanner = bannerError != null && state.error == null;
        // The people row brings its own room for the focus ring, and moves down
        // for the error banner, which would otherwise lie across the faces.
        final emptyHeaderRem = showsPeople ? (showsBanner ? 4.0 : 0.25) : (scale.isBig ? 0.5 : 1.25);
        final showBack = !scale.isBig &&
            ((_scope?.shell.canPop ?? false) || (Navigator.maybeOf(context)?.canPop() ?? false));

        return Actions(
          actions: <Type, Action<Intent>>{
            EvMenuIntent: CallbackAction<EvMenuIntent>(
              onInvoke: (_) {
                if (EvKeyMapper.isTextInputFocused()) return null;
                _toggleFilterPopover();
                return null;
              },
            ),
          },
          child: CallbackShortcuts(
            bindings: {
              if (_openPopover != _WallPopover.none)
                const SingleActivator(LogicalKeyboardKey.escape): _closePopover,
              const SingleActivator(LogicalKeyboardKey.gameButtonStart): _toggleFilterPopover,
            },
            child: LayoutBuilder(
            builder: (context, constraints) {
              final vw = constraints.hasBoundedWidth && constraints.maxWidth > 0 ? constraints.maxWidth : scale.size.width;
              final vh = constraints.hasBoundedHeight && constraints.maxHeight > 0 ? constraints.maxHeight : scale.size.height;
              if (_lastViewportWidth != vw) { _lastViewportWidth = vw; _measuredHeaderHeight = null; }
              if (_measuredHeaderHeight == null) _captureHeaderHeight();
              final metrics = EvWallGridMetrics.compute(
                viewportWidth: vw,
                scale: scale,
                gridTopOffset: stickyExtent + peopleHeight + (applied.isEmpty
                    ? scale.rem(emptyHeaderRem + 0.75)
                    : (_measuredHeaderHeight ?? scale.rem(4.75))),
              );
              _lastMetrics = metrics;
              _lastLeadOffset = stickyExtent + scale.rem(0.75);
              final scrolledPast = _scrollController.hasClients && _scrollController.offset > scale.rem(4.0);
              final sortAnchor = _openPopover == _WallPopover.sort
                  ? _popoverAnchor(
                      buttonKey: _sortButtonKey, scrolledPast: scrolledPast,
                      gutter: gutter, scale: scale, viewportWidth: vw,
                    )
                  : null;
              final filterAnchor = _openPopover == _WallPopover.filter
                  ? _popoverAnchor(
                      buttonKey: _filterButtonKey, scrolledPast: scrolledPast,
                      gutter: gutter, scale: scale, viewportWidth: vw,
                    )
                  : null;

              return Stack(
                key: _stackKey,
                fit: StackFit.expand,
                children: [
                  ExcludeFocus(
                    excluding: _openPopover != _WallPopover.none,
                    child: CustomScrollView(
                      key: const Key('ev_wall_scroll_view'),
                      controller: _scrollController,
                      cacheExtent: vh * 0.18,
                      slivers: [
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _EvWallStickyHeaderDelegate(
                            extent: stickyExtent,
                            stuckProgress: _headerStuckProgress,
                            theme: theme,
                            scale: scale,
                            title: _resolvedTitle(query),
                            showBack: showBack,
                            tools: _buildHeaderTools(theme, scale, state, filterCount),
                            windowDragBuilder: widget.windowDragBuilder,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            key: _headerKey,
                            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, scale.rem(0.75)),
                            child: AnimatedSize(
                              duration: EvDurations.fast,
                              curve: EvCurves.out,
                              alignment: Alignment.topLeft,
                              child: applied.isNotEmpty
                                  ? Padding(
                                      padding: EdgeInsets.only(top: scale.rem(0.5), bottom: scale.rem(0.5)),
                                      child: Wrap(
                                        key: const Key('ev_wall_applied_filters'),
                                        spacing: scale.rem(0.5),
                                        runSpacing: scale.rem(0.5),
                                        children: [
                                          for (final c in applied)
                                            EvWallChip(
                                              key: Key('ev_wall_applied_${c.key}'),
                                              icon: c.icon,
                                              label: c.label,
                                              selected: true,
                                              removable: true,
                                              onTap: c.remove,
                                            ),
                                        ],
                                      ),
                                    )
                                  : SizedBox(height: scale.rem(emptyHeaderRem)),
                            ),
                          ),
                        ),
                        if (showsPeople)
                          SliverToBoxAdapter(
                            key: const Key('ev_wall_people'),
                            child: Padding(
                              // Ends at the content edge, clear of the A–Z bar.
                              padding: EdgeInsets.only(right: gutter),
                              child: Focus(
                                focusNode: _peopleFocusNode,
                                child: EvFavoritePeopleRow(
                                  people: state.people,
                                  loading: state.peopleLoading,
                                  onOpen: (p) => _scope?.shell.onOpenPerson?.call(p.id, name: p.name),
                                ),
                              ),
                            ),
                          ),
                        if (state.loading && state.info == null) _buildGrid(logic, state, gutter, metrics, placeholderCount: math.min(24, metrics.crossAxisCount * 3))
                        else if (state.error != null) SliverToBoxAdapter(child: _buildErrorState(theme, scale, state.error!))
                        else if (total == 0) SliverToBoxAdapter(child: _buildEmptyState(theme, scale, state, filterCount))
                        else _buildGrid(logic, state, gutter, metrics),
                        SliverToBoxAdapter(child: SizedBox(height: scale.rem(6.0))),
                      ],
                    ),
                  ),
                  if (_showAlphaBar(state))
                    Positioned(
                      right: scale.rem(1.125),
                      top: scale.isBig ? scale.rem(4.0) : 0,
                      bottom: scale.isBig ? scale.rem(4.0) : 0,
                      child: Center(
                        child: ListenableBuilder(
                          listenable: Listenable.merge([_activeLetter, _scrolling]),
                          builder: (_, _) => EvAlphaIndexBar(
                            letterOffsets: letterOffsets, activeLetter: _activeLetter.value,
                            scrolling: _scrolling.value,
                            reversed: query.effectiveSortOrder == WallSortOrder.descending,
                            onSelectLetter: _jumpToLetter,
                          ),
                        ),
                      ),
                    ),
                  if (showsBanner)
                    Positioned(
                      left: gutter,
                      right: gutter,
                      top: scale.rem(5.0),
                      child: _buildErrorBanner(theme, scale, bannerError),
                    ),
                  Positioned(
                    top: stickyExtent + scale.rem(0.25),
                    right: scale.rem(1.125),
                    bottom: scale.rem(1.125),
                    width: math.min(scale.rem(25), vw * 0.6),
                    child: _EvPickListPresence(
                      child: _pickListOpen && total > 0
                          ? KeyedSubtree(
                              key: ObjectKey(state.info),
                              child: EvPickList(
                                key: _pickListKey,
                                source: logic,
                                initialIndex: _firstShownIndex(),
                                onPlay: (card, target) => unawaited(
                                  EvPlayer.open(context, target, art: card.art),
                                ),
                                onOpen: (card) => _openCard(card, Rect.zero),
                                onClose: _closePickList,
                              ),
                            )
                          : null,
                    ),
                  ),
                  _EvWallPopoverOverlay(
                    openPopover: _openPopover,
                    anchor: _openPopover == _WallPopover.sort ? sortAnchor : filterAnchor,
                    returnFocusNode: switch (_openPopover) {
                      _WallPopover.sort => _sortFocusNode,
                      _WallPopover.filter => _filterFocusNode,
                      _WallPopover.none => null,
                    },
                    onDismiss: _closePopover,
                    popoverBuilder: (popover) => switch (popover) {
                      _WallPopover.sort => EvWallSortMenu(
                        current: query.sort,
                        sortOrder: query.effectiveSortOrder,
                        options: state.facets.sorts,
                        loading: state.facetsLoading,
                        onSelected: _selectSort,
                      ),
                      _WallPopover.filter => EvWallFilterPopover(
                        current: query,
                        facets: state.facets,
                        totalCount: state.info?.total,
                        unit: _resolvedUnit(query),
                        loading: state.facetsLoading,
                        onChanged: _applyQuery,
                        onReset: _resetFilters,
                        onClose: _closePopover,
                      ),
                      _WallPopover.none => const SizedBox.shrink(),
                    },
                  ),
                ],
              );
            },
          ),
          ),
        );
      },
      ),
    );
  }

  Widget _buildHeaderTools(EvTheme theme, EvScale scale, WallState state, int filterCount) {
    final query = state.query;
    final canOpenSort = state.facets.sorts.isNotEmpty;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyedSubtree(
          key: _sortButtonKey,
          child: _EvWallToolButton(
            key: const Key('ev_wall_sort_button'),
            focusNode: _sortFocusNode,
            icon: evWallSortIcon(query.sort),
            label: _sortLabel(state),
            active: _openPopover == _WallPopover.sort,
            animateContent: true,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (query.sort.supportsOrder) ...[
                  AnimatedRotation(
                    key: const Key('ev_wall_sort_direction_icon'),
                    turns: query.effectiveSortOrder == WallSortOrder.ascending ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 240),
                    curve: EvCurves.spring,
                    child: EvIcon(
                      EvIcons.arrowDown,
                      size: scale.rem(0.875),
                      color: theme.ink.withValues(alpha: 0.78),
                    ),
                  ),
                  SizedBox(width: scale.rem(0.25)),
                ],
                AnimatedRotation(
                  turns: _openPopover == _WallPopover.sort ? 0.5 : 0.0,
                  duration: EvDurations.fast,
                  curve: EvCurves.out,
                  child: EvIcon(EvIcons.down, size: scale.rem(0.75), color: theme.ink.withValues(alpha: 0.6)),
                ),
              ],
            ),
            onTap: canOpenSort ? _toggleSortMenu : null,
          ),
        ),
        SizedBox(width: scale.rem(0.5)),
        KeyedSubtree(
          key: _filterButtonKey,
          child: _EvWallToolButton(
            key: const Key('ev_wall_filter_button'),
            focusNode: _filterFocusNode,
            icon: EvIcons.filter,
            label: '筛选',
            active: _openPopover == _WallPopover.filter,
            badgeCount: filterCount,
            onTap: _toggleFilterPopover,
          ),
        ),
        SizedBox(width: scale.rem(0.5)),
        _EvWallToolButton(
          key: const Key('ev_wall_pick_button'),
          focusNode: _pickFocusNode,
          icon: EvIcons.list,
          label: '片单',
          active: _pickListOpen,
          onTap: (state.info?.total ?? 0) > 0 ? _togglePickList : null,
        ),
      ],
    );
  }

  Widget _buildWallCard(MediaCard card, EvWallGridMetrics metrics, WallQuery query) => EvCard(
    key: ValueKey<String>('ev_wall_card_${card.id}'),
    card: card,
    style: card.kind == MediaKind.collection ? EvCardStyle.collection : EvCardStyle.poster,
    width: metrics.itemWidth,
    posterHeight: metrics.posterHeight,
    animateArtworkFade: false,
    alwaysShowLabel: true,
    compactLabel: true,
    subtitle: _cardSubtitle(card, query),
    onHoverChanged: (h) => _onCardHover(card, h),
    onFocusChanged: (f) => _onCardHover(card, f),
    onTap: () {},
    onActivateWithOrigin: (origin) => _openCard(card, origin),
    onPlay: () => _playCard(card),
  );

  Widget _buildGrid(WallLogic logic, WallState state, double gutter, EvWallGridMetrics metrics, {int? placeholderCount}) {
    final isPlaceholder = placeholderCount != null;
    final total = state.info?.total ?? 0;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      sliver: SliverGrid(
        key: isPlaceholder ? null : const Key('ev_wall_grid'),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: metrics.crossAxisCount, crossAxisSpacing: metrics.crossAxisSpacing,
          mainAxisSpacing: metrics.mainAxisSpacing, mainAxisExtent: metrics.itemHeight,
        ),
        delegate: SliverChildBuilderDelegate(
          (_, index) {
            if (isPlaceholder) {
              return RepaintBoundary(
                child: _WallCardPlaceholder(width: metrics.itemWidth, posterHeight: metrics.posterHeight),
              );
            }
            final page = index ~/ widget.pageSize;
            final card = logic.cardAt(index);
            if (card != null) {
              logic.requestPage(page);
              final builtCard = _buildWallCard(card, metrics, state.query);
              final alreadyAnimated = _animatedCardIds.contains(card.id);
              if (page == 0) {
                return RepaintBoundary(
                  child: EvStaggerRise(
                    key: ValueKey<String>('ev_wall_rise_${card.id}'),
                    index: index,
                    enabled: !_initialStaggerConsumed && !alreadyAnimated,
                    baseDelay: Duration.zero,
                    stepDelay: const Duration(milliseconds: 16),
                    duration: EvDurations.stage,
                    offsetRem: 1.25,
                    curve: EvCurves.out,
                    onComplete: () => _animatedCardIds.add(card.id),
                    child: builtCard,
                  ),
                );
              }
              return RepaintBoundary(
                child: EvFadeIn(
                  key: ValueKey<String>('ev_wall_fade_${card.id}'),
                  enabled: !alreadyAnimated,
                  duration: EvDurations.drawerOpen,
                  curve: EvCurves.soft,
                  onComplete: () => _animatedCardIds.add(card.id),
                  child: builtCard,
                ),
              );
            }
            logic.requestPage(page);
            final (firstP, lastP) = _visiblePageRange(extraViewports: 0.0);
            if (firstP == lastP && page == firstP) {
              final maxPage = total > 0 ? (total - 1) ~/ widget.pageSize : 0;
              if (_scrollingUp || lastP >= maxPage) {
                if (firstP > 0) logic.requestPage(firstP - 1);
              } else {
                logic.requestPage(lastP + 1);
              }
            }
            return RepaintBoundary(
              child: _WallCardPlaceholder(width: metrics.itemWidth, posterHeight: metrics.posterHeight),
            );
          },
          childCount: placeholderCount ?? total,
          addAutomaticKeepAlives: false, addRepaintBoundaries: false, addSemanticIndexes: false,
        ),
      ),
    );
  }

  Widget _buildErrorBanner(EvTheme theme, EvScale scale, String message) => EvGlass(
    key: const Key('ev_wall_error_banner'),
    solid: true,
    borderRadius: BorderRadius.circular(scale.rem(0.875)),
    padding: EdgeInsets.symmetric(horizontal: scale.rem(1.0), vertical: scale.rem(0.625)),
    child: Row(
      children: [
        Expanded(
          child: Text(
            message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.font(0.9375), color: theme.ink),
          ),
        ),
        SizedBox(width: scale.rem(0.75)),
        EvButton.ghost(
          key: const Key('ev_wall_error_banner_retry'),
          label: '重试',
          small: true,
          glass: false,
          onPressed: _retryBannerError,
        ),
      ],
    ),
  );

  Widget _buildEmptyState(EvTheme theme, EvScale scale, WallState state, int filterCount) => Padding(
    key: const Key('ev_wall_empty_state'),
    padding: EdgeInsets.symmetric(vertical: scale.rem(5.0), horizontal: scale.gutter),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (theme.isPaper) EvIcon(EvIcons.illEmpty, size: scale.rem(9.0), color: theme.ink2)
        else Opacity(opacity: 0.55, child: EvIcon(EvIcons.search, size: scale.rem(3.0), color: theme.ink2)),
        SizedBox(height: scale.rem(1.25)),
        Text(state.isUnfilteredFavorites ? '还没有收藏影片' : '没有符合条件的${_resolvedTitle(state.query)}', textAlign: TextAlign.center, style: theme.displayStyle(scale.font(1.625), color: theme.ink)),
        if (!state.isUnfilteredFavorites) ...[
          SizedBox(height: scale.rem(0.5)),
          Text(filterCount > 0 ? '试试放宽筛选条件' : '片库里暂时还没有内容', textAlign: TextAlign.center, style: theme.bodyStyle(scale.font(1.0), color: theme.ink3)),
        ],
        if (filterCount > 0) ...[
          SizedBox(height: scale.rem(1.5)),
          EvButton.ghost(key: const Key('ev_wall_clear_filters'), small: true, label: '清除全部筛选', onPressed: _resetFilters),
        ],
      ],
    ),
  );

  Widget _buildErrorState(EvTheme theme, EvScale scale, EmbyViewFailure error) => Padding(
    key: const Key('ev_wall_error_state'),
    padding: EdgeInsets.symmetric(vertical: scale.rem(5.0), horizontal: scale.gutter),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(error.reason, textAlign: TextAlign.center, style: theme.displayStyle(scale.font(1.5), color: theme.ink)),
        SizedBox(height: scale.rem(1.25)),
        EvButton.ghost(
          key: const Key('ev_wall_error_retry'),
          focusNode: _errorRetryFocusNode,
          small: true,
          label: '重试',
          onPressed: () => unawaited(_logic?.reload()),
        ),
      ],
    ),
  );
}

/// Sticky poster-wall header mirroring `.wallhead` / `.wallhead.stuck` in
/// `mockups/proto/proto.css`: title and sort/filter tools pin to the top bar on
/// scroll, shrinking the title and shifting tools clear of the top-right buttons.
class _EvWallStickyHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _EvWallStickyHeaderDelegate({
    required this.extent,
    required this.stuckProgress,
    required this.theme,
    required this.scale,
    required this.title,
    required this.showBack,
    required this.tools,
    this.windowDragBuilder,
  });

  final double extent;
  final ValueListenable<double> stuckProgress;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  final EvTheme theme;
  final EvScale scale;
  final String title;
  final bool showBack;
  final Widget tools;
  final WidgetBuilder? windowDragBuilder;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final gutter = scale.gutter;
    // Clear the 2.5rem back button that starts at the gutter, plus a 1.25rem gap.
    final leftPad = showBack && !scale.isBig ? gutter + scale.rem(3.75) : gutter;
    final rightPad = scale.rem(scale.isBig ? 10.25 : 11.25);
    final expandedFont = scale.isBig ? scale.font(2.25) : scale.font(3.0);
    final stuckFont = scale.isBig ? scale.font(1.25) : scale.font(1.375);

    return ValueListenableBuilder<double>(
      valueListenable: stuckProgress,
      builder: (context, t, _) {
        final stuckCurve = EvCurves.out.transform(t);
        final fontSize = ui.lerpDouble(expandedFont, stuckFont, stuckCurve)!;
        final titleStyle = t > 0.65
            ? theme.bodyStyle(fontSize, fontWeight: FontWeight.w600, color: theme.ink, height: 1.1)
            : theme.displayStyle(fontSize, color: theme.ink, height: 1.05);
        final veilAlpha = t * (theme.isPaper ? 0.96 : 0.95);

        return Stack(
          key: const Key('ev_wall_sticky_header'),
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            if (veilAlpha > 0.01)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: -scale.rem(1.75),
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const Key('ev_wall_sticky_veil'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.72, 1.0],
                        colors: [
                          theme.bg.withValues(alpha: veilAlpha),
                          theme.bg.withValues(alpha: veilAlpha * 0.94),
                          theme.bg.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (windowDragBuilder != null)
              Positioned.fill(child: windowDragBuilder!(context)),
            Padding(
              padding: EdgeInsets.only(left: leftPad, right: rightPad),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      key: const Key('ev_wall_title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                  ),
                  SizedBox(width: scale.rem(1.0)),
                  tools,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  bool shouldRebuild(_EvWallStickyHeaderDelegate oldDelegate) =>
      oldDelegate.extent != extent ||
      oldDelegate.stuckProgress != stuckProgress ||
      oldDelegate.theme != theme ||
      oldDelegate.scale != scale ||
      oldDelegate.title != title ||
      oldDelegate.showBack != showBack ||
      oldDelegate.tools != tools ||
      oldDelegate.windowDragBuilder != windowDragBuilder;
}

/// Static, zero-ticker placeholder tile for unpaged grid cells during fast scrolling.
class _WallCardPlaceholder extends StatelessWidget {
  const _WallCardPlaceholder({required this.width, required this.posterHeight});
  final double width, posterHeight;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: width, height: posterHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.fill2, borderRadius: BorderRadius.circular(scale.rem(theme.posterRadius)),
              border: Border.all(color: theme.line, width: 1),
            ),
          ),
        ),
        SizedBox(height: scale.rem(scale.isBig ? 0.375 : 0.5)),
        SizedBox(
          width: width * 0.72, height: scale.rem(0.75),
          child: DecoratedBox(decoration: BoxDecoration(color: theme.fill2, borderRadius: BorderRadius.circular(scale.rem(0.375)))),
        ),
        SizedBox(height: scale.rem(0.25)),
        SizedBox(
          width: width * 0.44, height: scale.rem(0.625),
          child: DecoratedBox(decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.rem(0.3125)))),
        ),
      ],
    );
  }
}

/// Slides the pick list in from the right edge and back out.
class _EvPickListPresence extends StatelessWidget {
  const _EvPickListPresence({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return IgnorePointer(
      ignoring: child == null,
      child: AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 240),
        reverseDuration: still ? Duration.zero : const Duration(milliseconds: 160),
        switchInCurve: EvCurves.out,
        switchOutCurve: EvCurves.soft,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(begin: const Offset(0.12, 0), end: Offset.zero).animate(animation),
            child: child,
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Animated presence wrapper for wall sort & filter popovers (pop-in & smooth dismiss).
class _EvWallPopoverOverlay extends StatefulWidget {
  const _EvWallPopoverOverlay({
    required this.openPopover,
    required this.anchor,
    this.returnFocusNode,
    required this.onDismiss,
    required this.popoverBuilder,
  });

  final _WallPopover openPopover;
  final ({double right, double top})? anchor;
  final FocusNode? returnFocusNode;
  final VoidCallback onDismiss;
  final Widget Function(_WallPopover popover) popoverBuilder;

  @override
  State<_EvWallPopoverOverlay> createState() => _EvWallPopoverOverlayState();
}

class _EvWallPopoverOverlayState extends State<_EvWallPopoverOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 150),
  );
  _WallPopover _visiblePopover = _WallPopover.none;
  ({double right, double top})? _lastAnchor;

  @override
  void initState() {
    super.initState();
    _ctrl.addStatusListener(_handleStatus);
    if (widget.openPopover != _WallPopover.none && widget.anchor != null) {
      _visiblePopover = widget.openPopover;
      _lastAnchor = widget.anchor;
      _ctrl.forward(from: 0.0);
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && widget.openPopover == _WallPopover.none && mounted) {
      setState(() {
        _visiblePopover = _WallPopover.none;
        _lastAnchor = null;
      });
    }
  }

  @override
  void didUpdateWidget(_EvWallPopoverOverlay old) {
    super.didUpdateWidget(old);
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.openPopover != _WallPopover.none) {
      final switched = _visiblePopover != widget.openPopover;
      _visiblePopover = widget.openPopover;
      if (widget.anchor != null) _lastAnchor = widget.anchor;
      if (disableAnim) {
        _ctrl.value = 1.0;
      } else if (switched || _ctrl.status == AnimationStatus.dismissed || _ctrl.status == AnimationStatus.reverse) {
        _ctrl.forward(from: switched ? 0.0 : _ctrl.value);
      }
    } else if (old.openPopover != _WallPopover.none) {
      if (disableAnim) {
        _ctrl.value = 0.0;
        _visiblePopover = _WallPopover.none;
        _lastAnchor = null;
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_handleStatus);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeAnchor = widget.openPopover != _WallPopover.none ? (widget.anchor ?? _lastAnchor) : _lastAnchor;
    if (_visiblePopover == _WallPopover.none || activeAnchor == null) {
      return const SizedBox.shrink();
    }
    final isOpen = widget.openPopover != _WallPopover.none;
    final scale = EvScale.of(context);
    return Positioned.fill(
      child: Stack(
        children: [
          if (isOpen)
            Positioned.fill(
              child: EvModalScrim(
                key: const Key('ev_wall_popover_scrim'),
                onDismiss: widget.onDismiss,
              ),
            ),
          Positioned(
            right: activeAnchor.right,
            top: activeAnchor.top,
            child: IgnorePointer(
              ignoring: !isOpen,
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, child) {
                  final raw = _ctrl.value;
                  final t = _ctrl.status == AnimationStatus.reverse
                      ? EvCurves.soft.transform(raw)
                      : EvCurves.out.transform(raw);
                  return Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, -(1.0 - t) * scale.rem(0.55)),
                      child: Transform.scale(
                        scale: 0.94 + 0.06 * t,
                        alignment: Alignment.topRight,
                        child: child,
                      ),
                    ),
                  );
                },
                child: EvFocusFence(
                  key: ValueKey('ev_wall_popover_fence_$_visiblePopover'),
                  debugLabel: 'ev_wall_popover_fence_$_visiblePopover',
                  onDismiss: widget.onDismiss,
                  returnFocusNode: widget.returnFocusNode,
                  child: widget.popoverBuilder(_visiblePopover),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pill tool button mirroring `.tool.glass` in `.spec/mockups/proto.css`.
class _EvWallToolButton extends StatefulWidget {
  const _EvWallToolButton({
    super.key,
    required this.icon,
    required this.label,
    this.trailing,
    this.badgeCount = 0,
    this.active = false,
    this.animateContent = false,
    this.focusNode,
    required this.onTap,
  });
  final EvIconData icon;
  final String label;
  final Widget? trailing;
  final int badgeCount;
  final bool active;
  final bool animateContent;
  final FocusNode? focusNode;
  final VoidCallback? onTap;

  @override
  State<_EvWallToolButton> createState() => _EvWallToolButtonState();
}

class _EvWallToolButtonState extends State<_EvWallToolButton> {
  bool _hovered = false, _focused = false, _pressed = false;
  bool get _enabled => widget.onTap != null;
  bool get _hi => _enabled && (_hovered || _focused || widget.active);

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final badgeBg = theme.isPaper ? theme.priBg : theme.accent;
    final badgeFg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.bg;
    final iconWidget = EvIcon(
      widget.icon,
      key: ValueKey('ev_wall_tool_icon_${widget.icon.key}'),
      size: scale.rem(1.0625),
      color: theme.ink.withValues(alpha: _hi ? 1.0 : 0.9),
      active: _hi,
    );
    final labelWidget = Text(
      widget.label,
      key: ValueKey('ev_wall_tool_label_${widget.label}'),
      style: theme.bodyStyle(scale.font(0.9375), fontWeight: FontWeight.w500, color: theme.ink),
    );
    return Semantics(
      button: true, enabled: _enabled, focused: _focused, selected: widget.active, label: widget.label,
      child: Focus(
        focusNode: widget.focusNode,
        canRequestFocus: _enabled,
        skipTraversal: !_enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!_enabled || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() { _hovered = false; _pressed = false; }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
            onTap: widget.onTap,
            child: Opacity(
              opacity: _enabled ? 1.0 : 0.45,
              child: AnimatedScale(
                scale: _enabled && _pressed ? 0.95 : (_enabled && (_hovered || _focused) ? 1.03 : 1.0),
              duration: disableAnim ? Duration.zero : (_pressed ? const Duration(milliseconds: 90) : const Duration(milliseconds: 240)),
              curve: _pressed ? EvCurves.soft : EvCurves.spring,
              child: EvGlass(
                borderRadius: BorderRadius.circular(999),
                borderColor: _focused ? theme.focusColor : (widget.active ? theme.fill3 : null),
                child: AnimatedContainer(
                  duration: disableAnim ? Duration.zero : EvDurations.fast,
                  curve: EvCurves.soft,
                  height: scale.tapHeight(2.375),
                  padding: EdgeInsets.symmetric(horizontal: scale.rem(0.9375)),
                  decoration: BoxDecoration(
                    color: _hi ? theme.fill3.withValues(alpha: theme.isPaper ? 0.65 : 0.55) : const Color(0x00000000),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedScale(
                        scale: _hovered ? 1.08 : 1.0,
                        duration: disableAnim ? Duration.zero : EvDurations.fast,
                        curve: EvCurves.spring,
                        child: widget.animateContent
                            ? AnimatedSwitcher(
                                duration: disableAnim ? Duration.zero : EvDurations.fast,
                                switchInCurve: EvCurves.out,
                                switchOutCurve: EvCurves.soft,
                                transitionBuilder: (child, anim) => FadeTransition(
                                  opacity: anim,
                                  child: ScaleTransition(scale: Tween<double>(begin: 0.82, end: 1.0).animate(anim), child: child),
                                ),
                                child: iconWidget,
                              )
                            : iconWidget,
                      ),
                      SizedBox(width: scale.rem(0.5)),
                      if (widget.animateContent)
                        AnimatedSwitcher(
                          duration: disableAnim ? Duration.zero : EvDurations.fast,
                          switchInCurve: EvCurves.out,
                          switchOutCurve: EvCurves.soft,
                          child: labelWidget,
                        )
                      else
                        labelWidget,
                      AnimatedSwitcher(
                        duration: disableAnim ? Duration.zero : EvDurations.fast,
                        switchInCurve: EvCurves.spring,
                        switchOutCurve: EvCurves.soft,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: ScaleTransition(scale: Tween<double>(begin: 0.6, end: 1.0).animate(anim), child: child),
                        ),
                        child: widget.badgeCount > 0
                            ? Padding(
                                key: ValueKey('ev_wall_badge_${widget.badgeCount}'),
                                padding: EdgeInsets.only(left: scale.rem(0.5)),
                                child: Container(
                                  key: const Key('ev_wall_filter_badge'),
                                  constraints: BoxConstraints(minWidth: scale.rem(1.25)),
                                  height: scale.rem(1.25),
                                  padding: EdgeInsets.symmetric(horizontal: scale.rem(0.3)),
                                  decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(999)),
                                  alignment: Alignment.center,
                                  child: Text('${widget.badgeCount}', style: theme.bodyStyle(scale.font(0.75), fontWeight: FontWeight.w700, color: badgeFg, height: 1.0)),
                                ),
                              )
                            : const SizedBox.shrink(key: ValueKey('ev_wall_badge_none')),
                      ),
                      if (widget.trailing != null) ...[SizedBox(width: scale.rem(0.4)), widget.trailing!],
                    ],
                  ),
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }
}
