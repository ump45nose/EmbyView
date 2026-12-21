import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/embyview/ui/components/ev_featured_wall.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_page.dart';
import 'package:moonfin/embyview/ui/home/ev_home_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_page.dart';
import 'package:moonfin/embyview/ui/shell/ev_side_rail.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage_controller.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArtRef implements ArtworkRef {
  _FakeArtRef(this.id, {this.portrait = false})
    : cacheKey = 'glass_test_$id',
      image = MemoryImage(_kPngBytes);
  final bool portrait;
  @override
  final String id;
  @override
  final String cacheKey;
  @override
  final ImageProvider<Object> image;
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override
  double? get aspectRatio => portrait ? 2 / 3 : 16 / 9;
  @override
  int? get width => portrait ? 400 : 800;
  @override
  int? get height => portrait ? 600 : 450;
}

ArtworkPlan _art(String id, {bool blurred = false, bool portrait = false}) =>
    ArtworkPlan(
      layers: [
        ArtworkLayer(
          source: _FakeArtRef(id, portrait: portrait),
          fit: ArtworkFit.cover,
          blurred: blurred,
        ),
      ],
      fallbackTitle: id,
    );

MediaCard _card(String id, String title) => MediaCard(
  id: id,
  title: title,
  kind: MediaKind.movie,
  libraryId: 'movies',
  year: 2025,
  score: 8.5,
  art: CardArtwork(
    poster: _art('p_$id', portrait: true),
    landscape: _art('l_$id'),
    stage: _art('s_$id', blurred: true),
    logo: _FakeArtRef('logo_$id'),
  ),
);

class _FakePrefs implements EmbyViewPreferences {
  _FakePrefs([LocalPreferences initial = const LocalPreferences()])
    : _current = initial;
  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();
  @override
  LocalPreferences get current => _current;
  @override
  Stream<LocalPreferences> get changes => _changes.stream;
  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {};
  @override
  Future<MediaFolderStatus> mediaFolderStatus() async =>
      const MediaFolderStatus(state: MediaFolderState.unconfigured);
  Future<void> close() => _changes.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  final _snapshot = const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'sfw', displayName: 'Tester'),
    profiles: [AccountProfile(id: 'sfw', displayName: 'Tester')],
    sessionId: 'sess-glass',
  );
  final _changes = StreamController<AccountSnapshot>.broadcast();
  @override
  AccountSnapshot get snapshot => _snapshot;
  @override
  Stream<AccountSnapshot> get changes => _changes.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  Future<void> close() => _changes.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  Future<void> close() => _changes.close();
}

class _FakeWallListing implements WallListing {
  _FakeWallListing(this.items);
  final List<MediaCard> items;
  @override
  WallInfo get info => WallInfo(
    total: items.length,
    letterOffsets: const {'A': 0},
  );
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    final end = (offset + limit).clamp(0, items.length);
    return Page(
      items: items.sublist(offset.clamp(0, items.length), end),
      total: items.length,
    );
  }

  @override
  Future<int?> firstIndexForInitial(String letter) async => 0;
  @override
  Future<void> close() async {}
}

