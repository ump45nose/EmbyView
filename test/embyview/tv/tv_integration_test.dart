import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/prefs/account_idle.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';
import 'package:moonfin/embyview/ui/tv/qa/qa.dart';

import 'tv_test_helpers.dart';

MediaCard _card(
  String id,
  String title, {
  MediaKind kind = MediaKind.movie,
  int year = 2024,
  String? overview,
}) {
  final ref = SpyArtworkRef(id);
  final plan = ArtworkPlan(
    layers: [ArtworkLayer(source: ref, fit: ArtworkFit.cover)],
    fallbackTitle: title,
  );
  return MediaCard(
    id: id,
    kind: kind,
    title: title,
    year: year,
    overview: overview ?? '$title 的剧情简介',
    duration: const Duration(minutes: 120),
    art: CardArtwork(
      landscape: plan,
      poster: plan,
      stage: plan,
      backdrops: [ref],
      logo: SpyArtworkRef('${id}_logo'),
    ),
  );
}

class _IntAccounts extends Fake implements EmbyViewAccounts {
  _IntAccounts(this._snapshot);

  AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast(sync: true);
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast(sync: true);
  int signOutCalls = 0;
  Completer<void>? switchGate;

  @override
  AccountSnapshot get snapshot => _snapshot;

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;

  void emit(AccountSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    emit(
      AccountSnapshot(
        phase: AccountPhase.signedOut,
        profiles: _snapshot.profiles,
        serverName: _snapshot.serverName,
        serverAddress: _snapshot.serverAddress,
      ),
    );
  }

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    final target = _snapshot.profiles.firstWhere((p) => p.id == profileId);
    emit(AccountSnapshot(phase: AccountPhase.switching, profiles: _snapshot.profiles));
    final gate = switchGate;
    if (gate != null) await gate.future;
    emit(
      AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: target,
        profiles: _snapshot.profiles,
        serverName: _snapshot.serverName,
        serverAddress: _snapshot.serverAddress,
        connection: ConnectionState.connected,
        sessionId: 'sess_$profileId',
      ),
    );
  }

  @override
  Future<void> restore() async {}

  Future<void> close() async {
    await _changes.close();
    await _notices.close();
  }
}

class _IntPreferences extends FakeTvPreferences {
  _IntPreferences();

  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {};

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => current.mediaFolder;
}

class _IntIdle extends Fake implements AccountIdleService {
  IdleSnapshot _snapshot = const IdleSnapshot();
  final _changes = StreamController<IdleSnapshot>.broadcast(sync: true);
  final Set<IdleBlock> _blockers = {};
  int activityCount = 0;

  @override
  bool get enabled => true;

  @override
  Duration get timeout => const Duration(minutes: 5);

  @override
  IdleSnapshot get snapshot => _snapshot;

  @override
  Stream<IdleSnapshot> get changes => _changes.stream;

  @override
  void activity() {
    activityCount++;
    if (_snapshot.isIdle) {
      _snapshot = IdleSnapshot(isIdle: false, blockers: Set.of(_blockers));
      _changes.add(_snapshot);
    }
  }

  @override
  void setBlocked(IdleBlock block, bool blocked) {
    blocked ? _blockers.add(block) : _blockers.remove(block);
    _snapshot = IdleSnapshot(
      isIdle: _blockers.isEmpty ? _snapshot.isIdle : false,
      blockers: Set.of(_blockers),
    );
    _changes.add(_snapshot);
  }

  void triggerIdle() {
    if (_blockers.isNotEmpty) return;
    _snapshot = const IdleSnapshot(isIdle: true);
    _changes.add(_snapshot);
  }

  @override
  void reset() {}

  @override
  Future<void> close() => _changes.close();
}

class _IntImmersion extends FakeTvImmersion {
  final _changes = StreamController<ImmersionSnapshot>.broadcast(sync: true);
  final ImmersionSnapshot _snapshot = const ImmersionSnapshot();

  @override
  ImmersionSnapshot get snapshot => _snapshot;

  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;

  @override
  Future<void> playTheme(PreviewRef? song) async {}

