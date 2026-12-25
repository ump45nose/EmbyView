import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_metrics.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_controls.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_view.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import 'shared_test_helpers.dart';

final _pixel = MemoryImage(
  Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]),
);

Widget _wrapViewport(
  Widget child, {
  required Size size,
  ThemeMode themeMode = ThemeMode.cinema,
  EdgeInsets padding = const EdgeInsets.only(top: 44, bottom: 20),
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: padding,
        viewInsets: viewInsets,
        disableAnimations: true,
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

class _InteractiveFakeAccounts extends Fake implements EmbyViewAccounts {
  _InteractiveFakeAccounts(this._snap);

  AccountSnapshot _snap;
  final _changes = StreamController<AccountSnapshot>.broadcast(sync: true);
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast(sync: true);
  Object? saveAddressError;
  bool removeServerCalled = false;
  bool signOutCalled = false;
  final List<String> removedAccountIds = [];

  @override
  AccountSnapshot get snapshot => _snap;

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;

  void _emit(AccountSnapshot next) {
    _snap = next;
    _changes.add(next);
  }

  AccountSnapshot _with({
    AccountPhase? phase,
    List<AccountProfile>? profiles,
    List<ServerAddressEntry>? addresses,
    ServerAddressEntry? activeAddress,
    String? serverAddress,
  }) => AccountSnapshot(
    phase: phase ?? _snap.phase,
    current: _snap.current,
    profiles: profiles ?? _snap.profiles,
    serverName: _snap.serverName,
    serverVersion: _snap.serverVersion,
    serverAddress: serverAddress ?? _snap.serverAddress,
    addresses: addresses ?? _snap.addresses,
    activeAddress: activeAddress ?? _snap.activeAddress,
    connection: _snap.connection,
    latencyMs: _snap.latencyMs,
    sessionId: _snap.sessionId,
  );

  @override
  Future<void> addServerAddress(ServerAddressEntry entry) async {
    if (saveAddressError != null) throw saveAddressError!;
    _emit(_with(addresses: [..._snap.addresses, entry]));
  }

  @override
  Future<void> updateServerAddress(ServerAddressEntry entry) async {
    if (saveAddressError != null) throw saveAddressError!;
    final next = [
      for (final a in _snap.addresses) a.id == entry.id ? entry : a,
    ];
    final active = _snap.activeAddress?.id == entry.id
        ? entry
        : _snap.activeAddress;
    _emit(_with(addresses: next, activeAddress: active));
  }

  @override
  Future<void> reorderServerAddresses(List<String> orderedIds) async {
    final byId = {for (final a in _snap.addresses) a.id: a};
    final next = [
      for (final id in orderedIds)
        if (byId[id] != null) byId[id]!,
    ];
    _emit(_with(addresses: next));
  }

  @override
  Future<void> activateServerAddress(String addressId) async {
    final hit = _snap.addresses.where((a) => a.id == addressId).firstOrNull;
    if (hit == null) return;
    _emit(_with(activeAddress: hit, serverAddress: hit.url));
  }

  @override
  Future<void> removeServerAddress(String addressId) async {
    if (_snap.addresses.length <= 1) {
      throw const EmbyViewFailure('至少保留一条服务器地址');
    }
    final next = _snap.addresses.where((a) => a.id != addressId).toList();
    final active = _snap.activeAddress?.id == addressId
        ? next.first
        : _snap.activeAddress;
    _emit(
      _with(
        addresses: next,
        activeAddress: active,
        serverAddress: active?.url,
      ),
    );
  }

  @override
  Future<void> removeLocalAccount(String profileId) async {
    removedAccountIds.add(profileId);
    final next = _snap.profiles.where((p) => p.id != profileId).toList();
    _emit(_with(profiles: next));
  }

  @override
  Future<void> removeCurrentServer() async {
    removeServerCalled = true;
    _emit(const AccountSnapshot(phase: AccountPhase.signedOut));
  }

  @override
  Future<void> signOut() async {
    signOutCalled = true;
    _emit(const AccountSnapshot(phase: AccountPhase.choosing));
  }

  Future<void> close() async {
    await _changes.close();
    await _notices.close();
  }
}

class _InteractiveFakePreferences extends FakePreferences {
  _InteractiveFakePreferences(super.initial);

  Object? saveZoneError;
  List<ZonePreference> defaultZones = const [
    ZonePreference(
      id: 'z_movie',
      name: '电影',
      iconKey: 'nav_movie',
      colorSlot: 1,
      rule: ZoneRule.library('z_movie'),
      custom: false,
    ),
    ZonePreference(
      id: 'z_tv',
      name: '剧集',
      iconKey: 'nav_tv',
      colorSlot: 2,
      rule: ZoneRule.library('z_tv'),
      custom: false,
    ),
    ZonePreference(
      id: 'z_anime',
      name: '番剧',
      iconKey: 'nav_anime',
      colorSlot: 0,
      rule: ZoneRule.library('z_anime'),
      custom: false,
    ),
  ];

  @override
  Future<void> saveZone(ZonePreference zone) async {
    if (saveZoneError != null) throw saveZoneError!;
    final existing = current.zones.isEmpty ? defaultZones : current.zones;
    final idx = existing.indexWhere((z) => z.id == zone.id);
    final next = List<ZonePreference>.of(existing);
    if (idx >= 0) {
      next[idx] = zone;
    } else {
      next.add(zone);
    }
    await update(current.copyWith(zones: next));
  }

  @override
  Future<void> removeCustomZone(String zoneId) async {
    final existing = current.zones.isEmpty ? defaultZones : current.zones;
    final next = existing.where((z) => z.id != zoneId).toList();
    await update(current.copyWith(zones: next));
  }

  @override
  Future<void> reorderZones(List<String> orderedIds) async {
    final existing = current.zones.isEmpty ? defaultZones : current.zones;
    final byId = {for (final z in existing) z.id: z};
    final next = [
      for (final id in orderedIds)
        if (byId[id] != null) byId[id]!,
    ];
    await update(current.copyWith(zones: next));
  }

  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {};

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async =>
      const MediaFolderStatus(state: MediaFolderState.unconfigured);

  @override
  Future<void> resetZones() async {
    await update(current.copyWith(zones: defaultZones));
  }
}

class _FakeWallListing implements WallListing {
  _FakeWallListing(this.query);
  @override
  final WallQuery query;
  @override
  WallInfo get info => const WallInfo(total: 1);
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async =>
      const Page(
        items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '测试影片')],
        total: 1,
      );
  @override
  Future<void> close() async {}
}

