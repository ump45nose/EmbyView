import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/learning/ev_vocab_page.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

const _kMotionOutDir = String.fromEnvironment('A7_MOTION_OUT_DIR');

class _FakePrefs implements EmbyViewPreferences {
  _FakePrefs(this._current);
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
  _FakeAccounts()
      : _snapshot = const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: AccountProfile(id: 'sfw', displayName: 'Tester'),
          profiles: [AccountProfile(id: 'sfw', displayName: 'Tester')],
          sessionId: 'a7-test',
        );
  final AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast();
  @override
  AccountSnapshot get snapshot => _snapshot;
  @override
  Stream<AccountSnapshot> get changes => _changes.stream;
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

MediaCard _card(int idx) => MediaCard(
  id: 'm$idx',
  title: '片名 $idx',
  kind: MediaKind.movie,
  year: 2020 + (idx % 6),
  art: CardArtwork(
    poster: ArtworkPlan(layers: const [], fallbackTitle: '片名 $idx'),
    landscape: ArtworkPlan(layers: const [], fallbackTitle: '片名 $idx'),
    stage: ArtworkPlan(layers: const [], fallbackTitle: '片名 $idx'),
  ),
);

class _FakeWallListing implements WallListing {
  _FakeWallListing(this.items);
  final List<MediaCard> items;
  @override
  WallInfo get info => WallInfo(total: items.length);
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    final end = (offset + limit).clamp(0, items.length);
    return Page<MediaCard>(
      items: offset < items.length ? items.sublist(offset, end) : const [],
      total: items.length,
    );
  }
}

