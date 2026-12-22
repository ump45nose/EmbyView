import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/services/pending_rating_store.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/playback/phone_local_playback.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';

class _Client extends Mock implements MediaServerClient {}

class _Repo extends Mock implements PhoneOfflineRepository {}

class _Ratings extends Mock implements PendingRatingStore {}

class _Items extends Mock implements ItemsApi {}

class _Library extends Mock implements UserLibraryApi {}

class _Playback extends Mock implements PlaybackApi {}

const _secret = 'https://private.example/SecretFilm?token=BadToken';
const _row = DownloadedItem(
  itemId: '42',
  serverId: 's',
  name: 'SecretFilm',
  type: 'Movie',
  metadataJson: '{"EmbyViewOfflineRecordedAt":"2026-01-01T00:00:00Z","Name":"SecretFilm"}',
  downloadStatus: 2,
  jobGeneration: 0,
  phoneProgressMigrated: true,
  downloadProgress: 1,
  fileSizeBytes: 1,
  playbackPositionTicks: 100,
  progressSynced: false,
  qualityPreset: '',
  downloadSource: 'manual',
);

DioException _http(int code) {
  final request = RequestOptions(path: _secret, data: 'privateBody');
  return DioException.badResponse(
    statusCode: code,
    requestOptions: request,
    response: Response(requestOptions: request, statusCode: code),
  );
}

class _Fixture {
  final client = _Client();
  final repo = _Repo();
  final items = _Items();
  final library = _Library();
  final pending = {'42': _row};
  final events = <Map<String, Object?>>[];
  late final sync = SyncService(
    repo,
    _Ratings(),
    progressLog: (name, fields) {
      events.add({'event': name, ...fields});
    },
  );
  int reads = 0, writes = 0;
  Object? readError, writeError;
  int? committed;
  bool reject = false;
  Map<String, dynamic>? data = {
    'Played': false,
    'PlaybackPositionTicks': 100,
    'LastPlayedDate': '2026-01-01T00:00:20Z',
  };

  _Fixture() {
    when(() => client.itemsApi).thenReturn(items);
    when(() => client.baseUrl).thenReturn(_secret);
    when(() => client.userLibraryApi).thenReturn(library);
    when(() => repo.userId).thenReturn('SecretUser');
    when(() => repo.getUnsyncedProgress())
        .thenAnswer((_) async => pending.values.toList());
    when(() => repo.getItem(any()))
        .thenAnswer((i) async => pending[i.positionalArguments.first]);
    when(() => items.getItem(any(), fields: any(named: 'fields')))
        .thenAnswer((i) async {
          reads++;
          if (i.positionalArguments.first == '43') throw _http(401);
          if (readError != null) throw readError!;
          return {'UserData': data};
        });
    when(
      () => library.updatePlayedPosition(
        any(),
        positionTicks: any(named: 'positionTicks'),
      ),
    ).thenAnswer((_) async {
      writes++;
      if (writeError != null) throw writeError!;
    });
    when(() => repo.commitPhoneProgress(any(), any(), any()))
        .thenAnswer((i) async {
          if (reject) return false;
          committed = i.positionalArguments[1] as int;
          pending.remove('42');
          return true;
        });
    SyncService.openPhoneWrites(client, repository: repo);
  }

  void run(FakeAsync clock) {
    unawaited(sync.syncPlaybackProgress(client, serverId: 's'));
    clock.flushMicrotasks();
  }
}

