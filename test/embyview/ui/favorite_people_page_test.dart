import 'package:flutter/services.dart';
import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart' show buildStageFourTestShell;
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/person/ev_person_page.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

import '../phone/shared_test_helpers.dart';

const _favorites = (
  scope: WallScope.favorites(),
  sort: WallSort.title,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

class _Listing implements WallListing {
  _Listing(this.items)
    : info = WallInfo(
        total: items.length,
        letterOffsets: items.isEmpty ? const {} : {'A': 0, 'M': items.length ~/ 2},
      );
  final List<MediaCard> items;
  @override
  final WallInfo info;
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async => Page(
    items: items.skip(offset).take(limit).toList(),
    total: items.length,
  );
}

class _Data extends FakeData implements FavoritePeopleSource {
  _Data({required int people, int titles = 60})
    : credits = [
        for (var i = 0; i < people; i++) PersonCredit(id: 'p$i', name: '名字$i·很长的姓氏', role: ''),
      ],
      titles = [
        for (var i = 0; i < titles; i++) MediaCard(id: 'm$i', kind: MediaKind.movie, title: '影片 $i', year: 2020),
      ];
  List<PersonCredit> credits;
  final List<MediaCard> titles;
  bool failPeople = false, failFacets = false, failFavorite = false, personFavorite = false;
  int peopleReads = 0;

  @override
  Future<List<PersonCredit>> favoritePeople() async {
    peopleReads++;
    if (failPeople) throw const EmbyViewFailure('收藏的人物加载失败，请重试');
    return credits;
  }

  @override
  Future<WallListing> openWall(WallQuery query) async => _Listing(titles);

  @override
  Future<WallFacets> wallFacets(WallQuery query) async {
    if (failFacets) throw const EmbyViewFailure('无法连接媒体服务器，请重试');
    return const WallFacets(
      sorts: [FacetOption(value: WallSort.title, label: '标题'), FacetOption(value: WallSort.year, label: '年份')],
      watched: [FacetOption(value: WatchFilter.unplayed, label: '未看', count: 3)],
    );
  }

  @override
  Future<PersonDetail> person(String personId, {String? name, String? roleHint, MediaCard? sourceItem}) async =>
      PersonDetail(id: personId, name: name ?? '诺兰', favorite: personFavorite);

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    if (failFavorite) throw const EmbyViewFailure('无法连接媒体服务器，请重试');
    personFavorite = favorite;
  }
}

class _Playback extends Fake implements EmbyViewPlayback {
  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
}

class _Immersion extends FakeImmersion {
  @override
  ImmersionSnapshot get snapshot => const ImmersionSnapshot();
  @override
  Stream<ImmersionSnapshot> get changes => const Stream.empty();
  @override
  Widget videoSurface({Key? key}) => const SizedBox.shrink();
  @override
  Future<void> showMutedVideo(PreviewRef? video) async {}
  @override
  Future<void> playTheme(PreviewRef? song) async {}
  @override
  Future<void> setThemeMuted(bool muted) async {}
}

