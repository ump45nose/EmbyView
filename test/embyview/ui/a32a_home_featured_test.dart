import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide ConnectionState, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/home/featured_wall_logic.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/playback/playback_events.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/home/ev_hero.dart';
import 'package:moonfin/embyview/ui/home/ev_home_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/onboard/ev_onboarding_card.dart';
import 'package:moonfin/embyview/ui/shell/ev_zone_hint_toast.dart';

final Uint8List _kPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles({this.supportsLocalAsr = false});

  @override
  final bool supportsLocalAsr;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeArt implements ArtworkRef {
  _FakeArt(this.id, {this.aspectRatio = 2 / 3, this.width = 600, this.height = 900})
    : cacheKey = 'a32a_$id',
      image = MemoryImage(_kPng);

  @override
  final String id;
  @override
  final String cacheKey;
  @override
  final ImageProvider<Object> image;
  @override
  final double? aspectRatio;
  @override
  final int? width;
  @override
  final int? height;

  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
}

MediaCard _card(
  String id,
  String title, {
  MediaKind kind = MediaKind.movie,
  bool withLogo = false,
  int? seasonNumber,
  int? episodeNumber,
  Duration? duration = const Duration(minutes: 100),
}) {
  final poster = _FakeArt('p_$id');
  final bg = _FakeArt('bg_$id', aspectRatio: 16 / 9, width: 1920, height: 1080);
  final logo = withLogo ? _FakeArt('logo_$id', aspectRatio: 2.2, width: 800, height: 360) : null;
  return MediaCard(
    id: id,
    kind: kind,
    title: title,
    year: 2024,
    score: 8.6,
    duration: duration,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    overview: '这是一段用来测试首屏大图排版的简介文案，最多显示两行，超出部分自动省略。',
    art: CardArtwork(
      poster: ArtworkPlan(layers: [ArtworkLayer(source: poster, fit: ArtworkFit.cover)], fallbackTitle: title),
      landscape: ArtworkPlan(layers: [ArtworkLayer(source: bg, fit: ArtworkFit.cover)], fallbackTitle: title),
      stage: ArtworkPlan(layers: [ArtworkLayer(source: bg, fit: ArtworkFit.cover)], fallbackTitle: title),
      logo: logo,
    ),
  );
}

