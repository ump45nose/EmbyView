import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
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

      // Opening episodes top drawer keeps subtitle at bottom (bottom = 64).
      state.controller.openDrawer(EvTvPlayerDrawerKind.episodes);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('slot_drawer_episodes')), findsOneWidget);
      final posDrawer = tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_player_subtitle_pos')));
      expect(posDrawer.bottom, closeTo(64, 1));

      // Entering learning mode activates learning slots and keeps Speed visible.
      state.controller.setLearningMode(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('slot_learn_ctrls')), findsOneWidget);
      expect(find.byKey(const Key('slot_learn_sub')), findsOneWidget);
      expect(find.byKey(const Key('slot_learn_overlay')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_speed')), findsOneWidget);
      expect(find.text('S02E05'), findsNothing);
      expect(find.text('CH03'), findsNothing);
    });
  });

  group('W1.4 — Surface state, slot registry, QA flags & controller', () {
    setUp(() {
      EvTvPlayerRegistry.resetForTest();
    });

    tearDown(() {
      EvTvPlayerRegistry.resetForTest();
    });

    testWidgets('C1.4.1 D3 back table row-by-row, focus restoration & default focus fallback', (tester) async {
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);
      EvTvPlayerRegistry.register(EvTvPlayerSlot.rightPanel, (_, _, _) => const SizedBox.shrink());
      EvTvPlayerRegistry.register(EvTvPlayerSlot.leftPanel, (_, _, _) => const SizedBox.shrink());
      EvTvPlayerRegistry.register(EvTvPlayerSlot.modal, (_, _, _) => const SizedBox.shrink());

      final ctrl = EvTvPlayerController(session: session, initialControlsVisible: false);
      addTearDown(ctrl.dispose);

      final rootNode = FocusNode(debugLabel: 'root');
      final barBtnNode = FocusNode(debugLabel: 'bar_btn');
      final popupBtnNode = FocusNode(debugLabel: 'popup_btn');
      final actorNode = FocusNode(debugLabel: 'actor_btn');
      final wordNode = FocusNode(debugLabel: 'word_btn');
      final transientNode = FocusNode(debugLabel: 'transient_btn');
      final skipNode = FocusNode(debugLabel: 'ev_tv_skip_intro_btn');
      addTearDown(() {
        rootNode.dispose();
        barBtnNode.dispose();
        popupBtnNode.dispose();
        actorNode.dispose();
        wordNode.dispose();
        transientNode.dispose();
        skipNode.dispose();
      });

      final showTransient = ValueNotifier<bool>(true);
      addTearDown(showTransient.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder<bool>(
            valueListenable: showTransient,
            builder: (_, mountedTransient, _) => Column(
              children: [
                Focus(focusNode: rootNode, child: const SizedBox(width: 10, height: 10)),
                Focus(focusNode: barBtnNode, child: const SizedBox(width: 10, height: 10)),
                Focus(focusNode: popupBtnNode, child: const SizedBox(width: 10, height: 10)),
                Focus(focusNode: actorNode, child: const SizedBox(width: 10, height: 10)),
                Focus(focusNode: wordNode, child: const SizedBox(width: 10, height: 10)),
                Focus(focusNode: skipNode, child: const SizedBox(width: 10, height: 10)),
                if (mountedTransient) Focus(focusNode: transientNode, child: const SizedBox(width: 10, height: 10)),
              ],
            ),
          ),
        ),
      );

      final defaultFocusRequests = <EvTvPlayerSurface>[];
      ctrl.onRequestDefaultFocus = defaultFocusRequests.add;

      // Surface equality ignores focusSearch, payload, pausedByOpen.
      expect(
        const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true),
        equals(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: false)),
      );
      expect(
        const EvTvPlayerSurface.modal(EvTvModalKind.person, payload: 'a', pausedByOpen: true),
        equals(const EvTvPlayerSurface.modal(EvTvModalKind.person, payload: 'b', pausedByOpen: false)),
      );

      // 1) modal(person, pausedByOpen: true) -> topDrawer(cast) + resume + focus actor
      rootNode.requestFocus();
      await tester.pump();
      expect(ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast)), isTrue);
      actorNode.requestFocus();
      await tester.pump();
      await session.pause();
      expect(ctrl.open(const EvTvPlayerSurface.modal(EvTvModalKind.person, payload: 'p1', pausedByOpen: true)), isTrue);
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
      expect(session.resumeCalls, 1);
      expect(actorNode.hasFocus, isTrue);

      // 2) modal(person, pausedByOpen: false) -> topDrawer(cast) without resume
      expect(ctrl.open(const EvTvPlayerSurface.modal(EvTvModalKind.person, pausedByOpen: false)), isTrue);
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
      expect(session.resumeCalls, 1);

      // 3) topDrawer -> back -> none + focus root
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(rootNode.hasFocus, isTrue);

      // 4) modal(dict) -> back -> previous surface (none), focus word
      wordNode.requestFocus();
      await tester.pump();
      expect(ctrl.open(const EvTvPlayerSurface.modal(EvTvModalKind.dict, payload: 'word')), isTrue);
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(wordNode.hasFocus, isTrue);

      // 5) bottomBar -> bottomPopup(subs) -> rightPanel(subs, focusSearch: true) -> back unwinds each layer
      rootNode.requestFocus();
      await tester.pump();
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      barBtnNode.requestFocus();
      await tester.pump();
      expect(ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs)), isTrue);
      popupBtnNode.requestFocus();
      await tester.pump();
      expect(ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true)), isTrue);

      // rightPanel -> bottomPopup(subs), focus popupBtnNode
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));
      expect(popupBtnNode.hasFocus, isTrue);

      // bottomPopup(subs) -> bottomBar, focus barBtnNode
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(barBtnNode.hasFocus, isTrue);

      // bottomBar -> none, focus rootNode
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(rootNode.hasFocus, isTrue);

      // 6) scrub with preview -> back cancels preview and stays in scrub; second back -> none
      expect(ctrl.open(const EvTvPlayerSurface.scrub()), isTrue);
      ctrl.stepScrub(1);
      expect(ctrl.scrubTarget.value, isNotNull);
      expect(ctrl.back(), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.scrub());
      expect(ctrl.scrubTarget.value, isNull);
      expect(session.seeks, isEmpty);
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(rootNode.hasFocus, isTrue);

      // 6b) cancelScrub() mirrors D3: with preview stays in scrub without seeking; without preview returns to none;
      // cancelScrub(restoreControlFocus: false) (Down from scrub bar) moves to bottomBar.
      expect(ctrl.open(const EvTvPlayerSurface.scrub()), isTrue);
      ctrl.stepScrub(1);
      expect(ctrl.scrubTarget.value, isNotNull);
      ctrl.cancelScrub();
      expect(ctrl.surface.value, const EvTvPlayerSurface.scrub());
      expect(ctrl.scrubTarget.value, isNull);
      expect(session.seeks, isEmpty);
      ctrl.cancelScrub();
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(rootNode.hasFocus, isTrue);

      expect(ctrl.open(const EvTvPlayerSurface.scrub()), isTrue);
      ctrl.cancelScrub(restoreControlFocus: false);
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(rootNode.hasFocus, isTrue);

      // 7) leftPanel -> none
      expect(ctrl.open(const EvTvPlayerSurface.leftPanel()), isTrue);
      expect(ctrl.back(), isTrue);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(rootNode.hasFocus, isTrue);

      // 8) none with skip-intro focused -> dismissIntroPrompt & stays in player
      session.emit(session.copySnapshot(
        position: const Duration(seconds: 40),
        introRange: const TimeRange(start: Duration(seconds: 30), end: Duration(seconds: 90)),
      ));
      expect(ctrl.introPromptActive, isTrue);
      skipNode.requestFocus();
      await tester.pump();
      expect(ctrl.back(), isTrue);
      expect(ctrl.introPromptActive, isFalse);

      // 9) none with credits active -> dismissCreditsPrompt & stays in player
      session.emit(session.copySnapshot(creditsPrompt: CreditsPromptState.countingDown));
      expect(ctrl.isCreditsActive, isTrue);
      expect(ctrl.back(), isTrue);
      expect(session.dismissCreditsCalls, 1);

      // 10) none (plain) -> back returns false (exit player)
      expect(ctrl.back(), isFalse);

      // 11) Unmounted saved FocusNode triggers onRequestDefaultFocus(target)
      transientNode.requestFocus();
      await tester.pump();
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      expect(ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.audio)), isTrue);
      showTransient.value = false;
      await tester.pump();
      defaultFocusRequests.clear();
      expect(ctrl.back(), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(defaultFocusRequests, [const EvTvPlayerSurface.bottomBar()]);
    });

    testWidgets('C1.4.2 & C1.4.3 pauseCardVisible follows session phase after 1.5s and hides on open without changing phase', (tester) async {
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.playing));
      addTearDown(session.close);
      final ctrl = EvTvPlayerController(
        session: session,
        initialControlsVisible: false,
        pauseCardDelay: const Duration(milliseconds: 1500),
      );
      addTearDown(ctrl.dispose);

      expect(ctrl.pauseCardVisible.value, isFalse);

      // Only emit phase change on fake session -> pauseCardVisible turns true after 1.5s.
      session.emit(session.copySnapshot(phase: PlaybackPhase.paused));
      await tester.pump(const Duration(milliseconds: 1400));
      expect(ctrl.pauseCardVisible.value, isFalse);
      await tester.pump(const Duration(milliseconds: 150));
      expect(ctrl.pauseCardVisible.value, isTrue);

      // C1.4.3: opening any non-none surface hides pauseCardVisible, keeps phase paused, 0 pause/resume calls.
      final pauseBefore = session.pauseCalls;
      final resumeBefore = session.resumeCalls;
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      expect(ctrl.pauseCardVisible.value, isFalse);
      expect(ctrl.snapshot.value.phase, PlaybackPhase.paused);
      expect(session.pauseCalls, pauseBefore);
      expect(session.resumeCalls, resumeBefore);

      // Closing back to none while still paused reschedules pauseCardVisible.
      ctrl.close();
      await tester.pump(const Duration(milliseconds: 1550));
      expect(ctrl.pauseCardVisible.value, isTrue);

      // Emitting playing hides pauseCardVisible immediately.
      session.emit(session.copySnapshot(phase: PlaybackPhase.playing));
      expect(ctrl.pauseCardVisible.value, isFalse);
    });

    testWidgets('C1.4.4 handleOk respects introPromptActive, dismissIntroPrompt, new introRange, generation reset & non-none surface', (tester) async {
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        phase: PlaybackPhase.playing,
        position: const Duration(seconds: 40),
        introRange: const TimeRange(start: Duration(seconds: 30), end: Duration(seconds: 90)),
      ));
      addTearDown(session.close);
      final ctrl = EvTvPlayerController(session: session, initialControlsVisible: false);
      addTearDown(ctrl.dispose);

      // 1) introPromptActive == true -> handleOk calls skipIntro once, not pause.
      expect(ctrl.introPromptActive, isTrue);
      expect(ctrl.handleOk(), isTrue);
      expect(session.skipIntroCalls, 1);
      expect(session.pauseCalls, 0);

      // Re-enter intro range, dismiss it -> introPromptActive becomes false -> OK pauses, next OK resumes.
      session.emit(session.copySnapshot(
        position: const Duration(seconds: 45),
        introRange: const TimeRange(start: Duration(seconds: 30), end: Duration(seconds: 90)),
      ));
      expect(ctrl.introPromptActive, isTrue);
      ctrl.dismissIntroPrompt();
      expect(ctrl.introPromptActive, isFalse);
      final hintsBefore = ctrl.pauseHintsNonce.value;
      expect(ctrl.handleOk(), isTrue);
      expect(session.skipIntroCalls, 1);
      expect(session.pauseCalls, 1);
      expect(ctrl.pauseHintsNonce.value, hintsBefore + 1);
      expect(ctrl.handleOk(), isTrue);
      expect(session.resumeCalls, 1);

      // 2) Entering a different introRange.start in the same episode re-enables introPromptActive.
      session.emit(session.copySnapshot(
        position: const Duration(seconds: 210),
        introRange: const TimeRange(start: Duration(seconds: 200), end: Duration(seconds: 250)),
      ));
      expect(ctrl.introPromptActive, isTrue);

      // Dismiss this second intro, then switch episode (itemId changes + generation++) -> dismissed record clears.
      ctrl.dismissIntroPrompt();
      expect(ctrl.introPromptActive, isFalse);
      session.emit(session.copySnapshot(
        generation: 2,
        target: const PlayTarget(itemId: 'ep_6', seriesId: 's_bb', seasonId: 'sea_2', episodeNumber: 6),
        position: const Duration(seconds: 210),
        introRange: const TimeRange(start: Duration(seconds: 200), end: Duration(seconds: 250)),
      ));
      expect(ctrl.introPromptActive, isTrue);

      // 3) Non-none surface -> handleOk returns false and calls zero session methods.
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      final skipBefore = session.skipIntroCalls;
      final pauseBefore = session.pauseCalls;
      final resumeBefore = session.resumeCalls;
      expect(ctrl.handleOk(), isFalse);
      expect(session.skipIntroCalls, skipBefore);
      expect(session.pauseCalls, pauseBefore);
      expect(session.resumeCalls, resumeBefore);
    });

    testWidgets('C1.4.5 locked swallows all keys and unlocks only on two backs within 1.5s', (tester) async {
      var now = DateTime(2026, 12, 4, 20, 0, 0);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);
      final ctrl = EvTvPlayerController(
        session: session,
        initialControlsVisible: false,
        clock: () => now,
      );
      addTearDown(ctrl.dispose);

      // Stack a surface then lock -> stack cleared.
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      expect(ctrl.open(const EvTvPlayerSurface.locked()), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.locked());
      final pokeInitial = ctrl.lockPokeNonce.value;
      expect(pokeInitial, greaterThan(0));

      KeyDownEvent down(LogicalKeyboardKey k) => KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.enter,
        logicalKey: k,
        timeStamp: Duration.zero,
      );

      for (final pair in [
        (EvTvAction.left, LogicalKeyboardKey.arrowLeft),
        (EvTvAction.right, LogicalKeyboardKey.arrowRight),
        (EvTvAction.up, LogicalKeyboardKey.arrowUp),
        (EvTvAction.down, LogicalKeyboardKey.arrowDown),
        (EvTvAction.select, LogicalKeyboardKey.select),
        (EvTvAction.menu, LogicalKeyboardKey.contextMenu),
        (EvTvAction.playPause, LogicalKeyboardKey.mediaPlayPause),
      ]) {
        expect(ctrl.handleLockedKey(pair.$1, down(pair.$2)), isTrue);
      }
      expect(ctrl.surface.value, const EvTvPlayerSurface.locked());
      expect(ctrl.lockPokeNonce.value, pokeInitial + 7);
      expect(session.pauseCalls, 0);
      expect(session.resumeCalls, 0);
      expect(session.seeks, isEmpty);
      expect(session.seekBys, isEmpty);

      // Single back -> stays locked.
      expect(ctrl.handleLockedKey(EvTvAction.back, down(LogicalKeyboardKey.escape)), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.locked());

      // Second back after 1.6s -> stays locked.
      now = now.add(const Duration(milliseconds: 1600));
      expect(ctrl.handleLockedKey(EvTvAction.back, down(LogicalKeyboardKey.escape)), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.locked());

      // Third back 1.4s after second -> unlocks to none!
      now = now.add(const Duration(milliseconds: 1400));
      expect(ctrl.handleLockedKey(EvTvAction.back, down(LogicalKeyboardKey.escape)), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
    });

    testWidgets('C1.4.6 open rejects unregistered slots, opening/failed, credits & locked; registry toggles rightPanel', (tester) async {
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.opening));
      addTearDown(session.close);
      final ctrl = EvTvPlayerController(session: session, initialControlsVisible: false);
      addTearDown(ctrl.dispose);

      // Opening active -> rejects.
      expect(ctrl.isOpeningOverlayActive, isTrue);
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isFalse);
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // Failed active -> rejects.
      session.emit(session.copySnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure('err'),
      ));
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isFalse);

      // Ready & playing, credits active -> rejects.
      session.emit(session.copySnapshot(
        phase: PlaybackPhase.playing,
        creditsPrompt: CreditsPromptState.countingDown,
      ));
      expect(ctrl.isCreditsActive, isTrue);
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isFalse);

      // Clear credits -> normal playing.
      session.emit(session.copySnapshot(creditsPrompt: CreditsPromptState.hidden));

      // Unregistered rightPanel / leftPanel / modal -> rejects.
      expect(ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)), isFalse);
      expect(ctrl.open(const EvTvPlayerSurface.leftPanel()), isFalse);
      expect(ctrl.open(const EvTvPlayerSurface.modal(EvTvModalKind.dict)), isFalse);
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // Register rightPanel -> succeeds; resetForTest -> rejects again.
      EvTvPlayerRegistry.register(EvTvPlayerSlot.rightPanel, (_, _, _) => const SizedBox.shrink());
      expect(ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      ctrl.close();

      EvTvPlayerRegistry.resetForTest();
      expect(ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)), isFalse);

      // Locked -> rejects open.
      expect(ctrl.open(const EvTvPlayerSurface.locked()), isTrue);
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isFalse);
      expect(ctrl.surface.value, const EvTvPlayerSurface.locked());
    });

    testWidgets('C1.4.7 same-item reopen preserves stack while item change clears stack and resets surface', (tester) async {
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);
      final ctrl = EvTvPlayerController(session: session, initialControlsVisible: false);
      addTearDown(ctrl.dispose);

      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      expect(ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs)), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));

      // Same-item stream reopen (generation++ with unchanged target.itemId) preserves surface & return stack.
      session.emit(session.copySnapshot(generation: 2));
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));

      // Episode/item change resets surface to none and clears return stack.
      session.emit(session.copySnapshot(
        generation: 3,
        target: const PlayTarget(itemId: 'ep_6', seriesId: 's_bb', seasonId: 'sea_2', episodeNumber: 6),
      ));
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(ctrl.controlsVisible.value, isFalse);
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.none);
      expect(ctrl.back(), isFalse);
    });

    testWidgets('C1.4.8 compat layer keeps controlsVisible/activeMenu/activeDrawer/scrubFocused/subtitleSafeInsetsDu in sync', (tester) async {
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);
      EvTvPlayerRegistry.register(EvTvPlayerSlot.rightPanel, (_, _, _) => const SizedBox.shrink());
      EvTvPlayerRegistry.register(EvTvPlayerSlot.leftPanel, (_, _, _) => const SizedBox.shrink());
      final ctrl = EvTvPlayerController(session: session, initialControlsVisible: false);
      addTearDown(ctrl.dispose);

      expect(ctrl.controlsVisible.value, isFalse);
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.none);
      expect(ctrl.activeDrawer.value, EvTvPlayerDrawerKind.none);
      expect(ctrl.scrubFocused.value, isFalse);
      expect(ctrl.subtitleSafeInsetsDu.value, EdgeInsets.zero);

      ctrl.showControls();
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(ctrl.controlsVisible.value, isTrue);
      expect(ctrl.scrubFocused.value, isFalse);

      ctrl.setScrubFocused(true);
      expect(ctrl.surface.value, const EvTvPlayerSurface.scrub());
      expect(ctrl.controlsVisible.value, isTrue);
      expect(ctrl.scrubFocused.value, isTrue);

      ctrl.setScrubFocused(false);
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(ctrl.scrubFocused.value, isFalse);

      ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));
      expect(ctrl.controlsVisible.value, isTrue);
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.subtitles);
      expect(ctrl.subtitleSafeInsetsDu.value, const EdgeInsets.only(right: 686.0));
      expect(ctrl.subtitleRightOffsetDu.value, 686.0);

      ctrl.closeMenu();
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.none);
      expect(ctrl.subtitleSafeInsetsDu.value, EdgeInsets.zero);

      ctrl.openDrawer(EvTvPlayerDrawerKind.episodes);
      expect(ctrl.surface.value, const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.episodes));
      expect(ctrl.activeDrawer.value, EvTvPlayerDrawerKind.episodes);
      expect(ctrl.controlsVisible.value, isFalse);

      ctrl.closeDrawer();
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomBar());
      expect(ctrl.activeDrawer.value, EvTvPlayerDrawerKind.none);

      ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      expect(ctrl.subtitleSafeInsetsDu.value, const EdgeInsets.only(right: EvTvPlayerController.kRightPanelWidthDu));
      ctrl.close();

      ctrl.open(const EvTvPlayerSurface.leftPanel());
      expect(ctrl.subtitleSafeInsetsDu.value, const EdgeInsets.only(left: EvTvPlayerController.kLeftPanelWidthDu));
      ctrl.hideControls();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(ctrl.controlsVisible.value, isFalse);
      expect(ctrl.subtitleSafeInsetsDu.value, EdgeInsets.zero);
    });

    testWidgets('C1.4.9 qaFlags is none for plain session and reschedules pause card when EvTvQaAware returns to none', (tester) async {
      final plainSession = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(plainSession.close);
      final plainCtrl = EvTvPlayerController(session: plainSession, initialControlsVisible: false);
      addTearDown(plainCtrl.dispose);
      expect(plainCtrl.qaFlags.value, EvTvPlayerQaFlags.none);

      final qaSession = FakeTvQaPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.playing));
      addTearDown(qaSession.close);
      final qaCtrl = EvTvPlayerController(
        session: qaSession,
        initialControlsVisible: false,
        pauseCardDelay: const Duration(milliseconds: 1500),
      );
      addTearDown(qaCtrl.dispose);

      expect(qaCtrl.qaFlags.value, EvTvPlayerQaFlags.none);
      qaSession.setQaFlags(const EvTvPlayerQaFlags(pinTransient: true));
      expect(qaCtrl.qaFlags.value.pinTransient, isTrue);

      // Pause while pinTransient is true, then suppress pause card via interaction.
      qaSession.emit(qaSession.copySnapshot(phase: PlaybackPhase.paused));
      qaCtrl.open(const EvTvPlayerSurface.bottomBar());
      expect(qaCtrl.pauseCardVisible.value, isFalse);

      // Close to none and switch qaFlags back to none -> controller reschedules pause card timer per real phase.
      qaCtrl.close();
      qaSession.setQaFlags(EvTvPlayerQaFlags.none);
      expect(qaCtrl.qaFlags.value, EvTvPlayerQaFlags.none);
      await tester.pump(const Duration(milliseconds: 1400));
      expect(qaCtrl.pauseCardVisible.value, isFalse);
      await tester.pump(const Duration(milliseconds: 150));
      expect(qaCtrl.pauseCardVisible.value, isTrue);
    });
  });

  group('W1.5 — Page layer order, default slots, key dispatch, theme & QA gating', () {
    setUp(() {
      EvTvPlayerRegistry.resetForTest();
    });

    tearDown(() {
      EvTvPlayerRegistry.resetForTest();
    });

    testWidgets('C1.5.1 & C1.5.5 fixed 16-layer stack order, fullscreen video Positioned.fill & source check', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      final stack = tester.widget<Stack>(find.byKey(const Key('ev_tv_player_stack')));
      expect(stack.children.length, 16);
      expect(
        stack.children.map((w) => w.key).toList(),
        const <Key>[
          Key('ev_tv_player_layer_video'),
          Key('ev_tv_player_layer_scrim'),
          Key('ev_tv_player_layer_pause'),
          Key('ev_tv_player_layer_subtitle'),
          Key('ev_tv_player_layer_bottom_bar'),
          Key('ev_tv_player_layer_bottom_popup'),
          Key('ev_tv_player_layer_top_drawer'),
          Key('ev_tv_player_layer_right_panel'),
          Key('ev_tv_player_layer_left_panel'),
          Key('ev_tv_player_layer_modal'),
          Key('ev_tv_player_layer_top_bar'),
          Key('ev_tv_player_layer_lock_capsule'),
          Key('ev_tv_player_layer_skip_intro'),
          Key('ev_tv_player_layer_toast'),
          Key('ev_tv_player_layer_credits'),
          Key('ev_tv_player_layer_opening'),
        ],
      );

      // C1.5.5: Video layer is directly Positioned.fill and source has no BackdropFilter/ClipRRect/Transform/EvTvCreditsVideoFrame.
      final videoLayer = stack.children.first;
      expect(videoLayer, isA<Positioned>());
      final pos = videoLayer as Positioned;
      expect(pos.left, 0);
      expect(pos.right, 0);
      expect(pos.top, 0);
      expect(pos.bottom, 0);
      expect(pos.child.key, const Key('ev_tv_player_video_surface'));

      final pageSource = File('lib/embyview/ui/tv/player/ev_tv_player_page.dart').readAsStringSync();
      expect(pageSource.contains('BackdropFilter'), isFalse);
      expect(pageSource.contains('ClipRRect'), isFalse);
      expect(pageSource.contains('Transform'), isFalse);
      expect(pageSource.contains('EvTvCreditsVideoFrame'), isFalse);
    });

    testWidgets('C1.5.2 key dispatch table row-by-row for episode and movie', (tester) async {
      configureTvTestViewport(tester);
      final epSession = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(epSession.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: epSession, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      final ctrl = state.controller;
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // Unregistered rightPanel/leftPanel: Right/Left do not change surface or seek.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(epSession.seekBys, isEmpty);

      // mediaRewind / mediaFastForward -> seekBy(∓10s) without waking bottom bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.pump();
      expect(epSession.seekBys, [const Duration(seconds: -10), const Duration(seconds: 10)]);
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // OK in none -> handleOk (pause, surface stays none, pauseHintsNonce++).
      final hintsBefore = ctrl.pauseHintsNonce.value;
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(epSession.pauseCalls, 1);
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(ctrl.pauseHintsNonce.value, hintsBefore + 1);

      // OK again -> resume, surface stays none.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(epSession.resumeCalls, 1);
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // Down in none -> scrub.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.scrub());
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_scrub');

      // Close scrub back to none (legacy Stage-1 scrub bar steps Back -> bottomBar -> none).
      ctrl.close();
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // Up in none (episode) -> topDrawer(episodes); Menu key closes topDrawer.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.episodes));

      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // Register fake rightPanel -> Menu key in none opens rightPanel(play), Menu again closes it.
      EvTvPlayerRegistry.register(
        EvTvPlayerSlot.rightPanel,
        (_, _, s) => s.kind == EvTvSurfaceKind.rightPanel
            ? SizedBox(key: Key('fake_right_${s.rightTab?.name}'))
            : const SizedBox.shrink(),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
      expect(find.byKey(const Key('fake_right_play')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());

      // Movie: Up in none -> topDrawer(chapters).
      final movieSession = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(isMovie: true));
      addTearDown(movieSession.close);
      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(key: const Key('movie_player'), session: movieSession, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();
      final movieCtrl = tester.state<EvTvPlayerPageState>(find.byKey(const Key('movie_player'))).controller;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(movieCtrl.surface.value, const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.chapters));
    });

    testWidgets('C1.5.3 zero persistent focusable buttons when playing in none surface', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.playing));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(ctrl.introPromptActive, isFalse);
      expect(find.byType(EvTvFocusable), findsNothing);
    });

    testWidgets('C1.5.4 player follows FakeTvPreferences theme and defaults to Cinema without services', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = FakeTvAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, services: services, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      var ctx = tester.element(find.byKey(const Key('ev_tv_player_page')));
      expect(EvTvTokens.of(ctx).isPaper, isFalse);

      await prefs.update(const LocalPreferences(theme: ThemeMode.paper));
      await tester.pumpAndSettle();
      ctx = tester.element(find.byKey(const Key('ev_tv_player_page')));
      expect(EvTvTokens.of(ctx).isPaper, isTrue);

      // Without services -> Cinema fallback.
      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(key: const Key('no_services_player'), session: session, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();
      ctx = tester.element(find.byKey(const Key('ev_tv_player_page')));
      expect(EvTvTokens.of(ctx).isPaper, isFalse);
    });

    testWidgets('C1.5.6 registered fake rightPanel opens on Right and Back closes returning focus to root', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);

      final panelFocus = FocusNode(debugLabel: 'fake_right_panel_focus');
      addTearDown(panelFocus.dispose);
      EvTvPlayerRegistry.register(
        EvTvPlayerSlot.rightPanel,
        (_, _, s) {
          if (s.kind != EvTvSurfaceKind.rightPanel) return const SizedBox.shrink();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (panelFocus.canRequestFocus && panelFocus.context?.mounted == true) {
              panelFocus.requestFocus();
            }
          });
          return Focus(
            focusNode: panelFocus,
            child: const SizedBox(key: Key('fake_right_panel'), width: 464, height: 1080),
          );
        },
      );

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_root');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      expect(find.byKey(const Key('fake_right_panel')), findsOneWidget);
      expect(panelFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(find.byKey(const Key('fake_right_panel')), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_root');
    });

    testWidgets('C1.5.7 layer 2 bottom gradient only in scrub/bottomBar/bottomPopup and subtitles stay pure white in Paper', (tester) async {
      configureTvTestViewport(tester);
      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(minutes: 16),
            end: Duration(minutes: 17),
            text: 'Pure white subtitle',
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

      EvTvPlayerRegistry.register(
        EvTvPlayerSlot.rightPanel,
        (_, _, s) => s.kind == EvTvSurfaceKind.rightPanel
            ? const SizedBox(key: Key('fake_right_for_grad'))
            : const SizedBox.shrink(),
      );

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, services: services, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;

      // Subtitles stay pure white even in Paper theme.
      final subText = tester.widget<Text>(find.byKey(const Key('ev_tv_player_subtitle_primary')));
      expect(subText.style?.color, const Color(0xFFFFFFFF));

      // none -> no bottom gradient.
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsNothing);

      // scrub -> bottom gradient visible.
      ctrl.open(const EvTvPlayerSurface.scrub());
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsOneWidget);

      // bottomBar -> bottom gradient visible.
      ctrl.replaceTop(const EvTvPlayerSurface.bottomBar());
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsOneWidget);

      // bottomPopup -> bottom gradient visible.
      ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsOneWidget);

      // topDrawer -> no bottom gradient.
      ctrl.close();
      ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.episodes));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsNothing);

      // rightPanel -> no bottom gradient.
      ctrl.close();
      ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsNothing);

      // locked -> no bottom gradient.
      ctrl.open(const EvTvPlayerSurface.locked());
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_bottom_gradient')), findsNothing);
    });

    testWidgets('C1.5.8 QA flags gate credits playNext and failure retryOpen countdowns', (tester) async {
      configureTvTestViewport(tester);

      // 1) Credits frozen -> playNext 0 times; unfreeze & re-enter credits -> playNext 1 time.
      final creditsSession = FakeTvQaPlaybackSession(
        sampleTvEpisodeSnapshot(creditsPrompt: CreditsPromptState.countingDown),
        initialFlags: const EvTvPlayerQaFlags(frozen: {EvTvQaField.credits}),
      );
      addTearDown(creditsSession.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          key: const Key('qa_credits_player'),
          session: creditsSession,
          creditsCountdownDuration: const Duration(seconds: 3),
          autoTickCredits: true,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(creditsSession.playNextCalls, 0);

      // Unfreeze and re-enter credits -> countdown ticks and calls playNext once.
      creditsSession.emit(creditsSession.copySnapshot(creditsPrompt: CreditsPromptState.hidden));
      creditsSession.setQaFlags(EvTvPlayerQaFlags.none);
      await tester.pumpAndSettle();
      creditsSession.emit(creditsSession.copySnapshot(creditsPrompt: CreditsPromptState.countingDown));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(creditsSession.playNextCalls, 1);

      // 2) Failure frozen -> retryOpen 0 times; unfreeze -> countdown ticks and calls retryOpen once.
      final failSession = FakeTvQaPlaybackSession(
        sampleTvEpisodeSnapshot(
          phase: PlaybackPhase.failed,
          failure: const EmbyViewFailure(
            '115 限流',
            code: 'rateLimited115',
            httpStatus: 403,
            sourceLabel: '115 网盘',
            isRateLimited: true,
          ),
        ),
        initialFlags: const EvTvPlayerQaFlags(frozen: {EvTvQaField.failure}),
      );
      addTearDown(failSession.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          key: const Key('qa_fail_player'),
          session: failSession,
          retryCountdownSeconds: 3,
          autoTickRetry: true,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(failSession.retryOpenCalls, 0);

      // Unfreeze -> countdown runs and calls retryOpen once.
      failSession.setQaFlags(EvTvPlayerQaFlags.none);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(failSession.retryOpenCalls, 1);
    });
  });
}