class _FakeWallData implements EmbyViewData {
  _FakeWallData() : _items = List.generate(24, _card);
  final List<MediaCard> _items;
  @override
  Future<WallListing> openWall(WallQuery query) async => _FakeWallListing(_items);
  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets(
    genres: [],
    years: [],
    technologies: [],
  );
  @override
  Future<List<ZoneTile>> zones() async => const [
    ZoneTile(id: 'z1', name: '电影', iconKey: 'movie', colorSlot: 0, total: 24, unit: '部'),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLearning implements EmbyViewLearning {
  final _changes = StreamController<List<VocabEntry>>.broadcast();
  @override
  List<VocabEntry> get vocab => const [];
  @override
  Stream<List<VocabEntry>> get vocabChanges => _changes.stream;
  @override
  Future<void> load() async {}
  Future<void> dispose() => _changes.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _captureBoundary(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outPath,
) async {
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final img = await boundary.toImage(pixelRatio: 1.0);
    try {
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final file = File(outPath);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(data.buffer.asUint8List());
    } finally {
      img.dispose();
    }
  });
}

PlaybackSnapshot _panelSnap() => const PlaybackSnapshot(
  target: PlayTarget(itemId: 'm1'),
  generation: 1,
  phase: PlaybackPhase.playing,
  position: Duration(minutes: 10),
  duration: Duration(minutes: 100),
  subtitleTracks: [
    PlaybackTrack(
      id: 'zh',
      name: '简体中文',
      language: 'zh',
      source: PlaybackTrackSource.embedded,
      format: 'ass',
    ),
    PlaybackTrack(
      id: 'en',
      name: 'English',
      language: 'en',
      source: PlaybackTrackSource.embedded,
      format: 'srt',
    ),
  ],
  selectedSubtitleId: 'zh',
);

void main() {
  testWidgets(
    'A7 wall stagger matches proto (16ms step, 700ms out, 1.25rem) and keeps card FocusNode alive after completion',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final outDir = _kMotionOutDir;
      final recordFrames = outDir.isNotEmpty;
      final prevDilation = timeDilation;
      if (recordFrames) timeDilation = 4.0;
      addTearDown(() => timeDilation = prevDilation);

      final prefs = _FakePrefs(
        const LocalPreferences(
          theme: ThemeMode.cinema,
          uiSize: UiSizePreference.desk,
        ),
      );
      final accounts = _FakeAccounts();
      final stage = EvStageController();
      final shell = EvShellController();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'a7-wall',
        data: _FakeWallData(),
      );
      final immersion = Immersion(stage: stage, services: services);
      final boundaryKey = GlobalKey();
      const query = (
        scope: WallScope.zone('z1'),
        sort: WallSort.title,
        sortOrder: null,
        watched: WatchFilter.all,
        genreId: null,
        years: null,
        technology: null,
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: EvThemeScope(
              preferences: prefs,
              child: EvScope(
                services: services,
                stage: stage,
                immersion: immersion,
                shell: shell,
                child: ColoredBox(
                  color: EvTheme.cinema.bg,
                  child: const EvWallPage(initialQuery: query, title: '电影'),
                ),
              ),
            ),
          ),
        ),
      );
      // Let WallLogic resolve listing & build first frame of cards.
      for (var k = 0; k < 5 && find.byType(EvStaggerRise).evaluate().isEmpty; k++) {
        await tester.pump();
      }

      final staggers = tester
          .widgetList<EvStaggerRise>(find.byType(EvStaggerRise))
          .toList();
      expect(staggers, isNotEmpty);
      expect(staggers.first.baseDelay, Duration.zero);
      expect(staggers.first.stepDelay, const Duration(milliseconds: 16));
      expect(staggers.first.duration, const Duration(milliseconds: 700));
      expect(staggers.first.curve, EvCurves.out);
      expect(staggers.first.offsetRem, 1.25);
      // Home stagger step constant must remain 70ms.
      expect(EvDurations.staggerStep, const Duration(milliseconds: 70));

      if (recordFrames) {
        // Total dilated wall stagger across first ~12 cards: (700 + 11*16) * 4 = 3504ms.
        // Capture 16 evenly spaced frames across 0..3600ms (240ms dilated = 60ms real per frame).
        for (var i = 0; i < 16; i++) {
          await _captureBoundary(
            tester,
            boundaryKey,
            '$outDir/frames/wall_${i.toString().padLeft(2, '0')}.png',
          );
          if (i < 15) {
            await tester.pump(const Duration(milliseconds: 240));
          }
        }
      }

      // Let all stagger animations complete, then force a rebuild and verify
      // the card's FocusNode is NOT disposed (DEFUNCT).
      await tester.pump(const Duration(seconds: 6));
      final firstCardMouse = find
          .descendant(
            of: find.byType(EvCard).first,
            matching: find.byType(MouseRegion),
          )
          .first;
      final cardNode = Focus.of(tester.element(firstCardMouse));
      cardNode.requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, same(cardNode));

      // Trigger a rebuild of EvWallPage.
      shell.updateChrome(scrolled: true);
      await tester.pump();
      expect(cardNode.context?.mounted, isTrue);
      expect(FocusManager.instance.primaryFocus, same(cardNode));

      await tester.pumpWidget(const SizedBox.shrink());
      await prefs.close();
      await accounts.close();
      await immersion.stopAll();
      stage.dispose();
      shell.dispose();
    },
  );

  testWidgets(
    'A7 player side panel opens in 700ms spring with scale 0.98->1 and no fade-in, closes in 300ms soft',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final outDir = _kMotionOutDir;
      final recordFrames = outDir.isNotEmpty;
      final prevDilation = timeDilation;
      if (recordFrames) timeDilation = 4.0;
      addTearDown(() => timeDilation = prevDilation);

      final prefs = _FakePrefs(
        const LocalPreferences(
          theme: ThemeMode.cinema,
          uiSize: UiSizePreference.desk,
          glassBlur: false,
        ),
      );
      final boundaryKey = GlobalKey();
      var open = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: EvThemeScope(
              preferences: prefs,
              child: StatefulBuilder(
                builder: (_, setState) {
                  setHostState = setState;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0xFF0E1016)),
                      EvPlayerPanel(
                        open: open,
                        activeTab: 'subs',
                        snapshot: _panelSnap(),
                        onClose: () {},
                        onSelectSubtitle: (_) {},
                        onSelectAudio: (_) {},
                        onSeek: (_) {},
                        onToggleAnime4k: () {},
                        onStartCompare: () {},
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('ev_player_panel')), findsNothing);

      // Verify EvCurves.spring matches proto cubic-bezier(.3, 1.35, .55, 1)
      expect(EvCurves.spring, const Cubic(0.3, 1.35, 0.55, 1.0));
      // Spring overshoots > 1.0 around t=0.55..0.75
      expect(EvCurves.spring.transform(0.6), greaterThan(1.0));

      // Trigger open
      setHostState(() => open = true);
      await tester.pump();

      if (recordFrames) {
        // 700ms * 4 = 2800ms -> 16 frames at 190ms step (0..2850ms)
        for (var i = 0; i < 16; i++) {
          await _captureBoundary(
            tester,
            boundaryKey,
            '$outDir/frames/panel_open_${i.toString().padLeft(2, '0')}.png',
          );
          if (i < 15) {
            await tester.pump(const Duration(milliseconds: 190));
          }
        }
      } else {
        // Mid-open (~25%): no Opacity ancestor between AnimatedBuilder and panelSurface,
        // and Transform.scale is between 0.98 and 1.02.
        await tester.pump(const Duration(milliseconds: 175));
        final panelFinder = find.byKey(const Key('ev_player_panel'));
        expect(panelFinder, findsOneWidget);
        final opacityAncestors = find.ancestor(
          of: panelFinder,
          matching: find.byType(Opacity),
        );
        expect(
          opacityAncestors,
          findsNothing,
          reason: 'Opening side panel must not fade in',
        );
        // Overshoot check at ~60% (420ms of 700ms): panel X overshoots left of resting right-inset
        await tester.pump(const Duration(milliseconds: 245));
        final midLeft = tester.getTopLeft(panelFinder).dx;
        // Finish open (past 700ms)
        await tester.pump(const Duration(milliseconds: 400));
        final settledLeft = tester.getTopLeft(panelFinder).dx;
        expect(
          midLeft,
          lessThan(settledLeft),
          reason: 'Spring curve must overshoot past resting position on open',
        );
      }

      // Ensure fully settled open before testing close.
      await tester.pump(const Duration(seconds: 4));
      expect(find.byKey(const Key('ev_player_panel')), findsOneWidget);

      // Trigger close (300ms soft)
      setHostState(() => open = false);
      await tester.pump();

      if (recordFrames) {
        // 300ms * 4 = 1200ms -> 16 frames at 80ms step (0..1200ms)
        for (var i = 0; i < 16; i++) {
          await _captureBoundary(
            tester,
            boundaryKey,
            '$outDir/frames/panel_close_${i.toString().padLeft(2, '0')}.png',
          );
          if (i < 15) {
            await tester.pump(const Duration(milliseconds: 80));
          }
        }
      } else {
        await tester.pump(const Duration(milliseconds: 150));
        final panelFinder = find.byKey(const Key('ev_player_panel'));
        expect(panelFinder, findsOneWidget);
        final op = tester.widget<Opacity>(
          find
              .ancestor(of: panelFinder, matching: find.byType(Opacity))
              .first,
        );
        expect(op.opacity, lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('ev_player_panel')), findsNothing);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await prefs.close();
    },
  );

  testWidgets(
    'A7 vocab in-player top bar is fully opaque when blur is off (paper 0xFFFAF9F5, cinema 0xFF141418)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final (mode, expectedColor) in const [
        (ThemeMode.paper, Color(0xFFFAF9F5)),
        (ThemeMode.cinema, Color(0xFF141418)),
      ]) {
        final prefs = _FakePrefs(
          LocalPreferences(
            theme: mode,
            uiSize: UiSizePreference.desk,
            glassBlur: false,
          ),
        );
        final learning = _FakeLearning();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: EvThemeScope(
              preferences: prefs,
              child: EvVocabPage(
                learning: learning,
                inPlayer: true,
                playingContextLabel: '演示影片',
                onBackToPlayer: () {},
                preferences: () => prefs.current,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        final backBtn = find.byKey(const Key('ev_player_vocab_back'));
        expect(backBtn, findsOneWidget);
        final topBarContainer = tester
            .widgetList<Container>(
              find.ancestor(of: backBtn, matching: find.byType(Container)),
            )
            .firstWhere((c) => c.decoration is BoxDecoration && (c.decoration as BoxDecoration).color != null);
        final color = (topBarContainer.decoration as BoxDecoration).color!;
        expect(color, expectedColor);
        expect((color.a * 255).round(), 255);

        await tester.pumpWidget(const SizedBox.shrink());
        await prefs.close();
        await learning.dispose();
      }
    },
  );
}
