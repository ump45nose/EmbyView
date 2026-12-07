import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';
import 'package:moonfin/embyview/ui/tv/wall/wall.dart';

import 'tv_test_helpers.dart';

class _FakeWallListing implements WallListing {
  _FakeWallListing(this._items, {Map<String, int> letterOffsets = const {}, Set<int>? failOffsetsOnce, this.failOffsetPredicate})
      : info = WallInfo(total: _items.length, letterOffsets: letterOffsets),
        failOffsetsOnce = failOffsetsOnce ?? <int>{};

  final List<MediaCard> _items;
  final List<int> requestedOffsets = [];
  final Set<int> failOffsetsOnce;
  bool Function(int offset)? failOffsetPredicate;
  @override
  final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    requestedOffsets.add(offset);
    if (failOffsetsOnce.remove(offset) || (failOffsetPredicate?.call(offset) ?? false)) {
      throw const EmbyViewFailure('分页加载失败，请重试', retryable: true);
    }
    if (offset >= _items.length) return Page(items: const [], total: _items.length);
    final end = (offset + limit).clamp(0, _items.length);
    return Page(
      items: _items.sublist(offset, end),
      total: _items.length,
      nextOffset: end < _items.length ? end : null,
    );
  }
}

class _MockWallData extends FakeTvData {
  _MockWallData({
    this.wallCompleter,
    this.wallListingBuilder,
    this.wallFacetsValue = const WallFacets(),
  });

  bool failFacetsOnce = false;
  Completer<WallListing>? wallCompleter;
  int wallCalls = 0;
  int facetsCalls = 0;
  final List<WallQuery> openedWallQueries = [];
  WallListing Function(WallQuery query)? wallListingBuilder;
  WallFacets wallFacetsValue;

  @override
  Future<WallListing> openWall(WallQuery query) async {
    wallCalls++;
    openedWallQueries.add(query);
    if (wallCompleter != null && !wallCompleter!.isCompleted) {
      return wallCompleter!.future;
    }
    return wallListingBuilder?.call(query) ?? _FakeWallListing(const []);
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async {
    facetsCalls++;
    if (failFacetsOnce) {
      failFacetsOnce = false;
      throw const EmbyViewFailure('筛选项加载失败，请重试');
    }
    return wallFacetsValue;
  }
}

CardArtwork _art(String id) {
  final bg = SpyArtworkRef('${id}_bg');
  final thumb = SpyArtworkRef('${id}_thumb');
  final poster = SpyArtworkRef('${id}_poster');
  return CardArtwork(
    stage: ArtworkPlan(layers: [ArtworkLayer(source: bg, fit: ArtworkFit.cover)]),
    landscape: ArtworkPlan(layers: [ArtworkLayer(source: thumb, fit: ArtworkFit.cover)]),
    poster: ArtworkPlan(layers: [ArtworkLayer(source: poster, fit: ArtworkFit.cover)]),
    backdrops: [bg],
    logo: SpyArtworkRef('${id}_logo'),
  );
}

Widget _tvApp(Widget child, {ThemeMode themeMode = ThemeMode.cinema}) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: EvThemeScope(themeMode: themeMode, child: child),
  ),
);

WallQuery _baseQuery({
  WallScope scope = const WallScope.zone('movie'),
  WallSort sort = WallSort.added,
  WallSortOrder? sortOrder,
  WatchFilter watched = WatchFilter.all,
  String? genreId,
  YearRange? years,
  TechFilter? technology,
}) => (
  scope: scope,
  sort: sort,
  sortOrder: sortOrder,
  watched: watched,
  genreId: genreId,
  years: years,
  technology: technology,
);

const _sampleFacets = WallFacets(
  watched: [
    FacetOption(value: WatchFilter.all, label: '全部', count: 12),
    FacetOption(value: WatchFilter.unplayed, label: '未看', count: 8),
    FacetOption(value: WatchFilter.played, label: '已看', count: 4),
    FacetOption(value: WatchFilter.favorite, label: '收藏', count: 2),
  ],
  genres: [
    FacetOption(value: 'g_scifi', label: '科幻', count: 5),
    FacetOption(value: 'g_drama', label: '剧情', count: 7),
  ],
  years: [
    FacetOption(value: YearRange(from: 2024, to: 2024), label: '2024', count: 3),
    FacetOption(value: YearRange(from: 2020, to: 2020), label: '2020', count: 2),
  ],
  technologies: [
    FacetOption(value: TechFilter.uhd4k, label: '4K', count: 4),
    FacetOption(value: TechFilter.dolbyVision, label: '杜比视界', count: 2),
    FacetOption(value: TechFilter.hdr, label: 'HDR', count: 3),
    FacetOption(value: TechFilter.surround51, label: '5.1', count: 5),
  ],
);

