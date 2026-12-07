import 'dart:async';

import 'package:flutter/services.dart';

import '../../util/platform_detection.dart';
import '../contracts/learning.dart';
import '../contracts/playback.dart';
import 'media3_native_playback.dart';
import 'moonfin_playback.dart';

typedef AndroidClipSource = ({int generation, int token});

/// Read-only Media3 PCM capture. The UI owns one instance per phone player,
/// explicitly enables it with the learning mode, and disposes it on exit.
final class AndroidClipCapturer implements ClipCapturer {
  AndroidClipCapturer({
    required AndroidClipSource? Function() source,
    this.channel = const MethodChannel('moonfin/media3_video_control'),
  }) : _source = source;

  /// Binds the account's actual Media3 backend to this particular session.
  /// No new player, EventChannel, or backend is created. Other platforms
  /// (including a TV using the touch layout) always have no capture source.
  factory AndroidClipCapturer.forSession({
    required PlaybackSession session,
    required EmbyViewPlayback? playback,
    MethodChannel channel = const MethodChannel('moonfin/media3_video_control'),
  }) {
    final native = playback is MoonfinPlaybackAdapter ? playback.native : null;
    final phone =
        PlatformDetection.isAndroid &&
        !PlatformDetection.isTvDevice &&
        !PlatformDetection.isTV;
    final capturer = AndroidClipCapturer(
      channel: channel,
      source: () {
        if (!phone || native is! Media3NativePlayback) return null;
        final snapshot = session.snapshot;
        final media = native.snapshot;
        final token = int.tryParse(media.engineSourceId ?? '');
        if (token == null ||
            snapshot.generation <= 0 ||
            media.sourceGeneration != snapshot.generation ||
            snapshot.phase == PlaybackPhase.ended ||
            snapshot.phase == PlaybackPhase.failed)
          return null;
        return (generation: media.sourceGeneration, token: token);
      },
    );
    if (phone && native is Media3NativePlayback) {
      capturer._subscriptions.add(
        session.changes.listen((_) {
          capturer._sourceChanged();
        }),
      );
      capturer._subscriptions.add(
        native.changes.listen((_) {
          capturer._sourceChanged();
        }),
      );
    }
    return capturer;
  }

  final MethodChannel channel;
  final AndroidClipSource? Function() _source;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  AndroidClipSource? _bound;
  AndroidClipSource? _observed;
  bool _enabled = false;
  bool _disposed = false;
  int _revision = 0;
  Future<void> _pending = Future.value();

  void _sourceChanged() {
    final source = _source();
    if (source == _observed) return;
    _observed = source;
    _revision++;
    if (_enabled && !_disposed) unawaited(_reconcile());
  }

  /// Enable/disable the native ring alongside LearningLogic.setEnabled.
  /// This is separate from subtitle cue capture: TV never opts into PCM.
  Future<void> setEnabled(bool enabled) {
    if (_disposed) return Future.value();
    if (_enabled != enabled) _revision++;
    _enabled = enabled;
    _observed = _source();
    // Explicit re-enable also re-arms a remounted native view with the same
    // source token. On an already-enabled view this is idempotent.
    return _reconcile(rearm: enabled);
  }

  Future<void> _reconcile({bool rearm = false}) {
    _pending = _pending.then((_) async {
      final next = _enabled && !_disposed ? _source() : null;
      if (next == _bound && !rearm) return;
      if (next != _bound) {
        final old = _bound;
        _bound = null;
        if (old != null) await _setNative(old, false);
      }
      if (next != null && _enabled && !_disposed && _source() == next) {
        final accepted = await _setNative(next, true);
        if (accepted && _enabled && !_disposed && _source() == next) {
          _bound = next;
        } else {
          _bound = null;
          if (accepted) await _setNative(next, false);
        }
      }
    });
    return _pending;
  }

  Future<bool> _setNative(AndroidClipSource source, bool enabled) async {
    try {
      return await channel.invokeMethod<bool>('setEmbyViewClipCapture', {
            'evSourceToken': source.token,
            'enabled': enabled,
          }) ==
          true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Uint8List?> capture({
    required Duration start,
    required Duration end,
  }) async {
    if (_disposed ||
        !_enabled ||
        start.isNegative ||
        end <= start ||
        end - start > const Duration(seconds: 30))
      return null;
    try {
      final source = _source();
      if (source == null || source != _bound) return null;
      final revision = _revision;
      final bytes = await channel.invokeMethod<Uint8List>(
        'captureEmbyViewClip',
        {
          'evSourceToken': source.token,
          'startUs': start.inMicroseconds,
          'endUs': end.inMicroseconds,
        },
      );
      if (_disposed ||
          !_enabled ||
          revision != _revision ||
          _source() != source ||
          _bound != source ||
          bytes == null ||
          bytes.isEmpty)
        return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _enabled = false;
    _revision++;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _reconcile();
  }
}
