import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:moonfin/playback/mpv_player_registry.dart';
import 'package:moonfin/util/app_exit.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/playback/playback_events.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_credits_overlay.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_player_toast.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeArt implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _FakeArt(this.id) : cacheKey = 'p5_$id', image = MemoryImage(_kPngBytes);
  @override final String id, cacheKey;
  @override final ImageProvider<Object> image;
  @override double? get aspectRatio => 16 / 9;
  @override int? get width => 1;
  @override int? get height => 1;
}

class _TestSession implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  int skipIntroCalls = 0;

  @override
  Future<void> skipIntro() async {
    skipIntroCalls++;
    final range = _snapshot.introRange;
    if (_snapshot.canSkipIntro && range != null) {
      emit(_copy(position: range.end));
    }
  }
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}

  _TestSession(this._snapshot, {this.onThumbnail, this.onClose});
  final Future<void> Function()? onClose;

  PlaybackSnapshot _snapshot;
  final Future<ThumbnailFrame?> Function(Duration position)? onThumbnail;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast();

  final List<Duration> seekByCalls = [];
  final List<Duration> seekCalls = [];
  final List<double> volumeCalls = [];
  final List<bool> muteCalls = [];
  final List<double> speedCalls = [];
  final List<VideoZoomMode> zoomCalls = [];
  final List<bool> fullscreenCalls = [];
  final List<bool> anime4kCalls = [];
  final List<double?> compareSplits = [];
  final List<bool> playNextFinish = [];
  int pauseCalls = 0, resumeCalls = 0, retryOpenCalls = 0, dismissCreditsCalls = 0, closeCalls = 0;

  @override PlaybackSnapshot get snapshot => _snapshot;
  @override Stream<PlaybackSnapshot> get changes => _ctrl.stream;

  void emit(PlaybackSnapshot next) {
    _snapshot = next;
    _ctrl.add(next);
  }

  @override Widget videoSurface({Key? key}) => ColoredBox(key: key ?? const Key('fake_video'), color: const Color(0xFF101018));
  @override Future<void> resume() async { resumeCalls++; emit(_copy(phase: PlaybackPhase.playing)); }
  @override Future<void> pause() async { pauseCalls++; emit(_copy(phase: PlaybackPhase.paused)); }
  @override Future<void> seek(Duration pos) async { seekCalls.add(pos); emit(_copy(position: pos)); }
  @override Future<void> seekBy(Duration delta) async { seekByCalls.add(delta); emit(_copy(position: _snapshot.position + delta)); }
  @override Future<void> setVolume(double fraction) async { volumeCalls.add(fraction); emit(_copy(volume: fraction)); }
  @override Future<void> setMuted(bool muted) async { muteCalls.add(muted); emit(_copy(muted: muted)); }
  @override Future<void> setPlaybackSpeed(double speed) async { speedCalls.add(speed); emit(_copy(playbackSpeed: speed)); }
  @override Future<void> setZoomMode(VideoZoomMode mode) async { zoomCalls.add(mode); emit(_copy(zoomMode: mode)); }
  @override Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {}
  @override Future<void> selectAudio(String trackId) async => emit(_copy(selectedAudioId: trackId));
  @override Future<void> selectSubtitle(String? trackId) async => emit(_copy(selectedSubtitleId: trackId, clearSub: trackId == null));
  @override Future<void> selectSecondarySubtitle(String? trackId) async => emit(_copy(secondarySubtitleId: trackId, clearSecondary: trackId == null));
  @override Future<void> setAnime4k(bool enabled) async => anime4kCalls.add(enabled);
  @override Future<void> setAnime4kComparison(double? split) async => compareSplits.add(split);
  @override Future<void> setPictureInPicture(bool enabled) async => emit(_copy(pip: enabled));
  @override Future<void> setFullscreen(bool enabled) async { fullscreenCalls.add(enabled); emit(_copy(fullscreen: enabled)); }
  @override Future<void> playNext({bool finishCurrent = false}) async => playNextFinish.add(finishCurrent);
  @override Future<void> dismissCreditsPrompt() async { dismissCreditsCalls++; emit(_copy(creditsPrompt: CreditsPromptState.dismissed)); }
  @override Future<ThumbnailFrame?> thumbnailAt(Duration position) async => onThumbnail != null ? onThumbnail!(position) : null;
  @override Future<void> retryOpen() async { retryOpenCalls++; emit(_copy(phase: PlaybackPhase.preparing)); }
  @override Future<void> close() async { closeCalls++; await onClose?.call(); await _ctrl.close(); }

  PlaybackSnapshot _copy({
    int? generation,
    PlaybackPhase? phase,
    Duration? position,
    double? volume,
    bool? muted,
    double? playbackSpeed,
    VideoZoomMode? zoomMode,
    PlaybackStats? stats,
    String? selectedAudioId,
    String? selectedSubtitleId,
    bool clearSub = false,
    String? secondarySubtitleId,
    bool clearSecondary = false,
    ({int revision, String message})? subtitleSelectionNotice,
    bool? pip,
    bool? fullscreen,
    CreditsPromptState? creditsPrompt,
    TimeRange? introRange,
    bool clearIntro = false,
    Anime4kSnapshot? anime4k,
  }) => PlaybackSnapshot(
    generation: generation ?? _snapshot.generation,
    target: _snapshot.target,
    item: _snapshot.item,
    phase: phase ?? _snapshot.phase,
    firstFrameLatency: _snapshot.firstFrameLatency,
    position: position ?? _snapshot.position,
    duration: _snapshot.duration,
    bufferedUntil: _snapshot.bufferedUntil,
    quality: _snapshot.quality,
    chapters: _snapshot.chapters,
    audioTracks: _snapshot.audioTracks,
    subtitleTracks: _snapshot.subtitleTracks,
    selectedAudioId: selectedAudioId ?? _snapshot.selectedAudioId,
    selectedSubtitleId: clearSub ? null : (selectedSubtitleId ?? _snapshot.selectedSubtitleId),
    secondarySubtitleId: clearSecondary ? null : (secondarySubtitleId ?? _snapshot.secondarySubtitleId),
    subtitleSelectionNotice: subtitleSelectionNotice,
    volume: volume ?? _snapshot.volume,
    muted: muted ?? _snapshot.muted,
    playbackSpeed: playbackSpeed ?? _snapshot.playbackSpeed,
    zoomMode: zoomMode ?? _snapshot.zoomMode,
    stats: stats ?? _snapshot.stats,
    nextEpisode: _snapshot.nextEpisode,
    creditsPrompt: creditsPrompt ?? _snapshot.creditsPrompt,
    introRange: clearIntro ? null : (introRange ?? _snapshot.introRange),
    fullscreenSupported: true,
    fullscreen: fullscreen ?? _snapshot.fullscreen,
    pictureInPictureSupported: true,
    pictureInPicture: pip ?? _snapshot.pictureInPicture,
    anime4k: anime4k ?? _snapshot.anime4k,
  );
}

