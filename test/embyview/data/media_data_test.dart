// dart format width=120
import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:moonfin/embyview/data/title_index.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/embyview/data/media_mapper.dart' show MediaMapper, embyAudioTechnicalLabel, embySubtitleQualifiers, records;
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;
WallQuery query({
  WallSort sort = WallSort.title,
  WallSortOrder? sortOrder,
  String zone = 'movies',
  TechFilter? tech,
  WatchFilter watched = WatchFilter.all,
  YearRange? years,
  HomeFeature? feature,
}) => (
  scope: feature == null ? WallScope.zone(zone) : WallScope.feature(feature),
  sort: sort,
  sortOrder: sortOrder,
  watched: watched,
  genreId: null,
  years: years,
  technology: tech,
);
Json movie(String id, String name, {bool played = false, bool favorite = false, double ratio = .67}) => {
  'Id': id,
  'Name': name,
  'Type': 'Movie',
  'ProductionYear': 2024,
  'CommunityRating': 8,
  'OriginalTitle': id == 'b' ? 'Inception' : null,
  'RunTimeTicks': 54000000000,
  'PrimaryImageAspectRatio': ratio,
  'ImageTags': {'Primary': 'p$id'},
  'BackdropImageTags': ['b$id'],
  'Genres': ['科幻'],
  'GenreItems': [
    {'Id': 'g1', 'Name': '科幻'},
  ],
  'UserData': {'Played': played, 'IsFavorite': favorite},
};
String latin(String s) => s.replaceAll('盗梦空间', 'dao meng kong jian');

class Fixture {
  final requests = <RequestOptions>[];
  final preferences = <ZonePreference>[];
  final items = [
    movie('b', '盗梦空间'),
    movie('a', 'Alpha', played: true),
    movie('z', 'Zebra', ratio: 1.5),
    movie('n', '123'),
  ];
  final changed = <Json>[];
  Future<dynamic> Function(RequestOptions)? hook;
  bool deny = false;
  int? Function(RequestOptions)? rejectStatus;
  late final client =
      EmbyMediaServerClient(
          baseUrl: 'http://example.test/emby',
          deviceInfo: const DeviceInfo(id: 'test', name: 'test', appName: 'test', appVersion: '1'),
          interceptors: [
            InterceptorsWrapper(
              onRequest: (o, h) async {
                requests.add(o);
                final status = deny ? 401 : rejectStatus?.call(o);
                if (status != null) {
                  h.reject(
                    DioException(
                      requestOptions: o,
                      response: Response(requestOptions: o, statusCode: status),
                    ),
                  );
                  return;
                }
                final value = await hook?.call(o);
                if (value != null) {
                  h.resolve(Response(requestOptions: o, data: jsonDecode(jsonEncode(value))));
                  return;
                }
                final p = o.queryParameters;
                dynamic data = switch (o.path) {
                  '/Genres' => {
                    'Items': [
                      {'Id': 'g1', 'Name': '科幻'},
                    ],
                  },
                  '/ExtendedVideoTypes' => {
                    'Items': [
                      {'Name': 'SDR', 'Id': 'None'},
                      {'Name': 'HDR 10', 'Id': 'Hdr10'},
                      {'Name': 'Dolby Vision', 'Id': 'DolbyVision'},
                    ],
                    'TotalRecordCount': 3,
                  },
                  '/AudioLayouts' => {
                    'Items': [
                      {'Name': '5.1'},
                      {'Name': 'stereo'},
                    ],
                    'TotalRecordCount': 2,
                  },
                  _ => {'Items': [], 'TotalRecordCount': 0},
                };
                if (o.path.endsWith('/Views')) {
                  data = {
                    'Items': [
                      {'Id': 'movies', 'Name': '电影', 'CollectionType': 'movies'},
                    ],
                  };
                } else if (o.path.endsWith('/Items')) {
                  var rows = (p['MinDateLastSaved'] == null ? items : changed).toList();
                  if (p['Ids'] != null) {
                    rows = rows
                        .where((e) => p['Ids'].toString().split(',').contains(e['Id']))
                        .toList()
                        .reversed
                        .toList();
                  }
                  if (p['IsPlayed'] != null) {
                    rows = rows.where((e) => (e['UserData'] as Map)['Played'] == p['IsPlayed']).toList();
                  }
                  if (p['IsFavorite'] != null) {
                    rows = rows.where((e) => (e['UserData'] as Map)['IsFavorite'] == p['IsFavorite']).toList();
                  }
                  if (p['Is4K'] == true || p['ExtendedVideoTypes'] == 'DolbyVision') {
                    rows = rows.where((e) => e['Id'] == 'b').toList();
                  }
                  if (p['GenreIds'] != null) {
                    rows = rows.where((e) => (e['GenreItems'] as List).any((g) => p['GenreIds'].toString().split(',').contains(g['Id']))).toList();
                  }
                  if (p['Years'] != null) {
                    rows = rows
                        .where((e) => p['Years'].toString().split(',').contains('${e['ProductionYear']}'))
                        .toList();
                  }
                  data = {
                    'Items': rows.skip(p['StartIndex'] as int? ?? 0).take(p['Limit'] as int? ?? rows.length).toList(),
                    'TotalRecordCount': rows.length,
                  };
                }
                h.resolve(Response(requestOptions: o, data: jsonDecode(jsonEncode(data))));
              },
            ),
          ],
        )
        ..userId = 'u1'
        ..accessToken = 'fixture-token';
  late final data = EmbyMediaData(client: client, zonePreferences: () => preferences, transliterate: latin);
  void dispose() {
    data.dispose();
    client.dispose();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('search alone never records IME fragments; explicit history cleans persisted fragments', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    await f.data.search("ha'li");
    expect((await f.data.searchLanding()).recentTerms, isEmpty);
    await f.data.recordSearchTerm('dmkj');
    await f.data.recordSearchTerm("gui'wu'zhe");
    expect((await f.data.searchLanding()).recentTerms, ['dmkj']);
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getKeys().singleWhere((k) => k.endsWith('.terms'));
    await prefs.setStringList(key, ["ha'li", 'dmkj', "ha'l"]);
    final restored = EmbyMediaData(client: f.client);
    addTearDown(restored.dispose);
    expect((await restored.searchLanding()).recentTerms, ['dmkj']);
    expect(prefs.getStringList(key), ['dmkj']);
  });

