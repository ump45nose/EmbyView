import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

import 'tv_test_helpers.dart';

MediaCard _card(
  String id,
  String title, {
  MediaKind kind = MediaKind.movie,
  int year = 2024,
  String? seriesId,
  String? seriesName,
  int? seasonNumber,
  int? episodeNumber,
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
    seriesId: seriesId,
    seriesName: seriesName,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    year: year,
    score: 8.8,
    rating: 'PG-13',
    genres: const ['科幻', '动作'],
    overview: '$title 的剧情简介，用于测试在不同宽高比窗口下首屏排版与文字折行不会发生溢出，确保首屏高度与下一排露出一截的设计一致。',
    duration: const Duration(minutes: 148),
    art: CardArtwork(
      landscape: plan,
      poster: plan,
      stage: plan,
      backdrops: [ref],
      logo: SpyArtworkRef('${id}_logo'),
    ),
  );
}

class _LayoutFakeData extends Fake implements EmbyViewData {
  _LayoutFakeData() {
    movie = _card('m1', '盗梦空间', year: 2010);
    series = _card('s1', '绝命毒师', kind: MediaKind.series, year: 2008);
    ep1 = _card('e1', '试播集', kind: MediaKind.episode, seriesId: 's1', seriesName: '绝命毒师', seasonNumber: 1, episodeNumber: 1);
    ep2 = _card('e2', '猫在袋子里', kind: MediaKind.episode, seriesId: 's1', seriesName: '绝命毒师', seasonNumber: 1, episodeNumber: 2);
    sim = [for (var i = 0; i < 10; i++) _card('sim_$i', '推荐影片 $i', year: 2015 + i)];
    season1 = const SeasonSummary(id: 'sea1', name: '第 1 季', number: 1, total: 7);
    zonesList = const [
      ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 100, unit: '部'),
      ZoneTile(id: 'tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 2, total: 40, unit: '部'),
    ];
  }

  late final MediaCard movie, series, ep1, ep2;
  late final List<MediaCard> sim;
  late final SeasonSummary season1;
  late final List<ZoneTile> zonesList;

  @override
  Future<List<ZoneTile>> zones() async => zonesList;

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => HomeData(
    zones: zonesList,
    recommendations: [HomeRecommendation(card: movie, reason: RecommendationReason.daily)],
    continueWatching: [
      for (var i = 0; i < 6; i++)
        ResumeCard(
          card: sim[i],
          target: PlayTarget(itemId: sim[i].id),
          position: const Duration(minutes: 40),
          duration: const Duration(minutes: 120),
        ),
    ],
    recentMovies: HomeShelf(id: 'rm', title: '最近添加', items: sim, total: sim.length),
  );

  @override
  Future<MediaDetail> detail(String itemId) async {
    if (itemId == 's1') {
      return MediaDetail(
        card: series,
        tagline: '一切从此开始',
        episodeCount: 62,
        playTarget: const PlayTarget(itemId: 'e1', seriesId: 's1', seasonId: 'sea1', episodeNumber: 1),
      );
    }
    return MediaDetail(
      card: movie,
      tagline: '你的梦境就是犯罪现场',
      playTarget: const PlayTarget(itemId: 'm1'),
    );
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => [season1];

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async => SeasonEpisodes(
    season: season1,
    episodes: [
      EpisodeCard(card: ep1, episodeNumber: 1, played: true),
      EpisodeCard(card: ep2, episodeNumber: 2, played: false, resumePosition: const Duration(minutes: 10)),
    ],
    playedCount: 1,
  );

  @override
  Future<MediaQuality?> quality(String itemId) async =>
      const MediaQuality(resolution: '2160p', audioLabel: 'TrueHD 7.1', origin: MediaOrigin.direct115);

  @override
  Future<List<PersonCredit>> people(String itemId) async => [
    PersonCredit(id: 'p1', name: '莱昂纳多·迪卡普里奥', role: '演员', character: 'Cobb', avatar: SpyArtworkRef('p1')),
  ];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => sim;

  @override
  Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();

  @override
  Future<CollectionDetail> collection(String collectionId) async => CollectionDetail(
    card: _card(collectionId, '黑暗骑士三部曲', kind: MediaKind.collection),
    rawName: '黑暗骑士三部曲',
    items: [
      CollectionItem(card: sim[0]),
      CollectionItem(card: sim[1]),
      CollectionItem(card: sim[2]),
    ],
  );

  @override
  Future<PersonDetail> person(String personId, {String? name, String? roleHint, MediaCard? sourceItem}) async =>
      PersonDetail(
        id: personId,
        name: name ?? '莱昂纳多·迪卡普里奥',
        primaryRole: '演员 · 制片人',
        birthDateUtc: DateTime.utc(1974, 11, 11),
        birthPlace: 'Los Angeles, California, USA',
        overview:
            '莱昂纳多·迪卡普里奥（Leonardo DiCaprio），1974年11月11日出生于美国加利福尼亚州洛杉矶，美国影视演员、制作人。1990年，16岁的他参加了电视剧《成长的烦恼》的拍摄。1993年，他凭借《不一样的天空》中的表演获得奥斯卡提名。',
        portrait: SpyArtworkRef('portrait_p1'),
        works: [
          for (var i = 0; i < 8; i++) PersonWork(card: sim[i], role: PersonWorkRole.actor, character: '角色 $i'),
        ],
      );
}

Widget _appShell(Widget home) => WidgetsApp(
  color: const Color(0xFF09090B),
  pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (ctx, _, _) => builder(ctx),
  ),
  home: home,
);

