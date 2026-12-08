import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

import 'tv_test_helpers.dart';

class _FakePreviewRef implements PreviewRef {
  const _FakePreviewRef(this.id, this.name);
  @override final String id, name;
  @override Duration? get duration => const Duration(minutes: 2);
}

class _SpyImmersion extends FakeTvImmersion {
  final _changes = StreamController<ImmersionSnapshot>.broadcast(sync: true);
  ImmersionSnapshot _snapshot = const ImmersionSnapshot();
  final List<PreviewRef?> playedThemes = [];
  final List<bool> muteCalls = [];

  @override ImmersionSnapshot get snapshot => _snapshot;
  @override Stream<ImmersionSnapshot> get changes => _changes.stream;

  @override
  Future<void> playTheme(PreviewRef? song) async {
    playedThemes.add(song);
    _snapshot = ImmersionSnapshot(theme: song == null ? PreviewState.idle : PreviewState.ready, themeMuted: _snapshot.themeMuted);
    _changes.add(_snapshot);
  }

  @override
  Future<void> setThemeMuted(bool muted) async {
    muteCalls.add(muted);
    _snapshot = ImmersionSnapshot(theme: _snapshot.theme, themeMuted: muted);
    _changes.add(_snapshot);
  }

  @override
  Future<void> stop() async {
    await super.stop();
    _snapshot = const ImmersionSnapshot(theme: PreviewState.idle);
    _changes.add(_snapshot);
  }

  void emit(ImmersionSnapshot snap) {
    _snapshot = snap;
    _changes.add(snap);
  }

  Future<void> close() => _changes.close();
}

class _FakeWallListing implements WallListing {
  _FakeWallListing(this._items) : info = WallInfo(total: _items.length);
  final List<MediaCard> _items;
  @override final WallInfo info;
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    if (offset >= _items.length) return Page(items: const [], total: _items.length);
    final end = (offset + limit).clamp(0, _items.length);
    return Page(items: _items.sublist(offset, end), total: _items.length, nextOffset: end < _items.length ? end : null);
  }
}

class _MockTvData extends FakeTvData {
  _MockTvData({
    this.homeData = const HomeData(),
    this.failHomeOnce = false,
    Map<String, ThemeMedia>? themes,
    Map<String, ZoneData>? zoneDataById,
    this.failRandom = false,
    this.homeCompleter,
  }) : _themes = themes ?? const {},
       _zoneDataById = zoneDataById ?? const {};

  HomeData homeData;
  bool failHomeOnce;
  bool failRandom;
  bool failFavorite = false;
  List<ZoneTile> secondaryZones = const [];
  MediaCard? randomCard;
  Completer<HomeData>? homeCompleter;
  final Map<String, ThemeMedia> _themes;
  final Map<String, ZoneData> _zoneDataById;
  final List<String> themeMediaCalls = [];
  final List<String> zoneCalls = [];
  final List<({String id, bool favorite})> favoriteCalls = [];
  int randomCalls = 0;

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async {
    if (homeCompleter != null) return homeCompleter!.future;
    if (failHomeOnce) {
      failHomeOnce = false;
      throw const EmbyViewFailure('测试首页网络中断');
    }
    return homeData;
  }

  @override
  Future<ZoneData> zone(String zoneId) async {
    zoneCalls.add(zoneId);
    final found = _zoneDataById[zoneId];
    if (found == null) throw EmbyViewFailure('分区 $zoneId 不存在', code: 'zone_missing');
    return found;
  }

  @override
  Future<MediaCard?> randomInZone(String zoneId) async {
    randomCalls++;
    if (failRandom) throw const EmbyViewFailure('随机接口超时');
    return randomCard;
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    themeMediaCalls.add(itemId);
    return _themes[itemId] ?? const ThemeMedia();
  }

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    favoriteCalls.add((id: itemId, favorite: favorite));
    if (failFavorite) throw const EmbyViewFailure('收藏写入失败', code: 'network');
  }

  @override
  Future<List<ZoneTile>> zones() async => secondaryZones;

  @override
  Future<WallListing> openWall(WallQuery query) async => _FakeWallListing(const []);

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();
}