class _InteractiveFakeData extends FakeData {
  _InteractiveFakeData(this.prefs);

  final _InteractiveFakePreferences prefs;

  List<ZoneTile> _tilesFromPrefs() {
    final zs = prefs.current.zones.isEmpty
        ? prefs.defaultZones
        : prefs.current.zones;
    return [
      for (final z in zs)
        ZoneTile(
          id: z.id,
          name: z.name,
          iconKey: z.iconKey,
          colorSlot: z.colorSlot,
          total: z.id == 'z_movie' ? 120 : 25,
          unit: '部',
          kind: z.custom
              ? ZoneKind.other
              : switch (z.id) {
                  'z_movie' => ZoneKind.movies,
                  'z_tv' => ZoneKind.series,
                  'z_anime' => ZoneKind.anime,
                  _ => ZoneKind.other,
                },
        ),
    ];
  }

  @override
  Future<List<ZoneTile>> zones() async => _tilesFromPrefs();

  @override
  Future<WallListing> openWall(WallQuery query) async => _FakeWallListing(query);

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();

  @override
  Future<ZoneRailInfo> zoneRail(String zoneId, {bool refresh = false}) async =>
      ZoneRailInfo(genres: const [], addedLast7Days: 0);

  @override
  Future<ZoneFacets> customZoneFacets() async => const ZoneFacets(
    genres: [
      FacetOption(value: 'g_scifi', label: '科幻', count: 25),
      FacetOption(value: 'g_drama', label: '剧情', count: 85),
    ],
    technologies: [
      FacetOption(value: TechFilter.uhd4k, label: '4K', count: 14),
    ],
    libraries: [
      FacetOption(value: 'z_movie', label: '电影', count: 120),
    ],
  );

  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) async {
    final card = const MediaCard(
      id: 'm1',
      kind: MediaKind.movie,
      title: '测试影片',
      year: 2024,
    );
    return HomeData(
      zones: _tilesFromPrefs(),
      recommendations: [
        HomeRecommendation(card: card, reason: RecommendationReason.daily),
      ],
      recentMovies: HomeShelf(id: 'recent', title: '电影', items: [card]),
    );
  }
}

