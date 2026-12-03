import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

// 1x1 transparent PNG bytes for deterministic in-memory ArtworkRef images.
final Uint8List _kPng1x1 = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _FakeArt implements ArtworkRef {
  _FakeArt(this.id);
  @override
  final String id;
  @override
  String get cacheKey => 'fake_$id';
  @override
  ImageProvider<Object> get image => MemoryImage(_kPng1x1);
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) {
    requestedWidths.add(physicalWidth);
    return MemoryImage(_kPng1x1);
  }

  final List<int> requestedWidths = [];
  @override
  double? get aspectRatio => 16 / 9;
  @override
  int? get width => 1920;
  @override
  int? get height => 1080;
}

class _FakeIdle extends Fake implements IdleService {
  int activityCalls = 0;
  final _ctrl = StreamController<IdleSnapshot>.broadcast(sync: true);
  @override
  bool get enabled => true;
  @override
  Duration get timeout => const Duration(minutes: 5);
  @override
  IdleSnapshot get snapshot => const IdleSnapshot(isIdle: false);
  @override
  Stream<IdleSnapshot> get changes => _ctrl.stream;
  @override
  void activity() => activityCalls++;
  @override
  void reset() {}
  @override
  void setBlocked(IdleBlock reason, bool blocked) {}
  Future<void> close() => _ctrl.close();
}

class _FakePrefs extends Fake implements EmbyViewPreferences {
  final _ctrl = StreamController<LocalPreferences>.broadcast(sync: true);
  @override
  LocalPreferences get current => const LocalPreferences(theme: ThemeMode.paper);
  @override
  Stream<LocalPreferences> get changes => _ctrl.stream;
  Future<void> close() => _ctrl.close();
}

class _FakeAccounts extends Fake implements EmbyViewAccounts {
  final _ctrl = StreamController<AccountSnapshot>.broadcast(sync: true);
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(phase: AccountPhase.signedIn);
  @override
  Stream<AccountSnapshot> get changes => _ctrl.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  Future<void> close() => _ctrl.close();
}

class _FakeSubtitlePanel implements SubtitlePanel {
  _FakeSubtitlePanel(this._snapshot);
  SubtitleSnapshot _snapshot;
  final _ctrl = StreamController<SubtitleSnapshot>.broadcast(sync: true);
  void emit(SubtitleSnapshot next) {
    _snapshot = next;
    _ctrl.add(next);
  }

  @override
  SubtitleSnapshot get snapshot => _snapshot;
  @override
  Stream<SubtitleSnapshot> get changes => _ctrl.stream;
  @override
  Future<List<SubtitleSearchGroup>> search(String? text) async => const [];
  @override
  Future<void> useCandidate(SubtitleCandidate candidate) async {}
  @override
  Future<void> startAi() async {}
  @override
  Future<void> cancelAi() async {}
  @override
  Future<void> translate(String trackId) async {}
  @override
  Future<void> align(String trackId) async {}
  @override
  Future<void> retrySave(String trackId) async {}
  @override
  Future<void> close() async {
    if (!_ctrl.isClosed) {
      unawaited(_ctrl.close());
    }
  }
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles(this.panel);
  final _FakeSubtitlePanel panel;
  @override
  bool get supportsLocalAsr => false;
  @override
  Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async =>
      const MediaDirectoryVerification();
  @override
  Future<SubtitleAvailability> availability(String itemId) async => const SubtitleAvailability();
  @override
  SubtitlePanel bind(PlaybackSession session) => panel;
  @override
  Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) => throw UnimplementedError();
  @override
  Future<String> queueSeason(SeasonQuote quote) => throw UnimplementedError();
  @override
  Future<AiUsage> usage() async => const AiUsage(month: '2026-12');
  @override
  Stream<List<SeasonJob>> get jobs => const Stream.empty();
  @override
  Future<void> cancelJob(String jobId, {String? episodeId}) async {}
}

class _FakeSession implements PlaybackSession, PlaybackQueueControl {
  _FakeSession(this._snapshot);
  PlaybackSnapshot _snapshot;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast(sync: true);

  int resumeCalls = 0;
  int pauseCalls = 0;
  int skipIntroCalls = 0;
  int toggleAudioOutputCalls = 0;
  int playNextCalls = 0;
  bool? lastFinishCurrent;
  int playPreviousCalls = 0;
  int dismissCreditsCalls = 0;
  int retryOpenCalls = 0;
  int closeCalls = 0;
  final List<Duration> seeks = [];
  final List<Duration> seekBys = [];
  final List<Duration> thumbnailRequests = [];
  final List<({bool enabled, bool hideNative})> captureCalls = [];
  bool returnNullThumbnail = false;
  Future<void> Function()? onToggleAudioOutput;
  final _thumbArt = _FakeArt('thumb');

