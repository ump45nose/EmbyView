// dart format width=120
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

final recorded =
    jsonDecode(File('test/embyview/data/fixtures/favorites_wall_recording.json').readAsStringSync()) as Map;
final recordedZones =
    (jsonDecode(File('test/embyview/data/fixtures/zone_rail_recording.json').readAsStringSync())['zones'] as List)
        .cast<Map>();
WallQuery favorites({
  WallSort sort = WallSort.added,
  WatchFilter watched = WatchFilter.all,
  String? genre,
  YearRange? years,
  TechFilter? technology,
}) => (
  scope: const WallScope.favorites(),
  sort: sort,
  sortOrder: null,
  watched: watched,
  genreId: genre,
  years: years,
  technology: technology,
);

class FavoritesFixture {
  FavoritesFixture() {
    client =
        EmbyMediaServerClient(
            baseUrl: 'http://example.test',
            deviceInfo: const DeviceInfo(id: 'test', name: 'test', appName: 'test', appVersion: '1'),
            interceptors: [
              InterceptorsWrapper(
                onRequest: (o, h) {
                  requests.add(o);
                  dynamic response = recorded['emptyResponse'];
                  if (o.path.endsWith('/Views')) {
                    response = {'Items': recordedZones.map((z) => z['view']).toList()};
                  } else if (o.path == '/Genres') {
                    response = {'Items': recordedZones.first['response']['Items'][0]['GenreItems']};
                  } else if (o.path == '/ExtendedVideoTypes' || o.path == '/AudioLayouts') {
                    response = {'Items': []};
                  }
                  h.resolve(Response(requestOptions: o, data: jsonDecode(jsonEncode(response))));
                },
              ),
            ],
          )
          ..userId = 'fixture-user'
          ..accessToken = 'fixture-token';
    data = EmbyMediaData(client: client, serverId: 'fixture-server');
  }
  final requests = <RequestOptions>[];
  late final EmbyMediaServerClient client;
  late final EmbyMediaData data;
  List<RequestOptions> get items => requests.where((r) => r.path.endsWith('/Items')).toList();
  void dispose() {
    data.dispose();
    client.dispose();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'favorites scope locks current-user favorites across libraries, recurses, and never includes episodes',
    () async {
      final f = FavoritesFixture();
      addTearDown(f.dispose);
      final listing = await f.data.openWall(
        favorites(
          watched: WatchFilter.unplayed,
          genre: '596',
          years: const YearRange(from: 2020),
          technology: TechFilter.uhd4k,
        ),
      );
      await listing.page(offset: 0, limit: 20);
      expect(f.items, isNotEmpty);
      for (final request in f.items) {
        final p = request.queryParameters;
        expect(request.path, '/Users/fixture-user/Items');
        expect(p['IsFavorite'], true);
        expect(p['Recursive'], true);
        expect(p['ParentId'], isNull);
        expect(p['IncludeItemTypes'], 'Movie,Series,BoxSet');
        expect(p['IsPlayed'], false);
        expect(p['GenreIds'], '596');
        expect(p['Is4K'], true);
      }
      expect(f.items.last.queryParameters['Years'], '0');
      expect(f.items.last.queryParameters['SortBy'], 'DateCreated,SortName');
    },
  );

  test('recorded empty favorites page has no next page and uses normal session cache/invalidation', () async {
    final f = FavoritesFixture();
    addTearDown(f.dispose);
    final listing = await f.data.openWall(favorites());
    final count = f.items.length;
    final page = await listing.page(offset: 0, limit: 20);
    expect(page.items, isEmpty);
    expect(page.total, 0);
    expect(page.nextOffset, isNull);
    expect(identical(await f.data.openWall(favorites()), listing), true);
    expect(f.items, hasLength(count));
    f.data.invalidateBrowseCache();
    await expectLater(listing.page(offset: 0, limit: 20), throwsA(isA<EmbyViewFailure>()));
    await f.data.openWall(favorites());
    expect(f.items.length, greaterThan(count));
    f.client.userId = 'other-user';
    await expectLater(f.data.openWall(favorites()), throwsA(isA<EmbyViewFailure>()));
  });

  test('favorites facets keep favorite constraint for all watched, genre, year and technology counts', () async {
    final f = FavoritesFixture();
    addTearDown(f.dispose);
    final facets = await f.data.wallFacets(favorites());
    expect(facets.sorts.map((s) => s.value), WallSort.values);
    expect(facets.watched.map((s) => s.value), WatchFilter.values);
    expect(facets.genres.every((g) => g.count == 0), true);
    expect(facets.years, isEmpty);
    for (final request in f.items) {
      expect(request.queryParameters['IsFavorite'], true);
      expect(request.queryParameters['IncludeItemTypes'], isNot(contains('Episode')));
    }
    expect(f.items.any((r) => r.queryParameters['IsPlayed'] == true), true);
    expect(f.items.any((r) => r.queryParameters['IsPlayed'] == false), true);
    final requests = f.requests.length;
    await f.data.wallFacets(favorites());
    expect(f.requests, hasLength(requests));
  });
}
