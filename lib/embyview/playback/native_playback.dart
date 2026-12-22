import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import '../../playback/aether_backend.dart';
import '../../ui/widgets/aether_video_view.dart';
import '../../util/fullscreen_helper.dart';
import '../contracts/playback.dart';
import '../contracts/internal/playback_kernel.dart';
export '../contracts/internal/playback_kernel.dart';


class AetherNativePlayback with WindowListener implements EmbyViewNativePlayback {
  AetherNativePlayback(this.backend) {
    windowManager.addListener(this);
    unawaited(FullscreenHelper.isFullscreen().then(_setFullscreen).catchError((Object _) {}));
    _subscription = backend.nativeEvents.listen((event) {
      final kind = event['event'];
      if (kind == 'nativeSubtitleCue') {
        final gen = (event['sourceGeneration'] as num?)?.toInt() ?? 0;
        final id = (event['id'] as String?) ?? '';
        final primary = event['primaryText'] as String?;
        final secondary = event['secondaryText'] as String?;
        final hasAny =
            (primary != null && primary.trim().isNotEmpty) ||
            (secondary != null && secondary.trim().isNotEmpty);
        final cue = hasAny && id.isNotEmpty
            ? LiveNativeSubtitleCue(
                id: id,
                start: Duration(milliseconds: (event['startMs'] as num?)?.toInt() ?? 0),
                end: Duration(milliseconds: (event['endMs'] as num?)?.toInt() ?? 0),
                primaryText: primary,
                secondaryText: secondary,
                isBitmap: event['isBitmap'] == true,
              )
            : null;
        _subtitleCues.add((sourceGeneration: gen, cue: cue));
        return;
      }
      if (kind != 'nativePlayback' && kind != 'firstFrame') {
        return;
      }
      final native = NativePlaybackSnapshot.fromWire(event);
      if (native.sourceGeneration != _snapshot.sourceGeneration) return;
      _snapshot = native.withFrameRate(_snapshot.frameRate);
      _changes.add(_snapshot);
    });
  }
  @override
  final AetherBackend backend;
  late final StreamSubscription<Map<String, dynamic>> _subscription;
  final _changes = StreamController<NativePlaybackSnapshot>.broadcast();
  final _subtitleCues =
      StreamController<({int sourceGeneration, LiveNativeSubtitleCue? cue})>.broadcast();
  NativePlaybackSnapshot _snapshot = const NativePlaybackSnapshot();
  @override
  NativePlaybackSnapshot get snapshot => _snapshot;
  @override
  Stream<NativePlaybackSnapshot> get changes => _changes.stream;
  @override
  Stream<({int sourceGeneration, LiveNativeSubtitleCue? cue})> get subtitleCues =>
      _subtitleCues.stream;
  @override
  void configureNextSource({
    required int sourceGeneration,
    int? sessionCacheByteBudget,
    bool anime4k = false,
  }) {
    ++_rateRevision;
    _rateTimer?.cancel();
    _snapshot = NativePlaybackSnapshot(sourceGeneration: sourceGeneration);
    backend.configureNextNativeSource(
      sourceGeneration: sourceGeneration,
      sessionCacheByteBudget: sessionCacheByteBudget,
      anime4k: anime4k,
    );
  }

