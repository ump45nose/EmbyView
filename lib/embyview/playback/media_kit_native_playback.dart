import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../playback/hdr_composition.dart';
import '../../playback/hdr_output_controller.dart';
import '../../playback/media_kit_player_backend.dart';
import '../../ui/screens/playback/hdr_overlay_capture.dart';
import '../contracts/common.dart';
import '../contracts/internal/playback_kernel.dart';
import '../contracts/playback.dart';

/// Windows / media_kit native playback port wrapping Moonfin's shared
/// [MediaKitPlayerBackend].
class MediaKitNativePlayback implements EmbyViewNativePlayback {
  MediaKitNativePlayback(
    this.backend, {
    Future<bool> Function(Uri uri)? launchExternalUri,
  }) : _launchExternalUri = launchExternalUri ?? _defaultLaunchExternalUri {
    final player = backend.player;
    _rawAudioDevices = List<AudioDevice>.of(player.state.audioDevices);
    _rawAudioDevice = player.state.audioDevice;
    _snapshot = NativePlaybackSnapshot(
      sourceGeneration: 0,
      firstFrame: false,
      anime4k: _unsupportedAnime4k,
      pictureInPictureSupported: false,
      audioOutput: _buildAudioOutputSnapshot(
        devices: _rawAudioDevices,
        current: _rawAudioDevice,
      ),
      frameRate: _unsupportedFrameRate,
    );

    _subscriptions.addAll([
      player.stream.videoParams.listen(_onVideoParams),
      player.stream.playing.listen(_onPlaying),
      player.stream.subtitle.listen(_onSubtitle),
      player.stream.audioDevices.listen(_onAudioDevices),
      player.stream.audioDevice.listen(_onAudioDevice),
    ]);
  }

  static const Anime4kSnapshot _unsupportedAnime4k = Anime4kSnapshot(
    supported: false,
    state: Anime4kState.unsupported,
  );

  static const FrameRateSnapshot _unsupportedFrameRate = FrameRateSnapshot(
    mode: FrameRateMode.off,
    state: FrameRateState.unsupported,
  );

  static final Uri _windowsSoundSettingsUri = Uri.parse('ms-settings:sound');
  static final RegExp _windowsFileUriDrivePattern = RegExp(r'^/[A-Za-z]:(/|$)');

  static Future<bool> _defaultLaunchExternalUri(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  final MediaKitPlayerBackend backend;

  final Future<bool> Function(Uri uri) _launchExternalUri;
  final _changes = StreamController<NativePlaybackSnapshot>.broadcast();
  final _subtitleCues =
      StreamController<
        ({int sourceGeneration, LiveNativeSubtitleCue? cue})
      >.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, NativeSidecar> _stagedSubtitles = {};

  late NativePlaybackSnapshot _snapshot;
  late List<AudioDevice> _rawAudioDevices;
  late AudioDevice _rawAudioDevice;

  int _subtitleRevision = 0;
  int _cueSequence = 0;
  bool _learningCaptureEnabled = false;
  bool _hideNativeSubtitles = false;
  bool _disposed = false;

  @override
  NativePlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<NativePlaybackSnapshot> get changes => _changes.stream;

  @override
  Stream<({int sourceGeneration, LiveNativeSubtitleCue? cue})>
  get subtitleCues => _subtitleCues.stream;

  @override
  Stream<Map<String, dynamic>> get remoteCommands => const Stream.empty();

  @override
  Widget videoSurface({Key? key, required VideoZoomMode zoomMode}) =>
      _MediaKitVideoSurface(
        key: key,
        backend: backend,
        zoomMode: zoomMode,
      );

  @override
  void configureNextSource({
    required int sourceGeneration,
    int? sessionCacheByteBudget,
    bool anime4k = false,
  }) {
    if (_disposed) return;
    ++_subtitleRevision;
    _stagedSubtitles.clear();
    _learningCaptureEnabled = false;
    _hideNativeSubtitles = false;
    _snapshot = NativePlaybackSnapshot(
      sourceGeneration: sourceGeneration,
      firstFrame: false,
      anime4k: _unsupportedAnime4k,
      pictureInPictureSupported: false,
      audioOutput: _snapshot.audioOutput,
      frameRate: _unsupportedFrameRate,
    );
    unawaited(backend.setEmbyViewNativeSubtitlesSuppressed(false));
    final controller = backend.videoController;
    if (controller != null) {
      unawaited(
        controller.waitUntilFirstFrameRendered
            .then((_) {
              if (!_disposed &&
                  _snapshot.sourceGeneration == sourceGeneration) {
                _markFirstFrame();
              }
            })
            .catchError((Object _) {}),
      );
    }
  }

  void _onVideoParams(VideoParams params) {
    if (_disposed) return;
    final hasDimensions =
        ((params.w ?? 0) > 0 && (params.h ?? 0) > 0) ||
        ((params.dw ?? 0) > 0 && (params.dh ?? 0) > 0);
    if (hasDimensions) {
      _markFirstFrame();
    }
  }

  void _onPlaying(bool playing) {
    if (_disposed || !playing) return;
    _markFirstFrame();
  }

  void _markFirstFrame() {
    if (_disposed || _snapshot.firstFrame) return;
    _snapshot = NativePlaybackSnapshot(
      sourceGeneration: _snapshot.sourceGeneration,
      engineSourceId: _snapshot.engineSourceId,
      firstFrame: true,
      anime4k: _unsupportedAnime4k,
      pictureInPictureSupported: false,
      audioOutput: _snapshot.audioOutput,
      frameRate: _unsupportedFrameRate,
    );
    _changes.add(_snapshot);
  }

  @override
  bool hasMountedSubtitle(String url) => true;

  @override
  void stageAdditionalSubtitles(List<NativeSidecar> subtitles) {
    for (final subtitle in subtitles) {
      _stagedSubtitles[subtitle.url] = subtitle;
    }
  }

  /// Resolves a `file://` URI into a local file path (supporting Windows drive
  /// paths as well as POSIX paths), while preserving `http(s)://` URLs as-is.
  static String resolveSubtitleTarget(String url) {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.scheme.toLowerCase() == 'file') {
      final useWindowsPath =
          Platform.isWindows ||
          _windowsFileUriDrivePattern.hasMatch(uri.path) ||
          uri.host.isNotEmpty;
      return uri.toFilePath(windows: useWindowsPath);
    }
    return trimmed;
  }

