import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

class _SpyPlaySession extends FakeTvPlaybackSession {
  _SpyPlaySession(super.snapshot);

  final List<bool> anime4kCalls = [];

  @override
  Future<void> setAnime4k(bool enabled) async {
    anime4kCalls.add(enabled);
  }
}

PlaybackSnapshot _playSnapshot({
  PlaybackPhase phase = PlaybackPhase.playing,
  MediaOrigin origin = MediaOrigin.direct115,
  int? downloadSpeedBytesPerSec = 18 * 1024 * 1024,
  VideoZoomMode zoomMode = VideoZoomMode.fit,
  FrameRateSnapshot frameRate = const FrameRateSnapshot(
    mode: FrameRateMode.auto,
    state: FrameRateState.matched,
    sourceFps: 23.976,
    displayHz: 23.976,
  ),
  Anime4kSnapshot anime4k = const Anime4kSnapshot(),
  AudioOutputSnapshot? audioOutput,
  PlaybackStats? stats,
  bool omitStats = false,
}) {
  final base = sampleTvEpisodeSnapshot(phase: phase, audioOutput: audioOutput);
  return PlaybackSnapshot(
    generation: base.generation,
    target: base.target,
    item: base.item,
    phase: phase,
    position: base.position,
    duration: base.duration,
    bufferedUntil: base.bufferedUntil,
    downloadSpeedBytesPerSec: downloadSpeedBytesPerSec,
    quality: MediaQuality(
      resolution: '4K',
      videoRange: 'HDR10',
      audioLabel: 'TrueHD 5.1',
      origin: origin,
    ),
    chapters: base.chapters,
    audioTracks: base.audioTracks,
    subtitleTracks: const [
      PlaybackTrack(
        id: 'sub_zh',
        name: '中文（简体）',
        language: 'chi',
        source: PlaybackTrackSource.nas,
        format: 'srt',
      ),
    ],
    selectedAudioId: base.selectedAudioId,
    selectedSubtitleId: 'sub_zh',
    zoomMode: zoomMode,
    frameRate: frameRate,
    anime4k: anime4k,
    audioOutput: base.audioOutput,
    stats: omitStats
        ? null
        : (stats ??
              PlaybackStats(
                playMethod: PlaybackMethod.directPlay,
                origin: origin,
                container: 'mkv',
                fileSizeBytes: 12 * 1024 * 1024 * 1024,
                fileName: 'Breaking.Bad.S02E05.2160p.REMUX.mkv',
                videoCodec: 'hevc',
                videoProfile: 'Main 10',
                videoWidth: 3840,
                videoHeight: 2160,
                videoFrameRate: 23.976,
                videoRange: 'HDR10',
                videoBitrateBps: 42500000,
                audioCodec: 'truehd',
                audioChannels: 6,
                audioChannelLayout: '5.1',
                audioSampleRate: 48000,
                audioBitrateBps: 3800000,
                subtitleTitle: '中文（简体）',
                subtitleFormat: 'subrip',
                subtitleSource: PlaybackTrackSource.nas,
              )),
  );
}

