// dart format width=120
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArt implements ArtworkRef {
  _FakeArt(this.id)
    : cacheKey = 'r4_wall_$id',
      image = MemoryImage(_kPngBytes);
  @override
  final String id, cacheKey;
  @override
  final ImageProvider<Object> image;
  @override
  double? get aspectRatio => 2 / 3;
  @override
  int? get width => 600;
  @override
  int? get height => 900;
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
}

MediaCard _movieCard(int index) {
  final art = _FakeArt('m$index');
  return MediaCard(
    id: 'm$index',
    kind: MediaKind.movie,
    libraryId: 'movie',
    title: '电影 $index',
    year: 2024,
    score: 8.5,
    genres: const ['科幻'],
    duration: const Duration(minutes: 110),
    overview: '海报墙返回保留位置测试剧情。',
    art: CardArtwork(
      poster: ArtworkPlan(layers: [ArtworkLayer(source: art)]),
      landscape: ArtworkPlan(layers: [ArtworkLayer(source: art)]),
      stage: ArtworkPlan(layers: [ArtworkLayer(source: art)]),
      backdrops: [art],
    ),
  );
}

class _WallListing implements WallListing {
  _WallListing(this.items) : info = WallInfo(total: items.length);
  final List<MediaCard> items;
  @override
  final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    if (offset >= items.length) return Page(items: const [], total: items.length);
    final end = (offset + limit).clamp(0, items.length);
    return Page(
      items: items.sublist(offset, end),
      total: items.length,
      nextOffset: end < items.length ? end : null,
    );
  }
}

class _WallReturnData extends Fake implements EmbyViewData {
  _WallReturnData() : items = List.generate(120, _movieCard);

  final List<MediaCard> items;
  static const _zone = ZoneTile(
    id: 'movie',
    name: '电影',
    iconKey: 'nav_movie',
    colorSlot: 0,
    kind: ZoneKind.movies,
    total: 120,
    unit: '部',
  );

  @override
  Future<List<ZoneTile>> zones() async => const [_zone];

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => HomeData(
    zones: const [_zone],
    recentMovies: HomeShelf(id: 'movie', title: '电影', items: items.take(6).toList(), total: items.length),
  );

  @override
  Future<WallListing> openWall(WallQuery query) async => _WallListing(items);

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();

  @override
  Future<MediaDetail> detail(String itemId) async {
    final card = items.firstWhere((c) => c.id == itemId, orElse: () => items.first);
    return MediaDetail(card: card);
  }

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => [
    items.firstWhere((c) => c.id != itemId, orElse: () => items.last),
  ];

  @override
  Future<List<PersonCredit>> people(String itemId) async => const [];

  @override
  Future<MediaQuality?> quality(String itemId) async => null;

  @override
  Future<List<ChapterMark>> chapters(String itemId, {String? mediaSourceId}) async => const [];

  @override
  Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();

  @override
  Future<List<SafeEpisodeStill>> safeEpisodeStills(String seriesId) async => const [];

  @override
  Future<ZoneRailInfo> zoneRail(String zoneId, {bool refresh = false}) async =>
      ZoneRailInfo(genres: const [], addedLast7Days: 0);

  @override
  Future<Map<String, ZoneRailInfo>> zoneRails(Iterable<String> zoneIds) async => const {};
}

class _FakeAccounts extends Fake implements EmbyViewAccounts {
  final _changes = StreamController<AccountSnapshot>.broadcast();
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast();

  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'alice', displayName: 'Alice'),
    profiles: [AccountProfile(id: 'alice', displayName: 'Alice')],
    sessionId: 'r4-wall-sess',
  );

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;

  void dispose() {
    _changes.close();
    _notices.close();
  }
}

class _FakePrefs extends Fake implements EmbyViewPreferences {
  _FakePrefs(this._current);
  final LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  void dispose() => _changes.close();
}

class _FakePlayback extends Fake implements EmbyViewPlayback {
  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
}

class _FakeImmersion implements ImmersionPlayback {
  final _changes = StreamController<ImmersionSnapshot>.broadcast();
  @override
  ImmersionSnapshot get snapshot => const ImmersionSnapshot();
  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) => const SizedBox.shrink();
  @override
  Future<void> showMutedVideo(PreviewRef? video) async {}
  @override
  Future<void> playTheme(PreviewRef? song) async {}
  @override
  Future<void> setThemeMuted(bool muted) async {}
  @override
  Future<void> stop() async {}
  void dispose() => _changes.close();
}

