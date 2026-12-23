import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_mapping.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_page.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_mapping.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

final _pixel = MemoryImage(
  Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]),
);

Widget _wrap(Widget child, {ThemeMode themeMode = ThemeMode.cinema}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        padding: EdgeInsets.only(top: 44, bottom: 24),
      ),
      child: EvThemeScope(themeMode: themeMode, child: child),
    ),
  );
}

void main() {
  group('W1.2 Full-bleed poster hero & detail', () {
    test('home hero uses continueWatching.first and deduplicates continueWatching shelf', () {
      const ep1 = MediaCard(
        id: 'ep1',
        kind: MediaKind.episode,
        title: '第九集',
        seriesId: 's_kingdom',
        seriesName: '王者天下',
        seasonNumber: 1,
        episodeNumber: 9,
        duration: Duration(minutes: 24),
        overview: '春秋战国时代的故事',
      );
      const ep2 = MediaCard(
        id: 'ep2',
        kind: MediaKind.episode,
        title: '重操旧业',
        seriesId: 's_bb',
        seriesName: '绝命毒师',
        seasonNumber: 3,
        episodeNumber: 5,
        duration: Duration(minutes: 48),
      );
      final home = HomeData(
        continueWatching: [
          ResumeCard(
            card: ep1,
            target: const PlayTarget(itemId: 'ep1', seriesId: 's_kingdom', episodeNumber: 9),
            position: const Duration(minutes: 15),
            duration: const Duration(minutes: 24),
          ),
          ResumeCard(
            card: ep2,
            target: const PlayTarget(itemId: 'ep2', seriesId: 's_bb', episodeNumber: 5),
            position: const Duration(minutes: 17),
            duration: const Duration(minutes: 48),
          ),
        ],
      );

      final mapped = mapPhoneHomeState(
        home: home,
        loading: false,
        error: null,
        isConnectionFailure: false,
        showingError: false,
        emptyLibraries: false,
        account: const AccountSnapshot(phase: AccountPhase.signedIn),
        zones: const [],
        triedAddressCount: 1,
        resumeLineOf: resumeCaption,
      );

      expect(mapped.hero, isNotNull);
      expect(mapped.hero!.displayTitle, '王者天下');
      expect(mapped.hero!.resumeLine, 'S1 E9 · 剩 9 分钟');
      expect(mapped.hero!.overview, '春秋战国时代的故事');
      expect(mapped.continueWatching.length, 1);
      expect(mapped.continueWatching.single.card.title, '绝命毒师');
      expect(mapped.continueWatching.single.subtitle, 'S3 E5 · 剩 31 分钟');
    });

    testWidgets('home hero renders EvMediaActions, resume line, and full-bleed backdrop without dots', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      var restarted = false;
      await tester.pumpWidget(
        _wrap(
          PhoneHomePage(
            state: PhoneHomeState(
              hero: PhoneHomeHero(
                card: const MediaCard(id: '1', kind: MediaKind.series, title: '王者天下'),
                title: '王者天下',
                score: '7.7',
                metaItems: const ['2012', '动作 / 动画', '1 季', 'TV-MA'],
                overview: '春秋战国时代的故事',
                resumeLine: 'S1 E9 · 剩 9 分钟',
                progress: 0.62,
                backdrop: _pixel,
              ),
            ),
            onRestartHero: () => restarted = true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));

      expect(find.byKey(const Key('ev_phone_poster_backdrop')), findsOneWidget);
      expect(find.byType(EvMediaActions), findsOneWidget);
      expect(find.text('S1 E9 · 剩 9 分钟'), findsOneWidget);
      expect(find.text('继续观看'), findsNothing);
      await tester.tap(find.bySemanticsLabel('从头播放'));
      await tester.pump();
      expect(restarted, isTrue);
    });

    test('detail season labels use S1/S2 for numbered seasons and original name for specials', () {
      const seasons = [
        SeasonSummary(id: 'sp', name: '特别篇', number: 0, total: 2),
        SeasonSummary(id: 's1', name: '第一季', number: 1, total: 10),
        SeasonSummary(id: 's2', name: '第二季', number: 2, total: 12),
      ];
      final mapped = mapPhoneDetailState(
        detail: const MediaDetail(
          card: MediaCard(id: 'ser1', kind: MediaKind.series, title: '测试剧'),
        ),
        loading: false,
        error: null,
        people: const [],
        quality: null,
        seasons: seasons,
        seasonIndex: 1,
        episodesBySeason: const {},
        loadingEpisodes: false,
        favorite: false,
        played: false,
      );
      expect(mapped.seasons.map((s) => s.label).toList(), ['特别篇', 'S1', 'S2']);
    });

    testWidgets('series detail auto-scrolls next-up episode to first visible card and shows unified action row', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final eps = [
        for (var i = 1; i <= 8; i++)
          PhoneDetailEpisode(
            id: 'ep_$i',
            number: i,
            title: '第 $i 集',
            meta: i == 5 ? '剩 31 分钟' : '48 分钟',
            played: i < 5,
            isCurrent: i == 5,
            progress: i == 5 ? 0.35 : null,
          ),
      ];

      await tester.pumpWidget(
        _wrap(
          PhoneDetailPage(
            state: PhoneDetailState(
              card: const MediaCard(id: 'bb', kind: MediaKind.series, title: '绝命毒师'),
              backdrop: _pixel,
              score: '8.9',
              metaItems: const ['2008', '剧情 / 犯罪', '5 季 · 62 集'],
              resumeLine: 'S3 E5 · 剩 31 分钟',
              primaryProgress: 0.35,
              favorite: true,
              played: false,
              subtitleChipLabel: '中文',
              seasons: const [
                PhoneDetailSeason(id: 's1', label: 'S1', completed: true),
                PhoneDetailSeason(id: 's2', label: 'S2', completed: true),
                PhoneDetailSeason(id: 's3', label: 'S3', progressText: '4 / 13'),
                PhoneDetailSeason(id: 's4', label: 'S4'),
                PhoneDetailSeason(id: 's5', label: 'S5'),
                PhoneDetailSeason(id: 's6', label: 'S6'),
              ],
              selectedSeasonIndex: 2,
              nextUpIndexInSeason: 4,
              episodes: eps,
            ),
          ),
          themeMode: ThemeMode.paper,
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));

      expect(find.byKey(const Key('ev_phone_detail_play')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_detail_restart')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_detail_fav')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_detail_watched')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_detail_download')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_detail_subtitle')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_ep_next_badge')), findsOneWidget);

      final ep5Rect = tester.getRect(find.byKey(const Key('ev_phone_ep_card_ep_5')));
      expect(ep5Rect.left, closeTo(20.0, 2.0));
      expect(ep5Rect.top, lessThan(844));
    });

    test('phoneLinearPlayIcon is non-solid linear stroke', () {
      expect(phoneLinearPlayIcon.solid, isFalse);
    });

    test('series detail strips rating country prefix, derives quality from sampleEpisode, and displays logic resumeLine verbatim without episode fallback', () {
      const seriesCard = MediaCard(
        id: 'got',
        kind: MediaKind.series,
        title: '权力的游戏',
        rating: 'US:TV-MA',
      );
      const season1 = SeasonSummary(id: 's1', name: '第一季', number: 1, total: 10);
      const ep1 = EpisodeCard(
        card: MediaCard(
          id: 'ep1',
          kind: MediaKind.episode,
          title: '凛冬将至',
          duration: Duration(minutes: 62),
        ),
        episodeNumber: 1,
        played: false,
        resumePosition: Duration.zero,
      );
      const sampleEp = MediaDetail(
        card: MediaCard(id: 'ep1', kind: MediaKind.episode, title: '凛冬将至'),
        versions: [
          MediaVersion(
            id: 'v1',
            name: '1080p',
            resolution: '1080p',
            audioLabel: '5.1',
          ),
        ],
      );
      const seriesResume = ResumeCard(
        card: seriesCard,
        target: PlayTarget(itemId: 'ep1', seriesId: 'got', seasonId: 's1', episodeNumber: 1),
        position: Duration(minutes: 6),
        duration: Duration(minutes: 62),
      );
      final mapped = mapPhoneDetailState(
        detail: const MediaDetail(
          card: seriesCard,
          resume: seriesResume,
        ),
        loading: false,
        error: null,
        people: const [],
        quality: null,
        seasons: const [season1],
        seasonIndex: 0,
        episodesBySeason: const {
          's1': SeasonEpisodes(season: season1, episodes: [ep1], playedCount: 0),
        },
        loadingEpisodes: false,
        favorite: false,
        played: false,
        sampleEpisodeDetail: sampleEp,
        resumeLine: resumeCaption(seriesResume),
        nextUpEpisodeId: 'ep1',
        nextUpDuration: const Duration(minutes: 62),
      );

      expect(mapped.contentRating, 'TV-MA');
      expect(mapped.techTags, ['1080p', '5.1']);
      // Verbatim from shared resumeCaption (no phone-side S# E# synthesis).
      expect(mapped.resumeLine, '剩 56 分钟');
      // Primary play ring & restart follow detail.resume directly.
      expect(mapped.primaryProgress, closeTo(6 / 62, 0.01));
      // Episode card uses only its own resumePosition (no detail.resume backfill).
      expect(mapped.episodes.single.progress, isNull);
      expect(mapped.episodes.single.meta, '62 分钟');
    });

    testWidgets('multi-season detail keeps vertical scroll at 0 on initial load (poster unblurred)', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          PhoneDetailPage(
            state: PhoneDetailState(
              card: const MediaCard(id: 'got', kind: MediaKind.series, title: '权力的游戏'),
              backdrop: _pixel,
              seasons: [
                for (var i = 1; i <= 8; i++)
                  PhoneDetailSeason(id: 's$i', label: 'S$i'),
              ],
              selectedSeasonIndex: 0,
              episodes: const [
                PhoneDetailEpisode(id: 'e1', number: 1, title: '凛冬将至', meta: '剩 56 分钟', isCurrent: true, progress: 0.1),
              ],
              cast: const [
                PhoneDetailCastMember(id: 'c1', name: 'Actor', role: 'Role'),
              ],
              infoRows: const [
                PhoneDetailInfoRow(label: '类型', value: '奇幻 · 剧情'),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));

      final verticalScroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const Key('ev_phone_detail_scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(verticalScroll.position.pixels, 0.0);
    });

    testWidgets('detail still fades out behind the text for films and series', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final kind in [MediaKind.movie, MediaKind.series]) {
        await tester.pumpWidget(_wrap(PhoneDetailPage(
          key: ValueKey(kind),
          state: PhoneDetailState(
            card: MediaCard(id: kind.name, kind: kind, title: '片名'),
            backdrop: _pixel,
          ),
        )));
        await tester.pump(const Duration(milliseconds: 900));
        final titleTop = tester.getTopLeft(find.text('片名').first).dy / 844;
        final still = tester.widget<PhonePosterBackdrop>(find.byType(PhonePosterBackdrop));
        expect(still.cinemaFadeStart, lessThan(titleTop - 0.1), reason: kind.name);
        expect(still.paperFadeEnd, lessThan(titleTop + 0.06), reason: kind.name);
      }
    });

    testWidgets('poster fade follows the text while scrolling instead of blanking out', (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
        await tester.pumpWidget(_wrap(
          Stack(children: [PhonePosterBackdrop(image: _pixel, scrollOffset: 200, enableKenBurns: false)]),
          themeMode: mode,
        ));
        await tester.pump(const Duration(milliseconds: 900));
        final fade = tester.widget<DecoratedBox>(find.byKey(const Key('ev_phone_poster_bottom_fade')));
        final gradient = (fade.decoration as BoxDecoration).gradient! as LinearGradient;
        // 渐暗整体上移的距离等于滚动距离（Alignment 以半屏为 1）
        final screenH = MediaQuery.sizeOf(
          tester.element(find.byKey(const Key('ev_phone_poster_bottom_fade'))),
        ).height;
        expect((gradient.begin as Alignment).y, closeTo(-1 - 400 / screenH, 1e-6));
        expect((gradient.end as Alignment).y, closeTo(1 - 400 / screenH, 1e-6));
        // 海报此时只褪到一半，没有变成空白
        final fogs = tester
            .widgetList<ColoredBox>(find.descendant(
              of: find.byKey(const Key('ev_phone_poster_backdrop')),
              matching: find.byType(ColoredBox),
            ))
            .map((b) => b.color.a);
        expect(fogs.where((a) => a > 0.5 && a < 1), isEmpty);
      }
    });

    testWidgets('home scroll shows topbar backdrop shield over scrolled content', (tester) async {
      await tester.pumpWidget(
        _wrap(
          PhoneHomePage(
            initialScrollOffset: 200,
            state: PhoneHomeState(
              hero: PhoneHomeHero(
                card: const MediaCard(id: '1', kind: MediaKind.movie, title: '测试片'),
                title: '测试片',
                backdrop: _pixel,
              ),
              shelves: const [
                PhoneHomeShelf(
                  id: 'movie',
                  title: '电影',
                  icon: EvIcons.navMovie,
                  items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '电影 1')],
                ),
              ],
            ),
          ),
          themeMode: ThemeMode.paper,
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byKey(const Key('ev_phone_topbar_shield')), findsOneWidget);
    });
  });
}
