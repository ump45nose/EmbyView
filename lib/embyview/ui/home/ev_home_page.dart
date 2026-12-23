import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/home/featured_wall_logic.dart';
import 'package:moonfin/embyview/logic/home/home_logic.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_picker.dart';
import 'package:moonfin/embyview/ui/home/ev_hero.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Optional forced state for tests and the demo screenshot launcher.
enum EvHomeForcedState { empty, error }

/// Unified EmbyView home page:
/// - Hero driven by the first row (Continue Watching when present, otherwise
///   the first non-empty shelf); no carousel and no pagination dots.
/// - `↓` from hero `▶` shifts hero + shelves up (`_leadFocused`) to reveal the
///   full first row without scrolling or dimming the backdrop; `←` / `→` in the
///   first row updates the hero; `↑` returns to `▶`; `↓` moves to the G8
///   [EvFeaturedWall] and shelves below.
class EvHomePage extends StatefulWidget {
  const EvHomePage({
    super.key,
    this.enableAnimations = true,
    this.enableAutoRetry = true,
    this.autoRetryInterval = const Duration(seconds: 10),
    this.forcedState,
  });

  final bool enableAnimations;
  final bool enableAutoRetry;
  final Duration autoRetryInterval;
  final EvHomeForcedState? forcedState;

  @override
  State<EvHomePage> createState() => _EvHomePageState();
}

class _EvHomePageState extends State<EvHomePage> {
  final _versions = EvVersionPicker();
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<MediaCard?> _previewCard = ValueNotifier<MediaCard?>(null);
  final FocusNode _heroFocusHost = FocusNode(
    skipTraversal: true,
    debugLabel: 'ev_home_hero_host',
  );
  final FocusNode _heroPlayFocus = FocusNode(debugLabel: 'ev_home_hero_play');
  final FocusNode _featuredWallFocus = FocusNode(debugLabel: 'ev_home_featured_wall');
  final Map<int, FocusNode> _leadFocusNodes = <int, FocusNode>{};
  final Map<String, bool> _favoriteOverrides = <String, bool>{};
  final GlobalKey _leadShelfKey = GlobalKey();
  bool _prefetchedRails = false;
  Timer? _prefetchTimer;

  EvScope? _scope;
  EmbyViewServices? _attachedServices;
  HomeLogic? _logic;
  HomeData? _lastHome;
  Object? _lastError;
  bool _wasVisible = true;
  bool _pendingZoneSync = false;
  Timer? _clearInteractionTimer;

  int _leadIndex = 0;
  bool _leadFocused = false;
  double _leadShiftPx = 0.0;
  double _currentShift = 0.0;
  bool _snapShiftToZero = false;
  HomeRecommendation? _activeHero;
  MediaCard? _hoveredCard;
  MediaCard? _focusedCard;
  String? _activeInteractionCardId;
  bool _heroFocused = false;
  bool _initialHeroFocused = false;
  bool _wasHeroVisible = true;
  EvHomeForcedState? _activeForcedState;

  @override
  void initState() {
    super.initState();
    _activeForcedState = widget.forcedState;
    _scrollController.addListener(_onScroll);
    _previewCard.addListener(_onPreviewCardChanged);
  }

  void _onPreviewCardChanged() {
    _syncBrowseBgm(_scope, immediate: true);
  }

  /// Resolves the ordered hero items driven by the first shelf row on Home.
  /// When [HomeData.continueWatching] is non-empty, it drives the hero;
  /// otherwise falls back to [HomeData.recommendations] and then the first shelf.
  List<HomeRecommendation> _leadRecommendations(HomeData? home) {
    if (home == null) return const [];
    if (home.continueWatching.isNotEmpty) {
      return [
        for (final r in home.continueWatching)
          HomeRecommendation(
            card: r.card,
            reason: RecommendationReason.continueWatching,
            resume: r,
          ),
      ];
    }
    if (home.recommendations.isNotEmpty) return home.recommendations;
    final firstShelf = [
      home.recentMovies,
      home.anime,
      home.series,
      home.collections,
      home.documentaries,
    ].where((s) => s != null && s.items.isNotEmpty).firstOrNull;
    if (firstShelf != null) {
      return [
        for (final c in firstShelf.items)
          HomeRecommendation(card: c, reason: RecommendationReason.daily),
      ];
    }
    return const [];
  }

