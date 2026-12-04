import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/wall/wall.dart';

import 'tv_test_helpers.dart';

class _FakePreviewRef implements PreviewRef {
  const _FakePreviewRef(this.id, this.name);
  @override final String id, name;
  @override Duration? get duration => const Duration(minutes: 2);
}

class _SpyImmersion extends FakeTvImmersion {
  final _changes = StreamController<ImmersionSnapshot>.broadcast(sync: true);
  ImmersionSnapshot _snapshot = const ImmersionSnapshot();
  final List<PreviewRef?> playedThemes = [];
  final List<bool> muteCalls = [];

  @override ImmersionSnapshot get snapshot => _snapshot;
  @override Stream<ImmersionSnapshot> get changes => _changes.stream;

  @override
  Future<void> playTheme(PreviewRef? song) async {
    playedThemes.add(song);
    _snapshot = ImmersionSnapshot(theme: song == null ? PreviewState.idle : PreviewState.ready, themeMuted: _snapshot.themeMuted);
    _changes.add(_snapshot);
  }

  @override
  Future<void> setThemeMuted(bool muted) async {
    muteCalls.add(muted);
    _snapshot = ImmersionSnapshot(theme: _snapshot.theme, themeMuted: muted);
    _changes.add(_snapshot);
  }

  @override
  Future<void> stop() async {
    await super.stop();
    _snapshot = const ImmersionSnapshot(theme: PreviewState.idle);
    _changes.add(_snapshot);
  }

  Future<void> close() => _changes.close();
}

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

class _MockTvData extends FakeTvData {
  _MockTvData({
    this.homeData = const HomeData(),
    this.failHomeOnce = false,
    this.failWallOnce = false,
    Map<String, ThemeMedia>? themes,
    this.wallListingBuilder,
    this.wallFacetsValue = const WallFacets(),
  }) : _themes = themes ?? const {};

