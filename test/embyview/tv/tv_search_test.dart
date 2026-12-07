import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/search/search.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Overlay(initialEntries: [OverlayEntry(builder: (_) => child)]),
  ),
);

MediaCard _card(
  String id,
  String title, {
  MediaKind kind = MediaKind.movie,
  int? year = 2020,
  double? score = 8.8,
  String? overview = '一段精彩的剧情简介，用于检验两行截断与信息展示效果。',
  List<String> genres = const ['科幻', '动作'],
  Duration? duration = const Duration(minutes: 148),
  int? childCount,
  MediaQuality? quality = const MediaQuality(resolution: '4K', videoRange: '杜比视界'),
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
    year: year,
    score: score,
    overview: overview,
    genres: genres,
    duration: duration,
    childCount: childCount,
    quality: quality,
    art: CardArtwork(landscape: plan, poster: plan, stage: plan, backdrops: [ref], logo: SpyArtworkRef('${id}_logo')),
  );
}

class _SearchFakeData extends FakeTvData {
  _SearchFakeData({this.landingHandler, this.searchHandler, this.peopleHandler});

  Future<SearchLanding> Function(String? zoneId)? landingHandler;
  Future<SearchResults> Function(String text, String? zoneId, int offset, int limit)? searchHandler;
  Future<List<PersonCredit>> Function(String itemId)? peopleHandler;

  final List<String?> landingZoneIds = [];
  final List<({String text, String? zoneId, int offset, int limit})> searchCalls = [];

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async {
    landingZoneIds.add(zoneId);
    if (landingHandler != null) return landingHandler!(zoneId);
    return const SearchLanding();
  }