  test('W7.5 search landing genres are the eight largest, with merged ids, covers and wall queries', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    const names = ['Western', 'Music', 'History', 'Romance', 'Mystery', 'Comedy',
      'Animation', 'Crime', 'Action', 'Drama'];
    f.items.clear();
    for (var i = 0; i < names.length; i++) {
      for (var j = 0; j <= i; j++) {
        final item = movie('g${i}_$j', 'Film $i $j');
        item['GenreItems'] = [
          {'Id': 'g$i', 'Name': names[i]},
          if (i == 9 && j == 0) {'Id': 'drama-zh', 'Name': '劇情'},
        ];
        if (i == 9 && j == 0) {
          item.remove('ImageTags');
          item.remove('BackdropImageTags');
        }
        f.items.add(item);
      }
    }
    f.hook = (o) async => o.path == '/Genres' ? {'Items': [
      for (var i = 0; i < names.length; i++) {'Id': 'g$i', 'Name': names[i]},
      {'Id': 'drama-zh', 'Name': '劇情'},
      {'Id': 'g8', 'Name': 'Action', 'ImageTags': {'Primary': 'genre-action'}},
      {'Id': 'empty', 'Name': 'Empty'},
    ]} : null;
    await f.data.recordSearchTerm('recent');
    final landing = await f.data.searchLanding();
    expect(landing.recentTerms, ['recent']);
    expect(landing.shelves, isNotEmpty);
    expect(landing.genres, isEmpty);
    expect(f.requests.where((r) => r.path == '/Genres'), isEmpty);
    f.requests.clear();
    final genres = await f.data.searchGenres();
    expect(f.requests.map((r) => r.path), ['/Genres', '/Users/u1/Items']);
    expect(f.requests.last.queryParameters['Limit'], isNull);
    expect(f.requests.last.queryParameters['GenreIds'], isNull);
    expect(genres[1].art?.id, 'g8_0:Backdrop:0');
    expect(genres.map((g) => g.art?.id).toSet(), hasLength(8));
    expect(genres.map((g) => g.count), [10, 9, 8, 7, 6, 5, 4, 3]);
    expect(genres.map((g) => g.name), ['剧情', '动作', '犯罪', '动画', '喜剧', '悬疑', '爱情', '历史']);
    final first = genres.first;
    expect(first.art?.id, 'g9_1:Backdrop:0');
    expect(first.query.sort, WallSort.title);
    final scope = first.query.scope as GenreWallScope;
    expect(scope.name, '剧情');
    expect(scope.genreId.split(','), ['g9', 'drama-zh']);
    final wall = await f.data.openWall(first.query);
    expect(wall.info.total, 10);
    expect((await wall.page(offset: 0, limit: 3)).items, hasLength(3));
    expect(() => genres.clear(), throwsUnsupportedError);

    f.requests.clear();
    final scoped = await f.data.searchGenres(zoneId: 'movies');
    expect(f.requests.map((r) => r.path), ['/Genres', '/Users/u1/Items']);
    expect(f.requests.every((r) => r.queryParameters['ParentId'] == 'movies'), isTrue);
    expect(scoped.first.query.scope, isA<ZoneWallScope>());
    expect((scoped.first.query.scope as ZoneWallScope).zoneId, 'movies');
    expect(scoped.first.query.genreId, 'g9,drama-zh');
  });

  test('W7.5 genre covers use distinct representatives when items overlap', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    const drama = {'Id': 'drama', 'Name': 'Drama'};
    const action = {'Id': 'action', 'Name': 'Action'};
    const crime = {'Id': 'crime', 'Name': 'Crime'};
    const comedy = {'Id': 'comedy', 'Name': 'Comedy'};
    f.items
      ..clear()
      ..addAll([
        movie('shared', 'Shared')..['GenreItems'] = [drama, action, crime],
        movie('drama-only', 'Drama')..['GenreItems'] = [drama],
        movie('no-art', 'No art')
          ..['GenreItems'] = [drama, action, comedy]
          ..remove('ImageTags')
          ..remove('BackdropImageTags'),
      ]);
    f.hook = (o) async => o.path == '/Genres' ? {'Items': [
      drama,
      action,
      crime,
      {...comedy, 'ImageTags': {'Primary': 'comedy-cover'}},
    ]} : null;
    final genres = await f.data.searchGenres();
    final covers = {for (final g in genres) g.name: g.art?.id};
    // Drama initially prefers the shared item, but can move to its own
    // representative to let Action have the only usable item it has.
    expect(covers['剧情'], 'drama-only:Backdrop:0');
    expect(covers['动作'], 'shared:Backdrop:0');
    // Crime has no unused candidate. Repetition is allowed only here.
    expect(covers['犯罪'], 'shared:Backdrop:0');
    // A genre with no item artwork can still use its own cover.
    expect(covers['喜剧'], 'comedy:Primary:0');
    expect(f.requests.map((r) => r.path), ['/Genres', '/Users/u1/Items']);
  });

  test('W7.5 genre request count is independent of genre and item count', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    for (final size in [1, 40, 100]) {
      f.items
        ..clear()
        ..addAll([
          for (var i = 0; i < size; i++)
            for (var j = 0; j < 6; j++)
              movie('m${i}_$j', 'Film')..['GenreItems'] = [{'Id': 'g$i', 'Name': 'Genre $i'}],
        ]);
      f.hook = (o) async => o.path == '/Genres' ? {
        'Items': [for (var i = 0; i < size; i++) {'Id': 'g$i', 'Name': 'Genre $i'}],
      } : null;
      f.requests.clear();
      final genres = await f.data.searchGenres();
      expect(genres, hasLength(size < 8 ? size : 8));
      expect(genres.every((g) => g.count == 6 && g.art != null), isTrue);
      expect(f.requests.map((r) => r.path), ['/Genres', '/Users/u1/Items']);
    }
  });

  test('W7.5 unavailable genres do not fail the existing landing', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    await f.data.recordSearchTerm('history');
    f.rejectStatus = (o) => o.path == '/Genres' ? 500 : null;
    final landing = await f.data.searchLanding();
    expect(landing.genres, isEmpty);
    expect(landing.recentTerms, ['history']);
    expect(landing.shelves, isNotEmpty);
    expect(f.requests.where((r) => r.path == '/Genres'), isEmpty);
    expect(await f.data.searchGenres(), isEmpty);
  });

  test('W7.5 stalled genre HTTP request times out as an empty optional section', () async {
    final client = EmbyMediaServerClient(
      baseUrl: 'http://example.test/emby',
      deviceInfo: const DeviceInfo(id: 'test', name: 'test', appName: 'test', appVersion: '1'),
      interceptors: [
        InterceptorsWrapper(onRequest: (options, handler) {
          expect(options.path, '/Genres');
          options.cancelToken!.whenCancel.then(handler.reject);
        }),
      ],
    )
      ..userId = 'u1'
      ..accessToken = 'fixture-token';
    final data = EmbyMediaData(client: client, requestTimeout: const Duration(milliseconds: 50));
    addTearDown(() {
      data.dispose();
      client.dispose();
    });
    expect(await data.searchGenres(), isEmpty);
  });

  test('W7.5 frozen collection title wall hydrates IDs within the BoxSet scope', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final boxes = [
      for (final (id, name) in [('b-z', 'Zebra'), ('b-a', 'Alpha'), ('b-b', 'Beta')])
        {'Id': id, 'Name': name, 'Type': 'BoxSet', 'ImageTags': {'Primary': id}},
    ];
    f.hook = (o) async {
      if (o.path.endsWith('/Views')) return {'Items': [
        {'Id': 'boxes', 'Name': '合集', 'CollectionType': 'boxsets'},
      ]};
      if (!o.path.endsWith('/Items')) return null;
      final p = o.queryParameters;
      // Real Emby returns zero unscoped BoxSet IDs.
      var rows = p['ParentId'] == 'boxes' && p['IncludeItemTypes'] == 'BoxSet'
          ? boxes.toList() : <Map<String, Object>>[];
      if (p['Ids'] != null) {
        final wanted = p['Ids'].toString().split(',');
        rows = rows.where((e) => wanted.contains(e['Id'])).toList().reversed.toList();
      }
      return {'Items': rows.skip(p['StartIndex'] as int? ?? 0).take(p['Limit'] as int? ?? rows.length).toList(),
        'TotalRecordCount': rows.length};
    };
    final wall = await f.data.openWall(query(zone: 'boxes'));
    expect(wall.info.total, 3);
    expect(wall.info.letterOffsets, {'A': 0, 'B': 1, 'Z': 2});
    final first = await wall.page(offset: 0, limit: 2);
    expect(first.items.map((c) => c.id), ['b-a', 'b-b']);
    expect(first.nextOffset, 2);
    expect((await wall.page(offset: 2, limit: 2)).items.single.id, 'b-z');
    final reverse = await f.data.openWall(query(zone: 'boxes', sortOrder: WallSortOrder.descending));
    expect((await reverse.page(offset: 0, limit: 3)).items.map((c) => c.id), ['b-z', 'b-b', 'b-a']);
    expect(f.requests.where((r) => r.queryParameters['Ids'] != null).every((r) =>
        r.queryParameters['ParentId'] == 'boxes' && r.queryParameters['IncludeItemTypes'] == 'BoxSet'), isTrue);
    final added = await f.data.openWall(query(zone: 'boxes', sort: WallSort.added));
    expect((await added.page(offset: 0, limit: 3)).items, hasLength(3));
  });

  test('genre aliases merge counts, query all IDs, and normalize search and card labels', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.items[0]['Genres'] = ['Drama', '劇情'];
    f.items[0]['GenreItems'] = [{'Id': 'english', 'Name': 'Drama'}];
    f.items[1]['Genres'] = ['剧情'];
    f.items[1]['GenreItems'] = [{'Id': 'chinese', 'Name': '剧情'}];
    f.items[2]['Genres'] = ['劇情'];
    f.items[2]['GenreItems'] = [{'Id': 'traditional', 'Name': '劇情'}];
    f.items[3]['ProductionYear'] = 0;
    f.hook = (o) async => o.path == '/Genres' ? {'Items': [
      {'Id': 'g1', 'Name': '科幻'},
      {'Id': 'english', 'Name': 'Drama'},
      {'Id': 'chinese', 'Name': '剧情'},
      {'Id': 'traditional', 'Name': '劇情'},
    ]} : null;
    final facets = await f.data.wallFacets(query());
    expect(facets.genres.map((g) => (g.label, g.count)), [('剧情', 3), ('科幻', 1)]);
    expect(facets.years.map((g) => g.label), ['2024']);
    final genre = facets.genres.first;
    expect(genre.value.split(','), ['english', 'chinese', 'traditional']);
    final wall = await f.data.openWall((
      scope: WallScope.zone('movies'), sort: WallSort.score, sortOrder: null,
      watched: WatchFilter.all, genreId: genre.value, years: null, technology: null,
    ));
    expect(wall.info.total, 3);
    expect(f.requests.any((r) => r.queryParameters['GenreIds'] == genre.value), isTrue);
    final results = await f.data.search('剧情');
    expect(results.bestMatch?.genres, ['剧情']);
    expect(results.total, 3);
  });

  test('merged genre counts deduplicate an item belonging to multiple aliased genres', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.items[0]['Genres'] = ['Drama', '剧情'];
    f.items[0]['GenreItems'] = [
      {'Id': 'english', 'Name': 'Drama'},
      {'Id': 'chinese', 'Name': '剧情'},
    ];
    f.hook = (o) async => o.path == '/Genres' ? {'Items': [
      {'Id': 'g1', 'Name': '科幻'},
      {'Id': 'english', 'Name': 'Drama'},
      {'Id': 'chinese', 'Name': '剧情'},
    ]} : null;
    final facets = await f.data.wallFacets(query());
    expect(facets.genres.map((g) => (g.label, g.count)), [('科幻', 3), ('剧情', 1)]);
    final genreQueries = f.requests
        .where((r) => r.path.endsWith('/Items') && r.queryParameters['GenreIds'] != null)
        .map((r) => r.queryParameters['GenreIds'])
        .toList();
    expect(genreQueries, containsAll(['g1', 'english,chinese']));
    expect(genreQueries.where((ids) => ids == 'english' || ids == 'chinese'), isEmpty);
  });

  test('occupied category icons fall back to film while saved manual choices stay unchanged', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.preferences.addAll([
      const ZonePreference(id: 'one', name: '电影', iconKey: 'film', colorSlot: 0, rule: ZoneRule.genre('g1')),
      const ZonePreference(id: 'two', name: '电影二', iconKey: 'film', colorSlot: 1, rule: ZoneRule.genre('g1')),
      const ZonePreference(id: 'manual', name: '手选', iconKey: 'nav_movie', colorSlot: 2, rule: ZoneRule.genre('g1')),
    ]);
    final zones = await f.data.zones();
    expect(zones.map((z) => z.iconKey).toList(), ['film', 'film', 'nav_movie']);
    expect(f.preferences.map((z) => z.iconKey), ['film', 'film', 'nav_movie']);
  });

  test('legacy icon names + occupied clapperboard keep movie as film, series as nav_tv, and preserve user choice & order', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.hook = (o) async {
      if (o.path.endsWith('/Views')) {
        return {
          'Items': [
            {'Id': 'v_movie', 'Name': '电影', 'CollectionType': 'movies'},
            {'Id': 'v_anime', 'Name': '番剧', 'CollectionType': 'tvshows'},
            {'Id': 'v_doc', 'Name': '纪录片', 'CollectionType': 'tvshows'},
            {'Id': 'v_tv', 'Name': '剧集', 'CollectionType': 'tvshows'},
            {'Id': 'v_box', 'Name': '合集', 'CollectionType': 'boxsets'},
          ],
        };
      }
      return null;
    };
    f.preferences.addAll([
      const ZonePreference(id: 'v_movie', name: '电影', iconKey: 'film', colorSlot: 0, rule: ZoneRule.library('v_movie'), custom: false),
      const ZonePreference(id: 'v_anime', name: '番剧', iconKey: 'series', colorSlot: 1, rule: ZoneRule.library('v_anime'), custom: false),
      const ZonePreference(id: 'v_doc', name: '纪录片', iconKey: 'nav_movie', colorSlot: 2, rule: ZoneRule.library('v_doc'), custom: false),
      const ZonePreference(id: 'v_tv', name: '剧集', iconKey: 'series', colorSlot: 3, rule: ZoneRule.library('v_tv'), custom: false),
      const ZonePreference(id: 'v_box', name: '合集', iconKey: 'film', colorSlot: 4, rule: ZoneRule.library('v_box'), custom: false),
    ]);

    final zones = await f.data.zones();
    expect(
      {for (final z in zones) z.id: z.iconKey},
      {
        'v_movie': 'film',
        'v_anime': 'nav_anime',
        'v_doc': 'nav_movie',
        'v_tv': 'nav_tv',
        'v_box': 'nav_box',
      },
    );
    // Saved order and raw persisted preferences stay untouched.
    expect(zones.map((z) => z.id).toList(), ['v_movie', 'v_anime', 'v_doc', 'v_tv', 'v_box']);
    expect(f.preferences.map((z) => z.iconKey).toList(), ['film', 'series', 'nav_movie', 'series', 'film']);
    // Cached projection produces the exact same display icons.
    expect(
      {for (final z in f.data.cachedZones()!) z.id: z.iconKey},
      {for (final z in zones) z.id: z.iconKey},
    );
  });

  test('episode 20806 inherits series identity, including when only the series has a Logo', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final episode = {
      'Id': '20806', 'Type': 'Episode', 'Name': '第 2 集',
      'SeriesId': '20800', 'SeasonId': '20804', 'ParentIndexNumber': 1, 'IndexNumber': 2,
      'ImageTags': {'Logo': 'episode-only'},
    };
    final series = {
      'Id': '20800', 'Type': 'Series', 'Name': '北斗神拳 拳王军杂兵们的挽歌', 'ImageTags': {'Logo': 'series-logo'},
    };
    f.hook = (o) async => o.path.endsWith('/Items/20806') ? episode : o.path.endsWith('/Items/20800') ? series : null;
    final card = (await f.data.detail('20806')).card;
    expect(card.seriesName, series['Name']);
    expect(card.seasonNumber, 1);
    expect(card.episodeNumber, 2);
    expect(card.title, '第 2 集');
    expect(card.art.logo?.id, '20800:Logo:0');
    series.remove('ImageTags');
    expect((await f.data.detail('20806')).card.art.logo, isNull);
  });

  test('subtitle variant labels follow the original track metadata', () {
    expect(embySubtitleQualifiers({'DisplayTitle': 'Turkish (SUBRIP)'}), isEmpty);
    expect(embySubtitleQualifiers({'Title': 'Full', 'DisplayTitle': 'Turkish (SUBRIP)'}), ['全字幕']);
    expect(embySubtitleQualifiers({'IsForced': true}), ['强制']);
    expect(embySubtitleQualifiers({'Title': 'non-forced', 'IsHearingImpaired': true}), ['SDH']);
    expect(embySubtitleQualifiers({'Title': '非强制', 'IsDefault': true}), ['默认']);
  });

  test('audio pill uses codec and channel metadata independently', () {
    const title = 'Japanese EAC3 stereo (默认)';
    expect(embyAudioTechnicalLabel({'DisplayTitle': title, 'Codec': 'eac3', 'ChannelLayout': 'stereo', 'Channels': 2}), 'DD+ 2.0');
    expect(embyAudioTechnicalLabel({'Codec': 'eac3', 'Title': 'Dolby Digital Plus Atmos', 'ChannelLayout': '5.1', 'Channels': 6}), 'DD+ Atmos 5.1');
    expect(embyAudioTechnicalLabel({'Codec': 'truehd', 'ChannelLayout': '5.1', 'Channels': 6}), 'TrueHD 5.1');
    expect(embyAudioTechnicalLabel({'Codec': 'truehd', 'Title': 'TrueHD Atmos', 'ChannelLayout': '7.1', 'Channels': 8}), 'Atmos 7.1');
    expect(embyAudioTechnicalLabel({'Codec': 'aac', 'Channels': 2}), 'AAC 2.0');
    expect(embyAudioTechnicalLabel({'Codec': 'dts', 'ChannelLayout': '5.1(side)', 'Channels': 6}), 'DTS 5.1');
    expect(embyAudioTechnicalLabel({'Codec': 'dca', 'ChannelLayout': '5.1', 'Channels': 6}), 'DTS 5.1');
    expect(embyAudioTechnicalLabel({'Codec': 'ac3', 'DisplayTitle': title}), 'DD');
    expect(embyAudioTechnicalLabel({'Codec': 'flac', 'Channels': 2}), 'FLAC 2.0');
    expect(embyAudioTechnicalLabel({'Codec': 'opus', 'Channels': 2}), 'Opus 2.0');
    expect(embyAudioTechnicalLabel({'Codec': 'alac', 'Channels': 2}), 'ALAC 2.0');
    expect(embyAudioTechnicalLabel({'Codec': 'mp3', 'Channels': 2}), 'MP3 2.0');
    expect(embyAudioTechnicalLabel({'Codec': 'pcm_s24le', 'Channels': 2}), 'PCM 2.0');
    expect(embyAudioTechnicalLabel({'Codec': 'VORBIS', 'Channels': 2}), 'Vorbis 2.0');
    expect(embyAudioTechnicalLabel({'ChannelLayout': 'mono'}), '1.0');
    expect(embyAudioTechnicalLabel({'Channels': 6}), '6 声道');
    expect(embyAudioTechnicalLabel({'DisplayTitle': title}), isNull);
    expect(embyAudioTechnicalLabel(null), isNull);
  });

  test('shared title rules group Chinese phrases, mixed titles, Latin and numbers', () {
    final examples = {
      '盗梦空间': ['daomengkongjian', 'dmkj', 'D'],
      '重庆森林': ['chongqingsenlin', 'cqsl', 'C'],
      '银行': ['yinhang', 'yh', 'Y'],
      'Alpha Beta': ['alphabeta', 'ab', 'A'],
      '123': ['123', '1', '#'],
      'A计划': ['ajihua', 'ajh', 'A'],
    };
    for (final entry in examples.entries) {
      final key = TitleKey(entry.key, SharedPinyin.transliterate);
      expect([key.sort, key.initials, key.letter], entry.value);
    }
  });

  test('card progress is the resume position over the runtime, null when idle', () {
    final mapper = MediaMapper(server: 'https://example.test', user: 'viewer', token: 'test');
    Map<String, dynamic> row(Object? position, Object? runtime) => {
      'Id': 'm1', 'Type': 'Movie', 'Name': 'M', 'RunTimeTicks': ?runtime,
      'UserData': {'Played': false, 'PlaybackPositionTicks': ?position},
    };
    expect(mapper.card(row(27000000000, 54000000000)).progress, 0.5);
    expect(mapper.card(row(0, 54000000000)).progress, isNull);
    expect(mapper.card(row(null, 54000000000)).progress, isNull);
    expect(mapper.card(row(27000000000, null)).progress, isNull);
  });

  test('W1.9 replaces an episode filename with its episode number, not a real title', () {
    final mapper = MediaMapper(server: 'https://example.test', user: 'viewer', token: 'test');
    final row = <String, dynamic>{
      'Id': 'ep6', 'Type': 'Episode', 'IndexNumber': 6,
      'Path': '/shows/Yellowstone.S01E06.2160p.mkv',
      'Name': 'Yellowstone.S01E06.2160p',
    };
    expect(mapper.card(row).title, '第 6 集');
    expect(mapper.card({...row, 'Name': 'Yellowstone.S01E06.2160p.mkv'}).title, '第 6 集');
    expect(mapper.card({...row, 'Name': 'The Remembering'}).title, 'The Remembering');
    expect(mapper.card({...row, 'Type': 'Movie'}).title, 'Yellowstone.S01E06.2160p');
    expect(mapper.card({...row, 'Path': null, 'MediaSources': [
      {'Path': r'D:\shows\Yellowstone.S01E06.2160p.mkv'},
    ]}).title, '第 6 集');
  });

  test('C1.22 artwork width requests retain authorization and candidate identity', () {
    final row = {'Id': 'media', 'ImageTags': {'Primary': 'p', 'Thumb': 't', 'Logo': 'l'}, 'BackdropImageTags': ['b']};
    final mapper = MediaMapper(server: 'https://example.test', user: 'first', token: 'test');
    final other = MediaMapper(server: 'https://example.test', user: 'other', token: 'test2');
    final expectedDefaults = {
      'Backdrop': '${MediaMapper.cardBackdropMaxWidth}',
      'Primary': '${MediaMapper.primaryPosterMaxWidth}',
      'Thumb': '${MediaMapper.thumbMaxWidth}',
      'Logo': '${MediaMapper.logoMaxWidth}',
    };
    for (final type in ['Backdrop', 'Primary', 'Thumb', 'Logo']) {
      final ref = mapper.image(row, type)!;
      final normal = ref.image as CachedNetworkImageProvider;
      final resized = ref.imageForWidth(3840) as CachedNetworkImageProvider;
      final defaultUri = Uri.parse(normal.url);
      final resizedUri = Uri.parse(resized.url);
      expect(defaultUri.queryParameters['maxWidth'], expectedDefaults[type]);
      expect(resizedUri.path, defaultUri.path);
      expect(resizedUri.queryParameters, {...defaultUri.queryParameters, 'maxWidth': '3840'});
      expect(resized.headers?['X-Emby-Token'], normal.headers?['X-Emby-Token']);
      expect(ref.imageForWidth(960), isNot(resized));
      expect(other.image(row, type)!.imageForWidth(3840), isNot(resized));
      expect(() => ref.imageForWidth(0), throwsArgumentError);
    }
    final chapter = mapper.chapterImage('media', 1, 'tag')!;
    expect(Uri.parse((chapter.image as CachedNetworkImageProvider).url).queryParameters['maxWidth'], '480');
    expect(Uri.parse((chapter.imageForWidth(600) as CachedNetworkImageProvider).url).queryParameters['maxWidth'], '600');
  });
  test('old on-disk macOS title keys migrate to the shared mapping', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    await f.data.search('dmkj');
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = prefs.getKeys().singleWhere((key) => !key.endsWith('.terms'));
    final saved = jsonDecode(prefs.getString(cacheKey)!) as Map;
    saved.remove('titleMapping');
    for (final row in saved['rows'] as List) {
      if (row['raw']['Id'] == 'b') row['latin'] = 'obsolete';
    }
    await prefs.setString(cacheKey, jsonEncode(saved));
    f.data.dispose();
    final restored = EmbyMediaData(client: f.client);
    addTearDown(restored.dispose);
    expect((await restored.search('dmkj')).bestMatch?.id, 'b');
  });
  test('title and random snapshots preserve page order; deletion and session changes revoke access', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final wall = await f.data.openWall(query());
    expect(wall.info.letterOffsets, {'A': 0, 'D': 1, 'Z': 2, '#': 3});
    final page = await wall.page(offset: 1, limit: 2);
    expect(page.items.map((e) => e.id), ['b', 'z']);
    expect(page.nextOffset, 3);
    final random = await f.data.openWall(query(sort: WallSort.random));
    expect(
      (await random.page(offset: 0, limit: 4)).items.map((e) => e.id),
      (await random.page(offset: 0, limit: 4)).items.map((e) => e.id),
    );
    expect(f.requests.any((r) => r.queryParameters['SortBy'] == 'Random'), false);
    f.items.removeWhere((e) => e['Id'] == 'b');
    await expectLater(wall.page(offset: 0, limit: 4), throwsA(isA<EmbyViewFailure>()));
    expect((await f.data.openWall(query())).info.total, 3);
    final pending = Completer<dynamic>();
    f.hook = (o) => o.path.endsWith('/Resume') ? pending.future : Future.value(null);
    final late = f.data.continueWatching();
    f.client.userId = 'u2';
    pending.complete({'Items': []});
    await expectLater(late, throwsA(isA<EmbyViewFailure>()));
    await expectLater(random.page(offset: 0, limit: 1), throwsA(isA<EmbyViewFailure>()));
  });
  test(
    'scoped persistent index restores, updates incrementally, reconciles deletion and rejects revoked auth',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      expect((await f.data.search('dmkj')).bestMatch?.id, 'b');
      expect((await f.data.search('Inception')).bestMatch?.id, 'b');
      await f.data.recordSearchTerm('Inception');
      await f.data.recordSearchTerm('dmkj');
      f.data.dispose();
      f.requests.clear();
      final restored = EmbyMediaData(
        client: f.client,
        transliterate: (s) {
          if (s == '盗梦空间') throw StateError('persisted title must not be rebuilt');
          return latin(s);
        },
      );
      addTearDown(restored.dispose);
      expect((await restored.search('dmkj')).bestMatch?.id, 'b');
      expect(f.requests.any((r) => r.queryParameters['MinDateLastSaved'] != null), true);
      expect(
        f.requests
            .where((r) => r.path.endsWith('/Items'))
            .every(
              (r) =>
                  r.queryParameters['Ids'] != null ||
                  r.queryParameters['Fields'] == 'Id,Collections' ||
                  r.queryParameters['MinDateLastSaved'] != null,
            ),
        true,
      );
      expect((await restored.searchLanding()).recentTerms, ['dmkj', 'Inception']);
      f.items.first['Name'] = 'Beta';
      f.changed.add(f.items.first);
      expect((await restored.search('Beta')).bestMatch?.id, 'b');
      f.items.removeWhere((e) => e['Id'] == 'z');
      expect((await restored.search('Zebra')).total, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().any((k) => k.contains('fixture-token')), false);
      f.deny = true;
      await expectLater(restored.search('Beta'), throwsA(isA<EmbyViewFailure>()));
      expect(prefs.getKeys().where((k) => !k.endsWith('.terms')), isEmpty);
      f.deny = false;
      f.client.userId = 'u2';
      final other = EmbyMediaData(client: f.client, transliterate: latin);
      addTearDown(other.dispose);
      expect((await other.searchLanding()).recentTerms, isEmpty);
    },
  );
  test('verified filters and custom zones keep counts, empty ranges, home and wall entry sets aligned', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final q = query(sort: WallSort.score, tech: TechFilter.uhd4k, watched: WatchFilter.unplayed);
    final wall = await f.data.openWall(q);
    expect(wall.info.total, 1);
    await wall.page(offset: 0, limit: 20);
    final p = f.requests.last.queryParameters;
    expect(
      [p['SortBy'], p['SortOrder'], p['Is4K'], p['IsPlayed']],
      ['CommunityRating,SortName', 'Descending,Ascending', true, false],
    );
    expect((await f.data.wallFacets(q)).watched.firstWhere((e) => e.value == WatchFilter.unplayed).count, 1);
    expect((await f.data.openWall(query(sort: WallSort.year, years: YearRange(from: 3000)))).info.total, 0);
    final home = await f.data.home(seriesSort: ShelfSort.title);
    expect([home.recentMovies?.total, home.shortHighRated?.total, home.uhdDolbyVision?.total], [4, 2, 1]);
    expect(home.recentMovies?.more, isNotNull);
    final zone = await f.data.zone('movies');
    expect(zone.genreCounts.single.count, 4);
    expect(zone.collage.length, 4);
    expect(
      f.requests.singleWhere((r) => r.queryParameters.containsKey('MinDateCreated')).queryParameters['MinDateCreated'],
      endsWith('Z'),
    );
    f.preferences.addAll([
      const ZonePreference(
        id: '4k',
        name: '4K',
        iconKey: 'film',
        colorSlot: 1,
        rule: ZoneRule.technology(TechFilter.uhd4k),
      ),
      const ZonePreference(id: 'empty', name: '空', iconKey: 'film', colorSlot: 2, rule: ZoneRule.genre('absent')),
    ]);
    expect((await f.data.openWall(query(zone: '4k'))).info.total, 1);
    expect((await f.data.openWall(query(zone: 'empty'))).info.total, 0);
    expect((await f.data.customZoneFacets()).technologies.map((e) => e.value), TechFilter.values);
    expect(f.requests.where((r) => r.path == '/Genres').every((r) => r.queryParameters['UserId'] == 'u1'), true);
  });
  test('episodes use explicit watched flags and real resume membership; covers and themes fall back safely', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final series = {
      'Id': 's',
      'Name': 'Series',
      'Type': 'Series',
      'ImageTags': {'Primary': 'sp'},
      'BackdropImageTags': ['sb'],
    };
    f.items.first['ImageTags'] = {'Primary': 'p', 'Thumb': 't', 'Logo': 'l'};
    f.hook = (o) async {
      if (o.path.endsWith('/Items/s')) return series;
      if (o.path.endsWith('/Items/b')) return f.items.first;
      if (o.path.endsWith('/Seasons')) {
        return {
          'Items': [
            {'Id': 'season', 'Name': 'Season 1', 'IndexNumber': 1},
          ],
        };
      }
      if (o.path.endsWith('/Episodes')) {
        return {
          'Items': [
            for (var i = 1; i <= 4; i++)
              {
                'Id': 'e$i',
                'Name': 'E$i',
                'Type': 'Episode',
                if (i == 1) 'Bitrate': 8000000,
                if (i == 2) 'MediaSources': [{'Bitrate': 4000000}],
                'ParentIndexNumber': i >= 3 ? 2 : 1,
                'SeasonName': i >= 3 ? '第 2 季' : 'Season 1',
                'IndexNumber': i,
                'SeriesId': 's',
                if (i != 4) 'ImageTags': {'Primary': 'p$i'},
                'UserData': {if (i == 1 || i == 3) 'Played': true, 'PlayedPercentage': 100},
              },
          ],
        };
      }
      if (o.path.endsWith('/Resume')) {
        return {
          'Items': [
            {'Id': 'e2', 'SeriesId': 's'},
          ],
        };
      }
      if (o.path.endsWith('/ThemeMedia')) {
        return {
          'ThemeSongsResult': {
            'Items': [
              {'Id': 'song', 'Name': 'Theme'},
            ],
          },
          'ThemeVideosResult': {
            'Items': [
              {'Id': 'blank', 'RunTimeTicks': 0},
            ],
          },
        };
      }
      return null;
    };
    final episodes = await f.data.episodes('s', 'season');
    expect([episodes.season.total, episodes.playedCount, episodes.episodes.last.played], [4, 2, null]);
    expect(episodes.episodes.map((e) => e.bitrateBps), [8000000, 4000000, null, null]);
    expect(formatWifiOnlyPlayAnywayLabel(episodes.episodes.first.bitrateBps), '这次照样播 · 约 3.6 GB / 时');
    expect(formatWifiOnlyPlayAnywayLabel(episodes.episodes.last.bitrateBps), '这次照样播 · 流量未知');
    expect(episodes.season.art?.id, 's:Primary:0');
    expect(episodes.episodes.last.still.layers.single.text, '第 4 集');
    final stills = await f.data.safeEpisodeStills('s');
    expect(stills.map((e) => e.image.id), ['e1:Primary:0', 'e2:Primary:0', 'e3:Primary:0']);
    expect(stills.map((e) => e.seasonNumber), [1, 1, 2]);
    expect(stills.map((e) => e.episodeNumber), [1, 2, 3]);
    expect(stills.map((e) => e.seasonName), ['Season 1', 'Season 1', '第 2 季']);
    expect(await f.data.safeEpisodeStills('other'), isEmpty);
    final first = (await f.data.detail('b')).card;
    expect(first.art.landscape.layers.map((e) => e.source.id), ['b:Thumb:0', 'b:Backdrop:0', 'b:Backdrop:0']);
    expect(first.art.stage.layers.first.logo?.id, 'b:Logo:0');
    expect(first.art.stage.layers.last.blurred, true);
    final theme = await f.data.themeMedia('b');
    expect(theme.songs.single.id, 'song');
    expect([theme.backgroundVideo, theme.trailer], [null, null]);
    f.client.userId = 'u2';
    final other = EmbyMediaData(client: f.client);
    addTearDown(other.dispose);
    final second = (await other.detail('b')).card.art.poster.layers.first.source;
    expect(first.art.poster.layers.first.source.cacheKey, isNot(second.cacheKey));
    expect(first.art.poster.layers.first.source.image, isNot(second.image));
    expect((second.image as CachedNetworkImageProvider).url, isNot(contains('fixture-token')));
    expect((second.image as CachedNetworkImageProvider).headers?['X-Emby-Token'], 'fixture-token');
  });
  test('first collection posters reuse reverse membership, numeric IDs and the detail order without N+1', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final members = [movie('m3', 'C'), movie('m1', 'A'), movie('m2', 'B')];
    for (final member in members) {
      member['Collections'] = [
        {'Id': 42, 'Name': 'Set'},
      ];
    }
    final set = {
      'Id': '42',
      'Name': 'Set',
      'Type': 'BoxSet',
      'ImageTags': {'Primary': 'set'},
    };
    f.items
      ..clear()
      ..addAll([
        set,
        ...members,
        {'Id': 'empty', 'Name': 'Unknown', 'Type': 'BoxSet'},
      ]);
    f.hook = (o) async {
      if (o.path.endsWith('/Items/42')) return set;
      if (o.path.endsWith('/Items') && o.queryParameters['ParentId'] == '42') {
        return {'Items': members, 'TotalRecordCount': 3};
      }
      return null;
    };
    final wall = await f.data.openWall(query(sort: WallSort.added));
    final cards = (await wall.page(offset: 0, limit: 20)).items;
    expect(cards.firstWhere((c) => c.id == '42').art.poster.stack.map((e) => e.id), ['m2:Primary:0', 'm3:Primary:0']);
    expect(cards.firstWhere((c) => c.id == 'empty').art.poster.stack, isEmpty);
    expect(
      f.requests.any((r) => r.queryParameters['ParentId'] == '42' || r.queryParameters['ParentId'] == 'empty'),
      false,
    );
    expect(f.requests.any((r) => r.queryParameters['Fields'].toString().contains('Collections')), true);
    final detail = await f.data.detail('42');
    expect(detail.playTarget, null);
    expect(detail.collectionItems.map((c) => c.id), ['m1', 'm2', 'm3']);
    expect(detail.card.art.poster.stack.map((e) => e.id), ['m2:Primary:0', 'm3:Primary:0']);
    members.last['Collections'] = []; // Membership may change without the movie's DateLastSaved.
    f.requests.clear();
    final reused = await f.data.openWall(query());
    await reused.page(offset: 0, limit: 20);
    expect(f.requests.any((r) => r.queryParameters.containsKey('MinDateLastSaved')), isFalse);
    // Explicit search reconciliation remains responsible for membership updates.
    await f.data.search('Set');
    final refreshed = await f.data.openWall(query());
    expect(
      (await refreshed.page(
        offset: 0,
        limit: 20,
      )).items.firstWhere((c) => c.id == '42').art.poster.stack.map((e) => e.id),
      ['m3:Primary:0'],
    );
  });
  test('zone, facets and sorted listings coalesce and invalidate with session state', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    var active = 0, peak = 0;
    f.hook = (_) async {
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(const Duration(milliseconds: 1));
      active--;
      return null;
    };
    final (zone, sameZone) = await (f.data.zone('movies'), f.data.zone('movies')).wait;
    expect(sameZone, same(zone));
    expect(peak, inInclusiveRange(2, 4));
    final count = f.requests.length;
    expect(await f.data.zone('movies'), same(zone));
    final facets = await f.data.wallFacets(query());
    expect(await f.data.wallFacets(query(sort: WallSort.score)), same(facets));
    final listing = await f.data.openWall(query(sort: WallSort.added));
    expect(await f.data.openWall(query(sort: WallSort.added)), same(listing));
    expect(f.requests.length, count);

    await f.data.setFavorite('b', true);
    expect(await f.data.zone('movies'), isNot(same(zone)));
    expect(await f.data.wallFacets(query()), isNot(same(facets)));
    await expectLater(listing.page(offset: 0, limit: 1), throwsA(isA<EmbyViewFailure>()));

    final beforeAddress = await f.data.zone('movies');
    f.client.baseUrl = 'https://backup.test/emby';
    final afterAddress = await f.data.zone('movies');
    expect(afterAddress, isNot(same(beforeAddress)));
    f.preferences.add(
      const ZonePreference(id: 'movies', name: '新名称', iconKey: 'film', colorSlot: 1, rule: ZoneRule.library('movies')),
    );
    expect((await f.data.zone('movies')).zone.name, '新名称');
    final beforeForbidden = await f.data.wallFacets(query());
    f.rejectStatus = (o) => o.path.endsWith('/Items/b') ? 403 : null;
    await expectLater(f.data.detail('b'), throwsA(isA<EmbyViewFailure>()));
    expect(await f.data.wallFacets(query()), isNot(same(beforeForbidden)));
    final beforeSwitch = f.requests.length;
    f.client.userId = 'u2';
    await expectLater(f.data.zone('movies'), throwsA(isA<EmbyViewFailure>()));
    await expectLater(f.data.wallFacets(query()), throwsA(isA<EmbyViewFailure>()));
    expect(f.requests.length, beforeSwitch);
    final other = EmbyMediaData(client: f.client, transliterate: latin);
    addTearDown(other.dispose);
    expect(await other.zone('movies'), isNot(same(afterAddress)));
  });

  test('title walls reuse restored index and do not force global refresh', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    await f.data.openWall(query());
    f.data.dispose();
    final restored = EmbyMediaData(client: f.client, transliterate: (_) => throw StateError('unexpected indexing'));
    addTearDown(restored.dispose);
    f.requests.clear();
    final first = await restored.openWall(query());
    expect(first.info.total, 4);
    final second = await restored.openWall(query());
    expect(second, same(first));
    await second.page(offset: 0, limit: 4);
    expect(f.requests.where((r) => r.queryParameters['Fields'] == 'Id').length, 1);
    expect(
      f.requests.any(
        (r) =>
            r.queryParameters.containsKey('MinDateLastSaved') ||
            r.queryParameters['Fields'].toString().contains('Collections'),
      ),
      isFalse,
    );
  });

  test('stale index refresh is nonblocking and coalesced', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    var now = DateTime.utc(2026, 1, 1);
    final data = EmbyMediaData(client: f.client, transliterate: latin, now: () => now);
    addTearDown(data.dispose);
    final initial = await data.openWall(query());
    now = now.add(const Duration(minutes: 6));
    final started = Completer<void>();
    final release = Completer<void>();
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    f.hook = (o) async {
      if (o.queryParameters['MinDateLastSaved'] != null) {
        if (!started.isCompleted) started.complete();
        await release.future;
      }
      return null;
    };
    expect(await data.openWall(query()), same(initial));
    await started.future;
    expect(await data.openWall(query()), same(initial));
    expect(f.requests.where((r) => r.queryParameters['MinDateLastSaved'] != null).length, 1);
    final search = data.search('Alpha');
    release.complete();
    expect((await search).bestMatch?.id, 'a');
  });

  test('ID reconciliation is paged at 500 and persistent indexes isolate servers', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.items
      ..clear()
      ..addAll(List.generate(503, (i) => movie('$i', 'A$i')));
    final old = await f.data.openWall(query());
    expect(old.info.total, 503);
    f.items.removeAt(250);
    expect((await f.data.openWall(query())).info.total, 502);
    expect(
      f.requests.where((r) => r.path.endsWith('/Items')).every((r) => (r.queryParameters['Limit'] as int) <= 500),
      true,
    );
    await expectLater(old.page(offset: 0, limit: 1), throwsA(isA<EmbyViewFailure>()));
    final other = Fixture();
    addTearDown(other.dispose);
    other.client.baseUrl = 'http://other.test/emby';
    expect((await other.data.search('dmkj')).bestMatch?.id, 'b');
    expect(other.requests.firstWhere((r) => r.path.endsWith('/Items')).queryParameters['MinDateLastSaved'], null);
    expect((await SharedPreferences.getInstance()).getKeys().where((k) => !k.endsWith('.terms')).length, 2);
  });

  test('one resource 403 drops its cached authorization while other items and libraries remain usable', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    expect((await f.data.search('Inception')).bestMatch?.id, 'b');
    final old = await f.data.openWall(query());
    f.rejectStatus = (o) => o.path.endsWith('/Items/b') || o.queryParameters['ParentId'] == 'blocked' ? 403 : null;
    f.hook = (o) async {
      if (o.path.endsWith('/Items/a')) return f.items.firstWhere((e) => e['Id'] == 'a');
      if (o.path.endsWith('/Views')) {
        return {
          'Items': [
            {'Id': 'blocked', 'Name': '受限片库', 'CollectionType': 'movies'},
            {'Id': 'movies', 'Name': '电影', 'CollectionType': 'movies'},
          ],
        };
      }
      return null;
    };
    await expectLater(f.data.detail('b'), throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'forbidden')));
    expect((await SharedPreferences.getInstance()).getKeys().where((k) => !k.endsWith('.terms')), isEmpty);
    expect((await f.data.detail('a')).card.title, 'Alpha');
    await expectLater(
      old.page(offset: 0, limit: 1),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'wall_changed')),
    );
    expect((await f.data.search('Inception')).total, 0);
    expect((await f.data.search('Alpha')).bestMatch?.id, 'a');
  });

  test('random walls, non-title spreads and year filters do not build the global title index', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final data = EmbyMediaData(client: f.client, transliterate: (_) => throw StateError('unexpected title indexing'));
    addTearDown(data.dispose);
    for (final q in [
      query(sort: WallSort.random),
      query(sort: WallSort.score, feature: HomeFeature.shortHighRated),
      query(sort: WallSort.added, feature: HomeFeature.uhdDolbyVision),
      query(sort: WallSort.year, years: YearRange(from: 2020)),
    ]) {
      final listing = await data.openWall(q);
      await listing.page(offset: 0, limit: 20);
    }
    expect(
      f.requests.any(
        (r) =>
            r.queryParameters['Fields'].toString().contains('Collections') ||
            r.queryParameters.containsKey('MinDateLastSaved'),
      ),
      false,
    );
  });

  test('default zones use the same visible libraries independently of saved custom overrides', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.preferences.add(
      const ZonePreference(
        id: 'custom',
        name: '自定义',
        iconKey: 'film',
        colorSlot: 1,
        rule: ZoneRule.technology(TechFilter.uhd4k),
      ),
    );
    final defaults = await f.data.defaultZonePreferences();
    expect(defaults.map((p) => p.id), ['movies']);
    expect(defaults.single.custom, false);
    expect((await f.data.zones()).single.id, 'custom');
    f.preferences.clear();
    expect((await f.data.zones()).single.id, defaults.single.id);
    expect(f.requests.where((r) => r.path.endsWith('/Views')).length, 1);
  });

  test('defaultZonePreferences infers anime, documentary, movie, series and boxset icons', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.hook = (o) async {
      if (o.path.endsWith('/Views')) {
        return {
          'Items': [
            {'Id': 'v_movie', 'Name': '电影', 'CollectionType': 'movies'},
            {'Id': 'v_tv', 'Name': '剧集', 'CollectionType': 'tvshows'},
            {'Id': 'v_anime', 'Name': '番剧', 'CollectionType': 'tvshows'},
            {'Id': 'v_doc', 'Name': '纪录片', 'CollectionType': 'tvshows'},
            {'Id': 'v_doc_trad', 'Name': '紀錄片', 'CollectionType': 'movies'},
            {'Id': 'v_box', 'Name': '合集', 'CollectionType': 'boxsets'},
            {'Id': 'v_other', 'Name': '收藏夹', 'CollectionType': 'mixed'},
          ],
        };
      }
      return null;
    };

    final defaults = await f.data.defaultZonePreferences();
    expect(
      {for (final z in defaults) z.id: z.iconKey},
      {
        'v_movie': 'nav_movie',
        'v_tv': 'nav_tv',
        'v_anime': 'nav_anime',
        'v_doc': 'nav_doc',
        'v_doc_trad': 'film',
        'v_box': 'nav_box',
        'v_other': 'film',
      },
    );
  });

  test('openWall honors ascending and descending sortOrder for title and Emby-sorted modes', () async {
    final f = Fixture();
    addTearDown(f.dispose);

    final titleAsc = await f.data.openWall(query(sort: WallSort.title, sortOrder: WallSortOrder.ascending));
    final ascIds = (await titleAsc.page(offset: 0, limit: 10)).items.map((c) => c.id).toList();
    expect(ascIds, ['a', 'b', 'z', 'n']);
    expect(titleAsc.info.letterOffsets.keys.toList(), ['A', 'D', 'Z', '#']);

    final titleDesc = await f.data.openWall(query(sort: WallSort.title, sortOrder: WallSortOrder.descending));
    final descIds = (await titleDesc.page(offset: 0, limit: 10)).items.map((c) => c.id).toList();
    expect(descIds, ['z', 'b', 'a', 'n']);
    expect(titleDesc.info.letterOffsets.keys.toList(), ['Z', 'D', 'A', '#']);

    final scoreAsc = await f.data.openWall(query(sort: WallSort.score, sortOrder: WallSortOrder.ascending));
    await scoreAsc.page(offset: 0, limit: 10);
    final ascReq = f.requests.lastWhere((r) => r.queryParameters['SortBy'] == 'CommunityRating,SortName');
    expect(ascReq.queryParameters['SortOrder'], 'Ascending,Ascending');

    final scoreDesc = await f.data.openWall(query(sort: WallSort.score, sortOrder: WallSortOrder.descending));
    await scoreDesc.page(offset: 0, limit: 10);
    final descReq = f.requests.lastWhere((r) => r.queryParameters['SortBy'] == 'CommunityRating,SortName');
    expect(descReq.queryParameters['SortOrder'], 'Descending,Ascending');
  });

  test('setFavorite and setPlayed send standard Emby POST/DELETE routes and invalidate/sync cache', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.hook = (o) async {
      final favMatch = RegExp(r'^/Users/([^/]+)/FavoriteItems/([^/]+)$').firstMatch(o.path);
      if (favMatch != null) {
        final item = f.items.firstWhere((e) => e['Id'] == favMatch.group(2));
        (item['UserData'] as Map)['IsFavorite'] = o.method == 'POST';
        return item['UserData'];
      }
      final playedMatch = RegExp(r'^/Users/([^/]+)/PlayedItems/([^/]+)$').firstMatch(o.path);
      if (playedMatch != null) {
        final item = f.items.firstWhere((e) => e['Id'] == playedMatch.group(2));
        (item['UserData'] as Map)['Played'] = o.method == 'POST';
        return item['UserData'];
      }
      return null;
    };

    // Seed catalog index and open an initial wall snapshot.
    expect((await f.data.search('Inception')).bestMatch?.id, 'b');
    final staleWall = await f.data.openWall(query(watched: WatchFilter.favorite));
    expect(staleWall.info.total, 0);

    await f.data.setFavorite('b', true);
    expect(f.requests.last.method, 'POST');
    expect(f.requests.last.path, '/Users/u1/FavoriteItems/b');

    // Open wall snapshot is invalidated after write; fresh wall sees the updated favorite filter.
    await expectLater(
      staleWall.page(offset: 0, limit: 1),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'wall_changed')),
    );
    final favWall = await f.data.openWall(query(watched: WatchFilter.favorite));
    expect(favWall.info.total, 1);
    final favCards = (await favWall.page(offset: 0, limit: 10)).items;
    expect(favCards.single.id, 'b');
    expect(favCards.single.favorite, isTrue);

    await f.data.setFavorite('b', false);
    expect(f.requests.last.method, 'DELETE');
    expect(f.requests.last.path, '/Users/u1/FavoriteItems/b');
    expect((await f.data.openWall(query(watched: WatchFilter.favorite))).info.total, 0);

    await f.data.setPlayed('b', true);
    expect(f.requests.last.method, 'POST');
    expect(f.requests.last.path, '/Users/u1/PlayedItems/b');
    final playedWall = await f.data.openWall(query(watched: WatchFilter.played));
    expect(playedWall.info.total, 2);
    expect((await playedWall.page(offset: 0, limit: 10)).items.firstWhere((c) => c.id == 'b').played, isTrue);

    await f.data.setPlayed('b', false);
    expect(f.requests.last.method, 'DELETE');
    expect(f.requests.last.path, '/Users/u1/PlayedItems/b');
    expect((await f.data.openWall(query(watched: WatchFilter.played))).info.total, 1);

    // Persisted index UserData reflects the latest state.
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = prefs.getKeys().singleWhere((k) => !k.endsWith('.terms'));
    final saved = jsonDecode(prefs.getString(cacheKey)!) as Map<String, dynamic>;
    final savedB = (saved['rows'] as List).cast<Map>().firstWhere((r) => (r['raw'] as Map)['Id'] == 'b');
    expect(((savedB['raw'] as Map)['UserData'] as Map)['IsFavorite'], isFalse);
    expect(((savedB['raw'] as Map)['UserData'] as Map)['Played'], isFalse);
  });

  test('setFavorite and setPlayed reject invalidated sessions and map HTTP/network errors', () async {
    final f = Fixture();
    addTearDown(f.dispose);

    f.rejectStatus = (o) => o.path.contains('/FavoriteItems/') ? 500 : null;
    await expectLater(
      f.data.setFavorite('b', true),
      throwsA(
        isA<EmbyViewFailure>().having((e) => e.code, 'code', 'server').having((e) => e.retryable, 'retryable', true),
      ),
    );

    f.rejectStatus = (o) => o.path.contains('/PlayedItems/') ? 403 : null;
    await expectLater(
      f.data.setPlayed('b', true),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'forbidden')),
    );

    // 401 revokes session and disposes EmbyMediaData.
    f.rejectStatus = null;
    f.deny = true;
    await expectLater(
      f.data.setFavorite('b', true),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'unauthorized')),
    );
    // Subsequent call after 401 disposal is rejected immediately without HTTP request.
    f.deny = false;
    final countBefore = f.requests.length;
    await expectLater(
      f.data.setPlayed('b', true),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'session_changed')),
    );
    expect(f.requests.length, countBefore);

    // Session switch on a fresh instance rejects before sending HTTP request.
    final f2 = Fixture();
    addTearDown(f2.dispose);
    final boundData = f2.data;
    f2.client.userId = 'u2';
    await expectLater(
      boundData.setFavorite('b', true),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'session_changed')),
    );
    await expectLater(
      boundData.setPlayed('b', false),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'session_changed')),
    );
    expect(f2.requests, isEmpty);
  });

  test('technology facets parse Emby Id/Name shapes and align custom zone & wall queries', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final epDv = {
      'Id': 'e_dv',
      'Name': 'DV Episode',
      'Type': 'Episode',
      'ProductionYear': 2025,
      'CommunityRating': 9,
      'Genres': ['科幻'],
      'GenreItems': [
        {'Id': 'g1', 'Name': '科幻'},
      ],
      'UserData': {'Played': false, 'IsFavorite': false},
    };
    final epHdr = {
      'Id': 'e_hdr',
      'Name': 'HDR Episode',
      'Type': 'Episode',
      'ProductionYear': 2025,
      'CommunityRating': 8.5,
      'Genres': ['科幻'],
      'GenreItems': [
        {'Id': 'g1', 'Name': '科幻'},
      ],
      'UserData': {'Played': false, 'IsFavorite': false},
    };
    final allRows = [...f.items, epDv, epHdr];
    const hdrQuery = 'Hdr10,Hdr10Plus,HyperLogGamma,DolbyVision';
    const itemVideoTypes = {'b': 'DolbyVision', 'a': 'Hdr10', 'z': 'None', 'n': 'None', 'e_dv': 'DolbyVision', 'e_hdr': 'Hdr10'};
    const item4k = {'b', 'a', 'e_dv'};
    const item51 = {'b', 'z', 'e_dv', 'e_hdr'};
    List<Map<String, dynamic>> extendedVideoTypes = [
      {'Name': 'SDR', 'Id': 'None'},
      {'Name': 'HDR 10', 'Id': 'Hdr10'},
      {'Name': 'Dolby Vision', 'Id': 'DolbyVision'},
    ];

    f.hook = (o) async {
      if (o.path == '/ExtendedVideoTypes') {
        return {'Items': extendedVideoTypes, 'TotalRecordCount': extendedVideoTypes.length};
      }
      if (o.path == '/AudioLayouts') {
        return {
          'Items': [
            {'Name': '5.1'},
            {'Name': 'stereo'},
          ],
          'TotalRecordCount': 2,
        };
      }
      if (o.path.endsWith('/Items')) {
        final p = o.queryParameters;
        var rows = allRows.toList();
        if (p['Ids'] != null) {
          final wanted = p['Ids'].toString().split(',').toSet();
          rows = rows.where((e) => wanted.contains(e['Id'])).toList();
        }
        if (p['ParentId'] == 'movies') {
          rows = rows.where((e) => e['Type'] == 'Movie').toList();
        }
        if (p['IncludeItemTypes'] != null) {
          final allowed = p['IncludeItemTypes'].toString().split(',').toSet();
          rows = rows.where((e) => allowed.contains(e['Type'])).toList();
        }
        if (p['Is4K'] == true) {
          rows = rows.where((e) => item4k.contains(e['Id'])).toList();
        }
        if (p['ExtendedVideoTypes'] != null) {
          final allowed = p['ExtendedVideoTypes'].toString().split(',').toSet();
          rows = rows.where((e) => allowed.contains(itemVideoTypes[e['Id']])).toList();
        }
        if (p['AudioLayouts'] == '5.1') {
          rows = rows.where((e) => item51.contains(e['Id'])).toList();
        }
        return {
          'Items': rows.skip(p['StartIndex'] as int? ?? 0).take(p['Limit'] as int? ?? rows.length).toList(),
          'TotalRecordCount': rows.length,
        };
      }
      return null;
    };

    // 1. Custom zone facets expose all 4 tech options with real Emby Id/Name payload and accurate Movie+Episode counts.
    final zoneFacets = await f.data.customZoneFacets();
    expect(zoneFacets.technologies.map((e) => (e.value, e.label, e.count)).toList(), [
      (TechFilter.uhd4k, '4K', 3),
      (TechFilter.dolbyVision, '杜比视界', 2),
      (TechFilter.hdr, 'HDR', 4),
      (TechFilter.surround51, '5.1', 4),
    ]);
    final customEvtReq = f.requests.lastWhere((r) => r.path == '/ExtendedVideoTypes');
    expect(customEvtReq.queryParameters['Recursive'], true);
    expect(customEvtReq.queryParameters['IncludeItemTypes'], 'Movie,Episode');
    expect(
      f.requests.any((r) => r.path.endsWith('/Items') && r.queryParameters['ExtendedVideoTypes'] == 'DolbyVision'),
      true,
    );
    expect(
      f.requests.any((r) => r.path.endsWith('/Items') && r.queryParameters['ExtendedVideoTypes'] == hdrQuery),
      true,
    );

    // 2. Movie library wall facets expose all 4 tech options scoped to Movie + ParentId + Recursive=true.
    f.requests.clear();
    final movieWallFacets = await f.data.wallFacets(query(zone: 'movies'));
    expect(movieWallFacets.technologies.map((e) => (e.value, e.label, e.count)).toList(), [
      (TechFilter.uhd4k, '4K', 2),
      (TechFilter.dolbyVision, '杜比视界', 1),
      (TechFilter.hdr, 'HDR', 2),
      (TechFilter.surround51, '5.1', 2),
    ]);
    final movieEvtReq = f.requests.lastWhere((r) => r.path == '/ExtendedVideoTypes');
    expect(movieEvtReq.queryParameters['ParentId'], 'movies');
    expect(movieEvtReq.queryParameters['Recursive'], true);
    expect(movieEvtReq.queryParameters['IncludeItemTypes'], 'Movie');

    // 3. Custom DolbyVision and HDR zones return matching tile, ZoneData, and WallListing totals & items.
    f.preferences.addAll([
      const ZonePreference(
        id: 'dv',
        name: '杜比视界',
        iconKey: 'spark',
        colorSlot: 1,
        rule: ZoneRule.technology(TechFilter.dolbyVision),
      ),
      const ZonePreference(
        id: 'hdr',
        name: 'HDR',
        iconKey: 'spark',
        colorSlot: 2,
        rule: ZoneRule.technology(TechFilter.hdr),
      ),
    ]);
    final tiles = await f.data.zones();
    expect(tiles.map((t) => (t.id, t.total, t.unit)).toList(), [
      ('dv', 2, '部 / 集'),
      ('hdr', 4, '部 / 集'),
    ]);

    final dvZone = await f.data.zone('dv');
    expect([dvZone.zone.total, dvZone.latest?.total, dvZone.highRated?.total], [2, 2, 2]);
    final dvWall = await f.data.openWall(query(zone: 'dv', sort: WallSort.title));
    expect(dvWall.info.total, 2);
    expect((await dvWall.page(offset: 0, limit: 10)).items.map((c) => c.id).toSet(), {'b', 'e_dv'});

    final hdrZone = await f.data.zone('hdr');
    expect([hdrZone.zone.total, hdrZone.latest?.total, hdrZone.highRated?.total], [4, 4, 4]);
    final hdrWall = await f.data.openWall(query(zone: 'hdr', sort: WallSort.added));
    expect(hdrWall.info.total, 4);
    expect((await hdrWall.page(offset: 0, limit: 10)).items.map((c) => c.id).toSet(), {'b', 'a', 'e_dv', 'e_hdr'});

    // Filtering inside HDR custom zone by DolbyVision narrows to DolbyVision intersection.
    final hdrFilteredDv = await f.data.openWall(query(zone: 'hdr', sort: WallSort.added, tech: TechFilter.dolbyVision));
    expect(hdrFilteredDv.info.total, 2);

    // 4. HLG-only exposes HDR without DolbyVision; SDR-only exposes neither.
    extendedVideoTypes = [
      {'Name': 'SDR', 'Id': 'None'},
      {'Name': 'HLG', 'Id': 'HyperLogGamma'},
    ];
    expect((await f.data.customZoneFacets()).technologies.map((e) => e.value), [
      TechFilter.uhd4k,
      TechFilter.hdr,
      TechFilter.surround51,
    ]);
    extendedVideoTypes = [
      {'Name': 'SDR', 'Id': 'None'},
    ];
    expect((await f.data.customZoneFacets()).technologies.map((e) => e.value), [
      TechFilter.uhd4k,
      TechFilter.surround51,
    ]);

    // 5. Bare string lists remain supported alongside Emby Item maps.
    f.hook = (o) async => switch (o.path) {
      '/ExtendedVideoTypes' => ['DolbyVision'],
      '/AudioLayouts' => ['5.1'],
      _ => null,
    };
    expect((await f.data.customZoneFacets()).technologies.map((e) => e.value), TechFilter.values);
  });

  test('switching server baseUrl on same session keeps EmbyMediaData working with new artwork/preview base URL', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.hook = (o) async => o.path.endsWith('/Items/b') ? f.items.firstWhere((e) => e['Id'] == 'b') : null;

    final before = await f.data.detail('b');
    final beforeImg = before.card.art.poster.layers.first.source.image as CachedNetworkImageProvider;
    expect(beforeImg.url, startsWith('http://example.test/emby/'));

    // Simulate multi-address failover to a backup address on the same server/user session.
    f.client.baseUrl = 'https://backup.ts.net/emby';

    final after = await f.data.detail('b');
    final afterImg = after.card.art.poster.layers.first.source.image as CachedNetworkImageProvider;
    expect(afterImg.url, startsWith('https://backup.ts.net/emby/'));
    expect(after.card.art.poster.layers.first.source.cacheKey, contains('https://backup.ts.net/emby'));

    final home = await f.data.home(seriesSort: ShelfSort.added);
    expect(home.zones, isNotEmpty);

    // Changing userId or accessToken still invalidates the session.
    f.client.accessToken = 'other-token';
    await expectLater(
      f.data.detail('b'),
      throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'session_changed')),
    );
  });

  test('chapters preserve original Emby chapter index before sorting and build authorized thumbnail refs', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.hook = (o) async => o.path.endsWith('/Items/chap1')
        ? {
            'Id': 'chap1',
            'Type': 'Movie',
            'Name': 'Chapters Movie',
            'Chapters': [
              {'StartPositionTicks': 6000000000, 'Name': '第二章', 'ImageTag': 'tag-late'},
              {'StartPositionTicks': 0, 'Name': '序幕', 'ImageTag': 'tag-zero'},
              {'StartPositionTicks': 3000000000, 'Name': '无图章'},
            ],
          }
        : null;

    final marks = await f.data.chapters('chap1');
    expect(marks.map((m) => (m.name, m.index, m.start)).toList(), [
      ('序幕', 1, Duration.zero),
      ('无图章', 2, const Duration(minutes: 5)),
      ('第二章', 0, const Duration(minutes: 10)),
    ]);
    final firstThumb = marks[0].thumbnail!;
    final firstImg = firstThumb.image as CachedNetworkImageProvider;
    expect(firstThumb.id, 'chap1:Chapter:1');
    expect(firstImg.url, 'http://example.test/emby/Items/chap1/Images/Chapter/1?tag=tag-zero&maxWidth=480&UserId=u1');
    expect(firstImg.headers, {'X-Emby-Token': 'fixture-token'});
    expect(marks[1].thumbnail, isNull);
    final thirdImg = marks[2].thumbnail!.image as CachedNetworkImageProvider;
    expect(thirdImg.url, 'http://example.test/emby/Items/chap1/Images/Chapter/0?tag=tag-late&maxWidth=480&UserId=u1');
  });

  test('detail exposes structured genreRefs, studioRefs, externalLinks, and full MediaStreamDetail on detail and versions', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.hook = (o) async => o.path.endsWith('/Items/meta1')
        ? {
            'Id': 'meta1',
            'Type': 'Movie',
            'Name': '沙丘',
            'GenreItems': [
              {'Id': 'g-scifi', 'Name': '科幻'},
              {'Id': 'g-adv', 'Name': '冒险'},
            ],
            'Studios': [
              {'Id': 's-wb', 'Name': 'Warner Bros.'},
              {'Id': 's-leg', 'Name': 'Legendary Pictures'},
            ],
            'ExternalUrls': [
              {'Name': 'IMDb', 'Url': 'https://www.imdb.com/title/tt1160419'},
              {'Name': 'TMDB', 'Url': 'https://www.themoviedb.org/movie/438631'},
            ],
            'MediaSources': [
              {
                'Id': 'ms1',
                'Name': '4K Remux',
                'Path': '/media/Dune.2021.2160p.mkv',
                'Size': 64424509440,
                'Bitrate': 62000000,
                'MediaStreams': [
                  {
                    'Type': 'Video',
                    'Index': 0,
                    'DisplayTitle': '4K HEVC Dolby Vision',
                    'Title': 'Main Video',
                    'Codec': 'hevc',
                    'Profile': 'Main 10',
                    'Level': 153,
                    'Width': 3840,
                    'Height': 2160,
                    'AspectRatio': '16:9',
                    'IsInterlaced': false,
                    'RealFrameRate': 23.976,
                    'BitRate': 58000000,
                    'ColorPrimaries': 'bt2020',
                    'ColorSpace': 'bt2020nc',
                    'ColorTransfer': 'smpte2084',
                    'BitDepth': 10,
                    'PixelFormat': 'yuv420p10le',
                    'RefFrames': 1,
                    'IsDefault': true,
                  },
                  {
                    'Type': 'Audio',
                    'Index': 1,
                    'DisplayTitle': 'English TrueHD 7.1 (默认)',
                    'Title': 'Atmos 7.1',
                    'Language': 'eng',
                    'Codec': 'truehd',
                    'ChannelLayout': '7.1',
                    'Channels': 8,
                    'SampleRate': 48000,
                    'BitRate': 4200000,
                    'IsDefault': true,
                  },
                  {
                    'Type': 'Subtitle',
                    'Index': 2,
                    'DisplayTitle': '简体中文 (SUBRIP)',
                    'Title': '中英双语',
                    'Language': 'chi',
                    'Codec': 'subrip',
                    'IsForced': true,
                    'IsHearingImpaired': true,
                    'IsExternal': true,
                  },
                ],
              },
            ],
          }
        : null;

    final detail = await f.data.detail('meta1');
    final itemReq = f.requests.firstWhere((r) => r.path.endsWith('/Items/meta1'));
    expect(itemReq.queryParameters['Fields'], contains('ExternalUrls'));

    expect(detail.studios, ['Warner Bros.', 'Legendary Pictures']);
    expect(detail.genreRefs.map((e) => (e.id, e.name)), [('g-scifi', '科幻'), ('g-adv', '冒险')]);
    expect(detail.studioRefs.map((e) => (e.id, e.name)), [('s-wb', 'Warner Bros.'), ('s-leg', 'Legendary Pictures')]);
    expect(detail.externalLinks.map((e) => (e.name, e.url)), [
      ('IMDb', 'https://www.imdb.com/title/tt1160419'),
      ('TMDB', 'https://www.themoviedb.org/movie/438631'),
    ]);

    expect(detail.streams, hasLength(3));
    expect(detail.versions.single.streams, hasLength(3));
    final v = detail.streams[0];
    expect(v.type, MediaStreamType.video);
    expect(v.index, 0);
    expect(v.title, '4K HEVC Dolby Vision');
    expect(v.embeddedTitle, 'Main Video');
    expect(v.codec, 'hevc');
    expect(v.profile, 'Main 10');
    expect(v.level, 153);
    expect(v.width, 3840);
    expect(v.height, 2160);
    expect(v.aspectRatio, '16:9');
    expect(v.isInterlaced, isFalse);
    expect(v.frameRate, closeTo(23.976, 0.001));
    expect(v.bitrateBps, 58000000);
    expect(v.colorPrimaries, 'bt2020');
    expect(v.colorSpace, 'bt2020nc');
    expect(v.colorTransfer, 'smpte2084');
    expect(v.bitDepth, 10);
    expect(v.pixelFormat, 'yuv420p10le');
    expect(v.refFrames, 1);
    expect(v.isDefault, isTrue);

    final a = detail.streams[1];
    expect(a.type, MediaStreamType.audio);
    expect(a.channelLayout, '7.1');
    expect(a.channels, 8);
    expect(a.sampleRate, 48000);
    expect(a.bitrateBps, 4200000);

    final s = detail.streams[2];
    expect(s.type, MediaStreamType.subtitle);
    expect(s.embeddedTitle, '中英双语');
    expect(s.isForced, isTrue);
    expect(s.isHearingImpaired, isTrue);
    expect(s.isExternal, isTrue);
  });

  test('GenreWallScope and StudioWallScope query Emby with GenreIds / StudioIds and load facets cleanly', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.items[0]['Studios'] = [{'Id': 'st1', 'Name': 'A24'}];
    f.items[1]['Studios'] = [{'Id': 'st2', 'Name': 'Pixar'}];
    f.items[1]['GenreItems'] = [{'Id': 'g2', 'Name': '动画'}];
    f.hook = (o) async {
      if (o.path == '/Genres') {
        return {
          'Items': [
            {'Id': 'g1', 'Name': '科幻'},
            {'Id': 'g2', 'Name': '动画'},
          ],
        };
      }
      if (o.path.endsWith('/Items') && o.queryParameters['StudioIds'] != null) {
        final studioId = o.queryParameters['StudioIds'];
        var rows = f.items
            .where((e) => records(e['Studios']).any((s) => s['Id'] == studioId))
            .toList();
        if (o.queryParameters['GenreIds'] != null) {
          rows = rows
              .where((e) => records(e['GenreItems']).any((g) => g['Id'] == o.queryParameters['GenreIds']))
              .toList();
        }
        return {'Items': rows, 'TotalRecordCount': rows.length};
      }
      return null;
    };

    final genreQuery = (
      scope: const WallScope.genre('g1', name: '科幻'),
      sort: WallSort.added,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    );
    final genreWall = await f.data.openWall(genreQuery);
    expect(genreWall.info.total, 3);
    expect(f.requests.any((r) => r.queryParameters['GenreIds'] == 'g1'), isTrue);
    final genreFacets = await f.data.wallFacets(genreQuery);
    expect(genreFacets.genres.map((g) => g.value), ['g1']);

    final studioQuery = (
      scope: const WallScope.studio('st1', name: 'A24'),
      sort: WallSort.added,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    );
    final studioWall = await f.data.openWall(studioQuery);
    expect(studioWall.info.total, 1);
    expect((await studioWall.page(offset: 0, limit: 10)).items.map((c) => c.id), ['b']);
    expect(f.requests.any((r) => r.queryParameters['StudioIds'] == 'st1'), isTrue);
    final studioFacets = await f.data.wallFacets(studioQuery);
    expect(studioFacets.genres.map((g) => g.value), ['g1', 'g2']);
  });

  test('home parallelizes independent queries, coalesces zones, skips catalog on BoxSet/title sort, and bounds feature queries', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    var active = 0;
    var peak = 0;
    var viewRequests = 0;
    final boxSetItem = {
      'Id': 'box1',
      'Name': '三部曲合集',
      'Type': 'BoxSet',
      'ImageTags': {'Primary': 'box_p'},
      'BackdropImageTags': ['box_b'],
    };
    f.hook = (o) async {
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      active--;
      if (o.path.endsWith('/Views')) {
        viewRequests++;
        return {
          'Items': [
            {'Id': 'movies', 'Name': '电影', 'CollectionType': 'movies'},
            {'Id': 'series', 'Name': '剧集', 'CollectionType': 'tvshows'},
            {'Id': 'boxes', 'Name': '合集', 'CollectionType': 'boxsets'},
          ],
        };
      }
      if (o.path.endsWith('/Items') && o.queryParameters['ParentId'] == 'boxes') {
        return {'Items': [boxSetItem], 'TotalRecordCount': 1};
      }
      if (o.path.endsWith('/Items') && o.queryParameters['ParentId'] == 'series') {
        return {
          'Items': [
            {
              'Id': 's1',
              'Name': '剧集一',
              'Type': 'Series',
              'CommunityRating': 8.8,
              'ImageTags': {'Primary': 'sp1', 'Thumb': 'st1', 'Logo': 'sl1'},
              'BackdropImageTags': ['sb1'],
            },
          ],
          'TotalRecordCount': 1,
        };
      }
      return null;
    };

    // Concurrent EvShell.zones() + EvHomePage.home(seriesSort: title) must coalesce zones() and run in parallel.
    final (shellZones, home) = await (
      f.data.zones(),
      f.data.home(seriesSort: ShelfSort.title),
    ).wait;

    expect(viewRequests, 1);
    expect(shellZones.length, 3);
    expect(home.zones.length, 3);
    expect(peak, greaterThanOrEqualTo(2));
    expect(home.collections?.items.single.id, 'box1');
    // Must NEVER trigger full _catalog() (which requests Collections or Series,Episode or Limit: 500) during home().
    expect(
      f.requests.any((r) => (r.queryParameters['Limit'] as int? ?? 0) >= 500),
      isFalse,
    );
    expect(
      f.requests.any((r) => r.queryParameters['Fields'].toString().contains('Collections')),
      isFalse,
    );
    // Home shelf queries omit heavy People/Studios/Taglines fields.
    final homeItemRequests = f.requests.where((r) => r.path.endsWith('/Items')).toList();
    expect(
      homeItemRequests.any((r) => r.queryParameters['Fields'].toString().contains('People')),
      isFalse,
    );

    // Artwork uses CachedNetworkImageProvider with sized maxWidth per role.
    final seriesCard = home.series!.items.single;
    final posterImg = seriesCard.art.poster.layers.first.source.image as CachedNetworkImageProvider;
    final thumbImg = seriesCard.art.landscape.layers.first.source.image as CachedNetworkImageProvider;
    final stageImg = seriesCard.art.stage.layers.first.source.image as CachedNetworkImageProvider;
    final logoImg = seriesCard.art.logo!.image as CachedNetworkImageProvider;
    expect(posterImg.url, contains('maxWidth=480'));
    expect(thumbImg.url, contains('maxWidth=640'));
    expect(stageImg.url, contains('maxWidth=1280'));
    expect(logoImg.url, contains('maxWidth=600'));
    expect(posterImg.url, isNot(contains('fixture-token')));
    expect(posterImg.headers?['X-Emby-Token'], 'fixture-token');
  });

  test('EmbyMediaData enforces per-request timeout and converts stalled requests to retryable network failure', () async {
    final completer = Completer<void>();
    final client = EmbyMediaServerClient(
      baseUrl: 'http://example.test/emby',
      deviceInfo: const DeviceInfo(id: 'test', name: 'test', appName: 'test', appVersion: '1'),
      interceptors: [
        InterceptorsWrapper(
          onRequest: (options, handler) {
            options.cancelToken?.whenCancel.then((err) {
              handler.reject(err);
            });
            // Never resolves unless cancelled by request timeout.
            completer.future.then((_) {});
          },
        ),
      ],
    )
      ..userId = 'u1'
      ..accessToken = 'tok';

    final data = EmbyMediaData(
      client: client,
      requestTimeout: const Duration(milliseconds: 50),
    );
    addTearDown(() {
      if (!completer.isCompleted) completer.complete();
      data.dispose();
      client.dispose();
    });

    await expectLater(
      data.zones(),
      throwsA(
        isA<EmbyViewFailure>()
            .having((e) => e.code, 'code', 'network')
            .having((e) => e.retryable, 'retryable', isTrue),
      ),
    );
  });
}
