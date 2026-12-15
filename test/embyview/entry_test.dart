import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/auth_repository.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/theme_music_service.dart';
import 'package:moonfin/data/offline/connectivity_aware_media_server_client.dart';
import 'package:moonfin/embyview/data/accounts.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:moonfin/embyview/playback/immersion.dart';
import 'package:moonfin/embyview/playback/moonfin_playback.dart';
import 'package:moonfin/playback/aether_backend.dart';

// The sample front end below compiles using this barrel alone for all models.
import 'package:moonfin/embyview/embyview.dart' as ev;
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/prefs/desktop_gamepad_bridge.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';
import 'package:moonfin/embyview/ui/tv/qa/qa.dart';
import 'package:moonfin/embyview/ui/tv/shell/shell.dart';

class _Accounts implements ev.EmbyViewAccounts {
  _Accounts(this.snapshot);
  @override
  ev.AccountSnapshot snapshot;
  final controller = StreamController<ev.AccountSnapshot>.broadcast(sync: true);
  void emit(ev.AccountSnapshot value) {
    snapshot = value;
    controller.add(value);
  }

  @override
  Stream<ev.AccountSnapshot> get changes => controller.stream;
  @override
  Stream<ev.ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Preferences implements ev.EmbyViewPreferences {
  @override
  ev.LocalPreferences get current => const ev.LocalPreferences();
  @override
  Stream<ev.LocalPreferences> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Data implements ev.EmbyViewData {
  _Data(this.owner);
  final String owner;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Playback implements ev.EmbyViewPlayback {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Immersion implements ev.ImmersionPlayback {
  @override
  Stream<ev.ImmersionSnapshot> get changes => const Stream.empty();
  @override
  Future<void> stop() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Subtitles implements ev.EmbyViewSubtitles {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RuntimeAuth implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WrappedClient implements ConnectivityAwareMediaServerClient {
  _WrappedClient(this.onlineClient);
  @override
  final MediaServerClient onlineClient;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RuntimeAether implements AetherBackend {
  final events = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> get nativeEvents => events.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RuntimeManager implements PlaybackManager {
  @override
  final state = PlayerState();
  final stopped = Completer<void>();
  final reported = Completer<void>();
  final drained = Completer<void>();
  int stops = 0;
  int drains = 0;
  @override
  Future<void> stop({bool userInitiated = true}) {
    stops++;
    return stopped.future;
  }

  @override
  Future<void> get lastStopReport => reported.future;
  @override
  Future<void> stopAndDrainReports() async {
    drains++;
    await stop(userInitiated: false);
    await reported.future;
    await drained.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RuntimeTheme implements ThemeMusicService {
  int stops = 0;
  @override
  void forceStop({
    Duration suppressionDuration = const Duration(milliseconds: 800),
  }) {
    stops++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RuntimeSessions implements SessionRepository {
  _RuntimeSessions(this.client);
  final MediaServerClient client;
  final events = StreamController<SessionState>.broadcast(sync: true);
  @override
  String? activeServerId = 'server';
  @override
  String? activeUserId = 'one';
  @override
  SessionState state = SessionState.ready;
  void emitState(SessionState value) {
    state = value;
    events.add(value);
  }

  @override
  Stream<SessionState> get stateStream => events.stream;
  @override
  Future<bool> switchCurrentSession({
    required String serverId,
    required String userId,
    String? username,
    String? password,
    bool validateToken = false,
  }) async {
    activeServerId = serverId;
    activeUserId = userId;
    client.userId = userId;
    emitState(SessionState.ready);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ev.AccountSnapshot _signedIn(String id) => ev.AccountSnapshot(
  phase: ev.AccountPhase.signedIn,
  current: ev.AccountProfile(id: id, displayName: id),
  sessionId: 'session-$id',
);

EmbyViewSessionServices _session(
  String id, {
  Future<void> Function()? dispose,
}) => EmbyViewSessionServices(
  data: _Data(id),
  playback: _Playback(),
  immersion: _Immersion(),
  dispose: dispose ?? () async {},
);

// Representative stage-three widget; no provider DTO or adapter imports needed.
class _PublicFrontend extends StatelessWidget {
  const _PublicFrontend(this.services);
  final ev.EmbyViewServices services;
  @override
  Widget build(BuildContext context) => Text(
    '${services.accounts.snapshot.current?.displayName} '
    '${services.subtitles == null ? 'subtitles unavailable' : 'subtitles ready'}',
    textDirection: TextDirection.ltr,
  );
}

class _TvData extends Fake implements ev.EmbyViewData {
  int homeCalls = 0;
  final target = const ev.PlayTarget(itemId: 'resume', startAt: Duration(minutes: 18));
  @override
  Future<List<ev.ZoneTile>> zones() async => const [
    ev.ZoneTile(id: 'library', name: 'From server', iconKey: '', colorSlot: 0, total: 3, unit: 'items'),
  ];
  @override
  Future<ev.ThemeMedia> themeMedia(String itemId) async => const ev.ThemeMedia();
  @override
  Future<ev.HomeData> home({required ev.ShelfSort seriesSort}) async {
    ++homeCalls;
    return ev.HomeData(
      zones: [const ev.ZoneTile(id: 'library', name: 'From server', iconKey: '', colorSlot: 0, total: 3, unit: 'items')],
      continueWatching: [ev.ResumeCard(
        card: const ev.MediaCard(id: 'resume', kind: ev.MediaKind.movie, title: 'Resume film'),
        target: target, position: target.startAt!,
      )],
    );
  }
  @override
  Future<ev.MediaDetail> detail(String itemId) async => ev.MediaDetail(
    card: ev.MediaCard(id: itemId, kind: ev.MediaKind.movie, title: 'Resume film'),
  );
  @override
  Future<List<ev.PersonCredit>> people(String itemId) async => const [];
  @override
  Future<List<ev.MediaCard>> similar(String itemId, {int limit = 16}) async => const [];
  @override
  Future<ev.MediaQuality?> quality(String itemId) async => null;
}
class _TvPlayback extends Fake implements ev.EmbyViewPlayback {
  ev.PlayTarget? opened;
  _TvSession? session;
  @override
  ev.PlaybackSession open(ev.PlayTarget target) {
    opened = target;
    return session = _TvSession(target);
  }
}
class _TvSession extends Fake implements ev.PlaybackSession {
  _TvSession(this.target);
  final ev.PlayTarget target;
  int closes = 0;
  @override
  ev.PlaybackSnapshot get snapshot => ev.PlaybackSnapshot(generation: 1, target: target, position: target.startAt!);
  @override
  Stream<ev.PlaybackSnapshot> get changes => const Stream.empty();
  @override
  Widget videoSurface({Key? key}) => const SizedBox(key: Key('tv_video_surface'));
  @override
  Future<void> close() async { ++closes; }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('TV route requires both Android TV and the EmbyView flavor', () {
    for (final android in [true, false]) {
      for (final tv in [true, false]) {
        for (final flavor in ['embyview', 'moonfin', null]) {
          expect(isEmbyViewTvDevice(isAndroid: android, isTV: tv, flavor: flavor),
            android && tv && flavor == 'embyview');
        }
      }
    }
    expect(embyViewRouteRedirect(path: '/legacy', isMacOS: false,
      isEmbyTV: true, isEmby: true, authenticated: true,
      legacyHome: '/legacy', signedOut: '/login'), embyViewHomePath);
  });
  testWidgets('TV registration opens the facade resume target and drains its session on back', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final accounts = _Accounts(_signedIn('a'));
    final data = _TvData();
    final playback = _TvPlayback();
    final registration = EmbyViewRegistration()
      ..tvHome = ((_, services) => EvTvAppHost(services: services))
      ..tvPlayer = ((ctx, session, {origin, art}) => EvTvPlayerPage(
        session: session,
        services: EvTvScope.maybeOf(ctx)?.services,
        art: art,
      ));
    final entry = (await tester.runAsync(() async {
      final value = EmbyViewEntry(
      preferences: _Preferences(), accounts: accounts,
      registration: registration,
      createSession: (_) => EmbyViewSessionServices(data: data, playback: playback,
        immersion: _Immersion(), dispose: () async {}),
    );
      await value.ready;
      return value;
    }))!;
    final open = entry.services.openPlayer;
    expect(open, isNotNull);
    await tester.pumpWidget(MaterialApp(
      home: EvTvAppHost(services: entry.services),
    ));
    await tester.pumpAndSettle();
    expect(find.text('From server'), findsAtLeastNWidgets(1));
    expect(find.text('Resume film'), findsAtLeastNWidgets(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pumpAndSettle();
    expect(playback.opened, same(data.target));
    expect(find.byKey(const Key('tv_video_surface')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(playback.session!.closes, 1);
    expect(data.homeCalls, greaterThanOrEqualTo(1));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await entry.releaseCurrentSession();
      expect(entry.services.openPlayer, isNull);
      await entry.close();
      await accounts.controller.close();
      entry.dispose();
    });
  });
  test('only verified Mac Emby sessions enter the new route', () {
    for (final isMac in [true, false]) {
      for (final isEmby in [true, false]) {
        for (final authenticated in [true, false]) {
          final allowed = isMac && isEmby && authenticated;
          String? redirect(String path) => embyViewRouteRedirect(
            path: path,
            isMacOS: isMac,
            isEmby: isEmby,
            authenticated: authenticated,
            legacyHome: '/legacy',
            signedOut: '/login',
          );
          expect(redirect('/legacy'), allowed ? embyViewHomePath : null);
          expect(
            redirect('$embyViewHomePath/detail/1'),
            allowed
                ? null
                : authenticated
                ? '/legacy'
                : '/login',
          );
          expect(redirect('/search'), isNull);
          expect(redirect('/embyview-other'), isNull);
        }
      }
    }
  });

  test('stage one keeps the legacy home URL for its existing navigation and previews', () {
    String? redirect(String path) => embyViewRouteRedirect(
      path: path,
      isMacOS: true,
      isEmby: true,
      authenticated: true,
      legacyHome: '/home',
      signedOut: '/login',
      homeRegistered: false,
    );
    expect(redirect('/home'), isNull);
    expect(redirect(embyViewHomePath), '/home');
    expect(redirect('/search'), isNull);
  });

  testWidgets('missing stage three keeps the existing home usable', (
    tester,
  ) async {
    final registration = EmbyViewRegistration();
    final router = GoRouter(
      initialLocation: embyViewHomePath,
      routes: buildEmbyViewRoutes(
        registration: registration,
        legacyHome: (_) =>
            const Text('Legacy home', textDirection: TextDirection.ltr),
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      WidgetsApp.router(color: const Color(0xff000000), routerConfig: router),
    );
    await tester.pumpAndSettle();
    expect(find.text('Legacy home'), findsOneWidget);
  });

  test(
    'switching clears old services and waits for stop before rebinding',
    () async {
      final accounts = _Accounts(_signedIn('a'));
      final preferences = _Preferences();
      final release = Completer<void>();
      final created = <String>[];
      final entry = EmbyViewEntry(
        preferences: preferences,
        accounts: accounts,
        createSession: (account) {
          final id = account.current!.id;
          created.add(id);
          return _session(id, dispose: id == 'a' ? () => release.future : null);
        },
      );
      await entry.ready;
      final oldData = entry.services.data;
      accounts.emit(const ev.AccountSnapshot(phase: ev.AccountPhase.switching));
      expect(entry.services.data, isNull);
      accounts.emit(_signedIn('b'));
      await pumpEventQueue();
      expect(created, ['a']);
      release.complete();
      await pumpEventQueue();
      expect(created, ['a', 'b']);
      expect(entry.services.data, isNot(same(oldData)));
      expect((entry.services.data as _Data).owner, 'b');
      expect(entry.services.preferences, same(preferences));
      expect(entry.services.subtitles, isNull);
      accounts.emit(const ev.AccountSnapshot(phase: ev.AccountPhase.signedOut));
      await pumpEventQueue();
      expect(entry.services.preferences, same(preferences));
      expect(entry.services.data, isNull);
      expect(entry.services.playback, isNull);
      expect(entry.services.immersion, isNull);
      expect(created, ['a', 'b']);
      await entry.close();
      entry.dispose();
      await accounts.controller.close();
    },
  );

  test(
    'late factories are disposed before a newer account is created',
    () async {
      final accounts = _Accounts(_signedIn('a'));
      final first = Completer<EmbyViewSessionServices>();
      final events = <String>[];
      final entry = EmbyViewEntry(
        preferences: _Preferences(),
        accounts: accounts,
        createSession: (account) {
          final id = account.current!.id;
          events.add('create $id');
          return id == 'a' ? first.future : _session(id);
        },
      );
      await pumpEventQueue();
      accounts.emit(_signedIn('b'));
      first.complete(
        _session(
          'a',
          dispose: () async {
            events.add('dispose a');
          },
        ),
      );
      await pumpEventQueue();
      expect(events, ['create a', 'dispose a', 'create b']);
      expect((entry.services.data as _Data).owner, 'b');
      await entry.close();
      entry.dispose();
      await accounts.controller.close();
    },
  );

  test('stage two registers independently through the public barrel', () async {
    final accounts = _Accounts(_signedIn('a'));
    final subtitles = _Subtitles();
    final registration = EmbyViewRegistration()
      ..stageTwoSubtitles = ((_) => subtitles)
      ..stageThreeHome = (context, services) => _PublicFrontend(services);
    final entry = EmbyViewEntry(
      preferences: _Preferences(),
      accounts: accounts,
      createSession: (account) => _session(account.current!.id),
      registration: registration,
    );
    await entry.ready;
    expect(entry.services.subtitles, same(subtitles));
    expect(_PublicFrontend(entry.services).services.data, isNotNull);
    accounts.emit(_signedIn('b'));
    await pumpEventQueue();
    expect(entry.services.sessionId, 'session-b');
    expect(entry.services.subtitles, same(subtitles));
    await entry.close();
    entry.dispose();
    await accounts.controller.close();
  });

  test('production composition waits for Stop and its report before switching the authenticated client', () async {
    final dependencies = GetIt.instance;
    SharedPreferences.setMockInitialValues({
      'embyview.machine.v1': '{"chooseUser":true,"preResolve115":false,"autoPlayNext":false,"readAheadBytes":1048576}',
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('moonfin/appletv_theme_music_events'),
      (_) async => null,
    );
    final store = AuthenticationStore();
    await store.init();
    final server = Server(
      id: 'server',
      name: 'Emby',
      address: 'https://emby.invalid',
      version: '4.10',
      serverType: ServerType.emby,
      dateAdded: DateTime(2026),
    );
    await store.putServer(server);
    for (final id in ['one', 'two']) {
      await store.putUser(
        PrivateUser(
          id: id,
          name: id,
          serverId: server.id,
          accessToken: 'test-token',
          lastUsed: DateTime(2026),
        ),
      );
    }
    final clients = MediaServerClientFactory(
      deviceInfo: const DeviceInfo(
        id: 'test',
        name: 'test',
        appName: 'EmbyView',
        appVersion: '1',
      ),
    );
    final client =
        EmbyMediaServerClient(
            baseUrl: server.address,
            deviceInfo: clients.deviceInfo,
            interceptors: [
              InterceptorsWrapper(
                onRequest: (options, handler) {
                  final user = options.uri.path.contains('/two/')
                      ? 'two'
                      : 'one';
                  handler.resolve(
                    Response(
                      requestOptions: options,
                      statusCode: 200,
                      data: {
                        'Items': [
                          {
                            'Id': 'movie-$user',
                            'Name': 'Movies',
                            'CollectionType': 'movies',
                          },
                          {
                            'Id': 'series-$user',
                            'Name': 'Series',
                            'CollectionType': 'tvshows',
                          },
                        ],
                      },
                    ),
                  );
                },
              ),
            ],
          )
          ..userId = 'one'
          ..accessToken = 'test-token';
    final sessions = _RuntimeSessions(client);
    final manager = _RuntimeManager();
    final backend = _RuntimeAether();
    final theme = _RuntimeTheme();
    final servers = ServerRepository(store, clients);
    await servers.loadStoredServers();
    dependencies.registerSingleton<AuthenticationStore>(store);
    dependencies.registerSingleton<SessionRepository>(sessions);
    dependencies.registerSingleton<AuthRepository>(_RuntimeAuth());
    dependencies.registerSingleton<ServerRepository>(servers);
    dependencies.registerSingleton<MediaServerClientFactory>(clients);
    dependencies.registerSingleton<MediaServerClient>(_WrappedClient(client));
    dependencies.registerSingleton<PlaybackManager>(manager);
    dependencies.registerSingleton<AetherBackend>(backend);
    dependencies.registerSingleton<ThemeMusicService>(theme);
    final entry = await ensureMoonfinEmbyViewEntry();
    expect(entry.failure, isNull);
    expect(installedEmbyViewEntry, same(entry));
    expect(entry.services.data, isA<EmbyMediaData>());
    expect(entry.services.immersion, isA<MacImmersionPlayback>());
    expect(entry.services.idle, isNotNull);
    expect(entry.services.accounts, isA<MoonfinEmbyViewAccounts>());
    expect(entry.services.accounts.snapshot.phase, ev.AccountPhase.signedIn);

    // W4.2 Mac composition wires idle entry to immersion.stop().
    final idle = entry.services.idle!;
    idle.activity();
    final stopsBeforeIdle = theme.stops;
    final idleReached = idle.changes.firstWhere((s) => s.isIdle);
    await entry.services.preferences.update(
      entry.services.preferences.current.copyWith(
        screensaverEnabled: true,
        screensaverDelay: const Duration(milliseconds: 30),
      ),
    );
    await idleReached;
    await pumpEventQueue();
    expect(idle.snapshot.isIdle, isTrue);
    expect(theme.stops, greaterThan(stopsBeforeIdle));
    idle.activity();
    expect(idle.snapshot.isIdle, isFalse);
    await entry.services.preferences.update(
      entry.services.preferences.current.copyWith(
        screensaverDelay: const Duration(minutes: 5),
      ),
    );
    final playback = entry.services.playback as MoonfinPlaybackAdapter;
    expect(playback.prefetch115, isFalse);
    expect(playback.autoNext, isFalse);
    expect(playback.sessionCacheByteBudget, 1048576);
    final preferences = entry.services.preferences;
    await preferences.reorderZones(['series-one']);
    expect(preferences.current.zones.map((z) => z.id), [
      'series-one',
      'movie-one',
    ]);
    await preferences.update(
      const ev.LocalPreferences(
        preResolve115: false,
        autoPlayNext: false,
        readAheadBytes: 512 * 1024 * 1024,
      ),
    );
    expect(playback.sessionCacheByteBudget, 512 * 1024 * 1024);
    await preferences.update(
      const ev.LocalPreferences(
        preResolve115: false,
        autoPlayNext: false,
        readAheadBytes: 1048576,
      ),
    );
    expect(playback.sessionCacheByteBudget, 1048576);
    await preferences.saveZone(
      const ev.ZonePreference(
        id: 'custom',
        name: 'Custom',
        iconKey: 'film',
        colorSlot: 0,
        rule: ev.ZoneRule.technology(ev.TechFilter.uhd4k),
      ),
    );
    expect(preferences.current.zones.map((z) => z.id), [
      'movie-one',
      'series-one',
      'custom',
    ]);
    final oldData = entry.services.data!;
    final switching = entry.services.accounts.switchTo('server/two');
    await pumpEventQueue();
    expect(entry.services.data, isNull);
    expect(manager.stops, 1);
    expect(manager.drains, 1);
    expect(client.userId, 'one');
    manager.stopped.complete();
    await pumpEventQueue();
    expect(client.userId, 'one');
    manager.reported.complete();
    await pumpEventQueue();
    expect(client.userId, 'one');
    manager.drained.complete();
    await switching;
    await pumpEventQueue();
    expect(client.userId, 'two');
    expect(entry.services.data, isNot(same(oldData)));
    await preferences.resetZones();
    expect(preferences.current.zones.map((z) => z.id), [
      'movie-two',
      'series-two',
    ]);
    final legacyData = entry.services.data!;
    final previousThemeStops = theme.stops;
    sessions.emitState(SessionState.switching);
    // The state event invalidates synchronously, before deferred drain completes.
    expect(entry.services.data, isNull);
    expect(theme.stops, greaterThan(previousThemeStops));
    await expectLater(
      legacyData.home(seriesSort: ev.ShelfSort.added),
      throwsA(isA<ev.EmbyViewFailure>()),
    );
    sessions.emitState(SessionState.ready);
    await pumpEventQueue();
    expect(entry.services.data, isNotNull);
    await expectLater(
      oldData.home(seriesSort: ev.ShelfSort.added),
      throwsA(isA<ev.EmbyViewFailure>()),
    );
    await dependencies.reset();
    expect(installedEmbyViewEntry, isNull);
    expect(backend.events.hasListener, isFalse);
    await sessions.events.close();
    await backend.events.close();
    manager.state.dispose();
    clients.disposeAll();
    client.dispose();
    messenger.setMockMethodCallHandler(
      const MethodChannel('moonfin/appletv_theme_music_events'),
      null,
    );
  });

  test('embyViewWallRoute and evWallDestinationFromUri round-trip GenreWallScope and StudioWallScope', () {
    const genreQuery = (
      scope: ev.WallScope.genre('g-scifi', name: '科幻'),
      sort: ev.WallSort.score,
      sortOrder: ev.WallSortOrder.ascending,
      watched: ev.WatchFilter.unplayed,
      genreId: null,
      years: ev.YearRange(from: 2010, to: 2024),
      technology: ev.TechFilter.uhd4k,
    );
    final genreUrl = embyViewWallRoute(genreQuery, title: '科幻');
    final parsedGenre = evWallDestinationFromUri(Uri.parse(genreUrl));
    expect(parsedGenre.query.scope, isA<ev.GenreWallScope>());
    expect((parsedGenre.query.scope as ev.GenreWallScope).genreId, 'g-scifi');
    expect((parsedGenre.query.scope as ev.GenreWallScope).name, '科幻');
    expect(parsedGenre.query.sort, ev.WallSort.score);
    expect(parsedGenre.query.effectiveSortOrder, ev.WallSortOrder.ascending);
    expect(parsedGenre.query.watched, ev.WatchFilter.unplayed);
    expect(parsedGenre.query.years?.from, 2010);
    expect(parsedGenre.query.years?.to, 2024);
    expect(parsedGenre.query.technology, ev.TechFilter.uhd4k);
    expect(parsedGenre.title, '科幻');

    const studioQuery = (
      scope: ev.WallScope.studio('s-wb', name: 'Warner Bros.'),
      sort: ev.WallSort.title,
      sortOrder: null,
      watched: ev.WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    );
    final studioUrl = embyViewWallRoute(studioQuery, title: 'Warner Bros.');
    final parsedStudio = evWallDestinationFromUri(Uri.parse(studioUrl));
    expect(parsedStudio.query.scope, isA<ev.StudioWallScope>());
    expect((parsedStudio.query.scope as ev.StudioWallScope).studioId, 's-wb');
    expect((parsedStudio.query.scope as ev.StudioWallScope).name, 'Warner Bros.');
    expect(parsedStudio.title, 'Warner Bros.');

    // Shorthand query params (`studio=...`, `genreId=...`) and `extra` precedence also work.
    final shorthandStudio = evWallDestinationFromUri(Uri.parse('/embyview/wall?studio=s-a24&title=A24'));
    expect(shorthandStudio.query.scope, isA<ev.StudioWallScope>());
    expect((shorthandStudio.query.scope as ev.StudioWallScope).studioId, 's-a24');
    expect(shorthandStudio.title, 'A24');

    final fromExtra = evWallDestinationFromUri(
      Uri.parse('/embyview/wall?zone=ignored'),
      extra: parsedGenre,
    );
    expect(fromExtra, equals(parsedGenre));
  });

  testWidgets('Stage 4 detail page opens genre/studio poster wall and preserves back stack', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final openedQueries = <ev.WallQuery>[];
    final movieCard = const ev.MediaCard(
      id: 'm1',
      kind: ev.MediaKind.movie,
      title: '沙丘',
      year: 2021,
      score: 8.6,
    );
    final data = _DetailWallData(
      detailValue: ev.MediaDetail(
        card: movieCard,
        genreRefs: const [ev.NamedRef(id: 'g-scifi', name: '科幻')],
        studioRefs: const [ev.NamedRef(id: 's-leg', name: 'Legendary Pictures')],
      ),
      wallItems: [movieCard],
      onOpenWall: openedQueries.add,
    );
    final accounts = _Stage4Accounts();
    final prefs = _Stage4Prefs();
    final immersion = _Stage4Immersion();
    final services = ev.EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      sessionId: 'entry-wall-sess',
      data: data,
      playback: _Stage4Playback(),
      immersion: immersion,
    );
    addTearDown(() async {
      await accounts.close();
      await prefs.close();
      await immersion.close();
    });

    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
    }

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF09090B),
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(settings: settings, pageBuilder: (ctx, _, _) => builder(ctx)),
        home: buildStageFourTestShell(services: services, initialDetailId: 'm1'),
      ),
    );
    await settle();

    // Tap genre chip -> opens EvWallPage titled '科幻'.
    await tester.ensureVisible(find.byKey(const Key('ev_detail_genre_g-scifi')));
    await settle();
    await tester.tap(find.byKey(const Key('ev_detail_genre_g-scifi')));
    await settle();

    expect(find.byType(EvWallPage), findsOneWidget);
    expect(find.text('科幻'), findsOneWidget);
    expect(openedQueries.last.scope, isA<ev.GenreWallScope>());
    expect((openedQueries.last.scope as ev.GenreWallScope).genreId, 'g-scifi');

    // Back returns to EvDetailPage.
    await tester.tap(find.byKey(const Key('ev_topbar_back')));
    await settle();
    expect(find.byKey(const Key('ev_detail_page')), findsOneWidget);

    // Tap studio chip -> opens EvWallPage titled 'Legendary Pictures'.
    await tester.ensureVisible(find.byKey(const Key('ev_detail_studio_s-leg')));
    await settle();
    await tester.tap(find.byKey(const Key('ev_detail_studio_s-leg')));
    await settle();

    expect(find.byType(EvWallPage), findsOneWidget);
    expect(find.text('Legendary Pictures'), findsOneWidget);
    expect(openedQueries.last.scope, isA<ev.StudioWallScope>());
    expect((openedQueries.last.scope as ev.StudioWallScope).studioId, 's-leg');

    // Back returns to EvDetailPage again.
    await tester.tap(find.byKey(const Key('ev_topbar_back')));
    await settle();
    expect(find.byKey(const Key('ev_detail_page')), findsOneWidget);
  });

  testWidgets('TV host wires EvMenuChannel EvMenuAction.back to unwind routes and modals, unregisters on dispose', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final accounts = _Accounts(_signedIn('u1'));
    final data = _TvData();
    final services = ev.EmbyViewServices(
      preferences: _Preferences(),
      accounts: accounts,
      sessionId: 'sess-tv-back',
      data: data,
      immersion: _Immersion(),
    );

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => embyViewTvRegistration.tvHome!(context, services)),
    ));
    await tester.pumpAndSettle();
    expect(EvMenuChannel.instance.hasHandler, isTrue);
    expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);

    // Open Detail via OK on focused resume card -> dispatch EvMenuAction.back -> returns to Home.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_page')), findsOneWidget);

    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);

    // Unhandled menu actions return false; root Home back returns false without exiting.
    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.commandPalette), isFalse);
    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isFalse);
    expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);

    // Unmount unregisters EvMenuChannel handler.
    await tester.pumpWidget(const SizedBox.shrink());
    expect(EvMenuChannel.instance.hasHandler, isFalse);
  });

  testWidgets('TV login host wires EvMenuChannel EvMenuAction.back across pass -> users -> server, cert/fail -> server, and absorbs root back', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final accounts = _Accounts(const ev.AccountSnapshot(phase: ev.AccountPhase.signedOut));
    final services = ev.EmbyViewServices(preferences: _Preferences(), accounts: accounts);
    final backend = _FakeTvLoginBackend();

    await tester.pumpWidget(MaterialApp(
      home: EmbyViewTvLoginHost(
        services: services,
        backend: backend,
        initialStep: EvLoginStep.users,
      ),
    ));
    await tester.pumpAndSettle();
    expect(EvMenuChannel.instance.hasHandler, isTrue);
    expect(find.byKey(const Key('ev_tv_login_users_title')), findsOneWidget);

    // Select passworded user -> pass step.
    await tester.tap(find.byKey(const Key('ev_tv_login_user_u_alice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_pass_card')), findsOneWidget);

    // Back: pass -> users -> server -> root absorbs (returns true, stays on server).
    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_users_grid')), findsOneWidget);

    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_server_card')), findsOneWidget);

    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_server_card')), findsOneWidget);

    // Connect with cert challenge -> Back returns to server.
    backend.nextResult = const EvServerConnectUntrustedCert(EvCertChallenge(
      address: 'https://nas.local:8920',
      host: 'nas.local',
      fingerprint: 'AA:11:BB:22',
    ));
    await tester.tap(find.byKey(const Key('ev_tv_login_discovered_s1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_cert_box')), findsOneWidget);

    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_cert_box')), findsNothing);
    expect(find.byKey(const Key('ev_tv_login_server_card')), findsOneWidget);

    // Connect with failure -> Back returns to server.
    backend.nextResult = const EvServerConnectFailure(
      EvConnectFailure(address: 'https://nas.local:8920', reason: '连接超时'),
    );
    await tester.tap(find.byKey(const Key('ev_tv_login_discovered_s1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_fail_box')), findsOneWidget);

    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_fail_box')), findsNothing);
    expect(find.byKey(const Key('ev_tv_login_server_card')), findsOneWidget);

    // Dispose unregisters handler; registration.tvLogin also registers handler.
    await tester.pumpWidget(const SizedBox.shrink());
    expect(EvMenuChannel.instance.hasHandler, isFalse);

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => embyViewTvRegistration.tvLogin!(context, services, initialStep: EvLoginStep.server)),
    ));
    await tester.pumpAndSettle();
    expect(EvMenuChannel.instance.hasHandler, isTrue);
    expect(EvMenuChannel.instance.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(EvMenuChannel.instance.hasHandler, isFalse);
  });

  test('TV identity stays Android-only and Windows selects the shared registration', () {
    for (final android in [true, false]) {
      for (final tv in [true, false]) {
        for (final flavor in ['embyview', 'moonfin', null]) {
          expect(
            isEmbyViewTvDevice(isAndroid: android, isTV: tv, flavor: flavor),
            android && tv && flavor == 'embyview',
          );
          expect(
            resolveEmbyViewRegistration(
              isAndroid: false, isTV: tv, flavor: flavor, isWindows: true,
            ),
            same(embyViewRegistration),
          );
        }
      }
    }
  });

  test('EmbyViewServices.host survives before sign-in, switching, release, close, and QA wrapping', () async {
    addTearDown(EvTvQa.resetForTest);
    final accounts = _Accounts(const ev.AccountSnapshot(phase: ev.AccountPhase.signedOut));
    final host = _FakeHost(
      const ev.EmbyViewHostSnapshot(
        launcherName: 'SOFALUD',
        exitsToLauncher: true,
        gamepadPrimary: true,
        gamepadProfile: ev.EvGamepadProfile.ds5,
        gamepadConnected: true,
      ),
    );
    final subtitles = _Subtitles();
    final registration = EmbyViewRegistration()
      ..stageTwoSubtitles = ((_) => subtitles);
    final entry = EmbyViewEntry(
      preferences: _Preferences(),
      accounts: accounts,
      host: host,
      registration: registration,
      createSession: (account) => _session(account.current!.id),
    );

    // Before sign-in
    expect(entry.services.host, same(host));
    await entry.ready;
    expect(entry.services.host, same(host));

    // Signed in
    accounts.emit(_signedIn('a'));
    await pumpEventQueue();
    expect(entry.services.signedIn, isTrue);
    expect(entry.services.host, same(host));

    // Account switch
    accounts.emit(const ev.AccountSnapshot(phase: ev.AccountPhase.switching));
    expect(entry.services.host, same(host));
    accounts.emit(_signedIn('b'));
    await pumpEventQueue();
    expect(entry.services.host, same(host));

    // Release & close
    await entry.releaseCurrentSession();
    expect(entry.services.host, same(host));
    await entry.close();
    expect(entry.services.host, same(host));
    entry.dispose();
    await accounts.controller.close();
  });

  testWidgets('TV host and tvPlayer preserve services.host even under EvTvQa wrapping', (tester) async {
    addTearDown(EvTvQa.resetForTest);
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final host = _FakeHost(
      const ev.EmbyViewHostSnapshot(
        launcherName: 'SOFALUD',
        exitsToLauncher: true,
        gamepadPrimary: true,
      ),
    );
    final accounts = _Accounts(_signedIn('a'));
    final data = _TvData();
    final playback = _TvPlayback();
    final subtitles = _Subtitles();
    final services = ev.EmbyViewServices(
      preferences: _Preferences(),
      accounts: accounts,
      sessionId: 'session-a',
      data: data,
      playback: playback,
      immersion: _Immersion(),
      subtitles: subtitles,
      host: host,
    );

    // Activate a visualOnly QA run with theme override so EvTvQa.servicesFor wraps services.
    final visualCaseId = EvTvQa.cases.entries.firstWhere((e) => e.value.visualOnly).key;
    EvTvQa.startLaunch(EvTvQaLaunch(caseId: visualCaseId, theme: ev.ThemeMode.paper));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => embyViewTvRegistration.tvPlayer!(
            context,
            _TvSession(const ev.PlayTarget(itemId: 'm1', startAt: Duration.zero)),
          ),
        ),
      ),
    );
    // Verify tvPlayer with EvTvScope preserves host after _TvQaUnwrapSubtitles.
    ev.EmbyViewServices? capturedPlayerServices;
    await tester.pumpWidget(
      MaterialApp(
        home: EvTvScope(
          services: services,
          nav: EvTvNavController(),
          holdScroll: EvTvHoldScrollController(),
          requestTopBarFocus: () {},
          reportActivity: () {},
          child: Builder(
            builder: (context) {
              final widget = embyViewTvRegistration.tvPlayer!(
                context,
                _TvSession(const ev.PlayTarget(itemId: 'm1', startAt: Duration.zero)),
              ) as EvTvQaPlayerHost;
              capturedPlayerServices = widget.services;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(capturedPlayerServices?.host, same(host));
    await accounts.controller.close();
  });

  test('parseEmbyViewLaunchArgs and WindowsEmbyViewHost handle initial, relaunch, and exit order', () async {
    final parsed1 = parseEmbyViewLaunchArgs([
      r'C:\Users\me\EmbyView.exe',
      '--launcher=SOFALUD',
      '--tv-qa=case=home&theme=paper&fake=1',
    ]);
    expect(parsed1.launcherName, 'SOFALUD');

    final parsed2 = parseEmbyViewLaunchArgs([
      '--launcher',
      'BigPicture',
      'embyview://tv-qa?case=detail&item=42',
    ]);
    expect(parsed2.launcherName, 'BigPicture');

    final parsed3 = parseEmbyViewLaunchArgs([
      '--launcher=',
      'moonfin://tv-qa?case=search',
    ]);
    expect(parsed3.launcherName, isNull);

    const channel = MethodChannel('embyview/windows_host_test');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final methodCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methodCalls.add(call);
      if (call.method == 'getLaunchArgs') {
        return <String>['--launcher=SOFALUD', '--tv-qa=case=home'];
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    EvTvQa.resetForTest();
    addTearDown(EvTvQa.resetForTest);
    final exitOrder = <String>[];

    final host = WindowsEmbyViewHost(
      channel: channel,
      bridgeFactory: (onInput) => DesktopGamepadBridge(
        events: const Stream.empty(),
        connectionEvents: const Stream.empty(),
        listGamepads: () async => const [],
        onGamepadInput: onInput,
      ),
      closeActivePlayer: () async => exitOrder.add('player'),
      closeEntry: () async => exitOrder.add('entry'),
      prepareForExit: () async => exitOrder.add('prepareForExit'),
      exitStepTimeout: const Duration(milliseconds: 200),
    );

    final snapshots = <ev.EmbyViewHostSnapshot>[];
    final subscription = host.changes.listen(snapshots.add);
    addTearDown(subscription.cancel);
    expect(host.exitsToLauncher, isFalse);
    host.start();
    await host.initialLaunchArgsReady;
    await Future<void>.delayed(Duration.zero);

    expect(snapshots.any((s) => s.launcherName == 'SOFALUD' && s.exitsToLauncher), isTrue);
    expect(host.exitsToLauncher, isTrue);
    expect(host.gamepadPrimary, isTrue);
    expect(host.launcherName, 'SOFALUD');
    expect(host.gamepadProfile, ev.EvGamepadProfile.ds5);
    expect(EvTvQa.current.value, isNull);

    // Secondary launches update identity without running legacy QA or navigating.
    final codec = const StandardMethodCodec();
    await messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(const MethodCall('onLaunchArgs', <String>['--launcher=Standalone'])),
      (_) {},
    );
    expect(host.launcherName, 'Standalone');
    expect(host.gamepadProfile, ev.EvGamepadProfile.xbox);
    expect(EvTvQa.current.value, isNull);
    host.applyLaunchArgs(['embyview://tv-qa?case=detail&item=42'], isRelaunch: true);
    await Future<void>.delayed(Duration.zero);
    expect(host.launcherName, isNull);
    expect(host.exitsToLauncher, isFalse);
    expect(snapshots.last.exitsToLauncher, isFalse);
    expect(EvTvQa.current.value, isNull);

    // Graceful exit order: player -> entry -> prepareForExit -> exitProcess({'code': 0}).
    await host.exit();
    expect(exitOrder, ['player', 'entry', 'prepareForExit']);
    final exitCall = methodCalls.where((c) => c.method == 'exitProcess').single;
    expect(exitCall.arguments, {'code': 0});
  });

  testWidgets('EmbyViewAutoHideCursor starts hidden, reveals on mouse move, hides after 3s or gamepad input', (tester) async {
    final gamepadInputs = StreamController<void>.broadcast();
    addTearDown(gamepadInputs.close);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: EmbyViewAutoHideCursor(
          gamepadInputEvents: gamepadInputs.stream,
          child: const SizedBox(width: 400, height: 400),
        ),
      ),
    );

    MouseCursor currentCursor() =>
        tester.widget<MouseRegion>(find.byType(MouseRegion)).cursor;

    // Starts hidden.
    expect(currentCursor(), SystemMouseCursors.none);

    // Mouse hover reveals cursor.
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(100, 100));
    await gesture.moveTo(const Offset(120, 120));
    await tester.pump();
    expect(currentCursor(), SystemMouseCursors.basic);

    // Still visible before 3 seconds.
    await tester.pump(const Duration(seconds: 2, milliseconds: 900));
    expect(currentCursor(), SystemMouseCursors.basic);

    // Hidden after 3 seconds idle.
    await tester.pump(const Duration(milliseconds: 200));
    expect(currentCursor(), SystemMouseCursors.none);

    // Reveal again, then gamepad input hides immediately.
    await gesture.moveTo(const Offset(140, 140));
    await tester.pump();
    expect(currentCursor(), SystemMouseCursors.basic);

    gamepadInputs.add(null);
    await tester.pump();
    await tester.pump();
    expect(currentCursor(), SystemMouseCursors.none);

    await gesture.removePointer();
  });

  testWidgets('EmbyViewTvLoginHost shows double-back exit capsule on root step when exitsToLauncher is true', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final host = _FakeHost(
      const ev.EmbyViewHostSnapshot(
        launcherName: 'SOFALUD',
        exitsToLauncher: true,
        gamepadPrimary: true,
        gamepadProfile: ev.EvGamepadProfile.ds5,
      ),
    );
    addTearDown(host.close);
    final accounts = _Accounts(const ev.AccountSnapshot(phase: ev.AccountPhase.signedOut));
    addTearDown(accounts.controller.close);
    final services = ev.EmbyViewServices(
      preferences: _Preferences(),
      accounts: accounts,
      host: host,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EmbyViewTvLoginHost(
          services: services,
          backend: _FakeTvLoginBackend(),
          initialStep: EvLoginStep.server,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EvTvBackConfirmCapsule), findsNothing);
    expect(host.exitCalls, 0);

    // First gamepad B press shows capsule without exiting.
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pump();
    expect(find.byType(EvTvBackConfirmCapsule), findsOneWidget);
    expect(find.text('返回 SOFALUD'), findsOneWidget);
    expect(host.exitCalls, 0);

    // Host change updates capsule profile/launcher live.
    host.emit(
      const ev.EmbyViewHostSnapshot(
        launcherName: 'BigPicture',
        exitsToLauncher: true,
        gamepadPrimary: true,
        gamepadProfile: ev.EvGamepadProfile.xbox,
      ),
    );
    await tester.pump();
    expect(find.text('返回 BigPicture'), findsOneWidget);

    // Pressing any non-back key dismisses the capsule.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.byType(EvTvBackConfirmCapsule), findsNothing);
    expect(host.exitCalls, 0);

    // First Escape press shows capsule; after 3s timeout it auto-dismisses.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(EvTvBackConfirmCapsule), findsOneWidget);
    await tester.pump(const Duration(seconds: 3, milliseconds: 50));
    expect(find.byType(EvTvBackConfirmCapsule), findsNothing);
    expect(host.exitCalls, 0);

    // Second back press within 3s dismisses capsule and calls host.exit().
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(EvTvBackConfirmCapsule), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pump();
    expect(find.byType(EvTvBackConfirmCapsule), findsNothing);
    expect(host.exitCalls, 1);
  });

  testWidgets('EmbyViewTvLoginHost does not show exit capsule when exitsToLauncher is false', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final host = _FakeHost(
      const ev.EmbyViewHostSnapshot(
        exitsToLauncher: false,
        gamepadPrimary: false,
      ),
    );
    addTearDown(host.close);
    final accounts = _Accounts(const ev.AccountSnapshot(phase: ev.AccountPhase.signedOut));
    addTearDown(accounts.controller.close);
    final services = ev.EmbyViewServices(
      preferences: _Preferences(),
      accounts: accounts,
      host: host,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EmbyViewTvLoginHost(
          services: services,
          backend: _FakeTvLoginBackend(),
          initialStep: EvLoginStep.server,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(find.byType(EvTvBackConfirmCapsule), findsNothing);
    expect(host.exitCalls, 0);
  });
}

