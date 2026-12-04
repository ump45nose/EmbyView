import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_qa_flags.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';

/// Wraps a real [PlaybackSession] for one `visualOnly` + `fake=1` QA run.
class EvTvQaSession implements PlaybackSession, EvTvQaAware {
  EvTvQaSession({required this.real, required this.run})
    : _initialGeneration = real.snapshot.generation,
      _latestReal = real.snapshot {
    _qaFlags = ValueNotifier<EvTvPlayerQaFlags>(_computeFlags());
    _realSub = real.changes.listen(_onRealSnapshot);
    run.addEndListener(_onRunEnded);
    _maybeRunBeforeFreeze(_latestReal);
    _checkCreditsRequirement(_latestReal);
  }

  static EvTvQaSession wrap({required PlaybackSession real, required EvTvQaRun run}) =>
      real is PlaybackQueueControl
          ? _EvTvQaQueueSession(real: real, queue: real as PlaybackQueueControl, run: run)
          : EvTvQaSession(real: real, run: run);

  final PlaybackSession real;
  final EvTvQaRun run;
  final int _initialGeneration;

  late PlaybackSnapshot _latestReal;
  late final ValueNotifier<EvTvPlayerQaFlags> _qaFlags;
  final StreamController<PlaybackSnapshot> _changes = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  StreamSubscription<PlaybackSnapshot>? _realSub;
  bool _beforeFreezeRan = false, _creditsFailureLogged = false;
  TimeRange? _cachedIntroRange;

  @override ValueListenable<EvTvPlayerQaFlags> get qaFlags => _qaFlags;
  bool _isFrozen(EvTvQaField field) => !run.ended && _qaFlags.value.isFrozen(field);

  EvTvPlayerQaFlags _computeFlags() => !run.effectiveFake
      ? EvTvPlayerQaFlags.none
      : EvTvPlayerQaFlags(
          pinTransient: run.effectivePinTransient,
          frozen: run.spec.freeze?.fields ?? const <EvTvQaField>{},
        );

  void _checkCreditsRequirement(PlaybackSnapshot snap) {
    if (_creditsFailureLogged || !run.effectiveFake || run.spec.freeze?.creditsPrompt == null) return;
    final ready = snap.phase == PlaybackPhase.playing || snap.phase == PlaybackPhase.paused ||
        snap.phase == PlaybackPhase.buffering || snap.phase == PlaybackPhase.ended;
    if (ready && snap.nextEpisode == null) {
      _creditsFailureLogged = true;
      debugPrint('tv_qa failed ${run.launch.caseId}: credits freeze requires real nextEpisode');
    }
  }

  void _maybeRunBeforeFreeze(PlaybackSnapshot snap) {
    if (_beforeFreezeRan || !run.effectiveFake || run.spec.beforeFreeze == null) return;
    if (snap.phase == PlaybackPhase.playing) {
      _beforeFreezeRan = true;
      unawaited(run.spec.beforeFreeze!(real));
    }
  }

  void _onRealSnapshot(PlaybackSnapshot next) {
    _latestReal = next;
    if (!run.ended && next.generation != _initialGeneration) {
      run.end(EvTvQaEndReason.generationChanged);
      return;
    }
    _maybeRunBeforeFreeze(next);
    _checkCreditsRequirement(next);
    if (!_changes.isClosed) _changes.add(_applyFreeze(next));
  }

  void _onRunEnded(EvTvQaEndReason _) {
    _qaFlags.value = EvTvPlayerQaFlags.none;
    if (!_changes.isClosed) _changes.add(_latestReal);
  }

  PlaybackSnapshot _applyFreeze(PlaybackSnapshot b) {
    final f = run.effectiveFake ? run.spec.freeze : null;
    if (f == null) return b;
    final introRange = f.introRange ??
        (f.freezeIntro ? (_cachedIntroRange ??= const TimeRange(start: Duration.zero, end: Duration(hours: 24))) : b.introRange);
    return PlaybackSnapshot(
      generation: b.generation, target: b.target, item: b.item, phase: f.phase ?? b.phase,
      firstFrameLatency: b.firstFrameLatency, position: b.position, duration: b.duration,
      bufferedUntil: b.bufferedUntil, downloadSpeedBytesPerSec: b.downloadSpeedBytesPerSec,
      mediaSourceId: b.mediaSourceId, quality: b.quality, chapters: b.chapters,
      audioTracks: b.audioTracks, subtitleTracks: b.subtitleTracks,
      selectedAudioId: b.selectedAudioId, selectedSubtitleId: b.selectedSubtitleId,
      secondarySubtitleId: b.secondarySubtitleId, subtitleOverlayId: b.subtitleOverlayId,
      liveNativeSubtitle: b.liveNativeSubtitle, subtitleSelectionNotice: b.subtitleSelectionNotice,
      volume: b.volume, muted: b.muted, playbackSpeed: b.playbackSpeed, zoomMode: b.zoomMode,
      stats: b.stats, nativeSubtitlesSuppressed: b.nativeSubtitlesSuppressed,
      previousEpisode: b.previousEpisode, nextEpisode: b.nextEpisode,
      creditsPrompt: (f.creditsPrompt != null && b.nextEpisode != null) ? f.creditsPrompt! : b.creditsPrompt,
      creditsStart: b.creditsStart, introRange: introRange, audioOutput: f.audioOutput ?? b.audioOutput,
      frameRate: b.frameRate, fullscreenSupported: b.fullscreenSupported, fullscreen: b.fullscreen,
      pictureInPictureSupported: b.pictureInPictureSupported, pictureInPicture: b.pictureInPicture,
      anime4k: b.anime4k, failure: f.failure ?? b.failure,
    );
  }

