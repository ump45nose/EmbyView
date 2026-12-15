import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_qa_flags.dart';

final Uint8List kTvTestPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class SpyArtworkRef implements ArtworkRef {
  SpyArtworkRef(this.id) : cacheKey = 'tv_test_$id', image = MemoryImage(kTvTestPng);
  @override final String id, cacheKey;
  @override final ImageProvider<Object> image;
  final List<int> requestedWidths = [];
  int get fetchCount => requestedWidths.length;

  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) {
    requestedWidths.add(physicalWidth);
    return image;
  }

  @override double? get aspectRatio => 16 / 9;
  @override int? get width => 1920;
  @override int? get height => 1080;
}

class FailingArtworkRef implements ArtworkRef {
  FailingArtworkRef(this.id) : cacheKey = 'tv_fail_$id', image = MemoryImage(Uint8List.fromList(const [0, 1, 2, 3]));
  @override final String id, cacheKey;
  @override final ImageProvider<Object> image;
  @override ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override double? get aspectRatio => 1.0;
  @override int? get width => 128;
  @override int? get height => 128;
}

class FakeTvPreferences extends Fake implements EmbyViewPreferences {
  FakeTvPreferences([this._current = const LocalPreferences()]);
  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast(sync: true);
  @override LocalPreferences get current => _current;
  @override Stream<LocalPreferences> get changes => _changes.stream;
  @override Future<void> update(LocalPreferences value) async { _current = value; _changes.add(value); }
  Future<void> close() => _changes.close();
}

class FakeTvAccounts extends Fake implements EmbyViewAccounts {
  FakeTvAccounts({AccountSnapshot? initial})
    : _snapshot = initial ?? const AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: AccountProfile(id: 'sfw', displayName: 'SFW'),
        serverName: '家里 Emby',
        serverAddress: 'http://192.0.2.10:8096',
        connection: ConnectionState.connected,
        sessionId: 'sess_1',
      );
  final AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast(sync: true);
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast(sync: true);
  int signOutCalls = 0;

  @override AccountSnapshot get snapshot => _snapshot;
  @override Stream<AccountSnapshot> get changes => _changes.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;
  void emitNotice(ConnectionNoticeEvent event) => _notices.add(event);
  @override Future<void> signOut() async { signOutCalls++; }
  Future<void> close() async { await _changes.close(); await _notices.close(); }
}

class FakeTvData extends Fake implements EmbyViewData {
  FakeTvData({List<ZoneTile>? zones})
    : _zones = zones ?? const [
        ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 100, unit: '部'),
        ZoneTile(id: 'tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 2, total: 40, unit: '部'),
      ];
  final List<ZoneTile> _zones;
  final List<String> recordedSearchTerms = [];
  @override Future<List<ZoneTile>> zones() async => _zones;
  @override Future<void> recordSearchTerm(String text) async => recordedSearchTerms.add(text);
}

class FakeTvIdle extends Fake implements IdleService {
  IdleSnapshot _snapshot = const IdleSnapshot();
  final _changes = StreamController<IdleSnapshot>.broadcast(sync: true);
  final Set<IdleBlock> _blockers = {};
  int activityCount = 0;

  @override bool get enabled => true;
  @override Duration get timeout => const Duration(minutes: 5);
  @override IdleSnapshot get snapshot => _snapshot;
  @override Stream<IdleSnapshot> get changes => _changes.stream;

  @override
  void activity() {
    activityCount++;
    if (_snapshot.isIdle) {
      _snapshot = IdleSnapshot(isIdle: false, blockers: Set.of(_blockers));
      _changes.add(_snapshot);
    }
  }

  @override
  void setBlocked(IdleBlock block, bool blocked) {
    blocked ? _blockers.add(block) : _blockers.remove(block);
    _snapshot = IdleSnapshot(isIdle: _blockers.isEmpty ? _snapshot.isIdle : false, blockers: Set.of(_blockers));
    _changes.add(_snapshot);
  }

  void triggerIdle() {
    if (_blockers.isNotEmpty) return;
    _snapshot = const IdleSnapshot(isIdle: true);
    _changes.add(_snapshot);
  }

  @override void reset() {}
  Future<void> close() => _changes.close();
}

class FakeTvVoice extends Fake implements VoiceInput {
  VoiceSnapshot _snapshot = const VoiceSnapshot();
  final _changes = StreamController<VoiceSnapshot>.broadcast(sync: true);
  int startCalls = 0, stopCalls = 0, cancelCalls = 0, _rev = 0;
  VoiceFailureKind? failOnStart;
  String? failReasonOnStart;

