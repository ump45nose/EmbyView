import 'package:flutter/services.dart';

import '../contracts/learning.dart';
import 'native_playback.dart';

/// The learning logic supplies an already padded playback-clock interval.
final class MacClipCapturer implements ClipCapturer {
  MacClipCapturer({
    required this.sourceGeneration,
    this.channel = const MethodChannel('embyview/audio_control'),
  });

  final int Function() sourceGeneration;
  final MethodChannel channel;
  int? _enabledGeneration;
  int _learningRevision = 0;

  /// Native ownership is independent of the AI subtitle event stream.
  Future<void> setEnabled(bool enabled) async {
    final generation = sourceGeneration();
    final next = enabled && generation > 0 ? generation : null;
    if (_enabledGeneration != next) {
      _enabledGeneration = next;
      _learningRevision++;
    }
    if (generation <= 0) return;
    try {
      await channel.invokeMethod<void>('setClipCapture', {
        'sourceGeneration': generation,
        'enabled': enabled,
      });
    } catch (_) {
      // Clip capture is optional; never break the existing subtitle capture.
    }
  }

  @override
  Future<Uint8List?> capture({
    required Duration start,
    required Duration end,
  }) async {
    if (start.isNegative ||
        end <= start ||
        end - start > const Duration(seconds: 30)) {
      return null;
    }
    try {
      final generation = sourceGeneration();
      if (generation <= 0 || _enabledGeneration != generation) return null;
      final revision = _learningRevision;
      final bytes = await channel.invokeMethod<Uint8List>('captureClip', {
        'sourceGeneration': generation,
        'startUs': start.inMicroseconds,
        'endUs': end.inMicroseconds,
      });
      if (sourceGeneration() != generation ||
          _enabledGeneration != generation ||
          _learningRevision != revision ||
          bytes == null ||
          bytes.isEmpty) {
        return null;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }
}

/// Account-owned Mac playback host. Stage 5 can pass this host's capturer to
/// LearningLogic without changing the shared playback or learning contracts.
final class MacClipNativePlayback extends AetherNativePlayback
    implements ClipCapturer {
  MacClipNativePlayback(super.backend);

  bool _closed = false;
  late final _capturer = MacClipCapturer(
    sourceGeneration: () => _closed ? 0 : snapshot.sourceGeneration,
  );

  @override
  Future<void> setLearningSubtitleCapture({
    required bool enabled,
    required bool hideNative,
  }) async {
    // PlaybackSession.setLearningCapture already routes here, including the
    // restoration on first frame after a same-media source reopen.
    if (_closed) return;
    await Future.wait<void>([
      super.setLearningSubtitleCapture(
        enabled: enabled,
        hideNative: hideNative,
      ),
      _capturer.setEnabled(enabled),
    ]);
  }

  @override
  Future<Uint8List?> capture({
    required Duration start,
    required Duration end,
  }) => _capturer.capture(start: start, end: end);

  @override
  Future<void> dispose() async {
    final release = _capturer.setEnabled(false);
    _closed = true;
    try {
      await release;
    } finally {
      await super.dispose();
    }
  }
}
