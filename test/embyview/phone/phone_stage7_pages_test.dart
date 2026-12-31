import 'dart:async';

import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/phone/collection/phone_collection_mapping.dart';
import 'package:moonfin/embyview/ui/phone/collection/phone_collection_page.dart';
import 'package:moonfin/embyview/ui/phone/collection/phone_collection_view.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/person/phone_person_mapping.dart';
import 'package:moonfin/embyview/ui/phone/person/phone_person_page.dart';
import 'package:moonfin/embyview/ui/phone/person/phone_person_view.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/search/phone_search_mapping.dart';
import 'package:moonfin/embyview/ui/phone/search/phone_search_page.dart';
import 'package:moonfin/embyview/ui/phone/search/phone_search_view.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import 'shared_test_helpers.dart';

class _FakePlayback extends Fake implements EmbyViewPlayback {}

class _FakePlaybackEvents implements PlaybackEvents {
  final _ended = StreamController<PlaybackEnded>.broadcast();

  @override
  Stream<PlaybackEnded> get ended => _ended.stream;

  @override
  Stream<WatchedChanged> get watchedChanged => const Stream.empty();

  @override
  void reportWatchedChanged(WatchedChanged event) {}

  void emitEnded(PlaybackEnded event) => _ended.add(event);

  Future<void> close() => _ended.close();
}

class _FakeNetworkMonitor implements PhoneNetworkMonitor {
  _FakeNetworkMonitor(this.kind);
  PhoneNetworkKind kind;
  final _ctrl = StreamController<PhoneNetworkKind>.broadcast();

  @override
  Future<PhoneNetworkKind> currentNetwork() async => kind;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _ctrl.stream;
}

class _Stage7FakeData extends FakeData {
  CollectionDetail? collectionResult;
  Object? collectionError;
  final List<(String, bool)> setPlayedCalls = [];

  PersonDetail? personResult;
  Object? personError;

  SearchLanding landingResult = const SearchLanding(
    recentTerms: ['诺兰', '007'],
  );
  HomeData? homeResult;
  List<PersonCredit> detailPeople = const [];
  final List<String> searchCalls = [];
  final List<int> searchOffsets = [];
  final List<String> recordedTerms = [];
  SearchResults Function(String term, int offset)? onSearch;
  Future<SearchResults> Function(String term, int offset)? onSearchAsync;
  MediaDetail Function(String itemId)? onDetail;

  @override
  Future<CollectionDetail> collection(String collectionId) async {
    if (collectionError != null) throw collectionError!;
    return collectionResult!;
  }

  @override
  Future<void> setPlayed(String itemId, bool played) async {
    setPlayedCalls.add((itemId, played));
    final cur = collectionResult;
    if (cur != null) {
      collectionResult = CollectionDetail(
        card: cur.card,
        rawName: cur.rawName,
        items: [
          for (final item in cur.items)
            item.card.id == itemId
                ? CollectionItem(card: item.card, played: played)
                : item,
        ],
      );
    }
  }

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async {
    if (personError != null) throw personError!;
    return personResult!;
  }

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async => landingResult;

  List<SearchGenreTile> genresResult = const [];

  @override
  Future<List<SearchGenreTile>> searchGenres({String? zoneId}) async => genresResult;

  @override
  Future<SearchResults> search(
    String query, {
    String? zoneId,
    int offset = 0,
    int limit = 20,
  }) async {
    searchCalls.add(query);
    searchOffsets.add(offset);
    if (onSearchAsync != null) return onSearchAsync!(query, offset);
    if (onSearch != null) return onSearch!(query, offset);
    return const SearchResults();
  }

  @override
  Future<void> recordSearchTerm(String text) async {
    recordedTerms.add(text);
  }

  @override
  Future<MediaDetail> detail(String itemId) async {
    if (onDetail != null) return onDetail!(itemId);
    return MediaDetail(
      card: MediaCard(id: itemId, kind: MediaKind.movie, title: '详情 $itemId'),
    );
  }

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async =>
      homeResult ?? const HomeData();

  @override
  Future<List<PersonCredit>> people(String itemId) async => detailPeople;
}

Widget _wrap(Widget child) => MediaQuery(
      data: const MediaQueryData(size: Size(390, 844)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: EvThemeScope(themeMode: ThemeMode.cinema, child: child),
      ),
    );

EmbyViewServices _services(
  _Stage7FakeData data, {
  PlaybackEvents? playbackEvents,
  EmbyViewPreferences? preferences,
  Future<void> Function(BuildContext, PlayTarget, {CardArtwork? art, Rect? origin})?
      openPlayer,
}) =>
    EmbyViewServices(
      sessionId: 'phone_stage7_test',
      accounts: FakeAccounts(),
      data: data,
      playback: _FakePlayback(),
      preferences: preferences ?? FakePreferences(),
      immersion: FakeImmersion(),
      playbackEvents: playbackEvents,
      openPlayer: openPlayer,
    );

