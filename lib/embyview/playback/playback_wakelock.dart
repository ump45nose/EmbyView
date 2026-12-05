import 'dart:async';

import 'package:wakelock_plus/wakelock_plus.dart';

import '../contracts/playback.dart';

/// Keeps the display awake while a [PlaybackSession] is actively opening,
/// buffering, or playing, and releases the wakelock on pause, failure, session
/// close, or disposal.
class PlaybackWakelockBinding {
  PlaybackWakelockBinding({
    Future<void> Function()? enable,
    Future<void> Function()? disable,
  }) : _enable = enable ?? WakelockPlus.enable,
       _disable = disable ?? WakelockPlus.disable;

  final Future<void> Function() _enable;
  final Future<void> Function() _disable;

  StreamSubscription<PlaybackSnapshot>? _subscription;
  int _revision = 0;
  bool _held = false;
  bool _disposed = false;
  Future<void> _pending = Future<void>.value();
  Future<void>? _disposeFuture;

  bool get isHeld => _held;

  static bool shouldKeepAwake(PlaybackPhase phase) => switch (phase) {
    PlaybackPhase.opening ||
    PlaybackPhase.buffering ||
    PlaybackPhase.playing => true,
    PlaybackPhase.preparing ||
    PlaybackPhase.paused ||
    PlaybackPhase.ended ||
    PlaybackPhase.failed => false,
  };

  void watch(PlaybackSession session) {
    if (_disposed) return;
    final revision = ++_revision;
    unawaited(_subscription?.cancel());
    _setHeld(shouldKeepAwake(session.snapshot.phase));
    _subscription = session.changes.listen(
      (snapshot) {
        if (_disposed || revision != _revision) return;
        _setHeld(shouldKeepAwake(snapshot.phase));
      },
      onDone: () {
        if (_disposed || revision != _revision) return;
        _subscription = null;
        _setHeld(false);
      },
    );
  }

  void _setHeld(bool hold) {
    if (_held == hold) return;
    _held = hold;
    _pending = _pending.catchError((Object _) {}).then((_) async {
      try {
        if (hold) {
          await _enable();
        } else {
          await _disable();
        }
      } catch (_) {}
    });
  }

  Future<void> dispose() => _disposeFuture ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    ++_revision;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    _setHeld(false);
    await _pending;
  }
}
