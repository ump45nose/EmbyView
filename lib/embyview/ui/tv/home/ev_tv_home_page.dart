import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/home/home_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_stage.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_support.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum _HomeBandKind { continueWatching, zones, feature, posterShelf, collectionShelf, landscapeShelf }

class _HomeBand {
  const _HomeBand({
    required this.id, required this.kind, required this.title,
    this.subtitle, this.moreLabel, this.onMore,
    this.resumeItems = const [], this.zones = const [], this.cards = const [], this.spread, this.featureAccent,
  });

  final String id, title;
  final _HomeBandKind kind;
  final String? subtitle, moreLabel;
  final VoidCallback? onMore;
  final List<ResumeCard> resumeItems;
  final List<ZoneTile> zones;
  final List<MediaCard> cards;
  final FeatureSpread? spread;
  final Color? featureAccent;
}

/// TV Home page aligned with tv4 (`b01-home-cinema`, `b02-home-paper`).
class EvTvHomePage extends StatefulWidget {
  const EvTvHomePage({
    super.key, this.route = const EvTvHomeRoute(), this.themeController,
    this.saverFeed, this.themeDelay = const Duration(milliseconds: 1500), this.enableAutoRotate = true,
  });

  final EvTvHomeRoute route;
  final EvTvHomeThemeController? themeController;
  final EvTvSaverFeed? saverFeed;
  final Duration themeDelay;
  final bool enableAutoRotate;

  @override
  State<EvTvHomePage> createState() => _EvTvHomePageState();
}

