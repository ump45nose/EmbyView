import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:playback_core/playback_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/playback/playback_failure.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/player/mobile_network_playback.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_cell_pill.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_page.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_subtitles.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_system_bridge.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_view.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/platform/pip_service.dart';
import 'package:moonfin/playback/playback_lifecycle_handler.dart';
import 'package:moonfin/util/system_ui.dart';

class _FakeAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot =>
      const AccountSnapshot(phase: AccountPhase.signedIn);

  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePreferences implements EmbyViewPreferences {
  _FakePreferences([LocalPreferences? initial])
      : _current = initial ?? const LocalPreferences();

  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast(sync: true);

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlatformBridge extends PhonePlayerPlatformBridge {
  int enterCount = 0;
  int exitCount = 0;

  @override
  Future<void> enterLandscape() async {
    enterCount++;
  }

  @override
  Future<void> exitLandscape() async {
    exitCount++;
  }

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

class _FakeSystemBridge extends PhonePlayerSystemBridge {
  bool _inPip = false;
  final _pipChanged = StreamController<bool>.broadcast(sync: true);
  final _pipAction = StreamController<String>.broadcast(sync: true);
  final _mediaAction = StreamController<String>.broadcast(sync: true);
  final _waiting = StreamController<PhoneNetworkWaitingSnapshot>.broadcast(sync: true);
  PhoneNetworkWaitingSnapshot? waitingSnapshot;
  Completer<PhoneNetworkWaitingSnapshot?>? pendingWaitingRead;
  int waitingRevision = 0;

  @override
  Stream<PhoneNetworkWaitingSnapshot> get onNetworkWaitingChanged => _waiting.stream;

  @override
  Future<PhoneNetworkWaitingSnapshot?> readNetworkWaiting() async =>
      pendingWaitingRead == null ? waitingSnapshot : await pendingWaitingRead!.future;

  void emitWaiting(PhoneNetworkWaitingSnapshot state) {
    waitingSnapshot = state;
    _waiting.add(state);
  }

  bool? lastAutoPiPEnabled;
  bool? lastAutoPiPHasNext;
  int enterPiPCalls = 0;
  bool enterPiPResult = true;
  bool? lastEnterPiPHasNext;
  int updateActionsCalls = 0;
  bool? lastActionsIsPlaying;
  bool? lastActionsHasNext;
  String? lastNowPlayingTitle;
  String? lastNowPlayingSubtitle;
  bool? lastNowPlayingHasNext;
  Object? _permitOwner;
  bool nativeWifiOnly = false;
  bool nativeAllowedOnce = false;
  bool nativeSessionClosed = false;
  Object? _autoNextOwner;
  FutureOr<bool> Function()? autoNextPermitGuard;

  /// Mirrors `Media3Bridge.shouldBlockPhonePlayback(context)` using live network.
  bool wouldBlockNativePlay(PhoneNetworkKind liveNetwork) {
    if (nativeSessionClosed || liveNetwork == PhoneNetworkKind.offline) return true;
    if (!nativeWifiOnly || nativeAllowedOnce) return false;
    return liveNetwork != PhoneNetworkKind.wifi;
  }

  void emitPipChanged(bool value) {
    _inPip = value;
    _pipChanged.add(value);
  }

  void emitPipAction(String action) => _pipAction.add(action);
  void emitMediaAction(String action) {
    if (action == 'networkWaiting' || action == 'networkWaitingCleared') {
      emitWaiting((sourceGeneration: 1, sourceToken: 1,
          revision: ++waitingRevision, waiting: action == 'networkWaiting'));
    } else {
      _mediaAction.add(action);
    }
  }

  @override
  bool get isInPiP => _inPip;

  @override
  Stream<bool> get onPiPChanged => _pipChanged.stream;

  @override
  Stream<String> get onPiPAction => _pipAction.stream;

  @override
  Stream<String> get onMediaSessionAction => _mediaAction.stream;

  @override
  Future<void> configureAutoPiP({
    required bool enabled,
    required bool isPlaying,
    required bool hasNext,
    Object? owner,
  }) async {
    lastAutoPiPEnabled = enabled;
    lastAutoPiPHasNext = hasNext;
  }

  @override
  Future<bool> enterPiP({required bool isPlaying, required bool hasNext}) async {
    enterPiPCalls++;
    lastEnterPiPHasNext = hasNext;
    return enterPiPResult;
  }

  @override
  Future<void> updatePiPActions({
    required bool isPlaying,
    required bool hasNext,
  }) async {
    updateActionsCalls++;
    lastActionsIsPlaying = isPlaying;
    lastActionsHasNext = hasNext;
  }

  @override
  Future<void> updateNowPlayingMetadata({
    required String title,
    required String subtitle,
    required String artworkUrl,
    required bool hasNext,
    required bool hasPrevious,
  }) async {
    lastNowPlayingTitle = title;
    lastNowPlayingSubtitle = subtitle;
    lastNowPlayingHasNext = hasNext;
  }

  @override
  void claimPermitOwnership(Object owner) {
    _permitOwner = owner;
    _autoNextOwner = owner;
  }

  @override
  Future<void> setPhonePlaybackPermitState({
    required bool wifiOnly,
    required bool allowedOnce,
    required bool sessionClosed,
    Object? owner,
  }) async {
    if (owner != null) {
      if (_permitOwner == null) {
        _permitOwner = owner;
      } else if (!identical(_permitOwner, owner)) {
        return;
      }
    }
    nativeWifiOnly = wifiOnly;
    nativeAllowedOnce = allowedOnce;
    nativeSessionClosed = sessionClosed;
  }

  @override
  Future<void> clearPhonePlaybackPermitState(Object owner) async {
    if (!identical(_permitOwner, owner)) return;
    _permitOwner = null;
    nativeWifiOnly = false;
    nativeAllowedOnce = false;
    nativeSessionClosed = false;
  }

  @override
  void setAutoNextPermitGuard(
    FutureOr<bool> Function()? guard, {
    Object? owner,
  }) {
    if (owner != null) {
      if (_autoNextOwner == null) {
        _autoNextOwner = owner;
      } else if (!identical(_autoNextOwner, owner)) {
        return;
      }
    }
    autoNextPermitGuard = guard;
  }

  @override
  void clearAutoNextPermitGuard(Object owner) {
    if (!identical(_autoNextOwner, owner)) return;
    _autoNextOwner = null;
    autoNextPermitGuard = null;
  }

  void dispose() {
    _pipChanged.close();
    _pipAction.close();
    _mediaAction.close();
    _waiting.close();
  }
}

class _FakeNetworkMonitor implements PhoneNetworkMonitor {
  _FakeNetworkMonitor(this._current);

  PhoneNetworkKind _current;
  final _controller = StreamController<PhoneNetworkKind>.broadcast(sync: true);

  void emit(PhoneNetworkKind next) {
    _current = next;
    _controller.add(next);
  }

  /// Simulates Android dropping a background connectivity broadcast:
  /// `currentNetwork()` reflects [next] while `onNetworkChanged` does NOT fire.
  void setSilently(PhoneNetworkKind next) {
    _current = next;
  }

  @override
  Future<PhoneNetworkKind> currentNetwork() async => _current;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _controller.stream;

  void dispose() => _controller.close();
}

class _FakeDownloadQueue implements PhoneDownloadQueue {
  final List<PlayTarget> enqueued = [];

  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) async {
    enqueued.add(target);
    return DownloadResult.waitingWifi;
  }
}

class _FakePlaybackSession implements PlaybackSession {
  _FakePlaybackSession(this._snapshot);

  PlaybackSnapshot _snapshot;
  final _changes = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  int pauseCalls = 0;
  int resumeCalls = 0;
  int playNextCalls = 0;
  int closeCalls = 0;
  int retryCalls = 0;
  final List<Duration> seekByDeltas = [];

  void emit(PlaybackSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  @override
  PlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key, color: const Color(0xFF101015));

  @override
  Future<void> pause() async {
    pauseCalls++;
    emit(
      _playingEpisodeSnapshot(
        phase: PlaybackPhase.paused,
        withNext: _snapshot.nextEpisode != null,
        currentOverride: _snapshot.item,
        nextOverride: _snapshot.nextEpisode,
        credits: _snapshot.creditsPrompt,
        liveSub: _snapshot.liveNativeSubtitle,
      ),
    );
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
    emit(
      _playingEpisodeSnapshot(
        phase: PlaybackPhase.playing,
        withNext: _snapshot.nextEpisode != null,
        currentOverride: _snapshot.item,
        nextOverride: _snapshot.nextEpisode,
        credits: _snapshot.creditsPrompt,
        liveSub: _snapshot.liveNativeSubtitle,
      ),
    );
  }

  @override
  Future<void> seekBy(Duration delta) async {
    seekByDeltas.add(delta);
  }

  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    playNextCalls++;
  }

  @override
  Future<void> setLearningCapture({
    required bool enabled,
    required bool hideNative,
  }) async {}

  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}

  @override
  Future<void> retryOpen() async {
    retryCalls++;
  }

  @override
  Future<void> close() async {
    closeCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PlaybackSnapshot _playingEpisodeSnapshot({
  PlaybackPhase phase = PlaybackPhase.playing,
  bool withNext = true,
  MediaCard? currentOverride,
  MediaCard? nextOverride,
  CreditsPromptState credits = CreditsPromptState.hidden,
  LiveNativeSubtitleCue? liveSub,
  PlaybackStats? stats,
  EmbyViewFailure? failure,
}) => PlaybackSnapshot(
  target: currentOverride == null
      ? const PlayTarget(itemId: 'ep1', seriesId: 's1', episodeNumber: 5)
      : PlayTarget(itemId: currentOverride.id, seriesId: currentOverride.seriesId,
          episodeNumber: currentOverride.episodeNumber),
  generation: 1,
  phase: phase,
  firstFrameLatency: const Duration(milliseconds: 120),
  position: const Duration(minutes: 10),
  duration: const Duration(minutes: 45),
  bufferedUntil: const Duration(minutes: 12),
  stats: stats,
  failure: failure,
  creditsPrompt: credits,
  item: currentOverride ?? const MediaCard(
    id: 'ep1',
    kind: MediaKind.episode,
    title: '重操旧业',
    seriesId: 's1',
    seriesName: '绝命毒师',
    seasonNumber: 3,
    episodeNumber: 5,
  ),
  nextEpisode: withNext
      ? nextOverride ?? const MediaCard(
          id: 'ep2',
          kind: MediaKind.episode,
          title: '下一集',
          seriesId: 's1',
          seriesName: '绝命毒师',
          seasonNumber: 3,
          episodeNumber: 6,
        )
      : null,
  selectedSubtitleId: liveSub == null ? null : 'sub_zh',
  subtitleTracks: liveSub == null
      ? const []
      : const [
          PlaybackTrack(
            id: 'sub_zh',
            name: '中文',
            language: 'zh',
            source: PlaybackTrackSource.embedded,
            format: 'srt',
          ),
        ],
  liveNativeSubtitle: liveSub,
);

Widget _wrapLandscape(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(844, 390)),
    child: child,
  ),
);

