import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/playback/audio_handler.dart';
import 'package:moonfin/playback/last_playback_session_store.dart';
import 'package:moonfin/playback/media_browse_service.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Images extends Fake implements ImageApi {
  @override
  String getPrimaryImageUrl(
    String itemId, {
    int? maxWidth,
    int? maxHeight,
    String? tag,
  }) => 'content://artwork/$itemId';
}

class _Client extends Fake implements MediaServerClient {
  @override
  String? get accessToken => null;
  @override
  ImageApi get imageApi => _Images();
}

class _ClientFactory extends Fake implements MediaServerClientFactory {
  _ClientFactory(this.client);
  final MediaServerClient client;

  @override
  String serverIdOf(MediaServerClient client) => 'test-library';

  @override
  MediaServerClient? getClientIfExists(String serverId) => client;
}

class _Browse extends Fake implements MediaBrowseService {
  @override
  Future<PlayRequest?> resolveSearchPlay(String query) async => null;

  @override
  MediaItem messageItem(String mediaId) => MediaItem(
    id: mediaId, title: 'Server unavailable', playable: false,
  );
}

class _Store extends Fake implements LastPlaybackSessionStore {
  @override
  Future<void> save(LastPlaybackSession session) async {}
}

class _Manager extends PlaybackManager {
  int nextCalls = 0;
  int previousCalls = 0;

  @override
  Future<void> next() async => nextCalls++;

  @override
  Future<void> previous() async => previousCalls++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('phone video yields once to native session and music can take ownership back', () async {
    SharedPreferences.setMockInitialValues({});
    final client = _Client();
    GetIt.instance.registerSingleton<MediaServerClient>(client);
    final manager = _Manager();
    final handler = MoonfinAudioHandler(
      manager,
      _ClientFactory(client),
      _Browse(),
      _Store(),
      embyViewPhone: true,
    );
    addTearDown(() async {
      handler.disposeForTest();
      manager.dispose();
      await GetIt.instance.reset();
    });

    manager.queueService.setQueue([
      const AggregatedItem(
        id: 'song',
        serverId: 'test-library',
        rawData: {'Type': 'Audio', 'Name': 'Song'},
      ),
    ]);
    manager.state.setPlaying(true);
    await pumpEventQueue();
    expect(handler.playbackState.value.processingState, AudioProcessingState.ready);
    expect(handler.mediaItem.value?.id, 'song');

    final states = <PlaybackState>[];
    final sub = handler.playbackState.skip(1).listen(states.add);
    addTearDown(sub.cancel);
    manager.queueService.setQueue([
      <String, dynamic>{
        'Id': 'ep1',
        'Type': 'Episode',
        'Name': 'Episode one',
        'SeriesName': 'Series',
        'ParentIndexNumber': 1,
        'IndexNumber': 1,
        'RunTimeTicks': 600000000,
        'ImageTags': {'Primary': 'p1'},
      },
      <String, dynamic>{
        'Id': 'ep2',
        'Type': 'Episode',
        'Name': 'Episode two',
        'SeriesName': 'Series',
        'ParentIndexNumber': 1,
        'IndexNumber': 2,
        'SeriesId': 'series',
        'SeriesPrimaryImageTag': 'p2',
      },
    ]);
    manager.state.setDuration(const Duration(minutes: 1));
    manager.state.setPlaying(true);
    await pumpEventQueue();

    expect(states, hasLength(1));
    expect(states.single.processingState, AudioProcessingState.idle);
    expect(states.single.playing, isFalse);
    expect(states.single.controls, isEmpty);
    expect(states.single.systemActions, isEmpty);
    expect(handler.mediaItem.value, isNull);
    expect(handler.queue.value, isEmpty);

    await handler.skipToNext();
    await handler.skipToPrevious();
    expect(manager.nextCalls, 0);
    expect(manager.previousCalls, 0);

    expect(manager.queueService.next(), isTrue);
    await pumpEventQueue();
    manager.state.setDuration(const Duration(minutes: 2));
    manager.state.setPosition(const Duration(seconds: 20));
    manager.state.setBuffering(true);
    manager.state.setPlaying(false);
    manager.state.setBuffering(false);
    manager.state.setPlaying(true);
    await pumpEventQueue();
    expect(states, hasLength(1));
    expect(handler.mediaItem.value, isNull);

    manager.queueService.setQueue([
      <String, dynamic>{
        'Id': 'book',
        'Type': 'AudioBook',
        'Name': 'An audiobook',
        'RunTimeTicks': 600000000,
      },
    ]);
    await pumpEventQueue();
    expect(handler.playbackState.value.processingState, AudioProcessingState.ready);
    expect(handler.mediaItem.value?.id, 'book');
    expect(handler.mediaItem.value?.title, 'An audiobook');
    expect(handler.mediaItem.value?.duration, const Duration(minutes: 1));
    expect(handler.queue.value.map((item) => item.id), ['book']);
    await handler.skipToNext();
    expect(manager.nextCalls, 1);

    manager.queueService.clear();
    await pumpEventQueue();
    expect(handler.mediaItem.value, isNull);
    expect(handler.queue.value, isEmpty);
  });

  test('already-playing raw phone video never activates audio_service', () async {
    SharedPreferences.setMockInitialValues({});
    final client = _Client();
    final manager = _Manager();
    manager.queueService.setQueue([
      <String, dynamic>{'Id': 'movie', 'Type': 'Movie', 'Name': 'Movie'},
    ]);
    manager.state.setPlaying(true);
    final handler = MoonfinAudioHandler(
      manager, _ClientFactory(client), _Browse(), _Store(), embyViewPhone: true,
    );
    addTearDown(() {
      handler.disposeForTest();
      manager.dispose();
    });
    await pumpEventQueue();
    expect(handler.playbackState.value.processingState, AudioProcessingState.idle);
    expect(handler.playbackState.value.controls, isEmpty);
    expect(handler.mediaItem.value, isNull);
    expect(handler.queue.value, isEmpty);
  });

  test('car search failure yields to phone video but reports errors when idle', () async {
    SharedPreferences.setMockInitialValues({});
    final manager = _Manager();
    manager.queueService.setQueue([
      <String, dynamic>{'Id': 'movie', 'Type': 'Movie', 'Name': 'Movie'},
    ]);
    manager.state.setPlaying(true);
    final handler = MoonfinAudioHandler(
      manager, _ClientFactory(_Client()), _Browse(), _Store(), embyViewPhone: true,
    );
    addTearDown(() {
      handler.disposeForTest();
      manager.dispose();
    });
    await pumpEventQueue();

    final before = handler.playbackState.value;
    await handler.playFromSearch('missing');
    expect(handler.playbackState.value, same(before));
    expect(handler.mediaItem.value, isNull);
    await handler.playFromMediaId(MediaBrowseService.offlineMessageId);
    expect(handler.playbackState.value, same(before));

    manager.queueService.clear();
    await pumpEventQueue();
    await handler.playFromSearch('missing');
    expect(handler.playbackState.value.processingState, AudioProcessingState.error);
    expect(handler.playbackState.value.errorMessage, contains('missing'));
  });
}
