import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/repositories/offline_repository.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/services/download_notification_service.dart';
import 'package:moonfin/data/services/download_service.dart';
import 'package:moonfin/data/services/storage_path_service.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/data/services/remove_watched_service.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends Mock implements MediaServerClient {}

class _Items extends Mock implements ItemsApi {}

class _Service extends Mock implements DownloadService {
  @override
  Future<int?> deviceFreeBytes() async => 123456789;
}

class _Transfer extends Mock implements PhoneTransferHook {}

class _Sync extends Mock implements SyncService {}

class _Plan extends Mock implements PhoneTransferPlan {}

class _Storage extends StoragePathService {
  _Storage(this.root);
  final Directory root;
  @override
  Future<Directory> getOfflineRoot() async => root;
  @override
  Future<Directory> getImageCacheDir() async => root;
  @override
  Future<bool> isOnRemovableStorage(String path) async => false;
}

class _Notifications extends Mock implements DownloadNotificationService {
  @override
  Future<void> dismiss() async {}
}

class _Network implements PhoneNetworkMonitor {
  final events = StreamController<PhoneNetworkKind>.broadcast();
  @override
  Future<PhoneNetworkKind> currentNetwork() async => PhoneNetworkKind.cellular;
  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => events.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OfflineDatabase db;
  late PhoneOfflineRepository repo;
  late UserPreferences prefs;
  late _Client client;
  late _Items items;
  final raw = {
    'Id': 'ep',
    'Type': 'Episode',
    'Name': 'Episode',
    'SeriesId': 'series',
    'SeriesName': 'Series',
    'MediaSources': <Map>[],
  };
  setUpAll(() {
    registerFallbackValue(_Client());
    registerFallbackValue(
      AggregatedItem(id: 'fallback', serverId: 's', rawData: {}),
    );
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    await prefs.set(UserPreferences.downloadWifiOnly, false);
    db = OfflineDatabase(NativeDatabase.memory());
    repo = PhoneOfflineRepository(db, 's');
    client = _Client();
    items = _Items();
    when(() => client.itemsApi).thenReturn(items);
    when(() => client.serverType).thenReturn(ServerType.emby);
    when(() => client.baseUrl).thenReturn('https://fixture.test');
    when(() => items.getItem('ep', fields: any(named: 'fields')))
        .thenAnswer((_) async => Map.of(raw));
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
  });
  tearDown(() async {
    await GetIt.instance.unregister<UserPreferences>();
    await db.close();
  });
  test(
    'forced Wi-Fi queue waits on cellular even when global Wi-Fi-only is off',
    () async {
      final service = _Service(),
          hook = _Transfer(),
          sync = _Sync(),
          network = _Network();
      final started = Completer<void>(),
          finish = Completer<void>(),
          cleaned = Completer<void>(),
          normalStarted = Completer<void>();
      final wifi = <String>{};
      when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
      when(() => service.activeDownloads).thenReturn({});
      when(() => service.phoneStorageShortfalls).thenReturn({});
      when(() => service.phoneWifiRequired).thenReturn(wifi);
      when(() => hook.isPaused(any())).thenReturn(false);
      when(() => hook.clearWifiPolicy('ep')).thenAnswer((_) {
        if (!cleaned.isCompleted) cleaned.complete();
      });
      when(() => sync.state).thenReturn(SyncState.idle);
      when(
        () => sync.syncPhoneProgress(any(), serverId: any(named: 'serverId')),
      ).thenAnswer((_) async => const SyncResult(synced: 0, failed: 0));
      when(
        () => service.downloadItem(
          any(),
          mediaSourceId: any(named: 'mediaSourceId'),
        ),
      ).thenAnswer((_) async {
        if (!started.isCompleted) started.complete();
        await finish.future;
        await repo.updateDownloadStatus('ep', 2);
      });
      final logic = DownloadsLogic(
        client: client,
        repository: repo,
        service: service,
        transfer: hook,
        prefs: prefs,
        sync: sync,
        isAnime: (_) => false,
        network: network,
      );
      addTearDown(() async {
        logic.dispose();
        await network.events.close();
      });
      await logic.start();
      expect(
        await logic.enqueueWhenWifi(const PlayTarget(itemId: 'ep')),
        contains('等 Wi-Fi'),
      );
      expect(logic.statusFor('ep')?.status, PhoneDownloadStatus.waitingWifi);
      verifyNever(
        () => service.downloadItem(
          any(),
          mediaSourceId: any(named: 'mediaSourceId'),
        ),
      );
      network.events.add(PhoneNetworkKind.wifi);
      await started.future.timeout(const Duration(seconds: 3));
      expect(wifi, contains('ep'));
      network.events.add(PhoneNetworkKind.cellular);
      await Future<void>.delayed(Duration.zero);
      verify(() => hook.setWifiPolicy('ep', needsWifi: true, blocked: true))
          .called(greaterThanOrEqualTo(1));
      // Turning off global policy cannot release a forced-Wi-Fi task.
      await logic.setWifiOnly(false);
      expect(wifi, contains('ep'));
      finish.complete();
      await cleaned.future.timeout(const Duration(seconds: 3));
      expect(wifi, isNot(contains('ep')));
      verify(
        () => service.downloadItem(
          any(),
          mediaSourceId: any(named: 'mediaSourceId'),
        ),
      ).called(1);

      when(() => service.deletePhoneJob('ep')).thenAnswer((_) async {
        await repo.deleteItem('ep');
        return true;
      });
      wifi.add('ep'); // simulate stale per-item policy left by a previous job
      await logic.delete('ep');
      expect(wifi, isEmpty);
      when(
        () => service.downloadItem(
          any(),
          mediaSourceId: any(named: 'mediaSourceId'),
        ),
      ).thenAnswer((_) async {
        expect(wifi, isEmpty);
        normalStarted.complete();
        await repo.updateDownloadStatus('ep', 2);
      });
      wifi.add('ep');
      expect(await logic.download(const PlayTarget(itemId: 'ep')), '已加入下载');
      await normalStarted.future.timeout(const Duration(seconds: 3));
      expect(wifi, isEmpty);
    },
  );

