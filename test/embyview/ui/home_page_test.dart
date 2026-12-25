import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:moonfin/embyview/playback/playback_events.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_mapping.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/home/ev_hero.dart';
import 'package:moonfin/embyview/ui/home/ev_home_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArtworkRef implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _FakeArtworkRef(
    this.id, {
    this.aspectRatio = 2 / 3,
    this.width = 600,
    this.height = 900,
  }) : cacheKey = 'home_test_$id',
       image = MemoryImage(_kPngBytes);

  @override
  final String id;

  @override
  final String cacheKey;

  @override
  final ImageProvider<Object> image;

  @override
  final double? aspectRatio;

  @override
  final int? width;

  @override
  final int? height;
}

class _FakePreferences implements EmbyViewPreferences {
  _FakePreferences([LocalPreferences initial = const LocalPreferences()])
    : _current = initial;

  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  final _changes = StreamController<AccountSnapshot>.broadcast();
  final _snapshot = const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'sfw', displayName: 'sfw'),
    profiles: [AccountProfile(id: 'sfw', displayName: 'sfw')],
    sessionId: 'home-sess-1',
  );

  @override
  AccountSnapshot get snapshot => _snapshot;

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();

  int probeCalls = 0;

  @override
  Future<Uri?> probeAndFailover({Duration timeout = const Duration(seconds: 5)}) async {
    probeCalls++;
    return null;
  }

  @override
  Future<void> retryConnection() async {}

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlaybackSession implements PlaybackSession {
  _FakePlaybackSession(this.target);
  final PlayTarget target;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();

  @override
  PlaybackSnapshot get snapshot => PlaybackSnapshot(generation: 1, target: target);

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayback implements EmbyViewPlayback {
  final List<PlayTarget> openedTargets = [];

  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}

  @override
  PlaybackSession open(PlayTarget target) {
    openedTargets.add(target);
    return _FakePlaybackSession(target);
  }
}

class _FakeHomeData implements EmbyViewData {
  _FakeHomeData({required this.builder});

  final Future<HomeData> Function(ShelfSort sort) builder;
  final List<ShelfSort> homeCalls = [];
  final List<String> themeMediaCalls = [];

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) {
    homeCalls.add(seriesSort);
    return builder(seriesSort);
  }

  @override
  Future<List<ZoneTile>> zones() async => (await builder(ShelfSort.added)).zones;

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    themeMediaCalls.add(itemId);
    return const ThemeMedia();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeImmersionPlayback implements ImmersionPlayback {
  final _changes = StreamController<ImmersionSnapshot>.broadcast();
  @override
  ImmersionSnapshot get snapshot => const ImmersionSnapshot();
  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));
  @override
  Future<void> showMutedVideo(PreviewRef? video) async {}
  @override
  Future<void> playTheme(PreviewRef? song) async {}
  @override
  Future<void> setThemeMuted(bool muted) async {}
  @override
  Future<void> stop() async {}
  Future<void> close() => _changes.close();
}

MediaCard _makeCard({
  required String id,
  required String title,
  MediaKind kind = MediaKind.movie,
  String? libraryId = 'movie',
  int year = 2024,
  double score = 8.4,
  List<String> genres = const ['科幻', '剧情'],
  Duration? duration = const Duration(minutes: 118),
  String? rating = 'PG-13',
  String? overview = '一段跨越星际与时间的影像旅程，讲述孤独探索者在浩瀚宇宙中寻找归宿的故事。',
  int? childCount,
  MediaQuality? quality,
  bool withLogo = false,
  double posterAspect = 2 / 3,
  bool backdropOnlyPoster = false,
  int? episodeNumber,
}) {
  final bgRef = _FakeArtworkRef('bg_$id', aspectRatio: 16 / 9, width: 1920, height: 1080);
  final posterRef = _FakeArtworkRef(
    'poster_$id',
    aspectRatio: posterAspect,
    width: (posterAspect * 900).round(),
    height: 900,
  );
  final logoRef = withLogo
      ? _FakeArtworkRef('logo_$id', aspectRatio: 3.0, width: 900, height: 300)
      : null;

  return MediaCard(
    id: id,
    kind: kind,
    libraryId: libraryId,
    title: title,
    year: year,
    score: score,
    genres: genres,
    duration: duration,
    rating: rating,
    overview: overview,
    childCount: childCount,
    quality: quality,
    episodeNumber: episodeNumber,
    art: CardArtwork(
      landscape: ArtworkPlan(
        layers: [ArtworkLayer(source: bgRef, fit: ArtworkFit.cover)],
        fallbackTitle: title,
      ),
      poster: ArtworkPlan(
        layers: [
          if (backdropOnlyPoster)
            ArtworkLayer(source: bgRef, fit: ArtworkFit.cover, text: title)
          else
            ArtworkLayer(source: posterRef),
        ],
        fallbackTitle: title,
        stack: kind == MediaKind.collection
            ? [_FakeArtworkRef('stk1_$id'), _FakeArtworkRef('stk2_$id')]
            : const [],
      ),
      stage: ArtworkPlan(
        layers: [ArtworkLayer(source: bgRef, fit: ArtworkFit.cover)],
        fallbackTitle: title,
      ),
      backdrops: [bgRef],
      logo: logoRef,
    ),
  );
}

