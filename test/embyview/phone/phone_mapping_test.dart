import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_mapping.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_mapping.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_mapping.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

class _FakeArtRef implements ArtworkRef {
  _FakeArtRef(this.id);

  @override
  final String id;
  final List<int> requestedWidths = [];

  @override
  String get cacheKey => id;

  @override
  ImageProvider<Object> get image => MemoryImage(_dummyBytes);

  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) {
    requestedWidths.add(physicalWidth);
    return MemoryImage(_dummyBytes);
  }

  @override
  double? get aspectRatio => null;

  @override
  int? get width => null;

  @override
  int? get height => null;
}

final _dummyBytes = Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47]);

AccountSnapshot _account({String serverName = '家里的 Emby', String user = 'sfw'}) =>
    AccountSnapshot(
      phase: AccountPhase.signedIn,
      serverName: serverName,
      current: AccountProfile(
        id: 'u1',
        displayName: user,
        serverId: 's1',
      ),
    );

void main() {
  test('people without a character show their job in Chinese', () {
    expect(evLocalizePersonRole('Actor'), '演员');
    expect(evLocalizePersonRole('GuestStar'), '客串');
    expect(evLocalizePersonRole('Director'), '导演');
  });

  group('C2.1 首页映射 (mapPhoneHomeState)', () {
    test('加载态、出错态、连不上、空库映射正确', () {
      final loading = mapPhoneHomeState(
        home: null,
        loading: true,
        error: null,
        isConnectionFailure: false,
        showingError: false,
        emptyLibraries: false,
        account: _account(),
        zones: const [],
        triedAddressCount: 1,
        resumeLineOf: resumeCaption,
      );
      expect(loading.loading, isTrue);

      final connErr = mapPhoneHomeState(
        home: null,
        loading: false,
        error: const EmbyViewFailure('timeout', code: 'network', retryable: true),
        isConnectionFailure: true,
        showingError: true,
        emptyLibraries: false,
        account: _account(),
        zones: const [],
        triedAddressCount: 2,
        resumeLineOf: resumeCaption,
      );
      expect(connErr.showingError, isTrue);
      expect(connErr.errorTitle, '连不上家里的 Emby');
      expect(connErr.errorDetails, contains('2'));

      final otherErr = mapPhoneHomeState(
        home: null,
        loading: false,
        error: const EmbyViewFailure('500 错误', code: 'server', retryable: false),
        isConnectionFailure: false,
        showingError: true,
        emptyLibraries: false,
        account: _account(),
        zones: const [],
        triedAddressCount: 1,
        resumeLineOf: resumeCaption,
      );
      expect(otherErr.errorTitle, '首页没加载出来');
      expect(otherErr.errorDetails, '500 错误');

      final empty = mapPhoneHomeState(
        home: const HomeData(),
        loading: false,
        error: null,
        isConnectionFailure: false,
        showingError: false,
        emptyLibraries: true,
        account: _account(),
        zones: const [],
        triedAddressCount: 1,
        resumeLineOf: resumeCaption,
      );
      expect(empty.emptyLibraries, isTrue);
      expect(empty.emptySubtitle, contains('家里的 Emby'));
      expect(empty.emptySubtitle, contains('sfw'));
    });

    testWidgets('出错页服务器名：别名优先、上报名其次、都没有或仅容器 Id 写「服务器」', (tester) async {
      Widget wrap(PhoneHomeState state) {
        return Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: EvThemeScope(
              themeMode: ThemeMode.paper,
              child: PhoneHomePage(state: state),
            ),
          ),
        );
      }

      PhoneHomeState buildErrorState({
        String? serverName,
        LocalPreferences? preferences,
      }) {
        return mapPhoneHomeState(
          home: null,
          loading: false,
          error: const EmbyViewFailure('timeout', code: 'network', retryable: true),
          isConnectionFailure: true,
          showingError: true,
          emptyLibraries: false,
          account: AccountSnapshot(
            phase: AccountPhase.signedIn,
            serverName: serverName,
            current: const AccountProfile(
              id: 'u1',
              displayName: 'sfw',
              serverId: 's1',
            ),
          ),
          zones: const [],
          triedAddressCount: 2,
          resumeLineOf: resumeCaption,
          preferences: preferences,
        );
      }

      // 1. 别名优先（即使上报名是容器 Id 或普通名）
      await tester.pumpWidget(
        wrap(
          buildErrorState(
            serverName: '36cd351e7e51',
            preferences: const LocalPreferences(serverAliases: {'s1': '客厅 NAS'}),
          ),
        ),
      );
      expect(find.text('连不上客厅 NAS'), findsOneWidget);
      expect(find.textContaining('36cd351e7e51'), findsNothing);

      // 2. 上报名其次
      await tester.pumpWidget(
        wrap(
          buildErrorState(
            serverName: 'yuwk_emby',
            preferences: const LocalPreferences(),
          ),
        ),
      );
      expect(find.text('连不上yuwk_emby'), findsOneWidget);

      // 3. 容器 Id 且无别名 -> 写「服务器」，不显示 Id
      await tester.pumpWidget(
        wrap(
          buildErrorState(
            serverName: '36cd351e7e51',
            preferences: const LocalPreferences(),
          ),
        ),
      );
      expect(find.text('连不上服务器'), findsOneWidget);
      expect(find.textContaining('36cd351e7e51'), findsNothing);

      // 4. 都没有 -> 写「服务器」
      await tester.pumpWidget(
        wrap(
          buildErrorState(
            serverName: null,
            preferences: const LocalPreferences(),
          ),
        ),
      );
      expect(find.text('连不上服务器'), findsOneWidget);
    });

    test('有内容时主角、继续观看、分区与新加入货架映射完整且按宽度取图', () {
      final bdRef = _FakeArtRef('bd_1');
      final logoRef = _FakeArtRef('logo_1');
      final thumbRef = _FakeArtRef('thumb_1');
      final heroCard = MediaCard(
        id: 'm1',
        kind: MediaKind.movie,
        title: '盗梦空间',
        year: 2010,
        score: 8.8,
        genres: const ['动作', '科幻', '悬疑'],
        duration: const Duration(minutes: 148),
        art: CardArtwork(backdrops: [bdRef], logo: logoRef),
      );
      final cwCard = MediaCard(
        id: 'ep1',
        kind: MediaKind.episode,
        title: '重操旧业',
        seriesId: 's1',
        seriesName: '绝命毒师',
        seasonNumber: 3,
        episodeNumber: 5,
        duration: const Duration(minutes: 48),
        art: CardArtwork(
          landscape: ArtworkPlan(layers: [ArtworkLayer(source: thumbRef)]),
        ),
      );
      final home = HomeData(
        zones: const [
          ZoneTile(id: 'z_movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 100, unit: '部'),
        ],
        recommendations: [
          HomeRecommendation(
            card: heroCard,
            reason: RecommendationReason.continueWatching,
            resume: ResumeCard(
              card: heroCard,
              target: const PlayTarget(itemId: 'm1', startAt: Duration(minutes: 107)),
              position: const Duration(minutes: 107),
              duration: const Duration(minutes: 148),
            ),
          ),
        ],
        continueWatching: [
          ResumeCard(
            card: cwCard,
            target: const PlayTarget(itemId: 'ep1', seriesId: 's1', episodeNumber: 5),
            position: const Duration(minutes: 17),
            duration: const Duration(minutes: 48),
          ),
        ],
        anime: HomeShelf(
          id: 'anime',
          title: '番剧 · 新加入',
          items: [const MediaCard(id: 'a1', kind: MediaKind.series, title: '王者天下')],
        ),
        recentMovies: HomeShelf(
          id: 'movie',
          title: '电影 · 新加入',
          items: [const MediaCard(id: 'm2', kind: MediaKind.movie, title: '沙丘')],
        ),
        series: HomeShelf(
          id: 'tv',
          title: '剧集 · 新加入',
          items: [const MediaCard(id: 't1', kind: MediaKind.series, title: '权力的游戏')],
        ),
        documentaries: HomeShelf(
          id: 'doc',
          title: '纪录片 · 新加入',
          items: [const MediaCard(id: 'd1', kind: MediaKind.movie, title: '地球脉动')],
        ),
        collections: HomeShelf(
          id: 'box',
          title: '合集',
          items: [const MediaCard(id: 'b1', kind: MediaKind.collection, title: '指环王三部曲')],
        ),
      );

      final mapped = mapPhoneHomeState(
        home: home,
        loading: false,
        error: null,
        isConnectionFailure: false,
        showingError: false,
        emptyLibraries: false,
        account: _account(),
        zones: home.zones,
        triedAddressCount: 1,
        devicePixelRatio: 2.0,
        resumeLineOf: resumeCaption,
      );

      expect(mapped.zones.single.label, '电影');
      expect(mapped.zones.single.icon, EvIcons.navMovie);
      // Hero = continueWatching.first (ep1 / 绝命毒师), deduplicated from continueWatching shelf.
      expect(mapped.hero, isNotNull);
      expect(mapped.hero!.displayTitle, '绝命毒师');
      expect(mapped.hero!.resumeLine, 'S3 E5 · 剩 31 分钟');
      expect(mapped.hero!.progress, closeTo(17 / 48, 0.01));
      expect(mapped.continueWatching, isEmpty);
      expect(thumbRef.requestedWidths, contains(780));

      expect(mapped.shelves.length, 5);
      expect(mapped.shelves[0].icon, EvIcons.navMovie);
      expect(mapped.shelves[0].items.single.title, '沙丘');
      expect(mapped.shelves[1].icon, EvIcons.navTv);
      expect(mapped.shelves[1].items.single.title, '权力的游戏');
      expect(mapped.shelves[2].icon, EvIcons.navAnime);
      expect(mapped.shelves[2].items.single.title, '王者天下');
      expect(mapped.shelves[3].icon, EvIcons.navDoc);
      expect(mapped.shelves[3].items.single.title, '地球脉动');
      expect(mapped.shelves[4].icon, EvIcons.navBox);
      expect(mapped.shelves[4].items.single.title, '指环王三部曲');
    });
  });

  group('C2.1 分区墙映射 (mapPhoneWallState)', () {
    const baseQuery = (
      scope: ZoneWallScope('z_movie'),
      sort: WallSort.title,
      sortOrder: WallSortOrder.ascending,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    );

    test('数量文案、筛选胶囊、A–Z、分页占位与分页出错映射正确', () {
      final posterRef = _FakeArtRef('p_1');
      final card0 = MediaCard(
        id: 'm1',
        kind: MediaKind.movie,
        title: 'A片',
        played: true,
        art: CardArtwork(
          poster: ArtworkPlan(layers: [ArtworkLayer(source: posterRef)]),
        ),
      );

      final mapped = mapPhoneWallState(
        title: '电影',
        icon: EvIcons.navMovie,
        unit: '部',
        query: baseQuery,
        info: const WallInfo(total: 120, letterOffsets: {'A': 0, 'M': 60}),
        facets: const WallFacets(
          watched: [
            FacetOption(value: WatchFilter.all, label: '全部', count: 120),
            FacetOption(value: WatchFilter.unplayed, label: '未看', count: 80),
          ],
        ),
        pages: {0: [card0]},
        pageErrors: {1: const EmbyViewFailure('分页失败', retryable: true)},
        pageSize: 60,
        loading: false,
        error: null,
        activeLetter: 'A',
      );

      // W1.3: wall header omits total count and hides default chip row when no filters are active.
      expect(mapped.countLabel, '');
      expect(mapped.chips, isEmpty);
      expect(mapped.showAzRail, isTrue);
      expect(mapped.availableLetters, {'A', 'M'});
      expect(mapped.itemCount, 120);
      expect(mapped.itemAt(0)?.card.id, 'm1');
      expect(mapped.itemAt(0)?.played, isTrue);
      expect(mapped.itemAt(1), isNull); // 未加载占位
      expect(mapped.hasPageErrorAt?.call(60), isTrue); // 第 1 页出错
      expect(mapped.hasPageErrorAt?.call(0), isFalse);
      expect(posterRef.requestedWidths, isNotEmpty);
    });
  });

  group('C2.1 详情映射 (mapPhoneDetailState)', () {
    test('剧集的季和集（含当前集和进度）与操作出错提示', () {
      const seriesCard = MediaCard(
        id: 's1',
        kind: MediaKind.series,
        title: '绝命毒师',
        year: 2008,
        score: 8.9,
        genres: ['剧情', '犯罪'],
        rating: 'TV-MA',
      );
      const season3 = SeasonSummary(id: 'sea3', name: '第 3 季', number: 3, total: 13);
      const ep5 = EpisodeCard(
        card: MediaCard(
          id: 'ep5',
          kind: MediaKind.episode,
          title: '重操旧业',
          seasonNumber: 3,
          episodeNumber: 5,
          duration: Duration(minutes: 48),
        ),
        episodeNumber: 5,
        played: false,
        resumePosition: Duration(minutes: 17),
      );
      const seriesResume = ResumeCard(
        card: MediaCard(
          id: 'ep5',
          kind: MediaKind.episode,
          title: '重操旧业',
          seasonNumber: 3,
          episodeNumber: 5,
          duration: Duration(minutes: 48),
        ),
        target: PlayTarget(itemId: 'ep5', seriesId: 's1', seasonId: 'sea3', episodeNumber: 5),
        position: Duration(minutes: 17),
        duration: Duration(minutes: 48),
      );

      final mapped = mapPhoneDetailState(
        detail: const MediaDetail(card: seriesCard, resume: seriesResume),
        loading: false,
        error: null,
        people: const [],
        quality: null,
        seasons: const [season3],
        seasonIndex: 0,
        episodesBySeason: const {
          'sea3': SeasonEpisodes(season: season3, episodes: [ep5], playedCount: 4),
        },
        loadingEpisodes: false,
        favorite: true,
        played: false,
        resumeLine: resumeCaption(seriesResume),
        episodeResumeLineOf: (ep) => resumeCaption(
          ResumeCard(
            card: ep.card,
            target: PlayTarget(itemId: ep.card.id),
            position: ep.resumePosition ?? Duration.zero,
            duration: ep.card.duration,
          ),
        ),
        actionError: '收藏保存失败',
        nextUpEpisodeId: 'ep5',
        nextUpDuration: const Duration(minutes: 48),
      );

      expect(mapped.isMovie, isFalse);
      expect(mapped.resumeLine, 'S3 E5 · 剩 31 分钟');
      expect(mapped.primaryProgress, closeTo(17 / 48, 0.01));
      expect(mapped.seasons.single.label, 'S3');
      // SeasonSummary does not expose watched count yet; do not aggregate locally.
      expect(mapped.seasons.single.completed, isFalse);
      expect(mapped.seasons.single.progressText, isNull);
      expect(mapped.episodes.single.isCurrent, isTrue);
      expect(mapped.episodes.single.meta, '剩 31 分钟');
      expect(mapped.episodes.single.progress, closeTo(17 / 48, 0.01));
      expect(mapped.actionError, '收藏保存失败');
    });

    test('电影详情映射（时长、技术标签、继续进度、演员）', () {
      const movieCard = MediaCard(
        id: 'm1',
        kind: MediaKind.movie,
        title: '盗梦空间',
        year: 2010,
        score: 8.8,
        genres: ['动作', '科幻'],
        duration: Duration(minutes: 148),
        rating: 'PG-13',
      );
      const movieResume = ResumeCard(
        card: movieCard,
        target: PlayTarget(itemId: 'm1', startAt: Duration(minutes: 107)),
        position: Duration(minutes: 107),
        duration: Duration(minutes: 148),
      );
      final mapped = mapPhoneDetailState(
        detail: const MediaDetail(
          card: movieCard,
          resume: movieResume,
        ),
        loading: false,
        error: null,
        people: const [
          PersonCredit(id: 'p1', name: '迪卡普里奥', role: 'Actor', character: 'Cobb'),
        ],
        quality: const MediaQuality(resolution: '1080p', audioLabel: '5.1'),
        seasons: const [],
        seasonIndex: 0,
        episodesBySeason: const {},
        loadingEpisodes: false,
        favorite: false,
        played: false,
        resumeLine: resumeCaption(movieResume),
      );

      expect(mapped.isMovie, isTrue);
      expect(mapped.metaLine, '★ 8.8 · 2010 · 动作 / 科幻 · 148 分钟 · 剩 41 分钟');
      expect(mapped.contentRating, 'PG-13');
      expect(mapped.techTags, ['1080p', '5.1']);
      expect(mapped.primaryProgress, closeTo(107 / 148, 0.01));
      expect(mapped.cast.single.name, '迪卡普里奥');
      expect(mapped.cast.single.role, 'Cobb');
    });
  });
}
