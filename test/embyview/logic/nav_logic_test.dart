import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';

ZoneTile zone(String id, {bool supportsTechnologyFilters = true}) => ZoneTile(
  id: id,
  name: id,
  iconKey: 'film',
  colorSlot: 0,
  total: 0,
  unit: '部',
  supportsTechnologyFilters: supportsTechnologyFilters,
);
WallQuery wall(String id, {String? genre, TechFilter? technology}) => (
  scope: WallScope.zone(id),
  sort: WallSort.score,
  sortOrder: WallSortOrder.ascending,
  watched: WatchFilter.unplayed,
  genreId: genre,
  years: const YearRange(from: 2000),
  technology: technology,
);

class RailData implements EmbyViewData {
  final pending = Completer<ZoneRailInfo>();
  @override
  Future<ZoneRailInfo> zoneRail(String zoneId, {bool refresh = false}) =>
      pending.future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  NavLogic make({EmbyViewData? data}) {
    final nav = NavLogic(zones: [zone('a'), zone('b'), zone('c')], data: data);
    addTearDown(nav.dispose);
    return nav;
  }

  test('left-rail home, zone, search and favorites replace the entire channel stack', () {
    final nav = make();
    for (final channel in [
      const NavZone('b'),
      const NavSearch(),
      const NavFavorites(),
      const NavHome(),
    ]) {
      nav.push(const NavDetail('movie'));
      nav.selectChannel(channel);
      expect(nav.state.stack, [channel]);
      expect(
        nav.state.railMode,
        channel is NavHome ? NavRailMode.collapsed : NavRailMode.dots,
      );
    }
  });

  test('favorites channel supplies a global favorites query and retains wall edits without pushing', () {
    final nav = make();
    nav.selectChannel(const NavFavorites());
    expect(
      (nav.state.current as NavFavorites).query.scope,
      isA<FavoritesWallScope>(),
    );
    nav.updateWallQuery(wall('a', genre: '596', technology: TechFilter.uhd4k));
    final page = nav.state.current as NavFavorites;
    expect(page.query.scope, isA<FavoritesWallScope>());
    expect(page.query.sort, WallSort.score);
    expect(page.query.genreId, '596');
    expect(page.query.technology, TechFilter.uhd4k);
    expect(nav.state.stack, hasLength(1));
    expect(nav.nextZone(), false);
    expect(nav.back(wallAtTop: false), NavBackResult.scrollWallToTop);
  });

  test('panel wall anchors return to its zone; page wall/detail/collection/person push normally', () {
    final nav = make();
    nav.push(const NavDetail('old'));
    nav.openPanelWall(wall('b', genre: 'science'));
    expect(nav.state.stack, hasLength(2));
    expect(
      nav.state.stack.first,
      isA<NavZone>().having((z) => z.zoneId, 'zone', 'b'),
    );
    expect(nav.back(), NavBackResult.popped);
    expect(nav.state.current, isA<NavZone>());
    for (final page in [
      NavWall(wall('b')),
      const NavDetail('m'),
      const NavCollection('set'),
      const NavPerson('p'),
    ]) {
      final before = nav.state.current;
      nav.push(page);
      expect(nav.state.current, same(page));
      nav.back();
      expect(nav.state.current, same(before));
    }
  });

  test(
    'deep wall first requests scroll-to-top; next reported-at-top back pops',
    () {
      final nav = make();
      nav.openPanelWall(wall('a'));
      expect(nav.back(wallAtTop: false), NavBackResult.scrollWallToTop);
      expect(nav.state.stack, hasLength(2));
      expect(nav.back(wallAtTop: true), NavBackResult.popped);
      expect(nav.state.current, isA<NavZone>());
    },
  );

  test('home and zone back expand then collapse rail; open rail takes precedence over wall scroll', () {
    final nav = make();
    for (final channel in [const NavHome(), const NavZone('a')]) {
      nav.selectChannel(channel);
      expect(nav.back(), NavBackResult.railExpanded);
      expect(nav.state.railMode, NavRailMode.expanded);
      expect(nav.back(), NavBackResult.railCollapsed);
    }
    nav.openPanelWall(wall('a'));
    nav.expandRail();
    expect(nav.back(wallAtTop: false), NavBackResult.railCollapsed);
    expect(nav.state.current, isA<NavWall>());
  });

  test('hold back clears stack and left-rail state and returns home', () {
    final nav = make();
    nav.openPanelWall(wall('c'));
    nav.push(const NavDetail('m'));
    nav.expandRail();
    nav.holdBack();
    expect(nav.state.stack.single, isA<NavHome>());
    expect(nav.state.railMode, NavRailMode.collapsed);
    expect(nav.state.genreZoneId, isNull);
    expect(nav.state.focusedRow, 1);
  });