class _TestPlayback implements EmbyViewPlayback {
  _TestPlayback(this.session);
  final _TestSession session;
  @override Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
  @override PlaybackSession open(PlayTarget target) => session;
}

class _TestSubtitlePanel implements SubtitlePanel {
  _TestSubtitlePanel(this._snap, {this.onSearch});
  SubtitleSnapshot _snap;
  final Future<List<SubtitleSearchGroup>> Function(String? text)? onSearch;
  final _ctrl = StreamController<SubtitleSnapshot>.broadcast();
  int closeCalls = 0;

  @override SubtitleSnapshot get snapshot => _snap;
  @override Stream<SubtitleSnapshot> get changes => _ctrl.stream;
  void emit(SubtitleSnapshot next) { _snap = next; _ctrl.add(next); }

  @override Future<List<SubtitleSearchGroup>> search(String? text) async => onSearch != null ? onSearch!(text) : const [];
  @override Future<void> useCandidate(SubtitleCandidate candidate) async {}
  @override Future<void> startAi() async {}
  @override Future<void> cancelAi() async {}
  @override Future<void> translate(String trackId) async {}
  @override Future<void> align(String trackId) async {}
  @override Future<void> retrySave(String trackId) async {}
  @override Future<void> close() async { closeCalls++; await _ctrl.close(); }
}

class _TestSubtitles implements EmbyViewSubtitles {
  _TestSubtitles(this.panel, {this.onQuoteSeason});
  final _TestSubtitlePanel panel;
  final Future<SeasonQuote> Function(String seriesId, String seasonId)? onQuoteSeason;
  int bindCalls = 0;
  @override SubtitlePanel bind(PlaybackSession session) { bindCalls++; return panel; }
  @override Future<SubtitleAvailability> availability(String itemId) async => const SubtitleAvailability();
  @override Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) async =>
      onQuoteSeason != null ? onQuoteSeason!(seriesId, seasonId) : throw UnimplementedError();
  @override Future<String> queueSeason(SeasonQuote quote) async => throw UnimplementedError();
  @override Future<AiUsage> usage() async => const AiUsage(month: '2026-11');
  @override Stream<List<SeasonJob>> get jobs => const Stream.empty();
  @override Future<void> cancelJob(String jobId, {String? episodeId}) async {}
  @override bool get supportsLocalAsr => true;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async => const MediaDirectoryVerification();

}