Future<void> _verifyWallReturnPreservesScrollAndFocus(
  WidgetTester tester, {
  required Size viewport,
  required UiSizePreference uiSize,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final accounts = _FakeAccounts();
  final prefs = _FakePrefs(LocalPreferences(uiSize: uiSize, onboardingDismissed: true));
  final immersion = _FakeImmersion();
  final data = _WallReturnData();
  addTearDown(() {
    accounts.dispose();
    prefs.dispose();
    immersion.dispose();
  });

  final services = EmbyViewServices(
    sessionId: 'r4-wall-sess',
    accounts: accounts,
    data: data,
    playback: _FakePlayback(),
    preferences: prefs,
    immersion: immersion,
  );

  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: viewport, disableAnimations: true),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (ctx) => embyViewRegistration.stageThreeHome!(ctx, services),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  // Push a stacked wall (_S4Wall), matching "Detail -> More / Genre -> Wall".
  final scope = EvScope.of(tester.element(find.byType(EvShell)));
  scope.shell.openWall(
    const (
      scope: GenreWallScope('g_scifi'),
      sort: WallSort.title,
      sortOrder: WallSortOrder.ascending,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    ),
    title: '科幻',
  );
  await tester.pumpAndSettle();
  expect(find.byType(EvWallPage), findsOneWidget);

  // Scroll the wall down to the 3rd screen (~2.2 viewports).
  final wallScrollableFinder = find.descendant(
    of: find.byType(EvWallPage),
    matching: find.byType(Scrollable),
  );
  final wallScrollable = tester.state<ScrollableState>(wallScrollableFinder.first);
  final targetOffset = (viewport.height * 2.1).clamp(
    600.0,
    wallScrollable.position.maxScrollExtent,
  );
  wallScrollable.position.jumpTo(targetOffset);
  await tester.pumpAndSettle();
  final offsetBefore = wallScrollable.position.pixels;
  expect(offsetBefore, greaterThan(500.0));

  // Find a visible poster card in the middle of the 3rd screen, focus it, and open its detail.
  final visibleCardFinder = find.descendant(
    of: find.byType(EvWallPage),
    matching: find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('ev_wall_card_'),
    ),
  );
  final cardCount = visibleCardFinder.evaluate().length;
  expect(cardCount, greaterThan(0));
  final midCardFinder = visibleCardFinder.at(cardCount ~/ 2);
  final cardKey = tester.widget(midCardFinder).key! as ValueKey<String>;
  final cardFocus = Focus.of(
    tester.element(
      find.descendant(of: find.byKey(cardKey), matching: find.byType(Text)).first,
    ),
  );
  cardFocus.requestFocus();
  await tester.pump();
  expect(cardFocus.hasPrimaryFocus, isTrue);

  // Enter detail 1 via Enter key (preserves savedFocus on the wall card).
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(find.byType(EvDetailPage), findsOneWidget);

  // Push a second detail (similar recommendation).
  final detailState = tester.widget<EvDetailPage>(find.byType(EvDetailPage));
  detailState.onOpenItem?.call('m99');
  await tester.pumpAndSettle();
  expect(find.byType(EvDetailPage), findsOneWidget);
  expect(tester.widget<EvDetailPage>(find.byType(EvDetailPage)).itemId, 'm99');

  // Return twice: detail 2 -> detail 1 -> wall.
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  expect(find.byType(EvDetailPage), findsOneWidget);

  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  expect(find.byType(EvDetailPage), findsNothing);
  expect(find.byType(EvWallPage), findsOneWidget);

  // Scroll offset and original card focus must both be preserved.
  final wallScrollableAfter = tester.state<ScrollableState>(wallScrollableFinder.first);
  expect(wallScrollableAfter.position.pixels, closeTo(offsetBefore, 1.0));
  expect(cardFocus.hasFocus, isTrue);
}

void main() {
  testWidgets('regular size: returning from wall -> detail -> similar -> back x2 preserves scroll offset and poster focus', (tester) async {
    await _verifyWallReturnPreservesScrollAndFocus(
      tester,
      viewport: const Size(1440, 900),
      uiSize: UiSizePreference.desk,
    );
  });

  testWidgets('big (TV) size: returning from wall -> detail -> similar -> back x2 preserves scroll offset and poster focus', (tester) async {
    await _verifyWallReturnPreservesScrollAndFocus(
      tester,
      viewport: const Size(1920, 1080),
      uiSize: UiSizePreference.big,
    );
  });
}
