// ignore: deprecated_member_use
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';
import 'package:moonfin/ui/navigation/focus_route_observer.dart';
import 'package:moonfin/util/platform_detection.dart';

import 'tv_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EvTvPlayerPage — Skip Intro, Credits, Error retry & Subtitles', () {
    testWidgets('C3.3: skip intro slides in with auto-focus and OK calls session.skipIntro()', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        position: const Duration(seconds: 20),
        introRange: const TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 95)),
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_player_skip_intro')), findsOneWidget);
      expect(find.text('跳过片头'), findsOneWidget);

      // Focus automatically landed on Skip Intro -> pressing OK calls skipIntro().
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.skipIntroCalls, 1);
      // Position jumped to end of intro -> button disappears.
      expect(find.byKey(const Key('ev_tv_player_skip_intro')), findsNothing);
    });

    testWidgets('C3.2: full remote flow from opening to credits mini-frame and 5s auto next episode', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.preparing));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          creditsCountdownDuration: const Duration(seconds: 5),
          autoTickCredits: true,
        ),
      ));
      await tester.pump();
      // Opening overlay shown while preparing.
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      expect(find.text('正在准备播放…'), findsOneWidget);

      // Playback starts -> opening overlay clears.
      session.emit(session.copySnapshot(
        phase: PlaybackPhase.playing,
        position: const Duration(seconds: 15),
        introRange: const TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 80)),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_opening')), findsNothing);

      // Skip intro with OK.
      expect(find.byKey(const Key('ev_tv_player_skip_intro')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.skipIntroCalls, 1);

      // Enter credits countdown -> video shrinks to mini-frame & right panel appears.
      session.emit(session.copySnapshot(
        position: const Duration(minutes: 46, seconds: 30),
        creditsPrompt: CreditsPromptState.countingDown,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));

      expect(find.byKey(const Key('ev_tv_credits_overlay')), findsOneWidget);
      expect(find.text('下一集 · 第 6 集'), findsOneWidget);
      expect(find.text('躲猫猫'), findsOneWidget);
      expect(find.text('立即播放'), findsOneWidget);
      expect(find.text('看完片尾'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);

      // Video stays fullscreen during credits (no mini-frame shrink).
      final videoBox = tester.getRect(find.byKey(const Key('ev_tv_player_video_surface')));
      expect(videoBox.width, closeTo(1920, 1));
      expect(videoBox.height, closeTo(1080, 1));

      // Wait for 5s linear countdown to complete -> auto calls playNext(finishCurrent: true).
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(session.playNextCalls, 1);
      expect(session.lastFinishCurrent, isTrue);
    });

    testWidgets('credits「看完片尾」button dismisses credits prompt and restores fullscreen', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        creditsPrompt: CreditsPromptState.countingDown,
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, autoTickCredits: false),
      ));
      await tester.pumpAndSettle();

      // Move right from 立即播放 -> 看完片尾, press OK.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(session.dismissCreditsCalls, 1);
      expect(find.byKey(const Key('ev_tv_credits_overlay')), findsNothing);
      final videoBox = tester.getRect(find.byKey(const Key('ev_tv_player_video_surface')));
      expect(videoBox.width, closeTo(1920, 1));
    });

    testWidgets('opening error card supports 115 rate-limit countdown & OK retry', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure(
          '115 限流',
          code: 'rateLimited115',
          httpStatus: 403,
          sourceLabel: '115 网盘',
          isRateLimited: true,
        ),
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          retryCountdownSeconds: 10,
          autoTickRetry: false,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_player_error_card')), findsOneWidget);
      expect(find.text('115 暂时限制了播放'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.byType(ImageFiltered), findsNothing);

      // Autofocused on 立即重试 -> pressing OK triggers retryOpen().
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(session.retryOpenCalls, 1);
    });

    testWidgets('C1.33 each embedded and external text selection renders only its own cue', (tester) async {
      configureTvTestViewport(tester);
      const tracks = [
        PlaybackTrack(id: 'en', name: 'English', language: 'eng', source: PlaybackTrackSource.embedded, format: 'MOV_TEXT'),
        PlaybackTrack(id: 'ja', name: 'Japanese', language: 'jpn', source: PlaybackTrackSource.embedded, format: 'MOV_TEXT'),
        PlaybackTrack(id: 'zh', name: 'Chinese', language: 'zho', source: PlaybackTrackSource.embyExternal, format: 'SRT'),
        PlaybackTrack(id: 'ru', name: 'Russian', language: 'rus', source: PlaybackTrackSource.embyExternal, format: 'SRT'),
      ];
      const texts = ['English line', '日本語の台詞', '中文字幕', 'Русская строка'];
      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(generation: 1));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper)), accounts = FakeTvAccounts();
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot());
      addTearDown(() async {
        await session.close(); await subPanel.close(); await prefs.close(); await accounts.close();
      });
      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session,
        services: EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: FakeTvSubtitles(subPanel)),
      )));
      await tester.pumpAndSettle();
      for (var index = 0; index < tracks.length; index++) {
        final track = tracks[index];
        session.emit(session.copySnapshot(
          subtitleTracks: tracks, selectedSubtitleId: track.id,
        ));
        // A delayed document from the earlier selection must never be used
        // just because it belongs to the same playback generation.
        await tester.pumpAndSettle();
        for (final text in texts) {
          expect(find.text(text), findsNothing);
        }
        subPanel.emit(SubtitleSnapshot(
          generation: 1,
          selectedTrackId: track.id,
          cues: [SubtitleCue(id: track.id, start: const Duration(minutes: 16),
            end: const Duration(minutes: 17), text: texts[index])],
        ));
        await tester.pumpAndSettle();
        expect(find.text(texts[index]), findsOneWidget);
        for (var other = 0; other < texts.length; other++) {
          if (other != index) expect(find.text(texts[other]), findsNothing);
        }
      }
    });

    testWidgets('text subtitle auto-takeover renders liveNativeSubtitle & skips bitmap tracks, audio short labels & scrub preview fallback', (tester) async {
      configureTvTestViewport(tester);
      // 1. Audio output short labels.
      expect(
        evTvAudioOutputButtonLabel(const AudioOutputSnapshot(
          current: AudioOutputDevice(id: 'spk', name: 'sdk_google_atv64_amati_arm64', kind: AudioOutputKind.speaker),
        )),
        '扬声器',
      );
      expect(
        evTvAudioOutputButtonLabel(const AudioOutputSnapshot(
          current: AudioOutputDevice(id: 'spk2', name: 'BRAVIA 4K VH22', kind: AudioOutputKind.speaker),
        )),
        '扬声器',
      );
      expect(
        evTvAudioOutputButtonLabel(const AudioOutputSnapshot(
          current: AudioOutputDevice(id: 'hdmi', name: 'Denon AVR-X3800H', kind: AudioOutputKind.hdmi),
        )),
        '功放',
      );
      expect(
        evTvAudioOutputButtonLabel(const AudioOutputSnapshot(
          current: AudioOutputDevice(id: 'bt1', name: 'Sony WH-1000XM5', kind: AudioOutputKind.bluetooth),
        )),
        'WH-1000XM5',
      );
      expect(
        evTvAudioOutputButtonLabel(const AudioOutputSnapshot(
          current: AudioOutputDevice(id: 'bt2', name: '   ', kind: AudioOutputKind.bluetooth),
        )),
        '蓝牙耳机',
      );

      // 2. Text subtitle takeover (SRT) vs bitmap track (PGS) non-takeover & liveNativeSubtitle rendering.
      const srtTrack = PlaybackTrack(id: 'sub_srt', name: '英语 SRT', language: 'eng', source: PlaybackTrackSource.embedded, format: 'SRT');
      const pgsTrack = PlaybackTrack(id: 'sub_pgs', name: '中文 PGS', language: 'chi', source: PlaybackTrackSource.embedded, format: 'hdmv_pgs');
      final chapThumb = SpyArtworkRef('chap_3');
      final landThumb = SpyArtworkRef('land_still');
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        position: const Duration(minutes: 16, seconds: 20),
      ))
        ..returnNullThumbnail = true;
      session.emit(session.copySnapshot(
        subtitleTracks: const [srtTrack, pgsTrack],
        selectedSubtitleId: 'sub_srt',
        chapters: [
          const ChapterMark(start: Duration.zero, name: '冷开场'),
          ChapterMark(start: const Duration(minutes: 15), name: '升职宴', thumbnail: chapThumb),
        ],
        liveNativeSubtitle: const LiveNativeSubtitleCue(
          id: 'n1', start: Duration(minutes: 16, seconds: 19), end: Duration(minutes: 16, seconds: 24),
          primaryText: r'{\an8}Hello there!',
        ),
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session,
        art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: landThumb)])),
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(ctrl.customTextSubtitleActive, isTrue);
      expect(session.captureCalls.last, (enabled: true, hideNative: true));
      expect(find.text('Hello there!'), findsOneWidget);

      // Switch to PGS bitmap track -> releases capture & does not take over in normal mode.
      session.emit(session.copySnapshot(selectedSubtitleId: 'sub_pgs'));
      await tester.pumpAndSettle();
      expect(ctrl.customTextSubtitleActive, isFalse);
      expect(session.captureCalls.last, (enabled: false, hideNative: false));

      // Entering learning mode on PGS enables capture; exiting restores (false, false).
      ctrl.setLearningMode(true);
      await tester.pumpAndSettle();
      expect(session.captureCalls.last, (enabled: true, hideNative: true));
      ctrl.setLearningMode(false);
      await tester.pumpAndSettle();
      expect(session.captureCalls.last, (enabled: false, hideNative: false));

      // Switching back to SRT and turning subtitles off toggles capture cleanly.
      session.emit(session.copySnapshot(selectedSubtitleId: 'sub_srt'));
      await tester.pump();
      expect(session.captureCalls.last, (enabled: true, hideNative: true));
      session.emit(session.copySnapshot(clearSelectedSubtitle: true));
      await tester.pump();
      expect(ctrl.customTextSubtitleActive, isFalse);
      expect(session.captureCalls.last, (enabled: false, hideNative: false));

      // 3. Scrub preview fallback: when thumbnailAt returns null, uses ChapterMark.thumbnail then CardArtwork.landscape.
      ctrl.showControls();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_scrub_preview')), findsOneWidget);
      expect(chapThumb.requestedWidths, isNotEmpty);

      // Move to chapter 0 (no chapter thumbnail) -> falls back to CardArtwork.landscape!
      ctrl.scrubTarget.value = const Duration(seconds: 30);
      await tester.pumpAndSettle();
      expect(landThumb.requestedWidths, isNotEmpty);
    });

    testWidgets('C1.7.1: error card first-frame focus, edge-stop left/right, and OK actions', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure(
          '115 限流',
          code: 'rateLimited115',
          httpStatus: 403,
          sourceLabel: '115 网盘',
          isRateLimited: true,
        ),
      ));
      addTearDown(session.close);
      var closeCalls = 0;

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          retryCountdownSeconds: 30,
          autoTickRetry: false,
          onClose: () => closeCalls++,
        ),
      ));
      await tester.pump();
      await tester.pump();

      expect(find.text('HTTP 403 · 115 网盘 · 第 1 次自动重试'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);

      // First-frame primaryFocus is ev_tv_player_opening_retry.
      final retryFinder = find.byKey(const Key('ev_tv_player_opening_retry'));
      final backFinder = find.byKey(const Key('ev_tv_player_opening_back'));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');
      expect(
        find.descendant(
          of: retryFinder,
          matching: find.byWidgetPredicate((w) => w is Focus && identical(w.focusNode, FocusManager.instance.primaryFocus)),
        ),
        findsOneWidget,
      );

      // Left on retry stops at edge.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');

      // OK on retry calls retryOpen once.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(session.retryOpenCalls, 1);

      // Right moves to back; another Right stops at edge.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_back');
      expect(
        find.descendant(
          of: backFinder,
          matching: find.byWidgetPredicate((w) => w is Focus && identical(w.focusNode, FocusManager.instance.primaryFocus)),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_back');

      // OK on back calls onClose (onBack) once.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(closeCalls, 1);
    });

    testWidgets('C1.7.2: skip intro hides [OK] on bottomBar and dismisses on Back so OK pauses', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        position: const Duration(seconds: 20),
        introRange: const TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 95)),
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(session: session, initialControlsVisible: false),
      ));
      await tester.pumpAndSettle();

      // In none: auto-focused and [OK] badge visible.
      expect(find.byKey(const Key('ev_tv_player_skip_intro')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_skip_intro_ok')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_skip_intro_btn');

      // Open bottomBar: [OK] disappears and focus leaves skip intro.
      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(ctrl.open(const EvTvPlayerSurface.bottomBar()), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_skip_intro_ok')), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_skip_intro_btn'));

      // Return to none: skip intro regains focus and [OK] reappears.
      ctrl.close();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_skip_intro_ok')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_skip_intro_btn');

      // Back dismisses intro prompt; pill disappears; next OK pauses instead of skipping intro.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_skip_intro')), findsNothing);
      expect(ctrl.introPromptActive, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 1);
      expect(session.skipIntroCalls, 0);
    });

    testWidgets('C1.7.3: credits keeps video fullscreen with no clip/transform ancestors and buttons reachable', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        creditsPrompt: CreditsPromptState.countingDown,
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          creditsCountdownDuration: const Duration(seconds: 5),
          autoTickCredits: true,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final videoFinder = find.byKey(const Key('ev_tv_player_video_surface'));
      final videoBox = tester.renderObject<RenderBox>(videoFinder);
      expect(videoBox.size.width, closeTo(1920, 1));
      expect(videoBox.size.height, closeTo(1080, 1));

      // Verify zero ClipRRect / ClipPath / Transform / FractionallySizedBox ancestors above video surface.
      final videoElement = tester.element(videoFinder);
      final forbidden = <String>[];
      videoElement.visitAncestorElements((ancestor) {
        final w = ancestor.widget;
        if (w is ClipRRect || w is ClipPath || w is Transform || w is FractionallySizedBox) {
          forbidden.add(w.runtimeType.toString());
        }
        return true;
      });
      expect(forbidden, isEmpty);

      // Both buttons are reachable via remote left/right with edge stop.
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_credits_play_next');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_credits_stay');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_credits_stay');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_credits_play_next');

      // Countdown reaching 0 triggers playNext(finishCurrent: true).
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(session.playNextCalls, 1);
      expect(session.lastFinishCurrent, isTrue);
    });

    testWidgets('C1.7.4: subtitle safe insets center in remaining space for none, rightPanel, leftPanel, and bottomPopup', (tester) async {
      configureTvTestViewport(tester);
      addTearDown(EvTvPlayerRegistry.resetForTest);
      EvTvPlayerRegistry.register(
        EvTvPlayerSlot.rightPanel,
        (_, _, surface) => surface.kind == EvTvSurfaceKind.rightPanel
            ? const Positioned(
                key: Key('fake_right_panel'),
                right: 0,
                top: 0,
                bottom: 0,
                width: EvTvPlayerController.kRightPanelWidthDu,
                child: SizedBox.expand(),
              )
            : const SizedBox.shrink(),
      );
      EvTvPlayerRegistry.register(
        EvTvPlayerSlot.leftPanel,
        (_, _, surface) => surface.kind == EvTvSurfaceKind.leftPanel
            ? const Positioned(
                key: Key('fake_left_panel'),
                left: 0,
                top: 0,
                bottom: 0,
                width: EvTvPlayerController.kLeftPanelWidthDu,
                child: SizedBox.expand(),
              )
            : const SizedBox.shrink(),
      );

      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(minutes: 16),
            end: Duration(minutes: 17),
            text: '对面的旗子换了颜色',
          ),
        ],
      ));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = FakeTvAccounts();
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(subtitleOverlayId: 'ov_1'));
      addTearDown(() async {
        await session.close();
        await subPanel.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          services: EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: FakeTvSubtitles(subPanel)),
        ),
      ));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      final subFinder = find.byKey(const Key('ev_tv_player_subtitle_primary'));

      // 1. none -> centered horizontally at 1920 / 2 = 960.
      expect(tester.getCenter(subFinder).dx, closeTo(960, 4));

      // 2. rightPanel -> centered at (1920 - kRightPanelWidthDu) / 2.
      expect(ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(subFinder).dx,
        closeTo((1920 - EvTvPlayerController.kRightPanelWidthDu) / 2, 4),
      );

      // 3. leftPanel -> centered at kLeftPanelWidthDu + (1920 - kLeftPanelWidthDu) / 2.
      ctrl.close();
      expect(ctrl.open(const EvTvPlayerSurface.leftPanel()), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(subFinder).dx,
        closeTo(EvTvPlayerController.kLeftPanelWidthDu + (1920 - EvTvPlayerController.kLeftPanelWidthDu) / 2, 4),
      );

      // 4. bottomPopup(subs) -> subtitle stays entirely left of popup (right <= 1920 - 686).
      ctrl.close();
      expect(ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs)), isTrue);
      await tester.pumpAndSettle();
      expect(tester.getRect(subFinder).right, lessThanOrEqualTo(1920 - 686));
    });

    testWidgets('C1.7.5: error, credits, and skip-intro cards pass expectTvMinFont in both Cinema and Paper themes', (tester) async {
      configureTvTestViewport(tester);

      for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
        final prefs = FakeTvPreferences(LocalPreferences(theme: mode));
        final accounts = FakeTvAccounts();
        final services = EmbyViewServices(preferences: prefs, accounts: accounts);

        // 1. Error card (115 rate limit).
        final errSession = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
          phase: PlaybackPhase.failed,
          failure: const EmbyViewFailure(
            '115 限流',
            code: 'rateLimited115',
            httpStatus: 403,
            sourceLabel: '115 网盘',
            isRateLimited: true,
          ),
        ));
        await tester.pumpWidget(wrapTvPlayerTest(
          EvTvPlayerPage(
            session: errSession,
            services: services,
            initialControlsVisible: false,
            autoTickRetry: false,
          ),
          themeMode: mode,
        ));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);
        await errSession.close();

        // 2. Credits card.
        final credSession = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
          creditsPrompt: CreditsPromptState.countingDown,
        ));
        await tester.pumpWidget(wrapTvPlayerTest(
          EvTvPlayerPage(
            session: credSession,
            services: services,
            initialControlsVisible: false,
            autoTickCredits: false,
          ),
          themeMode: mode,
        ));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);
        await credSession.close();

        // 3. Skip intro card.
        final introSession = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
          position: const Duration(seconds: 20),
          introRange: const TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 95)),
        ));
        await tester.pumpWidget(wrapTvPlayerTest(
          EvTvPlayerPage(
            session: introSession,
            services: services,
            initialControlsVisible: false,
          ),
          themeMode: mode,
        ));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);
        await introSession.close();

        await prefs.close();
        await accounts.close();
      }
    });

    testWidgets('subtitle layer hides when paused in none / pauseCardVisible and during opening overlay', (tester) async {
      configureTvTestViewport(tester);
      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(
            id: 'c_pause',
            start: Duration(minutes: 16),
            end: Duration(minutes: 17),
            text: '暂停时应隐藏的字幕',
          ),
        ],
      ));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = FakeTvAccounts();
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(subtitleOverlayId: 'ov_1'));
      addTearDown(() async {
        await session.close();
        await subPanel.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          services: EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: FakeTvSubtitles(subPanel)),
        ),
      ));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(find.byKey(const Key('ev_tv_player_subtitle_primary')), findsOneWidget);

      // Pause in clean none surface -> subtitle hides immediately (before pause card) and stays hidden when pause card appears.
      session.emit(session.copySnapshot(phase: PlaybackPhase.paused));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('ev_tv_player_subtitle_primary')), findsNothing);

      await tester.pump(const Duration(milliseconds: 1500));
      expect(ctrl.pauseCardVisible.value, isTrue);
      expect(find.byKey(const Key('ev_tv_player_subtitle_primary')), findsNothing);

      // Resume -> subtitle reappears.
      session.emit(session.copySnapshot(phase: PlaybackPhase.playing));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_subtitle_primary')), findsOneWidget);

      // Opening / failure overlay active -> subtitle unmounts.
      session.emit(session.copySnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure('网络失败'),
      ));
      await tester.pumpAndSettle();
      expect(ctrl.isOpeningOverlayActive, isTrue);
      expect(find.byKey(const Key('ev_tv_player_subtitle_pos')), findsNothing);
    });

    testWidgets('opening error card mounted directly in failed phase keeps primaryFocus and focus ring on retry, moves to back on ArrowRight, and recovers lost focus', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure(
          '115 限流',
          code: 'rateLimited115',
          httpStatus: 403,
          sourceLabel: '115 网盘',
          isRateLimited: true,
        ),
      ));
      addTearDown(session.close);
      var closeCalls = 0;

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          retryCountdownSeconds: 30,
          autoTickRetry: false,
          onClose: () => closeCalls++,
        ),
      ));
      await tester.pump();
      await tester.pumpAndSettle();

      final retryFinder = find.byKey(const Key('ev_tv_player_opening_retry'));
      final backFinder = find.byKey(const Key('ev_tv_player_opening_back'));
      BoxDecoration buttonDecoration(Finder f) {
        final container = tester.widget<AnimatedContainer>(
          find.descendant(of: f, matching: find.byType(AnimatedContainer)),
        );
        return container.decoration! as BoxDecoration;
      }

      // First-frame focus must land on retry with a visible focus ring (not stolen by _rootFocus).
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');
      expect(buttonDecoration(retryFinder).boxShadow, isNotEmpty);
      expect(buttonDecoration(backFinder).boxShadow, isNull);

      // ArrowRight moves focus and focus ring to back button.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_back');
      expect(buttonDecoration(backFinder).boxShadow, isNotEmpty);
      expect(buttonDecoration(retryFinder).boxShadow, isNull);

      // If neither button holds focus while failed card is visible, Left recovers retry and Right recovers back.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_player_opening_retry'));
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_player_opening_back'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');
      expect(buttonDecoration(retryFinder).boxShadow, isNotEmpty);

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_back');
      expect(buttonDecoration(backFinder).boxShadow, isNotEmpty);

      // OK on back triggers onClose.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(closeCalls, 1);
    });

    testWidgets('long subtitle wraps cleanly and clears skip-intro pill without overlap while staying centered', (tester) async {
      configureTvTestViewport(tester);
      final subPanel = FakeTvSubtitlePanel(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(
            id: 'c_intro_long',
            start: Duration(seconds: 15),
            end: Duration(seconds: 30),
            text: 'If you ever tell anyone about what happened in that desert laboratory tonight, we are both completely finished.',
          ),
        ],
      ));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = FakeTvAccounts();
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(
        position: const Duration(seconds: 20),
        introRange: const TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 95)),
        subtitleOverlayId: 'ov_1',
      ));
      addTearDown(() async {
        await session.close();
        await subPanel.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          services: EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: FakeTvSubtitles(subPanel)),
        ),
      ));
      await tester.pumpAndSettle();

      final skipFinder = find.byKey(const Key('ev_tv_player_skip_intro'));
      final subFinder = find.byKey(const Key('ev_tv_player_subtitle_primary'));
      expect(skipFinder, findsOneWidget);
      expect(subFinder, findsOneWidget);

      final skipRect = tester.getRect(skipFinder);
      final subRect = tester.getRect(subFinder);
      expect(subRect.right, lessThan(skipRect.left));
      expect(tester.getCenter(subFinder).dx, closeTo(960, 4));
      expect(subRect.height, greaterThan(80));

      // Dismissing intro prompt restores default horizontal padding (48 du).
      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      ctrl.dismissIntroPrompt();
      await tester.pumpAndSettle();
      final posAfter = tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_player_subtitle_pos')));
      expect(posAfter.left, closeTo(48, 1));
      expect(posAfter.right, closeTo(48, 1));
    });

    testWidgets('pushed PageRouteBuilder with FocusRouteObserver transitioning preparing -> failed keeps focus ring on retry and handles remote arrows + OK', (tester) async {
      configureTvTestViewport(tester);
      final prevIsTv = PlatformDetection.isTV;
      PlatformDetection.setTvMode(true);
      addTearDown(() => PlatformDetection.setTvMode(prevIsTv));

      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.preparing));
      addTearDown(session.close);

      final navKey = GlobalKey<NavigatorState>();
      final observer = FocusRouteObserver();
      final bgDetailFocus = FocusNode(debugLabel: 'ev_tv_detail_hero_btn_0');
      addTearDown(bgDetailFocus.dispose);

      await tester.pumpWidget(MaterialApp(
        navigatorKey: navKey,
        navigatorObservers: [observer],
        home: Focus(
          focusNode: bgDetailFocus,
          child: const SizedBox.expand(key: Key('detail_home_under_player')),
        ),
      ));
      await tester.pumpAndSettle();

      var routePopped = false;
      final pushFuture = navKey.currentState!.push<void>(PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => EvTvPlayerPage(
          session: session,
          initialControlsVisible: false,
          retryCountdownSeconds: 30,
          autoTickRetry: false,
        ),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
      ));
      pushFuture.whenComplete(() => routePopped = true);

      // Pump 80ms into the 220ms route transition while still preparing, then fail asynchronously.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const Key('ev_tv_player_opening_status')), findsOneWidget);

      session.emit(session.copySnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure('连接服务器失败', code: 'networkError'),
      ));

      // Let the 220ms route transition and FocusRouteObserver's 50ms retries complete.
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));

      final retryFinder = find.byKey(const Key('ev_tv_player_opening_retry'));
      final backFinder = find.byKey(const Key('ev_tv_player_opening_back'));
      BoxDecoration buttonDecoration(Finder f) {
        final container = tester.widget<AnimatedContainer>(
          find.descendant(of: f, matching: find.byType(AnimatedContainer)),
        );
        return container.decoration! as BoxDecoration;
      }

      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');
      expect(buttonDecoration(retryFinder).boxShadow, isNotEmpty);
      expect(buttonDecoration(backFinder).boxShadow, isNull);

      // Simulate underlying Detail page finishing async load and attempting to steal focus.
      bgDetailFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');
      expect(buttonDecoration(retryFinder).boxShadow, isNotEmpty);

      // Right -> back button.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_back');
      expect(buttonDecoration(backFinder).boxShadow, isNotEmpty);
      expect(buttonDecoration(retryFinder).boxShadow, isNull);

      // Left -> retry button.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');
      expect(buttonDecoration(retryFinder).boxShadow, isNotEmpty);

      // OK on retry -> triggers retryOpen.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(session.retryOpenCalls, 1);

      // Right -> back button, OK -> pops route back to detail_home_under_player.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_back');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(routePopped, isTrue);
      expect(find.byKey(const Key('ev_tv_player_page')), findsNothing);
      expect(find.byKey(const Key('detail_home_under_player')), findsOneWidget);
    });
  });
}
