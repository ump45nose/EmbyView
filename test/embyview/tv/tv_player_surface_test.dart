import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EvTvPlayerPage — Back unwinding & W3.2/W3.3 slots', () {
    testWidgets('progressive Back via keyboard & EvMenuChannel unwinds menu -> controls -> exit', (tester) async {
      configureTvTestViewport(tester);
      var closed = 0;
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          onClose: () => closed++,
          menuBuilder: (_, ctrl, menu) => Container(
            key: Key('custom_menu_${menu.name}'),
            width: 300,
            height: 200,
            color: const Color(0xFF222228),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Open subtitles menu via button tap.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('custom_menu_subtitles')), findsOneWidget);

      // Back #1 (via EvMenuChannel) -> closes menu, keeps controls open.
      EvMenuChannel.instance.dispatchAction(EvMenuAction.back);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('custom_menu_subtitles')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsOneWidget);
      expect(closed, 0);

      // Back #2 (via escape key) -> hides controls, does not exit yet.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);
      expect(closed, 0);

      // Back #3 -> exits player.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(closed, 1);
    });

    testWidgets('subtitles reposition on controls/menu/drawer and W3.3 learning slots plug in cleanly', (tester) async {
      configureTvTestViewport(tester);
      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(minutes: 16),
            end: Duration(minutes: 17),
            text: 'You know the business and I know the chemistry.',
            translation: '你懂生意，我懂化学。',
          ),
        ],
      ));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper));
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        subtitles: FakeTvSubtitles(subPanel),
      );
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(subtitleOverlayId: 'sub_zh'));
      addTearDown(() async {
        await session.close();
        await subPanel.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          menuBuilder: (_, _, m) => SizedBox(key: Key('slot_menu_${m.name}'), width: 400, height: 300),
          drawerBuilder: (_, _, d) => SizedBox(key: Key('slot_drawer_${d.name}'), width: 1200, height: 300),
          learningControlsBuilder: (_, _, _, _, _) => const SizedBox(key: Key('slot_learn_ctrls'), width: 320, height: 60),
          learningSubtitleBuilder: (_, _) => const SizedBox(key: Key('slot_learn_sub')),
          learningOverlayBuilder: (_, _) => const SizedBox(key: Key('slot_learn_overlay')),
        ),
      ));
      await tester.pumpAndSettle();

      // Normal subtitle visible above controls (bottom = 220 du), drops to 64 du when hidden.
      expect(find.text('你懂生意，我懂化学。'), findsOneWidget);
      final posVisible = tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_player_subtitle_pos')));
      expect(posVisible.bottom, closeTo(220, 1));
      expect(posVisible.right, closeTo(48, 1));

      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      state.controller.hideControls();
      await tester.pumpAndSettle();
      final posHidden = tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_player_subtitle_pos')));
      expect(posHidden.bottom, closeTo(64, 1));
      state.controller.showControls();
      await tester.pumpAndSettle();

      // Opening subtitles menu shifts subtitle left (right increases by 686).
      state.controller.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();
      final posMenu = tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_player_subtitle_pos')));
      expect(posMenu.right, closeTo(48 + 686, 1));

      // Opening episodes drawer moves subtitle above drawer (bottom = 740).
      state.controller.openDrawer(EvTvPlayerDrawerKind.episodes);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('slot_drawer_episodes')), findsOneWidget);
      final posDrawer = tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_player_subtitle_pos')));
      expect(posDrawer.bottom, closeTo(740, 1));

      // Entering learning mode activates learning slots, hides Speed, simplifies Episodes/Chapters to icons.
      state.controller.setLearningMode(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('slot_learn_ctrls')), findsOneWidget);
      expect(find.byKey(const Key('slot_learn_sub')), findsOneWidget);
      expect(find.byKey(const Key('slot_learn_overlay')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_speed')), findsNothing);
      expect(find.text('S02E05'), findsNothing);
      expect(find.text('CH03'), findsNothing);
    });
  });
}