  @override
  Future<void> loadExternalSubtitle(
    String url, {
    String? title,
    String? language,
    String? codec,
    int? sourceGeneration,
    bool select = true,
  }) async {
    if (_disposed) throw NativeSubtitleSelectionFailed();
    if (sourceGeneration != null &&
        sourceGeneration != _snapshot.sourceGeneration) {
      throw NativeSubtitleSelectionFailed();
    }
    final generation = _snapshot.sourceGeneration;
    final revision = ++_subtitleRevision;

    final String resolvedTarget;
    try {
      resolvedTarget = resolveSubtitleTarget(url);
    } catch (_) {
      throw NativeSubtitleSelectionFailed();
    }
    if (resolvedTarget.isEmpty) {
      throw NativeSubtitleSelectionFailed();
    }

    final native = backend.player.platform;
    if (native is! NativePlayer) {
      throw NativeSubtitleSelectionFailed();
    }

    final staged = _stagedSubtitles[url];
    final resolvedTitle = (title != null && title.isNotEmpty)
        ? title
        : (staged?.title?.isNotEmpty == true ? staged!.title! : 'external');
    final resolvedLanguage = language ?? staged?.language ?? '';

    try {
      await native.command([
        'sub-add',
        resolvedTarget,
        select ? 'select' : 'auto',
        resolvedTitle,
        resolvedLanguage,
      ]);
    } catch (_) {
      throw NativeSubtitleSelectionFailed();
    }

    if (_disposed ||
        _snapshot.sourceGeneration != generation ||
        revision != _subtitleRevision) {
      throw NativeSubtitleSelectionFailed();
    }
    if (_hideNativeSubtitles) {
      await backend.setEmbyViewNativeSubtitlesSuppressed(true);
    }
  }

  @override
  Future<void> supersedeExternalSubtitleSelection() async {
    ++_subtitleRevision;
  }