Future<({
  _SpyPlaySession session,
  EvTvPlayerController controller,
  FakeTvPreferences prefs,
  FakeTvAccounts accounts,
  void Function(Duration) advanceClock,
})> _mountPlayer(
  WidgetTester tester, {
  PlaybackSnapshot? snapshot,
  LocalPreferences? initialPrefs,
  AccountSnapshot? initialAccount,
  ThemeMode themeMode = ThemeMode.cinema,
}) async {
  configureTvTestViewport(tester);
  EvTvPlayerRegistry.resetForTest();
  evTvRegisterPlayerPanelSlots();
  addTearDown(EvTvPlayerRegistry.resetForTest);

  var now = DateTime(2026, 12, 5, 20, 0, 0);
  final prefs = FakeTvPreferences(
    initialPrefs ?? LocalPreferences(theme: themeMode, frameRateMode: FrameRateMode.auto),
  );
  addTearDown(prefs.close);
  final accounts = FakeTvAccounts(initial: initialAccount);
  addTearDown(accounts.close);
  final session = _SpyPlaySession(snapshot ?? _playSnapshot());
  addTearDown(session.close);

  final services = EmbyViewServices(
    preferences: prefs,
    accounts: accounts,
    data: FakeTvData(),
  );
  final controller = EvTvPlayerController(
    session: session,
    services: services,
    clock: () => now,
    initialControlsVisible: false,
    skipOpeningOverlay: true,
  );
  addTearDown(controller.dispose);

  await tester.pumpWidget(
    wrapTvPlayerTest(
      EvTvPlayerPage(
        session: session,
        services: services,
        controller: controller,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      ),
      themeMode: themeMode,
    ),
  );
  await tester.pumpAndSettle();

  return (
    session: session,
    controller: controller,
    prefs: prefs,
    accounts: accounts,
    advanceClock: (d) => now = now.add(d),
  );
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  group('W6.2 Right Play Tab & Screen Lock (C6.2.1 - C6.2.4)', () {
    testWidgets(
      'C6.2.1: direct open focuses lock button, tab bar navigation works, lock shows single capsule & double-back unlocks within 1.5s',
      (tester) async {
        final env = await _mountPlayer(tester);

        env.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_tv_right_play_lock_btn')), findsOneWidget);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_lock_btn');

        // Up from lock button returns focus to `播放` tab; Left switches to `字幕` keeping tab focus.
        await _press(tester, LogicalKeyboardKey.arrowUp);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_tab_play');

        await _press(tester, LogicalKeyboardKey.arrowLeft);
        expect(env.controller.surface.value.rightTab, EvTvRightTab.subs);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_tab_subs');

        // Right switches back to `播放` keeping tab focus, then Down focuses lock button.
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(env.controller.surface.value.rightTab, EvTvRightTab.play);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_tab_play');

        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_lock_btn');

        // OK locks screen, closes right panel, shows single capsule and NO duplicate toast.
        await _press(tester, LogicalKeyboardKey.select);
        expect(env.controller.surface.value.isLocked, isTrue);
        expect(find.byKey(const Key('ev_tv_right_panel')), findsNothing);
        expect(find.byKey(const Key('ev_tv_lock_capsule')), findsOneWidget);
        expect(find.text('已锁定 · 连按两次返回解锁'), findsOneWidget);
        expect(env.controller.toast.value, isNull);

        // Single OK / D-pad keys are swallowed without pausing or seeking.
        await _press(tester, LogicalKeyboardKey.select);
        await _press(tester, LogicalKeyboardKey.arrowRight);
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(env.controller.surface.value.isLocked, isTrue);
        expect(env.session.pauseCalls, 0);
        expect(env.session.seekBys, isEmpty);

        // Single back stays locked; waiting > 1.5s then back still stays locked.
        await _press(tester, LogicalKeyboardKey.escape);
        expect(env.controller.surface.value.isLocked, isTrue);

        env.advanceClock(const Duration(milliseconds: 1700));
        await _press(tester, LogicalKeyboardKey.escape);
        expect(env.controller.surface.value.isLocked, isTrue);

        // Second back within 1.5s unlocks cleanly back to `none`.
        env.advanceClock(const Duration(milliseconds: 500));
        await _press(tester, LogicalKeyboardKey.escape);
        expect(env.controller.surface.value.isNone, isTrue);
        expect(find.byKey(const Key('ev_tv_lock_capsule')), findsNothing);
      },
    );

    testWidgets(
      'C6.2.2: origin/server connection, frame rate preference write, zoom edge stop, Anime4K conditional hide/toggle, audio output & BT settings',
      (tester) async {
        const speaker = AudioOutputDevice(
          id: 'spk_1',
          name: '电视扬声器',
          kind: AudioOutputKind.speaker,
        );
        final env = await _mountPlayer(
          tester,
          snapshot: _playSnapshot(
            origin: MediaOrigin.direct115,
            downloadSpeedBytesPerSec: 18 * 1024 * 1024,
            zoomMode: VideoZoomMode.fit,
            anime4k: const Anime4kSnapshot(state: Anime4kState.unsupported),
            audioOutput: const AudioOutputSnapshot(
              switchingSupported: true,
              current: speaker,
              devices: [speaker],
              delivery: AudioDelivery.decoded,
            ),
          ),
          initialAccount: const AccountSnapshot(
            phase: AccountPhase.signedIn,
            serverName: '家里 Emby',
            serverAddress: 'http://192.0.2.10:8096',
            connection: ConnectionState.connected,
          ),
        );

        env.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
        await tester.pumpAndSettle();

        // Origin & server address (formatted without http://) + green connected.
        expect(find.text('115 直连'), findsOneWidget);
        expect(find.textContaining('192.0.2.10:8096'), findsOneWidget);
        expect(find.text('已连接'), findsOneWidget);

        // Anime4K hidden when unsupported.
        expect(find.byKey(const Key('ev_tv_right_play_anime4k_row')), findsNothing);

        // Frame rate matched + OK cycles preference (auto -> only24p -> off -> auto).
        expect(find.text('23.976 → 电视 23.976 Hz'), findsOneWidget);
        expect(find.text('已匹配'), findsOneWidget);

        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_framerate');
        await _press(tester, LogicalKeyboardKey.select);
        expect(env.prefs.current.frameRateMode, FrameRateMode.only24p);

        await _press(tester, LogicalKeyboardKey.select);
        expect(env.prefs.current.frameRateMode, FrameRateMode.off);

        // Down to zoom row (`适应`), Left at left edge must NOT close panel.
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_zoom_fit');
        await _press(tester, LogicalKeyboardKey.arrowLeft);
        expect(env.controller.surface.value.kind, EvTvSurfaceKind.rightPanel);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_zoom_fit');

        // Right -> `铺满`, Right -> `拉伸`, Right at right edge stays at `拉伸`.
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_zoom_fill');
        await _press(tester, LogicalKeyboardKey.select);
        expect(env.session.zoomModes, [VideoZoomMode.fill]);

        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_zoom_stretch');
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_play_zoom_stretch');
        expect(env.controller.surface.value.kind, EvTvSurfaceKind.rightPanel);

        // Down to audio output: speaker row + Bluetooth settings entry (no BT connected).
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(find.byKey(const Key('ev_tv_right_play_audio_out_spk_1')), findsOneWidget);
        await _press(tester, LogicalKeyboardKey.select);
        expect(env.session.selectedOutputs, ['spk_1']);

        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(find.byKey(const Key('ev_tv_right_play_bt_settings')), findsOneWidget);
        expect(find.text('连接蓝牙耳机…'), findsOneWidget);
        await _press(tester, LogicalKeyboardKey.select);
        expect(env.session.openBtSettingsCalls, 1);

        // Emit supported Anime4K + buffering NAS local -> Anime4K appears and toggles.
        env.session.emit(
          _playSnapshot(
            phase: PlaybackPhase.buffering,
            origin: MediaOrigin.nasLocal,
            anime4k: const Anime4kSnapshot(
              supported: true,
              requested: false,
              state: Anime4kState.off,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('NAS 本地'), findsOneWidget);
        expect(find.text('缓冲中'), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_right_play_anime4k_row')), findsOneWidget);

        // Navigate up to Anime4K row and toggle it.
        await tester.tap(find.byKey(const Key('ev_tv_right_play_anime4k_row')));
        await tester.pump();
        expect(env.session.anime4kCalls, [true]);
      },
    );

    testWidgets(
      'C6.2.3: embedded stats card renders 4 groups without close X, and shows empty state when stats == null',
      (tester) async {
        final env = await _mountPlayer(
          tester,
          snapshot: _playSnapshot(
            stats: const PlaybackStats(
              playMethod: PlaybackMethod.transcode,
              transcodeReasons: ['音频编码不支持'],
              origin: MediaOrigin.nasLocal,
              container: 'mkv',
              fileSizeBytes: 8 * 1024 * 1024 * 1024,
              fileName: 'Dune.2021.2160p.mkv',
              videoCodec: 'hevc',
              videoProfile: 'Main 10',
              videoWidth: 3840,
              videoHeight: 2160,
              videoFrameRate: 23.976,
              videoRange: 'HDR10',
              videoBitrateBps: 30000000,
              audioCodec: 'eac3',
              audioChannels: 6,
              audioChannelLayout: '5.1',
              audioSampleRate: 48000,
              audioBitrateBps: 640000,
              subtitleTitle: '中文（简体）',
              subtitleFormat: 'subrip',
              subtitleSource: PlaybackTrackSource.nas,
            ),
          ),
        );

        env.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
        await tester.pumpAndSettle();

        // Embedded card has no popover close `×` button.
        expect(find.byKey(const Key('ev_tv_right_play_stats_card')), findsOneWidget);
        expect(find.byKey(const Key('ev_stats_popover_close')), findsNothing);

        // All 4 groups rendered with real metrics.
        expect(find.byKey(const Key('ev_tv_right_play_stats_group_play')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_right_play_stats_group_video')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_right_play_stats_group_audio')), findsOneWidget);
        expect(find.byKey(const Key('ev_tv_right_play_stats_group_sub')), findsOneWidget);

        expect(find.text('转码'), findsOneWidget);
        expect(find.text('音频编码不支持'), findsOneWidget);
        expect(find.text('Dune.2021.2160p.mkv'), findsOneWidget);
        expect(find.text('HEVC · Main 10'), findsOneWidget);
        expect(find.text('3840×2160'), findsOneWidget);
        expect(find.text('23.976 fps'), findsOneWidget);
        expect(find.text('HDR10 · 10-bit'), findsOneWidget);
        expect(find.text('E-AC-3'), findsOneWidget);
        expect(find.text('5.1'), findsOneWidget);
        expect(find.text('48 kHz'), findsOneWidget);
        expect(find.text('中文（简体）'), findsOneWidget);
        expect(find.text('SRT · NAS 本地'), findsOneWidget);

        // Null stats renders empty state copy.
        env.session.emit(_playSnapshot(omitStats: true));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_tv_right_play_stats_empty')), findsOneWidget);
        expect(find.text('暂无播放统计数据'), findsOneWidget);
      },
    );

    testWidgets(
      'C6.2.4: Cinema & Paper dual-theme min font >= 28du and Paper dark-ink focus assertion',
      (tester) async {
        // Cinema theme
        final cinema = await _mountPlayer(tester, themeMode: ThemeMode.cinema);
        cinema.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);

        // Paper theme
        final paper = await _mountPlayer(tester, themeMode: ThemeMode.paper);
        paper.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);

        // Paper lock button is focused by default -> dark ink #141413 bg + #FAF9F5 fg.
        final lockBtn = find.byKey(const Key('ev_tv_right_play_lock_btn'));
        final animated = tester.widget<AnimatedContainer>(
          find.descendant(of: lockBtn, matching: find.byType(AnimatedContainer)),
        );
        final dec = animated.decoration! as BoxDecoration;
        expect(dec.color, EvTvTokens.paper.focusBg);
        expect(dec.color, const Color(0xFF141413));

        final rich = tester.widget<Text>(
          find.descendant(of: lockBtn, matching: find.byType(Text)),
        );
        final firstSpan = (rich.textSpan! as TextSpan).children!.first as TextSpan;
        expect(firstSpan.style?.color, EvTvTokens.paper.focusFg);
        expect(firstSpan.style?.color, const Color(0xFFFAF9F5));
      },
    );

    test('C6.2.4: panel/** contains zero legacy font method calls', () {
      final dir = Directory('lib/embyview/ui/tv/player/panel');
      expect(dir.existsSync(), isTrue);
      final legacyRe = RegExp(r'\b(auxFont|bodyFont|displayFont)\s*\(');
      final violations = <String>[];
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final content = entity.readAsStringSync();
        for (final m in legacyRe.allMatches(content)) {
          violations.add('${entity.path}: ${m.group(0)}');
        }
      }
      expect(violations, isEmpty);
    });
  });
}
