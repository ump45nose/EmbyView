import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/di/providers.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart'
    show
        EmbyViewPhoneStartupHost,
        embyViewPhoneStartupHostListenable,
        isEmbyViewPhoneStartupHostActive,
        shouldSuppressLegacyBannersForEmbyView;
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/widgets/offline_banner.dart';
import 'package:server_core/server_core.dart' show ServerType;
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/logic/home/home_logic.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_view.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_mapping.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_view.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_motion.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import 'shared_test_helpers.dart';

Widget _wrapPhone(
  Widget child, {
  ThemeMode themeMode = ThemeMode.cinema,
  Size size = const Size(390, 844),
  EdgeInsets systemGestureInsets = EdgeInsets.zero,
  bool disableAnimations = false,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(
        size: size,
        systemGestureInsets: systemGestureInsets,
        disableAnimations: disableAnimations,
      ),
      child: EvScaleScope(
        sizeClass: EvSizeClass.phone,
        child: EvThemeScope(
          themeMode: themeMode,
          sizeClass: EvSizeClass.phone,
          child: child,
        ),
      ),
    ),
  );
}

class _StatefulProbe extends StatefulWidget {
  const _StatefulProbe({required this.label, required this.onInit});
  final String label;
  final VoidCallback onInit;

  @override
  State<_StatefulProbe> createState() => _StatefulProbeState();
}

class _StatefulProbeState extends State<_StatefulProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => Center(child: Text(widget.label));
}

class _R4WallListing implements WallListing {
  _R4WallListing(this.items);
  final List<MediaCard> items;

  @override
  WallInfo get info => WallInfo(total: items.length);

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    final slice = items.skip(offset).take(limit).toList(growable: false);
    return Page<MediaCard>(items: slice, total: items.length);
  }
}

class _R4FakeData extends FakeData {
  _R4FakeData({
    required this.zoneList,
    this.resumeItems = const [],
    this.homeCompleter,
    this.detailById = const {},
    this.wallError,
  });

  final List<ZoneTile> zoneList;
  final List<ResumeCard> resumeItems;
  final Completer<void>? homeCompleter;
  final Map<String, MediaDetail> detailById;
  final Object? wallError;

  @override
  Future<List<ZoneTile>> zones() async => zoneList;

  @override
  Future<WallListing> openWall(WallQuery query) async {
    if (wallError != null) throw wallError!;
    return _R4WallListing(const [
      MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传'),
      MediaCard(id: 'm2', kind: MediaKind.movie, title: '肖申克的救赎'),
    ]);
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async {
    if (wallError != null) throw wallError!;
    return const WallFacets(
      sorts: [
        FacetOption(value: WallSort.title, label: '片名'),
        FacetOption(value: WallSort.added, label: '最近添加'),
      ],
    );
  }

  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) async {
    if (homeCompleter != null) {
      await homeCompleter!.future;
    }
    return HomeData(
      zones: zoneList,
      continueWatching: resumeItems,
      recentMovies: const HomeShelf(
        id: 'movies',
        title: '电影 · 新加入',
        items: [
          MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传'),
          MediaCard(id: 'm2', kind: MediaKind.movie, title: '肖申克的救赎'),
          MediaCard(id: 'm3', kind: MediaKind.movie, title: '霸王别姬'),
          MediaCard(id: 'm4', kind: MediaKind.movie, title: '千与千寻'),
        ],
      ),
    );
  }

  @override
  Future<MediaDetail> detail(String id) async {
    final hit = detailById[id];
    if (hit != null) return hit;
    return MediaDetail(
      card: MediaCard(id: id, kind: MediaKind.movie, title: '测试影片 $id'),
    );
  }
}

class _FakeDownloadsLogic extends Fake
    with ChangeNotifier
    implements DownloadsLogic {
  DownloadResult result = DownloadResult.queued;

  @override
  bool get offline => false;

  @override
  List<PhoneDownloadedEntry> get active => const [];

  @override
  Future<DownloadResult> download(PlayTarget target) async => result;

  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) async =>
      DownloadResult.waitingWifi;

  @override
  PhoneDownloadedEntry? statusFor(String itemId) => null;
}

class _FakeNetworkMonitor implements PhoneNetworkMonitor {
  _FakeNetworkMonitor(this._kind);
  final PhoneNetworkKind _kind;
  final _ctrl = StreamController<PhoneNetworkKind>.broadcast();

  @override
  Future<PhoneNetworkKind> currentNetwork() async => _kind;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _ctrl.stream;

  void dispose() => _ctrl.close();
}

EmbyViewServices _makeServices(
  EmbyViewData data, {
  String sessionId = 'r4_test_session',
}) {
  return EmbyViewServices(
    sessionId: sessionId,
    accounts: FakeAccounts(
      initial: AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: const AccountProfile(id: 'u1', displayName: 'sfw', serverId: 's1'),
        serverName: '家里的 Emby',
        sessionId: sessionId,
      ),
    ),
    preferences: FakePreferences(),
    data: data,
  );
}

/// The fade applied to the page on top while [PhonePageTransition] animates.
Finder _topLayerOpacity() => find
    .descendant(
      of: find.byElementPredicate((e) {
        var isTop = false;
        e.visitAncestorElements((parent) {
          final stack = parent.widget;
          isTop =
              stack is Stack &&
              stack.children.length == 2 &&
              identical(stack.children.last, e.widget);
          return false;
        });
        return isTop;
      }),
      matching: find.byType(Opacity),
    )
    .first;

