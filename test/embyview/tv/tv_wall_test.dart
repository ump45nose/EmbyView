import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/wall/wall.dart';

import 'tv_test_helpers.dart';

class _FakeWallListing implements WallListing {
  _FakeWallListing(this._items, {Map<String, int> letterOffsets = const {}})
    : info = WallInfo(total: _items.length, letterOffsets: letterOffsets);

  final List<MediaCard> _items;
  final List<int> requestedOffsets = [];
  @override final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    requestedOffsets.add(offset);
    if (offset >= _items.length) return Page(items: const [], total: _items.length);
    final end = (offset + limit).clamp(0, _items.length);
    return Page(items: _items.sublist(offset, end), total: _items.length, nextOffset: end < _items.length ? end : null);
  }
}

class _MockWallData extends FakeTvData {
  _MockWallData({
    this.failWallOnce = false,
    this.wallListingBuilder,
    this.wallFacetsValue = const WallFacets(),
  });

  bool failWallOnce;
  int wallCalls = 0;
  final List<WallQuery> openedWallQueries = [];
  WallListing Function(WallQuery query)? wallListingBuilder;
  WallFacets wallFacetsValue;

  @override
  Future<WallListing> openWall(WallQuery query) async {
    wallCalls++;
    openedWallQueries.add(query);
    if (failWallOnce) {
      failWallOnce = false;
      throw const EmbyViewFailure('测试分区加载失败');
    }
    return wallListingBuilder?.call(query) ?? _FakeWallListing(const []);
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => wallFacetsValue;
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

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets('C2.4 Wall rightmost col ▶ enters A–Z bar, selecting L jumps to letterOffsets[L], ◀ returns focus to that card', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: const EvTvWallRoute(
        (scope: WallScope.zone('movie'), sort: WallSort.title, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
        zoneId: 'movie', title: '电影',
      ),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final items = List.generate(96, (i) => MediaCard(
      id: 'movie_$i', kind: MediaKind.movie,
      title: i == 56 ? '流浪地球2' : '影片 $i',
      year: 2023, genres: const ['科幻'], art: _art('movie_$i'),
    ));
    final listing = _FakeWallListing(items, letterOffsets: const {'A': 0, 'C': 16, 'G': 32, 'L': 56, 'Z': 88});
    final data = _MockWallData(wallListingBuilder: (_) => listing);
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r, pageSize: 48)),
    )));
    await tester.pumpAndSettle();

    // Move across 7 columns to rightmost column (index 7)
    for (var i = 0; i < 7; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(find.descendant(of: find.byKey(const Key('ev_tv_wall_focused_info')), matching: find.text('影片 7')), findsOneWidget);

    // Press ▶ from rightmost column -> enter A–Z bar at 'A'
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_az_A');

    // Step down to 'L' (index 10 in A B C D E F G H J K L)
    final stepsToL = kEvTvWallLetters.indexOf('L');
    for (var i = 0; i < stepsToL; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_az_L');
    // Offset 56 is in page 1 (offset 48) -> metadata fetched, grid positioned, artwork still deferred before settle
    expect(listing.requestedOffsets, contains(48));
    expect(find.byKey(const Key('ev_tv_wall_card_56')), findsOneWidget);
    final refG = items[32].art.poster.layers.first.source as SpyArtworkRef;
    final ref56 = items[56].art.poster.layers.first.source as SpyArtworkRef;
    expect(refG.fetchCount, 0);
    expect(ref56.fetchCount, 0);

    // After settling past the A–Z jump timer, only visible rows load artwork; skipped intermediate G never decoded
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(refG.fetchCount, 0);
    expect(ref56.fetchCount, greaterThan(0));

    // Press ◀ -> focus returns directly to grid card 56 (first item for 'L')
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_item_56');
  });

  testWidgets('C2.4 Wall from WallSort.added ▶ into A–Z switches to WallSort.title and keeps focus on A–Z bar', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(
      initialRoute: const EvTvWallRoute(
        (scope: WallScope.zone('movie'), sort: WallSort.added, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
        zoneId: 'movie', title: '电影',
      ),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final addedItems = List.generate(16, (i) => MediaCard(
      id: 'added_$i', kind: MediaKind.movie, title: '最新影片 $i', year: 2024, genres: const ['剧情'], art: _art('added_$i'),
    ));
    final titleItems = List.generate(80, (i) => MediaCard(
      id: 'movie_$i', kind: MediaKind.movie,
      title: i == 56 ? '流浪地球2' : '影片 $i',
      year: 2023, genres: const ['科幻'], art: _art('movie_$i'),
    ));
    final addedListing = _FakeWallListing(addedItems);
    final titleListing = _FakeWallListing(titleItems, letterOffsets: const {'A': 0, 'C': 16, 'L': 56, 'Z': 72});
    final data = _MockWallData(
      wallListingBuilder: (q) => q.sort == WallSort.title ? titleListing : addedListing,
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(wall: (_, r) => EvTvWallPage(route: r, pageSize: 48)),
    )));
    await tester.pumpAndSettle();

    // Move across 7 columns to rightmost column (index 7) under WallSort.added
    for (var i = 0; i < 7; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(find.descendant(of: find.byKey(const Key('ev_tv_wall_focused_info')), matching: find.text('最新影片 7')), findsOneWidget);

    // Press ▶ -> enters A–Z bar, auto-switches to WallSort.title & reloads once, keeping focus on A–Z bar
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(data.openedWallQueries.map((q) => q.sort).toList(), [WallSort.added, WallSort.title]);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_az_A');

    // Step down to 'L' -> jumps to letterOffsets['L'] (56)
    final stepsToL = kEvTvWallLetters.indexOf('L');
    for (var i = 0; i < stepsToL; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_az_L');
    expect(titleListing.requestedOffsets, contains(48));
    expect(find.byKey(const Key('ev_tv_wall_card_56')), findsOneWidget);

    // Press ◀ -> returns focus to grid card 56
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_wall_item_56');
  });

  testWidgets('Wall voice filter parsing, filter clear on empty results, and error retry', (tester) async {
    // Pure parser unit checks
    const facets = WallFacets(genres: [
      FacetOption(value: 'g_scifi', label: '科幻'),
      FacetOption(value: 'g_action', label: '动作'),
    ]);
    final r1 = parseVoiceWallFilter('2020年以后的科幻片 4K 未看', facets);
    expect(r1.hasStructuredFilter, isTrue);
    expect(r1.years?.from, 2020);
    expect(r1.years?.to, isNull);
    expect(r1.genreId, 'g_scifi');
    expect(r1.technology, TechFilter.uhd4k);
    expect(r1.watched, WatchFilter.unplayed);
    expect(r1.fallbackKeyword, isNull);

    final r2 = parseVoiceWallFilter('90年代 杜比视界 高分', facets);
    expect(r2.years?.from, 1990);
    expect(r2.years?.to, 1999);
    expect(r2.technology, TechFilter.dolbyVision);
    expect(r2.sort, WallSort.score);

    final r3 = parseVoiceWallFilter('诺兰蝙蝠侠', facets);
    expect(r3.hasStructuredFilter, isFalse);
    expect(r3.fallbackKeyword, '诺兰蝙蝠侠');

    // Widget test: error retry -> voice filter -> empty filtered state -> clear filters -> keyword fallback to search
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final voice = FakeTvVoice();
    final nav = EvTvNavController(
      initialRoute: const EvTvWallRoute(
        (scope: WallScope.zone('movie'), sort: WallSort.added, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
        zoneId: 'movie', title: '电影',
      ),
      idle: idle,
    );
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); await voice.close(); });

    final movie = MediaCard(id: 'm1', kind: MediaKind.movie, title: '流浪地球2', year: 2023, art: _art('m1'));
    final data = _MockWallData(
      failWallOnce: true,
      wallFacetsValue: facets,
      wallListingBuilder: (q) => q.genreId == 'g_scifi' && q.technology == TechFilter.uhd4k
          ? _FakeWallListing(const [])
          : _FakeWallListing([movie]),
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle, voice: voice);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(
        wall: (_, r) => EvTvWallPage(route: r),
        search: (_, r) => Center(child: Text('SEARCH_${r.initialQuery}')),
      ),
    )));
    await tester.pumpAndSettle();

    // Error card shown, retry loads movie
    expect(find.byKey(const Key('ev_tv_error_card')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('ev_tv_wall_focused_info')), matching: find.text('流浪地球2')), findsOneWidget);

    // Move ▲ to filter bar, ▶ 5 times to voice chip, OK opens voice overlay
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('ev_tv_wall_voice_overlay')), findsOneWidget);
    expect(voice.startCalls, 1);

    // Speak structured filter that yields empty results -> EvTvEmptyState with 「清除筛选」
    voice.emitFinal('2020年以后的科幻 4K');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);
    expect(find.text('清除筛选'), findsOneWidget);
    expect(data.openedWallQueries.last.genreId, 'g_scifi');
    expect(data.openedWallQueries.last.technology, TechFilter.uhd4k);
    expect(data.openedWallQueries.last.years?.from, 2020);

    // Press OK on 「清除筛选」 -> restores unfiltered wall
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('ev_tv_wall_focused_info')), matching: find.text('流浪地球2')), findsOneWidget);

    // Open voice overlay again and speak non-filter keyword -> navigates to search route
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    voice.emitFinal('黑暗骑士');
    await tester.pumpAndSettle();
    expect(find.text('SEARCH_黑暗骑士'), findsOneWidget);
  });
}
