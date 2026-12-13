// dart format width=120
import 'dart:async';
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

final recording = jsonDecode(File('test/embyview/data/fixtures/zone_rail_recording.json').readAsStringSync()) as Map;
final recordedZones = (recording['zones'] as List).cast<Map>();

class RailFixture {
  RailFixture({DateTime? now}) {
    client =
        EmbyMediaServerClient(
            baseUrl: 'http://example.test',
            deviceInfo: const DeviceInfo(id: 'test', name: 'test', appName: 'test', appVersion: '1'),
            interceptors: [
              InterceptorsWrapper(
                onRequest: (o, h) async {
                  requests.add(o);
                  if (o.path.endsWith('/Views')) {
                    h.resolve(
                      Response(requestOptions: o, data: {'Items': recordedZones.map((z) => z['view']).toList()}),
                    );
                    return;
                  }
                  if (!itemStarted.isCompleted) itemStarted.complete();
                  if (gate != null) await gate!.future;
                  if (failNext) {
                    failNext = false;
                    h.reject(
                      DioException(
                        requestOptions: o,
                        response: Response(requestOptions: o, statusCode: 500),
                      ),
                    );
                    return;
                  }
                  final parent = o.queryParameters['ParentId'];
                  final zone = recordedZones.firstWhere(
                    (z) => z['view']['Id'] == parent,
                    orElse: () => recordedZones.first,
                  );
                  final response = Map<String, dynamic>.from(zone['response'] as Map);
                  if (incomplete) response['TotalRecordCount'] = 1000;
                  h.resolve(Response(requestOptions: o, data: response));
                },
              ),
            ],
          )
          ..userId = 'fixture-user'
          ..accessToken = 'fixture-token';
    data = EmbyMediaData(
      client: client,
      serverId: 'fixture-server',
      now: () => now ?? DateTime.utc(2026, 12, 11),
      zonePreferences: () => preferences,
    );
  }
  late final EmbyMediaServerClient client;
  late final EmbyMediaData data;
  final requests = <RequestOptions>[];
  final preferences = <ZonePreference>[];
  final itemStarted = Completer<void>();
  Completer<void>? gate;
  bool failNext = false, incomplete = false;
  List<RequestOptions> get itemRequests => requests.where((r) => r.path.endsWith('/Items')).toList();
  String id(int index) => recordedZones[index]['view']['Id'] as String;
  void dispose() {
    data.dispose();
    client.dispose();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('recorded movie rows: local counts sort genres and omit absent/zero genres in one request', () async {
    final f = RailFixture();
    addTearDown(f.dispose);
    final rail = await f.data.zoneRail(f.id(0));
    expect(rail.genres.map((g) => g.name), ['动作', '冒险', '惊悚', '科幻']);
    expect(rail.genres.last.id, '596');
    expect(rail.addedLast7Days, 0);
    expect(f.itemRequests, hasLength(1));
    final params = f.itemRequests.single.queryParameters;
    expect(params['Fields'], 'Genres,DateCreated');
    expect(params['EnableImages'], false);
    expect(params['EnableUserData'], false);
    expect(params['IncludeItemTypes'], 'Movie');
    expect(params['Limit'], isNull);
    expect(f.requests.any((r) => r.path == '/Genres'), false);
  });

  test('recorded collections: translated aliases merge IDs and count an item only once per genre', () async {
    final f = RailFixture();
    addTearDown(f.dispose);
    final rail = await f.data.zoneRail(f.id(4));
    expect(rail.genres.take(3).map((g) => g.name), ['动作', '冒险', '惊悚']);
    final action = rail.genres.first;
    final ids = action.id.split(',');
    expect(ids, containsAll(['1229', '246']));
    expect(ids.toSet().length, ids.length);
    expect(f.itemRequests.single.queryParameters['IncludeItemTypes'], 'BoxSet');
    expect(() => rail.genres.clear(), throwsUnsupportedError);
  });

  test('seven-day boundary is inclusive and future dates do not count (recorded timestamps)', () async {
    final dates =
        (recordedZones[0]['response']['Items'] as List).map((r) => DateTime.parse(r['DateCreated'] as String)).toList()
          ..sort();
    final first = dates.first;
    final f = RailFixture(now: first.add(const Duration(days: 7)));
    addTearDown(f.dispose);
    final rail = await f.data.zoneRail(f.id(0));
    expect(rail.addedLast7Days, 3);
    final before = RailFixture(now: first.subtract(const Duration(seconds: 1)));
    addTearDown(before.dispose);
    expect((await before.data.zoneRail(before.id(0))).addedLast7Days, 0);
  });

  test('cache, refresh, simultaneous refresh and bulk calls coalesce by zone', () async {
    final f = RailFixture();
    addTearDown(f.dispose);
    await f.data.zoneRail(f.id(0));
    await f.data.zoneRail(f.id(0));
    expect(f.itemRequests, hasLength(1));
    await Future.wait([f.data.zoneRail(f.id(0), refresh: true), f.data.zoneRail(f.id(0), refresh: true)]);
    expect(f.itemRequests, hasLength(2));
    final batch = await f.data.zoneRails([f.id(0), f.id(1), f.id(1)]);
    expect(batch.keys, [f.id(0), f.id(1)]);
    expect(f.itemRequests, hasLength(3));
    f.data.invalidateBrowseCache();
    await f.data.zoneRail(f.id(0));
    expect(f.itemRequests, hasLength(4));
  });

  test('browse invalidation during a load joins a new revision instead of restoring the old cache', () async {
    final f = RailFixture();
    addTearDown(f.dispose);
    f.gate = Completer<void>();
    final old = f.data.zoneRail(f.id(0));
    await f.itemStarted.future;
    f.data.invalidateBrowseCache();
    final fresh = f.data.zoneRail(f.id(0));
    f.gate!.complete();
    final values = await Future.wait([old, fresh]);
    expect(identical(values[0], values[1]), true);
    expect(f.itemRequests, hasLength(2));
    await f.data.zoneRail(f.id(0));
    expect(f.itemRequests, hasLength(2));
  });

  test('dispose rejects an in-flight rail response instead of publishing another user cache', () async {
    final f = RailFixture();
    addTearDown(f.dispose);
    f.gate = Completer<void>();
    final pending = f.data.zoneRail(f.id(0));
    final checked = expectLater(pending, throwsA(isA<EmbyViewFailure>()));
    await f.itemStarted.future;
    f.data.dispose();
    f.gate!.complete();
    await checked;
  });

  test('custom zones reuse locked genre and technology conditions without facet requests', () async {
    final f = RailFixture();
    addTearDown(f.dispose);
    f.preferences.addAll([
      const ZonePreference(id: 'genre', name: '科幻', iconKey: 'film', colorSlot: 0, rule: ZoneRule.genre('596')),
      const ZonePreference(
        id: 'tech',
        name: '4K',
        iconKey: 'film',
        colorSlot: 0,
        rule: ZoneRule.technology(TechFilter.uhd4k),
      ),
    ]);
    expect((await f.data.zoneRail('genre')).genres.map((g) => g.id), ['596']);
    await f.data.zoneRail('tech');
    expect(f.itemRequests[0].queryParameters['GenreIds'], '596');
    expect(f.itemRequests[1].queryParameters['Is4K'], true);
    expect(f.itemRequests[1].queryParameters['IncludeItemTypes'], 'Movie,Episode');
    expect(f.itemRequests, hasLength(2));
  });

  test('failed/incomplete responses are not cached; disposal and changed identity cannot serve cached rails', () async {
    final f = RailFixture();
    addTearDown(f.dispose);
    f.failNext = true;
    await expectLater(f.data.zoneRail(f.id(0)), throwsA(isA<EmbyViewFailure>()));
    f.incomplete = true;
    await expectLater(f.data.zoneRail(f.id(0)), throwsA(isA<EmbyViewFailure>()));
    f.incomplete = false;
    await f.data.zoneRail(f.id(0));
    expect(f.itemRequests, hasLength(3));
    f.client.userId = 'another-user';
    await expectLater(f.data.zoneRail(f.id(0)), throwsA(isA<EmbyViewFailure>()));
    final other = RailFixture();
    addTearDown(other.dispose);
    await other.data.zoneRail(other.id(0));
    expect(other.itemRequests, hasLength(1));
    other.data.dispose();
    await expectLater(other.data.zoneRail(other.id(0)), throwsA(isA<EmbyViewFailure>()));
  });
}