  HomeData homeData;
  bool failHomeOnce, failWallOnce;
  int homeCalls = 0, wallCalls = 0;
  final List<String> themeMediaCalls = [];
  final List<WallQuery> openedWallQueries = [];
  final Map<String, ThemeMedia> _themes;
  WallListing Function(WallQuery query)? wallListingBuilder;
  WallFacets wallFacetsValue;

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async {
    homeCalls++;
    if (failHomeOnce) {
      failHomeOnce = false;
      throw const EmbyViewFailure('测试首页网络中断');
    }
    return homeData;
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    themeMediaCalls.add(itemId);
    return _themes[itemId] ?? const ThemeMedia();
  }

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

CardArtwork _art(String id, {bool withLogo = true}) {
  final bg = SpyArtworkRef('${id}_bg');
  final thumb = SpyArtworkRef('${id}_thumb');
  final poster = SpyArtworkRef('${id}_poster');
  final logo = withLogo ? SpyArtworkRef('${id}_logo') : null;
  return CardArtwork(
    stage: ArtworkPlan(layers: [ArtworkLayer(source: bg, fit: ArtworkFit.cover)]),
    landscape: ArtworkPlan(layers: [ArtworkLayer(source: thumb, fit: ArtworkFit.cover)]),
    poster: ArtworkPlan(layers: [ArtworkLayer(source: poster, fit: ArtworkFit.cover)]),
    backdrops: [bg],
    logo: logo,
  );
}

HomeData _sampleHomeData() {
  final bb = MediaCard(
    id: '60077', kind: MediaKind.series, title: '绝命毒师', year: 2008, score: 9.5,
    genres: const ['犯罪', '剧情'], duration: const Duration(minutes: 47), childCount: 5,
    overview: '高中化学老师沃尔特确诊肺癌晚期，与学生联手制毒。',
    quality: const MediaQuality(resolution: '1080p', audioLabel: '5.1'),
    seasonNumber: 2, episodeNumber: 5, art: _art('60077'),
  );
  final shogun = MediaCard(
    id: '60034', kind: MediaKind.series, title: '幕府将军', year: 2024, score: 8.7,
    genres: const ['历史', '剧情'], overview: '十七世纪日本权力博弈。',
    // Intentionally NO quality and NO logo to test fallback & conditional spec chips!
    art: _art('60034', withLogo: false), seasonNumber: 1, episodeNumber: 4,
  );
  final odyssey = MediaCard(
    id: '70224', kind: MediaKind.movie, title: '奥德赛', year: 2026, score: 8.9,
    genres: const ['史诗', '冒险'], duration: const Duration(minutes: 152),
    overview: '奥德修斯返乡的十年漂泊史诗。',
    quality: const MediaQuality(resolution: '4K', videoRange: '杜比视界', audioLabel: '全景声'),
    art: _art('70224'),
  );
  final dk = MediaCard(
    id: '22258', kind: MediaKind.movie, title: '蝙蝠侠：黑暗骑士', year: 2008, score: 9.0,
    genres: const ['动作', '犯罪'], duration: const Duration(minutes: 152),
    overview: '哥谭市迎来疯狂的小丑。',
    quality: const MediaQuality(resolution: '4K', videoRange: 'HDR10', audioLabel: 'TrueHD 5.1'),
    art: _art('22258'),
  );
  final anime = MediaCard(
    id: '20725', kind: MediaKind.series, title: '地。—关于地球的运动—', year: 2024, score: 9.1,
    genres: const ['动画'], art: _art('20725'),
  );

  return HomeData(
    zones: const [
      ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 12, unit: '部'),
      ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 733, unit: '部'),
    ],
    continueWatching: [
      ResumeCard(
        card: bb,
        target: const PlayTarget(itemId: 'ep_s2e5', startAt: Duration(minutes: 16), seriesId: '60077', seasonId: 's2', episodeNumber: 5),
        position: const Duration(minutes: 16), duration: const Duration(minutes: 47),
      ),
      ResumeCard(
        card: shogun,
        target: const PlayTarget(itemId: 'ep_sh_4', startAt: Duration(minutes: 25), seriesId: '60034', seasonId: 's1', episodeNumber: 4),
        position: const Duration(minutes: 25), duration: const Duration(minutes: 47),
      ),
    ],
    recentMovies: HomeShelf(id: 'recent_movies', title: '最近添加 · 电影', total: 733, items: [odyssey, dk]),
    anime: HomeShelf(id: 'anime', title: '番剧', total: 12, items: [anime]),
  );
}

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets('C2.3 Home (home / homeDown / homeNav) & Wall render in Cinema and Paper themes with conditional spec chips', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      final prefs = FakeTvPreferences(LocalPreferences(theme: mode, themeMusic: false));
      final accounts = FakeTvAccounts();
      final idle = FakeTvIdle();
      final immersion = _SpyImmersion();
      final saverFeed = EvTvSaverFeed();
      final themeCtrl = EvTvHomeThemeController();
      final nav = EvTvNavController(idle: idle);

      final wallItems = List.generate(16, (i) => MediaCard(
        id: 'm_$i', kind: MediaKind.movie, title: '电影 $i', year: 2023, score: 8.3,
        genres: const ['科幻', '冒险'], duration: const Duration(minutes: 173), art: _art('m_$i'),
      ));
      final data = _MockTvData(
        homeData: _sampleHomeData(),
        wallListingBuilder: (_) => _FakeWallListing(wallItems, letterOffsets: const {'A': 0, 'L': 12}),
        wallFacetsValue: const WallFacets(
          sorts: [FacetOption(value: WallSort.added, label: '最近添加'), FacetOption(value: WallSort.title, label: '名称')],
          watched: [FacetOption(value: WatchFilter.all, label: '全部'), FacetOption(value: WatchFilter.unplayed, label: '未看', count: 412)],
          genres: [FacetOption(value: 'scifi', label: '科幻', count: 120)],
          technologies: [FacetOption(value: TechFilter.uhd4k, label: '4K', count: 90)],
        ),
      );
      final services = EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 'sess_${mode.name}',
        data: data, immersion: immersion, idle: idle,
      );

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services, navController: nav,
        slots: EvTvShellSlots(
          home: (_, r) => EvTvHomePage(route: r, themeController: themeCtrl, saverFeed: saverFeed),
          wall: (_, r) => EvTvWallPage(route: r),
          themeCapsule: themeCtrl.buildCapsule,
        ),
      )));
      await tester.pumpAndSettle();

      // Verify theme applied
      expect(EvTheme.of(tester.element(find.byKey(const Key('ev_tv_home_page')))).isPaper, mode == ThemeMode.paper);

      // 1. Home initial state: Continue Watching + stage with 5 季 / 1080p / 5.1 chips (NO 4K/DV)
      expect(find.text('继续观看'), findsOneWidget);
      expect(find.text('第 2 季第 5 集 · 剩 31 分钟'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_spec_chip_5 季')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_spec_chip_1080p')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_spec_chip_5.1')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_spec_chip_4K')), findsNothing);
      expect(find.byKey(const Key('ev_tv_stage_hint')), findsOneWidget);
      expect(saverFeed.slides, isNotEmpty);

      // Move right to Shogun (which has NO quality and NO logo) -> settle 300ms
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_stage_title_fallback')), findsOneWidget);
      expect(find.byType(EvTvChip), findsNothing); // No fake spec chips when quality is absent!

      // 2. homeNav state: press ▲ on row 0 -> TopBar lit, Home dimmed via color scrim (zero steady-state Opacity)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isTrue);
      expect(find.byKey(const Key('ev_tv_home_dim_scrim')), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);

      // Return to content (▼) -> dim scrim removed cleanly
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isFalse);
      expect(find.byKey(const Key('ev_tv_home_dim_scrim')), findsNothing);

      // Verify Home horizontal rail keeps Clip.none + top/bottom padding and Paper terracotta offset shadow
      final activeRailList = tester.widget<ListView>(
        find.descendant(of: find.byKey(const ValueKey('ev_tv_home_rail_continue_watching')), matching: find.byType(ListView)),
      );
      expect(activeRailList.clipBehavior, Clip.none);
      final railPad = activeRailList.padding! as EdgeInsets;
      expect(railPad.top, greaterThanOrEqualTo(24.0));
      expect(railPad.bottom, greaterThanOrEqualTo(20.0));
      if (mode == ThemeMode.paper) {
        final focusedCardContainer = tester.widget<Container>(
          find.descendant(of: find.byKey(const Key('ev_tv_home_resume_60034')), matching: find.byType(Container)).first,
        );
        final cardShadows = (focusedCardContainer.decoration! as BoxDecoration).boxShadow!;
        expect(cardShadows.first.color, EvTheme.paper.brand);
        expect(cardShadows.first.offset, const Offset(8.0, 8.0));
      }

      // 3. homeDown state: press ▼ to row 1 (Recent Movies -> 4K / 杜比视界 / 全景声)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_home_prev_row_continue_watching')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_stage_hint')), findsNothing);
      expect(find.byKey(const Key('ev_tv_spec_chip_4K')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_spec_chip_杜比视界')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_spec_chip_全景声')), findsOneWidget);

      // 4. Partition Wall state
      nav.selectTopTab(const EvTvWallRoute(
        (scope: WallScope.zone('movie'), sort: WallSort.added, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
        zoneId: 'movie', title: '电影',
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_wall_page')), findsOneWidget);
      expect(find.text('16 部 · 未看 412'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_wall_focused_info')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_wall_filter_bar')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_wall_alpha_bar')), findsOneWidget);

      // Scroll down to row 1 -> header & filter bar collapse and leave the tree cleanly, grid clips below TopBar at 120du with top fade
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(tester.widget<EvTvVisibilityFade>(find.byKey(const Key('ev_tv_wall_header_opacity'))).visible, isFalse);
      expect(find.byKey(const Key('ev_tv_wall_filter_bar')), findsNothing);
      expect(tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_wall_grid_pos'))).top, closeTo(120.0, 1e-6));
      expect(find.byKey(const Key('ev_tv_wall_grid_clip')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_wall_grid_top_fade')), findsOneWidget);
      expect(tester.getRect(find.byKey(const Key('ev_tv_wall_grid_clip'))).top, greaterThanOrEqualTo(120.0));

      // Clean up this theme iteration
      await tester.pumpWidget(const SizedBox.shrink());
      nav.dispose(); saverFeed.dispose(); themeCtrl.dispose();
      await prefs.close(); await accounts.close(); await idle.close(); await immersion.close();
    }
  });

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
    final data = _MockTvData(wallListingBuilder: (_) => listing);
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
    final data = _MockTvData(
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
    expect(find.text('最新影片 7'), findsOneWidget);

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

  testWidgets('Home Continue Watching: Play opens player with PlayTarget, OK opens detail; 300ms stage & 1.5s theme with hold-scroll deferral', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(const LocalPreferences(themeMusic: true));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final immersion = _SpyImmersion();
    final hold = EvTvHoldScrollController();
    final themeCtrl = EvTvHomeThemeController();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async {
      nav.dispose(); hold.dispose(); themeCtrl.dispose();
      await prefs.close(); await accounts.close(); await idle.close(); await immersion.close();
    });

    final openedTargets = <PlayTarget>[];
    final data = _MockTvData(
      homeData: _sampleHomeData(),
      themes: {
        '60077': const ThemeMedia(songs: [_FakePreviewRef('song_bb', 'BB Theme')]),
        // 60034 intentionally has NO theme song
        '70224': const ThemeMedia(songs: [_FakePreviewRef('song_od', 'Odyssey Theme')]),
      },
    );
    final services = EmbyViewServices(
      preferences: prefs, accounts: accounts, sessionId: 'sess_1',
      data: data, immersion: immersion, idle: idle,
      openPlayer: (_, target, {origin, art}) async { openedTargets.add(target); },
    );

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav, holdScrollController: hold,
      slots: EvTvShellSlots(
        home: (_, r) => EvTvHomePage(route: r, themeController: themeCtrl),
        detail: (_, r) => Center(child: Text('DETAIL_${r.itemId}')),
        themeCapsule: themeCtrl.buildCapsule,
      ),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Before 1.5s, themeMedia not yet triggered
    expect(data.themeMediaCalls, isEmpty);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(data.themeMediaCalls, ['60077']);
    expect(immersion.playedThemes.length, 1);
    expect(immersion.playedThemes.last?.id, 'song_bb');
    expect(themeCtrl.playing, isTrue);

    // Toggle mute via themeController
    await themeCtrl.toggleMute(services);
    expect(immersion.muteCalls, [true]);
    expect(themeCtrl.muted, isTrue);

    // Simulate fast scroll: hold arrowRight rapidly -> stage and theme do NOT change during fast scroll
    final stopCountBefore = immersion.stopCalls;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 80));
    expect(hold.isFastScrolling, isTrue);
    expect(data.themeMediaCalls, ['60077']); // No intermediate theme fetch!

    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 200));
    // Still before 300ms settle -> stage hasn't swapped to Shogun yet
    expect(find.byKey(const Key('ev_tv_stage_title_fallback')), findsNothing);

    // Past 300ms -> stage switches to Shogun (60034), theme still waiting for 1.5s
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const Key('ev_tv_stage_title_fallback')), findsOneWidget);
    expect(data.themeMediaCalls, ['60077']);

    // Past 1.5s -> themeMedia('60034') returns empty -> stops immersion!
    await tester.pump(const Duration(milliseconds: 1250));
    expect(data.themeMediaCalls, ['60077', '60034']);
    expect(immersion.stopCalls, greaterThan(stopCountBefore));
    expect(themeCtrl.hasTheme, isFalse);

    // Move back left to 60077 and press Play/Pause -> opens player with exact PlayTarget
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pump();
    expect(openedTargets.length, 1);
    expect(openedTargets.first.itemId, 'ep_s2e5');
    expect(openedTargets.first.startAt, const Duration(minutes: 16));

    // Press OK -> navigates to detail & stops immersion
    final stopsBeforeDetail = immersion.stopCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('DETAIL_60077'), findsOneWidget);
    expect(immersion.stopCalls, greaterThan(stopsBeforeDetail));
  });

  testWidgets('Home empty continue watching, empty library, and error retry', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(const LocalPreferences(themeMusic: false));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final data = _MockTvData(
      failHomeOnce: true,
      homeData: HomeData(
        recentMovies: HomeShelf(id: 'recent_movies', title: '最近添加 · 电影', items: [
          MediaCard(id: 'm1', kind: MediaKind.movie, title: '独苗电影', year: 2025, art: _art('m1')),
        ]),
      ),
    );
    addTearDown(() async { await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      slots: EvTvShellSlots(home: (_, r) => EvTvHomePage(route: r)),
    )));
    await tester.pumpAndSettle();

    // Error card shown on first failure
    expect(find.byKey(const Key('ev_tv_error_card')), findsOneWidget);
    expect(find.text('测试首页网络中断'), findsOneWidget);

    // Press OK on autofocused retry button -> succeeds without continue watching row
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_error_card')), findsNothing);
    expect(find.text('继续观看'), findsNothing);
    expect(find.text('最近添加 · 电影'), findsOneWidget);

    // Empty library -> shows EvTvEmptyState
    data.homeData = const HomeData();
    final emptyServices = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_2', data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: emptyServices,
      slots: EvTvShellSlots(home: (_, r) => EvTvHomePage(route: r)),
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);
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
    final data = _MockTvData(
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

  testWidgets('homeDown hides TopBar and lifts compact stage to 75du; Back, arrowUp, and route switches restore TopBar', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema, themeMusic: false));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final data = _MockTvData(homeData: _sampleHomeData());
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_hd', data: data, idle: idle);

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (_, r) => EvTvHomePage(route: r),
        wall: (_, r) => EvTvWallPage(route: r),
      ),
    )));
    await tester.pumpAndSettle();

    // Row 0: TopBar visible, stage at 225du.
    expect(nav.topBarHidden, isFalse);
    expect(tester.widget<EvTvVisibilityFade>(find.byKey(const Key('ev_tv_topbar_visibility'))).visible, isTrue);
    expect(find.byType(EvTvTopBar), findsOneWidget);
    expect(tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_stage_info_pos'))).top, closeTo(225.0, 1e-6));

    // ▼ to row 1 (homeDown): TopBar hides and compact stage moves to 75du.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isTrue);
    expect(tester.widget<EvTvVisibilityFade>(find.byKey(const Key('ev_tv_topbar_visibility'))).visible, isFalse);
    expect(find.byType(EvTvTopBar), findsNothing);
    expect(tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_stage_info_pos'))).top, closeTo(75.0, 1e-6));

    // Back from homeDown returns to row 0 and restores TopBar.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isFalse);
    expect(tester.widget<EvTvVisibilityFade>(find.byKey(const Key('ev_tv_topbar_visibility'))).visible, isTrue);
    expect(find.byType(EvTvTopBar), findsOneWidget);
    expect(tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_stage_info_pos'))).top, closeTo(225.0, 1e-6));

    // ▼ to row 1 then ▲ back to row 0 also restores TopBar.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isFalse);
    expect(tester.widget<EvTvVisibilityFade>(find.byKey(const Key('ev_tv_topbar_visibility'))).visible, isTrue);
    expect(find.byType(EvTvTopBar), findsOneWidget);

    // Switching routes while topBarHidden is true auto-resets topBarHidden to false.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isTrue);
    nav.selectTopTab(const EvTvWallRoute(
      (scope: WallScope.zone('movie'), sort: WallSort.added, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
      zoneId: 'movie',
      title: '电影',
    ));
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isFalse);
    expect(tester.widget<EvTvVisibilityFade>(find.byKey(const Key('ev_tv_topbar_visibility'))).visible, isTrue);
    expect(find.byType(EvTvTopBar), findsOneWidget);
  });
}
