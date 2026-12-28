import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/home/ev_home_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_filter_popover.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArtworkRef implements ArtworkRef {
  _FakeArtworkRef(this.id)
    : cacheKey = 'a3b_test_$id',
      image = MemoryImage(_kPngBytes);

  @override
  final String id;
  @override
  final String cacheKey;
  @override
  final ImageProvider<Object> image;
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override
  double? get aspectRatio => 2 / 3;
  @override
  int? get width => 400;
  @override
  int? get height => 600;
}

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

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  final _snapshot = const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'sfw', displayName: 'sfw'),
    profiles: [AccountProfile(id: 'sfw', displayName: 'sfw')],
    sessionId: 'a3b-sess',
  );
  final _changes = StreamController<AccountSnapshot>.broadcast();

  @override
  AccountSnapshot get snapshot => _snapshot;
  @override
  Stream<AccountSnapshot> get changes => _changes.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override
  Future<Uri?> probeAndFailover({
    Duration timeout = const Duration(seconds: 5),
  }) async => null;
  @override
  Future<void> retryConnection() async {}

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingLoginBackend extends EvDemoLoginBackend {
  final List<({String username, String password})> signInCalls = [];
  bool rejectPassword = false;

  @override
  Future<void> signInWithUser({
    required EvConnectedServer server,
    required EvLoginUser user,
    String? password,
  }) async {
    signInCalls.add((username: user.name, password: password ?? ''));
    if (rejectPassword) {
      throw const EvAuthFailure('用户名或密码不正确', kind: EvAuthFailureKind.invalidCredentials);
    }
    await super.signInWithUser(
      server: server,
      user: user,
      password: password,
    );
  }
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
    return Page<MediaCard>(
      items: items.sublist(offset.clamp(0, items.length), end),
      total: items.length,
      nextOffset: end < items.length ? end : null,
    );
  }
}

class _FakeData implements EmbyViewData {
  _FakeData({
    this.wallFailure,
    this.facets = const WallFacets(),
    this.homeCompleter,
  });

  EmbyViewFailure? wallFailure;
  WallFacets facets;
  Completer<HomeData>? homeCompleter;
  int wallCalls = 0;

  @override
  Future<WallListing> openWall(WallQuery query) async {
    wallCalls++;
    if (wallFailure != null) throw wallFailure!;
    return _FakeWallListing([
      MediaCard(
        id: 'm1',
        title: '阿凡达',
        kind: MediaKind.movie,
        art: CardArtwork(
          poster: ArtworkPlan(
            layers: [ArtworkLayer(source: _FakeArtworkRef('m1'))],
          ),
        ),
        year: 2009,
      ),
    ]);
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async {
    if (wallFailure != null) throw wallFailure!;
    return facets;
  }

  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) async {
    if (homeCompleter != null) return homeCompleter!.future;
    return _sampleHome();
  }

