import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart'
    show MobileNetworkPlaybackPolicy;
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/logic/player/chapter_label.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_buttons.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_controls.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_glyphs.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_gestures.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_page.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_subtitles.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_panels.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_system_bridge.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_player_previews.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_preview.dart';

import 'shared_test_helpers.dart';

class _WifiNetwork implements PhoneNetworkMonitor {
  @override
  Future<PhoneNetworkKind> currentNetwork() async => PhoneNetworkKind.wifi;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => const Stream.empty();
}

class _CellularNetwork implements PhoneNetworkMonitor {
  @override
  Future<PhoneNetworkKind> currentNetwork() async => PhoneNetworkKind.cellular;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => const Stream.empty();
}

class _PipBridge extends DefaultPhonePlayerSystemBridge {
  final changes = StreamController<bool>.broadcast(sync: true);

  @override
  Stream<bool> get onPiPChanged => changes.stream;
}

class _FakePlatformBridge extends PhonePlayerPlatformBridge {
  int enterCount = 0;
  int exitCount = 0;
  int resetBrightnessCount = 0;
  double volume = 0.5;
  double initialBrightness = 0.4;
  double brightness = 0.4;
  Duration brightnessDelay = Duration.zero;
  Duration volumeDelay = Duration.zero;
  bool landscape = false;
  bool immersive = false;
  bool wakelock = false;
  bool showSystemUI = true;
  bool? _savedShowSystemUI;
  Completer<void>? pendingEnter;
  Completer<void>? pendingExit;
  final List<double> volumeChanges = [];
  final List<double> brightnessChanges = [];
  final List<String> events = [];

  @override
  Future<void> enterLandscape() async {
    events.add('enter:start');
    enterCount++;
    _savedShowSystemUI ??= showSystemUI;
    showSystemUI = false;
    final gate = pendingEnter;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    landscape = true;
    immersive = true;
    wakelock = true;
    events.add('enter:done');
  }

  @override
  Future<void> exitLandscape() async {
    events.add('exit:start');
    exitCount++;
    final gate = pendingExit;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    landscape = false;
    immersive = false;
    wakelock = false;
    await resetBrightness();
    if (_savedShowSystemUI != null) {
      showSystemUI = _savedShowSystemUI!;
      _savedShowSystemUI = null;
    }
    events.add('exit:done');
  }

  @override
  Future<double> getVolume() async {
    if (volumeDelay != Duration.zero) {
      await Future<void>.delayed(volumeDelay);
    }
    return volume;
  }

  @override
  Future<void> setVolume(double level) async {
    volume = level;
    volumeChanges.add(level);
  }

  @override
  Future<double> getBrightness() async {
    if (brightnessDelay != Duration.zero) {
      await Future<void>.delayed(brightnessDelay);
    }
    return brightness;
  }

  @override
  Future<void> setBrightness(double level) async {
    brightness = level;
    brightnessChanges.add(level);
  }

  @override
  Future<void> resetBrightness() async {
    resetBrightnessCount++;
    brightness = initialBrightness;
  }
}

class _FakeSubtitlePanel implements SubtitlePanel {
  _FakeSubtitlePanel(this._snap);
  SubtitleSnapshot _snap;
  final _ctrl = StreamController<SubtitleSnapshot>.broadcast();

  final List<String?> searchedQueries = [];
  final List<SubtitleCandidate> usedCandidates = [];
  int translateCalls = 0;
  String? lastTranslatedTrackId;
  int startAiCalls = 0;
  int cancelAiCalls = 0;

  List<SubtitleSearchGroup> nextSearchResult = const [];

  @override
  SubtitleSnapshot get snapshot => _snap;

  @override
  Stream<SubtitleSnapshot> get changes => _ctrl.stream;

  void emit(SubtitleSnapshot next) {
    _snap = next;
    _ctrl.add(next);
  }

  @override
  Future<List<SubtitleSearchGroup>> search(String? text) async {
    searchedQueries.add(text);
    return nextSearchResult;
  }

  @override
  Future<void> useCandidate(SubtitleCandidate candidate) async {
    usedCandidates.add(candidate);
  }

  @override
  Future<void> startAi() async => startAiCalls++;

  @override
  Future<void> cancelAi() async => cancelAiCalls++;

  @override
  Future<void> translate(String trackId) async {
    translateCalls++;
    lastTranslatedTrackId = trackId;
  }

  @override
  Future<void> align(String trackId) async {}

  @override
  Future<void> retrySave(String trackId) async {}

  @override
  Future<void> close() async => unawaited(_ctrl.close());
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles(this.panel, {this.supportsLocalAsr = false});
  final _FakeSubtitlePanel panel;

  @override
  final bool supportsLocalAsr;

  @override
  SubtitlePanel bind(PlaybackSession session) => panel;

  @override
  Future<MediaDirectoryVerification> verifyMediaDirectory(
    String itemId, {
    String? mediaSourceId,
  }) async => const MediaDirectoryVerification();

  @override
  Future<SubtitleAvailability> availability(String itemId) async =>
      const SubtitleAvailability();

  @override
  Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) async =>
      throw UnimplementedError();

  @override
  Future<String> queueSeason(SeasonQuote quote) async =>
      throw UnimplementedError();

  @override
  Future<AiUsage> usage() async => const AiUsage(month: '2026-12');

  @override
  Stream<List<SeasonJob>> get jobs => const Stream.empty();

  @override
  Future<void> cancelJob(String jobId, {String? episodeId}) async {}
}

class _FakePlaybackSession implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  _FakePlaybackSession(this._snap);
  PlaybackSnapshot _snap;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast();

  final List<Duration> seekByCalls = [];
  final List<Duration> seekCalls = [];
  final List<String?> selectedSubtitles = [];
  final List<String?> selectedSecondarySubtitles = [];
  final List<String> selectedAudios = [];
  int skipIntroCalls = 0;
  int playNextCalls = 0;
  int dismissCreditsCalls = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;
  int retryOpenCalls = 0;
  final List<({bool enabled, bool hideNative})> learningCaptureCalls = [];

  @override
  PlaybackSnapshot get snapshot => _snap;

  @override
  Stream<PlaybackSnapshot> get changes => _ctrl.stream;

  void emit(PlaybackSnapshot next) {
    _snap = next;
    _ctrl.add(next);
  }

  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> resume() async => resumeCalls++;

  @override
  Future<void> pause() async => pauseCalls++;

  @override
  Future<void> seek(Duration position) async => seekCalls.add(position);

  @override
  Future<void> seekBy(Duration delta) async => seekByCalls.add(delta);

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
  Future<void> setLearningCapture({
    required bool enabled,
    required bool hideNative,
  }) async {
    learningCaptureCalls.add((enabled: enabled, hideNative: hideNative));
  }

  @override
  Future<void> selectAudio(String trackId) async {
    selectedAudios.add(trackId);
    emit(PlaybackSnapshot(
      generation: _snap.generation,
      target: _snap.target,
      item: _snap.item,
      phase: _snap.phase,
      position: _snap.position,
      duration: _snap.duration,
      audioTracks: _snap.audioTracks,
      subtitleTracks: _snap.subtitleTracks,
      selectedAudioId: trackId,
      selectedSubtitleId: _snap.selectedSubtitleId,
      secondarySubtitleId: _snap.secondarySubtitleId,
    ));
  }

  @override
  Future<void> selectSubtitle(String? trackId) async {
    selectedSubtitles.add(trackId);
    emit(PlaybackSnapshot(
      generation: _snap.generation,
      target: _snap.target,
      item: _snap.item,
      phase: _snap.phase,
      position: _snap.position,
      duration: _snap.duration,
      audioTracks: _snap.audioTracks,
      subtitleTracks: _snap.subtitleTracks,
      selectedAudioId: _snap.selectedAudioId,
      selectedSubtitleId: trackId,
      secondarySubtitleId: _snap.secondarySubtitleId,
    ));
  }

  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {
    selectedSecondarySubtitles.add(trackId);
    emit(PlaybackSnapshot(
      generation: _snap.generation,
      target: _snap.target,
      item: _snap.item,
      phase: _snap.phase,
      position: _snap.position,
      duration: _snap.duration,
      audioTracks: _snap.audioTracks,
      subtitleTracks: _snap.subtitleTracks,
      selectedAudioId: _snap.selectedAudioId,
      selectedSubtitleId: _snap.selectedSubtitleId,
      secondarySubtitleId: trackId,
    ));
  }

  @override
  Future<void> setAnime4k(bool enabled) async {}
  @override
  Future<void> setAnime4kComparison(double? split) async {}
  @override
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> skipIntro() async => skipIntroCalls++;
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async => playNextCalls++;
  @override
  Future<void> dismissCreditsPrompt() async => dismissCreditsCalls++;
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override
  Future<void> retryOpen() async => retryOpenCalls++;
  @override
  Future<void> close() async => unawaited(_ctrl.close());
}

PlaybackSnapshot _playingSnapshot({
  int generation = 1,
  String itemId = 'ep1',
  PlaybackPhase phase = PlaybackPhase.playing,
  Duration position = const Duration(minutes: 10),
  Duration duration = const Duration(minutes: 45),
  TimeRange? introRange,
  CreditsPromptState creditsPrompt = CreditsPromptState.hidden,
  MediaCard? nextEpisode,
  String? selectedSubtitleId = 'sub_zh',
  String? secondarySubtitleId,
  String? selectedAudioId = 'aud_en',
  List<ChapterMark>? chapters,
  List<PlaybackTrack>? subtitleTracks,
}) {
  return PlaybackSnapshot(
    generation: generation,
    target: PlayTarget(itemId: itemId, seriesId: 's1', episodeNumber: 1),
    item: MediaCard(
      id: itemId,
      kind: MediaKind.episode,
      title: '重操旧业',
      seriesName: '绝命毒师',
      seriesId: 's1',
      seasonNumber: 3,
      episodeNumber: 5,
    ),
    phase: phase,
    firstFrameLatency: const Duration(milliseconds: 120),
    position: position,
    duration: duration,
    bufferedUntil: position + const Duration(minutes: 2),
    introRange: introRange,
    creditsPrompt: creditsPrompt,
    nextEpisode: nextEpisode,
    selectedAudioId: selectedAudioId,
    selectedSubtitleId: selectedSubtitleId,
    secondarySubtitleId: secondarySubtitleId,
    chapters: chapters ?? const [],
    audioTracks: const [
      PlaybackTrack(
        id: 'aud_en',
        name: 'English',
        language: 'en',
        source: PlaybackTrackSource.embedded,
        format: 'aac',
        layout: '5.1',
      ),
      PlaybackTrack(
        id: 'aud_zh',
        name: '中文',
        language: 'zh',
        source: PlaybackTrackSource.embedded,
        format: 'aac',
        layout: '2.0',
      ),
    ],
    subtitleTracks: subtitleTracks ?? const [
      PlaybackTrack(
        id: 'sub_zh',
        name: '中文',
        language: 'zh',
        source: PlaybackTrackSource.nas,
        format: 'srt',
        supportsSecondarySubtitle: true,
      ),
      PlaybackTrack(
        id: 'sub_en',
        name: 'English',
        language: 'en',
        source: PlaybackTrackSource.embedded,
        format: 'srt',
        supportsSecondarySubtitle: true,
      ),
    ],
  );
}