class _StubPrefs implements EmbyViewPreferences {
  _StubPrefs([this._current = const LocalPreferences()]);
  final LocalPreferences _current;
  @override LocalPreferences get current => _current;
  @override Stream<LocalPreferences> get changes => const Stream.empty();
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubAccounts implements EmbyViewAccounts {
  @override AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'alice', displayName: 'Alice'),
    profiles: [AccountProfile(id: 'alice', displayName: 'Alice')],
  );
  @override Stream<AccountSnapshot> get changes => const Stream.empty();
  @override Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override Future<Uri?> probeAndFailover({Duration timeout = const Duration(seconds: 5)}) async => null;
  @override Future<void> retryConnection() async {}
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubDetailData implements EmbyViewData {
  _StubDetailData(this.itemDetail);
  final MediaDetail itemDetail;

  @override Future<List<ZoneTile>> zones() async => const [];
  @override Future<MediaDetail> detail(String itemId) async => itemDetail;
  @override Future<List<PersonCredit>> people(String itemId) async => const [];
  @override Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => const [];
  @override Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();
  @override Future<MediaQuality?> quality(String itemId) async => itemDetail.card.quality;
  @override Future<List<SeasonSummary>> seasons(String seriesId) async => const [];
  @override Future<List<SafeEpisodeStill>> safeEpisodeStills(String seriesId) async => const [];
  @override Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async => const SeasonEpisodes(
    season: SeasonSummary(id: 'sea1', number: 1, name: '第 1 季', total: 0),
    episodes: [],
    playedCount: 0,
  );
  @override Future<void> setFavorite(String itemId, bool favorite) async {}
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

// Japanese audio with Chinese subtitles auto-enters learning mode; pass a null
// [audioLanguage] for plain playback.
PlaybackSnapshot _initialSnap({String? audioLanguage = 'ja'}) {
  const ep9 = MediaCard(
    id: 'ep9', kind: MediaKind.episode, title: '出征的号角', seriesId: 's1', seasonId: 'sea1', episodeNumber: 9,
    duration: Duration(minutes: 24), overview: '决战前夜的故事。',
    quality: MediaQuality(origin: MediaOrigin.direct115, resolution: '1080p'),
  );
  const ep10 = MediaCard(id: 'ep10', kind: MediaKind.episode, title: '山脊破晓', seriesId: 's1', seasonId: 'sea1', episodeNumber: 10, overview: '新的黎明。');
  return PlaybackSnapshot(
    generation: 1,
    target: const PlayTarget(itemId: 'ep9', seriesId: 's1', seasonId: 'sea1', episodeNumber: 9),
    item: ep9,
    phase: PlaybackPhase.preparing,
    position: const Duration(minutes: 5),
    duration: const Duration(minutes: 24),
    bufferedUntil: const Duration(minutes: 12),
    nextEpisode: ep10,
    volume: 0.7,
    audioTracks: [PlaybackTrack(id: 'ja', name: '日语', language: audioLanguage, source: PlaybackTrackSource.embedded)],
    subtitleTracks: const [PlaybackTrack(id: 'emb', name: '简体中文', language: 'zh', source: PlaybackTrackSource.embedded)],
    selectedAudioId: 'ja',
    selectedSubtitleId: 'emb',
  );
}

class _ExitTestPlayer extends Fake implements Player {
  bool disposed = false;
  @override
  Future<void> dispose() async { disposed = true; }
}

void main() {
  testWidgets('Mac next menu and button follow movies without showing episode selection', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel(EvMenuChannel.channelName);
    final messenger = tester.binding.defaultBinaryMessenger;
    final updates = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setNextEpisodeEnabled') updates.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    const first = MediaCard(id: 'm1', kind: MediaKind.movie, title: 'Movie A');
    const last = MediaCard(id: 'm2', kind: MediaKind.movie, title: 'Movie B');
    final session = _TestSession(const PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: 'm1'),
      phase: PlaybackPhase.playing,
      item: first,
      nextEpisode: last,
    ));
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(1440, 900)),
      child: Directionality(textDirection: TextDirection.ltr,
        child: EvThemeScope(themeMode: ThemeMode.cinema,
          child: EvPlayerPage(session: session, initialBarFocus: PlayerBarFocus.progress))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(updates, [true]);
    expect(find.byKey(const Key('ev_player_episodes')), findsNothing);
    await tester.tap(find.byKey(const Key('ev_player_next')));
    await tester.pump();
    expect(session.playNextFinish, hasLength(1));
    session.emit(const PlaybackSnapshot(
      generation: 2,
      target: PlayTarget(itemId: 'm2'),
      phase: PlaybackPhase.playing,
      previousEpisode: first,
      item: last,
    ));
    await tester.pump();
    expect(updates, [true, false]);
    expect(find.byKey(const Key('ev_player_next')), findsNothing);
    expect(find.byKey(const Key('ev_player_episodes')), findsNothing);
    session.emit(_initialSnap());
    await tester.pump();
    expect(updates, [true, false, true]);
    session.emit(const PlaybackSnapshot(
      generation: 2, target: PlayTarget(itemId: 'ep10'), phase: PlaybackPhase.playing,
    ));
    await tester.pump();
    expect(updates, [true, false, true, false]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(updates, [true, false, true, false, null]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('application exit waits for playback stop, shares close with route pop and notifies only after drain', (tester) async {
    final gate = Completer<void>();
    final session = _TestSession(_initialSnap(), onClose: () => gate.future);
    final playbackEvents = PlaybackEventBus();
    final services = EmbyViewServices(
      preferences: _StubPrefs(),
      accounts: _StubAccounts(),
      playback: _TestPlayback(session),
      playbackEvents: playbackEvents,
    );
    final stage = EvStageController();
    final immersion = Immersion(stage: stage, services: services);
    final shell = EvShellController();
    final events = <PlaybackEnded>[];
    final sub = services.playbackEvents!.ended.listen(events.add);
    addTearDown(() async {
      await sub.cancel();
      await playbackEvents.close();
      immersion.dispose();
      stage.dispose();
      shell.dispose();
    });
    final player = _ExitTestPlayer();
    MpvPlayerRegistry.instance.track(player);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: EvScope(services: services, stage: stage, immersion: immersion, shell: shell,
        child: Navigator(key: nav, onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (ctx, _, _) => GestureDetector(
            key: const Key('exit_play'),
            onTap: () => unawaited(EvPlayer.open(ctx, const PlayTarget(itemId: 'ep9'), builder: (_, _, {origin, art}) => const SizedBox.expand())),
            child: const Text('play'),
          ),
        )),
      ),
    ));
    await tester.tap(find.byKey(const Key('exit_play')));
    await tester.pumpAndSettle();

    final exiting = AppExit.prepareForExit();
    await tester.pump();
    expect(session.closeCalls, 1);
    expect(player.disposed, isFalse);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(session.closeCalls, 1);
    expect(events, isEmpty);
    expect(player.disposed, isFalse);

    gate.complete();
    await tester.pumpAndSettle();
    await exiting;
    expect(player.disposed, isTrue);
    expect(session.closeCalls, 1);
    expect(events.single.targets.first.itemId, 'ep9');
    expect(EvPlayer.isOpening, isFalse);
  });

  testWidgets('player panel dispatches sidecar overlay selection and clearing to playback session', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = _TestSession(const PlaybackSnapshot(
      generation: 1, target: PlayTarget(itemId: 'movie'), phase: PlaybackPhase.playing,
      selectedSubtitleId: 'primary',
      subtitleTracks: [
        PlaybackTrack(id: 'primary', name: '中文', source: PlaybackTrackSource.embedded, format: 'ass'),
        PlaybackTrack(id: 'secondary', name: 'English', source: PlaybackTrackSource.nas, format: 'srt', supportsSecondarySubtitle: true),
      ],
    ));
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1),
      child: Directionality(textDirection: TextDirection.ltr,
        child: EvThemeScope(themeMode: ThemeMode.cinema,
          child: EvPlayerPage(session: session, initialPanelOpen: true))),
    ));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('ev_sub_secondary_secondary'));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(session.snapshot.selectedSubtitleId, 'primary');
    expect(session.snapshot.secondarySubtitleId, 'secondary');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(session.snapshot.secondarySubtitleId, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('subtitle failure uses the existing toast once on the active playback', (tester) async {
    final session = _TestSession(_initialSnap()._withPhase(PlaybackPhase.playing));
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(textDirection: TextDirection.ltr,
          child: EvThemeScope(themeMode: ThemeMode.cinema,
            child: EvPlayerPage(session: session))),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    const notice = (revision: 1, message: '字幕加载失败，已切回 原轨');
    session.emit(session._copy(subtitleSelectionNotice: notice));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(notice.message), findsOneWidget);
    session.emit(session._copy(subtitleSelectionNotice: notice));
    await tester.pump();
    // The original learning hint would have expired by now. Its follow-up
    // must neither replace this error nor restart the toast lifetime.
    await tester.pump(const Duration(milliseconds: 2300));
    expect(find.text(notice.message), findsOneWidget);
    expect(tester.widget<EvPlayerToast>(find.byType(EvPlayerToast)).visible, isTrue);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(tester.widget<EvPlayerToast>(find.byType(EvPlayerToast)).visible, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('full EvPlayerPage lifecycle via entry.dart registration, controls, keyboard, credits, generation reset & Esc focus restore', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    expect(embyViewRegistration.stageFivePlayer, isNotNull);

    final session = _TestSession(_initialSnap(audioLanguage: null));
    final subPanel = _TestSubtitlePanel(const SubtitleSnapshot(generation: 1, cues: null));
    final subtitles = _TestSubtitles(subPanel);
    final playback = _TestPlayback(session);
    final playBtnFocus = FocusNode(debugLabel: 'detail_play_btn');
    addTearDown(playBtnFocus.dispose);

    final services = EmbyViewServices(
      preferences: _StubPrefs(),
      accounts: _StubAccounts(),
      playback: playback,
      subtitles: subtitles,
    );

    final stage = EvStageController();
    final immersion = Immersion(stage: stage, services: services);
    final shell = EvShellController();
    addTearDown(() {
      immersion.dispose();
      stage.dispose();
      shell.dispose();
    });

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvScope(
              services: services,
              stage: stage,
              immersion: immersion,
              shell: shell,
              child: Navigator(
                onGenerateRoute: (_) => PageRouteBuilder<void>(
                  pageBuilder: (ctx, _, _) => Center(
                    child: Focus(
                      focusNode: playBtnFocus,
                      autofocus: true,
                      child: GestureDetector(
                        key: const Key('detail_play_trigger'),
                        onTap: () => unawaited(EvPlayer.open(ctx, const PlayTarget(itemId: 'ep9'))),
                        child: const Text('播放'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(playBtnFocus.hasFocus, isTrue);

    // 1. Open stage five player through EvPlayer.open (opening shimmer repeats while preparing)
    await tester.tap(find.byKey(const Key('detail_play_trigger')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(EvPlayerPage), findsOneWidget);
    expect(subtitles.bindCalls, 1);
    expect(find.text('正在准备播放…'), findsOneWidget);

    // 2. First frame arrives -> opening overlay fades out -> OSD controls visible
    session.emit(session._copy(phase: PlaybackPhase.playing));
    await tester.pump(); // post-frame records latency
    await tester.pump(const Duration(milliseconds: 900));
    final openingOp = tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_player_opening')));
    expect(openingOp.opacity, 0.0);

    // 3. Controls start hidden (G3); pointer move brings them up, idle 3.2s hides them again.
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);

    final pointer = await tester.createGesture();
    await pointer.addPointer(location: const Offset(400, 400));
    await pointer.moveTo(const Offset(500, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isTrue);

    await tester.pump(const Duration(milliseconds: 3300));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);

    await pointer.moveTo(const Offset(520, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isTrue);

    // 4. Space pauses -> after 1.5s pause card appears -> Space resumes & hides card
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 700));
    expect(session.pauseCalls, 1);
    expect(tester.widget<AnimatedOpacity>(find.ancestor(of: find.byKey(const Key('ev_player_pause_card')), matching: find.byType(AnimatedOpacity)).first).opacity, 1.0);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 700));
    expect(session.resumeCalls, 1);
    expect(tester.widget<AnimatedOpacity>(find.ancestor(of: find.byKey(const Key('ev_player_pause_card')), matching: find.byType(AnimatedOpacity)).first).opacity, 0.0);

    // 5. Keyboard shortcuts: Left/Right seek (preview + commit on keyUp), Up/Down navigate bar (no volume), M mute, F fullscreen, -/=/0 speed
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pump(const Duration(milliseconds: 200));
    expect(session.seekCalls, isNotEmpty);
    expect(session.volumeCalls, isEmpty);
    expect(session.muteCalls, [true]);
    expect(session.fullscreenCalls, [true]);
    expect(session.speedCalls, [1.25, 1.0, 1.0]);

    // 6. Subtitle chip opens quick popover; tapping style opens full right panel; typing in search box does not trigger Space
    await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('ev_player_popover_subs')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_pop_sub_style')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isTrue);

    await tester.ensureVisible(find.byKey(const Key('ev_sub_search_input')));
    await tester.tap(find.byKey(const Key('ev_sub_search_input')));
    await tester.pump();
    final pausesBeforeType = session.pauseCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(session.pauseCalls, pausesBeforeType);
    // Esc blurs text input first, then next Esc closes panel
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isFalse);

    // 7. Anime4K active triggers compare sweep; Esc closes compare
    session.emit(session._copy(anime4k: const Anime4kSnapshot(
      supported: true, requested: true, state: Anime4kState.active,
      comparison: ComparisonState.available,
      originalSize: VideoSize(width: 1920, height: 1080),
      enhancedSize: VideoSize(width: 3840, height: 2160),
    )));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<IgnorePointer>(find.byKey(const Key('ev_anime4k_compare_overlay'))).ignoring, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<IgnorePointer>(find.byKey(const Key('ev_anime4k_compare_overlay'))).ignoring, isTrue);
    expect(session.compareSplits.last, isNull);

    // 8. Credits prompt: tap 看完片尾 calls dismissCreditsPrompt; re-entering countdown auto-calls playNext(finishCurrent: true)
    session.emit(session._copy(creditsPrompt: CreditsPromptState.countingDown));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));
    expect(find.byKey(const Key('ev_credits_stay')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_credits_stay')));
    await tester.pump();
    expect(session.dismissCreditsCalls, 1);

    // Generation 2 resets state and runs credits countdown to 0
    session.emit(session._copy(generation: 2, phase: PlaybackPhase.playing, creditsPrompt: CreditsPromptState.countingDown));
    await tester.pump(); // post-frame
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 600));
    expect(session.playNextFinish, [true]);
    session.emit(session._copy(creditsPrompt: CreditsPromptState.hidden));
    await tester.pump();

    // 9. Esc hides bar first (shown when credits ended), then exits fullscreen without closing player!
    expect(session.snapshot.fullscreen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(session.snapshot.fullscreen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(session.snapshot.fullscreen, isFalse);
    expect(find.byType(EvPlayerPage), findsOneWidget);
    expect(session.closeCalls, 0);

    // 10. Next Esc hides bar (shown after exiting fullscreen), following Esc exits player, closes session & subtitle panel, restores play button focus
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EvPlayerPage), findsNothing);
    expect(session.closeCalls, 1);
    expect(subPanel.closeCalls, 1);
    expect(playBtnFocus.hasFocus, isTrue);
  });

  testWidgets('P0 regression: buildStageFourTestShell detail mouse click inherits paper theme & subtitles in root Navigator and restores play button focus on Esc', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final bg = _FakeArt('detail_bg');
    final movieCard = MediaCard(
      id: 'm1', kind: MediaKind.movie, title: '纸面影院测试片', year: 2026,
      duration: const Duration(minutes: 120), overview: '测试从详情页点击播放按钮进入播放器。',
      quality: const MediaQuality(origin: MediaOrigin.nasLocal, resolution: '4K'),
      art: CardArtwork(
        stage: ArtworkPlan(layers: [ArtworkLayer(source: bg, fit: ArtworkFit.cover)], fallbackTitle: '纸面影院测试片'),
        backdrops: [bg],
      ),
    );
    final detail = MediaDetail(card: movieCard, playTarget: const PlayTarget(itemId: 'm1'));
    final session = _TestSession(_initialSnap()._withPhase(PlaybackPhase.playing));
    final subPanel = _TestSubtitlePanel(const SubtitleSnapshot(generation: 1, cues: null));
    final subtitles = _TestSubtitles(subPanel);
    final services = EmbyViewServices(
      sessionId: 'sess-p0-paper',
      preferences: _StubPrefs(const LocalPreferences(theme: ThemeMode.paper, detailTrailerDelay: null, themeMusic: false)),
      accounts: _StubAccounts(),
      data: _StubDetailData(detail),
      playback: _TestPlayback(session),
      subtitles: subtitles,
    );

    // Mount buildStageFourTestShell UNDER root Navigator (matching real app router topology).
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => buildStageFourTestShell(services: services, initialDetailId: 'm1'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(EvDetailPage), findsOneWidget);
    expect(find.byKey(const Key('ev_detail_play_btn')), findsOneWidget);

    // Ensure play button is NOT focused before mouse tap.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    bool isPlayBtnFocused() {
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx == null) return false;
      var matched = false;
      if (ctx.widget.key == const Key('ev_detail_play_btn')) return true;
      ctx.visitAncestorElements((el) {
        if (el.widget.key == const Key('ev_detail_play_btn')) {
          matched = true;
          return false;
        }
        return true;
      });
      return matched;
    }
    expect(isPlayBtnFocused(), isFalse);

    // Mouse tap directly on unfocused ev_detail_play_btn -> EvPlayer.open on root Navigator.
    await tester.tap(find.byKey(const Key('ev_detail_play_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.byType(EvPlayerPage), findsOneWidget);
    expect(subtitles.bindCalls, 1);
    final playerEl = tester.element(find.byType(EvPlayerPage));
    expect(EvTheme.of(playerEl).isPaper, isTrue);

    // Verify player stays cinema-styled (#F5F5F7 play button) even when launched from paper theme.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 300));
    final playBox = tester.widget<AnimatedContainer>(
      find.descendant(of: find.byKey(const Key('ev_player_play_pause')), matching: find.byType(AnimatedContainer)),
    );
    expect((playBox.decoration as BoxDecoration).color, const Color(0xFFF5F5F7));

    await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('ev_player_popover_subs')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_pop_sub_style')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byKey(const Key('ev_ai_card')), findsOneWidget);
    expect(find.byKey(const Key('ev_sub_online_search')), findsOneWidget);

    // Esc closes panel -> second Esc hides control bar -> third Esc exits player -> focus returns to ev_detail_play_btn.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(EvPlayerPage), findsNothing);
    expect(find.byType(EvDetailPage), findsOneWidget);
    expect(isPlayBtnFocused(), isTrue);
  });

  testWidgets('P0/P1 regression: closing panel with mouse while search input focused immediately restores Space & Esc player shortcuts', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = _TestSession(_initialSnap()._withPhase(PlaybackPhase.playing));
    final subPanel = _TestSubtitlePanel(const SubtitleSnapshot(generation: 1, cues: null));
    final subtitles = _TestSubtitles(subPanel);
    var closed = 0;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(
              session: session,
              subtitles: subtitles,
              initialPanelOpen: true,
              initialPanelTab: 'subs',
              onClose: () => closed++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    // Focus the search box inside the panel.
    await tester.ensureVisible(find.byKey(const Key('ev_sub_search_input')));
    await tester.tap(find.byKey(const Key('ev_sub_search_input')));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_sub_search_focus');

    // Close panel via mouse click on ev_panel_close (not Esc).
    await tester.tap(find.byKey(const Key('ev_panel_close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    // Space and Esc must work immediately on the main player (first Esc hides bar, second exits).
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(session.pauseCalls, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, 1);
  });

  testWidgets('P1 regression: generation switch with same duration clears thumbnail, filters stale subtitle/AI snapshot, cancels in-flight requests, and triggers compare sweep when comparison becomes available', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final thumbCompleters = <Completer<ThumbnailFrame?>>[];
    final searchCompleters = <Completer<List<SubtitleSearchGroup>>>[];
    final quoteCompleters = <Completer<SeasonQuote>>[];

    final session = _TestSession(
      _initialSnap()._withPhase(PlaybackPhase.playing),
      onThumbnail: (_) {
        final c = Completer<ThumbnailFrame?>();
        thumbCompleters.add(c);
        return c.future;
      },
    );
    const gen1Cue = SubtitleCue(
      id: 'g1c1', start: Duration(minutes: 4), end: Duration(minutes: 6),
      text: 'Old line', translation: '旧集对白不应残留',
    );
    final subPanel = _TestSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'ai_1',
        tracks: [SubtitleTrackState(trackId: 'ai_1', origin: SubtitleOrigin.ai, active: true)],
        ai: AiRun(
          generation: 1, state: AiRunState.generating, startedAt: Duration(minutes: 4),
          coverageEnd: Duration(minutes: 10), cues: [gen1Cue],
        ),
        cues: null,
      ),
      onSearch: (_) {
        final c = Completer<List<SubtitleSearchGroup>>();
        searchCompleters.add(c);
        return c.future;
      },
    );
    final subtitles = _TestSubtitles(
      subPanel,
      onQuoteSeason: (_, _) {
        final c = Completer<SeasonQuote>();
        quoteCompleters.add(c);
        return c.future;
      },
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(session: session, subtitles: subtitles, initialPanelOpen: true),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Trigger scrub bar hover thumbnail and resolve it on gen 1.
    final scrubRect = tester.getRect(find.byKey(const Key('ev_player_scrub_bar')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(Offset(scrubRect.left + scrubRect.width * 0.4, scrubRect.top + 8));
    await tester.pump(const Duration(milliseconds: 50));
    expect(thumbCompleters, isNotEmpty);
    thumbCompleters.first.complete(ThumbnailFrame(image: _FakeArt('gen1_thumb'), position: const Duration(minutes: 9)));
    await tester.pump();
    expect(find.byKey(const ValueKey('ev_trick_img_p5_gen1_thumb')), findsOneWidget);

    // Start in-flight season quote on gen 1 (and auto-search is also pending on gen 1).
    await tester.ensureVisible(find.byKey(const Key('ev_ai_season')));
    await tester.tap(find.byKey(const Key('ev_ai_season')));
    await tester.pump();
    expect(quoteCompleters.length, 1);
    expect(searchCompleters.length, 1);
    expect(find.byKey(const Key('ev_player_aurora')), findsOneWidget);

    // Advance to generation 2 with the EXACT SAME 24m duration (no gen-2 subtitle snapshot emitted yet).
    session.emit(session._copy(generation: 2, phase: PlaybackPhase.playing));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Gen-1 thumbnail cleared, gen-1 aurora & AI generating state filtered out, quoting indicator reset.
    expect(find.byKey(const ValueKey('ev_trick_img_p5_gen1_thumb')), findsNothing);
    expect(find.byKey(const Key('ev_player_aurora')), findsNothing);
    expect(find.text('未开启'), findsOneWidget);
    expect(find.text('正在估算整季费用…'), findsNothing);

    // Completing stale gen-1 search & quoteSeason futures MUST NOT pollute gen-2 UI.
    searchCompleters.first.complete(const [
      SubtitleSearchGroup(
        source: SubtitleSource.xunlei,
        candidates: [SubtitleCandidate(id: 'stale1', source: SubtitleSource.xunlei, name: '旧集幽灵字幕')],
      ),
    ]);
    quoteCompleters.first.complete(const SeasonQuote(
      id: 'stale_q', seriesId: 's1', seasonId: 'sea1', seasonName: '旧季报价',
      episodeIds: ['ep1'], completedCount: 0, pendingCount: 1, estimatedCostMicros: 100000, budget: BudgetState.available,
    ));
    await tester.pump();
    expect(find.text('旧集幽灵字幕'), findsNothing);
    expect(find.byKey(const Key('ev_ai_season_quote')), findsNothing);

    // Anime4K active with unavailable comparison first, then comparison becomes available -> triggers auto-sweep once.
    session.emit(session._copy(
      generation: 2,
      anime4k: const Anime4kSnapshot(supported: true, requested: true, state: Anime4kState.active, comparison: ComparisonState.unavailable),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<IgnorePointer>(find.byKey(const Key('ev_anime4k_compare_overlay'))).ignoring, isTrue);

    session.emit(session._copy(
      generation: 2,
      anime4k: const Anime4kSnapshot(supported: true, requested: true, state: Anime4kState.active, comparison: ComparisonState.available),
    ));
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.widget<IgnorePointer>(find.byKey(const Key('ev_anime4k_compare_overlay'))).ignoring, isFalse);
  });

  testWidgets('dismissing credits via 看完片尾 shows OSD controls immediately and auto-hides after 3.2s idle', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = _TestSession(_initialSnap()._withPhase(PlaybackPhase.playing));

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(session: session),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    // Wait past 3.2s idle so controls auto-hide before credits prompt arrives.
    await tester.pump(const Duration(milliseconds: 3400));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);

    // Enter credits countdown -> controls stay hidden during credits.
    session.emit(session._copy(creditsPrompt: CreditsPromptState.countingDown));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);

    // Click 看完片尾 -> controls & logo/title appear immediately.
    await tester.tap(find.byKey(const Key('ev_credits_stay')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(session.dismissCreditsCalls, 1);
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isTrue);

    // After 3.2s idle, controls auto-hide again.
    await tester.pump(const Duration(milliseconds: 3300));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);
  });

  testWidgets('Esc and EvMenuAction.back close open player settings panel first even when focus left player node', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = _TestSession(_initialSnap()._withPhase(PlaybackPhase.playing));
    var closed = 0;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(
              session: session,
              initialPanelOpen: true,
              initialPanelTab: 'video',
              onClose: () => closed++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Simulate focus leaving EvPlayerPage's FocusNode (e.g. rootScope / PlatformView / mouse click).
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    // First Esc must close the panel without exiting playback.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 200));
    expect(closed, 0);
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isFalse);

    // Re-open panel via subtitle popover -> style and trigger EvMenuAction.back via shell controller: still closes panel first.
    await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const Key('ev_pop_sub_style')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isTrue);

    final shell = EvShellController();
    addTearDown(shell.dispose);
    expect(shell.handleMenuAction(EvMenuAction.back), isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    expect(closed, 0);
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isFalse);

    // Next Esc hides bar, following Esc exits playback.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, 1);
  });

  testWidgets('control bar sheet button opens bottom sheet chapters tab and tapping a chapter seeks session', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final base = _initialSnap()._withPhase(PlaybackPhase.playing);
    final session = _TestSession(
      PlaybackSnapshot(
        generation: base.generation,
        target: base.target,
        item: base.item,
        phase: PlaybackPhase.playing,
        position: const Duration(minutes: 3),
        duration: base.duration,
        bufferedUntil: base.bufferedUntil,
        chapters: const [
          ChapterMark(start: Duration.zero, name: 'Intro'),
          ChapterMark(start: Duration(minutes: 2), name: 'Chapter 2'),
          ChapterMark(start: Duration(minutes: 12), name: '决战时刻'),
        ],
        audioTracks: base.audioTracks,
        subtitleTracks: base.subtitleTracks,
        selectedAudioId: base.selectedAudioId,
        selectedSubtitleId: base.selectedSubtitleId,
      ),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(session: session),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 250));
    if (find.byKey(const Key('ev_player_more')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('ev_player_more')));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.byKey(const Key('ev_player_chapters')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_bottom_sheet')), findsOneWidget);
    expect(find.byKey(const Key('ev_sheet_pane_chapters')), findsOneWidget);
    expect(find.text('1 · 片头'), findsOneWidget);
    expect(find.text('2 · 第 2 章'), findsOneWidget);
    expect(find.text('3 · 决战时刻'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_sheet_chapter_2')));
    await tester.pump();
    expect(session.seekCalls, [const Duration(minutes: 12)]);
    expect(find.text('已跳转至 12:00'), findsOneWidget);

    // Opening subtitle popover closes bottom sheet; style opens right panel with single-title header.
    await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
    await tester.pumpAndSettle();
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isFalse);
    await tester.tap(find.byKey(const Key('ev_pop_sub_style')));
    await tester.pumpAndSettle();
    expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isTrue);
    expect(find.byKey(const Key('ev_panel_title')), findsOneWidget);
    expect(find.text('字幕 · 更多'), findsOneWidget);
    expect(find.byKey(const Key('ev_panel_tab_subs')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('screen lock blocks Escape from exiting player until unlocked', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = _TestSession(_initialSnap()._withPhase(PlaybackPhase.playing));
    var popped = false;

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => PopScope(
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) popped = true;
            },
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              child: EvPlayerPage(session: session),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    // Engage screen lock via the left-center player lock button (show bar first).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_player_lock')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('ev_lock_layer')), findsOneWidget);

    // Pressing Escape while locked must NOT exit player; the unlock prompt shows instead.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 200));
    expect(popped, isFalse);
    expect(find.byType(EvPlayerPage), findsOneWidget);
    expect(find.text('画面已锁定'), findsOneWidget);
    expect(
      tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_lock_unlock_opacity'))).opacity,
      1.0,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('quick speed pill, video panel speed/zoom controls, and clickable tech stats popover work end-to-end', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final base = _initialSnap()._withPhase(PlaybackPhase.playing);
    final session = _TestSession(
      PlaybackSnapshot(
        generation: base.generation,
        target: base.target,
        item: base.item,
        phase: PlaybackPhase.playing,
        position: base.position,
        duration: base.duration,
        bufferedUntil: base.bufferedUntil,
        quality: const MediaQuality(
          origin: MediaOrigin.direct115,
          resolution: '4K',
          videoRange: 'Dolby Vision',
          audioLabel: 'TrueHD 7.1',
        ),
        stats: const PlaybackStats(
          playMethod: PlaybackMethod.directPlay,
          videoCodec: 'hevc',
          videoProfile: 'Main 10',
          videoWidth: 3840,
          videoHeight: 2160,
          videoFrameRate: 23.976,
          videoRange: 'Dolby Vision',
          videoBitrateBps: 38000000,
          audioCodec: 'truehd',
          audioChannelLayout: '7.1',
          audioSampleRate: 48000,
          container: 'mkv',
          fileSizeBytes: 42 * 1024 * 1024 * 1024,
          origin: MediaOrigin.direct115,
        ),
        audioTracks: base.audioTracks,
        subtitleTracks: base.subtitleTracks,
        selectedAudioId: base.selectedAudioId,
        selectedSubtitleId: base.selectedSubtitleId,
      ),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(session: session),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    // 1. Show bar -> quick speed button opens speed popover; tapping 1.25× sets speed and closes popover
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_speed')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_speed')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_pop_speed_1.25')));
    await tester.pumpAndSettle();
    expect(session.speedCalls, [1.25]);
    expect(find.text('播放倍速 1.25×'), findsOneWidget);
    expect(find.byKey(const Key('ev_player_popover_speed')), findsNothing);

    // 1b. Keyboard C / V toggle subtitle & audio quick popovers directly
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_subs')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_audio')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_audio')), findsNothing);

    // 2. Speed popover bottom row opens stats popover; tapping blank area closes it WITHOUT pausing playback
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_pop_speed_stats')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_stats_popover')), findsOneWidget);
    expect(find.text('播放统计信息'), findsOneWidget);
    expect(find.text('3840×2160'), findsOneWidget);

    await tester.tapAt(const Offset(400, 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_stats_popover')), findsNothing);
    expect(session.pauseCalls, 0);

    // Re-open stats popover via speed popover -> Esc closes popover without exiting player
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_pop_speed_stats')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_stats_popover')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_stats_popover')), findsNothing);
    expect(find.byType(EvPlayerPage), findsOneWidget);

    // 3. Open Video panel via speed popover -> "画面调整 ›" -> set speed 0.75 & zoom mode fill
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_pop_speed_video')));
    await tester.pumpAndSettle();
    expect(find.text('画面'), findsWidgets);
    expect(find.byKey(const Key('ev_video_speed_seg')), findsOneWidget);
    expect(find.byKey(const Key('ev_video_zoom_seg')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_video_speed_0.75')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_video_zoom_fill')));
    await tester.pumpAndSettle();
    expect(session.speedCalls, [1.25, 0.75]);
    expect(session.zoomCalls, [VideoZoomMode.fill]);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('C4.1: skip intro pill shows in intro range, triggers via tap or Return, auto-hides after intro, and is mutually exclusive with credits overlay', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const intro = TimeRange(start: Duration(seconds: 10), end: Duration(seconds: 95));
    const nextEp = MediaCard(
      id: 'ep-6',
      kind: MediaKind.episode,
      title: '下一集标题',
      episodeNumber: 6,
      seasonNumber: 1,
    );
    final session = _TestSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'ep-5'),
        item: MediaCard(
          id: 'ep-5',
          kind: MediaKind.episode,
          title: '第五集',
          seriesName: '测试剧集',
          seasonNumber: 1,
          episodeNumber: 5,
        ),
        phase: PlaybackPhase.playing,
        firstFrameLatency: Duration(milliseconds: 120),
        position: Duration(seconds: 2),
        duration: Duration(minutes: 45),
        introRange: intro,
        nextEpisode: nextEp,
      ),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(session: session, autoTickCredits: false),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    // Before intro range: pill hidden and Return does not invoke skipIntro.
    expect(find.byKey(const Key('ev_player_skip_intro')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(session.skipIntroCalls, 0);

    // Pure progress tick enters intro range -> pill appears.
    session.emit(session._copy(position: const Duration(seconds: 20)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_skip_intro')), findsOneWidget);
    expect(find.text('跳过片头'), findsOneWidget);

    // Clicking pill calls skipIntro(), jumps to intro end, and hides pill.
    await tester.tap(find.byKey(const Key('ev_player_skip_intro')));
    await tester.pumpAndSettle();
    expect(session.skipIntroCalls, 1);
    expect(session.snapshot.position, intro.end);
    expect(find.byKey(const Key('ev_player_skip_intro')), findsNothing);

    // Re-enter intro range -> Return with modifiers (e.g. Shift+Enter) must NOT trigger skipIntro,
    // allowing user-bound modified Enter shortcuts to execute instead.
    session.emit(session._copy(position: const Duration(seconds: 30)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_skip_intro')), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(session.skipIntroCalls, 1);
    expect(find.byKey(const Key('ev_player_skip_intro')), findsOneWidget);

    // Unmodified Return key skips intro and hides pill.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(session.skipIntroCalls, 2);
    expect(session.snapshot.position, intro.end);
    expect(find.byKey(const Key('ev_player_skip_intro')), findsNothing);

    // Re-enter intro range -> leaving intro via normal progress tick auto-hides pill.
    session.emit(session._copy(position: const Duration(seconds: 94)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_skip_intro')), findsOneWidget);
    session.emit(session._copy(position: const Duration(seconds: 96)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_skip_intro')), findsNothing);

    // Mutual exclusion with credits overlay: when credits countdown is active,
    // skip intro pill stays hidden and Return does not skip intro.
    session.emit(session._copy(
      position: const Duration(seconds: 40),
      creditsPrompt: CreditsPromptState.countingDown,
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_skip_intro')), findsNothing);
    expect(find.byKey(const Key('ev_credits_card')), findsOneWidget);

    // Dismissing credits restores normal playback and pill visibility while still in intro.
    // (Return while credits card is open is trapped by EvFocusFence and never skips intro.)
    await tester.tap(find.byKey(const Key('ev_credits_stay')));
    await tester.pumpAndSettle();
    expect(session.skipIntroCalls, 2);
    expect(session.dismissCreditsCalls, 1);
    expect(find.byKey(const Key('ev_player_skip_intro')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('Artboard 10: learning mode keeps bottom bar stable, shows floating capsule above scrub bar, and auto-closes subtitle panel', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = _TestSession(
      _initialSnap(audioLanguage: 'zh')._withPhase(PlaybackPhase.playing),
    );
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(
              session: session,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Show bar first, then click graduation cap -> enables learning mode, expands inline learning tools after learning button, right group switches to icon-only.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsNothing);

    await tester.tap(find.byKey(const Key('ev_player_learning')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_player_learning_capsule')), findsNothing);
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_mask')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_peek')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_vocab')), findsOneWidget);
    expect(find.byKey(const Key('ev_player_more')), findsOneWidget);

    // Clicking graduation cap again while enabled opens the learning menu popover.
    await tester.tap(find.byKey(const Key('ev_player_learning')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_learn')), findsOneWidget);

    // Exit learning mode, open right subtitle side panel, then re-enable -> subtitle panel auto-closes.
    await tester.tap(find.byKey(const Key('ev_pop_learn_exit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsNothing);

    await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_pop_sub_style')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_panel_title')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_player_learning')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsOneWidget);
    // Panel auto-closed.
    expect(tester.widget<EvPlayerPanel>(find.byType(EvPlayerPanel)).open, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });
}

extension on PlaybackSnapshot {
  PlaybackSnapshot _withPhase(PlaybackPhase nextPhase) => PlaybackSnapshot(
    generation: generation, target: target, item: item, phase: nextPhase,
    firstFrameLatency: firstFrameLatency, position: position, duration: duration,
    bufferedUntil: bufferedUntil, quality: quality, chapters: chapters,
    audioTracks: audioTracks, subtitleTracks: subtitleTracks,
    selectedAudioId: selectedAudioId, selectedSubtitleId: selectedSubtitleId,
    volume: volume, muted: muted, nextEpisode: nextEpisode, creditsPrompt: creditsPrompt,
    fullscreenSupported: fullscreenSupported, fullscreen: fullscreen,
    pictureInPictureSupported: pictureInPictureSupported, pictureInPicture: pictureInPicture,
    anime4k: anime4k,
  );
}