void main() {
  group('Item 9: Player chapter tick 12dp minimum spacing rule', () {
    test('pure spacing helper hides entire bar when any adjacent pair < 12dp', () {
      expect(shouldDrawPhonePlayerChapterTicks(const [], 800), isFalse);
      expect(shouldDrawPhonePlayerChapterTicks(const [0.5], 800), isTrue);
      // 8 chapters -> 7 evenly spaced interior ticks on 800dp (~100dp gap) -> draw
      expect(
        shouldDrawPhonePlayerChapterTicks(
          const [0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875],
          800,
        ),
        isTrue,
      );
      // Exact 12.0dp gap -> draw
      expect(
        shouldDrawPhonePlayerChapterTicks(const [0.10, 0.115], 800), // 12.0dp
        isTrue,
      );
      // Just below 12dp (11.9dp) -> hide entire bar
      expect(
        shouldDrawPhonePlayerChapterTicks(const [0.10, 0.114875], 800), // 11.9dp
        isFalse,
      );
      // Mixed: most ticks 200dp apart, one adjacent pair 8dp apart -> hide ALL
      expect(
        shouldDrawPhonePlayerChapterTicks(
          const [0.20, 0.50, 0.51, 0.80], // 0.01 * 800 = 8dp < 12dp
          800,
        ),
        isFalse,
      );
      // Unsorted fractions still detect tight pair
      expect(
        shouldDrawPhonePlayerChapterTicks(
          const [0.80, 0.51, 0.20, 0.50],
          800,
        ),
        isFalse,
      );
      // 165 chapters on 800dp (~4.8dp gap) -> hide all
      final dense = [for (var i = 1; i < 165; i++) i / 165.0];
      expect(shouldDrawPhonePlayerChapterTicks(dense, 800), isFalse);
    });

    testWidgets('PhonePlayerProgressBar draws all ticks >= 12dp and 0 ticks when min gap < 12dp', (
      tester,
    ) async {
      // Sparse 5 chapters across 600dp (120dp apart >= 12dp) -> 4 interior notches
      final sparseChapters = [
        for (var i = 0; i < 5; i++)
          ChapterMark(
            name: 'Ch ${i + 1}',
            start: Duration(minutes: i * 10),
          ),
      ];
      await tester.pumpWidget(
        _wrapViewport(
          Center(
            child: SizedBox(
              width: 600,
              child: PhonePlayerProgressBar(
                position: const Duration(minutes: 15),
                duration: const Duration(minutes: 50),
                bufferedUntil: const Duration(minutes: 25),
                chapters: sparseChapters,
              ),
            ),
          ),
          size: const Size(844, 390),
        ),
      );
      expect(
        find.byKey(const Key('phone_player_chapter_notch_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('phone_player_chapter_notch_3')),
        findsOneWidget,
      );

      // Mixed chapters where 1 pair is 6dp apart (0.5 min on 50 min * 600dp = 6dp < 12dp)
      final mixedChapters = const [
        ChapterMark(name: 'Ch 1', start: Duration.zero),
        ChapterMark(name: 'Ch 2', start: Duration(minutes: 10)),
        ChapterMark(name: 'Ch 3', start: Duration(minutes: 25)),
        ChapterMark(name: 'Ch 4', start: Duration(minutes: 25, seconds: 30)),
        ChapterMark(name: 'Ch 5', start: Duration(minutes: 40)),
      ];
      await tester.pumpWidget(
        _wrapViewport(
          Center(
            child: SizedBox(
              width: 600,
              child: PhonePlayerProgressBar(
                position: const Duration(minutes: 15),
                duration: const Duration(minutes: 50),
                bufferedUntil: const Duration(minutes: 25),
                chapters: mixedChapters,
              ),
            ),
          ),
          size: const Size(844, 390),
        ),
      );
      // Entire bar hides chapter notches (not just the tight pair)
      expect(
        find.byKey(const Key('phone_player_chapter_notch_0')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('phone_player_chapter_notch_1')),
        findsNothing,
      );
    });
  });

  group('Items 1, 2 & 3: Hero height proportion, 74% continue card width, no overflow, paper status bar', () {
    PhoneHomeState buildSampleHome({bool multiHero = true}) {
      final h1 = PhoneHomeHero(
        card: const MediaCard(id: 'h1', kind: MediaKind.series, title: '王者天下'),
        title: '王者天下',
        score: '7.7',
        metaItems: const ['2012', '动作 / 动画', '1 季', 'TV-MA'],
        overview: '时值纪元前——至此未曾经历大一统的中原大陆，正处于长达500年的春秋战国时代。',
        resumeLine: 'S1 E9 · 剩 9 分钟',
        progress: 0.62,
        backdrop: _pixel,
      );
      final h2 = PhoneHomeHero(
        card: const MediaCard(id: 'h2', kind: MediaKind.movie, title: '盗梦空间'),
        title: '盗梦空间',
        score: '8.8',
        metaItems: const ['2010', '科幻', '148 分钟'],
        overview: '道姆·柯布是一名技艺高超的窃贼。',
        resumeLine: '剩 41 分钟',
        progress: 0.35,
        backdrop: _pixel,
      );
      return PhoneHomeState(
        hero: h1,
        heroes: multiHero ? [h1, h2] : [h1],
        continueWatching: [
          PhoneHomeResumeItem(
            card: const MediaCard(id: 'r1', kind: MediaKind.movie, title: '密阳'),
            subtitle: '剩 51 分钟',
            progress: 0.45,
            thumb: _pixel,
          ),
          PhoneHomeResumeItem(
            card: const MediaCard(id: 'r2', kind: MediaKind.movie, title: '戴高乐之战'),
            subtitle: '剩 30 分钟',
            progress: 0.20,
            thumb: _pixel,
          ),
        ],
        shelves: const [
          PhoneHomeShelf(
            id: 'movie',
            title: '电影',
            icon: EvIcons.navMovie,
            items: [
              MediaCard(id: 'm1', kind: MediaKind.movie, title: '阿甘正传'),
            ],
          ),
        ],
      );
    }

    for (final viewport in const [
      Size(390, 844),
      Size(411, 914),
      Size(360, 640),
    ]) {
      testWidgets(
        'portrait ${viewport.width.toInt()}x${viewport.height.toInt()}: hero puts continue title near 85-86%, continue card ~74% wide, zero overflow',
        (tester) async {
          await tester.binding.setSurfaceSize(viewport);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            _wrapViewport(
              PhoneHomePage(state: buildSampleHome(multiHero: true)),
              size: viewport,
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull);

          final titleRect = tester.getRect(find.text('继续观看'));
          final titleRatio = titleRect.top / viewport.height;
          expect(titleRatio, inInclusiveRange(0.83, 0.88));

          final firstCardRect = tester.getRect(
            find.byKey(const Key('ev_phone_continue_card_0')),
          );
          final widthRatio = firstCardRect.width / viewport.width;
          expect(widthRatio, inInclusiveRange(0.71, 0.76));

          // Second card peeks on the right edge of the screen
          final secondCardRect = tester.getRect(
            find.byKey(const Key('ev_phone_continue_card_1')),
          );
          expect(secondCardRect.left, lessThan(viewport.width));
          expect(secondCardRect.right, greaterThan(viewport.width));
        },
      );
    }

    testWidgets('landscape 844x390 renders hero + continue watching with zero overflow', (
      tester,
    ) async {
      const landscape = Size(844, 390);
      await tester.binding.setSurfaceSize(landscape);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapViewport(
          PhoneHomePage(state: buildSampleHome(multiHero: true)),
          size: landscape,
          padding: EdgeInsets.zero,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });

    testWidgets('paper theme home uses dark status bar icons at top & scrolled; cinema uses light', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Paper theme -> dark status bar icons (over paper top brightening layer)
      await tester.pumpWidget(
        _wrapViewport(
          PhoneHomePage(state: buildSampleHome(multiHero: false)),
          size: const Size(390, 844),
          themeMode: ThemeMode.paper,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final paperRegions = tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .toList();
      expect(paperRegions.last.value.statusBarIconBrightness, Brightness.dark);

      // Cinema theme -> light status bar icons
      await tester.pumpWidget(
        _wrapViewport(
          PhoneHomePage(state: buildSampleHome(multiHero: false)),
          size: const Size(390, 844),
          themeMode: ThemeMode.cinema,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final cinemaRegions = tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .toList();
      expect(cinemaRegions.last.value.statusBarIconBrightness, Brightness.light);
    });
  });

  group('Item 11: Settings Account & Zones pages wired to SettingsLogic & EvPhoneHost', () {
    testWidgets(
      'root list order + Account page CRUD, reorder, failure preservation, single-address delete guard, two-step confirmations',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(411, 914));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final prefs = _InteractiveFakePreferences(const LocalPreferences());
        final accounts = _InteractiveFakeAccounts(
          const AccountSnapshot(
            phase: AccountPhase.signedIn,
            current: AccountProfile(id: 'u1', displayName: '测试用户', serverId: 's1'),
            profiles: [
              AccountProfile(id: 'u1', displayName: '测试用户', serverId: 's1'),
              AccountProfile(id: 'u2', displayName: '家人', serverId: 's1'),
            ],
            serverName: '家庭影院',
            serverVersion: '4.10.2',
            connection: ConnectionState.connected,
            latencyMs: 12,
            serverAddress: 'http://192.0.2.10:8096',
            activeAddress: ServerAddressEntry(
              id: 'a1',
              url: 'http://192.0.2.10:8096',
              label: '内网',
              subtitle: '在家时用',
            ),
            addresses: [
              ServerAddressEntry(
                id: 'a1',
                url: 'http://192.0.2.10:8096',
                label: '内网',
                subtitle: '在家时用',
              ),
            ],
          ),
        );
        final data = _InteractiveFakeData(prefs);
        final services = EmbyViewServices(
          accounts: accounts,
          preferences: prefs,
          data: data,
        );
        final logic = SettingsLogic(
          services: services,
          diagnosticsExporter: EvDiagnosticsExporter(
            logDirectoriesLoader: () async => const [],
            recentInMemoryEntriesLoader: () => const [],
          ),
        );
        addTearDown(() async {
          logic.dispose();
          await prefs.close();
          await accounts.close();
        });
        await logic.load();

        await tester.pumpWidget(
          _wrapViewport(
            PhoneSettingsView(services: services, settingsLogic: logic),
            size: const Size(411, 914),
          ),
        );
        await tester.pumpAndSettle();

        // Menu order in second group: 用户与服务器 -> 外观 -> 分区
        final accountY = tester
            .getTopLeft(find.byKey(const Key('ev_phone_settings_sec_account')))
            .dy;
        final lookY = tester
            .getTopLeft(find.byKey(const Key('ev_phone_settings_sec_look')))
            .dy;
        final zonesY = tester
            .getTopLeft(find.byKey(const Key('ev_phone_settings_sec_zones')))
            .dy;
        expect(accountY, lessThan(lookY));
        expect(lookY, lessThan(zonesY));

        // Open Account page
        await tester.tap(find.byKey(const Key('ev_phone_settings_sec_account')));
        await tester.pumpAndSettle();

        expect(find.text('用户与服务器'), findsOneWidget);
        expect(find.text('已连接'), findsOneWidget);
        expect(find.textContaining('这台手机'), findsWidgets);
        expect(find.textContaining('这台 Mac'), findsNothing);

        // Single address cannot be deleted: open edit form and verify no delete button
        await tester.tap(find.byKey(const Key('ev_phone_addr_edit_a1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_addr_delete_a1')), findsNothing);
        await tester.tap(find.byKey(const Key('ev_phone_addr_cancel')));
        await tester.pumpAndSettle();

        // Add address: test failure preserves typed draft
        await tester.tap(find.byKey(const Key('ev_phone_addr_add_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('ev_phone_addr_url_input')),
          'http://192.0.2.1:8096',
        );
        await tester.enterText(
          find.byKey(const Key('ev_phone_addr_label_input')),
          '测试线路',
        );
        accounts.saveAddressError = const EmbyViewFailure('保存地址测试失败');
        await tester.tap(find.byKey(const Key('ev_phone_addr_save_btn')));
        await tester.pumpAndSettle();
        expect(find.text('保存地址测试失败'), findsOneWidget);
        // Draft is still preserved inside inputs
        final urlEditable = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(const Key('ev_phone_addr_url_input')),
            matching: find.byType(EditableText),
          ),
        );
        expect(urlEditable.controller.text, 'http://192.0.2.1:8096');

        // Retry save after clearing error -> succeeds
        accounts.saveAddressError = null;
        await tester.tap(find.byKey(const Key('ev_phone_addr_save_btn')));
        await tester.pumpAndSettle();
        expect(accounts.snapshot.addresses.length, 2);
        final addedId = accounts.snapshot.addresses[1].id;

        // Reorder: move second address up
        await tester.tap(find.byKey(Key('ev_phone_addr_up_$addedId')));
        await tester.pumpAndSettle();
        expect(accounts.snapshot.addresses.first.id, addedId);

        // Activate newly added address
        await tester.tap(find.byKey(Key('ev_phone_addr_use_$addedId')));
        await tester.pumpAndSettle();
        expect(accounts.snapshot.activeAddress?.id, addedId);

        // Delete newly added address requires two-step confirm
        await tester.tap(find.byKey(Key('ev_phone_addr_edit_$addedId')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('ev_phone_addr_delete_$addedId')));
        await tester.pumpAndSettle();
        // Not deleted yet until confirmed
        expect(accounts.snapshot.addresses.length, 2);
        await tester.tap(
          find.byKey(Key('ev_phone_addr_delete_confirm_$addedId')),
        );
        await tester.pumpAndSettle();
        expect(accounts.snapshot.addresses.length, 1);

        // Remove server requires confirmation -> cancel keeps server intact
        final rmServerBtn = find.byKey(const Key('ev_phone_remove_server_btn'));
        await tester.ensureVisible(rmServerBtn);
        await tester.tap(rmServerBtn);
        await tester.pumpAndSettle();
        expect(accounts.removeServerCalled, isFalse);
        await tester.tap(find.byKey(const Key('ev_phone_remove_server_cancel')));
        await tester.pumpAndSettle();
        expect(accounts.removeServerCalled, isFalse);
      },
    );

    testWidgets('小屏加地址：聚焦说明框时滚到键盘上方', (tester) async {
      const size = Size(360, 640);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final prefs = _InteractiveFakePreferences(const LocalPreferences());
      const address = ServerAddressEntry(
        id: 'a1',
        url: 'http://192.0.2.10:8096',
        label: '内网',
        subtitle: '在家时用',
      );
      final accounts = _InteractiveFakeAccounts(
        const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: AccountProfile(id: 'u1', displayName: '测试用户', serverId: 's1'),
          serverName: '家庭影院',
          connection: ConnectionState.connected,
          activeAddress: address,
          addresses: [address],
        ),
      );
      final services = EmbyViewServices(
        accounts: accounts,
        preferences: prefs,
        data: _InteractiveFakeData(prefs),
      );
      // The default exporter reads real directories, which never completes here.
      final logic = SettingsLogic(
        services: services,
        diagnosticsExporter: EvDiagnosticsExporter(
          logDirectoriesLoader: () async => const [],
          recentInMemoryEntriesLoader: () => const [],
        ),
      );
      addTearDown(() async {
        logic.dispose();
        await prefs.close();
        await accounts.close();
      });
      await logic.load();
      Widget page(double keyboard) => _wrapViewport(
            PhoneSettingsView(services: services, settingsLogic: logic),
            size: size,
            viewInsets: EdgeInsets.only(bottom: keyboard),
          );
      await tester.pumpWidget(page(0));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('ev_phone_settings_sec_account')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_settings_sec_account')));
      await tester.pumpAndSettle();
      final add = find.byKey(const Key('ev_phone_addr_add_btn'));
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      // Put the field in the lower half, focus it, then let the keyboard rise.
      final field = find.byKey(const Key('ev_phone_addr_sub_input'));
      final scrollable = Scrollable.of(tester.element(field)).position;
      scrollable.jumpTo(
        (scrollable.pixels + tester.getBottomLeft(field).dy - 500)
            .clamp(0.0, scrollable.maxScrollExtent),
      );
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(field).dy, greaterThan(640 - 300));
      await tester.showKeyboard(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(page(300));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(640 - 300));
    });

    testWidgets(
      'Zones CRUD/reorder immediately updates bottom tab bar & drawer, and deleting current active zone falls back to Home',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(411, 914));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final prefs = _InteractiveFakePreferences(
          const LocalPreferences(
            zones: [
              ZonePreference(
                id: 'z_movie',
                name: '电影',
                iconKey: 'nav_movie',
                colorSlot: 1,
                rule: ZoneRule.library('z_movie'),
                custom: false,
              ),
              ZonePreference(
                id: 'z_custom_1',
                name: '测试分区',
                iconKey: 'star',
                colorSlot: 4,
                rule: ZoneRule.genre('g_scifi'),
                custom: true,
              ),
              ZonePreference(
                id: 'z_tv',
                name: '剧集',
                iconKey: 'nav_tv',
                colorSlot: 2,
                rule: ZoneRule.library('z_tv'),
                custom: false,
              ),
            ],
          ),
        );
        final accounts = _InteractiveFakeAccounts(
          const AccountSnapshot(
            phase: AccountPhase.signedIn,
            current: AccountProfile(id: 'u1', displayName: '测试用户', serverId: 's1'),
            serverName: '家庭影院',
          ),
        );
        final data = _InteractiveFakeData(prefs);
        final services = EmbyViewServices(
          accounts: accounts,
          preferences: prefs,
          data: data,
        );
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(
          _wrapViewport(
            EvPhoneHost(
              services: services,
              initialRoute: '/embyview/home',
            ),
            size: const Size(411, 914),
          ),
        );
        await tester.pumpAndSettle();

        // Bottom tab bar shows 测试分区 initially
        expect(find.byKey(const Key('ev_phone_tab_z_custom_1')), findsOneWidget);

        // Navigate into 测试分区 so it becomes the active zone root
        await tester.tap(find.byKey(const Key('ev_phone_tab_z_custom_1')));
        await tester.pumpAndSettle();

        // Open settings from top bar avatar -> open 分区
        await tester.tap(find.byKey(const Key('ev_phone_top_avatar')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_phone_settings_sec_zones')));
        await tester.pumpAndSettle();

        // 1. Add a new custom zone -> failure preserves draft, then success adds it
        await tester.tap(find.byKey(const Key('ev_phone_zone_add')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('ev_phone_zone_name_input')),
          '科幻精选',
        );
        await tester.tap(find.byKey(const Key('ev_phone_zone_icon_rocket')));
        await tester.pumpAndSettle();
        prefs.saveZoneError = const EmbyViewFailure('保存分区测试失败');
        await tester.tap(find.byKey(const Key('ev_phone_zone_save')));
        await tester.pumpAndSettle();
        expect(find.text('保存分区测试失败'), findsOneWidget);
        final nameEditable = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(const Key('ev_phone_zone_name_input')),
            matching: find.byType(EditableText),
          ),
        );
        expect(nameEditable.controller.text, '科幻精选');

        prefs.saveZoneError = null;
        await tester.tap(find.byKey(const Key('ev_phone_zone_save')));
        await tester.pumpAndSettle();
        expect(prefs.current.zones.any((z) => z.name == '科幻精选'), isTrue);

        // 2. Rename 测试分区 -> 改名分区 & reorder up
        await tester.tap(find.byKey(const Key('ev_phone_zone_edit_z_custom_1')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('ev_phone_zone_name_input')),
          '改名分区',
        );
        await tester.tap(find.byKey(const Key('ev_phone_zone_save')));
        await tester.pumpAndSettle();
        expect(
          prefs.current.zones.firstWhere((z) => z.id == 'z_custom_1').name,
          '改名分区',
        );

        await tester.tap(find.byKey(const Key('ev_phone_zone_up_z_custom_1')));
        await tester.pumpAndSettle();
        expect(prefs.current.zones.first.id, 'z_custom_1');

        // 3. Delete the currently active zone (z_custom_1) with two-step confirmation
        await tester.tap(find.byKey(const Key('ev_phone_zone_edit_z_custom_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_phone_zone_delete')));
        await tester.pumpAndSettle();
        expect(prefs.current.zones.any((z) => z.id == 'z_custom_1'), isTrue);
        await tester.tap(find.byKey(const Key('ev_phone_zone_delete_confirm')));
        await tester.pumpAndSettle();
        expect(prefs.current.zones.any((z) => z.id == 'z_custom_1'), isFalse);

        // Pop back out of Zones -> Settings -> root:
        // Must land cleanly on Home (not deleted zone / blank screen)
        // and tab bar + drawer immediately reflect the updated zones!
        await tester.tap(find.byKey(const Key('ev_phone_settings_section_back')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_phone_settings_back')));
        await tester.pumpAndSettle();

        expect(find.byType(PhoneHomePage), findsOneWidget);
        expect(find.byKey(const Key('ev_phone_tab_z_custom_1')), findsNothing);
        expect(find.text('科幻精选'), findsWidgets);

        // Open drawer and verify 科幻精选 is present and deleted zone is gone
        await tester.tap(find.byKey(const Key('ev_phone_top_drawer')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_drawer_item_z_custom_1')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_phone_drawer')),
            matching: find.text('科幻精选'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '返修1：账户页分组小标题双主题统一、无拖动手把、折角排序按钮与手机文案',
      (tester) async {
        for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
          final accounts = _InteractiveFakeAccounts(
            const AccountSnapshot(
              phase: AccountPhase.signedIn,
              current: AccountProfile(
                id: 'u1',
                displayName: '测试用户',
                serverId: 's1',
                hasPassword: true,
              ),
              profiles: [
                AccountProfile(
                  id: 'u1',
                  displayName: '测试用户',
                  serverId: 's1',
                  hasPassword: true,
                ),
              ],
              serverName: '家庭影院',
              serverAddress: 'https://lan.example.invalid:8096',
              addresses: [
                ServerAddressEntry(
                  id: 'a1',
                  url: 'https://lan.example.invalid:8096',
                  label: '局域网',
                ),
                ServerAddressEntry(
                  id: 'a2',
                  url: 'http://192.0.2.1:8096',
                  label: '备用',
                ),
              ],
              activeAddress: ServerAddressEntry(
                id: 'a1',
                url: 'https://lan.example.invalid:8096',
                label: '局域网',
              ),
              connection: ConnectionState.connected,
            ),
          );
          final prefs = _InteractiveFakePreferences(const LocalPreferences());
          final data = _InteractiveFakeData(prefs);
          final services = EmbyViewServices(
            accounts: accounts,
            preferences: prefs,
            data: data,
          );
          final logic = SettingsLogic(
            services: services,
            diagnosticsExporter: EvDiagnosticsExporter(
              logDirectoriesLoader: () async => const [],
              recentInMemoryEntriesLoader: () => const [],
            ),
          );
          addTearDown(() async {
            logic.dispose();
            await prefs.close();
            await accounts.close();
          });
          await logic.load();

          await tester.pumpWidget(
            _wrapViewport(
              PhoneSettingsView(
                key: ValueKey(mode),
                services: services,
                settingsLogic: logic,
              ),
              size: const Size(411, 914),
              themeMode: mode,
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('ev_phone_settings_sec_account')),
          );
          await tester.pumpAndSettle();

          // Item 2: Both section headers share identical left edge (20dp) & small bold muted style
          final h1 = find.text('服务器');
          final h2 = find.text('这台手机上保存的账号');
          expect(h1, findsOneWidget);
          expect(h2, findsOneWidget);
          expect(tester.getTopLeft(h1).dx, closeTo(20.0, 0.5));
          expect(tester.getTopLeft(h2).dx, closeTo(20.0, 0.5));
          final h1Style = tester.widget<Text>(h1).style!;
          final h2Style = tester.widget<Text>(h2).style!;
          expect(h1Style.fontSize, 15);
          expect(h2Style.fontSize, 15);
          expect(h1Style.fontWeight, FontWeight.w600);
          expect(h2Style.fontWeight, FontWeight.w600);

          // Item 3: No drag handle icon, and URL text left edges align across active & inactive rows
          final dragIcons = tester
              .widgetList<EvIcon>(find.byType(EvIcon))
              .where((i) => i.icon == EvIcons.drag);
          expect(dragIcons, isEmpty);
          final url1Dx = tester.getTopLeft(find.text('https://lan.example.invalid:8096')).dx;
          final url2Dx = tester.getTopLeft(find.text('192.0.2.1:8096')).dx;
          expect(url1Dx, closeTo(url2Dx, 0.5));

          // Item 4: Move buttons use rotated EvIcons.right (quarterTurns 3 / 1), not arrowUp/arrowDown
          final upIcon = tester.widget<EvIcon>(
            find.descendant(
              of: find.byKey(const Key('ev_phone_addr_up_a2')),
              matching: find.byType(EvIcon),
            ),
          );
          final upRot = tester.widget<RotatedBox>(
            find.descendant(
              of: find.byKey(const Key('ev_phone_addr_up_a2')),
              matching: find.byType(RotatedBox),
            ),
          );
          final downIcon = tester.widget<EvIcon>(
            find.descendant(
              of: find.byKey(const Key('ev_phone_addr_down_a1')),
              matching: find.byType(EvIcon),
            ),
          );
          final downRot = tester.widget<RotatedBox>(
            find.descendant(
              of: find.byKey(const Key('ev_phone_addr_down_a1')),
              matching: find.byType(RotatedBox),
            ),
          );
          expect(upIcon.icon, EvIcons.right);
          expect(upRot.quarterTurns, 3);
          expect(downIcon.icon, EvIcons.right);
          expect(downRot.quarterTurns, 1);

          // Item 5: Phone copy uses 「密码已保存」 instead of 「密码存在钥匙串」
          expect(find.textContaining('密码已保存'), findsOneWidget);
          expect(find.textContaining('钥匙串'), findsNothing);
        }
      },
    );

    testWidgets(
      '返修1：设置页右箭头加大且无底部渐隐遮挡、纸面标题/排标题加粗无衬线、纸面搜索带橙点',
      (tester) async {
        // Item 1 & 7: Settings root chevron enlarged to 20dp and no PhoneBottomFade
        await tester.pumpWidget(
          _wrapViewport(
            const PhoneSettingsPage(
              state: PhoneSettingsState(
                profileId: 'u1',
                profileName: '测试用户',
                serverName: '家庭影院',
              ),
            ),
            size: const Size(411, 914),
            themeMode: ThemeMode.paper,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PhoneBottomFade), findsNothing);
        final chevrons = tester
            .widgetList<EvIcon>(find.byType(EvIcon))
            .where((i) => i.icon == EvIcons.right)
            .toList();
        expect(chevrons, isNotEmpty);
        for (final c in chevrons) {
          expect(c.size, greaterThanOrEqualTo(20.0));
        }

        // Items 13 & 14: Paper PhoneText.title & section use bold sans-serif; cinema unchanged
        const paper = EvTheme.paper;
        const cinema = EvTheme.cinema;
        expect(PhoneText.title(paper).fontWeight, FontWeight.w700);
        expect(PhoneText.title(paper).fontFamily, paper.bodyStyle(30).fontFamily);
        expect(PhoneText.section(paper).fontWeight, FontWeight.w600);
        expect(PhoneText.section(paper).fontSize, 19);
        expect(PhoneText.section(paper).fontFamily, paper.bodyStyle(19).fontFamily);
        expect(PhoneText.title(cinema).fontWeight, FontWeight.w700);
        expect(PhoneText.section(cinema).fontSize, 20);

        // Item 16: Paper top bar search icon activates built-in orange dot; cinema keeps active=false
        for (final mode in [ThemeMode.paper, ThemeMode.cinema]) {
          await tester.pumpWidget(
            _wrapViewport(
              const PhoneTopBar(
                config: PhoneTopBarConfig(
                  profileId: 'u1',
                  segments: [
                    PhoneTopBarSegment(id: 'home', label: '首页', selected: true),
                  ],
                ),
              ),
              size: const Size(411, 914),
              themeMode: mode,
            ),
          );
          await tester.pumpAndSettle();
          final searchIcon = tester.widget<EvIcon>(
            find.descendant(
              of: find.byKey(const Key('ev_phone_top_search')),
              matching: find.byType(EvIcon),
            ),
          );
          expect(searchIcon.icon, EvIcons.navSearch);
          expect(searchIcon.active, mode == ThemeMode.paper);
        }
      },
    );
  });

  group('手机头像：顶栏、设置页头部、账号列表', () {
    test('片长统一按分钟写', () {
      expect(runtimeLabel(const Duration(minutes: 117)), '117 分钟');
      expect(runtimeLabel(const Duration(minutes: 120)), '120 分钟');
      expect(runtimeLabel(const Duration(minutes: 45)), '45 分钟');
    });

    testWidgets('没有图、加载中、加载失败时画涂鸦脸，加载完换成头像', (tester) async {
      final picture = (await tester.runAsync(() => createTestImage(width: 8, height: 8)))!;
      Future<void> pump(ImageProvider<Object>? image) => tester.pumpWidget(
        _wrapViewport(
          Center(child: PhoneAvatar(profileId: 'u1', image: image, size: 52)),
          size: const Size(411, 914),
        ),
      );

      await pump(null);
      expect(find.byType(EvIcon), findsOneWidget);
      expect(find.byType(Image), findsNothing);

      final loading = _ManualImage();
      await pump(loading);
      expect(find.byType(EvIcon), findsOneWidget);
      loading.complete(picture);
      await tester.pump();
      await tester.pump();
      expect(find.byType(EvIcon), findsNothing);
      expect(tester.getSize(find.byType(PhoneAvatar)), const Size(52, 52));

      final broken = _ManualImage();
      await pump(broken);
      expect(find.byType(EvIcon), findsOneWidget);
      broken.fail();
      await tester.pump();
      await tester.pump();
      expect(find.byType(EvIcon), findsOneWidget);
    });

    testWidgets('头像晚到、切换用户、去掉头像后，三处都跟着变', (tester) async {
      const plain = AccountProfile(id: 'u1', displayName: '甲', serverId: 's1');
      final first = _FakeAvatar('u1|t1'), second = _FakeAvatar('u2|t1');
      final u1 = AccountProfile(id: 'u1', displayName: '甲', serverId: 's1', avatar: first);
      final u2 = AccountProfile(id: 'u2', displayName: '乙', serverId: 's1', avatar: second);
      AccountSnapshot signedIn(AccountProfile current, List<AccountProfile> profiles) => AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: current,
        profiles: profiles,
        serverName: '家庭影院',
      );
      final prefs = _InteractiveFakePreferences(const LocalPreferences());
      final accounts = _InteractiveFakeAccounts(signedIn(plain, const [plain]));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
      });
      await tester.pumpWidget(
        _wrapViewport(
          EvPhoneHost(
            services: EmbyViewServices(
              accounts: accounts,
              preferences: prefs,
              data: _InteractiveFakeData(prefs),
            ),
            initialRoute: '/embyview/home',
          ),
          size: const Size(411, 914),
        ),
      );
      await tester.pumpAndSettle();

      Finder within(Key key) => find.descendant(of: find.byKey(key), matching: find.byType(PhoneAvatar));
      PhoneAvatar top() => tester.widget(within(const Key('ev_phone_top_avatar')));
      expect((top().profileId, top().image), ('u1', null));

      // 编号没变，只是头像同步回来了。
      accounts._emit(signedIn(u1, [u1]));
      await tester.pump();
      expect((top().profileId, top().image), ('u1', first.image));

      accounts._emit(signedIn(u2, [u1, u2]));
      await tester.pump();
      expect((top().profileId, top().image), ('u2', second.image));

      await tester.tap(find.byKey(const Key('ev_phone_top_avatar')));
      await tester.pumpAndSettle();
      PhoneAvatar header() => tester.widget(within(const Key('ev_phone_settings_scroll')));
      expect((header().profileId, header().image), ('u2', second.image));
      accounts._emit(signedIn(u1, [u1, u2]));
      await tester.pump();
      expect((header().profileId, header().image), ('u1', first.image));

      await tester.tap(find.byKey(const Key('ev_phone_settings_sec_account')));
      await tester.pumpAndSettle();
      PhoneAvatar row(String id) =>
          tester.widget(within(Key('ev_phone_account_row_$id')));
      expect(row('u1').image, first.image);
      expect(row('u2').image, second.image);
      accounts._emit(signedIn(plain, [plain, u2]));
      await tester.pump();
      expect(row('u1').image, isNull);
      expect(row('u2').image, second.image);
    });
  });
}

class _FakeAvatar extends Fake implements ArtworkRef {
  _FakeAvatar(this.cacheKey);
  @override
  final String cacheKey;
  @override
  final ImageProvider<Object> image = _ManualImage();
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
}

class _ManualImage extends ImageProvider<_ManualImage> {
  final _done = Completer<ImageInfo>();
  void complete(ui.Image image) => _done.complete(ImageInfo(image: image));
  void fail() => _done.completeError(StateError('avatar'));

  @override
  Future<_ManualImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_ManualImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_done.future);
}
