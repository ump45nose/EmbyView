import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EvTvPlayerPage — Pause card, top bar, toast & feedback overlays', () {
    testWidgets('pause card appears after 1.5s of paused inactivity and dismisses on resume', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          pauseCardDelay: const Duration(milliseconds: 1500),
          clock: () => DateTime(2026, 12, 1, 23, 12),
        ),
      ));
      await tester.pumpAndSettle();

      // Press OK on play/pause button to pause.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(session.pauseCalls, 1);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsNothing);

      // While bottom bar is open, pause card stays hidden even after 1.6s.
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsNothing);

      // Press Back to return to none -> after 1.6s inactivity pause card appears.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
      expect(find.text('已暂停'), findsOneWidget);
      expect(find.text('第 2 季第 5 集 · 破损'), findsOneWidget);

      // Press media play/pause to resume -> pause card disappears (W1.5 switches this back to OK).
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await tester.pumpAndSettle();
      expect(session.resumeCalls, 1);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsNothing);
    });

    testWidgets('subtitle fontScale/timeOffset take live effect, buffering exits on single Back, low-freq notifiers ignore position ticks, and toast retains content during fade-out', (tester) async {
      configureTvTestViewport(tester);
      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(
        generation: 1, selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(id: 'c1', start: Duration(minutes: 16), end: Duration(minutes: 16, seconds: 10), text: 'First line', translation: '第一句'),
          SubtitleCue(id: 'c2', start: Duration(minutes: 16, seconds: 20), end: Duration(minutes: 16, seconds: 30), text: 'Second line', translation: '第二句'),
        ],
      ));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper)), accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: FakeTvSubtitles(subPanel));
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        position: const Duration(minutes: 16, seconds: 22), subtitleOverlayId: 'sub_zh',
      ));
      addTearDown(() async { await session.close(); await subPanel.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(session: session, services: services)));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(find.text('第二句'), findsOneWidget);
      final baseSize = tester.widget<Text>(find.byKey(const Key('ev_tv_player_subtitle_primary'))).style!.fontSize!;

      // Font scale applies live to normal subtitle layer.
      ctrl.subtitleFontScale.value = 1.30;
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const Key('ev_tv_player_subtitle_primary'))).style!.fontSize!, closeTo(baseSize * 1.30, 0.2));

      // Positive time offset shifts lookup back into c1 (16:22 - 15s = 16:07).
      ctrl.subtitleTimeOffset.value = const Duration(seconds: 15);
      await tester.pump();
      expect(find.text('第一句'), findsOneWidget);

      // Pure position ticks within the same chapter never fire metaSnapshot / creditsState / openingState.
      var metaTicks = 0, creditsTicks = 0, openingTicks = 0;
      ctrl.metaSnapshot.addListener(() => metaTicks++);
      ctrl.creditsState.addListener(() => creditsTicks++);
      ctrl.openingState.addListener(() => openingTicks++);
      for (var s = 1; s <= 10; s++) {
        session.emit(session.copySnapshot(position: Duration(minutes: 16, seconds: 22 + s)));
      }
      await tester.pump();
      expect(metaTicks, 0);
      expect(creditsTicks, 0);
      expect(openingTicks, 0);

      // Toast retains message text while fading out (no collapse to 0x0).
      ctrl.showToast('淡出测试', duration: const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('淡出测试'), findsOneWidget);
      ctrl.clearToast();
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('淡出测试'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('淡出测试'), findsNothing);

      // First-frame buffering exits immediately on a single Back press (not swallowed by controlsVisible).
      var closed = 0;
      final bufSession = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.buffering));
      addTearDown(bufSession.close);
      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        key: const Key('buf_player'), session: bufSession, initialControlsVisible: true, onClose: () => closed++,
      )));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closed, 1);
    });
  });
}
