import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'media_data_test.dart' show Fixture;

class _LegacyData extends Fake implements EmbyViewData {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final fixtures = (jsonDecode(
    File('test/embyview/data/fixtures/adjacent_episodes.json')
        .readAsStringSync(),
  ) as Map).cast<String, dynamic>();

  for (final entry in fixtures.entries) {
    test(
      'recorded ${entry.key}: cold three reads, warm two reads, cache/coalescing zero extras',
      () async {
        final f = Fixture();
        addTearDown(f.dispose);
        final fixture = entry.value as Map;
        final current = fixture['current'] as Map;
        final id = current['Id'] as String;
        f.hook = (r) async {
          if (r.path.endsWith('/Items/$id')) return current;
          if (r.path.endsWith('/Episodes')) {
            expect(r.queryParameters['StartItemId'], id);
            expect(r.queryParameters['Limit'], 2);
            expect(
              r.queryParameters['SortBy'],
              'ParentIndexNumber,IndexNumber',
            );
            expect(r.queryParameters.containsKey('AdjacentTo'), isFalse);
            return {
              'Items':
                  fixture[r.queryParameters['SortOrder'] == 'Descending'
                      ? 'backward'
                      : 'forward'],
            };
          }
          return null;
        };
        // Consume through the public facade type: the additive capability must
        // dispatch to the real source rather than silently return a null next.
        final EmbyViewData data = f.data;
        final results = await Future.wait([
          data.adjacentEpisodes(id),
          data.adjacentEpisodes(id),
        ]);
        expect(f.requests, hasLength(3));
        for (final result in results) {
          expect(result.current.id, id);
          expect(result.previous?.id, fixture['expectedPreviousId']);
          expect(result.next?.id, fixture['expectedNextId']);
        }
        expect(await data.adjacentEpisodes(id), same(results.first));
        expect(f.requests, hasLength(3));
      },
    );
  }

  test('already loaded episode context skips the item request', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final fixture = fixtures['ordinary'] as Map;
    final current = fixture['current'] as Map;
    final id = current['Id'] as String;
    f.hook = (r) async {
      if (r.path.endsWith('/Items/$id')) return current;
      if (r.path.endsWith('/Episodes')) {
        return {
          'Items':
              fixture[r.queryParameters['SortOrder'] == 'Descending'
                  ? 'backward'
                  : 'forward'],
        };
      }
      return null;
    };
    await f.data.quality(id);
    f.requests.clear();
    await f.data.adjacentEpisodes(id);
    expect(f.requests, hasLength(2));
  });

  test('synthetic S0 neighbours preserve server order and do not guess numbered episodes', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    const current = {
      'Id': 'sp',
      'Name': '特别篇',
      'Type': 'Episode',
      'SeriesId': 's',
      'ParentIndexNumber': 0,
      'IndexNumber': 1,
    };
    const next = {
      'Id': 's1e1',
      'Name': '第一集',
      'Type': 'Episode',
      'SeriesId': 's',
      'ParentIndexNumber': 1,
      'IndexNumber': 1,
    };
    f.hook = (r) async {
      if (r.path.endsWith('/Items/sp')) return current;
      if (r.path.endsWith('/Episodes')) {
        return {
          'Items': r.queryParameters['SortOrder'] == 'Descending'
              ? [current]
              : [current, next],
        };
      }
      return null;
    };
    final adjacent = await f.data.adjacentEpisodes('sp');
    expect(adjacent.current.seasonNumber, 0);
    expect(adjacent.previous, isNull);
    expect(adjacent.next?.id, 's1e1');
  });

  test('failed/mismatched requests are evicted and can retry; unknown is not known last', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final fixture = fixtures['ordinary'] as Map;
    final current = fixture['current'] as Map;
    final id = current['Id'] as String;
    var invalid = true;
    f.hook = (r) async {
      if (r.path.endsWith('/Items/$id')) return current;
      if (r.path.endsWith('/Episodes')) {
        return {
          'Items': invalid
              ? []
              : fixture[r.queryParameters['SortOrder'] == 'Descending'
                    ? 'backward'
                    : 'forward'],
        };
      }
      return null;
    };
    await expectLater(
      f.data.adjacentEpisodes(id),
      throwsA(isA<EmbyViewFailure>()),
    );
    invalid = false;
    final value = await f.data.adjacentEpisodes(id);
    expect(value.next?.id, fixture['expectedNextId']);
    expect(f.requests, hasLength(5));
  });

  test(
    'cached results cannot cross account, token, server or disposal boundaries',
    () async {
      for (final mutation in ['user', 'token', 'server', 'dispose']) {
        final f = Fixture();
        var activeServer = 'server-a';
        final data = EmbyMediaData(
          client: f.client,
          serverId: 'server-a',
          activeServerId: () => activeServer,
        );
        final current = fixtures['last']['current'] as Map;
        final id = current['Id'] as String;
        f.hook = (r) async {
          if (r.path.endsWith('/Items/$id')) return current;
          if (r.path.endsWith('/Episodes')) {
            return {
              'Items':
                  fixtures['last'][r.queryParameters['SortOrder'] ==
                          'Descending'
                      ? 'backward'
                      : 'forward'],
            };
          }
          return null;
        };
        await data.adjacentEpisodes(id);
        switch (mutation) {
          case 'user':
            f.client.userId = 'another';
          case 'token':
            f.client.accessToken = 'another-token';
          case 'server':
            activeServer = 'server-b';
          case 'dispose':
            data.dispose();
        }
        await expectLater(
          data.adjacentEpisodes(id),
          throwsA(isA<EmbyViewFailure>()),
        );
        data.dispose();
        f.dispose();
      }
    },
  );

  test('late HTTP results are discarded after a user switch', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final fixture = fixtures['ordinary'] as Map;
    final current = fixture['current'] as Map;
    final id = current['Id'] as String;
    final entered = Completer<void>(), release = Completer<void>();
    f.hook = (r) async {
      if (r.path.endsWith('/Items/$id')) return current;
      if (r.path.endsWith('/Episodes')) {
        if (!entered.isCompleted) entered.complete();
        await release.future;
        return {
          'Items':
              fixture[r.queryParameters['SortOrder'] == 'Descending'
                  ? 'backward'
                  : 'forward'],
        };
      }
      return null;
    };
    final result = f.data.adjacentEpisodes(id);
    final assertion = expectLater(result, throwsA(isA<EmbyViewFailure>()));
    await entered.future;
    f.client.userId = 'another';
    release.complete();
    await assertion;
  });

  test('legacy facades fail explicitly without changing every existing test double', () async {
    await expectLater(
      _LegacyData().adjacentEpisodes('e'),
      throwsUnsupportedError,
    );
  });
}
