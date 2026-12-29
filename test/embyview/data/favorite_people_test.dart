// dart format width=120
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<RequestOptions> requests;
  var offline = false;
  late EmbyMediaServerClient client;
  late EmbyMediaData data;
  Map<String, dynamic> person(String id, String name, {bool portrait = true}) => {
    'Id': id,
    'Name': name,
    'Type': 'Person',
    if (portrait) 'ImageTags': {'Primary': 'tag-$id'},
    'UserData': {'IsFavorite': true},
  };

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests = [];
    offline = false;
    client =
        EmbyMediaServerClient(
            baseUrl: 'http://example.test',
            deviceInfo: const DeviceInfo(id: 'test', name: 'test', appName: 'test', appVersion: '1'),
            interceptors: [
              InterceptorsWrapper(
                onRequest: (o, h) {
                  requests.add(o);
                  if (offline) {
                    h.reject(DioException.connectionError(requestOptions: o, reason: 'offline'));
                    return;
                  }
                  final Object response = o.path.endsWith('/Items/42')
                      ? {...person('42', 'Christopher Nolan'), 'Overview': '导演', 'PremiereDate': '1970-07-30T00:00:00Z'}
                      : {
                          'Items': o.queryParameters['IncludeItemTypes'] == 'Person'
                              ? [person('3', '周星驰'), person('1', '巩俐', portrait: false), person('2', 'Heath Ledger')]
                              : <Object>[],
                          'TotalRecordCount': o.queryParameters['IncludeItemTypes'] == 'Person' ? 3 : 0,
                        };
                  h.resolve(Response(requestOptions: o, data: response));
                },
              ),
            ],
          )
          ..userId = 'u'
          ..accessToken = 't';
    data = EmbyMediaData(client: client, serverId: 's');
  });
  tearDown(() {
    data.dispose();
    client.dispose();
  });

  test('收藏的人物：只查当前用户收藏的人，按拼音排好，没头像也保留', () async {
    final people = await data.favoritePeople();
    final request = requests.single;
    expect(request.path, '/Users/u/Items');
    expect(request.queryParameters['IncludeItemTypes'], 'Person');
    expect(request.queryParameters['Filters'], 'IsFavorite');
    expect(request.queryParameters['Recursive'], true);
    expect(people.map((p) => p.name), ['巩俐', 'Heath Ledger', '周星驰']);
    expect(people.first.avatar, isNull);
    expect(people.last.avatar, isNotNull);
  });

  test('人物资料带收藏状态，收藏和取消走收藏接口', () async {
    final detail = await data.person('42', name: 'Christopher Nolan');
    expect(detail.favorite, isTrue);
    requests.clear();
    await data.setFavorite('42', false);
    await data.setFavorite('42', true);
    expect(requests.map((r) => '${r.method} ${r.path}'), [
      'DELETE /Users/u/FavoriteItems/42',
      'POST /Users/u/FavoriteItems/42',
    ]);
  });

  test('连不上服务器时收藏状态是未知，不当成没收藏', () async {
    offline = true;
    final detail = await data.person('42', name: 'Christopher Nolan');
    expect(detail.name, 'Christopher Nolan');
    expect(detail.favorite, isNull);
  });
}