  @override
  Future<void> setThemeMuted(bool muted) async {}

  Future<void> close() => _changes.close();
}

class _IntWallListing implements WallListing {
  _IntWallListing(this._items) : info = WallInfo(total: _items.length);

  final List<MediaCard> _items;

  @override
  final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    if (offset >= _items.length) {
      return Page(items: const [], total: _items.length);
    }
    final end = (offset + limit).clamp(0, _items.length);
    return Page(
      items: _items.sublist(offset, end),
      total: _items.length,
      nextOffset: end < _items.length ? end : null,
    );
  }
}

class _IntData extends Fake implements EmbyViewData {
  _IntData({
    required this.userId,
    required this.zoneList,
    required this.resumeCard,
    required this.movies,
  });

  final String userId;
  final List<ZoneTile> zoneList;
  final ResumeCard resumeCard;
  final List<MediaCard> movies;
  int homeCalls = 0;

  @override
  Future<List<ZoneTile>> zones() async => zoneList;

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async {
    homeCalls++;
    return HomeData(
      zones: zoneList,
      continueWatching: [resumeCard],
      recentMovies: HomeShelf(
        id: 'recent_movies_$userId',
        title: '最近添加 · 电影',
        items: movies,
        total: movies.length,
      ),
    );
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();

  @override
  Future<WallListing> openWall(WallQuery query) async => _IntWallListing(movies);

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();

  @override
  Future<MediaDetail> detail(String itemId) async {
    final card = [resumeCard.card, ...movies]
            .where((c) => c.id == itemId)
            .firstOrNull ??
        _card(itemId, '影片 $itemId');
    return MediaDetail(card: card);
  }

  @override
  Future<MediaQuality?> quality(String itemId) async => null;

  @override
  Future<List<PersonCredit>> people(String itemId) async => const [];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 12}) async => const [];

  @override
  Future<CollectionDetail> collection(String collectionId) async =>
      CollectionDetail(
        card: _card(collectionId, '经典合集', kind: MediaKind.collection),
        rawName: '经典合集',
        items: [CollectionItem(card: movies.first)],
      );

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async => PersonDetail(
    id: personId,
    name: name ?? '丹尼斯·维伦纽瓦',
    primaryRole: roleHint ?? '导演',
    works: [PersonWork(card: movies.first, role: PersonWorkRole.director)],
  );

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async =>
      const SearchLanding(recentTerms: ['沙丘']);

  @override
  Future<SearchResults> search(
    String query, {
    String? zoneId,
    int offset = 0,
    int limit = 24,
  }) async => SearchResults(
    bestMatch: movies.first,
    groups: [
      SearchGroup(libraryId: 'movies', name: '电影', items: movies, total: movies.length),
    ],
    total: movies.length,
  );
}

class _IntSession extends Fake implements PlaybackSession {
  _IntSession(this.target);

  final PlayTarget target;
  int closes = 0;

  @override
  PlaybackSnapshot get snapshot => PlaybackSnapshot(
    generation: 1,
    target: target,
    position: target.startAt ?? Duration.zero,
  );

  @override
  Stream<PlaybackSnapshot> get changes => const Stream.empty();

  @override
  Widget videoSurface({Key? key}) => const SizedBox(key: Key('tv_video_surface'));

  @override
  Future<void> close() async {
    closes++;
  }
}

class _IntPlayback extends Fake implements EmbyViewPlayback {
  _IntPlayback({this.sessionFactory});

  final PlaybackSession Function(PlayTarget target)? sessionFactory;
  PlayTarget? opened;
  _IntSession? session;
  PlaybackSession? lastSession;

  @override
  PlaybackSession open(PlayTarget target) {
    opened = target;
    final custom = sessionFactory?.call(target);
    if (custom != null) {
      lastSession = custom;
      return custom;
    }
    final created = _IntSession(target);
    session = created;
    lastSession = created;
    return created;
  }
}

AccountSnapshot _signedInSnap(
  AccountProfile current,
  List<AccountProfile> profiles,
) => AccountSnapshot(
  phase: AccountPhase.signedIn,
  current: current,
  profiles: profiles,
  serverName: '家里 Emby',
  serverAddress: 'http://192.0.2.10:8096',
  connection: ConnectionState.connected,
  sessionId: 'sess_${current.id}',
);

