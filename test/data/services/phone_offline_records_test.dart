import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/offline/connectivity_aware_media_server_client.dart';
import 'package:server_emby/server_emby.dart';
import 'package:moonfin/data/repositories/offline_repository.dart';
import 'package:moonfin/data/services/offline_playback_tracker.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/data/services/pending_rating_store.dart';
import 'package:moonfin/data/services/remove_watched_service.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:server_core/server_core.dart';

class _Client extends Mock implements MediaServerClient {}

class _Ratings extends Mock implements PendingRatingStore {}

class _Wrapped extends Mock implements ConnectivityAwareMediaServerClient {}

class _User extends Mock implements UserLibraryApi {}

class _Playback extends Mock implements PlaybackApi {}

class _Items extends Mock implements ItemsApi {}

DownloadedItemsCompanion row(String server, {String? path}) =>
    DownloadedItemsCompanion(
      itemId: const Value('same'),
      serverId: Value(server),
      type: const Value('Movie'),
      name: const Value('title'),
      metadataJson: Value(
        jsonEncode({
          'Id': 'same',
          'Name': 'title',
          'Type': 'Movie',
          'RunTimeTicks': 1000000000,
        }),
      ),
      downloadStatus: const Value(2),
      localFilePath: Value(path),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OfflineDatabase db;
  late OfflineRepository all;
  late PhoneOfflineRepository phone;
  setUp(() {
    db = OfflineDatabase(NativeDatabase.memory());
    all = OfflineRepository(db);
    phone = PhoneOfflineRepository(db, 'a');
  });
  tearDown(() => db.close());

  test(
    'upsert and phone writes preserve same item id on other server',
    () async {
      await all.upsertItem(row('a'));
      await all.upsertItem(row('b'));
      await all.upsertItem(row('a'));
      expect(await all.getItemsWithId('same'), hasLength(2));
      await phone.updateDownloadStatus('same', 3, error: 'fixture');
      expect((await phone.getItem('same'))!.downloadStatus, 3);
      expect(
        (await PhoneOfflineRepository(db, 'b').getItem('same'))!.downloadStatus,
        2,
      );
      await phone.deleteItem('same');
      expect((await all.getItemsWithId('same')).single.serverId, 'b');
    },
  );

  test(
    'latest phone seek back wins over a previously completed server item',
    () async {
      await phone.upsertItem(row('a'));
      await OfflinePlaybackTracker.recordPhonePosition(
        phone,
        'same',
        const Duration(seconds: 70),
        const Duration(seconds: 100),
      );
      await OfflinePlaybackTracker.recordPhonePosition(
        phone,
        'same',
        const Duration(seconds: 12),
        const Duration(seconds: 100),
      );
      final pending = (await phone.getItem('same'))!;
      expect(pending.playbackPositionTicks, 120000000);
      expect(pending.progressSynced, false);
      final client = _Client(), user = _User(), playback = _Playback();
      when(() => client.userLibraryApi).thenReturn(user);
      when(() => client.playbackApi).thenReturn(playback);
      when(() => user.unmarkPlayed('same')).thenAnswer((_) async {});
      when(
        () => user.updatePlayedPosition(
          'same',
          positionTicks: any(named: 'positionTicks'),
        ),
      ).thenAnswer((_) async {});
      final items = _Items();
      when(() => client.itemsApi).thenReturn(items);
      when(
        () => items.getItem('same', fields: 'UserData,UserDataLastPlayedDate'),
      ).thenAnswer(
        (_) async => {
          'UserData': {'Played': false, 'PlaybackPositionTicks': 120000000},
        },
      );
      final older = {
        'Played': true,
        'PlaybackPositionTicks': 0,
        'LastPlayedDate': DateTime.utc(2020).toIso8601String(),
      };
      expect(
        await SyncService.syncPhoneRecord(all, client, pending, older),
        true,
      );
      verify(() => user.unmarkPlayed('same')).called(1);
      verify(() => user.updatePlayedPosition('same', positionTicks: 120000000))
          .called(1);
      expect((await phone.getItem('same'))!.progressSynced, true);
    },
  );

  test('successful write with stale server readback remains pending', () async {
    await phone.upsertItem(row('a'));
    await OfflinePlaybackTracker.recordPhonePosition(
      phone,
      'same',
      const Duration(seconds: 20),
      const Duration(seconds: 100),
    );
    final client = _Client(), user = _User(), items = _Items();
    when(() => client.userLibraryApi).thenReturn(user);
    when(() => client.itemsApi).thenReturn(items);
    when(() => user.updatePlayedPosition('same', positionTicks: 200000000))
        .thenAnswer((_) async {});
    when(() => items.getItem('same', fields: 'UserData,UserDataLastPlayedDate'))
        .thenAnswer(
          (_) async => {
            'UserData': {'Played': false, 'PlaybackPositionTicks': 0},
          },
        );
    expect(
      await SyncService.syncPhoneRecord(
        all,
        client,
        (await phone.getItem('same'))!,
        {'Played': false, 'LastPlayedDate': '2020-01-01T00:00:00Z'},
      ),
      false,
    );
    expect((await phone.getItem('same'))!.progressSynced, false);
  });

  test('newer server wins; failed pushes remain pending', () async {
    await phone.upsertItem(row('a'));
    await OfflinePlaybackTracker.recordPhonePosition(
      phone,
      'same',
      const Duration(seconds: 20),
      const Duration(seconds: 100),
    );
    final client = _Client(), user = _User(), playback = _Playback();
    when(() => client.userLibraryApi).thenReturn(user);
    when(() => client.playbackApi).thenReturn(playback);
    when(
      () => user.updatePlayedPosition(
        'same',
        positionTicks: any(named: 'positionTicks'),
      ),
    ).thenThrow(StateError('offline'));
    var pending = (await phone.getItem('same'))!;
    await expectLater(
      SyncService.syncPhoneRecord(all, client, pending, {
        'Played': false,
        'LastPlayedDate': DateTime.utc(2020).toIso8601String(),
      }),
      throwsStateError,
    );
    expect((await phone.getItem('same'))!.progressSynced, false);
    pending = (await phone.getItem('same'))!;
    expect(
      await SyncService.syncPhoneRecord(all, client, pending, {
        'Played': false,
        'PlaybackPositionTicks': 10000000,
        'LastPlayedDate': DateTime.utc(2099).toIso8601String(),
      }),
      true,
    );
    expect((await phone.getItem('same'))!.playbackPositionTicks, 10000000);
    expect((await phone.getItem('same'))!.progressSynced, true);
  });

  test(
    'device capacity includes actual subtitle bytes across servers',
    () async {
      final work = await Directory.current.createTemp('.phone-capacity-');
      addTearDown(() => work.delete(recursive: true));
      final video = File('${work.path}/film.mkv');
      await video.writeAsBytes(List.filled(7, 0));
      await File('${work.path}/film_sub_1.srt').writeAsBytes(List.filled(3, 0));
      await all.upsertItem(row('a', path: video.path));
      expect(await phone.getTotalStorageUsed(), 10);
      expect(await PhoneOfflineRepository(db, 'b').getTotalStorageUsed(), 10);
    },
  );
  test(
    'watch removal waits for newer offline completion to be pushed',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      await prefs.setRemoveWatchedAfterHours(0);
      await phone.upsertItem(
        row('a').copyWith(
          downloadedAt: Value(DateTime.now().subtract(const Duration(days: 1))),
        ),
      );
      await OfflinePlaybackTracker.recordPhonePosition(
        phone,
        'same',
        const Duration(seconds: 99),
        const Duration(seconds: 100),
      );
      final client = _Client(), user = _User(), items = _Items();
      final pushStarted = Completer<void>(),
          allowPush = Completer<void>(),
          deleted = Completer<void>();
      when(() => client.baseUrl).thenReturn('https://fixture.test');
      when(() => client.itemsApi).thenReturn(items);
      when(() => client.userLibraryApi).thenReturn(user);
      var pushed = false;
      when(
        () => items.getItem('same', fields: 'UserData,UserDataLastPlayedDate'),
      ).thenAnswer(
        (_) async => {
          'UserData': {
            'Played': true,
            'PlaybackPositionTicks': 0,
            'LastPlayedDate':
                (pushed ? DateTime.now().toUtc() : DateTime.utc(2020))
                    .toIso8601String(),
          },
        },
      );
      when(() => user.markPlayed('same')).thenAnswer((_) async {
        pushStarted.complete();
        await allowPush.future;
        pushed = true;
      });
      final removal = RemoveWatchedService(
        repository: all,
        prefs: prefs,
        deleteDownload: (item, {required serverId}) async {
          expect((await phone.getItem(item.id))!.progressSynced, true);
          deleted.complete();
          return true;
        },
        signedInServer: () => (client: client, serverId: 'a'),
        now: () => DateTime.now().add(const Duration(hours: 1)),
        stopDebounce: Duration.zero,
      );
      addTearDown(removal.dispose);
      removal.onItemStopped('same');
      await pushStarted.future.timeout(const Duration(seconds: 3));
      expect(deleted.isCompleted, false);
      expect((await phone.getItem('same'))!.progressSynced, false);
      allowPush.complete();
      await deleted.future.timeout(const Duration(seconds: 3));
    },
  );
  test('timezone-less server date is UTC and two-minute uncertainty prefers offline', () async {
    final local = DateTime.utc(2026, 12, 7, 12);
    expect(SyncService.phoneUtcDate('2026-12-07T12:00:00'), local);
    expect(SyncService.phoneUtcDate('2026-12-07T20:00:00+08:00'), local);
    for (final diff in [-120, -60, 0, 60, 120]) {
      expect(
        SyncService.phoneLocalWins(local, {
          'LastPlayedDate': local
              .add(Duration(seconds: diff))
              .toIso8601String(),
        }),
        true,
      );
    }
    expect(
      SyncService.phoneLocalWins(local, {
        'LastPlayedDate': '2026-12-07T11:57:59',
      }),
      true,
    );
    expect(
      SyncService.phoneLocalWins(local, {
        'LastPlayedDate': '2026-12-07T12:02:01',
      }),
      false,
    );
  });

  test('wrapper and raw share closing gate, including fetch in flight', () async {
    await phone.upsertItem(row('a'));
    await OfflinePlaybackTracker.recordPhonePosition(
      phone,
      'same',
      const Duration(seconds: 20),
      const Duration(seconds: 100),
    );
    final pending = (await phone.getItem('same'))!;
    final client = _Client(), first = _Wrapped(), second = _Wrapped();
    final items = _Items(), user = _User();
    when(() => first.onlineClient).thenReturn(client);
    when(() => second.onlineClient).thenReturn(client);
    when(() => client.itemsApi).thenReturn(items);
    when(() => client.userLibraryApi).thenReturn(user);
    final fetching = Completer<void>(), release = Completer<void>();
    var reads = 0;
    when(() => items.getItem('same', fields: 'UserData,UserDataLastPlayedDate'))
        .thenAnswer((_) async {
          if (++reads == 1) {
            fetching.complete();
            await release.future;
            return {
              'UserData': {
                'Played': false,
                'LastPlayedDate': '2020-01-01T00:00:00Z',
              },
            };
          }
          return {
            'UserData': {'Played': false, 'PlaybackPositionTicks': 200000000},
          };
        });
    when(() => user.updatePlayedPosition('same', positionTicks: 200000000))
        .thenAnswer((_) async {});
    SyncService.openPhoneWrites(client, wrapper: first);
    final work = SyncService.syncPhoneRecordFromServer(all, first, pending);
    await fetching.future;
    var closed = false;
    final closing = SyncService.closePhoneWrites(client)
        .then((_) => closed = true);
    expect(closed, false);
    expect(
      await SyncService.syncPhoneRecordFromServer(all, second, pending),
      false,
    );
    release.complete();
    expect(await work, true);
    await closing;
    expect(closed, true);
    // Same raw client can be reused for another user; old wrappers stay sealed.
    SyncService.openPhoneWrites(client);
    expect(
      await SyncService.syncPhoneRecordFromServer(all, first, pending),
      false,
    );
    expect(
      await SyncService.syncPhoneRecordFromServer(all, second, pending),
      false,
    );
    expect(reads, 2);
  });

  test(
    'item 404 retires only the requested snapshot across a database restart',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = overrides);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final dir = await Directory.systemTemp.createTemp('progress-restart-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/offline.sqlite');
      await db.close();
      db = OfflineDatabase(NativeDatabase(file));
      final a = PhoneOfflineRepository(db, 'a', userId: 'first');
      final b = PhoneOfflineRepository(db, 'a', userId: 'second');
      final other = PhoneOfflineRepository(db, 'b', userId: 'first');
      await a.upsertItem(row('a'));
      await other.upsertItem(row('b'));
      for (final repo in [a, b, other]) {
        await repo.updatePlaybackPosition('same', 42);
      }
      final client = EmbyMediaServerClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        deviceInfo: const DeviceInfo(
          appName: 'fixture',
          name: 'fixture',
          id: 'fixture',
          appVersion: '1',
        ),
      )..userId = 'first';
      addTearDown(client.dispose);
      SyncService.openPhoneWrites(client, repository: a);
      addTearDown(() => SyncService.closePhoneWrites(client));
      final sync = SyncService(a, _Ratings());
      addTearDown(sync.dispose);
      var code = 404, html = false, advance = false;
      final requests = <String>[];
      server.listen((request) async {
        requests.add('${request.method} ${request.uri.path}');
        if (advance) await a.updatePlaybackPosition('same', 84);
        request.response.statusCode = code;
        request.response.headers.contentType = html
            ? ContentType.html
            : ContentType.json;
        request.response.write(
          html ? '<html>Gateway</html>' : '{"Message":"Item not found."}',
        );
        await request.response.close();
      });
      for (final status in [401, 403, 408, 429, 500, 503, 404]) {
        code = status;
        html = status == 404;
        await sync.syncPhoneProgress(client, serverId: 'a');
        expect(
          (await a.getUnsyncedProgress()).single.playbackPositionTicks,
          42,
        );
      }
      html = false;
      client.userId = 'second';
      await sync.syncPhoneProgress(client, serverId: 'a');
      expect(requests.removeLast(), 'GET /Users/second/Items/same');
      expect((await a.getUnsyncedProgress()).single.playbackPositionTicks, 42);
      client.userId = 'first';
      advance = true;
      await sync.syncPhoneProgress(client, serverId: 'a');
      expect((await a.getUnsyncedProgress()).single.playbackPositionTicks, 84);
      advance = false;
      await sync.syncPhoneProgress(client, serverId: 'a');
      expect(requests, everyElement('GET /Users/first/Items/same'));
      expect(await a.getUnsyncedProgress(), isEmpty);
      expect((await a.getItem('same'))!.progressSynced, isTrue);
      await db.close();
      db = OfflineDatabase(NativeDatabase(file));
      final reopened = PhoneOfflineRepository(db, 'a', userId: 'first');
      expect(await reopened.getUnsyncedProgress(), isEmpty);
      expect((await reopened.getItem('same'))!.playbackPositionTicks, 84);
      for (final repo in [
        PhoneOfflineRepository(db, 'a', userId: 'second'),
        PhoneOfflineRepository(db, 'b', userId: 'first'),
      ]) {
        expect(
          (await repo.getUnsyncedProgress()).single.playbackPositionTicks,
          42,
        );
      }
      await reopened.updatePlaybackPosition('same', 126);
      expect(
        (await reopened.getUnsyncedProgress()).single.playbackPositionTicks,
        126,
      );
    },
  );

  for (final (name, type, body) in [
    (
      'gateway JSON',
      ContentType.json,
      '{"message":"no Route matched with those values"}',
    ),
    ('gateway text', ContentType.text, '404 page not found'),
    ('empty JSON', ContentType.json, '{}'),
    ('empty body', ContentType.text, ''),
    (
      'generic error',
      ContentType.json,
      '{"ErrorCode":"ResourceNotFoundException","Message":"Not Found"}',
    ),
    ('another item', ContentType.text, 'Item not found: other'),
  ]) {
    test(
      'unconfirmed 404 ($name) survives restart and syncs on recovery',
      () async {
        final overrides = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = overrides);
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final dir = await Directory.systemTemp.createTemp('progress-recovery-');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/offline.sqlite');
        const path = '/emby/Users/first/Items/same';
        final requests = <String>[];
        var recovered = false;
        Map<String, dynamic> data = {
          'Played': false,
          'PlaybackPositionTicks': 0,
        };
        server.listen((request) async {
          requests.add('${request.method} ${request.uri.path}');
          final response = request.response;
          if (!recovered) {
            response.statusCode = 404;
            response.headers.contentType = type;
            response.write(body);
          } else if (request.method == 'POST') {
            data = jsonDecode(
              await utf8.decoder.bind(request).join(),
            ) as Map<String, dynamic>;
            response.statusCode = 204;
          } else {
            response.headers.contentType = ContentType.json;
            response.write(jsonEncode({'UserData': data}));
          }
          await response.close();
        });

        Future<PhoneOfflineRepository> restart() async {
          await db.close();
          db = OfflineDatabase(NativeDatabase(file));
          return PhoneOfflineRepository(db, 'a', userId: 'first');
        }

        Future<SyncResult> syncOnce(PhoneOfflineRepository repo) async {
          final client = EmbyMediaServerClient(
            baseUrl: 'http://127.0.0.1:${server.port}/emby',
            deviceInfo: const DeviceInfo(
              appName: 'fixture',
              name: 'fixture',
              id: 'fixture',
              appVersion: '1',
            ),
          )..userId = 'first';
          SyncService.openPhoneWrites(client, repository: repo);
          final sync = SyncService(repo, _Ratings());
          try {
            return await sync.syncPhoneProgress(client, serverId: 'a');
          } finally {
            await SyncService.closePhoneWrites(client);
            sync.dispose();
            client.dispose();
          }
        }

        final initial = await restart();
        await initial.upsertItem(row('a'));
        await initial.updatePlaybackPosition('same', 234567);
        final failed = await syncOnce(initial);
        expect(requests, ['GET $path']);
        expect((failed.synced, failed.failed), (0, 1));
        final reopened = await restart();
        expect(
          (await reopened.getUnsyncedProgress()).single.playbackPositionTicks,
          234567,
        );

        requests.clear();
        recovered = true;
        final result = await syncOnce(reopened);
        expect(requests, ['GET $path', 'POST $path/UserData', 'GET $path']);
        expect(data['PlaybackPositionTicks'], 234567);
        expect((result.synced, result.failed), (1, 0));
        expect(await (await restart()).getUnsyncedProgress(), isEmpty);
      },
    );
  }

  test(
    'real Dio fetch cancels at account deadline and leaves record pending',
    () async {
      await phone.upsertItem(row('a'));
      await OfflinePlaybackTracker.recordPhonePosition(
        phone,
        'same',
        const Duration(seconds: 20),
        const Duration(seconds: 100),
      );
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = overrides);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final fetch = Completer<void>();
      server.listen((_) {
        if (!fetch.isCompleted) fetch.complete();
      });
      final client = EmbyMediaServerClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        deviceInfo: const DeviceInfo(
          appName: 'fixture',
          name: 'fixture',
          id: 'fixture',
          appVersion: '1',
        ),
      )..userId = 'fixture';
      SyncService.openPhoneWrites(client);
      final work = SyncService.syncPhoneRecordFromServer(
        all,
        client,
        (await phone.getItem('same'))!,
      ).then((_) => false, onError: (_) => true);
      await fetch.future;
      final clock = Stopwatch()..start();
      await SyncService.closePhoneWrites(client);
      expect(await work, true);
      expect(clock.elapsed, greaterThanOrEqualTo(const Duration(seconds: 14)));
      expect(clock.elapsed, lessThan(const Duration(seconds: 18)));
      expect((await phone.getItem('same'))!.progressSynced, false);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    'legacy fetch held past account deadline cannot write or mark synced',
    () async {
      await phone.upsertItem(
        row('a').copyWith(
          playbackPositionTicks: const Value(200000000),
          progressSynced: const Value(false),
        ),
      );
      final client = _Client(),
          wrapper = _Wrapped(),
          items = _Items(),
          user = _User();
      when(() => wrapper.onlineClient).thenReturn(client);
      when(() => client.baseUrl).thenReturn('https://fixture.test');
      when(() => client.itemsApi).thenReturn(items);
      when(() => client.userLibraryApi).thenReturn(user);
      final fetching = Completer<void>(), late = Completer<void>();
      when(
        () => items.getItem('same', fields: 'UserData,UserDataLastPlayedDate'),
      ).thenAnswer((_) async {
        fetching.complete();
        await late.future;
        return {
          'UserData': {'Played': false, 'PlaybackPositionTicks': 0},
        };
      });
      final sync = SyncService(all, _Ratings());
      SyncService.openPhoneWrites(client, wrapper: wrapper);
      final old = sync.syncPlaybackProgress(wrapper, serverId: 'a');
      await fetching.future;
      final clock = Stopwatch()..start();
      await SyncService.closePhoneWrites(client);
      expect(clock.elapsed, lessThan(const Duration(seconds: 15)));
      SyncService.openPhoneWrites(client);
      late.complete();
      await old;
      verifyZeroInteractions(user);
      expect((await phone.getItem('same'))!.progressSynced, false);
      expect((await phone.getItem('same'))!.playbackPositionTicks, 200000000);
      expect(
        (await sync.syncPlaybackProgress(wrapper, serverId: 'a')).synced,
        0,
      );
      sync.dispose();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('readback completing after user switch can commit only the originating user', () async {
    final a = PhoneOfflineRepository(db, 'a', userId: 'user-a');
    final b = PhoneOfflineRepository(db, 'a', userId: 'user-b');
    await a.upsertItem(row('a'));
    const stamp = '2026-12-07T12:00:00.000Z';
    await a.recordUserPosition('same', 200000000, false, stamp);
    await b.recordUserPosition('same', 200000000, false, stamp);
    final client = _Client(),
        wrapped = _Wrapped(),
        items = _Items(),
        user = _User();
    when(() => wrapped.onlineClient).thenReturn(client);
    when(() => client.baseUrl).thenReturn('https://fixture.test');
    when(() => client.itemsApi).thenReturn(items);
    when(() => client.userLibraryApi).thenReturn(user);
    when(() => user.updatePlayedPosition('same', positionTicks: 200000000))
        .thenAnswer((_) async {});
    final readback = Completer<void>(), release = Completer<void>();
    var reads = 0;
    when(() => items.getItem('same', fields: 'UserData,UserDataLastPlayedDate'))
        .thenAnswer((_) async {
          if (++reads == 1)
            return {
              'UserData': {
                'Played': false,
                'PlaybackPositionTicks': 0,
                'LastPlayedDate': '2020-01-01T00:00:00Z',
              },
            };
          readback.complete();
          await release.future;
          return {
            'UserData': {'Played': false, 'PlaybackPositionTicks': 200000000},
          };
        });
    SyncService.openPhoneWrites(client, wrapper: wrapped, repository: a);
    final sync = SyncService(all, _Ratings());
    final running = sync.syncPhoneProgress(wrapped, serverId: 'a');
    await readback.future;
    final closing = SyncService.closePhoneWrites(client);
    SyncService.openPhoneWrites(client, repository: b);
    release.complete();
    expect((await running).synced, 1);
    await closing;
    expect(await a.getUnsyncedProgress(), isEmpty);
    expect(
      (await b.getUnsyncedProgress()).single.playbackPositionTicks,
      200000000,
    );
    expect((await b.getItem('same'))!.progressSynced, false);
    sync.dispose();
  });

  test(
    'atomic compare-and-set leaves a newer recording pending during sync',
    () async {
      await phone.upsertItem(row('a'));
      await OfflinePlaybackTracker.recordPhonePosition(
        phone,
        'same',
        const Duration(seconds: 20),
        const Duration(seconds: 100),
      );
      final old = (await phone.getItem('same'))!;
      final client = _Client(), playback = _Playback(), user = _User();
      final pushing = Completer<void>(), release = Completer<void>();
      when(() => client.userLibraryApi).thenReturn(user);
      when(() => client.playbackApi).thenReturn(playback);
      when(
        () => user.updatePlayedPosition(
          'same',
          positionTicks: any(named: 'positionTicks'),
        ),
      ).thenAnswer((_) async {
        pushing.complete();
        await release.future;
      });
      final items = _Items();
      when(() => client.itemsApi).thenReturn(items);
      when(
        () => items.getItem('same', fields: 'UserData,UserDataLastPlayedDate'),
      ).thenAnswer(
        (_) async => {
          'UserData': {'Played': false, 'PlaybackPositionTicks': 200000000},
        },
      );
      final sync = SyncService.syncPhoneRecord(all, client, old, {
        'Played': false,
        'LastPlayedDate': '2020-01-01T00:00:00',
      });
      await pushing.future;
      await OfflinePlaybackTracker.recordPhonePosition(
        phone,
        'same',
        const Duration(seconds: 5),
        const Duration(seconds: 100),
      );
      var drained = false;
      final closing = SyncService.closePhoneWrites(client)
          .then((_) => drained = true);
      expect(drained, false);
      release.complete();
      expect(await sync, false);
      await closing;
      final latest = (await phone.getItem('same'))!;
      expect(latest.playbackPositionTicks, 50000000);
      expect(latest.progressSynced, false);
      expect(await all.commitPhoneProgress(old, 0, old.metadataJson), false);
    },
  );
}
