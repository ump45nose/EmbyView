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
    'theme selection without a focused card uses preset immediately',
    () async {
      final f = _Fixture(), logic = f.logic();
      final pending = logic.loadThemeSongs(null);
      expect(logic.state.themeLoading, isFalse);
      expect(logic.state.themeItemId, isNull);
      expect(logic.state.themeSongs, isEmpty);
      expect(logic.state.usePresetBgm, isTrue);
      await pending;
      expect(f.calls, isEmpty);
    },
  );

  test(
    'theme songs choose first, use preset on absence, discard stale lookup',
    () async {
      final f = _Fixture(), logic = f.logic();
      final pending = Completer<ThemeMedia>();
      f.data.themeRequest = (id) => id == 'old'
          ? pending.future
          : Future.value(
              const ThemeMedia(songs: [_Song('first'), _Song('second')]),
            );
      final old = logic.loadThemeSongs('old');
      await logic.loadThemeSongs('new');
      pending.complete(const ThemeMedia(songs: [_Song('stale')]));
      await old;
      expect(logic.state.themeItemId, 'new');
      expect(logic.state.themeSong?.id, 'first');
      expect(logic.state.usePresetBgm, isFalse);
      expect(() => logic.state.themeSongs.clear(), throwsUnsupportedError);
      f.data.themeRequest = (_) async => throw _network;
      await logic.loadThemeSongs('unavailable');
      expect(logic.state.themeSong, isNull);
      expect(logic.state.usePresetBgm, isTrue);
      f.prefs.change(
        f.prefs.current.copyWith(browseBgmMode: BrowseBgmMode.preset),
      );
      await logic.loadThemeSongs('preset');
      expect(logic.state.usePresetBgm, isTrue);
      expect(f.calls, ['theme:old', 'theme:new', 'theme:unavailable']);
      f.prefs.change(
        f.prefs.current.copyWith(browseBgmMode: BrowseBgmMode.off),
      );
      await logic.loadThemeSongs('off');
      expect(logic.state.usePresetBgm, isFalse);
      expect(logic.state.themeSongs, isEmpty);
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
}