  String? _leadSectionKey(HomeData? home) {
    if (home == null) return null;
    if (home.continueWatching.isNotEmpty) return 'continue';
    if (home.recentMovies?.items.isNotEmpty ?? false) return 'recent';
    if (home.anime?.items.isNotEmpty ?? false) return 'anime';
    if (home.series?.items.isNotEmpty ?? false) return 'series';
    if (home.collections?.items.isNotEmpty ?? false) return 'collections';
    if (home.documentaries?.items.isNotEmpty ?? false) return 'docs';
    return null;
  }

  FocusNode _leadNodeFor(int index) => _leadFocusNodes.putIfAbsent(
    index,
    () => FocusNode(debugLabel: 'ev_home_lead_$index'),
  );

  void _disposeLeadNodes() {
    for (final node in _leadFocusNodes.values) {
      node.dispose();
    }
    _leadFocusNodes.clear();
  }

  void _rebuildLogic(EvScope scope) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    final logic = HomeLogic(
      services: scope.services,
      cache: scope.shell.homeCache,
      enableAutoRetry: widget.enableAutoRetry,
      autoRetryInterval: widget.autoRetryInterval,
    );
    logic.addListener(_onLogicChanged);
    if (!_wasVisible) logic.setVisible(false);
    _logic = logic;
    _lastHome = logic.state.home;
    _lastError = logic.state.error;
    final leads = _leadRecommendations(logic.state.home);
    _leadIndex = 0;
    _activeHero = leads.firstOrNull;
    _pendingZoneSync = false;
  }

  @override
  void didUpdateWidget(EvHomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.forcedState != widget.forcedState) {
      _activeForcedState = widget.forcedState;
      _applyForcedOrLoad();
    } else if (oldWidget.enableAutoRetry != widget.enableAutoRetry ||
        oldWidget.autoRetryInterval != widget.autoRetryInterval) {
      final scope = _scope;
      if (scope != null) {
        _rebuildLogic(scope);
        _applyForcedOrLoad();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context);
    final changed =
        _scope == null || !identical(_attachedServices, scope.services);
    if (!identical(_scope?.shell, scope.shell)) {
      if (identical(_scope?.shell.onRetryHome, _handleNoticeRetry)) {
        _scope!.shell.onRetryHome = null;
      }
      _scope?.shell.unregisterPrimaryActionFocus(this);
      scope.shell.onRetryHome = _handleNoticeRetry;
      scope.shell.registerPrimaryActionFocus(this, _focusHeroPlay);
    }
    _scope = scope;
    final visible = TickerMode.valuesOf(context).enabled;
    if (!changed) {
      if (!visible && _wasVisible) {
        _logic?.setVisible(false);
      } else if (visible && !_wasVisible && _activeForcedState == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              TickerMode.valuesOf(context).enabled &&
              _activeForcedState == null) {
            _logic?.setVisible(true);
          }
        });
      }
      _wasVisible = visible;
      _syncBrowseBgm(scope, visible: visible);
      return;
    }

    final sessionChanged =
        _attachedServices != null &&
        _attachedServices!.sessionId != scope.services.sessionId;
    if (sessionChanged) {
      scope.shell.clearHomeCache();
      _prefetchedRails = false;
      _prefetchTimer?.cancel();
      _prefetchTimer = null;
      _favoriteOverrides.clear();
    }

    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = null;
    if (_activeInteractionCardId != null) {
      scope.immersion.onCardHoverEnd(cardId: _activeInteractionCardId);
      _activeInteractionCardId = null;
    }
    _hoveredCard = null;
    _focusedCard = null;
    _heroFocused = false;
    _leadFocused = false;
    _leadIndex = 0;
    _initialHeroFocused = false;
    _wasHeroVisible = true;
    _previewCard.value = null;
    _attachedServices = scope.services;
    _wasVisible = visible;
    _rebuildLogic(scope);

    _applyForcedOrLoad(initial: true);
    _syncBrowseBgm(scope, visible: visible);
  }

  void _syncBrowseBgm(
    EvScope? scope, {
    bool? visible,
    bool immediate = false,
  }) {
    if (scope == null || !mounted) return;
    final state = _logic?.state;
    final isVisible = visible ?? TickerMode.valuesOf(context).enabled;
    final active =
        isVisible &&
        scope.shell.current is EvHomeDestination &&
        (state == null ||
            (!_isShowingEmptyCard(state) && !_isShowingErrorCard(state))) &&
        _activeForcedState == null;
    scope.immersion.syncBrowseBgm(
      owner: this,
      active: active,
      heroCard: active ? (_previewCard.value ?? _activeHero?.card) : null,
      immediate: immediate,
    );
  }

  void _applyForcedOrLoad({bool initial = false}) {
    final scope = _scope;
    if (scope == null) return;
    if (_activeForcedState == EvHomeForcedState.empty) {
      _logic?.markStale();
      _setHasVisibleLibraries(scope.shell, false);
      _enterCalmStage(scope);
      return;
    }
    if (_activeForcedState == EvHomeForcedState.error) {
      _logic?.markStale();
      _setHasVisibleLibraries(scope.shell, true);
      _enterCalmStage(scope);
      return;
    }
    if (initial) {
      final cachedBackdrop = _activeHero?.card.art.stage;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || scope.shell.current is! EvHomeDestination) return;
        if (_logic?.state.home != null && cachedBackdrop == null) return;
        scope.stage
          ..clearPreviewBackdrop()
          ..setAmbientColor(null)
          ..setVeilLifted(false)
          ..setMode(EvStageMode.hero)
          ..setBaseBackdrop(cachedBackdrop)
          ..setScrollProgress(0.0);
        scope.shell.setScrollOffset(0.0);
      });
      if (_logic?.state.home != null && !_logic!.state.emptyLibraries) {
        _scheduleInitialHeroFocus();
      }
    }
    unawaited(_logic?.load());
  }

  void _runAfterBuild(VoidCallback action) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => action());
    } else {
      action();
    }
  }

  void _enterCalmStage(EvScope scope) {
    _runAfterBuild(() {
      if (!mounted) return;
      scope.stage
        ..setMode(EvStageMode.ambient)
        ..setBaseBackdrop(null)
        ..setScrollProgress(0.0)
        ..setVeilLifted(false);
      scope.shell.setScrollOffset(0.0);
    });
  }

  void _setHasVisibleLibraries(EvShellController shell, bool visible) {
    if (shell.hasVisibleLibraries == visible) return;
    _runAfterBuild(() {
      if (mounted) shell.hasVisibleLibraries = visible;
    });
  }

  void _setShellZones(EvShellController shell, List<ZoneTile> zones) {
    _runAfterBuild(() {
      if (mounted) shell.setZones(zones);
    });
  }

  bool _isShowingEmptyCard(HomeState state) =>
      _activeForcedState == EvHomeForcedState.empty ||
      (_activeForcedState == null &&
          !state.loading &&
          state.error == null &&
          (state.emptyLibraries || state.home == null));

  bool _isShowingErrorCard(HomeState state) =>
      _activeForcedState == EvHomeForcedState.error ||
      (_activeForcedState == null && state.showingError);

  void _onLogicChanged() {
    final scope = _scope, logic = _logic;
    if (!mounted ||
        scope == null ||
        logic == null ||
        _activeForcedState != null) {
      return;
    }
    final state = logic.state;
    final errorChanged = !identical(state.error, _lastError);
    _lastError = state.error;
    if (state.showingError) {
      if (errorChanged) {
        _enterCalmStage(scope);
        _syncBrowseBgm(scope);
      }
      return;
    }
    if (state.error != null) {
      if (errorChanged && scope.shell.notice?.kind != EvNoticeKind.offline) {
        _runAfterBuild(() {
          if (mounted && scope.shell.notice?.kind != EvNoticeKind.offline) {
            scope.shell.showOfflineNotice(
              serverName: state.account.serverName,
              triedAddressCount: state.triedAddressCount,
              autoTick: widget.enableAutoRetry,
            );
          }
        });
      }
      return;
    }
    if (!state.loading && state.emptyLibraries) {
      _lastHome = state.home;
      _activeHero = null;
      _leadIndex = 0;
      _leadFocused = false;
      _previewCard.value = null;
      _setHasVisibleLibraries(scope.shell, false);
      _enterCalmStage(scope);
      if (scope.shell.notice?.kind == EvNoticeKind.offline) {
        _runAfterBuild(() {
          if (mounted && scope.shell.notice?.kind == EvNoticeKind.offline) {
            scope.shell.dismissNotice();
          }
        });
      }
      _syncBrowseBgm(scope);
      return;
    }
    final result = state.home;
    if (result != null && !state.emptyLibraries) {
      if (state.zones.isNotEmpty &&
          (_pendingZoneSync || scope.shell.zones.isEmpty)) {
        _pendingZoneSync = false;
        _setShellZones(scope.shell, state.zones);
      }
      if (!_prefetchedRails && state.zones.isNotEmpty) {
        _prefetchedRails = true;
        _prefetchTimer?.cancel();
        _prefetchTimer = Timer(const Duration(milliseconds: 300), () {
          _prefetchTimer = null;
          if (mounted) unawaited(_scope?.shell.navLogic?.prefetchZoneRails());
        });
      }
      if (!identical(result, _lastHome)) {
        _lastHome = result;
        final leads = _leadRecommendations(result);
        final activeId = _activeHero?.card.id;
        final preservedIdx = activeId == null
            ? -1
            : leads.indexWhere((r) => r.card.id == activeId);
        _leadIndex = preservedIdx >= 0 ? preservedIdx : 0;
        final nextHero = leads.isEmpty ? null : leads[_leadIndex];
        _activeHero = nextHero;
        _dropStalePreview();
        _setHasVisibleLibraries(scope.shell, true);
        if (scope.shell.notice?.kind == EvNoticeKind.offline) {
          _runAfterBuild(() {
            if (mounted && scope.shell.notice?.kind == EvNoticeKind.offline) {
              scope.shell.dismissNotice();
            }
          });
        }
        if (scope.shell.current is EvHomeDestination &&
            TickerMode.valuesOf(context).enabled) {
          scope.stage
            ..setMode(nextHero != null ? EvStageMode.hero : EvStageMode.ambient)
            ..setBaseBackdrop(nextHero?.card.art.stage);
          if (nextHero != null) _scheduleInitialHeroFocus();
        }
        _syncBrowseBgm(scope);
      }
    }
  }

  void _handleNoticeRetry() {
    if (!mounted) return;
    if (_activeForcedState != null) setState(() => _activeForcedState = null);
    unawaited(_logic?.load(allowFailover: false));
  }

  void _handleRecheck() {
    if (_activeForcedState != null) setState(() => _activeForcedState = null);
    _pendingZoneSync = true;
    unawaited(_logic?.load(refreshZones: true));
  }

  void _handleRetryError() {
    if (_activeForcedState != null) setState(() => _activeForcedState = null);
    unawaited(_logic?.retry());
  }

  void _openServerSettings() {
    final shell = _scope?.shell;
    (shell?.onOpenServerSettings ?? shell?.onOpenSettings)?.call();
  }

  void _openUsers() => _scope?.shell.onOpenUsers?.call();

  bool get _isHeroVisible {
    if (!_scrollController.hasClients) return true;
    final pos = _scrollController.position;
    final vh = pos.hasViewportDimension && pos.viewportDimension > 0
        ? pos.viewportDimension
        : MediaQuery.sizeOf(context).height;
    return pos.pixels < vh * 0.2;
  }

  void _onScroll() {
    final scope = _scope;
    if (scope == null || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels > 4.0 && _leadFocused) _setLeadFocused(false);
    final vh = pos.hasViewportDimension && pos.viewportDimension > 0
        ? pos.viewportDimension
        : 900.0;
    scope.shell.setScrollOffset(pos.pixels);
    scope.stage.setScrollProgress((pos.pixels / (vh * 0.5)).clamp(0.0, 1.0));
    final heroVisible = _isHeroVisible;
    if (!heroVisible && _previewCard.value != null) _previewCard.value = null;
    if (!_wasHeroVisible && heroVisible) {
      final active = _hoveredCard ?? _focusedCard;
      if (active != null) {
        _activeInteractionCardId = null;
        _activateInteraction(active);
      }
    }
    _wasHeroVisible = heroVisible;
  }

  void _activateInteraction(MediaCard card) {
    final scope = _scope;
    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = null;
    if (scope == null || _activeInteractionCardId == card.id) return;
    _activeInteractionCardId = card.id;
    final scrolledDown = !_isHeroVisible;
    scope.immersion.onCardHoverStart(
      card,
      scrolledDown: scrolledDown,
      allowVideo: !(scrolledDown && EvTheme.of(context).isPaper),
      onBackdropReady: () {
        if (mounted && _activeInteractionCardId == card.id && _isHeroVisible) {
          _previewCard.value = card;
        }
      },
    );
  }

  void _scheduleClearInteraction(String cardId, {bool ignoreHeroFocus = false}) {
    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = Timer(const Duration(milliseconds: 50), () {
      _clearInteractionTimer = null;
      if (!mounted) return;
      if (_hoveredCard != null ||
          _focusedCard != null ||
          (!ignoreHeroFocus && _heroFocused)) {
        return;
      }
      _clearInteraction(cardId);
    });
  }

  void _clearInteraction(String cardId) {
    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = null;
    final scope = _scope;
    if (scope == null || _activeInteractionCardId != cardId) return;
    _activeInteractionCardId = null;
    scope.immersion.onCardHoverEnd(cardId: cardId);
    if (_previewCard.value != null) _previewCard.value = null;
  }

  /// A data refresh must not reset the hero text alone: while a card is still
  /// focused, the backdrop behind it stays on that card.
  void _dropStalePreview() {
    final id = _activeInteractionCardId;
    if (id != null && id == (_hoveredCard ?? _focusedCard)?.id) return;
    if (id != null) _clearInteraction(id);
    _previewCard.value = null;
  }

  void _onCardHover(MediaCard card, bool active) {
    if (active) {
      _hoveredCard = card;
      _activateInteraction(card);
    } else if (_hoveredCard?.id == card.id) {
      _hoveredCard = null;
      if (_focusedCard != null) {
        _activateInteraction(_focusedCard!);
      } else {
        _scheduleClearInteraction(card.id, ignoreHeroFocus: true);
      }
    }
  }

  void _onCardFocus(MediaCard card, bool active) {
    if (active) {
      _focusedCard = card;
      _activateInteraction(card);
    } else if (_focusedCard?.id == card.id) {
      _focusedCard = null;
      if (_hoveredCard != null) {
        _activateInteraction(_hoveredCard!);
      } else {
        _scheduleClearInteraction(card.id);
      }
    }
  }

  double _computeLeadShift(EvScale scale) {
    final shelfBox = _leadShelfKey.currentContext?.findRenderObject() as RenderBox?;
    if (shelfBox != null && shelfBox.hasSize) {
      return math.max(0.0, shelfBox.size.height - scale.peek + scale.rem(0.5));
    }
    return scale.rem(scale.isBig ? 12.0 : 14.0);
  }

  void _setLeadFocused(bool focused) {
    if (!mounted) return;
    if (focused) _snapShiftToZero = false;
    final nextShift = focused ? _computeLeadShift(EvScale.of(context)) : 0.0;
    if (_leadFocused == focused && (nextShift - _leadShiftPx).abs() < 0.5) {
      return;
    }
    setState(() {
      _leadFocused = focused;
      _leadShiftPx = nextShift;
    });
  }

  void _selectLeadIndex(int index) {
    final leads = _leadRecommendations(_logic?.state.home);
    if (leads.isEmpty) return;
    final clamped = index.clamp(0, leads.length - 1);
    final rec = leads[clamped];
    final changed = _leadIndex != clamped || _activeHero?.card.id != rec.card.id;
    _leadIndex = clamped;
    _activeHero = rec;
    if (_previewCard.value != null) _previewCard.value = null;
    if (changed) {
      final scope = _scope;
      if (scope != null && scope.shell.current is EvHomeDestination) {
        scope.stage.setBaseBackdrop(rec.card.art.stage);
      }
      _syncBrowseBgm(scope);
      if (mounted) setState(() {});
    }
  }

  void _enterLeadFromHero() {
    final leads = _leadRecommendations(_logic?.state.home);
    if (leads.isEmpty) return;
    final idx = _leadIndex.clamp(0, leads.length - 1);
    _setLeadFocused(true);
    final node = _leadNodeFor(idx);
    if (node.canRequestFocus) {
      node.requestFocus();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && node.canRequestFocus) node.requestFocus();
      });
    }
  }

  void _onLeadCardFocus(int index, MediaCard card, bool focused) {
    if (focused) {
      _selectLeadIndex(index);
      _setLeadFocused(true);
      if (_scrollController.hasClients && _scrollController.offset > 1.0) {
        unawaited(
          _scrollController.animateTo(
            0.0,
            duration: EvDurations.medium,
            curve: EvCurves.out,
          ),
        );
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final anyLeadFocused = _leadFocusNodes.values.any((n) => n.hasFocus);
        if (!anyLeadFocused) _setLeadFocused(false);
      });
    }
  }

  KeyEventResult _onLeadCardKey(int index, int count, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (index > 0) {
        _leadNodeFor(index - 1).requestFocus();
      } else {
        _scope?.shell.navLogic?.expandRail();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (index + 1 < count) {
        _leadNodeFor(index + 1).requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _setLeadFocused(false);
      if (_scrollController.hasClients && _scrollController.offset > 1.0) {
        unawaited(
          _scrollController.animateTo(
            0.0,
            duration: EvDurations.medium,
            curve: EvCurves.out,
          ),
        );
      }
      _focusHeroPlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final compensate = _currentShift;
      _snapShiftToZero = true;
      _setLeadFocused(false);
      if (compensate > 0.5 && _scrollController.hasClients) {
        final target = (_scrollController.offset + compensate)
            .clamp(0.0, _scrollController.position.maxScrollExtent);
        _scrollController.jumpTo(target);
      }
      if (_featuredWallFocus.canRequestFocus) {
        _featuredWallFocus.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  void _handleToggleFavorite(HomeRecommendation rec, bool next) {
    setState(() => _favoriteOverrides[rec.card.id] = next);
    unawaited(_logic?.setFavorite(rec.card.id, next).then((ok) {
      if (!ok && mounted) {
        setState(() => _favoriteOverrides.remove(rec.card.id));
      }
    }));
  }

  void _openDetail(MediaCard card) => _scope?.shell.openCard(card);

  bool _focusHeroPlay() {
    if (!mounted || !_heroPlayFocus.canRequestFocus) return false;
    _heroPlayFocus.requestFocus();
    return true;
  }

  void _scheduleInitialHeroFocus() {
    if (_initialHeroFocused) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _initialHeroFocused) return;
      final scope = _scope;
      if (scope == null ||
          scope.shell.current is! EvHomeDestination ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      if (scope.shell.hasModalBlock ||
          scope.shell.navLogic?.state.railMode == NavRailMode.expanded ||
          EvFocusFenceRegistry.maybeOf(context)?.hasActiveFence == true ||
          EvKeyMapper.isTextInputFocused()) {
        return;
      }
      if (_heroPlayFocus.context != null && _heroPlayFocus.canRequestFocus) {
        _initialHeroFocused = true;
        _heroPlayFocus.requestFocus();
      }
    });
  }

  Future<void> _play(PlayTarget target, CardArtwork art, {Rect? origin}) async {
    final selected = await _versions.choose(context, _scope?.services, target);
    if (!mounted || selected == null) return;
    await EvPlayer.open(context, selected, origin: origin, art: art);
  }

  @override
  void dispose() {
    _prefetchTimer?.cancel();
    _prefetchTimer = null;
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = null;
    if (identical(_scope?.shell.onRetryHome, _handleNoticeRetry)) {
      _scope!.shell.onRetryHome = null;
    }
    _scope?.shell.unregisterPrimaryActionFocus(this);
    if (_activeInteractionCardId != null) {
      _scope?.immersion.onCardHoverEnd(cardId: _activeInteractionCardId);
    }
    _scope?.immersion.syncBrowseBgm(owner: this, active: false);
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _previewCard
      ..removeListener(_onPreviewCardChanged)
      ..dispose();
    _heroFocusHost.dispose();
    _heroPlayFocus.dispose();
    _featuredWallFocus.dispose();
    _disposeLeadNodes();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = EvScale.of(context), logic = _logic!;

    return ListenableBuilder(
      listenable: logic,
      builder: (context, _) {
        final state = logic.state;
        final home = state.home;

        if (_isShowingErrorCard(state)) {
          return EvHomeStateCard.error(
            serverName: state.account.serverName,
            triedAddressCount: state.triedAddressCount,
            retryIntervalSeconds: math.max(1, widget.autoRetryInterval.inSeconds),
            onRetry: _handleRetryError,
            onServerSettings: _openServerSettings,
            onSwitchUser: _openUsers,
            animate: widget.enableAnimations,
          );
        }

        if (_isShowingEmptyCard(state)) {
          return EvHomeStateCard.empty(
            username: state.account.current?.displayName ?? '',
            onRecheck: _handleRecheck,
            onSwitchUser: _openUsers,
            animate: widget.enableAnimations,
          );
        }

        final leads = _leadRecommendations(home);
        final leadKey = _leadSectionKey(home);
        final activeHero =
            _activeHero ??
            (leads.isEmpty ? null : leads[_leadIndex.clamp(0, leads.length - 1)]);
        final sectionBuilders = home != null
            ? _buildSectionBuilders(home, state.seriesSort, leadKey)
            : const <WidgetBuilder>[];

        final disableAnim =
            !widget.enableAnimations ||
            (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
        final targetShift = _leadFocused ? _leadShiftPx : 0.0;

        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetShift),
          duration: (disableAnim || _snapShiftToZero)
              ? Duration.zero
              : const Duration(milliseconds: 450),
          curve: EvCurves.out,
          builder: (_, shift, _) {
            _currentShift = shift;
            Widget shifted(Widget child, {Key? key}) => Transform.translate(
              key: key,
              offset: Offset(0, -shift),
              child: child,
            );
            return ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: CustomScrollView(
                key: const Key('ev_home_scroller'),
                controller: _scrollController,
                scrollCacheExtent: const ScrollCacheExtent.pixels(800.0),
                slivers: [
                  SliverToBoxAdapter(
                    child: shifted(
                      key: const Key('ev_home_lead_shift'),
                      state.loading && home == null
                          ? SizedBox(height: math.max(0.0, scale.vh(100) - scale.peek))
                          : Focus(
                              focusNode: _heroFocusHost,
                              canRequestFocus: false,
                              skipTraversal: true,
                              onFocusChange: (focused) {
                                _heroFocused = focused;
                                if (focused) {
                                  _clearInteractionTimer?.cancel();
                                  _clearInteractionTimer = null;
                                } else if (_hoveredCard == null &&
                                    _focusedCard == null &&
                                    _activeInteractionCardId != null) {
                                  _scheduleClearInteraction(_activeInteractionCardId!);
                                }
                              },
                              child: ValueListenableBuilder<MediaCard?>(
                                valueListenable: _previewCard,
                                builder: (_, preview, _) {
                                  final shownCard = preview ?? activeHero?.card;
                                  return EvHero(
                                    active: activeHero,
                                    previewCard: preview,
                                    isFavorite: shownCard != null
                                        ? (_favoriteOverrides[shownCard.id] ??
                                              shownCard.favorite == true)
                                        : null,
                                    enableAnimations: widget.enableAnimations,
                                    playFocusNode: _heroPlayFocus,
                                    onOpenRail: () =>
                                        _scope?.shell.navLogic?.expandRail(),
                                    onDownToLead: leads.isNotEmpty
                                        ? _enterLeadFromHero
                                        : null,
                                    onDetail: () {
                                      final card = preview ?? activeHero?.card;
                                      if (card != null) _openDetail(card);
                                    },
                                    onPlay: (rec, origin) => _play(
                                      rec.resume?.target ??
                                          PlayTarget(itemId: rec.card.id),
                                      rec.card.art,
                                      origin: origin,
                                    ),
                                    onRestart: (rec, origin) {
                                      final base = rec.resume?.target;
                                      _play(
                                        PlayTarget(
                                          itemId: base?.itemId ?? rec.card.id,
                                          startAt: Duration.zero,
                                          seriesId: base?.seriesId ?? rec.card.seriesId,
                                          seasonId: base?.seasonId ?? rec.card.seasonId,
                                          episodeNumber:
                                              base?.episodeNumber ?? rec.card.episodeNumber,
                                        ),
                                        rec.card.art,
                                        origin: origin,
                                      );
                                    },
                                    onToggleFavorite: _handleToggleFavorite,
                                    onDownload: (rec) => _openDetail(rec.card),
                                  );
                                },
                              ),
                            ),
                    ),
                  ),
                  if (state.loading && home == null)
                    SliverPadding(
                      padding: EdgeInsets.only(bottom: scale.rem(6.0)),
                      sliver: const SliverToBoxAdapter(
                        child: Column(
                          key: Key('ev_home_skeletons'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            EvShelfSkeleton(style: EvCardStyle.landscape, count: 5),
                            EvShelfSkeleton(style: EvCardStyle.poster, count: 9),
                            EvShelfSkeleton(style: EvCardStyle.poster, count: 9),
                          ],
                        ),
                      ),
                    )
                  else if (home != null)
                    SliverPadding(
                      padding: EdgeInsets.only(bottom: scale.rem(6.0)),
                      sliver: SliverList.builder(
                        key: const Key('ev_home_sections'),
                        itemCount: sectionBuilders.length,
                        itemBuilder: (context, index) =>
                            shifted(sectionBuilders[index](context)),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  List<WidgetBuilder> _buildSectionBuilders(
    HomeData home,
    ShelfSort seriesSort,
    String? leadKey,
  ) {
    final sortLabel = switch (seriesSort) {
      ShelfSort.added => '最近添加',
      ShelfSort.score => '评分最高',
      ShelfSort.title => '按标题',
    };
    final resumeById = {for (final r in home.continueWatching) r.card.id: r};
    final featuredGroups = resolveFeaturedWallGroups(home);

    Widget wrapLead(bool isLead, Widget child) => isLead
        ? EvStaggerRise(
            key: const ValueKey('ev_home_lead_stagger'),
            index: 4,
            enabled: widget.enableAnimations,
            child: KeyedSubtree(key: _leadShelfKey, child: child),
          )
        : child;

    Widget shelf(
      Key key,
      String sectionId,
      HomeShelf s,
      EvCardStyle style, {
      String? title,
      String? badge,
    }) {
      final isLead = leadKey == sectionId;
      final resolvedTitle = title ?? (s.title.isNotEmpty ? s.title : '');
      final itemCount = s.items.length;
      return wrapLead(
        isLead,
        EvShelf(
          key: key,
          title: resolvedTitle,
          badge: badge,
          items: s.items,
          style: style,
          onMoreTap: s.more != null
              ? () => _scope?.shell.openWall(
                  s.more!,
                  title: s.title.isNotEmpty ? s.title : resolvedTitle,
                )
              : null,
          onCardTap: _openDetail,
          onCardPlay: (c) => _play(PlayTarget(itemId: c.id), c.art),
          onCardHoverChanged: isLead ? null : _onCardHover,
          onCardFocusChanged: isLead
              ? (c, f) {
                  final idx = s.items.indexWhere((x) => x.id == c.id);
                  if (idx >= 0) _onLeadCardFocus(idx, c, f);
                }
              : _onCardFocus,
          cardFocusNodeBuilder: isLead ? _leadNodeFor : null,
          onCardKeyEvent: isLead
              ? (i, e) => _onLeadCardKey(i, itemCount, e)
              : null,
        ),
      );
    }

    final shelves = <WidgetBuilder>[
      if (home.continueWatching.isNotEmpty)
        (_) => wrapLead(
          leadKey == 'continue',
          EvShelf(
            key: const Key('ev_home_section_continue'),
            title: '继续观看',
            resumeItems: home.continueWatching,
            style: EvCardStyle.landscape,
            onCardTap: _openDetail,
            onCardPlay: (c) => _play(
              resumeById[c.id]?.target ?? PlayTarget(itemId: c.id),
              c.art,
            ),
            onCardHoverChanged: null,
            onCardFocusChanged: (c, f) {
              final idx = home.continueWatching.indexWhere(
                (r) => r.card.id == c.id,
              );
              if (idx >= 0) _onLeadCardFocus(idx, c, f);
            },
            cardFocusNodeBuilder: _leadNodeFor,
            onCardKeyEvent: (i, e) =>
                _onLeadCardKey(i, home.continueWatching.length, e),
          ),
        ),
      if (home.recentMovies != null && home.recentMovies!.items.isNotEmpty)
        (_) => shelf(
          const Key('ev_home_section_recent'),
          'recent',
          home.recentMovies!,
          EvCardStyle.poster,
          title: '最近添加',
          badge: home.recentMovies!.title.isNotEmpty &&
                  home.recentMovies!.title != '最近添加'
              ? home.recentMovies!.title
              : '电影',
        ),
      if (home.series != null && home.series!.items.isNotEmpty)
        (_) => shelf(
          const Key('ev_home_section_series'),
          'series',
          home.series!,
          EvCardStyle.poster,
          title: home.series!.title.isNotEmpty ? home.series!.title : '剧集',
          badge: sortLabel,
        ),
      if (home.anime != null && home.anime!.items.isNotEmpty)
        (_) => shelf(
          const Key('ev_home_section_anime'),
          'anime',
          home.anime!,
          EvCardStyle.poster,
          title: home.anime!.title.isNotEmpty ? home.anime!.title : '番剧',
          badge: sortLabel,
        ),
      if (home.collections != null && home.collections!.items.isNotEmpty)
        (_) => shelf(
          const Key('ev_home_section_collections'),
          'collections',
          home.collections!,
          EvCardStyle.collection,
          title: home.collections!.title.isNotEmpty
              ? home.collections!.title
              : '合集',
        ),
      if (home.documentaries != null && home.documentaries!.items.isNotEmpty)
        (_) => shelf(
          const Key('ev_home_section_docs'),
          'docs',
          home.documentaries!,
          EvCardStyle.landscape,
          title: home.documentaries!.title.isNotEmpty
              ? home.documentaries!.title
              : '纪录片',
        ),
    ];

    if (featuredGroups.isNotEmpty) {
      Widget featuredBuilder(BuildContext _) => EvFeaturedWall(
        key: const Key('ev_home_section_featured_wall'),
        groups: featuredGroups,
        focusNode: _featuredWallFocus,
        enableAnimations: widget.enableAnimations,
        onOpenGroup: (g) => _scope?.shell.openWall(
          g.query,
          title: featuredWallTitle(g.feature),
        ),
        onOpenRail: () => _scope?.shell.navLogic?.expandRail(),
        onMoveUp: _enterLeadFromHero,
      );
      // Place directly below the first row (Continue Watching when present,
      // otherwise after the first shelf) so the peeking row is always a shelf.
      final insertAt = shelves.isEmpty ? 0 : 1;
      shelves.insert(insertAt, featuredBuilder);
    }

    return shelves;
  }
}
