import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_page.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_subtitles.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_system_bridge.dart';

import 'shared_test_helpers.dart';

class _WifiNetwork implements PhoneNetworkMonitor {
  @override
  Future<PhoneNetworkKind> currentNetwork() async => PhoneNetworkKind.wifi;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => const Stream.empty();
}

class _NoopPlatformBridge extends PhonePlayerPlatformBridge {
  @override
  Future<void> enterLandscape() async {}

  @override
  Future<void> exitLandscape() async {}

  @override
  Future<double> getVolume() async => 0.5;

  @override
  Future<void> setVolume(double level) async {}

  @override
  Future<double> getBrightness() async => 0.5;

  @override
  Future<void> setBrightness(double level) async {}

  @override
  Future<void> resetBrightness() async {}
}

class _PipBridge extends DefaultPhonePlayerSystemBridge {
  final changes = StreamController<bool>.broadcast(sync: true);

  @override
  Stream<bool> get onPiPChanged => changes.stream;

  Future<void> dispose() => changes.close();
}

class _RecordingSession implements PlaybackSession {
  _RecordingSession(this._snap);

  PlaybackSnapshot _snap;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  final List<EdgeInsets> insetCalls = [];

  @override
  PlaybackSnapshot get snapshot => _snap;

  @override
  Stream<PlaybackSnapshot> get changes => _ctrl.stream;

  void emit(PlaybackSnapshot next) {
    _snap = next;
    _ctrl.add(next);
  }

  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {
    insetCalls.add(insets);
  }

  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> close() async => unawaited(_ctrl.close());

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> retryOpen() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> seekBy(Duration delta) async {}

  @override
  Future<void> selectAudio(String trackId) async {}

  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {}

  @override
  Future<void> selectSubtitle(String? trackId) async {}

  @override
  Future<void> setLearningCapture({
    required bool enabled,
    required bool hideNative,
  }) async {}

