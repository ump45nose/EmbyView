import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import '../tv/tv_test_helpers.dart';

class _NavV3FakeData extends FakeTvData {
  _NavV3FakeData(this.zoneList);

  final List<ZoneTile> zoneList;

  @override
  Future<List<ZoneTile>> zones() async => zoneList;

  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) async =>
      HomeData(
        zones: zoneList,
        recentMovies: const HomeShelf(
          id: 'movies',
          title: '电影',
          items: [
            MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传'),
          ],
        ),
      );

  @override
  Future<ZoneData> zone(String zoneId) async {
    final z = zoneList.firstWhere(
      (e) => e.id == zoneId,
      orElse: () => zoneList.first,
    );
    return ZoneData(
      zone: z,
      all: (
        scope: ZoneWallScope(z.id),
        sort: WallSort.title,
        sortOrder: WallSortOrder.ascending,
        watched: WatchFilter.all,
        genreId: null,
        years: null,
        technology: null,
      ),
      latest: const HomeShelf(
        id: 'latest',
        title: '最近添加',
        items: [
          MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传'),
        ],
      ),
    );
  }
}

const _sampleZones = [
  ZoneTile(
    id: 'z_anime',
    name: '番剧',
    iconKey: 'nav_anime',
    colorSlot: 0,
    total: 12,
    unit: '部',
  ),
  ZoneTile(
    id: 'z_movie',
    name: '电影',
    iconKey: 'nav_movie',
    colorSlot: 1,
    total: 40,
    unit: '部',
  ),
  ZoneTile(
    id: 'z_tv',
    name: '剧集',
    iconKey: 'nav_tv',
    colorSlot: 2,
    total: 18,
    unit: '部',
  ),
  ZoneTile(
    id: 'z_doc',
    name: '纪录片',
    iconKey: 'nav_doc',
    colorSlot: 3,
    total: 6,
    unit: '部',
  ),
];

Widget _wrapHost(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(390, 844)),
    child: child,
  ),
);

EmbyViewServices _makeServices() {
  final prefs = FakeTvPreferences();
  final accounts = FakeTvAccounts(
    initial: const AccountSnapshot(
      phase: AccountPhase.signedIn,
      current: AccountProfile(id: 'u1', displayName: 'sfw', serverId: 's1'),
      serverName: '家里的 Emby',
      sessionId: 'nav_v3_sess',
    ),
  );
  return EmbyViewServices(
    sessionId: 'nav_v3_sess',
    accounts: accounts,
    preferences: prefs,
    data: _NavV3FakeData(_sampleZones),
  );
}

