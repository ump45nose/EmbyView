import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Recorded sfw identity, UserData and the episode media-source runtime.
// Season aliases, series duration and the six-minute case are synthetic inputs.
class Fixture {
  final recorded = jsonDecode(
    File('test/embyview/data/fixtures/a30_progress.json').readAsStringSync(),
  ) as Map;
  late Map<String, dynamic> next = Map.from(recorded['nextUp'] as Map);
  final requests = <RequestOptions>[];
  bool completed = false;
  bool runtimeAvailable = false, rowRuntime = false, wrongRuntimeItem = false;
  bool itemRuntimeAbsent = false;
  int runtimeReads = 0;
  Map<String, dynamic>? metadataOverride;
  bool nextUpFails = false;
  bool sameSeries = false;
  bool sameSeasonIds = false;
  bool omitPlayedFlags = false;
  int? seasonUnplayed;
  late final client =
      EmbyMediaServerClient(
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
                requests.add(o);
                if (nextUpFails && o.path.endsWith('/NextUp')) {
                  h.reject(
                    DioException(
                      requestOptions: o,
                      response: Response(requestOptions: o, statusCode: 503),
                    ),
                  );
                  return;
                }
                final seasons = [
                  for (final s in (recorded['seasons'] as List).cast<Map>())
                    {...s, if (sameSeries) 'SeriesId': '68224'},
                ];
                final rows = [
                  {
                    ...Map<String, dynamic>.from(
                      recorded['firstEpisode'] as Map,
                    ),
                    'SeasonId': sameSeasonIds ? '60430' : 'alias-s1',
                    if (completed)
                      'UserData': {'Played': true, 'PlaybackPositionTicks': 0},
                  },
                  {
                    ...Map<String, dynamic>.from(
                      recorded['nextUpEpisode'] as Map,
                    ),
                    'SeasonId': sameSeasonIds ? '60435' : 'alias-s2',
                    if (rowRuntime)
                      'MediaSources': [
                        {'Id': 'mediasource_69162', 'ItemId': '69162'},
                      ],
                    if (rowRuntime)
                      'RunTimeTicks':
                          (recorded['episodePlaybackInfo']
                              as Map)['MediaSources'][0]['RunTimeTicks'],
                    if (completed)
                      'UserData': {'Played': true, 'PlaybackPositionTicks': 0},
                  },
                ];
                if (omitPlayedFlags) {
                  for (final row in rows) {
                    (row['UserData'] as Map).remove('Played');
                  }
                }
                dynamic result = {'Items': [], 'TotalRecordCount': 0};
                if (o.path.endsWith('/NextUp') || o.path.endsWith('/Resume')) {
                  result = {
                    'Items': completed ? [] : [next],
                    'TotalRecordCount': 1,
                  };
                } else if (o.path.endsWith('/Seasons')) {
                  result = {
                    'Items': [
                      for (final s in seasons)
                        {
                          ...s,
                          'UserData': {
                            'UnplayedItemCount':
                                seasonUnplayed ?? (completed ? 0 : 1),
                          },
                        },
                    ],
                  };
                } else if (o.path.endsWith('/Episodes')) {
                  final id = o.queryParameters['SeasonId'];
                  result = {
                    'Items': id == null
                        ? rows
                        : rows
                              .where(
                                (r) =>
                                    r['ParentIndexNumber'] ==
                                    seasons.firstWhere(
                                      (s) => s['Id'] == id,
                                    )['IndexNumber'],
                              )
                              .toList(),
                  };
                } else if (o.path.endsWith('/Items') &&
                    o.queryParameters['Ids'] != null) {
                  result = {
                    'Items': [
                      {'Id': '68224', 'Name': '权力的游戏', 'Type': 'Series'},
                    ],
                  };
                } else if (o.path.endsWith('/Items/69162')) {
                  result = {...rows.last};
                  if (itemRuntimeAbsent) (result as Map).remove('RunTimeTicks');
                } else if (o.path.endsWith('/Items/60069')) {
                  result = {
                    'Id': '60069',
                    'Name': '权力的游戏',
                    'Type': 'Series',
                    'RunTimeTicks': 72000000000,
                  };
                }
                h.resolve(
                  Response(
                    requestOptions: o,
                    data: jsonDecode(jsonEncode(result)),
                  ),
                );
              },
            ),
          ],
        )
        ..userId = 'test-user'
        ..accessToken = 'test-token';
  late final data = EmbyMediaData(
    client: client,
    playbackMetadata: (id, sourceId) async {
      runtimeReads++;
      if (metadataOverride != null) return metadataOverride!;
      if (!runtimeAvailable) return {'MediaSources': []};
      return {
        'MediaSources': [
          for (final source
              in (recorded['episodePlaybackInfo'] as Map)['MediaSources'])
            {
              ...Map<String, dynamic>.from(source as Map),
              if (wrongRuntimeItem) 'ItemId': 'other-episode',
            },
        ],
      };
    },
  );
  void dispose() {
    data.dispose();
    client.dispose();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'recorded NextUp is an episode; detail and its season card agree',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      final detail = await f.data.detail('60069');
      final episodes = await f.data.episodes('60069', '60435');
      final card = episodes.episodes.single;
      expect(detail.resume!.card.kind, MediaKind.episode);
      expect(detail.resume!.card.id, '69162');
      expect(detail.resume!.target.itemId, card.card.id);
      expect(detail.resume!.position, card.resumePosition);
      expect(resumeCaption(detail.resume), 'S2 E1');
      expect(card.resumePosition, const Duration(milliseconds: 93200));
      expect(detail.resume!.card.seasonNumber, 2);
    },
  );
  test('recorded runtime comes from the same episode, shared by resume and episode card', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.runtimeAvailable = true;
    f.next = {
      ...f.next,
      'MediaSources': [
        {'Id': 'mediasource_69162', 'ItemId': '69162'},
      ],
    };
    final detail = await f.data.detail('60069');
    final episodes = await f.data.episodes('60069', '60435');
    final expected = const Duration(microseconds: 3164224000);
    expect(detail.resume!.duration, expected);
    expect(detail.resume!.card.duration, expected);
    expect(episodes.episodes.single.card.duration, expected);
    expect(detail.card.duration, const Duration(hours: 2));
    expect(detail.resume!.position, episodes.episodes.single.resumePosition);
    expect(resumeCaption(detail.resume), 'S2 E1 · 剩 52 分钟');
    expect(f.runtimeReads, 1);
  });
  test(
    'same-Id episode metadata supplies both sides of a sparse NextUp row',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      f.rowRuntime = true;
      f.next = {...f.next}..remove('MediaSources');
      final detail = await f.data.detail('60069');
      final episodes = await f.data.episodes('60069', '60435');
      expect(
        episodes.episodes.single.card.duration,
        const Duration(microseconds: 3164224000),
      );
      expect(detail.resume!.duration, episodes.episodes.single.card.duration);
      expect(f.runtimeReads, 0);
    },
  );
  test('episode-list-only runtime is also used by detail', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.rowRuntime = true;
    f.itemRuntimeAbsent = true;
    final detail = await f.data.detail('60069');
    final row = (await f.data.episodes('60069', '60435')).episodes.single;
    expect(detail.resume!.duration, const Duration(microseconds: 3164224000));
    expect(row.card.duration, detail.resume!.duration);
  });
  test('a valid canonical NextUp runtime stays identical in detail and episode list', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.rowRuntime = true;
    f.next = {...f.next, 'RunTimeTicks': 32000000000};
    expect(
      (await f.data.detail('60069')).resume!.duration,
      const Duration(seconds: 3200),
    );
    expect(
      (await f.data.episodes('60069', '60435')).episodes.single.card.duration,
      const Duration(seconds: 3200),
    );
  });
  test(
    'malformed optional runtime metadata leaves the episode usable',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      f.metadataOverride = {
        'MediaSources': [
          {'Id': 'mediasource_69162', 'ItemId': '69162', 'RunTimeTicks': []},
        ],
      };
      expect((await f.data.detail('60069')).resume!.duration, isNull);
      expect(
        (await f.data.episodes(
          '60069',
          '60435',
        )).episodes.single.resumePosition,
        const Duration(milliseconds: 93200),
      );
    },
  );
  test(
    'same episode with a different selected source cannot borrow list runtime',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      f.rowRuntime = true;
      f.next = {
        ...f.next,
        'MediaSources': [
          {'Id': 'source-B', 'ItemId': '69162'},
        ],
      };
      final detail = await f.data.detail('60069');
      final rows = await f.data.episodes('60069', '60435');
      expect(detail.resume!.duration, isNull);
      expect(rows.episodes.single.card.duration, isNull);
    },
  );
  test('different episode versions and mismatched playback sources cannot donate runtime', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.rowRuntime = true;
    f.next = {...f.next, 'Id': 'other-version'};
    expect(
      (await f.data.episodes('60069', '60435')).episodes.single.card.duration,
      isNull,
    );
    f.next = {
      ...f.next,
      'MediaSources': [
        {'Id': 'mediasource_69162', 'ItemId': 'other-version'},
      ],
    };
    f.runtimeAvailable = true;
    f.wrongRuntimeItem = true;
    expect((await f.data.detail('60069')).resume!.duration, isNull);
  });
  test('grouped versions use the complete NextUp identity and its six-minute progress', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.next = {
      ...f.next,
      'Id': 'nextup-version',
      'UserData': {'PlaybackPositionTicks': 3600000000, 'Played': false},
      'RunTimeTicks': 37200000000,
    };
    final episodes = await f.data.episodes('60069', '60435');
    final detail = await f.data.detail('60069');
    expect(episodes.episodes.single.card.id, 'nextup-version');
    expect(episodes.episodes.single.resumePosition, const Duration(minutes: 6));
    expect(episodes.episodes.single.card.id, detail.resume!.target.itemId);
    expect(episodes.episodes.single.resumePosition, detail.resume!.position);
    expect(resumeCaption(detail.resume), 'S2 E1 · 剩 56 分钟');
    final first = await f.data.episodes('60069', '60430');
    expect(first.episodes.single.card.id, '69152');
    expect(first.episodes.single.resumePosition, Duration.zero);
  });
  test(
    'all season counts use one all-episodes request despite aliased season IDs',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      final seasons = await f.data.seasons('60069');
      expect(seasons.map((s) => s.total), [1, 1]);
      expect(seasons.map((s) => s.playedCount), [0, 0]);
      expect(f.requests.where((r) => r.path.endsWith('/Episodes')).length, 1);
      expect(f.requests.where((r) => r.path.endsWith('/NextUp')).length, 1);
      f.completed = true;
      final finished = await f.data.seasons('60069');
      expect(finished.map((s) => s.playedCount), [1, 1]);
      expect(finished.every((s) => seasonWatchProgress(s).allWatched), isTrue);
    },
  );
  test(
    'zero-progress episode survives detail and home; movie stays empty',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      f.next = {
        ...f.next,
        'UserData': {'PlaybackPositionTicks': 0, 'Played': false},
      };
      final detail = await f.data.detail('60069');
      final home = await f.data.continueWatching();
      expect(resumeCaption(detail.resume), 'S2 E1');
      expect(resumeCaption(home.items.single), 'S2 E1');
      expect(home.items.single.episode!.id, detail.resume!.card.id);
      expect(home.items.single.card.id, '68224');
      expect(home.items.single.card.kind, MediaKind.series);
      expect(home.items.single.card.title, '权力的游戏');
      expect(hasResumeProgress(home.items.single), isFalse);
      expect(hasResumeProgress(detail.resume), isFalse);
      expect(home.items.single.episode!.seriesName, '权力的游戏');
    },
  );
  test('different versions do not mix season watched counts with episode totals', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    // Season endpoint reports no unplayed items; episode endpoint is unplayed.
    f.completed = false;
    f.seasonUnplayed = 0;
    final seasons = await f.data.seasons('60069');
    final loaded = await f.data.episodes('60069', '60435');
    expect(seasons[1].playedCount, loaded.playedCount);
    expect(seasons[1].playedCount, 0);
    f.sameSeries = true;
    expect((await f.data.seasons('60069'))[1].playedCount, 0);
    expect((await f.data.episodes('60069', '60435')).playedCount, 0);
    f.sameSeasonIds = true;
    f.next = {
      ...f.next,
      'SeriesId': '68224',
      'SeasonId': '60435',
      'UserData': {'PlaybackPositionTicks': 0},
    };
    f.omitPlayedFlags = true;
    expect((await f.data.seasons('60069'))[1].playedCount, 1);
    expect((await f.data.episodes('60069', '60430')).playedCount, 1);
    f.completed = true;
    expect(
      (await f.data.seasons('60069')).every((s) => s.playedCount == s.total),
      isTrue,
    );
  });
  test('NextUp outage preserves a readable season', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.nextUpFails = true;
    final episodes = await f.data.episodes('60069', '60430');
    expect(episodes.episodes.single.card.id, '69152');
  });
}
