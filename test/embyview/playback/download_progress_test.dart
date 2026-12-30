import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/playback/phone_local_playback.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';

class _Client extends Mock implements MediaServerClient {}

class _Playback extends Mock implements PlaybackApi {}

class _Items extends Mock implements ItemsApi {}

class _Library extends Mock implements UserLibraryApi {}

void main() {
  const item = {
    'Id': 'film',
    'Type': 'Movie',
    'RunTimeTicks': 1200000000,
    'EmbyViewDownloadMediaSource': 'saved',
  };
  const local = StreamResolutionResult(
    streamUrl: 'file:///film',
    mediaSourceId: 'fallback',
    playMethod: StreamPlayMethod.directPlay,
    isLocalMedia: true,
  );
  const remote = StreamResolutionResult(
    streamUrl: 'remote',
    mediaSourceId: 'remote-source',
    playMethod: StreamPlayMethod.transcode,
    playSessionId: 'session',
  );
  late PhoneOfflineRepository repo;
  late _Client client;
  late _Playback api;
  late PhoneLocalPlayerService service;
  late bool online;
  late List<Map<String, dynamic>> reports;
  late bool fail;
  late int flushes;

  setUp(() async {
    final db = OfflineDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    repo = PhoneOfflineRepository(db, 'server', userId: 'user');
    await repo.upsertItem(
      DownloadedItemsCompanion(
        itemId: const Value('film'),
        serverId: const Value('server'),
        type: const Value('Movie'),
        name: const Value('film'),
        metadataJson: Value(jsonEncode(item)),
        downloadStatus: const Value(2),
      ),
    );
    online = true;
    fail = false;
    flushes = 0;
    client = _Client();
    api = _Playback();
    reports = [];
    when(() => client.playbackApi).thenReturn(api);
    Future<void> capture(Invocation call) async {
      reports.add(call.positionalArguments.single as Map<String, dynamic>);
      if (fail) throw StateError('unreachable');
    }

    when(() => api.reportPlaybackStart(any())).thenAnswer(capture);
    when(() => api.reportPlaybackProgress(any())).thenAnswer(capture);
    when(() => api.reportPlaybackStopped(any())).thenAnswer(capture);
    service = PhoneLocalPlayerService(
      client,
      PhoneLocalPlayback(
        repo,
        isOnline: () => online,
        onStopped: () async {
          flushes++;
        },
      ),
    );
  });

  Future<void> play(StreamResolutionResult source) async {
    await service.onPlaybackStart(item, source, positionTicks: 100);
    await service.onPlaybackProgress(
      item,
      source,
      const Duration(seconds: 22),
      isPaused: true,
      volumeLevel: 50,
    );
    await service.onPlaybackStop(item, source, const Duration(seconds: 18));
  }

  test('联网播放下载片按顺序报告开始、进度、停止，保留下载版本和实际位置', () async {
    await play(local);
    verifyInOrder([
      () => api.reportPlaybackStart(any()),
      () => api.reportPlaybackProgress(any()),
      () => api.reportPlaybackStopped(any()),
    ]);
    expect(reports.map((r) => r['MediaSourceId']), everyElement('saved'));
    expect(reports.first['PlayMethod'], 'DirectPlay');
    final id = reports.first['PlaySessionId'];
    expect(id, matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(reports.map((r) => r['PlaySessionId']), everyElement(id));
    expect(flushes, 1);
    expect(reports[1]['IsPaused'], true);
    expect(reports[1]['VolumeLevel'], 50);
    expect(reports.map((r) => r['PositionTicks']), [100, 220000000, 180000000]);
    expect((await repo.getItem('film'))!.playbackPositionTicks, 180000000);
  });
  test('下载的是另一个版本时，按那个版本的条目上报，本机进度仍记在下载条目上', () async {
    final other = {...item, 'EmbyViewDownloadMediaSource': 'mediasource_full'};
    await service.onPlaybackStart(other, local);
    await service.onPlaybackStop(other, local, const Duration(seconds: 18));
    expect(reports.map((r) => r['ItemId']), ['full', 'full']);
    expect((await repo.getItem('film'))!.playbackPositionTicks, 180000000);
  });
  test('多版本剧集按实际播放的版本上报，直播始终报频道本身', () async {
    const source = StreamResolutionResult(
      streamUrl: 'remote',
      mediaSourceId: 'mediasource_other',
      playMethod: StreamPlayMethod.directPlay,
    );
    await service.onPlaybackStart({'Id': 'wall', 'Type': 'Episode'}, source);
    await service.onPlaybackStart({'Id': 'channel', 'Type': 'TvChannel'}, source);
    expect(reports.map((r) => r['ItemId']), ['other', 'channel']);
  });
  test('同一下载片再次播放时分配新编号，迟到的停止仍对应旧编号', () async {
    const next = StreamResolutionResult(
      streamUrl: 'file:///film',
      mediaSourceId: 'saved',
      playMethod: StreamPlayMethod.directPlay,
      isLocalMedia: true,
    );
    await service.onPlaybackStart(item, local);
    await service.onPlaybackStart(item, next);
    await service.onPlaybackStop(item, local, const Duration(seconds: 8));
    expect(reports[0]['PlaySessionId'], isNot(reports[1]['PlaySessionId']));
    expect(reports[2]['PlaySessionId'], reports[0]['PlaySessionId']);
  });
  test('未保存下载版本时用解析结果，断网后不再上报', () async {
    await service.onPlaybackStart({'Id': 'film'}, local);
    online = false;
    await service.onPlaybackStop(item, local, const Duration(seconds: 2));
    expect(reports.single['MediaSourceId'], 'fallback');
    expect((await repo.getItem('film'))!.progressSynced, false);
  });
  test('离线播放只留待补报记录', () async {
    online = false;
    await play(local);
    verifyZeroInteractions(client);
    expect(
      (await repo.getUnsyncedProgress()).single.playbackPositionTicks,
      180000000,
    );
  });
  test('上报失败不影响播放，也不提前标记为已同步', () async {
    fail = true;
    await play(local);
    expect(reports, hasLength(3));
    expect(flushes, 0);
    expect(
      (await repo.getUnsyncedProgress()).single.playbackPositionTicks,
      180000000,
    );
  });
  test('网络片仍由原服务按转码会话上报，不写下载库', () async {
    online = false;
    await play(remote);
    expect(reports.first['PlayMethod'], 'Transcode');
    expect(
      reports.map((r) => r['MediaSourceId']),
      everyElement('remote-source'),
    );
    expect(reports.map((r) => r['PlaySessionId']), everyElement('session'));
    expect(await repo.getUnsyncedProgress(), isEmpty);
  });
  for (final seconds in [-180, 120, 121]) {
    test('补报时服务器时间相对本机 $seconds 秒，沿用两分钟容差', () async {
      online = false;
      await play(local);
      final row = (await repo.getUnsyncedProgress()).single;
      final items = _Items(), library = _Library();
      when(() => client.itemsApi).thenReturn(items);
      when(() => client.userLibraryApi).thenReturn(library);
      var ticks = 300000000;
      final date = SyncService.phoneRecordedAt(row)!
          .add(Duration(seconds: seconds));
      when(
        () => items.getItem('film', fields: 'UserData,UserDataLastPlayedDate'),
      ).thenAnswer(
        (_) async => {
          'UserData': {
            'PlaybackPositionTicks': ticks,
            'Played': false,
            'LastPlayedDate': date.toIso8601String(),
          },
        },
      );
      when(() => library.updatePlayedPosition('film', positionTicks: 180000000))
          .thenAnswer((_) async {
            ticks = 180000000;
          });
      expect(
        await SyncService.syncPhoneRecordFromServer(repo, client, row),
        true,
      );
      if (seconds > 120) {
        verifyZeroInteractions(library);
      } else {
        verify(
          () => library.updatePlayedPosition('film', positionTicks: 180000000),
        ).called(1);
      }
      final saved = (await repo.getItem('film'))!;
      expect(saved.progressSynced, true);
      expect(
        saved.playbackPositionTicks,
        seconds > 120 ? 300000000 : 180000000,
      );
    });
  }
}
