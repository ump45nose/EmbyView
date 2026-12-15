import 'package:flutter/widgets.dart';
import 'package:playback_core/playback_core.dart';

import '../playback.dart';

class NativeSubtitleSelectionFailed implements Exception {}

/// Native facts only. The playback session owns the intent-to-first-frame stopwatch.
class NativePlaybackSnapshot {
  const NativePlaybackSnapshot({
    this.sourceGeneration = 0,
    this.engineSourceId,
    this.firstFrame = false,
    this.anime4k = const Anime4kSnapshot(),
    this.pictureInPictureSupported = false,
    this.pictureInPicture = false,
    this.audioOutput = const AudioOutputSnapshot(),
    this.frameRate = const FrameRateSnapshot(),
  });
  final int sourceGeneration;
  final String? engineSourceId;
  final bool firstFrame;
  final Anime4kSnapshot anime4k;
  final bool pictureInPictureSupported;
  final bool pictureInPicture;
  final AudioOutputSnapshot audioOutput;
  final FrameRateSnapshot frameRate;

  NativePlaybackSnapshot withFrameRate(FrameRateSnapshot rate) => NativePlaybackSnapshot(
    sourceGeneration: sourceGeneration, engineSourceId: engineSourceId,
    firstFrame: firstFrame, anime4k: anime4k,
    pictureInPictureSupported: pictureInPictureSupported, pictureInPicture: pictureInPicture,
    audioOutput: audioOutput, frameRate: rate,
  );

  factory NativePlaybackSnapshot.fromWire(Map<dynamic, dynamic> wire) {
    T enumValue<T extends Enum>(List<T> values, dynamic name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    VideoSize? size(String prefix) {
      final w = wire['${prefix}Width'];
      final h = wire['${prefix}Height'];
      return w is num && h is num && w > 0 && h > 0
          ? VideoSize(width: w.toInt(), height: h.toInt())
          : null;
    }

    return NativePlaybackSnapshot(
      sourceGeneration: (wire['sourceGeneration'] as num?)?.toInt() ?? 0,
      engineSourceId: wire['engineSourceId'] as String?,
      firstFrame: wire['firstFrame'] == true,
      pictureInPictureSupported: wire['pictureInPictureSupported'] == true,
      pictureInPicture: wire['pictureInPicture'] == true,
      anime4k: Anime4kSnapshot(
        supported: wire['anime4kSupported'] == true,
        requested: wire['anime4kRequested'] == true,
        state: enumValue(
          Anime4kState.values,
          wire['anime4kState'],
          Anime4kState.unsupported,
        ),
        reason: wire['anime4kReason'] as String?,
        comparison: enumValue(
          ComparisonState.values,
          wire['comparisonState'],
          ComparisonState.unavailable,
        ),
        comparisonSplit: (wire['comparisonSplit'] as num?)?.toDouble(),
        originalSize: size('original'),
        enhancedSize: size('enhanced'),
      ),
    );
  }
}

typedef NativeSidecar = ({
  String url,
  String? title,
  String? language,
  String? codec,
});

/// One platform port per account, backed by the shared playback manager's engine.
abstract interface class EmbyViewNativePlayback {
  PlayerBackend get backend;
  NativePlaybackSnapshot get snapshot;
  Stream<NativePlaybackSnapshot> get changes;
  Stream<({int sourceGeneration, LiveNativeSubtitleCue? cue})> get subtitleCues;
  Stream<Map<String, dynamic>> get remoteCommands;
  Widget videoSurface({Key? key, required VideoZoomMode zoomMode});
  void configureNextSource({
    required int sourceGeneration,
    int? sessionCacheByteBudget,
    bool anime4k = false,
  });
  // Media3 must declare new sidecars when creating its media source. The
  // shared session requests a fresh resolution before doing so.
  bool hasMountedSubtitle(String url);
  void stageAdditionalSubtitles(List<NativeSidecar> subtitles);
  Future<void> loadExternalSubtitle(
    String url, {
    String? title,
    String? language,
    String? codec,
    int? sourceGeneration,
    bool select = true,
  });
  Future<void> supersedeExternalSubtitleSelection();
  Future<void> setLearningSubtitleCapture({
    required bool enabled,
    required bool hideNative,
  });
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  Future<void> setAnime4k(bool enabled);
  Future<void> setAnime4kComparison(double? split);
  Future<void> setPictureInPicture(bool enabled);
  bool get fullscreenSupported;
  bool get fullscreen;
  Stream<bool> get fullscreenChanges;
  Future<void> setFullscreen(bool enabled);
  Future<void> setFrameRateMode(FrameRateMode mode, {double? sourceFps});
  Future<void> restoreDisplayMode();
  Future<void> selectAudioOutput(String deviceId);
  Future<void> openAudioOutputSettings();
  Future<void> dispose();
}
