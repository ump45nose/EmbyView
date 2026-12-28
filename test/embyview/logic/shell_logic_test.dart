import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/idle.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/home/home_logic.dart';
import 'package:moonfin/embyview/logic/shell/shell_logic.dart';
import 'package:moonfin/embyview/logic/shell/shell_music_logic.dart';
import 'package:moonfin/embyview/logic/shell/shell_saver_logic.dart';

const alice = AccountProfile(id: 'a', displayName: 'A', serverId: 's');
const bob = AccountProfile(id: 'b', displayName: 'B', serverId: 's');
const _bound = AccountSnapshot(
  phase: AccountPhase.signedIn,
  current: alice,
  profiles: [bob],
  sessionId: 'a-session',
  activeAddress: ServerAddressEntry(
    id: 'local',
    url: 'http://example.invalid',
    label: '内网',
  ),
);
const _choosing = AccountSnapshot(
  phase: AccountPhase.choosing,
  profiles: [alice, bob],
);
const _switching = AccountSnapshot(
  phase: AccountPhase.switching,
  current: alice,
);
const _zone = ZoneTile(
  id: 'z',
  name: 'Zone',
  iconKey: 'movie',
  colorSlot: 0,
  total: 1,
  unit: '部',
);

class _Accounts implements EmbyViewAccounts {
  @override
  AccountSnapshot snapshot = _bound;
  final snapshots = StreamController<AccountSnapshot>.broadcast(sync: true);
  final notices = StreamController<ConnectionNoticeEvent>.broadcast(sync: true);
  @override
  Stream<AccountSnapshot> get changes => snapshots.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => notices.stream;
  void emit(AccountSnapshot next) {
    snapshot = next;
    snapshots.add(next);
  }

