import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/collection/collection.dart';
import 'package:moonfin/embyview/ui/tv/detail/detail.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/person/person.dart';

import 'tv_test_helpers.dart';

class _SpyPreviewRef implements PreviewRef {
  const _SpyPreviewRef(this.id, this.name);
  @override final String id, name;
  @override Duration? get duration => const Duration(minutes: 2);
}

class _RecordingImmersion extends FakeTvImmersion {
  final List<PreviewRef?> playedThemes = [];
  @override
  Future<void> playTheme(PreviewRef? song) async { playedThemes.add(song); }
}

class _RichTvData extends FakeTvData {
  _RichTvData({
    this.details = const {},
    this.seasonsBySeries = const {},
    this.episodesBySeason = const {},
    this.peopleByItem = const {},
    this.similarByItem = const {},
    this.themeByItem = const {},
    this.collections = const {},
    this.persons = const {},
  });

  final Map<String, MediaDetail> details;
  final Map<String, List<SeasonSummary>> seasonsBySeries;
  final Map<String, SeasonEpisodes> episodesBySeason;
  final Map<String, List<PersonCredit>> peopleByItem;
  final Map<String, List<MediaCard>> similarByItem;
  final Map<String, ThemeMedia> themeByItem;
  final Map<String, CollectionDetail> collections;
  final Map<String, PersonDetail> persons;
  String? failPersonId;

  final List<(String id, bool value)> favoriteCalls = [];
  final List<(String id, bool value)> playedCalls = [];
  final List<(String id, String versionId)> rememberedVersions = [];
  int detailFetchCount = 0;