  @override
  Future<void> setMuted(bool muted) async {}

  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<void> setVolume(double fraction) async {}

  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}

  @override
  Future<void> openTarget(PlayTarget target, {bool allowAutoNext = true}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

PlaybackSnapshot _playingSnapshot({
  int generation = 1,
  String itemId = 'ep_1',
  PlaybackPhase phase = PlaybackPhase.playing,
  Duration position = const Duration(minutes: 10),
  Duration duration = const Duration(minutes: 45),
  Duration? creditsStart,
  CreditsPromptState creditsPrompt = CreditsPromptState.hidden,
  MediaCard? nextEpisode,
}) {
  return PlaybackSnapshot(
    generation: generation,
    target: PlayTarget(itemId: itemId),
    item: MediaCard(
      id: itemId,
      kind: MediaKind.episode,
      title: '测试剧集 $itemId',
      seriesId: 'series_1',
      seriesName: '测试剧',
      seasonNumber: 1,
      episodeNumber: generation,
    ),
    phase: phase,
    position: position,
    duration: duration,
    creditsStart: creditsStart,
    creditsPrompt: creditsPrompt,
    nextEpisode: nextEpisode,
    audioTracks: const [
      PlaybackTrack(
        id: 'a1',
        name: '英语 5.1',
        language: 'eng',
        source: PlaybackTrackSource.embedded,
      ),
    ],
    subtitleTracks: const [
      PlaybackTrack(
        id: 's1',
        name: '中文',
        language: 'chi',
        source: PlaybackTrackSource.embedded,
      ),
    ],
    selectedAudioId: 'a1',
    selectedSubtitleId: 's1',
  );
}

void main() {
  group('Item 12: resolvePhonePlayerSubtitleSafeInsets single source of truth', () {
    test('landscape zero cutout matches PhonePlayerSubtitleLayer across all states', () {
      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: EdgeInsets.zero,
          viewportWidth: 844,
          controlsVisible: true,
          panelOpen: false,
          creditsOpen: false,
          lookupOpen: false,
          compactPip: false,
          forNative: true,
        ),
        const EdgeInsets.fromLTRB(80, 0, 80, 108),
      );

      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: EdgeInsets.zero,
          viewportWidth: 844,
          controlsVisible: false,
          panelOpen: false,
          creditsOpen: false,
          lookupOpen: false,
          compactPip: false,
          forNative: true,
        ),
        EdgeInsets.zero,
      );

      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: EdgeInsets.zero,
          viewportWidth: 844,
          controlsVisible: false,
          panelOpen: true,
          creditsOpen: false,
          lookupOpen: false,
          compactPip: false,
          forNative: true,
        ),
        const EdgeInsets.only(right: 344),
      );

      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: EdgeInsets.zero,
          viewportWidth: 844,
          controlsVisible: false,
          panelOpen: false,
          creditsOpen: true,
          lookupOpen: false,
          compactPip: false,
          forNative: true,
        ),
        const EdgeInsets.only(right: 324),
      );

      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: EdgeInsets.zero,
          viewportWidth: 844,
          controlsVisible: false,
          panelOpen: false,
          creditsOpen: false,
          lookupOpen: true,
          compactPip: false,
          forNative: true,
        ),
        const EdgeInsets.fromLTRB(0, 0, 396, 46),
      );

      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: const EdgeInsets.fromLTRB(48, 0, 16, 20),
          viewportWidth: 844,
          controlsVisible: true,
          panelOpen: false,
          creditsOpen: false,
          lookupOpen: false,
          compactPip: true,
          forNative: true,
        ),
        EdgeInsets.zero,
      );
    });

    test('landscape display cutout & portrait widths compute exact logical dp insets', () {
      const cutout = EdgeInsets.fromLTRB(48, 0, 16, 20);
      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: cutout,
          viewportWidth: 914,
          controlsVisible: true,
          panelOpen: false,
          creditsOpen: false,
          lookupOpen: false,
          compactPip: false,
          forNative: true,
        ),
        const EdgeInsets.fromLTRB(112, 0, 80, 122),
      );

      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: cutout,
          viewportWidth: 914,
          controlsVisible: false,
          panelOpen: false,
          creditsOpen: false,
          lookupOpen: false,
          compactPip: false,
          forNative: true,
        ),
        EdgeInsets.zero,
      );

      // Portrait narrow width does not apply 80dp horizontal lock clearance.
      expect(
        resolvePhonePlayerSubtitleSafeInsets(
          mediaPadding: const EdgeInsets.only(top: 44, bottom: 34),
          viewportWidth: 411,
          controlsVisible: true,
          panelOpen: false,
          creditsOpen: false,
          lookupOpen: false,
          compactPip: false,
          forNative: true,
        ),
        const EdgeInsets.only(bottom: 136),
      );
    });
  });

  group('Item 12: PhonePlayerPage native subtitle safe insets lifecycle', () {
    Future<({
      _RecordingSession session,
      _PipBridge pip,
      FakePreferences prefs,
      FakeAccounts accounts,
      EmbyViewServices services,
      ValueNotifier<MediaQueryData> mq,
      ValueNotifier<_RecordingSession> sessionNotifier,
      ValueNotifier<bool> mountedNotifier,
    })> mountPlayer(
      WidgetTester tester, {
      PlaybackSnapshot? initialSnapshot,
      bool initialControlsVisible = true,
      String? initialDemoState,
      MediaQueryData? initialMediaQuery,
    }) async {
      final prefs = FakePreferences();
      final accounts = FakeAccounts();
      final data = FakeData();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        data: data,
        sessionId: 'sess_sub_insets',
      );
      final pip = _PipBridge();
      final session = _RecordingSession(
        initialSnapshot ?? _playingSnapshot(),
      );
      final mq = ValueNotifier<MediaQueryData>(
        initialMediaQuery ??
            const MediaQueryData(size: Size(844, 390), padding: EdgeInsets.zero),
      );
      final sessionNotifier = ValueNotifier<_RecordingSession>(session);
      final mountedNotifier = ValueNotifier<bool>(true);

      addTearDown(() async {
        mq.dispose();
        sessionNotifier.dispose();
        mountedNotifier.dispose();
        await pip.dispose();
        await prefs.close();
        await accounts.close();
      });

      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder<MediaQueryData>(
            valueListenable: mq,
            builder: (_, mqData, _) => MediaQuery(
              data: mqData,
              child: ValueListenableBuilder<bool>(
                valueListenable: mountedNotifier,
                builder: (_, isMounted, _) {
                  if (!isMounted) return const SizedBox.shrink();
                  return ValueListenableBuilder<_RecordingSession>(
                    valueListenable: sessionNotifier,
                    builder: (_, activeSession, _) => PhonePlayerPage(
                      services: services,
                      session: activeSession,
                      platformBridge: _NoopPlatformBridge(),
                      platformCoordinator: PhonePlayerPlatformCoordinator(),
                      systemBridge: pip,
                      networkMonitor: _WifiNetwork(),
                      initialControlsVisible: initialControlsVisible,
                      initialDemoState: initialDemoState,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (
        session: session,
        pip: pip,
        prefs: prefs,
        accounts: accounts,
        services: services,
        mq: mq,
        sessionNotifier: sessionNotifier,
        mountedNotifier: mountedNotifier,
      );
    }

    testWidgets(
      'controls show/hide, zero calls during OSD animation, and lock clears insets',
      (tester) async {
        final env = await mountPlayer(tester, initialControlsVisible: true);
        expect(env.session.insetCalls, isNotEmpty);
        expect(
          env.session.insetCalls.last,
          const EdgeInsets.fromLTRB(80, 0, 80, 108),
        );

        // Tap blank area to hide controls -> clears to EdgeInsets.zero once,
        // with ZERO extra calls during the fade-out animation.
        await tester.tapAt(const Offset(422, 60));
        await tester.pump();
        final callsAfterHide = env.session.insetCalls.length;
        expect(env.session.insetCalls.last, EdgeInsets.zero);

        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(env.session.insetCalls.length, callsAfterHide);

        // Tap again to show controls -> restores bottom: 108 once,
        // with ZERO extra calls during the fade-in animation.
        await tester.tapAt(const Offset(422, 60));
        await tester.pump();
        final callsAfterShow = env.session.insetCalls.length;
        expect(
          env.session.insetCalls.last,
          const EdgeInsets.fromLTRB(80, 0, 80, 108),
        );

        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(env.session.insetCalls.length, callsAfterShow);

        // Lock screen hides controls -> insets clear to EdgeInsets.zero.
        await tester.tap(find.byKey(const Key('phone_player_lock')));
        await tester.pump();
        expect(env.session.insetCalls.last, EdgeInsets.zero);
      },
    );

    testWidgets('side panel open/close and credits card update & restore insets', (
      tester,
    ) async {
      final env = await mountPlayer(tester, initialControlsVisible: true);
      expect(
        env.session.insetCalls.last,
        const EdgeInsets.fromLTRB(80, 0, 80, 108),
      );

      // Open learning side panel -> insets switch to right: 344.
      await tester.tap(find.byKey(const Key('phone_player_learning')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('phone_player_learning_panel')), findsOneWidget);
      expect(env.session.insetCalls.last, const EdgeInsets.only(right: 344));

      // Close side panel -> controls remain hidden (G6), so insets restore to zero;
      // tapping the screen re-shows controls and restores the full controls inset.
      await tester.tap(find.byKey(const Key('phone_learning_panel_close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(env.session.insetCalls.last, EdgeInsets.zero);

      await tester.tapAt(const Offset(422, 60));
      await tester.pump();
      expect(
        env.session.insetCalls.last,
        const EdgeInsets.fromLTRB(80, 0, 80, 108),
      );

      // Hide controls then trigger credits next-episode card -> right: 324.
      await tester.tapAt(const Offset(422, 60));
      await tester.pump();
      expect(env.session.insetCalls.last, EdgeInsets.zero);

      env.session.emit(
        _playingSnapshot(
          position: const Duration(minutes: 44),
          duration: const Duration(minutes: 45),
          creditsStart: const Duration(minutes: 43, seconds: 30),
          creditsPrompt: CreditsPromptState.countingDown,
          nextEpisode: const MediaCard(
            id: 'ep_2',
            kind: MediaKind.episode,
            title: '下一集',
          ),
        ),
      );
      await tester.pump();
      expect(env.session.insetCalls.last, const EdgeInsets.only(right: 324));
    });

    testWidgets(
      'PiP enter/leave, orientation+cutout change, episode switch, and exit',
      (tester) async {
        final env = await mountPlayer(
          tester,
          initialControlsVisible: true,
          initialMediaQuery: const MediaQueryData(
            size: Size(914, 411),
            padding: EdgeInsets.only(left: 48),
          ),
        );
        expect(
          env.session.insetCalls.last,
          const EdgeInsets.fromLTRB(112, 0, 80, 108),
        );

        // Enter PiP -> immediately clears to EdgeInsets.zero.
        env.pip.changes.add(true);
        await tester.pump();
        expect(env.session.insetCalls.last, EdgeInsets.zero);

        // Leave PiP -> idle stays at zero even with a cutout (ASS keeps its full size);
        // showing controls restores the full inset.
        env.pip.changes.add(false);
        await tester.pump();
        expect(env.session.insetCalls.last, EdgeInsets.zero);

        await tester.tapAt(const Offset(450, 60));
        await tester.pump();
        expect(
          env.session.insetCalls.last,
          const EdgeInsets.fromLTRB(112, 0, 80, 108),
        );

        // Orientation change: landscape -> portrait (<520dp narrow) with top/bottom insets.
        tester.view.physicalSize = const Size(500, 914);
        env.mq.value = const MediaQueryData(
          size: Size(500, 914),
          padding: EdgeInsets.only(top: 44, bottom: 34),
        );
        await tester.pump();
        expect(env.session.insetCalls.last, const EdgeInsets.only(bottom: 136));

        // Switch back to landscape zero padding.
        tester.view.physicalSize = const Size(844, 390);
        env.mq.value = const MediaQueryData(
          size: Size(844, 390),
          padding: EdgeInsets.zero,
        );
        await tester.pump();
        expect(
          env.session.insetCalls.last,
          const EdgeInsets.fromLTRB(80, 0, 80, 108),
        );

        // Episode switch (same session, new generation opening) -> clears old insets to zero,
        // then applies fresh insets once next episode reaches first frame.
        env.session.emit(
          _playingSnapshot(
            generation: 2,
            itemId: 'ep_2',
            phase: PlaybackPhase.opening,
          ),
        );
        await tester.pump();
        expect(env.session.insetCalls.last, EdgeInsets.zero);

        env.session.emit(
          _playingSnapshot(
            generation: 2,
            itemId: 'ep_2',
            phase: PlaybackPhase.playing,
          ),
        );
        await tester.pump();
        expect(
          env.session.insetCalls.last,
          const EdgeInsets.fromLTRB(80, 0, 80, 108),
        );

        // Session replacement -> old session cleared to EdgeInsets.zero, new session synced.
        final session2 = _RecordingSession(
          _playingSnapshot(generation: 3, itemId: 'ep_3'),
        );
        env.sessionNotifier.value = session2;
        await tester.pump();
        expect(env.session.insetCalls.last, EdgeInsets.zero);
        expect(
          session2.insetCalls.last,
          const EdgeInsets.fromLTRB(80, 0, 80, 108),
        );

        // Exit / dispose -> clears active session to EdgeInsets.zero.
        env.mountedNotifier.value = false;
        await tester.pump();
        expect(session2.insetCalls.last, EdgeInsets.zero);
      },
    );
  });
}