  void emit(PlaybackSnapshot next) {
    _snapshot = next;
    _ctrl.add(next);
  }

  @override
  PlaybackSnapshot get snapshot => _snapshot;
  @override
  Stream<PlaybackSnapshot> get changes => _ctrl.stream;
  @override
  Widget videoSurface({Key? key}) => ColoredBox(
    key: key ?? const Key('fake_video_surface'),
    color: const Color(0xFF101820),
  );
  @override
  Future<void> resume() async {
    resumeCalls++;
    emit(_copyWith(phase: PlaybackPhase.playing));
  }
  @override
  Future<void> pause() async {
    pauseCalls++;
    emit(_copyWith(phase: PlaybackPhase.paused));
  }
  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    emit(_copyWith(position: position));
  }
  @override
  Future<void> seekBy(Duration delta) async {
    seekBys.add(delta);
    final next = _snapshot.position + delta;
    emit(_copyWith(position: next.isNegative ? Duration.zero : next));
  }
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
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {
    captureCalls.add((enabled: enabled, hideNative: hideNative));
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
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> skipIntro() async {
    skipIntroCalls++;
    if (_snapshot.introRange != null) {
      emit(_copyWith(position: _snapshot.introRange!.end));
    }
  }
  @override
  Future<void> toggleAudioOutput() async {
    toggleAudioOutputCalls++;
    if (onToggleAudioOutput != null) {
      await onToggleAudioOutput!();
    }
  }
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    playNextCalls++;
    lastFinishCurrent = finishCurrent;
  }
  @override
  Future<void> playPrevious() async {
    playPreviousCalls++;
  }
  @override
  Future<bool> playEpisode(String itemId) async => true;
  @override
  Future<void> dismissCreditsPrompt() async {
    dismissCreditsCalls++;
    emit(_copyWith(creditsPrompt: CreditsPromptState.dismissed));
  }
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async {
    thumbnailRequests.add(position);
    if (returnNullThumbnail) return null;
    return ThumbnailFrame(image: _thumbArt, position: position);
  }
  @override
  Future<void> retryOpen() async {
    retryOpenCalls++;
  }
  @override
  Future<void> close() async {
    closeCalls++;
    await _ctrl.close();
  }

  PlaybackSnapshot _copyWith({
    int? generation,
    PlaybackPhase? phase,
    Duration? position,
    CreditsPromptState? creditsPrompt,
    TimeRange? introRange,
    AudioOutputSnapshot? audioOutput,
    EmbyViewFailure? failure,
    String? subtitleOverlayId,
    String? selectedSubtitleId,
    bool clearSelectedSubtitle = false,
    List<PlaybackTrack>? subtitleTracks,
    LiveNativeSubtitleCue? liveNativeSubtitle,
    List<ChapterMark>? chapters,
  }) => PlaybackSnapshot(
    generation: generation ?? _snapshot.generation,
    target: _snapshot.target,
    item: _snapshot.item,
    phase: phase ?? _snapshot.phase,
    firstFrameLatency: _snapshot.firstFrameLatency,
    position: position ?? _snapshot.position,
    duration: _snapshot.duration,
    bufferedUntil: _snapshot.bufferedUntil,
    mediaSourceId: _snapshot.mediaSourceId,
    quality: _snapshot.quality,
    chapters: chapters ?? _snapshot.chapters,
    audioTracks: _snapshot.audioTracks,
    subtitleTracks: subtitleTracks ?? _snapshot.subtitleTracks,
    selectedAudioId: _snapshot.selectedAudioId,
    selectedSubtitleId: clearSelectedSubtitle ? null : (selectedSubtitleId ?? _snapshot.selectedSubtitleId),
    secondarySubtitleId: _snapshot.secondarySubtitleId,
    subtitleOverlayId: subtitleOverlayId ?? _snapshot.subtitleOverlayId,
    liveNativeSubtitle: liveNativeSubtitle ?? _snapshot.liveNativeSubtitle,
    playbackSpeed: _snapshot.playbackSpeed,
    stats: _snapshot.stats,
    previousEpisode: _snapshot.previousEpisode,
    nextEpisode: _snapshot.nextEpisode,
    creditsPrompt: creditsPrompt ?? _snapshot.creditsPrompt,
    creditsStart: _snapshot.creditsStart,
    introRange: introRange ?? _snapshot.introRange,
    audioOutput: audioOutput ?? _snapshot.audioOutput,
    failure: failure ?? _snapshot.failure,
  );
}

