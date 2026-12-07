import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playback_core/playback_core.dart';

class _AutoNextTestBackend extends Fake implements PlayerBackend {
  final _position = StreamController<Duration>.broadcast(sync: true);
  final _duration = StreamController<Duration>.broadcast(sync: true);
  final _completed = StreamController<bool>.broadcast(sync: true);
  final List<String> playedUrls = <String>[];
  bool playing = false;
  Duration currentPosition = Duration.zero;
  Duration reportedDuration = const Duration(minutes: 30);

  void emitPosition(Duration pos) {
    currentPosition = pos;
    _position.add(pos);
  }

  void emitDuration(Duration dur) {
    reportedDuration = dur;
    _duration.add(dur);
  }

  void emitCompleted() => _completed.add(true);

  @override
  Duration get position => currentPosition;

  @override
  Duration get duration => reportedDuration;

  @override
  Duration get buffer => Duration.zero;

  @override
  bool get isPlaying => playing;

  @override
  double get playbackSpeed => 1.0;

  @override
  bool get isBuffering => false;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration> get durationStream => _duration.stream;

  @override
  Stream<Duration> get bufferStream => const Stream<Duration>.empty();

  @override
  Stream<bool> get playingStream => const Stream<bool>.empty();

  @override
  Stream<bool> get bufferingStream => const Stream<bool>.empty();

  @override
  Stream<bool> get completedStream => _completed.stream;

  @override
  Stream<Map<String, dynamic>>? get errorStream => null;

  @override
  bool get supportsRuntimeTrackSelection => false;

  @override
  bool get canRenderBitmapSubtitles => false;

  @override
  bool get requiresStartupMediaReadyCheck => false;

  @override
  bool get nativelyHandlesStartPosition => true;

  @override
  Map<String, dynamic> getDeviceProfile({
    bool useProgressiveTranscode = false,
  }) => <String, dynamic>{};

  @override
  Future<void> play(
    dynamic mediaItem, {
    Duration startPosition = Duration.zero,
  }) async {
    final payload = mediaItem as Map<String, dynamic>;
    playedUrls.add(payload['url'] as String);
    currentPosition = startPosition;
    playing = true;
    emitDuration(reportedDuration);
    emitPosition(startPosition);
  }

  @override
  Future<void> stop() async {
    playing = false;
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Future<void> dispose() async {
    await _position.close();
    await _duration.close();
    await _completed.close();
  }
}

class _AutoNextTestResolver extends Fake implements MediaStreamResolver {
  int calls = 0;

  @override
  Future<StreamResolutionResult> resolve(
    dynamic mediaItem, {
    Map<String, dynamic>? deviceProfile,
    int? maxStreamingBitrate,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    int? startTimeTicks,
    String? mediaSourceId,
    bool enableDirectPlay = true,
    bool enableDirectStream = true,
    bool enableTranscoding = true,
  }) async {
    calls++;
    final id = (mediaItem as Map<String, dynamic>)['Id'] as String;
    return StreamResolutionResult(
      streamUrl: 'https://example.test/$id-$calls',
      mediaSourceId: 'source-$id',
      playSessionId: 'session-$id-$calls',
      playMethod: StreamPlayMethod.directPlay,
      isLocalMedia: false,
      mediaStreams: const [],
    );
  }
}

class _AutoNextTestService extends Fake implements PlayerService {
  @override
  Future<void> onPlaybackStart(
    dynamic mediaItem,
    StreamResolutionResult resolution, {
    int? positionTicks,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
  }) async {}

  @override
  Future<void> onPlaybackProgress(
    dynamic mediaItem,
    StreamResolutionResult resolution,
    Duration position, {
    bool isPaused = false,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    int? volumeLevel,
    bool? isMuted,
  }) async {}

  @override
  Future<void> onPlaybackStop(
    dynamic mediaItem,
    StreamResolutionResult resolution,
    Duration position, {
    bool releaseLiveStream = true,
  }) async {}

  @override
  Future<void> stopTranscoding(StreamResolutionResult resolution) async {}

