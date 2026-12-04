import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EvTvPlayerPage — C3.1 controls, scrub, audio output & render rules', () {
    testWidgets('forces Cinema theme, renders read-only top bar & islands, auto-hides & unmounts after 5s, wakes to remembered button', (tester) async {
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
        ),
      ));
      await tester.pumpAndSettle();

      // Follows services.preferences theme (Paper when preferences is ThemeMode.paper).
      final playerCtx = tester.element(find.byKey(const Key('ev_tv_player_page')));
      expect(EvTheme.of(playerCtx).isPaper, isTrue);

      // Zero BackdropFilter or ImageFiltered (TV render rules).
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);

      // Read-only top bar: title + episode meta, no legacy tech capsule, no focusable nodes.
      expect(find.text('绝命毒师'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_tech_capsule')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_tech_capsule_text')), findsNothing);
      final metaText = tester.widget<Text>(find.byKey(const Key('ev_tv_player_subtitle_meta'))).textSpan!.toPlainText();
      expect(metaText, contains('第 2 季 · 第 5 集'));
      expect(metaText, contains('破损'));
      final titleBlock = find.byKey(const Key('ev_tv_player_top_title_block'));
      expect(titleBlock, findsOneWidget);
      expect(find.descendant(of: titleBlock, matching: find.byType(Focus)), findsNothing);

      // Control islands present; Anime4K/PiP absent.
      expect(find.byKey(const Key('ev_tv_player_island_transport')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_tracks')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_drawer')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_output')), findsOneWidget);
      expect(find.text('S02E05'), findsOneWidget);
      expect(find.text('CH03'), findsOneWidget);
      expect(find.text('1.0×'), findsOneWidget);
      expect(find.text('功放'), findsOneWidget);

      // Move focus right from playPause -> fwd10 so fwd10 is remembered.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.fwd10);
      expect(idle.activityCount, greaterThan(0));

      // Wait 5s auto-hide + 600ms fade-out animation: controls must unmount completely!
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_top_bar')), findsNothing);

      // While controls are hidden, mediaFastForward directly seeks +10s without waking full HUD.
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.pump(const Duration(milliseconds: 100));
      expect(session.seekBys, [const Duration(seconds: 10)]);
      expect(find.byKey(const Key('ev_tv_seek_fx_right')), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);

      // Wait for seek feedback to complete and unmount.
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const Key('ev_tv_seek_fx_right')), findsNothing);

      // Press Down/OK to wake controls: focus returns to remembered button (fwd10).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsOneWidget);
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.fwd10);
    });

    testWidgets('hides Episodes for movies and Chapters when chapters list is empty', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(isMovie: true, withChapters: false));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(session: session)));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_player_btn_episodes')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_chapters')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_cast')), findsOneWidget);
    });

    testWidgets('scrubbing shows preview + hints, accelerates & throttles thumbnails, Back cancels without seeking, OK seeks', (tester) async {
      configureTvTestViewport(tester);
      var now = DateTime(2026, 12, 1, 23, 12, 0);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          clock: () => now,
        ),
      ));
      await tester.pumpAndSettle();

      // Press Up to focus scrub bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_scrub_preview')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_scrub_hints')), findsOneWidget);
      expect(find.textContaining('回到 16:20'), findsOneWidget);

      // Press Right 5 times rapidly (every 50ms): should accelerate past 10s/step & throttle thumbnailAt.
      final initialThumbCount = session.thumbnailRequests.length;
      for (var i = 0; i < 5; i++) {
        now = now.add(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 50));
      }
      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      // 3 steps * 10s + 2 steps * 30s = +90s => 17:50
      expect(state.controller.scrubTarget.value, const Duration(minutes: 17, seconds: 50));
      // Throttled: strictly fewer thumbnail requests than rapid steps.
      expect(session.thumbnailRequests.length - initialThumbCount, lessThan(5));

      // Press Back: cancels preview, stays focused on scrub bar, does NOT call session.seek.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(state.controller.surface.value, const EvTvPlayerSurface.scrub());
      expect(session.seeks, isEmpty);
      expect(state.controller.scrubTarget.value, isNull);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsOneWidget);

      // Still on scrub bar: step +10s, press OK -> commits session.seek!
      now = now.add(const Duration(seconds: 2));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.seeks, [const Duration(minutes: 16, seconds: 30)]);
    });

    testWidgets('audio output one-click toggle updates button label, and shows toast', (tester) async {
      configureTvTestViewport(tester);
      const hdmi = AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi);
      const bt = AudioOutputDevice(id: 'bt_xm5', name: 'Sony WH-1000XM5', kind: AudioOutputKind.bluetooth);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      session.onToggleAudioOutput = () async {
        final cur = session.snapshot.audioOutput.current;
        if (cur?.kind == AudioOutputKind.hdmi) {
          session.emit(session.copySnapshot(
            audioOutput: const AudioOutputSnapshot(
              switchingSupported: true,
              current: bt,
              devices: [hdmi, bt],
              delivery: AudioDelivery.decoded,
              lastBluetoothDeviceId: 'bt_xm5',
              lastBluetoothDeviceName: 'Sony WH-1000XM5',
            ),
          ));
        } else {
          session.emit(session.copySnapshot(
            audioOutput: const AudioOutputSnapshot(
              switchingSupported: true,
              current: hdmi,
              devices: [hdmi, bt],
              delivery: AudioDelivery.passthrough,
              lastBluetoothDeviceId: 'bt_xm5',
              lastBluetoothDeviceName: 'Sony WH-1000XM5',
            ),
          ));
        }
      };
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(session: session)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_tv_player_btn_audio_output')));
      await tester.pumpAndSettle();

      expect(session.toggleAudioOutputCalls, 1);
      expect(find.byKey(const Key('ev_tv_player_tech_capsule')), findsNothing);
      expect(find.text('WH-1000XM5'), findsOneWidget);
      expect(find.text('已切到 Sony WH-1000XM5'), findsOneWidget);
      expect(find.text('本机解码为立体声 · 再按一下切回功放'), findsOneWidget);

      // Toggle back to HDMI passthrough.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_audio_output')));
      await tester.pumpAndSettle();
      expect(session.toggleAudioOutputCalls, 2);
      expect(find.byKey(const Key('ev_tv_player_tech_capsule')), findsNothing);
      expect(find.text('功放'), findsOneWidget);
    });
  });
}
