import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/zone/zone_logic.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_picker.dart';
import 'package:moonfin/embyview/ui/home/ev_hero.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/zone/ev_zone_all_section.dart';

/// Unified zone page shared by the 5 default library zones and all custom zones:
/// - Hero driven by the first shelf row (no carousel, no pagination dots).
/// - Shelf headers without counts, using green `+N` for recent additions.
class EvZonePage extends StatefulWidget {
  const EvZonePage({
    super.key,
    required this.zoneId,
    this.enableAnimations = true,
  });

  final String zoneId;
  final bool enableAnimations;

  @override
  State<EvZonePage> createState() => _EvZonePageState();
}

class _EvZonePageState extends State<EvZonePage> {
  final _versions = EvVersionPicker();
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<MediaCard?> _previewCard = ValueNotifier<MediaCard?>(null);
  final FocusNode _heroFocusHost = FocusNode(
    skipTraversal: true,
    debugLabel: 'ev_zone_hero_host',
  );
  final FocusNode _heroPlayFocus = FocusNode(debugLabel: 'ev_zone_hero_play');
  final Map<int, FocusNode> _leadFocusNodes = <int, FocusNode>{};
  final Map<String, bool> _favoriteOverrides = <String, bool>{};
  final GlobalKey _leadShelfKey = GlobalKey();

  EvScope? _scope;
  EmbyViewServices? _boundServices;
  ZoneLogic? _logic;
  ZoneData? _lastZone;

  int _leadIndex = 0;
  bool _leadFocused = false;
  double _leadShiftPx = 0.0;
  double _currentShift = 0.0;
  bool _snapShiftToZero = false;
  HomeRecommendation? _activeHero;
  MediaCard? _hoveredCard;
  MediaCard? _focusedCard;
  String? _activeInteractionCardId;
  Timer? _clearInteractionTimer;
  bool _heroFocused = false;
  bool _wasHeroVisible = true;
  bool _wasVisible = true;

