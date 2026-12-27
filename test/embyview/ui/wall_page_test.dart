import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/wall/ev_alpha_bar.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArtworkRef implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _FakeArtworkRef(this.id)
    : cacheKey = 'wall_test_$id',
      image = MemoryImage(_kPngBytes);

  @override final String id;
  @override final String cacheKey;
  @override final ImageProvider<Object> image;
  @override double? get aspectRatio => 2 / 3;
  @override int? get width => 400;
  @override int? get height => 600;
}

class _FakePreferences implements EmbyViewPreferences {
  _FakePreferences([LocalPreferences initial = const LocalPreferences()]) : _current = initial;
  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override LocalPreferences get current => _current;
  @override Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  final _snapshot = const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'sfw', displayName: 'sfw'),
    profiles: [AccountProfile(id: 'sfw', displayName: 'sfw')],
    sessionId: 'sess-wall',
  );
  final _changes = StreamController<AccountSnapshot>.broadcast();

  @override AccountSnapshot get snapshot => _snapshot;
  @override Stream<AccountSnapshot> get changes => _changes.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override Future<Uri?> probeAndFailover({Duration timeout = const Duration(seconds: 5)}) async => null;
  @override Future<void> retryConnection() async {}

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WallEntry {
  const _WallEntry({required this.card, required this.initial, this.is4k = false});
  final MediaCard card;
  final String initial;
  final bool is4k;
}

class _RecordingWallListing implements WallListing {
  _RecordingWallListing({required this.info, required this.itemBuilder});
  @override final WallInfo info;
  final MediaCard Function(int index) itemBuilder;
  final List<({int offset, int limit})> pageRequests = [];

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    pageRequests.add((offset: offset, limit: limit));
    final end = math.min(info.total, offset + limit);
    return Page<MediaCard>(
      items: [for (var i = offset; i < end; i++) itemBuilder(i)],
      total: info.total,
      nextOffset: end < info.total ? end : null,
    );
  }
}

class _FakeWallData implements EmbyViewData {
  _FakeWallData({required this.entries});
  final List<_WallEntry> entries;
  final List<WallQuery> openWallCalls = [];
  final List<WallQuery> facetsCalls = [];
  final List<_RecordingWallListing> listings = [];

  List<_WallEntry> _filter(WallQuery query) {
    final list = entries.where((e) {
      if (query.watched == WatchFilter.unplayed && e.card.played == true) return false;
      if (query.watched == WatchFilter.played && e.card.played != true) return false;
      if (query.watched == WatchFilter.favorite && e.card.favorite != true) return false;
      if (query.genreId != null && !e.card.genres.contains(query.genreId)) return false;
      if (query.years != null) {
        final y = e.card.year;
        if (y == null) return false;
        if (query.years!.from != null && y < query.years!.from!) return false;
        if (query.years!.to != null && y > query.years!.to!) return false;
      }
      if (query.technology == TechFilter.uhd4k && !e.is4k) return false;
      return true;
    }).toList();

    switch (query.sort) {
      case WallSort.title:
        list.sort((a, b) {
          final ag = a.initial == '#' ? 1 : 0, bg = b.initial == '#' ? 1 : 0;
          final c = ag != bg ? ag.compareTo(bg) : a.initial.compareTo(b.initial);
          return c != 0 ? c : a.card.id.compareTo(b.card.id);
        });
      case WallSort.score:
        list.sort((a, b) => (b.card.score ?? 0).compareTo(a.card.score ?? 0));
      case WallSort.year:
        list.sort((a, b) => (b.card.year ?? 0).compareTo(a.card.year ?? 0));
      case WallSort.added:
      case WallSort.random:
        break;
    }
    return list;
  }

