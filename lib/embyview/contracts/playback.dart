import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'common.dart';
import 'media.dart';

/// The opening and final targets of a completed playback session.
class PlaybackEnded {
  const PlaybackEnded(this.targets);
  final List<PlayTarget> targets;

  bool touches(String itemId) => targets.any(
    (target) => target.itemId == itemId || target.seriesId == itemId,
  );
}

/// An item's watched state was set by hand (标为已看 / 取消已看), outside
/// playback. Pages showing watch progress refresh as they do after playback.
class WatchedChanged {
  const WatchedChanged(this.itemIds);
  final List<String> itemIds;
}

abstract interface class PlaybackEvents {
  Stream<PlaybackEnded> get ended;
  Stream<WatchedChanged> get watchedChanged;

  /// Page logic calls this after a successful mark-watched write.
  void reportWatchedChanged(WatchedChanged event);
}

enum PlaybackPhase {
  preparing,
  opening,
  buffering,
  playing,
  paused,
  ended,
  failed,
}

enum PlaybackTrackSource { embedded, embyExternal, nas, online, ai }

enum PlaybackMethod { directPlay, directStream, transcode }

/// How the picture sits on the screen. The ratio modes crop the picture, without
/// distorting it, to a frame of that shape centred on the screen.
enum VideoZoomMode {
  fit,
  fill,
  stretch,
  ratio16x9(16 / 9),
  ratio21x9(64 / 27),
  ratio4x3(4 / 3);

  const VideoZoomMode([this.frameRatio]);

  /// Width over height of the frame to fill, or null for the whole screen.
  final double? frameRatio;
}

enum CreditsPromptState { hidden, countingDown, dismissed }

enum Anime4kState { unsupported, off, pending, active, degraded, failed }

enum ComparisonState { unavailable, preparing, available }

enum PreviewState { idle, loading, ready, failed }

enum AudioOutputKind { hdmi, bluetooth, speaker, other, unknown }
enum AudioDelivery { passthrough, decoded, unknown }

class AudioOutputDevice {
  const AudioOutputDevice({required this.id, required this.name, required this.kind});
  final String id;
  final String name;
  final AudioOutputKind kind;
}

class AudioOutputSnapshot {
  const AudioOutputSnapshot({
    this.switchingSupported = false, this.current, this.devices = const [],
    this.delivery = AudioDelivery.unknown, this.encoding, this.pendingDeviceId,
    this.lastBluetoothDeviceId, this.lastBluetoothDeviceName, this.failure,
  });
  final bool switchingSupported;
  final AudioOutputDevice? current;
  final List<AudioOutputDevice> devices;
  final AudioDelivery delivery;
  final String? encoding;
  final String? pendingDeviceId;
  final String? lastBluetoothDeviceId;
  final String? lastBluetoothDeviceName;
  final EmbyViewFailure? failure;

  AudioOutputSnapshot withFailure(EmbyViewFailure? failure) => AudioOutputSnapshot(
    switchingSupported: switchingSupported, current: current, devices: devices,
    delivery: delivery, encoding: encoding, pendingDeviceId: pendingDeviceId,
    lastBluetoothDeviceId: lastBluetoothDeviceId,
    lastBluetoothDeviceName: lastBluetoothDeviceName, failure: failure,
  );
}

enum FrameRateMode { off, auto, only24p }
enum FrameRateState { unsupported, idle, switching, matched, unavailable }

class FrameRateSnapshot {
  const FrameRateSnapshot({this.mode = FrameRateMode.off, this.state = FrameRateState.idle,
    this.sourceFps, this.displayHz, this.reason});
  final FrameRateMode mode;
  final FrameRateState state;
  final double? sourceFps;
  final double? displayHz;
  final String? reason;
}

typedef EmbyViewPlayerOpener = Future<void> Function(
  BuildContext context, PlayTarget target, {Rect? origin, CardArtwork? art}
);