  @override
  void dispose() {}
}

Map<String, dynamic> _episode(String id) => <String, dynamic>{
  'Id': id,
  'Name': 'Episode $id',
  'Type': 'Episode',
  'RunTimeTicks': const Duration(minutes: 30).inMicroseconds * 10,
};

void main() {
  test(
    '1. async beforeAutoNext invoked near end; closing session while awaiting discards stale true',
    () async {
      var now = DateTime(2026, 12, 7, 19, 0, 0);
      final backend = _AutoNextTestBackend();
      final resolver = _AutoNextTestResolver();
      final manager = PlaybackManager()
        ..clock = (() => now)
        ..setBackend(backend)
        ..setResolver(resolver)
        ..setPlayerService(_AutoNextTestService());
      addTearDown(manager.dispose);

      await manager.playItems(<dynamic>[
        _episode('ep1'),
        _episode('ep2'),
        _episode('ep3'),
      ]);
      expect(backend.playedUrls, ['https://example.test/ep1-1']);

      var guardCalls = 0;
      final gate = Completer<bool>();
      manager.beforeAutoNext = () {
        guardCalls++;
        return gate.future;
      };

      now = now.add(const Duration(seconds: 10));
      backend.emitPosition(const Duration(minutes: 29, seconds: 58));
      backend.emitCompleted();

      // Confirm guard was actually invoked and is awaiting.
      expect(guardCalls, 1);

      await manager.stop();
      expect(backend.playedUrls, ['https://example.test/ep1-1']);

      gate.complete(true);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(backend.playedUrls, ['https://example.test/ep1-1']);
      expect(backend.playing, isFalse);
    },
  );

  test(
    '2. async beforeAutoNext invoked near end; manual playFromQueue while awaiting discards stale true',
    () async {
      var now = DateTime(2026, 12, 7, 19, 0, 0);
      final backend = _AutoNextTestBackend();
      final resolver = _AutoNextTestResolver();
      final manager = PlaybackManager()
        ..clock = (() => now)
        ..setBackend(backend)
        ..setResolver(resolver)
        ..setPlayerService(_AutoNextTestService());
      addTearDown(manager.dispose);

      await manager.playItems(<dynamic>[
        _episode('ep1'),
        _episode('ep2'),
        _episode('ep3'),
      ]);
      expect(backend.playedUrls, ['https://example.test/ep1-1']);

      var guardCalls = 0;
      final gate = Completer<bool>();
      manager.beforeAutoNext = () {
        guardCalls++;
        return gate.future;
      };

      now = now.add(const Duration(seconds: 10));
      backend.emitPosition(const Duration(minutes: 29, seconds: 58));
      backend.emitCompleted();
      expect(guardCalls, 1);

      await manager.playFromQueue(2);
      expect(backend.playedUrls, [
        'https://example.test/ep1-1',
        'https://example.test/ep3-2',
      ]);
      expect(manager.queueService.currentIndex, 2);

      gate.complete(true);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(backend.playedUrls, [
        'https://example.test/ep1-1',
        'https://example.test/ep3-2',
      ]);
      expect(manager.queueService.currentIndex, 2);
    },
  );

  test(
    '3. duplicate completion events while awaiting async beforeAutoNext invoke guard only once',
    () async {
      var now = DateTime(2026, 12, 7, 19, 0, 0);
      final backend = _AutoNextTestBackend();
      final resolver = _AutoNextTestResolver();
      final manager = PlaybackManager()
        ..clock = (() => now)
        ..setBackend(backend)
        ..setResolver(resolver)
        ..setPlayerService(_AutoNextTestService());
      addTearDown(manager.dispose);

      await manager.playItems(<dynamic>[
        _episode('ep1'),
        _episode('ep2'),
      ]);

      var guardCalls = 0;
      final gate = Completer<bool>();
      manager.beforeAutoNext = () {
        guardCalls++;
        return gate.future;
      };

      now = now.add(const Duration(seconds: 10));
      backend.emitPosition(const Duration(minutes: 29, seconds: 58));
      backend.emitCompleted();
      backend.emitCompleted();
      backend.emitCompleted();

      expect(guardCalls, 1);

      gate.complete(false);
      await Future<void>.delayed(Duration.zero);
      expect(backend.playedUrls, ['https://example.test/ep1-1']);
    },
  );

  test(
    '4. async beforeAutoNext allows two consecutive auto-advances and manual next still works afterward',
    () async {
      var now = DateTime(2026, 12, 7, 19, 0, 0);
      final backend = _AutoNextTestBackend();
      final resolver = _AutoNextTestResolver();
      final manager = PlaybackManager()
        ..clock = (() => now)
        ..setBackend(backend)
        ..setResolver(resolver)
        ..setPlayerService(_AutoNextTestService());
      addTearDown(manager.dispose);

      await manager.playItems(<dynamic>[
        _episode('ep1'),
        _episode('ep2'),
        _episode('ep3'),
        _episode('ep4'),
      ]);
      expect(backend.playedUrls, ['https://example.test/ep1-1']);

      var guardCalls = 0;
      Completer<bool> gate = Completer<bool>();
      manager.beforeAutoNext = () {
        guardCalls++;
        return gate.future;
      };

      // First auto-advance: ep1 -> ep2
      now = now.add(const Duration(seconds: 10));
      backend.emitPosition(const Duration(minutes: 29, seconds: 58));
      backend.emitCompleted();
      expect(guardCalls, 1);

      gate.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(backend.playedUrls, [
        'https://example.test/ep1-1',
        'https://example.test/ep2-2',
      ]);
      expect(manager.queueService.currentIndex, 1);

      // Second auto-advance: ep2 -> ep3 (verifies _isAutoNexting was released!)
      gate = Completer<bool>();
      now = now.add(const Duration(seconds: 10));
      backend.emitPosition(const Duration(minutes: 29, seconds: 58));
      backend.emitCompleted();
      expect(guardCalls, 2);

      gate.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(backend.playedUrls, [
        'https://example.test/ep1-1',
        'https://example.test/ep2-2',
        'https://example.test/ep3-3',
      ]);
      expect(manager.queueService.currentIndex, 2);

      // Manual next: ep3 -> ep4 (verifies _isAutoNexting did not get stuck!)
      await manager.next();
      expect(backend.playedUrls, [
        'https://example.test/ep1-1',
        'https://example.test/ep2-2',
        'https://example.test/ep3-3',
        'https://example.test/ep4-4',
      ]);
      expect(manager.queueService.currentIndex, 3);
    },
  );
}
