// dart format width=120
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_view.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_view.dart';

import 'shared_test_helpers.dart';

class _WallListing implements WallListing {
  _WallListing(this._items) : info = WallInfo(total: _items.length);
  final List<MediaCard> _items;
  @override
  final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    if (offset >= _items.length) return Page(items: const [], total: _items.length);
    final end = (offset + limit).clamp(0, _items.length);
    return Page(
      items: _items.sublist(offset, end),
      total: _items.length,
      nextOffset: end < _items.length ? end : null,
    );
  }
}

class _FakePlayback extends Fake implements EmbyViewPlayback {
  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
}

class _PhoneWallReturnData extends FakeData {
  _PhoneWallReturnData()
    : items = List.generate(
        90,
        (i) => MediaCard(
          id: 'pm_$i',
          kind: MediaKind.movie,
          libraryId: 'z_movie',
          title: '手机影片 $i',
          year: 2024,
          score: 8.6,
        ),
      );

  final List<MediaCard> items;
  static const _zone = ZoneTile(
    id: 'z_movie',
    name: '电影',
    iconKey: 'nav_movie',
    colorSlot: 0,
    kind: ZoneKind.movies,
    total: 90,
    unit: '部',
  );

  @override
  Future<List<ZoneTile>> zones() async => const [_zone];

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => HomeData(
    zones: const [_zone],
    recentMovies: HomeShelf(id: 'z_movie', title: '电影', items: items.take(6).toList(), total: items.length),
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
  Future<ZoneRailInfo> zoneRail(String zoneId, {bool refresh = false}) async =>
      ZoneRailInfo(genres: const [], addedLast7Days: 0);

  @override
  Future<Map<String, ZoneRailInfo>> zoneRails(Iterable<String> zoneIds) async => const {};
}

void main() {
  testWidgets('phone host: returning from zone wall -> detail -> similar -> back x2 preserves wall scroll offset', (tester) async {
    const viewport = Size(390, 844);
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final data = _PhoneWallReturnData();
    final services = EmbyViewServices(
      sessionId: 'phone_wall_return',
      accounts: FakeAccounts(),
      data: data,
      playback: _FakePlayback(),
      preferences: FakePreferences(),
      immersion: FakeImmersion(),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: viewport, disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvPhoneHost(
            services: services,
            initialRoute: '/embyview/wall?zone=z_movie',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PhoneWallView), findsOneWidget);

    // Scroll the phone wall down to the 3rd screen.
    final gridFinder = find.descendant(
      of: find.byType(PhoneWallView),
      matching: find.byType(CustomScrollView),
    );
    final gridScrollable = tester.state<ScrollableState>(
      find.descendant(of: gridFinder, matching: find.byType(Scrollable)).first,
    );
    final targetOffset = (viewport.height * 2.0).clamp(
      500.0,
      gridScrollable.position.maxScrollExtent,
    );
    gridScrollable.position.jumpTo(targetOffset);
    await tester.pumpAndSettle();
    final offsetBefore = gridScrollable.position.pixels;
    expect(offsetBefore, greaterThan(450.0));

    // Open a visible movie card from the 3rd screen into detail 1.
    final visibleTitle = find.descendant(
      of: gridFinder,
      matching: find.byWidgetPredicate((w) => w is Text && (w.data ?? '').startsWith('手机影片 ')),
    );
    expect(visibleTitle, findsWidgets);
    await tester.tap(visibleTitle.first);
    await tester.pumpAndSettle();
    expect(find.byType(PhoneDetailView), findsOneWidget);

    // Open similar recommendation (detail 2).
    final detail1 = tester.widget<PhoneDetailView>(find.byType(PhoneDetailView));
    detail1.onOpenDetail?.call('pm_88');
    await tester.pumpAndSettle();
    expect(tester.widget<PhoneDetailView>(find.byType(PhoneDetailView)).itemId, 'pm_88');

    // Back twice -> back to wall.
    await tester.tap(find.byKey(const Key('ev_phone_detail_back')));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneDetailView), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_phone_detail_back')));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneDetailView), findsNothing);
    expect(find.byType(PhoneWallView), findsOneWidget);

    // Wall scroll offset must remain unchanged.
    final gridScrollableAfter = tester.state<ScrollableState>(
      find.descendant(of: gridFinder, matching: find.byType(Scrollable)).first,
    );
    expect(gridScrollableAfter.position.pixels, closeTo(offsetBefore, 1.0));
  });
}