  @override VoiceSnapshot get snapshot => _snapshot;
  @override Stream<VoiceSnapshot> get changes => _changes.stream;
  @override Future<List<VoiceLocale>> locales() async => const [VoiceLocale(id: 'zh-CN', label: '中文')];

  @override
  Future<void> start({String? localeId}) async {
    startCalls++; _rev++;
    if (failOnStart != null) {
      _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.failed, failureKind: failOnStart,
          failure: failReasonOnStart != null ? EmbyViewFailure(failReasonOnStart!) : null));
      return;
    }
    _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.listening));
  }

  @override Future<void> stop() async { stopCalls++; _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.finishing, partialText: _snapshot.partialText)); }
  @override Future<void> cancel() async { cancelCalls++; _rev++; _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.idle)); }
  void emitPartial(String text, {double? soundLevel}) => _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.listening, partialText: text, soundLevel: soundLevel));
  void emitFinal(String text) => _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.completed, partialText: text, finalText: text));
  void _emit(VoiceSnapshot next) { _snapshot = next; if (!_changes.isClosed) _changes.add(next); }
  Future<void> close() => _changes.close();
}

class FakeTvImmersion extends Fake implements ImmersionPlayback {
  int stopCalls = 0;
  @override Future<void> stop() async { stopCalls++; }
}

class FakeTvSubtitlePanel implements SubtitlePanel {
  FakeTvSubtitlePanel(this._snapshot);
  SubtitleSnapshot _snapshot;
  final _ctrl = StreamController<SubtitleSnapshot>.broadcast(sync: true);
  void emit(SubtitleSnapshot next) {
    _snapshot = next;
    _ctrl.add(next);
  }

  @override SubtitleSnapshot get snapshot => _snapshot;
  @override Stream<SubtitleSnapshot> get changes => _ctrl.stream;
  @override Future<List<SubtitleSearchGroup>> search(String? text) async => const [];
  @override Future<void> useCandidate(SubtitleCandidate candidate) async {}
  @override Future<void> startAi() async {}
  @override Future<void> cancelAi() async {}
  @override Future<void> translate(String trackId) async {}
  @override Future<void> align(String trackId) async {}
  @override Future<void> retrySave(String trackId) async {}
  @override Future<void> close() async {
    if (!_ctrl.isClosed) unawaited(_ctrl.close());
  }
}

class FakeTvSubtitles implements EmbyViewSubtitles {
  FakeTvSubtitles(this.panel);
  final FakeTvSubtitlePanel panel;
  @override bool get supportsLocalAsr => false;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async =>
      const MediaDirectoryVerification();
  @override Future<SubtitleAvailability> availability(String itemId) async => const SubtitleAvailability();
  @override SubtitlePanel bind(PlaybackSession session) => panel;
  @override Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) => throw UnimplementedError();
  @override Future<String> queueSeason(SeasonQuote quote) => throw UnimplementedError();
  @override Future<AiUsage> usage() async => const AiUsage(month: '2026-12');
  @override Stream<List<SeasonJob>> get jobs => const Stream.empty();
  @override Future<void> cancelJob(String jobId, {String? episodeId}) async {}
}

class FakeTvPlaybackSession implements PlaybackSession, PlaybackQueueControl {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  FakeTvPlaybackSession(this._snapshot, {this.syncPositionOnSeek = true});
  PlaybackSnapshot _snapshot;
  final bool syncPositionOnSeek;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast(sync: true);

  int resumeCalls = 0;
  int pauseCalls = 0;
  int skipIntroCalls = 0;
  int toggleAudioOutputCalls = 0;
  int openBtSettingsCalls = 0;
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
  final List<String> selectedAudios = [];
  final List<String?> selectedSubs = [];
  final List<String?> selectedSecondarySubs = [];
  final List<String> selectedOutputs = [];
  final List<double> setSpeeds = [];
  final List<VideoZoomMode> zoomModes = [];
  final List<String> playedEpisodes = [];
  bool returnNullThumbnail = false;
  Future<void> Function()? onToggleAudioOutput;
  final _thumbArt = SpyArtworkRef('thumb');

  bool _emitting = false;

  void emit(PlaybackSnapshot next) {
    _snapshot = next;
    if (_ctrl.isClosed) return;
    if (_emitting) {
      scheduleMicrotask(() {
        if (!_ctrl.isClosed && identical(_snapshot, next)) _ctrl.add(next);
      });
      return;
    }
    _emitting = true;
    try {
      _ctrl.add(next);
    } finally {
      _emitting = false;
    }
  }