void main() {
  testWidgets('W8.3 existing error page displays all startup reasons and retries', (tester) async {
    final services = EmbyViewServices(
      preferences: _FakePreferences(), accounts: _FakeAccounts(), sessionId: 's1',
    );
    final session = _FakePlaybackSession(_playingEpisodeSnapshot());
    final systemBridge = _FakeSystemBridge();
    final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
    await tester.pumpWidget(_wrapLandscape(PhonePlayerPage(
      session: session,
      services: services,
      platformBridge: _FakePlatformBridge(),
      platformCoordinator: PhonePlayerPlatformCoordinator(),
      systemBridge: systemBridge,
      networkMonitor: netMonitor,
    )));
    await tester.pump();
    for (final (stage, reason) in [
      (PlaybackFailureStage.playbackInfo, '播放信息解析失败 · 502'),
      (PlaybackFailureStage.redirect, '片源地址获取失败 · 502'),
      (PlaybackFailureStage.opening, '无法打开媒体 · 解码器不支持'),
      (PlaybackFailureStage.opening, '无法打开媒体 · 媒体格式不支持'),
    ]) {
      session.emit(_playingEpisodeSnapshot(
        phase: PlaybackPhase.failed,
        failure: PlaybackStartFailure(reason, stage: stage, code: 'engineFailed'),
      ));
      await tester.pump();
      expect(find.text(reason), findsOneWidget);
      expect(find.text('播放失败'), findsOneWidget);
      await tester.tap(find.byKey(const Key('phone_player_retry')));
      await tester.pump();
    }
    expect(session.retryCalls, 4);
    expect(find.byKey(const Key('phone_player_back_detail')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    systemBridge.dispose();
    netMonitor.dispose();
  });

  group('C4.2 Mobile network decision table & traffic calculation', () {
    test('shared policy x network decision table', () {
      expect(
        mobileNetworkPlaybackDecision(
          isCellular: false,
          policy: MobileNetworkPlaybackPolicy.original,
        ),
        MobileNetworkPlaybackDecision.play,
      );
      expect(
        mobileNetworkPlaybackDecision(
          isCellular: false,
          policy: MobileNetworkPlaybackPolicy.wifiOnly,
        ),
        MobileNetworkPlaybackDecision.play,
      );
      expect(
        mobileNetworkPlaybackDecision(
          isCellular: false,
          policy: MobileNetworkPlaybackPolicy.never,
        ),
        MobileNetworkPlaybackDecision.play,
      );
      expect(
        mobileNetworkPlaybackDecision(
          isCellular: true,
          policy: MobileNetworkPlaybackPolicy.original,
        ),
        MobileNetworkPlaybackDecision.play,
      );
      expect(
        mobileNetworkPlaybackDecision(
          isCellular: true,
          policy: MobileNetworkPlaybackPolicy.wifiOnly,
        ),
        MobileNetworkPlaybackDecision.ask,
      );
      expect(
        mobileNetworkPlaybackDecision(
          isCellular: true,
          policy: MobileNetworkPlaybackPolicy.wifiOnly,
          allowedOnceForSession: true,
        ),
        MobileNetworkPlaybackDecision.play,
      );
      expect(
        mobileNetworkPlaybackDecision(
          isCellular: true,
          policy: MobileNetworkPlaybackPolicy.never,
          allowedOnceForSession: true,
        ),
        MobileNetworkPlaybackDecision.block,
      );
    });

    test('connectivity classification prioritizes Wi-Fi over cellular', () {
      expect(
        classifyConnectivityResults([
          ConnectivityResult.wifi,
          ConnectivityResult.mobile,
        ]),
        PhoneNetworkKind.wifi,
      );
      expect(
        classifyConnectivityResults([ConnectivityResult.mobile]),
        PhoneNetworkKind.cellular,
      );
      expect(
        classifyConnectivityResults([ConnectivityResult.none]),
        PhoneNetworkKind.offline,
      );
    });

    test('hourly traffic calculation and unknown fallback', () {
      // 14 Mbps -> 14_000_000 * 3600 / 8 / 1e9 = 6.3 GB/h
      expect(estimateHourlyTrafficGb(14000000), closeTo(6.3, 0.001));
      expect(formatHourlyTraffic(14000000), '约 6.3 GB / 时');
      expect(formatHourlyTraffic(null), '流量未知');
      expect(formatHourlyTraffic(0), '流量未知');
      expect(formatHourlyTraffic(-100), '流量未知');
      expect(
        formatMobileNetworkPillText(
          policy: MobileNetworkPlaybackPolicy.original,
          bitrateBps: 14000000,
        ),
        '移动网络 · 原画 · 约 6.3 GB / 时',
      );
      expect(
        formatMobileNetworkPillText(
          policy: MobileNetworkPlaybackPolicy.wifiOnly,
          bitrateBps: null,
        ),
        '移动网络 · 只在 Wi-Fi · 流量未知',
      );
    });

    test('local playback bypasses cellular gate under all policies', () {
      for (final policy in MobileNetworkPlaybackPolicy.values) {
        expect(
          mobileNetworkPlaybackDecision(
            isCellular: true,
            policy: policy,
            isLocalPlayback: true,
          ),
          MobileNetworkPlaybackDecision.play,
        );
      }
    });

    test('MachinePreferences persists mobileNetworkPlaybackPolicy', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final prefs = await MachinePreferences.open(store: store, useSmb: false);
      expect(
        prefs.current.mobileNetworkPlaybackPolicy,
        MobileNetworkPlaybackPolicy.original,
      );
      await prefs.update(
        prefs.current.copyWith(
          mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
        ),
      );
      await prefs.close();

      final reopened = await MachinePreferences.open(store: store, useSmb: false);
      expect(
        reopened.current.mobileNetworkPlaybackPolicy,
        MobileNetworkPlaybackPolicy.wifiOnly,
      );
      await reopened.close();
    });
  });

  group('C4.2 PhonePlayerPage PiP, orientation & mobile network switch', () {
    testWidgets(
      'movie queue next is shared by center, bar, system and PiP and disappears at the final movie',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const first = MediaCard(id: 'movie-a', kind: MediaKind.movie, title: 'Movie A');
        const next = MediaCard(id: 'movie-b', kind: MediaKind.movie, title: 'Movie B');
        final session = _FakePlaybackSession(_playingEpisodeSnapshot(
          phase: PlaybackPhase.paused, currentOverride: first, nextOverride: next,
        ));
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        await tester.pumpWidget(_wrapLandscape(PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: _FakePreferences(), accounts: _FakeAccounts(), sessionId: 's1',
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          systemBridge: systemBridge,
          networkMonitor: netMonitor,
          initialControlsVisible: true,
        )));
        await tester.pump();
        final center = find.byKey(const Key('phone_player_center_next_episode'));
        final bar = find.byKey(const Key('phone_player_next_episode_bar'));
        expect(center, findsNothing);
        expect(bar, findsOneWidget);
        expect(systemBridge.lastNowPlayingHasNext, isTrue);
        expect(systemBridge.lastAutoPiPHasNext, isTrue);
        await tester.tap(bar);
        await tester.pump();
        expect(session.playNextCalls, 1);
        systemBridge.emitMediaAction('next');
        await tester.pump();
        expect(session.playNextCalls, 2);
        systemBridge.emitPipAction('next');
        await tester.pump();
        expect(session.playNextCalls, 3);
        await tester.tap(find.byKey(const Key('phone_player_pip')));
        await tester.pump();
        expect(systemBridge.lastEnterPiPHasNext, isTrue);

        session.emit(_playingEpisodeSnapshot(
          phase: PlaybackPhase.paused, currentOverride: next, withNext: false,
          credits: CreditsPromptState.countingDown,
        ));
        await tester.pump();
        expect(center, findsNothing);
        expect(bar, findsNothing);
        expect(find.byKey(const Key('phone_player_credits_card')), findsNothing);
        expect(systemBridge.lastNowPlayingHasNext, isFalse);
        expect(systemBridge.lastAutoPiPHasNext, isFalse);
        await tester.tap(find.byKey(const Key('phone_player_pip')));
        await tester.pump();
        expect(systemBridge.lastEnterPiPHasNext, isFalse);
        systemBridge.emitPipChanged(true);
        await tester.pump();
        expect(systemBridge.lastActionsHasNext, isFalse);
        systemBridge.emitMediaAction('next');
        systemBridge.emitPipAction('next');
        await tester.pump(const Duration(seconds: 6));
        expect(session.playNextCalls, 3);
        expect(session.closeCalls, 0);
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'W4.2-R2 #5 PiP buffering reports isPlaying=true matching playPause -> pause()',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        await tester.pumpWidget(_wrapLandscape(PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: _FakePreferences(),
            accounts: _FakeAccounts(),
            sessionId: 's_pip_buf',
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          systemBridge: systemBridge,
          networkMonitor: netMonitor,
        )));
        await tester.pump();

        systemBridge.emitPipChanged(true);
        await tester.pump();
        session.emit(_playingEpisodeSnapshot(phase: PlaybackPhase.buffering));
        await tester.pump();

        expect(systemBridge.lastActionsIsPlaying, isTrue);
        systemBridge.emitPipAction('playPause');
        await tester.pump();
        expect(session.pauseCalls, 1);
        expect(session.resumeCalls, 0);

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'W4.2-R2 #5 画中画普通缓冲：Android 暂停/播放图标与按钮回调一致',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        // Exercise the real page → system bridge → PipService path. Only
        // Android's end of the channel is replaced by the test messenger.
        const channel = MethodChannel('org.moonfin.androidtv/pip');
        final messenger = tester.binding.defaultBinaryMessenger;
        final updates = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'updatePiPActions') updates.add(call);
          return null;
        });
        final pip = PipService();
        GetIt.instance.registerSingleton<PipService>(pip);
        addTearDown(() async {
          messenger.setMockMethodCallHandler(channel, null);
          await GetIt.instance.unregister<PipService>(instance: pip);
          pip.dispose();
        });

        Future<void> fromAndroid(String method, Object value) async {
          await messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, value)),
            null,
          );
          await tester.pump();
        }

        // MainActivity.buildPiPParams selects ic_pip_pause for isPlaying
        // and ic_pip_play otherwise. Require a fresh phone update each time.
        void expectButton({required bool pause}) {
          expect(updates, isNotEmpty);
          final args = updates.last.arguments as Map;
          expect(args['phoneActions'], isTrue);
          expect(args['isPlaying'], pause);
          updates.clear();
        }

        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final network = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        addTearDown(network.dispose);
        await tester.pumpWidget(_wrapLandscape(PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: _FakePreferences(),
            accounts: _FakeAccounts(),
            sessionId: 's_pip_buttons',
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          networkMonitor: network,
        )));
        await tester.pump();
        await fromAndroid('onPiPChanged', true);
        expect(find.byKey(const Key('phone_player_controls_slot')), findsNothing);
        expectButton(pause: true);

        session.emit(_playingEpisodeSnapshot(phase: PlaybackPhase.buffering));
        await tester.pump();
        expectButton(pause: true);
        await fromAndroid('onPiPAction', 'playPause');
        expect(session.pauseCalls, 1);
        expect(session.resumeCalls, 0);
        expectButton(pause: false);
        await fromAndroid('onPiPAction', 'playPause');
        expect(session.pauseCalls, 1);
        expect(session.resumeCalls, 1);
        expectButton(pause: true);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    for (final automatic in [false, true]) {
      testWidgets('movie credits next uses the same session once, automatic=$automatic', (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const first = MediaCard(id: 'movie-a', kind: MediaKind.movie, title: 'Movie A');
        const next = MediaCard(id: 'movie-b', kind: MediaKind.movie, title: 'Movie B');
        final session = _FakePlaybackSession(_playingEpisodeSnapshot(
          currentOverride: first, nextOverride: next,
          credits: CreditsPromptState.countingDown,
        ));
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        await tester.pumpWidget(_wrapLandscape(PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: _FakePreferences(), accounts: _FakeAccounts(), sessionId: 's1',
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          systemBridge: systemBridge,
          networkMonitor: netMonitor,
        )));
        await tester.pump();
        expect(find.byKey(const Key('phone_player_credits_card')), findsOneWidget);
        expect(find.text('Movie B'), findsWidgets);
        if (!automatic) {
          await tester.tap(find.byKey(const Key('phone_player_next_episode')));
          await tester.pump();
          expect(session.playNextCalls, 1);
        }
        await tester.pump(const Duration(seconds: 6));
        expect(session.playNextCalls, 1);
        await tester.pump(const Duration(seconds: 6));
        expect(session.playNextCalls, 1);

        session.emit(_playingEpisodeSnapshot(
          currentOverride: next, withNext: false,
          credits: CreditsPromptState.countingDown,
        ));
        await tester.pump();
        expect(find.byKey(const Key('phone_player_credits_card')), findsNothing);
        expect(systemBridge.lastNowPlayingHasNext, isFalse);
        systemBridge.emitMediaAction('next');
        systemBridge.emitPipAction('next');
        await tester.pump(const Duration(seconds: 6));
        expect(session.playNextCalls, 1);
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      });
    }

    testWidgets(
      'PiP hides controls while keeping scaled subtitles, and does NOT call exitLandscape',
      (tester) async {
        final prefs = _FakePreferences();
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(
            liveSub: const LiveNativeSubtitleCue(
              id: 'c1',
              start: Duration.zero,
              end: Duration(minutes: 1),
              primaryText: '我们得谈谈。',
            ),
          ),
        );
        final platformBridge = _FakePlatformBridge();
        final coordinator = PhonePlayerPlatformCoordinator();
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: platformBridge,
              platformCoordinator: coordinator,
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
              initialControlsVisible: true,
            ),
          ),
        );
        await tester.pump();

        expect(platformBridge.enterCount, 1);
        expect(platformBridge.exitCount, 0);
        expect(find.byKey(const Key('phone_player_controls_slot')), findsOneWidget);
        expect(find.byKey(const Key('phone_player_subtitles')), findsOneWidget);
        expect(systemBridge.lastAutoPiPEnabled, isTrue);
        expect(systemBridge.lastNowPlayingTitle, '重操旧业');
        expect(systemBridge.lastNowPlayingSubtitle, '绝命毒师 · 第 3 季第 5 集');
        expect(systemBridge.lastNowPlayingHasNext, isTrue);

        // Enter PiP -> controls hidden, subtitles stay in compactPip mode, NO exitLandscape.
        systemBridge.emitPipChanged(true);
        await tester.pump();

        expect(find.byKey(const Key('phone_player_controls_slot')), findsNothing);
        expect(find.byKey(const Key('phone_player_gesture_slot')), findsNothing);
        expect(find.byKey(const Key('phone_player_subtitles')), findsOneWidget);
        final subLayer = tester.widget<PhonePlayerSubtitleLayer>(
          find.byType(PhonePlayerSubtitleLayer),
        );
        expect(subLayer.compactPip, isTrue);
        expect(platformBridge.exitCount, 0);

        // PiP action buttons work: seekBack10, playPause, next.
        systemBridge.emitPipAction('seekBack10');
        systemBridge.emitPipAction('playPause');
        systemBridge.emitPipAction('next');
        await tester.pump();
        expect(session.seekByDeltas, contains(const Duration(seconds: -10)));
        expect(session.pauseCalls, 1);
        expect(session.playNextCalls, 1);

        // Expand back from PiP -> landscape re-asserted, still NO exitLandscape.
        systemBridge.emitPipChanged(false);
        await tester.pump();
        expect(platformBridge.exitCount, 0);
        expect(platformBridge.enterCount, 2);

        // Dispose (actually leave player) -> NOW exitLandscape runs once.
        await tester.pumpWidget(const SizedBox.shrink());
        await coordinator.idle;
        expect(platformBridge.exitCount, 1);

        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'paused playback disables auto-PiP',
      (tester) async {
        final services = EmbyViewServices(
          preferences: _FakePreferences(),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();
        expect(systemBridge.lastAutoPiPEnabled, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'switching Wi-Fi -> cellular under wifiOnly closes session, shows ask sheet, and playAnyway pops resume target',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(
            stats: const PlaybackStats(
              playMethod: PlaybackMethod.directPlay,
              videoBitrateBps: 5286100,
              audioBitrateBps: 640000,
            ),
          ),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        final dlQueue = _FakeDownloadQueue();

        PlayTarget? poppedTarget;
        var popped = false;
        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_player_trigger'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      poppedTarget = await Navigator.of(innerCtx).push<PlayTarget>(
                        PageRouteBuilder<PlayTarget>(
                          pageBuilder: (_, _, _) => PhonePlayerPage(
                            session: session,
                            services: services,
                            platformBridge: _FakePlatformBridge(),
                            platformCoordinator: PhonePlayerPlatformCoordinator(),
                            systemBridge: systemBridge,
                            networkMonitor: netMonitor,
                            downloadQueue: dlQueue,
                            cellPillDuration: const Duration(seconds: 5),
                          ),
                        ),
                      );
                      popped = true;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_player_trigger')));
        await tester.pumpAndSettle();
        expect(find.byType(PhoneCellPill), findsNothing);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsNothing);

        // Drop Wi-Fi -> cellular mid-playback: must CLOSE session (not just pause),
        // hide cell pill while ask sheet is open so they never overlap.
        netMonitor.emit(PhoneNetworkKind.cellular);
        await tester.pump();

        expect(find.byType(PhoneCellPill), findsNothing);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);
        expect(find.text('这次照样播 · 约 2.7 GB / 时'), findsOneWidget);
        expect(session.closeCalls, 1);
        expect(session.pauseCalls, 0);
        expect(systemBridge.lastAutoPiPEnabled, isFalse);

        // Tap "这次照样播" -> pops with resume PlayTarget at saved position & arms permit.
        await tester.tap(find.byKey(const Key('phone_wifi_ask_play_anyway')));
        await tester.pumpAndSettle();
        expect(popped, isTrue);
        expect(poppedTarget, isNotNull);
        expect(poppedTarget!.itemId, 'ep1');
        expect(poppedTarget!.startAt, const Duration(minutes: 10));
        expect(PhoneMobilePlaybackPermit.takePendingLaunchGrant('ep1'), isTrue);

        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );


    testWidgets(
      'cell pill starts with 流量未知 and updates to 约 2.7 GB / 时 using video+audio total bitrate',
      (tester) async {
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.original,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.cellular);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
              cellPillDuration: const Duration(seconds: 5),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(PhoneCellPill), findsOneWidget);
        expect(find.text('移动网络 · 原画 · 流量未知'), findsOneWidget);

        // Total bitrate = 5,286,100 + 640,000 = 5,926,100 bps -> 2.6667 GB/h -> 约 2.7 GB / 时.
        session.emit(
          _playingEpisodeSnapshot(
            stats: const PlaybackStats(
              playMethod: PlaybackMethod.directPlay,
              videoBitrateBps: 5286100,
              audioBitrateBps: 640000,
            ),
          ),
        );
        await tester.pump();

        expect(find.text('移动网络 · 原画 · 约 2.7 GB / 时'), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );


    testWidgets(
      'PhoneMobileNetSettingsView writes selected policy to preferences',
      (tester) async {
        final prefs = _FakePreferences();
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844)),
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                child: PhoneMobileNetSettingsView(services: services),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          prefs.current.mobileNetworkPlaybackPolicy,
          MobileNetworkPlaybackPolicy.original,
        );

        await tester.tap(find.text('只在 Wi-Fi 播放'));
        await tester.pump();
        expect(
          prefs.current.mobileNetworkPlaybackPolicy,
          MobileNetworkPlaybackPolicy.wifiOnly,
        );
      },
    );
  });

  group('Stage 4 Rework 1: background reclamation, lifecycle, SystemUi, permit, bitrate', () {
    testWidgets(
      'P1.2: paused in background idle 10m closes session and exits player',
      (tester) async {
        final services = EmbyViewServices(
          preferences: _FakePreferences(),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        var popped = false;

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_p12'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      await Navigator.of(innerCtx).push<void>(
                        PageRouteBuilder<void>(
                          pageBuilder: (_, _, _) => PhonePlayerPage(
                            session: session,
                            services: services,
                            platformBridge: _FakePlatformBridge(),
                            platformCoordinator: PhonePlayerPlatformCoordinator(),
                            systemBridge: systemBridge,
                            networkMonitor: netMonitor,
                          ),
                        ),
                      );
                      popped = true;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_p12')));
        await tester.pumpAndSettle();

        // Enter background while paused.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(minutes: 9, seconds: 59));
        expect(session.closeCalls, 0);
        expect(popped, isFalse);

        // Cross 10-minute threshold -> closes session and exits player.
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(session.closeCalls, 1);
        expect(popped, isTrue);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.2: resuming playback in background cancels 10m idle reclamation',
      (tester) async {
        final services = EmbyViewServices(
          preferences: _FakePreferences(),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(minutes: 5));
        expect(session.closeCalls, 0);

        // Resume playing in background (e.g. via notification) -> timer cancelled.
        session.emit(_playingEpisodeSnapshot(phase: PlaybackPhase.playing));
        await tester.pump(const Duration(minutes: 15));
        expect(session.closeCalls, 0);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.2: notification stop and PiP dismissed close session and exit player',
      (tester) async {
        for (final trigger in ['media_stop', 'pip_dismissed']) {
          final services = EmbyViewServices(
            preferences: _FakePreferences(),
            accounts: _FakeAccounts(),
            sessionId: 's1',
          );
          final session = _FakePlaybackSession(_playingEpisodeSnapshot());
          final systemBridge = _FakeSystemBridge();
          final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
          var popped = false;

          await tester.pumpWidget(
            _wrapLandscape(
              Navigator(
                onGenerateRoute: (_) => PageRouteBuilder<void>(
                  pageBuilder: (ctx, _, _) => Builder(
                    builder: (innerCtx) => GestureDetector(
                      key: Key('push_$trigger'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () async {
                        await Navigator.of(innerCtx).push<void>(
                          PageRouteBuilder<void>(
                            pageBuilder: (_, _, _) => PhonePlayerPage(
                              session: session,
                              services: services,
                              platformBridge: _FakePlatformBridge(),
                              platformCoordinator:
                                  PhonePlayerPlatformCoordinator(),
                              systemBridge: systemBridge,
                              networkMonitor: netMonitor,
                            ),
                          ),
                        );
                        popped = true;
                      },
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.byKey(Key('push_$trigger')));
          await tester.pumpAndSettle();

          if (trigger == 'media_stop') {
            systemBridge.emitMediaAction('stop');
          } else {
            systemBridge.emitPipAction('dismissed');
          }
          await tester.pumpAndSettle();

          expect(session.closeCalls, 1, reason: trigger);
          expect(popped, isTrue, reason: trigger);

          await tester.pumpWidget(const SizedBox.shrink());
          systemBridge.dispose();
          netMonitor.dispose();
        }
      },
    );

    testWidgets(
      'P1.3: Android phone PlaybackLifecycleHandler trusts live state after background pause/seek',
      (tester) async {
        final fakeManager = _FakeLifecyclePlaybackManager(
          isPlaying: true,
          position: const Duration(minutes: 5),
        );
        final handler = PlaybackLifecycleHandler(
          fakeManager,
          isAndroidPhoneBackgroundKeepAlive: () => true,
        );
        addTearDown(() => WidgetsBinding.instance.removeObserver(handler));

        // Leave app while playing at 05:00.
        handler.didChangeAppLifecycleState(AppLifecycleState.inactive);
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);

        // User pauses and seeks back 10s in background (PiP / notification).
        fakeManager.isPlaying = false;
        fakeManager.position = const Duration(minutes: 4, seconds: 50);

        // Return to app: must NOT resume playback or revert position to 05:00.
        handler.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump(const Duration(seconds: 2));

        expect(fakeManager.playCalls, 0);
        expect(fakeManager.seekCalls, isEmpty);
        expect(fakeManager.isPlaying, isFalse);
        expect(fakeManager.position, const Duration(minutes: 4, seconds: 50));
      },
    );

    testWidgets(
      'P1.4: real SystemUi leaves zero leaked claims after PiP x2 and settings x2',
      (tester) async {
        final recordedModes = <SystemUiMode>[];
        final prevApply = SystemUi.apply;
        SystemUi.apply = (mode) async {
          recordedModes.add(mode);
        };
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
        addTearDown(() {
          SystemUi.apply = prevApply;
          SystemUi.reset();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.original,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final coordinator = PhonePlayerPlatformCoordinator();
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.cellular);

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (_, _, _) => PhonePlayerPage(
                  session: session,
                  services: services,
                  platformBridge: const DefaultPhonePlayerPlatformBridge(),
                  platformCoordinator: coordinator,
                  systemBridge: systemBridge,
                  networkMonitor: netMonitor,
                  cellPillDuration: const Duration(seconds: 30),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(SystemUi.immersive, isTrue);

        // Enter/exit PiP twice.
        for (var i = 0; i < 2; i++) {
          systemBridge.emitPipChanged(true);
          await tester.pump();
          systemBridge.emitPipChanged(false);
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(SystemUi.immersive, isTrue);

        // Enter/exit mobile-network settings subpage twice via cell pill.
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.byKey(const Key('phone_cell_pill_change')));
          await tester.pumpAndSettle();
          expect(find.text('只在 Wi-Fi 播放'), findsOneWidget);
          Navigator.of(tester.element(find.text('只在 Wi-Fi 播放'))).pop();
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(SystemUi.immersive, isTrue);

        // Leave player -> all claims released, edgeToEdge restored.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));

        expect(SystemUi.immersive, isFalse);
        expect(recordedModes.last, SystemUiMode.edgeToEdge);

        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.5: switching policy to wifiOnly on cellular closes session immediately; queueDownload & cancel exit',
      (tester) async {
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.original,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.cellular);
        final dlQueue = _FakeDownloadQueue();
        var popped = false;

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_p15_policy'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      await Navigator.of(innerCtx).push<void>(
                        PageRouteBuilder<void>(
                          pageBuilder: (_, _, _) => PhonePlayerPage(
                            session: session,
                            services: services,
                            platformBridge: _FakePlatformBridge(),
                            platformCoordinator: PhonePlayerPlatformCoordinator(),
                            systemBridge: systemBridge,
                            networkMonitor: netMonitor,
                            downloadQueue: dlQueue,
                          ),
                        ),
                      );
                      popped = true;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_p15_policy')));
        await tester.pumpAndSettle();
        expect(session.closeCalls, 0);

        // Switch policy from original -> wifiOnly while on cellular.
        await prefs.update(
          prefs.current.copyWith(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        await tester.pump();

        expect(session.closeCalls, 1);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        // Tap "加入下载" -> enqueues and exits player.
        await tester.tap(find.byKey(const Key('phone_wifi_ask_queue_download')));
        await tester.pumpAndSettle();
        expect(dlQueue.enqueued.length, 1);
        expect(popped, isTrue);

        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );


    testWidgets(
      'P1.5: PiP play/next and MediaSession next blocked without permit on cellular wifiOnly',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.cellular);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // Already closed on init because cellular + wifiOnly without permit.
        expect(session.closeCalls, 1);

        // Attempt PiP play, PiP next, MediaSession next -> none should start playback.
        systemBridge.emitPipAction('playPause');
        systemBridge.emitPipAction('next');
        systemBridge.emitMediaAction('next');
        await tester.pump();

        expect(session.resumeCalls, 0);
        expect(session.playNextCalls, 0);

        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.5: one-time permit stays valid across episode switches and is revoked on leaving player',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        PhoneMobilePlaybackPermit.armPendingLaunchGrant('ep1');
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.cellular);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // Permitted by armed launch grant -> stays open, no ask sheet.
        expect(session.closeCalls, 0);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsNothing);

        // Switching to next episode on cellular keeps using the same viewing permit.
        systemBridge.emitMediaAction('next');
        await tester.pump();
        expect(session.playNextCalls, 1);
        expect(session.closeCalls, 0);

        // Leaving player revokes the permit: a fresh player on cellular+wifiOnly must close & ask.
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());

        final session2 = _FakePlaybackSession(_playingEpisodeSnapshot());
        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session2,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(session2.closeCalls, 1);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.5: closing session for wifiOnly ask removes subtitle layer and shows blurred backdrop',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(
            liveSub: const LiveNativeSubtitleCue(
              id: 'c1',
              start: Duration.zero,
              end: Duration(minutes: 1),
              primaryText: 'You tell me.',
            ),
          ),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('phone_player_subtitles')), findsOneWidget);
        expect(find.text('You tell me.'), findsOneWidget);

        // Switch to cellular under wifiOnly -> closes session, unmounts subtitle layer,
        // mounts U3-loading-style blurred backdrop + ask sheet.
        netMonitor.emit(PhoneNetworkKind.cellular);
        await tester.pump();

        expect(session.closeCalls, 1);
        expect(find.byKey(const Key('phone_player_subtitles')), findsNothing);
        expect(find.text('You tell me.'), findsNothing);
        expect(find.byType(PhoneCellPill), findsNothing);
        expect(find.byKey(const Key('phone_wifi_ask_backdrop')), findsOneWidget);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    test('P2.6: resolveTotalBitrateBps prefers total, else video + audio, else fileSize/duration', () {
      expect(
        resolveTotalBitrateBps(
          totalBitrateBps: 7000000,
          videoBitrateBps: 5286100,
          audioBitrateBps: 640000,
        ),
        7000000,
      );
      final sum = resolveTotalBitrateBps(
        videoBitrateBps: 5286100,
        audioBitrateBps: 640000,
      );
      expect(sum, 5926100);
      expect(formatHourlyTraffic(sum), '约 2.7 GB / 时');
      expect(
        resolveTotalBitrateBps(
          fileSizeBytes: 1000000000,
          duration: const Duration(seconds: 1000),
        ),
        8000000,
      );
      expect(resolveTotalBitrateBps(), isNull);
    });

    testWidgets(
      'P2.8: PhoneSettingsView writes theme preference via SettingsLogic (wired in stage 7 W7.3)',
      (tester) async {
        final prefs = _FakePreferences(
          const LocalPreferences(theme: ThemeMode.cinema),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844)),
              child: EvThemeScope(
                themeMode: ThemeMode.cinema,
                child: PhoneSettingsView(services: services),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('ev_phone_settings_sec_look')));
        await tester.pump();
        final paperText = find.text('纸面');
        expect(paperText, findsOneWidget);
        await tester.tap(paperText);
        await tester.pump();
        expect(prefs.current.theme, ThemeMode.paper);
      },
    );

    testWidgets(
      'P1.2: background close while settings subpage is open exits both subpage and player without re-entering landscape',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.original,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final platformBridge = _FakePlatformBridge();
        final coordinator = PhonePlayerPlatformCoordinator();
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.cellular);
        var playerPopped = false;

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_p12_subpage'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      await Navigator.of(innerCtx).push<void>(
                        PageRouteBuilder<void>(
                          pageBuilder: (_, _, _) => PhonePlayerPage(
                            session: session,
                            services: services,
                            platformBridge: platformBridge,
                            platformCoordinator: coordinator,
                            systemBridge: systemBridge,
                            networkMonitor: netMonitor,
                            cellPillDuration: const Duration(seconds: 30),
                          ),
                        ),
                      );
                      playerPopped = true;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_p12_subpage')));
        await tester.pumpAndSettle();
        expect(platformBridge.enterCount, 1);

        // Open mobile-network settings subpage from cell pill (this pauses playback).
        await tester.tap(find.byKey(const Key('phone_cell_pill_change')));
        await tester.pumpAndSettle();
        expect(find.text('只在 Wi-Fi 播放'), findsOneWidget);

        // Background while paused on settings subpage -> 10m idle timeout triggers close.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(minutes: 10, seconds: 1));

        expect(session.closeCalls, 1);
        expect(playerPopped, isTrue);

        // Return to foreground -> route pop transitions settle, landing back on caller
        // (neither settings subpage nor player remains), without re-entering landscape.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(find.text('只在 Wi-Fi 播放'), findsNothing);
        expect(find.byKey(const Key('phone_player_page')), findsNothing);
        expect(platformBridge.enterCount, 1);
        expect(platformBridge.exitCount, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.5: native phonePlaybackPermitted flag and underlying autoNext guard enforce permit',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // On Wi-Fi: native play permitted & underlying autoNext guard allows advance.
        expect(systemBridge.nativeWifiOnly, isTrue);
        expect(systemBridge.nativeAllowedOnce, isFalse);
        expect(systemBridge.wouldBlockNativePlay(PhoneNetworkKind.wifi), isFalse);
        expect(systemBridge.autoNextPermitGuard, isNotNull);
        expect(await systemBridge.autoNextPermitGuard!(), isTrue);

        // Switch to cellular under wifiOnly: native play disallowed, session closed,
        // and underlying autoNext guard returns false.
        netMonitor.emit(PhoneNetworkKind.cellular);
        await tester.pump();

        expect(systemBridge.nativeSessionClosed, isTrue);
        expect(systemBridge.wouldBlockNativePlay(PhoneNetworkKind.cellular), isTrue);
        expect(session.closeCalls, 1);
        expect(await systemBridge.autoNextPermitGuard!(), isFalse);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        // Dispose resets native permit state and clears autoNext guard.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(systemBridge.nativeWifiOnly, isFalse);
        expect(systemBridge.nativeSessionClosed, isFalse);
        expect(systemBridge.autoNextPermitGuard, isNull);

        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.5: pending launch permit is bound to itemId, expires after 30s, and clears on playback failure',
      (tester) async {
        final t0 = DateTime(2026, 12, 7, 18, 0, 0);
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();

        // Issued for epA: epB cannot consume it; epA can within 30s (and only once).
        PhoneMobilePlaybackPermit.armPendingLaunchGrant('epA', now: t0);
        expect(
          PhoneMobilePlaybackPermit.takePendingLaunchGrant(
            'epB',
            now: t0.add(const Duration(seconds: 5)),
          ),
          isFalse,
        );
        expect(
          PhoneMobilePlaybackPermit.takePendingLaunchGrant(
            'epA',
            now: t0.add(const Duration(seconds: 29)),
          ),
          isTrue,
        );
        expect(
          PhoneMobilePlaybackPermit.takePendingLaunchGrant(
            'epA',
            now: t0.add(const Duration(seconds: 29)),
          ),
          isFalse,
        );

        // Expired after 30s -> rejected.
        PhoneMobilePlaybackPermit.armPendingLaunchGrant('epA', now: t0);
        expect(
          PhoneMobilePlaybackPermit.takePendingLaunchGrant(
            'epA',
            now: t0.add(const Duration(seconds: 31)),
          ),
          isFalse,
        );

        // Playback failure clears any pending launch grant.
        final services = EmbyViewServices(
          preferences: _FakePreferences(),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();

        PhoneMobilePlaybackPermit.armPendingLaunchGrant('epNext', now: t0);
        session.emit(_playingEpisodeSnapshot(phase: PlaybackPhase.failed));
        await tester.pump();
        expect(
          PhoneMobilePlaybackPermit.takePendingLaunchGrant('epNext', now: t0),
          isFalse,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P2.7: background 10m idle deadline triggers close on resume after OS suspend',
      (tester) async {
        var now = DateTime(2026, 12, 7, 18, 0, 0);
        final services = EmbyViewServices(
          preferences: _FakePreferences(),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        var popped = false;

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_p27_suspend'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      await Navigator.of(innerCtx).push<void>(
                        PageRouteBuilder<void>(
                          pageBuilder: (_, _, _) => PhonePlayerPage(
                            session: session,
                            services: services,
                            platformBridge: _FakePlatformBridge(),
                            platformCoordinator: PhonePlayerPlatformCoordinator(),
                            systemBridge: systemBridge,
                            networkMonitor: netMonitor,
                            clock: () => now,
                          ),
                        ),
                      );
                      popped = true;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_p27_suspend')));
        await tester.pumpAndSettle();

        // Enter background while paused at 18:00:00.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();

        // Simulate OS suspend: wall clock jumps +11m without Dart timer firing,
        // then app resumes -> must immediately close session and exit player.
        now = now.add(const Duration(minutes: 11));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(session.closeCalls, 1);
        expect(popped, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1.5: missed background network switch event still blocks native play, autoNext, and shows ask sheet on resume',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // Enter background while on Wi-Fi, then silently switch to cellular
        // (simulating Android not delivering connectivity_plus broadcast in bg).
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        netMonitor.setSilently(PhoneNetworkKind.cellular);

        // 1. Native play checks live network + (wifiOnly=true, allowedOnce=false) -> BLOCKED!
        expect(systemBridge.wouldBlockNativePlay(PhoneNetworkKind.cellular), isTrue);

        // 2. Underlying autoNext queries live connectivity -> returns false & closes session!
        final allowNext = await systemBridge.autoNextPermitGuard!();
        expect(allowNext, isFalse);
        expect(session.closeCalls, 1);

        // Resume frames -> ask sheet is visibly rendered.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        // Also verify foreground resume live-check on a fresh player where autoNext didn't fire.
        await tester.pumpWidget(const SizedBox.shrink());

        final session2 = _FakePlaybackSession(_playingEpisodeSnapshot());
        final netMonitor2 = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session2,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor2,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        netMonitor2.setSilently(PhoneNetworkKind.cellular);
        expect(session2.closeCalls, 0);

        // Return to foreground -> live check detects cellular -> closes session & shows ask sheet.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await tester.pump();
        expect(session2.closeCalls, 1);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
        netMonitor2.dispose();
      },
    );

    testWidgets(
      'P2: per-page ownership ignores stale late updates and dispose from old player',
      (tester) async {
        final prefs1 = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.original,
          ),
        );
        final prefs2 = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services1 = EmbyViewServices(
          preferences: prefs1,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final services2 = EmbyViewServices(
          preferences: prefs2,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session1 = _FakePlaybackSession(_playingEpisodeSnapshot());
        final session2 = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor1 = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        final netMonitor2 = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        var showFirst = true;
        var showSecond = false;
        late StateSetter setHostState;

        await tester.pumpWidget(
          _wrapLandscape(
            StatefulBuilder(
              builder: (_, setState) {
                setHostState = setState;
                return Stack(
                  children: [
                    if (showFirst)
                      PhonePlayerPage(
                        key: const Key('player_1'),
                        session: session1,
                        services: services1,
                        platformBridge: _FakePlatformBridge(),
                        platformCoordinator: PhonePlayerPlatformCoordinator(),
                        systemBridge: systemBridge,
                        networkMonitor: netMonitor1,
                      ),
                    if (showSecond)
                      PhonePlayerPage(
                        key: const Key('player_2'),
                        session: session2,
                        services: services2,
                        platformBridge: _FakePlatformBridge(),
                        platformCoordinator: PhonePlayerPlatformCoordinator(),
                        systemBridge: systemBridge,
                        networkMonitor: netMonitor2,
                      ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pump();
        final guard1 = systemBridge.autoNextPermitGuard;
        expect(guard1, isNotNull);
        expect(systemBridge.nativeWifiOnly, isFalse);

        // Mount page 2 (wifiOnly=true) while page 1 (original) is still alive.
        setHostState(() => showSecond = true);
        await tester.pump();
        final guard2 = systemBridge.autoNextPermitGuard;
        expect(guard2, isNotNull);
        expect(identical(guard1, guard2), isFalse);
        expect(systemBridge.nativeWifiOnly, isTrue);

        // Stale late update from page 1 (e.g. network callback arriving late)
        // must NOT reclaim ownership or overwrite page 2's wifiOnly=true state.
        netMonitor1.emit(PhoneNetworkKind.cellular);
        await tester.pump();
        expect(systemBridge.nativeWifiOnly, isTrue);
        expect(identical(systemBridge.autoNextPermitGuard, guard2), isTrue);

        // Dispose page 1: must NOT clear page 2's guard or native wifiOnly state.
        setHostState(() => showFirst = false);
        await tester.pump();

        expect(identical(systemBridge.autoNextPermitGuard, guard2), isTrue);
        expect(systemBridge.nativeWifiOnly, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(systemBridge.autoNextPermitGuard, isNull);
        expect(systemBridge.nativeWifiOnly, isFalse);

        systemBridge.dispose();
        netMonitor1.dispose();
        netMonitor2.dispose();
      },
    );

    testWidgets(
      'P2: repeated close while player is exiting is idempotent and keeps caller route alive',
      (tester) async {
        final services = EmbyViewServices(
          preferences: _FakePreferences(),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        var callerPopped = false;

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (rootCtx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_caller_route'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      await Navigator.of(innerCtx).push<void>(
                        PageRouteBuilder<void>(
                          pageBuilder: (callerCtx, _, _) => GestureDetector(
                            key: const Key('caller_detail_page'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.of(callerCtx).push<void>(
                              PageRouteBuilder<void>(
                                pageBuilder: (_, _, _) => PhonePlayerPage(
                                  session: session,
                                  services: services,
                                  platformBridge: _FakePlatformBridge(),
                                  platformCoordinator:
                                      PhonePlayerPlatformCoordinator(),
                                  systemBridge: systemBridge,
                                  networkMonitor: netMonitor,
                                ),
                              ),
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      );
                      callerPopped = true;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_caller_route')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('caller_detail_page')));
        await tester.pumpAndSettle();

        // Trigger back-to-back closes while player is exiting (e.g. PiP dismissed + notification stop).
        systemBridge.emitPipAction('dismissed');
        systemBridge.emitMediaAction('stop');
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('phone_player_page')), findsNothing);
        expect(find.byKey(const Key('caller_detail_page')), findsOneWidget);
        expect(callerPopped, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1-a: background networkBlocked closes session, saves position, shows ask sheet on resume, and playAnyway pops resume target',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        PlayTarget? poppedTarget;

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_p1a_bg_blocked'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      poppedTarget = await Navigator.of(innerCtx).push<PlayTarget>(
                        PageRouteBuilder<PlayTarget>(
                          pageBuilder: (_, _, _) => PhonePlayerPage(
                            session: session,
                            services: services,
                            platformBridge: _FakePlatformBridge(),
                            platformCoordinator: PhonePlayerPlatformCoordinator(),
                            systemBridge: systemBridge,
                            networkMonitor: netMonitor,
                          ),
                        ),
                      );
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_p1a_bg_blocked')));
        await tester.pumpAndSettle();

        // Enter background while playing at 10:00, then native fires networkBlocked.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        netMonitor.setSilently(PhoneNetworkKind.cellular);
        systemBridge.emitMediaAction('networkBlocked');

        // Session must close immediately in background (not merely pause).
        expect(session.closeCalls, 1);

        // Return to foreground -> ask sheet is shown.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        // Tap "这次照样播" -> pops resume PlayTarget at saved position 10:00.
        await tester.tap(find.byKey(const Key('phone_wifi_ask_play_anyway')));
        await tester.pumpAndSettle();
        expect(poppedTarget, isNotNull);
        expect(poppedTarget!.itemId, 'ep1');
        expect(poppedTarget!.startAt, const Duration(minutes: 10));

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets(
      'P1 (R6): paused session receiving networkBlocked in background closes session, saves position, and shows ask sheet on resume',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(
          _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
        );
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
        PlayTarget? poppedTarget;

        await tester.pumpWidget(
          _wrapLandscape(
            Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (innerCtx) => GestureDetector(
                    key: const Key('push_r6_paused_blocked'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      poppedTarget = await Navigator.of(innerCtx).push<PlayTarget>(
                        PageRouteBuilder<PlayTarget>(
                          pageBuilder: (_, _, _) => PhonePlayerPage(
                            session: session,
                            services: services,
                            platformBridge: _FakePlatformBridge(),
                            platformCoordinator: PhonePlayerPlatformCoordinator(),
                            systemBridge: systemBridge,
                            networkMonitor: netMonitor,
                          ),
                        ),
                      );
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('push_r6_paused_blocked')));
        await tester.pumpAndSettle();

        // Enter background while paused at 10:00, then native fires networkBlocked.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        netMonitor.setSilently(PhoneNetworkKind.cellular);
        systemBridge.emitMediaAction('networkBlocked');

        // Session must close immediately in background even though it was paused.
        expect(session.closeCalls, 1);

        // Return to foreground -> ask sheet is shown.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);

        // Tap "这次照样播" -> pops resume PlayTarget at saved position 10:00.
        await tester.tap(find.byKey(const Key('phone_wifi_ask_play_anyway')));
        await tester.pumpAndSettle();
        expect(poppedTarget, isNotNull);
        expect(poppedTarget!.itemId, 'ep1');
        expect(poppedTarget!.startAt, const Duration(minutes: 10));

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );

    testWidgets('W7.4 waiting snapshot survives late subscription and page rebuild', (tester) async {
      final session = _FakePlaybackSession(
        _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
      );
      final systemBridge = _FakeSystemBridge();
      final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.offline);
      Widget page() => _wrapLandscape(PhonePlayerPage(
        session: session,
        services: EmbyViewServices(
          preferences: _FakePreferences(const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          )),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        ),
        platformBridge: _FakePlatformBridge(),
        platformCoordinator: PhonePlayerPlatformCoordinator(),
        systemBridge: systemBridge,
        networkMonitor: netMonitor,
      ));

      // Native was already waiting, and no listener saw that event.
      systemBridge.emitMediaAction('networkWaiting');
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.text('等待网络'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(session.closeCalls, 0);
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.text('等待网络'), findsOneWidget);
      await tester.tap(find.byKey(const Key('phone_player_play_pause')));
      await tester.pump();
      expect(session.pauseCalls, 1);
      expect(session.resumeCalls, 0);
      systemBridge.emitMediaAction('networkWaitingCleared');
      await tester.pump();
      expect(find.text('等待网络'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      systemBridge.dispose();
      netMonitor.dispose();
    });

    testWidgets('W7.4 newer native event wins over delayed snapshot and old sources', (tester) async {
      final session = _FakePlaybackSession(
        _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
      );
      final systemBridge = _FakeSystemBridge()
        ..pendingWaitingRead = Completer<PhoneNetworkWaitingSnapshot?>();
      final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.offline);
      await tester.pumpWidget(_wrapLandscape(PhonePlayerPage(
        session: session,
        services: EmbyViewServices(
          preferences: _FakePreferences(const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          )),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        ),
        platformBridge: _FakePlatformBridge(),
        platformCoordinator: PhonePlayerPlatformCoordinator(),
        systemBridge: systemBridge,
        networkMonitor: netMonitor,
      )));
      await tester.pumpAndSettle();
      systemBridge.emitWaiting((sourceGeneration: 1, sourceToken: 2,
          revision: 3, waiting: false));
      systemBridge.pendingWaitingRead!.complete((sourceGeneration: 1,
          sourceToken: 2, revision: 2, waiting: true));
      await tester.pump();
      expect(find.text('等待网络'), findsNothing);
      // A delayed event from the same source cannot undo the newer clear.
      systemBridge.emitWaiting((sourceGeneration: 1, sourceToken: 2,
          revision: 1, waiting: true));
      await tester.pump();
      expect(find.text('等待网络'), findsNothing);
      systemBridge.emitWaiting((sourceGeneration: 0, sourceToken: 2,
          revision: 4, waiting: true));
      systemBridge.emitWaiting((sourceGeneration: 1, sourceToken: 1,
          revision: 5, waiting: true));
      await tester.pump();
      expect(find.text('等待网络'), findsNothing);
      systemBridge.emitWaiting((sourceGeneration: 1, sourceToken: 3,
          revision: 6, waiting: true));
      await tester.pump();
      expect(find.text('等待网络'), findsOneWidget);
      systemBridge.emitWaiting((sourceGeneration: 1, sourceToken: 2,
          revision: 7, waiting: false));
      await tester.pump();
      expect(find.text('等待网络'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      systemBridge.dispose();
      netMonitor.dispose();
    });

    testWidgets('W7.4 native waiting event controls display, not playback', (tester) async {
      final session = _FakePlaybackSession(
        _playingEpisodeSnapshot(phase: PlaybackPhase.paused),
      );
      final systemBridge = _FakeSystemBridge();
      final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
      await tester.pumpWidget(_wrapLandscape(PhonePlayerPage(
        session: session,
        services: EmbyViewServices(
          preferences: _FakePreferences(const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          )),
          accounts: _FakeAccounts(),
          sessionId: 's1',
        ),
        platformBridge: _FakePlatformBridge(),
        platformCoordinator: PhonePlayerPlatformCoordinator(),
        systemBridge: systemBridge,
        networkMonitor: netMonitor,
      )));
      await tester.pumpAndSettle();
      netMonitor.emit(PhoneNetworkKind.offline);
      await tester.pump();
      final toggle = find.byKey(const Key('phone_player_play_pause'));
      await tester.tap(toggle);
      await tester.pump();
      // The Dart button forwards the play request even offline; only the native
      // event controls feedback. Simulate a backend that declined that request.
      expect(session.resumeCalls, 1);
      expect(find.text('等待网络'), findsNothing);
      session.emit(_playingEpisodeSnapshot(phase: PlaybackPhase.paused));
      systemBridge.emitMediaAction('networkWaiting');
      await tester.pump();
      expect(find.text('等待网络'), findsOneWidget);

      // Network changes must NOT make Dart issue another resume.
      netMonitor.emit(PhoneNetworkKind.wifi);
      await tester.pump();
      expect(session.resumeCalls, 1);
      expect(find.text('等待网络'), findsOneWidget);
      systemBridge.emitMediaAction('networkWaitingCleared');
      await tester.pump();
      expect(find.text('等待网络'), findsNothing);

      // Notification-originated waiting events use the same display; tapping
      // the UI pause button forwards pause and waits for native confirmation.
      systemBridge.emitMediaAction('networkWaiting');
      await tester.pump();
      await tester.tap(toggle);
      await tester.pump();
      expect(session.pauseCalls, 1);
      expect(find.text('等待网络'), findsOneWidget);
      systemBridge.emitMediaAction('networkWaitingCleared');
      await tester.pump();
      expect(find.text('等待网络'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      systemBridge.dispose();
      netMonitor.dispose();
    });

    testWidgets(
      'P2 (R7): brief Wi-Fi -> offline -> Wi-Fi drop keeps session alive without ask sheet',
      (tester) async {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
        expect(
          mobileNetworkPlaybackDecision(
            isCellular: false,
            policy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
          MobileNetworkPlaybackDecision.play,
        );

        final prefs = _FakePreferences(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _FakeAccounts(),
          sessionId: 's1',
        );
        final session = _FakePlaybackSession(_playingEpisodeSnapshot());
        final systemBridge = _FakeSystemBridge();
        final netMonitor = _FakeNetworkMonitor(PhoneNetworkKind.wifi);

        await tester.pumpWidget(
          _wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: _FakePlatformBridge(),
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              systemBridge: systemBridge,
              networkMonitor: netMonitor,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Wi-Fi briefly drops to offline (no cellular) and then recovers to Wi-Fi.
        netMonitor.emit(PhoneNetworkKind.offline);
        await tester.pump();
        expect(session.closeCalls, 0);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsNothing);

        netMonitor.emit(PhoneNetworkKind.wifi);
        await tester.pump();
        expect(session.closeCalls, 0);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsNothing);
        expect(systemBridge.nativeSessionClosed, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        systemBridge.dispose();
        netMonitor.dispose();
      },
    );
  });
}

class _FakeLifecycleQueueService implements QueueService {
  @override
  dynamic get currentItem => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLifecyclePlaybackManager implements PlaybackManager {
  _FakeLifecyclePlaybackManager({
    required this.isPlaying,
    required this.position,
  });

  @override
  final QueueService queueService = _FakeLifecycleQueueService();

  @override
  bool isPlaying;

  @override
  Duration position;

  int playCalls = 0;
  final List<Duration> seekCalls = [];

  @override
  Future<void> play() async {
    playCalls++;
    isPlaying = true;
  }

  @override
  Future<void> seek(Duration pos) async {
    seekCalls.add(pos);
    position = pos;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
