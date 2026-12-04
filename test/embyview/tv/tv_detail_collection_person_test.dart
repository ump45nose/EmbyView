import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/collection/collection.dart';
import 'package:moonfin/embyview/ui/tv/detail/detail.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/person/person.dart';

import 'tv_test_helpers.dart';

class _W33TvData extends FakeTvData {
  _W33TvData({
    this.details = const {},
    this.peopleByItem = const {},
    this.collections = const {},
    this.persons = const {},
  });

  final Map<String, MediaDetail> details;
  final Map<String, List<PersonCredit>> peopleByItem;
  final Map<String, CollectionDetail> collections;
  final Map<String, PersonDetail> persons;

  String? failPersonId;
  String? failCollectionId;
  String? failSetPlayedItemId;
  int collectionFetchCount = 0;
  final List<(String id, bool value)> playedCalls = [];

  @override
  Future<MediaDetail> detail(String itemId) async {
    final d = details[itemId];
    if (d == null) throw const EmbyViewFailure('未找到条目');
    return d;
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async => peopleByItem[itemId] ?? const [];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => const [];

  @override
  Future<MediaQuality?> quality(String itemId) async => details[itemId]?.card.quality;

  @override
  Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();

  @override
  Future<void> setPlayed(String itemId, bool played) async {
    playedCalls.add((itemId, played));
    if (failSetPlayedItemId == itemId) {
      throw const EmbyViewFailure('服务器写回超时');
    }
  }

  @override
  Future<CollectionDetail> collection(String collectionId) async {
    collectionFetchCount++;
    if (failCollectionId == collectionId) {
      throw const EmbyViewFailure('合集服务超时');
    }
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

_W33TvData _fixture() {
  final bd = SpyArtworkRef('bd');
  final art = CardArtwork(
    backdrops: [bd],
    poster: ArtworkPlan(
      layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)],
    ),
    landscape: ArtworkPlan(
      layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)],
    ),
    stage: ArtworkPlan(
      layers: [ArtworkLayer(source: bd, fit: ArtworkFit.cover)],
    ),
  );

  final film1 = MediaCard(
    id: 'mov_dk1',
    kind: MediaKind.movie,
    title: '蝙蝠侠：侠影之谜',
    year: 2005,
    score: 8.4,
    duration: const Duration(minutes: 140),
    played: true,
    art: art,
  );
  final film2 = MediaCard(
    id: 'mov_dk2',
    kind: MediaKind.movie,
    title: '蝙蝠侠：黑暗骑士',
    year: 2008,
    score: 9.2,
    duration: const Duration(minutes: 152),
    art: art,
  );
  final film3 = MediaCard(
    id: 'mov_dk3',
    kind: MediaKind.movie,
    title: '蝙蝠侠：黑暗骑士崛起',
    year: 2012,
    score: 8.8,
    duration: const Duration(minutes: 164),
    art: art,
  );
  final tvShow = MediaCard(
    id: 'tv_bb',
    kind: MediaKind.series,
    title: '绝命毒师',
    year: 2008,
    score: 9.5,
    played: true,
    art: art,
  );

  final dkColl = CollectionDetail(
    card: MediaCard(id: 'coll_dk', kind: MediaKind.collection, title: '黑暗骑士（系列）', overview: '诺兰执导的蝙蝠侠三部曲。', art: art),
    rawName: '黑暗骑士（系列）',
    items: [
      CollectionItem(card: film1, played: true),
      CollectionItem(
        card: film2,
        played: false,
        resume: ResumeCard(
          card: film2,
          target: const PlayTarget(itemId: 'mov_dk2', startAt: Duration(minutes: 60)),
          position: const Duration(minutes: 60),
          duration: const Duration(minutes: 152),
        ),
      ),
      CollectionItem(card: film3, played: false),
    ],
  );

  final detailDk2 = MediaDetail(
    card: film2,
    collection: CollectionMembership(
      id: 'coll_dk',
      name: '黑暗骑士（系列）',
      position: 2,
      total: 3,
      artwork: bd,
      items: [film1, film2, film3],
    ),
  );

  // Person with a multi-role work (actor + director) and both movies & series.
  final personMulti = PersonDetail(
    id: 'p_multi',
    name: '克林特·伊斯特伍德',
    primaryRole: 'Actor',
    birthDateUtc: DateTime.utc(1974, 11, 10, 16, 0), // 1974-11-11 in UTC+8
    birthPlace: 'Los Angeles, California, USA',
    overview:
        '美国著名演员、导演与制片人，职业生涯横跨半个多世纪，多次获得奥斯卡最佳导演与最佳影片大奖。'
        '他在西部片与犯罪剧情片领域留下了大量经典银幕形象，并凭借克制冷静的叙事风格广受赞誉。'
        '晚年依然保持高产创作，持续推出深刻探讨人性与社会议题的银幕力作，影响了几代电影创作者。',
    works: [
      PersonWork(
        card: film1,
        role: PersonWorkRole.actor,
        roles: const {PersonWorkRole.actor, PersonWorkRole.director},
        character: '布鲁斯·韦恩',
      ),
      PersonWork(card: film2, role: PersonWorkRole.director),
      PersonWork(card: tvShow, role: PersonWorkRole.actor, character: '沃尔特·怀特'),
    ],
  );

  return _W33TvData(
    details: {
      'mov_dk2': detailDk2,
      'mov_dk1': MediaDetail(card: film1),
      'tv_bb': MediaDetail(card: tvShow),
    },
    peopleByItem: {
      'mov_dk2': const [PersonCredit(id: 'p_multi', name: '克林特·伊斯特伍德', role: 'Actor', character: '布鲁斯·韦恩')],
    },
    collections: {
      'coll_dk': dkColl,
      'coll_empty': const CollectionDetail(
        card: MediaCard(id: 'coll_empty', kind: MediaKind.collection, title: '空合集'),
        rawName: '空合集',
      ),
    },
    persons: {
      'p_multi': personMulti,
      'p_empty': const PersonDetail(id: 'p_empty', name: '新人演员', primaryRole: 'Actor', works: []),
    },
  );
}