  @override PlaybackSnapshot get snapshot => _snapshot;
  @override Stream<PlaybackSnapshot> get changes => _ctrl.stream;
  @override Widget videoSurface({Key? key}) => ColoredBox(
    key: key ?? const Key('fake_video_surface'),
    color: const Color(0xFF101820),
  );
  @override Future<void> resume() async {
    resumeCalls++;
    emit(copySnapshot(phase: PlaybackPhase.playing));
  }
  @override Future<void> pause() async {
    pauseCalls++;
    emit(copySnapshot(phase: PlaybackPhase.paused));
  }
  @override Future<void> seek(Duration position) async {
    seeks.add(position);
    if (syncPositionOnSeek) emit(copySnapshot(position: position));
  }
  @override Future<void> seekBy(Duration delta) async {
    seekBys.add(delta);
    final next = _snapshot.position + delta;
    emit(copySnapshot(position: next.isNegative ? Duration.zero : next));
  }
  @override Future<void> setVolume(double fraction) async {}
  @override Future<void> setMuted(bool muted) async {}
  @override Future<void> setPlaybackSpeed(double speed) async { setSpeeds.add(speed); }
  @override Future<void> setZoomMode(VideoZoomMode mode) async { zoomModes.add(mode); }
  @override Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {
    captureCalls.add((enabled: enabled, hideNative: hideNative));
  }
  @override Future<void> selectAudio(String trackId) async { selectedAudios.add(trackId); }
  @override Future<void> selectSubtitle(String? trackId) async { selectedSubs.add(trackId); }
  @override Future<void> selectSecondarySubtitle(String? trackId) async { selectedSecondarySubs.add(trackId); }
  @override Future<void> setAnime4k(bool enabled) async {}
  @override Future<void> setAnime4kComparison(double? split) async {}
  @override Future<void> setPictureInPicture(bool enabled) async {}
  @override Future<void> setFullscreen(bool enabled) async {}
  @override Future<void> skipIntro() async {
    skipIntroCalls++;
    if (_snapshot.introRange != null) emit(copySnapshot(position: _snapshot.introRange!.end));
  }
  @override Future<void> toggleAudioOutput() async {
    toggleAudioOutputCalls++;
    if (onToggleAudioOutput != null) await onToggleAudioOutput!();
  }
  @override Future<void> selectAudioOutput(String deviceId) async { selectedOutputs.add(deviceId); }
  @override Future<void> openAudioOutputSettings() async { openBtSettingsCalls++; }
  @override Future<void> playNext({bool finishCurrent = false}) async {
    playNextCalls++;
    lastFinishCurrent = finishCurrent;
  }
  @override Future<void> playPrevious() async { playPreviousCalls++; }
  @override Future<bool> playEpisode(String itemId) async { playedEpisodes.add(itemId); return true; }
  @override Future<void> dismissCreditsPrompt() async {
    dismissCreditsCalls++;
    emit(copySnapshot(creditsPrompt: CreditsPromptState.dismissed));
  }
  @override Future<ThumbnailFrame?> thumbnailAt(Duration position) async {
    thumbnailRequests.add(position);
    if (returnNullThumbnail) return null;
    return ThumbnailFrame(image: _thumbArt, position: position);
  }
  @override Future<void> retryOpen() async { retryOpenCalls++; }
  @override Future<void> close() async {
    closeCalls++;
    if (!_ctrl.isClosed) await _ctrl.close();
  }

  PlaybackSnapshot copySnapshot({
    int? generation,
    PlayTarget? target,
    PlaybackPhase? phase,
    Duration? position,
    CreditsPromptState? creditsPrompt,
    TimeRange? introRange,
    bool clearIntroRange = false,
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
    target: target ?? _snapshot.target,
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
    introRange: clearIntroRange ? null : (introRange ?? _snapshot.introRange),
    audioOutput: audioOutput ?? _snapshot.audioOutput,
    failure: failure ?? _snapshot.failure,
  );
}

class FakeTvQaPlaybackSession extends FakeTvPlaybackSession implements EvTvQaAware {
  FakeTvQaPlaybackSession(
    super.snapshot, {
    super.syncPositionOnSeek,
    EvTvPlayerQaFlags initialFlags = EvTvPlayerQaFlags.none,
  }) : _qaFlags = ValueNotifier<EvTvPlayerQaFlags>(initialFlags);

  final ValueNotifier<EvTvPlayerQaFlags> _qaFlags;

  @override
  ValueListenable<EvTvPlayerQaFlags> get qaFlags => _qaFlags;