void main() {
  group('mapping tests', () {
    test('mapPhoneCollectionState maps loading, error, metaLine, next and allPlayed', () {
      expect(
        mapPhoneCollectionState(
          detail: null,
          loading: true,
          error: null,
          next: null,
          saving: false,
        ).loading,
        isTrue,
      );

      final err = mapPhoneCollectionState(
        detail: null,
        loading: false,
        error: const EmbyViewFailure('网络超时'),
        next: null,
        saving: false,
      );
      expect(err.showingError, isTrue);
      expect(err.errorDetails, '网络超时');

      const items = [
        CollectionItem(
          card: MediaCard(
            id: 'b1',
            kind: MediaKind.movie,
            title: '诺博士',
            year: 1962,
            duration: Duration(minutes: 109, seconds: 40),
            score: 7.0,
          ),
          played: true,
        ),
        CollectionItem(
          card: MediaCard(
            id: 'b2',
            kind: MediaKind.movie,
            title: '俄罗斯之恋',
            year: 1963,
            duration: Duration(minutes: 114, seconds: 40),
            score: 7.1,
          ),
          played: false,
        ),
      ];
      final detail = CollectionDetail(
        card: const MediaCard(id: 'col1', kind: MediaKind.collection, title: '007（系列）'),
        rawName: '007（系列）',
        items: items,
      );
      final next = selectCollectionNextTarget(items);
      final mapped = mapPhoneCollectionState(
        detail: detail,
        loading: false,
        error: null,
        next: next,
        saving: false,
      );
      expect(mapped.title, '007');
      expect(mapped.score, '7.0');
      expect(mapped.metaItems, ['1962–1963', '共 3 小时 45 分']);
      expect(mapped.nextActionLabel, '接着看第 2 部');
      expect(mapped.allPlayedLabel, '全部已看');
      expect(mapped.entries[0].played, isTrue);
      expect(mapped.entries[0].metaLine, '1962 · 110 分钟 · ★ 7');
      expect(mapped.entries[1].metaLine, '1963 · 115 分钟 · ★ 7.1');
    });

    test('合集总时长：有条目缺时长或含剧集时不显示', () {
      List<String> meta(List<MediaCard> cards) => mapPhoneCollectionState(
            detail: CollectionDetail(
              card: const MediaCard(
                id: 'col1',
                kind: MediaKind.collection,
                title: '测试合集',
              ),
              rawName: '测试合集',
              items: [
                for (final card in cards) CollectionItem(card: card, played: false),
              ],
            ),
            loading: false,
            error: null,
            next: null,
            saving: false,
          ).metaItems;
      const film = MediaCard(
        id: 'a',
        kind: MediaKind.movie,
        title: '甲',
        duration: Duration(minutes: 90),
      );
      expect(meta(const [film, film]), ['共 3 小时']);
      expect(
        meta(const [film, MediaCard(id: 'b', kind: MediaKind.movie, title: '乙')]),
        isEmpty,
      );
      expect(
        meta(const [
          film,
          MediaCard(
            id: 'c',
            kind: MediaKind.series,
            title: '丙',
            duration: Duration(minutes: 45),
          ),
        ]),
        isEmpty,
      );
    });

    testWidgets('合集页：大图占满首屏，超过 6 部横向滑动', (tester) async {
      tester.view.physicalSize = const Size(411, 914);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Widget page(int count) => Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(size: tester.view.physicalSize),
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                child: PhoneCollectionPage(
                  state: PhoneCollectionState(
                    title: '测试合集',
                    score: '8.6',
                    metaItems: const ['2005–2012', '共 7 小时 37 分'],
                    overview: '简介',
                    nextActionLabel: '从头看第 1 部',
                    allPlayedLabel: '全部已看',
                    entries: [
                      for (var i = 0; i < count; i++)
                        PhoneCollectionEntry(
                          card: MediaCard(
                            id: 'f$i',
                            kind: MediaKind.movie,
                            title: '影片 $i',
                          ),
                          displayTitle: '影片 $i',
                          metaLine: '2005 · 140 分钟',
                          played: i == 0,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );

      await tester.pumpWidget(page(3));
      await tester.pump(const Duration(seconds: 1));
      final header = tester.getTopLeft(find.text('按上映顺序')).dy;
      expect(header, greaterThan(914 * 0.86));
      expect(header, lessThan(914 * 0.96));
      expect(tester.getTopLeft(find.text('测试合集')).dy, greaterThan(914 * 0.5));
      expect(find.byKey(const Key('ev_phone_collection_progress')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_collection_track')), findsNothing);

      await tester.pumpWidget(page(7));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('ev_phone_collection_track')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Far too many films for one segment each: one continuous bar, no overflow.
      tester.view.physicalSize = const Size(360, 780);
      await tester.pumpWidget(page(170));
      await tester.pump(const Duration(seconds: 1));
      final segments = find.descendant(
        of: find.byKey(const Key('ev_phone_collection_progress')),
        matching: find.byType(FractionallySizedBox),
      );
      expect(segments, findsOneWidget);
      expect(
        tester.widget<FractionallySizedBox>(segments).widthFactor,
        closeTo(1 / 170, 1e-9),
      );
      expect(tester.takeException(), isNull);
    });

    test('mapPhonePersonState maps single work and multi-role chips with sortLabel', () {
      final single = PersonDetail(
        id: 'p1',
        name: 'Cillian Murphy',
        birthDateUtc: DateTime.utc(1976, 5, 25),
        birthPlace: '科克',
        works: const [
          PersonWork(
            card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间'),
            role: PersonWorkRole.actor,
          ),
        ],
      );
      final singleState = mapPhonePersonState(
        person: single,
        loading: false,
        error: null,
        filter: 'all',
        sortByScore: false,
        filteredWorks: single.works,
      );
      expect(singleState.roleChips.single.label, '库里');
      expect(singleState.singleWorkHint, '库里只有这一部');
      expect(singleState.sortLabel, isNull);
      expect(singleState.metaLine, '演员 · 1976 · 科克');

      const multiWorks = [
        PersonWork(
          card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010, score: 8.8),
          role: PersonWorkRole.director,
          roles: {PersonWorkRole.director, PersonWorkRole.producer},
        ),
        PersonWork(
          card: MediaCard(id: 'm2', kind: MediaKind.movie, title: '星际穿越', year: 2014, score: 9.0),
          role: PersonWorkRole.director,
        ),
      ];
      final multi = PersonDetail(id: 'p2', name: 'Nolan', works: multiWorks);
      final multiState = mapPhonePersonState(
        person: multi,
        loading: false,
        error: null,
        filter: 'producer',
        sortByScore: true,
        filteredWorks: [multiWorks.first],
      );
      expect(multiState.roleChips.map((c) => c.label), ['全部', '导演', '制片']);
      expect(multiState.roleChips.last.selected, isTrue);
      expect(multiState.sortLabel, '按评分');
      expect(multiState.works.length, 1);
    });

    test('mapPhoneSearchState 组字期间只显示与输入框一致且有结果的预览，没结果不显示空状态', () {
      PhoneSearchState map({
        required String query,
        required String resultQuery,
        required SearchResults? results,
      }) =>
          mapPhoneSearchState(
            query: query,
            activeQuery: resultQuery,
            resultQuery: resultQuery,
            composing: true,
            landing: null,
            results: results,
            people: const [],
            loadingLanding: false,
            searching: false,
            loadingMore: false,
            landingError: null,
            searchError: null,
            playingCardId: null,
            playError: null,
          );
      const hit = SearchResults(
        groups: [
          SearchGroup(
            libraryId: 'm',
            name: '电影',
            items: [MediaCard(id: 'a', kind: MediaKind.movie, title: 'Inception')],
            total: 1,
          ),
        ],
        total: 1,
      );
      expect(map(query: 'inc', resultQuery: 'inc', results: hit).mediaResults, hasLength(1));
      // 旧结果（词不一致）不显示。
      expect(map(query: 'inca', resultQuery: 'inc', results: hit).mediaResults, isEmpty);
      // 预览没结果：不显示「没有结果」。
      final none = map(query: 'ni', resultQuery: 'ni', results: const SearchResults());
      expect(none.showingEmpty, isFalse);
    });

    test('mapPhoneSearchState does not show empty while composing', () {
      final composingState = mapPhoneSearchState(
        query: "n'l",
        activeQuery: '',
        resultQuery: '',
        composing: true,
        landing: const SearchLanding(recentTerms: ['诺兰']),
        results: null,
        people: const [],
        loadingLanding: false,
        searching: false,
        loadingMore: false,
        landingError: null,
        searchError: null,
        playingCardId: null,
        playError: null,
      );
      expect(composingState.showingEmpty, isFalse);

      final emptyState = mapPhoneSearchState(
        query: '纳兰性德',
        activeQuery: '纳兰性德',
        resultQuery: '纳兰性德',
        composing: false,
        landing: null,
        results: const SearchResults(),
        people: const [],
        loadingLanding: false,
        searching: false,
        loadingMore: false,
        landingError: null,
        searchError: null,
        playingCardId: null,
        playError: null,
      );
      expect(emptyState.showingEmpty, isTrue);
    });
  });

  group('widget integration tests', () {
    testWidgets('PhoneCollectionView supports next play, single play, toggleAllPlayed and playback refresh', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final data = _Stage7FakeData()
        ..collectionResult = const CollectionDetail(
          card: MediaCard(id: 'col1', kind: MediaKind.collection, title: '007 系列'),
          rawName: '007 系列',
          items: [
            CollectionItem(
              card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '诺博士', year: 1962),
              played: true,
            ),
            CollectionItem(
              card: MediaCard(id: 'm2', kind: MediaKind.movie, title: '俄罗斯之恋', year: 1963),
              played: false,
            ),
          ],
        );
      final events = _FakePlaybackEvents();
      addTearDown(events.close);

      final playedTargets = <PlayTarget>[];
      final openedDetails = <String>[];

      await tester.pumpWidget(
        _wrap(
          PhoneCollectionView(
            services: _services(data, playbackEvents: events),
            collectionId: 'col1',
            onOpenDetail: openedDetails.add,
            onPlayTarget: (t, {art}) async => playedTargets.add(t),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('接着看第 2 部'), findsOneWidget);
      expect(
        find.byKey(const Key('ev_phone_collection_all_played')),
        findsOneWidget,
      );

      // Next play
      await tester.tap(find.byKey(const Key('ev_phone_collection_next')));
      await tester.pump();
      expect(playedTargets.last.itemId, 'm2');
      expect(playedTargets.last.queueItemIds, ['m2']);

      // Single item play
      await tester.ensureVisible(find.byKey(const Key('ev_phone_collection_play_m1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_phone_collection_play_m1')));
      await tester.pump();
      expect(playedTargets.last.itemId, 'm1');
      expect(playedTargets.last.queueItemIds, isEmpty);

      // Tap row -> open detail
      await tester.ensureVisible(find.byKey(const Key('ev_phone_collection_entry_m1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_phone_collection_entry_m1')));
      await tester.pump();
      expect(openedDetails, ['m1']);

      // Toggle all played
      await tester.ensureVisible(find.byKey(const Key('ev_phone_collection_all_played')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_phone_collection_all_played')));
      await tester.pumpAndSettle();
      expect(data.setPlayedCalls, [('m2', true)]);
      expect(
        tester
            .widget<EvToggleIconButton>(
              find.byKey(const Key('ev_phone_collection_all_played')),
            )
            .value,
        isTrue,
      );

      // Playback ended refreshes collection
      data.collectionResult = const CollectionDetail(
        card: MediaCard(id: 'col1', kind: MediaKind.collection, title: '007 系列'),
        rawName: '007 系列',
        items: [
          CollectionItem(
            card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '诺博士', year: 1962),
            played: false,
          ),
          CollectionItem(
            card: MediaCard(id: 'm2', kind: MediaKind.movie, title: '俄罗斯之恋', year: 1963),
            played: false,
          ),
        ],
      );
      events.emitEnded(const PlaybackEnded([PlayTarget(itemId: 'm2')]));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EvToggleIconButton>(
              find.byKey(const Key('ev_phone_collection_all_played')),
            )
            .value,
        isFalse,
      );
    });

    testWidgets('PhonePersonView filters and sorts via PersonLogic', (tester) async {
      final data = _Stage7FakeData()
        ..personResult = const PersonDetail(
          id: 'p1',
          name: 'Christopher Nolan',
          works: [
            PersonWork(
              card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '旧高分', year: 2000, score: 9.5),
              role: PersonWorkRole.director,
              roles: {PersonWorkRole.director},
            ),
            PersonWork(
              card: MediaCard(id: 'm2', kind: MediaKind.movie, title: '新低分', year: 2020, score: 7.0),
              role: PersonWorkRole.producer,
              roles: {PersonWorkRole.producer},
            ),
          ],
        );

      final openedDetails = <String>[];
      await tester.pumpWidget(
        _wrap(
          PhonePersonView(
            services: _services(data),
            personId: 'p1',
            onOpenDetail: openedDetails.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default sort by year: m2 (2020) before m1 (2000)
      var page = tester.widget<PhonePersonPage>(find.byType(PhonePersonPage));
      expect(page.state.works.map((w) => w.id), ['m2', 'm1']);
      expect(page.state.sortLabel, '按年份');

      // Toggle sort -> score: m1 (9.5) before m2 (7.0)
      await tester.tap(find.byKey(const Key('ev_phone_person_sort')));
      await tester.pumpAndSettle();
      page = tester.widget<PhonePersonPage>(find.byType(PhonePersonPage));
      expect(page.state.works.map((w) => w.id), ['m1', 'm2']);
      expect(page.state.sortLabel, '按评分');

      // Filter by producer
      await tester.tap(find.byKey(const Key('ev_phone_person_role_producer')));
      await tester.pumpAndSettle();
      page = tester.widget<PhonePersonPage>(find.byType(PhonePersonPage));
      expect(page.state.works.map((w) => w.id), ['m2']);

      // Tap work -> opens detail
      await tester.tap(find.byKey(const Key('ev_phone_person_work_m2')));
      await tester.pump();
      expect(openedDetails, ['m2']);
    });

    testWidgets('PhoneSearchView ignores IME composing, supports loadMore and bestMatch play', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final data = _Stage7FakeData()
        ..onSearch = (term, offset) {
          if (offset == 0) {
            return SearchResults(
              bestMatch: const MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010),
              groups: const [
                SearchGroup(
                  libraryId: 'people',
                  name: '人物',
                  items: [MediaCard(id: 'p1', kind: MediaKind.movie, title: 'Christopher Nolan', rating: '导演')],
                  total: 1,
                ),
                SearchGroup(
                  libraryId: 'movies',
                  name: '电影',
                  items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010)],
                  total: 2,
                  nextOffset: 1,
                ),
              ],
              total: 2,
              nextOffset: 1,
            );
          }
          return const SearchResults(
            groups: [
              SearchGroup(
                libraryId: 'movies',
                name: '电影',
                items: [MediaCard(id: 'm2', kind: MediaKind.movie, title: '星际穿越', year: 2014)],
                total: 2,
              ),
            ],
            total: 2,
          );
        };

      final played = <PlayTarget>[];
      final openedPeople = <String>[];

      await tester.pumpWidget(
        _wrap(
          PhoneSearchView(
            services: _services(data),
            onOpenPerson: (id, {name, roleHint}) => openedPeople.add(id),
            onPlayTarget: (t, {art}) async => played.add(t),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 拼音键盘组字（纯字母，文本上与英文单词相同）。
      // 旧验收语义是「组字期间一律不发查询」(searchCalls 为空)，现已替换为：
      // 只允许一次临时预览查询，不提交、不进搜索历史、组字区原样保留。
      final editable = tester.widget<EditableText>(
        find.byKey(const Key('ev_phone_search_input')),
      );
      editable.controller.value = const TextEditingValue(
        text: 'nl',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(data.searchCalls.every((t) => t == 'nl'), isTrue);
      expect(editable.controller.text, 'nl');
      expect(editable.controller.value.composing, const TextRange(start: 0, end: 2));
      await tester.pump(const Duration(milliseconds: 1800));
      expect(data.recordedTerms, isEmpty);

      // Commit composing -> triggers debounced search
      editable.controller.value = const TextEditingValue(
        text: '诺兰',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange.empty,
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(data.searchCalls.last, '诺兰');
      expect(data.searchCalls.where((t) => t == '诺兰'), hasLength(1));
      expect(find.text('最佳匹配'), findsOneWidget);
      expect(find.text('Christopher Nolan'), findsOneWidget);

      // Load more
      await tester.tap(find.byKey(const Key('ev_phone_search_load_more')));
      await tester.pumpAndSettle();
      expect(data.searchOffsets.last, 1);
      expect(find.byKey(const Key('ev_phone_search_media_m2')), findsOneWidget);

      // Play best match
      await tester.tap(find.byKey(const Key('ev_phone_search_best_play')));
      await tester.pumpAndSettle();
      expect(played.length, 1);
      expect(played.single.itemId, 'm1');

      // Tap person
      await tester.tap(find.byKey(const Key('ev_phone_search_person_p1')));
      await tester.pump();
      expect(openedPeople, ['p1']);
    });

    testWidgets('手机搜索：英文输入（已提交的字母）不按搜索键也实时出结果', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final data = _Stage7FakeData()
        ..onSearch = (term, offset) => SearchResults(
              groups: [
                SearchGroup(
                  libraryId: 'movies',
                  name: '电影',
                  items: [MediaCard(id: 'inception', kind: MediaKind.movie, title: 'Inception', year: 2010)],
                  total: 1,
                ),
              ],
              total: 1,
            );
      await tester.pumpWidget(_wrap(PhoneSearchView(services: _services(data))));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('ev_phone_search_input')), 'Incep');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(data.searchCalls, ['Incep']);
      expect(find.byKey(const Key('ev_phone_search_media_inception')), findsOneWidget);
    });

    testWidgets('手机搜索：英文组字区临时预览——不提交、不记历史、不动组字区与焦点，删字跟着刷新', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final data = _Stage7FakeData()
        ..onSearch = (term, offset) => SearchResults(
              groups: [
                SearchGroup(
                  libraryId: 'movies',
                  name: '电影',
                  items: [MediaCard(id: 'inception', kind: MediaKind.movie, title: 'Inception', year: 2010)],
                  total: 1,
                ),
              ],
              total: 1,
            );
      await tester.pumpWidget(_wrap(PhoneSearchView(services: _services(data))));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const Key('ev_phone_search_input')));
      final editable = tester.widget<EditableText>(find.byKey(const Key('ev_phone_search_input')));
      void compose(String text) => editable.controller.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
            composing: TextRange(start: 0, end: text.length),
          );

      compose('Incep');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(data.searchCalls, ['Incep']);
      expect(find.byKey(const Key('ev_phone_search_media_inception')), findsOneWidget);
      expect(editable.controller.value.composing, const TextRange(start: 0, end: 5));
      expect(editable.focusNode.hasFocus, isTrue);

      // 删字：预览跟着刷新，组字区仍在。
      compose('Ince');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(data.searchCalls, ['Incep', 'Ince']);
      expect(find.byKey(const Key('ev_phone_search_media_inception')), findsOneWidget);

      // 组字期间空闲再久也不进搜索历史。
      await tester.pump(const Duration(milliseconds: 1800));
      expect(data.recordedTerms, isEmpty);

      // 输入法提交后（组字区清空）才算已输入：照常搜索并进历史。
      editable.controller.value = const TextEditingValue(
        text: 'Ince ',
        selection: TextSelection.collapsed(offset: 5),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 1800));
      expect(data.recordedTerms, ['Ince']);
    });

    testWidgets('手机搜索：拼音组字→选字提交，旧预览请求晚到不覆盖新结果；汉字/分隔符组字不发查询', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      SearchResults one(String id, String title) => SearchResults(
            groups: [
              SearchGroup(
                libraryId: 'movies',
                name: '电影',
                items: [MediaCard(id: id, kind: MediaKind.movie, title: title, year: 2014)],
                total: 1,
              ),
            ],
            total: 1,
          );
      final slowPreview = Completer<SearchResults>();
      final data = _Stage7FakeData()
        ..onSearchAsync = (term, offset) {
          if (term == 'nl') return slowPreview.future;
          return Future.value(one('new', '诺兰传'));
        };
      await tester.pumpWidget(_wrap(PhoneSearchView(services: _services(data))));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const Key('ev_phone_search_input')));
      final editable = tester.widget<EditableText>(find.byKey(const Key('ev_phone_search_input')));
      void compose(String text) => editable.controller.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
            composing: TextRange(start: 0, end: text.length),
          );

      // 汉字、带分隔符的组字区：不发任何查询。
      compose('盗梦');
      await tester.pump(const Duration(milliseconds: 400));
      compose("ni'hao");
      await tester.pump(const Duration(milliseconds: 400));
      expect(data.searchCalls, isEmpty);

      // 单音节拼音和英文一样：只发一次临时预览（慢，未返回）。
      compose('nl');
      await tester.pump(const Duration(milliseconds: 350));
      expect(data.searchCalls, ['nl']);

      // 选字上屏：新查询先回来。
      editable.controller.value = const TextEditingValue(
        text: '诺兰',
        selection: TextSelection.collapsed(offset: 2),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(data.searchCalls, ['nl', '诺兰']);
      expect(find.byKey(const Key('ev_phone_search_media_new')), findsOneWidget);

      // 旧预览这时才回来，不能覆盖。
      slowPreview.complete(one('old', 'NL 预览'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_media_old')), findsNothing);
      expect(find.byKey(const Key('ev_phone_search_media_new')), findsOneWidget);

      // 历史里只有上屏后的词，没有拼音。
      await tester.pump(const Duration(milliseconds: 1800));
      expect(data.recordedTerms, ['诺兰']);
    });

    // 组字预览里点结果：能导航，但未提交的组字原词不进历史、不重复查询。
    for (final target in ['media', 'person', 'best']) {
      testWidgets('手机搜索：点组字预览里的${{'media': '影片', 'person': '人物', 'best': '最佳匹配播放'}[target]}，不记历史、不重查，返回后仍在', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final data = _Stage7FakeData()
          ..onSearch = (term, offset) => const SearchResults(
                bestMatch: MediaCard(id: 'inception', kind: MediaKind.movie, title: 'Inception', year: 2010),
                groups: [
                  SearchGroup(
                    libraryId: 'people',
                    name: '人物',
                    items: [MediaCard(id: 'p1', kind: MediaKind.movie, title: 'Christopher Nolan', rating: '导演')],
                    total: 1,
                  ),
                  SearchGroup(
                    libraryId: 'movies',
                    name: '电影',
                    items: [MediaCard(id: 'inception', kind: MediaKind.movie, title: 'Inception', year: 2010)],
                    total: 1,
                  ),
                ],
                total: 1,
              );
        final opened = <String>[];
        final people = <String>[];
        final played = <PlayTarget>[];
        await tester.pumpWidget(
          _wrap(
            PhoneSearchView(
              services: _services(data),
              onOpenDetail: opened.add,
              onOpenPerson: (id, {name, roleHint}) => people.add(id),
              onPlayTarget: (t, {art}) async => played.add(t),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.showKeyboard(find.byKey(const Key('ev_phone_search_input')));
        final editable = tester.widget<EditableText>(find.byKey(const Key('ev_phone_search_input')));
        editable.controller.value = const TextEditingValue(
          text: 'Incep',
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange(start: 0, end: 5),
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(data.searchCalls, ['Incep']);

        final key = {
          'media': 'ev_phone_search_media_inception',
          'person': 'ev_phone_search_person_p1',
          'best': 'ev_phone_search_best_play',
        }[target]!;
        await tester.tap(find.byKey(Key(key)));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 1800));

        expect(opened.length + people.length + played.length, 1);
        expect(data.recordedTerms, isEmpty);
        expect(data.searchCalls, ['Incep']);
        // 返回后：文字与预览结果仍在，没有被清掉或重查。
        expect(editable.controller.text, 'Incep');
        expect(find.byKey(const Key('ev_phone_search_media_inception')), findsOneWidget);
      });
    }

    testWidgets('手机搜索：选字上屏后，旧预览立刻不可见不可点（不等新查询发出）', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      SearchResults one(String id) => SearchResults(
            groups: [
              SearchGroup(
                libraryId: 'movies',
                name: '电影',
                items: [MediaCard(id: id, kind: MediaKind.movie, title: id, year: 2014)],
                total: 1,
              ),
            ],
            total: 1,
          );
      final data = _Stage7FakeData()
        ..onSearchAsync = (term, offset) async {
          if (term == 'nl') return one('old');
          await Future<void>.delayed(const Duration(milliseconds: 800));
          return one('new');
        };
      final opened = <String>[];
      await tester.pumpWidget(_wrap(PhoneSearchView(services: _services(data), onOpenDetail: opened.add)));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const Key('ev_phone_search_input')));
      final editable = tester.widget<EditableText>(find.byKey(const Key('ev_phone_search_input')));
      editable.controller.value = const TextEditingValue(
        text: 'nl',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_media_old')), findsOneWidget);

      editable.controller.value = const TextEditingValue(
        text: '诺兰',
        selection: TextSelection.collapsed(offset: 2),
      );
      for (final ms in [1, 50, 100]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(find.byKey(const Key('ev_phone_search_media_old')), findsNothing, reason: '+${ms}ms');
      }
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_media_new')), findsOneWidget);
      expect(opened, isEmpty);
      await tester.pump(const Duration(milliseconds: 1800));
      expect(data.recordedTerms, ['诺兰']);
    });

    testWidgets('手机搜索：组字预览不显示「加载更多」（组字期间不能翻页）', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final data = _Stage7FakeData()
        ..onSearch = (term, offset) => const SearchResults(
              groups: [
                SearchGroup(
                  libraryId: 'movies',
                  name: '电影',
                  items: [MediaCard(id: 'a', kind: MediaKind.movie, title: 'Aa')],
                  total: 2,
                  nextOffset: 1,
                ),
              ],
              total: 2,
              nextOffset: 1,
            );
      await tester.pumpWidget(_wrap(PhoneSearchView(services: _services(data))));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const Key('ev_phone_search_input')));
      final editable = tester.widget<EditableText>(find.byKey(const Key('ev_phone_search_input')));
      editable.controller.value = const TextEditingValue(
        text: 'aa',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_media_a')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_search_load_more')), findsNothing);
      // 提交后恢复。
      editable.controller.value = const TextEditingValue(
        text: 'aa ',
        selection: TextSelection.collapsed(offset: 3),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_load_more')), findsOneWidget);
    });

    testWidgets('手机搜索：连续输入时旧请求晚到，不覆盖新结果', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final slow = Completer<SearchResults>();
      SearchResults one(String id, String title) => SearchResults(
            groups: [
              SearchGroup(
                libraryId: 'movies',
                name: '电影',
                items: [MediaCard(id: id, kind: MediaKind.movie, title: title, year: 2010)],
                total: 1,
              ),
            ],
            total: 1,
          );
      final data = _Stage7FakeData()
        ..onSearchAsync = (term, offset) {
          if (term == 'in') return slow.future;
          return Future.value(one('inception', 'Inception'));
        };
      await tester.pumpWidget(_wrap(PhoneSearchView(services: _services(data))));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('ev_phone_search_input')), 'in');
      await tester.pump(const Duration(milliseconds: 250));
      expect(data.searchCalls, ['in']);
      await tester.enterText(find.byKey(const Key('ev_phone_search_input')), 'inc');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(data.searchCalls, ['in', 'inc']);
      expect(find.byKey(const Key('ev_phone_search_media_inception')), findsOneWidget);

      // 「in」的旧请求这时才回来。
      slow.complete(one('interstellar', 'Interstellar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_media_interstellar')), findsNothing);
      expect(find.byKey(const Key('ev_phone_search_media_inception')), findsOneWidget);
    });

    testWidgets('EvPhoneHost wires search -> bestMatch wifi ask and search -> person -> detail back stack', (tester) async {
      final data = _Stage7FakeData();
      data.onSearch = (term, offset) => const SearchResults(
            bestMatch: MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010),
            groups: [
              SearchGroup(
                libraryId: 'people',
                name: '人物',
                items: [MediaCard(id: 'p1', kind: MediaKind.movie, title: 'Christopher Nolan', rating: '导演')],
                total: 1,
              ),
              SearchGroup(
                libraryId: 'movies',
                name: '电影',
                items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010)],
                total: 1,
              ),
            ],
            total: 1,
          );
      data.personResult = const PersonDetail(
        id: 'p1',
        name: 'Christopher Nolan',
        works: [
          PersonWork(
            card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010),
            role: PersonWorkRole.director,
          ),
        ],
      );

      final prefs = FakePreferences();
      await prefs.update(
        prefs.current.copyWith(
          mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
        ),
      );
      final net = _FakeNetworkMonitor(PhoneNetworkKind.cellular);
      final openedPlayer = <PlayTarget>[];

      await tester.pumpWidget(
        _wrap(
          EvPhoneHost(
            services: _services(
              data,
              preferences: prefs,
              openPlayer: (ctx, t, {art, origin}) async => openedPlayer.add(t),
            ),
            initialRoute: '/embyview/search?q=%E8%AF%BA%E5%85%B0',
            networkMonitor: net,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Best match play on mobile network with wifiOnly -> shows Wi-Fi ask sheet
      await tester.tap(find.byKey(const Key('ev_phone_search_best_play')));
      await tester.pumpAndSettle();
      expect(openedPlayer, isEmpty);
      expect(find.text('正在用移动网络'), findsOneWidget);

      // Dismiss sheet
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // Tap person -> Person page -> tap work -> Detail page -> back -> Person -> back -> Search
      await tester.tap(find.byKey(const Key('ev_phone_search_person_p1')));
      await tester.pumpAndSettle();
      expect(find.byType(PhonePersonPage), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_person_work_m1')));
      await tester.pumpAndSettle();
      expect(find.byType(PhonePersonPage), findsNothing);

      // Back to Person
      await tester.tap(find.bySemanticsLabel('返回').first);
      await tester.pumpAndSettle();
      expect(find.byType(PhonePersonPage), findsOneWidget);

      // Back to Search
      await tester.tap(find.byKey(const Key('ev_phone_person_back')));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneSearchPage), findsOneWidget);
    });

    testWidgets('Search landing removes MediaQuery top padding on tile grid and toggles recent section', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final data = _Stage7FakeData()
        ..landingResult = const SearchLanding(
          recentTerms: [],
          shelves: [
            HomeShelf(
              id: 'movies',
              title: '电影',
              items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间')],
            ),
          ],
        );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 48),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              child: PhoneSearchView(services: _services(data)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No history -> 最近 header hidden
      expect(find.text('最近'), findsNothing);
      expect(find.text('片库'), findsOneWidget);
      final headerBottom = tester.getBottomLeft(find.text('片库')).dy;
      final gridTop = tester.getTopLeft(find.byType(GridView)).dy;
      expect(gridTop - headerBottom, lessThan(24));
    });

    testWidgets('EvPhoneHost wires Detail cast tap -> PersonPage and Home collection shelf -> CollectionPage', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final data = _Stage7FakeData()
        ..detailPeople = const [
          PersonCredit(id: 'p_nolan', name: 'Christopher Nolan', role: '导演'),
        ]
        ..personResult = const PersonDetail(
          id: 'p_nolan',
          name: 'Christopher Nolan',
          works: [
            PersonWork(
              card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010),
              role: PersonWorkRole.director,
            ),
          ],
        )
        ..collectionResult = const CollectionDetail(
          card: MediaCard(id: 'col_007', kind: MediaKind.collection, title: '007 系列'),
          rawName: '007 系列',
          items: [
            CollectionItem(
              card: MediaCard(id: 'm_bond', kind: MediaKind.movie, title: '诺博士', year: 1962),
            ),
          ],
        )
        ..homeResult = const HomeData(
          collections: HomeShelf(
            id: 'collections',
            title: '合集',
            items: [
              MediaCard(id: 'col_007', kind: MediaKind.collection, title: '007 系列'),
            ],
          ),
        );

      // 1) Detail -> tap cast -> PersonPage -> Back
      await tester.pumpWidget(
        _wrap(
          EvPhoneHost(
            services: _services(data),
            initialRoute: '/embyview/detail/m1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final castText = find.text('Christopher Nolan');
      await tester.ensureVisible(castText);
      await tester.tap(castText);
      await tester.pumpAndSettle();
      expect(find.byType(PhonePersonPage), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_person_back')));
      await tester.pumpAndSettle();
      expect(find.byType(PhonePersonPage), findsNothing);

      // 2) Home -> tap collection shelf card -> CollectionPage -> Back
      await tester.pumpWidget(
        _wrap(
          EvPhoneHost(
            key: const ValueKey('home_host'),
            services: _services(data),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final home = tester.widget<PhoneHomePage>(find.byType(PhoneHomePage));
      expect(home.state.hero?.card.id, 'col_007');
      expect(find.text('007 系列'), findsNWidgets(2));
      final colCard = find.descendant(
        of: find.byType(PhonePoster),
        matching: find.text('007 系列'),
      );
      expect(colCard, findsOneWidget);
      await tester.ensureVisible(colCard);
      await tester.tap(colCard);
      await tester.pumpAndSettle();
      expect(find.byType(PhoneCollectionPage), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_collection_entry_m_bond')), findsOneWidget);
    });

    testWidgets('New search error hides stale previous results and retries via searchNow', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      var failSecond = true;
      final data = _Stage7FakeData()
        ..onSearch = (term, offset) {
          if (term == '诺兰') {
            return const SearchResults(
              bestMatch: MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010),
              groups: [
                SearchGroup(
                  libraryId: 'movies',
                  name: '电影',
                  items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010)],
                  total: 1,
                ),
              ],
              total: 1,
            );
          }
          if (failSecond) {
            throw const EmbyViewFailure('连接超时');
          }
          return const SearchResults(
            groups: [
              SearchGroup(
                libraryId: 'movies',
                name: '电影',
                items: [MediaCard(id: 'm2', kind: MediaKind.movie, title: '星际穿越', year: 2014)],
                total: 1,
              ),
            ],
            total: 1,
          );
        };

      await tester.pumpWidget(_wrap(PhoneSearchView(services: _services(data))));
      await tester.pumpAndSettle();

      final editable = tester.widget<EditableText>(
        find.byKey(const Key('ev_phone_search_input')),
      );
      editable.controller.value = const TextEditingValue(
        text: '诺兰',
        selection: TextSelection.collapsed(offset: 2),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_media_m1')), findsOneWidget);

      // New search fails -> must show error + retry, NOT stale m1
      editable.controller.value = const TextEditingValue(
        text: '星际',
        selection: TextSelection.collapsed(offset: 2),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('搜索没加载出来'), findsOneWidget);
      expect(find.text('连接超时'), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_search_media_m1')), findsNothing);

      // Retry succeeds via searchNow
      failSecond = false;
      await tester.tap(find.byKey(const Key('ev_phone_search_retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_search_media_m2')), findsOneWidget);
    });

    testWidgets('EvPhoneHost preserves search input and results when navigating to person and back', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final data = _Stage7FakeData();
      data.onSearch = (term, offset) => const SearchResults(
            groups: [
              SearchGroup(
                libraryId: 'people',
                name: '人物',
                items: [MediaCard(id: 'p1', kind: MediaKind.movie, title: 'Christopher Nolan', rating: '导演')],
                total: 1,
              ),
              SearchGroup(
                libraryId: 'movies',
                name: '电影',
                items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010)],
                total: 1,
              ),
            ],
            total: 1,
          );
      data.personResult = const PersonDetail(
          id: 'p1',
          name: 'Christopher Nolan',
          works: [
            PersonWork(
              card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间', year: 2010),
              role: PersonWorkRole.director,
            ),
          ],
        );

      await tester.pumpWidget(
        _wrap(
          EvPhoneHost(
            services: _services(data),
            initialRoute: '/embyview/search',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ordinary input path (no initialQuery)
      final editable = tester.widget<EditableText>(
        find.byKey(const Key('ev_phone_search_input')),
      );
      editable.controller.value = const TextEditingValue(
        text: '诺兰',
        selection: TextSelection.collapsed(offset: 2),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(data.searchCalls, ['诺兰']);
      expect(find.byKey(const Key('ev_phone_search_person_p1')), findsOneWidget);

      // Push person page
      await tester.tap(find.byKey(const Key('ev_phone_search_person_p1')));
      await tester.pumpAndSettle();
      expect(find.byType(PhonePersonPage), findsOneWidget);

      // Pop back -> input and results preserved without re-searching
      await tester.tap(find.byKey(const Key('ev_phone_person_back')));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneSearchPage), findsOneWidget);
      final restoredEditable = tester.widget<EditableText>(
        find.byKey(const Key('ev_phone_search_input')),
      );
      expect(restoredEditable.controller.text, '诺兰');
      expect(find.byKey(const Key('ev_phone_search_media_m1')), findsOneWidget);
      expect(data.searchCalls, ['诺兰']);
    });

    testWidgets('Search landing renders genres tiles when present and opens wall query on tap', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const actionQuery = (
        scope: ZoneWallScope('z_all'),
        sort: WallSort.title,
        sortOrder: WallSortOrder.ascending,
        watched: WatchFilter.all,
        genreId: 'g_action',
        years: null,
        technology: null,
      );
      final data = _Stage7FakeData()
        ..genresResult = const [
          SearchGenreTile(name: '动作', query: actionQuery, count: 42),
          SearchGenreTile(name: '科幻', query: actionQuery, count: 28),
        ]
        ..landingResult = const SearchLanding(
          recentTerms: ['诺兰'],
          shelves: [
            HomeShelf(
              id: 'movies',
              title: '电影',
              items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '盗梦空间')],
            ),
          ],
        );

      WallQuery? openedQuery;
      String? openedTitle;
      await tester.pumpWidget(
        _wrap(
          PhoneSearchView(
            services: _services(data),
            onOpenWallQuery: (q, title, iconKey, unit) {
              openedQuery = q;
              openedTitle = title;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('最近'), findsOneWidget);
      expect(find.text('类型'), findsOneWidget);
      expect(find.text('片库'), findsNothing);
      expect(find.text('动作'), findsOneWidget);
      expect(find.text('科幻'), findsOneWidget);

      await tester.tap(find.text('动作'));
      await tester.pump();
      expect(openedTitle, '动作');
      expect(openedQuery?.genreId, 'g_action');
    });
  });
}