void main() {
  setUp(() {
    PhoneTabBarModeStore.resetForTest(PhoneTabBarMode.iconAndText);
  });

  testWidgets('W1.1 顶栏、底栏（首页+前3分区+下载）、分区默认进全部、抽屉列出全部分区', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final services = _makeServices();
    await tester.pumpWidget(_wrapHost(EvPhoneHost(services: services)));
    await tester.pumpAndSettle();

    // 1. Home top bar: drawer + 「首页｜收藏」 + search + avatar
    expect(find.byKey(const Key('ev_phone_topbar')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_top_drawer')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_top_seg_home')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_top_seg_fav')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_top_search')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_top_avatar')), findsOneWidget);

    // 2. Bottom tab bar: Home + top 3 zones + Downloads (4th zone omitted, no library/search)
    expect(find.byKey(const Key('ev_phone_tab_home')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_tab_z_anime')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_tab_z_movie')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_tab_z_tv')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_tab_z_doc')), findsNothing);
    expect(find.byKey(const Key('ev_phone_tab_downloads')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_tab_library')), findsNothing);
    expect(find.byKey(const Key('ev_phone_tab_search')), findsNothing);

    // 3. Tapping a zone defaults to 「全部」 wall, switcher becomes 「主页｜全部」
    await tester.tap(find.byKey(const Key('ev_phone_tab_z_movie')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_top_seg_zone')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_top_seg_wall')), findsOneWidget);

    // Switching to 「主页」 opens PhoneZoneView
    await tester.tap(find.byKey(const Key('ev_phone_top_seg_zone')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_zone_page_z_movie')), findsOneWidget);

    // 4. Drawer opens via top-left button and shows all 4 zones + Home + Fav + Downloads
    await tester.tap(find.byKey(const Key('ev_phone_top_drawer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_drawer')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_drawer_item_home')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_drawer_item_fav')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_drawer_item_z_doc')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_drawer_item_downloads')), findsOneWidget);

    // Selecting 4th zone from drawer closes drawer and opens its wall
    await tester.tap(find.byKey(const Key('ev_phone_drawer_item_z_doc')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_drawer')), findsNothing);
    expect(find.byKey(const Key('ev_phone_top_seg_wall')), findsOneWidget);

    // 5. Pushed secondary pages (Search, Settings, Vocab) hide top bar and bottom bar
    await tester.tap(find.byKey(const Key('ev_phone_top_search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_topbar')), findsNothing);
    expect(find.byKey(const Key('ev_phone_tabbar')), findsNothing);
    expect(find.byKey(const Key('ev_phone_search_back')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_phone_search_back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_topbar')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_tabbar')), findsOneWidget);

    // Avatar opens Settings ("我的") with 生词本, 切换用户, 退出登录 and no top/bottom bar
    await tester.tap(find.byKey(const Key('ev_phone_top_avatar')));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSettingsPage), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_topbar')), findsNothing);
    expect(find.byKey(const Key('ev_phone_tabbar')), findsNothing);
    expect(find.byKey(const Key('ev_phone_settings_vocab')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_settings_switch_user')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_settings_logout')), findsOneWidget);

    // Open Appearance -> switch bottom tab mode to 「文字」, return and verify
    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_look')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文字'));
    await tester.pumpAndSettle();
    expect(PhoneTabBarModeStore.current, PhoneTabBarMode.text);
  });

  testWidgets('W1.1 底栏三种模式与下载中进度环 / 文字模式底线', (tester) async {
    const tabs = [
      PhoneNavTabItem(id: PhoneNavIds.home, label: '首页', icon: EvIcons.navHome),
      PhoneNavTabItem(id: PhoneNavIds.downloads, label: '下载', icon: EvIcons.download),
    ];

    // 1. iconAndText mode: ring + label
    await tester.pumpWidget(
      _wrapHost(
        const EvThemeScope(
          themeMode: ThemeMode.cinema,
          child: PhoneTabBar(
            tabs: tabs,
            activeTabId: PhoneNavIds.home,
            mode: PhoneTabBarMode.iconAndText,
            downloadProgress: 0.46,
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('ev_phone_tab_download_ring')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_tab_download_line')), findsNothing);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('下载'), findsOneWidget);

    // 2. icon mode: ring only, no label
    await tester.pumpWidget(
      _wrapHost(
        const EvThemeScope(
          themeMode: ThemeMode.paper,
          child: PhoneTabBar(
            tabs: tabs,
            activeTabId: PhoneNavIds.home,
            mode: PhoneTabBarMode.icon,
            downloadProgress: 0.46,
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('ev_phone_tab_download_ring')), findsOneWidget);
    expect(find.text('首页'), findsNothing);

    // 3. text mode: label + underline progress bar, no ring
    await tester.pumpWidget(
      _wrapHost(
        const EvThemeScope(
          themeMode: ThemeMode.cinema,
          child: PhoneTabBar(
            tabs: tabs,
            activeTabId: PhoneNavIds.home,
            mode: PhoneTabBarMode.text,
            downloadProgress: 0.46,
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('ev_phone_tab_download_ring')), findsNothing);
    expect(find.byKey(const Key('ev_phone_tab_download_line')), findsOneWidget);
    expect(find.text('下载'), findsOneWidget);
  });
}
