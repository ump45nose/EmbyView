import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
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

class _Browse extends Fake implements MediaBrowseService {}

class _Store extends Fake implements LastPlaybackSessionStore {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('EmbyView phone publishes raw queue metadata and duration on episode change', () async {
    SharedPreferences.setMockInitialValues({});
    final client = _Client();
    GetIt.instance.registerSingleton<MediaServerClient>(client);
    final manager = PlaybackManager();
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

    expect(handler.mediaItem.value?.id, 'ep1');
    expect(handler.mediaItem.value?.title, 'Episode one');
    expect(handler.mediaItem.value?.artist, 'Series · 第 1 季第 1 集');
    expect(handler.mediaItem.value?.album, 'Series');
    expect(handler.mediaItem.value?.duration, const Duration(minutes: 1));
    expect(handler.mediaItem.value?.artUri, Uri.parse('content://artwork/ep1'));
    expect(handler.queue.value.map((item) => item.id), ['ep1', 'ep2']);
    expect(handler.playbackState.value.playing, isTrue);

    expect(manager.queueService.next(), isTrue);
    await pumpEventQueue();
    expect(handler.mediaItem.value?.id, 'ep2');
    expect(handler.mediaItem.value?.title, 'Episode two');
    expect(handler.mediaItem.value?.artist, 'Series · 第 1 季第 2 集');
    expect(handler.mediaItem.value?.duration, isNull);
    expect(handler.mediaItem.value?.artUri, Uri.parse('content://artwork/series'));

    manager.state.setDuration(const Duration(minutes: 2));
    await pumpEventQueue();
    expect(handler.mediaItem.value?.duration, const Duration(minutes: 2));

    manager.queueService.clear();
    await pumpEventQueue();
    expect(handler.mediaItem.value, isNull);
    expect(handler.queue.value, isEmpty);
  });
}