class _FakeHost implements ev.EmbyViewHost {
  _FakeHost(this._snapshot);

  ev.EmbyViewHostSnapshot _snapshot;
  final _changes = StreamController<ev.EmbyViewHostSnapshot>.broadcast(sync: true);
  int exitCalls = 0;

  void emit(ev.EmbyViewHostSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  Future<void> close() => _changes.close();

  @override
  ev.EmbyViewHostSnapshot get snapshot => _snapshot;

  @override
  Stream<ev.EmbyViewHostSnapshot> get changes => _changes.stream;

  @override
  String? get launcherName => _snapshot.launcherName;

  @override
  bool get exitsToLauncher => _snapshot.exitsToLauncher;

  @override
  bool get gamepadPrimary => _snapshot.gamepadPrimary;

  @override
  ev.EvGamepadProfile get gamepadProfile => _snapshot.gamepadProfile;

  @override
  bool get gamepadConnected => _snapshot.gamepadConnected;

  @override
  Future<void> exit() async {
    exitCalls++;
  }
}

class _FakeTvLoginBackend implements EvLoginBackend {
  EvServerConnectResult nextResult = const EvServerConnectFailure(
    EvConnectFailure(address: 'http://192.0.2.20:8096', reason: 'error'),
  );
  static const _server = EvConnectedServer(id: 's1', name: 'Home NAS', address: 'http://192.0.2.20:8096');
  static const _users = [EvLoginUser(id: 'u_alice', name: 'Alice', hasPassword: true)];

