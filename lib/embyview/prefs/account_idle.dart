import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show setEquals;

import '../contracts/idle.dart';
import '../contracts/playback.dart';
import '../contracts/preferences.dart';
import '../contracts/voice.dart';

/// One timer per account, measured from activity or the last blocker release.
class AccountIdleService implements IdleService {
  AccountIdleService({
    required EmbyViewPreferences preferences,
    this.onIdle,
    this.available,
    Stream<Object?>? availabilityChanges,
    VoiceInput? voice,
  }) {
    _applyPreferences(preferences.current);
    _preferences = preferences.changes.listen(_applyPreferences);
    _availability = availabilityChanges?.listen(
      (_) => _applyPreferences(preferences.current),
    );
    if (voice != null) {
      _voice = voice.changes.listen(_voiceChanged);
      _voiceChanged(voice.snapshot);
    }
  }

  final Future<void> Function()? onIdle;

  /// Whether this device shows a screensaver at all under the given settings
  /// (big-screen layout only); `null` means always. Re-evaluated on preference
  /// changes and on `availabilityChanges`.
  final bool Function(LocalPreferences prefs)? available;
  final _elapsed = clock.stopwatch()..start();
  final _changes = StreamController<IdleSnapshot>.broadcast(sync: true);
  late final StreamSubscription<LocalPreferences> _preferences;
  StreamSubscription<Object?>? _availability;
  StreamSubscription<VoiceSnapshot>? _voice;
  StreamSubscription<PlaybackSnapshot>? _playback;
  int _playbackRevision = 0;
  Timer? _timer;
  bool _closed = false, _enabled = false;
  Duration _timeout = const Duration(minutes: 5);
  IdleSnapshot _snapshot = const IdleSnapshot();
  final _blockers = <IdleBlock>{};
  Future<void>? _closeFuture;

  @override
  bool get enabled => _enabled;
  @override
  Duration get timeout => _timeout;
  @override
  IdleSnapshot get snapshot => _snapshot;
  @override
  Stream<IdleSnapshot> get changes => _changes.stream;

  void _applyPreferences(LocalPreferences prefs) {
    if (_closed) return;
    final wasEnabled = _enabled;
    _enabled =
        prefs.screensaverEnabled && (available?.call(prefs) ?? true);
    _timeout = prefs.screensaverDelay > Duration.zero
        ? prefs.screensaverDelay
        : const Duration(minutes: 5);
    if (_enabled && !wasEnabled) _elapsed.reset();
    _schedule();
  }

  void _voiceChanged(VoiceSnapshot voice) => setBlocked(
    IdleBlock.voice,
    voice.phase == VoicePhase.listening || voice.phase == VoicePhase.finishing,
  );

  /// Bind to the session lifetime, not its playing flag. A paused, failed or
  /// buffering session still owns the player until its close completes.
  void watchPlayback(PlaybackSession session) {
    if (_closed) return;
    final revision = ++_playbackRevision;
    unawaited(_playback?.cancel());
    setBlocked(IdleBlock.playback, true);
    _playback = session.changes.listen(
      (_) {},
      onDone: () {
        if (_closed || revision != _playbackRevision) return;
        _playback = null;
        setBlocked(IdleBlock.playback, false);
      },
    );
  }

  @override
  void activity() {
    if (_closed) return;
    _elapsed.reset();
    _schedule();
  }

  @override
  void reset() => activity();

  @override
  void setBlocked(IdleBlock block, bool blocked) {
    if (_closed) return;
    if (!(blocked ? _blockers.add(block) : _blockers.remove(block))) return;
    _elapsed.reset();
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_closed || !_enabled || _blockers.isNotEmpty) {
      _publish(false);
      return;
    }
    final remaining = _timeout - _elapsed.elapsed;
    if (remaining <= Duration.zero) {
      if (!_snapshot.isIdle) unawaited(onIdle?.call().catchError((_) {}));
      _publish(true);
    } else {
      _publish(false);
      _timer = Timer(remaining, _schedule);
    }
  }

  void _publish(bool idle) {
    if (_snapshot.isIdle == idle && setEquals(_snapshot.blockers, _blockers)) {
      return;
    }
    _snapshot = IdleSnapshot(
      isIdle: idle,
      blockers: Set.unmodifiable(_blockers),
    );
    _changes.add(_snapshot);
  }

  Future<void> close() => _closeFuture ??= _close();
  Future<void> _close() async {
    _closed = true;
    _timer?.cancel();
    _elapsed.stop();
    _blockers.clear();
    _publish(false);
    await _preferences.cancel();
    await _availability?.cancel();
    await _voice?.cancel();
    await _playback?.cancel();
    await _changes.close();
  }
}
