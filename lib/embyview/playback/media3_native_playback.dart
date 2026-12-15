import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:moonfin_native_video/moonfin_native_video.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../playback/media3_player_backend.dart';
import '../../util/platform_detection.dart';
import '../contracts/playback.dart';
import '../contracts/common.dart';
import '../contracts/internal/playback_kernel.dart';

bool get _usesTvVideoSurface =>
    PlatformDetection.isAndroid &&
    PlatformDetection.isTV &&
    !PlatformDetection.canUsePhoneLayout;

/// Android port. All native facts come through the backend's one event stream;
/// neither this port nor the TV page creates a second player or event channel.
class Media3NativePlayback implements EmbyViewNativePlayback {
  Media3NativePlayback(this.backend) {
    _subscription = backend.embyViewNativeFacts.listen(_onFact);
  }
  @override
  final Media3PlayerBackend backend;
  late final StreamSubscription<Map<String, dynamic>> _subscription;
  final _changes = StreamController<NativePlaybackSnapshot>.broadcast();
  final _cues =
      StreamController<
        ({int sourceGeneration, LiveNativeSubtitleCue? cue})
      >.broadcast();
  NativePlaybackSnapshot _snapshot = const NativePlaybackSnapshot(
    frameRate: FrameRateSnapshot(),
  );
  int _revision = 0;
  final Key _tvSurfaceKey = UniqueKey();

  @override
  NativePlaybackSnapshot get snapshot => _snapshot;
  @override
  Stream<NativePlaybackSnapshot> get changes => _changes.stream;
  @override
  Stream<({int sourceGeneration, LiveNativeSubtitleCue? cue})>
  get subtitleCues => _cues.stream;

  void _onFact(Map<String, dynamic> event) {
    final generation = event['sourceGeneration'];
    if (generation != _snapshot.sourceGeneration) return;
    final kind = event['event'];
    if (kind == 'embyViewSubtitleCue') {
      final primary = event['primaryText'] as String?;
      final secondary = event['secondaryText'] as String?;
      final start = Duration(
        milliseconds: (event['startMs'] as num?)?.toInt() ?? 0,
      );
      final end = Duration(
        milliseconds: (event['endMs'] as num?)?.toInt() ?? 0,
      );
      _cues.add((
        sourceGeneration: generation as int,
        cue: (primary?.isNotEmpty == true || secondary?.isNotEmpty == true)
            ? LiveNativeSubtitleCue(
                id: '$generation:${start.inMilliseconds}:$primary:$secondary',
                start: start,
                end: end,
                primaryText: primary,
                secondaryText: secondary,
              )
            : null,
      ));
      return;
    }
    if (kind != 'firstFrameRendered' &&
        kind != 'embyViewAudioOutput' &&
        kind != 'embyViewFrameRate')
      return;
    final audio = kind == 'embyViewAudioOutput'
        ? _audioOutputFromWire(event)
        : _snapshot.audioOutput;
    final rate = kind == 'embyViewFrameRate'
        ? FrameRateSnapshot(
            sourceFps: (event['detectedFrameRate'] as num?)?.toDouble(),
            displayHz: (event['displayHz'] as num?)?.toDouble(),
            mode: FrameRateMode.values.where((m) => m.name == event['evFrameRateMode']).firstOrNull ?? FrameRateMode.off,
            state: FrameRateState.values.where((m) => m.name == event['evFrameRateState']).firstOrNull ?? FrameRateState.idle,
            reason: event['evFrameRateReason'] as String?,
          )
        : _snapshot.frameRate;
    _snapshot = NativePlaybackSnapshot(
      sourceGeneration: generation as int,
      engineSourceId: event['evSourceToken'].toString(),
      firstFrame: _snapshot.firstFrame || kind == 'firstFrameRendered',
      audioOutput: audio,
      frameRate: rate,
    );
    _changes.add(_snapshot);
  }

  AudioOutputSnapshot _audioOutputFromWire(Map<String, dynamic> wire) {
    AudioOutputDevice? device(dynamic value) {
      if (value is! Map || value['id'] is! String || value['name'] is! String) return null;
      return AudioOutputDevice(id: value['id'] as String, name: value['name'] as String,
        kind: AudioOutputKind.values.where((kind) => kind.name == value['kind']).firstOrNull ?? AudioOutputKind.unknown);
    }
    return AudioOutputSnapshot(
      switchingSupported: wire['switchingSupported'] == true,
      current: device(wire['current']),
      devices: List.unmodifiable((wire['devices'] as List? ?? []).map(device).whereType<AudioOutputDevice>()),
      delivery: AudioDelivery.values.where((value) => value.name == wire['delivery']).firstOrNull ?? AudioDelivery.unknown,
      encoding: wire['encoding'] as String?,
      pendingDeviceId: wire['pendingDeviceId'] as String?,
      lastBluetoothDeviceId: wire['lastBluetoothDeviceId'] as String?,
      lastBluetoothDeviceName: wire['lastBluetoothDeviceName'] as String?,
      failure: wire['failure'] is String ? EmbyViewFailure(wire['failure'] as String, code: 'audioOutput') : null,
    );
  }

  @override
  void configureNextSource({
    required int sourceGeneration,
    int? sessionCacheByteBudget,
    bool anime4k = false,
  }) {
    ++_revision;
    _snapshot = NativePlaybackSnapshot(
      sourceGeneration: sourceGeneration,
      frameRate: const FrameRateSnapshot(),
    );
    backend.configureNextEmbyViewSource(
      sourceGeneration,
      tunnelingEnabledByDefault: true,
    );
  }

