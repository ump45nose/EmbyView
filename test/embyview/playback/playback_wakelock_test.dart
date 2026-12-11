import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/playback/playback_wakelock.dart';

class _FakePlaybackSession extends Fake implements PlaybackSession {
  _FakePlaybackSession(PlaybackPhase initialPhase)
      : _snapshot = PlaybackSnapshot(
          generation: 1,
          target: const PlayTarget(itemId: 'item-1'),
          phase: initialPhase,
        );

  final _changes = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  PlaybackSnapshot _snapshot;

  @override
  PlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  void emitPhase(PlaybackPhase phase) {
    _snapshot = PlaybackSnapshot(
      generation: _snapshot.generation,
      target: _snapshot.target,
      phase: phase,
    );
    _changes.add(_snapshot);
  }

  Future<void> closeStream() => _changes.close();
}

Future<void> _flush() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test(
    'C3.4 enables wakelock during opening/buffering/playing and releases on paused/failed/ended',
    () async {
      final events = <String>[];
      final binding = PlaybackWakelockBinding(
        enable: () async => events.add('enable'),
        disable: () async => events.add('disable'),
      );
      final session = _FakePlaybackSession(PlaybackPhase.preparing);

      binding.watch(session);
      await _flush();
      expect(events, isEmpty);
      expect(binding.isHeld, isFalse);

      // opening -> buffering -> playing keeps wakelock enabled with a single enable call.
      session.emitPhase(PlaybackPhase.opening);
      session.emitPhase(PlaybackPhase.buffering);
      session.emitPhase(PlaybackPhase.playing);
      await _flush();
      expect(events, ['enable']);
      expect(binding.isHeld, isTrue);

      // paused releases wakelock.
      session.emitPhase(PlaybackPhase.paused);
      await _flush();
      expect(events, ['enable', 'disable']);
      expect(binding.isHeld, isFalse);

      // resuming re-enables wakelock.
      session.emitPhase(PlaybackPhase.playing);
      await _flush();
      expect(events, ['enable', 'disable', 'enable']);
      expect(binding.isHeld, isTrue);

      // failed releases wakelock.
      session.emitPhase(PlaybackPhase.failed);
      await _flush();
      expect(events, ['enable', 'disable', 'enable', 'disable']);
      expect(binding.isHeld, isFalse);

      // ended also stays released.
      session.emitPhase(PlaybackPhase.playing);
      session.emitPhase(PlaybackPhase.ended);
      await _flush();
      expect(events, ['enable', 'disable', 'enable', 'disable', 'enable', 'disable']);

      await binding.dispose();
      await session.closeStream();
    },
  );

  test(
    'C3.4 releases wakelock when session stream closes or binding is disposed',
    () async {
      final events = <String>[];
      final binding = PlaybackWakelockBinding(
        enable: () async => events.add('enable'),
        disable: () async => events.add('disable'),
      );
      final first = _FakePlaybackSession(PlaybackPhase.playing);

      binding.watch(first);
      await _flush();
      expect(events, ['enable']);
      expect(binding.isHeld, isTrue);

      // Session close releases wakelock.
      await first.closeStream();
      await _flush();
      expect(events, ['enable', 'disable']);
      expect(binding.isHeld, isFalse);

      // Watching a new playing session enables again, then dispose releases it.
      final second = _FakePlaybackSession(PlaybackPhase.buffering);
      binding.watch(second);
      await _flush();
      expect(events, ['enable', 'disable', 'enable']);
      expect(binding.isHeld, isTrue);

      await binding.dispose();
      expect(events, ['enable', 'disable', 'enable', 'disable']);
      expect(binding.isHeld, isFalse);

      // Subsequent events after dispose are ignored.
      second.emitPhase(PlaybackPhase.playing);
      await _flush();
      expect(events, ['enable', 'disable', 'enable', 'disable']);

      await second.closeStream();
    },
  );
}
