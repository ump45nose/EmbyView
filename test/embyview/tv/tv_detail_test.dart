import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/playback/playback_events.dart';
import 'package:moonfin/embyview/ui/tv/collection/collection.dart';
import 'package:moonfin/embyview/ui/tv/detail/detail.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/person/person.dart';

import 'tv_test_helpers.dart';

class _SpySubtitles extends FakeTvSubtitles {
  _SpySubtitles({this.supportsLocalAsrValue = true}) : super(FakeTvSubtitlePanel(const SubtitleSnapshot(generation: 1)));
  bool supportsLocalAsrValue;
  final _jobsCtrl = StreamController<List<SeasonJob>>.broadcast(sync: true);
  SubtitleAvailability avail = const SubtitleAvailability(hasAiChinese: true);
  SeasonQuote? nextQuote;
  final List<(String, String)> quoteCalls = [];
  final List<SeasonQuote> queueCalls = [];
  final List<String> cancelCalls = [];

  @override bool get supportsLocalAsr => supportsLocalAsrValue;

  @override Future<SubtitleAvailability> availability(String itemId) async => avail;
  @override Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) async {
    quoteCalls.add((seriesId, seasonId));
    return nextQuote ?? SeasonQuote(
      id: 'q_$seasonId', seriesId: seriesId, seasonId: seasonId, seasonName: '第 2 季',
      episodeIds: const ['ep_s2e5', 'ep_s2e6'], completedCount: 1, pendingCount: 2,
      estimatedCostMicros: 360000, budget: BudgetState.available,
    );
  }
  @override Future<String> queueSeason(SeasonQuote quote) async { queueCalls.add(quote); return 'job_${quote.seasonId}'; }
  @override Stream<List<SeasonJob>> get jobs => _jobsCtrl.stream;
  void emitJobs(List<SeasonJob> list) => _jobsCtrl.add(list);
  @override Future<void> cancelJob(String jobId, {String? episodeId}) async => cancelCalls.add(jobId);
  Future<void> close() => _jobsCtrl.close();
}

class _DetailTestData extends FakeTvData {
  _DetailTestData({
    this.details = const {}, this.seasonsBySeries = const {}, this.episodesBySeason = const {},
    this.peopleByItem = const {}, this.similarByItem = const {},
  });
  final Map<String, MediaDetail> details;
  final Map<String, List<SeasonSummary>> seasonsBySeries;
  final Map<String, SeasonEpisodes> episodesBySeason;
  final Map<String, List<PersonCredit>> peopleByItem;
  final Map<String, List<MediaCard>> similarByItem;
  String? failItemId, failSeasonId;
  final List<(String, bool)> favoriteCalls = [], playedCalls = [];
  final List<(String, String)> rememberedVersions = [];

  @override Future<MediaDetail> detail(String itemId) async {
    if (failItemId == itemId) throw const EmbyViewFailure('连接超时');
    final d = details[itemId];
    if (d == null) throw const EmbyViewFailure('未找到条目');
    return d;
  }
  @override Future<List<SeasonSummary>> seasons(String seriesId) async => seasonsBySeries[seriesId] ?? const [];
  @override Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    if (failSeasonId == seasonId) throw const EmbyViewFailure('分集请求超时');
    final se = episodesBySeason[seasonId];
    if (se == null) throw const EmbyViewFailure('未找到分集');
    return se;
  }
  @override Future<List<PersonCredit>> people(String itemId) async => peopleByItem[itemId] ?? const [];
  @override Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => similarByItem[itemId] ?? const [];
  @override Future<MediaQuality?> quality(String itemId) async => details[itemId]?.card.quality;
  @override Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();
  @override Future<void> setFavorite(String itemId, bool favorite) async => favoriteCalls.add((itemId, favorite));
  @override Future<void> setPlayed(String itemId, bool played) async => playedCalls.add((itemId, played));
  @override Future<void> rememberMediaVersion(String itemId, MediaVersion version) async => rememberedVersions.add((itemId, version.id));
}