  @override
  Future<void> setAnime4k(bool enabled) =>
      backend.invokeNativeControl<void>('setAnime4k', {'enabled': enabled});
  @override
  Future<void> setAnime4kComparison(double? split) =>
      backend.invokeNativeControl<void>('setAnime4kComparison', {
        'split': split?.clamp(0.0, 1.0),
      });
  @override
  Future<void> setPictureInPicture(bool enabled) => backend
      .invokeNativeControl<void>('setPictureInPicture', {'enabled': enabled});
  @override
  Future<void> setLearningSubtitleCapture({
    required bool enabled,
    required bool hideNative,
  }) => backend.invokeNativeControl<void>('setLearningSubtitleCapture', {
    'enabled': enabled,
    'hideNative': hideNative,
  });
  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) => backend
      .invokeNativeControl<void>('setSubtitleBottomClearance', {'points': insets.bottom});
  @override
  bool hasMountedSubtitle(String url) => true;
  @override
  void stageAdditionalSubtitles(List<NativeSidecar> subtitles) {}

  @override
  Future<void> loadExternalSubtitle(
    String url, {
    String? title,
    String? language,
    String? codec,
    int? sourceGeneration,
    bool select = true,
  }) async {
    try {
      await backend.loadExternalSubtitle(
        url,
        title: title,
        language: language,
        codec: codec,
        sourceGeneration: sourceGeneration ?? _snapshot.sourceGeneration,
        select: select,
      );
    } on ExternalSubtitleSelectionFailed {
      throw NativeSubtitleSelectionFailed();
    }
  }

  @override
  Future<void> supersedeExternalSubtitleSelection() =>
      backend.supersedeExternalSubtitleSelection();

  final _fullscreenChanges = StreamController<bool>.broadcast();
  bool _fullscreen = false;
  bool _disposed = false;
  void _setFullscreen(bool enabled) {
    if (_disposed || enabled == _fullscreen) return;
    _fullscreen = enabled;
    _fullscreenChanges.add(enabled);
  }
  @override
  bool get fullscreenSupported => true;
  @override
  bool get fullscreen => _fullscreen;
  @override
  Stream<bool> get fullscreenChanges => _fullscreenChanges.stream;
  @override
  void onWindowEnterFullScreen() => _setFullscreen(true);
  @override
  void onWindowLeaveFullScreen() => _setFullscreen(false);
  @override
  Future<void> setFullscreen(bool enabled) async {
    await FullscreenHelper.setFullscreen(enabled);
    final actual = await FullscreenHelper.isFullscreen();
    _setFullscreen(enabled || actual);
  }
  @override
  Stream<Map<String, dynamic>> get remoteCommands => backend.remoteCommandStream;
  @override
  Widget videoSurface({Key? key, required VideoZoomMode zoomMode}) =>
      AetherVideoView(key: key, zoomMode: switch (zoomMode) {
        VideoZoomMode.fit => 'fit',
        VideoZoomMode.fill => 'autoCrop',
        VideoZoomMode.stretch => 'stretch',
      });
  @override
  Future<void> setFrameRateMode(FrameRateMode mode, {double? sourceFps}) async {
    final rev = ++_rateRevision;
    _rateTimer?.cancel();
    final generation = _snapshot.sourceGeneration;
    await _displayRequest('set', rev, {'generation': generation, 'mode': mode.name, 'sourceFps': sourceFps});
    if (!_disposed && rev == _rateRevision && mode != FrameRateMode.off) {
      _rateTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_rateQueryPending) unawaited(_displayRequest('status', rev));
      });
    }
  }

  static const _display = MethodChannel('embyview/display_mode');
  Timer? _rateTimer;
  int _rateRevision = 0;
  bool _rateQueryPending = false;
  Future<void> _displayRequest(String method, int revision, [Map<String, Object?>? args]) async {
    _rateQueryPending = true;
    try {
      final wire = await _display.invokeMapMethod<String, dynamic>(method, args);
      if (_disposed || revision != _rateRevision || wire?['sourceGeneration'] != _snapshot.sourceGeneration) return;
      final rate = FrameRateSnapshot(
        mode: FrameRateMode.values.where((m) => m.name == wire!['mode']).firstOrNull ?? FrameRateMode.off,
        state: FrameRateState.values.where((m) => m.name == wire!['state']).firstOrNull ?? FrameRateState.unsupported,
        sourceFps: (wire!['sourceFps'] as num?)?.toDouble(),
        displayHz: (wire['displayHz'] as num?)?.toDouble(),
        reason: wire['reason'] as String?,
      );
      _snapshot = _snapshot.withFrameRate(rate);
      _changes.add(_snapshot);
    } on MissingPluginException {
      if (!_disposed && revision == _rateRevision) {
        _snapshot = _snapshot.withFrameRate(const FrameRateSnapshot(state: FrameRateState.unsupported));
        _changes.add(_snapshot);
      }
    } on PlatformException {
      if (!_disposed && revision == _rateRevision) {
        _snapshot = _snapshot.withFrameRate(const FrameRateSnapshot(state: FrameRateState.unavailable));
        _changes.add(_snapshot);
      }
    } finally {
      _rateQueryPending = false;
    }
  }

  @override
  Future<void> restoreDisplayMode() async {
    ++_rateRevision;
    _rateTimer?.cancel();
    try { await _display.invokeMethod<void>('restore'); } on MissingPluginException {} on PlatformException {}
  }
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    await restoreDisplayMode();
    windowManager.removeListener(this);
    await _fullscreenChanges.close();
    await _subscription.cancel();
    await _changes.close();
    await _subtitleCues.close();
  }
}

