// dart format width=120
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

EmbyMediaServerClient _fakeClient({
  required String userId,
  required List<Map<String, dynamic>> views,
}) {
  return EmbyMediaServerClient(
      baseUrl: 'http://example.test',
      deviceInfo: const DeviceInfo(
        id: 'test',
        name: 'test',
        appName: 'test',
        appVersion: '1',
      ),
      interceptors: [
        InterceptorsWrapper(
          onRequest: (o, h) {
            if (o.path.endsWith('/Views')) {
              h.resolve(Response(requestOptions: o, data: {'Items': views}));
              return;
            }
            if (o.path.endsWith('/Items')) {
              final parent = o.queryParameters['ParentId']?.toString() ?? 'custom';
              h.resolve(
                Response(
                  requestOptions: o,
                  data: {
                    'Items': [
                      {
                        'Id': 'rep_$parent',
                        'Name': 'Item $parent',
                        'Type': 'Movie',
                        'ImageTags': {'Primary': 'tag1'},
                        'BackdropImageTags': ['bg1'],
                      },
                    ],
                    'TotalRecordCount': 12,
                  },
                ),
              );
              return;
            }
            h.resolve(Response(requestOptions: o, data: {'Items': const [], 'TotalRecordCount': 0}));
          },
        ),
      ],
    )
    ..userId = userId
    ..accessToken = 'token-$userId';
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaultZonePreferences orders movies -> series -> anime -> documentaries -> collections -> other, preserving server order within same kind', () async {
    final views = <Map<String, dynamic>>[
      {'Id': 'other1', 'Name': '其他视频'},
      {'Id': 'box1', 'Name': '合集', 'CollectionType': 'boxsets'},
      {'Id': 'doc1', 'Name': '纪录片', 'CollectionType': 'movies'},
      {'Id': 'anime1', 'Name': '番剧', 'CollectionType': 'tvshows'},
      {'Id': 'tv_b', 'Name': '美剧', 'CollectionType': 'tvshows'},
      {'Id': 'tv_a', 'Name': '国剧', 'CollectionType': 'tvshows'},
      {'Id': 'mov_b', 'Name': '外语电影', 'CollectionType': 'movies'},
      {'Id': 'mov_a', 'Name': '华语电影', 'CollectionType': 'movies'},
    ];
    final client = _fakeClient(userId: 'u1', views: views);
    final storage = await SharedPreferences.getInstance();
    final data = EmbyMediaData(
      client: client,
      serverId: 'srv1',
      indexStorage: storage,
    );
    addTearDown(() {
      data.dispose();
      client.dispose();
    });

    final defaults = await data.defaultZonePreferences();
    expect(
      defaults.map((z) => z.id).toList(),
      ['mov_b', 'mov_a', 'tv_b', 'tv_a', 'anime1', 'doc1', 'box1', 'other1'],
    );
  });

  test('zones() populates ZoneKind for library and custom zones, and user-configured order is preserved', () async {
    final views = <Map<String, dynamic>>[
      {'Id': 'doc1', 'Name': '纪录片', 'CollectionType': 'movies'},
      {'Id': 'anime1', 'Name': '番剧', 'CollectionType': 'tvshows'},
      {'Id': 'tv1', 'Name': '剧集', 'CollectionType': 'tvshows'},
      {'Id': 'mov1', 'Name': '电影', 'CollectionType': 'movies'},
      {'Id': 'box1', 'Name': '合集', 'CollectionType': 'boxsets'},
      {'Id': 'other1', 'Name': '杂项'},
    ];
    final configured = <ZonePreference>[
      const ZonePreference(
        id: 'anime1',
        name: '番剧',
        iconKey: 'nav_anime',
        colorSlot: 0,
        rule: ZoneRule.library('anime1'),
        custom: false,
      ),
      const ZonePreference(
        id: 'mov1',
        name: '电影',
        iconKey: 'nav_movie',
        colorSlot: 1,
        rule: ZoneRule.library('mov1'),
        custom: false,
      ),
      const ZonePreference(
        id: 'tv1',
        name: '剧集',
        iconKey: 'nav_tv',
        colorSlot: 2,
        rule: ZoneRule.library('tv1'),
        custom: false,
      ),
      const ZonePreference(
        id: 'doc1',
        name: '纪录片',
        iconKey: 'nav_doc',
        colorSlot: 3,
        rule: ZoneRule.library('doc1'),
        custom: false,
      ),
      const ZonePreference(
        id: 'box1',
        name: '合集',
        iconKey: 'nav_box',
        colorSlot: 4,
        rule: ZoneRule.library('box1'),
        custom: false,
      ),
      const ZonePreference(
        id: 'other1',
        name: '杂项',
        iconKey: 'film',
        colorSlot: 5,
        rule: ZoneRule.library('other1'),
        custom: false,
      ),
      const ZonePreference(
        id: 'custom_scifi',
        name: '科幻',
        iconKey: 'spark',
        colorSlot: 2,
        rule: ZoneRule.genre('g_scifi'),
        custom: true,
      ),
      const ZonePreference(
        id: 'custom_4k',
        name: '4K',
        iconKey: 'star',
        colorSlot: 3,
        rule: ZoneRule.technology(TechFilter.uhd4k),
        custom: true,
      ),
    ];

    final client = _fakeClient(userId: 'u1', views: views);
    final storage = await SharedPreferences.getInstance();
    final data = EmbyMediaData(
      client: client,
      serverId: 'srv1',
      zonePreferences: () => configured,
      indexStorage: storage,
    );
    addTearDown(() {
      data.dispose();
      client.dispose();
    });

    final tiles = await data.zones();
    expect(tiles.map((z) => z.id).toList(), [
      'anime1',
      'mov1',
      'tv1',
      'doc1',
      'box1',
      'other1',
      'custom_scifi',
      'custom_4k',
    ]);
    expect(tiles.map((z) => z.kind).toList(), [
      ZoneKind.anime,
      ZoneKind.movies,
      ZoneKind.series,
      ZoneKind.documentaries,
      ZoneKind.collections,
      ZoneKind.other,
      ZoneKind.other,
      ZoneKind.other,
    ]);
  });

  test('persistent zone cache preserves kind without artwork, updates on preference edits, and isolates users', () async {
    final storage = await SharedPreferences.getInstance();
    final viewsA = <Map<String, dynamic>>[
      {'Id': 'docA', 'Name': '纪录片', 'CollectionType': 'movies'},
      {'Id': 'movA', 'Name': '电影', 'CollectionType': 'movies'},
      {'Id': 'tvA', 'Name': '剧集', 'CollectionType': 'tvshows'},
    ];
    final viewsB = <Map<String, dynamic>>[
      {'Id': 'animeB', 'Name': '番剧', 'CollectionType': 'tvshows'},
    ];

    final clientA1 = _fakeClient(userId: 'alice', views: viewsA);
    var prefsA = <ZonePreference>[];
    final dataA1 = EmbyMediaData(
      client: clientA1,
      serverId: 'srv1',
      zonePreferences: () => prefsA,
      indexStorage: storage,
    );
    expect(dataA1.cachedZones(), isNull);
    final loadedA = await dataA1.zones();
    expect(loadedA.map((z) => (z.id, z.kind)).toList(), [
      ('movA', ZoneKind.movies),
      ('tvA', ZoneKind.series),
      ('docA', ZoneKind.documentaries),
    ]);
    dataA1.dispose();
    clientA1.dispose();

    // User B on the same server & storage must not see Alice's cache.
    final clientB = _fakeClient(userId: 'bob', views: viewsB);
    final dataB = EmbyMediaData(
      client: clientB,
      serverId: 'srv1',
      indexStorage: storage,
    );
    expect(dataB.cachedZones(), isNull);
    await dataB.zones();
    expect(dataB.cachedZones()?.map((z) => (z.id, z.kind)).toList(), [
      ('animeB', ZoneKind.anime),
    ]);
    dataB.dispose();
    clientB.dispose();

    // Recreating Alice's facade reads her persisted zones synchronously with kind intact and no artwork.
    final clientA2 = _fakeClient(userId: 'alice', views: viewsA);
    final dataA2 = EmbyMediaData(
      client: clientA2,
      serverId: 'srv1',
      zonePreferences: () => prefsA,
      indexStorage: storage,
    );
    addTearDown(() {
      dataA2.dispose();
      clientA2.dispose();
    });

    final restored = dataA2.cachedZones();
    expect(restored, isNotNull);
    expect(restored!.map((z) => (z.id, z.kind)).toList(), [
      ('movA', ZoneKind.movies),
      ('tvA', ZoneKind.series),
      ('docA', ZoneKind.documentaries),
    ]);
    expect(restored.every((z) => z.art == null && z.representative == null), isTrue);

    // Updating user zone preferences immediately projects and persists the new order/icon.
    prefsA = const [
      ZonePreference(
        id: 'tvA',
        name: '我的剧集',
        iconKey: 'star',
        colorSlot: 2,
        rule: ZoneRule.library('tvA'),
        custom: false,
      ),
      ZonePreference(
        id: 'movA',
        name: '电影',
        iconKey: 'nav_movie',
        colorSlot: 0,
        rule: ZoneRule.library('movA'),
        custom: false,
      ),
    ];
    final updated = dataA2.cachedZones();
    expect(updated!.map((z) => (z.id, z.name, z.iconKey, z.kind)).toList(), [
      ('tvA', '我的剧集', 'star', ZoneKind.series),
      ('movA', '电影', 'nav_movie', ZoneKind.movies),
    ]);
  });
}