  @override
  Future<SearchResults> search(String text, {String? zoneId, int offset = 0, int limit = 20}) async {
    searchCalls.add((text: text, zoneId: zoneId, offset: offset, limit: limit));
    if (searchHandler != null) return searchHandler!(text, zoneId, offset, limit);
    return const SearchResults();
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async => peopleHandler != null ? peopleHandler!(itemId) : const [];

  @override
  Future<MediaDetail> detail(String itemId) async => MediaDetail(card: _card(itemId, itemId));
}

void main() {
  testWidgets('C4.1.1 Voice-first field, zoneId passthrough, right->keyboard, and Paper clear button visibility', (
    tester,
  ) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper));
    final accounts = FakeTvAccounts();
    final voice = FakeTvVoice();
    final idle = FakeTvIdle();
    final data = _SearchFakeData(
      landingHandler: (_) async => SearchLanding(
        recentTerms: const ['王者天下', '诺兰'],
        shelves: [
          HomeShelf(id: 'anime', title: '番剧', total: 12, items: [_card('a1', '王者天下')]),
        ],
      ),
      searchHandler: (q, _, _, _) async => SearchResults(bestMatch: _card('m1', '盗梦空间'), total: 1),
    );
    final nav = EvTvNavController(
      initialRoute: const EvTvSearchRoute(zoneId: 'anime'),
      idle: idle,
    );
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
      await voice.close();
      await idle.close();
      nav.dispose();
    });

    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      sessionId: 's1',
      data: data,
      voice: voice,
      idle: idle,
    );

    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(search: (_, r) => EvTvSearchPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // ZoneId forwarded on landing.
    expect(data.landingZoneIds, ['anime']);
    expect(find.byKey(const Key('ev_tv_search_page')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_search_voice_field')), findsOneWidget);

    // Default focus is on voice entry; pressing OK starts voice and shows waveform.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(voice.startCalls, 1);
    voice.emitPartial('盗梦', soundLevel: 0.7);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_search_waveform')), findsOneWidget);

    // Final voice commits text and searches with zoneId passthrough.
    voice.emitFinal('盗梦空间');
    await tester.pumpAndSettle();
    expect(data.searchCalls.last.text, '盗梦空间');
    expect(data.searchCalls.last.zoneId, 'anime');
    expect(data.recordedSearchTerms, contains('盗梦空间'));

    // Clear button is visible in Paper theme with dark gray inkMuted icon (#3D3D3A).
    expect(find.byKey(const Key('ev_tv_search_clear')), findsOneWidget);
    final clearIcon = tester.widget<EvIcon>(find.byKey(const Key('ev_tv_search_clear_icon')));
    expect(clearIcon.color, EvTvTokens.paper.inkMuted);

    // Pressing right on voice button focuses keyboard button, then OK enters keyboard input.
    final voiceBtn = tester.widget<EvTvFocusable>(find.byKey(const Key('ev_tv_search_voice_btn')));
    voiceBtn.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_search_keyboard_btn');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);

    // Tapping clear clears query and returns to landing.
    await tester.tap(find.byKey(const Key('ev_tv_search_clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_search_landing')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_search_clear')), findsNothing);

    expectTvMinFont(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('C4.1.2 Landing skeleton, error retry focus, empty recent hidden, max 3 shelves, recent chip click', (
    tester,
  ) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final completer = Completer<SearchLanding>();
    var attempt = 0;
    final data = _SearchFakeData(
      landingHandler: (_) {
        attempt++;
        if (attempt == 1) return completer.future;
        if (attempt == 2) return Future.error(const EmbyViewFailure('网络不可达'));
        return Future.value(
          SearchLanding(
            recentTerms: const [],
            shelves: [
              HomeShelf(id: 's1', title: '番剧', total: 12, items: [_card('a1', '王者天下')]),
              HomeShelf(id: 's2', title: '电影', total: 40, items: [_card('m1', '盗梦空间')]),
              HomeShelf(id: 's3', title: '剧集', total: 18, items: [_card('t1', '绝命毒师')]),
              HomeShelf(id: 's4', title: '纪录片', total: 9, items: [_card('d1', '地球脉动')]),
            ],
          ),
        );
      },
    );
    final nav = EvTvNavController(initialRoute: const EvTvSearchRoute(), idle: idle);
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
      await idle.close();
      nav.dispose();
    });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1', data: data, idle: idle);

    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(search: (_, r) => EvTvSearchPage(route: r)),
        ),
      ),
    );
    await tester.pump();

    // Loading skeleton visible while landing request is in-flight.
    expect(find.byKey(const Key('ev_tv_search_landing_skeleton')), findsOneWidget);

    // First attempt fails -> error state with retry focused.
    completer.completeError(const EmbyViewFailure('连接超时'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_search_landing_error')), findsOneWidget);
    final retryFinder = find.byKey(const Key('ev_tv_search_retry_btn'));
    expect(retryFinder, findsOneWidget);

    // Press OK on retry -> second attempt also fails, third succeeds.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_search_landing_error')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    // No recent history -> recent row not rendered; max 3 shelves rendered.
    expect(find.byKey(const Key('ev_tv_search_recent_row')), findsNothing);
    expect(find.byKey(const ValueKey<String>('ev_tv_search_landing_shelf_s1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ev_tv_search_landing_shelf_s2')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ev_tv_search_landing_shelf_s3')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ev_tv_search_landing_shelf_s4')), findsNothing);

    expectTvMinFont(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'C4.1.3 & C4.1.4 Best match (gap>=34, play error), grouped grid + load more focus stability, actors -> EvTvPersonRoute, empty & error states',
    (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper));
      final accounts = FakeTvAccounts();
      final idle = FakeTvIdle();
      var failSearch = false;

      final topCard = _card('m0', '盗梦空间', year: 2010, score: 8.8);
      final page1Items = [for (var i = 1; i <= 6; i++) _card('m$i', '盗梦空间续集 $i')];
      final page2Items = [for (var i = 7; i <= 8; i++) _card('m$i', '盗梦空间续集 $i')];

      final data = _SearchFakeData(
        landingHandler: (_) async => const SearchLanding(recentTerms: ['盗梦']),
        searchHandler: (q, _, offset, _) async {
          if (failSearch) throw const EmbyViewFailure('搜索服务暂时不可用');
          if (q == '不存在') return const SearchResults();
          if (offset == 0) {
            return SearchResults(
              bestMatch: topCard,
              groups: [
                SearchGroup(libraryId: 'movies', name: '电影', items: [topCard, ...page1Items], total: 9, nextOffset: 6),
              ],
              total: 9,
              nextOffset: 6,
            );
          }
          return SearchResults(
            groups: [SearchGroup(libraryId: 'movies', name: '电影', items: page2Items, total: 9)],
            total: 9,
          );
        },
        peopleHandler: (_) async => const [PersonCredit(id: 'p_nolan', name: '克里斯托弗·诺兰', role: 'Director')],
      );

      final nav = EvTvNavController(initialRoute: const EvTvSearchRoute(), idle: idle);
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await idle.close();
        nav.dispose();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 's1',
        data: data,
        idle: idle,
        openPlayer: (_, _, {art, origin}) async => throw const EmbyViewFailure('115 直连地址获取失败，请稍后重试'),
      );

      await tester.pumpWidget(
        _tvApp(
          EvTvShellHost(
            services: services,
            navController: nav,
            slots: EvTvShellSlots(
              search: (_, r) => EvTvSearchPage(route: r),
              person: (_, r) => Center(child: Text('PERSON:${r.personId}:${r.name}')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Click recent chip -> triggers search and focuses Best Match Play button.
      await tester.tap(find.byKey(const Key('ev_tv_search_recent_0')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_search_top_match')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_search_top_play')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_search_top_detail')), findsOneWidget);

      // Verify primary/secondary button gap >= 34du.
      final playRect = tester.getRect(find.byKey(const Key('ev_tv_search_top_play')));
      final detailRect = tester.getRect(find.byKey(const Key('ev_tv_search_top_detail')));
      expect(detailRect.left - playRect.right, greaterThanOrEqualTo(34.0));

      // Verify Paper dark-ink focus on Play button.
      final playBtnContainer = find.descendant(
        of: find.byKey(const Key('ev_tv_search_top_play')),
        matching: find.byType(AnimatedContainer),
      );
      final dec = tester.widget<AnimatedContainer>(playBtnContainer.first).decoration as BoxDecoration;
      expect(dec.color, EvTvTokens.paper.focusBg);

      // Trigger Play -> inline error appears.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_search_top_play_error')), findsOneWidget);
      expect(find.textContaining('115 直连地址获取失败'), findsOneWidget);

      // Verify group grid + load more button.
      expect(find.byKey(const Key('ev_tv_search_group_movies')), findsOneWidget);
      final moreFinder = find.byKey(const Key('ev_tv_search_more_movies'));
      expect(moreFinder, findsOneWidget);

      // Navigate down from Play -> card 0 -> load more -> press OK -> focus lands on newly loaded card m7.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('ev_tv_search_card_movies_m7')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('ev_tv_search_card_movies_m8')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, contains('ev_tv_search_card_movies_6'));

      // Actor rail preserved and clicking enters EvTvPersonRoute.
      expect(find.byKey(const Key('ev_tv_search_rail_people')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_search_person_p_nolan')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_search_person_p_nolan')));
      await tester.pumpAndSettle();
      expect(nav.current, isA<EvTvPersonRoute>());
      expect(find.text('PERSON:p_nolan:克里斯托弗·诺兰'), findsOneWidget);

      // Pop back and check Paper min font + up traversal to top bar.
      nav.pop();
      await tester.pumpAndSettle();
      expectTvMinFont(tester);

      // Test empty state and error state.
      nav.push(const EvTvSearchRoute(initialQuery: '不存在'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);
      expectTvMinFont(tester);

      failSearch = true;
      nav.push(const EvTvSearchRoute(initialQuery: '异常查询'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_search_error')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_search_retry_btn')), findsOneWidget);

      // Pressing Up from error retry returns to search bar, then Up again focuses top bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_search_field');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_search_field'));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('TV keyboard input does not record search history on pause', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final data = _SearchFakeData(
      searchHandler: (q, _, _, _) async => SearchResults(bestMatch: _card('m1', 'Inception'), total: 1),
    );
    final nav = EvTvNavController(initialRoute: const EvTvSearchRoute(), idle: idle);
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
      await idle.close();
      nav.dispose();
    });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1', data: data, idle: idle);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(search: (_, r) => EvTvSearchPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enter keyboard mode and type a single letter, then wait > 1.5s.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ev_tv_voice_keyboard_input')), 'i');
    await tester.pump(const Duration(milliseconds: 200));
    expect(data.searchCalls.map((c) => c.text), ['i']);
    await tester.pump(const Duration(seconds: 2));
    expect(data.recordedSearchTerms, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('TV IME composing does not search or record; committing searches without pause history', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final data = _SearchFakeData(
      searchHandler: (q, _, _, _) async => SearchResults(bestMatch: _card('m1', '盗梦空间'), total: 1),
    );
    final nav = EvTvNavController(initialRoute: const EvTvSearchRoute(), idle: idle);
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
      await idle.close();
      nav.dispose();
    });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1', data: data, idle: idle);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(search: (_, r) => EvTvSearchPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enter keyboard mode.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);

    // Composing pinyin must not trigger search or record history.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: "dao'meng",
        selection: TextSelection.collapsed(offset: 8),
        composing: TextRange(start: 0, end: 8),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(data.searchCalls, isEmpty);
    expect(data.recordedSearchTerms, isEmpty);

    // Still composing with candidate text -> still no search.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '盗梦',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(data.searchCalls, isEmpty);

    // Commit (composing cleared without text change) -> searches after debounce, still no pause history.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '盗梦', selection: TextSelection.collapsed(offset: 2)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(data.searchCalls.map((c) => c.text), ['盗梦']);
    await tester.pump(const Duration(seconds: 2));
    expect(data.recordedSearchTerms, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('TV leaving the keyboard while composing commits the text and searches', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final data = _SearchFakeData(
      searchHandler: (q, _, _, _) async => SearchResults(bestMatch: _card('m1', '盗梦空间'), total: 1),
    );
    final nav = EvTvNavController(initialRoute: const EvTvSearchRoute(), idle: idle);
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
      await idle.close();
      nav.dispose();
    });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1', data: data, idle: idle);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(search: (_, r) => EvTvSearchPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enter keyboard mode.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '盗梦',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(data.searchCalls, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 200));
    expect(data.searchCalls.map((c) => c.text), ['盗梦']);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