CardArtwork _art(String id, {bool withLogo = true}) {
  final bg = SpyArtworkRef('${id}_bg');
  final thumb = SpyArtworkRef('${id}_thumb');
  final poster = SpyArtworkRef('${id}_poster');
  final logo = withLogo ? SpyArtworkRef('${id}_logo') : null;
  return CardArtwork(
    stage: ArtworkPlan(layers: [ArtworkLayer(source: bg, fit: ArtworkFit.cover)]),
    landscape: ArtworkPlan(layers: [ArtworkLayer(source: thumb, fit: ArtworkFit.cover)]),
    poster: ArtworkPlan(layers: [ArtworkLayer(source: poster, fit: ArtworkFit.cover)]),
    backdrops: [bg],
    logo: logo,
  );
}

const WallQuery _movieWallQuery = (
  scope: WallScope.zone('movie'),
  sort: WallSort.added,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

const WallQuery _animeWallQuery = (
  scope: WallScope.zone('anime'),
  sort: WallSort.added,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

HomeData _sampleHomeData() {
  final inception = MediaCard(
    id: '22749',
    kind: MediaKind.movie,
    title: '盗梦空间',
    year: 2010,
    score: 8.8,
    genres: const ['动作', '科幻'],
    duration: const Duration(minutes: 148),
    rating: 'PG-13',
    overview: '道姆·柯布与同事在一次针对能源大亨的盗梦行动中失败，反被齐藤利用。',
    quality: const MediaQuality(resolution: '4K', videoRange: '杜比视界', audioLabel: '5.1'),
    favorite: false,
    art: _art('22749'),
  );
  final odyssey = MediaCard(
    id: '70224',
    kind: MediaKind.movie,
    title: '奥德赛',
    year: 2026,
    score: 8.9,
    genres: const ['史诗', '冒险'],
    duration: const Duration(minutes: 152),
    overview: '奥德修斯返乡的十年漂泊史诗。',
    art: _art('70224', withLogo: false),
  );
  final anime = MediaCard(
    id: '20725',
    kind: MediaKind.series,
    title: '王者天下',
    year: 2012,
    score: 7.7,
    genres: const ['动作冒险', '动画'],
    childCount: 5,
    art: _art('20725'),
  );
  final series = MediaCard(
    id: '60077',
    kind: MediaKind.series,
    title: '绝命毒师',
    year: 2008,
    score: 9.5,
    genres: const ['犯罪', '剧情'],
    art: _art('60077'),
  );
  final box = MediaCard(
    id: 'box_1',
    kind: MediaKind.collection,
    title: '指环王三部曲',
    childCount: 3,
    art: _art('box_1'),
  );
  final doc = MediaCard(
    id: 'doc_1',
    kind: MediaKind.movie,
    title: '地球脉动',
    year: 2023,
    genres: const ['纪录'],
    art: _art('doc_1'),
  );

  final resumeInception = ResumeCard(
    card: inception,
    target: const PlayTarget(itemId: '22749', startAt: Duration(minutes: 105)),
    position: const Duration(minutes: 105),
    duration: const Duration(minutes: 148), // 105/148 = 71%
  );

  return HomeData(
    recommendations: [
      HomeRecommendation(card: inception, reason: RecommendationReason.continueWatching, resume: resumeInception),
      HomeRecommendation(card: odyssey, reason: RecommendationReason.daily),
    ],
    continueWatching: [resumeInception],
    zones: const [
      ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 12, unit: '部', episodeTotal: 240),
      ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 733, unit: '部'),
    ],
    shortHighRated: FeatureSpread(
      feature: HomeFeature.shortHighRated,
      posters: [inception, odyssey],
      total: 42,
      query: (scope: const WallScope.feature(HomeFeature.shortHighRated), sort: WallSort.score, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
    ),
    uhdDolbyVision: FeatureSpread(
      feature: HomeFeature.uhdDolbyVision,
      posters: [inception],
      total: 18,
      query: (scope: const WallScope.feature(HomeFeature.uhdDolbyVision), sort: WallSort.added, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
    ),
    recentMovies: HomeShelf(id: 'recent_movies', title: '最近添加', total: 733, items: [odyssey], more: _movieWallQuery),
    anime: HomeShelf(id: 'anime', title: '番剧', total: 12, items: [anime]),
    series: HomeShelf(id: 'series', title: '剧集', total: 40, items: [series]),
    collections: HomeShelf(id: 'collections', title: '合集', total: 8, items: [box]),
    documentaries: HomeShelf(id: 'documentaries', title: '纪录片', total: 6, items: [doc]),
  );
}

ZoneData _sampleAnimeZoneData() {
  final kingdom = MediaCard(
    id: '20729',
    kind: MediaKind.series,
    title: '王者天下',
    year: 2012,
    score: 7.7,
    genres: const ['动作冒险', '动画'],
    rating: 'TV-MA',
    childCount: 1,
    seasonNumber: 1,
    episodeNumber: 9,
    overview: '时值纪元前——主角生于严苛的战乱之中。',
    art: _art('20729'),
  );
  final orb = MediaCard(
    id: '20725',
    kind: MediaKind.series,
    title: '地。—关于地球的运动—',
    year: 2024,
    score: 9.1,
    genres: const ['历史', '动画'],
    art: _art('20725'),
  );
  final resumeKingdom = ResumeCard(
    card: kingdom,
    target: const PlayTarget(itemId: 'ep_9', startAt: Duration(minutes: 15), seriesId: '20729', episodeNumber: 9),
    position: const Duration(minutes: 15),
    duration: const Duration(minutes: 24), // 63%
  );
  return ZoneData(
    zone: const ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 24, unit: '部'),
    all: _animeWallQuery,
    addedThisMonth: 5,
    recommendations: [
      HomeRecommendation(card: kingdom, reason: RecommendationReason.continueWatching, resume: resumeKingdom),
      HomeRecommendation(card: orb, reason: RecommendationReason.daily),
    ],
    continueWatching: [resumeKingdom],
    latest: HomeShelf(id: 'latest', title: '最近添加', total: 24, items: [orb, kingdom], more: _animeWallQuery),
    highRated: HomeShelf(id: 'high', title: '高分精选', total: 10, items: [orb], more: _animeWallQuery),
    genres: [
      HomeShelf(id: 'action', title: '动作冒险', total: 8, items: [kingdom], more: _animeWallQuery),
    ],
    genreCounts: const [
      FacetOption(value: 'action', label: '动作冒险', count: 8),
      FacetOption(value: 'history', label: '历史', count: 4),
    ],
    collage: List.generate(9, (i) => SpyArtworkRef('col_$i')),
  );
}

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets('C2.2.1 & C2.2.5 Home hero (resume ring %, Paper terracotta->ink focus, detail, favorite, carousel dots) & dual-theme minFont', (tester) async {
    configureTvTestViewport(tester);

    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      final prefs = FakeTvPreferences(LocalPreferences(theme: mode, themeMusic: false, browseBgmMode: BrowseBgmMode.off));
      final accounts = FakeTvAccounts(), idle = FakeTvIdle(), immersion = _SpyImmersion();
      final nav = EvTvNavController(idle: idle);
      final data = _MockTvData(homeData: _sampleHomeData());
      final openedTargets = <PlayTarget>[];

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_${mode.name}',
        data: data,
        immersion: immersion,
        idle: idle,
        openPlayer: (_, target, {origin, art}) async => openedTargets.add(target),
      );

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        navController: nav,
        slots: EvTvShellSlots(
          home: (_, r) => EvTvHomePage(route: r, enableAutoRotate: false),
          detail: (_, r) => Center(child: Text('DETAIL_${r.itemId}', key: const Key('detail_marker'))),
          settings: (_, r) => Center(child: Text('SETTINGS_${r.initialSection}')),
          wall: (_, r) => Center(child: Text('WALL_${r.title}')),
        ),
      )));
      await tester.pumpAndSettle();

      // Verify theme & min font >= 28du.
      expect(EvTheme.of(tester.element(find.byKey(const Key('ev_tv_home_page')))).isPaper, mode == ThemeMode.paper);
      expectTvMinFont(tester);

      // Resume pill shows dynamic 71% (105 / 148) + 继续观看 + 剩 43 分钟.
      expect(find.byKey(const Key('ev_tv_hero_resume_pill')), findsOneWidget);
      expect(find.text('71%'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_hero_play_progress')), findsOneWidget);
      expect(find.text('继续'), findsOneWidget);

      // Paper primary button is focused on initial load -> deep ink #141413; when unfocused -> terracotta #B5532F.
      if (mode == ThemeMode.paper) {
        final focusedPlay = tester.widget<AnimatedContainer>(
          find.descendant(of: find.byKey(const Key('ev_tv_hero_play_btn')), matching: find.byType(AnimatedContainer)).first,
        );
        expect((focusedPlay.decoration! as BoxDecoration).color, const Color(0xFF141413));
      }

      // Move right to Detail, check Paper primary button becomes terracotta #B5532F.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      if (mode == ThemeMode.paper) {
        final unfocusedPlay = tester.widget<AnimatedContainer>(
          find.descendant(of: find.byKey(const Key('ev_tv_hero_play_btn')), matching: find.byType(AnimatedContainer)).first,
        );
        expect((unfocusedPlay.decoration! as BoxDecoration).color, const Color(0xFFB5532F));
      }

      // Move right to Favorite -> OK toggles setFavorite(22749, true).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(data.favoriteCalls, [(id: '22749', favorite: true)]);

      // Move right across carousel dots -> dot 0 -> dot 1 -> OK switches to non-resume Odyssey ('立即播放', no resume ring).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // dot 0
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // dot 1
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_hero_resume_pill')), findsNothing);
      expect(find.text('立即播放'), findsOneWidget);

      // Press OK on dot 0 to return to Inception, then mediaPlayPause plays resume target.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await tester.pump();
      expect(openedTargets.last.itemId, '22749');
      expect(openedTargets.last.startAt, const Duration(minutes: 105));

      // Move left to Detail button and press OK -> navigates to EvTvDetailRoute('22749').
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft); // fav
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft); // detail
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('DETAIL_22749'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      nav.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
      await immersion.close();
    }
  });

  testWidgets('C2.2.2 Browse BGM pill covers all 4 states (off, movieTheme idle, movieTheme playing, preset) & toggles mute', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences(const LocalPreferences(themeMusic: true, browseBgmMode: BrowseBgmMode.off));
    final accounts = FakeTvAccounts(), idle = FakeTvIdle(), immersion = _SpyImmersion();
    final themeCtrl = EvTvHomeThemeController();
    final nav = EvTvNavController(idle: idle);
    final data = _MockTvData(
      homeData: _sampleHomeData(),
      themes: {'22749': const ThemeMedia(songs: [_FakePreviewRef('s1', 'Time')])},
    );
    addTearDown(() async {
      nav.dispose();
      themeCtrl.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
      await immersion.close();
    });

    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      sessionId: 'sess_bgm',
      data: data,
      immersion: immersion,
      idle: idle,
    );

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (_, r) => EvTvHomePage(
          route: r,
          themeController: themeCtrl,
          themeDelay: const Duration(milliseconds: 200),
          enableAutoRotate: false,
        ),
      ),
    )));
    await tester.pumpAndSettle();

    // 1. BrowseBgmMode.off -> hidden.
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsNothing);

    // 2. BrowseBgmMode.movieTheme before theme starts -> hidden.
    await prefs.update(prefs.current.copyWith(browseBgmMode: BrowseBgmMode.movieTheme));
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsNothing);

    // 3. After themeDelay -> movieTheme playing -> shows '主题曲 · 盗梦空间' & vol icon; OK mutes.
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsOneWidget);
    expect(find.text('主题曲 · 盗梦空间'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_bgm_icon_vol')), findsOneWidget);

    // Navigate from Play -> Detail -> Fav -> BGM pill and press OK.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(immersion.muteCalls, [true]);
    expect(find.byKey(const Key('ev_tv_bgm_icon_muted')), findsOneWidget);

    // 4. BrowseBgmMode.preset -> shows '背景音乐 · 夜幕影院'; OK unmutes.
    await prefs.update(prefs.current.copyWith(browseBgmMode: BrowseBgmMode.preset, browseBgmPreset: BrowseBgmPreset.cinemaNight));
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsOneWidget);
    expect(find.text('背景音乐 · 夜幕影院'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(immersion.muteCalls, [true, false]);
    expect(find.byKey(const Key('ev_tv_bgm_icon_vol')), findsOneWidget);
  });

  testWidgets('A2 BGM pill retains focus on natural theme end (no fav misfire) & moves to safe target on off', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences(const LocalPreferences(themeMusic: true, browseBgmMode: BrowseBgmMode.movieTheme));
    final accounts = FakeTvAccounts(), idle = FakeTvIdle(), immersion = _SpyImmersion();
    final themeCtrl = EvTvHomeThemeController();
    final nav = EvTvNavController(idle: idle);
    final data = _MockTvData(
      homeData: _sampleHomeData(),
      themes: {'22749': const ThemeMedia(songs: [_FakePreviewRef('s1', 'Time')])},
    );
    addTearDown(() async {
      nav.dispose();
      themeCtrl.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
      await immersion.close();
    });

    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      sessionId: 'sess_bgm_focus_guard',
      data: data,
      immersion: immersion,
      idle: idle,
    );

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (_, r) => EvTvHomePage(
          route: r,
          themeController: themeCtrl,
          themeDelay: const Duration(milliseconds: 200),
          enableAutoRotate: false,
        ),
      ),
    )));
    await tester.pumpAndSettle();

    // 1. Theme song starts playing -> BGM pill mounts.
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsOneWidget);

    // 2. D-pad right from Play -> Detail -> Fav -> BGM pill.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    final bgmFocusNode = tester.widget<EvTvFocusable>(find.byKey(const Key('ev_tv_hero_bgm_pill'))).focusNode!;
    expect(bgmFocusNode.hasFocus, isTrue);

    // 3. Theme song finishes naturally (ImmersionSnapshot(theme: PreviewState.idle)).
    immersion.emit(const ImmersionSnapshot(theme: PreviewState.idle));
    await tester.pump();

    // Pill must stay mounted and focused.
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsOneWidget);
    expect(bgmFocusNode.hasFocus, isTrue);

    // 4. Press OK -> must NOT toggle favorite; must toggle mute cleanly.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(data.favoriteCalls, isEmpty);
    expect(immersion.muteCalls, [true]);
    expect(find.byKey(const Key('ev_tv_bgm_icon_muted')), findsOneWidget);

    // 5. Move focus left away from BGM pill -> pill collapses since live theme is idle.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(bgmFocusNode.hasFocus, isFalse);
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsNothing);

    // 6. Re-enable BGM via preset mode, focus BGM pill, then turn browseBgmMode off -> focus must move to safe target (dot 0 or play), NOT fav.
    await prefs.update(prefs.current.copyWith(browseBgmMode: BrowseBgmMode.preset, browseBgmPreset: BrowseBgmPreset.cinemaNight));
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(bgmFocusNode.hasFocus, isTrue);

    await prefs.update(prefs.current.copyWith(browseBgmMode: BrowseBgmMode.off));
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_hero_bgm_pill')), findsNothing);

    final favNode = tester.widget<EvTvFocusable>(find.byKey(const Key('ev_tv_hero_fav_btn'))).focusNode!;
    final playNode = tester.widget<EvTvFocusable>(find.byKey(const Key('ev_tv_hero_play_btn'))).focusNode!;
    final dot0Node = tester.widget<EvTvFocusable>(find.byKey(const Key('ev_tv_hero_dot_0'))).focusNode!;
    expect(favNode.hasFocus, isFalse);
    expect(dot0Node.hasFocus || playNode.hasFocus, isTrue);
  });

  testWidgets('C2.2.3 Home shelves, zones manage button, feature spread, TopBar hide on scroll down & restore on Back/Up', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences(const LocalPreferences(themeMusic: false));
    final accounts = FakeTvAccounts(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    final data = _MockTvData(homeData: _sampleHomeData());
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_shelves', data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (_, r) => EvTvHomePage(route: r, enableAutoRotate: false),
        settings: (_, r) => Center(child: Text('SETTINGS:${r.initialSection}')),
        wall: (_, r) => Center(child: Text('WALL:${r.title}')),
      ),
    )));
    await tester.pumpAndSettle();

    // Verify all shelves & spreads are present.
    expect(find.byKey(const Key('ev_tv_home_row_continue_watching')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_row_zones')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_more_zones')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_feature_feature_short')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_row_recent_movies')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_row_anime')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_feature_feature_dv')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_row_series')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_row_collections')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_row_documentaries')), findsOneWidget);

    // At hero: TopBar visible. Press ↑ -> focuses TopBar.
    expect(nav.topBarHidden, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isTrue);

    // Return to hero (↓).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isFalse);

    // Move down to Continue Watching shelf -> TopBar hides.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isTrue);

    // Back returns to Hero & restores TopBar.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isFalse);

    // Down -> Continue Watching -> Down -> Zones -> Right -> Right -> '管理分区 ›' -> OK -> Settings(zones).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // movie zone
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // 管理分区 ›
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('SETTINGS:zones'), findsOneWidget);
  });

  testWidgets('C2.2.4 & C2.2.5 EvTvZonePage: top-bar actions, randomInZone & banner retry, shelves, all-section, invalid zoneId error (no fallback), dual-theme minFont', (tester) async {
    configureTvTestViewport(tester);

    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      final prefs = FakeTvPreferences(LocalPreferences(theme: mode, themeMusic: false));
      final accounts = FakeTvAccounts(), idle = FakeTvIdle();
      final nav = EvTvNavController(initialRoute: const EvTvZoneRoute('anime', title: '番剧'), idle: idle);
      final data = _MockTvData(
        zoneDataById: {'anime': _sampleAnimeZoneData()},
        failRandom: true,
      );

      final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_z_${mode.name}', data: data, idle: idle);
      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        navController: nav,
        slots: EvTvShellSlots(
          zone: (_, r) => EvTvZonePage(route: r, enableAutoRotate: false),
          wall: (_, r) => Center(child: Text('WALL:${r.title}:${r.query.genreId ?? "all"}', key: const Key('zone_wall_marker'))),
          search: (_, r) => Center(child: Text('SEARCH:${r.zoneId}', key: const Key('zone_search_marker'))),
          detail: (_, r) => Center(child: Text('DETAIL:${r.itemId}', key: const Key('zone_detail_marker'))),
        ),
      )));
      await tester.pumpAndSettle();

      expect(data.zoneCalls, ['anime']);
      expect(find.byKey(const Key('ev_tv_zone_page')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_zone_action_all')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_zone_action_random')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_zone_action_search')), findsOneWidget);
      expect(find.text('继续追番'), findsOneWidget);
      expect(find.text('本月新增 5 部'), findsOneWidget);
      expect(find.text('高分精选'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_zone_all_section')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_zone_browse_all_card')), findsOneWidget);
      expectTvMinFont(tester);

      // Tap '随便看看' while failing -> shows .zbanner with retry button.
      await tester.tap(find.byKey(const Key('ev_tv_zone_action_random')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_zone_banner')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_zone_banner_retry')), findsOneWidget);
      expectTvMinFont(tester);

      // Now let random succeed and press retry -> opens detail.
      data.failRandom = false;
      data.randomCard = MediaCard(id: '20729', kind: MediaKind.series, title: '王者天下', art: _art('20729'));
      await tester.tap(find.byKey(const Key('ev_tv_zone_banner_retry')));
      await tester.pumpAndSettle();
      expect(find.text('DETAIL:20729'), findsOneWidget);
      nav.pop();
      await tester.pumpAndSettle();

      // Tap '浏览全部' top bar action -> opens EvTvWallRoute.
      await tester.tap(find.byKey(const Key('ev_tv_zone_action_all')));
      await tester.pumpAndSettle();
      expect(find.text('WALL:番剧:all'), findsOneWidget);
      nav.pop();
      await tester.pumpAndSettle();

      // Tap circular '搜索' top bar action -> opens EvTvSearchRoute(zoneId: 'anime').
      await tester.tap(find.byKey(const Key('ev_tv_zone_action_search')));
      await tester.pumpAndSettle();
      expect(find.text('SEARCH:anime'), findsOneWidget);
      nav.pop();
      await tester.pumpAndSettle();

      // Ensure hero has focus, then D-pad down 5 bands to '全部番剧' genre chip and press OK -> opens EvTvWallRoute with genreId.
      tester.state<EvTvHomeStageState>(find.byType(EvTvHomeStage)).focusPrimaryAction();
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('WALL:番剧 · 动作冒险:action'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      nav.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
    }

    // Invalid zoneId MUST show EvTvErrorCard, never silently fall back to another zone!
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper));
    final accounts = FakeTvAccounts(), idle = FakeTvIdle();
    final nav = EvTvNavController(initialRoute: const EvTvZoneRoute('nonexistent'), idle: idle);
    final data = _MockTvData(zoneDataById: {'anime': _sampleAnimeZoneData()});
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_bad_zone', data: data, idle: idle),
      navController: nav,
      slots: EvTvShellSlots(zone: (_, r) => EvTvZonePage(route: r)),
    )));
    await tester.pumpAndSettle();

    expect(data.zoneCalls, ['nonexistent']);
    expect(find.byKey(const Key('ev_tv_error_card')), findsOneWidget);
    expect(find.text('无法加载分区内容'), findsOneWidget);
    expectTvMinFont(tester);

    // ArrowUp from error card focuses TopBar.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isTrue);
  });

  testWidgets('C2.2.5 Home & Zone loading, empty, and error states pass expectTvMinFont in both themes', (tester) async {
    configureTvTestViewport(tester);

    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      final prefs = FakeTvPreferences(LocalPreferences(theme: mode, themeMusic: false));
      final accounts = FakeTvAccounts(), idle = FakeTvIdle();

      // 1. Home loading skeleton.
      final homeCompleter = Completer<HomeData>();
      final loadingData = _MockTvData(homeCompleter: homeCompleter);
      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's_load_${mode.name}', data: loadingData, idle: idle),
        slots: EvTvShellSlots(home: (_, r) => EvTvHomePage(route: r)),
      )));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_home_loading')), findsOneWidget);
      expectTvMinFont(tester);
      homeCompleter.complete(const HomeData());
      await tester.pumpAndSettle();

      // 2. Home empty state.
      expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);
      expectTvMinFont(tester);

      // 3. Home error state + retry.
      final errData = _MockTvData(failHomeOnce: true, homeData: _sampleHomeData());
      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's_err_${mode.name}', data: errData, idle: idle),
        slots: EvTvShellSlots(home: (_, r) => EvTvHomePage(route: r, enableAutoRotate: false)),
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_error_card')), findsOneWidget);
      expectTvMinFont(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_home_page')), findsOneWidget);

      // 4. Zone empty state.
      final emptyZoneData = _MockTvData(
        zoneDataById: {
          'empty_z': const ZoneData(
            zone: ZoneTile(id: 'empty_z', name: '空分区', iconKey: 'nav_movie', colorSlot: 1, total: 0, unit: '部'),
            all: _movieWallQuery,
          ),
        },
      );
      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's_zemp_${mode.name}', data: emptyZoneData, idle: idle),
        initialRoute: const EvTvZoneRoute('empty_z', title: '空分区'),
        slots: EvTvShellSlots(zone: (_, r) => EvTvZonePage(route: r)),
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);
      expect(find.text('空分区还没有内容'), findsOneWidget);
      expectTvMinFont(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      await prefs.close();
      await accounts.close();
      await idle.close();
    }
  });

  test('Hero recommendations prioritize backdrop+overview items and preserve order when none have backdrops', () {
    const noBd = MediaCard(id: 'no_bd', kind: MediaKind.series, title: '未刮削目录');
    final bdNoOverview = MediaCard(id: 'bd_only', kind: MediaKind.series, title: '无简介有剧照', art: _art('bd_only'));
    final bdWithOverview = MediaCard(
      id: 'bd_full',
      kind: MediaKind.series,
      title: '有剧照有简介',
      overview: '完整简介内容',
      art: _art('bd_full'),
    );

    final homeMixed = HomeData(
      recommendations: [
        const HomeRecommendation(card: noBd, reason: RecommendationReason.continueWatching),
        HomeRecommendation(card: bdNoOverview, reason: RecommendationReason.daily),
        HomeRecommendation(card: bdWithOverview, reason: RecommendationReason.daily),
      ],
    );
    expect(evTvResolveHomeRecommendations(homeMixed).map((r) => r.card.id).toList(), ['bd_full', 'bd_only', 'no_bd']);

    final zoneMixed = ZoneData(
      zone: const ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 3, unit: '部'),
      all: _animeWallQuery,
      recommendations: [
        const HomeRecommendation(card: noBd, reason: RecommendationReason.continueWatching),
        HomeRecommendation(card: bdNoOverview, reason: RecommendationReason.daily),
        HomeRecommendation(card: bdWithOverview, reason: RecommendationReason.daily),
      ],
    );
    expect(evTvResolveZoneRecommendations(zoneMixed).map((r) => r.card.id).toList(), ['bd_full', 'bd_only', 'no_bd']);

    // When no candidate has a backdrop, preserve original order.
    const noBd2 = MediaCard(id: 'no_bd_2', kind: MediaKind.movie, title: '无剧照二', overview: '有简介但无剧照');
    const homeNoBd = HomeData(
      recommendations: [
        HomeRecommendation(card: noBd, reason: RecommendationReason.continueWatching),
        HomeRecommendation(card: noBd2, reason: RecommendationReason.daily),
      ],
    );
    expect(evTvResolveHomeRecommendations(homeNoBd).map((r) => r.card.id).toList(), ['no_bd', 'no_bd_2']);
  });

  testWidgets('TV home hero favorite button rolls back when setFavorite fails without throwing', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    final data = _MockTvData(homeData: _sampleHomeData())..failFavorite = true;
    addTearDown(() async {
      nav.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
    });

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_fav_fail',
        data: data,
        idle: idle,
      ),
      navController: nav,
      slots: EvTvShellSlots(home: (_, r) => EvTvHomePage(route: r, enableAutoRotate: false)),
    )));
    await tester.pumpAndSettle();

    // Move focus from Play -> Detail -> Favorite and press Select.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(data.favoriteCalls, [(id: '22749', favorite: true)]);
    expect(tester.takeException(), isNull);
    // Favorite rolled back to false, so pressing Select again sends favorite: true.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(data.favoriteCalls, [(id: '22749', favorite: true), (id: '22749', favorite: true)]);
  });

  testWidgets('TV home updates zones band and nav zones when secondary zones() resolves', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    final data = _MockTvData(homeData: const HomeData())
      ..secondaryZones = const [
        ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 0, total: 12, unit: '部'),
      ];
    addTearDown(() async {
      nav.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
    });

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_sec_zones',
        data: data,
        idle: idle,
      ),
      navController: nav,
      slots: EvTvShellSlots(home: (_, r) => EvTvHomePage(route: r, enableAutoRotate: false)),
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);

    // Next reload returns home content with empty zones, triggering secondary data.zones().
    final sample = _sampleHomeData();
    data.homeData = HomeData(
      recommendations: sample.recommendations,
      continueWatching: sample.continueWatching,
      recentMovies: sample.recentMovies,
    );
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();

    expect(nav.zones.map((z) => z.id).toList(), ['movie']);
    expect(find.byKey(const Key('ev_tv_home_row_zones')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_home_zone_movie')), findsOneWidget);
  });

  testWidgets('EvTvBrowseThemeDriver.arm invalidates in-flight theme request from previous card', (tester) async {
    final prefs = FakeTvPreferences(const LocalPreferences(browseBgmMode: BrowseBgmMode.movieTheme, themeMusic: true));
    final accounts = FakeTvAccounts(), idle = FakeTvIdle();
    final imm = _SpyImmersion();
    final nav = EvTvNavController(idle: idle);
    final themeCtrl = EvTvHomeThemeController();
    addTearDown(() async {
      themeCtrl.dispose();
      nav.dispose();
      await imm.close();
      await prefs.close();
      await accounts.close();
      await idle.close();
    });

    final scope = EvTvScope(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_theme_race',
        immersion: imm,
        idle: idle,
      ),
      nav: nav,
      holdScroll: EvTvHoldScrollController(),
      reportActivity: () {},
      requestTopBarFocus: () {},
      child: const SizedBox.shrink(),
    );
    addTearDown(scope.holdScroll.dispose);

    final pendingA = Completer<PreviewRef?>();
    final driver = EvTvBrowseThemeDriver(
      controller: themeCtrl,
      isActive: () => true,
      scopeProvider: () => scope,
      resolveThemeSong: (id) => id == 'card_a' ? pendingA.future : Future.value(const _FakePreviewRef('song_b', 'Song B')),
    );
    addTearDown(driver.stop);

    const cardA = MediaCard(id: 'card_a', kind: MediaKind.movie, title: '电影 A');
    const cardB = MediaCard(id: 'card_b', kind: MediaKind.movie, title: '电影 B');

    // Arm A so its lookup is in flight.
    driver.arm(cardA, delay: Duration.zero);
    await tester.pump();
    // Move focus to B before A's lookup resolves.
    driver.arm(cardB, delay: const Duration(seconds: 10));
    // A's stale lookup now resolves; it must NOT play A's song.
    pendingA.complete(const _FakePreviewRef('song_a', 'Song A'));
    await tester.pump();

    expect(imm.playedThemes, isEmpty);
    expect(themeCtrl.hasTheme, isFalse);
  });
}
