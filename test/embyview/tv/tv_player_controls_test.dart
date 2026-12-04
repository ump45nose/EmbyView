import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('W5.1 — Scrub bar, AI aurora collision guard & streamlined bottom bar', () {
    testWidgets('C5.1.1: none -> Down enters scrub, L/R accelerates & throttles thumbs without seek, Back cancels preview then exits, OK commits seek once', (tester) async {
      configureTvTestViewport(tester);
      var now = DateTime(2026, 12, 1, 23, 12, 0);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          clock: () => now,
        ),
        themeMode: ThemeMode.cinema,
      ));
      await tester.pumpAndSettle();

      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      expect(state.controller.surface.value, const EvTvPlayerSurface.none());

      // Down from none enters scrub & focuses scrub bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(state.controller.surface.value, const EvTvPlayerSurface.scrub());
      expect(state.controller.scrubFocused.value, isTrue);
      expect(find.byKey(const Key('ev_tv_player_scrub_preview')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_scrub_hints')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_time_current')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_time_remaining')), findsOneWidget);
      // Played & buffered track fill DecoratedBoxes must render with height > 0 (no 0px collapse).
      final playedBox = find.descendant(
        of: find.byKey(const Key('ev_tv_player_scrub_played_bar')),
        matching: find.byType(DecoratedBox),
      );
      final bufferedBox = find.descendant(
        of: find.byKey(const Key('ev_tv_player_scrub_buffered_bar')),
        matching: find.byType(DecoratedBox),
      );
      expect(playedBox, findsOneWidget);
      expect(bufferedBox, findsOneWidget);
      expect(tester.getSize(playedBox).height, greaterThan(0));
      expect(tester.getSize(bufferedBox).height, greaterThan(0));

      // Rapid Right x5: accelerates (3*10s + 2*30s = +90s => 17:50), throttles thumbnailAt, zero seeks.
      final initialThumbs = session.thumbnailRequests.length;
      for (var i = 0; i < 5; i++) {
        now = now.add(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(state.controller.scrubTarget.value, const Duration(minutes: 17, seconds: 50));
      expect(session.seeks, isEmpty);
      expect(session.thumbnailRequests.length - initialThumbs, greaterThan(0));
      expect(session.thumbnailRequests.length - initialThumbs, lessThan(5));

      // Back during preview: clears scrubTarget, stays on scrub bar, zero seeks.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(state.controller.scrubTarget.value, isNull);
      expect(state.controller.surface.value, const EvTvPlayerSurface.scrub());
      expect(session.seeks, isEmpty);

      // Step Right +10s then OK: commits exactly one session.seek.
      now = now.add(const Duration(seconds: 2));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(state.controller.scrubTarget.value, const Duration(minutes: 16, seconds: 30));
      expect(session.seeks, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.seeks, [const Duration(minutes: 16, seconds: 30)]);
      expect(state.controller.scrubTarget.value, isNull);

      // Back with no active preview exits scrub to none.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(state.controller.surface.value, const EvTvPlayerSurface.none());
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);
    });

    testWidgets('C5.1.2: renders AI aurora bar & tip states, hides tip during scrub preview, and draws learning repeat bar', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(position: const Duration(minutes: 10)));
      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(id: 'c1', start: Duration(minutes: 9, seconds: 55), end: Duration(minutes: 10, seconds: 15), text: 'Hello'),
        ],
        ai: AiRun(
          generation: 1,
          state: AiRunState.generating,
          startedAt: Duration.zero,
          coverageStart: Duration.zero,
          coverageEnd: Duration(minutes: 13, seconds: 32),
          coverage: [TimeRange(start: Duration.zero, end: Duration(minutes: 13, seconds: 32))],
        ),
      ));
      final prefs = FakeTvPreferences();
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: FakeTvSubtitles(subPanel));
      addTearDown(() async {
        await subPanel.close();
        await prefs.close();
        await accounts.close();
        await session.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, services: services, initialControlsVisible: true),
        themeMode: ThemeMode.cinema,
      ));
      await tester.pumpAndSettle();

      // In bottomBar (non-preview): aurora bar and tip are visible ("AI 翻译已领先 3 分 32 秒").
      expect(find.byKey(const Key('ev_tv_player_scrub_aurora_bar')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_scrub_aurora_tip')), findsOneWidget);
      expect(find.text('AI 翻译已领先 3 分 32 秒'), findsOneWidget);
      expectTvMinFont(tester);

      // Catching up state.
      subPanel.emit(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        ai: AiRun(
          generation: 1,
          state: AiRunState.catchingUp,
          startedAt: Duration.zero,
          coverage: [TimeRange(start: Duration(minutes: 5), end: Duration(minutes: 9))],
        ),
      ));
      await tester.pump();
      expect(find.text('AI 翻译追赶中'), findsOneWidget);

      // Completed state.
      subPanel.emit(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(id: 'c1', start: Duration(minutes: 9, seconds: 55), end: Duration(minutes: 10, seconds: 15), text: 'Hello'),
        ],
        ai: AiRun(
          generation: 1,
          state: AiRunState.completed,
          startedAt: Duration.zero,
          coverage: [TimeRange(start: Duration.zero, end: Duration(minutes: 48))],
        ),
      ));
      await tester.pump();
      expect(find.text('AI 中字已覆盖全片'), findsOneWidget);

      // Move Up to scrub & step Right into preview (scrubTarget != null): tip hides, bar & preview stay!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_scrub_aurora_bar')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_scrub_preview')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_scrub_aurora_tip')), findsNothing);

      // Learning mode with active cue renders repeat bar.
      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      state.controller.setLearningMode(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_scrub_repeat_bar')), findsOneWidget);
    });

    testWidgets('C5.1.3 & C5.1.5: streamlined bottom bar, bluetooth audio sync, learning mode, dual-theme focus & min font', (tester) async {
      configureTvTestViewport(tester);
      final idle = FakeTvIdle();
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper));
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, idle: idle);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(() async {
        await session.close();
        await idle.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          controlsAutoHideDelay: const Duration(seconds: 5),
          clock: () => DateTime(2026, 12, 1, 23, 12),
          learningControlsBuilder: (_, _, playFocus, _, _) => Focus(
            focusNode: playFocus,
            child: const SizedBox(key: Key('stub_learn_left'), width: 420, height: 64),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Follows Paper theme & has zero BackdropFilter / ImageFiltered.
      final playerCtx = tester.element(find.byKey(const Key('ev_tv_player_page')));
      expect(EvTheme.of(playerCtx).isPaper, isTrue);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);

      // No redundant gradient inside EvTvPlayerControls (only Layer 2 ev_tv_player_bottom_gradient).
      final controlsRoot = find.byKey(const Key('ev_tv_player_controls_root'));
      expect(controlsRoot, findsOneWidget);
      final controlsDecorated = tester.widgetList<DecoratedBox>(
        find.descendant(of: controlsRoot, matching: find.byType(DecoratedBox)),
      );
      expect(
        controlsDecorated.where((d) {
          final dec = d.decoration;
          return dec is BoxDecoration && dec.gradient is LinearGradient;
        }),
        isEmpty,
      );
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsOneWidget);

      // Streamlined normal bottom bar: Play/Pause + Next on left; Subs + Audio + Speed on right.
      expect(find.byKey(const Key('ev_tv_player_island_transport')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_play_pause')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_next')), findsOneWidget);
      expect(find.text('下一集'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_tracks')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_subs')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_audio')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_speed')), findsOneWidget);
      expect(find.text('1.0×'), findsOneWidget);

      // Removed legacy buttons & islands.
      expect(find.byKey(const Key('ev_tv_player_btn_prev')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_back10')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_fwd10')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_island_drawer')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_island_output')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_audio_output')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_learning')), findsNothing);

      // Paper theme min font >= 28du.
      expectTvMinFont(tester);

      // Right navigation: playPause -> nextEpisode -> subs -> audio -> speed (clamped at edge).
      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.nextEpisode);

      // Paper theme focused button uses dark ink focusBg and light focusFg.
      final nextContainer = tester.widget<AnimatedContainer>(
        find.descendant(of: find.byKey(const Key('ev_tv_player_btn_next')), matching: find.byType(AnimatedContainer)),
      );
      expect((nextContainer.decoration as BoxDecoration).color, EvTvTokens.paper.focusBg);
      final nextText = tester.widget<Text>(
        find.descendant(of: find.byKey(const Key('ev_tv_player_btn_next')), matching: find.byType(Text)),
      );
      expect(nextText.style?.color, EvTvTokens.paper.focusFg);

      // Navigate to right edge (subs -> audio -> speed) and verify extra Right stays on speed.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.subtitles);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.audio);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.speed);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.speed);

      // Bluetooth audio output active: audio button switches to headphones icon & "<lang> · 耳机".
      const bt = AudioOutputDevice(id: 'bt_xm5', name: 'Sony WH-1000XM5', kind: AudioOutputKind.bluetooth);
      final baseSnap = session.snapshot;
      session.emit(PlaybackSnapshot(
        generation: baseSnap.generation,
        target: baseSnap.target,
        item: baseSnap.item,
        phase: baseSnap.phase,
        position: baseSnap.position,
        duration: baseSnap.duration,
        bufferedUntil: baseSnap.bufferedUntil,
        playbackSpeed: 0.75,
        chapters: baseSnap.chapters,
        audioTracks: baseSnap.audioTracks,
        subtitleTracks: baseSnap.subtitleTracks,
        selectedAudioId: baseSnap.selectedAudioId,
        selectedSubtitleId: baseSnap.selectedSubtitleId,
        nextEpisode: baseSnap.nextEpisode,
        audioOutput: const AudioOutputSnapshot(
          switchingSupported: true,
          current: bt,
          devices: [bt],
          delivery: AudioDelivery.decoded,
        ),
      ));
      await tester.pump();
      expect(find.text('英语 · 耳机'), findsOneWidget);
      expect(find.text('0.75×'), findsOneWidget);
      final audioIcons = tester.widgetList<EvIcon>(
        find.descendant(of: find.byKey(const Key('ev_tv_player_btn_audio')), matching: find.byType(EvIcon)),
      );
      expect(audioIcons.any((i) => i.icon == EvTvPlayerIcons.headphones), isTrue);

      // Empty audio tracks displays "无音轨".
      session.emit(PlaybackSnapshot(
        generation: 1,
        target: session.snapshot.target,
        item: session.snapshot.item,
        phase: PlaybackPhase.playing,
        position: session.snapshot.position,
        duration: session.snapshot.duration,
        audioTracks: const [],
        subtitleTracks: session.snapshot.subtitleTracks,
        selectedSubtitleId: session.snapshot.selectedSubtitleId,
        audioOutput: session.snapshot.audioOutput,
      ));
      await tester.pump();
      expect(find.text('无音轨'), findsOneWidget);

      // Learning mode: left uses learningControlsBuilder, right keeps subs/audio/speed + adds Learning island.
      state.controller.setLearningMode(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stub_learn_left')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_subs')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_audio')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_speed')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_learning')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_learning')), findsOneWidget);
      expect(find.text('学习'), findsOneWidget);
      expectTvMinFont(tester);

      // Switch to Cinema theme & verify min font >= 28du.
      await prefs.update(const LocalPreferences(theme: ThemeMode.cinema));
      await tester.pumpAndSettle();
      expect(EvTheme.of(tester.element(find.byKey(const Key('ev_tv_player_page')))).isPaper, isFalse);
      expectTvMinFont(tester);
    });

    testWidgets('C5.1.4 (U5 补验): skip intro hides [OK] and never steals OK key on scrub or bottomBar', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        position: const Duration(seconds: 35),
        introRange: const TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 90)),
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, initialControlsVisible: false),
        themeMode: ThemeMode.cinema,
      ));
      await tester.pumpAndSettle();

      // In none state, skip intro shows [OK].
      expect(find.byKey(const Key('ev_tv_player_skip_intro')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_skip_intro_ok')), findsOneWidget);

      // Press Down -> enters scrub: [OK] badge hidden; step Right + OK seeks without calling skipIntro.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      expect(state.controller.surface.value, const EvTvPlayerSurface.scrub());
      expect(find.byKey(const Key('ev_tv_player_skip_intro_ok')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.seeks, [const Duration(seconds: 45)]);
      expect(session.skipIntroCalls, 0);

      // Press Down -> enters bottomBar (focused on playPause): [OK] badge hidden; OK pauses without calling skipIntro.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(state.controller.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(find.byKey(const Key('ev_tv_player_skip_intro_ok')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 1);
      expect(session.skipIntroCalls, 0);
    });
  });
}