void main() {
  tearDown(EvTvQa.resetForTest);

  testWidgets('C3.1.1 Wall header resolves all 4 WallScopes and syncs top-bar filter capsule', (tester) async {
    configureTvTestViewport(tester);

    final cases = <(WallScope, String)>[
      (const WallScope.zone('movie'), '电影'),
      (const WallScope.feature(HomeFeature.shortHighRated), '100 分钟以内的高分电影'),
      (const WallScope.genre('g_scifi', name: '科幻'), '科幻'),
      (const WallScope.studio('st_a24', name: 'A24'), 'A24'),
    ];

    for (final (scope, expectedTitle) in cases) {
      final prefs = FakeTvPreferences();
      final accounts = FakeTvAccounts();
      final idle = FakeTvIdle();
      final nav = EvTvNavController(
        initialRoute: EvTvWallRoute(_baseQuery(scope: scope)),
        zones: const [ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 100, unit: '部')],
        idle: idle,
      );
      final movie = MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传', year: 1994, genres: const ['剧情'], art: _art('m1'));
      final data = _MockWallData(wallListingBuilder: (_) => _FakeWallListing([movie]));
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        navController: nav,
        slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
      )));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('ev_tv_wall_title'))).data, expectedTitle);
      expect(find.byKey(const Key('ev_tv_wall_sort_button')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_wall_filter_button')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_wall_chrome_filter_button')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_wall_chrome_filter_badge')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      nav.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
    }
  });

  testWidgets('C3.1.2 Sort popover switches sort, flips asc/desc in place, traps focus, restores on Back', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: EvTvWallRoute(_baseQuery(sort: WallSort.added), zoneId: 'movie', title: '电影'),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final items = List.generate(6, (i) => MediaCard(
      id: 'm_$i', kind: MediaKind.movie, title: '影片 $i', year: 2020 + i, genres: const ['剧情'], art: _art('m_$i'),
    ));
    final data = _MockWallData(
      wallFacetsValue: _sampleFacets,
      wallListingBuilder: (q) => _FakeWallListing(items, letterOffsets: q.sort == WallSort.title ? const {'A': 0} : const {}),
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
    )));
    await tester.pumpAndSettle();

    // Up from row 0 lands on sort button
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_sort_btn');

    // Open sort popover
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_sort_popover')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_sort_added');

    // Move up to title and select -> switches to WallSort.title ascending, popover stays open
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_sort_title');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(data.openedWallQueries.last.sort, WallSort.title);
    expect(data.openedWallQueries.last.effectiveSortOrder, WallSortOrder.ascending);
    expect(find.byKey(const Key('ev_tv_wall_sort_popover')), findsOneWidget);

    // Click title again -> flips to descending in place
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(data.openedWallQueries.last.sort, WallSort.title);
    expect(data.openedWallQueries.last.effectiveSortOrder, WallSortOrder.descending);

    // Press Back -> closes sort popover and restores focus to sort trigger button
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_sort_popover')), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_sort_btn');
  });

  testWidgets('C3.1.3 Filter popover keeps open & preserves chip focus, applied chips remove individually, empty-filter fallback focuses clear', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: EvTvWallRoute(_baseQuery(), zoneId: 'movie', title: '电影'),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final movie = MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010, genres: const ['科幻'], art: _art('m1'));
    final data = _MockWallData(
      wallFacetsValue: _sampleFacets,
      wallListingBuilder: (q) {
        if (q.genreId == 'g_scifi' && q.technology == TechFilter.uhd4k) {
          return _FakeWallListing(const []);
        }
        return _FakeWallListing([movie]);
      },
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
    )));
    await tester.pumpAndSettle();

    // Move to filter button and open filter popover
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_filter_btn');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsOneWidget);

    // Tap genre chip '科幻' -> popover stays open, focus stays on that exact chip, top-bar badge updates to 1
    await tester.tap(find.byKey(const Key('ev_tv_wall_fchip_genre_g_scifi')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_fchip_genre_g_scifi');
    expect(data.openedWallQueries.last.genreId, 'g_scifi');
    expect(find.descendant(of: find.byKey(const Key('ev_tv_wall_chrome_filter_badge')), matching: find.text('1')), findsOneWidget);

    // Tap tech chip '4K' -> combination yields 0 items, popover stays open, focus stays on tech chip
    await tester.tap(find.byKey(const Key('ev_tv_wall_fchip_tech_uhd4k')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_fchip_tech_uhd4k');
    expect(find.text('显示 0 部'), findsOneWidget);

    // Close popover via apply button -> shows empty-filter fallback and applied chips, autofocuses「清除全部筛选」
    await tester.tap(find.byKey(const Key('ev_tv_wall_filter_apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsNothing);
    expect(find.byKey(const Key('ev_tv_wall_applied_genre')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_applied_technology')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_empty_filtered')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_clear_all_filters')), findsOneWidget);

    // Remove just the technology applied chip -> restores movie while keeping genre chip
    await tester.tap(find.byKey(const Key('ev_tv_wall_applied_technology')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_applied_genre')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_applied_technology')), findsNothing);
    expect(find.byKey(const Key('ev_tv_wall_card_0')), findsOneWidget);
  });

  testWidgets('C3.1.4 A–Z rail only on title sort, skips dimmed empty letters, shows bubble, jumps & focuses first card', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: EvTvWallRoute(_baseQuery(sort: WallSort.title, sortOrder: WallSortOrder.ascending), zoneId: 'movie', title: '电影'),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final items = List.generate(96, (i) => MediaCard(
      id: 'movie_$i',
      kind: MediaKind.movie,
      title: i == 56 ? '流浪地球2' : '影片 $i',
      year: 2023,
      genres: const ['科幻'],
      art: _art('movie_$i'),
    ));
    final listing = _FakeWallListing(items, letterOffsets: const {'A': 0, 'G': 32, 'L': 56, 'Z': 88});
    final data = _MockWallData(wallListingBuilder: (_) => listing);
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r, pageSize: 48)),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_wall_alpha_bar')), findsOneWidget);

    // Move across 5 columns to rightmost column (index 5 in 6-column grid)
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_item_5');

    // Press ▶ from rightmost column -> enter A–Z bar at 'A' (skipping unavailable '#')
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_az_A');
    expect(find.byKey(const Key('ev_tv_wall_alpha_bubble')), findsOneWidget);

    // Single ▼ skips dimmed B..F directly to 'G', next ▼ skips H..K directly to 'L'
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_az_G');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_az_L');

    // Target page fetched, artwork deferred until settle
    expect(listing.requestedOffsets, contains(48));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    final ref56 = items[56].art.poster.layers.first.source as SpyArtworkRef;
    expect(ref56.fetchCount, greaterThan(0));

    // Press ◀ -> focus returns directly to grid card 56 (first item for 'L')
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_item_56');
  });

  testWidgets('QA presets b04-wall-movie and b05-wall-filter apply title sort and auto-open filter', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: EvTvWallRoute(_baseQuery(sort: WallSort.added), zoneId: 'movie', title: '电影'),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final movie = MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传', year: 1994, genres: const ['科幻'], art: _art('m1'));
    final data = _MockWallData(
      wallFacetsValue: _sampleFacets,
      wallListingBuilder: (_) => _FakeWallListing([movie], letterOffsets: const {'A': 0}),
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'b05-wall-filter', theme: ThemeMode.cinema));
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
    )));
    await tester.pumpAndSettle();

    expect(EvTvQa.pagePresetFor('b04-wall-movie'), isNotNull);
    expect(EvTvQa.pagePresetFor('b05-wall-filter'), isNotNull);
    expect(data.openedWallQueries.last.sort, WallSort.title);
    expect(data.openedWallQueries.last.effectiveSortOrder, WallSortOrder.ascending);
    expect(data.openedWallQueries.last.genreId, 'g_scifi');
    expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_alpha_bar')), findsOneWidget);
  });

  testWidgets('C3.1.5 Loading skeleton, error retry + Up to top bar, facets failure banner, and dual-theme min font + paper focus', (tester) async {
    configureTvTestViewport(tester);

    // 1. Loading skeleton + error retry + Up to top bar + facets failure banner
    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: EvTvWallRoute(_baseQuery(), zoneId: 'movie', title: '电影'),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final completer = Completer<WallListing>();
    final movie = MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传', year: 1994, genres: const ['剧情'], art: _art('m1'));
    final data = _MockWallData(
      wallCompleter: completer,
      wallFacetsValue: _sampleFacets,
      wallListingBuilder: (_) => _FakeWallListing([movie], letterOffsets: const {'A': 0}),
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
    )));
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_wall_skeleton')), findsOneWidget);

    // Complete with error -> full-page error state with autofocus on Retry, pressing Up reaches top bar
    completer.completeError(const EmbyViewFailure('网络异常'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_error')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_state_retry')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('ev_tv_tab_'));

    // Trigger facets failure on retry -> loads movie, facets banner shown
    data.failFacetsOnce = true;
    await tester.tap(find.byKey(const Key('ev_tv_state_retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_card_0')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_facets_banner')), findsOneWidget);

    // Retry facets banner -> clears banner
    await tester.tap(find.byKey(const Key('ev_tv_wall_facets_retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_facets_banner')), findsNothing);

    // 2. Dual-theme expectTvMinFont + Paper deep-ink focus assertion (#141413 bg / #FAF9F5 fg)
    for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
      final tPrefs = FakeTvPreferences(LocalPreferences(theme: mode));
      final tAccounts = FakeTvAccounts();
      final tIdle = FakeTvIdle();
      final tNav = EvTvNavController(
        initialRoute: EvTvWallRoute(_baseQuery(sort: WallSort.title, sortOrder: WallSortOrder.ascending), zoneId: 'movie', title: '电影'),
        idle: tIdle,
      );
      final tData = _MockWallData(
        wallFacetsValue: _sampleFacets,
        wallListingBuilder: (_) => _FakeWallListing([movie], letterOffsets: const {'A': 0}),
      );
      final tServices = EmbyViewServices(preferences: tPrefs, accounts: tAccounts, sessionId: 'sess_t', data: tData, idle: tIdle);

      await tester.pumpWidget(_tvApp(
        EvTvShellHost(
          services: tServices,
          navController: tNav,
          slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
        ),
        themeMode: mode,
      ));
      await tester.pumpAndSettle();

      // Focus sort button and verify min font + Paper inverted focus colors
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expectTvMinFont(tester);

      if (mode == ThemeMode.paper) {
        final sortBtn = find.byKey(const Key('ev_tv_wall_sort_button'));
        final animatedBox = tester.widget<AnimatedContainer>(
          find.descendant(of: sortBtn, matching: find.byType(AnimatedContainer)).first,
        );
        final dec = animatedBox.decoration as BoxDecoration;
        expect(dec.color, const Color(0xFF141413));
        final sortText = tester.widget<Text>(
          find.descendant(of: sortBtn, matching: find.text('标题')),
        );
        expect(sortText.style?.color, const Color(0xFFFAF9F5));
      }

      // Also open filter popover and verify expectTvMinFont inside popover
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expectTvMinFont(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      tNav.dispose();
      await tPrefs.close();
      await tAccounts.close();
      await tIdle.close();
    }
  });

  testWidgets('Filter popover collapses >6 genres/years, keeps selected visible, and toggles in place with focus', (tester) async {
    configureTvTestViewport(tester);

    final manyFacets = WallFacets(
      watched: _sampleFacets.watched,
      genres: [
        for (var i = 0; i < 10; i++) FacetOption(value: 'g_$i', label: '类型$i', count: 10 - i),
      ],
      years: [
        for (var i = 0; i < 9; i++) FacetOption(value: YearRange(from: 2026 - i, to: 2026 - i), label: '${2026 - i}', count: 2),
      ],
      technologies: _sampleFacets.technologies,
    );

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: EvTvWallRoute(_baseQuery(genreId: 'g_8'), zoneId: 'movie', title: '电影'),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final movie = MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传', year: 2024, genres: const ['类型8'], art: _art('m1'));
    final data = _MockWallData(wallFacetsValue: manyFacets, wallListingBuilder: (_) => _FakeWallListing([movie]));
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ev_tv_wall_filter_button')));
    await tester.pumpAndSettle();

    // First 6 genres + selected g_8 + toggle chip ('更多 +3') visible; g_7/g_9 hidden.
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_0')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_5')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_8')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_7')), findsNothing);
    expect(
      find.descendant(of: find.byKey(const Key('ev_tv_wall_fchip_genre_toggle')), matching: find.text('更多 +3')),
      findsOneWidget,
    );
    // Years also collapsed (6 visible + '更多 +3').
    expect(
      find.descendant(of: find.byKey(const Key('ev_tv_wall_fchip_year_toggle')), matching: find.text('更多 +3')),
      findsOneWidget,
    );
    // All 4 section titles visible.
    expect(find.text('观看状态'), findsOneWidget);
    expect(find.text('类型'), findsOneWidget);
    expect(find.text('年份'), findsOneWidget);
    expect(find.text('画质 / 音轨'), findsOneWidget);

    // Tap genre toggle -> expands all genres in place and keeps focus on toggle chip ('收起').
    await tester.tap(find.byKey(const Key('ev_tv_wall_fchip_genre_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_7')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_9')), findsOneWidget);
    expect(find.text('收起'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_fchip_genre_toggle');

    // Tap again -> collapses back.
    await tester.tap(find.byKey(const Key('ev_tv_wall_fchip_genre_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_7')), findsNothing);
  });

  testWidgets('A2 Filter popover preserves focus on 4K chip when title-sort alpha bar disappears on 0 results', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: EvTvWallRoute(_baseQuery(sort: WallSort.title, sortOrder: WallSortOrder.ascending), zoneId: 'movie', title: '电影'),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final movie = MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传', year: 1994, genres: const ['剧情'], art: _art('m1'));
    final data = _MockWallData(
      wallFacetsValue: _sampleFacets,
      wallListingBuilder: (q) {
        if (q.genreId == 'g_drama' && q.technology == TechFilter.uhd4k) {
          return _FakeWallListing(const []);
        }
        return _FakeWallListing([movie], letterOffsets: const {'A': 0});
      },
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r)),
    )));
    await tester.pumpAndSettle();

    // Alpha bar is visible in title sort with >0 items.
    expect(find.byKey(const Key('ev_tv_wall_alpha_bar')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_tv_wall_filter_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsOneWidget);

    // Select genre '剧情' first.
    await tester.tap(find.byKey(const Key('ev_tv_wall_fchip_genre_g_drama')));
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_fchip_genre_g_drama');
    expect(find.byKey(const Key('ev_tv_wall_alpha_bar')), findsOneWidget);

    // Simulate dynamic facets omitting the selected genre when 4K combo yields 0 items.
    data.wallFacetsValue = WallFacets(
      watched: _sampleFacets.watched,
      genres: const [FacetOption(value: 'g_scifi', label: '科幻', count: 0)],
      years: _sampleFacets.years,
      technologies: _sampleFacets.technologies,
    );

    // Select '4K' -> total drops to 0 and alpha bar disappears; focus MUST stay on 4K chip.
    await tester.tap(find.byKey(const Key('ev_tv_wall_fchip_tech_uhd4k')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_alpha_bar')), findsNothing);
    expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_fchip_tech_uhd4k');
    expect(find.text('显示 0 部'), findsOneWidget);
    // Selected genre chip is retained with count 0 and preserved label.
    expect(find.byKey(const Key('ev_tv_wall_fchip_genre_g_drama')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('ev_tv_wall_fchip_genre_g_drama')), matching: find.text('剧情')),
      findsOneWidget,
    );
  });

  testWidgets('page 0 failure shows error block with working retry, and later page failure retries on refocus', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final items = [
      for (var i = 0; i < 96; i++)
        MediaCard(id: 'p_$i', kind: MediaKind.movie, title: '影片 $i', year: 2024, genres: const ['剧情'], art: _art('p_$i')),
    ];
    var failPage1 = true;
    final listing = _FakeWallListing(items, failOffsetsOnce: {0}, failOffsetPredicate: (o) => o == 48 && failPage1);
    final data = _MockWallData(wallFacetsValue: _sampleFacets, wallListingBuilder: (_) => listing);
    final nav = EvTvNavController(initialRoute: EvTvWallRoute(_baseQuery(), zoneId: 'movie', title: '电影'));
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r, pageSize: 48)),
    )));
    await tester.pumpAndSettle();

    // Page 0 failed once -> error block is shown instead of blank placeholder cards.
    expect(find.byKey(const Key('ev_tv_wall_error')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_wall_grid')), findsNothing);

    // Retry page 0 -> grid appears with card 0.
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_wall_error')), findsNothing);
    expect(find.byKey(const Key('ev_tv_wall_grid')), findsOneWidget);
    expect(find.text('影片 0'), findsOneWidget);

    // Navigate down 8 rows to row 8 (index 48, page 1) while page 1 is failing -> stays placeholder.
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    final page1AttemptsBefore = listing.requestedOffsets.where((o) => o == 48).length;
    expect(page1AttemptsBefore, greaterThanOrEqualTo(1));
    expect(find.text('影片 48'), findsNothing);

    // Once network recovers, focusing another card on page 1 retries page 1 and renders its cards.
    failPage1 = false;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(listing.requestedOffsets.where((o) => o == 48).length, page1AttemptsBefore + 1);
    expect(find.text('影片 48'), findsOneWidget);
    expect(find.text('影片 49'), findsOneWidget);
  });
}