  @override
  Future<MediaDetail> detail(String itemId) async {
    detailFetchCount++;
    final d = details[itemId];
    if (d == null) throw const EmbyViewFailure('未找到条目');
    return d;
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => seasonsBySeries[seriesId] ?? const [];

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    final se = episodesBySeason[seasonId];
    if (se == null) throw const EmbyViewFailure('未找到分集');
    return se;
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async => peopleByItem[itemId] ?? const [];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => similarByItem[itemId] ?? const [];

  @override
  Future<MediaQuality?> quality(String itemId) async => details[itemId]?.card.quality;

  @override
  Future<ThemeMedia> themeMedia(String itemId) async => themeByItem[itemId] ?? const ThemeMedia();

  @override
  Future<void> setFavorite(String itemId, bool favorite) async { favoriteCalls.add((itemId, favorite)); }

  @override
  Future<void> setPlayed(String itemId, bool played) async { playedCalls.add((itemId, played)); }

  @override
  Future<void> rememberMediaVersion(String itemId, MediaVersion version) async {
    rememberedVersions.add((itemId, version.id));
  }

  @override
  Future<CollectionDetail> collection(String collectionId) async {
    final c = collections[collectionId];
    if (c == null) throw const EmbyViewFailure('未找到合集');
    return c;
  }

  @override
  Future<PersonDetail> person(String personId, {String? name, String? roleHint, MediaCard? sourceItem}) async {
    if (failPersonId == personId) throw const EmbyViewFailure('人物服务超时');
    final p = persons[personId];
    if (p == null) throw const EmbyViewFailure('未找到人物');
    return p;
  }
}

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

EvTvShellSlots _slots() => EvTvShellSlots(
  detail: (_, r) => EvTvDetailPage(itemId: r.itemId),
  collection: (_, r) => EvTvCollectionPage(collectionId: r.collectionId),
  person: (_, r) => EvTvPersonPage(
    personId: r.personId,
    personName: r.name,
    roleHint: r.roleHint,
    sourceItem: r.sourceItem,
    now: () => DateTime.utc(2026, 11, 30),
    birthdayLocalOffset: const Duration(hours: 8),
  ),
);

_RichTvData _buildFixtureData() {
  final bd = SpyArtworkRef('bd_bb'), logo = SpyArtworkRef('logo_bb');
  final still4 = SpyArtworkRef('st4'), still5 = SpyArtworkRef('st5'), still6 = SpyArtworkRef('st6');
  final s1Still = SpyArtworkRef('st_s1e1');
  final bbArt = CardArtwork(
    backdrops: [bd],
    logo: logo,
    landscape: ArtworkPlan(layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)], fallbackTitle: '绝命毒师'),
    stage: ArtworkPlan(layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)], fallbackTitle: '绝命毒师'),
  );
  final ep5Card = MediaCard(
    id: 'ep_s2e5', kind: MediaKind.episode, title: '破损', seasonNumber: 2, episodeNumber: 5,
    duration: const Duration(minutes: 47), overview: '沃尔特试图挽回失控的局面，杰西则面对意外变故。',
  );
  final ep6Card = MediaCard(
    id: 'ep_s2e6', kind: MediaKind.episode, title: '躲猫猫', seasonNumber: 2, episodeNumber: 6,
    duration: const Duration(minutes: 47), overview: '杰西独自追查被抢走的货物，走进一户令人心碎的家庭。',
  );
  final bbDetail = MediaDetail(
    card: MediaCard(
      id: 'series_bb', kind: MediaKind.series, title: '绝命毒师', year: 2008, score: 9.5,
      genres: const ['犯罪', '剧情', '惊悚'], rating: 'TV-MA',
      overview: '高中化学老师沃尔特·怀特确诊肺癌晚期，为了给家人留下一笔钱，他和以前的学生杰西联手制毒。',
      quality: const MediaQuality(resolution: '1080p', audioLabel: '5.1'),
      art: bbArt,
    ),
    episodeCount: 62,
    resume: ResumeCard(
      card: ep5Card,
      target: const PlayTarget(itemId: 'ep_s2e5', startAt: Duration(minutes: 16), seriesId: 'series_bb', seasonId: 's2', episodeNumber: 5),
      position: const Duration(minutes: 16),
      duration: const Duration(minutes: 47),
    ),
    streams: const [
      MediaStreamDetail(type: MediaStreamType.subtitle, index: 2, title: '中英双语', language: 'chi', codec: 'ass', isExternal: true, isDefault: true),
      MediaStreamDetail(type: MediaStreamType.subtitle, index: 3, title: '英语', language: 'eng', codec: 'subrip'),
    ],
    versions: const [
      MediaVersion(id: 'ver_4k', name: '4K REMUX', resolution: '4K', videoRange: '杜比视界', audioLabel: 'TrueHD 5.1', sizeBytes: 42 * 1024 * 1024 * 1024),
      MediaVersion(id: 'ver_1080', name: '1080p WEB-DL', resolution: '1080p', audioLabel: '5.1', sizeBytes: 8 * 1024 * 1024 * 1024),
    ],
    rememberedVersionId: 'ver_1080',
    collection: CollectionMembership(
      id: 'coll_abq', name: '毒师宇宙（系列）', position: 1, total: 2, artwork: bd,
      items: [MediaCard(id: 'movie_elcamino', kind: MediaKind.movie, title: '续命之徒', year: 2019, art: bbArt)],
    ),
  );

  final s1 = const SeasonSummary(id: 's1', name: '第 1 季', number: 1, total: 7);
  final s2 = const SeasonSummary(id: 's2', name: '第 2 季', number: 2, total: 13);
  final s1Eps = SeasonEpisodes(
    season: s1, playedCount: 7,
    episodes: [
      for (var i = 1; i <= 7; i++)
        EpisodeCard(
          card: MediaCard(id: 'ep_s1e$i', kind: MediaKind.episode, title: '第1季第$i集', seasonNumber: 1, episodeNumber: i, duration: const Duration(minutes: 48), overview: '第一季简介 $i'),
          episodeNumber: i, played: true,
          still: ArtworkPlan(layers: [ArtworkLayer(source: s1Still, fit: ArtworkFit.cover)]),
        ),
    ],
  );
  final s2Eps = SeasonEpisodes(
    season: s2, playedCount: 4,
    episodes: [
      EpisodeCard(
        card: const MediaCard(id: 'ep_s2e4', kind: MediaKind.episode, title: '跌落', seasonNumber: 2, episodeNumber: 4, duration: Duration(minutes: 47), overview: '杰西陷入低谷。'),
        episodeNumber: 4, played: true,
        still: ArtworkPlan(layers: [ArtworkLayer(source: still4, fit: ArtworkFit.cover)]),
      ),
      EpisodeCard(
        card: ep5Card, episodeNumber: 5, played: false, resumePosition: const Duration(minutes: 16),
        still: ArtworkPlan(layers: [ArtworkLayer(source: still5, fit: ArtworkFit.cover)]),
      ),
      EpisodeCard(
        card: ep6Card, episodeNumber: 6, played: false,
        still: ArtworkPlan(layers: [ArtworkLayer(source: still6, fit: ArtworkFit.cover)]),
      ),
      for (var i = 7; i <= 16; i++)
        EpisodeCard(
          card: MediaCard(id: 'ep_s2e$i', kind: MediaKind.episode, title: '分集 $i', seasonNumber: 2, episodeNumber: i, duration: const Duration(minutes: 47)),
          episodeNumber: i, played: i <= 9,
          still: ArtworkPlan(layers: [ArtworkLayer(source: still6, fit: ArtworkFit.cover)]),
        ),
    ],
  );
  // Adjust s2Eps to exact 13 episodes with 4 played so tab shows "4 / 13"
  final s2Exact = SeasonEpisodes(
    season: s2, playedCount: 4,
    episodes: [
      for (var i = 1; i <= 3; i++)
        EpisodeCard(card: MediaCard(id: 'ep_s2e$i', kind: MediaKind.episode, title: '前情 $i', seasonNumber: 2, episodeNumber: i, duration: const Duration(minutes: 47)), episodeNumber: i, played: true),
      s2Eps.episodes[0], // ep 4 played
      s2Eps.episodes[1], // ep 5 resuming (index 4)
      s2Eps.episodes[2], // ep 6 unwatched (index 5)
      for (var i = 7; i <= 13; i++)
        EpisodeCard(card: MediaCard(id: 'ep_s2e$i', kind: MediaKind.episode, title: '后续 $i', seasonNumber: 2, episodeNumber: i, duration: const Duration(minutes: 47)), episodeNumber: i, played: false),
    ],
  );

  final similarCard = MediaCard(id: 'series_bcs', kind: MediaKind.series, title: '风骚律师', year: 2015, art: bbArt);
  final personCredit = const PersonCredit(id: 'p_cranston', name: 'Bryan Cranston', role: 'Actor', character: '沃尔特·怀特');

  final film1 = MediaCard(id: 'mov_dk1', kind: MediaKind.movie, title: '蝙蝠侠：侠影之谜', year: 2005, score: 8.4, duration: const Duration(minutes: 140), played: true, art: bbArt);
  final film2 = MediaCard(id: 'mov_dk2', kind: MediaKind.movie, title: '蝙蝠侠：黑暗骑士', year: 2008, score: 9.2, duration: const Duration(minutes: 152), art: bbArt);
  final film3 = MediaCard(id: 'mov_dk3', kind: MediaKind.movie, title: '蝙蝠侠：黑暗骑士崛起', year: 2012, score: 8.8, duration: const Duration(minutes: 164), art: bbArt);

  final collArt = CardArtwork(
    backdrops: [bd],
    landscape: ArtworkPlan(layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)], fallbackTitle: '毒师宇宙'),
    stage: ArtworkPlan(layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)], fallbackTitle: '毒师宇宙'),
  );
  final collAbq = CollectionDetail(
    card: MediaCard(id: 'coll_abq', kind: MediaKind.collection, title: '毒师宇宙（系列）', overview: '阿尔伯克基传奇三部曲。', art: collArt),
    rawName: '毒师宇宙（系列）',
    items: [
      CollectionItem(card: film1, played: true),
      CollectionItem(
        card: film2, played: false,
        resume: ResumeCard(card: film2, target: const PlayTarget(itemId: 'mov_dk2', startAt: Duration(minutes: 60)), position: const Duration(minutes: 60), duration: const Duration(minutes: 152)),
      ),
      CollectionItem(card: film3, played: false),
    ],
  );

  final personCranston = PersonDetail(
    id: 'p_cranston', name: 'Bryan Cranston', primaryRole: 'Actor',
    birthDateUtc: DateTime.utc(1956, 3, 7), birthPlace: '美国洛杉矶',
    overview: '美国演员、导演，凭《绝命毒师》多次获得艾美奖。',
    works: [
      PersonWork(card: bbDetail.card, role: PersonWorkRole.actor, character: '沃尔特·怀特'),
      PersonWork(card: film2, role: PersonWorkRole.director),
    ],
  );

  return _RichTvData(
    details: {
      'series_bb': bbDetail,
      'series_bcs': MediaDetail(card: similarCard),
      'mov_dk2': MediaDetail(card: film2),
    },
    seasonsBySeries: {'series_bb': [s1, s2]},
    episodesBySeason: {'s1': s1Eps, 's2': s2Exact},
    peopleByItem: {'series_bb': [personCredit]},
    similarByItem: {'series_bb': [similarCard]},
    themeByItem: {'series_bb': const ThemeMedia(songs: [_SpyPreviewRef('song_bb', 'Breaking Bad Theme')])},
    collections: {'coll_abq': collAbq},
    persons: {
      'p_cranston': personCranston,
      'p_empty': const PersonDetail(id: 'p_empty', name: '新人演员', primaryRole: 'Actor', works: []),
    },
  );
}