Widget _widgetsApp(Widget home) => WidgetsApp(
  color: const Color(0xFF09090B),
  pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (ctx, _, _) => builder(ctx),
  ),
  home: home,
);

Widget _widgetsRouterApp(GoRouter router) => WidgetsApp.router(
  color: const Color(0xFF09090B),
  routerConfig: router,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const userA = AccountProfile(id: 'alice', displayName: 'Alice', serverId: 'srv1');
  const userB = AccountProfile(id: 'bob', displayName: 'Bob', serverId: 'srv1');
  const profiles = [userA, userB];

  _IntData makeData(String userId) {
    final isA = userId == 'alice';
    final resumeItem = _card(
      isA ? 'resume_a' : 'resume_b',
      isA ? '续看甲片' : '续看乙片',
      year: isA ? 2021 : 2024,
    );
    final movie1 = _card(
      isA ? 'm_a1' : 'm_b1',
      isA ? '沙丘' : '星际穿越',
      year: isA ? 2021 : 2014,
    );
    final movie2 = _card(
      isA ? 'm_a2' : 'm_b2',
      isA ? '银翼杀手 2049' : '降临',
      year: isA ? 2017 : 2016,
    );
    return _IntData(
      userId: userId,
      zoneList: [
        ZoneTile(
          id: 'movie',
          name: isA ? '电影甲' : '电影乙',
          iconKey: 'nav_movie',
          colorSlot: 1,
          total: 2,
          unit: '部',
        ),
      ],
      resumeCard: ResumeCard(
        card: resumeItem,
        target: PlayTarget(itemId: resumeItem.id, startAt: const Duration(minutes: 15)),
        position: const Duration(minutes: 15),
        duration: const Duration(minutes: 120),
      ),
      movies: [movie1, movie2],
    );
  }

  Future<void> pumpShort(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets(
    'C2.9 sign-out returns to TV login; switching user or signing out during playback closes player first and refreshes Home & Saver',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = _IntPreferences();
      final accounts = _IntAccounts(_signedInSnap(userA, profiles));
      final dataMap = <String, _IntData>{'alice': makeData('alice'), 'bob': makeData('bob')};
      final playbackMap = <String, _IntPlayback>{'alice': _IntPlayback(), 'bob': _IntPlayback()};
      final immersionMap = <String, _IntImmersion>{'alice': _IntImmersion(), 'bob': _IntImmersion()};
      final idleMap = <String, _IntIdle>{'alice': _IntIdle(), 'bob': _IntIdle()};

      final entry = (await tester.runAsync(() async {
        final e = EmbyViewEntry(
          preferences: prefs,
          accounts: accounts,
          registration: embyViewTvRegistration,
          createSession: (snap) {
            final uid = snap.current!.id;
            return EmbyViewSessionServices(
              data: dataMap[uid]!,
              playback: playbackMap[uid]!,
              immersion: immersionMap[uid]!,
              idle: idleMap[uid]!,
              dispose: () async {},
            );
          },
        );
        await e.ready;
        return e;
      }))!;

      installEmbyViewEntry(entry);
      final router = GoRouter(
        initialLocation: embyViewHomePath,
        routes: buildEmbyViewRoutes(
          registration: embyViewTvRegistration,
          legacyHome: (_) => const Text('legacy'),
        ),
      );
      addTearDown(() async {
        installEmbyViewEntry(null);
        router.dispose();
        await tester.runAsync(() async {
          await entry.close();
          entry.dispose();
          await prefs.close();
          await accounts.close();
          for (final imm in immersionMap.values) {
            await imm.close();
          }
          for (final idle in idleMap.values) {
            await idle.close();
          }
        });
      });

      await tester.pumpWidget(_widgetsRouterApp(router));
      await pumpShort(tester);

      // User A's home is visible.
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);
      expect(find.text('电影甲'), findsAtLeastNWidgets(1));
      expect(find.text('续看甲片'), findsAtLeastNWidgets(1));

      // Start playback via Play key on focused resume card.
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await pumpShort(tester);
      expect(EvPlayer.isOpening, isTrue);
      expect(find.byKey(const Key('tv_video_surface')), findsOneWidget);
      final playerEl = tester.element(find.byKey(const Key('ev_tv_player_page')));
      expect(EvTvHoldScrollScope.maybeOf(playerEl, listen: false), isNotNull);
      expect(playbackMap['alice']!.opened?.itemId, 'resume_a');
      expect(playbackMap['alice']!.session!.closes, 0);

      // Switch user to Bob while player is open.
      await tester.runAsync(() async {
        await accounts.switchTo('bob');
        await pumpEventQueue();
      });
      await pumpShort(tester);

      // Player route must be closed and User A's session drained.
      expect(EvPlayer.isOpening, isFalse);
      expect(find.byKey(const Key('tv_video_surface')), findsNothing);
      expect(playbackMap['alice']!.session!.closes, 1);
      expect(immersionMap['alice']!.stopCalls, greaterThan(0));

      // Home refreshed with Bob's content, no Alice stale content.
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);
      expect(find.text('电影乙'), findsAtLeastNWidgets(1));
      expect(find.text('续看乙片'), findsAtLeastNWidgets(1));
      expect(find.text('电影甲'), findsNothing);

      // Trigger screensaver and verify it uses Bob's refreshed feed.
      idleMap['bob']!.triggerIdle();
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_screensaver')), findsOneWidget);
      expect(find.textContaining('续看乙片'), findsAtLeastNWidgets(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_screensaver')), findsNothing);

      // Open player again for Bob, then sign out while playing.
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await pumpShort(tester);
      expect(EvPlayer.isOpening, isTrue);
      expect(find.byKey(const Key('tv_video_surface')), findsOneWidget);
      expect(playbackMap['bob']!.opened?.itemId, 'resume_b');

      await tester.runAsync(() async {
        await accounts.signOut();
        await pumpEventQueue();
      });
      await pumpShort(tester);

      // Bob's playback ended cleanly and UI returned to TV login page.
      expect(EvPlayer.isOpening, isFalse);
      expect(find.byKey(const Key('tv_video_surface')), findsNothing);
      expect(playbackMap['bob']!.session!.closes, 1);
      expect(find.byKey(const Key('ev_tv_login_page')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'C2.13 Gamepad keys (arrow + gameButtonA / gameButtonB) browse Home -> Detail -> Back to Home',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = _IntPreferences();
      final accounts = _IntAccounts(_signedInSnap(userA, profiles));
      final data = makeData('alice');
      final immersion = _IntImmersion();
      final idle = _IntIdle();
      final nav = EvTvNavController(idle: idle);
      addTearDown(() async {
        nav.dispose();
        await prefs.close();
        await accounts.close();
        await immersion.close();
        await idle.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_alice',
        data: data,
        immersion: immersion,
        idle: idle,
      );

      await tester.pumpWidget(
        _widgetsApp(EvTvAppHost(services: services, navController: nav)),
      );
      await pumpShort(tester);

      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);
      expect(nav.current, isA<EvTvHomeRoute>());

      // Move down from Hero -> Continue Watching -> Zones -> Recent Movies, then right to '银翼杀手 2049'.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await pumpShort(tester);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await pumpShort(tester);

      // Press Gamepad A to open Detail page.
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
      await pumpShort(tester);
      expect(nav.current, isA<EvTvDetailRoute>());
      expect((nav.current as EvTvDetailRoute).itemId, 'm_a2');
      expect(find.byKey(const Key('ev_tv_detail_page')), findsOneWidget);
      expect(find.text('银翼杀手 2049 的剧情简介'), findsOneWidget);

      // Press Gamepad B to return to Home page.
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await pumpShort(tester);
      expect(nav.current, isA<EvTvHomeRoute>());
      expect(find.byKey(const Key('ev_tv_detail_page')), findsNothing);
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, isNotNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'Complete embyViewTvRegistration smoke test: tvHome, tvLogin, tvPlayer, and all 7 tvRoutes mount cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Registration assertions.
      expect(embyViewTvRegistration.isTvRegistered, isTrue);
      expect(embyViewTvRegistration.tvHome, isNotNull);
      expect(embyViewTvRegistration.tvLogin, isNotNull);
      expect(embyViewTvRegistration.tvPlayer, isNotNull);
      expect(embyViewTvRegistration.tvLearning, isNotNull);
      final routePaths = embyViewTvRegistration.tvRoutes
          .whereType<GoRoute>()
          .map((r) => r.path)
          .toList();
      expect(
        routePaths,
        containsAll([
          'wall',
          'detail/:itemId',
          'collection/:collectionId',
          'person/:personId',
          'search',
          'settings',
          'users',
          'learning',
        ]),
      );

      final prefs = _IntPreferences();
      final accounts = _IntAccounts(_signedInSnap(userA, profiles));
      final data = makeData('alice');
      final playback = _IntPlayback();
      final immersion = _IntImmersion();
      final idle = _IntIdle();

      final entry = (await tester.runAsync(() async {
        final e = EmbyViewEntry(
          preferences: prefs,
          accounts: accounts,
          registration: embyViewTvRegistration,
          createSession: (_) => EmbyViewSessionServices(
            data: data,
            playback: playback,
            immersion: immersion,
            idle: idle,
            dispose: () async {},
          ),
        );
        await e.ready;
        return e;
      }))!;

      installEmbyViewEntry(entry);
      final router = GoRouter(
        initialLocation: embyViewHomePath,
        routes: buildEmbyViewRoutes(
          registration: embyViewTvRegistration,
          legacyHome: (_) => const Text('legacy'),
        ),
      );
      addTearDown(() async {
        installEmbyViewEntry(null);
        router.dispose();
        await tester.runAsync(() async {
          await entry.close();
          entry.dispose();
          await prefs.close();
          await accounts.close();
          await immersion.close();
          await idle.close();
        });
      });

      // Smoke-test tvPlayer mounts the Stage 3 EvTvPlayerPage.
      final dummySession = _IntSession(const PlayTarget(itemId: 'm_a1'));
      await tester.pumpWidget(
        _widgetsApp(
          Builder(
            builder: (ctx) => embyViewTvRegistration.tvPlayer!(ctx, dummySession),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(EvTvPlayerPage), findsOneWidget);

      // Smoke-test tvLogin standalone without GetIt registrations.
      await tester.pumpWidget(
        _widgetsApp(
          Builder(
            builder: (ctx) => embyViewTvRegistration.tvLogin!(
              ctx,
              entry.services,
              initialStep: EvLoginStep.server,
            ),
          ),
        ),
      );
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_login_page')), findsOneWidget);

      // Smoke-test GoRouter with tvHome and all 7 tvRoutes.
      await tester.pumpWidget(_widgetsRouterApp(router));
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);

      final checks = <(String, Key)>[
        ('$embyViewHomePath/wall?zone=movie&title=%E7%94%B5%E5%BD%B1', const Key('ev_tv_wall_page')),
        ('$embyViewHomePath/detail/m_a1', const Key('ev_tv_detail_page')),
        ('$embyViewHomePath/collection/c1', const Key('ev_tv_collection_page')),
        ('$embyViewHomePath/person/p1?name=%E7%BB%B4%E4%BC%A6%E7%BA%BD%E7%93%A6', const Key('ev_tv_person_page')),
        ('$embyViewHomePath/search?q=%E6%B2%99%E4%B8%98', const Key('ev_tv_search_page')),
        ('$embyViewHomePath/settings?section=play', const Key('ev_tv_settings_page')),
        ('$embyViewHomePath/users', const Key('ev_tv_users_page')),
      ];

      for (final (location, expectedKey) in checks) {
        router.go(location);
        await pumpShort(tester);
        expect(
          find.byKey(expectedKey),
          findsOneWidget,
          reason: 'Expected route $location to render $expectedKey',
        );
      }

      // On Users page, tapping '添加账号 / 切换服务器' opens EvTvLoginPage via EvTvLoginRoute.
      await tester.tap(find.byKey(const Key('ev_tv_users_add_or_switch_btn')));
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_login_page')), findsOneWidget);

      // Smoke-test tvLearning (/embyview/learning) mounts EvTvAppHost + EvTvVocabPage and pops back.
      router.go(embyViewHomePath);
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);
      unawaited(router.push('$embyViewHomePath/learning'));
      await pumpShort(tester);
      expect(find.byType(EvTvAppHost), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_vocab_page')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_vocab_page')), findsNothing);
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'C1.9.1 main playback flow: Home -> Detail -> opening -> first frame none (zero buttons) -> OK pause (card + hints) -> OK resume -> Down scrub -> Back none -> Back to Detail play button',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = _IntPreferences();
      final accounts = _IntAccounts(_signedInSnap(userA, profiles));
      final data = makeData('alice');
      final immersion = _IntImmersion();
      final idle = _IntIdle();
      FakeTvPlaybackSession? fakeSession;
      final playback = _IntPlayback(
        sessionFactory: (target) {
          final card = data.movies.firstWhere(
            (m) => m.id == target.itemId,
            orElse: () => data.movies.first,
          );
          return fakeSession = FakeTvPlaybackSession(
            PlaybackSnapshot(
              generation: 1,
              target: target,
              item: card,
              phase: PlaybackPhase.opening,
              position: target.startAt ?? Duration.zero,
              duration: card.duration ?? const Duration(minutes: 120),
            ),
          );
        },
      );

      final entry = (await tester.runAsync(() async {
        final e = EmbyViewEntry(
          preferences: prefs,
          accounts: accounts,
          registration: embyViewTvRegistration,
          createSession: (_) => EmbyViewSessionServices(
            data: data,
            playback: playback,
            immersion: immersion,
            idle: idle,
            dispose: () async {},
          ),
        );
        await e.ready;
        return e;
      }))!;

      installEmbyViewEntry(entry);
      final router = GoRouter(
        initialLocation: embyViewHomePath,
        routes: buildEmbyViewRoutes(
          registration: embyViewTvRegistration,
          legacyHome: (_) => const Text('legacy'),
        ),
      );
      addTearDown(() async {
        installEmbyViewEntry(null);
        router.dispose();
        await tester.runAsync(() async {
          await fakeSession?.close();
          await entry.close();
          entry.dispose();
          await prefs.close();
          await accounts.close();
          await immersion.close();
          await idle.close();
        });
      });

      await tester.pumpWidget(_widgetsRouterApp(router));
      await pumpShort(tester);

      // 1. Home -> Detail via remote keys (Hero -> Continue Watching -> Zones -> Recent Movies -> OK).
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await pumpShort(tester);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_detail_page')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_play_btn')), findsOneWidget);

      // 2. Detail -> start playback (opening phase).
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_player_page')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      expect(fakeSession, isNotNull);

      // 3. First frame arrives -> surface is none with zero focusable buttons.
      final cur = fakeSession!.snapshot;
      fakeSession!.emit(
        PlaybackSnapshot(
          generation: cur.generation,
          target: cur.target,
          item: cur.item,
          phase: PlaybackPhase.playing,
          position: const Duration(minutes: 10),
          duration: cur.duration,
        ),
      );
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_player_opening')), findsNothing);
      final playerState = tester.state<EvTvPlayerPageState>(
        find.byType(EvTvPlayerPage),
      );
      expect(
        playerState.controller.surface.value,
        const EvTvPlayerSurface.none(),
      );
      expect(
        find.descendant(
          of: find.byType(EvTvPlayerPage),
          matching: find.byType(EvTvFocusable),
        ),
        findsNothing,
      );

      // 4. OK -> pause: four-edge hints appear immediately, pause card after 1.5s.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(fakeSession!.pauseCalls, 1);
      expect(fakeSession!.snapshot.phase, PlaybackPhase.paused);
      expect(
        playerState.controller.surface.value,
        const EvTvPlayerSurface.none(),
      );
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1600));
      expect(playerState.controller.pauseCardVisible.value, isTrue);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);

      // 5. OK -> resume: pause card disappears, surface stays none.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await pumpShort(tester);
      expect(fakeSession!.resumeCalls, 1);
      expect(fakeSession!.snapshot.phase, PlaybackPhase.playing);
      expect(playerState.controller.pauseCardVisible.value, isFalse);
      expect(
        playerState.controller.surface.value,
        const EvTvPlayerSurface.none(),
      );

      // 6. Down -> opens scrub bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await pumpShort(tester);
      expect(
        playerState.controller.surface.value,
        const EvTvPlayerSurface.scrub(),
      );
      expect(find.byKey(const Key('ev_tv_player_scrub_bar')), findsOneWidget);

      // 7. Back -> returns to none (player stays open).
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpShort(tester);
      expect(
        playerState.controller.surface.value,
        const EvTvPlayerSurface.none(),
      );
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_page')), findsOneWidget);

      // 8. Back -> exits player to Detail; focus returns to Detail play button.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_player_page')), findsNothing);
      expect(fakeSession!.closeCalls, 1);
      expect(find.byKey(const Key('ev_tv_detail_page')), findsOneWidget);

      final playBtnFocus = tester
          .widget<EvTvButton>(find.byKey(const Key('ev_tv_detail_play_btn')))
          .focusNode;
      expect(playBtnFocus, isNotNull);
      expect(playBtnFocus!.hasFocus, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'P11 TV switching user from profiles ends active tv_qa run and lands on new user home',
    (tester) async {
      configureTvTestViewport(tester);
      EvTvQa.resetForTest();
      const userA = AccountProfile(id: 'u_a', displayName: 'SFW', serverId: 'srv_1');
      const userB = AccountProfile(id: 'u_b', displayName: 'NSFW', serverId: 'srv_1');
      const profiles = [userA, userB];

      final prefs = _IntPreferences();
      final accounts = _IntAccounts(_signedInSnap(userA, profiles));
      final gate = Completer<void>();
      accounts.switchGate = gate;
      final dataA = makeData('u_a');
      final dataB = makeData('u_b');
      final playback = _IntPlayback();
      final immersion = _IntImmersion();
      final idle = _IntIdle();

      final entry = (await tester.runAsync(() async {
        final e = EmbyViewEntry(
          preferences: prefs,
          accounts: accounts,
          registration: embyViewTvRegistration,
          createSession: (acct) => EmbyViewSessionServices(
            data: acct.current?.id == 'u_b' ? dataB : dataA,
            playback: playback,
            immersion: immersion,
            idle: idle,
            dispose: () async {},
          ),
        );
        await e.ready;
        return e;
      }))!;

      installEmbyViewEntry(entry);
      final router = GoRouter(
        initialLocation: embyViewHomePath,
        routes: buildEmbyViewRoutes(
          registration: embyViewTvRegistration,
          legacyHome: (_) => const Text('legacy'),
        ),
      );
      addTearDown(() async {
        EvTvQa.resetForTest();
        installEmbyViewEntry(null);
        router.dispose();
        await tester.runAsync(() async {
          await entry.close();
          entry.dispose();
          await prefs.close();
          await accounts.close();
          await immersion.close();
          await idle.close();
        });
      });

      await tester.pumpWidget(
        WidgetsApp.router(
          color: const Color(0xFF000000),
          routerConfig: router,
          builder: (_, child) => MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      );
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);

      // Open "Who's watching?" via tv_qa (b13-profiles), matching TV walk-through.
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'b13-profiles'));
      await pumpShort(tester);
      expect(find.byKey(const Key('ev_tv_users_page')), findsOneWidget);
      expect(EvTvQa.current.value?.launch.caseId, 'b13-profiles');

      // Select the second user; switch pauses at AccountPhase.switching ("正在连接…").
      await tester.tap(find.byKey(const Key('ev_tv_users_profile_u_b')));
      await tester.pump();
      await tester.pump();
      expect(find.text('正在连接…'), findsOneWidget);
      expect(EvTvQa.current.value, isNull);

      // Complete the account switch and let the new session bind and render.
      await tester.runAsync(() async {
        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await pumpShort(tester);

      expect(accounts.snapshot.current?.id, 'u_b');
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_users_page')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