PlaybackSnapshot _sampleEpisodeSnapshot({
  PlaybackPhase phase = PlaybackPhase.playing,
  Duration position = const Duration(minutes: 16, seconds: 20),
  Duration duration = const Duration(minutes: 47, seconds: 12),
  TimeRange? introRange,
  CreditsPromptState creditsPrompt = CreditsPromptState.hidden,
  AudioOutputSnapshot? audioOutput,
  EmbyViewFailure? failure,
  String? subtitleOverlayId,
  bool withNext = true,
  bool withPrev = true,
  bool withChapters = true,
  bool isMovie = false,
}) {
  const hdmi = AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi);
  const bt = AudioOutputDevice(id: 'bt_xm5', name: 'Sony WH-1000XM5', kind: AudioOutputKind.bluetooth);
  return PlaybackSnapshot(
    generation: 1,
    target: PlayTarget(
      itemId: isMovie ? 'm_1' : 'ep_5',
      seriesId: isMovie ? null : 's_bb',
      seasonId: isMovie ? null : 'sea_2',
      episodeNumber: isMovie ? null : 5,
    ),
    item: MediaCard(
      id: isMovie ? 'm_1' : 'ep_5',
      kind: isMovie ? MediaKind.movie : MediaKind.episode,
      title: isMovie ? '沙丘' : '破损',
      seriesId: isMovie ? null : 's_bb',
      seriesName: isMovie ? null : '绝命毒师',
      seasonNumber: isMovie ? null : 2,
      episodeNumber: isMovie ? null : 5,
      year: isMovie ? 2021 : null,
      overview: '汉克在升职后受到恐慌发作困扰，沃尔特试图挽回局面。',
      duration: duration,
    ),
    phase: phase,
    position: position,
    duration: duration,
    bufferedUntil: const Duration(minutes: 25),
    quality: const MediaQuality(
      resolution: '1080p',
      audioLabel: 'TrueHD 5.1',
      origin: MediaOrigin.direct115,
    ),
    chapters: withChapters
        ? const [
            ChapterMark(start: Duration.zero, name: '冷开场'),
            ChapterMark(start: Duration(minutes: 3), name: '片头'),
            ChapterMark(start: Duration(minutes: 15), name: '升职宴'),
            ChapterMark(start: Duration(minutes: 22), name: '诊所'),
          ]
        : const [],
    audioTracks: const [
      PlaybackTrack(
        id: 'a_en',
        name: '英语 TrueHD 5.1',
        language: 'eng',
        source: PlaybackTrackSource.embedded,
        format: 'TrueHD',
        layout: '5.1',
      ),
    ],
    subtitleTracks: const [
      PlaybackTrack(
        id: 'sub_zh',
        name: '中文（简体）',
        language: 'chi',
        source: PlaybackTrackSource.embedded,
      ),
    ],
    selectedAudioId: 'a_en',
    selectedSubtitleId: 'sub_zh',
    subtitleOverlayId: subtitleOverlayId,
    previousEpisode: withPrev && !isMovie
        ? const MediaCard(id: 'ep_4', kind: MediaKind.episode, title: '低谷', episodeNumber: 4)
        : null,
    nextEpisode: withNext && !isMovie
        ? MediaCard(
            id: 'ep_6',
            kind: MediaKind.episode,
            title: '躲猫猫',
            episodeNumber: 6,
            overview: '杰西追踪偷走货物的毒瘾夫妇，却发现了意想不到的处境。',
            duration: const Duration(minutes: 47),
            art: CardArtwork(
              landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('next_still'))]),
            ),
          )
        : null,
    creditsPrompt: creditsPrompt,
    introRange: introRange,
    audioOutput: audioOutput ??
        const AudioOutputSnapshot(
          switchingSupported: true,
          current: hdmi,
          devices: [hdmi, bt],
          delivery: AudioDelivery.passthrough,
          lastBluetoothDeviceId: 'bt_xm5',
          lastBluetoothDeviceName: 'Sony WH-1000XM5',
        ),
    failure: failure,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void configure4kTv(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Widget wrapPlayer(Widget child) => WidgetsApp(
    color: const Color(0xFF000000),
    pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) =>
        PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (ctx, _, _) => builder(ctx),
        ),
    home: EvThemeScope(
      // Deliberately wrap in Paper theme to verify player forces Cinema theme.
      themeMode: ThemeMode.paper,
      child: child,
    ),
  );

  group('EvTvPlayerPage — C3.1 controls, scrub, pause, audio output & render rules', () {
    testWidgets('forces Cinema theme, renders top capsule & islands, auto-hides & unmounts after 5s, wakes to remembered button', (tester) async {
      configure4kTv(tester);
      final idle = _FakeIdle();
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, idle: idle);
      final session = _FakeSession(_sampleEpisodeSnapshot());
      addTearDown(() async {
        await session.close();
        await idle.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapPlayer(
        EvTvPlayerPage(
          session: session,
          services: services,
          controlsAutoHideDelay: const Duration(seconds: 5),
          clock: () => DateTime(2026, 12, 1, 23, 12),
        ),
      ));
      await tester.pumpAndSettle();

      // Always forced to Cinema theme even when parent is Paper.
      final playerCtx = tester.element(find.byKey(const Key('ev_tv_player_page')));
      expect(EvTheme.of(playerCtx).isPaper, isFalse);

      // Zero BackdropFilter or ImageFiltered (TV render rules).
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);

      // Top title & technical capsule.
      expect(find.text('绝命毒师'), findsOneWidget);
      expect(find.text('115 直连 · 1080p · TrueHD 5.1 → 功放直通'), findsOneWidget);

      // Control islands present; Anime4K/PiP absent.
      expect(find.byKey(const Key('ev_tv_player_island_transport')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_tracks')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_drawer')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_island_output')), findsOneWidget);
      expect(find.text('S02E05'), findsOneWidget);
      expect(find.text('CH03'), findsOneWidget);
      expect(find.text('1.0×'), findsOneWidget);
      expect(find.text('功放'), findsOneWidget);

      // Move focus right from playPause -> fwd10 so fwd10 is remembered.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.fwd10);
      expect(idle.activityCalls, greaterThan(0));

      // Wait 5s auto-hide + 600ms fade-out animation: controls must unmount completely!
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_top_bar')), findsNothing);

      // While controls are hidden, Left/Right directly seeks ±10s without waking full HUD.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      expect(session.seekBys, [const Duration(seconds: 10)]);
      expect(find.byKey(const Key('ev_tv_seek_fx_right')), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);

      // Wait for seek feedback to complete and unmount.
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const Key('ev_tv_seek_fx_right')), findsNothing);

      // Press Down/OK to wake controls: focus returns to remembered button (fwd10).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsOneWidget);
      expect(state.controller.lastControlButtonId, EvTvPlayerButtonId.fwd10);
    });

    testWidgets('hides Episodes for movies and Chapters when chapters list is empty', (tester) async {
      configure4kTv(tester);
      final session = _FakeSession(_sampleEpisodeSnapshot(isMovie: true, withChapters: false));
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(EvTvPlayerPage(session: session)));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_player_btn_episodes')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_chapters')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_btn_cast')), findsOneWidget);
    });

    testWidgets('scrubbing shows preview + hints, accelerates & throttles thumbnails, Back cancels without seeking, OK seeks', (tester) async {
      configure4kTv(tester);
      var now = DateTime(2026, 12, 1, 23, 12, 0);
      final session = _FakeSession(_sampleEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(
        EvTvPlayerPage(
          session: session,
          clock: () => now,
        ),
      ));
      await tester.pumpAndSettle();

      // Press Up to focus scrub bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_scrub_preview')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_scrub_hints')), findsOneWidget);
      expect(find.textContaining('回到 16:20'), findsOneWidget);

      // Press Right 5 times rapidly (every 50ms): should accelerate past 10s/step & throttle thumbnailAt.
      final initialThumbCount = session.thumbnailRequests.length;
      for (var i = 0; i < 5; i++) {
        now = now.add(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 50));
      }
      final state = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage));
      // 3 steps * 10s + 2 steps * 30s = +90s => 17:50
      expect(state.controller.scrubTarget.value, const Duration(minutes: 17, seconds: 50));
      // Throttled: strictly fewer thumbnail requests than rapid steps.
      expect(session.thumbnailRequests.length - initialThumbCount, lessThan(5));

      // Press Back: cancels scrub, restores origin time, does NOT call session.seek.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(session.seeks, isEmpty);
      expect(state.controller.scrubTarget.value, isNull);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsOneWidget);

      // Focus scrub bar again, step +10s, press OK -> commits session.seek!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      now = now.add(const Duration(seconds: 2));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.seeks, [const Duration(minutes: 16, seconds: 30)]);
    });

    testWidgets('pause card appears after 1.5s of paused inactivity and dismisses on resume', (tester) async {
      configure4kTv(tester);
      final session = _FakeSession(_sampleEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(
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

      // After 1.5s inactivity -> pause card appears.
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

    testWidgets('audio output one-click toggle updates tech capsule, button label, and shows toast', (tester) async {
      configure4kTv(tester);
      const hdmi = AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi);
      const bt = AudioOutputDevice(id: 'bt_xm5', name: 'Sony WH-1000XM5', kind: AudioOutputKind.bluetooth);
      final session = _FakeSession(_sampleEpisodeSnapshot());
      session.onToggleAudioOutput = () async {
        final cur = session.snapshot.audioOutput.current;
        if (cur?.kind == AudioOutputKind.hdmi) {
          session.emit(session._copyWith(
            audioOutput: const AudioOutputSnapshot(
              switchingSupported: true,
              current: bt,
              devices: [hdmi, bt],
              delivery: AudioDelivery.decoded,
              lastBluetoothDeviceId: 'bt_xm5',
              lastBluetoothDeviceName: 'Sony WH-1000XM5',
            ),
          ));
        } else {
          session.emit(session._copyWith(
            audioOutput: const AudioOutputSnapshot(
              switchingSupported: true,
              current: hdmi,
              devices: [hdmi, bt],
              delivery: AudioDelivery.passthrough,
              lastBluetoothDeviceId: 'bt_xm5',
              lastBluetoothDeviceName: 'Sony WH-1000XM5',
            ),
          ));
        }
      };
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(EvTvPlayerPage(session: session)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_tv_player_btn_audio_output')));
      await tester.pumpAndSettle();

      expect(session.toggleAudioOutputCalls, 1);
      expect(find.text('115 直连 · 1080p · TrueHD 5.1 → 本机解码 · 蓝牙耳机'), findsOneWidget);
      expect(find.text('WH-1000XM5'), findsOneWidget);
      expect(find.text('已切到 Sony WH-1000XM5'), findsOneWidget);
      expect(find.text('本机解码为立体声 · 再按一下切回功放'), findsOneWidget);

      // Toggle back to HDMI passthrough.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_audio_output')));
      await tester.pumpAndSettle();
      expect(session.toggleAudioOutputCalls, 2);
      expect(find.text('115 直连 · 1080p · TrueHD 5.1 → 功放直通'), findsOneWidget);
      expect(find.text('功放'), findsOneWidget);
    });
  });

  group('EvTvPlayerPage — C3.3 Skip Intro & C3.2 Full Remote Credits Flow', () {
    testWidgets('C3.3: skip intro slides in with auto-focus and OK calls session.skipIntro()', (tester) async {
      configure4kTv(tester);
      final session = _FakeSession(_sampleEpisodeSnapshot(
        position: const Duration(seconds: 20),
        introRange: const TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 95)),
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(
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
      configure4kTv(tester);
      final session = _FakeSession(_sampleEpisodeSnapshot(phase: PlaybackPhase.preparing));
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(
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
      session.emit(session._copyWith(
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
      session.emit(session._copyWith(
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
      configure4kTv(tester);
      final session = _FakeSession(_sampleEpisodeSnapshot(
        creditsPrompt: CreditsPromptState.countingDown,
      ));
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(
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
  });

  group('EvTvPlayerPage — Back unwinding, Error retry, Subtitles & W3.2/W3.3 slots', () {
    testWidgets('progressive Back via keyboard & EvMenuChannel unwinds menu -> controls -> exit', (tester) async {
      configure4kTv(tester);
      var closed = 0;
      final session = _FakeSession(_sampleEpisodeSnapshot());
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(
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

    testWidgets('opening error card supports 115 rate-limit countdown & OK retry', (tester) async {
      configure4kTv(tester);
      final session = _FakeSession(_sampleEpisodeSnapshot(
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

      await tester.pumpWidget(wrapPlayer(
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

    testWidgets('subtitles reposition on controls/menu/drawer and W3.3 learning slots plug in cleanly', (tester) async {
      configure4kTv(tester);
      final subPanel = _FakeSubtitlePanel(const SubtitleSnapshot(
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
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        subtitles: _FakeSubtitles(subPanel),
      );
      final session = _FakeSession(_sampleEpisodeSnapshot(subtitleOverlayId: 'sub_zh'));
      addTearDown(() async {
        await session.close();
        await subPanel.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(wrapPlayer(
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

    testWidgets('subtitle fontScale/timeOffset take live effect, buffering exits on single Back, low-freq notifiers ignore position ticks, and toast retains content during fade-out', (tester) async {
      configure4kTv(tester);
      final subPanel = _FakeSubtitlePanel(const SubtitleSnapshot(
        generation: 1, selectedTrackId: 'sub_zh',
        cues: [
          SubtitleCue(id: 'c1', start: Duration(minutes: 16), end: Duration(minutes: 16, seconds: 10), text: 'First line', translation: '第一句'),
          SubtitleCue(id: 'c2', start: Duration(minutes: 16, seconds: 20), end: Duration(minutes: 16, seconds: 30), text: 'Second line', translation: '第二句'),
        ],
      ));
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(subPanel));
      final session = _FakeSession(_sampleEpisodeSnapshot(
        position: const Duration(minutes: 16, seconds: 22), subtitleOverlayId: 'sub_zh',
      ));
      addTearDown(() async { await session.close(); await subPanel.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(wrapPlayer(EvTvPlayerPage(session: session, services: services)));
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
        session.emit(session._copyWith(position: Duration(minutes: 16, seconds: 22 + s)));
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
      final bufSession = _FakeSession(_sampleEpisodeSnapshot(phase: PlaybackPhase.buffering));
      addTearDown(bufSession.close);
      await tester.pumpWidget(wrapPlayer(EvTvPlayerPage(
        key: const Key('buf_player'), session: bufSession, initialControlsVisible: true, onClose: () => closed++,
      )));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_opening')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closed, 1);
    });

    testWidgets('C1.33 each embedded and external text selection renders only its own cue', (tester) async {
      configure4kTv(tester);
      const tracks = [
        PlaybackTrack(id: 'en', name: 'English', language: 'eng', source: PlaybackTrackSource.embedded, format: 'MOV_TEXT'),
        PlaybackTrack(id: 'ja', name: 'Japanese', language: 'jpn', source: PlaybackTrackSource.embedded, format: 'MOV_TEXT'),
        PlaybackTrack(id: 'zh', name: 'Chinese', language: 'zho', source: PlaybackTrackSource.embyExternal, format: 'SRT'),
        PlaybackTrack(id: 'ru', name: 'Russian', language: 'rus', source: PlaybackTrackSource.embyExternal, format: 'SRT'),
      ];
      const texts = ['English line', '日本語の台詞', '中文字幕', 'Русская строка'];
      final subPanel = _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1));
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final session = _FakeSession(_sampleEpisodeSnapshot());
      addTearDown(() async {
        await session.close(); await subPanel.close(); await prefs.close(); await accounts.close();
      });
      await tester.pumpWidget(wrapPlayer(EvTvPlayerPage(
        session: session,
        services: EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(subPanel)),
      )));
      await tester.pumpAndSettle();
      for (var index = 0; index < tracks.length; index++) {
        final track = tracks[index];
        session.emit(session._copyWith(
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
      configure4kTv(tester);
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
      final chapThumb = _FakeArt('chap_3');
      final landThumb = _FakeArt('land_still');
      final session = _FakeSession(_sampleEpisodeSnapshot(
        position: const Duration(minutes: 16, seconds: 20),
      )).also((s) {
        s.returnNullThumbnail = true;
        s.emit(s._copyWith(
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
      });
      addTearDown(session.close);

      await tester.pumpWidget(wrapPlayer(EvTvPlayerPage(
        session: session,
        art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: landThumb)])),
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      expect(ctrl.customTextSubtitleActive, isTrue);
      expect(session.captureCalls.last, (enabled: true, hideNative: true));
      expect(find.text('Hello there!'), findsOneWidget);

      // Switch to PGS bitmap track -> releases capture & does not take over in normal mode.
      session.emit(session._copyWith(selectedSubtitleId: 'sub_pgs'));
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
      session.emit(session._copyWith(selectedSubtitleId: 'sub_srt'));
      await tester.pump();
      expect(session.captureCalls.last, (enabled: true, hideNative: true));
      session.emit(session._copyWith(clearSelectedSubtitle: true));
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

extension _Also<T> on T {
  T also(void Function(T it) fn) {
    fn(this);
    return this;
  }
}
