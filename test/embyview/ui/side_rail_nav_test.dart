import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart' show buildStageFourTestShell;
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

const _kZones = [
  ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 12, unit: '部'),
  ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 30, unit: '部'),
  ZoneTile(id: 'tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 2, total: 18, unit: '部'),
];

const _kProfile = AccountProfile(id: 'sfw', displayName: 'SFW', serverId: 'srv1');

class _FakePrefs implements EmbyViewPreferences {
  _FakePrefs([this._cur = const LocalPreferences()]);
  LocalPreferences _cur;
  final _ctrl = StreamController<LocalPreferences>.broadcast();
  @override LocalPreferences get current => _cur;
  @override Stream<LocalPreferences> get changes => _ctrl.stream;
  @override Future<void> update(LocalPreferences next) async { _cur = next; _ctrl.add(next); }
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  Future<void> close() => _ctrl.close();
}

class _FakeAccounts implements EmbyViewAccounts {
  _FakeAccounts() : _snap = const AccountSnapshot(
    phase: AccountPhase.signedIn, current: _kProfile, profiles: [_kProfile], sessionId: 's1',
  );
  final AccountSnapshot _snap;
  final _c = StreamController<AccountSnapshot>.broadcast();
  final _n = StreamController<ConnectionNoticeEvent>.broadcast();
  @override AccountSnapshot get snapshot => _snap;
  @override Stream<AccountSnapshot> get changes => _c.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => _n.stream;
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  Future<void> close() async { await _c.close(); await _n.close(); }
}

class _FakeData implements EmbyViewData {
  _FakeData({this.failRails = false, this.emptyGenres = false, this.wallItemCount = 0});
  final bool failRails;
  final bool emptyGenres;
  final int wallItemCount;
  final List<WallQuery> openedWallQueries = [];

  static MediaCard _card(int i, {String prefix = 'm'}) => MediaCard(
    id: '${prefix}_$i',
    title: '影片 $i',
    kind: MediaKind.movie,
    art: const CardArtwork(),
    year: 2020 + (i % 6),
  );

  @override Future<List<ZoneTile>> zones() async => _kZones;
  @override Future<SearchLanding> searchLanding({String? zoneId}) async => SearchLanding(
    shelves: [HomeShelf(id: 'recent', title: '最近添加', items: [_card(1, prefix: 'search')])],
  );
  @override Future<HomeData> home({required ShelfSort seriesSort}) async {
    final c = _card(1, prefix: 'home');
    return HomeData(
      recommendations: [HomeRecommendation(card: c, reason: RecommendationReason.daily)],
      zones: _kZones,
      continueWatching: [
        ResumeCard(card: _card(2, prefix: 'cw'), target: const PlayTarget(itemId: 'cw_2'), position: const Duration(minutes: 10), duration: const Duration(minutes: 100)),
      ],
    );
  }
  @override Future<ZoneData> zone(String zoneId) async {
    final tile = _kZones.firstWhere((z) => z.id == zoneId, orElse: () => _kZones.first);
    final heroCard = _card(1, prefix: 'z_$zoneId');
    return ZoneData(
      zone: tile,
      recommendations: [HomeRecommendation(card: heroCard, reason: RecommendationReason.daily)],
      continueWatching: [
        for (var i = 0; i < 4; i++)
          ResumeCard(card: _card(i, prefix: 'zcw_$zoneId'), target: PlayTarget(itemId: 'zcw_${zoneId}_$i'), position: const Duration(minutes: 5), duration: const Duration(minutes: 90)),
      ],
      genres: const [],
      genreCounts: const [],
      collage: const [],
      all: (
        scope: WallScope.zone(zoneId),
        sort: WallSort.title,
        sortOrder: null,
        watched: WatchFilter.all,
        genreId: null,
        years: null,
        technology: null,
      ),
    );
  }
  @override Future<MediaDetail> detail(String itemId) async => MediaDetail(
    card: _card(1, prefix: itemId),
    genreRefs: const [NamedRef(id: 'g3', name: '科幻')],
    playTarget: PlayTarget(itemId: itemId),
  );
  @override Future<List<PersonCredit>> people(String itemId) async => const [];
  @override Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => [
    for (var i = 0; i < 6; i++) _card(i, prefix: 'sim'),
  ];
  @override Future<MediaQuality?> quality(String itemId) async => null;
  @override Future<List<ChapterMark>> chapters(String itemId, {String? mediaSourceId}) async => const [];
  @override Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();
  @override Future<List<SeasonSummary>> seasons(String seriesId) async => const [];
  @override Future<List<SafeEpisodeStill>> safeEpisodeStills(String seriesId) async => const [];
  @override Future<ZoneRailInfo> zoneRail(String zoneId, {bool refresh = false}) async {
    if (failRails) throw StateError('offline');
    if (emptyGenres) return ZoneRailInfo(genres: const [], addedLast7Days: 0);
    return ZoneRailInfo(
      genres: const [
        NamedRef(id: 'g1', name: '剧情'),
        NamedRef(id: 'g2', name: '动作'),
        NamedRef(id: 'g3', name: '科幻'),
        NamedRef(id: 'g4', name: '悬疑'),
      ],
      addedLast7Days: zoneId == 'movie' ? 3 : 0,
    );
  }
  @override Future<Map<String, ZoneRailInfo>> zoneRails(Iterable<String> zoneIds, {bool refresh = false}) async {
    final out = <String, ZoneRailInfo>{};
    for (final id in zoneIds) {
      out[id] = await zoneRail(id, refresh: refresh);
    }
    return out;
  }
  @override
  Future<WallListing> openWall(WallQuery query) async {
    openedWallQueries.add(query);
    return _FakeWallListing(query, count: wallItemCount);
  }
  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets(
    watched: [
      FacetOption(value: WatchFilter.all, label: '全部', count: 30),
      FacetOption(value: WatchFilter.unplayed, label: '未看', count: 12),
    ],
    genres: [],
    years: [],
    sorts: [
      FacetOption(value: WallSort.title, label: '名称'),
      FacetOption(value: WallSort.score, label: '评分'),
      FacetOption(value: WallSort.added, label: '最近添加'),
    ],
  );
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWallListing implements WallListing {
  _FakeWallListing(this.query, {this.count = 0});
  final WallQuery query;
  final int count;
  @override
  WallInfo get info => WallInfo(total: count, letterOffsets: count > 0 ? const {'A': 0} : const {});
  Future<WallFacets> facets() async => const WallFacets(genres: [], years: []);
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    if (count == 0 || offset >= count) return Page<MediaCard>(items: const [], total: count);
    final end = (offset + limit).clamp(0, count);
    return Page<MediaCard>(
      items: [for (var i = offset; i < end; i++) _FakeData._card(i, prefix: 'w')],
      total: count,
    );
  }
  Future<void> dispose() async {}
}

