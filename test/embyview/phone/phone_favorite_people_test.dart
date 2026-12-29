import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/phone/person/phone_person_view.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_page.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_view.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import 'shared_test_helpers.dart';

class _Listing implements WallListing {
  _Listing(this.total)
    : info = WallInfo(total: total, letterOffsets: total == 0 ? const {} : const {'A': 0, 'M': 45});
  final int total;
  @override
  final WallInfo info;
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async => Page(
    items: [
      for (var i = offset; i < total && i < offset + limit; i++)
        MediaCard(id: 'm$i', kind: MediaKind.movie, title: '影片$i'),
    ],
    total: total,
  );
}

class _Data extends FakeData implements FavoritePeopleSource {
  _Data({this.total = 90, int count = 12})
    : credits = [for (var i = 0; i < count; i++) PersonCredit(id: 'p$i', name: '名$i·姓氏', role: '')];
  final int total;
  List<PersonCredit> credits;
  bool failPeople = false, failFavorite = false;
  final favorites = <(String, bool)>[];

  @override
  Future<List<PersonCredit>> favoritePeople() async {
    if (failPeople) throw const EmbyViewFailure('收藏的人物加载失败，请重试');
    return credits;
  }

  @override
  Future<WallListing> openWall(WallQuery query) async => _Listing(total);
  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();
  @override
  Future<PersonDetail> person(String personId, {String? name, String? roleHint, MediaCard? sourceItem}) async =>
      PersonDetail(id: personId, name: name ?? '', birthPlace: '洛杉矶');
  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    if (failFavorite) throw const EmbyViewFailure('断网');
    favorites.add((itemId, favorite));
  }
}

void main() {
  EmbyViewServices services(_Data data) => EmbyViewServices(
    sessionId: 'phone_people',
    accounts: FakeAccounts(),
    data: data,
    preferences: FakePreferences(),
    immersion: FakeImmersion(),
  );

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), padding: EdgeInsets.only(top: 47)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            // The theme picks the size class of the machine running the test.
            child: EvScaleScope(sizeClass: EvSizeClass.phone, child: child),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final opened = <String>[];
  Widget wall(_Data data) => PhoneWallView(
    services: services(data),
    initialQuery: const (
      scope: WallScope.favorites(),
      sort: WallSort.title,
      sortOrder: WallSortOrder.ascending,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    ),
    title: '收藏',
    iconKey: 'heart',
    onOpenPerson: (p) => opened.add(p.id),
  );
  setUp(opened.clear);

  testWidgets('收藏页：头像排随页面滚动、不压字母条，点开进人物页', (tester) async {
    await pump(tester, wall(_Data()));
    final row = tester.getRect(find.byType(EvFavoritePeopleRow));
    expect(row.left, 0);
    expect(row.right, lessThanOrEqualTo(390 - 34));
    expect(tester.getRect(find.text('影片0').last).top, greaterThan(row.bottom));
    expect(tester.getSize(find.byKey(const Key('ev_favorite_person_p0'))).height, greaterThanOrEqualTo(44));

    await tester.tap(find.byKey(const Key('ev_favorite_person_p0')));
    expect(opened, ['p0']);

    // Sideways scrolling is the row's own business.
    await tester.drag(find.byType(EvFavoritePeopleRow), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<PhoneWallPage>(find.byType(PhoneWallPage)).state.activeLetter, 'A');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(EvFavoritePeopleRow, skipOffstage: false)).top, lessThan(row.top));
  });

  testWidgets('收藏页：字母跳转算上头像排的高度', (tester) async {
    await pump(tester, wall(_Data()));
    final firstRowTop =
        tester.getRect(find.text('影片0').last).top - tester.getRect(find.byType(EvFavoritePeopleRow)).height;
    await tester.tap(find.text('M').last);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('影片45').last).top, closeTo(firstRowTop, 1));
    expect(tester.widget<PhoneWallPage>(find.byType(PhoneWallPage)).state.activeLetter, 'M');
  });

  testWidgets('收藏页：只有人没有影片；没有人时不出现；读取失败可重试', (tester) async {
    await pump(tester, wall(_Data(total: 0, count: 2)));
    expect(find.byType(EvFavoritePeopleRow), findsOneWidget);
    expect(find.text('还没有收藏影片'), findsOneWidget);
    expect(find.text('片库里还没有可显示的条目'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, wall(_Data(count: 0)));
    expect(find.byType(EvFavoritePeopleRow), findsNothing);

    await tester.pumpWidget(const SizedBox());
    final data = _Data()..failPeople = true;
    await pump(tester, wall(data));
    expect(find.byKey(const Key('ev_phone_wall_people_error')), findsOneWidget);
    data.failPeople = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_wall_people_error')), findsNothing);
    expect(find.byType(EvFavoritePeopleRow), findsOneWidget);
  });

  testWidgets('人物页：名字、资料和红心与头像底对齐，收藏失败恢复并提示', (tester) async {
    final data = _Data();
    await pump(tester, PhonePersonView(services: services(data), personId: 'p1', name: '莱昂纳多·迪卡普里奥'));
    final heart = find.byKey(const Key('ev_phone_person_favorite'));
    final portrait = tester.getRect(find.byKey(const Key('ev_phone_person_portrait')));
    expect(find.text('莱昂纳多·\n迪卡普里奥'), findsOneWidget);
    expect(tester.getSize(heart), const Size(44, 44));
    expect(tester.getRect(heart).bottom, closeTo(portrait.bottom, 1));
    expect(tester.getRect(heart).left, closeTo(portrait.right + 16, 1));

    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(data.favorites, [('p1', true)]);
    expect(tester.widget<EvToggleIconButton>(heart).value, isTrue);

    data.failFavorite = true;
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(tester.widget<EvToggleIconButton>(heart).value, isTrue);
    expect(find.text('取消收藏失败：断网'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('取消收藏失败：断网'), findsNothing);
  });
}