  @override
  Future<void> saveServerAddresses(
    EvConnectedServer server,
    List<String> addresses, {
    ev.EmbyViewPreferences? preferences,
  }) async {}

  @override
  Stream<List<EvDiscoveredServer>> discoverServers() => Stream.value(const [
    EvDiscoveredServer(id: 's1', name: 'Home NAS', address: 'http://192.0.2.20:8096'),
  ]);

  @override
  Future<EvConnectedServer?> loadSavedServer({String? serverId, bool preferActive = false}) async => _server;

  @override
  Future<List<EvLoginUser>> loadUsers(EvConnectedServer server) async => _users;

  @override
  Future<EvServerConnectResult> connectServer(String rawAddress) async => nextResult;

  @override
  Future<EvServerConnectResult> trustCertificateAndConnect(EvCertChallenge challenge) async => nextResult;

  @override
  Future<void> signInWithUser({required EvConnectedServer server, required EvLoginUser user, String? password, bool rememberPassword = true}) async {}

  @override
  Future<void> signInManually({required EvConnectedServer server, required String username, required String password, bool rememberPassword = true}) async {}
}

class _Stage4Accounts implements ev.EmbyViewAccounts {
  final _changes = StreamController<ev.AccountSnapshot>.broadcast();
  final _notices = StreamController<ev.ConnectionNoticeEvent>.broadcast();
  @override
  final ev.AccountSnapshot snapshot = const ev.AccountSnapshot(
    phase: ev.AccountPhase.signedIn,
    current: ev.AccountProfile(id: 'u1', displayName: 'User'),
    profiles: [ev.AccountProfile(id: 'u1', displayName: 'User')],
    sessionId: 'entry-wall-sess',
  );
  @override Stream<ev.AccountSnapshot> get changes => _changes.stream;
  @override Stream<ev.ConnectionNoticeEvent> get connectionNotices => _notices.stream;
  Future<void> close() async {
    await _changes.close();
    await _notices.close();
  }
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Stage4Prefs implements ev.EmbyViewPreferences {
  final _changes = StreamController<ev.LocalPreferences>.broadcast();
  @override
  ev.LocalPreferences get current => const ev.LocalPreferences(detailTrailerDelay: null, themeMusic: false);
  @override Stream<ev.LocalPreferences> get changes => _changes.stream;
  Future<void> close() => _changes.close();
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Stage4Immersion implements ev.ImmersionPlayback {
  final _changes = StreamController<ev.ImmersionSnapshot>.broadcast();
  @override ev.ImmersionSnapshot get snapshot => const ev.ImmersionSnapshot();
  @override Stream<ev.ImmersionSnapshot> get changes => _changes.stream;
  @override Widget videoSurface({Key? key}) => const SizedBox.shrink();
  @override Future<void> showMutedVideo(ev.PreviewRef? video) async {}
  @override Future<void> playTheme(ev.PreviewRef? song) async {}
  @override Future<void> setThemeMuted(bool muted) async {}
  @override Future<void> stop() async {}
  Future<void> close() => _changes.close();
}

class _Stage4Playback implements ev.EmbyViewPlayback {
  @override Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SimpleWallListing implements ev.WallListing {
  _SimpleWallListing(this.items);
  final List<ev.MediaCard> items;
  @override ev.WallInfo get info => ev.WallInfo(total: items.length);
  @override
  Future<ev.Page<ev.MediaCard>> page({required int offset, required int limit}) async =>
      ev.Page(items: offset == 0 ? items : const [], total: items.length);
}

class _DetailWallData implements ev.EmbyViewData {
  _DetailWallData({required this.detailValue, required this.wallItems, required this.onOpenWall});
  final ev.MediaDetail detailValue;
  final List<ev.MediaCard> wallItems;
  final void Function(ev.WallQuery) onOpenWall;
  @override Future<List<ev.ZoneTile>> zones() async => const [];
  @override Future<ev.MediaDetail> detail(String itemId) async => detailValue;
  @override Future<List<ev.PersonCredit>> people(String itemId) async => const [];
  @override Future<List<ev.MediaCard>> similar(String itemId, {int limit = 16}) async => const [];
  @override Future<ev.ThemeMedia> themeMedia(String itemId) async => const ev.ThemeMedia();
  @override Future<ev.MediaQuality?> quality(String itemId) async => detailValue.card.quality;
  @override Future<ev.WallListing> openWall(ev.WallQuery query) async {
    onOpenWall(query);
    return _SimpleWallListing(wallItems);
  }
  @override Future<ev.WallFacets> wallFacets(ev.WallQuery query) async => const ev.WallFacets();
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