_DetailTestData _fixture() {
  final bd1 = SpyArtworkRef('bd1'), bd2 = SpyArtworkRef('bd2'), logo = SpyArtworkRef('logo');
  final plan = ArtworkPlan(layers: [ArtworkLayer(source: bd1, fit: ArtworkFit.cover)]);
  final art = CardArtwork(backdrops: [bd1, bd2], logo: logo, poster: plan, landscape: plan, stage: plan);
  final movieCard = MediaCard(
    id: 'mov_inc', kind: MediaKind.movie, title: '盗梦空间', year: 2010, score: 8.8,
    genres: const ['动作', '科幻', '冒险'], duration: const Duration(minutes: 148), rating: 'PG-13',
    overview: '道姆·柯布与同事阿瑟和纳什在一次针对日本能源大亨齐藤的盗梦行动中失败，反被齐藤利用。'
        '齐藤威逼利诱柯布帮助他拆分竞争对手的公司，为此柯布组建了全新的盗梦团队，潜入多层梦境深处执行不可能的任务，'
        '与此同时他内心深处关于妻子梅尔的执念也不断威胁着整个行动的安全。',
    quality: const MediaQuality(resolution: '4K', videoRange: '杜比视界', audioLabel: 'Atmos'), art: art,
  );
  final movieOther = MediaCard(id: 'mov_tenet', kind: MediaKind.movie, title: '信条', year: 2020, art: art);
  final movieDetail = MediaDetail(
    card: movieCard, tagline: '你的梦境 就是 犯罪现场', studios: const ['Warner Bros.'],
    resume: ResumeCard(
      card: movieCard, target: const PlayTarget(itemId: 'mov_inc', startAt: Duration(minutes: 107)),
      position: const Duration(minutes: 107), duration: const Duration(minutes: 148),
    ),
    versions: const [
      MediaVersion(id: 'ver_4k', name: 'UHD 原盘 Remux', resolution: '4K', videoRange: '杜比视界', videoCodec: 'HEVC',
        audioLabel: 'TrueHD 全景声 7.1', sizeBytes: 61 * 1024 * 1024 * 1024, bitrateBps: 74000000,
        origin: MediaOrigin.direct115, fileName: 'Inception.2010.2160p.REMUX.mkv'),
      MediaVersion(id: 'ver_1080', name: 'H.265 压制', resolution: '1080p', videoCodec: 'HEVC',
        audioLabel: 'DTS 5.1', sizeBytes: 6 * 1024 * 1024 * 1024, bitrateBps: 5100000,
        origin: MediaOrigin.nasLocal, fileName: 'Inception.1080p.mkv'),
    ],
    rememberedVersionId: 'ver_1080',
    streams: const [
      MediaStreamDetail(type: MediaStreamType.video, index: 0, title: '4K HEVC', codec: 'hevc', width: 3840, height: 2160, frameRate: 23.976),
      MediaStreamDetail(type: MediaStreamType.audio, index: 1, title: '英语 TrueHD', language: 'eng', codec: 'truehd', channelLayout: '7.1'),
      MediaStreamDetail(type: MediaStreamType.subtitle, index: 2, title: '简体中文', language: 'chi', codec: 'ass', isDefault: true),
      MediaStreamDetail(type: MediaStreamType.subtitle, index: 3, title: '英语', language: 'eng', codec: 'srt', isExternal: true),
    ],
    collection: CollectionMembership(id: 'coll_nolan', name: '诺兰科幻（系列）', position: 1, total: 2, artwork: bd1, items: [movieCard, movieOther]),
  );
  final ep5 = MediaCard(id: 'ep_s2e5', kind: MediaKind.episode, title: '重操旧业', seasonNumber: 2, episodeNumber: 5, duration: const Duration(minutes: 47), overview: '沃尔特与杰西再次回到制毒实验室。', art: art);
  final ep6 = MediaCard(id: 'ep_s2e6', kind: MediaKind.episode, title: '日落', seasonNumber: 2, episodeNumber: 6, duration: const Duration(minutes: 48), overview: '房车面临被发现的危机。', art: art);
  final seriesCard = MediaCard(
    id: 'series_bb', kind: MediaKind.series, title: '绝命毒师', year: 2008, score: 8.9,
    genres: const ['剧情', '犯罪', '惊悚'], rating: 'TV-MA',
    overview: '高中化学老师沃尔特·怀特确诊肺癌晚期，为了给家人留下一笔钱，联手昔日学生踏上制毒之路。',
    quality: const MediaQuality(resolution: '1080p', audioLabel: '5.1'), art: art,
  );
  final seriesDetail = MediaDetail(
    card: seriesCard, episodeCount: 20,
    resume: ResumeCard(card: ep5, target: const PlayTarget(itemId: 'ep_s2e5', startAt: Duration(minutes: 16), seriesId: 'series_bb', seasonId: 's2', episodeNumber: 5), position: const Duration(minutes: 16), duration: const Duration(minutes: 47)),
    streams: const [MediaStreamDetail(type: MediaStreamType.subtitle, index: 2, title: '中文', language: 'chi', codec: 'ass')],
  );
  const s1 = SeasonSummary(id: 's1', name: '第 1 季', number: 1, total: 1);
  const s2 = SeasonSummary(id: 's2', name: '第 2 季', number: 2, total: 2);
  return _DetailTestData(
    details: {'mov_inc': movieDetail, 'series_bb': seriesDetail},
    seasonsBySeries: {'series_bb': [s1, s2]},
    episodesBySeason: {
      's1': SeasonEpisodes(season: s1, playedCount: 1, episodes: [EpisodeCard(card: MediaCard(id: 'ep_s1e1', kind: MediaKind.episode, title: '试播集', seasonNumber: 1, episodeNumber: 1, duration: const Duration(minutes: 58), art: art), episodeNumber: 1, played: true, still: art.landscape)]),
      's2': SeasonEpisodes(season: s2, playedCount: 0, episodes: [EpisodeCard(card: ep5, episodeNumber: 5, played: false, resumePosition: const Duration(minutes: 16), still: art.landscape), EpisodeCard(card: ep6, episodeNumber: 6, played: false, still: art.landscape)]),
    },
    peopleByItem: {
      'mov_inc': const [PersonCredit(id: 'p_leo', name: '莱昂纳多·迪卡普里奥', role: 'Actor', character: 'Cobb')],
      'series_bb': const [PersonCredit(id: 'p_bc', name: '布莱恩·科兰斯顿', role: 'Actor', character: 'Walter White')],
    },
    similarByItem: {'mov_inc': [movieOther], 'series_bb': [movieOther]},
  );
}