  @override
  Future<List<ZoneTile>> zones() async => _sampleHome().zones;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

HomeData _sampleHome() {
  final card = MediaCard(
    id: 'hero-1',
    title: '星际穿越',
    kind: MediaKind.movie,
    art: CardArtwork(
      poster: ArtworkPlan(
        layers: [ArtworkLayer(source: _FakeArtworkRef('hero-1-p'))],
      ),
      stage: ArtworkPlan(
        layers: [ArtworkLayer(source: _FakeArtworkRef('hero-1-b'))],
      ),
    ),
    year: 2014,
  );
  return HomeData(
    recommendations: [
      HomeRecommendation(card: card, reason: RecommendationReason.daily),
    ],
    zones: const [
      ZoneTile(
        id: 'z-movies',
        name: '电影',
        iconKey: 'film',
        colorSlot: 0,
        total: 10,
        unit: '部',
      ),
    ],
  );
}

EmbyViewServices _services({
  required EmbyViewData data,
  required _FakePrefs prefs,
  required _FakeAccounts accounts,
}) => EmbyViewServices(
  data: data,
  accounts: accounts,
  preferences: prefs,
  sessionId: 'a3b-sess',
);

void main() {
  group('A3-B TV blockers', () {
    testWidgets(
      '1. Login password bar supports directional exit to submit button and confirm/IME submit',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final backend = _RecordingLoginBackend();
        const server = EvConnectedServer(
          id: 'srv-1',
          name: '客厅媒体库',
          address: 'http://192.168.1.20:8096',
        );
        const user = EvLoginUser(id: 'u1', name: 'sfw', hasPassword: true);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(1920, 1080),
              disableAnimations: true,
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                sizeClass: EvSizeClass.big,
                child: EvFocusRoot(
                  child: EvLoginPage(
                    backend: backend,
                    initialStep: EvLoginStep.pass,
                    initialServer: server,
                    initialUsers: const [user],
                    initialSelectedUser: user,
                    initialPassword: 'secret',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final editableFinder = find.byKey(const Key('ev_login_password_input'));
        expect(editableFinder, findsOneWidget);
        final editable = tester.widget<EditableText>(editableFinder);
        expect(editable.textInputAction, TextInputAction.go);
        expect(editable.focusNode.hasFocus, isTrue);

        // Right arrow at end of password moves focus to "登录 >" button.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        final submitNode = Focus.of(
          tester.element(find.byKey(const Key('ev_login_submit_btn'))),
        );
        expect(submitNode.hasFocus, isTrue);

        // Return to password input and press TV remote confirm (select) to submit directly.
        editable.focusNode.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(backend.signInCalls, hasLength(1));
        expect(backend.signInCalls.first.password, 'secret');

        // IME action (TextInputAction.go -> onSubmitted) also submits.
        editable.onSubmitted?.call('secret');
        await tester.pump();
        expect(backend.signInCalls, hasLength(2));
      },
    );

    testWidgets(
      '1b. A rejected password on the big screen brings its error into view',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        const users = [
          EvLoginUser(id: 'u1', name: 'sfw', hasPassword: true),
          EvLoginUser(id: 'u2', name: '家人', hasPassword: true),
          EvLoginUser(id: 'u3', name: '访客', hasPassword: false),
        ];

        for (final reduceMotion in [true, false]) {
          await tester.pumpWidget(
            MediaQuery(
              key: ValueKey(reduceMotion),
              data: MediaQueryData(
                size: const Size(1920, 1080),
                disableAnimations: reduceMotion,
              ),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: EvThemeScope(
                  themeMode: ThemeMode.cinema,
                  sizeClass: EvSizeClass.big,
                  child: EvFocusRoot(
                    child: EvLoginPage(
                      backend: _RecordingLoginBackend()..rejectPassword = true,
                      initialStep: EvLoginStep.pass,
                      initialServer: const EvConnectedServer(
                        id: 'srv-1',
                        name: '客厅媒体库',
                        address: 'http://nas.local:8096',
                      ),
                      initialUsers: users,
                      initialSelectedUser: users.first,
                      initialPassword: 'wrong',
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 500));
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }

          const screen = Rect.fromLTWH(0, 0, 1920, 1080);
          for (final key in ['ev_login_auth_error', 'ev_login_password_bar']) {
            final rect = tester.getRect(find.byKey(Key(key)));
            expect(screen.contains(rect.topLeft), isTrue, reason: '$key $rect');
            expect(screen.contains(rect.bottomRight), isTrue, reason: '$key $rect');
          }
        }
      },
    );

    testWidgets(
      '2. Wall error state auto-focuses retry and disables empty sort menu',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = _FakePrefs();
        final accounts = _FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        final data = _FakeData(
          wallFailure: const EmbyViewFailure('无法连接媒体服务器，请重试', retryable: true),
        );
        final services = _services(data: data, prefs: prefs, accounts: accounts);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(1920, 1080),
              disableAnimations: true,
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                sizeClass: EvSizeClass.big,
                child: EvFocusRoot(
                  child: EvScope(
                    services: services,
                    stage: EvStageController(),
                    immersion: Immersion(services: services),
                    shell: EvShellController(),
                    child: EvWallPage(
                      title: '剧集',
                      initialQuery: (
                        scope: const WallScope.zone('z-series'),
                        sort: WallSort.title,
                        sortOrder: null,
                        watched: WatchFilter.all,
                        genreId: null,
                        years: null,
                        technology: null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Retry button is rendered and auto-focused.
        final retryFinder = find.byKey(const Key('ev_wall_error_retry'));
        expect(retryFinder, findsOneWidget);
        final retryFocus = tester.widget<EvButton>(retryFinder).focusNode;
        expect(retryFocus?.hasFocus, isTrue);

        // Sort button is disabled when sort options are empty and tapping does not open empty popover.
        final sortBtn = find.byKey(const Key('ev_wall_sort_button'));
        expect(sortBtn, findsOneWidget);
        await tester.tap(sortBtn);
        await tester.pumpAndSettle();
        expect(find.byType(EvWallSortMenu), findsNothing);

        // Pressing select on focused retry triggers reload.
        final beforeCalls = data.wallCalls;
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(data.wallCalls, greaterThan(beforeCalls));
      },
    );

    testWidgets(
      '3. Wall page handles EvMenuIntent to open filter popover and restores focus on back',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = _FakePrefs();
        final accounts = _FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        final data = _FakeData(
          facets: const WallFacets(
            sorts: [FacetOption(value: WallSort.title, label: '标题')],
            watched: [
              FacetOption(value: WatchFilter.all, label: '全部'),
              FacetOption(value: WatchFilter.unplayed, label: '未看'),
            ],
            genres: [FacetOption(value: 'g1', label: '科幻')],
          ),
        );
        final services = _services(data: data, prefs: prefs, accounts: accounts);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(1920, 1080),
              disableAnimations: true,
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                sizeClass: EvSizeClass.big,
                child: EvFocusRoot(
                  child: EvScope(
                    services: services,
                    stage: EvStageController(),
                    immersion: Immersion(services: services),
                    shell: EvShellController(),
                    child: EvWallPage(
                      title: '电影',
                      initialQuery: (
                        scope: const WallScope.zone('z-movies'),
                        sort: WallSort.title,
                        sortOrder: null,
                        watched: WatchFilter.all,
                        genreId: null,
                        years: null,
                        technology: null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Focus a poster card inside wall page.
        final cardFinder = find.byKey(const ValueKey<String>('ev_wall_card_m1'));
        expect(cardFinder, findsOneWidget);
        FocusScope.of(tester.element(cardFinder)).nextFocus();
        await tester.pump();

        // Press remote Menu key (contextMenu -> EvMenuIntent) to open filter popover.
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
        await tester.pumpAndSettle();
        expect(find.byType(EvWallFilterPopover), findsOneWidget);

        // Focus moved inside the filter popover.
        final primaryCtx = FocusManager.instance.primaryFocus?.context;
        expect(
          primaryCtx?.findAncestorWidgetOfExactType<EvWallFilterPopover>(),
          isNotNull,
        );

        // Press Back (escape -> EvBackIntent) to close filter popover and restore focus to filter button.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(EvWallFilterPopover), findsNothing);
        final filterBtnFocus = FocusManager.instance.primaryFocus;
        expect(filterBtnFocus?.debugLabel, 'ev_wall_filter_focus');
      },
    );

    testWidgets(
      '4. EvShell inner EvThemeScope preserves outer big size class when uiSize is null',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = _FakePrefs(const LocalPreferences(uiSize: null));
        final accounts = _FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        final data = _FakeData();
        final services = _services(data: data, prefs: prefs, accounts: accounts);

        EvSizeClass? observedSizeClass;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(1920, 1080),
              disableAnimations: true,
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: EvScaleScope(
                sizeClass: EvSizeClass.big,
                child: EvShell(
                  services: services,
                  configureWindow: false,
                  enableStageMotion: false,
                  renderGlobalOverlays: false,
                  homeBuilder: (ctx) {
                    observedSizeClass = EvScaleScope.of(ctx);
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(observedSizeClass, EvSizeClass.big);

        // Switching user preference explicitly to desk still takes effect.
        await prefs.update(const LocalPreferences(uiSize: UiSizePreference.desk));
        await tester.pumpAndSettle();
        expect(observedSizeClass, EvSizeClass.desk);
      },
    );

    test('5. ev_learning_tab.dart does not contain bare U+25B6 / U+25C0 glyphs', () {
      final src = File(
        'lib/embyview/ui/player/panel/ev_learning_tab.dart',
      ).readAsStringSync();
      expect(src.contains('\u25B6'), isFalse);
      expect(src.contains('\u25C0'), isFalse);
      expect(src.contains('\u25BA'), isTrue);
    });

    testWidgets(
      '6. Home cold start moves initial focus to hero primary play button instead of top-right search',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = _FakePrefs(const LocalPreferences(uiSize: UiSizePreference.big));
        final accounts = _FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        final homeCompleter = Completer<HomeData>();
        final data = _FakeData(homeCompleter: homeCompleter);
        final services = _services(data: data, prefs: prefs, accounts: accounts);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(1920, 1080),
                disableAnimations: true,
              ),
              child: EvShell(
                services: services,
                configureWindow: false,
                enableStageMotion: false,
                renderGlobalOverlays: false,
                homeBuilder: (_) => const EvHomePage(
                  enableAnimations: false,
                  enableAutoRetry: false,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // During loading, hero is not yet mounted.
        expect(find.byKey(const Key('ev_hero_play_btn')), findsNothing);

        // Complete cold start home load.
        homeCompleter.complete(_sampleHome());
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_hero_play_btn')), findsOneWidget);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'ev_home_hero_play',
        );
      },
    );
  });
}