Future<({EvShellController shell, _FakePrefs prefs, _FakeAccounts accounts})> _pumpShell(
  WidgetTester tester, {
  Size size = const Size(1440, 900),
  ThemeMode theme = ThemeMode.cinema,
  UiSizePreference uiSize = UiSizePreference.desk,
  bool failRails = false,
  bool emptyGenres = false,
  bool wallAtTop = true,
  VoidCallback? onScrollWallToTop,
  VoidCallback? onOpenSearch,
  VoidCallback? onOpenDownloads,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final prefs = _FakePrefs(LocalPreferences(theme: theme, uiSize: uiSize));
  final accounts = _FakeAccounts();
  final shell = EvShellController(
    zones: _kZones,
    onOpenSearch: onOpenSearch,
    onOpenDownloads: onOpenDownloads,
  );
  final wallHookOwner = Object();
  shell.registerWallScrollHooks(
    wallHookOwner,
    isAtTop: () => wallAtTop,
    scrollToTop: onScrollWallToTop ?? () {},
  );
  addTearDown(() async {
    shell.dispose();
    await prefs.close();
    await accounts.close();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: EvShell(
        services: EmbyViewServices(
          preferences: prefs,
          accounts: accounts,
          sessionId: 's1',
          data: _FakeData(failRails: failRails, emptyGenres: emptyGenres),
        ),
        controller: shell,
        configureWindow: false,
        enableStageMotion: false,
        homeBuilder: (_) => const Center(child: Text('HOME')),
        zoneBuilder: (_, z) => Center(child: Text('ZONE:$z')),
        wallBuilder: (_, q, t) => Center(child: Text('WALL:${t ?? q.scope}')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (shell: shell, prefs: prefs, accounts: accounts);
}

void main() {
  testWidgets('U1: keyboard-only navigation from Home to 电影 · 科幻 takes <= 9 keys and Back returns to 电影 zone', (tester) async {
    final env = await _pumpShell(tester);
    var keys = 0;
    Future<void> press(LogicalKeyboardKey key) async {
      keys++;
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    // 1. Esc expands left rail (focused on 首页 = row 1)
    await press(LogicalKeyboardKey.escape);
    expect(env.shell.navLogic!.state.railMode, NavRailMode.expanded);
    // 2. Down -> 收藏 (row 2)
    await press(LogicalKeyboardKey.arrowDown);
    // 3. Down -> 番剧 (row 3)
    await press(LogicalKeyboardKey.arrowDown);
    // 4. Down -> 电影 (row 4)
    await press(LogicalKeyboardKey.arrowDown);
    expect(env.shell.navLogic!.state.genreZoneId, 'movie');
    // 5. Right -> enters genre panel (全部电影)
    await press(LogicalKeyboardKey.arrowRight);
    expect(env.shell.navLogic!.state.focusArea, NavFocusArea.genres);
    // 6. Down -> row 1 col 0 (剧情)
    await press(LogicalKeyboardKey.arrowDown);
    // 7. Right -> row 1 col 1 (动作)
    await press(LogicalKeyboardKey.arrowRight);
    // 8. Right -> row 1 col 2 (科幻)
    await press(LogicalKeyboardKey.arrowRight);
    // 9. Enter -> opens 电影 · 科幻 wall
    await press(LogicalKeyboardKey.enter);

    expect(keys, lessThanOrEqualTo(9));
    expect(env.shell.current, isA<EvWallDestination>());
    expect((env.shell.current as EvWallDestination).title, '电影 · 科幻');

    // Back from panel wall lands on 电影 zone page
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(env.shell.current, const EvZoneDestination('movie'));
    expect(env.shell.navLogic!.state.railMode, NavRailMode.dots);
  });

  testWidgets('U2: deep wall scrolls to top before popping; hold Back returns Home; overlay fence blocks rail', (tester) async {
    var scrollTopCalls = 0;
    var atTop = false;
    final env = await _pumpShell(
      tester,
      wallAtTop: false,
      onScrollWallToTop: () {
        scrollTopCalls++;
        atTop = true;
      },
    );
    final hookOwner = Object();
    env.shell.registerWallScrollHooks(
      hookOwner,
      isAtTop: () => atTop,
      scrollToTop: () {
        scrollTopCalls++;
        atTop = true;
      },
    );

    // Open panel wall on movie
    env.shell.navLogic!.openPanelWall((
      scope: const WallScope.zone('movie'),
      sort: WallSort.title,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: 'g3',
      years: null,
      technology: null,
    ), title: '电影 · 科幻');
    await tester.pumpAndSettle();
    expect(env.shell.current, isA<EvWallDestination>());

    // First Back scrolls wall to top instead of popping
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(scrollTopCalls, 1);
    expect(env.shell.current, isA<EvWallDestination>());

    // Second Back pops to movie zone
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(env.shell.current, const EvZoneDestination('movie'));

    // Open avatar menu overlay -> Back closes only overlay, does NOT expand rail
    await tester.tap(find.byKey(const Key('ev_topbar_avatar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_avatar_menu')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_avatar_menu')), findsNothing);
    expect(env.shell.navLogic!.state.railMode, NavRailMode.dots);

    // Hold Back (650ms) returns directly to Home
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(env.shell.current, const EvHomeDestination());
    expect(env.shell.navLogic!.state.railMode, NavRailMode.collapsed);
  });

  testWidgets('U3: LB/RB switches adjacent zones and shows 1.4s zone hint toast', (tester) async {
    final env = await _pumpShell(tester);
    env.shell.navLogic!.selectChannel(const NavZone('anime'));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(env.shell.current, const EvZoneDestination('movie'));
    expect(find.byKey(const Key('ev_zone_hint_toast')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(env.shell.current, const EvZoneDestination('tv'));

    // Wait > 1.4s -> toast fades out
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    final op = tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_zone_hint_toast')));
    expect(op.opacity, 0.0);
  });

  testWidgets('U4: mouse hover left edge expands rail, hover zone shows genres, leave collapses', (tester) async {
    final env = await _pumpShell(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 450));
    addTearDown(mouse.removePointer);

    // Move to left edge -> expands rail
    await mouse.moveTo(const Offset(4, 450));
    await tester.pumpAndSettle();
    expect(env.shell.navLogic!.state.railMode, NavRailMode.expanded);

    // Hover movie row -> shows genre panel
    await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_rail_row_zone_movie'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_genre_panel_movie')), findsOneWidget);
    expect(find.text('全部电影'), findsOneWidget);

    // Move away -> collapses rail
    await mouse.moveTo(const Offset(900, 450));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(env.shell.navLogic!.state.railMode, NavRailMode.collapsed);
  });

  testWidgets('Offline and empty-genre zones still expand rail and keep 全部 clickable', (tester) async {
    final env = await _pumpShell(tester, failRails: true);
    env.shell.navLogic!.expandRail();
    env.shell.navLogic!.focusRailRow(4); // movie
    await tester.pumpAndSettle();
    expect(env.shell.navLogic!.state.railMode, NavRailMode.expanded);
    expect(find.byKey(const Key('ev_genre_all_movie')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_genre_all_movie')));
    await tester.pumpAndSettle();
    expect(env.shell.current, isA<EvWallDestination>());
  });

  testWidgets('Big-screen (1920x1080) renders rail, genre panel, and top-right buttons with min font >= 28', (tester) async {
    final env = await _pumpShell(
      tester,
      size: const Size(1920, 1080),
      uiSize: UiSizePreference.big,
    );
    env.shell.navLogic!.expandRail();
    env.shell.navLogic!.focusRailRow(4); // movie
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_topbar_search')), findsOneWidget);
    expect(find.byKey(const Key('ev_topbar_downloads')), findsOneWidget);
    expect(find.byKey(const Key('ev_topbar_avatar')), findsOneWidget);

    double minFont = double.infinity;
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final sz = text.style?.fontSize;
      if (sz != null && sz < minFont) minFont = sz;
    }
    expect(minFont, greaterThanOrEqualTo(28.0));
    expect(find.byKey(const Key('ev_topbar_back')), findsNothing);
  });

  testWidgets('Back button shows only on desktop secondary wall with history, never on Home, Zone, Favorites root, or big screen', (tester) async {
    const movieWallQuery = (
      scope: ZoneWallScope('movie'),
      sort: WallSort.added,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    );
    final env = await _pumpShell(tester, size: const Size(1440, 900), uiSize: UiSizePreference.desk);

    // Home: hidden
    expect(find.byKey(const Key('ev_topbar_back')), findsNothing);

    // Zone: hidden even if showBack were erroneously toggled
    env.shell.navLogic!.selectChannel(const NavZone('movie'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_topbar_back')), findsNothing);

    // Panel wall [Zone, Wall] on desktop: shown when wall enables showBack
    env.shell.navLogic!.openPanelWall(movieWallQuery, title: '电影');
    env.shell.updateChrome(showBack: env.shell.canPop);
    await tester.pumpAndSettle();
    expect(env.shell.canPop, isTrue);
    expect(find.byKey(const Key('ev_topbar_back')), findsOneWidget);

    // Favorites root [Wall(favorites)] has no previous page: hidden
    env.shell.navLogic!.selectChannel(const NavFavorites());
    env.shell.updateChrome(showBack: env.shell.canPop);
    await tester.pumpAndSettle();
    expect(env.shell.canPop, isFalse);
    expect(find.byKey(const Key('ev_topbar_back')), findsNothing);

    // Big screen: always hidden even on panel wall with history
    final bigEnv = await _pumpShell(tester, size: const Size(1920, 1080), uiSize: UiSizePreference.big);
    bigEnv.shell.navLogic!.openPanelWall(movieWallQuery, title: '电影');
    bigEnv.shell.updateChrome(showBack: bigEnv.shell.canPop);
    await tester.pumpAndSettle();
    expect(bigEnv.shell.canPop, isTrue);
    expect(find.byKey(const Key('ev_topbar_back')), findsNothing);
  });

  testWidgets('Real EvWallPage inside EvShell shows back button on desktop panel wall', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _FakePrefs(const LocalPreferences(theme: ThemeMode.cinema, uiSize: UiSizePreference.desk));
    final accounts = _FakeAccounts();
    final shell = EvShellController(zones: _kZones);
    addTearDown(() async {
      shell.dispose();
      await prefs.close();
      await accounts.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: EvShell(
          services: EmbyViewServices(
            preferences: prefs,
            accounts: accounts,
            sessionId: 's1',
            data: _FakeData(),
          ),
          controller: shell,
          configureWindow: false,
          enableStageMotion: false,
          homeBuilder: (_) => const Center(child: Text('HOME')),
          zoneBuilder: (_, z) => Center(child: Text('ZONE:$z')),
          wallBuilder: (_, q, t) => EvWallPage(initialQuery: q, title: t),
        ),
      ),
    );
    await tester.pumpAndSettle();

    shell.navLogic!.selectChannel(const NavZone('movie'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_topbar_back')), findsNothing);

    shell.navLogic!.openPanelWall(
      const (
        scope: ZoneWallScope('movie'),
        sort: WallSort.title,
        sortOrder: null,
        watched: WatchFilter.all,
        genreId: 'g3',
        years: null,
        technology: null,
      ),
      title: '电影 · 科幻',
    );
    await tester.pumpAndSettle();
    expect(shell.canPop, isTrue);
    expect(shell.showBack, isTrue);
    expect(find.byKey(const Key('ev_topbar_back')), findsOneWidget);
  });

  testWidgets('Big-screen zone hint toast displays LB and RB keycaps with >=28 font size', (tester) async {
    final env = await _pumpShell(
      tester,
      size: const Size(1920, 1080),
      uiSize: UiSizePreference.big,
    );
    env.shell.navLogic!.selectChannel(const NavZone('anime'));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('ev_zone_hint_toast')), findsOneWidget);

    final lbFinder = find.descendant(
      of: find.byKey(const Key('ev_zone_hint_toast')),
      matching: find.text('LB'),
    );
    final rbFinder = find.descendant(
      of: find.byKey(const Key('ev_zone_hint_toast')),
      matching: find.text('RB'),
    );
    expect(lbFinder, findsOneWidget);
    expect(rbFinder, findsOneWidget);
    expect(tester.widget<Text>(lbFinder).style!.fontSize!, greaterThanOrEqualTo(28.0));
    expect(tester.widget<Text>(rbFinder).style!.fontSize!, greaterThanOrEqualTo(28.0));

    final lbDec = tester.widget<Container>(find.byKey(const Key('ev_zone_hint_keycap_lb'))).decoration as BoxDecoration;
    final rbDec = tester.widget<Container>(find.byKey(const Key('ev_zone_hint_keycap_rb'))).decoration as BoxDecoration;
    expect(lbDec.border, isNotNull);
    expect(lbDec.border, equals(rbDec.border));

    // Switch to paper theme and verify both LB and RB keep identical visible outline.
    await env.prefs.update(env.prefs.current.copyWith(theme: ThemeMode.paper));
    await tester.pump();
    final lbPaper = tester.widget<Container>(find.byKey(const Key('ev_zone_hint_keycap_lb'))).decoration as BoxDecoration;
    final rbPaper = tester.widget<Container>(find.byKey(const Key('ev_zone_hint_keycap_rb'))).decoration as BoxDecoration;
    expect(lbPaper.border, isNotNull);
    expect(lbPaper.border, equals(rbPaper.border));

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
  });

  group('Real host (_StageFourShellHost) navigation & focus fixes', () {
    Future<void> settle(WidgetTester tester, [int ms = 350]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
    }

    Future<({EvShellController shell, _FakeData data, _FakePrefs prefs, _FakeAccounts accounts})> pumpRealHost(
      WidgetTester tester, {
      Size size = const Size(1440, 900),
      UiSizePreference uiSize = UiSizePreference.desk,
      bool showOnboardingOverlay = false,
      int wallItemCount = 60,
      String? initialDetailId,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final prefs = _FakePrefs(LocalPreferences(
        uiSize: uiSize,
        onboardingDismissed: !showOnboardingOverlay,
        backgroundVideo: false,
        themeMusic: false,
        browseBgmMode: BrowseBgmMode.off,
      ));
      final accounts = _FakeAccounts();
      final data = _FakeData(wallItemCount: wallItemCount);
      final shell = EvShellController(zones: _kZones);
      addTearDown(() async {
        shell.dispose();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: buildStageFourTestShell(
            services: EmbyViewServices(
              preferences: prefs,
              accounts: accounts,
              sessionId: 's1',
              data: data,
            ),
            shellController: shell,
            showOnboardingOverlay: showOnboardingOverlay,
            initialDetailId: initialDetailId,
          ),
        ),
      );
      await settle(tester, 400);
      return (shell: shell, data: data, prefs: prefs, accounts: accounts);
    }

    testWidgets('1 & 2: Home Esc/Left rail toggle, onboarding focus restore, panel wall Esc back to zone', (tester) async {
      final env = await pumpRealHost(tester, showOnboardingOverlay: true);
      expect(find.byType(EvOnboardingCard), findsOneWidget);

      // Esc dismisses onboarding and returns focus to page scope
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(EvOnboardingCard), findsNothing);
      expect(env.shell.navLogic!.state.railMode, NavRailMode.collapsed);

      // First Esc on Home expands rail; second Esc collapses rail
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(env.shell.navLogic!.state.railMode, NavRailMode.expanded);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(env.shell.navLogic!.state.railMode, NavRailMode.collapsed);

      // Leftmost arrowLeft on Home hero play button expands rail
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester, 100);
      if (env.shell.navLogic!.state.railMode != NavRailMode.expanded) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await settle(tester, 100);
      }
      expect(env.shell.navLogic!.state.railMode, NavRailMode.expanded);

      // Navigate via genre panel to 电影 · 科幻
      // rows: 0=search, 1=home, 2=favorites, 3=anime, 4=movie
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // favorites
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // anime
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // movie
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // panel (0,0)
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // (1,0) 剧情
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // (1,1) 动作
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // (1,2) 科幻
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester, 650);

      expect(env.shell.current, isA<EvWallDestination>());
      expect(env.shell.navLogic!.state.railMode, NavRailMode.dots);

      // Directly pressing Esc (no mouse click) returns to 电影 zone
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 650);
      expect(env.shell.current, const EvZoneDestination('movie'));
    });

    testWidgets('3 & 5: Deep wall first Esc scrolls to top & focuses sort; LB/RB preserves wall sort', (tester) async {
      final env = await pumpRealHost(tester, wallItemCount: 60);
      env.shell.navLogic!.openPanelWall(
        const (
          scope: ZoneWallScope('movie'),
          sort: WallSort.title,
          sortOrder: null,
          watched: WatchFilter.all,
          genreId: null,
          years: null,
          technology: null,
        ),
        title: '电影',
      );
      await settle(tester, 650);

      // Scroll wall deep
      final scrollable = find.byType(CustomScrollView).first;
      final ctrl = tester.widget<CustomScrollView>(scrollable).controller!;
      ctrl.jumpTo(1400.0);
      await settle(tester, 200);
      expect(ctrl.offset, greaterThan(400.0));

      // First Esc scrolls to top and keeps us on the wall
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 600);
      expect(env.shell.current, isA<EvWallDestination>());
      expect(ctrl.offset, lessThanOrEqualTo(1.0));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_wall_sort_focus');

      // Change sort to 评分 via sort popover, close popover, then press [ to step to anime wall
      await tester.tap(find.byKey(const Key('ev_wall_sort_button')));
      await settle(tester, 250);
      await tester.tap(find.byKey(const Key('ev_wall_sort_option_score')));
      await settle(tester, 300);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 300);

      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await settle(tester, 650);
      expect(env.shell.current, isA<EvWallDestination>());
      final stepped = (env.shell.current as EvWallDestination).query;
      expect(stepped.scope, isA<ZoneWallScope>());
      expect((stepped.scope as ZoneWallScope).zoneId, 'anime');
      expect(stepped.sort, WallSort.score);
    });

    testWidgets('4: Long-press Esc (>= 600ms) from detail page clears stack and returns Home', (tester) async {
      final env = await pumpRealHost(tester);
      env.shell.navLogic!.selectChannel(const NavZone('movie'));
      await settle(tester, 650);
      env.shell.onOpenDetail?.call('movie_detail_1');
      await settle(tester, 400);
      expect(find.byKey(const Key('ev_detail_play_btn')), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await settle(tester, 650);

      expect(env.shell.current, const EvHomeDestination());
      expect(find.byKey(const Key('ev_detail_play_btn')), findsNothing);
      expect(env.shell.navLogic!.state.railMode, NavRailMode.collapsed);
    });

    testWidgets('6: Zone & Detail top-right ↓ returns to primary play button; Detail play ↑ lands on Search', (tester) async {
      final env = await pumpRealHost(tester);
      env.shell.navLogic!.selectChannel(const NavZone('movie'));
      await settle(tester, 650);

      // Zone page: focus hero play button -> ↑ -> top-right -> ↓ -> hero play button
      expect(env.shell.onFocusPrimaryAction?.call(), isTrue);
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle(tester, 100);
      final searchCtx = FocusManager.instance.primaryFocus?.context;
      expect(
        searchCtx != null &&
            find.descendant(of: find.byKey(const Key('ev_topbar_search')), matching: find.byWidget(searchCtx.widget)).evaluate().isNotEmpty,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester, 100);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_zone_hero_play');

      // Detail page: play ↑ -> Search (NOT back button), Search ↓ -> detail play
      env.shell.onOpenDetail?.call('detail_1');
      await settle(tester, 400);
      expect(find.byKey(const Key('ev_detail_play_btn')), findsOneWidget);
      expect(env.shell.onFocusPrimaryAction?.call(), isTrue);
      await settle(tester, 100);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_detail_play');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle(tester, 100);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_stage4_topbar_search');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester, 100);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_detail_play');
    });

    testWidgets('Wall sort & filter popovers are fenced: selected focus, Left/LB/RB trapped, Esc restores trigger', (tester) async {
      final env = await pumpRealHost(tester, wallItemCount: 30);
      env.shell.navLogic!.openPanelWall(
        const (
          scope: ZoneWallScope('movie'),
          sort: WallSort.title,
          sortOrder: null,
          watched: WatchFilter.all,
          genreId: null,
          years: null,
          technology: null,
        ),
        title: '电影',
      );
      await settle(tester, 650);

      // Focus sort button and open sort popover via Enter
      final sortBtn = tester.widget<Focus>(
        find.descendant(
          of: find.byKey(const Key('ev_wall_sort_button')),
          matching: find.byType(Focus),
        ).first,
      );
      sortBtn.focusNode!.requestFocus();
      await settle(tester, 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester, 300);
      expect(find.byKey(const Key('ev_wall_sort_menu')), findsOneWidget);
      // Opens directly on currently selected sort option (title)
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_wall_sort_option_title');

      // Left at left edge must NOT expand rail; LB/RB must NOT switch zones
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester, 150);
      expect(env.shell.navLogic!.state.railMode, isNot(NavRailMode.expanded));
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await settle(tester, 200);
      expect(((env.shell.current as EvWallDestination).query.scope as ZoneWallScope).zoneId, 'movie');

      // Esc closes only the sort popover and restores focus to sort trigger
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 300);
      expect(find.byKey(const Key('ev_wall_sort_menu')), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_wall_sort_focus');

      // Move right to filter button and open filter popover via Enter
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester, 100);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_wall_filter_focus');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester, 300);
      expect(find.byKey(const Key('ev_wall_filter_popover')), findsOneWidget);
      // Opens directly on currently selected chip (watched: all)
      final focusedCtx = FocusManager.instance.primaryFocus?.context;
      expect(
        focusedCtx != null &&
            find.descendant(
              of: find.byKey(const Key('ev_wall_facet_watched_all')),
              matching: find.byWidget(focusedCtx.widget),
            ).evaluate().isNotEmpty,
        isTrue,
      );

      // Left at left edge must NOT expand rail; LB/RB must NOT switch zones
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester, 150);
      expect(env.shell.navLogic!.state.railMode, isNot(NavRailMode.expanded));
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await settle(tester, 200);
      expect(((env.shell.current as EvWallDestination).query.scope as ZoneWallScope).zoneId, 'movie');

      // Esc closes only the filter popover and restores focus to filter trigger
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 300);
      expect(find.byKey(const Key('ev_wall_filter_popover')), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_wall_filter_focus');
    });

    testWidgets('Any new overlay wrapped in EvFocusFence is automatically fenced without host wiring', (tester) async {
      var leftEdgeCalls = 0;
      var prevZoneCalls = 0;
      var nextZoneCalls = 0;
      var hostBackCalls = 0;
      var hostBackHoldCalls = 0;
      var overlayOpen = false;
      final triggerFocus = FocusNode(debugLabel: 'test_trigger');
      final optAFocus = FocusNode(debugLabel: 'new_overlay_opt_a');
      final optBFocus = FocusNode(debugLabel: 'new_overlay_opt_b');
      addTearDown(() {
        triggerFocus.dispose();
        optAFocus.dispose();
        optBFocus.dispose();
      });

      late StateSetter setHostState;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return EvFocusRoot(
                onLeftEdge: () => leftEdgeCalls++,
                onPrevZone: () => prevZoneCalls++,
                onNextZone: () => nextZoneCalls++,
                onBack: () => hostBackCalls++,
                onBackHold: () => hostBackHoldCalls++,
                child: Stack(
                  children: [
                    Center(
                      child: Focus(
                        focusNode: triggerFocus,
                        autofocus: true,
                        child: const SizedBox(width: 120, height: 40),
                      ),
                    ),
                    if (overlayOpen)
                      Center(
                        child: EvFocusFence(
                          onDismiss: () => setState(() => overlayOpen = false),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Semantics(
                                selected: false,
                                child: Focus(focusNode: optAFocus, child: const SizedBox(width: 100, height: 36)),
                              ),
                              Semantics(
                                selected: true,
                                child: Focus(focusNode: optBFocus, child: const SizedBox(width: 100, height: 36)),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(triggerFocus.hasFocus, isTrue);

      // Open unknown new overlay wrapped only in EvFocusFence
      setHostState(() => overlayOpen = true);
      await tester.pumpAndSettle();
      // Fence automatically focuses the Semantics(selected: true) item (optB, not optA)
      expect(optBFocus.hasFocus, isTrue);

      // Left edge, LB/RB must NOT leak to EvFocusRoot host callbacks
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.pumpAndSettle();
      expect(leftEdgeCalls, 0);
      expect(prevZoneCalls, 0);
      expect(nextZoneCalls, 0);

      // Esc only dismisses the fence, does NOT trigger host onBack / onBackHold, and restores triggerFocus
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(overlayOpen, isFalse);
      expect(hostBackCalls, 0);
      expect(hostBackHoldCalls, 0);
      expect(triggerFocus.hasFocus, isTrue);

      // Once closed, host callbacks work again
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(leftEdgeCalls, 1);
      expect(nextZoneCalls, 1);
      expect(hostBackCalls, 1);
    });

    testWidgets('Overlay with closing animation stays fenced until unmount and focus restore', (tester) async {
      var leftEdgeCalls = 0;
      var prevZoneCalls = 0;
      var nextZoneCalls = 0;
      var hostBackCalls = 0;
      var hostBackHoldCalls = 0;
      var lowerFenceDismissCalls = 0;
      var lowerOpen = false;
      var topOpen = false;
      var topMounted = false;
      final triggerFocus = FocusNode(debugLabel: 'anim_trigger');
      final lowerFocus = FocusNode(debugLabel: 'lower_overlay_btn');
      final topFocus = FocusNode(debugLabel: 'top_overlay_btn');
      addTearDown(() {
        triggerFocus.dispose();
        lowerFocus.dispose();
        topFocus.dispose();
      });

      late StateSetter setHostState;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return EvFocusRoot(
                onLeftEdge: () => leftEdgeCalls++,
                onPrevZone: () => prevZoneCalls++,
                onNextZone: () => nextZoneCalls++,
                onBack: () => hostBackCalls++,
                onBackHold: () => hostBackHoldCalls++,
                child: Stack(
                  children: [
                    Center(
                      child: Focus(
                        focusNode: triggerFocus,
                        autofocus: true,
                        child: const SizedBox(width: 120, height: 40),
                      ),
                    ),
                    if (lowerOpen)
                      Center(
                        child: EvFocusFence(
                          debugLabel: 'lower_fence',
                          onDismiss: () {
                            lowerFenceDismissCalls++;
                            setState(() => lowerOpen = false);
                          },
                          child: Focus(
                            focusNode: lowerFocus,
                            child: const SizedBox(width: 100, height: 36),
                          ),
                        ),
                      ),
                    if (topMounted)
                      _AnimatedClosingTestOverlay(
                        open: topOpen,
                        focusNode: topFocus,
                        onDismissRequest: () => setState(() => topOpen = false),
                        onCloseCompleted: () => setState(() => topMounted = false),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(triggerFocus.hasFocus, isTrue);

      // 1. Open lower fence, then open animated top overlay over it and start closing top.
      setHostState(() => lowerOpen = true);
      await tester.pumpAndSettle();
      expect(lowerFocus.hasFocus, isTrue);

      setHostState(() {
        topMounted = true;
        topOpen = true;
      });
      await tester.pumpAndSettle();
      expect(topFocus.hasFocus, isTrue);

      // Esc starts 400ms closing animation of top overlay.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(topOpen, isFalse);
      expect(topMounted, isTrue);

      // Mid-closing animation: Esc must be swallowed (must NOT dismiss lower fence or trigger host onBack).
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 50));
      expect(lowerFenceDismissCalls, 0);
      expect(lowerOpen, isTrue);
      expect(hostBackCalls, 0);
      expect(hostBackHoldCalls, 0);

      // Mid-closing animation: ← / LB / RB must NOT leak to host.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.pump(const Duration(milliseconds: 50));
      expect(leftEdgeCalls, 0);
      expect(prevZoneCalls, 0);
      expect(nextZoneCalls, 0);

      // Finish top closing animation -> top unmounts, lower fence still open and now dismissible.
      await tester.pumpAndSettle();
      expect(topMounted, isFalse);
      expect(lowerFocus.hasFocus, isTrue);

      // Dismiss lower fence so triggerFocus is active, then test standalone animated overlay over host.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(lowerOpen, isFalse);
      expect(lowerFenceDismissCalls, 1);
      expect(triggerFocus.hasFocus, isTrue);

      // 2. Open animated overlay directly over host page, press Esc to start closing.
      setHostState(() {
        topMounted = true;
        topOpen = true;
      });
      await tester.pumpAndSettle();
      expect(topFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(topMounted, isTrue);

      // Mid-closing animation: ← / LB / RB / Esc must NOT leak to host.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 50));
      expect(leftEdgeCalls, 0);
      expect(prevZoneCalls, 0);
      expect(nextZoneCalls, 0);
      expect(hostBackCalls, 0);
      expect(hostBackHoldCalls, 0);

      // After closing animation finishes: overlay unmounts, triggerFocus is restored, host keys recover.
      await tester.pumpAndSettle();
      expect(topMounted, isFalse);
      expect(triggerFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(leftEdgeCalls, 1);
      expect(prevZoneCalls, 1);
      expect(nextZoneCalls, 1);
      expect(hostBackCalls, 1);
    });

    Future<void> verifyRailAvatarMenuOnCurrentPage(
      WidgetTester tester,
      EvShellController shell, {
      required Size viewport,
      required String cardId,
      required bool expandByEsc,
      required NavRailMode expectedCollapsedMode,
      required String label,
    }) async {
      final nav = shell.navLogic!;
      final card = find.byWidgetPredicate((w) => w is EvCard && w.card.id == cardId);
      expect(card, findsOneWidget, reason: label);
      await tester.ensureVisible(card);
      await settle(tester);
      final node = FocusManager.instance.rootScope.descendants.singleWhere(
        (n) => n.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id == cardId && n.canRequestFocus,
      );
      node.requestFocus();
      await settle(tester);
      expect(FocusManager.instance.primaryFocus, same(node), reason: '$label: start on $cardId');
      if (expandByEsc) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        nav.expandRail();
      }
      await settle(tester, 450);
      expect(nav.state.railMode, NavRailMode.expanded, reason: '$label: rail should expand');

      // Move down until NavRowKind.avatar is focused
      for (var step = 0; step < 12; step++) {
        final curRow = nav.state.rows[nav.state.focusedRow];
        if (curRow.kind == NavRowKind.avatar) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(tester, 80);
      }
      expect(
        nav.state.rows[nav.state.focusedRow].kind,
        NavRowKind.avatar,
        reason: '$label: avatar row should be focused',
      );

      final avatarRowFinder = find.byKey(const Key('ev_rail_row_avatar'));
      expect(avatarRowFinder, findsOneWidget, reason: '$label: avatar row finder');
      final avatarRect = tester.getRect(avatarRowFinder);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester, 450);

      final menuFinder = find.byKey(const Key('ev_avatar_menu'));
      expect(menuFinder, findsOneWidget, reason: '$label: avatar menu should open');
      expect(node.hasPrimaryFocus, isFalse, reason: '$label: menu takes focus');
      final menuRect = tester.getRect(menuFinder);
      final collapsedAvatarRect = tester.getRect(avatarRowFinder);
      final scale = EvScale.of(tester.element(avatarRowFinder));
      final expectedLeft = collapsedAvatarRect.right + scale.rem(0.75);

      expect(
        (menuRect.left - expectedLeft).abs(),
        lessThanOrEqualTo(1.0),
        reason:
            '$label: menu left (${menuRect.left}) should align with collapsed avatar right (${collapsedAvatarRect.right}) + 0.75rem ($expectedLeft)',
      );
      expect(menuRect.top, greaterThanOrEqualTo(0.0), reason: '$label: menu top should stay on screen');
      expect(menuRect.bottom, lessThanOrEqualTo(viewport.height), reason: '$label: menu bottom should stay on screen');
      // Bottom aligns with avatar row unless bottom-aligning would push the top off-screen.
      final margin = viewport.width >= 1900 ? viewport.width * 0.01795 * 0.75 : 12.0;
      if (avatarRect.bottom - menuRect.height >= margin) {
        expect(
          (menuRect.bottom - avatarRect.bottom).abs(),
          lessThanOrEqualTo(2.0),
          reason: '$label: menu bottom (${menuRect.bottom}) should align with avatar bottom (${avatarRect.bottom})',
        );
      } else {
        expect(
          menuRect.top,
          closeTo(margin, 2.0),
          reason: '$label: overflowing menu should clamp top to screen margin ($margin)',
        );
      }

      // Esc closes menu and keeps rail collapsed/dots
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 450);
      await tester.pump();
      expect(find.byKey(const Key('ev_avatar_menu')), findsNothing, reason: '$label: Esc should close menu');
      expect(nav.state.railMode, expectedCollapsedMode, reason: '$label: rail should remain closed');
      expect(FocusManager.instance.primaryFocus, same(node), reason: '$label: return to $cardId');
    }

    for (final preset in const [
      (name: 'desk 1440x900', size: Size(1440, 900), uiSize: UiSizePreference.desk),
      (name: 'big 1920x1080', size: Size(1920, 1080), uiSize: UiSizePreference.big),
    ]) {
      testWidgets('A9: rail avatar row opens anchored menu on Home, Zone, Detail, Wall, Search (${preset.name})', (tester) async {
        final env = await pumpRealHost(tester, size: preset.size, uiSize: preset.uiSize);
        final nav = env.shell.navLogic!;

        // 1. Home
        await verifyRailAvatarMenuOnCurrentPage(
          tester,
          env.shell,
          viewport: preset.size,
          expandByEsc: true,
          expectedCollapsedMode: NavRailMode.collapsed,
          cardId: 'cw_2',
          label: '${preset.name} Home',
        );

        // 2. Zone
        nav.selectChannel(const NavZone('movie'));
        await settle(tester, 650);
        await verifyRailAvatarMenuOnCurrentPage(
          tester,
          env.shell,
          viewport: preset.size,
          expandByEsc: true,
          expectedCollapsedMode: NavRailMode.dots,
          cardId: 'zcw_movie_1',
          label: '${preset.name} Zone',
        );

        // 3. Wall
        nav.openPanelWall(
          const (
            scope: ZoneWallScope('movie'),
            sort: WallSort.title,
            sortOrder: null,
            watched: WatchFilter.all,
            genreId: null,
            years: null,
            technology: null,
          ),
          title: '电影',
        );
        await settle(tester, 650);
        await verifyRailAvatarMenuOnCurrentPage(
          tester,
          env.shell,
          viewport: preset.size,
          expandByEsc: false,
          expectedCollapsedMode: NavRailMode.dots,
          cardId: 'w_1',
          label: '${preset.name} Wall',
        );

        // 4. Detail
        env.shell.onOpenDetail?.call('movie_detail_1');
        await settle(tester, 450);
        expect(find.byKey(const Key('ev_detail_play_btn')), findsOneWidget);
        await verifyRailAvatarMenuOnCurrentPage(
          tester,
          env.shell,
          viewport: preset.size,
          expandByEsc: false,
          expectedCollapsedMode: NavRailMode.dots,
          cardId: 'sim_1',
          label: '${preset.name} Detail',
        );

        // 5. Search
        nav.selectChannel(const NavSearch());
        await settle(tester, 450);
        await verifyRailAvatarMenuOnCurrentPage(
          tester,
          env.shell,
          viewport: preset.size,
          expandByEsc: true,
          expectedCollapsedMode: NavRailMode.dots,
          cardId: 'search_1',
          label: '${preset.name} Search',
        );
      });
    }

    testWidgets('Top-bar avatar Esc restores page focus without opening the rail', (tester) async {
      final env = await pumpRealHost(tester);
      final before = FocusManager.instance.primaryFocus;
      expect(before, isNotNull);
      await tester.tap(find.byKey(const Key('ev_topbar_avatar')));
      await settle(tester, 450);
      expect(find.byKey(const Key('ev_avatar_menu')), findsOneWidget);
      expect(before!.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 450);
      await tester.pump();
      expect(find.byKey(const Key('ev_avatar_menu')), findsNothing);
      expect(env.shell.navLogic!.state.railMode, NavRailMode.collapsed);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_shell_scope');
    });

    testWidgets('A9: opening rail avatar menu on Home leaves no stale flag when entering Detail', (tester) async {
      final env = await pumpRealHost(tester);
      final nav = env.shell.navLogic!;

      // Open avatar menu from rail on Home, then Esc close
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 450);
      for (var step = 0; step < 12; step++) {
        if (nav.state.rows[nav.state.focusedRow].kind == NavRowKind.avatar) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(tester, 80);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester, 450);
      expect(find.byKey(const Key('ev_avatar_menu')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 450);
      expect(find.byKey(const Key('ev_avatar_menu')), findsNothing);
      expect(nav.state.railMode, NavRailMode.collapsed);

      // Navigate into Detail -> menu must NOT pop up and Esc must still pop Detail back to Home
      env.shell.onOpenDetail?.call('movie_detail_1');
      await settle(tester, 450);
      expect(find.byKey(const Key('ev_detail_play_btn')), findsOneWidget);
      expect(find.byKey(const Key('ev_avatar_menu')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 650);
      expect(find.byKey(const Key('ev_detail_play_btn')), findsNothing);
      expect(env.shell.current, const EvHomeDestination());
    });

    for (final preset in const [
      (name: 'desk 1440x900', size: Size(1440, 900), uiSize: UiSizePreference.desk),
      (name: 'big 1920x1080', size: Size(1920, 1080), uiSize: UiSizePreference.big),
    ]) {
      testWidgets(
        '4h: expanded rail avatar menu anchors to collapsed rail right + 0.75rem and Esc restores pre-rail focus (${preset.name})',
        (tester) async {
          final env = await pumpRealHost(tester, size: preset.size, uiSize: preset.uiSize);
          final nav = env.shell.navLogic!;

          // Capture the focused content node before opening the rail.
          final focusBeforeRail = FocusManager.instance.primaryFocus;
          expect(focusBeforeRail, isNotNull);
          expect(focusBeforeRail!.debugLabel, isNot('ev_side_rail_scope'));

          // Expand rail via Esc and navigate to the bottom avatar row.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle(tester, 450);
          expect(nav.state.railMode, NavRailMode.expanded);

          for (var step = 0; step < 12; step++) {
            if (nav.state.rows[nav.state.focusedRow].kind == NavRowKind.avatar) break;
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await settle(tester, 80);
          }
          expect(nav.state.rows[nav.state.focusedRow].kind, NavRowKind.avatar);

          final avatarRowFinder = find.byKey(const Key('ev_rail_row_avatar'));
          final expandedAvatarRect = tester.getRect(avatarRowFinder);

          // Activate avatar row while rail is expanded.
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await settle(tester, 450);

          expect(nav.state.railMode, NavRailMode.collapsed);
          final menuFinder = find.byKey(const Key('ev_avatar_menu'));
          expect(menuFinder, findsOneWidget);
          final menuRect = tester.getRect(menuFinder);
          final collapsedAvatarRect = tester.getRect(avatarRowFinder);
          final scale = EvScale.of(tester.element(avatarRowFinder));
          final expectedLeft = collapsedAvatarRect.right + scale.rem(0.75);

          // Collapsed avatar right must be strictly left of expanded avatar right.
          expect(collapsedAvatarRect.right, lessThan(expandedAvatarRect.right));
          expect(
            (menuRect.left - expectedLeft).abs(),
            lessThanOrEqualTo(1.0),
            reason:
                'menu left (${menuRect.left}) should equal collapsed avatar right (${collapsedAvatarRect.right}) + 0.75rem ($expectedLeft)',
          );
          final margin = scale.rem(0.75);
          if (expandedAvatarRect.bottom - menuRect.height >= margin) {
            expect(
              (menuRect.bottom - expandedAvatarRect.bottom).abs(),
              lessThanOrEqualTo(1.0),
            );
          } else {
            expect(menuRect.top, closeTo(margin, 1.0));
          }

          // Esc dismisses menu, keeps rail collapsed, and restores focus to pre-rail content node.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle(tester, 450);
          expect(find.byKey(const Key('ev_avatar_menu')), findsNothing);
          expect(nav.state.railMode, NavRailMode.collapsed);
          expect(FocusManager.instance.primaryFocus, same(focusBeforeRail));
        },
      );
    }
  });
}

class _AnimatedClosingTestOverlay extends StatefulWidget {
  const _AnimatedClosingTestOverlay({
    required this.open,
    required this.focusNode,
    required this.onDismissRequest,
    required this.onCloseCompleted,
  });

  final bool open;
  final FocusNode focusNode;
  final VoidCallback onDismissRequest;
  final VoidCallback onCloseCompleted;

  @override
  State<_AnimatedClosingTestOverlay> createState() => _AnimatedClosingTestOverlayState();
}

class _AnimatedClosingTestOverlayState extends State<_AnimatedClosingTestOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      reverseDuration: const Duration(milliseconds: 400),
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && !widget.open) {
          widget.onCloseCompleted();
        }
      });
    if (widget.open) _ctrl.forward();
  }

  @override
  void didUpdateWidget(_AnimatedClosingTestOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open && !widget.open) {
      _ctrl.reverse();
    } else if (!oldWidget.open && widget.open) {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FadeTransition(
        opacity: _ctrl,
        child: EvFocusFence(
          debugLabel: 'animated_closing_test_fence',
          onDismiss: widget.onDismissRequest,
          child: Focus(
            focusNode: widget.focusNode,
            child: const SizedBox(width: 120, height: 48),
          ),
        ),
      ),
    );
  }
}