Future<({EvTvNavController nav, _DetailTestData data, _SpySubtitles subs, PlaybackEventBus events, List<PlayTarget> played})> _mountDetail(
  WidgetTester tester,
  String itemId, {
  ThemeMode mode = ThemeMode.cinema,
  bool pushOverHome = false,
  bool supportsLocalAsr = true,
  _DetailTestData? customData,
}) async {
  configureTvTestViewport(tester);
  final prefs = FakeTvPreferences(LocalPreferences(theme: mode));
  final accounts = FakeTvAccounts();
  final data = customData ?? _fixture();
  final subs = _SpySubtitles(supportsLocalAsrValue: supportsLocalAsr);
  final events = PlaybackEventBus();
  final idle = FakeTvIdle();
  final played = <PlayTarget>[];
  final nav = EvTvNavController(initialRoute: pushOverHome ? const EvTvHomeRoute() : EvTvDetailRoute(itemId), idle: idle);
  if (pushOverHome) nav.push(EvTvDetailRoute(itemId));
  addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await subs.close(); await events.close(); await idle.close(); });

  await tester.pumpWidget(MediaQuery(
    data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: EvTvShellHost(
        services: EmbyViewServices(
          preferences: prefs, accounts: accounts, sessionId: 's1', data: data, playbackEvents: events, subtitles: subs, idle: idle,
          openPlayer: (_, target, {origin, art}) async => played.add(target),
        ),
        navController: nav,
        slots: EvTvShellSlots(
          detail: (_, r) => EvTvDetailPage(itemId: r.itemId),
          collection: (_, r) => EvTvCollectionPage(collectionId: r.collectionId),
          person: (_, r) => EvTvPersonPage(personId: r.personId),
          settings: (_, r) => ColoredBox(key: Key('ev_tv_settings_${r.initialSection ?? ''}'), color: const Color(0xFF000000)),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return (nav: nav, data: data, subs: subs, events: events, played: played);
}

void main() {
  for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
    testWidgets('C3.2.1 & C3.2.5 [${mode.name}] Movie detail layout, back clearance, overview modal, min font & Paper focus', (tester) async {
      await _mountDetail(tester, 'mov_inc', mode: mode, pushOverHome: true);

      expect(find.byKey(const Key('ev_tv_detail_page')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_back_btn')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_tagline')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_coll_link')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_overview_more')), findsOneWidget);

      final backRect = tester.getRect(find.byKey(const Key('ev_tv_detail_back_btn')));
      final logoRect = tester.getRect(find.byKey(const Key('ev_tv_detail_logo')));
      expect(logoRect.top, greaterThan(backRect.bottom));

      final playBtn = tester.widget<EvTvButton>(find.byKey(const Key('ev_tv_detail_play_btn')));
      expect(playBtn.focusNode, isNotNull);
      expect(playBtn.focusNode!.hasFocus, isTrue);

      expectTvMinFont(tester);
      if (mode == ThemeMode.paper) {
        final tokens = EvTvTokens.of(tester.element(find.byKey(const Key('ev_tv_detail_page'))));
        expect(tokens.focusBg, const Color(0xFF141413));
        expect(tokens.focusFg, const Color(0xFFFAF9F5));

        // Focused primary play button in Paper uses deep ink #141413.
        final playFinder = find.byKey(const Key('ev_tv_detail_play_btn'));
        final focusedPlayBox = tester.widget<AnimatedContainer>(
          find.descendant(of: playFinder, matching: find.byType(AnimatedContainer)).first,
        );
        expect((focusedPlayBox.decoration! as BoxDecoration).color, const Color(0xFF141413));

        // Move focus right -> unfocused primary play button turns terracotta #B5532F,
        // and unfocused subtitle pill on hero scrim uses dark translucent fill.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        final unfocusedPlayBox = tester.widget<AnimatedContainer>(
          find.descendant(of: playFinder, matching: find.byType(AnimatedContainer)).first,
        );
        expect((unfocusedPlayBox.decoration! as BoxDecoration).color, const Color(0xFFB5532F));

        final subBox = tester.widget<AnimatedContainer>(
          find.descendant(of: find.byKey(const Key('ev_tv_detail_sub_btn')), matching: find.byType(AnimatedContainer)).first,
        );
        expect((subBox.decoration! as BoxDecoration).color, const Color.fromRGBO(24, 24, 29, 0.72));

        // Return focus to play button for subsequent navigation assertions.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      final moreNode = FocusManager.instance.primaryFocus;
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_detail_modal_overview')), findsOneWidget);
      expectTvMinFont(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_detail_modal_overview')), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(moreNode));
    });
  }

  testWidgets('C3.2.2 & C3.2.4 Multi-version picker, subtitle AI/search launch, collection strip & tracks toggle', (tester) async {
    final env = await _mountDetail(tester, 'mov_inc');

    expect(find.byKey(const Key('ev_tv_detail_version_btn')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_version')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(env.data.rememberedVersions, [('mov_inc', 'ver_4k')]);
    expect(find.byKey(const Key('ev_tv_detail_chip_4K')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(env.played.length, 1);
    expect(env.played.last.mediaSourceId, 'ver_4k');

    await tester.tap(find.byKey(const Key('ev_tv_detail_sub_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_sub_go_ai')));
    await tester.pumpAndSettle();
    expect(env.played.length, 2);
    expect(env.played.last.startAiSubtitle, isTrue);

    await tester.tap(find.byKey(const Key('ev_tv_detail_sub_btn')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ev_tv_sub_go_search')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_sub_go_search')));
    await tester.pumpAndSettle();
    expect(env.played.length, 3);
    expect(env.played.last.openSubtitleSearch, isTrue);

    await tester.tap(find.byKey(const Key('ev_tv_detail_version_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_ver_default_rule_btn')));
    await tester.pumpAndSettle();
    expect(env.nav.current, isA<EvTvSettingsRoute>());
    expect((env.nav.current as EvTvSettingsRoute).initialSection, 'play');
    env.nav.pop();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_detail_coll_current')), findsOneWidget);
    expect(find.text('相似推荐'), findsOneWidget);
    expect(find.text('演职员'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_detail_media_info')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('ev_tv_detail_tracks_toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_detail_tracks_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_media_info')), findsOneWidget);
  });

  testWidgets('C3.2.3 Series season AI quote (available vs exceeded), active job cancel & episode info modal', (tester) async {
    final env = await _mountDetail(tester, 'series_bb');

    env.subs.nextQuote = const SeasonQuote(
      id: 'q_over', seriesId: 'series_bb', seasonId: 's2', seasonName: '第 2 季',
      episodeIds: ['ep_s2e5', 'ep_s2e6'], completedCount: 0, pendingCount: 2,
      estimatedCostMicros: 500000, budget: BudgetState.exceeded, reason: '本月已超出预算上限',
    );
    await tester.tap(find.byKey(const Key('ev_tv_detail_ai_season_btn')));
    await tester.pumpAndSettle();
    expect(find.text('本月已超出预算上限'), findsOneWidget);
    expect(tester.widget<EvTvPill>(find.byKey(const Key('ev_tv_ai_quote_confirm'))).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    env.subs.nextQuote = const SeasonQuote(
      id: 'q_ok', seriesId: 'series_bb', seasonId: 's2', seasonName: '第 2 季',
      episodeIds: ['ep_s2e5', 'ep_s2e6'], completedCount: 0, pendingCount: 2,
      estimatedCostMicros: 360000, budget: BudgetState.available,
    );
    await tester.tap(find.byKey(const Key('ev_tv_detail_ai_season_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_ai_quote_confirm')));
    await tester.pumpAndSettle();
    expect(env.subs.queueCalls.map((q) => q.id), ['q_ok']);

    env.subs.emitJobs(const [
      SeasonJob(
        id: 'real_job_99', seriesId: 'series_bb', seasonId: 's2', seasonName: '第 2 季',
        episodes: [EpisodeJob(episodeId: 'ep_s2e5', name: '重操旧业', state: EpisodeJobState.translating, episodeNumber: 5)],
        completedCount: 1, total: 2,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('AI 中字 1 / 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_tv_detail_ai_season_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_ai_queue_cancel_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_ai_queue_cancel_confirm')));
    await tester.pumpAndSettle();
    expect(env.subs.cancelCalls, ['real_job_99']);

    await tester.ensureVisible(find.byKey(const Key('ev_tv_ep_info_ep_s2e5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_ep_info_ep_s2e5')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_epInfo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_tv_epinfo_seen')));
    await tester.pumpAndSettle();
    expect(env.data.playedCalls, [('ep_s2e5', true)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_epInfo')), findsNothing);
  });

  testWidgets('C3.2.5 Full-page error retry and season partial error retry', (tester) async {
    final data = _fixture()..failItemId = 'series_bb';
    await _mountDetail(tester, 'series_bb', pushOverHome: true, customData: data);

    expect(find.byKey(const Key('ev_tv_state_error')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_detail_back_btn')), findsOneWidget);

    data.failItemId = null;
    data.failSeasonId = 's2';
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_season_error')), findsOneWidget);

    data.failSeasonId = null;
    await tester.tap(find.byKey(const Key('ev_tv_detail_season_retry_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_ep_ep_s2e5')), findsOneWidget);
  });

  testWidgets('A3 Episode info button is reachable via pure D-pad + OK and restores focus on Escape', (tester) async {
    await _mountDetail(tester, 'series_bb');

    // Hero play button -> Down to seasons -> Down to episode 0 card -> Down to episode 0 info button.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_info_ep_s2e5');

    // Right moves to next episode info button; at right edge stays put; Left moves back.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_info_ep_s2e6');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_info_ep_s2e6');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_info_ep_s2e5');

    // Enter opens episode detail modal; Escape closes and returns focus to the triggering info button.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_epInfo')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_epInfo')), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_info_ep_s2e5');

    // Up returns to the episode card; Down -> Down exits to next band (similar).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_ep_info_ep_s2e5'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_info_ep_s2e5');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_ep_info_ep_s2e5'));
  });

  testWidgets('A3 Switching season tabs keeps hero resume button pinned to resume episode season number', (tester) async {
    final bd = SpyArtworkRef('bd_s');
    final plan = ArtworkPlan(layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)]);
    final art = CardArtwork(backdrops: [bd], poster: plan, landscape: plan, stage: plan);
    // Resume card intentionally omits card.seasonNumber so season must be resolved via seasonId / episode card.
    final ep12ResumeCard = MediaCard(
      id: 'ep_s1e2', kind: MediaKind.episode, title: '第二集', episodeNumber: 2,
      duration: const Duration(minutes: 57), art: art,
    );
    final ep12ListCard = MediaCard(
      id: 'ep_s1e2', kind: MediaKind.episode, title: '第二集', seasonNumber: 1, episodeNumber: 2,
      duration: const Duration(minutes: 57), art: art,
    );
    final ep21Card = MediaCard(
      id: 'ep_s2e1', kind: MediaKind.episode, title: '新季首集', seasonNumber: 2, episodeNumber: 1,
      duration: const Duration(minutes: 50), art: art,
    );
    const s1 = SeasonSummary(id: 's1', name: '第 1 季', number: 1, total: 2);
    const s2 = SeasonSummary(id: 's2', name: '第 2 季', number: 2, total: 1);
    final seriesDetail = MediaDetail(
      card: MediaCard(id: 'series_keep', kind: MediaKind.series, title: '多季剧', year: 2024, art: art),
      resume: ResumeCard(
        card: ep12ResumeCard,
        target: const PlayTarget(itemId: 'ep_s1e2', startAt: Duration(minutes: 10), seriesId: 'series_keep', seasonId: 's1', episodeNumber: 2),
        position: const Duration(minutes: 10),
        duration: const Duration(minutes: 57),
      ),
    );
    final data = _DetailTestData(
      details: {'series_keep': seriesDetail},
      seasonsBySeries: {'series_keep': [s1, s2]},
      episodesBySeason: {
        's1': SeasonEpisodes(season: s1, playedCount: 0, episodes: [EpisodeCard(card: ep12ListCard, episodeNumber: 2, played: false, resumePosition: const Duration(minutes: 10), still: art.landscape)]),
        's2': SeasonEpisodes(season: s2, playedCount: 0, episodes: [EpisodeCard(card: ep21Card, episodeNumber: 1, played: false, still: art.landscape)]),
      },
    );

    await _mountDetail(tester, 'series_keep', customData: data);
    expect(find.descendant(of: find.byKey(const Key('ev_tv_detail_play_btn')), matching: find.text('第 1 季第 2 集')), findsOneWidget);

    // Switch to Season 2 tab -> hero resume button MUST still show Season 1 Episode 2.
    await tester.tap(find.byKey(const Key('ev_tv_season_tab_s2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_ep_ep_s2e1')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('ev_tv_detail_play_btn')), matching: find.text('第 1 季第 2 集')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('ev_tv_detail_play_btn')), matching: find.text('第 2 季第 2 集')), findsNothing);
  });

  testWidgets('A3 Android TV without local ASR shows guidance modal on season AI button and restores focus', (tester) async {
    final env = await _mountDetail(tester, 'series_bb', supportsLocalAsr: false);

    // Navigate via D-pad from hero play button -> seasons -> right to AI season button.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_detail_ai_season');

    // Select opens TV guidance modal without calling quoteSeason or showing inline error.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_season_ai_unsupported_modal')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_detail_ai_season_error')), findsNothing);
    expect(env.subs.quoteCalls, isEmpty);
    expectTvMinFont(tester);

    // Default-focused '知道了' closes modal on OK and restores focus to AI season button.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_season_ai_unsupported_modal')), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_detail_ai_season');

    // Re-open and dismiss with Escape -> also restores focus.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_season_ai_unsupported_modal')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_season_ai_unsupported_modal')), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_detail_ai_season');
  });

  testWidgets('F2 playback refresh failure on cached season keeps existing episode cards without error card', (tester) async {
    final env = await _mountDetail(tester, 'series_bb');
    expect(find.byKey(const Key('ev_tv_ep_ep_s2e5')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_ep_ep_s2e6')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_detail_season_error')), findsNothing);

    env.data.failSeasonId = 's2';
    env.events.emit(const PlaybackEnded([PlayTarget(itemId: 'ep_s2e5', seriesId: 'series_bb')]));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_ep_ep_s2e5')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_ep_ep_s2e6')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_detail_season_error')), findsNothing);
  });
}