  final calls = <String>[];
  Future<void> Function(String, String?)? switchAction;
  Future<void> Function()? signOutAction, retryAction;

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    calls.add('switch:$profileId');
    if (switchAction != null) await switchAction!(profileId, password);
  }

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    if (signOutAction != null) {
      await signOutAction!();
    } else {
      emit(_choosing);
    }
  }

  @override
  Future<void> retryConnection() async {
    calls.add('retry');
    await retryAction?.call();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Prefs implements EmbyViewPreferences {
  @override
  LocalPreferences current = const LocalPreferences(
    seriesSort: ShelfSort.score,
  );
  final stream = StreamController<LocalPreferences>.broadcast(sync: true);
  @override
  Stream<LocalPreferences> get changes => stream.stream;
  void set(LocalPreferences prefs) {
    current = prefs;
    stream.add(prefs);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Data implements EmbyViewData {
  final sorts = <ShelfSort>[];
  final themes = <String>[];
  Future<HomeData> Function()? homeAction;
  Future<ThemeMedia> Function(String)? themeAction;
  Future<List<ZoneTile>> Function()? zonesAction;
  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async {
    sorts.add(seriesSort);
    return homeAction == null ? const HomeData() : await homeAction!();
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    themes.add(itemId);
    return themeAction == null
        ? const ThemeMedia()
        : await themeAction!(itemId);
  }

  @override
  Future<List<ZoneTile>> zones() async =>
      zonesAction == null ? [_zone] : await zonesAction!();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Idle implements IdleService {
  final stream = StreamController<IdleSnapshot>.broadcast(sync: true);
  @override
  IdleSnapshot snapshot = const IdleSnapshot();
  @override
  Stream<IdleSnapshot> get changes => stream.stream;
  void emit(bool idle) {
    snapshot = IdleSnapshot(isIdle: idle);
    stream.add(snapshot);
  }

  int activities = 0;
  final blocks = <bool>[];
  @override
  void activity() {
    activities++;
    emit(false);
  }

  @override
  void setBlocked(IdleBlock block, bool blocked) {
    expect(block, IdleBlock.modal);
    blocks.add(blocked);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Immersion implements ImmersionPlayback {
  int stops = 0;
  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Events implements PlaybackEvents {
  final stream = StreamController<PlaybackEnded>.broadcast(sync: true);
  @override
  Stream<PlaybackEnded> get ended => stream.stream;
  @override
  Stream<WatchedChanged> get watchedChanged => const Stream.empty();
  @override
  void reportWatchedChanged(WatchedChanged event) {}
}

class _Art implements ArtworkRef {
  const _Art(this.id);
  @override
  final String id;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Song implements PreviewRef {
  const _Song(this.id);
  @override
  final String id;
  @override
  String get name => 'song $id';
  @override
  Duration? get duration => null;
}

const art = _Art('backdrop');
const logo = _Art('logo');
MediaCard card(
  String id, {
  CardArtwork artwork = const CardArtwork(backdrops: [art]),
}) => MediaCard(id: id, kind: MediaKind.movie, title: id, art: artwork);
HomeData home(String id) => HomeData(
  recommendations: [
    HomeRecommendation(card: card(id), reason: RecommendationReason.daily),
  ],
);

class _Fixture {
  _Fixture() {
    addTearDown(() async {
      await accounts.snapshots.close();
      await accounts.notices.close();
      await prefs.stream.close();
      await idle.stream.close();
      await events.stream.close();
    });
  }
  final accounts = _Accounts();
  final prefs = _Prefs();
  final data = _Data();
  final idle = _Idle();
  final immersion = _Immersion();
  final events = _Events();
  EmbyViewServices services({bool bound = true}) => EmbyViewServices(
    accounts: accounts,
    preferences: prefs,
    data: bound ? data : null,
    sessionId: bound ? 'a-session' : null,
    idle: idle,
    immersion: immersion,
    playbackEvents: events,
  );
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('W4.6 root routes follow Mac binding and account phase', () {
    final f = _Fixture();
    final signedIn = f.services(), unbound = f.services(bound: false);
    expect(ShellLogic.routeFor(signedIn), ShellRoute.signedIn);
    expect(ShellLogic.routeFor(unbound), ShellRoute.connecting);
    f.accounts.emit(const AccountSnapshot(phase: AccountPhase.restoring));
    expect(ShellLogic.routeFor(unbound), ShellRoute.connecting);
    f.accounts.emit(_choosing);
    expect(ShellLogic.routeFor(unbound), ShellRoute.loginUsers);
    f.accounts.emit(const AccountSnapshot(phase: AccountPhase.signedOut));
    expect(ShellLogic.routeFor(unbound), ShellRoute.loginServer);
    for (final phase in [AccountPhase.signingIn, AccountPhase.switching]) {
      f.accounts.emit(AccountSnapshot(phase: phase));
      expect(ShellLogic.routeFor(unbound), ShellRoute.signedIn);
    }
  });

  test(
    'avatar snapshot and navigation merge current; Mac connection label',
    () async {
      final f = _Fixture();
      final destinations = <(ShellDestination, String?)>[];
      final selected = <String>[];
      final logic = ShellLogic(
        services: f.services(),
        onNavigate: (d, s) => destinations.add((d, s)),
        onProfileSelected: (p) => selected.add(p.id),
      );
      addTearDown(logic.dispose);
      expect(logic.state.profiles.map((p) => p.id), ['b', 'a']);
      expect(logic.state.connectionLabel, '已连接 · 局域网');
      expect(logic.state.serverAddress, 'example.invalid');
      expect(logic.state.serverName, defaultFriendlyServerName);
      expect(
        () => logic.state.account.profiles.clear(),
        throwsUnsupportedError,
      );
      await logic.selectProfile(alice);
      expect(selected, ['a']);
      expect(f.accounts.calls, isEmpty);
      logic.openUsers();
      logic.addAccount();
      logic.switchServer();
      logic.userSelected();
      logic.loginCompleted();
      await logic.signOut();
      expect(destinations, [
        (ShellDestination.users, null),
        (ShellDestination.loginUsers, 's'),
        (ShellDestination.loginServer, null),
        (ShellDestination.home, null),
        (ShellDestination.home, null),
        (ShellDestination.loginUsers, 's'),
      ]);
      expect(logic.state.route, ShellRoute.loginUsers);
      expect(f.accounts.calls, ['signOut']);
      expect(logic.state.busy, false);
    },
  );

  test('TV password flow and Mac account rollback; snapshots during own switch do not cancel success', () async {
    final f = _Fixture();
    final selected = <String>[];
    final logic = ShellLogic(
      services: f.services(),
      onProfileSelected: (p) => selected.add(p.id),
    );
    addTearDown(logic.dispose);
    f.accounts.switchAction = (_, password) async {
      f.accounts.emit(_switching);
      if (password != 'correct') {
        f.accounts.emit(_bound);
        throw const EmbyViewFailure('需要密码', code: 'password_required');
      }
      f.accounts.emit(
        const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: bob,
          profiles: [alice, bob],
          sessionId: 'b-session',
        ),
      );
    };
    await logic.selectProfile(bob);
    expect(logic.state.account.current, alice);
    expect(logic.state.passwordProfile, bob);
    expect(logic.state.errorMessage, '需要密码');
    expect(logic.state.busy, false);
    await logic.submitPassword('wrong');
    expect(logic.state.passwordProfile, bob);
    logic.cancelPassword();
    expect(logic.state.passwordProfile, null);
    expect(logic.state.errorMessage, null);
    await logic.selectProfile(bob);
    await logic.submitPassword('correct');
    expect(selected, ['b']);
    expect(logic.state.account.current, bob);
    expect(logic.state.route, ShellRoute.connecting); // waits for new binding
    expect(logic.state.passwordProfile, null);
    expect(logic.state.errorMessage, null);
  });

  test('non-password switch errors and sign-out failure retain account; Mac still requests picker', () async {
    final f = _Fixture();
    final routes = <ShellDestination>[];
    final logic = ShellLogic(
      services: f.services(),
      onNavigate: (d, _) => routes.add(d),
    );
    addTearDown(logic.dispose);
    f.accounts.switchAction = (_, _) async => throw StateError('fake');
    await logic.selectProfile(bob);
    expect(logic.state.errorMessage, '切换用户失败，请重试。');
    expect(logic.state.passwordProfile, null);
    f.accounts.signOutAction = () async => throw const EmbyViewFailure('退出失败');
    await logic.signOut();
    expect(logic.state.errorMessage, '退出失败');
    expect(logic.state.account.current, alice);
    expect(routes, [ShellDestination.loginUsers]);
  });

  test(
    'connection notices replace, recover/dismiss, retry failures are swallowed',
    () async {
      final f = _Fixture();
      final routes = <ShellDestination>[];
      final logic = ShellLogic(
        services: f.services(),
        onNavigate: (d, _) => routes.add(d),
      );
      addTearDown(logic.dispose);
      f.accounts.notices.add(
        const ConnectionNoticeEvent.switched(
          fromLabel: ' 内网 ',
          toLabel: ' 备用 ',
          activeAddress: 'http://example.invalid',
        ),
      );
      expect(logic.state.switchedMessage, '内网连不上，已换到 备用 地址');
      f.accounts.notices.add(
        const ConnectionNoticeEvent.switched(
          activeAddress: 'http://example.invalid',
        ),
      );
      expect(logic.state.switchedMessage, '内网连不上，已换到 Tailscale 地址');
      f.accounts.notices.add(
        const ConnectionNoticeEvent.offline(triedAddressCount: 3),
      );
      expect(logic.state.notice?.triedAddressCount, 3);
      expect(logic.state.offlineMessage, '连不上家里的 Emby');
      expect(logic.state.switchedMessage, null);
      final retry = Completer<void>();
      f.accounts.retryAction = () => retry.future;
      final pending = logic.retryConnection();
      expect(logic.state.retrying, true);
      await logic.retryConnection();
      expect(f.accounts.calls, ['retry']);
      // Recovery replaces a visible notice (TV shows a short banner);
      // with nothing shown it stays clear.
      f.accounts.notices.add(const ConnectionNoticeEvent.recovered());
      expect(logic.state.notice?.kind, ConnectionNoticeKind.recovered);
      logic.dismissNotice();
      f.accounts.notices.add(const ConnectionNoticeEvent.recovered());
      expect(logic.state.notice, null);
      retry.complete();
      await pending;
      expect(logic.state.retrying, false);
      const offline = ConnectionNoticeEvent.offline(triedAddressCount: 3);
      f.accounts.notices.add(offline);
      f.accounts.retryAction = () async => throw const EmbyViewFailure('连接失败');
      await logic.retryConnection();
      expect(logic.state.errorMessage, null);
      expect(logic.state.retrying, false);
      expect(logic.state.notice, offline);
      f.accounts.retryAction = () async => throw StateError('fake');
      await logic.retryConnection();
      expect(logic.state.errorMessage, null);
      expect(logic.state.retrying, false);
      expect(logic.state.notice, offline);
      logic.dismissNotice();
      expect(logic.state.notice, null);
      f.accounts.notices.add(const ConnectionNoticeEvent.offline());
      logic.openAccountSettings();
      expect(logic.state.notice, null);
      expect(routes, [ShellDestination.accountSettings]);
    },
  );

  test(
    'N3 connection notices during a user switch are dropped, not carried into the next session',
    () {
      const offline = ConnectionNoticeEvent.offline(triedAddressCount: 2);
      final f = _Fixture();
      final leaving = ShellLogic(services: f.services());
      addTearDown(leaving.dispose);
      f.accounts.notices.add(offline);
      expect(leaving.state.notice, offline);

      // The switch starts: the leaving binding clears its notice, and the
      // host's interim (no-session) binding takes over until it completes.
      f.accounts.emit(_switching);
      expect(leaving.state.notice, isNull);
      final interim = ShellLogic(services: f.services(bound: false));
      addTearDown(interim.dispose);
      for (final notice in const [
        ConnectionNoticeEvent.switched(
          fromLabel: '内网',
          toLabel: 'Tailscale',
          activeAddress: 'http://example.invalid',
        ),
        offline,
        ConnectionNoticeEvent.recovered(),
      ]) {
        f.accounts.notices.add(notice);
        expect(leaving.state.notice, isNull, reason: '${notice.kind}');
        expect(interim.state.notice, isNull, reason: '${notice.kind}');
      }

      // The new session starts clean; its own notices show as usual.
      f.accounts.emit(_bound);
      final next = ShellLogic(services: f.services());
      addTearDown(next.dispose);
      expect(next.state.notice, isNull);
      f.accounts.notices.add(offline);
      expect(next.state.notice, offline);
    },
  );

  test('zone catalog stale results discarded; forced failure clears; account isolation', () async {
    final f = _Fixture();
    final logic = ShellLogic(services: f.services());
    addTearDown(logic.dispose);
    final old = Completer<List<ZoneTile>>();
    f.data.zonesAction = () => old.future;
    final pending = logic.loadZones();
    f.data.zonesAction = () async => [_zone];
    await logic.loadZones();
    old.complete([]);
    await pending;
    expect(logic.state.zones, [_zone]);
    f.data.zonesAction = () async => throw StateError('fake');
    await logic.loadZones();
    expect(logic.state.zones, [_zone]);
    await logic.loadZones(force: true);
    expect(logic.state.zones, isEmpty);
    final late = Completer<List<ZoneTile>>();
    f.data.zonesAction = () => late.future;
    final request = logic.loadZones();
    f.accounts.emit(_switching);
    late.complete([_zone]);
    await request;
    expect(logic.state.zones, isEmpty);
  });

  test('屏保按首页货架顺序补图，缺少总时长时保留已看分钟', () {
    final slides = ShellSaverLogic.buildSlides(HomeData(
      zones: const [
        ZoneTile(id: 'a', kind: ZoneKind.anime, name: '番剧', iconKey: 'film', colorSlot: 0, total: 1, unit: '部'),
      ],
      continueWatching: [
        ResumeCard(card: card('watch'), target: const PlayTarget(itemId: 'watch'), position: const Duration(minutes: 7)),
      ],
      recentMovies: HomeShelf(id: 'm', title: '电影', items: [card('movie')]),
      anime: HomeShelf(id: 'a', title: '番剧', items: [card('anime')]),
    ));
    expect(slides.map((s) => s.itemId), ['watch', 'anime', 'movie']);
    expect(slides.first.displayCaption, endsWith('已看 7 分钟'));
  });

  test('saver source priority, 24 cap, no missing artwork, cleaned layers and TV resume caption', () {
    final resumeCard = MediaCard(
      id: 'resume',
      kind: MediaKind.episode,
      title: 'episode',
      seriesName: 'Series',
      year: 2020,
      seasonNumber: 1,
      art: const CardArtwork(
        stage: ArtworkPlan(
          layers: [
            ArtworkLayer(
              source: art,
              logo: logo,
              text: 'hidden',
              blurred: true,
            ),
          ],
        ),
        backdrops: [_Art('alternate')],
        logo: logo,
      ),
    );
    final result = ShellSaverLogic.buildSlides(
      HomeData(
        continueWatching: [
          ResumeCard(
            card: resumeCard,
            target: const PlayTarget(itemId: 'resume', episodeNumber: 4),
            position: const Duration(minutes: 2),
            duration: const Duration(minutes: 63),
          ),
        ],
        recommendations: [
          HomeRecommendation(
            card: resumeCard,
            reason: RecommendationReason.daily,
          ),
          HomeRecommendation(
            card: card('blank', artwork: const CardArtwork()),
            reason: RecommendationReason.daily,
          ),
          HomeRecommendation(
            card: card('rec'),
            reason: RecommendationReason.daily,
          ),
        ],
        recentMovies: HomeShelf(
          id: 'movies',
          title: 'Movies',
          items: [
            card(
              'landscape',
              artwork: const CardArtwork(
                landscape: ArtworkPlan(layers: [ArtworkLayer(source: art)]),
              ),
            ),
            for (var i = 0; i < 30; i++) card('movie$i'),
          ],
        ),
        anime: HomeShelf(id: 'anime', title: 'Anime', items: [card('anime')]),
      ),
    );
    expect(result.length, 24);
    expect(result.take(3).map((s) => s.itemId), ['resume', 'rec', 'landscape']);
    expect(result.first.title, 'Series');
    expect(
      result.first.displayCaption,
      'Series · 2020　第 1 季第 4 集 · 剩 1 小时 01 分',
    );
    expect(result.first.logo, logo);
    final layer = result.first.backdropPlan.layers.single;
    expect(layer.source, art);
    expect(layer.fit, ArtworkFit.cover);
    expect(layer.blurred, true);
    expect(layer.logo, null);
    expect(layer.text, null);
    expect(() => result.clear(), throwsUnsupportedError);
    expect(
      () => result.first.backdropPlan.layers.clear(),
      throwsUnsupportedError,
    );
  });

  test(
    'saver idle, cache priority, rotation, wake and modal release',
    () async {
      final f = _Fixture();
      final services = f.services();
      final cache = HomeCache()..cacheHome(services, home('cached'));
      addTearDown(cache.clear);
      final saver = ShellSaverLogic(services: services, cache: cache);
      saver.updateFromHome(home('feed'));
      f.idle.emit(true);
      expect(saver.state.active, true);
      expect(saver.state.current?.itemId, 'cached');
      expect(f.data.sorts, isEmpty);
      expect(f.immersion.stops, 1);
      saver.updateFromHome(
        HomeData(
          recommendations: [
            for (final id in ['one', 'two'])
              HomeRecommendation(
                card: card(id),
                reason: RecommendationReason.daily,
              ),
          ],
        ),
      );
      saver.advance();
      expect(saver.state.current?.itemId, 'two');
      saver.advance();
      expect(saver.state.current?.itemId, 'one');
      saver.advance();
      saver.updateFromHome(home('shorter'));
      expect(saver.state.index, 0);
      saver.activity();
      expect(saver.state.active, false);
      expect(f.idle.activities, 1);
      saver.setModalBlocked(true);
      saver.dispose();
      expect(f.idle.blocks, [true, false]);
    },
  );

  test('saver fallback sort, late fetch loses to feed and account clear; failures quiet', () async {
    final f = _Fixture();
    final saver = ShellSaverLogic(services: f.services());
    addTearDown(saver.dispose);
    f.data.homeAction = () async => throw StateError('fake');
    await saver.load();
    expect(saver.state.loading, false);
    expect(saver.state.current, null);
    expect(f.data.sorts, [ShelfSort.score]);
    final late = Completer<HomeData>();
    f.data.homeAction = () => late.future;
    final pending = saver.load();
    expect(saver.state.loading, true);
    saver.updateFromHome(home('new'));
    late.complete(home('old'));
    await pending;
    expect(saver.state.current?.itemId, 'new');
    f.accounts.emit(_switching);
    expect(saver.state.current, null);
    f.accounts.emit(_bound);
    final old = Completer<HomeData>();
    f.data.homeAction = () => old.future;
    final request = saver.load();
    f.accounts.emit(_choosing);
    old.complete(home('old-account'));
    await request;
    expect(saver.state.slides, isEmpty);
    expect(saver.state.loading, false);
  });

  test('saver fallback joins a fetch already in flight instead of fetching again', () async {
    final f = _Fixture();
    final saver = ShellSaverLogic(services: f.services());
    addTearDown(saver.dispose);
    final pending = Completer<HomeData>();
    f.data.homeAction = () => pending.future;
    final first = saver.load();
    final second = saver.load();
    expect(f.data.sorts, hasLength(1));
    pending.complete(home('only'));
    await Future.wait([first, second]);
    expect(saver.state.current?.itemId, 'only');
    expect(saver.state.loading, false);
  });

  test(
    'music uses shared selection: first track, preset fallback, off and errors',
    () async {
      final f = _Fixture();
      final svc = f.services();
      var presetCalls = 0;
      final music = ShellMusicLogic(
        services: svc,
        resolvePreset: (_) async {
          presetCalls++;
          return const _Song('preset');
        },
      );
      addTearDown(music.dispose);
      f.data.themeAction = (_) async =>
          const ThemeMedia(songs: [_Song('first'), _Song('second')]);
      await music.select(card('movie'));
      expect(music.state.song?.id, 'first');
      expect(music.state.label, 'movie');
      expect(music.state.isPreset, false);
      expect(f.data.themes, ['movie']);
      expect(presetCalls, 0);
      f.data.themeAction = (_) async => throw StateError('fake');
      await music.select(card('missing'));
      expect(music.state.song?.id, 'preset');
      expect(music.state.isPreset, true);
      expect(music.state.label, 'song preset');
      f.prefs.set(
        f.prefs.current.copyWith(browseBgmMode: BrowseBgmMode.preset),
      );
      expect(music.state.song, null);
      await music.select(card('preset-mode'));
      expect(music.state.song?.id, 'preset');
      expect(presetCalls, 2);
      f.prefs.set(f.prefs.current.copyWith(browseBgmMode: BrowseBgmMode.off));
      await music.select(card('off'));
      expect(music.state.song, null);
      expect(presetCalls, 2);
      expect(f.data.themes, ['movie', 'missing']);
    },
  );

  test('music fallback with no hero or unavailable preset; Mac movie mode ignores detail theme switch', () async {
    final f = _Fixture();
    final svc = f.services();
    var failPreset = false;
    final music = ShellMusicLogic(
      services: svc,
      resolvePreset: (_) async {
        if (failPreset) throw StateError('missing');
        return null;
      },
    );
    addTearDown(music.dispose);
    f.prefs.set(f.prefs.current.copyWith(themeMusic: false));
    f.data.themeAction = (_) async => const ThemeMedia(songs: [_Song('movie')]);
    await music.select(card('hero'));
    expect(music.state.song?.id, 'movie');
    await music.select(null);
    expect(music.state.song, null);
    expect(music.state.loading, false);
    failPreset = true;
    await music.select(null);
    expect(music.state.song, null);
    expect(music.state.loading, false);
    expect(f.data.themes, ['hero']);
  });

  test(
    'zone music still selects after mounted HomeLogic is disposed',
    () async {
      final f = _Fixture();
      final svc = f.services();
      final h = HomeLogic(services: svc, enableAutoRetry: false);
      final music = ShellMusicLogic(
        services: svc,
        resolvePreset: (_) async => const _Song('preset'),
      );
      addTearDown(music.dispose);
      f.data.themeAction = (id) async => ThemeMedia(songs: [_Song(id)]);
      await h.load();
      expect((await h.themeSongFor('home-hero'))?.id, 'home-hero');
      h.dispose();
      await music.select(card('zone-hero'));
      expect(music.state.song?.id, 'zone-hero');
      expect(music.state.loading, false);
      expect(f.data.themes, ['home-hero', 'zone-hero']);
      expect(f.data.sorts, [ShelfSort.score]);
    },
  );

  test('shell music alone does not load home on playback, recovered notice or sort change', () async {
    final f = _Fixture();
    final music = ShellMusicLogic(
      services: f.services(),
      resolvePreset: (_) async => null,
    );
    addTearDown(music.dispose);
    f.data.themeAction = (_) async => const ThemeMedia(songs: [_Song('t')]);
    await music.select(card('hero'));
    expect(music.state.song?.id, 't');
    expect(f.data.sorts, isEmpty);
    f.events.stream.add(const PlaybackEnded([PlayTarget(itemId: 'x')]));
    await settle();
    expect(f.data.sorts, isEmpty);
    f.accounts.notices.add(const ConnectionNoticeEvent.recovered());
    await settle();
    expect(f.data.sorts, isEmpty);
    f.prefs.set(f.prefs.current.copyWith(seriesSort: ShelfSort.added));
    await settle();
    expect(f.data.sorts, isEmpty);
    expect(music.state.song?.id, 't');
    await music.select(card('zone-hero'));
    expect(f.data.themes, ['hero', 'zone-hero']);
    expect(f.data.sorts, isEmpty);
  });

  test('disposed sign-out does not notify but still reaches the user picker', () async {
    final f = _Fixture();
    final routes = <ShellDestination>[];
    final logic = ShellLogic(
      services: f.services(),
      onNavigate: (d, _) => routes.add(d),
    );
    final signOut = Completer<void>();
    f.accounts.signOutAction = () => signOut.future;
    final pending = logic.signOut();
    var updates = 0;
    logic.addListener(() => updates++);
    logic.dispose();
    f.accounts.emit(_choosing);
    signOut.complete();
    await pending;
    expect(updates, 0);
    expect(routes, [ShellDestination.loginUsers]);
  });

  test(
    'music late lookup/preset cannot overwrite a newer selection or account',
    () async {
      final f = _Fixture();
      final svc = f.services();
      final preset = Completer<PreviewRef?>();
      final music = ShellMusicLogic(
        services: svc,
        resolvePreset: (_) => preset.future,
      );
      addTearDown(music.dispose);
      final late = Completer<ThemeMedia>();
      f.data.themeAction = (id) => id == 'old'
          ? late.future
          : Future.value(const ThemeMedia(songs: [_Song('new')]));
      final pending = music.select(card('old'));
      await music.select(card('new'));
      late.complete(const ThemeMedia(songs: [_Song('old')]));
      await pending;
      expect(music.state.song?.id, 'new');
      f.data.themeAction = (_) async => const ThemeMedia();
      final request = music.select(card('fallback'));
      await settle();
      f.accounts.emit(_switching);
      preset.complete(const _Song('old-preset'));
      await request;
      expect(music.state.song, null);
      expect(music.state.loading, false);
    },
  );

  test(
    'disposed shell, saver and music ignore pending results and stream changes',
    () async {
      final f = _Fixture();
      final svc = f.services();
      final shell = ShellLogic(services: svc);
      final saver = ShellSaverLogic(services: svc);
      final music = ShellMusicLogic(
        services: svc,
        resolvePreset: (_) async => null,
      );
      final zones = Completer<List<ZoneTile>>(),
          data = Completer<HomeData>(),
          song = Completer<ThemeMedia>();
      f.data.zonesAction = () => zones.future;
      f.data.homeAction = () => data.future;
      f.data.themeAction = (_) => song.future;
      final pending = [
        shell.loadZones(),
        saver.load(),
        music.select(card('old')),
      ];
      var notifications = 0;
      for (final logic in [shell, saver, music]) {
        logic.addListener(() => notifications++);
        logic.dispose();
      }
      f.accounts.emit(_choosing);
      f.accounts.notices.add(const ConnectionNoticeEvent.offline());
      f.idle.emit(true);
      zones.complete([_zone]);
      data.complete(home('old'));
      song.complete(const ThemeMedia(songs: [_Song('old')]));
      await Future.wait(pending);
      expect(notifications, 0);
    },
  );

  test('music resolveBackgroundVideo returns clip, drops stale account and swallows errors', () async {
    final f = _Fixture();
    final music = ShellMusicLogic(
      services: f.services(),
      resolvePreset: (_) async => null,
    );
    addTearDown(music.dispose);
    const clip = _Song('clip-1');
    f.data.themeAction = (_) async => const ThemeMedia(backgroundVideo: clip);
    expect(await music.resolveBackgroundVideo('m1'), clip);
    f.data.themeAction = (_) async => throw StateError('boom');
    expect(await music.resolveBackgroundVideo('m2'), null);
    final pending = Completer<ThemeMedia>();
    f.data.themeAction = (_) => pending.future;
    final req = music.resolveBackgroundVideo('m3');
    f.accounts.emit(_switching);
    pending.complete(const ThemeMedia(backgroundVideo: clip));
    expect(await req, null);
  });
}