WallQuery _zoneQuery(String zoneId, {WallSort sort = WallSort.added}) => (
  scope: WallScope.zone(zoneId),
  sort: sort,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

WallQuery _featureQuery(HomeFeature feature) => (
  scope: WallScope.feature(feature),
  sort: WallSort.score,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

HomeData _buildRichHomeData(ShelfSort sort) {
  final heroResumeCard = _makeCard(
    id: 'hero_resume',
    title: '葬送的芙莉莲',
    kind: MediaKind.series,
    libraryId: 'anime',
    year: 2023,
    score: 9.2,
    genres: const ['奇幻', '冒险'],
    duration: const Duration(minutes: 24),
    childCount: 1,
    rating: 'TV-14',
    quality: const MediaQuality(resolution: '4K', videoRange: '杜比视界', audioLabel: '5.1'),
    withLogo: true,
    episodeNumber: 9,
  );
  final heroResume = ResumeCard(
    card: heroResumeCard,
    target: const PlayTarget(
      itemId: 'ep_frieren_9',
      startAt: Duration(minutes: 15),
      seriesId: 'hero_resume',
      episodeNumber: 9,
    ),
    position: const Duration(minutes: 15),
    duration: const Duration(minutes: 24),
  );

  final heroDailyWordmark = _makeCard(
    id: 'hero_daily',
    title: '沙丘：第二部',
    kind: MediaKind.movie,
    libraryId: 'movie',
    year: 2024,
    score: 8.6,
    genres: const ['科幻', '动作'],
    duration: const Duration(minutes: 166),
    rating: 'PG-13',
    quality: const MediaQuality(resolution: '4K', videoRange: 'HDR', audioLabel: 'Atmos'),
    withLogo: false,
  );

  final heroThird = _makeCard(
    id: 'hero_third',
    title: '奥本海默',
    kind: MediaKind.movie,
    libraryId: 'movie',
    year: 2023,
    score: 8.8,
    genres: const ['历史', '剧情'],
    duration: const Duration(minutes: 180),
    withLogo: false,
  );

  final cwMovie = _makeCard(id: 'cw_2', title: '星际穿越', libraryId: 'movie');
  final continueWatching = [
    heroResume,
    ResumeCard(
      card: cwMovie,
      target: const PlayTarget(itemId: 'cw_2', startAt: Duration(minutes: 120)),
      position: const Duration(minutes: 120),
      duration: const Duration(minutes: 169),
    ),
  ];

  final zones = [
    ZoneTile(
      id: 'anime',
      name: '番剧',
      iconKey: 'nav_anime',
      colorSlot: 0,
      art: _FakeArtworkRef('z_anime', aspectRatio: 16 / 9, width: 1920, height: 1080),
      total: 12,
      unit: '部',
      episodeTotal: 348,
    ),
    ZoneTile(
      id: 'movie',
      name: '电影',
      iconKey: 'nav_movie',
      colorSlot: 1,
      art: _FakeArtworkRef('z_movie', aspectRatio: 16 / 9, width: 1920, height: 1080),
      total: 733,
      unit: '部',
    ),
    ZoneTile(
      id: 'tv',
      name: '剧集',
      iconKey: 'nav_tv',
      colorSlot: 2,
      art: _FakeArtworkRef('z_tv', aspectRatio: 16 / 9, width: 1920, height: 1080),
      total: 92,
      unit: '部',
      episodeTotal: 2937,
    ),
    ZoneTile(
      id: 'doc',
      name: '纪录片',
      iconKey: 'nav_doc',
      colorSlot: 3,
      art: _FakeArtworkRef('z_doc', aspectRatio: 16 / 9, width: 1920, height: 1080),
      total: 14,
      unit: '部',
      episodeTotal: 208,
    ),
    ZoneTile(
      id: 'box',
      name: '合集',
      iconKey: 'nav_box',
      colorSlot: 4,
      art: _FakeArtworkRef('z_box', aspectRatio: 16 / 9, width: 1920, height: 1080),
      total: 37,
      unit: '个',
    ),
    ZoneTile(
      id: 'custom_scifi',
      name: '科幻精选',
      iconKey: 'rocket',
      colorSlot: 5,
      art: _FakeArtworkRef('z_scifi', aspectRatio: 16 / 9, width: 1920, height: 1080),
      total: 64,
      unit: '部',
    ),
  ];

  // Include portrait, landscape, square, and backdrop-fallback cards to verify filtering.
  final shortPosters = [
    _makeCard(id: 'sp_1', title: '短片一', posterAspect: 2 / 3),
    _makeCard(id: 'sp_2', title: '短片二', posterAspect: 0.67),
    _makeCard(id: 'sp_land', title: '横图过滤', posterAspect: 16 / 9),
    _makeCard(id: 'sp_sq', title: '方图过滤', posterAspect: 1.0),
    _makeCard(id: 'sp_bd', title: '剧照兜底过滤', backdropOnlyPoster: true),
    _makeCard(id: 'sp_3', title: '短片三', posterAspect: 2 / 3),
  ];

  final dvPosters = [
    _makeCard(id: 'dv_1', title: '杜比电影一', posterAspect: 2 / 3),
    _makeCard(id: 'dv_2', title: '杜比电影二', posterAspect: 2 / 3),
    _makeCard(id: 'dv_3', title: '杜比电影三', posterAspect: 2 / 3),
  ];

  return HomeData(
    recommendations: [
      HomeRecommendation(
        card: heroResumeCard,
        reason: RecommendationReason.continueWatching,
        resume: heroResume,
      ),
      HomeRecommendation(card: heroDailyWordmark, reason: RecommendationReason.daily),
      HomeRecommendation(card: heroThird, reason: RecommendationReason.daily),
    ],
    continueWatching: continueWatching,
    zones: zones,
    shortHighRated: FeatureSpread(
      feature: HomeFeature.shortHighRated,
      posters: shortPosters,
      total: 42,
      query: _featureQuery(HomeFeature.shortHighRated),
    ),
    recentMovies: HomeShelf(
      id: 'movie',
      title: '电影',
      more: _zoneQuery('movie'),
      items: [
        _makeCard(id: 'rm_1', title: '最近电影甲'),
        _makeCard(id: 'rm_2', title: '最近电影乙'),
      ],
    ),
    anime: HomeShelf(
      id: 'anime',
      title: '番剧',
      more: _zoneQuery('anime'),
      items: [
        _makeCard(
          id: 'an_1',
          title: sort == ShelfSort.score ? '高分番剧一' : '新番一',
          kind: MediaKind.series,
          libraryId: 'anime',
        ),
        _makeCard(id: 'an_2', title: '新番二', kind: MediaKind.series, libraryId: 'anime'),
      ],
    ),
    uhdDolbyVision: FeatureSpread(
      feature: HomeFeature.uhdDolbyVision,
      posters: dvPosters,
      total: 28,
      query: _featureQuery(HomeFeature.uhdDolbyVision),
    ),
    series: HomeShelf(
      id: 'tv',
      title: '剧集',
      more: _zoneQuery('tv'),
      items: [
        _makeCard(id: 'tv_1', title: '剧集甲', kind: MediaKind.series, libraryId: 'tv'),
        _makeCard(id: 'tv_2', title: '剧集乙', kind: MediaKind.series, libraryId: 'tv'),
      ],
    ),
    collections: HomeShelf(
      id: 'box',
      title: '合集',
      more: _zoneQuery('box'),
      items: [
        _makeCard(
          id: 'col_1',
          title: '指环王三部曲',
          kind: MediaKind.collection,
          libraryId: 'box',
          childCount: 3,
        ),
      ],
    ),
    documentaries: HomeShelf(
      id: 'doc',
      title: '纪录片',
      more: _zoneQuery('doc'),
      items: [
        _makeCard(id: 'doc_1', title: '地球脉动', libraryId: 'doc', genres: const ['纪录']),
      ],
    ),
  );
}

class _Harness {
  _Harness({
    required this.prefs,
    required this.accounts,
    required this.data,
    required this.playback,
    required this.playbackEvents,
    required this.stage,
    required this.immersion,
    required this.shell,
    required this.services,
  });

  final _FakePreferences prefs;
  final _FakeAccounts accounts;
  final _FakeHomeData data;
  final _FakePlayback playback;
  final PlaybackEventBus playbackEvents;
  final EvStageController stage;
  final Immersion immersion;
  final EvShellController shell;
  final EmbyViewServices services;

  Future<void> dispose() async {
    immersion.dispose();
    stage.dispose();
    shell.dispose();
    await playbackEvents.close();
    await prefs.close();
    await accounts.close();
  }
}

_Harness _createHarness({
  LocalPreferences initialPrefs = const LocalPreferences(),
  Future<HomeData> Function(ShelfSort sort)? homeBuilder,
  ValueChanged<String>? onOpenDetail,
  VoidCallback? onManageZones,
}) {
  final prefs = _FakePreferences(initialPrefs);
  final accounts = _FakeAccounts();
  final data = _FakeHomeData(
    builder: homeBuilder ?? (sort) async => _buildRichHomeData(sort),
  );
  final playback = _FakePlayback();
  final playbackEvents = PlaybackEventBus();
  final services = EmbyViewServices(
    preferences: prefs,
    accounts: accounts,
    sessionId: 'home-sess-1',
    data: data,
    playback: playback,
    playbackEvents: playbackEvents,
  );
  final stage = EvStageController();
  final immersion = Immersion(stage: stage, services: services);
  final shell = EvShellController(
    onOpenDetail: onOpenDetail,
    onManageZones: onManageZones,
  );
  return _Harness(
    prefs: prefs,
    accounts: accounts,
    data: data,
    playback: playback,
    playbackEvents: playbackEvents,
    stage: stage,
    immersion: immersion,
    shell: shell,
    services: services,
  );
}

Widget _wrapHome(
  _Harness h, {
  Size size = const Size(1440, 900),
  bool enableAnimations = false,
  bool pageVisible = true,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: EvThemeScope(
        preferences: h.prefs,
        child: EvScope(
          services: h.services,
          stage: h.stage,
          immersion: h.immersion,
          shell: h.shell,
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                EvStage(controller: h.stage, immersion: h.immersion, enableMotion: false),
                TickerMode(enabled: pageVisible, child: EvHomePage(enableAnimations: enableAnimations)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final boxFirst in [true, false]) {
    testWidgets('两端按分区首次出现排货架，推荐不占首排焦点 (合集在前 $boxFirst)', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final data = _buildRichHomeData(ShelfSort.added);
      final kinds = [
        ZoneKind.other,
        ZoneKind.series,
        if (boxFirst) ZoneKind.collections,
        ZoneKind.anime,
        ZoneKind.collections,
      ];
      final home = HomeData(
        zones: [
          for (final (i, kind) in kinds.indexed)
            ZoneTile(id: 'z$i', name: kind.name, kind: kind, iconKey: 'film', colorSlot: i, total: 1, unit: '部'),
        ],
        collections: data.collections,
        anime: data.anime,
        series: const HomeShelf(id: 'empty', title: '空', items: []),
        recentMovies: data.recentMovies,
        recommendations: boxFirst ? const [] : [data.recommendations.last],
      );
      final h = _createHarness(homeBuilder: (_) async => home);
      addTearDown(h.dispose);
      final phone = mapPhoneHomeState(
        home: home,
        loading: false,
        error: null,
        isConnectionFailure: false,
        showingError: false,
        emptyLibraries: false,
        account: h.accounts.snapshot,
        zones: home.zones,
        triedAddressCount: 1,
        resumeLineOf: resumeCaption,
      );
      final order = boxFirst ? ['col_1', 'an_1', 'rm_1'] : ['an_1', 'col_1', 'rm_1'];
      expect(phone.shelves.map((s) => s.items.first.id), order);
      final heroId = boxFirst ? 'col_1' : data.recommendations.last.card.id;
      expect(phone.hero!.card.id, heroId);
      if (!boxFirst) expect(phone.hero!.metaItems, contains('180 分钟'));

      await tester.pumpWidget(_wrapHome(h));
      await tester.pumpAndSettle();
      final hero = tester.widget<EvHero>(find.byType(EvHero));
      expect(hero.active!.card.id, heroId);
      final first = tester.widget<EvShelf>(find.byType(EvShelf).first);
      expect(first.items.first.id, order.first);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(first.cardFocusNodeBuilder!(0)!.hasFocus, isTrue);
      if (!boxFirst) {
        // 只有一条推荐，但首排有两张卡。返回首排时不能被推荐数量截断。
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(first.cardFocusNodeBuilder!(1)!.hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(first.cardFocusNodeBuilder!(1)!.hasFocus, isTrue);
      }

      final scroll = tester.widget<ScrollView>(find.byKey(const Key('ev_home_scroller'))).controller!;
      final ids = <String>{};
      for (var step = 0; step < 12; step++) {
        ids.addAll(tester.widgetList<EvShelf>(find.byType(EvShelf)).map((s) => s.items.first.id));
        if (scroll.position.extentAfter == 0) break;
        scroll.jumpTo(scroll.offset + scroll.position.extentAfter.clamp(0, 350));
        await tester.pump();
      }
      expect(ids.toList(), order);
    });
  }

  testWidgets('playback refresh invalidates the home cache without resetting scroll or showing a skeleton', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final refreshed = Completer<HomeData>();
    var calls = 0;
    final original = _buildRichHomeData(ShelfSort.added);
    final h = _createHarness(homeBuilder: (_) async =>
        ++calls == 1 ? original : refreshed.future);
    addTearDown(h.dispose);
    await tester.pumpWidget(_wrapHome(h));
    await tester.pumpAndSettle();
    final scroller = tester.widget<ScrollView>(find.byKey(const Key('ev_home_scroller')));
    scroller.controller!.jumpTo(300);
    await tester.pumpAndSettle();
    final offset = scroller.controller!.offset;

    final otherEvents = PlaybackEventBus();
    addTearDown(otherEvents.close);
    final otherSession = EmbyViewServices(
      preferences: h.prefs,
      accounts: h.accounts,
      sessionId: 'different-session',
      data: h.data,
      playback: h.playback,
      playbackEvents: otherEvents,
    );
    otherEvents.emit(const PlaybackEnded([PlayTarget(itemId: 'x')]));
    await tester.pump();
    expect(calls, 1);
    expect(h.shell.homeCache.cachedHomeFor(otherSession), isNull);
    expect(h.shell.homeCache.cachedHomeFor(h.services), isNotNull);

    h.playbackEvents.emit(const PlaybackEnded([PlayTarget(itemId: 'x')]));
    await tester.pump();
    expect(calls, 2);
    expect(h.shell.homeCache.cachedHomeFor(h.services), isNull);
    expect(find.byKey(const Key('ev_home_skeletons')), findsNothing);
    expect(scroller.controller!.offset, offset);

    refreshed.complete(_buildRichHomeData(ShelfSort.score));
    await tester.pumpAndSettle();
    expect(h.shell.homeCache.cachedHomeFor(h.services), isNotNull);
    expect(scroller.controller!.offset, offset);
    // Scroll down to the lazily-built anime shelf to verify updated data.
    await tester.scrollUntilVisible(
      find.text('高分番剧一'),
      400,
      scrollable: find.descendant(
        of: find.byKey(const Key('ev_home_scroller')),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.text('高分番剧一'), findsOneWidget);
  });

  testWidgets('a hidden home defers playback refresh until it owns the stage again', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = _createHarness();
    addTearDown(h.dispose);
    await tester.pumpWidget(_wrapHome(h));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_wrapHome(h, pageVisible: false));
    await tester.pumpAndSettle();
    h.stage.setMode(EvStageMode.detail);
    h.playbackEvents.emit(const PlaybackEnded([PlayTarget(itemId: 'x')]));
    h.playbackEvents.emit(const PlaybackEnded([PlayTarget(itemId: 'y')]));
    await tester.pumpAndSettle();
    expect(h.stage.mode, EvStageMode.detail);
    expect(h.data.homeCalls, [ShelfSort.added]);
    await tester.pumpWidget(_wrapHome(h));
    await tester.pumpAndSettle();
    expect(h.data.homeCalls, [ShelfSort.added, ShelfSort.added]);
    expect(h.stage.mode, EvStageMode.hero);
    expect(find.byKey(const Key('ev_home_skeletons')), findsNothing);
  });

  testWidgets('returning to home without playback or data change does not reload or clear cache', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = _createHarness();
    addTearDown(h.dispose);
    await tester.pumpWidget(_wrapHome(h));
    await tester.pumpAndSettle();
    final scroller = tester.widget<ScrollView>(find.byKey(const Key('ev_home_scroller')));
    scroller.controller!.jumpTo(240);
    await tester.pumpAndSettle();
    final offset = scroller.controller!.offset;
    expect(h.data.homeCalls, [ShelfSort.added]);
    expect(h.shell.homeCache.cachedHomeFor(h.services), isNotNull);

    // Hide home (e.g. open detail) without playback, then return.
    await tester.pumpWidget(_wrapHome(h, pageVisible: false));
    await tester.pumpAndSettle();
    expect(h.shell.homeCache.cachedHomeFor(h.services), isNotNull);

    await tester.pumpWidget(_wrapHome(h));
    await tester.pumpAndSettle();
    expect(h.data.homeCalls, [ShelfSort.added]);
    expect(h.shell.homeCache.cachedHomeFor(h.services), isNotNull);
    expect(scroller.controller!.offset, offset);
  });

  testWidgets('shell cachedHomeFor reads the same HomeCache as HomePage and isolates by account', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = _createHarness();
    addTearDown(h.dispose);
    await tester.pumpWidget(_wrapHome(h));
    await tester.pumpAndSettle();

    final viaLogicCache = h.shell.homeCache.cachedHomeFor(h.services);
    final viaShellRead = h.shell.cachedHomeFor(h.services.sessionId, h.data);
    expect(viaLogicCache, isNotNull);
    expect(viaShellRead, same(viaLogicCache));

    // Different session or data owner cannot read the cached home.
    final otherData = _FakeHomeData(builder: (sort) async => _buildRichHomeData(sort));
    expect(h.shell.cachedHomeFor('other-session', h.data), isNull);
    expect(h.shell.cachedHomeFor(h.services.sessionId, otherData), isNull);

    h.shell.clearHomeCache();
    expect(h.shell.cachedHomeFor(h.services.sessionId, h.data), isNull);
    expect(h.shell.homeCache.cachedHomeFor(h.services), isNull);
  });

  testWidgets('offline notice capsule retry reloads home without secondary failover probe', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var failNext = false;
    final h = _createHarness(
      initialPrefs: const LocalPreferences(autoSwitchServerAddress: true),
      homeBuilder: (sort) async {
        if (failNext) throw const EmbyViewFailure('连不上服务器', code: 'network');
        return _buildRichHomeData(sort);
      },
    );
    addTearDown(h.dispose);
    await tester.pumpWidget(_wrapHome(h));
    await tester.pumpAndSettle();
    expect(h.data.homeCalls.length, 1);
    expect(h.accounts.probeCalls, 0);

    failNext = true;
    h.shell.onRetryHome!();
    await tester.pumpAndSettle();
    expect(h.data.homeCalls.length, 2);
    expect(h.accounts.probeCalls, 0);
  });

  group('C3.9 & C3.10 EvHomePage, EvHero, EvFeaturedWall', () {
    testWidgets(
      'renders hero metadata with EvMediaActions (no dots), follows first-row focus, and renders sections in order',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness();
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapHome(h, enableAnimations: false));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Hero content wrapped in EvOnImage, no pagination dots, uses EvMediaActions.
        final heroFinder = find.byKey(const Key('ev_hero'));
        expect(heroFinder, findsOneWidget);
        expect(find.byType(EvHero), findsOneWidget);
        expect(
          find.descendant(of: heroFinder, matching: find.byType(EvOnImage)),
          findsOneWidget,
        );
        expect(find.byKey(const Key('ev_hero_dots')), findsNothing);
        expect(find.byKey(const Key('ev_hero_actions')), findsOneWidget);
        expect(find.byType(EvMediaActions), findsOneWidget);
        expect(find.byType(EvPlayButton), findsOneWidget);

        // First recommendation driven by continueWatching[0].
        expect(find.byKey(const ValueKey<String>('ev_hero_logo_home_test_logo_hero_resume')), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.byType(EvScoreBadge)), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.text('9.2')), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_uhd4k'))), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.text('5.1')), findsOneWidget);
        expect(find.byKey(const Key('ev_hero_overview')), findsOneWidget);
        expect(find.byKey(const Key('ev_hero_resume_line')), findsOneWidget);
        expect(h.stage.activeBackdropKey, contains('home_test_bg_hero_resume'));

        // Verify sections exist in strict top-to-bottom order and match expected card styles.
        const sectionKeys = [
          Key('ev_home_section_continue'),
          Key('ev_home_section_featured_wall'),
          Key('ev_home_section_recent'),
          Key('ev_home_section_series'),
          Key('ev_home_section_anime'),
          Key('ev_home_section_docs'),
          Key('ev_home_section_collections'),
        ];
        final expectedStyles = <Key, EvCardStyle>{
          Key('ev_home_section_continue'): EvCardStyle.landscape,
          Key('ev_home_section_recent'): EvCardStyle.poster,
          Key('ev_home_section_anime'): EvCardStyle.poster,
          Key('ev_home_section_series'): EvCardStyle.poster,
          Key('ev_home_section_collections'): EvCardStyle.collection,
          Key('ev_home_section_docs'): EvCardStyle.landscape,
        };
        final homeController = tester.widget<ScrollView>(find.byKey(const Key('ev_home_scroller'))).controller!;
        final homeScrollable = find.descendant(
          of: find.byKey(const Key('ev_home_scroller')),
          matching: find.byType(Scrollable),
        ).first;

        homeController.jumpTo(0);
        await tester.pump();
        double prevDocTop = tester.getTopLeft(heroFinder).dy;
        for (final k in sectionKeys) {
          final finder = find.byKey(k);
          if (finder.evaluate().isEmpty) {
            await tester.scrollUntilVisible(finder, 350, scrollable: homeScrollable);
          }
          await tester.ensureVisible(finder);
          await tester.pump();
          expect(finder, findsOneWidget, reason: 'Expected section $k');
          final docTop = homeController.offset + tester.getTopLeft(finder).dy;
          expect(docTop, greaterThan(prevDocTop), reason: 'Section $k should appear below previous section');
          prevDocTop = docTop;
          final expectedStyle = expectedStyles[k];
          if (expectedStyle != null) {
            expect(tester.widget<EvShelf>(finder).style, expectedStyle);
          }
        }
      },
    );

    testWidgets(
      'hero height equals 100vh - peek and lays out cleanly at 1440x900 and 2560x1440',
      (tester) async {
        for (final size in const [Size(1440, 900), Size(2560, 1440)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final h = _createHarness();
          await tester.pumpWidget(_wrapHome(h, size: size, enableAnimations: false));
          await tester.pumpAndSettle();

          final scale = EvScale.fromSize(size);
          final expectedHeroHeight = scale.vh(100) - scale.peek;
          final heroRect = tester.getRect(find.byKey(const Key('ev_hero')));
          expect(heroRect.height, closeTo(expectedHeroHeight, 0.5));
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await h.dispose();
        }
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'renders cleanly in cinema and paper themes, keeping hero onImage light ink and G8 featured wall visible',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness(initialPrefs: const LocalPreferences(theme: ThemeMode.cinema));
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapHome(h, enableAnimations: false));
        await tester.pumpAndSettle();

        // Switch to paper theme.
        await h.prefs.update(const LocalPreferences(theme: ThemeMode.paper));
        await tester.pumpAndSettle();

        // Hero still uses EvOnImage with light onImage ink even in paper theme.
        final metaCtx = tester.element(find.byKey(const Key('ev_hero_meta')));
        final heroTheme = EvTheme.of(metaCtx);
        expect(heroTheme.isPaper, isTrue);
        expect(heroTheme.onImage, isTrue);
        expect(heroTheme.ink, const Color(0xFFF5F5F7));

        // Scrolling to the G8 featured wall renders cleanly in paper theme.
        final homeScrollable = find.descendant(
          of: find.byKey(const Key('ev_home_scroller')),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('ev_home_section_featured_wall')),
          400,
          scrollable: homeScrollable,
        );
        expect(find.byType(EvFeaturedWall), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'reloads on seriesSort change, navigates to featured wall/detail, syncs scroll, and opens EvPlayer with origin & art',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final openedDetails = <String>[];
        final h = _createHarness(onOpenDetail: openedDetails.add);
        addTearDown(h.dispose);

        Rect? capturedOrigin;
        CardArtwork? capturedArt;
        final prevBuilder = EvPlayer.pageBuilder;
        EvPlayer.pageBuilder = (context, session, {origin, art}) {
          capturedOrigin = origin;
          capturedArt = art;
          return GestureDetector(
            key: const Key('test_player_page'),
            onTap: () => Navigator.of(context).pop(),
            child: const ColoredBox(color: Color(0xFF000000)),
          );
        };
        addTearDown(() => EvPlayer.pageBuilder = prevBuilder);

        await tester.pumpWidget(_wrapHome(h, enableAnimations: false));
        await tester.pumpAndSettle();
        expect(h.data.homeCalls, [ShelfSort.added]);

        // 1. Hero info button calls shell.onOpenDetail.
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('ev_hero_actions')),
            matching: find.bySemanticsLabel('详情'),
          ),
        );
        await tester.pump();
        expect(openedDetails, ['hero_resume']);

        // 2. Hero play button calls EvPlayer.open with origin and art.
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('ev_hero_actions')),
            matching: find.byType(EvPlayButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('test_player_page')), findsOneWidget);
        expect(h.playback.openedTargets.single.itemId, 'ep_frieren_9');
        expect(capturedOrigin, isNotNull);
        expect(capturedOrigin!.width, greaterThan(0));
        expect(capturedArt, isNotNull);
        expect(capturedArt!.logo?.cacheKey, 'home_test_logo_hero_resume');

        // Dismiss player route.
        await tester.tap(find.byKey(const Key('test_player_page')));
        await tester.pumpAndSettle();

        expect(h.data.homeCalls, [ShelfSort.added, ShelfSort.added]);

        // 3. Changing preferences.seriesSort re-requests data.home(seriesSort: ShelfSort.score).
        await h.prefs.update(const LocalPreferences(seriesSort: ShelfSort.score));
        await tester.pumpAndSettle();
        expect(h.data.homeCalls, [ShelfSort.added, ShelfSort.added, ShelfSort.score]);

        // 4. Scrolling updates stage.scrollProgress and shell.topFade.
        await tester.drag(find.byKey(const Key('ev_home_scroller')), const Offset(0, -450));
        await tester.pumpAndSettle();
        expect(h.stage.scrollProgress, greaterThan(0.5));
        expect(h.shell.scrolled, isTrue);
        expect(h.shell.topFade, greaterThan(0.5));

        final homeScrollable = find.descendant(
          of: find.byKey(const Key('ev_home_scroller')),
          matching: find.byType(Scrollable),
        ).first;

        // 5. Clicking the G8 featured wall opens the active group's poster wall.
        final featuredWall = find.byKey(const Key('ev_home_section_featured_wall'));
        await tester.scrollUntilVisible(featuredWall, 350, scrollable: homeScrollable);
        await tester.pumpAndSettle();
        await tester.tap(featuredWall);
        await tester.pump();
        expect(h.shell.current, isA<EvWallDestination>());
        final wallDest = h.shell.current as EvWallDestination;
        expect(wallDest.query.scope, isA<FeatureWallScope>());
        h.shell.goHome();

        // Scroll to anime shelf to verify seriesSort=score content.
        await tester.scrollUntilVisible(find.text('高分番剧一'), 400, scrollable: homeScrollable);
        expect(find.text('高分番剧一'), findsOneWidget);
        expect(find.text('评分最高'), findsWidgets);
      },
    );

    testWidgets(
      'featured wall filters out non-portrait posters and pauses wall animation when scrolled off-screen',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness();
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapHome(h, enableAnimations: true));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final scroller = tester.widget<ScrollView>(find.byKey(const Key('ev_home_scroller'))).controller!;
        final homeScrollable = find.descendant(
          of: find.byKey(const Key('ev_home_scroller')),
          matching: find.byType(Scrollable),
        ).first;
        final featureFinder = find.byKey(const Key('ev_home_section_featured_wall'));

        // Scroll featured wall into view -> mounts, filters portrait posters, and animates.
        await tester.scrollUntilVisible(featureFinder, 350, scrollable: homeScrollable);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final state = tester.state<EvFeaturedWallState>(featureFinder);
        expect(state.isWallAnimating, isTrue);

        // Scroll featured wall completely above the viewport -> pauses animation (or unmounts lazily).
        scroller.jumpTo(scroller.position.maxScrollExtent);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        if (featureFinder.evaluate().isNotEmpty) {
          expect(state.isWallAnimating, isFalse);
        }
      },
    );

    testWidgets(
      'shows loading skeletons while fetching and skips empty sections automatically',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final completer = Completer<HomeData>();
        final h = _createHarness(homeBuilder: (_) => completer.future);
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapHome(h, enableAnimations: false));
        await tester.pump();

        expect(find.byKey(const Key('ev_home_skeletons')), findsOneWidget);
        expect(find.byType(EvShelfSkeleton), findsNWidgets(3));

        // Complete with partial data (only recentMovies present; other 8 sections empty).
        completer.complete(
          HomeData(
            recommendations: [
              HomeRecommendation(
                card: _makeCard(id: 'only_hero', title: '唯一推荐'),
                reason: RecommendationReason.daily,
              ),
            ],
            recentMovies: HomeShelf(
              id: 'movie',
              title: '电影',
              items: [_makeCard(id: 'only_m', title: '唯一电影')],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_home_skeletons')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_recent')), findsOneWidget);
        expect(find.byKey(const Key('ev_home_section_continue')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_zones')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_short_feature')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_anime')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_dv_feature')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_series')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_collections')), findsNothing);
        expect(find.byKey(const Key('ev_home_section_docs')), findsNothing);
      },
    );

    testWidgets(
      'handles null data safely, resolves GUID zone metadata, avoids full-page hover rebuild, exposes refresh error banner, clears on session switch, and suppresses paper scrolled video',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final prefs = _FakePreferences(const LocalPreferences(theme: ThemeMode.paper, backgroundVideo: true));
        final accounts = _FakeAccounts();
        final playback = _FakePlayback();
        final immersionBackend = _FakeImmersionPlayback();
        final stage = EvStageController();
        final shell = EvShellController(
          zones: const [
            ZoneTile(id: 'lib-guid-anime-01', name: '新番馆', iconKey: 'nav_anime', colorSlot: 0, total: 20, unit: '部'),
          ],
        );

        // 1. services.data == null -> renders safe empty state without crashing on home!.
        final nullServices = EmbyViewServices(
          preferences: prefs,
          accounts: accounts,
          sessionId: 'sess-empty',
          data: null,
          playback: playback,
          immersion: immersionBackend,
        );
        final immersion = Immersion(stage: stage, services: nullServices);
        addTearDown(() async {
          immersion.dispose();
          stage.dispose();
          shell.dispose();
          await immersionBackend.close();
          await prefs.close();
          await accounts.close();
        });

        Widget buildWith(EmbyViewServices services) => MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1440, 900)),
            child: EvThemeScope(
              preferences: prefs,
              child: EvScope(
                services: services,
                stage: stage,
                immersion: immersion,
                shell: shell,
                child: Scaffold(
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      EvStage(controller: stage, immersion: immersion, enableMotion: false),
                      const EvHomePage(enableAnimations: false),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildWith(nullServices));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_home_empty')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Bind session 1 with real GUID libraryId in hero recommendation.
        var failNext = false;
        final data1 = _FakeHomeData(
          builder: (sort) async {
            if (failNext) throw Exception('refresh failed');
            return HomeData(
              recommendations: [
                HomeRecommendation(
                  card: _makeCard(
                    id: 'guid_hero',
                    title: 'GUID 番剧推荐',
                    kind: MediaKind.series,
                    libraryId: 'lib-guid-anime-01',
                  ),
                  reason: RecommendationReason.daily,
                ),
              ],
              recentMovies: HomeShelf(
                id: 'recent',
                title: '最近添加',
                items: [_makeCard(id: 'm1', title: '电影甲'), _makeCard(id: 'm2', title: '电影乙')],
              ),
              series: HomeShelf(
                id: 'series',
                title: '剧集',
                items: [_makeCard(id: 's1', title: '剧集甲', kind: MediaKind.series)],
              ),
            );
          },
        );
        final services1 = EmbyViewServices(
          preferences: prefs,
          accounts: accounts,
          sessionId: 'sess-1',
          data: data1,
          playback: playback,
          immersion: immersionBackend,
        );
        unawaited(immersion.rebind(services1));
        await tester.pumpWidget(buildWith(services1));
        await tester.pumpAndSettle();

        // Non-continue hero omits redundant library/year reason pill.
        expect(find.byKey(const Key('ev_hero_reason')), findsNothing);

        // 3. Hovering a card does not trigger full-page EvHomePage rebuild.
        var homeRebuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          prevHook?.call(e, builtOnce);
          if (e.widget is EvHomePage) homeRebuilds++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prevHook);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        final recentCard = find.descendant(of: find.byKey(const Key('ev_home_section_recent')), matching: find.byType(EvCard)).first;
        await mouse.moveTo(tester.getCenter(recentCard));
        await tester.pump(const Duration(milliseconds: 450));
        await mouse.moveTo(const Offset(10, 10));
        await tester.pump(const Duration(milliseconds: 100));
        expect(homeRebuilds, 0);

        // 4. Paper theme scrolled down hover does not request background video (allowVideo: false).
        data1.themeMediaCalls.clear();
        await tester.drag(find.byKey(const Key('ev_home_scroller')), const Offset(0, -500));
        await tester.pumpAndSettle();
        await tester.ensureVisible(recentCard);
        await tester.pumpAndSettle();
        await mouse.moveTo(tester.getCenter(recentCard));
        await tester.pump(const Duration(seconds: 2));
        expect(data1.themeMediaCalls, isEmpty);
        await mouse.moveTo(const Offset(10, 10));
        await tester.pump(const Duration(milliseconds: 50));

        // 5. Refresh failure keeps existing sections and triggers W7.4 offline notice capsule.
        failNext = true;
        await prefs.update(const LocalPreferences(theme: ThemeMode.paper, seriesSort: ShelfSort.score));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_home_sections')), findsOneWidget);
        expect(find.byKey(const Key('ev_home_error')), findsNothing);
        expect(shell.notice?.kind, EvNoticeKind.offline);

        failNext = false;
        shell.triggerConnectionRetry();
        await tester.pumpAndSettle();
        expect(shell.notice, isNull);

        // 6. Switching sessionId clears previous _home and enters loading skeletons immediately.
        final sess2Completer = Completer<HomeData>();
        final data2 = _FakeHomeData(builder: (_) => sess2Completer.future);
        final services2 = EmbyViewServices(
          preferences: prefs,
          accounts: accounts,
          sessionId: 'sess-2',
          data: data2,
          playback: playback,
          immersion: immersionBackend,
        );
        unawaited(immersion.rebind(services2));
        await tester.pumpWidget(buildWith(services2));
        await tester.pump();
        expect(find.byKey(const Key('ev_home_skeletons')), findsOneWidget);
        expect(find.byKey(const Key('ev_home_sections')), findsNothing);

        sess2Completer.complete(
          HomeData(
            recommendations: [
              HomeRecommendation(card: _makeCard(id: 's2_h', title: '新会话推荐'), reason: RecommendationReason.daily),
            ],
            recentMovies: HomeShelf(id: 'r2', title: '电影', items: [_makeCard(id: 's2_m', title: '新会话电影')]),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('新会话电影'), findsWidgets);

        // 7. Standalone EvHero favorite button invokes onToggleFavorite callback.
        var favTaps = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1440, 900)),
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                child: EvHero(
                  recommendations: [
                    HomeRecommendation(
                      card: _makeCard(id: 'fav_test', title: '片单测试'),
                      reason: RecommendationReason.daily,
                    ),
                  ],
                  enableAnimations: false,
                  onToggleFavorite: (_, _) => favTaps++,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('ev_hero_actions')),
            matching: find.byType(EvToggleIconButton),
          ),
        );
        await tester.pump();
        expect(favTaps, 1);
      },
    );

    testWidgets(
      'EvFeaturedWall distributes portrait posters across tilted columns',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final sixCards = [for (var i = 0; i < 6; i++) _makeCard(id: 'short_$i', title: '高分短片 $i', posterAspect: 2 / 3)];
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1440, 900)),
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                child: Scaffold(
                  body: Center(
                    child: EvFeaturedWall(
                      groups: [
                        FeatureSpread(
                          feature: HomeFeature.shortHighRated,
                          posters: sixCards,
                          total: sixCards.length,
                          query: _featureQuery(HomeFeature.shortHighRated),
                        ),
                      ],
                      enableAnimations: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final wallImages = tester.widgetList<Image>(
          find.descendant(
            of: find.byKey(const Key('ev_featured_wall_grid_shortHighRated')),
            matching: find.byType(Image),
          ),
        );
        expect(wallImages, isNotEmpty);
        expect(find.text('两小时内'), findsOneWidget);
      },
    );

    testWidgets(
      'keyboard focus on home row 1 keeps page at top and swaps hero, second Down moves below, and Up returns to hero play',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness();
        addTearDown(h.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1440, 900)),
              child: Scaffold(
                body: EvShell(
                  services: h.services,
                  controller: h.shell,
                  stage: h.stage,
                  immersion: h.immersion,
                  configureWindow: false,
                  enableStageMotion: false,
                  homeBuilder: (_) => const EvHomePage(enableAnimations: false),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scroller = tester.widget<ScrollView>(find.byKey(const Key('ev_home_scroller'))).controller!;
        final heroFinder = find.byKey(const Key('ev_hero'));
        expect(scroller.offset, closeTo(0.0, 0.5));

        // Cold-start focus is on hero ▶.
        expect(
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvPlayButton>(),
          isNotNull,
        );

        // ArrowDown focuses first row card without scrolling down.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(scroller.offset, closeTo(0.0, 0.5));
        expect(
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id,
          'hero_resume',
        );

        // ArrowRight moves to 2nd card in row 1 -> stays at top, hero & stage follow immediately.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(scroller.offset, closeTo(0.0, 0.5));
        expect(
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id,
          'cw_2',
        );
        expect(find.descendant(of: heroFinder, matching: find.text('星际穿越')), findsOneWidget);
        expect(h.stage.activeBackdropKey, contains('home_test_bg_cw_2'));

        // ArrowUp returns focus to hero ▶ while keeping hero on cw_2.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvPlayButton>(),
          isNotNull,
        );
        expect(find.descendant(of: heroFinder, matching: find.text('星际穿越')), findsOneWidget);

        // ArrowDown from hero returns directly to cw_2 (currently displayed card in row 1).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id,
          'cw_2',
        );

        // Reloading home preserves lead card hero synchronization.
        h.shell.onRetryHome?.call();
        await tester.pumpAndSettle();
        expect(h.stage.activeBackdropKey, contains('home_test_bg_cw_2'));
      },
    );

    testWidgets(
      'R5 hero uses unified EvSpecBadgeRow (gold 4K, Dolby Vision, Dolby Atmos) instead of text EvQualityBadge pills',
      (tester) async {
        tester.view.physicalSize = const Size(1728, 945);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final h = _createHarness(
          homeBuilder: (_) async => HomeData(
            recommendations: [
              HomeRecommendation(
                card: _makeCard(
                  id: 'rec_4k',
                  title: '沙丘 2',
                  quality: const MediaQuality(
                    resolution: '4K',
                    videoRange: '杜比视界',
                    audioLabel: 'Dolby Atmos',
                  ),
                ),
                reason: RecommendationReason.daily,
              ),
            ],
          ),
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapHome(h, enableAnimations: false));
        await tester.pumpAndSettle();

        final meta = find.byKey(const Key('ev_hero_meta'));
        expect(find.descendant(of: meta, matching: find.byKey(const Key('ev_spec_badge_uhd4k'))), findsOneWidget);
        expect(find.descendant(of: meta, matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))), findsOneWidget);
        expect(find.descendant(of: meta, matching: find.byKey(const Key('ev_spec_badge_dolbyAtmos'))), findsOneWidget);
        expect(find.descendant(of: meta, matching: find.byType(EvQualityBadge)), findsNothing);
        expect(find.descendant(of: meta, matching: find.text('杜比视界')), findsNothing);
      },
    );
  });
}
