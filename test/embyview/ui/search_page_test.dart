import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/search/ev_search_page.dart';
import 'package:moonfin/embyview/ui/search/ev_search_top_match.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArt implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _FakeArt(this.id) : cacheKey = 'search_test_$id', image = MemoryImage(_kPngBytes);
  @override final String id;
  @override final String cacheKey;
  @override final ImageProvider<Object> image;
  @override double? get aspectRatio => 2 / 3;
  @override int? get width => 600;
  @override int? get height => 900;
}

class _FakePrefs implements EmbyViewPreferences {
  _FakePrefs([this._current = const LocalPreferences()]);
  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();
  @override LocalPreferences get current => _current;
  @override Stream<LocalPreferences> get changes => _changes.stream;
  @override Future<void> update(LocalPreferences value) async { _current = value; _changes.add(value); }
  Future<void> close() => _changes.close();
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  _FakeAccounts(String sessionId)
      : _snapshot = AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: AccountProfile(id: sessionId, displayName: sessionId),
          profiles: [AccountProfile(id: sessionId, displayName: sessionId)],
          sessionId: sessionId,
        );
  final AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast();
  @override AccountSnapshot get snapshot => _snapshot;
  @override Stream<AccountSnapshot> get changes => _changes.stream;
  Future<void> close() => _changes.close();
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSession implements PlaybackSession {
  _FakeSession(this.target);
  final PlayTarget target;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  @override PlaybackSnapshot get snapshot => PlaybackSnapshot(generation: 1, target: target);
  @override Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));
  @override Future<void> close() => _changes.close();
  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayback implements EmbyViewPlayback {
  final List<PlayTarget> opened = [];
  @override Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
  @override PlaybackSession open(PlayTarget target) { opened.add(target); return _FakeSession(target); }
}

class _FakeImmersion implements ImmersionPlayback {
  final _changes = StreamController<ImmersionSnapshot>.broadcast();
  @override ImmersionSnapshot get snapshot => const ImmersionSnapshot();
  @override Stream<ImmersionSnapshot> get changes => _changes.stream;
  @override Widget videoSurface({Key? key}) => const SizedBox.shrink();
  @override Future<void> showMutedVideo(PreviewRef? video) async {}
  @override Future<void> playTheme(PreviewRef? song) async {}
  @override Future<void> setThemeMuted(bool muted) async {}
  @override Future<void> stop() async {}
  Future<void> close() => _changes.close();
}

MediaCard _card(
  String id,
  String title, {
  String libraryId = 'movie',
  MediaKind kind = MediaKind.movie,
  int year = 2010,
  double score = 9.0,
  List<String> genres = const ['科幻', '悬疑'],
  Duration duration = const Duration(minutes: 148),
  MediaQuality? quality,
  String? overview,
}) {
  final p = _FakeArt('p_$id'), b = _FakeArt('b_$id');
  return MediaCard(
    id: id,
    kind: kind,
    libraryId: libraryId,
    title: title,
    year: year,
    score: score,
    genres: genres,
    duration: duration,
    overview: overview ?? '$title 的剧情简介。',
    quality: quality ?? const MediaQuality(resolution: '4K', videoRange: 'Dolby Vision', audioLabel: '5.1', origin: MediaOrigin.direct115),
    art: CardArtwork(
      poster: ArtworkPlan(layers: [ArtworkLayer(source: p, fit: ArtworkFit.cover)], fallbackTitle: title),
      stage: ArtworkPlan(layers: [ArtworkLayer(source: b, fit: ArtworkFit.cover)], fallbackTitle: title),
      backdrops: [b],
    ),
  );
}

class _CatalogItem {
  const _CatalogItem({
    required this.card,
    required this.libraryName,
    this.originalTitle = '',
    this.initials = '',
    this.actors = const [],
  });
  final MediaCard card;
  final String libraryName;
  final String originalTitle;
  final String initials;
  final List<String> actors;
}

class _FakeData implements EmbyViewData {
  _FakeData({
    required this.landing,
    this.catalog = const [],
    this.onSearch,
  });

  SearchLanding landing;
  final List<_CatalogItem> catalog;
  Future<SearchResults> Function(String text, String? zoneId, int offset, int limit)? onSearch;
  final details = <String, MediaDetail>{};
  final detailCalls = <String>[];
  Future<MediaDetail> Function(String itemId)? onDetail;
  @override
  Future<MediaDetail> detail(String itemId) async {
    detailCalls.add(itemId);
    if (onDetail != null) return onDetail!(itemId);
    return details[itemId]!;
  }

  final recordedTerms = <String>[];
  @override Future<void> recordSearchTerm(String text) async => recordedTerms.add(text);