class NativePcmPacket {
  const NativePcmPacket({
    required this.sourceGeneration,
    required this.timelineGeneration,
    required this.sourceTime,
    required this.playbackTime,
    required this.pcm,
    required this.discontinuity,
    required this.dialogue,
  });
  final int sourceGeneration;
  final int timelineGeneration;
  final Duration sourceTime;
  final Duration playbackTime;
  final Uint8List pcm;
  final bool discontinuity;
  final bool dialogue;
  int get sampleRate => 48000;
  int get channels => 1;
  int get frameCount => pcm.length ~/ 4;
  factory NativePcmPacket.fromWire(Map<dynamic, dynamic> wire) {
    final pcm = wire['pcm'];
    if (pcm is! Uint8List ||
        pcm.isEmpty ||
        pcm.length % 4 != 0 ||
        pcm.length > 32768 ||
        wire['sampleRate'] != 48000 ||
        wire['channels'] != 1) {
      throw const FormatException('Invalid native PCM packet');
    }
    int number(String key) => (wire[key] as num?)?.toInt() ?? 0;
    return NativePcmPacket(
      sourceGeneration: number('sourceGeneration'),
      timelineGeneration: number('timelineGeneration'),
      sourceTime: Duration(microseconds: number('sourceTimeUs')),
      playbackTime: Duration(microseconds: number('playbackTimeUs')),
      pcm: pcm,
      discontinuity: wire['discontinuity'] == true,
      dialogue: wire['dialogue'] == true,
    );
  }
}

/// Single-consumer, acknowledgement-driven stream. At most one batch is in flight;
/// the native ring drops old PCM and marks the next packet when a consumer falls behind.
class NativePlaybackAudioInput {
  static const _control = MethodChannel('embyview/audio_control');
  static const _events = EventChannel('embyview/audio_events');
  Future<bool> start({bool dialogue = true}) async =>
      await _control.invokeMethod<bool>('start', {'dialogue': dialogue}) ??
      false;
  Future<void> stop() => _control.invokeMethod<void>('stop');
  Future<({bool available, String? reason})> aheadAvailability() async {
    final wire = await _control.invokeMapMethod<String, dynamic>(
      'aheadAvailability',
    );
    return (
      available: wire?['available'] == true,
      reason: wire?['reason'] as String?,
    );
  }

  Stream<NativePcmPacket> get packets {
    late StreamController<NativePcmPacket> output;
    StreamSubscription<dynamic>? native;
    final pending = <NativePcmPacket>[];
    int? sequence;
    var paused = false;
    var draining = false;
    var cancelled = false;
    Future<void> drain() async {
      if (draining || cancelled) return;
      draining = true;
      try {
        while (!paused && pending.isNotEmpty && !cancelled) {
          output.add(pending.removeAt(0));
        }
        if (!paused && pending.isEmpty && sequence != null && !cancelled) {
          final acknowledged = sequence;
          sequence = null;
          await _control.invokeMethod<void>('ack', {'sequence': acknowledged});
        }
      } catch (error, stack) {
        if (!cancelled) output.addError(error, stack);
      } finally {
        draining = false;
        // The native ack can release the next batch before its RPC reply arrives.
        if (pending.isNotEmpty && !paused && !cancelled) unawaited(drain());
      }
    }

    output = StreamController<NativePcmPacket>(
      sync: true,
      onListen: () {
        native = _events.receiveBroadcastStream().listen(
          (raw) {
            if (raw is! Map || raw['event'] != 'pcm' || cancelled) return;
            try {
              final buffers = raw['buffers'];
              if (buffers is! List ||
                  buffers.isEmpty ||
                  buffers.length > 4 ||
                  sequence != null) {
                throw const FormatException('Invalid native PCM batch');
              }
              sequence = (raw['sequence'] as num).toInt();
              pending.addAll(
                buffers.map(
                  (packet) => NativePcmPacket.fromWire(packet as Map),
                ),
              );
              unawaited(drain());
            } catch (error, stack) {
              output.addError(error, stack);
            }
          },
          onError: output.addError,
          onDone: output.close,
        );
      },
      onPause: () {
        paused = true;
        native?.pause();
      },
      onResume: () {
        paused = false;
        native?.resume();
        unawaited(drain());
      },
      onCancel: () async {
        cancelled = true;
        pending.clear();
        await native?.cancel();
      },
    );
    return output.stream;
  }
}
