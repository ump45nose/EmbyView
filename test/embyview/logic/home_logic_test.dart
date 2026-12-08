import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/home/home_logic.dart';

HomeData _home(String id) => HomeData(
  recommendations: [
    HomeRecommendation(
      card: MediaCard(id: id, title: id, kind: MediaKind.movie),
      reason: RecommendationReason.daily,
    ),
  ],
);

const _network = EmbyViewFailure('连不上服务器', code: 'network');
const _zone = ZoneTile(
  id: 'zone',
  name: '区',
  iconKey: 'movie',
  colorSlot: 0,
  total: 1,
  unit: '部',
);

class _Data implements EmbyViewData {
  _Data(this.calls);
  final List<String> calls;
  Future<HomeData> Function()? request;
  Future<ThemeMedia> Function(String)? themeRequest;
  Future<void> Function(String, bool)? favoriteRequest;
  HomeData result = _home('one');
  final sorts = <ShelfSort>[];
  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async {
    calls.add('home');
    sorts.add(seriesSort);
    return request == null ? result : await request!();
  }

  @override
  Future<List<ZoneTile>> zones() async {
    calls.add('zones');
    return const [_zone];
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    calls.add('theme:$itemId');
    return themeRequest == null
        ? const ThemeMedia()
        : await themeRequest!(itemId);
  }

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    calls.add('fav:$itemId:$favorite');
    if (favoriteRequest != null) await favoriteRequest!(itemId, favorite);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Prefs implements EmbyViewPreferences {
  @override
  LocalPreferences current = const LocalPreferences();
  final stream = StreamController<LocalPreferences>.broadcast(sync: true);
  @override
  Stream<LocalPreferences> get changes => stream.stream;
  void change(LocalPreferences prefs) {
    current = prefs;
    stream.add(prefs);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts implements EmbyViewAccounts {
  _Accounts(this.calls);
  final List<String> calls;
  final snapshots = StreamController<AccountSnapshot>.broadcast(sync: true);
  final notices = StreamController<ConnectionNoticeEvent>.broadcast(sync: true);
  @override
  AccountSnapshot snapshot = const AccountSnapshot(
    phase: AccountPhase.signedOut,
  );
  @override
  Stream<AccountSnapshot> get changes => snapshots.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => notices.stream;

  Uri? failover;
  Future<void> Function()? reconnect;
  @override
  Future<Uri?> probeAndFailover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    calls.add('probe');
    return failover;
  }

  @override
  Future<void> retryConnection() async {
    calls.add('retry');
    await reconnect?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Events implements PlaybackEvents {
  final controller = StreamController<PlaybackEnded>.broadcast(sync: true);
  @override
  Stream<PlaybackEnded> get ended => controller.stream;
  void emit() => controller.add(const PlaybackEnded([]));
  final watched = StreamController<WatchedChanged>.broadcast(sync: true);
  final reported = <List<String>>[];
  @override
  Stream<WatchedChanged> get watchedChanged => watched.stream;
  @override
  void reportWatchedChanged(WatchedChanged event) {
    reported.add(event.itemIds);
    watched.add(event);
  }
}

class _Song implements PreviewRef {
  const _Song(this.id);
  @override
  final String id;
  @override
  String get name => id;
  @override
  Duration? get duration => null;
}

class _Fixture {
  _Fixture() {
    addTearDown(() async {
      await events.controller.close();
      await prefs.stream.close();
      await accounts.snapshots.close();
      await accounts.notices.close();
    });
  }
  final calls = <String>[];
  late final data = _Data(calls);
  final prefs = _Prefs();
  late final accounts = _Accounts(calls);
  final events = _Events();

  EmbyViewServices services({
    String session = 'session',
    bool signedIn = true,
  }) => EmbyViewServices(
    sessionId: session,
    data: signedIn ? data : null,
    accounts: accounts,
    preferences: prefs,
    playbackEvents: events,
  );

  HomeLogic logic({HomeCache? cache, bool autoRetry = false}) {
    final logic = HomeLogic(
      services: services(),
      cache: cache,
      enableAutoRetry: autoRetry,
    );
    addTearDown(logic.dispose);
    return logic;
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'C3.1 cached content is immediate, silent refresh is session scoped',
    () async {
      final f = _Fixture(), cache = HomeCache();
      final first = f.logic(cache: cache);
      await first.load();
      final old = first.state.home;
      final next = f.logic(cache: cache);
      expect(next.state.home, same(old));
      expect(next.state.loading, isFalse);
      final pending = Completer<HomeData>();
      f.data.request = () => pending.future;
      final loading = next.load();
      expect(next.state.home, same(old));
      expect(next.state.loading, isFalse);
      pending.complete(_home('two'));
      await loading;
      expect(next.state.home, isNot(same(old)));
      expect(cache.cachedHomeFor(f.services()), same(next.state.home));
      final newAccount = HomeLogic(
        services: f.services(session: 'new'),
        cache: HomeCache(),
      );
      final accidentallyReusedCache = HomeLogic(
        services: f.services(session: 'new'),
        cache: cache,
      );
      addTearDown(newAccount.dispose);
      addTearDown(accidentallyReusedCache.dispose);
      expect(newAccount.state.home, isNull);
      expect(accidentallyReusedCache.state.home, isNull);
      expect(accidentallyReusedCache.state.loading, isTrue);
    },
  );

  test(
    'C3.2 connection classification, failover and ordered manual retry',
    () async {
      final f = _Fixture(), logic = f.logic();
      f.data.request = () async => throw _network;
      await logic.load();
      expect(logic.state.isConnectionFailure, isTrue);
      expect(f.calls, ['home', 'probe']);
      final probe = Completer<void>();
      f.accounts.reconnect = () => probe.future;
      final retry = logic.retry();
      expect(f.calls.last, 'retry');
      f.accounts.notices.add(const ConnectionNoticeEvent.recovered());
      expect(f.calls, ['home', 'probe', 'retry']);
      f.data.request = null;
      probe.complete();
      await retry;
      expect(f.calls, ['home', 'probe', 'retry', 'home']);
      expect(logic.state.error, isNull);

      f.data.request = () async => throw const EmbyViewFailure(
        '登录失效',
        code: 'unauthorized',
        retryable: true,
      );
      await logic.load();
      expect(logic.state.isConnectionFailure, isFalse);
      expect(f.calls.last, 'home');
      expect(logic.state.home, same(f.data.result)); // retain cached content

      f.accounts.failover = Uri.parse('https://example.invalid');
      var failed = false;
      f.data.request = () async {
        if (!failed) {
          failed = true;
          throw _network;
        }
        return f.data.result;
      };
      await logic.load();
      expect(f.calls.sublist(f.calls.length - 3), ['home', 'probe', 'home']);
      expect(logic.state.error, isNull);

      f.accounts.failover = null;
      f.data.request = () async => throw _network;
      await logic.load();
      f.data.request = null;
      f.accounts.notices.add(const ConnectionNoticeEvent.recovered());
      await _settle();
      expect(logic.state.error, isNull);
      expect(f.calls.last, 'home');
    },
  );

  testWidgets('C3.2 retries at ten seconds, stops after dispose', (
    tester,
  ) async {
    final f = _Fixture();
    f.data.request = () async => throw _network;
    final logic = HomeLogic(services: f.services());
    var notifications = 0;
    logic.addListener(() => notifications++);
    await logic.load();
    await tester.pump(const Duration(seconds: 9));
    expect(f.calls, ['home', 'probe']);
    await tester.pump(const Duration(seconds: 1));
    expect(f.calls, ['home', 'probe', 'retry', 'home']);
    final previous = notifications;
    logic.dispose();
    await tester.pump(const Duration(seconds: 30));
    expect(f.calls, ['home', 'probe', 'retry', 'home']);
    expect(notifications, previous);
  });

  testWidgets('C3.2 cached error does not start a second home retry timer', (
    tester,
  ) async {
    final f = _Fixture(), logic = f.logic(autoRetry: true);
    await logic.load();
    f.data.request = () async => throw _network;
    await logic.load();
    expect(logic.state.showingError, isFalse);
    expect(logic.state.isConnectionFailure, isTrue);
    await tester.pump(const Duration(seconds: 30));
    expect(f.calls, ['home', 'home', 'probe']);
  });

  test(
    'C3.3 playback refreshes; markStale defers and invalidates cache',
    () async {
      final f = _Fixture(), cache = HomeCache(), logic = f.logic(cache: cache);
      await logic.load();
      f.data.result = _home('after playback');
      f.events.emit();
      await _settle();
      expect(logic.state.home, same(f.data.result));
      expect(f.calls, ['home', 'home']);
      logic.markStale();
      expect(cache.cachedHomeFor(f.services()), isNull);
      f.data.result = _home('while hidden');
      f.events.emit();
      await _settle();
      expect(f.calls, ['home', 'home']);
      expect(logic.state.stale, isTrue);
      await logic.load();
      expect(logic.state.stale, isFalse);
      expect(logic.state.home, same(f.data.result));
      expect(cache.cachedHomeFor(f.services()), same(f.data.result));
      f.events.emit();
      await _settle();
      expect(f.calls.length, 4);
    },
  );

  test(
    'marking an item watched refreshes home like playback, once on return when hidden',
    () async {
      final f = _Fixture(), cache = HomeCache(), logic = f.logic(cache: cache);
      await logic.load();
      f.data.result = _home('after mark');
      f.events.reportWatchedChanged(const WatchedChanged(['e1']));
      await _settle();
      expect(f.calls, ['home', 'home']);
      expect(logic.state.home, same(f.data.result));

      // Home hidden behind the detail page: drop the cache now, reload once
      // when the back key brings home into view again.
      logic.setVisible(false);
      f.data.result = _home('marked while hidden');
      f.events.reportWatchedChanged(const WatchedChanged(['e1']));
      f.events.reportWatchedChanged(const WatchedChanged(['e2']));
      await _settle();
      expect(f.calls, ['home', 'home']);
      expect(logic.state.stale, isTrue);
      expect(cache.cachedHomeFor(f.services()), isNull);
      logic.setVisible(true);
      await _settle();
      expect(f.calls, ['home', 'home', 'home']);
      expect(logic.state.home, same(f.data.result));

      // A host cache outliving its logic is dropped as well.
      final hostCache = HomeCache();
      final gone = HomeLogic(services: f.services(), cache: hostCache);
      await gone.load();
      gone.dispose();
      expect(hostCache.cachedHomeFor(f.services()), isNotNull);
      f.events.reportWatchedChanged(const WatchedChanged(['e1']));
      expect(hostCache.cachedHomeFor(f.services()), isNull);
    },
  );

  test(
    'C3.3 host cache invalidates on playback even after logic disposal',
    () async {
      final f = _Fixture(), cache = HomeCache();
      final logic = HomeLogic(services: f.services(), cache: cache);
      await logic.load();
      logic.dispose();
      expect(cache.cachedHomeFor(f.services()), isNotNull);
      f.events.emit();
      expect(cache.cachedHomeFor(f.services()), isNull);
      expect(f.calls, ['home']);
    },
  );

  test(
    'C3.4 initial loading, empty, failure, recovery and missing data',
    () async {
      final f = _Fixture(), logic = f.logic();
      expect(logic.state.loading, isTrue);
      expect(logic.state.emptyLibraries, isFalse);
      f.data.result = const HomeData();
      await logic.load();
      expect(logic.state.loading, isFalse);
      expect(logic.state.emptyLibraries, isTrue);
      expect(logic.state.error, isNull);
      f.data.request = () async => throw _network;
      await logic.load();
      expect(logic.state.showingError, isTrue);
      expect(logic.state.loading, isFalse);
      f.data.request = null;
      f.data.result = _home('found');
      await logic.load(refreshZones: true);
      expect(logic.state.emptyLibraries, isFalse);
      expect(logic.state.error, isNull);
      expect(logic.state.zones, [_zone]);
      expect(f.calls.last, 'zones');
      final absent = HomeLogic(services: f.services(signedIn: false));
      addTearDown(absent.dispose);
      await absent.load();
      expect(absent.state.emptyLibraries, isTrue);
      expect(absent.state.loading, isFalse);
      expect(absent.state.home, isNull);
    },
  );

  test(
    'preference sort and zone changes reload, old requests cannot win',
    () async {
      final f = _Fixture(), cache = HomeCache(), logic = f.logic(cache: cache);
      final older = Completer<HomeData>();
      f.data.request = () => older.future;
      final initial = logic.load();
      f.data.request = null;
      f.prefs.change(f.prefs.current.copyWith(seriesSort: ShelfSort.score));
      await _settle();
      older.complete(_home('stale'));
      await initial;
      expect(f.data.sorts, [ShelfSort.added, ShelfSort.score]);
      expect(logic.state.seriesSort, ShelfSort.score);
      expect(logic.state.home, same(f.data.result));
      expect(cache.cachedHomeFor(f.services()), same(f.data.result));

      f.prefs.change(
        f.prefs.current.copyWith(
          zones: const [
            ZonePreference(
              id: 'new',
              name: '区',
              iconKey: 'movie',
              colorSlot: 1,
              rule: LibraryZoneRule('library'),
            ),
          ],
        ),
      );
      await _settle();
      expect(f.data.sorts.length, 3);
    },
  );

  test(
    'themeSongFor returns first song in movieTheme mode, null in preset/off/error/disposed, without notifying',
    () async {
      final f = _Fixture(), logic = f.logic();
      var notifications = 0;
      logic.addListener(() => notifications++);
      f.data.themeRequest = (_) => Future.value(
        const ThemeMedia(songs: [_Song('first'), _Song('second')]),
      );
      expect((await logic.themeSongFor('m1'))?.id, 'first');
      expect(notifications, 0);

      f.data.themeRequest = (_) async => throw _network;
      expect(await logic.themeSongFor('unavailable'), isNull);

      f.prefs.change(
        f.prefs.current.copyWith(browseBgmMode: BrowseBgmMode.preset),
      );
      expect(await logic.themeSongFor('preset'), isNull);
      expect(f.calls, ['theme:m1', 'theme:unavailable']);

      f.prefs.change(
        f.prefs.current.copyWith(browseBgmMode: BrowseBgmMode.off),
      );
      expect(await logic.themeSongFor('off'), isNull);
      expect(notifications, 0);

      f.prefs.change(
        f.prefs.current.copyWith(browseBgmMode: BrowseBgmMode.movieTheme),
      );
      final disposedLogic = HomeLogic(
        services: f.services(),
        enableAutoRetry: false,
      )..dispose();
      expect(await disposedLogic.themeSongFor('disposed'), isNull);
    },
  );

  test(
    'dispose prevents pending home result, cache writes and stream callbacks',
    () async {
      final f = _Fixture(), cache = HomeCache();
      final logic = HomeLogic(services: f.services(), cache: cache);
      final pending = Completer<HomeData>();
      f.data.request = () => pending.future;
      final load = logic.load();
      final before = logic.state;
      logic.dispose();
      pending.complete(_home('too late'));
      await load;
      f.events.emit();
      f.prefs.change(f.prefs.current.copyWith(seriesSort: ShelfSort.title));
      f.accounts.notices.add(const ConnectionNoticeEvent.recovered());
      await _settle();
      expect(logic.state, same(before));
      expect(cache.cachedHomeFor(f.services()), isNull);
      expect(f.calls, ['home']);
    },
  );

  test(
    'setVisible(false) preserves cache and skips reload on return unless invalidated while hidden',
    () async {
      final f = _Fixture(), cache = HomeCache(), logic = f.logic(cache: cache);
      await logic.load();
      expect(f.calls, ['home']);
      expect(cache.cachedHomeFor(f.services()), isNotNull);

      // Hide and return with no events: cache stays intact, zero extra loads.
      logic.setVisible(false);
      expect(logic.state.stale, isFalse);
      expect(cache.cachedHomeFor(f.services()), isNotNull);
      logic.setVisible(true);
      await _settle();
      expect(f.calls, ['home']);
      expect(cache.cachedHomeFor(f.services()), isNotNull);

      // Hide, receive multiple playback events, then return: exactly 1 load.
      logic.setVisible(false);
      f.data.result = _home('after hidden playback');
      f.events.emit();
      f.events.emit();
      await _settle();
      expect(f.calls, ['home']);
      expect(logic.state.stale, isTrue);
      expect(cache.cachedHomeFor(f.services()), isNull);
      logic.setVisible(true);
      await _settle();
      expect(f.calls, ['home', 'home']);
      expect(logic.state.stale, isFalse);
      expect(logic.state.home, same(f.data.result));
      expect(cache.cachedHomeFor(f.services()), same(f.data.result));
    },
  );

  test(
    'load(allowFailover: false) skips probeAndFailover on network failure',
    () async {
      final f = _Fixture(), logic = f.logic();
      f.prefs.current = const LocalPreferences(autoSwitchServerAddress: true);
      f.accounts.failover = Uri.parse('https://backup.example.test');
      f.data.request = () async => throw _network;
      await logic.load(allowFailover: false);
      expect(f.calls, ['home']);
      expect(logic.state.showingError, isTrue);
    },
  );

  test(
    'setFavorite returns bool without throwing and invalidates cache on success',
    () async {
      final f = _Fixture(), cache = HomeCache(), logic = f.logic(cache: cache);
      await logic.load();
      expect(cache.cachedHomeFor(f.services()), isNotNull);

      final ok = await logic.setFavorite('m1', true);
      expect(ok, isTrue);
      expect(cache.cachedHomeFor(f.services()), isNull);

      await logic.load();
      expect(cache.cachedHomeFor(f.services()), isNotNull);
      f.data.favoriteRequest = (_, _) async => throw _network;
      final failed = await logic.setFavorite('m1', false);
      expect(failed, isFalse);
      expect(cache.cachedHomeFor(f.services()), isNotNull);
    },
  );

  test(
    'hidden data change invalidates in-flight home request so stale result cannot write state or cache',
    () async {
      final f = _Fixture(), cache = HomeCache(), logic = f.logic(cache: cache);
      final inFlight = Completer<HomeData>();
      f.data.request = () => inFlight.future;
      final firstLoad = logic.load();

      // Hide while load is in flight, then change seriesSort preference.
      logic.setVisible(false);
      f.prefs.change(f.prefs.current.copyWith(seriesSort: ShelfSort.score));
      expect(logic.state.stale, isTrue);
      expect(logic.state.seriesSort, ShelfSort.score);

      // Late old response must not overwrite state or populate cache.
      f.data.request = null;
      f.data.result = _home('fresh score');
      inFlight.complete(_home('stale added'));
      await firstLoad;
      await _settle();
      expect(logic.state.home, isNull);
      expect(cache.cachedHomeFor(f.services()), isNull);
      expect(f.calls, ['home']);

      // Returning visible triggers exactly one fresh load with score sort.
      logic.setVisible(true);
      await _settle();
      expect(f.calls, ['home', 'home']);
      expect(f.data.sorts, [ShelfSort.added, ShelfSort.score]);
      expect(logic.state.home, same(f.data.result));
      expect(cache.cachedHomeFor(f.services()), same(f.data.result));
    },
  );

  test(
    'retry triggered before hiding defers home load until visible without firing while hidden',
    () async {
      final f = _Fixture(), logic = f.logic();
      f.data.request = () async => throw _network;
      await logic.load();
      expect(logic.state.showingError, isTrue);
      f.calls.clear();

      // Start retry while visible, suspend during retryConnection, then hide.
      final reconnect = Completer<void>();
      f.accounts.reconnect = () => reconnect.future;
      final inFlightRetry = logic.retry();
      logic.setVisible(false);
      f.data.request = null;
      f.data.result = _home('recovered');
      reconnect.complete();
      await inFlightRetry;
      await _settle();

      // No home request fired while hidden; deferred as stale.
      expect(f.calls, ['retry']);
      expect(logic.state.stale, isTrue);

      // Calling retry directly while hidden also only marks stale.
      await logic.retry();
      expect(f.calls, ['retry']);

      // Returning visible consumes the deferred refresh once.
      logic.setVisible(true);
      await _settle();
      expect(f.calls, ['retry', 'home']);
      expect(logic.state.stale, isFalse);
      expect(logic.state.home, same(f.data.result));
    },
  );

  test(
    'deferred connection recovery preserves allowFailover: false when returning visible',
    () async {
      final f = _Fixture(), logic = f.logic();
      f.prefs.current = const LocalPreferences(autoSwitchServerAddress: true);
      f.accounts.failover = Uri.parse('https://backup.example.test');
      f.data.request = () async => throw _network;
      await logic.load(allowFailover: false);
      expect(logic.state.showingError, isTrue);
      f.calls.clear();

      // Hide and receive connection recovery notice while hidden.
      logic.setVisible(false);
      f.accounts.notices.add(const ConnectionNoticeEvent.recovered());
      await _settle();
      expect(f.calls, isEmpty);
      expect(logic.state.stale, isTrue);

      // Returning visible runs recovery load with allowFailover: false (no probe).
      logic.setVisible(true);
      await _settle();
      expect(f.calls, ['home']);
      expect(logic.state.showingError, isTrue);
    },
  );
}
