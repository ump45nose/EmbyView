import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/services/download_service.dart';
import 'package:moonfin/data/services/pending_rating_store.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/downloads/download_platform.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/playback/phone_local_playback.dart';
import 'package:moonfin/preference/user_preferences.dart';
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

DioException _http(int code, {String path = _secret, Object? data}) {
  final request = RequestOptions(path: path, data: 'privateBody');
  return DioException.badResponse(
    statusCode: code,
    requestOptions: request,
    response: Response(requestOptions: request, statusCode: code, data: data),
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
    when(() => repo.getItems(onlyCompleted: true))
        .thenAnswer((_) async => pending.values.toList());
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

class _Downloads extends Mock implements DownloadService {}

class _Transfer extends Mock implements PhoneTransferHook {}

class _Prefs extends Mock implements UserPreferences {}

DownloadsLogic _downloads(
  _Client client,
  PhoneOfflineRepository repo,
  SyncService sync, {
  bool desktop = false,
}) {
  final service = _Downloads(), prefs = _Prefs();
  when(() => service.activeDownloads).thenReturn({});
  when(() => service.phoneStorageShortfalls).thenReturn({});
  when(() => service.deviceFreeBytes()).thenAnswer((_) async => 1);
  when(() => prefs.get(UserPreferences.downloadRemoveWatchedAfterHours))
      .thenReturn(-1);
  return DownloadsLogic(
    client: client,
    repository: repo,
    sync: sync,
    service: service,
    transfer: _Transfer(),
    prefs: prefs,
    isAnime: (_) => false,
    supportsWifiOnly: !desktop,
  );
}

// The first retry can be paused either before or after the write is sent.
class _Race extends _Fixture {
  final release = Completer<void>();
  final server = <String, int>{};
  final positions = <int>[];
  _Race({bool holdWrite = false, bool failRetry = false}) {
    when(() => repo.serverId).thenReturn('s');
    when(() => items.getItem(any(), fields: any(named: 'fields'))).thenAnswer((
      call,
    ) async {
      final id = call.positionalArguments.first as String;
      reads++;
      if (reads == 1) throw TimeoutException(_secret);
      if (reads == 2 && !holdWrite) {
        await release.future;
        if (failRetry) throw TimeoutException(_secret);
      }
      return {
        'UserData': {'Played': false, 'PlaybackPositionTicks': server[id] ?? 0},
      };
    });
    when(
      () => library.updatePlayedPosition(
        any(),
        positionTicks: any(named: 'positionTicks'),
      ),
    ).thenAnswer((call) async {
      final ticks = call.namedArguments[#positionTicks] as int;
      positions.add(ticks);
      if (holdWrite && positions.length == 1) await release.future;
      server[call.positionalArguments.first as String] = ticks;
    });
    when(() => repo.commitPhoneProgress(any(), any(), any()))
        .thenAnswer((call) async {
          final row = call.positionalArguments.first as DownloadedItem;
          if (pending[row.itemId] != row) return false;
          pending.remove(row.itemId);
          return true;
        });
  }
  void blockRetry(FakeAsync clock) {
    run(clock);
    clock.elapse(const Duration(seconds: 5));
    expect(reads, 2);
  }
}

void main() {
  setUpAll(() => registerFallbackValue(_row));
  for (final desktop in [false, true]) {
    for (final holdWrite in [false, true]) {
      test(
        '重试与停止补传串行，保住 300 desktop=$desktop holdWrite=$holdWrite',
        () => fakeAsync((clock) {
          final f = _Race(holdWrite: holdWrite);
          final db = OfflineDatabase(NativeDatabase.memory());
          final platform = DownloadPlatform.resolve(
            isAndroid: !desktop,
            isPhone: !desktop,
            isTv: false,
            isMacOS: desktop,
            isWindows: false,
          );
          final repo = platform.repository(db, 's', 'user')!;
          final sync = SyncService(repo, _Ratings(), progressLog: (_, _) {});
          SyncService.openPhoneWrites(f.client, repository: repo);
          final logic = _downloads(f.client, repo, sync, desktop: desktop);
          var done = false;
          Future<void> setup() async {
            await repo.upsertItem(_row.toCompanion(false));
            await repo.recordUserPosition(
              '42',
              100,
              false,
              '2026-01-01T00:00:00Z',
            );
            await sync.syncPlaybackProgress(f.client, serverId: 's');
          }

          unawaited(setup());
          clock.elapse(const Duration(seconds: 5));
          expect(f.reads, 2);
          Future<void> stop() async {
            await repo.recordUserPosition(
              '42',
              300,
              false,
              '2026-01-01T00:00:10Z',
            );
            await logic.localPlaybackStopped();
            done = true;
          }

          unawaited(stop());
          clock.elapse(Duration.zero);
          expect(done, true, reason: '退出不能等待挂起的重试');
          final readsBeforeRelease = f.reads;
          f.release.complete();
          clock.elapse(Duration.zero);
          expect(f.server['42'], 300);
          expect(readsBeforeRelease, 2);
          expect(f.positions, holdWrite ? [100, 300] : [300]);
          late DownloadedItem saved;
          Future<void> refresh() async {
            await sync.refreshMetadata(f.client, serverId: 's');
            saved = (await repo.getItem('42'))!;
            await db.close();
          }

          unawaited(refresh());
          clock.elapse(Duration.zero);
          expect(saved.playbackPositionTicks, 300);
          expect(saved.progressSynced, true);
          expect(clock.nonPeriodicTimerCount, 0);
          logic.dispose();
        }),
      );
    }
  }
  test(
    '嵌套单条补传排到时重读本机，客户端就绪链不抢写',
    () => fakeAsync((clock) {
      final f = _Race(failRetry: true);
      f.blockRetry(clock);
      var finished = false;
      unawaited(
        SyncService.runPhoneOperation<bool>(
          f.client,
          false,
          () => SyncService.syncPhoneRecordFromServer(f.repo, f.client, _row),
        ).then((ok) => finished = ok),
      );
      f.run(clock);
      final readsBeforeRelease = f.reads;
      f.pending['42'] = _row.copyWith(playbackPositionTicks: 300);
      f.release.complete();
      clock.flushMicrotasks();
      expect(f.positions, [300]);
      expect(finished, true);
      expect(readsBeforeRelease, 2);
      expect(f.pending, isEmpty);
    }),
  );

  test(
    '42 重试途中 43 停止上报失败，两条都能补上',
    () => fakeAsync((clock) {
      final f = _Race(failRetry: true);
      f.blockRetry(clock);
      f.pending['43'] = _row.copyWith(itemId: '43', playbackPositionTicks: 300);
      f.sync.phoneStopFailed(
        f.client,
        serverId: 's',
        itemId: '43',
        error: TimeoutException(_secret),
      );
      clock.flushMicrotasks();
      f.release.complete();
      clock.elapse(const Duration(seconds: 5));
      expect(f.server['43'], 300);
      clock.elapse(const Duration(seconds: 500));
      expect(f.server['42'], 100);
      expect(f.pending, isEmpty);
      expect(clock.nonPeriodicTimerCount, 0);
    }),
  );

  test(
    '释放下载逻辑时已排队的停止失败不能重启计时器',
    () => fakeAsync((clock) {
      final f = _Race(failRetry: true);
      final logic = _downloads(f.client, f.repo, f.sync);
      f.blockRetry(clock);
      logic.localPlaybackStopFailed('43', TimeoutException(_secret));
      logic.dispose();
      f.release.complete();
      clock.flushMicrotasks();
      expect(clock.nonPeriodicTimerCount, 0);
      expect(f.reads, 2);
    }),
  );

  for (final reason in ['server_mismatch', 'flag_mismatch', 'closed']) {
    test('下载页待传被跳过只记一次 $reason', () async {
      final db = OfflineDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = PhoneOfflineRepository(db, 's', userId: 'owner');
      final client = _Client();
      when(() => client.baseUrl).thenReturn(_secret);
      final events = <Map<String, Object?>>[];
      final sync = SyncService(
        repo,
        _Ratings(),
        progressLog: (e, d) => events.add({'event': e, ...d}),
      );
      SyncService.openPhoneWrites(client, repository: repo);
      final logic = _downloads(client, repo, sync);
      addTearDown(logic.dispose);
      await repo.upsertItem(_row.toCompanion(false));
      await repo.recordUserPosition('42', 100, false, '2026-01-01T00:00:00Z');
      final table = db.phonePlaybackRecords;
      if (reason == 'server_mismatch') {
        final current = (await repo.getUnsyncedProgress()).single;
        await db
            .update(table)
            .write(
              PhonePlaybackRecordsCompanion(
                snapshotJson: Value(
                  jsonEncode(
                    current.copyWith(serverId: 'alien-server').toJson(),
                  ),
                ),
              ),
            );
      } else if (reason == 'flag_mismatch') {
        await db
            .update(table)
            .write(const PhonePlaybackRecordsCompanion(synced: Value(true)));
      }
      final other = PhoneOfflineRepository(db, 's', userId: 'other');
      await other.upsertItem(_row.copyWith(itemId: '43').toCompanion(false));
      await other.recordUserPosition('43', 300, false, '2026-01-01T00:00:10Z');
      await logic.refresh();
      expect(logic.pendingSyncCount, 1);
      if (reason == 'closed') logic.beginClose();
      await logic.flushProgress();
      await logic.flushProgress(PhoneSyncSource.resume);
      if (reason == 'closed') await SyncService.closePhoneWrites(client);
      final skipped = events.where((e) => e['reason'] == reason).single;
      if (reason != 'closed') expect(skipped['itemId'], '42');
      expect(events.where((e) => e['itemId'] == '43'), isEmpty);
      expect((await other.getUnsyncedProgress()).single.itemId, '43');
      expect(
        jsonEncode(events),
        isNot(matches(RegExp('alien-server|SecretFilm|owner|serverId'))),
      );
      verifyNever(() => client.itemsApi);
      expect((await repo.getItem('42'))!.progressSynced, false);
    });
  }

  test('没有待传时关闭入口仍静默', () async {
    final f = _Race();
    f.pending.clear();
    final logic = _downloads(f.client, f.repo, f.sync);
    logic.beginClose();
    await logic.flushProgress();
    await SyncService.closePhoneWrites(f.client);
    expect(f.events, isEmpty);
    logic.dispose();
  });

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

  for (final (name, reply, missing) in [
    (
      '条目错误码',
      {
        'ResponseStatus': {'ErrorCode': 'ItemNotFoundException'},
      },
      true,
    ),
    ('明确不存在', {'message': 'Item does not exist.'}, true),
    ('另一条目', {'ItemId': '43', 'Message': 'Item not found'}, false),
    ('路由错误', {'message': 'Route for item not found'}, false),
    ('无错误说明', null, false),
  ]) {
    test('单条查询 404 只按明确回复退出待同步 $name', () {
      fakeAsync((clock) {
        final f = _Fixture();
        when(() => f.client.userId).thenReturn('SecretUser');
        f.readError = _http(
          404,
          path: '/Users/SecretUser/Items/42',
          data: reply,
        );
        f.run(clock);
        expect(f.pending.isEmpty, missing);
        expect(f.writes, 0);
        expect(f.reads, 1);
      });
    });
  }

  test('单条查询回读确认条目不存在，保留本地位置并退出待同步', () {
    fakeAsync((clock) {
      final f = _Fixture();
      when(() => f.client.userId).thenReturn('SecretUser');
      when(() => f.library.updatePlayedPosition('42', positionTicks: 100))
          .thenAnswer((_) async {
            f.readError = _http(
              404,
              path: '/Users/SecretUser/Items/42',
              data: 'Item not found: 42',
            );
          });
      f.run(clock);
      expect(f.reads, 2);
      expect(f.committed, 100);
      expect(f.pending, isEmpty);
      expect(f.events.where((e) => e['result'] == 'missing'), hasLength(1));
      expect(clock.nonPeriodicTimerCount, 0);
    });
  });

  // A generic endpoint 404 does not confirm that this item is missing.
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