void main() {
  setUpAll(() => registerFallbackValue(_row));

  test('实际导出的诊断包可定位回读差异，不含请求和异常原文', () async {
    final dir = await Directory.current.createTemp('progress-export-');
    addTearDown(() => dir.delete(recursive: true));
    final log = EvDiagnosticsLog(directoryLoader: () async => dir);
    final f = _Fixture()..readError = _http(401);
    final sync = SyncService(
      f.repo,
      _Ratings(),
      progressLog: (event, fields) =>
          log.record('sync', event, details: fields),
    );
    await sync.syncPhoneProgress(f.client, serverId: 's');
    f.readError = null;
    f.data!['PlaybackPositionTicks'] = 99;
    await sync.syncPhoneProgress(f.client, serverId: 's');
    final file = File('${dir.path}/bundle.txt');
    await EvDiagnosticsExporter(
      diagnosticsLog: log,
      recentInMemoryEntriesLoader: () => [],
    ).exportSanitizedBundle(destinationPath: file.path);
    final text = await file.readAsString();
    expect(text, contains('[sync] progress_failed'));
    expect(text, contains('error=http_401'));
    expect(text, contains('itemId=42'));
    expect(text, contains('stage=mismatch'));
    expect(
      text,
      contains(
        'localTicks=100 serverTicks=99 localPlayed=false serverPlayed=false',
      ),
    );
    expect(text, contains('deltaSeconds=20'));
    expect(text, contains('pending=1 synced=0 failed=1'));
    expect(text, isNot(matches(RegExp('https|private|Secret|token|BadToken'))));
  });

  for (final legacy in [true, false]) {
    for (final stage in [
      'read',
      'missing_user_data',
      if (!legacy) 'invalid_server_time',
      'write',
      'readback',
      'mismatch',
      'commit_rejected',
    ]) {
      test(
        '每次失败只记一次且脱敏 legacy=$legacy $stage',
        () => fakeAsync((clock) {
          final f = _Fixture();
          if (legacy) f.pending['42'] = _row.copyWith(metadataJson: '{}');
          switch (stage) {
            case 'read':
              f.readError = StateError(_secret);
            case 'missing_user_data':
              f.data = null;
            case 'invalid_server_time':
              f.data!['LastPlayedDate'] = _secret;
            case 'write':
              f.writeError = _http(404);
            case 'readback':
              when(
                () => f.library.updatePlayedPosition('42', positionTicks: 100),
              ).thenAnswer((_) async {
                f.readError = TimeoutException(_secret);
              });
            case 'mismatch':
              f.data!['PlaybackPositionTicks'] = 99;
            case 'commit_rejected':
              f.reject = true;
          }
          f.run(clock);
          final failure = f.events
              .where((e) => e['event'] == 'progress_failed')
              .single;
          expect(failure['stage'], stage);
          expect(failure['itemId'], '42');
          expect(failure['rule'], legacy ? 'legacy' : 'timestamp');
          if (stage == 'read') expect(failure['error'], 'StateError');
          if (stage == 'write') expect(failure['error'], 'http_404');
          if (stage == 'readback') expect(failure['error'], 'timeout');
          if (stage == 'mismatch') {
            expect(failure['localTicks'], 100);
            expect(failure['serverTicks'], 99);
            expect(failure['localPlayed'], false);
            expect(failure['serverPlayed'], false);
            if (!legacy) expect(failure['deltaSeconds'], 20);
          }
          expect(f.events.last, containsPair('event', 'progress_round'));
          expect(f.events.last, containsPair('source', 'client_ready'));
          expect(f.events.last, containsPair('pending', 1));
          expect(f.events.last, containsPair('failed', 1));
          expect(f.events.last, containsPair('synced', 0));
          expect(
            jsonEncode(f.events),
            isNot(matches(RegExp('https|private|Secret|token|BadToken'))),
          );
          expect(f.pending, isNotEmpty);
          expect(clock.nonPeriodicTimerCount, stage == 'readback' ? 1 : 0);
        }),
      );
    }
  }

  test(
    '两次超时后写入成功，空轮静默',
    () => fakeAsync((clock) {
      final f = _Fixture()..readError = TimeoutException(_secret);
      f.run(clock);
      clock.elapse(const Duration(seconds: 4));
      expect(f.reads, 1);
      clock.elapse(const Duration(seconds: 1));
      expect(f.reads, 2);
      f.readError = null;
      clock.elapse(const Duration(seconds: 29));
      expect(f.writes, 0);
      clock.elapse(const Duration(seconds: 1));
      expect(f.pending, isEmpty);
      expect(f.writes, 1);
      expect(clock.nonPeriodicTimerCount, 0);
      expect(f.events.last['source'], 'retry');
      expect(f.events.last['synced'], 1);
      expect(
        f.events.where((e) => e['event'] == 'progress_synced').single['result'],
        'written',
      );
      final before = f.events.length;
      f.run(clock);
      expect(f.events, hasLength(before));
    }),
  );

  for (final code in [401, 403, 404, 408, 429, 500, 503]) {
    test(
      'HTTP $code 只重试短暂错误，最多三次',
      () => fakeAsync((clock) {
        final f = _Fixture()..readError = _http(code);
        f.run(clock);
        final retry = code >= 500 || code == 408 || code == 429;
        clock.elapse(const Duration(seconds: 154));
        expect(f.reads, retry ? 3 : 1);
        clock.elapse(const Duration(seconds: 1));
        expect(f.reads, retry ? 4 : 1);
        expect(f.pending, isNotEmpty);
        expect(clock.nonPeriodicTimerCount, 0);
      }),
    );
  }
  test(
    '混合失败只重试连接失败项，新触发重置等待，采用晚121秒的服务器记录',
    () => fakeAsync((clock) {
      final f = _Fixture()..readError = const SocketException(_secret);
      f.pending['43'] = _row.copyWith(itemId: '43');
      f.run(clock);
      clock.elapse(const Duration(seconds: 5));
      expect(f.reads, 3);
      f.run(clock);
      f.readError = null;
      f.data!.addAll({
        'LastPlayedDate': '2026-01-01T00:02:01Z',
        'PlaybackPositionTicks': 300,
      });
      clock.elapse(const Duration(seconds: 5));
      expect(f.reads, 6);
      expect(f.writes, 0);
      expect(f.committed, 300);
      expect(
        f.events.where((e) => e['event'] == 'progress_synced').single['result'],
        'adopted',
      );
      expect(clock.nonPeriodicTimerCount, 0);
    }),
  );

  test(
    '只在提交时出现新记录才重试，重新读本机进度',
    () => fakeAsync((clock) {
      final f = _Fixture()..reject = true;
      when(() => f.repo.commitPhoneProgress(any(), any(), any()))
          .thenAnswer((i) async {
            if (f.reject) {
              f.pending['42'] = _row.copyWith(playbackPositionTicks: 200);
              return false;
            }
            f.committed = i.positionalArguments[1] as int;
            return true;
          });
      f.run(clock);
      f.reject = false;
      f.data!['PlaybackPositionTicks'] = 200;
      clock.elapse(const Duration(seconds: 5));
      expect(f.committed, 200);
    }),
  );

  test(
    '由下载逻辑触发的延迟请求也参加关停，超时释放后不可写入新账号',
    () => fakeAsync((clock) {
      final f = _Fixture()..readError = TimeoutException(_secret);
      unawaited(
        SyncService.runPhoneOperation<bool>(f.client, false, () async {
          await f.sync.syncPhoneProgress(f.client, serverId: 's');
          return true;
        }, progressSource: PhoneSyncSource.startup),
      );
      clock.flushMicrotasks();
      expect(f.events.last['source'], 'startup');
      final response = Completer<Map<String, dynamic>>();
      when(() => f.items.getItem(any(), fields: any(named: 'fields')))
          .thenAnswer((_) => response.future);
      clock.elapse(const Duration(seconds: 5));
      var released = false;
      unawaited(
        SyncService.closePhoneWrites(f.client).then((_) => released = true),
      );
      clock.elapse(const Duration(seconds: 14));
      expect(released, false);
      clock.elapse(const Duration(seconds: 1));
      expect(released, true);
      final next = _Repo();
      SyncService.openPhoneWrites(f.client, repository: next);
      response.complete({'UserData': f.data});
      clock.flushMicrotasks();
      expect(f.events.last['reason'], 'cancelled');
      expect(f.writes, 0);
      verifyZeroInteractions(next);
      expect(clock.nonPeriodicTimerCount, 0);
    }),
  );

  test(
    '离线空轮静默，已关闭会话不再访问本机库',
    () => fakeAsync((clock) {
      final f = _Fixture();
      SyncService.setPhoneOffline(f.client, true);
      f.pending.clear();
      f.run(clock);
      expect(f.events, isEmpty);
      unawaited(SyncService.closePhoneWrites(f.client));
      clock.flushMicrotasks();
      f.run(clock);
      verify(() => f.repo.getUnsyncedProgress()).called(1);
      expect(f.events, isEmpty);
    }),
  );

  test(
    '复用客户端重新绑定账号时取消旧任务',
    () => fakeAsync((clock) {
      final f = _Fixture()..readError = TimeoutException(_secret);
      f.run(clock);
      final next = _Repo();
      when(() => next.userId).thenReturn('other');
      SyncService.openPhoneWrites(f.client, repository: next);
      expect(clock.nonPeriodicTimerCount, 0);
      clock.elapse(const Duration(minutes: 5));
      verifyNever(() => next.getUnsyncedProgress());
      expect(f.reads, 1);
    }),
  );

  test(
    '停止后清理已看条目的单条补传也参与重试',
    () => fakeAsync((clock) {
      final f = _Fixture()..readError = TimeoutException(_secret);
      unawaited(
        SyncService.syncPhoneRecordFromServer(
          f.repo,
          f.client,
          _row,
        ).catchError((Object _) => false),
      );
      clock.flushMicrotasks();
      expect(f.reads, 1);
      f.readError = null;
      clock.elapse(const Duration(seconds: 5));
      expect(f.writes, 1);
      expect(f.pending, isEmpty);
    }),
  );

  for (final action in ['offline', 'close', 'switch']) {
    test(
      '$action 取消旧计时器，关闭时最后一轮不重试',
      () => fakeAsync((clock) {
        final f = _Fixture()..readError = TimeoutException(_secret);
        f.run(clock);
        if (action == 'offline') {
          SyncService.setPhoneOffline(f.client, true);
          f.run(clock);
          expect(f.events.last['reason'], 'offline');
        } else {
          unawaited(
            SyncService.closePhoneWrites(
              f.client,
              finalFlush: () async {
                await f.sync.syncPhoneProgress(f.client, serverId: 's');
              },
            ),
          );
          clock.flushMicrotasks();
          expect(f.reads, 2);
          if (action == 'switch') {
            SyncService.openPhoneWrites(f.client, repository: _Repo());
          } else {
            f.run(clock);
            expect(f.events.last['reason'], 'closed');
          }
        }
        clock.elapse(const Duration(minutes: 6));
        expect(f.reads, action == 'offline' ? 1 : 2);
        expect(clock.nonPeriodicTimerCount, 0);
      }),
    );
  }

  test(
    '联网停止报告失败不阻塞退出，五秒后补传',
    () => fakeAsync((clock) {
      final f = _Fixture();
      final api = _Playback();
      when(() => f.client.playbackApi).thenReturn(api);
      when(() => api.reportPlaybackStopped(any()))
          .thenThrow(TimeoutException(_secret));
      when(() => f.repo.recordUserPosition(any(), any(), any(), any()))
          .thenAnswer((_) async {});
      final local = PhoneLocalPlayback(
        f.repo,
        isOnline: () => true,
        onStopFailed: (id, error) => f.sync.phoneStopFailed(
          f.client,
          serverId: 's',
          itemId: id,
          error: error,
        ),
      );
      final player = PhoneLocalPlayerService(f.client, local);
      var exited = false;
      unawaited(
        player
            .onPlaybackStop(
              {'Id': '42'},
              const StreamResolutionResult(
                streamUrl: 'file:///mock',
                mediaSourceId: 'source',
                isLocalMedia: true,
                playMethod: StreamPlayMethod.directPlay,
              ),
              const Duration(microseconds: 10),
            )
            .then((_) => local.afterSessionClosed())
            .then((_) => exited = true),
      );
      clock.flushMicrotasks();
      expect(exited, true);
      expect(f.reads, 0);
      clock.elapse(const Duration(seconds: 5));
      expect(f.pending, isEmpty);
      expect(f.writes, 1);
    }),
  );
}