  @override
  bool hasMountedSubtitle(String url) =>
      backend.hasMountedEmbyViewSubtitle(url);
  @override
  void stageAdditionalSubtitles(List<NativeSidecar> subtitles) =>
      backend.stageAdditionalEmbyViewSubtitles([
        for (final s in subtitles)
          {
            'url': s.url,
            'title': s.title,
            'language': s.language,
            'codec': s.codec,
            'isDefault': false,
            'evAdditional': true,
          },
      ]);

  // The shared session retains the registered sidecar's metadata. Do not
  // select a different native track merely because a directory scan found it.
  @override
  Future<void> loadExternalSubtitle(
    String url, {
    String? title,
    String? language,
    String? codec,
    int? sourceGeneration,
    bool select = true,
  }) async {
    if (sourceGeneration != null &&
        sourceGeneration != _snapshot.sourceGeneration) {
      throw NativeSubtitleSelectionFailed();
    }
    if (!select) return;
    final generation = _snapshot.sourceGeneration;
    final revision = ++_revision;
    try {
      await backend.selectEmbyViewExternalSubtitle(
        url,
        title: title,
        language: language,
        codec: codec,
        revision: revision,
      );
    } catch (_) {
      throw NativeSubtitleSelectionFailed();
    }
    if (_snapshot.sourceGeneration != generation || revision != _revision) {
      throw NativeSubtitleSelectionFailed();
    }
  }

  @override
  Future<void> supersedeExternalSubtitleSelection() =>
      backend.supersedeEmbyViewExternalSubtitle(++_revision);
  @override
  Future<void> setLearningSubtitleCapture({
    required bool enabled,
    required bool hideNative,
  }) => backend.setEmbyViewLearningCapture(
    enabled: enabled,
    hideNative: hideNative,
  );

  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) =>
      backend.setSubtitleSafeInsets(
        left: insets.left,
        top: insets.top,
        right: insets.right,
        bottom: insets.bottom,
      );

  @override
  Widget videoSurface({Key? key, required VideoZoomMode zoomMode}) =>
      _Media3Surface(
        // The TV host owns the prepared player. A generation key can arrive
        // after setSource; remounting here disposes that player and its media.
        // Media3 already refreshes its decoder/surface when the source changes.
        key: _usesTvVideoSurface ? _tvSurfaceKey : key,
        backend: backend,
        zoomMode: zoomMode,
      );
  @override
  Stream<Map<String, dynamic>> get remoteCommands => const Stream.empty();
  @override
  bool get fullscreenSupported => false;
  @override
  bool get fullscreen => false;
  @override
  Stream<bool> get fullscreenChanges => const Stream.empty();
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> setAnime4k(bool enabled) async {}
  @override
  Future<void> setAnime4kComparison(double? split) async {}
  @override
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFrameRateMode(
    FrameRateMode mode, {
    double? sourceFps,
  }) => backend.setEmbyViewFrameRateMode(mode.name);
  @override
  Future<void> restoreDisplayMode() => backend.setEmbyViewFrameRateMode(FrameRateMode.off.name);
  @override
  Future<void> selectAudioOutput(String deviceId) =>
      _audioControl(() => backend.selectEmbyViewAudioOutput(deviceId));
  @override
  Future<void> openAudioOutputSettings() => _audioControl(() async {
    try {
      await backend.openEmbyViewAudioOutputSettings();
    } on PlatformException catch (error) {
      if (error.code != 'AUDIO_OUTPUT_PERMISSION_REQUIRED') rethrow;
      final permission = await Permission.bluetoothConnect.request();
      if (!permission.isGranted) {
        throw const EmbyViewFailure('打开系统蓝牙设置需要附近设备权限', code: 'audioOutput');
      }
      await backend.openEmbyViewAudioOutputSettings();
    }
  });

  Future<void> _audioControl(Future<void> Function() action) async {
    try {
      await action();
    } on PlatformException catch (error) {
      throw EmbyViewFailure(error.message ?? '音频输出操作失败', code: 'audioOutput');
    } on StateError {
      throw const EmbyViewFailure('播放源已变更', code: 'audioOutput');
    }
  }
  @override
  Future<void> dispose() async {
    backend.clearEmbyViewSource();
    await _subscription.cancel();
    await _changes.close();
    await _cues.close();
  }
}

class _Media3Surface extends StatefulWidget {
  const _Media3Surface({
    super.key,
    required this.backend,
    required this.zoomMode,
  });
  final Media3PlayerBackend backend;
  final VideoZoomMode zoomMode;
  @override
  State<_Media3Surface> createState() => _Media3SurfaceState();
}

class _Media3SurfaceState extends State<_Media3Surface> {
  void _zoom() => unawaited(
    widget.backend.setZoomMode(switch (widget.zoomMode) {
      VideoZoomMode.fit => 'fit',
      VideoZoomMode.fill => 'zoomToFill',
      VideoZoomMode.stretch => 'stretch',
    }),
  );
  @override
  void didUpdateWidget(covariant _Media3Surface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoomMode != widget.zoomMode) _zoom();
  }

  @override
  Widget build(BuildContext context) => _usesTvVideoSurface
      ? Media3TvVideoView(onAttached: _zoom)
      : Media3VideoView(role: 'main', onPlatformViewCreated: (_) => _zoom());
}
