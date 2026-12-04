import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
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

      // Dismiss this second intro, then switch episode (generation++) -> dismissed record clears.
      ctrl.dismissIntroPrompt();
      expect(ctrl.introPromptActive, isFalse);
      session.emit(session.copySnapshot(
        generation: 2,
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

    testWidgets('C1.4.7 generation change clears return stack and resets surface to none', (tester) async {
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(session.close);
      final ctrl = EvTvPlayerController(session: session, initialControlsVisible: false);
      addTearDown(ctrl.dispose);

      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      expect(ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs)), isTrue);
      expect(ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs));

      session.emit(session.copySnapshot(generation: 2));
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
}