class _FakeData implements EmbyViewData {
  final _cards = [
    _card('m1', '测试电影 1'),
    _card('m2', '测试电影 2'),
    _card('m3', '测试电影 3'),
    _card('m4', '测试电影 4'),
  ];
  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => HomeData(
    recommendations: [
      HomeRecommendation(
        card: _cards.first,
        reason: RecommendationReason.values.first,
      ),
    ],
    recentMovies: HomeShelf(
      id: 'movies',
      title: '电影',
      items: _cards,
    ),
  );
  @override
  Future<WallListing> openWall(WallQuery query) async =>
      _FakeWallListing(_cards);
  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets(
    genres: [],
    years: [],
    technologies: [],
  );
  @override
  Future<MediaDetail> detail(String itemId) async => MediaDetail(
    card: _cards.first,
    tagline: '测试标语',
  );
  @override
  Future<List<ZoneTile>> zones() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WallQuery _wallQuery() => (
  scope: const WallScope.zone('movies'),
  sort: WallSort.title,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

Widget _wrapScoped({
  required EmbyViewServices services,
  required EvStageController stage,
  required Immersion immersion,
  required EvShellController shell,
  required Widget child,
  EvSizeClass sizeClass = EvSizeClass.desk,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: EvThemeScope(
      preferences: services.preferences,
      sizeClass: sizeClass,
      child: EvScope(
        services: services,
        stage: stage,
        immersion: immersion,
        shell: shell,
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalPreferences.glassBlur', () {
    test('defaults to true and participates in copyWith, ==, and hashCode', () {
      const a = LocalPreferences();
      expect(a.glassBlur, isTrue);

      final b = a.copyWith(glassBlur: false);
      expect(b.glassBlur, isFalse);
      expect(b == a, isFalse);
      expect(b.hashCode == a.hashCode, isFalse);

      final c = b.copyWith(glassBlur: true);
      expect(c.glassBlur, isTrue);
      expect(c, equals(a));
      expect(c.hashCode, equals(a.hashCode));
    });

    test('persists glassBlur across MachinePreferences open/close round-trip', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      const folderChannel = MethodChannel('embyview/media_folder_glass_test');
      const smbChannel = MethodChannel('embyview/smb_glass_test');

      final p1 = await MachinePreferences.open(
        store: store,
        folder: folderChannel,
        smbChannel: smbChannel,
        useSmb: false,
      );
      expect(p1.current.glassBlur, isTrue);

      await p1.update(p1.current.copyWith(glassBlur: false));
      expect(p1.current.glassBlur, isFalse);
      await p1.close();

      final p2 = await MachinePreferences.open(
        store: store,
        folder: folderChannel,
        smbChannel: smbChannel,
        useSmb: false,
      );
      expect(p2.current.glassBlur, isFalse);

      await p2.update(p2.current.copyWith(glassBlur: true));
      await p2.close();

      final p3 = await MachinePreferences.open(
        store: store,
        folder: folderChannel,
        smbChannel: smbChannel,
        useSmb: false,
      );
      expect(p3.current.glassBlur, isTrue);
      await p3.close();
    });
  });

  group('Glass blur toggle rendering (desk & big)', () {
    for (final tier in [
      (name: 'desk', size: const Size(1440, 900), sizeClass: EvSizeClass.desk),
      (name: 'big', size: const Size(1920, 1080), sizeClass: EvSizeClass.big),
    ]) {
      testWidgets(
        '${tier.name}: Home, Wall, Detail, Settings, expanded SideRail, FeaturedWall emit 0 BackdropFilter & 0 ImageFiltered when OFF',
        (tester) async {
          tester.view.physicalSize = tier.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final prefs = _FakePrefs(const LocalPreferences(glassBlur: true));
          final accounts = _FakeAccounts();
          final data = _FakeData();
          final immersionPlayback = _FakeImmersion();
          final services = EmbyViewServices(
            preferences: prefs,
            accounts: accounts,
            data: data,
            immersion: immersionPlayback,
            sessionId: 'sess-glass-${tier.name}',
          );
          final stage = EvStageController()
            ..setBaseBackdrop(_art('stage_bg', blurred: true))
            ..setMode(EvStageMode.ambient);
          final shell = EvShellController();
          final immersion = Immersion(stage: stage, services: services);
          final navLogic = NavLogic(data: data)..expandRail();
          addTearDown(() async {
            navLogic.dispose();
            immersion.dispose();
            shell.dispose();
            stage.dispose();
            await immersionPlayback.close();
            await accounts.close();
            await prefs.close();
          });

          Widget host(Widget child) => _wrapScoped(
            services: services,
            stage: stage,
            immersion: immersion,
            shell: shell,
            sizeClass: tier.sizeClass,
            child: child,
          );

          // 1. Expanded SideRail + EvStage + EvGlass + EvButton (ON -> OFF live)
          await tester.pumpWidget(
            host(
              Stack(
                children: [
                  EvStage(controller: stage),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const EvGlass(child: SizedBox(width: 120, height: 60)),
                        EvButton.ghost(label: '按钮', onPressed: () {}),
                      ],
                    ),
                  ),
                  EvSideRail(navLogic: navLogic),
                ],
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(BackdropFilter), findsAtLeastNWidgets(1));

          await prefs.update(prefs.current.copyWith(glassBlur: false));
          await tester.pumpAndSettle();
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);

          // 2. Featured wall (ON -> OFF)
          final spreads = [
            FeatureSpread(
              feature: HomeFeature.values[0],
              posters: data._cards,
              total: data._cards.length,
              query: _wallQuery(),
            ),
            FeatureSpread(
              feature: HomeFeature.values[1],
              posters: data._cards,
              total: data._cards.length,
              query: _wallQuery(),
            ),
          ];
          await prefs.update(prefs.current.copyWith(glassBlur: true));
          await tester.pumpWidget(
            host(
              Center(
                child: SizedBox(
                  height: 460,
                  child: EvFeaturedWall(
                    groups: spreads,
                    enableAnimations: false,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.byType(BackdropFilter), findsAtLeastNWidgets(1));

          await prefs.update(prefs.current.copyWith(glassBlur: false));
          await tester.pumpAndSettle();
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);

          // 3. Home (OFF)
          await tester.pumpWidget(
            host(
              const EvHomePage(enableAnimations: false, enableAutoRetry: false),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);

          // 4. Wall (OFF)
          await tester.pumpWidget(
            host(EvWallPage(initialQuery: _wallQuery(), title: '电影')),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);

          // 5. Detail (OFF)
          await tester.pumpWidget(
            host(const EvDetailPage(itemId: 'm1', enableAnimations: false)),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);

          // 6. Settings Look (ON -> tap toggle -> OFF live)
          await prefs.update(prefs.current.copyWith(glassBlur: true));
          await tester.pumpWidget(
            host(const EvSettingsPage(initialSection: EvSettingsSection.look)),
          );
          await tester.pumpAndSettle();
          final toggle = find.byKey(const Key('ev_toggle_glass_blur'));
          expect(toggle, findsOneWidget);
          await tester.ensureVisible(toggle);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(prefs.current.glassBlur, isFalse);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(ImageFiltered), findsNothing);
        },
      );
    }

    testWidgets('Phone shell & appearance settings emit 0 BackdropFilter & 0 ImageFiltered when OFF', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final prefs = _FakePrefs(const LocalPreferences(glassBlur: true));
      addTearDown(prefs.close);

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: EvThemeScope(
            preferences: prefs,
            sizeClass: EvSizeClass.phone,
            child: PhoneShellScaffold(
              showTopBar: true,
              topBarConfig: PhoneTopBarConfig(
                segments: const [
                  PhoneTopBarSegment(id: 'home', label: '首页', selected: true),
                  PhoneTopBarSegment(id: 'fav', label: '收藏', selected: false),
                ],
                onSelectSegment: (_) {},
                onOpenDrawer: () {},
                onOpenSearch: () {},
              ),
              body: const Center(
                child: PhoneGlass(child: SizedBox(width: 140, height: 56)),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(BackdropFilter), findsAtLeastNWidgets(1));

      await prefs.update(prefs.current.copyWith(glassBlur: false));
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);

      // Phone appearance settings toggle
      bool? latest;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: EvThemeScope(
            preferences: prefs,
            sizeClass: EvSizeClass.phone,
            child: Scaffold(
              body: PhoneAppearanceSettingsPage(
                themeMode: ThemeMode.cinema,
                glassBlur: true,
                tabBarMode: PhoneTabBarMode.iconAndText,
                seriesSort: ShelfSort.added,
                onGlassBlurChanged: (v) => latest = v,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('ev_toggle_glass_blur'));
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(latest, isFalse);
    });
  });

  group('Glass top-edge highlight removal (desk & big)', () {
    for (final tier in [
      (name: 'desk', size: const Size(1440, 900), sizeClass: EvSizeClass.desk),
      (name: 'big', size: const Size(1920, 1080), sizeClass: EvSizeClass.big),
    ]) {
      testWidgets(
        '${tier.name}: EvGlass and round/pill EvButton emit no 1px top white highlight layer in cinema blur mode',
        (tester) async {
          tester.view.physicalSize = tier.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final prefs = _FakePrefs(
            const LocalPreferences(theme: ThemeMode.cinema, glassBlur: true),
          );
          addTearDown(prefs.close);

          const glassKey = Key('test_ev_glass');
          const roundBtnKey = Key('test_ev_round_glass_btn');
          const pillBtnKey = Key('test_ev_pill_glass_btn');

          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              home: EvThemeScope(
                preferences: prefs,
                sizeClass: tier.sizeClass,
                child: Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const EvGlass(
                          key: glassKey,
                          child: SizedBox(width: 160, height: 80),
                        ),
                        const SizedBox(height: 16),
                        EvButton.ghost(
                          key: roundBtnKey,
                          round: true,
                          icon: EvIcons.x,
                          onPressed: () {},
                        ),
                        const SizedBox(height: 16),
                        EvButton.ghost(
                          key: pillBtnKey,
                          icon: EvIcons.search,
                          label: '搜索',
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final key in [glassKey, roundBtnKey, pillBtnKey]) {
            final root = find.byKey(key);
            expect(root, findsOneWidget);
            expect(
              find.descendant(of: root, matching: find.byType(BackdropFilter)),
              findsOneWidget,
            );

            final topEdgePositioned = tester
                .widgetList<Positioned>(
                  find.descendant(of: root, matching: find.byType(Positioned)),
                )
                .where((p) => p.top == 0 && p.height == 1);
            expect(topEdgePositioned, isEmpty);

            final translucentWhiteBoxes = tester
                .widgetList<ColoredBox>(
                  find.descendant(of: root, matching: find.byType(ColoredBox)),
                )
                .where((box) {
                  final c = box.color;
                  return c.r > 0.9 && c.g > 0.9 && c.b > 0.9 && c.a > 0 && c.a < 1;
                });
            expect(translucentWhiteBoxes, isEmpty);
          }
        },
      );
    }
  });
}