  test('capacity refusal reports exact shortfall and never starts transfer or deletes old row', () async {
    final hook = _Transfer(), plan = _Plan(), notifications = _Notifications();
    when(() => hook.prepare(any(), any())).thenAnswer((_) async => plan);
    when(() => plan.sizeBytes).thenReturn(2 * 1024 * 1024);
    when(
      () => notifications.showError(
        itemName: any(named: 'itemName'),
        error: any(named: 'error'),
        transfersRemain: any(named: 'transfersRemain'),
      ),
    ).thenAnswer((_) async {});
    await prefs.set(UserPreferences.downloadStorageLimitMb, 1);
    await repo.upsertItem(
      DownloadedItemsCompanion(
        itemId: const Value('old'),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('old'),
        metadataJson: Value(jsonEncode({'Id': 'old'})),
        downloadStatus: const Value(2),
        fileSizeBytes: const Value(100),
      ),
    );
    final service = DownloadService(client, notifications)
      ..phoneRepository = repo
      ..phoneTransferHook = hook;
    addTearDown(service.dispose);
    await service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    expect(service.phoneStorageShortfalls['ep'], 1024 * 1024 + 100);
    expect(service.activeDownloads['ep']?.error, contains('空间不足'));
    expect(await repo.getItem('ep'), isNull);
    expect(await repo.getItem('old'), isNotNull);
  });
  test(
    'local stop flushes before watched removal and exposes subtitle notice',
    () async {
      final service = _Service(),
          hook = _Transfer(),
          sync = _Sync(),
          network = _Network();
      when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
      when(() => service.activeDownloads).thenReturn({});
      when(() => service.phoneStorageShortfalls).thenReturn({});
      when(() => sync.state).thenReturn(SyncState.idle);
      await prefs.setRemoveWatchedAfterHours(0);
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('ep'),
          serverId: const Value('s'),
          type: const Value('Episode'),
          name: const Value('Episode'),
          downloadStatus: const Value(2),
          downloadedAt: Value(DateTime.now().subtract(const Duration(days: 1))),
          metadataJson: Value(
            jsonEncode({...raw, evDownloadSubtitleNoticeKey: '字幕未拷贝（NAS 未授权）'}),
          ),
          progressSynced: const Value(false),
        ),
      );
      var allowSync = false, deleted = false;
      when(() => sync.syncPhoneProgress(client, serverId: 's'))
          .thenAnswer((_) async {
            if (allowSync) {
              await repo.setSyncedPlaybackPosition(
                'ep',
                0,
                serverId: 's',
                metadataJson: jsonEncode({
                  ...raw,
                  'UserData': {
                    'Played': true,
                    'LastPlayedDate': DateTime.now()
                        .add(const Duration(seconds: 1))
                        .toUtc()
                        .toIso8601String(),
                  },
                }),
              );
            }
            return const SyncResult(synced: 1, failed: 0);
          });
      final removal = RemoveWatchedService(
        repository: repo,
        prefs: prefs,
        now: () => DateTime.now().add(const Duration(minutes: 1)),
        deleteDownload: (item, {required serverId}) async {
          expect((await repo.getItem(item.id))!.progressSynced, true);
          await repo.deleteItem(item.id);
          deleted = true;
          return true;
        },
      );
      final logic = DownloadsLogic(
        client: client,
        repository: repo,
        service: service,
        transfer: hook,
        prefs: prefs,
        sync: sync,
        isAnime: (_) => false,
        network: network,
        removeWatched: removal,
      );
      addTearDown(() async {
        logic.dispose();
        removal.dispose();
        await network.events.close();
      });
      await logic.start();
      await logic.flushProgress();
      expect(logic.deviceFreeBytes, 123456789);
      expect(logic.statusFor('ep')?.subtitleNotice, '字幕未拷贝（NAS 未授权）');
      expect(deleted, false);
      allowSync = true;
      await logic.localPlaybackStopped();
      expect(deleted, true);
      expect(await repo.getItem('ep'), isNull);
    },
  );

  test('closing phone session awaits push to current server', () async {
    final service = _Service(),
        hook = _Transfer(),
        sync = _Sync(),
        network = _Network();
    final pushStarted = Completer<void>(), allowPush = Completer<void>();
    when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
    when(() => service.activeDownloads).thenReturn({});
    when(() => service.phoneStorageShortfalls).thenReturn({});
    when(() => sync.state).thenReturn(SyncState.idle);
    when(() => sync.syncPhoneProgress(client, serverId: 's'))
        .thenAnswer((_) async {
          pushStarted.complete();
          await allowPush.future;
          return const SyncResult(synced: 1, failed: 0);
        });
    final logic = DownloadsLogic(
      client: client,
      repository: repo,
      service: service,
      transfer: hook,
      prefs: prefs,
      sync: sync,
      isAnime: (_) => false,
      network: network,
    );
    await logic.start();
    var released = false;
    final closing = logic.close().then((_) => released = true);
    await pushStarted.future.timeout(const Duration(seconds: 3));
    expect(released, false);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(released, false);
    allowPush.complete();
    await closing;
    expect(released, true);
    verify(() => sync.syncPhoneProgress(client, serverId: 's')).called(1);
    await network.events.close();
  });
  test(
    'phone close releases by deadline even if download and flush never settle',
    () async {
      final service = _Service(),
          hook = _Transfer(),
          sync = _Sync(),
          network = _Network();
      final started = Completer<void>(),
          download = Completer<void>(),
          flush = Completer<SyncResult>();
      when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
      when(() => service.activeDownloads).thenReturn({});
      when(() => service.phoneStorageShortfalls).thenReturn({});
      when(() => service.phoneWifiRequired).thenReturn(<String>{});
      when(() => hook.isPaused(any())).thenReturn(false);
      when(
        () => service.downloadItem(
          any(),
          mediaSourceId: any(named: 'mediaSourceId'),
        ),
      ).thenAnswer((_) async {
        started.complete();
        await download.future;
      });
      when(() => sync.syncPhoneProgress(client, serverId: 's'))
          .thenAnswer((_) => flush.future);
      final logic = DownloadsLogic(
        client: client,
        repository: repo,
        service: service,
        transfer: hook,
        prefs: prefs,
        sync: sync,
        isAnime: (_) => false,
        network: network,
      );
      await logic.start();
      await logic.download(const PlayTarget(itemId: 'ep'));
      await started.future;
      final clock = Stopwatch()..start();
      await logic.close();
      expect(clock.elapsed, lessThan(const Duration(seconds: 15)));
      expect(download.isCompleted, false);
      expect(flush.isCompleted, false);
      verify(() => service.suspendPhoneDownloads()).called(1);
      download.complete();
      flush.complete(const SyncResult(synced: 0, failed: 1));
      await Future<void>.delayed(Duration.zero);
      await network.events.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    'watched deletion holds original service and refuses a switched user',
    () async {
      var activeUser = 'a';
      when(() => client.userId).thenAnswer((_) => activeUser);
      final oldRepo = PhoneOfflineRepository(db, 's', userId: 'a');
      final newRepo = PhoneOfflineRepository(db, 's', userId: 'b');
      await prefs.setRemoveWatchedAfterHours(0);
      final now = DateTime.now().add(const Duration(minutes: 1));
      await oldRepo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('ep'),
          serverId: const Value('s'),
          type: const Value('Episode'),
          name: const Value('Episode'),
          downloadStatus: const Value(2),
          downloadedAt: Value(now.subtract(const Duration(days: 1))),
          metadataJson: Value(
            jsonEncode({
              ...raw,
              'UserData': {
                'Played': true,
                'PlaybackPositionTicks': 0,
                'LastPlayedDate': now.toUtc().toIso8601String(),
              },
            }),
          ),
        ),
      );
      final oldService = DownloadService(client, _Notifications())
        ..installPhoneTransfer(oldRepo, _Transfer());
      addTearDown(oldService.dispose);
      final entered = Completer<void>(), release = Completer<void>();
      SyncService.openPhoneWrites(client, repository: oldRepo);
      SyncService.bindPhoneDelete(client, (item, generation) async {
        entered.complete();
        await release.future;
        return oldService.deletePhoneJob(
          item.id,
          expectedGeneration: generation,
          requireSession: true,
        );
      });
      final removal = RemoveWatchedService(
        repository: oldRepo,
        prefs: prefs,
        now: () => now.add(const Duration(minutes: 1)),
        deleteDownload: (item, {required serverId}) async =>
            throw StateError('must not resolve a new service'),
      );
      addTearDown(removal.dispose);
      final running = removal.run(client, serverId: 's');
      await entered.future.timeout(const Duration(seconds: 3));
      activeUser = 'b';
      // Even without a new epoch, the old user's scheduled delete must not run
      // through the now-active client's credentials or service.
      final closing = SyncService.closePhoneWrites(client);
      SyncService.openPhoneWrites(client, repository: newRepo);
      release.complete();
      expect(await running, 0);
      await closing;
      expect(await newRepo.getItem('ep'), isNotNull);
      expect((await newRepo.getItem('ep'))!.parsedMetadata['UserData'], isNull);
    },
  );

  test(
    'delete returns immediately while media segment metadata is stuck',
    () async {
      final dir = await Directory.current.createTemp('.phone-prep-delete-');
      addTearDown(() => dir.delete(recursive: true));
      GetIt.instance.registerSingleton<StoragePathService>(_Storage(dir));
      GetIt.instance.registerSingleton<OfflineRepository>(repo);
      addTearDown(() async {
        await GetIt.instance.unregister<StoragePathService>();
        await GetIt.instance.unregister<OfflineRepository>();
      });
      final hook = _Transfer();
      final full = {
        ...raw,
        'MediaType': 'Video',
        'MediaSources': [
          {'Id': 'source', 'Container': 'mkv', 'Size': 1},
        ],
      };
      when(() => items.getItem('ep', fields: any(named: 'fields')))
          .thenAnswer((_) async => full);
      when(() => hook.prepare(any(), any())).thenAnswer((_) async => null);
      final entered = Completer<void>(),
          release = Completer<List<Map<String, dynamic>>>();
      when(() => items.getMediaSegments('ep')).thenAnswer((_) {
        if (!entered.isCompleted) entered.complete();
        return release.future;
      });
      final service = DownloadService(client, _Notifications())
        ..installPhoneTransfer(repo, hook);
      addTearDown(service.dispose);
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('ep'),
          serverId: const Value('s'),
          type: const Value('Episode'),
          name: const Value('Episode'),
          metadataJson: Value(jsonEncode(full)),
          downloadStatus: const Value(0),
        ),
      );
      final old = service.downloadItem(
        AggregatedItem(id: 'ep', serverId: 's', rawData: full),
      );
      await entered.future.timeout(const Duration(seconds: 5));
      expect(
        await service.deletePhoneJob('ep').timeout(const Duration(seconds: 1)),
        true,
      );
      expect(await repo.getItem('ep'), isNull);
      expect(release.isCompleted, false);
      final next = (await repo.beginJob('ep'))!;
      await repo.inJob(
        next,
        () => repo.upsertItem(
          DownloadedItemsCompanion(
            itemId: const Value('ep'),
            serverId: const Value('s'),
            type: const Value('Episode'),
            name: const Value('new'),
            metadataJson: Value(jsonEncode(full)),
            downloadStatus: const Value(2),
          ),
        ),
      );
      release.complete([]);
      await old;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((await repo.getItem('ep'))!.jobGeneration, next.generation);
      expect((await repo.getItem('ep'))!.name, 'new');
    },
  );

  for (final installFirst in [false, true]) {
    test(
      'phone recovery preserves assembled checkpoint, install first=$installFirst',
      () async {
        final work = await Directory.current.createTemp('.phone-recovery-');
        addTearDown(() => work.delete(recursive: true));
        final video = File('${work.path}/assembled.mkv');
        await video.writeAsBytes([1, 2]);
        await repo.upsertItem(
          DownloadedItemsCompanion(
            itemId: const Value('ep'),
            serverId: const Value('s'),
            type: const Value('Episode'),
            name: const Value('Episode'),
            downloadStatus: const Value(1),
            localFilePath: Value(video.path),
            fileSizeBytes: const Value(2),
            metadataJson: Value(
              jsonEncode({...raw, evSegmentedDownloadKey: true}),
            ),
          ),
        );
        GetIt.instance.registerSingleton<OfflineRepository>(repo);
        addTearDown(() => GetIt.instance.unregister<OfflineRepository>());
        final service = DownloadService(
          client,
          _Notifications(),
          deferPhoneRecovery: true,
        );
        addTearDown(service.dispose);
        if (installFirst) service.installPhoneTransfer(repo, _Transfer());
        final legacy = service.recoverIncompleteDownloads();
        if (!installFirst) {
          await Future<void>.delayed(Duration.zero);
          expect(await video.exists(), true);
          service.installPhoneTransfer(repo, _Transfer());
        }
        final phone = service.recoverPhoneSegmentTasks();
        expect(identical(legacy, phone), true);
        await Future.wait([legacy, phone]);
        expect(await video.exists(), true);
        expect((await repo.getItem('ep'))!.downloadStatus, 1);
      },
    );
  }
  test(
    'null hook recovery keeps original Moonfin path even for phone metadata',
    () async {
      final work = await Directory.current.createTemp('.legacy-recovery-');
      addTearDown(() => work.delete(recursive: true));
      final video = File('${work.path}/old.mkv');
      await video.writeAsBytes([1, 2]);
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('legacy'),
          serverId: const Value('s'),
          type: const Value('Movie'),
          name: const Value('old'),
          metadataJson: Value(jsonEncode({'EmbyViewSegmentedDownload': true})),
          downloadStatus: const Value(1),
          localFilePath: Value(video.path),
        ),
      );
      GetIt.instance.registerSingleton<OfflineRepository>(repo);
      addTearDown(() => GetIt.instance.unregister<OfflineRepository>());
      final service = DownloadService(client, _Notifications());
      addTearDown(service.dispose);
      await service.recoverIncompleteDownloads();
      expect((await repo.getItem('legacy'))!.downloadStatus, 0);
      expect(await video.exists(), false);
    },
  );
}