  void setQaFlags(EvTvPlayerQaFlags flags) {
    _qaFlags.value = flags;
  }

  @override
  Future<void> close() async {
    _qaFlags.dispose();
    await super.close();
  }
}

PlaybackSnapshot sampleTvEpisodeSnapshot({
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
              landscape: ArtworkPlan(layers: [ArtworkLayer(source: SpyArtworkRef('next_still'))]),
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

void configureTvTestViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget wrapTvPlayerTest(Widget child, {ThemeMode themeMode = ThemeMode.paper}) => WidgetsApp(
  color: const Color(0xFF000000),
  pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) =>
      PageRouteBuilder<T>(
        settings: settings,
        pageBuilder: (ctx, _, _) => builder(ctx),
      ),
  home: EvThemeScope(themeMode: themeMode, child: child),
);

/// 遍历当前树里所有 RenderParagraph（含 TextSpan 子 span、TextScaler），
/// 换算成 1920 设计单位后断言 >= minDu；失败时列出前 10 条「文字 · 字号 · 所在 Key」。
/// 跳过 Offstage、opacity == 0、以及 Key('ev_tv_shader_warmup') 子树。
void expectTvMinFont(WidgetTester tester, {double minDu = EvTvScale.minFontDu}) {
  final root = tester.binding.rootElement;
  if (root == null) return;

  final violations = <({String text, double du, String key})>[];

  bool shouldSkip(Widget w) {
    if (w.key == const Key('ev_tv_shader_warmup')) return true;
    if (w is Offstage && w.offstage) return true;
    if (w is Opacity && w.opacity == 0.0) return true;
    if (w is AnimatedOpacity && w.opacity == 0.0) return true;
    if (w is FadeTransition && w.opacity.value == 0.0) return true;
    if (w is SliverOpacity && w.opacity == 0.0) return true;
    if (w is SliverFadeTransition && w.opacity.value == 0.0) return true;
    return false;
  }

  void walkSpan(
    InlineSpan span,
    double? inheritedFontSize,
    TextScaler scaler,
    double matrixScale,
    double factor,
    Key? nearestKey,
  ) {
    if (span is TextSpan) {
      final effectiveSize = span.style?.fontSize ?? inheritedFontSize;
      final text = span.text;
      if (text != null && text.trim().isNotEmpty) {
        final rawSize = effectiveSize ?? 14.0;
        final du = (scaler.scale(rawSize) * matrixScale) / factor;
        if (du + 1e-6 < minDu) {
          violations.add((
            text: text.trim().replaceAll(RegExp(r'\s+'), ' '),
            du: du,
            key: nearestKey?.toString() ?? '<no key>',
          ));
        }
      }
      final children = span.children;
      if (children != null) {
        for (final child in children) {
          walkSpan(child, effectiveSize, scaler, matrixScale, factor, nearestKey);
        }
      }
    }
  }

  void visit(Element element, Key? nearestKey) {
    final w = element.widget;
    if (shouldSkip(w)) return;
    final currentKey = w.key ?? nearestKey;
    if (element is RenderObjectElement && element.renderObject is RenderParagraph) {
      final ro = element.renderObject as RenderParagraph;
      if (ro.attached && ro.hasSize) {
        final m = ro.getTransformTo(null).storage;
        final col0Norm = math.sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]);
        final col1Norm = math.sqrt(m[4] * m[4] + m[5] * m[5] + m[6] * m[6]);
        final matrixScale = math.min(col0Norm, col1Norm);
        if (matrixScale > 1e-6) {
          final mqSize = MediaQuery.maybeSizeOf(element);
          final viewportWidth = (mqSize != null && mqSize.width > 0)
              ? mqSize.width
              : (tester.view.physicalSize.width / tester.view.devicePixelRatio);
          final factor = viewportWidth > 0 ? viewportWidth / EvTvScale.designWidth : 1.0;
          walkSpan(ro.text, null, ro.textScaler, matrixScale, factor, currentKey);
        }
      }
    }
    element.visitChildren((child) => visit(child, currentKey));
  }

  visit(root, null);

  if (violations.isNotEmpty) {
    final preview = violations
        .take(10)
        .map((v) => '  - ${v.text} · ${v.du.toStringAsFixed(1)}du · ${v.key}')
        .join('\n');
    fail(
      'Found ${violations.length} text span(s) smaller than ${minDu.toStringAsFixed(1)}du '
      '(showing first ${violations.length < 10 ? violations.length : 10}):\n$preview',
    );
  }
}
