import 'dart:async';

import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_view.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_view.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_view.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_view.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import 'shared_test_helpers.dart';

ZoneTile _zone(String id, String name, String icon) => ZoneTile(
  id: id,
  name: name,
  iconKey: icon,
  colorSlot: 0,
  total: 90,
  unit: '部',
);

final _zones = [
  _zone('z_anime', '番剧', 'nav_anime'),
  _zone('z_movie', '电影', 'nav_movie'),
  _zone('z_tv', '剧集', 'nav_tv'),
];

final WallQuery _allMovies = (
  scope: const WallScope.zone('z_movie'),
  sort: WallSort.title,
  sortOrder: WallSortOrder.ascending,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

class _Listing implements WallListing {
  _Listing(this.items) : info = WallInfo(total: items.length);
  final List<MediaCard> items;
  @override
  final WallInfo info;
  @override
  Future<Page<MediaCard>> page({
    required int offset,
    required int limit,
  }) async => Page(
    items: items.skip(offset).take(limit).toList(),
    total: items.length,
  );
}

class _Data extends FakeData {
  final openWallCalls = <WallScope>[];
  int homeCalls = 0;
  final zoneCalls = <String>[];

  /// Holds back wall answers, as a slow server would.
  Completer<void>? wallGate;
  String titlePrefix = '影片';

  @override
  Future<List<ZoneTile>> zones() async => _zones;

  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) async {
    homeCalls++;
    return HomeData(
      zones: _zones,
      recentMovies: const HomeShelf(
        id: 'movies',
        title: '电影',
        items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '首页影片')],
      ),
    );
  }

  @override
  Future<ZoneData> zone(String id) async {
    zoneCalls.add(id);
    return ZoneData(
      zone: _zones.firstWhere((z) => z.id == id),
      all: (
        scope: WallScope.zone(id),
        sort: WallSort.title,
        sortOrder: WallSortOrder.ascending,
        watched: WatchFilter.all,
        genreId: null,
        years: null,
        technology: null,
      ),
    );
  }

  @override
  Future<WallListing> openWall(WallQuery query) async {
    openWallCalls.add(query.scope);
    await wallGate?.future;
    return _Listing([
      for (var i = 0; i < 90; i++)
        MediaCard(id: 'w$i', kind: MediaKind.movie, title: '$titlePrefix $i'),
    ]);
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();
}

EmbyViewServices _services(
  _Data data, {
  String session = 's',
}) => EmbyViewServices(
  sessionId: session,
  accounts: FakeAccounts(
    initial: AccountSnapshot(
      phase: AccountPhase.signedIn,
      current: const AccountProfile(id: 'u1', displayName: 'sfw', serverId: 's1'),
      serverName: '家里的 Emby',
      sessionId: session,
    ),
  ),
  preferences: FakePreferences(),
  data: data,
);

Widget _wrap(Widget child, {bool disableAnimations = false}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      disableAnimations: disableAnimations,
    ),
    child: child,
  ),
);

Future<void> _phoneSize(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<_Data> _pumpHost(WidgetTester tester) async {
  await _phoneSize(tester);
  final data = _Data();
  await tester.pumpWidget(_wrap(EvPhoneHost(services: _services(data))));
  await tester.pumpAndSettle();
  return data;
}

Finder _tab(String id) => find.byKey(Key('ev_phone_tab_$id'));

bool _tabSelected(WidgetTester tester, String id) => tester
    .widgetList<Semantics>(
      find.ancestor(of: _tab(id), matching: find.byType(Semantics)),
    )
    .any((s) => s.properties.selected ?? false);

ScrollableState _wallScroll(WidgetTester tester) => tester
    .stateList<ScrollableState>(
      find.descendant(
        of: find.byType(PhoneWallView),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axis == Axis.vertical,
        ),
      ),
    )
    .first;