  Color? _appliedAmbientColor;
  bool _ownedZoneDest = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _previewCard.addListener(_onPreviewCardChanged);
  }

  void _onPreviewCardChanged() {
    _syncBrowseBgm(_scope, immediate: true);
  }

  List<HomeRecommendation> _leadRecommendations(ZoneData? data) {
    if (data == null) return const [];
    if (data.continueWatching.isNotEmpty) {
      return [
        for (final r in data.continueWatching)
          HomeRecommendation(
            card: r.card,
            reason: RecommendationReason.continueWatching,
            resume: r,
          ),
      ];
    }
    final firstShelf = [
      data.latest,
      data.highRated,
      ...data.genres,
    ].where((s) => s != null && s.items.isNotEmpty).firstOrNull;
    if (firstShelf != null) {
      return [
        for (final c in firstShelf.items)
          HomeRecommendation(card: c, reason: RecommendationReason.daily),
      ];
    }
    return _logic?.state.recommendations ?? const [];
  }

  String? _leadSectionKey(ZoneData? data) {
    if (data == null) return null;
    if (data.continueWatching.isNotEmpty) return 'continue';
    if (data.latest?.items.isNotEmpty ?? false) return 'latest';
    if (data.highRated?.items.isNotEmpty ?? false) return 'high_rated';
    for (final g in data.genres) {
      if (g.items.isNotEmpty) return 'genre_${g.id}';
    }
    return null;
  }

  FocusNode _leadNodeFor(int index) => _leadFocusNodes.putIfAbsent(
    index,
    () => FocusNode(debugLabel: 'ev_zone_lead_$index'),
  );

  void _disposeLeadNodes() {
    for (final node in _leadFocusNodes.values) {
      node.dispose();
    }
    _leadFocusNodes.clear();
  }

  void _rebuildLogic(EmbyViewServices services) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _lastZone = null;
    _activeHero = null;
    _leadIndex = 0;
    _leadFocused = false;
    final logic = ZoneLogic(services: services, zoneId: widget.zoneId);
    logic.addListener(_onLogicChanged);
    _logic = logic;
  }

  void _onLogicChanged() {
    final scope = _scope, logic = _logic;
    if (!mounted || scope == null || logic == null) return;
    final state = logic.state;
    final result = state.zone;
    if (result == null) {
      if (!state.loading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _logic?.state.zone == null) _clearOwnedChrome(scope);
        });
        _lastZone = null;
        _activeHero = null;
        _leadIndex = 0;
        _leadFocused = false;
        _previewCard.value = null;
        _syncBrowseBgm(scope);
      }
      return;
    }
    if (!identical(result, _lastZone)) {
      if (_lastZone == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && evFocusAwaitsPage(context)) _focusHeroPlay();
        });
      }
      _lastZone = result;
      final leads = _leadRecommendations(result);
      final activeId = _activeHero?.card.id;
      final preservedIdx = activeId == null
          ? -1
          : leads.indexWhere((r) => r.card.id == activeId);
      _leadIndex = preservedIdx >= 0 ? preservedIdx : 0;
      final nextHero = leads.isEmpty ? null : leads[_leadIndex];
      final ambient = EvTheme.of(context).zoneColor(result.zone.colorSlot);
      _appliedAmbientColor = ambient;
      _activeHero = nextHero;
      _dropStalePreview();
      if (_canUpdateStage(scope)) {
        _applyHeroStage(scope);
        if (scope.shell.current is! EvWallDestination) {
          scope.shell.updateChrome(
            clearTitlePlate: true,
            rightActions: const [],
            showBack: false,
          );
        }
      }
      _syncBrowseBgm(scope);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context), theme = EvTheme.of(context);
    final changed = _scope == null || !identical(_boundServices, scope.services);
    if (!identical(_scope?.shell, scope.shell)) {
      _scope?.shell.unregisterPrimaryActionFocus(this);
      scope.shell.registerPrimaryActionFocus(this, _focusHeroPlay);
    }
    _scope = scope;
    final visible = TickerMode.valuesOf(context).enabled;
    final returned = visible && !_wasVisible;
    _wasVisible = visible;

    if (changed) {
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
      _wasHeroVisible = true;
      _previewCard.value = null;
      _favoriteOverrides.clear();
      _boundServices = scope.services;
      _ownedZoneDest = scope.shell.current == EvZoneDestination(widget.zoneId);
      _rebuildLogic(scope.services);
      if (!visible) unawaited(_logic!.setPlaybackRefreshDeferred(true));
      _resetStageAndScroll(scope);
      _syncBrowseBgm(scope, visible: visible);
      unawaited(_logic!.load());
      return;
    }

    if (returned) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restoreStageOnReturn(scope);
      });
    }

    final logic = _logic;
    if (logic != null) {
      if (!visible) {
        unawaited(logic.setPlaybackRefreshDeferred(true));
      } else if (logic.state.stale) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && identical(_logic, logic)) {
            unawaited(logic.setPlaybackRefreshDeferred(false));
          }
        });
      } else {
        unawaited(logic.setPlaybackRefreshDeferred(false));
      }
    }

    _syncBrowseBgm(scope, visible: visible);

    final data = _logic?.state.zone;
    if (data != null) {
      final nextAmbient = theme.zoneColor(data.zone.colorSlot);
      if (nextAmbient != _appliedAmbientColor) {
        _appliedAmbientColor = nextAmbient;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scope?.stage.setAmbientColor(nextAmbient);
        });
      }
    }
  }

  @override
  void didUpdateWidget(EvZonePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoneId == widget.zoneId) return;
    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = null;
    if (_activeInteractionCardId != null) {
      _scope?.immersion.onCardHoverEnd(cardId: _activeInteractionCardId);
      _activeInteractionCardId = null;
    }
    _hoveredCard = null;
    _focusedCard = null;
    _heroFocused = false;
    _leadFocused = false;
    _leadIndex = 0;
    _wasHeroVisible = true;
    _previewCard.value = null;
    if (_boundServices != null) {
      _rebuildLogic(_boundServices!);
      if (!TickerMode.valuesOf(context).enabled) {
        unawaited(_logic!.setPlaybackRefreshDeferred(true));
      }
    }
    if (_scope != null) {
      _ownedZoneDest = _scope!.shell.current == EvZoneDestination(widget.zoneId);
      _resetStageAndScroll(_scope!);
    }
    if (_scrollController.hasClients && _scrollController.offset != 0.0) {
      _scrollController.jumpTo(0.0);
    }
    unawaited(_logic?.load());
  }

  bool _canUpdateStage(EvScope scope) =>
      TickerMode.valuesOf(context).enabled &&
      (!_ownedZoneDest ||
          scope.shell.current == EvZoneDestination(widget.zoneId));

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
        (!_ownedZoneDest ||
            scope.shell.current == EvZoneDestination(widget.zoneId)) &&
        !(state != null && state.error != null && state.zone == null);
    scope.immersion.syncBrowseBgm(
      owner: this,
      active: active,
      heroCard: active ? (_previewCard.value ?? _activeHero?.card) : null,
      immediate: immediate,
    );
  }

  Color? _pendingAmbientColor(EvScope scope, EvTheme theme) {
    for (final z in scope.shell.zones) {
      if (z.id == widget.zoneId) return theme.zoneColor(z.colorSlot);
    }
    for (final z in scope.services.preferences.current.zones) {
      if (z.id == widget.zoneId) return theme.zoneColor(z.colorSlot);
    }
    return null;
  }

  void _applyHeroStage(EvScope scope) => scope.stage
    ..setMode(_activeHero != null ? EvStageMode.hero : EvStageMode.ambient)
    ..setAmbientColor(_appliedAmbientColor)
    ..setBaseBackdrop(_activeHero?.card.art.stage);

  /// Same as home: data that arrives while covered leaves the shared stage alone.
  void _restoreStageOnReturn(EvScope scope) {
    if (!_canUpdateStage(scope) || _logic?.state.zone == null) return;
    _applyHeroStage(scope);
    scope.stage.setScrollProgress(_stageScrollProgress);
  }

  void _resetStageAndScroll(EvScope scope) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_canUpdateStage(scope) || _logic?.state.zone != null) {
        return;
      }
      final ambient = _pendingAmbientColor(scope, EvTheme.of(context));
      _appliedAmbientColor = ambient;
      scope.stage
        ..clearPreviewBackdrop()
        ..setBaseBackdrop(null)
        ..setMode(EvStageMode.ambient)
        ..setScrollProgress(0.0)
        ..setVeilLifted(false)
        ..setAmbientColor(ambient);
      scope.shell.setScrollOffset(0.0);
    });
  }

  void _clearOwnedChrome(EvScope scope) {
    scope.shell.updateChrome(
      clearTitlePlate: true,
      rightActions: const [],
      showBack: false,
    );
  }

  void _openAll(ZoneData data) =>
      _scope?.shell.openWall(data.all, title: data.zone.name);

  bool get _isHeroVisible {
    if (!_scrollController.hasClients) return true;
    final pos = _scrollController.position;
    final vh = pos.hasViewportDimension && pos.viewportDimension > 0
        ? pos.viewportDimension
        : MediaQuery.sizeOf(context).height;
    return pos.pixels < vh * 0.2;
  }

  double get _stageScrollProgress {
    if (!_scrollController.hasClients) return 0.0;
    final pos = _scrollController.position;
    final vh = pos.hasViewportDimension && pos.viewportDimension > 0
        ? pos.viewportDimension
        : 900.0;
    return (pos.pixels / (vh * 0.5)).clamp(0.0, 1.0);
  }

  void _onScroll() {
    final scope = _scope;
    if (scope == null || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels > 4.0 && _leadFocused) _setLeadFocused(false);
    scope.shell.setScrollOffset(pos.pixels);
    scope.stage.setScrollProgress(_stageScrollProgress);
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

  void _scheduleClearInteraction(String cardId) {
    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = Timer(const Duration(milliseconds: 50), () {
      _clearInteractionTimer = null;
      if (!mounted) return;
      if (_hoveredCard != null || _focusedCard != null || _heroFocused) return;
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
        _scheduleClearInteraction(card.id);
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
    final leads = _leadRecommendations(_logic?.state.zone);
    if (leads.isEmpty) return;
    final clamped = index.clamp(0, leads.length - 1);
    final rec = leads[clamped];
    final changed = _leadIndex != clamped || _activeHero?.card.id != rec.card.id;
    _leadIndex = clamped;
    _activeHero = rec;
    if (_previewCard.value != null) _previewCard.value = null;
    if (changed) {
      final scope = _scope;
      if (scope != null && _canUpdateStage(scope)) {
        scope.stage.setBaseBackdrop(rec.card.art.stage);
      }
      _syncBrowseBgm(scope);
      if (mounted) setState(() {});
    }
  }

  void _enterLeadFromHero() {
    final leads = _leadRecommendations(_logic?.state.zone);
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
      // Trade the lead shift for real scroll before focus moves on. Until the
      // next frame both are applied, so the target is found before the trade and
      // scrolled to after it.
      final compensate = _currentShift;
      final current = FocusManager.instance.primaryFocus;
      final scope = current?.enclosingScope;
      final target = current == null || scope == null
          ? null
          : EvSpatialTraversalPolicy.findTarget(current, scope, TraversalDirection.down);
      _snapShiftToZero = true;
      _setLeadFocused(false);
      if (target != null && compensate > 0.5 && _scrollController.hasClients) {
        _scrollController.jumpTo(
          (_scrollController.offset + compensate).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          ),
        );
        target.requestFocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (target.hasPrimaryFocus) EvSpatialTraversalPolicy.reveal(target);
        });
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  void _openDetail(MediaCard card) => _scope?.shell.openCard(card);

  bool _focusHeroPlay() {
    if (!mounted || !_heroPlayFocus.canRequestFocus) return false;
    _heroPlayFocus.requestFocus();
    return true;
  }

  Future<void> _play(PlayTarget target, CardArtwork art, {Rect? origin}) async {
    final selected = await _versions.choose(context, _scope?.services, target);
    if (!mounted || selected == null) return;
    await EvPlayer.open(context, selected, origin: origin, art: art);
  }

  @override
  void dispose() {
    _scope?.shell.unregisterPrimaryActionFocus(this);
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _clearInteractionTimer?.cancel();
    _clearInteractionTimer = null;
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
    _disposeLeadNodes();
    final scope = _scope, ambient = _appliedAmbientColor;
    if (scope != null && ambient != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          if (scope.stage.ambientColor == ambient) {
            scope.stage.setAmbientColor(null);
          }
        } catch (_) {}
      });
    }
    super.dispose();
  }

  static bool _isAnimeIcon(String iconKey) => switch (iconKey.toLowerCase()) {
    'nav_anime' || 'anime' => true,
    _ => false,
  };

  static bool _isDocIcon(String iconKey) => switch (iconKey.toLowerCase()) {
    'nav_doc' || 'doc' || 'documentary' || 'documentaries' => true,
    _ => false,
  };

  static bool _isBoxIcon(String iconKey) => switch (iconKey.toLowerCase()) {
    'nav_box' || 'box' || 'boxset' || 'boxsets' || 'collections' => true,
    _ => false,
  };

  static EvCardStyle _cardStyleFor(ZoneTile zone, HomeShelf shelf) {
    if (_isBoxIcon(zone.iconKey) ||
        (shelf.items.isNotEmpty &&
            shelf.items.every((c) => c.kind == MediaKind.collection))) {
      return EvCardStyle.collection;
    }
    return _isDocIcon(zone.iconKey) ? EvCardStyle.landscape : EvCardStyle.poster;
  }

  EvCardStyle _skeletonStyle() {
    String? iconKey;
    for (final z in _scope?.shell.zones ?? const <ZoneTile>[]) {
      if (z.id == widget.zoneId) {
        iconKey = z.iconKey;
        break;
      }
    }
    if (iconKey == null) {
      for (final z
          in _scope?.services.preferences.current.zones ??
              const <ZonePreference>[]) {
        if (z.id == widget.zoneId) {
          iconKey = z.iconKey;
          break;
        }
      }
    }
    if (iconKey != null) {
      if (_isBoxIcon(iconKey)) return EvCardStyle.collection;
      if (_isDocIcon(iconKey)) return EvCardStyle.landscape;
    }
    return EvCardStyle.poster;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context),
        scale = EvScale.of(context),
        logic = _logic!;
    final disableAnim =
        !widget.enableAnimations ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

    return ListenableBuilder(
      listenable: logic,
      builder: (context, _) {
        final state = logic.state;
        final data = state.zone;
        final leads = _leadRecommendations(data);
        final leadKey = _leadSectionKey(data);
        final activeHero =
            _activeHero ??
            (leads.isEmpty
                ? null
                : leads[_leadIndex.clamp(0, leads.length - 1)]);
        final showBanner = state.error != null && data != null;
        final targetShift = _leadFocused ? _leadShiftPx : 0.0;

        return Stack(
          fit: StackFit.expand,
          children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                key: const Key('ev_zone_scroller'),
                controller: _scrollController,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: targetShift),
                  duration: disableAnim || _snapShiftToZero
                      ? Duration.zero
                      : const Duration(milliseconds: 450),
                  curve: EvCurves.out,
                  builder: (_, shift, child) {
                    _currentShift = shift;
                    return Transform.translate(
                      key: const Key('ev_zone_lead_shift'),
                      offset: Offset(0, -shift),
                      child: child,
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (state.error != null && data == null)
                        SizedBox(
                          height: math.max(0.0, scale.vh(100)),
                          child: Center(
                            child: _buildError(theme, scale, state.error!),
                          ),
                        )
                      else ...[
                        if (state.loading && data == null)
                          SizedBox(
                            height: math.max(0.0, scale.vh(100) - scale.peek),
                          )
                        else
                          Focus(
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
                                  key: ValueKey<String>(
                                    'ev_zone_hero_${data?.zone.id ?? widget.zoneId}',
                                  ),
                                  active: activeHero,
                                  previewCard: preview,
                                  isFavorite: shownCard != null
                                      ? (_favoriteOverrides[shownCard.id] ??
                                            shownCard.favorite == true)
                                      : null,
                                  playFocusNode: _heroPlayFocus,
                                  enableAnimations: widget.enableAnimations,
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
                                  onToggleFavorite: (rec, next) {
                                    setState(() => _favoriteOverrides[rec.card.id] = next);
                                  },
                                  onDownload: (rec) => _openDetail(rec.card),
                                );
                              },
                            ),
                          ),
                        Padding(
                          padding: EdgeInsets.only(bottom: scale.rem(6.0)),
                          child: state.loading && data == null
                              ? _buildSkeletons()
                              : data != null
                              ? _buildSections(theme, scale, data, leadKey)
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (showBanner)
              Positioned(
                left: scale.gutter,
                right: scale.gutter,
                top: scale.rem(5.25),
                child: _buildErrorBanner(theme, scale, state),
              ),
          ],
        );
      },
    );
  }

  Widget _buildSkeletons() {
    final style = _skeletonStyle();
    final count = style == EvCardStyle.landscape ? 5 : 9;
    return Column(
      key: const Key('ev_zone_skeletons'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EvShelfSkeleton(style: style, count: count),
        EvShelfSkeleton(style: style, count: count),
      ],
    );
  }

  Widget _buildError(EvTheme theme, EvScale scale, Object error) => Padding(
    key: const Key('ev_zone_error'),
    padding: EdgeInsets.symmetric(
      horizontal: scale.gutter,
      vertical: scale.rem(4.0),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('无法加载分区内容', style: theme.shelfStyle(scale.font(1.5))),
        SizedBox(height: scale.rem(0.75)),
        Text(
          error.toString(),
          style: theme.bodyStyle(scale.font(0.9375), color: theme.ink3),
          textAlign: TextAlign.center,
        ),
        SizedBox(height: scale.rem(1.5)),
        EvButton.ghost(
          key: const Key('ev_zone_retry_btn'),
          label: '重试',
          small: true,
          onPressed: () => unawaited(_logic?.load()),
        ),
      ],
    ),
  );

  Widget _buildErrorBanner(EvTheme theme, EvScale scale, ZoneState state) {
    final message = '刷新分区失败：${state.error}';
    void onRetry() => unawaited(_logic?.load());
    return EvGlass(
      key: const Key('ev_zone_error_banner'),
      solid: true,
      borderRadius: BorderRadius.circular(scale.rem(0.875)),
      padding: EdgeInsets.symmetric(
        horizontal: scale.rem(1.0),
        vertical: scale.rem(0.625),
      ),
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
            key: const Key('ev_zone_error_banner_retry'),
            label: '重试',
            small: true,
            glass: false,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }

  Widget _buildSections(
    EvTheme theme,
    EvScale scale,
    ZoneData data,
    String? leadKey,
  ) {
    final resumeById = {for (final r in data.continueWatching) r.card.id: r};

    Widget wrapLead(bool isLead, Widget child) => isLead
        ? EvStaggerRise(
            key: ValueKey('ev_zone_lead_stagger_${widget.zoneId}'),
            index: 4,
            child: KeyedSubtree(key: _leadShelfKey, child: child),
          )
        : child;

    Widget shelf(
      Key key,
      String sectionId,
      HomeShelf s, {
      required String fallbackTitle,
      String? newBadge,
    }) {
      final isLead = leadKey == sectionId;
      final title = s.title.isNotEmpty ? s.title : fallbackTitle;
      return wrapLead(
        isLead,
        EvShelf(
          key: key,
          title: title,
          newBadge: newBadge,
          items: s.items,
          style: _cardStyleFor(data.zone, s),
          onMoreTap: s.more != null
              ? () => _scope?.shell.openWall(s.more!, title: title)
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
              ? (i, e) => _onLeadCardKey(i, s.items.length, e)
              : null,
        ),
      );
    }

    final genreShelves = [
      for (final g in data.genres)
        if (g.items.isNotEmpty)
          shelf(
            Key('ev_zone_section_genre_${g.id}'),
            'genre_${g.id}',
            g,
            fallbackTitle: g.id,
          ),
    ];

    final hasAll =
        data.zone.total > 0 ||
        data.genreCounts.isNotEmpty ||
        data.collage.isNotEmpty;
    final hasAny =
        data.continueWatching.isNotEmpty ||
        (data.latest?.items.isNotEmpty ?? false) ||
        (data.highRated?.items.isNotEmpty ?? false) ||
        genreShelves.isNotEmpty ||
        hasAll;

    if (!hasAny) {
      return Padding(
        key: const Key('ev_zone_empty'),
        padding: EdgeInsets.symmetric(
          horizontal: scale.gutter,
          vertical: scale.rem(5.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(
              theme.isPaper ? EvIcons.illEmpty : EvIcons.search,
              size: scale.rem(theme.isPaper ? 9.0 : 3.0),
              color: theme.ink2,
            ),
            SizedBox(height: scale.rem(1.25)),
            Text(
              '${data.zone.name}还没有内容',
              style: theme.displayStyle(scale.font(1.625)),
            ),
            SizedBox(height: scale.rem(0.5)),
            Text(
              '向片库添加影片后会在这里展示',
              style: theme.bodyStyle(scale.font(1.0), color: theme.ink3),
            ),
          ],
        ),
      );
    }

    return Column(
      key: const Key('ev_zone_sections'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data.continueWatching.isNotEmpty)
          wrapLead(
            leadKey == 'continue',
            EvShelf(
              key: const Key('ev_zone_section_continue'),
              title: _isAnimeIcon(data.zone.iconKey) ? '继续追番' : '继续观看',
              resumeItems: data.continueWatching,
              style: EvCardStyle.landscape,
              onCardTap: _openDetail,
              onCardPlay: (c) => _play(
                resumeById[c.id]?.target ?? PlayTarget(itemId: c.id),
                c.art,
              ),
              onCardHoverChanged: null,
              onCardFocusChanged: (c, f) {
                final idx = data.continueWatching.indexWhere(
                  (r) => r.card.id == c.id,
                );
                if (idx >= 0) _onLeadCardFocus(idx, c, f);
              },
              cardFocusNodeBuilder: _leadNodeFor,
              onCardKeyEvent: (i, e) =>
                  _onLeadCardKey(i, data.continueWatching.length, e),
            ),
          ),
        if (data.latest != null && data.latest!.items.isNotEmpty)
          shelf(
            const Key('ev_zone_section_latest'),
            'latest',
            data.latest!,
            fallbackTitle: '最近添加',
            newBadge: data.addedThisMonth > 0 ? '+${data.addedThisMonth}' : null,
          ),
        if (data.highRated != null && data.highRated!.items.isNotEmpty)
          shelf(
            const Key('ev_zone_section_high_rated'),
            'high_rated',
            data.highRated!,
            fallbackTitle: '高分精选',
          ),
        ...genreShelves,
        if (hasAll)
          EvZoneAllSection(
            key: const Key('ev_zone_section_all'),
            zone: data.zone,
            genreCounts: data.genreCounts,
            collage: data.collage,
            onGenreTap: (o) {
              final q = _logic?.genreQuery(o.value);
              if (q != null) {
                _scope?.shell.openWall(q, title: '${data.zone.name} · ${o.label}');
              }
            },
            onBrowseAll: () => _openAll(data),
          ),
      ],
    );
  }
}