  @override
  Future<void> setLearningSubtitleCapture({
    required bool enabled,
    required bool hideNative,
  }) async {
    if (_disposed) return;
    final wasEnabled = _learningCaptureEnabled;
    _learningCaptureEnabled = enabled;
    _hideNativeSubtitles = enabled && hideNative;
    await backend.setEmbyViewNativeSubtitlesSuppressed(_hideNativeSubtitles);
    if (!_disposed &&
        !wasEnabled &&
        _learningCaptureEnabled &&
        backend.player.state.subtitle.any((line) => line.trim().isNotEmpty)) {
      _onSubtitle(backend.player.state.subtitle);
    }
  }

  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {
    if (_disposed) return;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      final view = PlatformDispatcher.instance.implicitView;
      final height = view == null ? 0.0 : view.physicalSize.height / view.devicePixelRatio;
      await backend.setEmbyViewSubtitleLift(height > 0 ? insets.bottom / height : 0);
      return;
    }
    if (!Platform.isAndroid) return;
    // mpv's sub-margin-x is symmetric and cannot inset only the right side
    // for a side panel; apply bottom inset via sub-margin-y on Android.
    await backend.setEmbyViewSubtitleSafeBottomInset(insets.bottom);
  }

  void _onSubtitle(List<String> lines) {
    if (_disposed || !_learningCaptureEnabled) return;
    final primaryRaw = lines.isNotEmpty ? lines[0].trim() : '';
    final secondaryRaw = lines.length > 1 ? lines[1].trim() : '';
    final primary = primaryRaw.isEmpty ? null : primaryRaw;
    final secondary = secondaryRaw.isEmpty ? null : secondaryRaw;
    final generation = _snapshot.sourceGeneration;
    if (primary == null && secondary == null) {
      _subtitleCues.add((sourceGeneration: generation, cue: null));
      return;
    }
    final position = backend.player.state.position;
    _subtitleCues.add((
      sourceGeneration: generation,
      cue: LiveNativeSubtitleCue(
        id: '$generation:${++_cueSequence}:${position.inMilliseconds}',
        start: position,
        end: position,
        primaryText: primary,
        secondaryText: secondary,
      ),
    ));
  }

  void _onAudioDevices(List<AudioDevice> devices) {
    if (_disposed) return;
    _rawAudioDevices = List<AudioDevice>.of(devices);
    _publishAudioOutput();
  }

  void _onAudioDevice(AudioDevice device) {
    if (_disposed) return;
    _rawAudioDevice = device;
    _publishAudioOutput();
  }

  void _publishAudioOutput() {
    final audioOutput = _buildAudioOutputSnapshot(
      devices: _rawAudioDevices,
      current: _rawAudioDevice,
    );
    _snapshot = NativePlaybackSnapshot(
      sourceGeneration: _snapshot.sourceGeneration,
      engineSourceId: _snapshot.engineSourceId,
      firstFrame: _snapshot.firstFrame,
      anime4k: _unsupportedAnime4k,
      pictureInPictureSupported: false,
      audioOutput: audioOutput,
      frameRate: _unsupportedFrameRate,
    );
    _changes.add(_snapshot);
  }

  static AudioOutputSnapshot _buildAudioOutputSnapshot({
    required List<AudioDevice> devices,
    required AudioDevice current,
  }) {
    final mapped = <AudioOutputDevice>[];
    final seenIds = <String>{};
    for (final device in devices) {
      if (device.name.isEmpty || !seenIds.add(device.name)) continue;
      mapped.add(_mapAudioDevice(device));
    }
    AudioOutputDevice? currentDevice;
    if (current.name.isNotEmpty) {
      currentDevice = mapped
          .where((device) => device.id == current.name)
          .firstOrNull;
      currentDevice ??= _mapAudioDevice(current);
    }
    return AudioOutputSnapshot(
      switchingSupported: true,
      current: currentDevice,
      devices: List.unmodifiable(mapped),
    );
  }

  static AudioOutputDevice _mapAudioDevice(AudioDevice device) {
    if (device.name == 'auto') {
      return const AudioOutputDevice(
        id: 'auto',
        name: '系统默认',
        kind: AudioOutputKind.other,
      );
    }
    final displayName = device.description.trim().isNotEmpty
        ? device.description.trim()
        : device.name;
    return AudioOutputDevice(
      id: device.name,
      name: displayName,
      kind: _inferAudioOutputKind(device.name, device.description),
    );
  }

  static AudioOutputKind _inferAudioOutputKind(
    String name,
    String description,
  ) {
    final combined = '$name $description'.toLowerCase();
    if (combined.contains('bluetooth') ||
        combined.contains('airpods') ||
        combined.contains('bthhf') ||
        combined.contains('a2dp') ||
        combined.contains('蓝牙')) {
      return AudioOutputKind.bluetooth;
    }
    if (combined.contains('hdmi') ||
        combined.contains('displayport') ||
        combined.contains('spdif') ||
        combined.contains('optical') ||
        combined.contains('avr') ||
        combined.contains('nvidia high definition') ||
        combined.contains('amd high definition') ||
        combined.contains('intel(r) display') ||
        combined.contains('功放') ||
        combined.contains('电视')) {
      return AudioOutputKind.hdmi;
    }
    if (combined.contains('headphone') ||
        combined.contains('headset') ||
        combined.contains('earphone') ||
        combined.contains('earbud') ||
        combined.contains('耳机')) {
      return AudioOutputKind.other;
    }
    if (combined.contains('speaker') ||
        combined.contains('realtek') ||
        combined.contains('built-in') ||
        combined.contains('internal') ||
        combined.contains('扬声器')) {
      return AudioOutputKind.speaker;
    }
    return AudioOutputKind.other;
  }

  @override
  Future<void> selectAudioOutput(String deviceId) async {
    final target = _rawAudioDevices
        .where((device) => device.name == deviceId)
        .firstOrNull ??
        (deviceId == 'auto' ? AudioDevice.auto() : AudioDevice(deviceId, ''));
    try {
      await backend.player.setAudioDevice(target);
    } catch (error) {
      throw EmbyViewFailure(
        '切换音频输出失败：$error',
        code: 'audioOutput',
      );
    }
  }

  @override
  Future<void> openAudioOutputSettings() async {
    try {
      final launched = await _launchExternalUri(_windowsSoundSettingsUri);
      if (!launched) {
        throw const EmbyViewFailure('无法打开系统声音设置', code: 'audioOutput');
      }
    } on EmbyViewFailure {
      rethrow;
    } catch (_) {
      throw const EmbyViewFailure('无法打开系统声音设置', code: 'audioOutput');
    }
  }

  @override
  Future<void> setAnime4k(bool enabled) async {}

  @override
  Future<void> setAnime4kComparison(double? split) async {}

  @override
  Future<void> setPictureInPicture(bool enabled) async {}

  @override
  bool get fullscreenSupported => false;

  @override
  bool get fullscreen => false;

  @override
  Stream<bool> get fullscreenChanges => const Stream.empty();

  @override
  Future<void> setFullscreen(bool enabled) async {}

  @override
  Future<void> setFrameRateMode(
    FrameRateMode mode, {
    double? sourceFps,
  }) async {}

  @override
  Future<void> restoreDisplayMode() async {}

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    ++_subtitleRevision;
    _learningCaptureEnabled = false;
    _hideNativeSubtitles = false;
    await backend.setEmbyViewNativeSubtitlesSuppressed(false);
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _changes.close();
    await _subtitleCues.close();
  }
}