void main() {
  group('R4 W4.1 Item 1: PhonePageTransition never bleeds background', () {
    test('combined opacity is >= 1.0 on every sampled frame for push, pop, switchTab', () {
      for (final dir in PhoneRouteDirection.values) {
        for (var i = 0; i <= 100; i++) {
          final t = i / 100.0;
          final (:bottomOpacity, :topOpacity) =
              PhonePageTransition.layerOpacities(dir, t);
          final combined =
              bottomOpacity + topOpacity - bottomOpacity * topOpacity;
          if (dir == PhoneRouteDirection.switchTab) {
            // One page at a time, so nothing has to be blended.
            expect(bottomOpacity + topOpacity, 1.0);
          } else {
            expect(
              bottomOpacity,
              1.0,
              reason: '$dir at t=$t bottom layer must remain fully opaque',
            );
          }
          expect(
            combined,
            greaterThanOrEqualTo(1.0),
            reason: '$dir at t=$t combined opacity dipped below 1.0',
          );
        }
      }
    });

    testWidgets('push/pop/switchTab keep bottom layer opaque and never remount incoming on settle', (
      tester,
    ) async {
      Key routeKey = const ValueKey('home');
      var direction = PhoneRouteDirection.push;
      var label = '首页';
      var detailInitCount = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Column(
                children: [
                  Expanded(
                    child: PhonePageTransition(
                      routeKey: routeKey,
                      direction: direction,
                      child: label == '详情'
                          ? _StatefulProbe(
                              label: '详情',
                              onInit: () => detailInitCount++,
                            )
                          : Center(child: Text(label)),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('go_detail'),
                    onTap: () => setState(() {
                      direction = PhoneRouteDirection.push;
                      routeKey = const ValueKey('detail');
                      label = '详情';
                    }),
                    child: const Text('GoDetail'),
                  ),
                  GestureDetector(
                    key: const Key('go_tab'),
                    onTap: () => setState(() {
                      direction = PhoneRouteDirection.switchTab;
                      routeKey = const ValueKey('wall');
                      label = '片库';
                    }),
                    child: const Text('GoTab'),
                  ),
                  GestureDetector(
                    key: const Key('go_back'),
                    onTap: () => setState(() {
                      direction = PhoneRouteDirection.pop;
                      routeKey = const ValueKey('home');
                      label = '首页';
                    }),
                    child: const Text('GoBack'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      Future<void> verifyNoBleedDuringTransition(
        Key triggerKey,
        int totalMs, {
        bool swaps = false,
      }) async {
        await tester.tap(find.byKey(triggerKey));
        await tester.pump();
        for (var elapsed = 50; elapsed < totalMs; elapsed += 50) {
          await tester.pump(const Duration(milliseconds: 50));
          final stack = tester.widget<Stack>(
            find.descendant(
              of: find.byType(PhonePageTransition),
              matching: find.byType(Stack),
            ),
          );
          double opacityOf(int index) => tester
              .widget<Opacity>(
                find
                    .descendant(
                      of: find.byWidget(stack.children[index]),
                      matching: find.byType(Opacity),
                    )
                    .first,
              )
              .opacity;
          if (swaps) {
            // A tab switch shows the new page at once, under a clearing veil.
            expect(stack.children.length, 3);
            expect(opacityOf(0), 0.0);
            expect(opacityOf(1), 1.0);
          } else {
            expect(stack.children.length, 2);
            // The bottom page must stay fully opaque.
            expect(opacityOf(0), 1.0);
          }
        }
        await tester.pumpAndSettle();
      }

      await verifyNoBleedDuringTransition(const Key('go_detail'), 650);
      expect(detailInitCount, 1, reason: 'incoming page must not remount when transition ends');

      await verifyNoBleedDuringTransition(const Key('go_back'), 400);
      await verifyNoBleedDuringTransition(
        const Key('go_tab'),
        200,
        swaps: true,
      );
    });
  });

  group('R4 W4.1 Item 2: Hero poster wall swipe & continue watching switch', () {
    testWidgets('hero poster wall supports horizontal swipe and continue watching switches in-place without opening detail', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final continueList = [
        ResumeCard(
          card: const MediaCard(
            id: 'ep1',
            kind: MediaKind.episode,
            title: '第一集',
            seriesId: 's1',
            seriesName: '第五共和国',
            seasonNumber: 1,
            episodeNumber: 40,
            duration: Duration(minutes: 60),
          ),
          target: const PlayTarget(itemId: 'ep1', seriesId: 's1'),
          position: const Duration(minutes: 38),
          duration: const Duration(minutes: 60),
        ),
        ResumeCard(
          card: const MediaCard(
            id: 'm_hp',
            kind: MediaKind.movie,
            title: '哈利·波特与混血王子',
            duration: Duration(minutes: 153),
          ),
          target: const PlayTarget(itemId: 'm_hp'),
          position: const Duration(minutes: 40),
          duration: const Duration(minutes: 153),
        ),
        ResumeCard(
          card: const MediaCard(
            id: 'ep3',
            kind: MediaKind.episode,
            title: '第十二集',
            seriesId: 's3',
            seriesName: '物语系列',
            seasonNumber: 1,
            episodeNumber: 12,
            duration: Duration(minutes: 24),
          ),
          target: const PlayTarget(itemId: 'ep3', seriesId: 's3'),
          position: const Duration(minutes: 10),
          duration: const Duration(minutes: 24),
        ),
      ];

      final openedDetails = <String>[];
      final services = _makeServices(
        _R4FakeData(zoneList: const [], resumeItems: continueList),
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneHomeView(
            services: services,
            homeCache: HomeCache(),
            onOpenDetail: openedDetails.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially hero is 第五共和国.
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_title')),
          matching: find.text('第五共和国'),
        ),
        findsOneWidget,
      );

      // (a) Swipe left on hero poster wall -> switches to 哈利·波特与混血王子.
      await tester.drag(
        find.byKey(const Key('ev_phone_hero_pager')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_title')),
          matching: find.text('哈利·波特与混血王子'),
        ),
        findsOneWidget,
      );
      expect(openedDetails, isEmpty);

      // (b) Scroll down so the 74%-width continue-watching card sits clear of
      // the floating tab bar, then tap 物语系列 -> switches hero in-place, does
      // NOT open detail.
      await tester.drag(
        find.byKey(const Key('ev_phone_home_scroll')),
        const Offset(0, -260),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('物语系列').first);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_title')),
          matching: find.text('物语系列'),
        ),
        findsOneWidget,
      );
      expect(openedDetails, isEmpty);
    });
  });

  group('R4 W4.1 Item 3: Bottom tab bar excludes documentary, drawer keeps all', () {
    testWidgets('documentary zone is excluded from bottom tab bar even when in first 3 zones', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const zones = [
        ZoneTile(
          id: 'z_movie',
          name: '电影',
          iconKey: 'nav_movie',
          colorSlot: 0,
          total: 40,
          unit: '部',
        ),
        ZoneTile(
          id: 'z_doc',
          name: '纪录片',
          iconKey: 'nav_doc',
          colorSlot: 1,
          total: 8,
          unit: '部',
          kind: ZoneKind.documentaries,
        ),
        ZoneTile(
          id: 'z_tv',
          name: '剧集',
          iconKey: 'nav_tv',
          colorSlot: 2,
          total: 20,
          unit: '部',
        ),
        ZoneTile(
          id: 'z_anime',
          name: '番剧',
          iconKey: 'nav_anime',
          colorSlot: 3,
          total: 15,
          unit: '部',
        ),
      ];

      final services = _makeServices(_R4FakeData(zoneList: zones));
      await tester.pumpWidget(_wrapPhone(EvPhoneHost(services: services)));
      await tester.pumpAndSettle();

      // Bottom tab bar has Home + Movie + TV + Anime + Downloads (no Documentary).
      expect(find.byKey(const Key('ev_phone_tab_home')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_tab_z_movie')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_tab_z_tv')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_tab_z_anime')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_tab_z_doc')), findsNothing);
      expect(find.byKey(const Key('ev_phone_tab_downloads')), findsOneWidget);

      // Drawer still lists all 4 zones including Documentary.
      await tester.tap(find.byKey(const Key('ev_phone_top_drawer')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_drawer_item_z_doc')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_drawer_item_z_movie')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_drawer_item_z_tv')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_drawer_item_z_anime')), findsOneWidget);
    });
  });

  group('R4 W4.1 Item 4: Download added notice is clickable and jumps to Downloads', () {
    testWidgets('detail download action follows status even if the wording changes', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final downloads = _FakeDownloadsLogic();
      final net = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
      addTearDown(net.dispose);
      var openedDownloads = false;

      final services = _makeServices(
        _R4FakeData(
          zoneList: const [],
          detailById: {
            'm1': const MediaDetail(
              card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传'),
            ),
          },
        ),
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDetailView(
            services: services,
            itemId: 'm1',
            downloadsLogic: downloads,
            networkMonitor: net,
            onOpenDownloads: () => openedDownloads = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final download = find.byKey(const Key('ev_phone_detail_download'));
      await tester.tap(download);
      await tester.pump();
      expect(find.text('已加入下载'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_phone_notice_pill')));
      await tester.pump();
      expect(openedDownloads, isTrue);
      openedDownloads = false;

      downloads.result = const DownloadResult.failed('无法确认是否已加入下载');
      await tester.tap(download);
      await tester.pump();
      expect(find.text('无法确认是否已加入下载'), findsOneWidget);
      expect(find.text('去查看'), findsNothing);
      await tester.pump(const Duration(seconds: 3));

      downloads.result = const DownloadResult(
        DownloadResultStatus.waitingWifi,
        '等待无线网络',
      );
      await tester.tap(download);
      await tester.pump();
      expect(find.byKey(const Key('ev_phone_notice_pill')), findsOneWidget);
      expect(find.text('等待无线网络'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_notice_pill')));
      await tester.pump();
      expect(openedDownloads, isTrue);
    });

    testWidgets('tapping 「已加入下载」 notice on home hero jumps to Downloads', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final downloads = _FakeDownloadsLogic();
      var openedDownloads = false;
      final services = _makeServices(_R4FakeData(zoneList: const []));

      await tester.pumpWidget(
        _wrapPhone(
          PhoneHomeView(
            services: services,
            homeCache: HomeCache(),
            downloadsLogic: downloads,
            onOpenDownloads: () => openedDownloads = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('下载'));
      await tester.pump();
      expect(find.byKey(const Key('ev_phone_notice_pill')), findsOneWidget);
      expect(find.text('已加入下载'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_notice_pill')));
      await tester.pump();
      expect(openedDownloads, isTrue);
    });
  });

  group('R4 W4.1 Item 5: Cold-start launch splash transition', () {
    testWidgets('shows splash overlay on cold start and smoothly fades out once home loads', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final completer = Completer<void>();
      final services = _makeServices(
        _R4FakeData(zoneList: const [], homeCompleter: completer),
      );

      await tester.pumpWidget(_wrapPhone(EvPhoneHost(services: services)));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('ev_phone_launch_splash')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_splash_icon')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_splash_wordmark')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_splash_progress')), findsOneWidget);

      completer.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_phone_launch_splash')), findsNothing);
      expect(find.byKey(const Key('ev_phone_topbar')), findsOneWidget);
    });
  });

  group('R4 W4.1 Item 6: Right swipe opens drawer only when leftmost or non-horizontal', () {
    testWidgets('opens drawer when horizontal list is at leftmost edge, blocks when scrolled right, and respects left system edge', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final hCtrl = ScrollController();
      addTearDown(hCtrl.dispose);
      var drawerOpenCount = 0;

      await tester.pumpWidget(
        _wrapPhone(
          systemGestureInsets: const EdgeInsets.only(left: 24),
          PhoneDrawerSwipeDetector(
            enabled: true,
            onOpenDrawer: () => drawerOpenCount++,
            child: Column(
              children: [
                SizedBox(
                  height: 120,
                  child: ListView.builder(
                    key: const Key('h_list'),
                    controller: hCtrl,
                    scrollDirection: Axis.horizontal,
                    itemCount: 10,
                    itemBuilder: (_, i) => SizedBox(
                      width: 120,
                      child: Center(child: Text('Card $i')),
                    ),
                  ),
                ),
                const Expanded(
                  child: ColoredBox(
                    key: Key('static_area'),
                    color: Color(0xFF111111),
                    child: SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // 1. Left system edge swipe (starts at x=10 < 28) -> must NOT open drawer.
      await tester.dragFrom(const Offset(10, 400), const Offset(140, 0));
      await tester.pump();
      expect(drawerOpenCount, 0);

      // 2. Non-horizontal static area right swipe (x=80 -> 200) -> opens drawer.
      await tester.dragFrom(const Offset(80, 400), const Offset(120, 0));
      await tester.pump();
      expect(drawerOpenCount, 1);

      // 3. Horizontal list at leftmost edge (offset == 0) right swipe -> opens drawer.
      expect(hCtrl.offset, 0.0);
      await tester.dragFrom(const Offset(80, 60), const Offset(120, 0));
      await tester.pump();
      expect(drawerOpenCount, 2);

      // 4. Scroll horizontal list right (offset = 200), then swipe right -> scrolls list, must NOT open drawer.
      hCtrl.jumpTo(200);
      await tester.pump();
      await tester.dragFrom(const Offset(80, 60), const Offset(120, 0));
      await tester.pump();
      expect(drawerOpenCount, 2);
      expect(hCtrl.offset, lessThan(200));
    });
  });

  group('R4 W4.1 R1: Readiness-gated transition & detail seedCard', () {
    testWidgets('waitForReady holds incoming at opacity 0 until markReady, then fades in immediately', (
      tester,
    ) async {
      Key routeKey = const ValueKey('home');
      var label = '首页';
      BuildContext? incomingCtx;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Column(
                children: [
                  Expanded(
                    child: PhonePageTransition(
                      routeKey: routeKey,
                      direction: PhoneRouteDirection.push,
                      waitForReady: true,
                      readyTimeout: const Duration(milliseconds: 300),
                      child: Builder(
                        builder: (ctx) {
                          if (label == '详情') incomingCtx = ctx;
                          return Center(child: Text(label));
                        },
                      ),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('push_detail'),
                    onTap: () => setState(() {
                      routeKey = const ValueKey('detail');
                      label = '详情';
                    }),
                    child: const Text('Push'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      await tester.tap(find.byKey(const Key('push_detail')));
      await tester.pump();
      // After 150ms without markReady, incoming must STILL be held at opacity 0.
      await tester.pump(const Duration(milliseconds: 150));
      final heldOpacity = tester.widget<Opacity>(
        _topLayerOpacity(),
      );
      expect(heldOpacity.opacity, 0.0);

      // Signal ready -> transition begins immediately.
      PhoneRouteReadyScope.markReady(incomingCtx!);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      final activeOpacity = tester.widget<Opacity>(
        _topLayerOpacity(),
      );
      expect(activeOpacity.opacity, greaterThan(0.0));

      await tester.pumpAndSettle();
      expect(find.text('详情'), findsOneWidget);
      expect(find.text('首页'), findsNothing);
    });

    testWidgets('waitForReady automatically starts fade-in after readyTimeout if page never reports ready', (
      tester,
    ) async {
      Key routeKey = const ValueKey('home');
      var label = '首页';

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Column(
                children: [
                  Expanded(
                    child: PhonePageTransition(
                      routeKey: routeKey,
                      direction: PhoneRouteDirection.push,
                      waitForReady: true,
                      readyTimeout: const Duration(milliseconds: 300),
                      child: Center(child: Text(label)),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('push_slow'),
                    onTap: () => setState(() {
                      routeKey = const ValueKey('slow');
                      label = '慢页面';
                    }),
                    child: const Text('Push'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      await tester.tap(find.byKey(const Key('push_slow')));
      await tester.pump();
      // At 200ms (< 300ms timeout): still held at opacity 0.
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<Opacity>(
              _topLayerOpacity(),
            )
            .opacity,
        0.0,
      );

      // Past 300ms timeout + 180ms animation: fading in normally.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 180));
      expect(
        tester
            .widget<Opacity>(
              _topLayerOpacity(),
            )
            .opacity,
        greaterThan(0.0),
      );

      await tester.pumpAndSettle();
      expect(find.text('慢页面'), findsOneWidget);
      expect(find.text('首页'), findsNothing);
    });

    testWidgets('PhoneDetailView with seedCard renders content immediately without skeleton while detail loads', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final detailCompleter = Completer<MediaDetail>();
      final data = _SlowDetailFakeData(detailCompleter);
      final services = _makeServices(data);
      const seed = MediaCard(
        id: 'm_seed',
        kind: MediaKind.movie,
        title: '第五共和国',
        year: 2005,
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDetailView(
            services: services,
            itemId: 'm_seed',
            seedCard: seed,
          ),
        ),
      );
      await tester.pump();

      // Seed title is already rendered on frame 0 while network detail is still pending.
      expect(find.text('第五共和国'), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_detail_play')), findsOneWidget);

      detailCompleter.complete(const MediaDetail(card: seed));
      await tester.pumpAndSettle();
    });
  });

  _registerR2Tests();
}

class _SlowDetailFakeData extends FakeData {
  _SlowDetailFakeData(this.completer);
  final Completer<MediaDetail> completer;

  @override
  Future<MediaDetail> detail(String id) => completer.future;
}

final Uint8List _k1x1Png = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

/// An ImageProvider whose decoding never completes until [completer] finishes,
/// used to test hero precache hold + timeout fallback thumbnail rendering.
class _PendingImageProvider extends ImageProvider<_PendingImageProvider> {
  _PendingImageProvider(this.completer);
  final Completer<ui.Codec> completer;

  @override
  Future<_PendingImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_PendingImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    _PendingImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: completer.future, scale: 1.0);
}

void _registerR2Tests() {
  group('R4 W4.1 R2: Hero precache + thumbnail fallback & splash circle morph', () {
    testWidgets('hero switch holds for precache up to 300ms then falls back to cached thumbnail without blank frame', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fastImg = MemoryImage(_k1x1Png);
      final thumbImg = MemoryImage(_k1x1Png);
      final pendingCodec = Completer<ui.Codec>();
      final slowBackdrop = _PendingImageProvider(pendingCodec);

      final heroes = [
        PhoneHomeHero(
          card: const MediaCard(id: 'h1', kind: MediaKind.movie, title: '第一部'),
          title: '第一部',
          backdrop: fastImg,
          fallbackThumb: thumbImg,
        ),
        PhoneHomeHero(
          card: const MediaCard(id: 'h2', kind: MediaKind.movie, title: '第二部'),
          title: '第二部',
          backdrop: slowBackdrop,
          fallbackThumb: thumbImg,
        ),
      ];

      var selected = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Stack(
                children: [
                  PhoneHomePage(
                    state: PhoneHomeState(
                      hero: heroes[selected],
                      heroes: heroes,
                      selectedHeroIndex: selected,
                    ),
                    heroPrecacheTimeout: const Duration(milliseconds: 300),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    child: GestureDetector(
                      key: const Key('switch_to_h2'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => selected = 1),
                      child: const SizedBox(width: 40, height: 40),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Trigger switch to slow-loading Hero #2.
      await tester.tap(find.byKey(const Key('switch_to_h2')));
      await tester.pump();

      // At 150ms (< 300ms timeout): still holding on Hero #1 while precaching.
      await tester.pump(const Duration(milliseconds: 150));
      final backdropBeforeTimeout = tester.widget<PhonePosterBackdrop>(
        find.byType(PhonePosterBackdrop),
      );
      expect(backdropBeforeTimeout.image, fastImg);

      // Past 300ms timeout: switches to Hero #2 with fallbackThumb backing the slide.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      final backdropAfterTimeout = tester.widget<PhonePosterBackdrop>(
        find.byType(PhonePosterBackdrop),
      );
      expect(backdropAfterTimeout.image, slowBackdrop);
      expect(backdropAfterTimeout.fallbackImage, thumbImg);
      // Both outgoing & incoming slide edge-to-edge with zero gap.
      await tester.pump(const Duration(milliseconds: 100));
      final outSlide = tester.widget<Transform>(
        find.byKey(const Key('ev_phone_poster_slide_out')),
      );
      final inSlide = tester.widget<Transform>(
        find.byKey(const Key('ev_phone_poster_slide_in')),
      );
      final outDx = outSlide.transform.getTranslation().x;
      final inDx = inSlide.transform.getTranslation().x;
      expect((inDx - outDx).roundToDouble(), 390.0);
    });

    testWidgets('PhoneLaunchSplashOverlay starts as 160dp circle matching system splash then morphs to squircle', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline();
      addTearDown(PhoneLaunchSplashOverlay.clearStartupTimeline);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              PhoneLaunchSplashOverlay(visible: true, animateEntrance: true),
            ],
          ),
        ),
      );

      // Frame 0: 192dp perfect circle (radius 96).
      final clip0 = tester.widget<ClipRRect>(
        find.byKey(const Key('ev_phone_splash_icon_clip')),
      );
      expect(clip0.borderRadius, BorderRadius.circular(96.0));

      // After ~30 real frames (~960ms): morphed smoothly to rounded-square (radius 26).
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(milliseconds: 32));
      }
      final clipEnd = tester.widget<ClipRRect>(
        find.byKey(const Key('ev_phone_splash_icon_clip')),
      );
      expect(clipEnd.borderRadius, BorderRadius.circular(26.0));
    });
  });

  _registerW41cTests();
}

class _MutableHomeFakeData extends FakeData {
  _MutableHomeFakeData({
    required this.zoneList,
    required this.resumeItems,
  });

  List<ZoneTile> zoneList;
  List<ResumeCard> resumeItems;
  final List<(String, bool)> favoriteCalls = [];

  @override
  Future<List<ZoneTile>> zones() async => zoneList;

  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) async {
    return HomeData(
      zones: zoneList,
      continueWatching: resumeItems,
    );
  }

  @override
  Future<ZoneData> zone(String zoneId) async {
    final z = zoneList.firstWhere((e) => e.id == zoneId, orElse: () => zoneList.first);
    return ZoneData(
      zone: z,
      continueWatching: resumeItems,
      all: (
        scope: WallScope.zone(z.id),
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
  Future<void> setFavorite(String itemId, bool favorite) async {
    favoriteCalls.add((itemId, favorite));
  }
}

class _FixedArtworkRef implements ArtworkRef {
  const _FixedArtworkRef(this.id, this.provider);
  @override
  final String id;
  final ImageProvider<Object> provider;
  @override
  String get cacheKey => id;
  @override
  ImageProvider<Object> get image => provider;
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => provider;
  @override
  double? get aspectRatio => 2 / 3;
  @override
  int? get width => 400;
  @override
  int? get height => 600;
}

void _registerW41cTests() {
  group('R4 W4.1c: Logic acceptance fixes (Items 1-7)', () {
    testWidgets('1. Detail actions stay disabled while seedCard is shown before detail arrives', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final detailCompleter = Completer<MediaDetail>();
      final data = _SlowDetailFakeData(detailCompleter);
      final services = _makeServices(data);
      final downloads = _FakeDownloadsLogic();
      final net = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
      addTearDown(net.dispose);

      final playedTargets = <PlayTarget>[];
      const seed = MediaCard(
        id: 'm_seed',
        kind: MediaKind.movie,
        title: '种子卡片电影',
        year: 2024,
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDetailView(
            services: services,
            itemId: 'm_seed',
            seedCard: seed,
            downloadsLogic: downloads,
            networkMonitor: net,
            onPlayTarget: (target, {art}) async => playedTargets.add(target),
          ),
        ),
      );
      await tester.pump();

      // Seed card renders immediately, but play/download/fav/watched must be disabled.
      expect(find.text('种子卡片电影'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_phone_detail_play')));
      await tester.tap(find.byKey(const Key('ev_phone_detail_download')));
      await tester.tap(find.byKey(const Key('ev_phone_detail_fav')));
      await tester.tap(find.byKey(const Key('ev_phone_detail_watched')));
      await tester.pump();

      expect(playedTargets, isEmpty);
      expect(find.byKey(const Key('ev_phone_notice_pill')), findsNothing);

      // Once detail arrives with full resume & version info, play uses complete PlayTarget.
      detailCompleter.complete(
        const MediaDetail(
          card: seed,
          resume: ResumeCard(
            card: seed,
            target: PlayTarget(
              itemId: 'm_seed',
              startAt: Duration(minutes: 18),
              mediaSourceId: 'v_4k',
            ),
            position: Duration(minutes: 18),
            duration: Duration(minutes: 120),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_phone_detail_play')));
      await tester.pump();
      expect(playedTargets, hasLength(1));
      expect(playedTargets.single.startAt, const Duration(minutes: 18));
      expect(playedTargets.single.mediaSourceId, 'v_4k');
    });

    testWidgets('2. During hero precache wait, play & favorite act on the visible hero, not the pending one', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fastImg = MemoryImage(_k1x1Png);
      final pendingCodec = Completer<ui.Codec>();
      final slowImg = _PendingImageProvider(pendingCodec);

      final cardA = MediaCard(
        id: 'm_a',
        kind: MediaKind.movie,
        title: '影片A',
        art: CardArtwork(
          poster: ArtworkPlan(layers: [ArtworkLayer(source: _FixedArtworkRef('a', fastImg))]),
        ),
      );
      final cardB = MediaCard(
        id: 'm_b',
        kind: MediaKind.movie,
        title: '影片B',
        art: CardArtwork(
          poster: ArtworkPlan(layers: [ArtworkLayer(source: _FixedArtworkRef('b', slowImg))]),
        ),
      );
      final resumes = [
        ResumeCard(
          card: cardA,
          target: const PlayTarget(itemId: 'm_a'),
          position: const Duration(minutes: 5),
          duration: const Duration(minutes: 100),
        ),
        ResumeCard(
          card: cardB,
          target: const PlayTarget(itemId: 'm_b'),
          position: const Duration(minutes: 10),
          duration: const Duration(minutes: 100),
        ),
      ];

      final data = _MutableHomeFakeData(zoneList: const [], resumeItems: resumes);
      final services = _makeServices(data);
      final playedIds = <String>[];

      await tester.pumpWidget(
        _wrapPhone(
          PhoneHomeView(
            services: services,
            homeCache: HomeCache(),
            onPlayTarget: (t, {art}) async => playedIds.add(t.itemId),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Scroll so the continue-watching card is clear of the floating tab bar
      // while hero title & actions remain visible above it.
      await tester.drag(
        find.byKey(const Key('ev_phone_home_scroll')),
        const Offset(0, -260),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Tap B in continue watching -> B starts precaching (300ms hold), A is still on screen.
      await tester.tap(find.textContaining('影片B').first);
      await tester.pump(const Duration(milliseconds: 50));

      // Visible hero is still A.
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_title')),
          matching: find.text('影片A'),
        ),
        findsOneWidget,
      );

      // Tapping Play and Favorite right now must target A (the visible film), NOT B!
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_actions')),
          matching: find.byType(EvPlayButton),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_actions')),
          matching: find.byType(EvToggleIconButton),
        ),
      );
      await tester.pump();

      expect(playedIds, ['m_a']);
      expect(data.favoriteCalls, [('m_a', true)]);

      // After precache timeout, B is displayed and Play now targets B.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_title')),
          matching: find.text('影片B'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_actions')),
          matching: find.byType(EvPlayButton),
        ),
      );
      await tester.pump();
      expect(playedIds, ['m_a', 'm_b']);
    });

    testWidgets('3. Rapid A -> B -> A selection cancels stale precache so B never overwrites A', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fastImg = MemoryImage(_k1x1Png);
      final pendingCodec = Completer<ui.Codec>();
      final slowImg = _PendingImageProvider(pendingCodec);

      final heroes = [
        PhoneHomeHero(
          card: const MediaCard(id: 'a', kind: MediaKind.movie, title: '影片A'),
          title: '影片A',
          backdrop: fastImg,
        ),
        PhoneHomeHero(
          card: const MediaCard(id: 'b', kind: MediaKind.movie, title: '影片B'),
          title: '影片B',
          backdrop: slowImg,
        ),
      ];

      var selected = 0;
      late StateSetter outerSetState;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            outerSetState = setState;
            return _wrapPhone(
              PhoneHomePage(
                state: PhoneHomeState(
                  hero: heroes[selected],
                  heroes: heroes,
                  selectedHeroIndex: selected,
                ),
                heroPrecacheTimeout: const Duration(milliseconds: 300),
              ),
            );
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Select B (starts 300ms precache).
      outerSetState(() => selected = 1);
      await tester.pump(const Duration(milliseconds: 100));

      // Before B finishes, switch back to A.
      outerSetState(() => selected = 0);
      await tester.pump();

      // Advance well past B's 300ms timeout.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      // Screen must still show A, never overwritten by stale B.
      final backdrop = tester.widget<PhonePosterBackdrop>(
        find.byType(PhonePosterBackdrop),
      );
      expect(backdrop.image, fastImg);
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_title')),
          matching: find.text('影片A'),
        ),
        findsOneWidget,
      );
    });

    test('4. selectPhoneHero preserves selected film by ID across list reorder on refresh', () {
      const a = ResumeCard(
        card: MediaCard(id: 'a', kind: MediaKind.movie, title: '影片A'),
        target: PlayTarget(itemId: 'a'),
        position: Duration(minutes: 5),
      );
      const b = ResumeCard(
        card: MediaCard(id: 'b', kind: MediaKind.movie, title: '影片B'),
        target: PlayTarget(itemId: 'b'),
        position: Duration(minutes: 10),
      );
      const c = ResumeCard(
        card: MediaCard(id: 'c', kind: MediaKind.movie, title: '影片C'),
        target: PlayTarget(itemId: 'c'),
        position: Duration(minutes: 15),
      );

      final initial = selectPhoneHero(
        continueWatching: const [a, b, c],
        recommendations: const [],
        resumeLineOf: (_) => '',
        devicePixelRatio: 2.0,
        selectedHeroId: 'b',
      );
      expect(initial.hero?.card.id, 'b');
      expect(initial.selectedIndex, 1);

      // After refresh, list reorders to [B, A, C]: B must remain selected at index 0.
      final refreshed = selectPhoneHero(
        continueWatching: const [b, a, c],
        recommendations: const [],
        resumeLineOf: (_) => '',
        devicePixelRatio: 2.0,
        selectedHeroId: 'b',
      );
      expect(refreshed.hero?.card.id, 'b');
      expect(refreshed.selectedIndex, 0);
    });

    testWidgets('5. Right swipe does not open drawer while wall sort/filter sheet is open', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const zones = [
        ZoneTile(
          id: 'z_movie',
          name: '电影',
          iconKey: 'nav_movie',
          colorSlot: 0,
          total: 20,
          unit: '部',
          kind: ZoneKind.movies,
        ),
      ];
      final services = _makeServices(_R4FakeData(zoneList: zones));
      await tester.pumpWidget(
        _wrapPhone(
          EvPhoneHost(
            services: services,
            initialRoute: '/embyview/wall?zone=z_movie&sheet=sort',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the sort sheet is genuinely mounted before asserting swipe block.
      expect(find.byKey(const Key('ev_phone_wall_sort_sheet')), findsOneWidget);

      // Sort sheet is open -> right swipe must NOT open the zone drawer.
      await tester.dragFrom(const Offset(80, 400), const Offset(160, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_drawer_item_home')), findsNothing);

      // Dismiss sort sheet by tapping an option -> right swipe now opens drawer.
      await tester.tap(find.byKey(const Key('ev_phone_wall_sort_opt_title')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_wall_sort_sheet')), findsNothing);
      await tester.dragFrom(const Offset(80, 400), const Offset(160, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_drawer_item_home')), findsOneWidget);
    });

    testWidgets('6. Bottom tab bar excludes ZoneKind.documentaries regardless of iconKey', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const zones = [
        // Normal zone using documentary icon -> MUST stay in bottom tab bar.
        ZoneTile(
          id: 'z_custom_movie',
          name: '精选电影',
          iconKey: 'nav_doc',
          colorSlot: 0,
          total: 30,
          unit: '部',
          kind: ZoneKind.movies,
        ),
        // Documentary zone using movie icon -> MUST be excluded from bottom tab bar.
        ZoneTile(
          id: 'z_doc_reiconed',
          name: '自然纪录',
          iconKey: 'nav_movie',
          colorSlot: 1,
          total: 12,
          unit: '部',
          kind: ZoneKind.documentaries,
        ),
        ZoneTile(
          id: 'z_tv',
          name: '剧集',
          iconKey: 'nav_tv',
          colorSlot: 2,
          total: 20,
          unit: '部',
          kind: ZoneKind.series,
        ),
      ];

      final services = _makeServices(_R4FakeData(zoneList: zones));
      await tester.pumpWidget(_wrapPhone(EvPhoneHost(services: services)));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_phone_tab_z_custom_movie')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_tab_z_doc_reiconed')), findsNothing);
      expect(find.byKey(const Key('ev_phone_tab_z_tv')), findsOneWidget);

      // Drawer still lists all zones including documentary.
      await tester.tap(find.byKey(const Key('ev_phone_top_drawer')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_drawer_item_z_doc_reiconed')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_drawer_item_z_custom_movie')), findsOneWidget);
    });

    testWidgets('7. Cold-start splash caps at 1.5s when home never responds and reveals home skeleton', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline();
      addTearDown(PhoneLaunchSplashOverlay.clearStartupTimeline);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final neverCompleter = Completer<void>();
      final services = _makeServices(
        _R4FakeData(zoneList: const [], homeCompleter: neverCompleter),
      );

      await tester.pumpWidget(_wrapPhone(EvPhoneHost(services: services)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsOneWidget);

      // At 1.5s from cold start, splash begins dismissing; after 350ms exit fade it is gone.
      await tester.pump(const Duration(milliseconds: 1350));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsNothing);
      // Home loading skeleton is visible underneath (not a blank screen).
      expect(find.byType(PhoneSkeleton), findsWidgets);
    });

    testWidgets('9. Splash handoff preserves morph progress instead of snapping to completed state', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline();
      addTearDown(PhoneLaunchSplashOverlay.clearStartupTimeline);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Startup host mounts splash and runs 120ms into morph.
      PhoneLaunchSplashOverlay.markStartupHandoff();
      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              PhoneLaunchSplashOverlay(
                key: ValueKey('startup'),
                visible: true,
                animateEntrance: true,
              ),
            ],
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 32));
      }
      final rBefore = (tester
              .widget<ClipRRect>(find.byKey(const Key('ev_phone_splash_icon_clip')))
              .borderRadius as BorderRadius)
          .topLeft
          .x;
      expect(rBefore, greaterThan(26.0));
      expect(rBefore, lessThan(96.0));

      // Handoff to EvPhoneHost's overlay: radius must continue from ~rBefore, NOT snap to 26.
      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              PhoneLaunchSplashOverlay(
                key: ValueKey('host'),
                visible: true,
                animateEntrance: true,
              ),
            ],
          ),
        ),
      );
      final rAfter = (tester
              .widget<ClipRRect>(find.byKey(const Key('ev_phone_splash_icon_clip')))
              .borderRadius as BorderRadius)
          .topLeft
          .x;
      expect(rAfter, closeTo(rBefore, 1.0));
      expect(rAfter, greaterThan(26.0));

      // Continues smoothly to squircle (26.0).
      for (var i = 0; i < 28; i++) {
        await tester.pump(const Duration(milliseconds: 32));
      }
      final rEnd = (tester
              .widget<ClipRRect>(find.byKey(const Key('ev_phone_splash_icon_clip')))
              .borderRadius as BorderRadius)
          .topLeft
          .x;
      expect(rEnd, closeTo(26.0, 0.5));
    });
  });

  _registerW41cR1Tests();
}

class _FlakyDetailFakeData extends FakeData {
  _FlakyDetailFakeData({required this.detailResult});
  int attempts = 0;
  bool shouldFail = true;
  final MediaDetail detailResult;

  @override
  Future<MediaDetail> detail(String id) async {
    attempts++;
    if (shouldFail) {
      throw const EmbyViewFailure('连接超时', retryable: true);
    }
    return detailResult;
  }
}

void _registerW41cR1Tests() {
  group('R4 W4.1c R1: Regression tests for 6 review items', () {
    testWidgets('R1-1: Hero [A,B] -> [B] -> [A,B] keeps PageView, backdrop and tap target on B', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const heroA = PhoneHomeHero(
        card: MediaCard(id: 'a', kind: MediaKind.movie, title: '影片A'),
        title: '影片A',
      );
      const heroB = PhoneHomeHero(
        card: MediaCard(id: 'b', kind: MediaKind.movie, title: '影片B'),
        title: '影片B',
      );

      var heroes = const [heroA, heroB];
      var selectedIndex = 1; // B selected
      final tappedIds = <String>[];
      late StateSetter outerSetState;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            outerSetState = setState;
            return _wrapPhone(
              PhoneHomePage(
                state: PhoneHomeState(
                  hero: heroes[selectedIndex],
                  heroes: heroes,
                  selectedHeroIndex: selectedIndex,
                ),
                onHeroAction: (hero, action, {favoriteValue}) {
                  if (action == PhoneHeroActionKind.info) {
                    tappedIds.add(hero.card.id);
                  }
                },
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      // Shrink list to [B] (index 0) -> PageView unmounts.
      outerSetState(() {
        heroes = const [heroB];
        selectedIndex = 0;
      });
      await tester.pumpAndSettle();

      // Restore list to [A, B] with B still selected at index 1 -> PageView remounts.
      outerSetState(() {
        heroes = const [heroA, heroB];
        selectedIndex = 1;
      });
      await tester.pumpAndSettle();

      // Visible title and tap target must both be B (not A at page 0).
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_phone_hero_title')),
          matching: find.text('影片B'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('ev_phone_hero_title')));
      await tester.pump();
      expect(tappedIds, ['b']);
    });

    testWidgets('R1-2: Detail with seedCard shows error and retry when detail load fails', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const seed = MediaCard(
        id: 'm_fail',
        kind: MediaKind.movie,
        title: '失败测试片',
        year: 2025,
      );
      final data = _FlakyDetailFakeData(
        detailResult: const MediaDetail(card: seed),
      );
      final services = _makeServices(data);
      final net = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
      addTearDown(net.dispose);
      final played = <String>[];

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDetailView(
            services: services,
            itemId: 'm_fail',
            seedCard: seed,
            networkMonitor: net,
            onPlayTarget: (t, {art}) async => played.add(t.itemId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Error message and retry button must be visible instead of stuck on seedCard.
      expect(find.text('详情没加载出来'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      // Tap retry after network recovers -> loads detail and enables play.
      data.shouldFail = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(find.text('失败测试片'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_phone_detail_play')));
      await tester.pump();
      expect(played, ['m_fail']);
    });

    testWidgets('R1-3: Wall initial load failure does not lock out drawer swipe after tapping sort/filter', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const zones = [
        ZoneTile(
          id: 'z_movie',
          name: '电影',
          iconKey: 'nav_movie',
          colorSlot: 0,
          total: 20,
          unit: '部',
          kind: ZoneKind.movies,
        ),
      ];
      final services = _makeServices(
        _R4FakeData(
          zoneList: zones,
          wallError: const EmbyViewFailure('网络异常', retryable: true),
        ),
      );
      await tester.pumpWidget(
        _wrapPhone(
          EvPhoneHost(
            services: services,
            initialRoute: '/embyview/wall?zone=z_movie',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_phone_wall_error')), findsOneWidget);
      // Tap sort & filter buttons while wall is in error state: no sheet mounts.
      await tester.tap(find.byKey(const Key('ev_phone_wall_sort_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_wall_sort_sheet')), findsNothing);

      // Right swipe must still open the zone drawer (not permanently locked out).
      await tester.dragFrom(const Offset(80, 400), const Offset(160, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_drawer_item_home')), findsOneWidget);
    });

    testWidgets('R1-4: Invisible incoming page does not receive taps while waiting for ready', (
      tester,
    ) async {
      Key routeKey = const ValueKey('old');
      var isIncoming = false;
      var oldTaps = 0;
      var newTaps = 0;
      BuildContext? incomingCtx;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Column(
                children: [
                  Expanded(
                    child: PhonePageTransition(
                      routeKey: routeKey,
                      direction: PhoneRouteDirection.push,
                      waitForReady: true,
                      readyTimeout: const Duration(milliseconds: 300),
                      child: Builder(
                        builder: (ctx) {
                          if (isIncoming) incomingCtx = ctx;
                          return Center(
                            child: GestureDetector(
                              key: Key(isIncoming ? 'new_btn' : 'old_btn'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                if (isIncoming) {
                                  newTaps++;
                                } else {
                                  oldTaps++;
                                }
                              },
                              child: SizedBox(
                                width: 200,
                                height: 100,
                                child: Text(isIncoming ? '新页面按钮' : '旧页面按钮'),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('go_new'),
                    onTap: () => setState(() {
                      routeKey = const ValueKey('new');
                      isIncoming = true;
                    }),
                    child: const Text('Go'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      await tester.tap(find.byKey(const Key('go_new')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Still holding at opacity 0 -> tapping center must hit neither new nor old button.
      await tester.tapAt(tester.getCenter(find.byType(PhonePageTransition)));
      await tester.pump();
      expect(newTaps, 0);
      expect(oldTaps, 0);

      // Once ready and transition settles, tapping new button works normally.
      PhoneRouteReadyScope.markReady(incomingCtx!);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new_btn')));
      await tester.pump();
      expect(newTaps, 1);
    });

    testWidgets('R1-5a: Startup splash maxVisibleDuration enforces 1.5s cap during session restore', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
      addTearDown(() => PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true));
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              Center(child: Text('底层恢复界面')),
              PhoneLaunchSplashOverlay(
                visible: true,
                maxVisibleDuration: Duration(milliseconds: 1500),
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsOneWidget);

      // Past 1.5s cap + 350ms fade-out -> splash dismisses even though visible stayed true.
      await tester.pump(const Duration(milliseconds: 1350));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsNothing);
      expect(PhoneLaunchSplashOverlay.hasTimedOut, isTrue);
    });

    testWidgets('R1-5b: Unmounting splash without fade-out resets progress to radius 80 for next launch', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
      addTearDown(() => PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true));
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // First startup splash completes morph (radius 80 -> 26).
      PhoneLaunchSplashOverlay.markStartupHandoff();
      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              PhoneLaunchSplashOverlay(key: ValueKey('first'), visible: true),
            ],
          ),
        ),
      );
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(milliseconds: 32));
      }
      expect(
        (tester
                .widget<ClipRRect>(find.byKey(const Key('ev_phone_splash_icon_clip')))
                .borderRadius as BorderRadius)
            .topLeft
            .x,
        closeTo(26.0, 0.5),
      );

      // Redirect to login screen (splash unmounted directly without fade-out).
      await tester.pumpWidget(_wrapPhone(const Center(child: Text('登录页'))));
      await tester.pump();

      // Re-enter startup flow: new splash must start fresh at circle radius 80.
      PhoneLaunchSplashOverlay.markStartupHandoff();
      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              PhoneLaunchSplashOverlay(key: ValueKey('second'), visible: true),
            ],
          ),
        ),
      );
      expect(
        (tester
                .widget<ClipRRect>(find.byKey(const Key('ev_phone_splash_icon_clip')))
                .borderRadius as BorderRadius)
            .topLeft
            .x,
        closeTo(96.0, 0.1),
      );
    });

    test('R1-6: MainActivity registers embyview/phone_splash only on Android 12+ phone devices', () {
      final src = File(
        'android/app/src/main/kotlin/org/moonfin/androidtv/MainActivity.kt',
      ).readAsStringSync();
      final regPattern = RegExp(
        r'phoneSplashChannel\s*=\s*if\s*\(\s*Build\.VERSION\.SDK_INT\s*>=\s*Build\.VERSION_CODES\.S\s*&&\s*isPhoneDevice\s*\)\s*\{[^}]*embyview/phone_splash',
        dotAll: true,
      );
      expect(regPattern.hasMatch(src), isTrue);
    });
  });

  _registerW41cR2Tests();
  _registerW41dTests();
}

void _registerW41cR2Tests() {
  group('R4 W4.1c R2: Cold-start splash regression tests', () {
    testWidgets('R2-1: EmbyViewPhoneStartupHost timeout reveals home skeleton and hides upstream Moonfin startup screen', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
      addTearDown(
        () => PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true),
      );
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: EmbyViewPhoneStartupHost(
              child: const Center(
                key: Key('upstream_moonfin_logo'),
                child: Text('Moonfin'),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsOneWidget);

      // Past 1.5s cap + 350ms exit fade: splash dismisses, home skeleton shows,
      // upstream Moonfin startup child stays offstage and is never exposed.
      await tester.pump(const Duration(milliseconds: 1350));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsNothing);
      expect(find.byType(PhoneSkeleton), findsWidgets);
      expect(find.byKey(const Key('upstream_moonfin_logo')), findsNothing);
      expect(
        find.byKey(const Key('upstream_moonfin_logo'), skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('R2-2: Timeout into home then switching user resets splash state for next startup', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
      addTearDown(
        () => PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true),
      );
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1) Startup splash times out at 1.5s.
      PhoneLaunchSplashOverlay.markStartupHandoff();
      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              PhoneLaunchSplashOverlay(
                visible: true,
                maxVisibleDuration: Duration(milliseconds: 1500),
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1550));
      await tester.pump(const Duration(milliseconds: 400));
      expect(PhoneLaunchSplashOverlay.hasTimedOut, isTrue);

      // 2) Enter EvPhoneHost as user 1 -> splash is not permanently mounted.
      final s1 = _makeServices(_R4FakeData(zoneList: const []), sessionId: 'u1');
      await tester.pumpWidget(_wrapPhone(EvPhoneHost(services: s1)));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneLaunchSplashOverlay), findsNothing);

      // 3) Switch to user 2 on the same EvPhoneHost -> timeout & timeline are cleared.
      final s2 = _makeServices(_R4FakeData(zoneList: const []), sessionId: 'u2');
      await tester.pumpWidget(_wrapPhone(EvPhoneHost(services: s2)));
      await tester.pumpAndSettle();
      expect(PhoneLaunchSplashOverlay.hasTimedOut, isFalse);
      expect(PhoneLaunchSplashOverlay.entranceStartedAt, isNull);

      // 4) Re-enter startup host -> new splash mounts and starts fresh at radius 80.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: const EmbyViewPhoneStartupHost(child: SizedBox.shrink()),
          ),
        ),
      );
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsOneWidget);
      final clip = tester.widget<ClipRRect>(
        find.byKey(const Key('ev_phone_splash_icon_clip')),
      );
      expect((clip.borderRadius as BorderRadius).topLeft.x, closeTo(96.0, 0.1));
    });

    testWidgets('R2-3: Missing Android splash-exit callback still enforces 1.5s cap instead of 2.4s', (
      tester,
    ) async {
      PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
      PhoneLaunchSplashOverlay.debugOverrideIsAndroid = true;
      const channel = MethodChannel('embyview/phone_splash');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'isSystemSplashExited') return false;
            return null;
          });
      addTearDown(() {
        PhoneLaunchSplashOverlay.debugOverrideIsAndroid = null;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
      });

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            fit: StackFit.expand,
            children: [
              PhoneLaunchSplashOverlay(
                visible: true,
                maxVisibleDuration: Duration(milliseconds: 1500),
              ),
            ],
          ),
        ),
      );
      // 1.5s cap runs in parallel with the 900ms channel fallback.
      await tester.pump(const Duration(milliseconds: 1510));
      expect(PhoneLaunchSplashOverlay.hasTimedOut, isTrue);

      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_phone_launch_splash')), findsNothing);
    });
  });
}