void main() {
  for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
    testWidgets('C2.5 [${mode.name}] Detail hero, episode synopsis linkage, and season switching', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = FakeTvPreferences(LocalPreferences(theme: mode));
      final accounts = FakeTvAccounts(), data = _buildFixtureData(), idle = FakeTvIdle(), immersion = _RecordingImmersion();
      final nav = EvTvNavController(initialRoute: const EvTvDetailRoute('series_bb'), idle: idle);
      addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, immersion: immersion, idle: idle),
        navController: nav, slots: _slots(),
      )));
      await tester.pumpAndSettle();

      // Theme applied properly
      final ctx = tester.element(find.byKey(const Key('ev_tv_detail_page')));
      expect(EvTheme.of(ctx).isPaper, mode == ThemeMode.paper);

      // Hero primary button text + remaining time + spec chips + action buttons
      expect(find.text('第 2 季第 5 集'), findsOneWidget);
      expect(find.text('· 剩 31 分钟'), findsOneWidget);
      expect(find.text('TV-MA'), findsOneWidget);
      expect(find.text('1080p'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_sub_btn')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_fav_btn')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_played_btn')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_detail_more_btn')), findsOneWidget);

      // Season tabs show progress "4 / 13"
      expect(find.text('第 1 季'), findsOneWidget);
      expect(find.text('第 2 季'), findsOneWidget);
      expect(find.text('4 / 13'), findsOneWidget);

      // Navigate Down to season tabs, then Down into episodes rail
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      // Move right in episode rail to ep 5 (index 4) and verify upper synopsis updates
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      expect(find.text('第 5 集 · 破损'), findsOneWidget);
      expect(find.textContaining('沃尔特试图挽回失控的局面'), findsOneWidget);

      // Move right one more to ep 6 -> synopsis dynamically switches
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('第 6 集 · 躲猫猫'), findsOneWidget);
      expect(find.textContaining('杰西独自追查被抢走的货物'), findsOneWidget);

      // Up to season tabs -> Left to Season 1 -> Select -> switches to Season 1 episodes
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_ep_ep_s1e1')), findsOneWidget);
    });
  }

  testWidgets('C2.6 Detail resume play passes Emby resume.target, startAt, chosen version & subtitle, and refreshes on return', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = _buildFixtureData();
    final idle = FakeTvIdle(), immersion = _RecordingImmersion();
    final nav = EvTvNavController(initialRoute: const EvTvDetailRoute('series_bb'), idle: idle);
    PlayTarget? openedTarget;
    final playerCompleter = Completer<void>();
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data,
        immersion: immersion, idle: idle,
        openPlayer: (_, target, {origin, art}) async {
          openedTarget = target;
          await playerCompleter.future;
        },
      ),
      navController: nav, slots: _slots(),
    )));
    await tester.pumpAndSettle();

    // Right to Subtitle button -> OK -> opens modal & blocks idle -> select stream index 2
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_subtitle')), findsOneWidget);
    expect(idle.snapshot.blockers, contains(IdleBlock.modal));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_subtitle')), findsNothing);
    expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));
    expect(find.text('双语'), findsOneWidget);

    // Move to Favorite -> toggle -> verify facade call & caption change
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(data.favoriteCalls, [('series_bb', true)]);
    expect(find.text('已加片单'), findsOneWidget);

    // Move to Played -> toggle -> verify facade call & caption change
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(data.playedCalls, [('series_bb', true)]);

    // Move to More -> open -> pick 4K version -> verify rememberMediaVersion & updated 4K chip
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_detail_modal_more')), findsOneWidget);
    // Focus starts on currently selected ver_1080 (index 1); press Up to ver_4k (index 0) and Select
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(data.rememberedVersions, [('series_bb', 'ver_4k')]);
    expect(find.text('4K'), findsOneWidget);
    expect(find.text('杜比视界'), findsOneWidget);

    // Move back left 4 times to Primary button and press OK
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
    }
    final fetchBeforePlay = data.detailFetchCount;
    final stopsBeforePlay = immersion.stopCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();

    expect(openedTarget, isNotNull);
    expect(openedTarget!.itemId, 'ep_s2e5');
    expect(openedTarget!.startAt, const Duration(minutes: 16));
    expect(openedTarget!.mediaSourceId, 'ver_4k');
    expect(openedTarget!.preferredSubtitleStreamIndex, 2);
    expect(openedTarget!.preferredSubtitleOff, isFalse);
    expect(immersion.stopCalls, greaterThan(stopsBeforePlay));

    // Returning from player refreshes detail progress
    playerCompleter.complete();
    await tester.pumpAndSettle();
    expect(data.detailFetchCount, greaterThan(fetchBeforePlay));

    // Toggle background theme music off via More menu -> updates preferences and stops immersion
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_more_theme_toggle')), findsOneWidget);
    // Focus starts on active ver_4k (index 0); Down twice to reach theme toggle (index 2)
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final stopsBeforeToggle = immersion.stopCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(prefs.current.themeMusic, isFalse);
    expect(immersion.stopCalls, greaterThan(stopsBeforeToggle));
  });

  testWidgets('C2.12 Detail -> Person / Collection -> Back restores focus and stops theme music', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(const LocalPreferences(themeMusic: true));
    final accounts = FakeTvAccounts(), data = _buildFixtureData();
    final idle = FakeTvIdle(), immersion = _RecordingImmersion();
    final nav = EvTvNavController(initialRoute: const EvTvDetailRoute('series_bb'), idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, immersion: immersion, idle: idle),
      navController: nav, slots: _slots(),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(immersion.playedThemes, isEmpty);

    // After 1.5s settle, theme music starts
    await tester.pump(const Duration(milliseconds: 1200));
    expect(immersion.playedThemes.length, 1);
    expect(immersion.playedThemes.first?.id, 'song_bb');

    // Navigate down: hero -> seasons -> episodes -> similar -> cast
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    final castFocusBefore = FocusManager.instance.primaryFocus;
    expect(castFocusBefore, isNotNull);
    final stopsBeforePerson = immersion.stopCalls;

    // Open Person page via OK
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvPersonRoute>());
    expect(find.byKey(const Key('ev_tv_person_page')), findsOneWidget);
    expect(find.text('Bryan Cranston'), findsOneWidget);
    expect(immersion.stopCalls, greaterThan(stopsBeforePerson));

    // Press Back -> returns to Detail & restores focus on the same cast card
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvDetailRoute>());
    expect(FocusManager.instance.primaryFocus, same(castFocusBefore));

    // Down to Collection row -> open Collection page -> Back restores focus
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final collFocusBefore = FocusManager.instance.primaryFocus;
    expect(collFocusBefore, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvCollectionRoute>());
    expect(find.byKey(const Key('ev_tv_collection_page')), findsOneWidget);
    expect(find.text('毒师宇宙'), findsOneWidget); // （系列） suffix stripped

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvDetailRoute>());
    expect(FocusManager.instance.primaryFocus, same(collFocusBefore));
  });

  testWidgets('Collection page primary action uses selectCollectionNextTarget and film rail opens detail or plays', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = _buildFixtureData();
    final idle = FakeTvIdle(), immersion = _RecordingImmersion();
    final nav = EvTvNavController(initialRoute: const EvTvCollectionRoute('coll_abq'), idle: idle);
    final played = <PlayTarget>[];
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data,
        immersion: immersion, idle: idle,
        openPlayer: (_, target, {origin, art}) async { played.add(target); },
      ),
      navController: nav, slots: _slots(),
    )));
    await tester.pumpAndSettle();

    expect(find.text('毒师宇宙'), findsOneWidget);
    expect(find.text('看过 1 / 3 部'), findsOneWidget);
    expect(find.text('继续第 2 部'), findsOneWidget);

    // OK on primary button resumes film 2 at 60 min
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(played.length, 1);
    expect(played.first.itemId, 'mov_dk2');
    expect(played.first.startAt, const Duration(minutes: 60));

    // Down to film rail -> Right to film 2 -> Play key plays directly, OK opens detail
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pumpAndSettle();
    expect(played.length, 2);
    expect(played.last.itemId, 'mov_dk2');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvDetailRoute>());
    expect((nav.current as EvTvDetailRoute).itemId, 'mov_dk2');
  });

  testWidgets('Person page grouped rails open detail, and handles empty works and error retry', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = _buildFixtureData();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(initialRoute: const EvTvPersonRoute('p_cranston'), idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle),
      navController: nav, slots: _slots(),
    )));
    await tester.pumpAndSettle();

    // Circular avatar fallback initial + grouped role rails (出演, 执导)
    expect(find.byKey(const Key('ev_tv_person_avatar_fallback')), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(find.text('出演'), findsOneWidget);
    expect(find.text('执导'), findsOneWidget);

    // OK on focused work opens Detail
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvDetailRoute>());
    expect((nav.current as EvTvDetailRoute).itemId, 'series_bb');

    // Empty works state -> EvTvEmptyState
    nav.push(const EvTvPersonRoute('p_empty'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);

    // Error state -> EvTvErrorCard + Retry recovers
    data.failPersonId = 'p_cranston';
    nav.push(const EvTvPersonRoute('p_cranston'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_error_card')), findsOneWidget);

    data.failPersonId = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_person_page')), findsOneWidget);
    expect(find.text('Bryan Cranston'), findsOneWidget);
  });
}