void main() {
  for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
    testWidgets(
      'C3.3.1 & C3.3.3 [${mode.name}] Collection hero, sequential queue, mark-all partial failure reload, min font & Paper focus',
      (tester) async {
        configureTvTestViewport(tester);
        final prefs = FakeTvPreferences(LocalPreferences(theme: mode));
        final accounts = FakeTvAccounts();
        final data = _fixture();
        final idle = FakeTvIdle();
        final played = <PlayTarget>[];
        final nav = EvTvNavController(initialRoute: const EvTvHomeRoute(), idle: idle)
          ..push(const EvTvCollectionRoute('coll_dk'));
        addTearDown(() async {
          nav.dispose();
          await prefs.close();
          await accounts.close();
          await idle.close();
        });

        await tester.pumpWidget(
          _tvApp(
            EvTvShellHost(
              services: EmbyViewServices(
                preferences: prefs,
                accounts: accounts,
                sessionId: 's1',
                data: data,
                idle: idle,
                openPlayer: (_, target, {origin, art}) async {
                  played.add(target);
                },
              ),
              navController: nav,
              slots: _slots(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_tv_collection_page')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_collection_back_btn')), findsOneWidget);
        expect(find.text('黑暗骑士'), findsOneWidget); // （系列） stripped
        expect(find.text('看过 1 / 3 部'), findsOneWidget);
        expect(find.text('继续第 2 部'), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_collection_info')), findsOneWidget);

        // Min font >= 28du and Paper deep-ink focus tokens.
        expectTvMinFont(tester);
        if (mode == ThemeMode.paper) {
          final tokens = EvTvTokens.of(tester.element(find.byKey(const Key('ev_tv_collection_page'))));
          expect(tokens.focusBg, const Color(0xFF141413));
          expect(tokens.focusFg, const Color(0xFFFAF9F5));
        }

        // Toggle `按顺序连播` ON -> primary play passes queueItemIds [mov_dk2, mov_dk3].
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(played.length, 1);
        expect(played.first.itemId, 'mov_dk2');
        expect(played.first.startAt, const Duration(minutes: 60));
        expect(played.first.queueItemIds, ['mov_dk2', 'mov_dk3']);

        // Mark-all partial failure MUST re-read server collection state and show error banner.
        data.failSetPlayedItemId = 'mov_dk3';
        final fetchesBefore = data.collectionFetchCount;
        await tester.tap(find.byKey(const Key('ev_tv_collection_mark_all_btn')));
        await tester.pumpAndSettle();
        expect(data.collectionFetchCount, greaterThan(fetchesBefore));
        expect(find.byKey(const Key('ev_tv_collection_mark_all_error')), findsOneWidget);
        expect(find.text('看过 1 / 3 部'), findsOneWidget); // did NOT fake 3 / 3!
      },
    );

    testWidgets(
      'C3.3.2 & C3.3.3 [${mode.name}] Person portrait, local birthday, bio toggle, hasRole multi-role filter, sort & min font',
      (tester) async {
        configureTvTestViewport(tester);
        final prefs = FakeTvPreferences(LocalPreferences(theme: mode));
        final accounts = FakeTvAccounts();
        final data = _fixture();
        final idle = FakeTvIdle();
        final nav = EvTvNavController(initialRoute: const EvTvHomeRoute(), idle: idle)
          ..push(const EvTvPersonRoute('p_multi'));
        addTearDown(() async {
          nav.dispose();
          await prefs.close();
          await accounts.close();
          await idle.close();
        });

        await tester.pumpWidget(
          _tvApp(
            EvTvShellHost(
              services: EmbyViewServices(
                preferences: prefs,
                accounts: accounts,
                sessionId: 's1',
                data: data,
                idle: idle,
              ),
              navController: nav,
              slots: _slots(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_tv_person_page')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_person_back_btn')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_person_avatar_fallback')), findsOneWidget);
        expect(find.text('克林特·伊斯特伍德'), findsOneWidget);
        // UTC 1974-11-10T16:00Z +8h == 1974 年 11 月 11 日出生 · 52 岁
        expect(find.textContaining('1974 年 11 月 11 日出生 · 52 岁'), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_person_bio_toggle')), findsOneWidget);
        expect(find.text('饰 布鲁斯·韦恩 · 2005'), findsOneWidget);

        expectTvMinFont(tester);
        if (mode == ThemeMode.paper) {
          final tokens = EvTvTokens.of(tester.element(find.byKey(const Key('ev_tv_person_page'))));
          expect(tokens.focusBg, const Color(0xFF141413));
          expect(tokens.focusFg, const Color(0xFFFAF9F5));
        }

        // Expand & collapse bio.
        await tester.tap(find.byKey(const Key('ev_tv_person_bio_toggle')));
        await tester.pumpAndSettle();
        expect(find.text('收起'), findsOneWidget);

        // Multi-role work (`mov_dk1` is both actor & director) MUST appear under `执导` via hasRole!
        await tester.tap(find.byKey(const Key('ev_tv_person_chip_director')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_tv_person_work_mov_dk1')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_person_work_mov_dk2')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_person_work_tv_bb')), findsNothing);

        // Switch to `剧集` chip -> only tv_bb.
        await tester.tap(find.byKey(const Key('ev_tv_person_chip_tv')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_tv_person_work_tv_bb')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_person_work_mov_dk1')), findsNothing);

        // Back to `全部` and switch sort to `按评分` -> highest rated tv_bb (9.5) is first.
        await tester.tap(find.byKey(const Key('ev_tv_person_chip_all')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_tv_person_sort_score')));
        await tester.pumpAndSettle();
        final tvRect = tester.getRect(find.byKey(const Key('ev_tv_person_work_tv_bb')));
        final dk1Rect = tester.getRect(find.byKey(const Key('ev_tv_person_work_mov_dk1')));
        expect(tvRect.left, lessThan(dk1Rect.left));
      },
    );
  }

  testWidgets('C3.3.3 Collection & Person empty/error retry and Detail <-> Collection/Person back focus restore', (
    tester,
  ) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final data = _fixture();
    final idle = FakeTvIdle();
    final nav = EvTvNavController(initialRoute: const EvTvDetailRoute('mov_dk2'), idle: idle);
    addTearDown(() async {
      nav.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
    });

    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1', data: data, idle: idle),
          navController: nav,
          slots: _slots(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Detail -> Collection via collection link -> Back restores focus.
    await tester.tap(find.byKey(const Key('ev_tv_detail_coll_link')));
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvCollectionRoute>());
    expect(find.byKey(const Key('ev_tv_collection_page')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvDetailRoute>());

    // Detail -> Person via D-pad down to cast card -> Back restores focus to cast card.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final castFocus = FocusManager.instance.primaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvPersonRoute>());
    expect(find.byKey(const Key('ev_tv_person_page')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvDetailRoute>());
    expect(FocusManager.instance.primaryFocus, same(castFocus));

    // Collection empty & error retry.
    nav.push(const EvTvCollectionRoute('coll_empty'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_state_empty')), findsOneWidget);

    data.failCollectionId = 'coll_dk';
    nav.push(const EvTvCollectionRoute('coll_dk'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_state_error')), findsOneWidget);
    data.failCollectionId = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_collection_page')), findsOneWidget);

    // Person empty & error retry.
    nav.push(const EvTvPersonRoute('p_empty'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_state_empty')), findsOneWidget);

    data.failPersonId = 'p_multi';
    nav.push(const EvTvPersonRoute('p_multi'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_state_error')), findsOneWidget);
    data.failPersonId = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_person_page')), findsOneWidget);
  });
}