void main() {
  Widget wrapLandscape(Widget child) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(844, 390)),
        child: SizedBox(width: 844, height: 390, child: child),
      ),
    );
  }

  test('C3.1 & C3.3: phonePlayer 已登记，6 张播放器预览全部为横屏', () {
    expect(embyViewPhoneRegistration.phonePlayer, isNotNull);

    clearPhonePreviewRegistryForTesting();
    registerW31PlayerPreviews();
    const expected = [
      'player/controls',
      'player/seek',
      'player/gesture',
      'player/tracks',
      'player/loading',
      'player/error',
    ];
    for (final key in expected) {
      final parts = key.split('/');
      final entry = lookupPhonePreview(parts[0], parts[1]);
      expect(entry, isNotNull, reason: 'missing $key');
      expect(entry!.landscape, isTrue, reason: '$key must be landscape');
    }
    clearPhonePreviewRegistryForTesting();
  });

  testWidgets('live player keeps back priority when root shell registers again', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final menu = EvMenuChannel.instance;
    var rootBacks = 0;
    final oldRoot = menu.registerHandler((_, _) { rootBacks++; return true; });
    final session = _FakePlaybackSession(_playingSnapshot());
    final coordinator = PhonePlayerPlatformCoordinator();
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(wrapLandscape(Navigator(
      key: navKey,
      onGenerateRoute: (_) => PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const SizedBox.expand(),
      ),
    )));
    navKey.currentState!.push(PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => PhonePlayerPage(
        session: session,
        services: EmbyViewServices(preferences: FakePreferences(), accounts: FakeAccounts()),
        platformBridge: _FakePlatformBridge(),
        platformCoordinator: coordinator,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(PhonePlayerPage), findsOneWidget);
    final newRoot = menu.registerHandler((_, _) { rootBacks++; return true; });
    menu.unregisterHandler(oldRoot);
    addTearDown(() => menu.unregisterHandler(newRoot));

    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(PhonePlayerPage), findsNothing);
    expect(rootBacks, 0);
    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    expect(rootBacks, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await coordinator.idle;
    await session.close();
  });

  testWidgets('C3.2.1 控制层 3 秒无操作自动隐藏，退出时恢复方向与亮度', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(preferences: prefs, accounts: accounts);

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          controlsAutoHideDelay: const Duration(seconds: 3),
        ),
      ),
    );

    expect(bridge.enterCount, 1);
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // Unmount -> restores portrait & brightness
    await tester.pumpWidget(const SizedBox.shrink());
    expect(bridge.exitCount, 1);
    expect(bridge.resetBrightnessCount, 1);

    await session.close();
  });

  testWidgets('C3.2.2 双击左右半屏各 ±10 秒并累加', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(preferences: prefs, accounts: accounts);

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          initialControlsVisible: false,
        ),
      ),
    );

    // Left half double tap twice -> -10s then -20s
    await tester.tapAt(const Offset(180, 195));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(180, 195));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.seekByCalls, [const Duration(seconds: -10)]);
    expect(find.text('10 秒'), findsOneWidget);

    await tester.tapAt(const Offset(180, 195));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(180, 195));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.seekByCalls, [
      const Duration(seconds: -10),
      const Duration(seconds: -10),
    ]);
    expect(find.text('20 秒'), findsOneWidget);

    // Right half double tap -> +10s
    await tester.tapAt(const Offset(660, 195));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(660, 195));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.seekByCalls.last, const Duration(seconds: 10));
    expect(find.text('10 秒'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await session.close();
  });

  testWidgets('锁是同一个：点下原地扣上，再点原地打开', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: FakePreferences(),
            accounts: FakeAccounts(),
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();

    final lock = find.byKey(const Key('phone_player_lock'));
    final unlock = find.byKey(const Key('phone_player_unlock'));
    double closed() => tester
        .widget<PhonePlayerLockGlyph>(find.byType(PhonePlayerLockGlyph))
        .closed
        .value;
    final rect = tester.getRect(lock);
    expect(rect.center.dy, 195, reason: '与播放键同一水平线');
    expect(closed(), 0);

    await tester.tap(lock);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(closed(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(closed(), 1);
    expect(tester.getRect(unlock), rect);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    await tester.tap(unlock);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(closed(), 0);
    expect(tester.getRect(lock), rect);
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('控制栏开着时双击，秒数从快进按钮滑出，不再叠一份箭头', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: FakePreferences(),
            accounts: FakeAccounts(),
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();

    for (var i = 0; i < 2; i++) {
      await tester.tapAt(const Offset(700, 120));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(const Offset(700, 120));
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(session.seekByCalls, hasLength(2));
    expect(find.byKey(const Key('phone_player_gesture_hud')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_double_tap_label')), findsNothing);
    expect(find.text('+20'), findsOneWidget);

    // 停手后都收干净
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byKey(const Key('phone_player_gesture_hud')), findsNothing);
    expect(find.text('+20'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('C3.2.3 锁定后隐藏控制层且手势无效，点解锁恢复', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(preferences: prefs, accounts: accounts);

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
        ),
      ),
    );

    // Tap lock button
    await tester.tap(find.byKey(const Key('phone_player_lock')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);
    expect(find.byKey(const Key('phone_player_unlock')), findsOneWidget);

    // Double tap & horizontal drag while locked -> ignored
    await tester.tapAt(const Offset(660, 195));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(660, 195));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.dragFrom(const Offset(400, 195), const Offset(120, 0));
    await tester.pump();
    expect(session.seekByCalls, isEmpty);
    expect(session.seekCalls, isEmpty);

    // Tap unlock -> controls return
    await tester.tap(find.byKey(const Key('phone_player_unlock')));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await session.close();
  });

  testWidgets('C3.2.4 跳过片头与下一集胶囊按逻辑状态出现并触发操作', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(
        position: const Duration(seconds: 30),
        introRange: const TimeRange(
          start: Duration.zero,
          end: Duration(seconds: 90),
        ),
      ),
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts);

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          initialControlsVisible: false,
        ),
      ),
    );

    expect(find.byKey(const Key('phone_player_skip_intro')), findsOneWidget);
    await tester.tap(find.byKey(const Key('phone_player_skip_intro')));
    await tester.pump();
    expect(session.skipIntroCalls, 1);

    // Transition to credits countdown
    session.emit(
      _playingSnapshot(
        position: const Duration(minutes: 44),
        creditsPrompt: CreditsPromptState.countingDown,
        nextEpisode: const MediaCard(
          id: 'ep2',
          kind: MediaKind.episode,
          title: '下一集',
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('phone_player_skip_intro')), findsNothing);
    expect(find.byKey(const Key('phone_player_next_episode')), findsOneWidget);

    await tester.tap(find.byKey(const Key('phone_player_next_episode')));
    await tester.pump();
    expect(session.playNextCalls, 1);

    await session.close();
  });

  testWidgets('C3.2.5 片尾倒计时归零调 creditsElapsed，旧 creditsRun 不能触发', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final nextEp = const MediaCard(
      id: 'ep2',
      kind: MediaKind.episode,
      title: '第 6 集',
    );
    final session = _FakePlaybackSession(
      _playingSnapshot(
        position: const Duration(minutes: 44),
        creditsPrompt: CreditsPromptState.countingDown,
        nextEpisode: nextEp,
      ),
    );
    final services = EmbyViewServices(preferences: prefs, accounts: accounts);

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          initialControlsVisible: false,
        ),
      ),
    );

    // Advance 3 seconds, then leave credits (advances creditsRun) -> old run must NOT fire
    await tester.pump(const Duration(seconds: 3));
    session.emit(
      _playingSnapshot(
        position: const Duration(minutes: 30),
        creditsPrompt: CreditsPromptState.hidden,
        nextEpisode: nextEp,
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(session.playNextCalls, 0);

    // Re-enter credits countdown -> wait 5s + 500ms grace -> fires playNext once
    session.emit(
      _playingSnapshot(
        position: const Duration(minutes: 44),
        creditsPrompt: CreditsPromptState.countingDown,
        nextEpisode: nextEp,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5200));
    expect(session.playNextCalls, 0); // Still inside 500ms zero grace
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.playNextCalls, 1);

    await session.close();
  });

  testWidgets('C3.2.6 字幕与音轨面板选中行、叠加外语、搜索与 AI 翻译调对应方法', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final subPanel = _FakeSubtitlePanel(
      const SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_zh'),
    );
    subPanel.nextSearchResult = const [
      SubtitleSearchGroup(
        source: SubtitleSource.xunlei,
        candidates: [
          SubtitleCandidate(
            id: 'c1',
            source: SubtitleSource.xunlei,
            name: '绝命毒师.S03E05.chs.srt',
            language: 'zh',
            format: 'srt',
          ),
        ],
      ),
    ];
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(subPanel),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
        ),
      ),
    );

    // Open subtitles popup (separate from audio, no tabs, no local AI generation)
    await tester.tap(find.byKey(const Key('phone_player_cc')));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_subtitle_popup')), findsOneWidget);
    expect(find.byKey(const Key('phone_tracks_tab_audio')), findsNothing);
    expect(find.byKey(const Key('phone_sub_row_ai')), findsNothing);

    // Select English subtitle
    await tester.tap(find.byKey(const Key('phone_sub_row_sub_en')));
    await tester.pump();
    expect(session.selectedSubtitles, ['sub_en']);

    // Turn subtitles off
    await tester.tap(find.byKey(const Key('phone_sub_row_off')));
    await tester.pump();
    expect(session.selectedSubtitles, ['sub_en', null]);

    // Select Chinese subtitle again, then toggle overlay ON
    await tester.tap(find.byKey(const Key('phone_sub_row_sub_zh')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('phone_tracks_overlay_toggle')));
    await tester.pump();
    expect(session.selectedSecondarySubtitles, ['sub_en']);

    // Open subtitle search -> auto searches & tap candidate -> useCandidate
    await tester.tap(find.byKey(const Key('phone_tracks_search_entry')));
    await tester.pumpAndSettle();
    expect(subPanel.searchedQueries, isNotEmpty);
    await tester.tap(find.byKey(const Key('phone_sub_cand_c1')));
    await tester.pump();
    expect(subPanel.usedCandidates.length, 1);

    // Switch directly to separate audio popup via bottom bar button & select audio
    await tester.tap(find.byKey(const Key('phone_player_audio')));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_audio_popup')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_subtitle_popup')), findsNothing);
    await tester.tap(find.byKey(const Key('phone_audio_row_aud_zh')));
    await tester.pump();
    expect(session.selectedAudios, ['aud_zh']);

    await session.close();
  });

  testWidgets('开叠加时字幕层只渲染一组两行，且主字幕字号大于副字幕、原生字幕已关闭', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final subPanel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        secondaryTrackId: 'sub_en',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(minutes: 9),
            end: Duration(minutes: 11),
            text: '你确定要这么做吗？',
          ),
        ],
        secondaryCues: [
          SubtitleCue(
            id: 'c2',
            start: Duration(minutes: 9),
            end: Duration(minutes: 11),
            text: 'Are you sure you want to do this?',
          ),
        ],
      ),
    );
    final session = _FakePlaybackSession(
      _playingSnapshot(
        selectedSubtitleId: 'sub_zh',
        secondarySubtitleId: 'sub_en',
      ),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(subPanel),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          initialControlsVisible: false,
        ),
      ),
    );
    await tester.pump();

    // Only one subtitle group: one primary line + one secondary line.
    expect(find.byKey(const Key('phone_player_subtitles')), findsOneWidget);
    expect(
      find.byKey(const Key('phone_player_subtitle_primary')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('phone_player_subtitle_secondary')),
      findsOneWidget,
    );
    expect(find.text('你确定要这么做吗？'), findsOneWidget);
    expect(find.text('Are you sure you want to do this?'), findsOneWidget);

    final primaryWidget = tester.widget<Text>(
      find.byKey(const Key('phone_player_subtitle_primary')),
    );
    final secondaryWidget = tester.widget<Text>(
      find.byKey(const Key('phone_player_subtitle_secondary')),
    );
    expect(primaryWidget.style!.fontSize!, greaterThanOrEqualTo(20));
    expect(secondaryWidget.style!.fontSize!, greaterThanOrEqualTo(18));
    expect(
      primaryWidget.style!.fontSize!,
      greaterThan(secondaryWidget.style!.fontSize!),
    );
    expect(
      session.learningCaptureCalls.any((c) => c.enabled && c.hideNative),
      isTrue,
    );

    // A mislabeled ASS track can repeat the same English sentence as the
    // selected English track. Keep only the primary text.
    subPanel.emit(const SubtitleSnapshot(
      generation: 1,
      selectedTrackId: 'sub_zh',
      secondaryTrackId: 'sub_en',
      cues: [
        SubtitleCue(id: 'ass', start: Duration(minutes: 9),
            end: Duration(minutes: 11), text: r'{\an8}Hello\Nthere.'),
      ],
      secondaryCues: [
        SubtitleCue(id: 'en', start: Duration(minutes: 9),
            end: Duration(minutes: 11), text: 'Hello there.'),
      ],
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.byKey(const Key('phone_player_subtitle_primary')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_subtitle_secondary')), findsNothing);

    await session.close();
  });

  testWidgets('样式字幕由原生层显示，换回普通字幕才由界面接管', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const tracks = [
      PlaybackTrack(
        id: 'ass',
        name: '中文 默认 ASS',
        source: PlaybackTrackSource.embedded,
        format: 'ass',
      ),
      PlaybackTrack(
        id: 'srt',
        name: '中文',
        source: PlaybackTrackSource.embedded,
        format: 'subrip',
      ),
    ];
    final session = _FakePlaybackSession(
      _playingSnapshot(selectedSubtitleId: 'ass', subtitleTracks: tracks),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: FakePreferences(),
            accounts: FakeAccounts(),
          ),
          platformBridge: _FakePlatformBridge(),
          initialControlsVisible: false,
        ),
      ),
    );
    await tester.pump();
    expect(session.learningCaptureCalls.any((c) => c.hideNative), isFalse);

    session.emit(
      _playingSnapshot(selectedSubtitleId: 'srt', subtitleTracks: tracks),
    );
    await tester.pump();
    expect(session.learningCaptureCalls.last, (
      enabled: true,
      hideNative: true,
    ));

    session.emit(
      _playingSnapshot(selectedSubtitleId: 'ass', subtitleTracks: tracks),
    );
    await tester.pump();
    expect(session.learningCaptureCalls.last, (
      enabled: false,
      hideNative: false,
    ));
    await session.close();
  });

  test('字幕语言名统一为「…语」', () {
    expect(formatChineseSubtitleLanguage('English'), '英语');
    expect(formatChineseSubtitleLanguage('en'), '英语');
    expect(formatChineseSubtitleLanguage('英文'), '英语');
    expect(formatChineseSubtitleLanguage('日文'), '日语');
    expect(formatChineseSubtitleLanguage('Japanese'), '日语');
    expect(formatChineseSubtitleLanguage('韩文'), '韩语');
    expect(formatChineseSubtitleLanguage('Hungarian'), '匈牙利语');
    expect(formatChineseSubtitleLanguage('简体中文'), '简体中文');
  });

  testWidgets('字幕弹层删去本机 AI 生成入口，叠加行统一用「…语」', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final subPanel = _FakeSubtitlePanel(
      const SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_zh'),
    );
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(subPanel),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('phone_player_cc')));
    await tester.pump();

    expect(find.byKey(const Key('phone_sub_row_ai')), findsNothing);
    expect(find.text('由英语翻译'), findsNothing);
    expect(find.text('叠加 英语'), findsOneWidget);

    await session.close();
  });

  testWidgets('W1.4 统一底栏、暂停留片名与锁、无信息卡、学习侧面板收起控制栏', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(
        phase: PlaybackPhase.paused,
        nextEpisode: const MediaCard(
          id: 'ep_6',
          kind: MediaKind.episode,
          title: '下一集',
          seriesId: 's1',
          seasonNumber: 3,
          episodeNumber: 6,
        ),
      ),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
        ),
      ),
    );

    // Paused: title, lock, center controls, unified bottom bar buttons present;
    // no ⓘ, no volume, no fullscreen, no Anime4K.
    expect(find.text('绝命毒师'), findsOneWidget);
    expect(find.byKey(const Key('phone_player_lock')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_center_controls')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_next_episode_bar')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_episodes')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_people')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_learning')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_speed')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_cc')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_audio')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_pip')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_btn_information')), findsNothing);
    expect(find.byKey(const Key('phone_player_btn_volume')), findsNothing);
    expect(find.byKey(const Key('phone_player_btn_fullscreen')), findsNothing);
    expect(find.byKey(const Key('phone_player_btn_anime4k')), findsNothing);

    // Open episodes drawer -> center controls hide, drawer appears
    await tester.tap(find.byKey(const Key('phone_player_episodes')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_episodes_drawer')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_center_controls')), findsNothing);

    // Open 20rem learning side panel -> control bar hides
    await tester.tap(find.byKey(const Key('phone_player_learning')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_learning_panel')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);
    final panelBox = tester.getSize(
      find.byKey(const Key('phone_player_learning_panel')),
    );
    expect(panelBox.width, 320);

    await session.close();
  });

  testWidgets('单击画面隐藏/显示控制层不会误触发 seekTo(0)', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(position: const Duration(minutes: 9, seconds: 31)),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
        ),
      ),
    );

    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    await tester.tapAt(const Offset(200, 120));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const Key('phone_player_controls')), findsNothing);
    expect(session.seekCalls, isEmpty);

    await session.close();
  });

  testWidgets('进度条真实拖动松手前 0 次 seek、松手后 1 次到最后位置；单击松手后 1 次', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(
        position: const Duration(minutes: 5),
        duration: const Duration(minutes: 40),
      ),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    final barRect = tester.getRect(
      find.byKey(const Key('phone_player_progress_bar')),
    );

    // 1. 真实拖动进度条：从 20% 拖到 60%，再拖到 75%，松手前 0 次 seek
    final startPt = Offset(barRect.left + barRect.width * 0.20, barRect.center.dy);
    final midPt = Offset(barRect.left + barRect.width * 0.60, barRect.center.dy);
    final endPt = Offset(barRect.left + barRect.width * 0.75, barRect.center.dy);

    final drag = await tester.startGesture(startPt);
    await tester.pump();
    expect(session.seekCalls, isEmpty);

    await drag.moveTo(midPt);
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);
    expect(session.seekCalls, isEmpty);
    // 拖动时进度条留在原位，不换地方重画
    expect(
      tester.getRect(
        find.descendant(
          of: find.byKey(const Key('phone_player_seek_overlay')),
          matching: find.byKey(const Key('phone_player_progress_bar')),
        ),
      ),
      barRect,
    );

    await drag.moveTo(endPt);
    await tester.pump();
    expect(session.seekCalls, isEmpty);

    await drag.up();
    await tester.pump();
    expect(session.seekCalls, hasLength(1));
    // 75% of 40 min = 30 min (1800s)
    expect(
      (session.seekCalls.single.inSeconds - 1800).abs(),
      lessThanOrEqualTo(5),
    );

    // 2. 单击进度条 50% 位置：按下时不 seek，抬起后恰好 1 次到 20 min (1200s)
    session.seekCalls.clear();
    final tapPt = Offset(barRect.left + barRect.width * 0.50, barRect.center.dy);
    final tap = await tester.startGesture(tapPt);
    await tester.pump();
    expect(session.seekCalls, isEmpty);
    await tap.up();
    await tester.pump();
    expect(session.seekCalls, hasLength(1));
    expect(
      (session.seekCalls.single.inSeconds - 1200).abs(),
      lessThanOrEqualTo(5),
    );

    await session.close();
  });

  testWidgets('拖动进度条期间进入缓冲不中断手势，松手后拖动层消失、缓冲层正常显示且 seek 1 次', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(
        position: const Duration(minutes: 5),
        duration: const Duration(minutes: 40),
      ),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    final barRect = tester.getRect(
      find.byKey(const Key('phone_player_progress_bar')),
    );
    final startPt = Offset(barRect.left + barRect.width * 0.20, barRect.center.dy);
    final midPt = Offset(barRect.left + barRect.width * 0.55, barRect.center.dy);
    final endPt = Offset(barRect.left + barRect.width * 0.70, barRect.center.dy);

    final drag = await tester.startGesture(startPt);
    await tester.pump();
    await drag.moveTo(midPt);
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);
    expect(session.seekCalls, isEmpty);

    // 拖动中途切入 buffering：控制层保持挂载以承接后续手势，拖动层继续跟手、缓冲层暂不遮挡
    session.emit(
      _playingSnapshot(
        phase: PlaybackPhase.buffering,
        position: const Duration(minutes: 5),
        duration: const Duration(minutes: 40),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('phone_player_controls_slot')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_loading')), findsNothing);

    await drag.moveTo(endPt);
    await tester.pump();
    expect(session.seekCalls, isEmpty);

    // 松手：按最后目标 seek 1 次，拖动大字层消失，若仍在缓冲则缓冲层正常显示
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);
    expect(find.byKey(const Key('phone_player_loading')), findsOneWidget);
    expect(session.seekCalls, hasLength(1));
    // 70% of 40 min = 28 min (1680s)
    expect(
      (session.seekCalls.single.inSeconds - 1680).abs(),
      lessThanOrEqualTo(5),
    );

    await session.close();
  });

  testWidgets('画面横拖松手前 0 次 seek、松手后恰好 1 次且目标正确', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(
        position: const Duration(minutes: 10),
        duration: const Duration(minutes: 40),
      ),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    final gesture = await tester.startGesture(const Offset(200, 180));
    await tester.pump();
    expect(session.seekCalls, isEmpty);

    // 先跨过 touch slop 进入横拖，再右拖 422 像素（满宽 844 对应 180 秒 → +90 秒 → 11:30 = 690s）
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);
    expect(session.seekCalls, isEmpty);

    await gesture.moveBy(const Offset(211, 0));
    await tester.pump();
    expect(session.seekCalls, isEmpty);

    await gesture.moveBy(const Offset(211, 0));
    await tester.pump();
    expect(session.seekCalls, isEmpty);

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(session.seekCalls, hasLength(1));
    expect(
      (session.seekCalls.single.inSeconds - 690).abs(),
      lessThanOrEqualTo(5),
    );

    await session.close();
  });

  testWidgets('平台状态串行与按页持有：快速返回、换集两种顺序、亮度与音量系统 UI 收尾', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    // ① 快速返回：enter 还没完成就 dispose → 最终竖屏、系统栏恢复、wakelock 关、showSystemUI 恢复
    {
      final coordinator = PhonePlayerPlatformCoordinator();
      final bridge = _FakePlatformBridge()..pendingEnter = Completer<void>();
      final session = _FakePlaybackSession(_playingSnapshot());

      await tester.pumpWidget(
        wrapLandscape(
          PhonePlayerPage(
            session: session,
            services: services,
            platformBridge: bridge,
            platformCoordinator: coordinator,
          ),
        ),
      );
      await tester.pump();
      expect(bridge.events, ['enter:start']);
      expect(bridge.showSystemUI, isFalse);

      // 趁 enter 尚未完成立刻卸载（快速返回）
      await tester.pumpWidget(const SizedBox.shrink());
      expect(bridge.exitCount, 0);

      // 放行 enter，exit 应自动串行跟上
      bridge.pendingEnter!.complete();
      await coordinator.idle;

      expect(bridge.events, [
        'enter:start',
        'enter:done',
        'exit:start',
        'exit:done',
      ]);
      expect(bridge.landscape, isFalse);
      expect(bridge.immersive, isFalse);
      expect(bridge.wakelock, isFalse);
      expect(bridge.showSystemUI, isTrue);
      await session.close();
    }

    // ② 换集顺序 A（新页面先进入、旧页面后释放）+ ③ 亮度只在最后释放时还原、音量不还原
    {
      final coordinator = PhonePlayerPlatformCoordinator();
      final bridge = _FakePlatformBridge()
        ..initialBrightness = 0.35
        ..brightness = 0.35
        ..volume = 0.4;
      final s1 = _FakePlaybackSession(_playingSnapshot());
      final s2 = _FakePlaybackSession(_playingSnapshot());

      final holderA = Object();
      final holderB = Object();

      await coordinator.acquire(holderA, bridge);
      await bridge.setBrightness(0.85);
      await bridge.setVolume(0.75);
      expect(bridge.landscape, isTrue);
      expect(bridge.immersive, isTrue);
      expect(bridge.wakelock, isTrue);
      expect(bridge.showSystemUI, isFalse);

      // 新页 B 先进入，旧页 A 后释放 → 不得退出横屏、不得还原亮度
      await coordinator.acquire(holderB, bridge);
      await coordinator.release(holderA, bridge);
      await coordinator.idle;

      expect(bridge.exitCount, 0);
      expect(bridge.landscape, isTrue);
      expect(bridge.immersive, isTrue);
      expect(bridge.wakelock, isTrue);
      expect(bridge.brightness, closeTo(0.85, 0.001));
      expect(bridge.showSystemUI, isFalse);

      // 最后持有者 B 释放 → 还原竖屏、系统栏、wakelock、亮度、showSystemUI（不还原音量数值）
      await coordinator.release(holderB, bridge);
      await coordinator.idle;

      expect(bridge.exitCount, 1);
      expect(bridge.landscape, isFalse);
      expect(bridge.immersive, isFalse);
      expect(bridge.wakelock, isFalse);
      expect(bridge.brightness, closeTo(0.35, 0.001));
      expect(bridge.showSystemUI, isTrue);
      expect(bridge.volume, closeTo(0.75, 0.001));

      await s1.close();
      await s2.close();
    }

    // ② 换集顺序 B（旧页面先释放且异步退出中、新页面随后进入）→ 最终横屏、沉浸式、wakelock 开
    {
      final coordinator = PhonePlayerPlatformCoordinator();
      final bridge = _FakePlatformBridge();
      final holderA = Object();
      final holderB = Object();

      await coordinator.acquire(holderA, bridge);
      bridge.pendingExit = Completer<void>();

      final releaseFuture = coordinator.release(holderA, bridge);
      await tester.pump();
      expect(bridge.events.last, 'exit:start');

      // 旧页正在退出时新页 B 进入
      final acquireFuture = coordinator.acquire(holderB, bridge);
      bridge.pendingExit!.complete();
      await Future.wait([releaseFuture, acquireFuture]);
      await coordinator.idle;

      expect(bridge.landscape, isTrue);
      expect(bridge.immersive, isTrue);
      expect(bridge.wakelock, isTrue);
      expect(bridge.showSystemUI, isFalse);
    }
  });

  testWidgets('锁定后在左右两侧纵向拖动不改亮度和音量', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge()
      ..volume = 0.5
      ..brightness = 0.5;
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    // 点锁屏
    await tester.tap(find.byKey(const Key('phone_player_lock')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 左侧上下拖（亮度区）
    await tester.dragFrom(const Offset(180, 260), const Offset(0, -140));
    await tester.pump();
    // 右侧上下拖（音量区）
    await tester.dragFrom(const Offset(660, 260), const Offset(0, -140));
    await tester.pump(const Duration(milliseconds: 500));

    expect(bridge.brightnessChanges, isEmpty);
    expect(bridge.volumeChanges, isEmpty);
    expect(bridge.brightness, 0.5);
    expect(bridge.volume, 0.5);

    await session.close();
  });

  testWidgets('播放中每 250ms 持续推进度事件 4 秒，控制层 3 秒后仍自动隐藏', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
          controlsAutoHideDelay: const Duration(seconds: 3),
        ),
      ),
    );

    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    // 连续 4 秒，每 250ms 推送一次进度更新（共 16 次）
    for (var i = 1; i <= 16; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      session.emit(
        _playingSnapshot(
          position: Duration(minutes: 10, milliseconds: i * 250),
        ),
      );
      await tester.pump();
      if (i == 11) {
        // 2.75s 仍可见
        expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);
      }
      if (i == 13) {
        // 3.25s 已自动隐藏
        expect(find.byKey(const Key('phone_player_controls')), findsNothing);
      }
    }

    expect(find.byKey(const Key('phone_player_controls')), findsNothing);
    await session.close();
  });

  testWidgets('拖动中推送新的媒体条目后松手，0 次 seek 且拖动层消失', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot(itemId: 'ep1'));
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    final bar = find.byKey(const Key('phone_player_progress_bar'));
    final start = tester.getCenter(bar);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);

    // 换集时新媒体条目先于 generation 到达（generation 仍为 1，itemId 变为 ep2）
    session.emit(_playingSnapshot(generation: 1, itemId: 'ep2'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);

    // 松手后旧手势回调作废，0 次 seek
    await gesture.up();
    await tester.pump();
    expect(session.seekCalls, isEmpty);
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('拖动中另一根手指点画面再松手，控制层未卸载且 seek 正好 1 次', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    final bar = find.byKey(const Key('phone_player_progress_bar'));
    final start = tester.getCenter(bar);
    final finger1 = await tester.startGesture(start, pointer: 1);
    await finger1.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);

    // 第二根手指点画面：不得切换隐藏/卸载控制层
    final finger2 = await tester.startGesture(const Offset(422, 160), pointer: 2);
    await finger2.up();
    await tester.pump();
    expect(find.byKey(const Key('phone_player_controls_slot')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);

    // 第一根手指松手：正好 seek 1 次
    await finger1.up();
    await tester.pump();
    expect(session.seekCalls.length, 1);
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);
    expect(find.byKey(const Key('phone_player_controls_slot')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('拖动中锁定再松手，0 次 seek 且拖动层消失', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    final bar = find.byKey(const Key('phone_player_progress_bar'));
    final start = tester.getCenter(bar);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);

    // 拖动中触发锁定：统一走 _cancelScrub()，不 seek，控制层卸载触发的 cancel 也被作废
    tester
        .widget<PhonePlayerLock>(find.byType(PhonePlayerLock))
        .onChanged!(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);
    expect(find.byKey(const Key('phone_player_controls_slot')), findsNothing);

    await gesture.up();
    await tester.pump();
    expect(session.seekCalls, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('画面横拖期间时长变成 0 再松手，拖动层消失且 0 次 seek', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
          initialControlsVisible: false,
        ),
      ),
    );

    // 画面横拖开始
    final gesture = await tester.startGesture(const Offset(300, 180));
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);

    // 拖动中时长变为 0（未知）
    session.emit(_playingSnapshot(duration: Duration.zero));
    await tester.pump();
    await tester.pump();

    // 松手 -> 走 onScrubCancel -> 拖动层消失、0 次 seek
    await gesture.up();
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);
    expect(session.seekCalls, isEmpty);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('先开始纵向滑调亮度，再拖进度条，纵向手势被取消不再改亮度', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    // 手指 1 先在左侧开始纵向滑调亮度（超过 slop 再移动触发 update）
    final vertical = await tester.startGesture(const Offset(180, 220), pointer: 1);
    await vertical.moveBy(const Offset(0, -30));
    await vertical.moveBy(const Offset(0, -60));
    await tester.pump();
    final countBeforeScrub = bridge.brightnessChanges.length;
    expect(countBeforeScrub, greaterThan(0));

    // 手指 2 开始拖进度条
    final bar = find.byKey(const Key('phone_player_progress_bar'));
    final barStart = tester.getCenter(bar);
    final scrub = await tester.startGesture(barStart, pointer: 2);
    await scrub.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_seek_overlay')), findsOneWidget);

    // 手指 1 继续纵向移动 -> 纵向手势已被取消，亮度不再变化
    await vertical.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(bridge.brightnessChanges.length, countBeforeScrub);

    await vertical.up();
    await scrub.up();
    await tester.pump(const Duration(milliseconds: 700));
    expect(session.seekCalls.length, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W1.6 有下一集时正中控制区显示 ⏭ 且点击触发切集，让位规则与三键一致', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(
        phase: PlaybackPhase.paused,
        nextEpisode: const MediaCard(
          id: 'ep_6',
          kind: MediaKind.episode,
          title: '下一集',
          seriesId: 's1',
          seasonNumber: 3,
          episodeNumber: 6,
        ),
      ),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    final playFinder = find.byKey(const Key('phone_player_play_pause'));
    final fwdFinder = find.byKey(const Key('phone_player_fwd10'));
    final centerNextFinder = find.byKey(const Key('phone_player_center_next_episode'));
    final barNextFinder = find.byKey(const Key('phone_player_next_episode_bar'));

    expect(find.byKey(const Key('phone_player_center_controls')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_back10')), findsOneWidget);
    expect(playFinder, findsOneWidget);
    expect(fwdFinder, findsOneWidget);
    // 统筹定稿：中间只放 -10 / ▶ / +10，⏭ 只放底栏最左
    expect(centerNextFinder, findsNothing);
    expect(barNextFinder, findsOneWidget);

    // 点击底栏 ⏭ 触发切集回调
    await tester.tap(barNextFinder);
    await tester.pump();
    expect(session.playNextCalls, 1);

    // 锁定时与控制栏一起让开
    await tester.tap(find.byKey(const Key('phone_player_lock')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_center_controls')), findsNothing);
    expect(barNextFinder, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W1.6 无下一集（最后一集与电影）时两处都不显示 ⏭；合集有下一部时底栏显示 ⏭ 且正中不显示', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(
      _playingSnapshot(phase: PlaybackPhase.paused, nextEpisode: null),
    );
    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
        ),
      ),
    );

    // 最后一集：三键在，正中与底栏 ⏭ 都不出现
    expect(find.byKey(const Key('phone_player_back10')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_play_pause')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_fwd10')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_center_next_episode')), findsNothing);
    expect(find.byKey(const Key('phone_player_next_episode_bar')), findsNothing);

    // 无下一部的电影：两处都不出现
    session.emit(
      const PlaybackSnapshot(
        generation: 2,
        target: PlayTarget(itemId: 'mov_1'),
        item: MediaCard(
          id: 'mov_1',
          kind: MediaKind.movie,
          title: '盗梦空间',
        ),
        phase: PlaybackPhase.paused,
        firstFrameLatency: Duration(milliseconds: 120),
        position: Duration(minutes: 10),
        duration: Duration(minutes: 148),
        bufferedUntil: Duration(minutes: 12),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('phone_player_center_next_episode')), findsNothing);
    expect(find.byKey(const Key('phone_player_next_episode_bar')), findsNothing);

    // 合集按顺序有下一部（MediaKind.movie + nextEpisode != null）：底栏显示 ⏭，正中不显示
    session.emit(
      const PlaybackSnapshot(
        generation: 3,
        target: PlayTarget(itemId: 'mov_hp1'),
        item: MediaCard(
          id: 'mov_hp1',
          kind: MediaKind.movie,
          title: '哈利·波特与魔法石',
        ),
        nextEpisode: MediaCard(
          id: 'mov_hp2',
          kind: MediaKind.movie,
          title: '哈利·波特与密室',
        ),
        phase: PlaybackPhase.paused,
        firstFrameLatency: Duration(milliseconds: 120),
        position: Duration(minutes: 10),
        duration: Duration(minutes: 152),
        bufferedUntil: Duration(minutes: 12),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('phone_player_center_next_episode')), findsNothing);
    expect(find.byKey(const Key('phone_player_next_episode_bar')), findsOneWidget);
    await tester.tap(find.byKey(const Key('phone_player_next_episode_bar')));
    await tester.pump();
    expect(session.playNextCalls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2 单击空白区下一帧（0ms 等待）立即开始呼出控件，双击窗口内仍可快进且撤回显隐', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coordinator = PhonePlayerPlatformCoordinator();
    final prefs = FakePreferences();
    final accounts = FakeAccounts();
    final bridge = _FakePlatformBridge();
    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(preferences: prefs, accounts: accounts);

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: bridge,
          platformCoordinator: coordinator,
          initialControlsVisible: false,
        ),
      ),
    );
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 单击抬起后仅 pump 1 帧（无需等待 300ms kDoubleTapTimeout），控件立即开始入场
    await tester.tapAt(const Offset(180, 195));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    // 等待超过双击窗口（260ms）后再次单击隐藏
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(180, 195));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 双击右半屏（50ms 间隔）：第 2 下撤回第 1 下的控件切换并触发 +10 秒快进
    await tester.tapAt(const Offset(660, 195));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(660, 195));
    await tester.pump(const Duration(milliseconds: 250));
    expect(session.seekByCalls, [const Duration(seconds: 10)]);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.6 控件无圆底毛玻璃、弹层实底无毛玻璃，播中缓冲没有卡片底', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. 毛玻璃默认开启（glassBlur: true）
    final prefsOn = FakePreferences();
    expect(prefsOn.current.glassBlur, isTrue);
    final sessionOn = _FakePlaybackSession(
      _playingSnapshot(phase: PlaybackPhase.buffering),
    );
    final servicesOn = EmbyViewServices(
      preferences: prefsOn,
      accounts: FakeAccounts(),
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: sessionOn,
          services: servicesOn,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();

    // W4.6: 中心播放键、快退/快进、返回、锁定只用白色图标，不带圆底毛玻璃
    for (final key in const [
      Key('phone_player_play_pause'),
      Key('phone_player_back10'),
      Key('phone_player_fwd10'),
      Key('phone_player_back'),
      Key('phone_player_lock'),
    ]) {
      final finder = find.byKey(key);
      expect(finder, findsOneWidget);
      expect(
        find.descendant(of: finder, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      final size = tester.getSize(finder);
      expect(size.width, greaterThanOrEqualTo(48.0));
      expect(size.height, greaterThanOrEqualTo(48.0));
    }

    // 播中缓冲只有转圈和文字，没有卡片底
    await tester.pump(const Duration(milliseconds: 500));
    final loadingCard = find.byKey(const Key('phone_player_loading'));
    expect(loadingCard, findsOneWidget);
    expect(
      find.descendant(of: loadingCard, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: loadingCard,
        matching: find.byType(PhonePlayerSpinner),
      ),
      findsOneWidget,
    );

    // 打开字幕弹层 -> W4.6 保留实底面板（无 BackdropFilter）
    await tester.tap(find.byKey(const Key('phone_player_cc')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('phone_player_subtitle_popup')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('phone_player_subtitle_popup')),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await sessionOn.close();

    // 2. 关闭毛玻璃（glassBlur: false）-> 零 BackdropFilter，使用高不透明实底
    final prefsOff = FakePreferences();
    await prefsOff.update(prefsOff.current.copyWith(glassBlur: false));
    final sessionOff = _FakePlaybackSession(
      _playingSnapshot(phase: PlaybackPhase.buffering),
    );
    final servicesOff = EmbyViewServices(
      preferences: prefsOff,
      accounts: FakeAccounts(),
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: sessionOff,
          services: servicesOff,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('phone_player_cc')));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('phone_player_subtitle_popup')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await sessionOff.close();
  });

  testWidgets('W4.2-R1 A.1 控件隐藏时 100ms 间隔双击控件位置不误触暂停/锁屏/进度条，窗口过后控件可点', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          initialControlsVisible: false,
        ),
      ),
    );

    // 1) (435, 180) 中央播放键位置 -> 快进 +10s，不暂停，控件保持隐藏
    await tester.tapAt(const Offset(435, 180));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(435, 180));
    await tester.pump(const Duration(milliseconds: 20));
    expect(session.seekByCalls, [const Duration(seconds: 10)]);
    expect(session.pauseCalls, 0);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 2) (40, 195) 左侧锁屏键位置 -> 快退 -10s，不锁屏，控件保持隐藏
    await tester.tapAt(const Offset(40, 195));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(40, 195));
    await tester.pump(const Duration(milliseconds: 20));
    expect(session.seekByCalls.last, const Duration(seconds: -10));
    expect(find.byKey(const Key('phone_player_unlock')), findsNothing);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 3) (700, 325) 进度条位置 -> 快进 +10s，不 seekTo，控件保持隐藏
    await tester.tapAt(const Offset(700, 325));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(700, 325));
    await tester.pump(const Duration(milliseconds: 20));
    expect(session.seekByCalls.last, const Duration(seconds: 10));
    expect(session.seekCalls, isEmpty);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 4) 单击呼出并在 260ms 窗口过后点击中央播放键 -> 正常暂停
    await tester.tapAt(const Offset(200, 195));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 280));
    await tester.tap(find.byKey(const Key('phone_player_play_pause')));
    await tester.pump();
    expect(session.pauseCalls, 1);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R1 A.2 锁屏后双击 (40,195) 不误解锁，双击空白区不重置解锁提示计时', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );

    // 锁屏后等 2.9s 让解锁钮消失
    await tester.tap(find.byKey(const Key('phone_player_lock')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2900));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_unlock')), findsNothing);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 间隔 100ms 双击 (40, 195)：不解锁，保持锁定
    await tester.tapAt(const Offset(40, 195));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(40, 195));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 单击呼出解锁提示，1.5s 后间隔 100ms 双击空白区 (400, 200)：不重置 2.5s 计时
    await tester.tapAt(const Offset(400, 200));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_unlock')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.tapAt(const Offset(400, 200));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(400, 200));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_unlock')), findsOneWidget);
    // 再过 1.0s（总计 2.6s > 原定 2.5s），解锁提示按原计时消失
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_unlock')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R1 A.3 播中缓冲时显示控件，双语字幕位于进度条之上不重叠', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final subPanel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_zh',
        secondaryTrackId: 'sub_en',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(minutes: 9),
            end: Duration(minutes: 11),
            text: '中文主字幕测试',
          ),
        ],
        secondaryCues: [
          SubtitleCue(
            id: 'c2',
            start: Duration(minutes: 9),
            end: Duration(minutes: 11),
            text: 'English secondary subtitle',
          ),
        ],
      ),
    );
    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'ep_1'),
        item: MediaCard(
          id: 'ep_1',
          kind: MediaKind.episode,
          title: '绝命毒师',
          seasonNumber: 3,
          episodeNumber: 5,
        ),
        phase: PlaybackPhase.buffering,
        firstFrameLatency: Duration(milliseconds: 120),
        position: Duration(minutes: 10),
        duration: Duration(minutes: 45),
        bufferedUntil: Duration(minutes: 12),
        selectedSubtitleId: 'sub_zh',
        secondarySubtitleId: 'sub_en',
        subtitleOverlayId: 'sub_en',
      ),
    );
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
      subtitles: _FakeSubtitles(subPanel),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();

    final barTop =
        tester.getTopLeft(find.byKey(const Key('phone_player_progress_bar'))).dy;
    for (final line in ['中文主字幕测试', 'English secondary subtitle']) {
      expect(tester.getBottomLeft(find.text(line)).dy, lessThanOrEqualTo(barTop));
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('画面出来后不再盖等待卡片；真卡住半秒才提示，且不和播放按钮叠在一起', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    PlaybackSnapshot snap(
      PlaybackPhase phase, {
      bool picture = true,
      int generation = 1,
    }) =>
        PlaybackSnapshot(
          generation: generation,
          target: const PlayTarget(itemId: 'm_1'),
          phase: phase,
          firstFrameLatency: picture ? const Duration(seconds: 1) : null,
          position: const Duration(minutes: 3),
          duration: const Duration(minutes: 45),
        );
    final session = _FakePlaybackSession(
      snap(PlaybackPhase.opening, picture: false),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: FakePreferences(),
            accounts: FakeAccounts(),
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          initialControlsVisible: true,
        ),
      ),
    );
    await tester.pump();
    final loading = find.byKey(const Key('phone_player_loading'));
    bool centerShown() => find
        .byKey(const Key('phone_player_center_controls'))
        .evaluate()
        .isNotEmpty;
    double centerOpacity() => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byKey(const Key('phone_player_controls_slot')),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(loading, findsOneWidget);

    // 画面已出、播放器还没报「在播」：不盖卡片，按钮已是暂停样子。
    session.emit(snap(PlaybackPhase.opening));
    await tester.pump();
    await tester.pump();
    expect(loading, findsNothing);
    expect(centerOpacity(), 1, reason: '控件跟画面一起出来，不渐显');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester
          .widget<PhonePlayerControlsOverlay>(
            find.byType(PhonePlayerControlsOverlay),
          )
          .isPlaying,
      isTrue,
    );
    session.emit(snap(PlaybackPhase.playing));
    await tester.pump(const Duration(milliseconds: 600));
    expect(loading, findsNothing);
    expect(centerShown(), isTrue);

    // 暗罩只有一层，画在字幕下面：控制栏出来时字幕不发灰。
    expect(find.byType(PhonePlayerScrim), findsOneWidget);
    final layers = tester
        .widgetList<Widget>(
          find.byWidgetPredicate(
            (w) => w is PhonePlayerScrim || w is PhonePlayerSubtitleLayer,
          ),
        )
        .toList();
    expect(layers.first, isA<PhonePlayerScrim>());
    expect(layers.last, isA<PhonePlayerSubtitleLayer>());

    // 一闪而过的缓冲不提示；超过半秒才提示，只有播放键让给转圈。
    session.emit(snap(PlaybackPhase.buffering));
    await tester.pump(const Duration(milliseconds: 400));
    expect(loading, findsNothing);
    await tester.pump(const Duration(milliseconds: 150));
    expect(loading, findsOneWidget);
    final play = find.byKey(const Key('phone_player_play_pause'));
    expect(play.hitTestable(), findsNothing);
    expect(
      tester.getCenter(find.byType(PhonePlayerSpinner)),
      tester.getCenter(find.byKey(const Key('phone_player_center_controls'))),
      reason: '圈和两边的快退、快进在一条线上',
    );
    // 第一下快进引起缓冲，后面几下照样要点得上。
    final forward = find.byKey(const Key('phone_player_fwd10'));
    await tester.tap(forward);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(forward);
    await tester.pump(const Duration(milliseconds: 80));
    expect(session.seekByCalls, [
      const Duration(seconds: 10),
      const Duration(seconds: 10),
    ]);
    session.emit(snap(PlaybackPhase.playing));
    await tester.pump();
    await tester.pump();
    expect(loading, findsNothing);
    expect(play.hitTestable(), findsOneWidget);

    // 暂停着快进也会缓冲，但仍是暂停，图标不闪成「播放中」。
    bool shownPlaying() => tester
        .widget<PhonePlayerControlsOverlay>(
          find.byType(PhonePlayerControlsOverlay),
        )
        .isPlaying;
    session.emit(snap(PlaybackPhase.paused));
    await tester.pump();
    session.emit(snap(PlaybackPhase.buffering));
    await tester.pump();
    expect(shownPlaying(), isFalse);
    session.emit(snap(PlaybackPhase.playing));
    await tester.pump();
    expect(shownPlaying(), isTrue);

    // 换到下一集重新计时，不接着上一集的等待算。
    session.emit(snap(PlaybackPhase.buffering));
    await tester.pump(const Duration(milliseconds: 400));
    session.emit(snap(PlaybackPhase.opening, generation: 2));
    await tester.pump(const Duration(milliseconds: 300));
    expect(loading, findsNothing);
    await tester.pump(const Duration(milliseconds: 250));
    expect(loading, findsOneWidget);
  });

  testWidgets('缓冲百分比按真正的开播线计算，满了提示马上开始', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    PlaybackSnapshot snap({
      required int fromMs,
      required int aheadMs,
      bool started = false,
      PlaybackPhase? phase,
      Duration? startAt,
    }) => PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: 'm_1', startAt: startAt),
      phase:
          phase ??
          (started ? PlaybackPhase.buffering : PlaybackPhase.opening),
      firstFrameLatency: started ? const Duration(milliseconds: 120) : null,
      position: Duration(milliseconds: fromMs),
      duration: const Duration(minutes: 45),
      bufferedUntil: Duration(
        milliseconds:
            (started ? fromMs : startAt?.inMilliseconds ?? fromMs) + aheadMs,
      ),
    );

    final session = _FakePlaybackSession(
      snap(fromMs: 600000, aheadMs: 900000, phase: PlaybackPhase.preparing),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: EmbyViewServices(
            preferences: FakePreferences(),
            accounts: FakeAccounts(),
          ),
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();
    // 还在取地址：不拿上一部的数字充数。
    expect(find.text('缓冲中…'), findsOneWidget);

    Future<void> show(PlaybackSnapshot next, String label) async {
      session.emit(next);
      await tester.pump();
      await tester.pump();
      expect(find.text(label), findsOneWidget);
    }

    // 开播只等 1 秒数据。
    await show(snap(fromMs: 600000, aheadMs: 0), '缓冲中…');
    await show(snap(fromMs: 600000, aheadMs: 500), '缓冲 50%');
    await show(snap(fromMs: 600000, aheadMs: 4000), '马上开始');
    // 从中途开始、位置还没报上来时，以要开始的位置为准。
    await show(
      snap(fromMs: 0, aheadMs: 250, startAt: const Duration(minutes: 10)),
      '缓冲 25%',
    );
    // 播放中卡住后要攒够 2 秒才继续；画面上的卡片等半秒才出。
    session.emit(snap(fromMs: 600000, aheadMs: 500, started: true));
    await tester.pump(const Duration(milliseconds: 600));
    await show(snap(fromMs: 600000, aheadMs: 500, started: true), '缓冲 25%');
    await show(snap(fromMs: 600000, aheadMs: 2000, started: true), '马上开始');
    // 续播后拖回片头：从当前位置算，不再看当初的续播点。
    await show(
      snap(
        fromMs: 0,
        aheadMs: 1000,
        started: true,
        startAt: const Duration(minutes: 10),
      ),
      '缓冲 50%',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('开播等待页的背景只模糊一次，不逐帧重算', (tester) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 64, 36),
      Paint()..color = const Color(0xFF3366CC),
    );
    final picture = recorder.endRecording();
    final source = picture.toImageSync(64, 36);
    picture.dispose();
    final bytes = (await tester.runAsync(
      () => source.toByteData(format: ui.ImageByteFormat.png),
    ))!;
    source.dispose();
    final backdrop = MemoryImage(bytes.buffer.asUint8List());

    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerLoadingOverlay(
          title: '影片',
          bufferPercent: 40,
          backdrop: backdrop,
        ),
      ),
    );
    final blurred = find.descendant(
      of: find.byType(PhonePlayerBlurredBackdrop),
      matching: find.byType(RawImage),
    );
    for (var i = 0; i < 20 && blurred.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    final first = tester.widget<RawImage>(blurred).image;
    expect(first, isNotNull);
    expect(
      find.descendant(
        of: find.byType(PhonePlayerBlurredBackdrop),
        matching: find.byType(ImageFiltered),
      ),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<RawImage>(blurred).image, same(first));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('W4.2-R1 A.4 普通缓冲期间点击中央播放键调用 pause 而非 resume', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(
      _playingSnapshot(phase: PlaybackPhase.buffering),
    );
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const Key('phone_player_play_pause')),
        matching: find.bySemanticsLabel('暂停'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('phone_player_play_pause')));
    await tester.pump();
    expect(session.pauseCalls, 1);
    expect(session.resumeCalls, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R1 A.5 控件显示 2.6s 后双击空白区不重置原定 3s 自动隐藏倒计时', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          controlsAutoHideDelay: const Duration(seconds: 3),
        ),
      ),
    );
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2600));
    await tester.tapAt(const Offset(180, 195));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(180, 195));
    await tester.pump();
    expect(session.seekByCalls, [const Duration(seconds: -10)]);
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    // 再过 350ms（到达原定 3.0s）+ 250ms 收起动画，控件应已自动隐藏
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R1 A.6 间隔 85ms 连点 4 下字幕按钮快速开关弹层无 Duplicate keys 报错', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
      subtitles: _FakeSubtitles(
        _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1)),
      ),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    await tester.pump();

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const Key('phone_player_cc')));
      await tester.pump(const Duration(milliseconds: 85));
      expect(
        find.byKey(const Key('phone_player_subtitle_popup')),
        i.isEven ? findsOneWidget : findsNothing,
      );
    }
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R2 #1 双击跨过自动隐藏截止时间后，控件与锁屏提示均能自动隐藏', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          controlsAutoHideDelay: const Duration(seconds: 3),
        ),
      ),
    );
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    // 第 2.95s 与 3.05s 双击跨过 3s 截止时间
    await tester.pump(const Duration(milliseconds: 2950));
    await tester.tapAt(const Offset(180, 195));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(180, 195));
    await tester.pump();
    expect(session.seekByCalls, [const Duration(seconds: -10)]);
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    // 再等 3.5s + 250ms 退场动画（< 4.5s），控件应已自动隐藏
    await tester.pump(const Duration(milliseconds: 3500));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    // 锁屏后在第 2.45s 与 2.55s 双击跨过 2.5s 截止时间，再等 3.0s 解锁提示应已自动隐藏
    await tester.tapAt(const Offset(180, 195));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('phone_player_lock')));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_unlock')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2450));
    await tester.tapAt(const Offset(400, 200));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(400, 200));
    await tester.pump();
    expect(find.byKey(const Key('phone_player_unlock')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 3000));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('phone_player_unlock')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R2 #2 片头期间控件显示时在右侧空白处 (814,300) 双击正常快进不误触跳过片头', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(
      _playingSnapshot(
        position: const Duration(seconds: 30),
        introRange: const TimeRange(
          start: Duration(seconds: 10),
          end: Duration(seconds: 90),
        ),
      ),
    );
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
        ),
      ),
    );
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    await tester.tapAt(const Offset(814, 300));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(814, 300));
    await tester.pump(const Duration(milliseconds: 20));

    expect(session.seekByCalls, [const Duration(seconds: 10)]);
    expect(session.seekCalls, isEmpty);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R2 #3 呼出控件 150ms 后立即拖进度条 (700,325)->(520,325) 按进度条绝对位置跳转', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(
      _playingSnapshot(
        position: const Duration(minutes: 10),
        duration: const Duration(minutes: 45),
      ),
    );
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          initialControlsVisible: false,
        ),
      ),
    );

    // 单击呼出控件
    await tester.tapAt(const Offset(200, 180));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);

    // 150ms 后在进度条 (700, 325) 向左拖到 (520, 325)，持续 250ms
    final drag = await tester.startGesture(const Offset(700, 325));
    for (var i = 1; i <= 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await drag.moveTo(Offset(700 - 36.0 * i, 325));
    }
    await drag.up();
    await tester.pump();

    expect(session.seekCalls, hasLength(1));
    final bar = tester.getRect(
      find.byKey(const Key('phone_player_progress_bar')),
    );
    expect(
      session.seekCalls.single.inMilliseconds,
      closeTo(45 * 60000 * (520 - bar.left) / bar.width, 2),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('W4.2-R2 #4 第二下在 215ms 按下、按住 70ms 后抬手仍正确判为双击快进', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final session = _FakePlaybackSession(_playingSnapshot());
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
    );
    await tester.pumpWidget(
      wrapLandscape(
        PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: _FakePlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          initialControlsVisible: false,
        ),
      ),
    );

    // 第一下单击 (435, 180)
    await tester.tapAt(const Offset(435, 180));
    await tester.pump(const Duration(milliseconds: 215));
    // 215ms 后第二下按下，按住 70ms 再抬手（总间隔 285ms）
    final g2 = await tester.startGesture(const Offset(435, 180));
    await tester.pump(const Duration(milliseconds: 70));
    await g2.up();
    await tester.pump(const Duration(milliseconds: 20));

    expect(session.seekByCalls, [const Duration(seconds: 10)]);
    expect(session.pauseCalls, 0);
    expect(find.byKey(const Key('phone_player_controls')), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  group('W4.2c', () {
    const blank = Offset(180, 195);
    const pause = Offset(435, 180);
    const lock = Offset(40, 195);
    late _FakePlaybackSession session;
    late _FakePlatformBridge platform;

    Future<void> open(
      WidgetTester tester, {
      bool visible = false,
      Duration duration = const Duration(minutes: 45),
      PlaybackPhase phase = PlaybackPhase.playing,
      PhonePlayerSystemBridge system = DefaultPhonePlayerSystemBridge.shared,
    }) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      platform = _FakePlatformBridge();
      session = _FakePlaybackSession(
        _playingSnapshot(
          position: const Duration(minutes: 10),
          duration: duration,
          phase: phase,
        ),
      );
      addTearDown(session.close);
      await tester.pumpWidget(
        wrapLandscape(
          PhonePlayerPage(
            session: session,
            services: EmbyViewServices(
              preferences: FakePreferences(),
              accounts: FakeAccounts(),
            ),
            platformBridge: platform,
            platformCoordinator: PhonePlayerPlatformCoordinator(),
            systemBridge: system,
            networkMonitor: _WifiNetwork(),
            initialControlsVisible: visible,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('双击只经过模拟时间 50ms，真实耗时超过 260ms 仍后退一次', (tester) async {
      await open(tester);
      await tester.tapAt(blank);
      await tester.pump(const Duration(milliseconds: 50));
      // Simulate a slow host without advancing the player's fake clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.tapAt(blank);
      await tester.pump();
      expect(session.seekByCalls, [const Duration(seconds: -10)]);
      expect(find.text('10 秒'), findsOneWidget);
      expect(find.byKey(const Key('phone_player_controls')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('一次横移后立即松手也按整段位移跳转', (tester) async {
      await open(tester);
      final finger = await tester.startGesture(blank);
      await finger.moveBy(const Offset(422, 0));
      expect(session.seekCalls, isEmpty);
      await finger.up();
      await tester.pump();
      expect(session.seekCalls, [const Duration(seconds: 690)]);
      expect(session.seekByCalls, isEmpty);
      expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final brightness in [true, false]) {
      testWidgets('一次纵移后立即松手也调整${brightness ? "亮度" : "音量"}', (tester) async {
        await open(tester);
        final finger = await tester.startGesture(
          brightness ? blank : const Offset(660, 195),
        );
        await finger.moveBy(const Offset(0, -100));
        await finger.up();
        await tester.pump();
        final changes = brightness
            ? platform.brightnessChanges
            : platform.volumeChanges;
        if (brightness) {
          expect(
            changes.single,
            closeTo(platform.initialBrightness + 100 / (390 * 0.65), 0.0001),
          );
        } else {
          // 15 档离散吸附：起点 8/15 (0.5 -> round 8) 或 7/15，按步长吸附到 1/15 格
          final snapped = changes.single * 15;
          expect((snapped - snapped.round()).abs(), lessThan(0.0001));
          expect(changes.single, greaterThan(0.8));
        }
        expect(
          brightness ? platform.volumeChanges : platform.brightnessChanges,
          isEmpty,
        );
        expect(session.seekCalls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final delta in [const Offset(15, 15), const Offset(45, 0)]) {
      testWidgets('斜拖或零时长横拖后立即可点暂停 $delta', (tester) async {
        await open(
          tester,
          duration: delta.dy == 0 ? Duration.zero : const Duration(minutes: 45),
        );
        await tester.tapAt(blank);
        await tester.pump(const Duration(milliseconds: 100));
        final finger = await tester.startGesture(blank);
        await finger.moveBy(delta);
        await finger.up();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tapAt(pause);
        await tester.pump();
        expect(session.pauseCalls, 1);
        expect(session.seekByCalls, isEmpty);
        if (delta.dy == 0) expect(session.seekCalls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final delta in [const Offset(45, 0), const Offset(0, 45)]) {
      testWidgets('锁定时第二下拖动后解锁按钮可点 $delta', (tester) async {
        await open(tester, visible: true);
        await tester.tapAt(lock);
        await tester.pump(const Duration(milliseconds: 2800));
        await tester.tapAt(blank);
        await tester.pump(const Duration(milliseconds: 100));
        final finger = await tester.startGesture(blank);
        await finger.moveBy(delta);
        await finger.up();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const Key('phone_player_unlock')), findsOneWidget);
        await tester.tapAt(lock);
        await tester.pump();
        expect(find.byKey(const Key('phone_player_controls')), findsOneWidget);
        expect(session.seekByCalls, isEmpty);
        expect(session.seekCalls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('窗口中进入画中画，退出后片尾下一集可点', (tester) async {
      final system = _PipBridge();
      addTearDown(system.changes.close);
      await open(tester, system: system);
      await tester.tapAt(blank);
      await tester.pump(const Duration(milliseconds: 100));
      system.changes.add(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      system.changes.add(false);
      await tester.pump(const Duration(milliseconds: 500));
      session.emit(
        _playingSnapshot(
          position: const Duration(minutes: 44),
          creditsPrompt: CreditsPromptState.countingDown,
          nextEpisode: const MediaCard(
            id: 'ep2',
            kind: MediaKind.episode,
            title: '下一集',
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tapAt(const Offset(651, 335));
      await tester.pump();
      expect(session.playNextCalls, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final near in [false, true]) {
      for (final diagonal in [false, true]) {
        testWidgets('进度条起手 双击范围内 $near 斜移 $diagonal', (tester) async {
          await open(tester);
          final start = Offset(700, diagonal ? 325 : 331);
          await tester.tapAt(near ? start : const Offset(200, 180));
          await tester.pump();
          await tester.pump(Duration(milliseconds: diagonal ? 150 : 60));
          final finger = await tester.startGesture(start);
          if (diagonal) {
            await finger.moveBy(const Offset(-10, -20));
          } else {
            await tester.pump(const Duration(milliseconds: 140));
          }
          await finger.moveTo(Offset(590, start.dy));
          await tester.pump();
          await finger.moveTo(Offset(520, start.dy));
          await finger.up();
          await tester.pump();
          expect(platform.volumeChanges, isEmpty);
          final bar = tester.getRect(
            find.byKey(const Key('phone_player_progress_bar')),
          );
          expect(
            session.seekCalls.single.inMilliseconds,
            closeTo(45 * 60000 * (520 - bar.left) / bar.width, 2),
          );
          expect(session.seekByCalls, isEmpty);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }

    testWidgets('进度条上的第二下转为拖动后取消，不跳转且恢复自动隐藏', (tester) async {
      await open(tester);
      const start = Offset(700, 325);
      await tester.tapAt(start);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final finger = await tester.startGesture(start);
      await finger.moveBy(const Offset(-10, -20));
      await tester.pump();
      expect(
        find.byKey(const Key('phone_player_seek_overlay')),
        findsOneWidget,
      );
      await finger.cancel();
      await tester.pump();
      expect(session.seekCalls, isEmpty);
      expect(session.seekByCalls, isEmpty);
      expect(find.byKey(const Key('phone_player_seek_overlay')), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('phone_player_controls')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final buffering in [false, true]) {
      testWidgets('按下暂停 35ms 后切换缓冲 $buffering，原按钮仍挂载', (tester) async {
        await open(
          tester,
          visible: true,
          phase: buffering ? PlaybackPhase.playing : PlaybackPhase.buffering,
        );
        final button = find.byKey(const Key('phone_player_play_pause'));
        final original = tester.element(button);
        final finger = await tester.startGesture(pause);
        await tester.pump(const Duration(milliseconds: 35));
        session.emit(
          _playingSnapshot(
            phase: buffering ? PlaybackPhase.buffering : PlaybackPhase.playing,
          ),
        );
        await tester.pump();
        await tester.pump();
        await finger.up();
        await tester.pump();
        expect(tester.element(button), same(original));
        expect(session.pauseCalls, 1);
        expect(session.resumeCalls, 0);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final ms in [200, 259]) {
      testWidgets('呼出 $ms ms 后点击远处暂停键', (tester) async {
        await open(tester);
        await tester.tapAt(const Offset(180, 180));
        await tester.pump(Duration(milliseconds: ms));
        await tester.tapAt(pause);
        await tester.pump();
        expect(session.pauseCalls, 1);
        expect(session.seekByCalls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group('W4.6 手机播放器重做与章节修复', () {
    test('音量档位吸附与三档喇叭图标（静音/低/高）', () {
      const state = PhoneVolumeState(current: 7, max: 15);
      expect(state.steps, 15);
      expect(state.snapIndex(0.0), 0);
      expect(state.snapIndex(1.0), 15);
      expect(state.snapIndex(0.5), 8); // 7.5 -> 8
      expect(state.snapFraction(0.5), closeTo(8 / 15, 0.0001));
      expect(state.snapIndex(1 / 15 + 0.01), 1);

      expect(phoneVolumeIconForLevel(0.0), EvIcons.mute);
      expect(phoneVolumeIconForLevel(0.25), kPhoneVolLowIcon);
      expect(phoneVolumeIconForLevel(0.5), EvIcons.vol);
      expect(phoneVolumeIconForLevel(1.0), EvIcons.vol);
    });

    test('章节名还原（UTF-8 误作 Latin-1）、通用名归一化与不可还原乱码兜底「第 N 章」', () {
      // 可还原：UTF-8 字节被当成 Latin-1 解码
      final latin1Mojibake = String.fromCharCodes(
        utf8.encode('第 01 章'),
      );
      expect(sanitizeChapterName(latin1Mojibake), '第 01 章');
      expect(formatChapterDrawerLabel(latin1Mojibake, 0), '第 1 章');

      final latin1Title = String.fromCharCodes(utf8.encode('序幕'));
      expect(sanitizeChapterName(latin1Title), '序幕');
      expect(formatChapterDrawerLabel(latin1Title, 0), '1 · 序幕');
      expect(formatChapterDrawerLabel('Chapter 15', 1), '第 2 章');
      expect(formatChapterDrawerLabel('Intro', 0), '1 · 片头');
      expect(formatChapterDrawerLabel('Credits', 1), '2 · 片尾');
      expect(formatChapterDrawerLabel('鐗囧ご', 2), '3 · 片头');

      // 通用占位名：Chapter 15 / Chapter 015 / CHAPTER:15 / 第15章 / 第 15 章 / 章节 15 / 15 / 空 / 纯问号 -> 只显示「第 15 章」
      for (final generic in const [
        'Chapter 15',
        'Chapter 015',
        'CHAPTER:15',
        '第15章',
        '第 15 章',
        '章节 15',
        '15',
        '',
        '   ',
        '?',
        '???',
        '？？？',
        '---',
      ]) {
        expect(
          formatChapterDrawerLabel(generic, 14),
          '第 15 章',
          reason: 'generic=$generic',
        );
      }

      // 不可还原：实测 Emby 库的 UTF-8 误作 GBK 损毁乱码与其他问号乱码
      expect(sanitizeChapterName('绗?01 绔?'), isNull);
      expect(formatChapterDrawerLabel('绗?01 绔?', 0), '第 1 章');
      expect(formatChapterDrawerLabel('绗?05 绔?', 4), '第 5 章');
      expect(formatChapterDrawerLabel('鑺?01 绔?', 0), '第 1 章');
      expect(formatChapterDrawerLabel('章节??', 1), '第 2 章');

      // 不可还原：U+FFFD 替换符
      expect(sanitizeChapterName('章节\uFFFD1'), isNull);
      expect(formatChapterDrawerLabel('章节\uFFFD1', 2), '第 3 章');

      // 真实章节名保留（含半角问号正常句子，显示「N · 名字」）
      expect(formatChapterDrawerLabel('你是谁?你在哪?', 0), '1 · 你是谁?你在哪?');
      expect(formatChapterDrawerLabel('What?', 0), '1 · What?');
      expect(formatChapterDrawerLabel('她是董璇?', 1), '2 · 她是董璇?');
      expect(formatChapterDrawerLabel('你是誰?', 1), '2 · 你是誰?');
      expect(formatChapterDrawerLabel('Me? Us?', 0), '1 · Me? Us?');
      expect(formatChapterDrawerLabel('A? B?', 0), '1 · A? B?');
      expect(formatChapterDrawerLabel('我?You?', 0), '1 · 我?You?');
      expect(formatChapterDrawerLabel('章\u0001节', 0), '第 1 章');
      expect(
        formatChapterDrawerLabel('Opening Titles', 0),
        '1 · Opening Titles',
      );
      expect(
        formatChapterDrawerLabel('How bad do you want to be in the seven?', 11),
        '12 · How bad do you want to be in the seven?',
      );
      expect(formatChapterDrawerLabel('Café de Flore', 1), '2 · Café de Flore');
      expect(
        formatChapterDrawerLabel('咖啡雪茄惊呆扶贫贾总', 0),
        '1 · 咖啡雪茄惊呆扶贫贾总',
      );
    });

    test('章节抽屉居中偏移计算', () {
      // 20 章，每张卡 172 + 12 = 184，视口 740
      expect(
        computeCenteredChapterOffset(
          activeIndex: 0,
          itemCount: 20,
          viewportWidth: 740,
        ),
        0.0,
      );
      // 第 10 章（index=9）：center = 9*184 + 86 = 1742，居中偏移 = 1742 - 370 = 1372
      expect(
        computeCenteredChapterOffset(
          activeIndex: 9,
          itemCount: 20,
          viewportWidth: 740,
        ),
        closeTo(1372.0, 0.01),
      );
      // 最后一章（index=19）不超过 maxExtent
      final totalWidth = 20 * 172.0 + 19 * 12.0;
      expect(
        computeCenteredChapterOffset(
          activeIndex: 19,
          itemCount: 20,
          viewportWidth: 740,
        ),
        closeTo(totalWidth - 740.0, 0.01),
      );
    });

    testWidgets('打开章节抽屉自动居中定位到当前章节（无动画）且乱码兜底显示「第 N 章」', (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final chapters = List<ChapterMark>.generate(
        20,
        (i) => ChapterMark(
          index: i,
          start: Duration(minutes: i * 5),
          name: '绗?${(i + 1).toString().padLeft(2, '0')} 绔?',
        ),
      );
      final session = _FakePlaybackSession(
        _playingSnapshot(
          position: const Duration(minutes: 47), // 第 10 章 (index 9, 45:00)
          duration: const Duration(minutes: 100),
          chapters: chapters,
        ),
      );
      final services = EmbyViewServices(
        preferences: FakePreferences(),
        accounts: FakeAccounts(),
      );

      await tester.pumpWidget(
        wrapLandscape(
          PhonePlayerPage(
            session: session,
            services: services,
            platformBridge: _FakePlatformBridge(),
            platformCoordinator: PhonePlayerPlatformCoordinator(),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('phone_player_chapters')));
      await tester.pump();

      expect(find.byKey(const Key('phone_player_chapters_drawer')), findsOneWidget);
      // 当前第 10 章（index 9）应已在首帧立即可见，且乱码被兜底为「第 10 章」
      final activeCard = find.byKey(const Key('phone_chapter_card_9'));
      expect(activeCard, findsOneWidget);
      expect(find.text('第 10 章'), findsOneWidget);
      expect(find.textContaining('绗?'), findsNothing);

      // 当前章节卡片位于抽屉可视区域中央附近
      final drawerRect = tester.getRect(
        find.byKey(const Key('phone_player_chapters_list')),
      );
      final cardRect = tester.getRect(activeCard);
      expect(
        (cardRect.center.dx - drawerRect.center.dx).abs(),
        lessThan(2.0),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    testWidgets('顶边下拉不触发亮度/音量；安全区内竖拖显示细胶囊且不显示数字', (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final platform = _FakePlatformBridge();
      final session = _FakePlaybackSession(_playingSnapshot());
      final services = EmbyViewServices(
        preferences: FakePreferences(),
        accounts: FakeAccounts(),
      );

      await tester.pumpWidget(
        wrapLandscape(
          PhonePlayerPage(
            session: session,
            services: services,
            platformBridge: platform,
            platformCoordinator: PhonePlayerPlatformCoordinator(),
            initialControlsVisible: false,
          ),
        ),
      );
      await tester.pump();

      // 1. 从屏幕顶边 y=10 下拉 100dp -> 不触发亮度或音量
      final topPull = await tester.startGesture(const Offset(200, 10));
      await topPull.moveBy(const Offset(0, 100));
      await topPull.up();
      await tester.pump();
      expect(platform.brightnessChanges, isEmpty);
      expect(platform.volumeChanges, isEmpty);
      expect(find.byKey(const Key('phone_player_brightness_bar')), findsNothing);
      expect(find.byKey(const Key('phone_player_volume_bar')), findsNothing);

      // 2. 安全区内左侧竖拖 -> 触发亮度提示条，不显示百分比数字
      final leftDrag = await tester.startGesture(const Offset(200, 200));
      await leftDrag.moveBy(const Offset(0, -60));
      await tester.pump(const Duration(milliseconds: 150));
      expect(platform.brightnessChanges, isNotEmpty);
      expect(
        find.byKey(const Key('phone_player_brightness_bar')),
        findsOneWidget,
      );
      expect(find.textContaining('%'), findsNothing);
      await leftDrag.up();
      // 松手 600ms 内仍保持可见，600ms 后经 250ms 淡出消失
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const Key('phone_player_brightness_bar')),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 150)); // 650ms: 触发淡出
      await tester.pump(const Duration(milliseconds: 300)); // 淡出完成
      expect(find.byKey(const Key('phone_player_brightness_bar')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    testWidgets('W4.6-R2 Android 音量通道持续缺失时读写不递归且各只发一次请求', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const channel = MethodChannel('embyview/phone_player_hardware');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        throw MissingPluginException('no handler for ${call.method}');
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      const bridge = DefaultPhonePlayerPlatformBridge();

      final state = await bridge.getVolumeState();
      expect(state.max, 15);
      expect(calls, ['getVolumeState']);

      calls.clear();
      final vol = await bridge.getVolume();
      expect(vol, inInclusiveRange(0.0, 1.0));
      expect(calls, ['getVolumeState']);

      calls.clear();
      await bridge.setVolumeIndex(10, min: 0, max: 15);
      expect(calls, ['setVolumeIndex']);

      calls.clear();
      await bridge.setVolume(0.6);
      expect(calls, ['getVolumeState', 'setVolumeIndex']);
    });

    testWidgets('W4.6-R2 设置页打开时退后台再回前台不重新接管音量键', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final prefs = FakePreferences();
      await prefs.update(
        prefs.current.copyWith(
          mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.original,
        ),
      );
      // 使用实际的 Android 桥接，检查返回横屏时发出的系统调用。
      const channel = MethodChannel('embyview/phone_player_hardware');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final interceptCalls = <bool>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setInterceptVolumeKeys') {
          interceptCalls.add(call.arguments['enabled'] as bool);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final session = _FakePlaybackSession(_playingSnapshot());
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: FakeAccounts(),
        sessionId: 's1',
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(844, 390)),
            child: Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (_, _, _) => PhonePlayerPage(
                  session: session,
                  services: services,
                  platformCoordinator: PhonePlayerPlatformCoordinator(),
                  networkMonitor: _CellularNetwork(),
                  cellPillDuration: const Duration(seconds: 30),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 从播放器点「去设置」打开移动网络设置子页
      await tester.tap(find.byKey(const Key('phone_cell_pill_change')));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 1);
      expect(find.text('只在 Wi-Fi 播放'), findsOneWidget);
      expect(interceptCalls.last, isFalse);

      // 退后台再回前台 -> 设置页仍在最前面，不应重新开启音量键拦截
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(interceptCalls.last, isFalse);

      // 关闭设置页就应恢复音量键拦截。
      Navigator.of(tester.element(find.text('只在 Wi-Fi 播放'))).pop();
      await tester.pumpAndSettle();
      expect(interceptCalls.last, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
      await session.close();
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('W4.6-R2 系统手势区超过固定留白（上下 64/112）时不触发亮度或音量', (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final platform = _FakePlatformBridge();
      final session = _FakePlaybackSession(_playingSnapshot());
      final services = EmbyViewServices(
        preferences: FakePreferences(),
        accounts: FakeAccounts(),
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(844, 390),
            systemGestureInsets: EdgeInsets.only(top: 64, bottom: 112),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: platform,
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              initialControlsVisible: false,
            ),
          ),
        ),
      );
      await tester.pump();

      // 左侧 y=55（在上方 64dp 系统手势区内）下拉 70 -> 不触发亮度
      final topGesture = await tester.startGesture(const Offset(200, 55));
      await topGesture.moveBy(const Offset(0, 70));
      await topGesture.up();
      await tester.pump();
      expect(platform.brightnessChanges, isEmpty);

      // 右侧 y=288（在下方 112dp 系统手势区内，390-112=278）上拉 70 -> 不触发音量
      final bottomGesture = await tester.startGesture(const Offset(660, 288));
      await bottomGesture.moveBy(const Offset(0, -70));
      await bottomGesture.up();
      await tester.pump();
      expect(platform.volumeChanges, isEmpty);

      // 安全区内 y=195 上拉 70 -> 正常触发音量
      final midGesture = await tester.startGesture(const Offset(660, 195));
      await midGesture.moveBy(const Offset(0, -70));
      await midGesture.up();
      await tester.pump();
      expect(platform.volumeChanges, isNotEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    for (final slowBrightness in [true, false]) {
      testWidgets(slowBrightness
          ? 'W5.1 亮度延迟时起手拖动音量使用刚读到的音量'
          : 'W5.1 音量延迟时起手拖动亮度使用刚读到的亮度', (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final platform = _FakePlatformBridge();
        final session = _FakePlaybackSession(_playingSnapshot());
        final services = EmbyViewServices(
          preferences: FakePreferences(),
          accounts: FakeAccounts(),
        );

        await tester.pumpWidget(
          wrapLandscape(
            PhonePlayerPage(
              session: session,
              services: services,
              platformBridge: platform,
              platformCoordinator: PhonePlayerPlatformCoordinator(),
              initialControlsVisible: false,
            ),
          ),
        );
        await tester.pump();

        // 进入播放后，系统值被外部调为 0，另一个通道延迟 80ms。
        const delay = Duration(milliseconds: 80);
        platform.volume = 0;
        platform.brightness = 0;
        if (slowBrightness) {
          platform.brightnessDelay = delay;
        } else {
          platform.volumeDelay = delay;
        }
        final finger = await tester.startGesture(
          Offset(slowBrightness ? 660 : 200, 200),
        );
        await tester.pump(const Duration(milliseconds: 40));
        await finger.moveBy(const Offset(0, -30));
        await finger.up();
        await tester.pump();

        if (slowBrightness) {
          expect(platform.volumeChanges.last, closeTo(2 / 15, 0.01));
        } else {
          expect(platform.brightnessChanges.last, closeTo(30 / (390 * 0.65), 0.01));
        }
        await tester.pump(delay);
        await tester.pumpWidget(const SizedBox.shrink());
        await session.close();
      });
    }
  });
}