void main() {
  group('侧栏左滑关闭', () {
    const scrim = Key('ev_phone_drawer_scrim');
    const drawer = Key('ev_phone_drawer');

    Future<List<String>> pumpDrawer(
      WidgetTester tester, {
      bool disableAnimations = false,
    }) async {
      await _phoneSize(tester);
      final events = <String>[];
      var open = true;
      await tester.pumpWidget(
        _wrap(
          disableAnimations: disableAnimations,
          EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: StatefulBuilder(
              builder: (context, setState) => Stack(
                children: [
                  PhoneZoneDrawer(
                    open: open,
                    activeId: PhoneNavIds.home,
                    items: const [
                      PhoneDrawerItem(
                        id: PhoneNavIds.home,
                        label: '首页',
                        icon: EvIcons.navHome,
                      ),
                    ],
                    onSelect: (id) => events.add('select $id'),
                    onDismiss: () {
                      events.add('dismiss');
                      setState(() => open = false);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return events;
    }

    double rowLeft(WidgetTester tester) => tester
        .getTopLeft(find.byKey(const Key('ev_phone_drawer_item_home')))
        .dx;

    testWidgets('在空白处左滑，侧栏跟着手指走，过半松手就关', (tester) async {
      final events = await pumpDrawer(tester);
      final start = rowLeft(tester);
      final gesture = await tester.startGesture(const Offset(350, 500));
      await gesture.moveBy(const Offset(-30, 0)); // 越过识别距离
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();
      final followed = start - rowLeft(tester);
      expect(followed, inInclusiveRange(95, 135));
      expect(events, isEmpty);

      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      expect(events, ['dismiss']);
      await tester.pumpAndSettle();
      expect(find.byKey(drawer), findsNothing);
    });

    testWidgets('在侧栏面板上左滑也能关，不会误选条目', (tester) async {
      final events = await pumpDrawer(tester);
      await tester.dragFrom(
        tester.getCenter(find.byKey(const Key('ev_phone_drawer_item_home'))),
        const Offset(-200, 0),
      );
      await tester.pumpAndSettle();
      expect(events, ['dismiss']);
      expect(find.byKey(drawer), findsNothing);
    });

    testWidgets('短促一甩就关；只拖一点点会弹回原位', (tester) async {
      final events = await pumpDrawer(tester);
      final start = rowLeft(tester);
      await tester.timedDragFrom(
        const Offset(350, 500),
        const Offset(-60, 0),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(events, isEmpty);
      expect(rowLeft(tester), moreOrLessEquals(start, epsilon: 0.5));

      await tester.flingFrom(
        const Offset(350, 500),
        const Offset(-60, 0),
        1200,
      );
      await tester.pumpAndSettle();
      expect(events, ['dismiss']);
      expect(find.byKey(drawer), findsNothing);
    });

    testWidgets('点空白处仍然能关；关闭系统动画时立即消失', (tester) async {
      final events = await pumpDrawer(tester, disableAnimations: true);
      await tester.tapAt(const Offset(350, 500));
      await tester.pump();
      expect(events, ['dismiss']);
      expect(find.byKey(scrim), findsNothing);
    });
  });

  group('底栏切换', () {
    testWidgets('点下去下一帧就高亮，新页面还没数据时也不等', (tester) async {
      final data = await _pumpHost(tester);
      data.wallGate = Completer<void>();
      await tester.tap(_tab('z_movie'));
      await tester.pump();
      expect(_tabSelected(tester, 'z_movie'), isTrue);
      expect(_tabSelected(tester, 'home'), isFalse);
      // 整个切换过程只有一条底栏。
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('ev_phone_tabbar')), findsOneWidget);
      data.wallGate!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('切换动画没走完也能接着点下一个', (tester) async {
      await _pumpHost(tester);
      await tester.tap(_tab('z_movie'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(_tab('z_tv'));
      await tester.pump();
      expect(_tabSelected(tester, 'z_tv'), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PhoneWallView>(find.byType(PhoneWallView)).title,
        '剧集',
      );
    });

    testWidgets('回到看过的页面：不重建、立即可见、滚动位置还在，内容随后静默更新', (tester) async {
      final data = await _pumpHost(tester);
      final homeState = tester.state(find.byType(PhoneHomeView));
      await tester.tap(_tab('z_movie'));
      await tester.pumpAndSettle();
      final wallState = tester.state(find.byType(PhoneWallView));
      _wallScroll(tester).position.jumpTo(600);
      await tester.pumpAndSettle();
      final opened = data.openWallCalls.length;

      await tester.tap(_tab('home'));
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(PhoneHomeView)), same(homeState));
      expect(find.byType(PhoneWallView), findsNothing, reason: '海报墙应藏在后台');
      expect(data.homeCalls, 1);

      data
        ..titlePrefix = '更新后'
        ..wallGate = Completer<void>();
      await tester.tap(_tab('z_movie'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pump();
      expect(tester.state(find.byType(PhoneWallView)), same(wallState));
      expect(_wallScroll(tester).position.pixels, 600);
      expect(find.textContaining('影片'), findsWidgets, reason: '刷新时旧内容仍在');
      expect(data.openWallCalls.length, opened + 1);

      data.wallGate!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('更新后'), findsWidgets);
      expect(_wallScroll(tester).position.pixels, 600);
    });

    testWidgets('打开筛选抽屉时底栏让开，关掉后回来', (tester) async {
      await _pumpHost(tester);
      await tester.tap(_tab('z_movie'));
      await tester.pumpAndSettle();
      final bar = find.byKey(const Key('ev_phone_tabbar'));
      expect(bar.hitTestable(), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_wall_sort_btn')));
      await tester.pumpAndSettle();
      expect(bar, findsNothing);

      await tester.tapAt(const Offset(195, 60));
      await tester.pumpAndSettle();
      expect(bar.hitTestable(), findsOneWidget);
    });

    testWidgets('下载页也留着；藏在后台时不抢返回键', (tester) async {
      await _pumpHost(tester);
      await tester.tap(_tab('downloads'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(PhoneDownloadsView));
      await tester.tap(_tab('z_movie'));
      await tester.pumpAndSettle();
      expect(
        EvMenuChannel.instance.dispatchAction(EvMenuAction.back),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(_tabSelected(tester, 'home'), isTrue);
      await tester.tap(_tab('downloads'));
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(PhoneDownloadsView)), same(state));
    });

    testWidgets('弹层开着时，返回键先收起弹层，页面和位置不动；再按才回首页', (tester) async {
      await _pumpHost(tester);
      await tester.tap(_tab('z_movie'));
      await tester.pumpAndSettle();
      _wallScroll(tester).position.jumpTo(600);
      await tester.pumpAndSettle();
      for (final kind in ['sort', 'filter']) {
        await tester.tap(find.byKey(Key('ev_phone_wall_${kind}_btn')));
        await tester.pumpAndSettle();
        final sheet = find.byKey(Key('ev_phone_wall_${kind}_sheet'));
        expect(sheet, findsOneWidget);
        // 应用统一入口和系统直接返回两条路都一样。
        if (kind == 'sort') {
          EvMenuChannel.instance.dispatchAction(EvMenuAction.back);
        } else {
          tester
              .widgetList<PopScope<Object?>>(
                find.byWidgetPredicate((w) => w is PopScope),
              )
              .first
              .onPopInvokedWithResult!(false, null);
        }
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(_tabSelected(tester, 'z_movie'), isTrue);
        expect(_wallScroll(tester).position.pixels, 600);
      }
      EvMenuChannel.instance.dispatchAction(EvMenuAction.back);
      await tester.pumpAndSettle();
      expect(_tabSelected(tester, 'home'), isTrue);
      await tester.dragFrom(const Offset(30, 420), const Offset(220, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_drawer')), findsOneWidget);
    });

    testWidgets('换账号后所有页面从头来过，底栏分区还在', (tester) async {
      final data = await _pumpHost(tester);
      final home = tester.state(find.byType(PhoneHomeView));
      await tester.tap(_tab('z_movie'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _wrap(EvPhoneHost(services: _services(data, session: 's2'))),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PhoneWallView, skipOffstage: false), findsNothing);
      expect(tester.state(find.byType(PhoneHomeView)), isNot(same(home)));
      expect(_tab('z_movie'), findsOneWidget);
    });

    testWidgets('分区首页再次露面时更新内容，别处改的收藏不会过期', (tester) async {
      final data = await _pumpHost(tester);
      await tester.tap(_tab('z_movie'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_top_seg_zone')));
      await tester.pumpAndSettle();
      expect(data.zoneCalls, ['z_movie']);
      await tester.tap(_tab('home'));
      await tester.pumpAndSettle();
      expect(data.zoneCalls, ['z_movie']);
      await tester.tap(_tab('z_movie'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_top_seg_zone')));
      await tester.pumpAndSettle();
      expect(data.zoneCalls, ['z_movie', 'z_movie']);
    });

    testWidgets('二级海报墙进详情再返回，页面和滚动位置都还在', (tester) async {
      await _pumpHost(tester);
      tester.widget<PhoneHomeView>(find.byType(PhoneHomeView)).onOpenWallQuery!(
        _allMovies,
        '最近加入',
        'nav_movie',
        '部',
      );
      await tester.pumpAndSettle();
      final wall = tester.state(find.byType(PhoneWallView));
      _wallScroll(tester).position.jumpTo(600);
      await tester.pumpAndSettle();

      tester.widget<PhoneWallView>(find.byType(PhoneWallView)).onOpenDetail!(
        'w1',
      );
      await tester.pumpAndSettle();
      expect(find.byType(PhoneWallView), findsNothing);
      tester.widget<PhoneDetailView>(find.byType(PhoneDetailView)).onBack!();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(PhoneWallView)), same(wall));
      expect(_wallScroll(tester).position.pixels, 600);
    });

    testWidgets('后台最多留 6 页，来回点不会越积越多', (tester) async {
      await _pumpHost(tester);
      for (final id in ['z_anime', 'z_movie', 'z_tv']) {
        await tester.tap(_tab(id));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_phone_top_seg_zone')));
        await tester.pumpAndSettle();
      }
      final kept = [
        ...find.byType(PhoneWallView, skipOffstage: false).evaluate(),
        ...find.byType(PhoneHomeView, skipOffstage: false).evaluate(),
      ];
      // 首页和最早的一面墙已被清掉（共 7 页里留最近 6 页）。
      expect(kept.length, 3);
      expect(find.byType(PhoneHomeView, skipOffstage: false), findsNothing);
    });
  });
}