class PlaybackTrack {
  const PlaybackTrack({
    required this.id,
    required this.name,
    this.language,
    required this.source,
    this.format,
    this.layout,
    this.isForced = false,
    this.qualifiers = const [],
    this.supportsSecondarySubtitle = false,
  });

  final String id;
  final String name;
  final String? language;
  final PlaybackTrackSource source;
  final String? format;
  final String? layout;
  final bool isForced;
  final bool supportsSecondarySubtitle;

  /// Display labels for subtitle variants reported by the server.
  final List<String> qualifiers;
}

class VideoSize {
  const VideoSize({required this.width, required this.height});

  final int width;
  final int height;
}

class Anime4kSnapshot {
  const Anime4kSnapshot({
    this.supported = false,
    this.requested = false,
    this.state = Anime4kState.unsupported,
    this.reason,
    this.comparison = ComparisonState.unavailable,
    this.comparisonSplit,
    this.originalSize,
    this.enhancedSize,
  });

  final bool supported;
  final bool requested;
  final Anime4kState state;
  final String? reason;
  final ComparisonState comparison;
  final double? comparisonSplit;
  final VideoSize? originalSize;
  final VideoSize? enhancedSize;
}

class LiveNativeSubtitleCue {
  const LiveNativeSubtitleCue({
    required this.id,
    required this.start,
    required this.end,
    this.primaryText,
    this.secondaryText,
    this.isBitmap = false,
  });

  final String id;
  final Duration start;
  final Duration end;
  final String? primaryText;
  final String? secondaryText;
  final bool isBitmap;
}

@immutable
class PlaybackStats {
  const PlaybackStats({
    required this.playMethod,
    this.transcodeReasons = const [],
    this.videoCodec,
    this.videoProfile,
    this.videoWidth,
    this.videoHeight,
    this.videoFrameRate,
    this.videoRange,
    this.videoBitrateBps,
    this.audioCodec,
    this.audioChannels,
    this.audioChannelLayout,
    this.audioSampleRate,
    this.audioBitrateBps,
    this.subtitleTitle,
    this.subtitleFormat,
    this.subtitleSource,
    this.container,
    this.fileSizeBytes,
    this.fileName,
    this.origin,
  });

  final PlaybackMethod playMethod;
  final List<String> transcodeReasons;

  final String? videoCodec;
  final String? videoProfile;
  final int? videoWidth;
  final int? videoHeight;
  final double? videoFrameRate;
  final String? videoRange;
  final int? videoBitrateBps;

  final String? audioCodec;
  final int? audioChannels;
  final String? audioChannelLayout;
  final int? audioSampleRate;
  final int? audioBitrateBps;

  final String? subtitleTitle;
  final String? subtitleFormat;
  final PlaybackTrackSource? subtitleSource;

  final String? container;
  final int? fileSizeBytes;
  final String? fileName;
  final MediaOrigin? origin;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaybackStats &&
          other.playMethod == playMethod &&
          listEquals(other.transcodeReasons, transcodeReasons) &&
          other.videoCodec == videoCodec &&
          other.videoProfile == videoProfile &&
          other.videoWidth == videoWidth &&
          other.videoHeight == videoHeight &&
          other.videoFrameRate == videoFrameRate &&
          other.videoRange == videoRange &&
          other.videoBitrateBps == videoBitrateBps &&
          other.audioCodec == audioCodec &&
          other.audioChannels == audioChannels &&
          other.audioChannelLayout == audioChannelLayout &&
          other.audioSampleRate == audioSampleRate &&
          other.audioBitrateBps == audioBitrateBps &&
          other.subtitleTitle == subtitleTitle &&
          other.subtitleFormat == subtitleFormat &&
          other.subtitleSource == subtitleSource &&
          other.container == container &&
          other.fileSizeBytes == fileSizeBytes &&
          other.fileName == fileName &&
          other.origin == origin);

  @override
  int get hashCode => Object.hashAll([
    playMethod,
    Object.hashAll(transcodeReasons),
    videoCodec,
    videoProfile,
    videoWidth,
    videoHeight,
    videoFrameRate,
    videoRange,
    videoBitrateBps,
    audioCodec,
    audioChannels,
    audioChannelLayout,
    audioSampleRate,
    audioBitrateBps,
    subtitleTitle,
    subtitleFormat,
    subtitleSource,
    container,
    fileSizeBytes,
    fileName,
    origin,
  ]);
}

