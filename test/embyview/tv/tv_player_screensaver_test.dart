import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';
import 'package:moonfin/embyview/ui/tv/saver/saver.dart';

import 'tv_test_helpers.dart';

class _SaverData extends FakeTvData {
  int homeCalls = 0;

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async {
    homeCalls++;
    final ref = SpyArtworkRef('saver_dune');
    final plan = ArtworkPlan(
      layers: [ArtworkLayer(source: ref, fit: ArtworkFit.cover)],
      fallbackTitle: '沙丘：第二部',
    );
    final movie = MediaCard(
      id: 'm_dune',
      kind: MediaKind.movie,
      title: '沙丘：第二部',
      year: 2024,
      art: CardArtwork(
        landscape: plan,
        poster: plan,
        stage: plan,
        backdrops: [ref],
      ),
    );
    return HomeData(
      zones: const [],
      recentMovies: HomeShelf(id: 'rm', title: '最近添加', items: [movie], total: 1),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('W3.2 C3.5 — TV player pause idle screensaver gating & timers', () {
    testWidgets('playing, buffering, opening, failed never trigger screensaver', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(
        const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration(seconds: 2)),
      );
      final accounts = FakeTvAccounts();
      final data = _SaverData();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.playing));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          initialControlsVisible: false,
          clock: () => DateTime(2026, 12, 5, 20, 15),
        ),
      ));
      await tester.pump();

      // Playing for well past screensaverDelay.
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Buffering never triggers screensaver.
      session.emit(session.copySnapshot(phase: PlaybackPhase.buffering));
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Opening never triggers screensaver.
      session.emit(session.copySnapshot(phase: PlaybackPhase.opening));
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Failed phase never triggers screensaver.
      session.emit(session.copySnapshot(phase: PlaybackPhase.failed, failure: const EmbyViewFailure('网络中断')));
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(EvTvScreensaver), findsNothing);
      expect(data.homeCalls, 0);
    });

    testWidgets('paused triggers EvTvScreensaver after screensaverDelay with feed & clock, and hides when resumed', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(
        const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration(seconds: 3)),
      );
      final accounts = FakeTvAccounts();
      final data = _SaverData();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data, sessionId: 'sess_1');
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          initialControlsVisible: false,
          skipOpeningOverlay: true,
          clock: () => DateTime(2026, 12, 5, 21, 8),
        ),
      ));
      await tester.pump();

      await tester.pump(const Duration(seconds: 2, milliseconds: 900));
      expect(find.byType(EvTvScreensaver), findsNothing);

      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_screensaver')), findsOneWidget);
      expect(find.text('21:08'), findsOneWidget);
      expect(data.homeCalls, 1);
      expect(find.text('沙丘：第二部'), findsOneWidget);

      // External resume automatically dismisses the screensaver.
      session.emit(session.copySnapshot(phase: PlaybackPhase.playing));
      await tester.pump();
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsNothing);
    });

    testWidgets('opening overlay active blocks pause screensaver until ready', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(
        const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration(seconds: 2)),
      );
      final accounts = FakeTvAccounts();
      final data = _SaverData();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final base = sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused);
      // Opening overlay is active when first frame has not rendered yet (position == 0, stats == null).
      final openingSnap = PlaybackSnapshot(
        generation: base.generation,
        target: base.target,
        item: base.item,
        phase: PlaybackPhase.paused,
        position: Duration.zero,
        duration: base.duration,
      );
      final session = FakeTvPlaybackSession(openingSnap);
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          initialControlsVisible: false,
          skipOpeningOverlay: false,
        ),
      ));
      await tester.pump();

      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      expect(state.controller.isOpeningOverlayActive, isTrue);

      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Once first frame arrives (playing) and player pauses again, opening overlay clears and timer starts.
      session.emit(sampleTvEpisodeSnapshot(phase: PlaybackPhase.playing));
      await tester.pump();
      expect(state.controller.isOpeningOverlayActive, isFalse);
      session.emit(sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused));
      await tester.pump();

      await tester.pump(const Duration(seconds: 2, milliseconds: 100));
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsOneWidget);
    });

    testWidgets('non-positive screensaverDelay falls back to 5 minutes', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(
        const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration.zero),
      );
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: _SaverData());
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          initialControlsVisible: false,
          skipOpeningOverlay: true,
        ),
      ));
      await tester.pump();

      await tester.pump(const Duration(minutes: 4, seconds: 59));
      expect(find.byType(EvTvScreensaver), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsOneWidget);
    });

    testWidgets('key/pointer activity resets timer and preferences.changes updates enabled/delay live', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(
        const LocalPreferences(screensaverEnabled: false, screensaverDelay: Duration(seconds: 3)),
      );
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: _SaverData());
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          initialControlsVisible: true,
          skipOpeningOverlay: true,
        ),
      ));
      await tester.pump();

      // Disabled initially.
      await tester.pump(const Duration(seconds: 6));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Enable dynamically while paused.
      await prefs.update(prefs.current.copyWith(screensaverEnabled: true, screensaverDelay: const Duration(seconds: 3)));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Key activity resets the 3s countdown.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Pointer tap resets the 3s countdown again.
      await tester.tapAt(const Offset(40, 40));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(EvTvScreensaver), findsNothing);

      // Update delay to 5s dynamically -> does not fire after 2s more, fires after 5s.
      await prefs.update(prefs.current.copyWith(screensaverDelay: const Duration(seconds: 5)));
      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(EvTvScreensaver), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsOneWidget);

      // Disabling screensaver while active immediately dismisses it.
      await prefs.update(prefs.current.copyWith(screensaverEnabled: false));
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsNothing);
    });
  });

  group('W3.2 C3.6 — Wake input swallowing, focus preservation & zero platform checks', () {
    testWidgets('any wake key or tap only dismisses screensaver without exiting, closing menu, resuming or seeking', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(
        const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration(seconds: 2)),
      );
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: _SaverData());
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused));
      var closedCount = 0;
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          initialControlsVisible: true,
          skipOpeningOverlay: true,
          onClose: () => closedCount++,
        ),
      ));
      await tester.pump();
      await tester.pump();

      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      // Open subtitles popup menu while paused and capture focused node before screensaver.
      state.controller.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pump();
      await tester.pump();
      expect(state.controller.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));
      final focusBeforeSaver = FocusManager.instance.primaryFocus;
      expect(focusBeforeSaver, isNotNull);

      Future<void> triggerSaver() async {
        await tester.pump(const Duration(seconds: 2, milliseconds: 200));
        await tester.pump();
        expect(find.byType(EvTvScreensaver), findsOneWidget);
      }

      void expectIntactPauseState() {
        expect(find.byType(EvTvScreensaver), findsNothing);
        expect(closedCount, 0);
        expect(session.resumeCalls, 0);
        expect(session.seeks, isEmpty);
        expect(session.seekBys, isEmpty);
        expect(session.snapshot.phase, PlaybackPhase.paused);
        expect(state.controller.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));
        expect(FocusManager.instance.primaryFocus, same(focusBeforeSaver));
      }

      // 1. Escape
      await triggerSaver();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expectIntactPauseState();

      // 2. Gamepad B (back)
      await triggerSaver();
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await tester.pump();
      await tester.pump();
      expectIntactPauseState();

      // 3. EvMenuChannel back
      await triggerSaver();
      EvMenuChannel.instance.dispatchAction(EvMenuAction.back);
      await tester.pump();
      await tester.pump();
      expectIntactPauseState();

      // 4. Select / Enter
      await triggerSaver();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump();
      expectIntactPauseState();

      // 5. Directional key (ArrowRight)
      await triggerSaver();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump();
      expectIntactPauseState();

      // 6. Media play/pause & gamepad X
      await triggerSaver();
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonX);
      await tester.pump();
      await tester.pump();
      expectIntactPauseState();

      // 7. Pointer tap on screensaver
      await triggerSaver();
      await tester.tap(find.byKey(const Key('ev_tv_screensaver')));
      await tester.pump();
      await tester.pump();
      expectIntactPauseState();
    });

    testWidgets('wake on bare paused surface (controls hidden) does not exit player or trigger seek/play', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(
        const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration(seconds: 2)),
      );
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: _SaverData());
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused));
      var closedCount = 0;
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          initialControlsVisible: false,
          skipOpeningOverlay: true,
          onClose: () => closedCount++,
        ),
      ));
      await tester.pump();
      await tester.pump();

      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      expect(state.controller.surface.value, const EvTvPlayerSurface.none());

      await tester.pump(const Duration(seconds: 2, milliseconds: 200));
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsOneWidget);

      // Escape wakes screensaver without closing player.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(find.byType(EvTvScreensaver), findsNothing);
      expect(closedCount, 0);
      expect(session.resumeCalls, 0);
      expect(state.controller.surface.value, const EvTvPlayerSurface.none());

      // Pressing Escape a second time (now that screensaver is dismissed) exits player normally.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closedCount, 1);
    });

    test('static scan: zero isWindows or Platform. hits in lib/embyview/ui/tv/', () {
      final tvDir = Directory('lib/embyview/ui/tv');
      expect(tvDir.existsSync(), isTrue);
      final hits = <String>[];
      final re = RegExp(r'\bisWindows\b|\bPlatform\.');
      for (final entity in tvDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final content = entity.readAsStringSync();
        for (final m in re.allMatches(content)) {
          hits.add('${entity.path}: ${m.group(0)}');
        }
      }
      expect(hits, isEmpty, reason: 'Platform checks found in lib/embyview/ui/tv:\n${hits.join('\n')}');
    });
  });
}
