import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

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
      expect(find.byKey(const Key('ev_tv_credits_mini_badge')), findsOneWidget);
      expect(find.text('下一集'), findsOneWidget);
      expect(find.text('第 6 集 · 躲猫猫'), findsOneWidget);
      expect(find.text('立即播放'), findsOneWidget);
      expect(find.text('看完片尾'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);

      // Video frame shrunk to bottom-left (< full width).
      final videoBox = tester.getRect(find.byKey(const Key('ev_tv_credits_video_box')));
      expect(videoBox.width, lessThan(900));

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
      final videoBox = tester.getRect(find.byKey(const Key('ev_tv_credits_video_box')));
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
  });
}