class _MediaKitVideoSurface extends StatefulWidget {
  const _MediaKitVideoSurface({
    super.key,
    required this.backend,
    required this.zoomMode,
  });

  final MediaKitPlayerBackend backend;
  final VideoZoomMode zoomMode;

  @override
  State<_MediaKitVideoSurface> createState() => _MediaKitVideoSurfaceState();
}

class _MediaKitVideoSurfaceState extends State<_MediaKitVideoSurface> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.backend.ensureNativeHdrForPresenter(this));
  }

  @override
  void didUpdateWidget(covariant _MediaKitVideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.backend, widget.backend)) {
      unawaited(oldWidget.backend.hdrOutput.window.release(this));
      unawaited(oldWidget.backend.releaseNativeHdrPresenter(this));
      unawaited(widget.backend.ensureNativeHdrForPresenter(this));
    }
  }

  @override
  void dispose() {
    unawaited(widget.backend.hdrOutput.window.release(this));
    unawaited(widget.backend.releaseNativeHdrPresenter(this));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HdrOutputStatus>(
      valueListenable: widget.backend.hdrOutput.status,
      builder: (context, _, _) {
        if (widget.backend.hdrOutput.isEngaged) {
          final routeCovered = ModalRoute.of(context)?.isCurrent == false;
          return HdrVideoGeometry(
            showVideo: HdrComposition.videoBehindFlutter || !routeCovered,
            onGeometry: (rect) =>
                unawaited(widget.backend.hdrOutput.window.claim(this, rect)),
            onDetached: () =>
                unawaited(widget.backend.hdrOutput.window.release(this)),
          );
        }
        final controller = widget.backend.videoController;
        if (controller == null) {
          return const ColoredBox(color: Color(0xFF000000));
        }
        return Video(
          controller: controller,
          controls: NoVideoControls,
          subtitleViewConfiguration: const SubtitleViewConfiguration(
            visible: false,
          ),
          fit: switch (widget.zoomMode) {
            VideoZoomMode.fit => BoxFit.contain,
            VideoZoomMode.fill => BoxFit.cover,
            VideoZoomMode.stretch => BoxFit.fill,
          },
          fill: const Color(0xFF000000),
          pauseUponEnteringBackgroundMode: false,
        );
      },
    );
  }
}