  final List<({String? zoneId})> landingCalls = [];
  final List<({String text, String? zoneId, int offset, int limit})> searchCalls = [];

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async {
    landingCalls.add((zoneId: zoneId));
    return landing;
  }

  @override
  Future<SearchResults> search(String text, {String? zoneId, int offset = 0, int limit = 20}) async {
    searchCalls.add((text: text, zoneId: zoneId, offset: offset, limit: limit));
    if (onSearch != null) return onSearch!(text, zoneId, offset, limit);
    final q = text.trim().toLowerCase();
    if (q.isEmpty) return const SearchResults();
    final hits = catalog.where((c) =>
        c.card.title.toLowerCase().contains(q) ||
        c.originalTitle.toLowerCase().contains(q) ||
        c.initials.toLowerCase().startsWith(q) ||
        c.actors.any((a) => a.toLowerCase().contains(q))).toList();
    if (hits.isEmpty) return const SearchResults();
    final best = hits.first.card;
    final rest = hits.skip(1).toList();
    final byLib = <String, List<_CatalogItem>>{};
    for (final h in rest) {
      byLib.putIfAbsent(h.card.libraryId ?? 'movie', () => []).add(h);
    }
    return SearchResults(
      bestMatch: best,
      groups: [
        for (final entry in byLib.entries)
          SearchGroup(
            libraryId: entry.key,
            name: entry.value.first.libraryName,
            items: [for (final i in entry.value) i.card],
            total: entry.value.length,
          ),
      ],
      total: hits.length,
    );
  }

  @override dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<_CatalogItem> _sampleCatalog() => [
  _CatalogItem(
    card: _card('m1', '盗梦空间', libraryId: 'movie', year: 2010, score: 9.4, overview: '造梦师潜入他人梦境植入想法。'),
    libraryName: '电影',
    originalTitle: 'Inception',
    initials: 'dmkj',
    actors: const ['莱昂纳多·迪卡普里奥', '渡边谦'],
  ),
  _CatalogItem(
    card: _card('m2', '盗梦侦探', libraryId: 'anime', kind: MediaKind.movie, year: 2006, score: 9.1),
    libraryName: '番剧',
    originalTitle: 'Paprika',
    initials: 'dmzt',
    actors: const ['林原惠美'],
  ),
  _CatalogItem(
    card: _card('m3', '黑暗骑士', libraryId: 'movie', year: 2008, score: 9.2),
    libraryName: '电影',
    originalTitle: 'The Dark Knight',
    initials: 'haqs',
    actors: const ['克里斯蒂安·贝尔', '莱昂纳多·迪卡普里奥'],
  ),
  _CatalogItem(
    card: _card('s1', '王者天下', libraryId: 'anime', kind: MediaKind.series, year: 2012, score: 8.9),
    libraryName: '番剧',
    originalTitle: 'Kingdom',
    initials: 'wztx',
    actors: const ['森田成一'],
  ),
  _CatalogItem(
    card: _card('t1', '绝命毒师', libraryId: 'tv', kind: MediaKind.series, year: 2008, score: 9.6),
    libraryName: '剧集',
    originalTitle: 'Breaking Bad',
    initials: 'jmds',
    actors: const ['布莱恩·科兰斯顿'],
  ),
];

class _Harness {
  _Harness({
    required _FakeData data,
    ThemeMode themeMode = ThemeMode.cinema,
    String sessionId = 'sess-1',
    this.onOpenDetail,
  }) : prefs = _FakePrefs(LocalPreferences(theme: themeMode)),
       accounts = _FakeAccounts(sessionId),
       playback = _FakePlayback(),
       immersionPlayback = _FakeImmersion(),
       stage = EvStageController(),
       shell = EvShellController(onOpenDetail: onOpenDetail) {
    services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      sessionId: sessionId,
      data: data,
      playback: playback,
      immersion: immersionPlayback,
    );
    immersion = Immersion(stage: stage, services: services);
  }

  final _FakePrefs prefs;
  final _FakeAccounts accounts;
  final _FakePlayback playback;
  final _FakeImmersion immersionPlayback;
  final EvStageController stage;
  final EvShellController shell;
  final ValueChanged<String>? onOpenDetail;
  late EmbyViewServices services;
  late Immersion immersion;

  Widget wrap(Widget child) => WidgetsApp(
    color: const Color(0xFF09090B),
    pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
      settings: settings,
      pageBuilder: (ctx, _, _) => builder(ctx),
    ),
    home: EvThemeScope(
      preferences: prefs,
      child: EvScope(
        services: services,
        stage: stage,
        immersion: immersion,
        shell: shell,
        child: child,
      ),
    ),
  );

  Future<void> dispose() async {
    immersion.dispose();
    stage.dispose();
    shell.dispose();
    await prefs.close();
    await accounts.close();
    await immersionPlayback.close();
  }
}

