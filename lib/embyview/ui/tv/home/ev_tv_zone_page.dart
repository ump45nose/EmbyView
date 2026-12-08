import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/zone/zone_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_stage.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_support.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum _ZoneBandKind { continueWatching, posterShelf, landscapeShelf, collectionShelf, allSection }

class _ZoneBand {
  const _ZoneBand({
    required this.id, required this.kind, required this.title,
    this.subtitle, this.moreLabel, this.onMore, this.resumeItems = const [], this.cards = const [],
  });

  final String id, title;
  final _ZoneBandKind kind;
  final String? subtitle, moreLabel;
  final VoidCallback? onMore;
  final List<ResumeCard> resumeItems;
  final List<MediaCard> cards;
}

/// TV Zone browse page aligned with tv4 (`b03-zone-anime`):
/// top-bar right actions (`浏览全部` / `随便看看` / `搜索`), zone hero, shelves,
/// bottom `全部<分区名>` genre chips, and 9-poster collage browse-all card.
class EvTvZonePage extends StatefulWidget {
  const EvTvZonePage({
    super.key, required this.route, this.themeController,
    this.themeDelay = const Duration(milliseconds: 1500), this.enableAutoRotate = true,
  });

  final EvTvZoneRoute route;
  final EvTvHomeThemeController? themeController;
  final Duration themeDelay;
  final bool enableAutoRotate;

  @override
  State<EvTvZonePage> createState() => _EvTvZonePageState();
}

