// dart format width=120
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Emby as measured: adding a series stores each of its episodes.
class _Server {
  _Server() {
    client =
        EmbyMediaServerClient(
            baseUrl: 'http://example.test',
            deviceInfo: const DeviceInfo(id: 'test', name: 'test', appName: 'test', appVersion: '1'),
            interceptors: [
              InterceptorsWrapper(
                onRequest: (o, h) => h.resolve(Response(requestOptions: o, statusCode: 200, data: _answer(o))),
              ),
            ],
          )
          ..userId = 'u'
          ..accessToken = 't';
    data = EmbyMediaData(client: client, serverId: 's');
  }

  late final EmbyMediaServerClient client;
  late final EmbyMediaData data;
  String? playlistName;
  final entries = <Map<String, dynamic>>[];
  int created = 0, _next = 0;

  void _add(String id) {
    for (final e in id == 'show' ? ['ep1', 'ep2'] : [id]) {
      entries.add({
        'Id': e,
        'Type': e.startsWith('ep') ? 'Episode' : 'Movie',
        'PlaylistItemId': '${_next++}',
        if (e.startsWith('ep')) 'SeriesId': 'show',
      });
    }
  }

  Object _answer(RequestOptions o) {
    final q = {...o.queryParameters, if (o.data is Map) ...(o.data as Map).cast<String, dynamic>()};
    List<String> ids(String key) => (q[key] is List ? (q[key] as List).join(',') : '${q[key]}').split(',');
    if (o.path == '/Playlists' && o.method == 'POST') {
      created++;
      playlistName = '${q['Name']}';
      ids('Ids').forEach(_add);
      return {'Id': 'pl'};
    }
    if (o.path == '/Playlists/pl/Items') {
      if (o.method == 'POST') ids('Ids').forEach(_add);
      if (o.method == 'DELETE') entries.removeWhere((e) => ids('EntryIds').contains(e['PlaylistItemId']));
      return {'Items': entries, 'TotalRecordCount': entries.length};
    }
    if (q['IncludeItemTypes'] == 'Playlist') {
      return {
        'Items': [
          {'Id': 'other', 'Name': '周末看'},
          if (playlistName != null) {'Id': 'pl', 'Name': playlistName},
        ],
        'TotalRecordCount': playlistName == null ? 1 : 2,
      };
    }
    if (q['ParentId'] == 'show') return {'Items': [], 'TotalRecordCount': 2};
    return {'Items': [], 'TotalRecordCount': 0};
  }

  void dispose() {
    data.dispose();
    client.dispose();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('films and whole series are queued in one list and taken out again', () async {
    final server = _Server();
    addTearDown(server.dispose);
    expect((await server.data.deletionQueue()).itemIds, isEmpty);

    var queue = await server.data.setQueuedForDeletion('film', true);
    expect(queue.itemIds, {'film'});
    expect(server.playlistName, DeletionQueueSource.playlistName);
    queue = await server.data.setQueuedForDeletion('show', true);
    expect(queue.itemIds, {'film', 'ep1', 'ep2'});
    expect(queue.seriesIds, {'show'});
    expect(server.created, 1);

    queue = await server.data.setQueuedForDeletion('ep1', false);
    expect(queue.itemIds, {'film', 'ep2'});
    expect(queue.seriesIds, isEmpty);
    queue = await server.data.setQueuedForDeletion('show', false);
    expect(queue.itemIds, {'film'});
    await server.data.setQueuedForDeletion('film', true);
    expect(server.entries, hasLength(1));
  });
}