class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.generation,
    required this.target,
    this.item,
    this.phase = PlaybackPhase.preparing,
    this.firstFrameLatency,
    this.position = Duration.zero,
    this.duration,
    this.bufferedUntil = Duration.zero,
    this.downloadSpeedBytesPerSec,
    this.mediaSourceId,
    this.quality,
    this.chapters = const [],
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    this.selectedAudioId,
    this.selectedSubtitleId,
    this.secondarySubtitleId,
    this.subtitleOverlayId,
    this.liveNativeSubtitle,
    this.subtitleSelectionNotice,
    this.volume = 1,
    this.muted = false,
    this.playbackSpeed = 1.0,
    this.zoomMode = VideoZoomMode.fit,
    this.stats,
    this.nativeSubtitlesSuppressed = false,
    this.previousEpisode,
    this.nextEpisode,
    this.creditsPrompt = CreditsPromptState.hidden,
    this.creditsStart,
    this.introRange,
    this.audioOutput = const AudioOutputSnapshot(),
    this.frameRate = const FrameRateSnapshot(),
    this.fullscreenSupported = false,
    this.fullscreen = false,
    this.pictureInPictureSupported = false,
    this.pictureInPicture = false,
    this.anime4k = const Anime4kSnapshot(),
    this.failure,
  });

  final int generation;
  final PlayTarget target;
  final MediaCard? item;
  final PlaybackPhase phase;
  final Duration? firstFrameLatency;
  final Duration position;
  final Duration? duration;
  final Duration bufferedUntil;

  /// Real-time source download rate in bytes/sec, or `null` when unavailable.
  final int? downloadSpeedBytesPerSec;
  final String? mediaSourceId;
  final MediaQuality? quality;
  final List<ChapterMark> chapters;
  final List<PlaybackTrack> audioTracks;

  /// All available tracks, including registered (but not necessarily selected)
  /// sidecars. Track IDs belong to this source generation.
  final List<PlaybackTrack> subtitleTracks;
  final String? selectedAudioId;
  final String? selectedSubtitleId;
  final String? secondarySubtitleId;

  /// The live track allowed to draw over video after native captions are off.
  final String? subtitleOverlayId;

  /// Live decoded or OCR'd subtitle cue emitted directly by the native engine
  /// during Learning Mode (supports PGS/VobSub bitmaps and embedded streams).
  final LiveNativeSubtitleCue? liveNativeSubtitle;

  /// The latest failed subtitle selection, emitted once per selection revision.
  final ({int revision, String message})? subtitleSelectionNotice;
  final double volume;
  final bool muted;
  final double playbackSpeed;
  final VideoZoomMode zoomMode;
  final PlaybackStats? stats;
  final bool nativeSubtitlesSuppressed;
  final MediaCard? previousEpisode;
  final MediaCard? nextEpisode;

  /// 有没有下一项（下一集，或连播合集的下一部）。所有端都看这里。
  bool get hasNextItem => nextEpisode != null;
  final CreditsPromptState creditsPrompt;

  /// 片尾倒计时正在走，并且确实有下一项可接。
  bool get creditsCountingDown =>
      creditsPrompt == CreditsPromptState.countingDown && hasNextItem;
  final Duration? creditsStart;
  final TimeRange? introRange;
  final AudioOutputSnapshot audioOutput;
  final FrameRateSnapshot frameRate;
  bool get canSkipIntro =>
      (phase == PlaybackPhase.playing || phase == PlaybackPhase.paused || phase == PlaybackPhase.buffering) &&
      introRange != null && position >= introRange!.start && position < introRange!.end;
  final bool fullscreenSupported;
  final bool fullscreen;
  final bool pictureInPictureSupported;
  final bool pictureInPicture;
  final Anime4kSnapshot anime4k;
  final EmbyViewFailure? failure;
}