void _registerW41dTests() {
  group('R4 W4.1d: Cold-start disableAnimations and offline banner suppression', () {
    testWidgets(
      'W4.1d-1a: disableAnimations cold start dismisses splash without build-phase error when home loads quickly',
      (tester) async {
        PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
        addTearDown(
          () => PhoneLaunchSplashOverlay.clearStartupTimeline(
            resetSystemSplash: true,
          ),
        );
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final services = _makeServices(
          _R4FakeData(
            zoneList: const [
              ZoneTile(id: 'z1', name: '电影', kind: ZoneKind.movies, iconKey: 'movie', colorSlot: 0, total: 12, unit: '部'),
            ],
          ),
        );

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(services: services),
            disableAnimations: true,
          ),
        );
        expect(find.byType(PhoneLaunchSplashOverlay), findsOneWidget);

        // Pass the 700ms min splash duration so fast-ready home dismisses splash.
        await tester.pump(const Duration(milliseconds: 750));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(PhoneLaunchSplashOverlay), findsNothing);
      },
    );

    testWidgets(
      'W4.1d-1b: disableAnimations cold start dismisses splash without build-phase error when home request never returns',
      (tester) async {
        PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
        addTearDown(
          () => PhoneLaunchSplashOverlay.clearStartupTimeline(
            resetSystemSplash: true,
          ),
        );
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final neverComplete = Completer<void>();
        final services = _makeServices(
          _R4FakeData(
            zoneList: const [
              ZoneTile(id: 'z1', name: '电影', kind: ZoneKind.movies, iconKey: 'movie', colorSlot: 0, total: 12, unit: '部'),
            ],
            homeCompleter: neverComplete,
          ),
        );

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(services: services),
            disableAnimations: true,
          ),
        );
        expect(find.byType(PhoneLaunchSplashOverlay), findsOneWidget);

        // Pass the 1.5s hard cap while home request is still pending.
        await tester.pump(const Duration(milliseconds: 1550));
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(PhoneLaunchSplashOverlay), findsNothing);
        expect(find.byType(PhoneSkeleton), findsWidgets);
      },
    );

    test('W4.1d-2a: shouldSuppressLegacyBannersForEmbyView suppresses phone startup and preserves Mac behavior', () {
      // Phone startup & EmbyView routes are suppressed.
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/',
          isMacOS: false,
          isEmbyPhone: true,
        ),
        isTrue,
      );
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/startup',
          isMacOS: false,
          isEmbyPhone: true,
        ),
        isTrue,
      );
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/embyview',
          isMacOS: false,
          isEmbyPhone: true,
        ),
        isTrue,
      );
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/server-select',
          isMacOS: false,
          isEmbyPhone: true,
          phoneStartupHostActive: true,
        ),
        isTrue,
      );
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/server-select',
          isMacOS: false,
          isEmbyPhone: true,
          phoneStartupHostActive: false,
        ),
        isFalse,
      );

      // Mac behavior is unchanged.
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/',
          isMacOS: true,
          isEmbyPhone: false,
          embyServersOnly: true,
        ),
        isTrue,
      );
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/',
          isMacOS: true,
          isEmbyPhone: false,
          embyServersOnly: false,
        ),
        isFalse,
      );
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/home',
          isMacOS: true,
          isEmbyPhone: false,
          activeServerType: ServerType.jellyfin,
        ),
        isFalse,
      );
      expect(
        shouldSuppressLegacyBannersForEmbyView(
          path: '/home',
          isMacOS: true,
          isEmbyPhone: false,
          activeServerType: ServerType.emby,
        ),
        isTrue,
      );
    });

    testWidgets(
      'W4.1d-2b: Phone offline cold start hides upstream OfflineBanner during and after splash fadeout, while Mac keeps existing behavior',
      (tester) async {
        PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
        addTearDown(
          () => PhoneLaunchSplashOverlay.clearStartupTimeline(
            resetSystemSplash: true,
          ),
        );
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Widget buildShell({
          required String path,
          required bool isMacOS,
          required bool isEmbyPhone,
          required Widget body,
          bool? embyServersOnly,
        }) {
          return ProviderScope(
            overrides: [
              isOnlineProvider.overrideWithValue(false),
              activeServerReachableProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Stack(
                children: [
                  body,
                  ListenableBuilder(
                    listenable: embyViewPhoneStartupHostListenable,
                    builder: (context, _) {
                      if (shouldSuppressLegacyBannersForEmbyView(
                        path: path,
                        isMacOS: isMacOS,
                        isEmbyPhone: isEmbyPhone,
                        embyServersOnly: embyServersOnly,
                      )) {
                        return const SizedBox.shrink();
                      }
                      return const Align(
                        alignment: Alignment.topCenter,
                        child: OfflineBanner(),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        }

        // 1) Phone offline cold start on '/': no upstream OfflineBanner during
        // splash or after the 1.5s splash cap fades out.
        await tester.pumpWidget(
          buildShell(
            path: '/',
            isMacOS: false,
            isEmbyPhone: true,
            body: const EmbyViewPhoneStartupHost(
              child: Center(child: Text('Upstream Startup')),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(isEmbyViewPhoneStartupHostActive, isTrue);
        expect(find.byKey(const Key('ev_phone_launch_splash')), findsOneWidget);
        expect(find.byType(OfflineBanner), findsNothing);

        // Past 1.5s cap + 350ms exit fade: skeleton visible, still no OfflineBanner.
        await tester.pump(const Duration(milliseconds: 1350));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('ev_phone_launch_splash')), findsNothing);
        expect(find.byType(PhoneSkeleton), findsWidgets);
        expect(find.byType(OfflineBanner), findsNothing);

        // 2) Mac form factor on '/' with non-Emby-only servers keeps OfflineBanner.
        await tester.pumpWidget(
          buildShell(
            path: '/',
            isMacOS: true,
            isEmbyPhone: false,
            embyServersOnly: false,
            body: const SizedBox.expand(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(isEmbyViewPhoneStartupHostActive, isFalse);
        expect(find.byType(OfflineBanner), findsOneWidget);
      },
    );
  });
}