  test('LB/RB follow settings order, stay on same page kind, do not wrap, and emit one hint', () async {
    final nav = make();
    final hints = <NavZoneHint>[];
    final sub = nav.zoneHints.listen(hints.add);
    addTearDown(sub.cancel);
    expect(nav.nextZone(), false);
    nav.selectChannel(const NavZone('a'));
    expect(nav.previousZone(), false);
    expect(nav.nextZone(), true);
    expect((nav.state.current as NavZone).zoneId, 'b');
    nav.openPanelWall(
      wall('b', genre: 'zone-genre', technology: TechFilter.uhd4k),
    );
    expect(nav.nextZone(), true);
    final query = (nav.state.current as NavWall).query;
    expect((query.scope as ZoneWallScope).zoneId, 'c');
    expect(query.genreId, isNull);
    expect(query.sort, WallSort.score);
    expect(query.sortOrder, WallSortOrder.ascending);
    expect(query.watched, WatchFilter.unplayed);
    expect(query.years?.from, 2000);
    expect(query.technology, TechFilter.uhd4k);
    expect(nav.nextZone(), false);
    nav.back();
    expect((nav.state.current as NavZone).zoneId, 'c');
    nav.push(const NavDetail('m'));
    expect(nav.previousZone(), false);
    await Future<void>.delayed(Duration.zero);
    expect(hints.map((h) => h.zoneId), ['b', 'c']);
    expect(hints.last.displayDuration, const Duration(milliseconds: 1400));
  });

  test('switch to a series/collection wall drops unsupported technology while keeping general filters', () {
    final nav = make();
    nav.setZones([zone('a'), zone('b', supportsTechnologyFilters: false)]);
    nav.openPanelWall(wall('a', technology: TechFilter.uhd4k));
    nav.nextZone();
    final query = (nav.state.current as NavWall).query;
    expect(query.technology, isNull);
    expect(query.watched, WatchFilter.unplayed);
    expect(query.years?.from, 2000);
    expect(query.sort, WallSort.score);
  });

  test('page-wall zone switch preserves its parent history and does not operate on global walls', () {
    final nav = make();
    nav.selectChannel(const NavZone('a'));
    nav.push(const NavDetail('source'));
    nav.push(NavWall(wall('a')));
    nav.nextZone();
    nav.back();
    expect(nav.state.current, isA<NavDetail>());
    nav.selectChannel(const NavFavorites());
    expect(nav.nextZone(), false);
  });

  test('rail focus drives panel zone, remembers genre column, and hover does not navigate', () {
    final nav = make();
    nav.expandRail();
    nav.focusRailRow(3); // search, home, favorites, a
    expect(nav.state.genreZoneId, 'a');
    expect(nav.enterGenres(), true);
    nav.focusGenreCell(row: 2, column: 2);
    nav.leaveGenres();
    nav.focusRailRow(4);
    expect(nav.state.genreZoneId, 'b');
    expect(nav.state.genreColumn, 2);
    expect(nav.state.current, isA<NavHome>());
    nav.focusRailRow(0);
    expect(nav.state.genreZoneId, isNull);
    expect(nav.enterGenres(), false);
    nav.collapseRail();
    expect(nav.state.genreZoneId, isNull);
    expect(nav.state.focusArea, NavFocusArea.page);
  });

  test('zone reorder preserves focused identity and supplies LB/RB order immediately', () {
    final nav = make();
    nav.selectChannel(const NavZone('b'));
    nav.expandRail();
    nav.setZones([zone('c'), zone('b'), zone('a')]);
    expect(nav.state.rows[nav.state.focusedRow].zoneId, 'b');
    nav.collapseRail();
    nav.nextZone();
    expect((nav.state.current as NavZone).zoneId, 'a');
  });

  test('rail load/error stays in logic; addition dot and download ring are independent of navigation', () async {
    final data = RailData();
    final nav = make(data: data);
    final load = nav.loadZoneRail('a');
    expect(nav.state.loadingRails, contains('a'));
    data.pending.complete(ZoneRailInfo(genres: const [], addedLast7Days: 2));
    await load;
    final row = nav.state.rows.firstWhere((r) => r.zoneId == 'a');
    expect(nav.state.dotFor(row), NavDot.added);
    nav.setDownloadActivity(active: true, zoneIds: {'a'});
    expect(nav.state.dotFor(row), NavDot.downloading);
    expect(
      nav.state.dotFor(
        nav.state.rows.firstWhere((r) => r.kind == NavRowKind.downloads),
      ),
      NavDot.downloading,
    );
    nav.setDownloadActivity(active: false);
    expect(nav.state.dotFor(row), NavDot.added);
    expect(nav.state.current, isA<NavHome>());
  });
}