class ThumbnailFrame {
  const ThumbnailFrame({required this.image, required this.position});

  final ArtworkRef image;
  final Duration position;
}

class ImmersionSnapshot {
  const ImmersionSnapshot({
    this.video = PreviewState.idle,
    this.theme = PreviewState.idle,
    this.themePosition = Duration.zero,
    this.themeDuration,
    this.themeMuted = false,
    this.failure,
  });

  final PreviewState video;
  final PreviewState theme;
  final Duration themePosition;
  final Duration? themeDuration;
  final bool themeMuted;
  final EmbyViewFailure? failure;
}

abstract interface class EmbyViewPlayback {
  Future<void> prepare(String itemId, {String? mediaSourceId});
  PlaybackSession open(PlayTarget target);
}

abstract interface class PlaybackSession {
  PlaybackSnapshot get snapshot;
  Stream<PlaybackSnapshot> get changes;
  Widget videoSurface({Key? key});
  Future<void> resume();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> seekBy(Duration delta);
  Future<void> setVolume(double fraction);
  Future<void> setMuted(bool muted);
  Future<void> setPlaybackSpeed(double speed) async {}
  Future<void> setZoomMode(VideoZoomMode mode) async {}
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) =>
      setNativeSubtitlesSuppressed(hideNative);
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  Future<void> selectAudio(String trackId);

  /// Select an available subtitle track, or turn subtitles off with null.
  Future<void> selectSubtitle(String? trackId);

  /// Overlay a supported text track alongside the primary subtitle, or clear it.
  Future<void> selectSecondarySubtitle(String? trackId) async {
    if (trackId != null) {
      throw const EmbyViewFailure('当前播放会话不支持副字幕。');
    }
  }
  Future<void> setAnime4k(bool enabled);
  Future<void> setAnime4kComparison(double? split);
  Future<void> setPictureInPicture(bool enabled);
  Future<void> setFullscreen(bool enabled);
  Future<void> skipIntro();
  Future<void> toggleAudioOutput();
  Future<void> selectAudioOutput(String deviceId);
  Future<void> openAudioOutputSettings();
  Future<void> playNext({bool finishCurrent = false});
  Future<void> dismissCreditsPrompt();
  Future<ThumbnailFrame?> thumbnailAt(Duration position);

  /// Discards any cached playback address for the current item and re-resolves
  /// a fresh stream URL before reopening playback (e.g. after a 115 HTTP 403).
  Future<void> retryOpen();
  Future<void> close();
}

/// Optional queue-navigation capability implemented by sessions backed by a
/// multi-episode queue (e.g. [MoonfinPlaybackSession]).
abstract interface class PlaybackQueueControl {
  Future<void> playPrevious();
  Future<bool> playEpisode(String itemId);
}

/// Optional capability: moves on to another title inside the running session.
/// A newer call replaces one still loading, and the title left behind keeps its
/// watched state.
abstract interface class PlaybackTitleControl {
  Future<void> playTitle(PlayTarget target);

  /// Makes [ids] what plays by itself after [itemId], in place of what was
  /// queued. Does nothing once another title is playing.
  Future<void> queueTitles(String itemId, List<String> ids);
}

abstract interface class ImmersionPlayback {
  Future<void> showMutedVideo(PreviewRef? video);
  Widget videoSurface({Key? key});
  Future<void> playTheme(PreviewRef? song);
  Future<void> setThemeMuted(bool muted);
  ImmersionSnapshot get snapshot;
  Stream<ImmersionSnapshot> get changes;
  Future<void> stop();
}
