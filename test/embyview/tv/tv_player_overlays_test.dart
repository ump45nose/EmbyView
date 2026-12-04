import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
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

      // Press OK to resume -> pause card disappears.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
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

    testWidgets('pre-first-frame reconnect paused gap keeps opening overlay without pause card and focuses retry on failure', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.preparing));
      addTearDown(session.close);

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session,
        initialControlsVisible: false,
        skipOpeningOverlay: false,
        pauseCardDelay: const Duration(milliseconds: 1500),
      )));
      await tester.pump();

      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      expect(find.text('正在准备播放…'), findsOneWidget);

      session.emit(session.copySnapshot(phase: PlaybackPhase.opening));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      expect(find.text('正在加载影片…'), findsOneWidget);

      session.emit(session.copySnapshot(phase: PlaybackPhase.buffering));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      expect(find.text('正在加载影片…'), findsOneWidget);

      // Reconnect gap before first frame renders: phase temporarily becomes paused with firstFrameLatency == null.
      session.emit(session.copySnapshot(phase: PlaybackPhase.paused));
      await tester.pump();
      expect(session.snapshot.firstFrameLatency, isNull);
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      expect(find.text('正在加载影片…'), findsOneWidget);

      // Even past pauseCardDelay, pause card must not appear while opening overlay remains active.
      await tester.pump(const Duration(milliseconds: 1800));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      expect(find.text('正在加载影片…'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsNothing);

      // Transition to failed switches to error card and focuses retry button.
      session.emit(session.copySnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure('连接已断开', code: 'networkIo'),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_error_card')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_player_opening_retry');
    });
  });

  group('W1.6 Viewing hint layers (pause card & hints, read-only top bar, lock capsule, toast)', () {
    PlaybackSnapshot snapWith({PlaybackPhase phase = PlaybackPhase.playing, int? speed, ArtworkRef? logo}) {
      final b = sampleTvEpisodeSnapshot(phase: phase);
      return PlaybackSnapshot(
        generation: b.generation, target: b.target, phase: phase, position: b.position, duration: b.duration,
        bufferedUntil: b.bufferedUntil, downloadSpeedBytesPerSec: speed, quality: b.quality, chapters: b.chapters,
        audioTracks: b.audioTracks, subtitleTracks: b.subtitleTracks, selectedAudioId: b.selectedAudioId,
        selectedSubtitleId: b.selectedSubtitleId, previousEpisode: b.previousEpisode, nextEpisode: b.nextEpisode, audioOutput: b.audioOutput,
        item: MediaCard(
          id: b.item!.id, kind: b.item!.kind, title: b.item!.title, seriesId: b.item!.seriesId, seriesName: b.item!.seriesName,
          seasonNumber: b.item!.seasonNumber, episodeNumber: b.item!.episodeNumber, year: 2008, score: 8.9, rating: 'TV-MA',
          overview: b.item!.overview, duration: b.item!.duration, quality: b.quality, art: CardArtwork(logo: logo),
        ),
      );
    }

    testWidgets('C1.6.1 pause card & 4 edge hints are disjoint at 1.5-3s, hints fade at 3s, pinTransient holds at 10s', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvQaPlaybackSession(snapWith());
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema)), accounts = FakeTvAccounts();
      addTearDown(() async { await session.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session, services: EmbyViewServices(preferences: prefs, accounts: accounts),
        initialControlsVisible: false, skipOpeningOverlay: true, pauseCardDelay: const Duration(milliseconds: 1500),
        clock: () => DateTime(2026, 12, 4, 15, 19),
      )));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(session.pauseCalls, 1);

      await tester.pump(const Duration(milliseconds: 1850));
      final keys = ['ev_tv_player_pause_card', 'ev_tv_pause_hint_up', 'ev_tv_pause_hint_left', 'ev_tv_pause_hint_right', 'ev_tv_pause_hint_down'];
      final rects = [for (final k in keys) tester.getRect(find.byKey(Key(k)))];
      expect(tester.widget<FadeTransition>(find.byKey(const Key('ev_tv_pause_hints_fade'))).opacity.value, closeTo(1.0, 0.01));
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(rects[i].overlaps(rects[j]), isFalse, reason: '${keys[i]} overlaps ${keys[j]}');
        }
      }

      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);

      session.setQaFlags(const EvTvPlayerQaFlags(pinTransient: true));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
    });

    testWidgets('C1.6.2 & C1.6.3 paper pause card uses serif #141413 without logo; cinema shows logo; zero focusables', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(snapWith(phase: PlaybackPhase.paused, logo: SpyArtworkRef('bb_logo')));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper)), accounts = FakeTvAccounts();
      addTearDown(() async { await session.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session, services: EmbyViewServices(preferences: prefs, accounts: accounts),
        initialControlsVisible: false, skipOpeningOverlay: true, pauseCardDelay: const Duration(milliseconds: 100),
      )));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      final titleText = tester.widget<Text>(find.byKey(const Key('ev_tv_player_pause_title')));
      expect(titleText.style?.fontFamily, EvTheme.paper.serifFamily);
      expect(titleText.style?.color, const Color(0xFF141413));
      expect(find.byType(Image), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_pause_paper_surface')), findsOneWidget);

      final overlay = find.byKey(const Key('ev_tv_player_pause_overlay'));
      expect(find.descendant(of: overlay, matching: find.byType(Focus)), findsNothing);
      expect(find.descendant(of: overlay, matching: find.byType(EvTvFocusable)), findsNothing);

      await prefs.update(const LocalPreferences(theme: ThemeMode.cinema));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_pause_paper_surface')), findsNothing);
    });

    testWidgets('C1.6.4 buffering + always shows speed once; bufferingOnly hides speed when playing', (tester) async {
      configureTvTestViewport(tester);
      final speed = (18.4 * 1024 * 1024).round();
      final session = FakeTvQaPlaybackSession(snapWith(phase: PlaybackPhase.buffering, speed: speed), initialFlags: const EvTvPlayerQaFlags(pinTransient: true));
      final prefs = FakeTvPreferences(const LocalPreferences(downloadSpeedDisplay: DownloadSpeedDisplayMode.always)), accounts = FakeTvAccounts();
      addTearDown(() async { await session.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session, services: EmbyViewServices(preferences: prefs, accounts: accounts),
        initialControlsVisible: false, skipOpeningOverlay: true,
      )));
      await tester.pump();
      expect(find.text('18.4 MB/s'), findsOneWidget);
      expect(find.text('正在缓冲…'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_tech_capsule')), findsNothing);

      await prefs.update(const LocalPreferences(downloadSpeedDisplay: DownloadSpeedDisplayMode.bufferingOnly));
      session.emit(snapWith(phase: PlaybackPhase.playing, speed: speed));
      await tester.pump();
      expect(find.text('18.4 MB/s'), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_buffering_capsule')), findsNothing);
    });

    testWidgets('C1.6.5 locked hides speed, shows single lock capsule, pokes reset timer, unlock toast at 88du', (tester) async {
      configureTvTestViewport(tester);
      var now = DateTime(2026, 12, 4, 16, 0, 0);
      final session = FakeTvPlaybackSession(snapWith(speed: (18.4 * 1024 * 1024).round()));
      final prefs = FakeTvPreferences(const LocalPreferences(downloadSpeedDisplay: DownloadSpeedDisplayMode.always)), accounts = FakeTvAccounts();
      addTearDown(() async { await session.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session, services: EmbyViewServices(preferences: prefs, accounts: accounts),
        initialControlsVisible: false, skipOpeningOverlay: true, clock: () => now,
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_speed_capsule')), findsOneWidget);

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(ctrl.open(const EvTvPlayerSurface.locked()), isTrue);
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_speed_capsule')), findsNothing);
      expect(find.byKey(const Key('ev_tv_lock_capsule')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2000));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_lock_capsule')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.byKey(const Key('ev_tv_lock_capsule')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_lock_capsule')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      now = now.add(const Duration(milliseconds: 400));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(ctrl.surface.value.isNone, isTrue);
      expect(find.text('已解除锁定'), findsOneWidget);
      expect(tester.getRect(find.byKey(const Key('ev_tv_player_toast'))).top, closeTo(88.0, 1.0));
    });

    testWidgets('C1.6.6 dual-theme min font check (>= 28du) for pause card, top bar, lock capsule & toast', (tester) async {
      configureTvTestViewport(tester);
      final speed = (18.4 * 1024 * 1024).round();
      for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
        final session = FakeTvQaPlaybackSession(snapWith(phase: PlaybackPhase.paused, speed: speed), initialFlags: const EvTvPlayerQaFlags(pinTransient: true));
        final prefs = FakeTvPreferences(LocalPreferences(theme: mode, downloadSpeedDisplay: DownloadSpeedDisplayMode.always)), accounts = FakeTvAccounts();
        final ctrl = EvTvPlayerController(
          session: session, services: EmbyViewServices(preferences: prefs, accounts: accounts),
          initialControlsVisible: false, skipOpeningOverlay: true, pauseCardDelay: const Duration(milliseconds: 100),
        );
        await tester.pumpWidget(wrapTvPlayerTest(Stack(key: ValueKey('min_font_${mode.name}'), fit: StackFit.expand, children: [
          EvTvPauseOverlay(controller: ctrl),
          Positioned(left: 96, right: 96, top: 54, child: EvTvPlayerTopBar(controller: ctrl)),
          EvTvLockCapsule(controller: ctrl),
          EvTvPlayerToast(controller: ctrl),
          EvTvSeekFeedbackOverlay(controller: ctrl),
        ]), themeMode: mode));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
        expectTvMinFont(tester);

        session.emit(snapWith(phase: PlaybackPhase.buffering, speed: speed));
        ctrl.open(const EvTvPlayerSurface.bottomBar());
        ctrl.showToast('测试提示', subtitle: '副标题');
        await tester.pump();
        expect(find.byKey(const Key('ev_tv_player_top_bar')), findsOneWidget);
        expectTvMinFont(tester);

        ctrl.close();
        ctrl.open(const EvTvPlayerSurface.locked());
        await tester.pump();
        expect(find.byKey(const Key('ev_tv_lock_capsule')), findsOneWidget);
        expectTvMinFont(tester);

        ctrl.dispose();
        await session.close();
        await prefs.close();
        await accounts.close();
      }
    });

    testWidgets('real-path regression: async Media3-style pause with in-flight playing ticks & mediaPlayPause keep four-edge hints visible', (tester) async {
      configureTvTestViewport(tester);
      final session = _AsyncPauseSession(snapWith(phase: PlaybackPhase.playing));
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema)), accounts = FakeTvAccounts();
      addTearDown(() async { await session.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(wrapTvPlayerTest(EvTvPlayerPage(
        session: session, services: EmbyViewServices(preferences: prefs, accounts: accounts),
        initialControlsVisible: false, skipOpeningOverlay: true, pauseCardDelay: const Duration(milliseconds: 1500),
      )));
      await tester.pumpAndSettle();

      // 1. OK triggers async pause; in-flight playing ticks arrive before paused snapshot.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(session.pauseCalls, 1);
      session.emit(session.copySnapshot(phase: PlaybackPhase.playing, position: const Duration(minutes: 16, seconds: 21)));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);

      // Media3 finishes pause and emits paused -> hints survive and stay visible with pause card.
      session.completePendingPause();
      await tester.pump(const Duration(milliseconds: 1800));
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);

      // Resume cancels hints & pause card cleanly.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsNothing);

      // 2. MediaPlayPause (without pauseHintsNonce) shows hints when pause card floats in.
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await tester.pump();
      session.completePendingPause();
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 3100));
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
    });
  });
}

class _AsyncPauseSession extends FakeTvPlaybackSession {
  _AsyncPauseSession(super.snapshot);
  bool _pausePending = false;
  @override
  Future<void> pause() async { pauseCalls++; _pausePending = true; }
  void completePendingPause() {
    if (!_pausePending) return;
    _pausePending = false;
    emit(copySnapshot(phase: PlaybackPhase.paused));
  }
}
