import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/rendering.dart' show RenderAnimatedOpacity;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/tv/android_tv_back_guard.dart';
import 'package:moonfin/embyview/tv/android_tv_subtitle_insets.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/open/ev_player_opening.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_credits_overlay.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_pause_overlay.dart';
import 'package:moonfin/util/tv_ui_scale.dart';

void main() {
  group('B2-1 Android TV shared player wiring', () {
    testWidgets(
      'Android TV stageFivePlayer builds shared EvPlayerPage with transparent video pass-through; desktop stays opaque',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final session = _FakePlaybackSession(_playingSnapshot());
        addTearDown(session.dispose);
        final guard = AndroidTvPlayerBackGuard(graceDuration: const Duration(seconds: 2));
        addTearDown(guard.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              isAndroidTv: true,
              child: Builder(
                builder: (ctx) => buildStageFivePlayerPage(
                  ctx,
                  session,
                  isAndroidTvOverride: true,
                  backGuard: guard,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(EvPlayerPage), findsOneWidget);
        final page = tester.widget<EvPlayerPage>(find.byType(EvPlayerPage));
        expect(page.transparentVideoSurface, isTrue);

        final rootBox = tester.widget<ColoredBox>(find.byKey(const Key('ev_player_page')));
        expect(rootBox.color, const Color(0x00000000));

        final videoFrame = tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame));
        expect(videoFrame.transparent, isTrue);
        final frameBox = tester.widget<AnimatedContainer>(
          find.byKey(const Key('ev_credits_video_frame_box')),
        );
        expect((frameBox.decoration as BoxDecoration?)?.color, const Color(0x00000000));

        expect(find.byType(EvPlayerOpeningClip), findsNothing);
        expect(guard.blocking, isTrue);

        // Desktop / Mac path keeps default opaque black background.
        await tester.pumpWidget(
          MaterialApp(
            home: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.desk,
              child: Builder(
                builder: (ctx) => buildStageFivePlayerPage(
                  ctx,
                  session,
                  isAndroidTvOverride: false,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final deskPage = tester.widget<EvPlayerPage>(find.byType(EvPlayerPage));
        expect(deskPage.transparentVideoSurface, isFalse);
        final deskRootBox = tester.widget<ColoredBox>(find.byKey(const Key('ev_player_page')));
        expect(deskRootBox.color, const Color(0xFF000000));
        final deskFrameBox = tester.widget<AnimatedContainer>(
          find.byKey(const Key('ev_credits_video_frame_box')),
        );
        expect((deskFrameBox.decoration as BoxDecoration?)?.color, const Color(0xFF000000));
      },
    );

    testWidgets(
      'system back hides open control bar first, exits on next back, and guard absorbs only one delayed duplicate back',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final session = _FakePlaybackSession(_playingSnapshot());
        addTearDown(session.dispose);
        final guard = AndroidTvPlayerBackGuard(graceDuration: const Duration(seconds: 2));
        addTearDown(guard.dispose);
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            home: const Scaffold(body: Text('home-base')),
          ),
        );

        unawaited(
          navKey.currentState!.push<void>(
            MaterialPageRoute<void>(
              builder: (_) => AndroidTvPlayerBackGuardScope(
                guard: guard,
                child: const Scaffold(body: Text('detail-under-player')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('detail-under-player'), findsOneWidget);

        unawaited(
          navKey.currentState!.push<PlayTarget>(
            PageRouteBuilder<PlayTarget>(
              pageBuilder: (ctx, _, _) => EvThemeScope(
                themeMode: ThemeMode.cinema,
                sizeClass: EvSizeClass.big,
                isAndroidTv: true,
                child: Builder(
                  builder: (innerCtx) => buildStageFivePlayerPage(
                    innerCtx,
                    session,
                    isAndroidTvOverride: true,
                    backGuard: guard,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        expect(find.byType(EvPlayerPage), findsOneWidget);
        expect(guard.blocking, isTrue);

        // Open control bar with Down key.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        final controlsBefore = tester.widget<EvPlayerControls>(find.byType(EvPlayerControls));
        expect(controlsBefore.visible, isTrue);

        // First system back: collapses control bar only, stays in player.
        await navKey.currentState!.maybePop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(EvPlayerPage), findsOneWidget);
        final controlsAfter = tester.widget<EvPlayerControls>(find.byType(EvPlayerControls));
        expect(controlsAfter.visible, isFalse);

        // Second system back (bar closed): exits player cleanly.
        await navKey.currentState!.maybePop();
        await tester.pumpAndSettle();
        expect(find.byType(EvPlayerPage), findsNothing);
        expect(find.text('detail-under-player'), findsOneWidget);
        expect(guard.blocking, isTrue);

        // Delayed duplicate onBackPressed() from Android is absorbed once.
        await navKey.currentState!.maybePop();
        await tester.pumpAndSettle();
        expect(find.text('detail-under-player'), findsOneWidget);
        expect(guard.blocking, isFalse);

        // Next user back pops the detail route normally.
        final popped = await navKey.currentState!.maybePop();
        await tester.pumpAndSettle();
        expect(popped, isTrue);
        expect(find.text('detail-under-player'), findsNothing);
        expect(find.text('home-base'), findsOneWidget);
      },
    );

    testWidgets('a failed player puts the remote on a button and one Back leaves', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = _FakePlaybackSession(_playingSnapshot());
      addTearDown(session.dispose);
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navKey, home: const Text('detail')));
      unawaited(
        navKey.currentState!.push<PlayTarget>(
          PageRouteBuilder<PlayTarget>(
            pageBuilder: (_, _, _) => EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              isAndroidTv: true,
              child: EvPlayerPage(session: session, transparentVideoSurface: true),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      // Fail with the control bar up: it is hidden by the error page.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      session._emit(session._copy(phase: PlaybackPhase.failed));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      bool focusIn(String key) {
        var found = false;
        FocusManager.instance.primaryFocus!.context!.visitAncestorElements((e) {
          found = e.widget.key == Key(key);
          return !found;
        });
        return found;
      }

      expect(focusIn('ev_player_opening_retry'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focusIn('ev_player_opening_back'), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(EvPlayerPage), findsNothing);
      expect(find.text('detail'), findsOneWidget);
    });

    testWidgets('subtitle insets are in screen units, not the magnified TV canvas', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = _FakePlaybackSession(_playingSnapshot());
      addTearDown(session.dispose);
      final guard = AndroidTvPlayerBackGuard();
      addTearDown(guard.dispose);
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => TvUiScale(child: child!),
          home: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.big,
            isAndroidTv: true,
            child: Builder(
              builder: (context) => buildStageFivePlayerPage(
                context,
                session,
                isAndroidTvOverride: true,
                backGuard: guard,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 10.5rem of the 1920-wide design, on a screen 960 points across.
      expect(session.subtitleSafeInsetsHistory.last.bottom, closeTo(10.5 * 0.01795 * 960, 0.5));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets(
      'big-screen Android TV shared player subtree renders zero BackdropFilter and zero ImageFiltered',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final session = _FakePlaybackSession(_playingSnapshot());
        addTearDown(session.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              isAndroidTv: true,
              child: EvPlayerPage(
                session: session,
                transparentVideoSurface: true,
                initialBarFocus: PlayerBarFocus.buttons,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));

        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(ImageFiltered), findsNothing);

        // Side panel open in big-screen mode: still zero blur and control bar hides.
        await tester.pumpWidget(
          MaterialApp(
            home: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              isAndroidTv: true,
              child: EvPlayerPage(
                key: const ValueKey('panel-open'),
                session: session,
                transparentVideoSurface: true,
                initialPanelOpen: true,
                initialPanelTab: 'subs',
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));

        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(ImageFiltered), findsNothing);
        final controlsWithPanel = tester.widget<EvPlayerControls>(find.byType(EvPlayerControls));
        expect(controlsWithPanel.visible, isFalse);
      },
    );

    testWidgets(
      'EvPlayer.open preserves ancestor EvThemeScope.isAndroidTv on rootNavigator routes',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final session = _FakePlaybackSession(_playingSnapshot());
        addTearDown(session.dispose);
        final prefs = _MemoryPreferences();
        final services = _MinimalServices(prefs, _FakePlayback(session));
        EvSizeClass? observedSize;
        BuildContext? launchCtx;
        final stage = EvStageController();
        addTearDown(stage.dispose);
        final immersion = Immersion();
        addTearDown(immersion.dispose);
        final shell = EvShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: EvThemeScope(
              preferences: prefs,
              isAndroidTv: true,
              child: EvScope(
                services: services,
                stage: stage,
                immersion: immersion,
                shell: shell,
                child: Builder(
                  builder: (ctx) {
                    launchCtx = ctx;
                    return const Scaffold(body: Text('launcher'));
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        unawaited(
          EvPlayer.open(
            launchCtx!,
            const PlayTarget(itemId: 'item-tv-1'),
            builder: (ctx, _, {origin, art}) {
              observedSize = EvScaleScope.of(ctx);
              return const SizedBox.shrink(key: Key('probe-player'));
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('probe-player')), findsOneWidget);
        expect(observedSize, EvSizeClass.big);

        Navigator.of(launchCtx!, rootNavigator: true).pop();
        await tester.pumpAndSettle();
      },
    );

    for (final paired in [false, true]) {
      testWidgets('TV learning cue clears popovers and returns (paired=$paired)', (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final session = _FakePlaybackSession(PlaybackSnapshot(
          generation: 1,
          target: const PlayTarget(itemId: 'item-tv-1'),
          phase: PlaybackPhase.paused,
          position: const Duration(seconds: 26),
          duration: const Duration(minutes: 45),
          firstFrameLatency: const Duration(milliseconds: 120),
          audioTracks: const [
            PlaybackTrack(id: 'a', name: 'English', language: 'eng', source: PlaybackTrackSource.embedded),
          ],
          selectedAudioId: 'a',
          subtitleTracks: [
            PlaybackTrack(id: 's', name: 'SRT', language: paired ? 'eng' : 'und', source: PlaybackTrackSource.embyExternal),
            if (paired) const PlaybackTrack(id: 'zh', name: '中文', language: 'chi', source: PlaybackTrackSource.embyExternal),
          ],
          selectedSubtitleId: 's',
          secondarySubtitleId: paired ? 'zh' : null,
          liveNativeSubtitle: LiveNativeSubtitleCue(
            id: 'paused',
            start: const Duration(seconds: 24),
            end: const Duration(seconds: 28),
            primaryText: paired ? 'English line' : '中文字幕',
            secondaryText: paired ? '中文译文' : null,
          ),
        ));
        addTearDown(session.dispose);
        await tester.pumpWidget(MaterialApp(
          home: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.big,
            isAndroidTv: true,
            child: Builder(builder: (ctx) =>
                buildStageFivePlayerPage(ctx, session, isAndroidTvOverride: true)),
          ),
        ));
        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 900));
          await tester.pump();
        }
        Finder byKey(String name) => find.byKey(Key(name));
        final cue = byKey('ev_learning_cue_paused');
        final translation = byKey('ev_learning_cue_translation');
        Future<void> tap(String name) async {
          await tester.tap(byKey(name));
          await settle();
        }
        void check(String name, {bool learning = true}) {
          final panel = tester.getRect(byKey(name));
          final safe = session.subtitleSafeInsetsHistory.last.deflateRect(
            const Rect.fromLTWH(0, 0, 1920, 1080),
          );
          expect(safe.overlaps(panel), isFalse);
          if (!learning) {
            expect(cue, findsNothing);
            return;
          }
          expect(translation, paired ? findsOneWidget : findsNothing);
          final lines = find.descendant(of: cue, matching: find.byType(Text));
          expect(lines, findsWidgets);
          for (final text in tester.widgetList<Text>(lines)) {
            final bounds = tester.getRect(find.byWidget(text));
            expect(bounds.overlaps(panel), isFalse, reason: '${text.data} $bounds vs $name $panel');
          }
          expect(tester.getCenter(cue).dx, closeTo(safe.center.dx, 1));
        }
        await settle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle();
        final original = tester.getRect(cue);
        expect(original.center.dx, closeTo(960, 1));
        await tap('ev_player_info');
        check('ev_player_pause_card');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        expect(tester.getRect(cue), original);
        await tester.tap(byKey('ev_player_tab_subs'));
        await tester.pump();
        check('ev_player_popover_subs');
        await tester.pump(const Duration(seconds: 3));
        check('ev_player_popover_subs');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        expect(tester.getRect(cue), original);
        await tap('ev_player_speed');
        check('ev_player_popover_speed');
        await tester.tap(byKey('ev_pop_speed_stats'));
        for (final ms in [0, 70, 70, 3000]) {
          await tester.pump(Duration(milliseconds: ms));
          expect(byKey('ev_player_popover_speed'), findsNothing);
          check('ev_stats_popover');
        }
        await tap('ev_stats_popover_close');
        expect(tester.getRect(cue), original);
        await tap('ev_player_learning');
        await tap('ev_pop_learn_exit');
        expect(cue, findsNothing);
        final barOnly = session.subtitleSafeInsetsHistory.last;
        await tap('ev_player_tab_subs');
        check('ev_player_popover_subs', learning: false);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        expect(session.subtitleSafeInsetsHistory.last, barOnly);
        await tap('ev_player_speed');
        await tap('ev_pop_speed_stats');
        check('ev_stats_popover', learning: false);
        await tap('ev_stats_popover_close');
        expect(session.subtitleSafeInsetsHistory.last, barOnly);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      });
    }

    testWidgets('TV pause card waits for native subtitles when closing the subtitle popup', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = _FakePlaybackSession(_playingSnapshot());
      addTearDown(session.dispose);
      await tester.pumpWidget(MaterialApp(
        home: EvThemeScope(
          themeMode: ThemeMode.cinema,
          sizeClass: EvSizeClass.big,
          isAndroidTv: true,
          child: Builder(builder: (ctx) =>
              buildStageFivePlayerPage(ctx, session, isAndroidTvOverride: true)),
        ),
      ));
      bool cardVisible() => tester.widget<EvPauseOverlay>(find.byType(EvPauseOverlay)).visible;
      double paintedOpacity() => tester.renderObject<RenderAnimatedOpacity>(
        find.ancestor(
          of: find.byKey(const Key('ev_player_pause_card')),
          matching: find.byType(FadeTransition),
        ).first,
      ).opacity.value;
      late EdgeInsets pausedInsets;
      late Rect pauseCard;
      final popup = find.byKey(const Key('ev_player_popover_subs'));
      void checkSharedArea() {
        // Even a stale Flutter surface with the whole old card must be safe.
        final subtitles = pausedInsets.deflateRect(const Rect.fromLTWH(0, 0, 1920, 1080));
        expect(subtitles.overlaps(pauseCard), isFalse);
        expect(subtitles.width, greaterThan(480));
        expect(session.subtitleSafeInsetsHistory.last, pausedInsets);
        if (popup.evaluate().isNotEmpty) {
          final menu = tester.getRect(popup);
          expect(menu.left, greaterThanOrEqualTo(0));
          expect(menu.right, lessThanOrEqualTo(pauseCard.right + 0.01));
          expect(subtitles.overlaps(menu), isFalse);
        }
      }
      Future<void> openSubtitles() async {
        final moves = session.subtitleSafeInsetsHistory.length;
        await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
        await tester.pump();
        // Inspect the render object, not just the target of AnimatedOpacity.
        expect(cardVisible(), isFalse);
        expect(paintedOpacity(), 0);
        checkSharedArea();
        for (final ms in [16, 16, 128, 100]) {
          await tester.pump(Duration(milliseconds: ms));
          expect(paintedOpacity(), 0);
          checkSharedArea();
        }
        await tester.pumpAndSettle();
        expect(cardVisible(), isFalse);
        expect(popup, findsOneWidget);
        expect(find.byKey(const Key('ev_pop_sub_s1')).hitTestable(), findsOneWidget);
        expect(session.subtitleSafeInsetsHistory.skip(moves), everyElement(pausedInsets));
        checkSharedArea();
      }
      Future<Completer<void>> closeSubtitles() async {
        final move = session.nextInsetsGate = Completer<void>();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(const Key('ev_player_popover_subs')), findsNothing);
        checkSharedArea();
        expect(cardVisible(), isFalse);
        await tester.pump(const Duration(milliseconds: 200));
        expect(cardVisible(), isFalse);
        return move;
      }

      await tester.pumpAndSettle();
      await session.pause();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(cardVisible(), isTrue);
      expect(paintedOpacity(), 1);
      pausedInsets = session.subtitleSafeInsetsHistory.last;
      pauseCard = tester.getRect(find.byKey(const Key('ev_player_pause_card')));
      expect(pausedInsets.left, greaterThan(0));
      await openSubtitles();
      await tester.tap(find.byKey(const Key('ev_pop_sub_s1')));
      await tester.pumpAndSettle();
      expect(cardVisible(), isTrue);
      expect(popup, findsNothing);
      checkSharedArea();
      await openSubtitles();
      final first = await closeSubtitles();
      // A stale acknowledgement for an identical layout cannot release the
      // next handoff when the viewer quickly reopens and closes the popup.
      await openSubtitles();
      final second = await closeSubtitles();
      first.complete();
      await tester.pumpAndSettle();
      expect(cardVisible(), isFalse);
      second.complete();
      await tester.pump();
      expect(cardVisible(), isFalse);
      await tester.pumpAndSettle();
      expect(cardVisible(), isTrue);

      await openSubtitles();
      final failed = await closeSubtitles();
      failed.completeError(PlatformException(code: 'INJECTED'));
      await tester.pumpAndSettle();
      expect(cardVisible(), isFalse);

      // Reverse again while the menu is opening.
      await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final moves = session.subtitleSafeInsetsHistory.length;
      final retry = await closeSubtitles();
      expect(session.subtitleSafeInsetsHistory, hasLength(moves + 1));
      retry.complete();
      await tester.pumpAndSettle();
      expect(cardVisible(), isTrue);

      // A delayed opening must not uncover either overlay during a later close.
      final opening = session.nextInsetsGate = Completer<void>();
      await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pumpAndSettle();
      checkSharedArea();
      expect(find.byKey(const Key('ev_player_popover_subs')), findsNothing);
      expect(cardVisible(), isFalse);
      final closing = await closeSubtitles();
      opening.complete();
      await tester.pumpAndSettle();
      expect(cardVisible(), isFalse);
      expect(find.byKey(const Key('ev_player_popover_subs')), findsNothing);
      closing.complete();
      await tester.pumpAndSettle();
      expect(cardVisible(), isTrue);

      await openSubtitles();
      final interrupted = await closeSubtitles();
      await session.resume();
      await tester.pump();
      interrupted.complete();
      await tester.pumpAndSettle();
      expect(cardVisible(), isFalse);
      expect(session.subtitleSafeInsetsHistory.last.left, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('TV subtitles clear pause, film info, quick subtitles and stats, then return', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = _FakePlaybackSession(_playingSnapshot());
      addTearDown(session.dispose);
      await tester.pumpWidget(MaterialApp(
        home: EvThemeScope(
          themeMode: ThemeMode.cinema,
          sizeClass: EvSizeClass.big,
          isAndroidTv: true,
          child: Builder(builder: (ctx) =>
              buildStageFivePlayerPage(ctx, session, isAndroidTvOverride: true)),
        ),
      ));
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();
      }
      EdgeInsets insets() => session.subtitleSafeInsetsHistory.last;
      void expectClear(String key) {
        final card = tester.getRect(find.byKey(Key(key)));
        final area = insets().deflateRect(const Rect.fromLTWH(0, 0, 1920, 1080));
        expect(area.width, greaterThan(480));
        expect(area.overlaps(card), isFalse, reason: '$key $card, subtitles $area');
      }
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(Key(key)));
        await settle();
      }
      await settle();
      await session.pause();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await settle();
      expectClear('ev_player_pause_card');
      await session.resume();
      await settle();
      expect(insets(), EdgeInsets.zero);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle();
      final barOnly = insets();
      expect(barOnly.bottom, greaterThan(0));
      expect(session.snapshot.phase, PlaybackPhase.playing);
      await tap('ev_player_tab_subs');
      expectClear('ev_player_popover_subs');
      expect(insets().right, greaterThan(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(insets(), barOnly);

      await tap('ev_player_info');
      expectClear('ev_player_pause_card');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(insets(), barOnly);
      await tap('ev_player_tab_subs');
      expectClear('ev_player_popover_subs');
      expect(session.snapshot.phase, PlaybackPhase.paused);
      expect(insets().left, greaterThan(0));
      expect(insets().bottom, barOnly.bottom);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('ev_player_popover_subs')), findsNothing);
      await settle();
      expect(insets(), barOnly);
      await tap('ev_player_speed');
      expectClear('ev_player_popover_speed');
      await tester.tap(find.byKey(const Key('ev_pop_speed_stats')));
      await tester.pump();
      // The outgoing speed card used to linger above the statistics for
      // 140 ms, after the subtitle area had already widened.
      for (final ms in [0, 70, 90]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(find.byKey(const Key('ev_player_popover_speed')), findsNothing);
        expectClear('ev_stats_popover');
      }
      await settle();
      expectClear('ev_stats_popover');
      await tap('ev_stats_popover_close');
      expect(insets(), barOnly);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets(
      'Android TV shared player reports chrome layout to session.setSubtitleSafeInsets across bar, side panel, credits and dispose',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final session = _FakePlaybackSession(_playingSnapshot());
        addTearDown(session.dispose);
        final guard = AndroidTvPlayerBackGuard(graceDuration: const Duration(seconds: 2));
        addTearDown(guard.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              isAndroidTv: true,
              child: Builder(
                builder: (ctx) => buildStageFivePlayerPage(
                  ctx,
                  session,
                  isAndroidTvOverride: true,
                  backGuard: guard,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));

        // 1. Controls hidden -> zero insets.
        expect(session.subtitleSafeInsetsHistory, isNotEmpty);
        expect(session.subtitleSafeInsetsHistory.last, EdgeInsets.zero);

        // 2. Open control bar -> bottom inset raised above scrub bar, right == 0.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.pump();
        expect(session.subtitleSafeInsetsHistory.last.bottom, greaterThan(0));
        expect(session.subtitleSafeInsetsHistory.last.right, 0);

        // 3. Hide control bar -> returns to EdgeInsets.zero.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump();
        expect(session.subtitleSafeInsetsHistory.last, EdgeInsets.zero);

        // 4. Side panel open -> right inset clears panel width, bottom == 0.
        final panelSession = _FakePlaybackSession(_playingSnapshot());
        addTearDown(panelSession.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              isAndroidTv: true,
              child: EvPlayerPage(
                key: const ValueKey('panel-insets'),
                session: panelSession,
                transparentVideoSurface: true,
                initialPanelOpen: true,
                initialPanelTab: 'subs',
                onChromeLayoutChanged: (layout) => unawaited(
                  panelSession.setSubtitleSafeInsets(
                    resolveAndroidTvSubtitleSafeInsets(layout),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        expect(panelSession.subtitleSafeInsetsHistory, isNotEmpty);
        expect(panelSession.subtitleSafeInsetsHistory.last.right, greaterThan(0));
        expect(panelSession.subtitleSafeInsetsHistory.last.bottom, 0);

        // 5. Unmounting resets native subtitle safe insets to zero.
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pump();
        expect(panelSession.subtitleSafeInsetsHistory.last, EdgeInsets.zero);

        // 6. Pure mapping rules for credits card and drawer priority.
        expect(
          resolveAndroidTvSubtitleSafeInsets(
            const EvPlayerChromeLayout(
              controlsVisible: true,
              controlsHeight: 180,
              creditsVisible: true,
              creditsRightWidth: 420,
            ),
          ),
          const EdgeInsets.only(right: 420),
        );
        expect(
          resolveAndroidTvSubtitleSafeInsets(
            const EvPlayerChromeLayout(
              controlsVisible: true,
              controlsHeight: 180,
              drawerBottomHeight: 320,
            ),
          ),
          const EdgeInsets.only(bottom: 320),
        );

        // 7. Desktop: the bar still covers the bottom while a side panel is open.
        expect(
          resolveDesktopSubtitleSafeInsets(
            const EvPlayerChromeLayout(
              controlsVisible: true,
              controlsHeight: 180,
              sidePanelOpen: true,
              sidePanelWidth: 400,
            ),
          ),
          const EdgeInsets.only(bottom: 180),
        );
        expect(resolveDesktopSubtitleSafeInsets(const EvPlayerChromeLayout()), EdgeInsets.zero);
      },
    );
  });
}

PlaybackSnapshot _playingSnapshot() => const PlaybackSnapshot(
  generation: 1,
  target: PlayTarget(itemId: 'item-tv-1'),
  phase: PlaybackPhase.playing,
  position: Duration(seconds: 90),
  duration: Duration(minutes: 45),
  firstFrameLatency: Duration(milliseconds: 120),
  audioTracks: [
    PlaybackTrack(id: 'a1', name: '中文', source: PlaybackTrackSource.embedded),
  ],
  subtitleTracks: [
    PlaybackTrack(id: 's1', name: '简体中文', source: PlaybackTrackSource.embedded),
  ],
  selectedAudioId: 'a1',
  selectedSubtitleId: 's1',
);

class _FakePlaybackSession implements PlaybackSession {
  _FakePlaybackSession(this._snap);
  PlaybackSnapshot _snap;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  final List<EdgeInsets> subtitleSafeInsetsHistory = [];
  Completer<void>? nextInsetsGate;

  @override
  PlaybackSnapshot get snapshot => _snap;

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  @override
  Widget videoSurface({Key? key}) => SizedBox.expand(key: key);

  void _emit(PlaybackSnapshot next) {
    _snap = next;
    if (!_changes.isClosed) _changes.add(next);
  }

  @override
  Future<void> pause() async => _emit(_copy(phase: PlaybackPhase.paused));

  @override
  Future<void> resume() async => _emit(_copy(phase: PlaybackPhase.playing));

  @override
  Future<void> seek(Duration position) async => _emit(_copy(position: position));

  @override
  Future<void> seekBy(Duration delta) => seek(_snap.position + delta);

  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {}
  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {
    subtitleSafeInsetsHistory.add(insets);
    final gate = nextInsetsGate;
    nextInsetsGate = null;
    await gate?.future;
  }
  @override
  Future<void> selectAudio(String trackId) async {}
  @override
  Future<void> selectSubtitle(String? trackId) async {}
  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {}
  @override
  Future<void> setAnime4k(bool enabled) async {}
  @override
  Future<void> setAnime4kComparison(double? split) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}
  @override
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {}
  @override
  Future<void> dismissCreditsPrompt() async {}
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() async {}
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;

  void dispose() => unawaited(_changes.close());

  PlaybackSnapshot _copy({PlaybackPhase? phase, Duration? position}) =>
      PlaybackSnapshot(
        generation: _snap.generation,
        target: _snap.target,
        phase: phase ?? _snap.phase,
        position: position ?? _snap.position,
        duration: _snap.duration,
        firstFrameLatency: _snap.firstFrameLatency,
        audioTracks: _snap.audioTracks,
        subtitleTracks: _snap.subtitleTracks,
        selectedAudioId: _snap.selectedAudioId,
        selectedSubtitleId: _snap.selectedSubtitleId,
        secondarySubtitleId: _snap.secondarySubtitleId,
        liveNativeSubtitle: _snap.liveNativeSubtitle,
      );
}

class _FakePlayback implements EmbyViewPlayback {
  _FakePlayback(this.session);
  final PlaybackSession session;

  @override
  PlaybackSession open(PlayTarget target) => session;

  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MinimalServices implements EmbyViewServices {
  _MinimalServices(this.preferences, this.playback);

  @override
  final EmbyViewPreferences preferences;

  @override
  final EmbyViewPlayback playback;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MemoryPreferences implements EmbyViewPreferences {
  LocalPreferences _current = const LocalPreferences();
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

  @override
  Future<bool> authorizeMediaFolder({required String embyRoot}) async => false;
  @override
  Future<void> clearSmbMediaFolder() async {}
  @override
  Future<MediaFolderStatus> configureSmbMediaFolder(
    SmbMediaFolderConfig config, {
    required String username,
    required String password,
  }) async => const MediaFolderStatus(state: MediaFolderState.unconfigured);
  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {};
  @override
  Future<MediaFolderStatus> mediaFolderStatus() async =>
      const MediaFolderStatus(state: MediaFolderState.unconfigured);
  @override
  Future<void> removeCustomZone(String zoneId) async {}
  @override
  Future<void> reorderZones(List<String> ids) async {}
  @override
  Future<void> resetZones() async {}
  @override
  Future<void> saveZone(ZonePreference value) async {}
  @override
  Future<void> setSecret(SecretKind kind, String? value) async {}
}