WallQuery _fq(HomeFeature f) => (
  scope: WallScope.feature(f),
  sort: WallSort.score,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

List<FeatureSpread> _sixGroups() => [
  for (final f in kFeaturedWallOrder)
    FeatureSpread(
      feature: f,
      posters: [for (var i = 0; i < 6; i++) _card('${f.name}_$i', '${featuredWallTitle(f)} $i')],
      total: 12,
      query: _fq(f),
    ),
];

class _FakePrefs implements EmbyViewPreferences {
  _FakePrefs([LocalPreferences initial = const LocalPreferences()]) : _cur = initial;
  LocalPreferences _cur;
  final _ctrl = StreamController<LocalPreferences>.broadcast();
  @override
  LocalPreferences get current => _cur;
  @override
  Stream<LocalPreferences> get changes => _ctrl.stream;
  @override
  Future<void> update(LocalPreferences v) async {
    _cur = v;
    _ctrl.add(v);
  }
  @override
  Future<bool> authorizeMediaFolder({required String embyRoot}) async => true;
  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => _cur.mediaFolder;
  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {};
  Future<void> close() => _ctrl.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  final _c = StreamController<AccountSnapshot>.broadcast();
  final _n = StreamController<ConnectionNoticeEvent>.broadcast();
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'u1', displayName: 'sfw', serverId: 's1'),
    serverName: 'NAS',
    connection: ConnectionState.connected,
    sessionId: 'sess-1',
  );
  @override
  Stream<AccountSnapshot> get changes => _c.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _n.stream;
  Future<void> close() async {
    await _c.close();
    await _n.close();
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeData implements EmbyViewData {
  _FakeData(this.homeData);
  final HomeData homeData;
  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => homeData;
  @override
  Future<List<ZoneTile>> zones() async => homeData.zones;
  @override
  Future<ZoneRailInfo> zoneRail(String zoneId, {bool refresh = false}) async =>
      ZoneRailInfo(genres: const [], addedLast7Days: 0);
  @override
  Future<Map<String, ZoneRailInfo>> zoneRails(Iterable<String> ids) async => {
    for (final id in ids) id: ZoneRailInfo(genres: const [], addedLast7Days: 0),
  };
  @override
  Future<bool> setFavorite(String itemId, bool favorite) async => favorite;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('A3-2a FeaturedWallLogic & EvFeaturedWall (G8)', () {
    test('six groups follow canonical order and <= 4-char titles', () {
      expect(kFeaturedWallOrder.length, 6);
      for (final f in kFeaturedWallOrder) {
        final t = featuredWallTitle(f);
        expect(t.replaceAll(' ', '').length, lessThanOrEqualTo(4), reason: '$f title "$t" exceeds 4 chars');
      }
      expect(
        kFeaturedWallOrder.map(featuredWallTitle).toList(),
        ['高分未看', '4K 杜比', '两小时内', '外语原声', '全景声', '久藏未看'],
      );
    });

    test('FeaturedWallLogic handles auto-advance, manual lock, and hover/focus/viewport pause', () {
      final logic = FeaturedWallLogic(groups: _sixGroups());
      addTearDown(logic.dispose);

      expect(logic.activeGroup!.feature, HomeFeature.topUnwatched);
      expect(logic.showCountdownRing, isTrue);
      expect(logic.shouldTickCountdown, isTrue);
      expect(logic.shouldAnimateWall, isTrue);

      // Focus pauses countdown and wall animation.
      logic.setFocused(true);
      expect(logic.shouldTickCountdown, isFalse);
      expect(logic.shouldAnimateWall, isFalse);
      logic.onCountdownCompleted();
      expect(logic.activeGroup!.feature, HomeFeature.topUnwatched);

      // Unfocus resumes; viewport off-screen pauses again.
      logic.setFocused(false);
      expect(logic.shouldTickCountdown, isTrue);
      logic.setInViewport(false);
      expect(logic.shouldTickCountdown, isFalse);
      expect(logic.shouldAnimateWall, isFalse);

      // Back in viewport -> countdown completes and auto-advances to 4K 杜比.
      logic.setInViewport(true);
      logic.onCountdownCompleted();
      expect(logic.activeGroup!.feature, HomeFeature.uhdDolbyVision);

      // Manual switch locks out future auto-advance and hides countdown ring.
      logic.step(1, manual: true);
      expect(logic.activeGroup!.feature, HomeFeature.shortHighRated);
      expect(logic.manualSwitched, isTrue);
      expect(logic.showCountdownRing, isFalse);
      expect(logic.shouldTickCountdown, isFalse);
      logic.onCountdownCompleted();
      expect(logic.activeGroup!.feature, HomeFeature.shortHighRated);
    });

    testWidgets('EvFeaturedWall 8s auto-advance, manual → lock, focus/hover pause, ← rail & OK open wall', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      FeatureSpread? opened;
      var railOpened = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1440, 900)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              child: Scaffold(
                body: Center(
                  child: EvFeaturedWall(
                    groups: _sixGroups(),
                    focusNode: focusNode,
                    onOpenGroup: (g) => opened = g,
                    onOpenRail: () => railOpened++,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final wallState = tester.state<EvFeaturedWallState>(find.byType(EvFeaturedWall));
      expect(find.text('高分未看'), findsOneWidget);
      expect(find.byKey(const Key('ev_featured_wall_countdown')), findsOneWidget);
      expect(wallState.isCountdownRunning, isTrue);
      expect(wallState.isWallAnimating, isTrue);

      // After 8s, auto-advances to 4K 杜比.
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('4K 杜比'), findsOneWidget);

      // Focusing the wall pauses both countdown and wall scroll tickers.
      focusNode.requestFocus();
      await tester.pump();
      expect(wallState.isCountdownRunning, isFalse);
      expect(wallState.isWallAnimating, isFalse);

      // Pressing → manually switches to 两小时内 and permanently hides countdown ring.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('两小时内'), findsOneWidget);
      expect(find.byKey(const Key('ev_featured_wall_countdown')), findsNothing);

      // Pressing ← opens left rail; pressing Enter opens active group wall.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(railOpened, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(opened?.feature, HomeFeature.shortHighRated);
    });
  });

  group('A3-2a Hero + First-row key sequence, shelf without counts, big-screen logo & onboarding', () {
    testWidgets('complete key sequence: entry ▶ -> ←→ in actions -> ← rail -> ↓ lead row -> → switch hero -> ↓ next row -> ↑ ▶', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ep1 = _card('ep1', '葬送的芙莉莲', kind: MediaKind.episode, seasonNumber: 1, episodeNumber: 9, duration: const Duration(minutes: 24));
      final m2 = _card('m2', '星际穿越', duration: const Duration(minutes: 169));
      final homeData = HomeData(
        zones: const [ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 10, unit: '部')],
        continueWatching: [
          ResumeCard(card: ep1, target: const PlayTarget(itemId: 'ep1', episodeNumber: 9), position: const Duration(minutes: 15), duration: const Duration(minutes: 24)),
          ResumeCard(card: m2, target: const PlayTarget(itemId: 'm2'), position: const Duration(minutes: 40), duration: const Duration(minutes: 169)),
        ],
        featuredGroups: _sixGroups(),
        recentMovies: HomeShelf(id: 'recent', title: '电影', items: [_card('r1', '沙丘')]),
      );

      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final data = _FakeData(homeData);
      final events = PlaybackEventBus();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess-1',
        data: data,
        playbackEvents: events,
      );
      final stage = EvStageController();
      final immersion = Immersion(stage: stage, services: services);
      final shell = EvShellController(zones: homeData.zones);
      addTearDown(() async {
        immersion.dispose();
        stage.dispose();
        shell.dispose();
        await events.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1440, 900)),
            child: Scaffold(
              body: EvShell(
                services: services,
                controller: shell,
                stage: stage,
                immersion: immersion,
                configureWindow: false,
                enableStageMotion: false,
                homeBuilder: (_) => const EvHomePage(enableAnimations: false),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Entry focus is on hero ▶; resume line displays S1 E9 · 剩 9 分钟; ↺ is shown.
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvPlayButton>(),
        isNotNull,
      );
      expect(find.byKey(const Key('ev_hero_resume_line')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('ev_hero_resume_line'))).data,
        'S1 E9 · 剩 9 分钟',
      );
      expect(find.byKey(const Key('ev_hero_dots')), findsNothing);

      // 2. ← → stays within EvMediaActions (▶ -> ↺ -> ⓘ -> ♥ -> ⬇ -> stays on ⬇).
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvMediaActions>(),
        isNotNull,
      );

      // Move back left to ▶, then one more ← expands left rail.
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
      }
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvPlayButton>(),
        isNotNull,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(shell.navLogic?.state.railMode, NavRailMode.expanded);

      // Collapse rail and focus back on hero ▶.
      shell.navLogic?.collapseRail();
      await tester.pumpAndSettle();
      shell.onFocusPrimaryAction?.call();
      await tester.pump();

      // 3. ↓ falls onto continueWatching[0] (ep1) without scrolling down.
      final scroller = tester.widget<ScrollView>(find.byKey(const Key('ev_home_scroller'))).controller!;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(scroller.offset, closeTo(0.0, 0.5));
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id,
        'ep1',
      );

      // 4. → in first row moves to m2 and hero immediately switches to 星际穿越.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id,
        'm2',
      );
      expect(
        find.descendant(of: find.byKey(const Key('ev_hero')), matching: find.text('星际穿越')),
        findsOneWidget,
      );

      // 5. ↑ returns to hero ▶ (still showing 星际穿越).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvPlayButton>(),
        isNotNull,
      );

      // 6. ↓ returns to currently active lead card (m2), second ↓ moves past first row.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id,
        'm2',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EvCard>()?.card.id,
        isNot('m2'),
      );
      // Featured wall is aligned into full view (neither top nor bottom clipped).
      final wallRect = tester.getRect(find.byKey(const Key('ev_featured_wall')));
      expect(wallRect.top, greaterThanOrEqualTo(0.0));
      expect(wallRect.bottom, lessThanOrEqualTo(900.0));
    });

    testWidgets('big-screen 1920x1080 hero logo is not clipped at top and onboarding footer fits without Mac Whisper copy on Android TV', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Hero logo stays fully within [0, heroHeight] on big screen.
      final logoCard = _card('spidey', '蜘蛛侠：英雄远征', withLogo: true);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              child: Scaffold(
                body: EvHero(
                  active: HomeRecommendation(
                    card: logoCard,
                    reason: RecommendationReason.continueWatching,
                    resume: ResumeCard(
                      card: logoCard,
                      target: const PlayTarget(itemId: 'spidey'),
                      position: const Duration(minutes: 20),
                      duration: const Duration(minutes: 129),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final logoRect = tester.getRect(find.byKey(const ValueKey<String>('ev_hero_logo_a32a_logo_spidey')));
      expect(logoRect.top, greaterThanOrEqualTo(0.0));
      expect(logoRect.bottom, lessThanOrEqualTo(1080.0));

      // 2. EvOnboardingCard with supportsLocalAsr=false hides local Whisper and keeps footer buttons in viewport.
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess-big-no-asr',
        subtitles: _FakeSubtitles(supportsLocalAsr: false),
      );
      final stage = EvStageController();
      final shell = EvShellController();
      final immersion = Immersion(stage: stage, services: services);
      addTearDown(() async {
        immersion.dispose();
        stage.dispose();
        shell.dispose();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              child: EvScope(
                services: services,
                stage: stage,
                immersion: immersion,
                shell: shell,
                child: const Scaffold(
                  body: EvOnboardingCard(
                    demoOverride: EvOnboardingSnapshot.demoInitial(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('字幕存到 NAS'), findsOneWidget);
      expect(find.text('本机听写模型'), findsNothing);
      expect(find.textContaining('这台 Mac'), findsNothing);
      final startBtnRect = tester.getRect(find.byKey(const Key('ev_onboard_start_btn')));
      expect(startBtnRect.bottom, lessThanOrEqualTo(1080.0));
      expect(startBtnRect.top, greaterThanOrEqualTo(0.0));
    });

    testWidgets('EvZoneHintToast stays visible for ~1.4s after paint and then hides', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      const zones = [
        ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 10, unit: '部'),
        ZoneTile(id: 'tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 2, total: 10, unit: '部'),
      ];
      final data = _FakeData(const HomeData(zones: zones));
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess-1',
        data: data,
      );
      final nav = NavLogic(zones: zones, data: data);
      nav.selectChannel(const NavZone('movie'));
      addTearDown(() async {
        nav.dispose();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1440, 900)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              child: Scaffold(body: EvZoneHintToast(navLogic: nav)),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(nav.nextZone(), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final toast = find.byKey(const Key('ev_zone_hint_toast'));
      expect(toast, findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(toast).opacity, 1.0);

      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump();
      expect(tester.widget<AnimatedOpacity>(toast).opacity, 0.0);
    });
  });
}