void main() {
  late EvShellController shell;
  late List<(String, String?)> opened;
  // Not disposed: the page listens to it until the test tears the tree down.
  late ValueNotifier<bool> visible;

  Future<void> pump(WidgetTester tester, _Data data, {bool big = false, Widget? page}) async {
    final size = big ? const Size(1920, 1080) : const Size(1440, 900);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    opened = [];
    visible = ValueNotifier(true);
    shell = EvShellController(onOpenPerson: (id, {name, roleHint, sourceItem}) => opened.add((id, name)))
      ..openWall(_favorites, title: '收藏');
    final prefs = FakePreferences(LocalPreferences(uiSize: big ? UiSizePreference.big : UiSizePreference.desk));
    final accounts = FakeAccounts();
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
    });
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF09090B),
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(settings: settings, pageBuilder: (ctx, _, _) => builder(ctx)),
        builder: (_, child) => MediaQuery(
          data: MediaQueryData(size: size),
          child: EvThemeScope(preferences: prefs, child: child!),
        ),
        home: EvShell(
          services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's', data: data),
          controller: shell,
          configureWindow: false,
          enableStageMotion: false,
          wallBuilder: (_, query, title) => ValueListenableBuilder(
            valueListenable: visible,
            builder: (_, on, child) => TickerMode(enabled: on, child: child!),
            child: page ?? EvWallPage(initialQuery: query, title: title),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder person(int i) => find.byKey(Key('ev_favorite_person_p$i'));
  bool focusIn(WidgetTester tester, Finder finder) {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        find.ancestor(of: find.byElementPredicate((e) => e == focused), matching: finder).evaluate().isNotEmpty;
  }

  for (final big in [false, true]) {
    final name = big ? '电视' : 'Mac';
    testWidgets('$name：头像排在工具条和海报之间，停在内容区右边缘内，点开进人物页', (tester) async {
      await pump(tester, _Data(people: 30), big: big);
      final row = tester.getRect(find.byType(EvFavoritePeopleRow));
      final header = tester.getRect(find.byKey(const Key('ev_wall_sticky_header')));
      final grid = tester.getRect(find.byKey(const ValueKey('ev_wall_card_m0')));
      final scale = EvScale.of(tester.element(find.byType(EvFavoritePeopleRow)));
      expect(row.top, greaterThanOrEqualTo(header.bottom));
      expect(grid.top, greaterThanOrEqualTo(row.bottom - 0.5));
      expect(row.right, closeTo(scale.size.width - scale.gutter, 0.5));
      expect(find.text('名字0·'), findsOneWidget);
      expect(find.text('很长的姓氏'), findsWidgets);

      await tester.tap(person(1));
      expect(opened, [('p1', '名字1·很长的姓氏')]);
    });

    testWidgets('$name：有头像排时字母跳转仍对准目标那一行', (tester) async {
      await pump(tester, _Data(people: 3, titles: 200), big: big);
      await tester.tap(find.byKey(const Key('ev_alpha_letter_M')));
      await tester.pumpAndSettle();
      final header = tester.getRect(find.byKey(const Key('ev_wall_sticky_header')));
      final target = tester.getRect(find.byKey(const ValueKey('ev_wall_card_m100')));
      expect(target.top, greaterThanOrEqualTo(header.bottom));
      expect(target.top, lessThan(header.bottom + target.height * 0.5));
    });
  }

  testWidgets('加筛选后头像排收起，一个人都没有时不出现', (tester) async {
    await pump(tester, _Data(people: 2));
    expect(find.byType(EvFavoritePeopleRow), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_wall_filter_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('未看').last);
    await tester.pumpAndSettle();
    expect(find.byType(EvFavoritePeopleRow), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, _Data(people: 0));
    expect(find.byType(EvFavoritePeopleRow), findsNothing);
  });

  testWidgets('只收藏了人：头像在，下方只说还没有收藏影片', (tester) async {
    await pump(tester, _Data(people: 2, titles: 0));
    expect(person(0), findsOneWidget);
    expect(find.text('还没有收藏影片'), findsOneWidget);
    expect(find.text('片库里暂时还没有内容'), findsNothing);
  });

  testWidgets('人物读取失败：错误条重试后出现头像，影片不受影响', (tester) async {
    final data = _Data(people: 2)..failPeople = true;
    await pump(tester, data);
    expect(find.byKey(const Key('ev_wall_error_banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('ev_wall_card_m0')), findsOneWidget);
    data.failPeople = false;
    await tester.tap(find.byKey(const Key('ev_wall_error_banner_retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_wall_error_banner')), findsNothing);
    expect(person(0), findsOneWidget);
  });

  for (final big in [false, true]) {
    testWidgets('错误条不压住头像，重试顺带更新人物（${big ? '大屏' : '桌面'}）', (tester) async {
      final data = _Data(people: 2)..failFacets = true;
      await pump(tester, data, big: big);
      final banner = find.byKey(const Key('ev_wall_error_banner'));
      final pushed = tester.getTopLeft(person(0)).dy;
      expect(tester.getBottomLeft(banner).dy, lessThan(pushed));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('ev_wall_card_m0'))).dy,
        greaterThan(tester.getBottomLeft(find.byType(EvFavoritePeopleRow)).dy - 0.5),
      );
      data
        ..failFacets = false
        ..credits = [...data.credits, const PersonCredit(id: 'p2', name: '新收藏的人', role: '')];
      await tester.tap(find.byKey(const Key('ev_wall_error_banner_retry')));
      await tester.pumpAndSettle();
      expect(banner, findsNothing);
      expect(tester.getTopLeft(person(0)).dy, lessThan(pushed));
      expect(person(2), findsOneWidget);
    });
  }

  testWidgets('电视遥控：海报按上到头像，左右移动自动滚动，确认键打开', (tester) async {
    await pump(tester, _Data(people: 30), big: true);
    final card = find.byKey(const ValueKey('ev_wall_card_m0'));
    Focus.of(tester.element(find.descendant(of: card, matching: find.byType(MouseRegion)).first)).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(focusIn(tester, find.byType(EvFavoritePeopleRow)), isTrue);

    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    expect(focusIn(tester, find.byType(EvFavoritePeopleRow)), isTrue);
    final row = tester.getRect(find.byType(EvFavoritePeopleRow));
    final focused = FocusManager.instance.primaryFocus!.rect;
    expect(focused.left, greaterThanOrEqualTo(row.left));
    expect(focused.right, lessThanOrEqualTo(row.right - EvScale.of(tester.element(find.byType(EvFavoritePeopleRow))).rem(3) + 1));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened.single.$1, isNot('p0'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focusIn(tester, find.byType(EvCard)), isTrue);
  });

  testWidgets('从人物页回来：取消收藏的人消失，焦点落到旁边的人；全部取消后焦点回工具条', (tester) async {
    final data = _Data(people: 3);
    await pump(tester, data, big: true);
    Focus.of(tester.element(find.descendant(of: person(1), matching: find.byType(MouseRegion)).first)).requestFocus();
    await tester.pumpAndSettle();

    visible.value = false;
    await tester.pumpAndSettle();
    data.credits = [data.credits[0], data.credits[2]];
    visible.value = true;
    await tester.pumpAndSettle();
    expect(data.peopleReads, 2);
    expect(person(1), findsNothing);
    expect(focusIn(tester, person(2)), isTrue);

    visible.value = false;
    await tester.pumpAndSettle();
    data.credits = [];
    visible.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(EvFavoritePeopleRow), findsNothing);
    expect(focusIn(tester, find.byKey(const Key('ev_wall_sort_button'))), isTrue);
  });

  for (final big in [false, true]) {
    testWidgets('${big ? '电视' : 'Mac'}人物页：红心在名字后面居中，点一下收藏，失败恢复并提示', (tester) async {
      final data = _Data(people: 0);
      await pump(tester, data, big: big, page: const EvPersonPage(personId: 'p1', personName: '克里斯托弗·诺兰'));
      final heart = find.byKey(const Key('ev_person_favorite'));
      final title = tester.getRect(find.byKey(const Key('ev_person_name')));
      expect(tester.getRect(heart).left, greaterThan(title.right));
      expect(tester.getRect(heart).center.dy, closeTo(title.center.dy, 1));
      bool on() => tester.widget<EvToggleIconButton>(heart).value;
      expect(on(), isFalse);

      await tester.tap(heart);
      await tester.pumpAndSettle();
      expect(on(), isTrue);
      expect(data.personFavorite, isTrue);

      data.failFavorite = true;
      await tester.tap(heart);
      await tester.pumpAndSettle();
      expect(on(), isTrue);
      expect(find.text('取消收藏失败：无法连接媒体服务器，请重试'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(find.byKey(const Key('ev_person_action_error')), findsNothing);
    });
  }

  testWidgets('已收藏的红心选中时还是红的，没收藏的跟着选中色走', (tester) async {
    Future<Color?> heart(bool value) async {
      await pump(
        tester,
        _Data(people: 0),
        big: true,
        page: Center(child: EvToggleIconButton.favorite(value: value, previewFocused: true)),
      );
      return tester.widget<EvHeartGlyph>(find.byType(EvHeartGlyph)).color;
    }

    expect(await heart(true), EvToggleIconButton.favoriteActiveColor);
    expect(await heart(false), isNot(EvToggleIconButton.favoriteActiveColor));
  });

  testWidgets('整个应用里走一遍：头像 → 人物页取消收藏 → 返回，头像排少一人、焦点在旁边', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final data = _Data(people: 3)..personFavorite = true;
    final prefs = FakePreferences(const LocalPreferences(uiSize: UiSizePreference.big));
    final accounts = FakeAccounts();
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
    });
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: buildStageFourTestShell(
          services: EmbyViewServices(
            preferences: prefs,
            accounts: accounts,
            sessionId: 'walk',
            data: data,
            playback: _Playback(),
            immersion: _Immersion(),
          ),
          initialDestination: const EvWallDestination(_favorites, title: '收藏'),
        ),
      ),
    );
    await settle();
    Focus.of(tester.element(find.descendant(of: person(1), matching: find.byType(MouseRegion)).first)).requestFocus();
    await settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(find.byKey(const Key('ev_person_page')), findsOneWidget);
    expect(find.text('名字1·很长的姓氏'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_person_favorite')));
    await settle();
    expect(data.personFavorite, isFalse);
    data.credits = [data.credits[0], data.credits[2]];

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle();
    expect(find.byKey(const Key('ev_person_page')), findsNothing);
    expect(person(0), findsOneWidget);
    expect(person(1), findsNothing);
    expect(focusIn(tester, person(2)), isTrue);
  });
}
