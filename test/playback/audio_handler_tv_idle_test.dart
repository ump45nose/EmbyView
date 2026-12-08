import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/playback/audio_handler.dart';
import 'package:moonfin/playback/last_playback_session_store.dart';
import 'package:moonfin/playback/media_browse_service.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';

class _FakeClient extends Fake implements MediaServerClient {}

class _FakeClientFactory extends Fake implements MediaServerClientFactory {
  @override
  MediaServerClient? getClientIfExists(String serverId) => _FakeClient();
}

class _FakeBrowse extends Fake implements MediaBrowseService {}

class _FakeSessionStore extends Fake implements LastPlaybackSessionStore {
  @override
  Future<void> save(LastPlaybackSession session) async {}
}

const _song = AggregatedItem(
  id: 'song',
  serverId: 'server',
  rawData: {'Type': 'Audio', 'Name': 'Song'},
);

const _movie = AggregatedItem(
  id: 'movie',
  serverId: 'server',
  rawData: {'Type': 'Movie', 'Name': 'Movie'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'TV music hands off to video only once and resumes music controls',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      PlatformDetection.setTvMode(true);
      addTearDown(() {
        PlatformDetection.setTvMode(false);
        debugDefaultTargetPlatformOverride = null;
      });

      final manager = PlaybackManager();
      final handler = MoonfinAudioHandler(
        manager,
        _FakeClientFactory(),
        _FakeBrowse(),
        _FakeSessionStore(),
      );
      addTearDown(handler.disposeForTest);
      final states = <PlaybackState>[];
      final subscription = handler.playbackState.skip(1).listen(states.add);
      addTearDown(subscription.cancel);

      manager.queueService.setQueue([_song]);
      manager.state.setPlaying(true);
      await pumpEventQueue();
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.ready,
      );
      expect(handler.playbackState.value.controls, isNotEmpty);
      states.clear();

      manager.queueService.setQueue([_movie]);
      await pumpEventQueue();
      expect(states, hasLength(1));
      final idle = states.single;
      expect(idle.processingState, AudioProcessingState.idle);
      expect(idle.playing, isFalse);
      expect(idle.controls, isEmpty);
      expect(idle.systemActions, isEmpty);

      // Exercise all playback-state refresh sources while video is active.
      for (var second = 1; second <= 5; second++) {
        manager.state.setPosition(Duration(seconds: second * 10));
        manager.state.setBuffering(second.isOdd);
        manager.state.setPlaying(second.isEven);
        await pumpEventQueue();
      }
      expect(states, hasLength(1));

      manager.queueService.setQueue([_song]);
      await pumpEventQueue();
      expect(
        handler.playbackState.value.processingState,
        isNot(AudioProcessingState.idle),
      );
      expect(handler.playbackState.value.controls, isNotEmpty);

      states.clear();
      manager.queueService.setQueue([_movie]);
      await pumpEventQueue();
      expect(states, hasLength(1));
      expect(states.single.processingState, AudioProcessingState.idle);
    },
  );
}
