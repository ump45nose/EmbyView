import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/wall/wall_logic.dart';
import 'package:moonfin/embyview/logic/zone/zone_logic.dart';

WallQuery query({
  WatchFilter watched = WatchFilter.all,
  WallSort sort = WallSort.title,
}) => (
  scope: const WallScope.zone('movies'),
  sort: sort,
  sortOrder: null,
  watched: watched,
  genreId: null,
  years: null,
  technology: null,
);

MediaCard card(String id) =>
    MediaCard(id: id, kind: MediaKind.movie, title: id);

class _Song implements PreviewRef {
  const _Song(this.id);
  @override
  final String id;
  @override
  String get name => id;
  @override
  Duration? get duration => null;
}

class _Listing implements WallListing {
  _Listing(this.label);
  final String label;
  @override
  final info = WallInfo(total: 101, letterOffsets: const {'B': 20, 'A': 0});
  final calls = <(int, int)>[];
  final pending = <int, Completer<Page<MediaCard>>>{};
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) {
    calls.add((offset, limit));
    final c = Completer<Page<MediaCard>>();
    pending[offset] = c;
    return c.future;
  }

  void finish(int offset) => pending
      .remove(offset)!
      .complete(Page(items: [card('$label-$offset')], total: info.total));
  void fail(int offset, [Object? error]) =>
      pending.remove(offset)!.completeError(error ?? StateError('offline'));
}

class _Data implements EmbyViewData {
  final listings = <Completer<WallListing>>[];
  final facets = <Completer<WallFacets>>[];
  final zoneRequests = <Completer<ZoneData>>[];
  final random = <Completer<MediaCard?>>[];
  final zoneCatalogRequests = <Completer<List<ZoneTile>>>[];
  final favoriteCalls = <(String, bool)>[];
  final themeCalls = <String>[];
  bool failNextFavorite = false;
  ThemeMedia Function(String itemId)? themeBuilder;
  @override
  Future<WallListing> openWall(WallQuery q) {
    final c = Completer<WallListing>();
    listings.add(c);
    return c.future;
  }

  @override
  Future<WallFacets> wallFacets(WallQuery q) {
    final c = Completer<WallFacets>();
    facets.add(c);
    return c.future;
  }

  @override
  Future<ZoneData> zone(String id) {
    final c = Completer<ZoneData>();
    zoneRequests.add(c);
    return c.future;
  }

  @override
  Future<MediaCard?> randomInZone(String id) {
    final c = Completer<MediaCard?>();
    random.add(c);
    return c.future;
  }