class _EvTvHomePageState extends State<EvTvHomePage> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey<EvTvHomeStageState> _heroKey = GlobalKey<EvTvHomeStageState>();
  final ValueNotifier<bool> _pauseRotate = ValueNotifier<bool>(false);
  final Map<String, EvTvHorizontalRailController> _rails = {};
  final Map<String, FocusNode> _bandNodes = {}, _moreNodes = {};
  final Map<String, GlobalKey> _bandKeys = {};

  EvTvHomeThemeController? _ownedThemeCtrl;
  late final EvTvBrowseThemeDriver _themeDriver = EvTvBrowseThemeDriver(
    controller: _themeCtrl,
    isActive: () => _isHomeActive,
    scopeProvider: () => _scope,
    resolveThemeSong: (itemId) => _logic?.themeSongFor(itemId) ?? Future.value(),
  );
  EvTvScope? _scope;
  EvTvRouteEntry? _homeEntry;
  EmbyViewServices? _boundServices;
  HomeLogic? _logic;
  HomeData? _lastHome;
  ShelfSort? _lastRenderedSort;
  List<ZoneTile> _lastRenderedZones = const [];
  StreamSubscription<LocalPreferences>? _prefSub;
  StreamSubscription<ImmersionSnapshot>? _immSub;

  List<HomeRecommendation> _recommendations = const [];
  List<_HomeBand> _bands = const [];
  bool _wasHomeActive = true;
  int _activeBand = 0;
  int? _lastScrolledBand;
  Size? _lastViewportSize;

  EvTvHomeThemeController get _themeCtrl => widget.themeController ?? (_ownedThemeCtrl ??= EvTvHomeThemeController());
  bool get _isHomeActive => mounted && (_scope?.nav.current is EvTvHomeRoute);

  EvTvHorizontalRailController _railFor(String id) => _rails.putIfAbsent(id, EvTvHorizontalRailController.new);
  FocusNode _bandNode(String id) => _bandNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_home_band_$id'));
  FocusNode _moreNode(String id) => _moreNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_home_more_$id'));
  GlobalKey _bandKey(String id) => _bandKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'ev_tv_home_band_key_$id'));

  void _rebuildLogic(EmbyViewServices services) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    final logic = HomeLogic(services: services);
    logic.addListener(_onLogicChanged);
    _logic = logic;
    _lastHome = null;
    _lastRenderedSort = null;
    _lastRenderedZones = const [];
    _recommendations = const [];
    _bands = const [];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final first = _scope == null;
    final changed = !identical(_boundServices, scope.services);
    if (!identical(_scope?.nav, scope.nav)) { _scope?.nav.removeListener(_onNavChanged); scope.nav.addListener(_onNavChanged); }
    _scope = scope;
    _bindHomeBack(scope.nav);
    if (first || changed) {
      _boundServices = scope.services;
      _rebuildLogic(scope.services);
      _attachStreams(scope.services);
      unawaited(_logic!.load());
    }
  }

  void _bindHomeBack(EvTvNavController nav) {
    final entry = nav.stack.where((e) => e.route is EvTvHomeRoute).lastOrNull;
    if (identical(_homeEntry, entry)) {
      if (entry != null && entry.onLocalBack == null) entry.onLocalBack = _handleLocalBack;
      return;
    }
    if (_homeEntry?.onLocalBack == _handleLocalBack) _homeEntry!.onLocalBack = null;
    _homeEntry = entry;
    _homeEntry?.onLocalBack = _handleLocalBack;
  }

  bool _handleLocalBack() {
    if (_activeBand <= 0) return false;
    _focusBand(0);
    return true;
  }

  void _syncTopBarHidden() {
    final nav = _scope?.nav, state = _logic?.state;
    if (nav == null || state == null || !mounted || !_isHomeActive) return;
    nav.setTopBarHidden(!state.loading && !state.showingError && _recommendations.isNotEmpty && _activeBand > 0);
  }

  void _attachStreams(EmbyViewServices services) {
    unawaited(_prefSub?.cancel());
    unawaited(_immSub?.cancel());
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
    if (nav != null) _bindHomeBack(nav);
    final homeNow = _isHomeActive;
    if (_wasHomeActive && !homeNow) { _themeDriver.stop(); }
    else if (!_wasHomeActive && homeNow) {
      if (_themeDriver.activeCard != null) _themeDriver.arm(_themeDriver.activeCard!, delay: widget.themeDelay);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncTopBarHidden());
    }
    _wasHomeActive = homeNow;
  }

  void _onLogicChanged() {
    final scope = _scope, logic = _logic;
    if (!mounted || scope == null || logic == null) return;
    final state = logic.state;
    if (state.showingError || (!state.loading && state.emptyLibraries)) {
      _lastHome = null;
      _lastRenderedSort = null;
      _lastRenderedZones = const [];
      _recommendations = const [];
      _bands = const [];
      _syncTopBarHidden();
      return;
    }
    final home = state.home;
    final homeChanged = !identical(home, _lastHome);
    final sortChanged = state.seriesSort != _lastRenderedSort;
    final zonesChanged = !identical(state.zones, _lastRenderedZones);
    if (home != null && !state.emptyLibraries && (homeChanged || sortChanged || zonesChanged)) {
      final isInitial = _lastHome == null;
      _lastHome = home;
      _lastRenderedSort = state.seriesSort;
      _lastRenderedZones = state.zones;
      if (state.zones.isNotEmpty && scope.nav.zones.isEmpty) scope.nav.setZones(state.zones);
      if (homeChanged) widget.saverFeed?.updateFromHome(home);
      final recs = evTvResolveHomeRecommendations(home);
      final bands = _buildBands(home, state.seriesSort, state.zones, scope);
      _recommendations = recs;
      _bands = bands;
      _activeBand = isInitial ? 0 : _activeBand.clamp(0, bands.length);
      _lastScrolledBand = null;
      _syncTopBarHidden();
      if (isInitial) {
        final initialCard = recs.firstOrNull?.card;
        if (initialCard != null) _themeDriver.arm(initialCard, delay: widget.themeDelay);
        if (recs.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _recommendations.isEmpty || !_isHomeActive || scope.nav.hasOpenModal) return;
            final lbl = FocusManager.instance.primaryFocus?.debugLabel ?? '';
            if (!lbl.startsWith('ev_tv_tab_') && !lbl.startsWith('ev_tv_topbar_') && lbl != 'ev_tv_shell_avatar') {
              _heroKey.currentState?.focusPrimaryAction();
            }
          });
        }
      }
    }
  }

  List<_HomeBand> _buildBands(HomeData home, ShelfSort seriesSort, List<ZoneTile> zones, EvTvScope scope) {
    final nav = scope.nav;
    final sortLabel = switch (seriesSort) {
      ShelfSort.added => '最近添加', ShelfSort.score => '评分最高', ShelfSort.title => '按标题',
    };
    final bands = <_HomeBand>[];
    if (home.continueWatching.isNotEmpty) {
      bands.add(_HomeBand(id: 'continue_watching', kind: _HomeBandKind.continueWatching, title: '继续观看', resumeItems: home.continueWatching));
    }
    final effectiveZones = zones.isNotEmpty ? zones : home.zones;
    if (effectiveZones.isNotEmpty) {
      bands.add(_HomeBand(
        id: 'zones', kind: _HomeBandKind.zones, title: '片库', moreLabel: '管理分区 ›',
        onMore: () => nav.push(const EvTvSettingsRoute(initialSection: 'zones'), preferContentFocus: true), zones: effectiveZones,
      ));
    }
    if (home.shortHighRated != null && home.shortHighRated!.total > 0) {
      bands.add(_HomeBand(id: 'feature_short', kind: _HomeBandKind.feature, title: '100 分钟以内的高分电影', spread: home.shortHighRated!, featureAccent: const Color(0xFFE8C27A)));
    }
    void addShelf(HomeShelf? s, String fallback, _HomeBandKind kind, {String? subtitle, String? fallbackZoneId}) {
      if (s == null || s.items.isEmpty) return;
      final t = s.title.isNotEmpty ? s.title : fallback;
      final onMore = s.more != null
          ? () => nav.push(EvTvWallRoute(s.more!, zoneId: fallbackZoneId, title: t), preferContentFocus: true)
          : (fallbackZoneId != null ? () => nav.push(EvTvZoneRoute(fallbackZoneId, title: t), preferContentFocus: true) : null);
      bands.add(_HomeBand(id: s.id, kind: kind, title: t, subtitle: subtitle, moreLabel: onMore != null ? '查看全部 ›' : null, onMore: onMore, cards: s.items));
    }
    addShelf(home.recentMovies, '最近添加', _HomeBandKind.posterShelf, subtitle: '电影', fallbackZoneId: 'movie');
    addShelf(home.anime, '番剧', _HomeBandKind.posterShelf, subtitle: sortLabel, fallbackZoneId: 'anime');
    if (home.uhdDolbyVision != null && home.uhdDolbyVision!.total > 0) {
      bands.add(_HomeBand(id: 'feature_dv', kind: _HomeBandKind.feature, title: '4K 杜比视界', spread: home.uhdDolbyVision!, featureAccent: const Color(0xFF7FA7FF)));
    }
    addShelf(home.series, '剧集', _HomeBandKind.posterShelf, subtitle: sortLabel, fallbackZoneId: 'tv');
    addShelf(home.collections, '合集', _HomeBandKind.collectionShelf, fallbackZoneId: 'box');
    addShelf(home.documentaries, '纪录片', _HomeBandKind.landscapeShelf, fallbackZoneId: 'doc');
    return bands;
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
      if (b.kind == _HomeBandKind.feature) { final n = _bandNode(b.id); if (evTvFocusUsable(n)) n.requestFocus(); }
      else { _railFor(b.id).focusRemembered(); }
    });
  }

  @override
  void dispose() {
    _themeDriver.stop();
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    if (_homeEntry?.onLocalBack == _handleLocalBack) _homeEntry!.onLocalBack = null;
    _scope?.nav.removeListener(_onNavChanged);
    unawaited(_prefSub?.cancel()); unawaited(_immSub?.cancel());
    for (final c in _rails.values) { c.dispose(); }
    for (final n in _bandNodes.values) { n.dispose(); }
    for (final n in _moreNodes.values) { n.dispose(); }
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
        if (state.loading && state.home == null) {
          return const EvTvBrowseSkeleton(key: Key('ev_tv_home_loading'), landscapeFirst: true);
        }
        if (state.showingError) {
          final msg = state.error is EmbyViewFailure ? (state.error! as EmbyViewFailure).reason : '无法连接媒体库，请稍后重试。';
          return ColoredBox(
            color: theme.bg,
            child: _upToTopBar(
              scope,
              EvTvErrorCard(
                title: '首页加载失败',
                description: msg,
                onPrimaryAction: () => unawaited(logic.retry()),
              ),
            ),
          );
        }
        if (state.emptyLibraries || (_recommendations.isEmpty && _bands.isEmpty)) {
          return ColoredBox(
            color: theme.bg,
            child: _upToTopBar(
              scope,
              EvTvEmptyState(
                title: '片库里还没有影片',
                description: '可以在 Emby 服务器添加媒体库，或从右上角头像切换账号。',
                actionLabel: '重新加载',
                actionIcon: EvIcons.refresh,
                onAction: () => unawaited(logic.load(refreshZones: true)),
              ),
            ),
          );
        }

        return ColoredBox(
          key: const Key('ev_tv_home_page'), color: theme.bg,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              key: const Key('ev_tv_home_scroller'), controller: _scroll, physics: const NeverScrollableScrollPhysics(),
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
                    child: _buildBand(theme, scale, scope, i + 1, _bands[i])),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBand(EvTheme theme, EvTvScale scale, EvTvScope scope, int bandIdx, _HomeBand band) {
    if (band.kind == _HomeBandKind.feature && band.spread != null) {
      final sp = band.spread!;
      return EvTvFeatureSpreadCard(
        key: Key('ev_tv_home_feature_${band.id}'), spread: sp, title: band.title, accent: band.featureAccent ?? theme.brand,
        focusNode: _bandNode(band.id), onActivity: scope.reportActivity,
        onFocusChange: (f) { if (f) _setActiveBand(bandIdx); },
        onSelect: () => scope.nav.push(EvTvWallRoute(sp.query, title: band.title), preferContentFocus: true),
        onKeyEvent: (_, e) {
          final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
          if (a == EvTvAction.up) { _focusBand(bandIdx - 1); return KeyEventResult.handled; }
          if (a == EvTvAction.down) { _focusBand(bandIdx + 1); return KeyEventResult.handled; }
          return KeyEventResult.ignored;
        },
      );
    }
    final hasMore = band.moreLabel != null && band.onMore != null, moreNode = hasMore ? _moreNode(band.id) : null, ctrl = _railFor(band.id);
    final landLayout = EvTvRowCardLayout.of(scale, EvTvRowCardKind.landscape);
    final posterLayout = EvTvRowCardLayout.of(scale, EvTvRowCardKind.poster);
    final (itemExtent, itemSpacing, railHeight, gutter, count, cardLayout) = switch (band.kind) {
      _HomeBandKind.continueWatching => (landLayout.cardWidth, landLayout.gap, landLayout.cardHeight + scale.dp(156), landLayout.gutter, band.resumeItems.length, landLayout),
      _HomeBandKind.zones => (scale.dp(330), landLayout.gap, scale.dp(236), landLayout.gutter, band.zones.length, null),
      _HomeBandKind.landscapeShelf => (landLayout.cardWidth, landLayout.gap, landLayout.cardHeight + scale.dp(156), landLayout.gutter, band.cards.length, landLayout),
      _HomeBandKind.posterShelf || _HomeBandKind.collectionShelf => (posterLayout.cardWidth, posterLayout.gap, posterLayout.cardHeight + scale.dp(156), posterLayout.gutter, band.cards.length, posterLayout),
      _HomeBandKind.feature => (0.0, 0.0, 0.0, 0.0, 0, null),
    };
    return Column(key: Key('ev_tv_home_row_${band.id}'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      EvTvBrowseShelfHeader(
        title: band.title, subtitle: band.subtitle, moreLabel: band.moreLabel,
        moreKey: hasMore ? Key('ev_tv_home_more_${band.id}') : null, moreFocusNode: moreNode,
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
        key: ValueKey('ev_tv_home_rail_${band.id}'), controller: ctrl, initialFocusedIndex: ctrl.focusedIndex,
        itemCount: count, itemExtent: itemExtent, itemSpacing: itemSpacing, height: railHeight,
        padding: EdgeInsets.fromLTRB(gutter, scale.dp(26), gutter, scale.dp(20)),
        onFocusedIndexChanged: (_) => _setActiveBand(bandIdx),
        onExitUp: () => _focusBand(bandIdx - 1), onExitDown: () => _focusBand(bandIdx + 1),
        onExitRight: moreNode != null ? () { if (evTvFocusUsable(moreNode)) moreNode.requestFocus(); } : null,
        itemBuilder: (_, i, node, _) => _buildItem(scale, band, i, node, scope, cardLayout),
      ),
    ]);
  }

  Widget _buildItem(EvTvScale scale, _HomeBand band, int index, FocusNode node, EvTvScope scope, EvTvRowCardLayout? layout) {
    final designW = layout?.designWidthFor(scale);
    final designH = layout?.designHeightFor(scale);
    if (band.kind == _HomeBandKind.continueWatching) {
      final r = band.resumeItems[index], t = r.card.seriesName?.trim().isNotEmpty == true ? r.card.seriesName!.trim() : r.card.title;
      return EvTvCard.thumb(
        key: Key('ev_tv_home_resume_${r.card.id}'), artwork: r.card.art.landscape, title: t, subtitle: evTvFormatResumeSubtitle(r),
        progress: evTvResumeProgress(r), designWidth: designW ?? 320, designHeight: designH ?? 180, focusNode: node, onActivity: scope.reportActivity,
        onSelect: () => evTvOpenBrowseDetail(_scope, r.card, _themeDriver.stop),
        onPlay: () => evTvOpenBrowseResume(context, _scope, r, _themeDriver.stop),
      );
    }
    if (band.kind == _HomeBandKind.zones) {
      final z = band.zones[index];
      return EvTvZoneTileCard(
        key: Key('ev_tv_home_zone_${z.id}'), zone: z, focusNode: node, onActivity: scope.reportActivity,
        onSelect: () => scope.nav.selectTopTab(EvTvZoneRoute(z.id, title: z.name)),
      );
    }
    final card = band.cards[index];
    final sub = [if (card.year != null) '${card.year}', if (card.genres.isNotEmpty) card.genres.first].join(' · ');
    if (band.kind == _HomeBandKind.collectionShelf) {
      return EvTvCollectionStackCard(
        key: Key('ev_tv_home_card_${band.id}_${card.id}'), card: card, subtitle: card.childCount != null ? '${card.childCount} 部' : null,
        designWidth: designW ?? 200, designHeight: designH ?? 300,
        focusNode: node, onActivity: scope.reportActivity,
        onSelect: () => evTvOpenBrowseDetail(_scope, card, _themeDriver.stop),
        onPlay: () => evTvOpenBrowseCardPlay(context, _scope, card, _themeDriver.stop),
      );
    }
    return band.kind == _HomeBandKind.landscapeShelf
        ? EvTvCard.thumb(
            key: Key('ev_tv_home_card_${band.id}_${card.id}'), artwork: card.art.landscape, title: card.title, subtitle: sub.isNotEmpty ? sub : null,
            designWidth: designW ?? 320, designHeight: designH ?? 180,
            watched: card.played == true, focusNode: node, onActivity: scope.reportActivity,
            onSelect: () => evTvOpenBrowseDetail(_scope, card, _themeDriver.stop),
            onPlay: () => evTvOpenBrowseCardPlay(context, _scope, card, _themeDriver.stop),
          )
        : EvTvCard.poster(
            key: Key('ev_tv_home_card_${band.id}_${card.id}'), artwork: card.art.poster, title: card.title, subtitle: sub.isNotEmpty ? sub : null,
            designWidth: designW ?? 200, designHeight: designH ?? 300,
            watched: card.played == true, focusNode: node, onActivity: scope.reportActivity,
            onSelect: () => evTvOpenBrowseDetail(_scope, card, _themeDriver.stop),
            onPlay: () => evTvOpenBrowseCardPlay(context, _scope, card, _themeDriver.stop),
          );
  }
}