  @override
  Future<List<ZoneTile>> zones() async => const [
    ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 150, unit: '部'),
  ];

  @override
  Future<WallListing> openWall(WallQuery query) async {
    openWallCalls.add(query);
    final filtered = _filter(query);
    final offsets = <String, int>{};
    if (query.sort == WallSort.title) {
      for (var i = 0; i < filtered.length; i++) {
        offsets.putIfAbsent(filtered[i].initial, () => i);
      }
    }
    final listing = _RecordingWallListing(
      info: WallInfo(total: filtered.length, letterOffsets: Map.unmodifiable(offsets)),
      itemBuilder: (i) => filtered[i].card,
    );
    listings.add(listing);
    return listing;
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async {
    facetsCalls.add(query);
    return const WallFacets(
      sorts: [
        FacetOption(value: WallSort.title, label: '标题'),
        FacetOption(value: WallSort.added, label: '最近添加'),
        FacetOption(value: WallSort.score, label: '评分'),
      ],
      watched: [
        FacetOption(value: WatchFilter.all, label: '全部', count: 150),
        FacetOption(value: WatchFilter.unplayed, label: '未看', count: 120),
        FacetOption(value: WatchFilter.played, label: '已看', count: 30),
      ],
      genres: [
        FacetOption(value: '科幻', label: '科幻', count: 84),
        FacetOption(value: '剧情', label: '剧情', count: 66),
        FacetOption(value: '悬疑', label: '悬疑', count: 0),
      ],
      years: [
        FacetOption(value: YearRange(from: 2024, to: 2024), label: '2024', count: 90),
        FacetOption(value: YearRange(from: 2020, to: 2020), label: '2020', count: 60),
      ],
      technologies: [
        FacetOption(value: TechFilter.uhd4k, label: '4K', count: 9),
        FacetOption(value: TechFilter.dolbyVision, label: '杜比视界', count: 2),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HugeFakeWallData implements EmbyViewData {
  _HugeFakeWallData({required this.total});
  final int total;
  final List<_RecordingWallListing> listings = [];
  late final Map<String, int> letterOffsets = _buildOffsets(total);

  static Map<String, int> _buildOffsets(int total) {
    const keys = [
      'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
      'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '#',
    ];
    final step = total ~/ keys.length;
    return {for (var i = 0; i < keys.length; i++) keys[i]: i * step};
  }

  @override
  Future<List<ZoneTile>> zones() async => [
    ZoneTile(id: 'huge', name: '超大片库', iconKey: 'nav_movie', colorSlot: 1, total: total, unit: '部'),
  ];

  @override
  Future<WallListing> openWall(WallQuery query) async {
    final listing = _RecordingWallListing(
      info: WallInfo(total: total, letterOffsets: query.sort == WallSort.title ? letterOffsets : const {}),
      itemBuilder: (i) => MediaCard(
        id: 'huge_$i', kind: MediaKind.movie, libraryId: 'movie',
        title: '影片 #$i', year: 2000 + (i % 25), score: 7.0 + (i % 30) * 0.1,
        genres: const ['科幻'],
        art: CardArtwork(poster: ArtworkPlan(fallbackTitle: '影片 #$i')),
      ),
    );
    listings.add(listing);
    return listing;
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets(
    sorts: [FacetOption(value: WallSort.title, label: '标题'), FacetOption(value: WallSort.score, label: '评分')],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaCard _movieCard({
  required String id, required String title,
  int year = 2024, double score = 8.2, List<String> genres = const ['剧情'],
}) => MediaCard(
  id: id, kind: MediaKind.movie, libraryId: 'movie',
  title: title, year: year, score: score, genres: genres,
  art: CardArtwork(
    poster: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArtworkRef('p_$id'))], fallbackTitle: title),
    stage: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArtworkRef('s_$id'))], fallbackTitle: title),
  ),
);

WallQuery _defaultQuery([String zoneId = 'movie']) => (
  scope: WallScope.zone(zoneId), sort: WallSort.title, sortOrder: null,
  watched: WatchFilter.all, genreId: null, years: null, technology: null,
);

Widget _app({required Color color, required Size size, required Widget home}) => WidgetsApp(
  color: color,
  pageRouteBuilder: <T>(settings, builder) =>
      PageRouteBuilder<T>(settings: settings, pageBuilder: (ctx, _, _) => builder(ctx)),
  builder: (_, child) => MediaQuery(data: MediaQueryData(size: size), child: child!),
  home: home,
);

Widget _hostWall({
  required EmbyViewData data, required EvShellController shell,
  required _FakePreferences prefs, required _FakeAccounts accounts,
  required WallQuery initialQuery, String? title,
  ScrollController? scrollController, Size size = const Size(1440, 900),
}) {
  final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess-wall', data: data);
  return _app(
    color: const Color(0xFF09090B),
    size: size,
    home: EvShell(
      services: services,
      controller: shell,
      configureWindow: false,
      enableStageMotion: false,
      wallBuilder: (_, query, wallTitle) => EvWallPage(
        initialQuery: query,
        title: wallTitle ?? title,
        scrollController: scrollController,
      ),
    ),
  );
}

void main() {
  group('C3.12 EvWallPage alpha jump, dynamic WallFacets, sort/filter & empty state', () {
    testWidgets(
      'default title sort shows A-Z bar, jumps to Chinese pinyin & # offsets, filters dynamically, and handles empty state + reset',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final entries = <_WallEntry>[
          for (var i = 0; i < 36; i++)
            _WallEntry(initial: 'A', is4k: i < 5,
                card: _movieCard(id: 'a_${i.toString().padLeft(2, '0')}', title: '阿凡达 ${i + 1}', score: 7.5 + (i % 10) * 0.1, genres: const ['科幻'])),
          for (var i = 0; i < 42; i++)
            _WallEntry(initial: 'B', is4k: i == 0,
                card: _movieCard(id: 'b_${i.toString().padLeft(2, '0')}', title: '霸王别姬 ${i + 1}', score: 8.0, genres: const ['剧情'])),
          for (var i = 0; i < 36; i++)
            _WallEntry(initial: 'D', is4k: i < 3,
                card: _movieCard(id: 'd_${i.toString().padLeft(2, '0')}', title: i == 0 ? '盗梦空间' : '大话西游 ${i + 1}', score: i == 0 ? 9.4 : 8.1, genres: const ['科幻'])),
          for (var i = 0; i < 24; i++)
            _WallEntry(initial: 'Z',
                card: _movieCard(id: 'z_${i.toString().padLeft(2, '0')}', title: i == 0 ? '拯救大兵瑞恩' : '追风筝的人 ${i + 1}', score: 8.6, genres: const ['剧情'])),
          for (var i = 0; i < 12; i++)
            _WallEntry(initial: '#',
                card: _movieCard(id: 'num_${i.toString().padLeft(2, '0')}', title: i == 0 ? '2001太空漫游' : '1917 第${i + 1}部', score: 8.9, genres: const ['科幻'])),
        ];

        final data = _FakeWallData(entries: entries);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final openedDetails = <String>[];
        final shell = EvShellController(
          initial: const EvHomeDestination(),
          zones: const [ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 150, unit: '部')],
          onOpenDetail: openedDetails.add,
        )..openWall(_defaultQuery(), title: '电影');
        final scrollController = ScrollController();
        addTearDown(() async {
          scrollController.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery(), title: '电影', scrollController: scrollController,
        ));
        await tester.pumpAndSettle();

        // Stage set to ambient with blur & veil, transparent Material ancestor present, shell shows back button and chrome filter action.
        final wallCtx = tester.element(find.byType(EvWallPage));
        final scope = EvScope.of(wallCtx);
        expect(scope.stage.mode, EvStageMode.ambient);
        expect(find.byKey(const Key('ev_stage_frame_blur')), findsOneWidget);
        expect(tester.widget<ImageFiltered>(find.byKey(const Key('ev_stage_frame_blur'))).enabled, isTrue);
        expect(tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill'))).color.a, closeTo(0.35, 0.02));
        final scrollView = tester.widget<CustomScrollView>(find.byKey(const Key('ev_wall_scroll_view')));
        expect(scrollView.cacheExtent, closeTo(900 * 0.18, 1.0));
        expect(shell.showBack, isTrue);
        expect(find.byKey(const Key('ev_topbar_back')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_chrome_filter_button')), findsNothing);
        expect(shell.rightActions, isEmpty);

        // Default title sort shows A-Z alpha bar and loads first page.
        expect(find.byKey(const Key('ev_alpha_bar')), findsOneWidget);
        expect(find.text('150 部'), findsNothing);
        expect(find.text('阿凡达 1'), findsOneWidget);

        // Tap Chinese pinyin initial 'D' -> jumps to letterOffsets['D'] = 78 and loads '盗梦空间'.
        expect(data.listings.last.info.letterOffsets['D'], 78);
        await tester.tap(find.byKey(const Key('ev_alpha_letter_D')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_alpha_bubble'))).opacity, 1.0);
        await tester.pumpAndSettle();
        expect(scrollController.offset, greaterThan(0));
        expect(find.text('盗梦空间'), findsOneWidget);

        // Clicking a card invokes shell.onOpenDetail.
        await tester.tap(find.byKey(const ValueKey<String>('ev_wall_card_d_00')));
        await tester.pumpAndSettle();
        expect(openedDetails, ['d_00']);

        // Tap '#' -> jumps to letterOffsets['#'] = 138 and loads '2001太空漫游'.
        expect(data.listings.last.info.letterOffsets['#'], 138);
        await tester.tap(find.byKey(const Key('ev_alpha_letter_#')));
        await tester.pumpAndSettle();
        expect(find.text('2001太空漫游'), findsOneWidget);

        // Scroll back to top and open filter popover via the header toolbar filter button.
        scrollController.jumpTo(0.0);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_wall_filter_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsNothing);

        // Filter popover strictly excludes Sort section and renders only WallFacets filter options.
        expect(
          find.descendant(of: find.byKey(const Key('ev_wall_filter_popover')), matching: find.text('排序')),
          findsNothing,
        );
        expect(find.byKey(const Key('ev_wall_facet_tech_uhd4k')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_facet_tech_dolbyVision')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_facet_tech_hdr')), findsNothing);
        expect(find.byKey(const Key('ev_wall_facet_tech_surround51')), findsNothing);

        // Close filter popover and open independent sort menu.
        await tester.tap(find.byKey(const Key('ev_wall_popover_close')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('ev_wall_sort_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsNothing);

        // Sort menu strictly matches WallFacets.sorts, renders per-sort icons, and marks current selection.
        expect(find.byKey(const Key('ev_wall_sort_option_title')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_option_added')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_option_score')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_option_year')), findsNothing);
        expect(find.byKey(const Key('ev_wall_sort_option_random')), findsNothing);
        expect(find.byKey(const Key('ev_wall_sort_icon_title')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_icon_added')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_icon_score')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_check_title')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_check_score')), findsNothing);
        expect(find.byKey(const Key('ev_wall_sort_direction_icon')), findsOneWidget);

        // Clicking active title sort toggles direction in place (asc -> desc) while keeping menu open.
        final beforeFlip = data.openWallCalls.length;
        await tester.tap(find.byKey(const Key('ev_wall_sort_option_title')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsOneWidget);
        expect(data.openWallCalls.length, beforeFlip + 1);
        expect(data.openWallCalls.last.sort, WallSort.title);
        expect(data.openWallCalls.last.effectiveSortOrder, WallSortOrder.descending);

        // Closing via scrim and reopening keeps descending order highlighted.
        await tester.tap(find.byKey(const Key('ev_wall_popover_scrim')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsNothing);
        await tester.tap(find.byKey(const Key('ev_wall_sort_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsOneWidget);

        // Select WallSort.score -> immediately updates sort (default descending), keeps menu open for in-place direction toggle, hides alpha bar, resets scroll.
        final beforeScore = data.openWallCalls.length;
        final facetsBeforeSort = data.facetsCalls.length;
        await tester.tap(find.byKey(const Key('ev_wall_sort_option_score')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsOneWidget);
        expect(data.openWallCalls.length, beforeScore + 1);
        expect(data.openWallCalls.last.sort, WallSort.score);
        expect(data.openWallCalls.last.effectiveSortOrder, WallSortOrder.descending);
        expect(data.facetsCalls.length, facetsBeforeSort);
        expect(find.byKey(const Key('ev_alpha_bar')), findsNothing);
        expect(scrollController.offset, 0.0);

        // Clicking WallSort.score again in place flips to ascending.
        await tester.tap(find.byKey(const Key('ev_wall_sort_option_score')));
        await tester.pumpAndSettle();
        expect(data.openWallCalls.length, beforeScore + 2);
        expect(data.openWallCalls.last.sort, WallSort.score);
        expect(data.openWallCalls.last.effectiveSortOrder, WallSortOrder.ascending);
        expect(find.byKey(const Key('ev_wall_sort_check_score')), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_sort_check_title')), findsNothing);
        await tester.tap(find.byKey(const Key('ev_wall_popover_scrim')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsNothing);

        // Open filter popover and filter 4K (TechFilter.uhd4k) -> displays 9 filtered items + badge.
        await tester.tap(find.byKey(const Key('ev_wall_filter_button')));
        await tester.pumpAndSettle();
        final before4k = data.openWallCalls.length;
        await tester.tap(find.byKey(const Key('ev_wall_facet_tech_uhd4k')));
        await tester.pumpAndSettle();
        expect(data.openWallCalls.length, before4k + 1);
        expect(data.openWallCalls.last.technology, TechFilter.uhd4k);
        expect(data.facetsCalls.length, facetsBeforeSort + 1);
        expect(find.text('9 部'), findsNothing);
        expect(find.byKey(const Key('ev_wall_filter_badge')), findsOneWidget);
        expect(find.text('盗梦空间'), findsOneWidget);

        // Filter zero-match genre ('悬疑') -> empty state appears; close popover & clear filters.
        await tester.tap(find.byKey(const Key('ev_wall_facet_genre_悬疑')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_wall_popover_close')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_wall_empty_state')), findsOneWidget);
        expect(find.text('没有符合条件的电影'), findsOneWidget);
        expect(find.byKey(const Key('ev_wall_clear_filters')), findsOneWidget);

        // Tap clear filters -> restores all 150 items and removes filter badge.
        await tester.tap(find.byKey(const Key('ev_wall_clear_filters')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_empty_state')), findsNothing);
        expect(find.text('150 部'), findsNothing);
        expect(find.byKey(const Key('ev_wall_filter_badge')), findsNothing);
      },
    );

    testWidgets(
      'EvAlphaIndexBar hover shifts distance brightness to pointer without scaling letters',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final selected = <String>[];
        await tester.pumpWidget(
          _app(
            color: const Color(0xFFFAF9F5),
            size: const Size(1440, 900),
            home: EvThemeScope(
              themeMode: ThemeMode.paper,
              child: Center(
                child: EvAlphaIndexBar(
                  letterOffsets: const {'#': 0, 'A': 5, 'M': 50, 'Z': 99},
                  activeLetter: 'A',
                  scrolling: false,
                  onSelectLetter: selected.add,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final rectA = tester.getRect(find.byKey(const Key('ev_alpha_letter_A')));
        final rectM = tester.getRect(find.byKey(const Key('ev_alpha_letter_M')));
        final rectZ = tester.getRect(find.byKey(const Key('ev_alpha_letter_Z')));
        expect(rectA.size, rectM.size);
        expect(rectM.size, rectZ.size);
        expect(rectA.left, rectM.left);
        expect(rectM.left, rectZ.left);

        // Disabled letter ignores taps.
        await tester.tap(find.byKey(const Key('ev_alpha_letter_B')));
        await tester.pumpAndSettle();
        expect(selected, isEmpty);

        // Pointer hover raises hovered letter opacity to 1.0 without scaling.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        AnimatedOpacity opacityFor(String letter) => tester.widget<AnimatedOpacity>(
          find.descendant(of: find.byKey(Key('ev_alpha_letter_$letter')), matching: find.byType(AnimatedOpacity)),
        );

        expect(opacityFor('M').opacity, closeTo(0.26, 0.01));
        await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_alpha_letter_M'))));
        await tester.pumpAndSettle();
        expect(opacityFor('M').opacity, closeTo(1.0, 0.01));
        expect(tester.getRect(find.byKey(const Key('ev_alpha_letter_M'))).size, rectA.size);

        await tester.tap(find.byKey(const Key('ev_alpha_letter_Z')));
        await tester.pumpAndSettle();
        expect(selected, ['Z']);
      },
    );

    testWidgets(
      'EvAlphaIndexBar big-screen 1920x1080 compacts to alternating letters and dots with >=28 font and no overflow',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final selected = <String>[];
        await tester.pumpWidget(
          _app(
            color: const Color(0xFFFAF9F5),
            size: const Size(1920, 1080),
            home: EvThemeScope(
              themeMode: ThemeMode.paper,
              sizeClass: EvSizeClass.big,
              child: Builder(
                builder: (context) {
                  final scale = EvScale.of(context);
                  return Stack(
                    children: [
                      Positioned(
                        right: scale.rem(1.125),
                        top: scale.rem(4.0),
                        bottom: scale.rem(4.0),
                        child: Center(
                          child: EvAlphaIndexBar(
                            letterOffsets: const {'#': 0, 'A': 5, 'B': 10, 'C': 15, 'D': 20, 'Z': 99},
                            activeLetter: 'A',
                            scrolling: false,
                            onSelectLetter: selected.add,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final barRect = tester.getRect(find.byKey(const Key('ev_alpha_bar')));
        // Top clears top-right 3-button row (~108px) and bottom stays symmetrically inside 1080px.
        expect(barRect.top, greaterThanOrEqualTo(130.0));
        expect(barRect.bottom, lessThanOrEqualTo(950.0));

        // Active odd letter 'A' renders its glyph; non-active odd letter 'C' renders a dot.
        expect(find.byKey(const Key('ev_alpha_dot_C')), findsOneWidget);
        expect(find.byKey(const Key('ev_alpha_dot_B')), findsNothing);
        expect(find.byKey(const Key('ev_alpha_dot_A')), findsNothing);

        // Visible letter font size stays >= 28px (scale.fontAux).
        final bText = tester.widget<Text>(
          find.descendant(of: find.byKey(const Key('ev_alpha_letter_B')), matching: find.byType(Text)),
        );
        expect(bText.style!.fontSize!, greaterThanOrEqualTo(28.0));

        // Tapping a dot cell still selects its underlying letter ('C').
        await tester.tap(find.byKey(const Key('ev_alpha_letter_C')));
        await tester.pumpAndSettle();
        expect(selected, ['C']);
      },
    );

    testWidgets(
      'sticky wall header hides total count, pins sort/filter toolbar on scroll, and keeps big-screen filter badge >= 28',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final data = _HugeFakeWallData(total: 120);
        final query = (
          scope: const WallScope.zone('huge'),
          sort: WallSort.title,
          sortOrder: null,
          watched: WatchFilter.unplayed,
          genreId: null,
          years: null,
          technology: null,
        );
        final shell = EvShellController(initial: EvWallDestination(query, title: '万片片库'));
        final prefs = _FakePreferences(const LocalPreferences(uiSize: UiSizePreference.big));
        final accounts = _FakeAccounts();
        final ctrl = ScrollController();
        addTearDown(() async {
          ctrl.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(
          _hostWall(
            data: data,
            shell: shell,
            prefs: prefs,
            accounts: accounts,
            initialQuery: query,
            title: '万片片库',
            scrollController: ctrl,
            size: const Size(1920, 1080),
          ),
        );
        await tester.pumpAndSettle();

        // Total count next to title is hidden.
        expect(find.byKey(const Key('ev_wall_total_count')), findsNothing);
        expect(find.byKey(const Key('ev_wall_title')), findsOneWidget);

        // Filter badge font size >= 28 in big mode.
        final badgeText = tester.widget<Text>(
          find.descendant(of: find.byKey(const Key('ev_wall_filter_badge')), matching: find.byType(Text)),
        );
        expect(badgeText.style!.fontSize!, greaterThanOrEqualTo(28.0));

        // Scroll down deeply; sort & filter tools remain pinned at the top bar.
        ctrl.jumpTo(900);
        await tester.pumpAndSettle();

        final headerRect = tester.getRect(find.byKey(const Key('ev_wall_sticky_header')));
        final sortRect = tester.getRect(find.byKey(const Key('ev_wall_sort_button')));
        final filterRect = tester.getRect(find.byKey(const Key('ev_wall_filter_button')));
        expect(headerRect.top, closeTo(0.0, 1.0));
        expect(sortRect.top, greaterThanOrEqualTo(0.0));
        expect(sortRect.bottom, lessThanOrEqualTo(headerRect.bottom + 1.0));
        expect(filterRect.top, greaterThanOrEqualTo(0.0));
        expect(filterRect.bottom, lessThanOrEqualTo(headerRect.bottom + 1.0));
        expect(find.byKey(const Key('ev_wall_sticky_veil')), findsOneWidget);
      },
    );
  });

  group('C3.13 10,000-item lazy paging, 2560x1440 scroll & 5-letter jump regression', () {
    testWidgets(
      'scrolls 10,000 items from top to bottom and jumps across 5 letters with on-demand paging and accurate offsets',
      (tester) async {
        const viewport = Size(2560, 1440);
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final data = _HugeFakeWallData(total: 10000);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final shell = EvShellController(initial: EvWallDestination(_defaultQuery('huge'), title: '超大片库'));
        final scrollController = ScrollController();
        addTearDown(() async {
          scrollController.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery('huge'), title: '超大片库',
          scrollController: scrollController, size: viewport,
        ));
        await tester.pumpAndSettle();

        final listing = data.listings.single;
        expect(listing.info.total, 10000);
        expect(find.text('10,000 部'), findsNothing);
        expect(find.byKey(const ValueKey<String>('ev_wall_card_huge_0')), findsOneWidget);
        expect(listing.pageRequests.length, lessThanOrEqualTo(4));

        // Rapid top-to-bottom scroll across 10,000 items.
        final maxExtent = scrollController.position.maxScrollExtent;
        expect(maxExtent, greaterThan(100000));
        for (var step = 1; step <= 10; step++) {
          scrollController.jumpTo(maxExtent * (step / 10));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('ev_wall_card_huge_9999')), findsOneWidget);
        expect(listing.pageRequests.length, lessThan(48));

        // 5 consecutive letter jumps across the 10,000-item wall.
        final scale = EvScale.fromSize(viewport, quietNav: true);
        final leadOffset = scale.rem(5.0);
        for (final letter in const ['C', 'K', 'R', 'W', '#']) {
          final targetIndex = data.letterOffsets[letter]!;
          await tester.tap(find.byKey(Key('ev_alpha_letter_$letter')));
          await tester.pumpAndSettle();

          final expectedMetrics = EvWallGridMetrics.compute(
            viewportWidth: viewport.width, scale: scale, gridTopOffset: scale.rem(6.25),
          );
          final approxOffset = expectedMetrics
              .scrollOffsetForIndex(targetIndex, leadOffset: leadOffset)
              .clamp(0.0, maxExtent);
          expect(
            (scrollController.offset - approxOffset).abs(),
            lessThan(expectedMetrics.rowStride),
            reason: 'Letter $letter (index $targetIndex) landed at inaccurate scroll offset',
          );
          expect(
            find.byKey(ValueKey<String>('ev_wall_card_huge_$targetIndex')),
            findsOneWidget,
            reason: 'Letter $letter target card #$targetIndex should be visible',
          );
        }

        // Total page requests remain far below full-library scan (167 pages).
        expect(listing.pageRequests.length, lessThan(60));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'retries failed pages & facets without blacklisting, supports keyboard activation, caps concurrency, and avoids full-page rebuild on scroll/paging',
      (tester) async {
        const viewport = Size(1440, 900);
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final flakyData = _FlakyWallData(total: 600);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final shell = EvShellController(initial: EvWallDestination(_defaultQuery('flaky'), title: '弹性片库'));
        final scrollController = ScrollController();
        addTearDown(() async {
          scrollController.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: flakyData, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery('flaky'), title: '弹性片库',
          scrollController: scrollController, size: viewport,
        ));
        await tester.pumpAndSettle();

        // Initial page 0 and facets both fail once -> error banner shown.
        expect(find.byKey(const Key('ev_wall_error_banner')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('ev_wall_card_flaky_0')), findsNothing);

        // Tap retry -> recovers both facets and page 0.
        await tester.tap(find.byKey(const Key('ev_wall_error_banner_retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_error_banner')), findsNothing);
        expect(find.byKey(const ValueKey<String>('ev_wall_card_flaky_0')), findsOneWidget);

        // Fail page 8 once: scroll to bottom -> banner shows; scroll back to top & back to bottom -> retries without permanent blacklist!
        flakyData.failOffsetsOnce.add(480);
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_error_banner')), findsOneWidget);

        scrollController.jumpTo(0.0);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_error_banner')), findsNothing);

        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_error_banner')), findsNothing);
        expect(find.byKey(const ValueKey<String>('ev_wall_card_flaky_599')), findsOneWidget);

        // Keyboard activation on sort button, arrow key navigation, and Space activation in sort menu.
        scrollController.jumpTo(0.0);
        await tester.pumpAndSettle();
        final sortBtnFocus = find.descendant(
          of: find.byKey(const Key('ev_wall_sort_button')),
          matching: find.byType(Focus),
        ).first;
        final sortBtnInner = find.descendant(of: sortBtnFocus, matching: find.byType(MouseRegion)).first;
        Focus.of(tester.element(sortBtnInner)).requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsOneWidget);

        // ArrowDown moves focus from 'title' to 'score', Space selects it in place, Escape closes the menu.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(flakyData.lastQuery?.sort, WallSort.score);
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsOneWidget);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_sort_menu')), findsNothing);

        // Keyboard activation on filter button opens filter popover, Escape closes it.
        final filterBtnFocus = find.descendant(
          of: find.byKey(const Key('ev_wall_filter_button')),
          matching: find.byType(Focus),
        ).first;
        final filterBtnInner = find.descendant(of: filterBtnFocus, matching: find.byType(MouseRegion)).first;
        Focus.of(tester.element(filterBtnInner)).requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsOneWidget);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsNothing);

        final hugeData = _HugeFakeWallData(total: 10000);
        final shell2 = EvShellController(initial: EvWallDestination(_defaultQuery('huge2'), title: '万级片库'));
        final scroll2 = ScrollController();
        addTearDown(() {
          scroll2.dispose();
          shell2.dispose();
        });

        await tester.pumpWidget(_hostWall(
          data: hugeData, shell: shell2, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery('huge2'), title: '万级片库',
          scrollController: scroll2, size: const Size(2560, 1440),
        ));
        await tester.pumpAndSettle();

        var wallRebuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          prevHook?.call(e, builtOnce);
          if (e.widget is EvWallPage) wallRebuilds++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prevHook);

        final maxExt = scroll2.position.maxScrollExtent;
        for (var i = 1; i <= 5; i++) {
          scroll2.jumpTo(maxExt * (i / 5));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_alpha_letter_M')));
        await tester.pumpAndSettle();

        expect(wallRebuilds, 0);
        expect(flakyData.maxInFlight, lessThanOrEqualTo(3));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wall top bar omits filter capsule while header toolbar filter button shows count badge and Escape closes popover without popping wall',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final data = _FakeWallData(entries: [
          _WallEntry(initial: 'D', is4k: true, card: _movieCard(id: 'd1', title: '盗梦空间', genres: const ['科幻'])),
        ]);
        final prefs = _FakePreferences(const LocalPreferences(theme: ThemeMode.paper));
        final accounts = _FakeAccounts();
        const filteredQuery = (
          scope: WallScope.zone('movie'),
          sort: WallSort.title,
          sortOrder: null,
          watched: WatchFilter.played,
          genreId: '恐怖',
          years: YearRange(from: 1990, to: 1999),
          technology: TechFilter.uhd4k,
        );
        final shell = EvShellController(
          initial: const EvHomeDestination(),
          zones: const [ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 1, unit: '部')],
        )..openWall(filteredQuery, title: '电影');
        addTearDown(() async {
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: filteredQuery, title: '电影',
        ));
        await tester.pumpAndSettle();

        expect(shell.topFade, 0.0);
        expect(shell.rightActions, isEmpty);
        expect(find.byKey(const Key('ev_wall_chrome_filter_button')), findsNothing);

        // Header toolbar filter button displays badge count '4'.
        final filterBtnFinder = find.byKey(const Key('ev_wall_filter_button'));
        expect(filterBtnFinder, findsOneWidget);
        final badgeFinder = find.byKey(const Key('ev_wall_filter_badge'));
        expect(badgeFinder, findsOneWidget);
        expect(find.descendant(of: badgeFinder, matching: find.text('4')), findsOneWidget);

        // Opening filter popover from header toolbar button and pressing Escape closes
        // the popover without popping the Wall destination back to Home.
        await tester.tap(filterBtnFinder);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsOneWidget);
        expect(shell.current, isA<EvWallDestination>());

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsNothing);
        expect(shell.current, isA<EvWallDestination>());
      },
    );

    testWidgets(
      'GenreWallScope and StudioWallScope display genre/studio names as titles and have distinct EvWallDestination keys & equality',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final genreA = EvWallDestination((
          scope: const WallScope.genre('g-scifi', name: '科幻'),
          sort: WallSort.title, sortOrder: null, watched: WatchFilter.all,
          genreId: null, years: null, technology: null,
        ));
        final genreASame = EvWallDestination((
          scope: WallScope.genre('g-scifi', name: '科幻'),
          sort: WallSort.title, sortOrder: null, watched: WatchFilter.all,
          genreId: null, years: null, technology: null,
        ));
        final genreB = EvWallDestination((
          scope: const WallScope.genre('g-action', name: '动作'),
          sort: WallSort.title, sortOrder: null, watched: WatchFilter.all,
          genreId: null, years: null, technology: null,
        ));
        final studioA = EvWallDestination((
          scope: const WallScope.studio('s-a24', name: 'A24'),
          sort: WallSort.title, sortOrder: null, watched: WatchFilter.all,
          genreId: null, years: null, technology: null,
        ));

        expect(genreA, equals(genreASame));
        expect(genreA.hashCode, equals(genreASame.hashCode));
        expect(genreA, isNot(equals(genreB)));
        expect(genreA.viewKey, isNot(equals(genreB.viewKey)));
        expect(genreA.viewKey, isNot(equals(studioA.viewKey)));
        expect(genreA.activeTabId, isNull);
        expect(studioA.activeTabId, isNull);

        final data = _FakeWallData(entries: [
          _WallEntry(initial: 'D', card: _movieCard(id: 'd1', title: '盗梦空间', genres: const ['科幻'])),
        ]);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final shell = EvShellController(initial: const EvHomeDestination());
        addTearDown(() async {
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        // Open GenreWallScope without explicit title -> header uses scope.name ('科幻').
        shell.openWall(genreA.query);
        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: genreA.query,
        ));
        await tester.pumpAndSettle();
        expect(find.text('科幻'), findsOneWidget);
        expect(data.openWallCalls.last.scope, isA<GenreWallScope>());
        expect((data.openWallCalls.last.scope as GenreWallScope).genreId, 'g-scifi');

        // Push StudioWallScope -> header switches to 'A24' and back pops cleanly to '科幻'.
        shell.openWall(studioA.query);
        await tester.pumpAndSettle();
        expect(find.text('A24'), findsOneWidget);
        expect(data.openWallCalls.last.scope, isA<StudioWallScope>());
        expect((data.openWallCalls.last.scope as StudioWallScope).studioId, 's-a24');

        await tester.tap(find.byKey(const Key('ev_topbar_back')));
        await tester.pumpAndSettle();
        expect(find.text('科幻'), findsOneWidget);
      },
    );

    testWidgets(
      'fast jump cancels skipped queued pages so viewport page loads first, and cached visible page survives LRU eviction',
      (tester) async {
        const viewport = Size(1440, 900);
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final data = _GatedWallData(total: 3000);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final shell = EvShellController(initial: EvWallDestination(_defaultQuery('gated'), title: '可控片库'));
        final scrollController = ScrollController();
        addTearDown(() async {
          scrollController.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery('gated'), title: '可控片库',
          scrollController: scrollController, size: viewport,
        ));
        await tester.pump();
        data.completeAll();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('ev_wall_card_gated_0')), findsOneWidget);

        // Hold requests open while jumping across far positions: skipped pages must be dropped so the final viewport page loads next.
        data.holdRequests = true;
        final maxExt = scrollController.position.maxScrollExtent;
        scrollController.jumpTo(maxExt * 0.25);
        await tester.pump();
        scrollController.jumpTo(maxExt * 0.50);
        await tester.pump();
        scrollController.jumpTo(maxExt * 0.75);
        await tester.pump();
        scrollController.jumpTo(maxExt);
        await tester.pump();

        // Release in-flight slots; the final viewport page (page 49, offset 2940) must be requested without requesting skipped middle pages.
        data.holdRequests = false;
        data.completeAll();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('ev_wall_card_gated_2999')), findsOneWidget);
        expect(data.requestedOffsets.contains(2940), isTrue);
        expect(data.requestedOffsets.where((o) => o >= 1200 && o <= 2400), isEmpty);

        // Cached visible page stays pinned in LRU recency when scrolling within cached range.
        final bottomRequestsBefore = data.requestedOffsets.where((o) => o == 2940).length;
        scrollController.jumpTo(maxExt - 10);
        await tester.pumpAndSettle();
        expect(data.requestedOffsets.where((o) => o == 2940).length, bottomRequestsBefore);
        expect(find.byKey(const ValueKey<String>('ev_wall_card_gated_2999')), findsOneWidget);
      },
    );

    testWidgets(
      'normal downward scroll prefetches next page while current page is cached',
      (tester) async {
        const viewport = Size(1440, 900);
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final data = _GatedWallData(total: 600);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final shell = EvShellController(initial: EvWallDestination(_defaultQuery('prefetch'), title: '预取片库'));
        final scrollController = ScrollController();
        addTearDown(() async {
          scrollController.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery('prefetch'), title: '预取片库',
          scrollController: scrollController, size: viewport,
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('ev_wall_card_gated_0')), findsOneWidget);

        // Scroll slowly within cached page 0 (well before page 1 enters cacheExtent):
        // page 1 (offset 60) must be prefetched ahead.
        scrollController.jumpTo(200);
        await tester.pumpAndSettle();
        expect(data.requestedOffsets, contains(60));
      },
    );

    testWidgets(
      'R5 wall geometry: desktop 1728x945 aligns header midline, first row at 106.4pt, stride 351pt, row 3 at ~808pt; big 1920x1080 shows 5 columns and over half of row 2',
      (tester) async {
        // 1. Desktop 1728x945
        const deskViewport = Size(1728, 945);
        tester.view.physicalSize = deskViewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final data = _HugeFakeWallData(total: 60);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final shell = EvShellController(
          initial: const EvHomeDestination(),
          zones: const [ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 60, unit: '部')],
        )..openWall(_defaultQuery('huge'), title: '电影');
        addTearDown(() async {
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery('huge'), title: '电影', size: deskViewport,
        ));
        await tester.pumpAndSettle();

        final backRect = tester.getRect(find.byKey(const Key('ev_topbar_back')));
        final titleRect = tester.getRect(find.byKey(const Key('ev_wall_title')));
        final sortRect = tester.getRect(find.byKey(const Key('ev_wall_sort_button')));
        final searchRect = tester.getRect(find.byKey(const Key('ev_topbar_search')));
        expect(titleRect.left, closeTo(155.4, 1.0));
        expect(titleRect.center.dy, closeTo(backRect.center.dy, 2.0));
        expect(sortRect.center.dy, closeTo(backRect.center.dy, 1.0));
        expect(sortRect.center.dy, closeTo(searchRect.center.dy, 1.0));

        final row0Card = tester.getRect(find.byKey(const ValueKey<String>('ev_wall_card_huge_0')));
        final row1Card = tester.getRect(find.byKey(const ValueKey<String>('ev_wall_card_huge_7')));
        final row2Card = tester.getRect(find.byKey(const ValueKey<String>('ev_wall_card_huge_14')));
        expect(row0Card.left, closeTo(91.54, 1.0));
        expect(backRect.left, closeTo(row0Card.left, 0.5));
        expect(row0Card.top, closeTo(106.44, 1.5));
        expect(row1Card.top - row0Card.top, closeTo(351.0, 2.0));
        expect(row2Card.top, closeTo(808.4, 3.0));
        expect(row2Card.top, lessThan(deskViewport.height));

        // 2. Big screen 1920x1080
        const bigViewport = Size(1920, 1080);
        tester.view.physicalSize = bigViewport;
        final bigPrefs = _FakePreferences(const LocalPreferences(uiSize: UiSizePreference.big));
        final bigShell = EvShellController(
          initial: const EvHomeDestination(),
          zones: const [ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 60, unit: '部')],
        )..openWall(_defaultQuery('huge'), title: '电影');
        addTearDown(() async {
          bigShell.dispose();
          await bigPrefs.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: bigShell, prefs: bigPrefs, accounts: accounts,
          initialQuery: _defaultQuery('huge'), title: '电影', size: bigViewport,
        ));
        await tester.pumpAndSettle();

        final bigSortRect = tester.getRect(find.byKey(const Key('ev_wall_sort_button')));
        final bigSearchRect = tester.getRect(find.byKey(const Key('ev_topbar_search')));
        expect(bigSortRect.center.dy, closeTo(bigSearchRect.center.dy, 1.5));

        final bigRow0 = tester.getRect(find.byKey(const ValueKey<String>('ev_wall_card_huge_0')));
        final bigRow1 = tester.getRect(find.byKey(const ValueKey<String>('ev_wall_card_huge_5')));
        expect(bigRow0.left, closeTo(180.94, 1.5));
        expect(bigRow0.top, closeTo(180.94, 2.0));
        expect(bigRow1.left, closeTo(bigRow0.left, 1.0));
        expect(bigViewport.height - bigRow1.top, greaterThan(bigRow1.height / 2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'R5 wall card subtitles show only year by default, only ★ score when sorted by score, and nothing for collections',
      (tester) async {
        const viewport = Size(1440, 900);
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final data = _FakeWallData(entries: [
          _WallEntry(
            initial: 'A',
            card: _movieCard(id: 'm1', title: '阿凡达', year: 2009, score: 8.8, genres: const ['科幻', '动作']),
          ),
          _WallEntry(
            initial: 'B',
            card: MediaCard(
              id: 'c1',
              kind: MediaKind.collection,
              libraryId: 'box',
              title: '星际系列',
              year: 2014,
              childCount: 5,
              genres: const ['科幻'],
              art: CardArtwork(poster: ArtworkPlan(fallbackTitle: '星际系列')),
            ),
          ),
        ]);
        final prefs = _FakePreferences();
        final accounts = _FakeAccounts();
        final shell = EvShellController(
          initial: EvWallDestination(_defaultQuery('movie'), title: '电影'),
        );
        addTearDown(() async {
          shell.dispose();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_hostWall(
          data: data, shell: shell, prefs: prefs, accounts: accounts,
          initialQuery: _defaultQuery('movie'), title: '电影', size: viewport,
        ));
        await tester.pumpAndSettle();

        // Title sort: movie shows only year ('2009'), no genre; collection shows no subtitle ('5 部' omitted).
        final movieCard = find.byKey(const ValueKey<String>('ev_wall_card_m1'));
        final collCard = find.byKey(const ValueKey<String>('ev_wall_card_c1'));
        expect(find.descendant(of: movieCard, matching: find.text('2009')), findsOneWidget);
        expect(find.descendant(of: movieCard, matching: find.textContaining('科幻')), findsNothing);
        expect(find.descendant(of: collCard, matching: find.text('5 部')), findsNothing);
        expect(find.descendant(of: collCard, matching: find.text('2014')), findsNothing);

        // Switch sort to WallSort.score -> movie shows only '★ 8.8', without year.
        await tester.tap(find.byKey(const Key('ev_wall_sort_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_wall_sort_option_score')));
        await tester.pumpAndSettle();
        expect(find.descendant(of: movieCard, matching: find.text('★ 8.8')), findsOneWidget);
        expect(find.descendant(of: movieCard, matching: find.textContaining('2009')), findsNothing);
        expect(find.descendant(of: collCard, matching: find.text('5 部')), findsNothing);
      },
    );
  });
}

class _GatedWallData implements EmbyViewData {
  _GatedWallData({required this.total});
  final int total;
  bool holdRequests = false;
  final List<int> requestedOffsets = [];
  final List<Completer<void>> _gates = [];

  void completeAll() {
    final pending = List<Completer<void>>.from(_gates);
    _gates.clear();
    for (final g in pending) {
      if (!g.isCompleted) g.complete();
    }
  }

  @override
  Future<List<ZoneTile>> zones() async => [
    ZoneTile(id: 'gated', name: '可控片库', iconKey: 'nav_movie', colorSlot: 1, total: total, unit: '部'),
  ];

  @override
  Future<WallListing> openWall(WallQuery query) async => _GatedListing(this, total);

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets(
    sorts: [FacetOption(value: WallSort.title, label: '标题')],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GatedListing implements WallListing {
  _GatedListing(this._owner, int total) : info = WallInfo(total: total, letterOffsets: const {'A': 0, 'Z': 2940});
  final _GatedWallData _owner;
  @override
  final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    _owner.requestedOffsets.add(offset);
    if (_owner.holdRequests) {
      final gate = Completer<void>();
      _owner._gates.add(gate);
      await gate.future;
    }
    final end = math.min(info.total, offset + limit);
    return Page<MediaCard>(
      items: [for (var i = offset; i < end; i++) _movieCard(id: 'gated_$i', title: '可控影片 #$i')],
      total: info.total,
      nextOffset: end < info.total ? end : null,
    );
  }
}

class _FlakyWallData implements EmbyViewData {
  _FlakyWallData({required this.total});
  final int total;
  bool failFacetsOnce = true;
  final Set<int> failOffsetsOnce = {0};
  int _inFlight = 0;
  int maxInFlight = 0;
  WallQuery? lastQuery;

  @override
  Future<List<ZoneTile>> zones() async => [
    ZoneTile(id: 'flaky', name: '弹性片库', iconKey: 'nav_movie', colorSlot: 1, total: total, unit: '部'),
  ];

  @override
  Future<WallListing> openWall(WallQuery query) async {
    lastQuery = query;
    return _FlakyListing(this, total);
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async {
    if (failFacetsOnce) {
      failFacetsOnce = false;
      throw const EmbyViewFailure('筛选项超时', retryable: true);
    }
    return const WallFacets(
      sorts: [FacetOption(value: WallSort.title, label: '标题'), FacetOption(value: WallSort.score, label: '评分')],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FlakyListing implements WallListing {
  _FlakyListing(this._owner, int total) : info = WallInfo(total: total, letterOffsets: const {'A': 0, 'Z': 540});
  final _FlakyWallData _owner;
  @override
  final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    _owner._inFlight++;
    if (_owner._inFlight > _owner.maxInFlight) _owner.maxInFlight = _owner._inFlight;
    try {
      await Future<void>.delayed(Duration.zero);
      if (_owner.failOffsetsOnce.remove(offset)) {
        throw const EmbyViewFailure('分页加载失败', retryable: true);
      }
      final end = math.min(info.total, offset + limit);
      return Page<MediaCard>(
        items: [for (var i = offset; i < end; i++) _movieCard(id: 'flaky_$i', title: '弹性影片 #$i')],
        total: info.total,
        nextOffset: end < info.total ? end : null,
      );
    } finally {
      _owner._inFlight--;
    }
  }
}