  @override
  Future<List<ZoneTile>> zones() {
    final c = Completer<List<ZoneTile>>();
    zoneCatalogRequests.add(c);
    return c.future;
  }

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    favoriteCalls.add((itemId, favorite));
    if (failNextFavorite) {
      failNextFavorite = false;
      throw StateError('favorite failed');
    }
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    themeCalls.add(itemId);
    return themeBuilder?.call(itemId) ?? const ThemeMedia();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Prefs implements EmbyViewPreferences {
  @override
  LocalPreferences current = const LocalPreferences();
  final controller = StreamController<LocalPreferences>.broadcast();
  @override
  Stream<LocalPreferences> get changes => controller.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Events implements PlaybackEvents {
  final controller = StreamController<PlaybackEnded>.broadcast();
  @override
  Stream<PlaybackEnded> get ended => controller.stream;
  @override
  Stream<WatchedChanged> get watchedChanged => const Stream.empty();
  @override
  void reportWatchedChanged(WatchedChanged event) {}
}

Future<void> tick() => Future<void>.delayed(Duration.zero);

void main() {
  late _Data data;
  late _Prefs prefs;
  late _Events events;
  late EmbyViewServices services;

  setUp(() {
    data = _Data();
    prefs = _Prefs();
    events = _Events();
    services = EmbyViewServices(
      data: data,
      preferences: prefs,
      accounts: _Accounts(),
      playbackEvents: events,
    );
    addTearDown(prefs.controller.close);
    addTearDown(events.controller.close);
  });

  WallLogic makeWall() {
    final logic = WallLogic(
      services: services,
      initialQuery: query(),
      pageSize: 10,
    );
    addTearDown(logic.dispose);
    return logic;
  }

  Future<_Listing> initial(WallLogic logic) async {
    final f = logic.reload();
    final listing = _Listing('old');
    data.listings.single.complete(listing);
    data.facets.single.complete(const WallFacets());
    await f;
    await tick();
    return listing;
  }

  test(
    'C4.1 query changes reopen both; sort and explicit reload reuse facets',
    () async {
      final logic = makeWall();
      final first = await initial(logic);
      first.finish(0);
      await tick();
      final old = logic.state;
      final next = logic.applyQuery(query(watched: WatchFilter.favorite));
      expect(logic.state.loading, isTrue);
      expect(logic.state.facetsLoading, isTrue);
      expect(logic.state.pages, isEmpty);
      expect(data.listings, hasLength(2));
      expect(data.facets, hasLength(2));
      final listing = _Listing('filtered');
      const facets = WallFacets(
        genres: [FacetOption(value: 'g', label: '科幻')],
      );
      data.listings.last.complete(listing);
      data.facets.last.complete(facets);
      await next;
      expect(logic.state.query.watched, WatchFilter.favorite);
      expect(logic.state.facets.genres.single.value, 'g');
      expect(old.pages[0]!.single.id, 'old-0');
      expect(() => old.pages.clear(), throwsUnsupportedError);
      expect(() => old.pages[0]!.clear(), throwsUnsupportedError);
      final savedFacets = logic.state.facets;
      final sort = logic.selectSort(WallSort.title);
      expect(logic.state.query.effectiveSortOrder, WallSortOrder.descending);
      data.listings.last.complete(_Listing('sorted'));
      await sort;
      expect(data.facets, hasLength(2));
      expect(logic.state.facets, same(savedFacets));
      final reload = logic.reload(reuseFacets: true);
      data.listings.last.complete(_Listing('reused'));
      await reload;
      expect(data.listings, hasLength(4));
      expect(data.facets, hasLength(2));
      expect(logic.state.facets, same(savedFacets));
    },
  );

  test('C4.1 late listing and facets discarded; pending facets stay on sort-only reload', () async {
    final logic = makeWall();
    final old = logic.reload();
    final filtered = logic.applyQuery(query(watched: WatchFilter.unplayed));
    final sorted = logic.selectSort(WallSort.score);
    expect(data.facets, hasLength(2));
    final newest = _Listing('new');
    data.listings[2].complete(newest);
    await sorted;
    expect(logic.state.facetsLoading, isTrue);
    data.listings[1].complete(_Listing('stale'));
    data.facets[1].complete(
      const WallFacets(
        genres: [FacetOption(value: 'new', label: 'new')],
      ),
    );
    await filtered;
    data.listings[0].complete(_Listing('obsolete'));
    data.facets[0].completeError(StateError('stale error'));
    await old;
    expect(logic.state.facets.genres.single.value, 'new');
    expect(logic.state.facetsError, isNull);
    expect(logic.state.loading, isFalse);
    expect(logic.indexForLetter('B'), 20);
    expect(logic.letterForIndex(21), 'B');
    expect(newest.calls, [(0, 10)]);
  });

  test(
    'C4.2 dedupe, queue beyond 3, and old pages cannot modify new listing',
    () async {
      final logic = makeWall();
      final old = await initial(logic);
      for (final i in [0, 0, 1, 1, 2, 3, 3, 4]) {
        logic.requestPage(i);
      }
      await tick();
      expect(old.calls, [(0, 10), (10, 10), (20, 10)]);
      old.finish(10);
      await tick();
      expect(old.calls.last, (30, 10));
      final reload = logic.applyQuery(query(watched: WatchFilter.played));
      final fresh = _Listing('fresh');
      data.listings.last.complete(fresh);
      data.facets.last.complete(const WallFacets());
      await reload;
      await tick();
      expect(fresh.calls, isEmpty);
      old.finish(0);
      old.fail(20);
      old.finish(30);
      await tick();
      logic.requestPage(0);
      await tick();
      expect(fresh.calls, [(0, 10)]);
      expect(old.calls, hasLength(4)); // queued old page 4 never starts
      expect(logic.state.pages, isEmpty);
      expect(logic.state.pageErrors, isEmpty);
      fresh.finish(0);
      await tick();
      expect(logic.cardAt(0)?.id, 'fresh-0');
    },
  );

  group('海报墙静默刷新', () {
    test('旧内容留在屏上，新内容取齐后一次换上', () async {
      final logic = makeWall();
      final old = await initial(logic);
      old.finish(0);
      await tick();
      final seen = <bool>[];
      logic.addListener(() => seen.add(logic.state.loading));

      final refresh = logic.refreshQuietly();
      final fresh = _Listing('new');
      data.listings.last.complete(fresh);
      await tick();
      expect(logic.cardAt(0)!.id, 'old-0');
      expect(seen, isEmpty);
      fresh.finish(0);
      await refresh;
      expect(logic.cardAt(0)!.id, 'new-0');
      expect(seen, [false]);
      expect(data.facets, hasLength(1), reason: '筛选项不重取');
    });

    test('失败保留原内容；期间换了排序则丢弃结果', () async {
      final logic = makeWall();
      final old = await initial(logic);
      old.finish(0);
      await tick();

      final failed = logic.refreshQuietly();
      data.listings.last.completeError(StateError('offline'));
      await failed;
      expect(logic.cardAt(0)!.id, 'old-0');
      expect(logic.state.error, isNull);

      final stale = logic.refreshQuietly();
      final staleListing = _Listing('stale');
      final staleRequest = data.listings.last;
      unawaited(logic.applyQuery(query(sort: WallSort.year)));
      staleRequest.complete(staleListing);
      await stale;
      expect(staleListing.calls, isEmpty);
      expect(logic.state.query.sort, WallSort.year);
    });

    test('刷新时还没取到的页，换上新列表后接着取', () async {
      final logic = makeWall();
      final old = await initial(logic);
      old.finish(0);
      await tick();
      logic.requestPage(3);
      await tick();
      expect(old.calls.last, (30, 10));

      final refresh = logic.refreshQuietly();
      final fresh = _Listing('new');
      data.listings.last.complete(fresh);
      await tick();
      fresh.finish(0);
      await refresh;
      await tick();
      expect(fresh.calls, contains((30, 10)));
    });

    test('刷新期间翻到别处并已取到的页不会被清掉', () async {
      final logic = makeWall();
      final old = await initial(logic);
      old.finish(0);
      await tick();

      final refresh = logic.refreshQuietly();
      final fresh = _Listing('new');
      data.listings.last.complete(fresh);
      await tick();
      logic.keepPagesNear(4);
      logic.requestPage(4);
      await tick();
      old.finish(40);
      await tick();
      expect(logic.cardAt(40)!.id, 'old-40');

      fresh.finish(0);
      await refresh;
      expect(logic.cardAt(40), isNotNull);
      expect(logic.cardAt(0)!.id, 'new-0');
    });

    test('连着刷新两次，以后一次为准', () async {
      final logic = makeWall();
      final old = await initial(logic);
      old.finish(0);
      await tick();

      final first = logic.refreshQuietly();
      final firstListing = _Listing('first');
      final firstRequest = data.listings.last;
      final second = logic.refreshQuietly();
      final secondListing = _Listing('second');
      data.listings.last.complete(secondListing);
      firstRequest.complete(firstListing);
      await tick();
      expect(firstListing.calls, isEmpty);
      secondListing.finish(0);
      await Future.wait([first, second]);
      expect(logic.cardAt(0)!.id, 'second-0');
    });

    test('随机排序不重取，免得回来时顺序全变', () async {
      final logic = makeWall();
      final old = await initial(logic);
      old.finish(0);
      await tick();
      final sorted = logic.applyQuery(query(sort: WallSort.random));
      final random = _Listing('random');
      data.listings.last.complete(random);
      await tick();
      random.finish(0);
      await tick();
      final before = data.listings.length;
      await logic.refreshQuietly();
      expect(data.listings, hasLength(before));
      for (final f in data.facets.where((f) => !f.isCompleted)) {
        f.complete(const WallFacets());
      }
      await sorted;
    });
  });

  test('C4.2 in-flight requests occupy slots across query changes', () async {
    final logic = makeWall();
    final old = await initial(logic);
    logic.requestPage(1);
    logic.requestPage(2);
    logic.requestPage(3);
    await tick();
    expect(old.pending.length, 3);

    final reload = logic.applyQuery(query(watched: WatchFilter.favorite));
    final fresh = _Listing('fresh');
    data.listings.last.complete(fresh);
    data.facets.last.complete(const WallFacets());
    await reload;
    for (final i in [0, 1, 2, 3, 4]) {
      logic.requestPage(i);
    }
    await tick();
    expect(fresh.calls, isEmpty);
    expect(old.pending.length, 3);

    // Each actual completion, including failures, releases exactly one slot.
    old.finish(0);
    await tick();
    expect(fresh.calls, [(0, 10)]);
    expect(old.pending.length + fresh.pending.length, 3);
    old.fail(10);
    await tick();
    expect(fresh.calls, [(0, 10), (10, 10)]);
    expect(old.pending.length + fresh.pending.length, 3);
    old.finish(20);
    await tick();
    expect(fresh.calls, [(0, 10), (10, 10), (20, 10)]);
    expect(old.calls, hasLength(3)); // old queued page 3 was cancelled
    expect(fresh.pending.length, 3);
    expect(logic.state.pages, isEmpty);
    expect(logic.state.pageErrors, isEmpty);

    fresh.finish(0);
    await tick();
    expect(fresh.calls.last, (30, 10));
    expect(fresh.pending.length, 3);
    fresh.finish(10);
    await tick();
    expect(fresh.calls.last, (40, 10));
    expect(fresh.pending.length, 3);
    for (final offset in [20, 30, 40]) {
      fresh.finish(offset);
    }
    await tick();
    expect(logic.state.pages[0]!.single.id, 'fresh-0');
    expect(logic.state.pages.keys, unorderedEquals([0, 1, 2, 3, 4]));
    expect(logic.state.pageErrors, isEmpty);
  });

  test('C4.3 keep near evicts pages, cancels far queued and discards far in-flight', () async {
    final logic = makeWall();
    final listing = await initial(logic);
    listing.finish(0);
    await tick();
    for (final i in [1, 2, 3, 4]) {
      logic.requestPage(i);
    }
    await tick();
    logic.keepPagesNear(10, radius: 0);
    expect(logic.state.pages, isEmpty);
    for (final offset in [10, 20, 30]) {
      listing.finish(offset);
    }
    await tick();
    expect(logic.state.pages, isEmpty);
    expect(listing.calls, isNot(contains((40, 10))));
    logic.requestPage(10);
    await tick();
    expect(listing.calls.last, (100, 1)); // last partial page
    listing.finish(100);
    await tick();
    expect(logic.state.pages.keys, [10]);
    logic.keepPagesNear(0);
    logic.requestPage(0);
    await tick();
    expect(listing.calls.where((c) => c.$1 == 0), hasLength(2));
    listing.finish(0);
    await tick();
    expect(logic.state.pages.keys, [0]);
  });

  test(
    'C4.4 a failed page leaves others intact; repeated request waits for retry',
    () async {
      final logic = makeWall();
      final listing = await initial(logic);
      listing.finish(0);
      logic.requestPage(1);
      await tick();
      listing.fail(10);
      await tick();
      expect(logic.state.error, isNull);
      expect(logic.state.pages.keys, [0]);
      expect(logic.state.pageErrors[1]?.reason, '部分内容加载失败，请重试');
      logic.requestPage(1);
      await tick();
      expect(listing.calls, hasLength(2));
      final retry = logic.retryPage(1);
      final duplicate = logic.retryPage(1);
      await tick();
      expect(listing.calls, hasLength(3));
      listing.finish(10);
      await Future.wait([retry, duplicate]);
      expect(logic.state.pages.keys, [0, 1]);
      expect(logic.state.pageErrors, isEmpty);
    },
  );

  test(
    'C4.4 wall_changed reopens invalid listing rather than retrying stale page',
    () async {
      final logic = makeWall();
      final old = await initial(logic);
      old.fail(0, const EmbyViewFailure('列表已变化', code: 'wall_changed'));
      await tick();
      expect(logic.state.pageErrors[0]?.code, 'wall_changed');
      final retry = logic.retryPage(0);
      expect(data.listings, hasLength(2));
      expect(data.facets, hasLength(2));
      final fresh = _Listing('new');
      data.listings.last.complete(fresh);
      data.facets.last.complete(const WallFacets());
      await retry;
      await tick();
      fresh.finish(0);
      await tick();
      expect(logic.state.pageErrors, isEmpty);
      expect(logic.cardAt(0)?.id, 'new-0');
      expect(old.calls, hasLength(1));
    },
  );

  test('TV voice filter applies shared query transition', () async {
    final logic = makeWall();
    final f = logic.reload();
    data.listings.single.complete(_Listing('old'));
    data.facets.single.complete(
      const WallFacets(
        genres: [FacetOption(value: 'sf', label: '科幻')],
      ),
    );
    await f;
    final parsed = parseVoiceWallFilter(
      '2020 年以后 科幻 未看 4K 高分',
      logic.state.facets,
    );
    final applying = logic.applyQuery(parsed.applyTo(logic.state.query));
    expect(logic.state.query.sort, WallSort.score);
    expect(logic.state.query.watched, WatchFilter.unplayed);
    expect(logic.state.query.genreId, 'sf');
    expect(logic.state.query.years?.from, 2020);
    expect(logic.state.query.technology, TechFilter.uhd4k);
    expect(activeWallFilterCount(logic.state.query), 4);
    expect(
      parseVoiceWallFilter('片名', logic.state.facets).fallbackKeyword,
      '片名',
    );
    data.listings.last.complete(_Listing('filtered'));
    data.facets.last.complete(const WallFacets());
    await applying;
  });

  test('listing/facet failures are separate and facet retry keeps existing listing', () async {
    final logic = makeWall();
    final reload = logic.reload();
    data.listings.single.completeError(StateError('network'));
    data.facets.single.completeError(StateError('network'));
    await reload;
    expect(logic.state.error?.reason, '加载海报墙失败，请重试');
    expect(logic.state.facetsError?.reason, '筛选项加载失败，请重试');
    expect(logic.state.loading, isFalse);
    expect(logic.state.facetsLoading, isFalse);
    final retry = logic.retryFacets();
    data.facets.last.complete(const WallFacets());
    await retry;
    expect(logic.state.facetsError, isNull);
    expect(data.listings, hasLength(1));
  });

  test('dispose drops pending results and notifies no more', () async {
    final logic = WallLogic(services: services, initialQuery: query());
    int changes = 0;
    logic.addListener(() => changes++);
    final loading = logic.reload();
    final before = changes;
    logic.dispose();
    data.listings.single.complete(_Listing('disposed'));
    data.facets.single.completeError(StateError('disposed'));
    await loading;
    expect(changes, before);
  });

  test('zone refresh preserves data on failure, discards late load, and retries random', () async {
    final logic = ZoneLogic(services: services, zoneId: 'movies');
    addTearDown(logic.dispose);
    final a = logic.load();
    final b = logic.load();
    final zone = ZoneData(
      zone: const ZoneTile(
        id: 'movies',
        name: 'Movies',
        iconKey: 'movies',
        colorSlot: 0,
        total: 1,
        unit: '部',
      ),
      all: query(),
      latest: HomeShelf(id: 'recent', title: '近期', items: [card('recent')]),
    );
    data.zoneRequests[1].complete(zone);
    await b;
    data.zoneRequests[0].completeError(StateError('stale'));
    await a;
    expect(logic.state.zone, same(zone));
    expect(logic.state.error, isNull);
    expect(logic.state.recommendations.single.card.id, 'recent');
    await logic.setPlaybackRefreshDeferred(true);
    events.controller.add(const PlaybackEnded([]));
    await tick();
    expect(logic.state.stale, isTrue);
    expect(data.zoneRequests, hasLength(2));
    final refresh = logic.setPlaybackRefreshDeferred(false);
    data.zoneRequests.last.completeError(StateError('refresh failed'));
    await refresh;
    expect(logic.state.zone, same(zone));
    expect(logic.state.error, isNotNull);
    final random = logic.openRandom();
    await logic.openRandom();
    expect(data.random, hasLength(1));
    data.random.single.completeError(StateError('random failed'));
    await random;
    expect(logic.state.openingRandom, isFalse);
    expect(logic.state.randomError, isNotNull);
    final retry = logic.openRandom();
    data.random.last.complete(card('random'));
    await retry;
    expect(logic.state.randomCard!.id, 'random');
    expect(logic.state.randomError, isNull);
  });

  test('WallLogic.loadZones returns catalog and falls back to empty on error or missing data', () async {
    final logic = makeWall();
    final first = logic.loadZones();
    const tile = ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 0, total: 10, unit: '部');
    data.zoneCatalogRequests.single.complete(const [tile]);
    expect(await first, const [tile]);

    final failed = logic.loadZones();
    data.zoneCatalogRequests.last.completeError(StateError('offline'));
    expect(await failed, isEmpty);

    final signedOut = WallLogic(
      services: EmbyViewServices(preferences: prefs, accounts: _Accounts(), sessionId: 'out', data: null),
      initialQuery: query(),
    );
    addTearDown(signedOut.dispose);
    expect(await signedOut.loadZones(), isEmpty);
  });

  test('ZoneLogic.setFavorite returns true on success and false on failure without throwing', () async {
    final logic = ZoneLogic(services: services, zoneId: 'movies');
    addTearDown(logic.dispose);
    expect(await logic.setFavorite('m1', true), isTrue);
    expect(data.favoriteCalls, [('m1', true)]);

    data.failNextFavorite = true;
    expect(await logic.setFavorite('m1', false), isFalse);
    expect(data.favoriteCalls, [('m1', true), ('m1', false)]);
  });

  test('ZoneLogic.themeSongFor resolves first song in movieTheme mode without notifying listeners', () async {
    prefs.current = const LocalPreferences(browseBgmMode: BrowseBgmMode.movieTheme);
    data.themeBuilder = (id) => ThemeMedia(
      songs: [_Song('song_$id'), _Song('second_$id')],
    );
    final logic = ZoneLogic(services: services, zoneId: 'movies');
    var notifications = 0;
    logic.addListener(() => notifications++);

    final song = await logic.themeSongFor('m1');
    expect(song?.id, 'song_m1');
    expect(data.themeCalls, ['m1']);
    expect(notifications, 0);

    prefs.current = const LocalPreferences(browseBgmMode: BrowseBgmMode.preset);
    expect(await logic.themeSongFor('m2'), isNull);
    expect(data.themeCalls, ['m1']);

    prefs.current = const LocalPreferences(browseBgmMode: BrowseBgmMode.movieTheme);
    data.themeBuilder = (_) => throw StateError('theme failed');
    expect(await logic.themeSongFor('m3'), isNull);
    expect(notifications, 0);

    logic.dispose();
    expect(await logic.themeSongFor('m4'), isNull);
  });

  test('keepPagesNear drains queued page nearest to focus center first', () async {
    final logic = makeWall();
    final listing = await initial(logic);
    // Occupy all 3 concurrent slots (pages 0, 1, 2).
    logic.requestPage(1);
    logic.requestPage(2);
    await tick();
    expect(listing.calls.map((c) => c.$1).toList(), [0, 10, 20]);

    // Queue pages 7, 8, 9 and focus page 9.
    logic.requestPage(7);
    logic.requestPage(8);
    logic.requestPage(9);
    logic.keepPagesNear(9, radius: 3);

    // Release one in-flight slot -> page 9 (offset 90) must be dispatched first.
    listing.finish(0);
    await tick();
    expect(listing.calls.map((c) => c.$1).toList(), [0, 10, 20, 90]);
  });
}