void main() {
  Future<void> setViewport(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('IME composing does not search or record; commit, idle, submit and result selection record', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final data = _FakeData(landing: const SearchLanding(), catalog: _sampleCatalog());
    final h = _Harness(data: data);
    addTearDown(h.dispose);
    await tester.pumpWidget(h.wrap(const EvSearchPage()));
    await tester.pumpAndSettle();
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: "dao'meng", selection: TextSelection.collapsed(offset: 8), composing: TextRange(start: 0, end: 8),
    ));
    await tester.pump(const Duration(seconds: 2));
    expect(data.searchCalls, isEmpty);
    expect(data.recordedTerms, isEmpty);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '盗梦', selection: TextSelection.collapsed(offset: 2), composing: TextRange(start: 0, end: 2),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(data.searchCalls, isEmpty);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '盗梦', selection: TextSelection.collapsed(offset: 2),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(data.searchCalls.single.text, '盗梦');
    expect(data.recordedTerms, isEmpty);
    await tester.pump(const Duration(milliseconds: 1300));
    expect(data.recordedTerms, ['盗梦']);
    await tester.enterText(find.byType(EditableText), 'dmkj');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(data.recordedTerms.last, 'dmkj');
    await tester.enterText(find.byType(EditableText), 'Inception');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.tap(find.byKey(const Key('ev_search_top_detail')));
    await tester.pump();
    expect(data.recordedTerms.last, 'Inception');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ambient stage, autofocus search field, landing recent pills & shelves, and palette trigger', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final openedIds = <String>[];
    var paletteOpened = false;
    final recCard = _card('rec1', '星际穿越', libraryId: 'movie');
    final data = _FakeData(
      landing: SearchLanding(
        recentTerms: const ['盗梦', '王者天下'],
        shelves: [HomeShelf(id: 'hot', title: '大家都在看', items: [recCard], total: 1)],
      ),
      catalog: _sampleCatalog(),
    );
    final h = _Harness(data: data, onOpenDetail: openedIds.add);
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(EvSearchPage(onOpenPalette: () => paletteOpened = true)));
    await tester.pumpAndSettle();

    expect(h.stage.mode, EvStageMode.ambient);
    final editable = tester.widget<EditableText>(find.byKey(const Key('ev_search_input')));
    expect(editable.focusNode.hasFocus, isTrue);
    expect(find.text('电影、剧集、番剧、演员'), findsOneWidget);
    expect(find.text('⌘ K 命令'), findsOneWidget);
    expect(find.byKey(const Key('ev_search_clear')), findsNothing);
    expect(find.byKey(const Key('ev_search_landing')), findsOneWidget);
    expect(find.text('大家都在看'), findsOneWidget);
    expect(find.text('盗梦'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_search_palette_kbd')));
    await tester.pump();
    expect(paletteOpened, isTrue);

    // Tapping a recommended shelf card falls back to EvScope.shell.onOpenDetail.
    await tester.tap(find.byType(EvCard).first);
    await tester.pump();
    expect(openedIds, ['rec1']);

    // Tapping a recent term pill fills input and searches immediately.
    await tester.tap(find.byKey(const Key('ev_search_recent_0')));
    await tester.pumpAndSettle();
    expect(editable.controller.text, '盗梦');
    expect(find.byKey(const Key('ev_search_clear')), findsOneWidget);
    expect(find.byKey(const Key('ev_search_top_match')), findsOneWidget);
    expect(find.byKey(const Key('ev_search_group_anime')), findsOneWidget);

    // Clicking clear resets to landing state.
    await tester.tap(find.byKey(const Key('ev_search_clear')));
    await tester.pumpAndSettle();
    expect(editable.controller.text, isEmpty);
    expect(find.byKey(const Key('ev_search_landing')), findsOneWidget);
  });

  testWidgets('C4.4: Chinese title, pinyin initials, English original title, and actor instant search with highlight, play & detail', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final opened = <String>[];
    final played = <PlayTarget>[];
    final data = _FakeData(landing: const SearchLanding(), catalog: _sampleCatalog());
    final h = _Harness(data: data);
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(EvSearchPage(
      onOpenItem: opened.add,
      onPlayTarget: (target, _, _) => played.add(target),
    )));
    await tester.pumpAndSettle();

    Future<void> typeAndWait(String q) async {
      await tester.enterText(find.byKey(const Key('ev_search_input')), q);
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
    }

    // 1) Chinese title -> best match with highlighted keyword + grouped anime EvCard
    await typeAndWait('盗梦');
    expect(find.byKey(const Key('ev_search_top_match')), findsOneWidget);
    final rich = tester.widget<Text>(find.byKey(const Key('ev_search_top_match_title')));
    final spans = (rich.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.any((sp) => sp.text == '盗梦' && sp.style?.color == EvTheme.cinema.brand), isTrue);
    expect(find.byType(EvScoreBadge), findsOneWidget);
    expect(find.text('115 直连'), findsNothing);
    expect(find.byKey(const Key('ev_spec_badge_dolbyVision')), findsOneWidget);
    expect(find.byKey(const Key('ev_search_group_anime')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ev_search_card_anime_m2')), findsOneWidget);

    // Play & Detail on top match + tap & space-play on grouped EvCard
    await tester.tap(find.byKey(const Key('ev_search_top_play')));
    await tester.pump();
    expect(played.map((t) => t.itemId), ['m1']);

    await tester.tap(find.byKey(const Key('ev_search_top_detail')));
    await tester.pump();
    expect(opened, ['m1']);

    final cardFinder = find.byKey(const ValueKey<String>('ev_search_card_anime_m2'));
    await tester.tap(cardFinder);
    await tester.pump();
    expect(opened, ['m1', 'm2']);

    // Focus grouped card and press Space -> invokes onPlayTarget
    final cardChild = find.descendant(of: cardFinder, matching: find.byType(MouseRegion)).first;
    Focus.of(tester.element(cardChild)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(played.map((t) => t.itemId), ['m1', 'm2']);

    // 2) Pinyin initials
    await typeAndWait('dmkj');
    expect(find.text('盗梦空间'), findsOneWidget);

    // 3) English original title
    await typeAndWait('Inception');
    expect(find.text('盗梦空间'), findsOneWidget);

    // 4) Actor name -> returns best match + movie group with EvCard
    await typeAndWait('莱昂纳多');
    expect(find.text('盗梦空间'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ev_search_card_movie_m3')), findsOneWidget);
  });

  testWidgets('series best match plays the same resume or next-up target as detail', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final catalog = _sampleCatalog();
    final series = catalog.singleWhere((item) => item.card.id == 't1').card;
    final data = _FakeData(landing: const SearchLanding(), catalog: catalog);
    final played = <PlayTarget>[];
    final h = _Harness(data: data);
    addTearDown(h.dispose);
    const resume = PlayTarget(itemId: 'ep3', seriesId: 't1', seasonId: 'season', episodeNumber: 3,
      startAt: Duration(minutes: 12));
    const next = PlayTarget(itemId: 'ep4', seriesId: 't1', seasonId: 'season', episodeNumber: 4);
    data.details['t1'] = MediaDetail(card: series, playTarget: next,
      resume: const ResumeCard(card: MediaCard(id: 'ep3', kind: MediaKind.episode, title: '继续'),
        target: resume, position: Duration(minutes: 12)));
    await tester.pumpWidget(h.wrap(EvSearchPage(initialQuery: '绝命毒师',
      onPlayTarget: (target, _, _) => played.add(target))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_search_top_play')));
    await tester.pumpAndSettle();
    expect(played.single, same(resume));
    data.details['t1'] = MediaDetail(card: series, playTarget: next);
    await tester.tap(find.byKey(const Key('ev_search_top_play')));
    await tester.pumpAndSettle();
    expect(played.last, same(next));
    data.details['t1'] = MediaDetail(card: series);
    await tester.tap(find.byKey(const Key('ev_search_top_play')));
    await tester.pumpAndSettle();
    expect(played, hasLength(2));
    expect(find.text('没有可播放的分集。'), findsOneWidget);
    expect(data.detailCalls, ['t1', 't1', 't1']);
  });

  testWidgets('opening card cancels in-flight best-match play so late failure leaves no stale error', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final gate = Completer<MediaDetail>();
    final opened = <String>[];
    final played = <PlayTarget>[];
    final data = _FakeData(landing: const SearchLanding(), catalog: _sampleCatalog())
      ..onDetail = (_) => gate.future;
    final h = _Harness(data: data);
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(EvSearchPage(
      initialQuery: '绝命毒师',
      onOpenItem: opened.add,
      onPlayTarget: (target, _, _) => played.add(target),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ev_search_top_play')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('ev_search_top_detail')));
    await tester.pump();
    expect(opened, ['t1']);

    gate.completeError(const EmbyViewFailure('网络失败'));
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    expect(find.text('网络失败'), findsNothing);
  });

  testWidgets('default play fallback invokes EvPlayer.open', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final data = _FakeData(landing: const SearchLanding(), catalog: _sampleCatalog());
    final h = _Harness(data: data);
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(const EvSearchPage(initialQuery: '盗梦')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ev_search_top_play')));
    await tester.pumpAndSettle();
    expect(h.playback.opened.map((t) => t.itemId), ['m1']);
    expect(find.byKey(const Key('ev_minimal_player_page')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_player_close')));
    await tester.pumpAndSettle();
  });

  testWidgets('empty state, load more pagination, and stale out-of-order response discard', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final slowA = Completer<SearchResults>();
    final fastB = Completer<SearchResults>();
    final data = _FakeData(
      landing: const SearchLanding(),
      onSearch: (text, _, offset, _) async {
        if (text == '慢请求') return slowA.future;
        if (text == '快请求') return fastB.future;
        if (text == '分页') {
          if (offset == 0) {
            return SearchResults(
              bestMatch: _card('p0', '分页主片'),
              groups: [SearchGroup(libraryId: 'movie', name: '电影', items: [_card('p1', '分页一')], total: 2, nextOffset: 1)],
              total: 3,
              nextOffset: 1,
            );
          }
          return SearchResults(
            bestMatch: _card('p0', '分页主片'),
            groups: [SearchGroup(libraryId: 'movie', name: '电影', items: [_card('p2', '分页二')], total: 2)],
            total: 3,
          );
        }
        return const SearchResults();
      },
    );
    final h = _Harness(data: data);
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(const EvSearchPage()));
    await tester.pumpAndSettle();

    // Empty state
    await tester.enterText(find.byKey(const Key('ev_search_input')), '完全不存在的片');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_search_empty')), findsOneWidget);
    expect(find.text('没有找到“完全不存在的片”'), findsOneWidget);
    expect(tester.widgetList<EvIcon>(find.byType(EvIcon)).any((i) => i.icon == EvIcons.illEmpty), isTrue);

    // Load more pagination inside a group
    await tester.enterText(find.byKey(const Key('ev_search_input')), '分页');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('分页一'), findsOneWidget);
    expect(find.byKey(const Key('ev_search_more_movie')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('ev_search_more_movie')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_search_more_movie')));
    await tester.pumpAndSettle();
    expect(find.text('分页一'), findsOneWidget);
    expect(find.text('分页二'), findsOneWidget);
    expect(find.byKey(const Key('ev_search_more_movie')), findsNothing);

    // Out-of-order async discard: start slowA, then start fastB, finish fastB first, then finish slowA.
    await tester.enterText(find.byKey(const Key('ev_search_input')), '慢请求');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.enterText(find.byKey(const Key('ev_search_input')), '快请求');
    await tester.pump(const Duration(milliseconds: 220));

    fastB.complete(SearchResults(bestMatch: _card('fb', '快请求命中')));
    await tester.pumpAndSettle();
    expect(find.text('快请求命中'), findsOneWidget);

    slowA.complete(SearchResults(bestMatch: _card('sa', '旧请求残留')));
    await tester.pumpAndSettle();
    expect(find.text('快请求命中'), findsOneWidget);
    expect(find.text('旧请求残留'), findsNothing);
  });

  testWidgets('account switch clears query/results and reloads searchLanding for new user', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final dataA = _FakeData(
      landing: const SearchLanding(recentTerms: ['旧用户词']),
      catalog: _sampleCatalog(),
    );
    final dataB = _FakeData(
      landing: SearchLanding(
        recentTerms: const ['新用户词'],
        shelves: [HomeShelf(id: 'u2', title: '新用户推荐', items: [_card('u2_1', '千与千寻', libraryId: 'anime')])],
      ),
    );
    final h = _Harness(data: dataA, sessionId: 'user-a');
    addTearDown(h.dispose);

    final notifier = ValueNotifier<EmbyViewServices>(h.services);
    addTearDown(notifier.dispose);

    await tester.pumpWidget(
      ValueListenableBuilder<EmbyViewServices>(
        valueListenable: notifier,
        builder: (_, svc, _) => WidgetsApp(
          color: const Color(0xFF09090B),
          pageRouteBuilder: <T>(s, b) => PageRouteBuilder<T>(settings: s, pageBuilder: (c, _, _) => b(c)),
          home: EvThemeScope(
            preferences: h.prefs,
            child: EvScope(services: svc, stage: h.stage, immersion: h.immersion, shell: h.shell, child: const EvSearchPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('ev_search_input')), '盗梦');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_search_top_match')), findsOneWidget);

    // Switch sessionId
    final accB = _FakeAccounts('user-b');
    addTearDown(accB.close);
    notifier.value = EmbyViewServices(
      preferences: h.prefs,
      accounts: accB,
      sessionId: 'user-b',
      data: dataB,
      playback: h.playback,
      immersion: h.immersionPlayback,
    );
    await tester.pumpAndSettle();

    expect(dataB.landingCalls.length, 1);
    expect(find.byKey(const Key('ev_search_top_match')), findsNothing);
    expect(find.text('新用户词'), findsOneWidget);
    expect(find.text('新用户推荐'), findsOneWidget);
    expect(tester.widget<EditableText>(find.byKey(const Key('ev_search_input'))).controller.text, isEmpty);
  });

  for (final themeMode in [ThemeMode.cinema, ThemeMode.paper]) {
    for (final size in const [Size(1440, 900), Size(2560, 1440)]) {
      testWidgets('no overflow in ${themeMode.name} at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        await setViewport(tester, size);
        final data = _FakeData(
          landing: SearchLanding(
            recentTerms: const ['盗梦空间', '宫崎骏', '4K 杜比视界'],
            shelves: [HomeShelf(id: 'rec', title: '大家都在看', items: [for (final c in _sampleCatalog()) c.card])],
          ),
          catalog: _sampleCatalog(),
        );
        final h = _Harness(data: data, themeMode: themeMode);
        addTearDown(h.dispose);

        await tester.pumpWidget(h.wrap(const EvSearchPage()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.enterText(find.byKey(const Key('ev_search_input')), '盗梦');
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_search_top_match')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Regressions: group load-more hides when items >= total or exhausted across pages, and Unicode highlight avoids RangeError', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final data = _FakeData(
      landing: const SearchLanding(),
      onSearch: (text, _, offset, _) async {
        if (text == '多组分页') {
          if (offset == 0) {
            return SearchResults(
              groups: [
                SearchGroup(libraryId: 'done', name: '已满分组', items: [_card('d1', '已满片')], total: 1, nextOffset: 2),
                SearchGroup(libraryId: 'movie', name: '电影', items: [_card('m1', '电影一')], total: 2, nextOffset: 2),
                SearchGroup(libraryId: 'anime', name: '番剧', items: [_card('a1', '番剧一')], total: 2, nextOffset: 2),
              ],
              total: 5, nextOffset: 2,
            );
          }
          // Page 2 returns only movie and exhausts global pagination (nextOffset == null).
          return SearchResults(
            groups: [SearchGroup(libraryId: 'movie', name: '电影', items: [_card('m2', '电影二')], total: 2)],
            total: 5,
          );
        }
        if (text == 'istanbul') {
          return SearchResults(bestMatch: _card('u1', 'İSTANBUL 冒险'), total: 1);
        }
        if (text == 'İ') {
          return SearchResults(bestMatch: _card('u2', 'i\u0307stanbul'), total: 1);
        }
        return const SearchResults();
      },
    );
    final h = _Harness(data: data);
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(const EvSearchPage()));
    await tester.pumpAndSettle();

    // 1. Group with items.length >= total hides Load More even if nextOffset != null.
    await tester.enterText(find.byKey(const Key('ev_search_input')), '多组分页');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_search_more_done')), findsNothing);
    expect(find.byKey(const Key('ev_search_more_movie')), findsOneWidget);
    expect(find.byKey(const Key('ev_search_more_anime')), findsOneWidget);

    // Loading page 2 updates all existing groups with more.nextOffset (null), clearing anime's stale button too.
    await tester.ensureVisible(find.byKey(const Key('ev_search_more_movie')));
    await tester.tap(find.byKey(const Key('ev_search_more_movie')));
    await tester.pumpAndSettle();
    expect(find.text('电影二'), findsOneWidget);
    expect(find.byKey(const Key('ev_search_more_movie')), findsNothing);
    expect(find.byKey(const Key('ev_search_more_anime')), findsNothing);

    // 2. Unicode dotted I case-mapping does not throw RangeError.
    await tester.enterText(find.byKey(const Key('ev_search_input')), 'istanbul');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_search_top_match_title')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byKey(const Key('ev_search_input')), 'İ');
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_search_top_match_title')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final themeMode in [ThemeMode.cinema, ThemeMode.paper]) {
    for (final size in const [Size(1440, 900), Size(2560, 1440)]) {
      testWidgets(
        'recent search chips stay compact, centered on one row, and trigger search in ${themeMode.name} at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          await setViewport(tester, size);
          const terms = ['盗梦', '宫崎骏', '4K 杜比视界'];
          final data = _FakeData(
            landing: SearchLanding(
              recentTerms: terms,
              shelves: [HomeShelf(id: 'rec', title: '大家都在看', items: [for (final c in _sampleCatalog()) c.card])],
            ),
            catalog: _sampleCatalog(),
          );
          final h = _Harness(data: data, themeMode: themeMode);
          addTearDown(h.dispose);

          await tester.pumpWidget(h.wrap(const EvSearchPage()));
          await tester.pumpAndSettle();

          final wrapFinder = find.byKey(const Key('ev_search_recent_terms'));
          expect(wrapFinder, findsOneWidget);
          final wrapRect = tester.getRect(wrapFinder);
          final scale = EvScale.of(tester.element(wrapFinder));
          final expectedHorizInset = scale.rem(1.0625) * 2 + 2.0;

          final chipRects = <Rect>[];
          for (var i = 0; i < terms.length; i++) {
            final chipFinder = find.byKey(Key('ev_search_recent_$i'));
            final textFinder = find.descendant(of: chipFinder, matching: find.byType(Text));
            final chipRect = tester.getRect(chipFinder);
            final textRect = tester.getRect(textFinder);
            chipRects.add(chipRect);

            // Compact width hugs text content and never stretches across the row.
            expect(chipRect.width, lessThan(wrapRect.width * 0.35));
            expect(chipRect.width, closeTo(textRect.width + expectedHorizInset, 4.0));
            expect(textRect.center.dy, closeTo(chipRect.center.dy, 1.0));
          }

          // All chips sit on the same horizontal row, laid out left-to-right and centered as a group.
          for (var i = 1; i < chipRects.length; i++) {
            expect(chipRects[i].top, closeTo(chipRects[0].top, 0.5));
            expect(chipRects[i].left, greaterThan(chipRects[i - 1].right));
          }
          final rowCenterX = (chipRects.first.left + chipRects.last.right) / 2;
          expect(rowCenterX, closeTo(wrapRect.center.dx, 1.5));

          // Tapping a recent chip still populates the query and executes search.
          await tester.tap(find.byKey(const Key('ev_search_recent_0')));
          await tester.pumpAndSettle();
          expect(data.searchCalls.map((c) => c.text), contains('盗梦'));
          expect(find.byKey(const Key('ev_search_top_match')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('landing shows at most six recent terms, newest first', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final terms = [for (var i = 0; i < 12; i++) '词条$i'];
    final h = _Harness(data: _FakeData(landing: SearchLanding(recentTerms: terms), catalog: _sampleCatalog()));
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(const EvSearchPage()));
    await tester.pumpAndSettle();
    expect(find.text('词条0'), findsOneWidget);
    expect(find.text('词条5'), findsOneWidget);
    expect(find.text('词条6'), findsNothing);
  });

  testWidgets('best match without a titled still keeps the title out of its backdrop', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final card = MediaCard(
      id: 'x1', kind: MediaKind.series, title: '无剧照的片子',
      art: CardArtwork(stage: ArtworkPlan(
        layers: [ArtworkLayer(source: _FakeArt('x1'), fit: ArtworkFit.cover, blurred: true, text: '无剧照的片子')],
        fallbackTitle: '无剧照的片子',
      )),
    );
    final h = _Harness(data: _FakeData(landing: const SearchLanding(), catalog: _sampleCatalog()));
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(EvSearchTopMatch(card: card, query: '', onPlay: (_) {}, onOpenDetail: () {})));
    final backdrop = tester.widget<EvArtwork>(find.descendant(
      of: find.byKey(const Key('ev_search_top_match')), matching: find.byType(EvArtwork)));
    expect(backdrop.plan.layers.single.text, isNull);
    expect(backdrop.plan.layers.single.blurred, isTrue);
    expect(backdrop.showFallbackTitle, isFalse);
  });

  testWidgets('best match play button shows the resume progress ring', (tester) async {
    await setViewport(tester, const Size(1440, 900));
    final h = _Harness(data: _FakeData(landing: const SearchLanding(), catalog: _sampleCatalog()));
    addTearDown(h.dispose);
    for (final (progress, ring) in [(0.4, 0.4), (null, 0.0)]) {
      final card = MediaCard(id: 'p1', kind: MediaKind.movie, title: '看了一半', progress: progress);
      await tester.pumpWidget(h.wrap(EvSearchTopMatch(card: card, query: '', onPlay: (_) {}, onOpenDetail: () {})));
      expect(tester.widget<EvPlayButton>(find.byKey(const Key('ev_search_top_play'))).progress, ring);
    }
  });

  testWidgets('recent search chips wrap onto multiple rows on narrow viewport without stretching', (tester) async {
    await setViewport(tester, const Size(420, 900));
    const terms = ['盗梦空间', '千与千寻', '星际穿越', '攻壳机动队', '银翼杀手 2049', '新世纪福音战士'];
    final data = _FakeData(
      landing: const SearchLanding(recentTerms: terms),
      catalog: _sampleCatalog(),
    );
    final h = _Harness(data: data);
    addTearDown(h.dispose);

    await tester.pumpWidget(h.wrap(const EvSearchPage()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final wrapRect = tester.getRect(find.byKey(const Key('ev_search_recent_terms')));
    final chipRects = [for (var i = 0; i < terms.length; i++) tester.getRect(find.byKey(Key('ev_search_recent_$i')))];

    final distinctRows = <double>{};
    for (final rect in chipRects) {
      expect(rect.left, greaterThanOrEqualTo(wrapRect.left - 0.5));
      expect(rect.right, lessThanOrEqualTo(wrapRect.right + 0.5));
      expect(rect.width, lessThan(wrapRect.width * 0.8));
      distinctRows.add(rect.top.roundToDouble());
    }
    expect(distinctRows.length, greaterThanOrEqualTo(2));
    expect(chipRects.last.top, greaterThan(chipRects.first.top));
  });

  testWidgets(
    'search landing shelf disables system scrollbar and keeps EvShelfScrollbar hidden until hover or scroll',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (tester) async {
      await setViewport(tester, const Size(1440, 900));
      final hotItems = [
        for (var i = 1; i <= 12; i++) _card('hot_$i', '热门影片 $i', libraryId: 'movie'),
      ];
      final data = _FakeData(
        landing: SearchLanding(
          recentTerms: const ['盗梦空间', '宫崎骏'],
          shelves: [HomeShelf(id: 'hot', title: '大家都在看', items: hotItems, total: hotItems.length)],
        ),
        catalog: _sampleCatalog(),
      );
      final h = _Harness(data: data);
      addTearDown(h.dispose);

      // Mount inside MaterialApp under macOS target platform so system Scrollbar would appear if not disabled.
      await tester.pumpWidget(
        MaterialApp(
          home: EvThemeScope(
            preferences: h.prefs,
            child: EvScope(
              services: h.services,
              stage: h.stage,
              immersion: h.immersion,
              shell: h.shell,
              child: const Scaffold(body: EvSearchPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Scrollbar), findsNothing);
      expect(find.byType(RawScrollbar), findsNothing);

      final shelfFinder = find.byKey(const ValueKey<String>('ev_search_landing_shelf_hot'));
      expect(shelfFinder, findsOneWidget);

      final horizFinder = find.descendant(
        of: shelfFinder,
        matching: find.byWidgetPredicate(
          (w) =>
              (w is SingleChildScrollView && w.scrollDirection == Axis.horizontal) ||
              (w is ListView && w.scrollDirection == Axis.horizontal),
        ),
      );
      expect(horizFinder, findsOneWidget);

      const sentinel = SizedBox.shrink();
      final horizEl = tester.element(horizFinder);
      final built = ScrollConfiguration.of(horizEl).buildScrollbar(
        horizEl,
        sentinel,
        ScrollableDetails.horizontal(),
      );
      expect(identical(built, sentinel), isTrue);

      expect(
        find.descendant(
          of: shelfFinder,
          matching: find.byKey(const ValueKey('ev_shelf_header_slider')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: shelfFinder,
          matching: find.byKey(const ValueKey('ev_shelf_scrollbar_opacity')),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('arrow down exits ev_search_input to content below; left/right exit only at caret boundary', (
    tester,
  ) async {
    await setViewport(tester, const Size(1440, 900));
    final data = _FakeData(
      landing: SearchLanding(
        recentTerms: const ['星际穿越', '沙丘'],
        shelves: [
          HomeShelf(
            id: 'hot',
            title: '热门推荐',
            items: _sampleCatalog().map((c) => c.card).toList(),
          ),
        ],
      ),
      catalog: _sampleCatalog(),
    );
    final h = _Harness(data: data);
    addTearDown(h.dispose);

    await tester.pumpWidget(
      h.wrap(
        EvFocusRoot(
          initialKeyboardMode: true,
          child: EvSearchPage(
            onOpenItem: (_) {},
            onOpenPalette: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Search input starts focused.
    final inputEl = tester.element(find.byKey(const Key('ev_search_input')));
    final inputWidget = inputEl.widget as EditableText;
    expect(inputWidget.focusNode.hasFocus, isTrue);

    // Type text and put caret in the middle -> Right stays in input.
    inputWidget.controller.value = const TextEditingValue(
      text: 'ab',
      selection: TextSelection.collapsed(offset: 1),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(inputWidget.focusNode.hasFocus, isTrue);

    // Put caret at end -> Right exits to clear / palette button.
    inputWidget.controller.value = const TextEditingValue(
      text: 'ab',
      selection: TextSelection.collapsed(offset: 2),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(inputWidget.focusNode.hasFocus, isFalse);

    // Re-focus search input with empty text (landing mode) -> Down exits to
    // recent term chip / content below.
    inputWidget.controller.clear();
    inputWidget.focusNode.requestFocus();
    await tester.pumpAndSettle();
    expect(inputWidget.focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(inputWidget.focusNode.hasFocus, isFalse);
    final primary = FocusManager.instance.primaryFocus;
    expect(primary, isNotNull);
    expect(primary!.rect.top, greaterThan(inputWidget.focusNode.rect.bottom));
  });
}
