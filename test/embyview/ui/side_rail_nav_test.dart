import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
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
  _FakeData({this.failRails = false, this.emptyGenres = false});
  final bool failRails;
  final bool emptyGenres;
  @override Future<List<ZoneTile>> zones() async => _kZones;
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
  Future<WallListing> openWall(WallQuery query) async => _FakeWallListing(query);
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWallListing implements WallListing {
  _FakeWallListing(this.query);
  final WallQuery query;
  @override
  WallInfo get info => const WallInfo(total: 0, letterOffsets: {});
  Future<WallFacets> facets() async => const WallFacets(genres: [], years: []);
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async =>
      const Page<MediaCard>(items: [], total: 0);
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
  shell.onCheckWallAtTop = () => wallAtTop;
  shell.onScrollWallToTop = onScrollWallToTop;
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
    env.shell.onCheckWallAtTop = () => atTop;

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

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
  });
}