class _EvTvZonePageState extends State<EvTvZonePage> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey<EvTvHomeStageState> _heroKey = GlobalKey<EvTvHomeStageState>();
  final ValueNotifier<bool> _pauseRotate = ValueNotifier<bool>(false);
  final FocusNode _allActionNode = FocusNode(debugLabel: 'ev_tv_zone_action_all');
  final FocusNode _randomActionNode = FocusNode(debugLabel: 'ev_tv_zone_action_random');
  final FocusNode _searchActionNode = FocusNode(debugLabel: 'ev_tv_zone_action_search');
  final FocusNode _bannerRetryNode = FocusNode(debugLabel: 'ev_tv_zone_banner_retry');
  final FocusNode _browseAllCardNode = FocusNode(debugLabel: 'ev_tv_zone_browse_all');
  final Map<String, EvTvHorizontalRailController> _rails = {};
  final Map<String, FocusNode> _moreNodes = {};
  final Map<int, FocusNode> _chipNodes = {};
  final Map<String, GlobalKey> _bandKeys = {};

  EvTvHomeThemeController? _ownedThemeCtrl;
  late final EvTvBrowseThemeDriver _themeDriver = EvTvBrowseThemeDriver(
    controller: _themeCtrl,
    isActive: () => _isZoneActive,
    scopeProvider: () => _scope,
    resolveThemeSong: (itemId) => _logic?.themeSongFor(itemId) ?? Future.value(),
  );
  EvTvScope? _scope;
  EvTvRouteEntry? _zoneEntry;
  EmbyViewServices? _boundServices;
  ZoneLogic? _logic;
  ZoneData? _lastZone;
  int? _registeredLayerId;
  StreamSubscription<LocalPreferences>? _prefSub;
  StreamSubscription<ImmersionSnapshot>? _immSub;

  List<HomeRecommendation> _recommendations = const [];
  List<_ZoneBand> _bands = const [];
  bool _wasActive = true;
  String? _bannerError;
  int _activeBand = 0;
  int? _lastScrolledBand;
  Size? _lastViewportSize;

  EvTvHomeThemeController get _themeCtrl => widget.themeController ?? (_ownedThemeCtrl ??= EvTvHomeThemeController());
  bool get _isZoneActive =>
      mounted && (_scope?.nav.current is EvTvZoneRoute) && (_scope?.nav.current as EvTvZoneRoute).zoneId == widget.route.zoneId;

  EvTvHorizontalRailController _railFor(String id) => _rails.putIfAbsent(id, EvTvHorizontalRailController.new);
  FocusNode _moreNode(String id) => _moreNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_zone_more_$id'));
  FocusNode _chipNode(int i) => _chipNodes.putIfAbsent(i, () => FocusNode(debugLabel: 'ev_tv_zone_chip_$i'));
  GlobalKey _bandKey(String id) => _bandKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'ev_tv_zone_band_key_$id'));

  void _rebuildLogic(EmbyViewServices services) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _lastZone = null;
    _recommendations = const [];
    _bands = const [];
    final logic = ZoneLogic(services: services, zoneId: widget.route.zoneId);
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
        _clearTopBarActions();
        _lastZone = null;
        _recommendations = const [];
        _bands = const [];
        _syncTopBarHidden();
      }
      return;
    }
    if (!identical(result, _lastZone)) {
      final isInitial = _lastZone == null;
      _lastZone = result;
      final recs = evTvResolveZoneRecommendations(result);
      final bands = _buildBands(result, scope);
      _recommendations = recs;
      _bands = bands;
      _activeBand = isInitial ? 0 : _activeBand.clamp(0, bands.length);
      _lastScrolledBand = null;
      _registerTopBarActions(result);
      _syncTopBarHidden();
      if (isInitial) {
        final initialCard = recs.firstOrNull?.card;
        if (initialCard != null) _themeDriver.arm(initialCard, delay: widget.themeDelay);
        if (recs.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _recommendations.isEmpty || !_isZoneActive || scope.nav.hasOpenModal) return;
            final lbl = FocusManager.instance.primaryFocus?.debugLabel ?? '';
            if (!lbl.startsWith('ev_tv_tab_') && !lbl.startsWith('ev_tv_topbar_') && !lbl.startsWith('ev_tv_zone_action_') && lbl != 'ev_tv_shell_avatar') {
              _heroKey.currentState?.focusPrimaryAction();
            }
          });
        }
      }
    }
  }

  static bool _isAnimeIcon(String key) => key.toLowerCase() == 'nav_anime' || key.toLowerCase() == 'anime';
  static bool _isDocIcon(String key) => const {'nav_doc', 'doc', 'documentary', 'documentaries'}.contains(key.toLowerCase());
  static bool _isBoxIcon(String key) => const {'nav_box', 'box', 'boxset', 'boxsets', 'collections'}.contains(key.toLowerCase());

  static _ZoneBandKind _shelfKindFor(ZoneTile zone, HomeShelf shelf) {
    if (_isBoxIcon(zone.iconKey) || (shelf.items.isNotEmpty && shelf.items.every((c) => c.kind == MediaKind.collection))) {
      return _ZoneBandKind.collectionShelf;
    }
    return _isDocIcon(zone.iconKey) ? _ZoneBandKind.landscapeShelf : _ZoneBandKind.posterShelf;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final first = _scope == null;
    final changed = !identical(_boundServices, scope.services);
    if (!identical(_scope?.nav, scope.nav)) { _scope?.nav.removeListener(_onNavChanged); scope.nav.addListener(_onNavChanged); }
    _scope = scope;
    _bindZoneEntry(scope.nav);
    if (first || changed) {
      _boundServices = scope.services;
      _rebuildLogic(scope.services);
      _attachStreams(scope.services);
      if (!_isZoneActive) unawaited(_logic!.setPlaybackRefreshDeferred(true));
      unawaited(_logic!.load());
    }
  }

  @override
  void didUpdateWidget(EvTvZonePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route.zoneId != widget.route.zoneId) {
      _clearTopBarActions();
      _bannerError = null;
      _activeBand = 0;
      if (_boundServices != null) {
        _rebuildLogic(_boundServices!);
        if (!_isZoneActive) unawaited(_logic!.setPlaybackRefreshDeferred(true));
        unawaited(_logic!.load());
      }
    }
  }

  void _bindZoneEntry(EvTvNavController nav) {
    final entry = nav.stack.where((e) => e.route is EvTvZoneRoute && (e.route as EvTvZoneRoute).zoneId == widget.route.zoneId).lastOrNull;
    if (identical(_zoneEntry, entry)) {
      if (entry != null && entry.onLocalBack == null) entry.onLocalBack = _handleLocalBack;
      return;
    }
    if (_zoneEntry?.onLocalBack == _handleLocalBack) _zoneEntry!.onLocalBack = null;
    _zoneEntry = entry;
    _zoneEntry?.onLocalBack = _handleLocalBack;
  }

  bool _handleLocalBack() {
    if (_bannerError != null) { setState(() => _bannerError = null); _focusBand(_activeBand); return true; }
    if (_activeBand <= 0) return false;
    _focusBand(0);
    return true;
  }

  void _syncTopBarHidden() {
    final nav = _scope?.nav, state = _logic?.state;
    if (nav == null || state == null || !mounted || !_isZoneActive) return;
    nav.setTopBarHidden(!state.loading && !(state.error != null && state.zone == null) && _recommendations.isNotEmpty && _activeBand > 0);
  }

  void _registerTopBarActions(ZoneData data) {
    final nav = _scope?.nav, entry = _zoneEntry;
    if (nav == null || entry == null || !mounted) return;
    _registeredLayerId = entry.id;
    final actions = <Widget>[
      _ZoneTopBarActionButton(key: const Key('ev_tv_zone_action_all'), focusNode: _allActionNode, icon: EvIcons.grid, label: '浏览全部',
        onPressed: () => _openAll(data), onActivity: _scope?.reportActivity),
      _ZoneTopBarActionButton(key: const Key('ev_tv_zone_action_random'), focusNode: _randomActionNode, icon: EvIcons.shuffle, label: '随便看看',
        onPressed: () => unawaited(_openRandom()), onActivity: _scope?.reportActivity),
      _ZoneTopBarActionButton(key: const Key('ev_tv_zone_action_search'), focusNode: _searchActionNode, icon: EvIcons.search, round: true,
        semanticLabel: '搜索', onPressed: () => nav.push(EvTvSearchRoute(zoneId: widget.route.zoneId), preferContentFocus: true), onActivity: _scope?.reportActivity),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _registeredLayerId != entry.id) return;
      nav.setTopBarActions(entry.id, actions, focusNodes: [_allActionNode, _randomActionNode, _searchActionNode]);
    });
  }

  void _clearTopBarActions() {
    final id = _registeredLayerId;
    _registeredLayerId = null;
    if (id != null) _scope?.nav.clearTopBarActions(id);
  }

  void _attachStreams(EmbyViewServices services) {
    unawaited(_prefSub?.cancel()); unawaited(_immSub?.cancel());
    _prefSub = services.preferences.changes.listen((prefs) {
      if (!mounted) return;
      if (prefs.browseBgmMode == BrowseBgmMode.off || (prefs.browseBgmMode == BrowseBgmMode.movieTheme && !prefs.themeMusic)) {
        _themeDriver.stop();
      } else if (prefs.browseBgmMode == BrowseBgmMode.movieTheme && _themeDriver.activeCard != null && !_themeCtrl.hasTheme) {
        _themeDriver.arm(_themeDriver.activeCard!, delay: widget.themeDelay);
      }
      setState(() {});
    });
    _immSub = services.immersion?.changes.listen((snap) { if (mounted) _themeCtrl.syncImmersion(snap); });
  }

  void _onNavChanged() {
    if (!mounted) return;
    final nav = _scope?.nav;
    if (nav != null) _bindZoneEntry(nav);
    final activeNow = _isZoneActive;
    if (_wasActive && !activeNow) {
      _themeDriver.stop();
      unawaited(_logic?.setPlaybackRefreshDeferred(true));
    } else if (!_wasActive && activeNow) {
      if (_themeDriver.activeCard != null) _themeDriver.arm(_themeDriver.activeCard!, delay: widget.themeDelay);
      unawaited(_logic?.setPlaybackRefreshDeferred(false));
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncTopBarHidden());
    }
    _wasActive = activeNow;
  }

  List<_ZoneBand> _buildBands(ZoneData data, EvTvScope scope) {
    final nav = scope.nav, unit = data.zone.unit.isNotEmpty ? data.zone.unit : '部', bands = <_ZoneBand>[];
    if (data.continueWatching.isNotEmpty) {
      bands.add(_ZoneBand(id: 'continue_watching', kind: _ZoneBandKind.continueWatching,
        title: _isAnimeIcon(data.zone.iconKey) ? '继续追番' : '继续观看', resumeItems: data.continueWatching));
    }
    void addShelf(String id, HomeShelf? s, String fallbackTitle, {String? subtitle}) {
      if (s == null || s.items.isEmpty) return;
      final title = s.title.isNotEmpty ? s.title : fallbackTitle, total = s.total;
      bands.add(_ZoneBand(
        id: id, kind: _shelfKindFor(data.zone, s), title: title, subtitle: subtitle,
        moreLabel: s.more != null ? (total != null && total > 0 ? '看看这 $total $unit' : '查看全部 ›') : null,
        onMore: s.more != null ? () => nav.push(EvTvWallRoute(s.more!, zoneId: data.zone.id, title: title), preferContentFocus: true) : null,
        cards: s.items,
      ));
    }
    addShelf('latest', data.latest, '最近添加', subtitle: data.addedThisMonth > 0 ? '本月新增 ${data.addedThisMonth} $unit' : null);
    addShelf('high_rated', data.highRated, '高分精选');
    for (final g in data.genres) {
      if (g.items.isEmpty) continue;
      addShelf('genre_${g.id}', g, g.id, subtitle: g.total != null && g.total! > 0 ? '${g.total} $unit' : null);
    }
    if (data.zone.total > 0 || data.genreCounts.isNotEmpty || data.collage.isNotEmpty) {
      bands.add(_ZoneBand(id: 'all_section', kind: _ZoneBandKind.allSection, title: '全部${data.zone.name}'));
    }
    return bands;
  }

  void _openAll(ZoneData data) =>
      _scope?.nav.push(EvTvWallRoute(data.all, zoneId: data.zone.id, title: data.zone.name), preferContentFocus: true);

  void _openGenreWall(ZoneData data, FacetOption<String> genre) {
    final q = _logic?.genreQuery(genre.value);
    if (q == null) return;
    _scope?.nav.push(EvTvWallRoute(q, zoneId: data.zone.id, title: '${data.zone.name} · ${genre.label}'), preferContentFocus: true);
  }

  Future<void> _openRandom() async {
    final scope = _scope, logic = _logic;
    if (scope == null || logic == null || logic.state.openingRandom) return;
    if (_bannerError != null && mounted) setState(() => _bannerError = null);
    await logic.openRandom();
    if (!mounted || !identical(_logic, logic)) return;
    final err = logic.state.randomError;
    if (err != null) {
      setState(() => _bannerError = '随便看看失败：${err is EmbyViewFailure ? err.reason : '$err'}');
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_bannerRetryNode)) _bannerRetryNode.requestFocus(); });
      return;
    }
    final card = logic.state.randomCard;
    if (card == null) {
      setState(() => _bannerError = '随便看看失败：分区里没有可播放的条目');
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_bannerRetryNode)) _bannerRetryNode.requestFocus(); });
      return;
    }
    _themeDriver.stop();
    scope.nav.openCard(card);
  }

  void _handleViewportChange(Size viewport) {
    if (_lastViewportSize == viewport) return;
    final hadPrev = _lastViewportSize != null;
    _lastViewportSize = viewport;
    if (!hadPrev) return;
    _lastScrolledBand = null;
    _setActiveBand(_activeBand, forceScroll: true);
  }

  void _setActiveBand(int band, {bool scroll = true, bool forceScroll = false}) {
    final next = band.clamp(0, _bands.length);
    final changed = _activeBand != next;
    if (changed) { setState(() => _activeBand = next); _pauseRotate.value = next > 0; _syncTopBarHidden(); }
    if (!scroll || !_scroll.hasClients) return;
    if (!forceScroll && _lastScrolledBand == next) return;
    _lastScrolledBand = next;
    if (next == 0) {
      if (_scroll.offset > 0.5) unawaited(_scroll.animateTo(0.0, duration: EvDurations.medium, curve: EvCurves.out));
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || next <= 0 || next > _bands.length) return;
      final ctx = _bandKey(_bands[next - 1].id).currentContext;
      if (ctx != null) unawaited(Scrollable.ensureVisible(ctx, alignment: 0.5, duration: EvDurations.medium, curve: EvCurves.out));
    });
  }

  void _focusBand(int band) {
    if (band < 0) { _scope?.requestTopBarFocus(); return; }
    if (band > _bands.length) return;
    _setActiveBand(band);
    if (band == 0) { _heroKey.currentState?.focusPrimaryAction(); return; }
    final b = _bands[band - 1];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (b.kind == _ZoneBandKind.allSection) {
        final data = _logic?.state.zone;
        if (data != null && data.genreCounts.isNotEmpty && evTvFocusUsable(_chipNode(0))) { _chipNode(0).requestFocus(); }
        else if (evTvFocusUsable(_browseAllCardNode)) { _browseAllCardNode.requestFocus(); }
      } else {
        _railFor(b.id).focusRemembered();
      }
    });
  }

  @override
  void dispose() {
    _themeDriver.stop();
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _clearTopBarActions();
    if (_zoneEntry?.onLocalBack == _handleLocalBack) _zoneEntry!.onLocalBack = null;
    _scope?.nav.removeListener(_onNavChanged);
    unawaited(_prefSub?.cancel()); unawaited(_immSub?.cancel());
    for (final c in _rails.values) { c.dispose(); }
    for (final n in _moreNodes.values) { n.dispose(); }
    for (final n in _chipNodes.values) { n.dispose(); }
    _allActionNode.dispose(); _randomActionNode.dispose(); _searchActionNode.dispose();
    _bannerRetryNode.dispose(); _browseAllCardNode.dispose();
    _ownedThemeCtrl?.dispose(); _pauseRotate.dispose(); _scroll.dispose();
    super.dispose();
  }

  Widget _upToTopBar(EvTvScope scope, Widget child) => Focus(
    skipTraversal: true,
    onKeyEvent: (_, e) {
      if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.up) { scope.requestTopBarFocus(); return KeyEventResult.handled; }
      return KeyEventResult.ignored;
    },
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context), logic = _logic!;
    _handleViewportChange(scale.viewport);
    return ListenableBuilder(
      listenable: logic,
      builder: (context, _) {
        final state = logic.state;
        if (state.loading && state.zone == null) {
          return const EvTvBrowseSkeleton(key: Key('ev_tv_zone_loading'), landscapeFirst: false);
        }
        if (state.error != null && state.zone == null) {
          final msg = state.error is EmbyViewFailure ? (state.error! as EmbyViewFailure).reason : '${state.error}';
          return ColoredBox(color: theme.bg, child: _upToTopBar(scope, EvTvErrorCard(
            title: '无法加载分区内容', description: msg, primaryActionLabel: '重试', onPrimaryAction: () => unawaited(logic.load()),
          )));
        }
        final data = state.zone;
        if (data == null || (_recommendations.isEmpty && _bands.isEmpty)) {
          final zName = data?.zone.name ?? widget.route.title ?? widget.route.zoneId;
          return ColoredBox(color: theme.bg, child: _upToTopBar(scope, EvTvEmptyState(
            title: '$zName还没有内容', description: '向片库添加影片后会在这里展示',
            actionLabel: '重新加载', actionIcon: EvIcons.refresh, onAction: () => unawaited(logic.load()),
          )));
        }

        return ColoredBox(
          key: const Key('ev_tv_zone_page'), color: theme.bg,
          child: Stack(fit: StackFit.expand, children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                key: const Key('ev_tv_zone_scroller'), controller: _scroll, physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.only(bottom: scale.dp(140)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  EvTvHomeStage(
                    key: _heroKey, recommendations: _recommendations, preferences: scope.services.preferences.current,
                    themeController: _themeCtrl, pauseAutoRotate: _pauseRotate, enableAutoRotate: widget.enableAutoRotate,
                    onActiveChanged: (rec) => _themeDriver.arm(rec.card, delay: widget.themeDelay),
                    onPlay: (rec) => evTvOpenBrowseRecPlay(context, _scope, rec, _themeDriver.stop),
                    onDetail: (c) => evTvOpenBrowseDetail(_scope, c, _themeDriver.stop),
                    onToggleFavorite: (card, next) => logic.setFavorite(card.id, next),
                    onToggleMute: () => unawaited(_themeCtrl.toggleMute(scope.services)),
                    onExitUp: scope.requestTopBarFocus, onExitDown: _bands.isNotEmpty ? () => _focusBand(1) : null,
                    onHeroFocusChange: (f) { if (f) _setActiveBand(0); }, onActivity: scope.reportActivity,
                  ),
                  for (var i = 0; i < _bands.length; i++)
                    Padding(key: _bandKey(_bands[i].id), padding: EdgeInsets.only(top: scale.dp(i == 0 ? 4 : 36)),
                      child: _buildBand(theme, scale, scope, data, i + 1, _bands[i])),
                ]),
              ),
            ),
            if (_bannerError != null)
              Positioned(left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.dp(122), child: EvTvGlass(
                key: const Key('ev_tv_zone_banner'), solid: true, borderRadius: BorderRadius.circular(scale.dp(16)),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(24), vertical: scale.dp(14)),
                child: Row(children: [
                  Expanded(child: Text(_bannerError!, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: theme.ink))),
                  SizedBox(width: scale.dp(18)),
                  EvTvButton.secondary(
                    key: const Key('ev_tv_zone_banner_retry'), focusNode: _bannerRetryNode, label: '重试',
                    onPressed: () => unawaited(_openRandom()), onActivity: scope.reportActivity,
                    onKeyEvent: (_, e) {
                      final a = EvTvGamepadMapper.resolveEvent(e);
                      if (a == EvTvAction.up) { scope.requestTopBarFocus(); return KeyEventResult.handled; }
                      if (a == EvTvAction.down) { _focusBand(_activeBand); return KeyEventResult.handled; }
                      return KeyEventResult.ignored;
                    },
                  ),
                ]),
              )),
          ]),
        );
      },
    );
  }

  Widget _buildBand(EvTheme theme, EvTvScale scale, EvTvScope scope, ZoneData data, int bandIdx, _ZoneBand band) {
    if (band.kind == _ZoneBandKind.allSection) return _buildAllSection(theme, scale, scope, data, bandIdx, band);
    final hasMore = band.moreLabel != null && band.onMore != null, moreNode = hasMore ? _moreNode(band.id) : null, ctrl = _railFor(band.id);
    final isLand = band.kind == _ZoneBandKind.continueWatching || band.kind == _ZoneBandKind.landscapeShelf;
    final layout = EvTvRowCardLayout.of(scale, isLand ? EvTvRowCardKind.landscape : EvTvRowCardKind.poster);
    final count = band.kind == _ZoneBandKind.continueWatching ? band.resumeItems.length : band.cards.length;
    return Column(key: Key('ev_tv_zone_row_${band.id}'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      EvTvBrowseShelfHeader(
        title: band.title, subtitle: band.subtitle, moreLabel: band.moreLabel,
        moreKey: hasMore ? Key('ev_tv_zone_more_${band.id}') : null, moreFocusNode: moreNode,
        onMore: band.onMore, onActivity: scope.reportActivity,
        onMoreKeyEvent: (_, e) {
          final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
          if (a == EvTvAction.up) { _focusBand(bandIdx - 1); return KeyEventResult.handled; }
          if (a == EvTvAction.down) { _focusBand(bandIdx + 1); return KeyEventResult.handled; }
          if (a == EvTvAction.left) { ctrl.focusRemembered(); return KeyEventResult.handled; }
          return KeyEventResult.ignored;
        },
      ),
      EvTvHorizontalRail(
        key: ValueKey('ev_tv_zone_rail_${band.id}'), controller: ctrl, initialFocusedIndex: ctrl.focusedIndex,
        itemCount: count, itemExtent: layout.cardWidth, itemSpacing: layout.gap, height: layout.cardHeight + scale.dp(156),
        padding: EdgeInsets.fromLTRB(layout.gutter, scale.dp(26), layout.gutter, scale.dp(20)),
        onFocusedIndexChanged: (_) => _setActiveBand(bandIdx),
        onExitUp: () => _focusBand(bandIdx - 1), onExitDown: () => _focusBand(bandIdx + 1),
        onExitRight: moreNode != null ? () { if (evTvFocusUsable(moreNode)) moreNode.requestFocus(); } : null,
        itemBuilder: (_, i, node, _) => _buildItem(scale, band, i, node, scope, layout),
      ),
    ]);
  }

  Widget _buildItem(EvTvScale scale, _ZoneBand band, int index, FocusNode node, EvTvScope scope, EvTvRowCardLayout layout) {
    final designW = layout.designWidthFor(scale);
    final designH = layout.designHeightFor(scale);
    if (band.kind == _ZoneBandKind.continueWatching) {
      final r = band.resumeItems[index], t = r.card.seriesName?.trim().isNotEmpty == true ? r.card.seriesName!.trim() : r.card.title;
      return EvTvCard.thumb(
        key: Key('ev_tv_zone_resume_${r.card.id}'), artwork: r.card.art.landscape, title: t, subtitle: evTvFormatResumeSubtitle(r),
        progress: evTvResumeProgress(r), designWidth: designW, designHeight: designH, focusNode: node, onActivity: scope.reportActivity,
        onSelect: () => evTvOpenBrowseDetail(_scope, r.card, _themeDriver.stop),
        onPlay: () => evTvOpenBrowseResume(context, _scope, r, _themeDriver.stop),
      );
    }
    final card = band.cards[index];
    final sub = [if (card.year != null) '${card.year}', if (card.genres.isNotEmpty) card.genres.first].join(' · ');
    if (band.kind == _ZoneBandKind.collectionShelf) {
      return EvTvCollectionStackCard(
        key: Key('ev_tv_zone_card_${band.id}_${card.id}'), card: card, subtitle: card.childCount != null ? '${card.childCount} 部' : null,
        designWidth: designW, designHeight: designH,
        focusNode: node, onActivity: scope.reportActivity,
        onSelect: () => evTvOpenBrowseDetail(_scope, card, _themeDriver.stop),
        onPlay: () => evTvOpenBrowseCardPlay(context, _scope, card, _themeDriver.stop),
      );
    }
    return band.kind == _ZoneBandKind.landscapeShelf
        ? EvTvCard.thumb(
            key: Key('ev_tv_zone_card_${band.id}_${card.id}'), artwork: card.art.landscape, title: card.title, subtitle: sub.isNotEmpty ? sub : null,
            designWidth: designW, designHeight: designH,
            watched: card.played == true, focusNode: node, onActivity: scope.reportActivity,
            onSelect: () => evTvOpenBrowseDetail(_scope, card, _themeDriver.stop),
            onPlay: () => evTvOpenBrowseCardPlay(context, _scope, card, _themeDriver.stop),
          )
        : EvTvCard.poster(
            key: Key('ev_tv_zone_card_${band.id}_${card.id}'), artwork: card.art.poster, title: card.title, subtitle: sub.isNotEmpty ? sub : null,
            designWidth: designW, designHeight: designH,
            watched: card.played == true, focusNode: node, onActivity: scope.reportActivity,
            onSelect: () => evTvOpenBrowseDetail(_scope, card, _themeDriver.stop),
            onPlay: () => evTvOpenBrowseCardPlay(context, _scope, card, _themeDriver.stop),
          );
  }

  Widget _buildAllSection(EvTheme theme, EvTvScale scale, EvTvScope scope, ZoneData data, int bandIdx, _ZoneBand band) {
    final tokens = EvTvTokens.of(context), unit = data.zone.unit.isNotEmpty ? data.zone.unit : '部';
    final chips = data.genreCounts.take(10).toList(), zoneColor = theme.zoneColor(data.zone.colorSlot);
    final baseBg = theme.isPaper ? const Color(0xFFF3EFE6) : const Color(0xFF14141A);
    final collage = <ArtworkRef>[
      ...data.collage.take(9),
      if (data.collage.length < 9)
        for (final c in [...?data.latest?.items, ...?data.highRated?.items])
          if (c.art.poster.layers.isNotEmpty) c.art.poster.layers.first.source,
    ].take(9).toList();

    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);
    return Column(key: const Key('ev_tv_zone_all_section'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      EvTvBrowseShelfHeader(title: band.title),
      if (chips.isNotEmpty)
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, scale.dp(22), gutter, scale.dp(24)),
          child: Wrap(key: const Key('ev_tv_zone_genre_chips'), spacing: scale.dp(14), runSpacing: scale.dp(14), children: [
            for (var i = 0; i < chips.length; i++)
              EvTvPill(
                key: Key('ev_tv_zone_genre_chip_${chips[i].value}'), focusNode: _chipNode(i), label: chips[i].label,
                trailing: chips[i].count != null ? Text('${chips[i].count}') : null, onActivity: scope.reportActivity,
                onFocusChange: (f) { if (f) _setActiveBand(bandIdx); }, onPressed: () => _openGenreWall(data, chips[i]),
                onKeyEvent: (_, e) {
                  final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                  if (a == EvTvAction.left && i > 0) { _chipNode(i - 1).requestFocus(); return KeyEventResult.handled; }
                  if (a == EvTvAction.right && i + 1 < chips.length) { _chipNode(i + 1).requestFocus(); return KeyEventResult.handled; }
                  if (a == EvTvAction.up) { _focusBand(bandIdx - 1); return KeyEventResult.handled; }
                  if (a == EvTvAction.down) { if (evTvFocusUsable(_browseAllCardNode)) _browseAllCardNode.requestFocus(); return KeyEventResult.handled; }
                  return KeyEventResult.ignored;
                },
              ),
          ]),
        )
      else
        SizedBox(height: scale.dp(24)),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: EvTvFocusable(
          key: const Key('ev_tv_zone_browse_all_card'), kind: EvTvFocusKind.card, focusNode: _browseAllCardNode,
          onActivity: scope.reportActivity, onFocusChange: (f) { if (f) _setActiveBand(bandIdx); },
          onSelect: () => _openAll(data), semanticLabel: '浏览全部 ${data.zone.total} $unit',
          onKeyEvent: (_, e) {
            if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.up) {
              if (chips.isNotEmpty && evTvFocusUsable(_chipNode(0))) { _chipNode(0).requestFocus(); }
              else { _focusBand(bandIdx - 1); }
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          builder: (_, focused) {
            final r = BorderRadius.circular(scale.dp(18));
            return Container(
              width: scale.dp(580), height: scale.dp(240),
              decoration: BoxDecoration(
                borderRadius: r, border: focused ? null : Border.all(color: theme.line),
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [zoneColor.withValues(alpha: theme.isPaper ? 0.24 : 0.34), theme.isPaper ? const Color(0xFFF0EEE6) : const Color(0xFF16161C)]),
                boxShadow: focused ? tokens.focusRing(scale) : null,
              ),
              child: ClipRRect(
                borderRadius: r,
                child: Stack(fit: StackFit.expand, children: [
                  if (collage.isNotEmpty)
                    Positioned(right: -scale.dp(26), top: -scale.dp(24), width: scale.dp(330), child: IgnorePointer(
                      child: Opacity(opacity: 0.62, child: Transform.rotate(angle: -0.14, child: Wrap(spacing: scale.dp(8), runSpacing: scale.dp(8), children: [
                        for (final ref in collage)
                          ClipRRect(borderRadius: BorderRadius.circular(scale.dp(6)), child: EvTvArtwork.ref(source: ref, width: scale.dp(96), height: scale.dp(144), designWidth: 96)),
                      ]))),
                    )),
                  IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                    begin: Alignment.centerLeft, end: Alignment.centerRight, stops: const [0.0, 0.56, 0.85],
                    colors: [baseBg, baseBg.withValues(alpha: 0.86), baseBg.withValues(alpha: 0.0)],
                  )))),
                  Padding(padding: EdgeInsets.all(scale.dp(28)), child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('浏览全部 ${data.zone.total} $unit', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.shelfStyle(scale.type.label, color: theme.ink)),
                    SizedBox(height: scale.dp(8)),
                    Text('按标题、评分、年份排列，支持字母跳转', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: theme.ink2)),
                  ])),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class _ZoneTopBarActionButton extends StatelessWidget {
  const _ZoneTopBarActionButton({
    super.key, required this.focusNode, required this.icon, this.label, this.round = false,
    this.semanticLabel, this.onPressed, this.onActivity,
  });

  final FocusNode focusNode;
  final EvIconData icon;
  final String? label, semanticLabel;
  final bool round;
  final VoidCallback? onPressed, onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), h = scale.dp(54);
    return EvTvFocusable(
      kind: EvTvFocusKind.tab, focusNode: focusNode, onSelect: onPressed, onActivity: onActivity, semanticLabel: semanticLabel ?? label,
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : const Color.fromRGBO(24, 24, 29, 0.72);
        final fg = focused ? tokens.focusFg : const Color(0xFFFFFFFF);
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: h, width: round ? h : null,
          padding: round ? EdgeInsets.zero : EdgeInsets.symmetric(horizontal: scale.dp(18)),
          decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(999),
            border: focused ? null : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.18)),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            EvIcon(icon, size: round ? scale.type.iconButton(h) : scale.type.icon(scale.type.body), color: fg),
            if (!round && label != null) ...[
              SizedBox(width: scale.dp(8)),
              Text(label!, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
            ],
          ]),
        );
      },
    );
  }
}