  Future<void> _guard(bool swallow, String op, Future<void> Function() forward) async {
    if (swallow) { debugPrint('tv_qa swallowed $op'); return; }
    return forward();
  }

  @override PlaybackSnapshot get snapshot => _applyFreeze(_latestReal);
  @override Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override Widget videoSurface({Key? key}) => real.videoSurface(key: key);

  @override Future<void> resume() => _guard(_isFrozen(EvTvQaField.phase) || _isFrozen(EvTvQaField.failure), 'resume', real.resume);
  @override Future<void> retryOpen() => _guard(_isFrozen(EvTvQaField.phase) || _isFrozen(EvTvQaField.failure), 'retryOpen', real.retryOpen);
  @override Future<void> playNext({bool finishCurrent = false}) => _guard(_isFrozen(EvTvQaField.credits), 'playNext', () => real.playNext(finishCurrent: finishCurrent));
  @override Future<void> dismissCreditsPrompt() => _guard(_isFrozen(EvTvQaField.credits), 'dismissCreditsPrompt', real.dismissCreditsPrompt);
  @override Future<void> skipIntro() => _guard(_isFrozen(EvTvQaField.intro), 'skipIntro', real.skipIntro);
  @override Future<void> selectAudioOutput(String deviceId) => _guard(_isFrozen(EvTvQaField.audioOutput), 'selectAudioOutput', () => real.selectAudioOutput(deviceId));
  @override Future<void> toggleAudioOutput() => _guard(_isFrozen(EvTvQaField.audioOutput), 'toggleAudioOutput', real.toggleAudioOutput);
  @override Future<void> openAudioOutputSettings() => _guard(_isFrozen(EvTvQaField.audioOutput), 'openAudioOutputSettings', real.openAudioOutputSettings);

  @override Future<void> pause() => real.pause();
  @override Future<void> seek(Duration position) => real.seek(position);
  @override Future<void> seekBy(Duration delta) => real.seekBy(delta);
  @override Future<void> setVolume(double fraction) => real.setVolume(fraction);
  @override Future<void> setMuted(bool muted) => real.setMuted(muted);
  @override Future<void> setPlaybackSpeed(double speed) => real.setPlaybackSpeed(speed);
  @override Future<void> setZoomMode(VideoZoomMode mode) => real.setZoomMode(mode);
  @override Future<void> setNativeSubtitlesSuppressed(bool suppressed) => real.setNativeSubtitlesSuppressed(suppressed);
  @override Future<void> setLearningCapture({required bool enabled, required bool hideNative}) => real.setLearningCapture(enabled: enabled, hideNative: hideNative);
  @override Future<void> selectAudio(String trackId) => real.selectAudio(trackId);
  @override Future<void> selectSubtitle(String? trackId) => real.selectSubtitle(trackId);
  @override Future<void> selectSecondarySubtitle(String? trackId) => real.selectSecondarySubtitle(trackId);
  @override Future<void> setAnime4k(bool enabled) => real.setAnime4k(enabled);
  @override Future<void> setAnime4kComparison(double? split) => real.setAnime4kComparison(split);
  @override Future<void> setPictureInPicture(bool enabled) => real.setPictureInPicture(enabled);
  @override Future<void> setFullscreen(bool enabled) => real.setFullscreen(enabled);
  @override Future<ThumbnailFrame?> thumbnailAt(Duration position) => real.thumbnailAt(position);

  @override
  Future<void> close() async {
    run.end(EvTvQaEndReason.playerExit);
    run.removeEndListener(_onRunEnded);
    await _realSub?.cancel();
    _realSub = null;
    await real.close();
  }
}

class _EvTvQaQueueSession extends EvTvQaSession implements PlaybackQueueControl {
  _EvTvQaQueueSession({required super.real, required this.queue, required super.run});
  final PlaybackQueueControl queue;
  @override Future<void> playPrevious() => queue.playPrevious();
  @override Future<bool> playEpisode(String itemId) => queue.playEpisode(itemId);
}