void _expectInViewport(Rect rect, Size vp, String label) {
  expect(rect.top, greaterThanOrEqualTo(-1.0), reason: '$label top should be inside $vp (got $rect)');
  expect(rect.bottom, lessThanOrEqualTo(vp.height + 1.0), reason: '$label bottom should be inside $vp (got $rect)');
  expect(rect.left, greaterThanOrEqualTo(-1.0), reason: '$label left should be inside $vp (got $rect)');
  expect(rect.right, lessThanOrEqualTo(vp.width + 1.0), reason: '$label right should be inside $vp (got $rect)');
}

void main() {
  group('EvTvRowCardLayout', () {
    test('1920x1080 matches tv4 proto.js base widths, aspect ratios, and hero height', () {
      const vp = Size(1920, 1080);
      final poster = EvTvRowCardLayout.compute(vp, EvTvRowCardKind.poster);
      final land = EvTvRowCardLayout.compute(vp, EvTvRowCardKind.landscape);
      final ep = EvTvRowCardLayout.compute(vp, EvTvRowCardKind.episode);
      final person = EvTvRowCardLayout.compute(vp, EvTvRowCardKind.person);

      expect(poster.gutter, closeTo(108.0, 1e-6));
      expect(poster.gap, closeTo(30.0, 1e-6));
      expect(poster.peek, closeTo(204.0, 1e-6));

      expect(poster.fullCount, 6);
      expect(poster.cardWidth, closeTo(261.12, 0.1));
      expect(poster.cardWidth / poster.cardHeight, closeTo(2 / 3, 1e-6));

      expect(land.fullCount, 4);
      expect(land.cardWidth, closeTo(398.12, 0.1));
      expect(land.cardWidth / land.cardHeight, closeTo(16 / 9, 1e-6));

      expect(ep.fullCount, 4);
      expect(ep.cardWidth, closeTo(398.12, 0.1));
      expect(ep.cardWidth / ep.cardHeight, closeTo(16 / 9, 1e-6));

      expect(person.fullCount, 8);
      expect(person.cardWidth, closeTo(190.55, 0.1));
      expect(person.cardWidth, closeTo(person.cardHeight, 1e-6));

      expect(EvTvRowCardLayout.heroHeightForViewport(vp), closeTo(876.0, 1e-6));
    });

    for (final vp in const [Size(1920, 1080), Size(2560, 1080), Size(1920, 1200), Size(1280, 720)]) {
      test('viewport ${vp.width.toInt()}x${vp.height.toInt()} peeks exactly 1/4 of last card and hero = height - peek', () {
        final scale = EvTvScale.fromViewport(vp);
        final peek = EvTvRowCardLayout.peekForViewport(vp);
        expect(peek, closeTo(scale.dp(204.0), 1e-6));
        expect(EvTvRowCardLayout.heroHeightForViewport(vp), closeTo(vp.height - peek, 1e-6));

        for (final kind in EvTvRowCardKind.values) {
          final layout = EvTvRowCardLayout.compute(vp, kind);
          final trailingCardStart = layout.gutter + layout.fullCount * (layout.cardWidth + layout.gap);
          final visibleTrailingWidth = vp.width - trailingCardStart;
          expect(
            visibleTrailingWidth / layout.cardWidth,
            closeTo(0.25, 1e-6),
            reason: '${kind.name} on ${vp.width}x${vp.height} should peek 1/4 of card ${layout.fullCount + 1}',
          );

          expect(scale.dp(layout.designWidthFor(scale)), closeTo(layout.cardWidth, 1e-6));
          expect(scale.dp(layout.designHeightFor(scale)), closeTo(layout.cardHeight, 1e-6));
          expect(scale.dp(layout.gapDuFor(scale)), closeTo(layout.gap, 1e-6));
        }
      });
    }
  });

  group('Multi-viewport TV pages layout & resize rescroll', () {
    for (final vp in const [Size(1920, 1080), Size(2560, 1080), Size(1920, 1200), Size(1280, 720)]) {
      testWidgets('Home, Movie/Series Detail, Collection, Person render without overflow on ${vp.width.toInt()}x${vp.height.toInt()}', (tester) async {
        tester.view.physicalSize = vp;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = FakeTvPreferences();
        final accounts = FakeTvAccounts();
        final idle = FakeTvIdle();
        final data = _LayoutFakeData();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
          await idle.close();
        });

        final services = EmbyViewServices(
          preferences: prefs,
          accounts: accounts,
          sessionId: 'sess_layout',
          data: data,
          idle: idle,
        );

        final expectedHero = vp.height - EvTvRowCardLayout.peekForViewport(vp);

        Future<void> checkRoute(EvTvRoute route, Finder heroFinder, Finder initialFocusFinder, String name) async {
          final nav = EvTvNavController(initialRoute: route, idle: idle);
          await tester.pumpWidget(_appShell(EvTvAppHost(services: services, navController: nav)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));

          expect(tester.takeException(), isNull, reason: '$name should have no layout overflow on $vp');
          expect(heroFinder, findsOneWidget, reason: '$name hero missing on $vp');
          expect(tester.getSize(heroFinder).height, closeTo(expectedHero, 1.5), reason: '$name hero height mismatch on $vp');
          expect(initialFocusFinder, findsOneWidget, reason: '$name initial focus widget missing on $vp');
          _expectInViewport(tester.getRect(initialFocusFinder), vp, '$name initial focus');

          await tester.pumpWidget(const SizedBox());
          await tester.pump();
          nav.dispose();
        }

        await checkRoute(
          const EvTvHomeRoute(),
          find.byKey(const Key('ev_tv_hero_stage')),
          find.byKey(const Key('ev_tv_hero_play_btn')),
          'Home',
        );
        await checkRoute(
          const EvTvDetailRoute('m1'),
          find.byWidgetPredicate((w) => w is SizedBox && w.key != null && w.key.toString().contains('ev_tv_detail_band_actions')),
          find.byKey(const Key('ev_tv_detail_play_btn')),
          'MovieDetail',
        );
        await checkRoute(
          const EvTvDetailRoute('s1'),
          find.byWidgetPredicate((w) => w is SizedBox && w.key != null && w.key.toString().contains('ev_tv_detail_band_actions')),
          find.byKey(const Key('ev_tv_detail_play_btn')),
          'SeriesDetail',
        );
        await checkRoute(
          const EvTvCollectionRoute('col1'),
          find.byKey(const Key('ev_tv_collection_hero')),
          find.byKey(const Key('ev_tv_collection_play_btn')),
          'Collection',
        );
        await checkRoute(
          const EvTvPersonRoute('p1', name: '莱昂纳多·迪卡普里奥'),
          find.byKey(const Key('ev_tv_person_header')),
          find.byKey(const Key('ev_tv_person_chip_all')),
          'Person',
        );
      });
    }

    testWidgets('resizing viewport invalidates scroll dedup and keeps focused row visible on horizontal move', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = FakeTvPreferences();
      final accounts = FakeTvAccounts();
      final idle = FakeTvIdle();
      final data = _LayoutFakeData();
      final nav = EvTvNavController(initialRoute: const EvTvHomeRoute(), idle: idle);
      addTearDown(() async {
        nav.dispose();
        await prefs.close();
        await accounts.close();
        await idle.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_resize',
        data: data,
        idle: idle,
      );

      await tester.pumpWidget(_appShell(EvTvAppHost(services: services, navController: nav)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Move focus down from Hero to Continue Watching row.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      // Resize viewport to 1920x1200, then move focus right within the same row.
      tester.view.physicalSize = const Size(1920, 1200);
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      final rowRect = tester.getRect(find.byKey(const Key('ev_tv_home_row_continue_watching')));
      expect(rowRect.top, greaterThanOrEqualTo(0.0));
      expect(rowRect.bottom, lessThanOrEqualTo(1200.0));

      // Resize again to ultrawide 2560x1080 and move focus right.
      tester.view.physicalSize = const Size(2560, 1080);
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      final wideRowRect = tester.getRect(find.byKey(const Key('ev_tv_home_row_continue_watching')));
      expect(wideRowRect.top, greaterThanOrEqualTo(0.0));
      expect(wideRowRect.bottom, lessThanOrEqualTo(1080.0));
      expect(tester.takeException(), isNull);
    });
  });
}
