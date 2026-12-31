import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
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
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/downloads/phone_foreground.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/downloads/segmented_transfer.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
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

  group('background download settings', () {
    final calls = <String>[];

    DownloadsLogic makeLogic(
      Future<bool> Function() openSettings,
      Future<bool> Function() openApp,
    ) {
      calls.clear();
      final logic = DownloadsLogic(
        client: client,
        repository: repo,
        service: _Service(),
        transfer: _Transfer(),
        prefs: prefs,
        sync: _Sync(),
        isAnime: (_) => false,
        backgroundDownloadAdapter: PhoneBackgroundDownloadAdapter(
          isSupported: () => true,
          openBatterySettings: () {
            calls.add('battery');
            return openSettings();
          },
          openNotificationSettings: () {
            calls.add('notifications');
            return openSettings();
          },
          openAppSettings: () {
            calls.add('app');
            return openApp();
          },
        ),
      );
      addTearDown(logic.dispose);
      return logic;
    }

    test('channel errors fall back to app details', () async {
      final logic = makeLogic(
        () async => throw PlatformException(code: 'unavailable'),
        () async => true,
      );
      expect(await logic.openBatteryOptimizationSettings(), isTrue);
      expect(await logic.openNotificationSettings(), isTrue);
      expect(calls, ['battery', 'app', 'notifications', 'app']);
    });

    test('returns false when app details also fail to open', () async {
      final logic = makeLogic(
        () async => false,
        () async => throw MissingPluginException(),
      );
      expect(await logic.openBatteryOptimizationSettings(), isFalse);
      expect(await logic.openNotificationSettings(), isFalse);
      expect(calls, ['battery', 'app', 'notifications', 'app']);
    });

    test('returns false when both channel calls throw', () async {
      final logic = makeLogic(
        () => throw MissingPluginException(),
        () async => throw PlatformException(code: 'unavailable'),
      );
      expect(await logic.openBatteryOptimizationSettings(), isFalse);
      expect(await logic.openNotificationSettings(), isFalse);
      expect(calls, ['battery', 'app', 'notifications', 'app']);
    });

    test('successful launches skip app details', () async {
      final logic = makeLogic(() async => true, () async => false);
      expect(await logic.openBatteryOptimizationSettings(), isTrue);
      expect(await logic.openNotificationSettings(), isTrue);
      expect(calls, ['battery', 'notifications']);
    });
  });

  for (final failure in [false, true]) {
    test('queue waits for timeout restoration, read failure=$failure', () async {
      final service = _Service(), hook = _Transfer(), network = _Network();
      final pending = Completer<List<String>>();
      final started = <String>[];
      when(() => service.activeDownloads).thenReturn({});
      when(() => service.phoneStorageShortfalls).thenReturn({});
      when(() => service.phoneWifiRequired).thenReturn({});
      when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
      when(() => hook.isPaused(any())).thenReturn(false);
      when(() => service.downloadItem(any(), mediaSourceId: any(named: 'mediaSourceId')))
          .thenAnswer((call) async {
        final id = (call.positionalArguments.first as AggregatedItem).id;
        started.add(id);
        await repo.updateDownloadStatus(id, 2);
      });
      when(() => items.getItem('70118')).thenAnswer((_) async => {
        'Id': '70118', 'Name': '走向共和开头', 'Type': 'Episode',
      });
      await repo.upsertItem(DownloadedItemsCompanion(
        itemId: const Value('70119'), serverId: const Value('s'),
        type: const Value('Episode'), name: const Value('走向共和结尾'),
        downloadStatus: const Value(1),
        metadataJson: const Value('{"EmbyViewDownloadQueued":true}'),
      ));
      final logic = DownloadsLogic(
        client: client, repository: repo, service: service, transfer: hook,
        prefs: prefs, sync: _Sync(), isAnime: (_) => false, network: network,
        readTimeouts: () => pending.future,
      );
      addTearDown(() async {
        logic.dispose();
        await network.events.close();
      });
      final boot = logic.start();
      await logic.download(const PlayTarget(itemId: '70118'));
      await Future<void>.delayed(Duration.zero);
      expect(started, isEmpty);
      if (failure) {
        pending.completeError(StateError('channel unavailable'));
      } else {
        pending.complete([PhoneForeground.key(repo, '70119')]);
      }
      await boot;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(started, unorderedEquals(['70118', if (failure) '70119']));
      verify(() => service.recoverPhoneSegmentTasks()).called(1);
      expect(network.events.hasListener, isTrue);
    });
  }

  test('A3-2c disk bytes survive restart/offline pause and drive cards and capacity', () async {
    final dir = await Directory.current.createTemp('.a32c-retained-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/media.mkv';
    final parts = SegmentedTransfer.partsFor(path)..createSync();
    File('${parts.path}/0.part').writeAsBytesSync(List.filled(40, 1));
    File('${parts.path}/40.evpart-1-1.pending').writeAsBytesSync(List.filled(7, 1));
    File('${parts.path}/manifest.json').writeAsStringSync('{}');
    final native = File('${dir.path}/native-prefix')..writeAsBytesSync(List.filled(13, 1));
    final resumeData = bgd.ResumeData(bgd.DownloadTask(
      taskId: 'evpart-1-2', url: 'https://fixture.test/media',
      group: SegmentedTransfer.group,
      metaData: jsonEncode({'savePath': '${parts.path}/40.evpart-1-2.pending',
        'EmbyViewJobGeneration': 0, 'EmbyViewJobServerId': 's'}),
    ), native.path, 13);
    await repo.upsertItem(DownloadedItemsCompanion(
      itemId: const Value('ep'), serverId: const Value('s'),
      type: const Value('Episode'), name: const Value('Episode'),
      downloadStatus: const Value(1), localFilePath: Value(path),
      fileSizeBytes: const Value(100), downloadProgress: const Value(0.95),
      metadataJson: Value(jsonEncode({...raw, evSegmentedDownloadKey: true,
        'EmbyViewDownloadPaused': true})),
    ));
    final otherPath = '${dir.path}/other.mkv';
    File(otherPath).writeAsBytesSync(List.filled(10, 1));
    File('${dir.path}/other_sub_en.srt').writeAsBytesSync(List.filled(3, 1));
    await db.into(db.downloadedItems).insert(DownloadedItemsCompanion(
      itemId: const Value('other'), serverId: const Value('other-server'),
      type: const Value('Movie'), name: const Value('Other'),
      downloadStatus: const Value(2), localFilePath: Value(otherPath),
      fileSizeBytes: const Value(9000),
      metadataJson: const Value('{}'),
    ));
    final service = _Service(), hook = _Transfer();
    when(() => service.activeDownloads).thenReturn({});
    when(() => service.phoneStorageShortfalls).thenReturn({});
    when(() => hook.isPaused(any())).thenReturn(false);
    DownloadsLogic makeLogic() => DownloadsLogic(client: client, repository: repo,
      service: service, transfer: hook, prefs: prefs, sync: _Sync(),
      isAnime: (_) => false, readNativeResumeData: () async => [resumeData]);
    var logic = makeLogic();
    await logic.refresh();
    expect(logic.statusFor('ep')!.retainedBytes, 60); // 40 + 7 + 13 on disk
    expect(logic.statusFor('ep')!.progress, 0.53); // same range counted once
    expect(logic.statusFor('ep')!.status, PhoneDownloadStatus.paused);
    expect(logic.usedBytes, 73); // includes other-server media and subtitles
    expect(logic.categoryBytes[DownloadCategory.series], 60);
    expect(logic.categoryBytes[DownloadCategory.movie], 13);
    expect(logic.statusFor('other'), isNull);
    logic.dispose();
    logic = makeLogic();
    addTearDown(logic.dispose);
    File('${parts.path}/40.evpart-1-1.pending').deleteSync();
    native.writeAsBytesSync(List.filled(20, 1));
    await logic.refresh();
    expect(logic.statusFor('ep')!.retainedBytes, 60);
    expect(logic.statusFor('ep')!.progress, 0.60);
    expect(logic.usedBytes, 73);
    // Disappeared files never keep a persisted progress estimate alive.
    File('${parts.path}/0.part').deleteSync();
    native.deleteSync();
    await logic.refresh();
    expect(logic.statusFor('ep')!.retainedBytes, 0);
    expect(logic.statusFor('ep')!.progress, 0);
    expect(logic.usedBytes, 13);
  });

  test('A3-2c clearWatched wakes only storage failures and preserves pending watches', () async {
    final service = _Service(), hook = _Transfer();
    when(() => service.activeDownloads).thenReturn({});
    when(() => service.phoneStorageShortfalls).thenReturn({});
    when(() => service.phoneWifiRequired).thenReturn(<String>{});
    when(() => hook.isPaused(any())).thenReturn(false);
    when(() => service.deletePhoneJob(any())).thenAnswer((call) async {
      await repo.deleteItem(call.positionalArguments.first as String);
      return true;
    });
    final started = <String>[];
    when(() => service.downloadItem(any(), mediaSourceId: any(named: 'mediaSourceId')))
      .thenAnswer((call) async {
        final id = (call.positionalArguments.first as AggregatedItem).id;
        started.add(id);
        await repo.updateDownloadStatus(id, 2);
      });
    Future<void> add(String id, {int status = 2, bool watched = false,
      bool synced = true, bool paused = false, bool storage = false,
      String server = 's', bool wifi = false}) async {
      await db.into(db.downloadedItems).insert(DownloadedItemsCompanion(
        itemId: Value(id), serverId: Value(server), type: const Value('Movie'),
        name: Value(id), downloadStatus: Value(status), progressSynced: Value(synced),
        errorMessage: status == 3 ? const Value('failure') : const Value(null),
        metadataJson: Value(jsonEncode({'Id': id, 'Type': 'Movie',
          'UserData': {'Played': watched},
          if (storage) 'EmbyViewDownloadShortfall': 100,
          if (paused) 'EmbyViewDownloadPaused': true,
          if (wifi) 'EmbyViewDownloadWifi': true,
        })),
      ));
    }
    await add('watched', watched: true);
    await add('unwatched');
    await add('pending-watch', watched: true, synced: false);
    await add('foreign-watch', watched: true, server: 'other-server');
    await add('space', status: 3, storage: true);
    await add('space-wifi', status: 3, storage: true, wifi: true);
    await add('paused', status: 3, storage: true, paused: true);
    await add('network-failure', status: 3);
    await prefs.setRemoveWatchedAfterHours(-1); // manual cleanup still works
    final logic = DownloadsLogic(client: client, repository: repo,
      service: service, transfer: hook, prefs: prefs, sync: _Sync(), isAnime: (_) => false, network: _Network());
    addTearDown(logic.dispose);
    when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
    await logic.start();
    expect(await logic.clearWatched(), 1);
    verify(() => service.deletePhoneJob('watched')).called(1);
    expect(await repo.getItem('watched'), isNull);
    expect(await repo.getItem('unwatched'), isNotNull);
    expect(await repo.getItem('pending-watch'), isNotNull);
    expect(await PhoneOfflineRepository(db, 'other-server').getItem('foreign-watch'), isNotNull);
    expect(started, ['space']);
    expect((await repo.getItem('space-wifi'))!.downloadStatus, 0);
    expect((await repo.getItem('space-wifi'))!.errorMessage, isNull);
    expect(logic.statusFor('space-wifi')!.status, PhoneDownloadStatus.waitingWifi);
    expect((await repo.getItem('paused'))!.downloadStatus, 3);
    expect((await repo.getItem('network-failure'))!.downloadStatus, 3);
    expect(await logic.clearWatched(), 0);
  });

  test('拒绝下载时保留原提示，不提供查看队列操作', () async {
    final logic = DownloadsLogic(
      client: client,
      repository: repo,
      service: _Service(),
      transfer: _Transfer(),
      prefs: prefs,
      sync: _Sync(),
      isAnime: (_) => false,
      canDownload: () => false,
    );
    addTearDown(logic.dispose);
    const target = PlayTarget(itemId: 'ep');
    for (final request in [logic.download, logic.enqueueWhenWifi]) {
      final result = await request(target);
      expect(result.status, DownloadResultStatus.failed);
      expect(result.message, '当前用户没有下载权限');
      expect(result.isAdded, isFalse);
    }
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
      const target = PlayTarget(itemId: 'ep');
      final waiting = await logic.enqueueWhenWifi(target);
      expect(waiting.status, DownloadResultStatus.waitingWifi);
      expect(waiting.message, '已加入下载 · 等 Wi-Fi');
      expect(waiting.isAdded, isTrue);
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

      final complete = await logic.download(target);
      expect(complete.status, DownloadResultStatus.alreadyDownloaded);
      expect(complete.message, '已下载');
      expect(complete.isAdded, isFalse);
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
      final queued = await logic.download(target);
      expect(queued.status, DownloadResultStatus.queued);
      expect(queued.message, '已加入下载');
      expect(queued.isAdded, isTrue);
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
      when(() => hook.isPaused(any())).thenReturn(false);
      await prefs.setRemoveWatchedAfterHours(0);
      await repo.upsertItem(DownloadedItemsCompanion(
        itemId: const Value('auto-space'), serverId: const Value('s'),
        type: const Value('Movie'), name: const Value('Auto space retry'),
        downloadStatus: const Value(3),
        metadataJson: Value(jsonEncode({'Id': 'auto-space', 'Type': 'Movie',
          'EmbyViewDownloadShortfall': 100, 'EmbyViewDownloadWifi': true})),
      ));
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
      expect((await repo.getItem('auto-space'))!.downloadStatus, 0);
      expect(logic.statusFor('auto-space')!.status, PhoneDownloadStatus.waitingWifi);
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

  test('watched deletion preserves a file if progress arrives after the final read', () async {
    final dir = await Directory.systemTemp.createTemp('watched-delete-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/episode.mkv')..writeAsStringSync('fixture');
    final scoped = PhoneOfflineRepository(db, 's', userId: 'a');
    when(() => client.userId).thenReturn('a');
    await prefs.setRemoveWatchedAfterHours(0);
    final played = DateTime.now().toUtc().add(const Duration(minutes: 1));
    await scoped.upsertItem(
      DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('s'),
        type: const Value('Episode'),
        name: const Value('Episode'),
        downloadStatus: const Value(2),
        localFilePath: Value(file.path),
        downloadedAt: Value(played.subtract(const Duration(days: 1))),
        metadataJson: Value(
          jsonEncode({
            ...raw,
            'UserData': {
              'Played': true,
              'LastPlayedDate': played.toIso8601String(),
            },
          }),
        ),
      ),
    );
    final service = DownloadService(client, _Notifications())
      ..installPhoneTransfer(scoped, _Transfer(), storage: _Storage(dir));
    addTearDown(service.dispose);
    SyncService.openPhoneWrites(client, repository: scoped);
    SyncService.bindPhoneDelete(client, (item, generation) async {
      await scoped.updatePlaybackPosition(item.id, 42);
      return service.deletePhoneJob(
        item.id,
        expectedGeneration: generation,
        requireSession: true,
      );
    });
    final removal = RemoveWatchedService(
      repository: scoped,
      prefs: prefs,
      now: () => played.add(const Duration(hours: 1)),
      deleteDownload: (item, {required serverId}) async =>
          fail('wrong account'),
    );
    addTearDown(removal.dispose);
    expect(await removal.run(client, serverId: 's'), 0);
    expect(await file.readAsString(), 'fixture');
    expect(await scoped.generation('ep'), 0);
    expect((await scoped.getItem('ep'))!.playbackPositionTicks, 42);
    final first = (await scoped.getUnsyncedProgress()).single;
    expect(
      await scoped.commitPhoneProgress(first, 42, first.metadataJson),
      isTrue,
    );

    // Both accounts share the file, but only the owner sees their progress.
    final second = PhoneOfflineRepository(db, 's', userId: 'b');
    await second.updatePlaybackPosition('ep', 84);
    expect(await scoped.getUnsyncedProgress(), isEmpty);
    Future<bool> remove() => service.deletePhoneJob(
      'ep',
      expectedGeneration: 0,
      requireSession: true,
    );
    expect(await remove(), isFalse);
    expect(await file.exists(), isTrue);
    final last = (await second.getUnsyncedProgress()).single;
    expect(
      await second.commitPhoneProgress(last, 84, last.metadataJson),
      isTrue,
    );
    expect(await remove(), isTrue);
    expect(await file.exists(), isFalse);
  });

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

  test(
    '4a: active download progress and storage usage advance with live DownloadProgress',
    () async {
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('mv-live'),
          serverId: const Value('s'),
          type: const Value('Movie'),
          name: const Value('测试影片'),
          downloadStatus: const Value(1),
          fileSizeBytes: const Value(1000 * 1000 * 1000),
          metadataJson: Value(
            jsonEncode({
              'Id': 'mv-live',
              'Name': '测试影片',
              'Type': 'Movie',
              'EmbyViewDownloadQueued': true,
            }),
          ),
        ),
      );
      final service = _Service(), hook = _Transfer();
      var activeMap = <String, DownloadProgress>{
        'mv-live': const DownloadProgress(
          itemId: 'mv-live',
          fileName: 'media.mkv',
          progress: 0.42,
          bytesReceived: 420 * 1000 * 1000,
          totalBytes: 1000 * 1000 * 1000,
          bytesPerSecond: 74 * 1024 * 1024,
        ),
      };
      when(() => service.activeDownloads).thenAnswer((_) => activeMap);
      when(() => service.phoneStorageShortfalls).thenReturn({});
      when(() => hook.isPaused(any())).thenReturn(false);

      final logic = DownloadsLogic(
        client: client,
        repository: repo,
        service: service,
        transfer: hook,
        prefs: prefs,
        sync: _Sync(),
        isAnime: (_) => false,
      );
      addTearDown(logic.dispose);

      await logic.refresh();
      var entry = logic.statusFor('mv-live')!;
      expect(entry.status, PhoneDownloadStatus.downloading);
      expect(entry.progress, closeTo(0.42, 0.001));
      expect(entry.bytes, 420 * 1000 * 1000);
      expect(logic.usedBytes, 420 * 1000 * 1000);
      expect(logic.categoryBytes[DownloadCategory.movie], 420 * 1000 * 1000);

      // Advance live progress further.
      activeMap = {
        'mv-live': const DownloadProgress(
          itemId: 'mv-live',
          fileName: 'media.mkv',
          progress: 0.85,
          bytesReceived: 850 * 1000 * 1000,
          totalBytes: 1000 * 1000 * 1000,
          bytesPerSecond: 74 * 1024 * 1024,
        ),
      };
      await logic.refresh();
      entry = logic.statusFor('mv-live')!;
      expect(entry.progress, closeTo(0.85, 0.001));
      expect(entry.bytes, 850 * 1000 * 1000);
      expect(logic.usedBytes, 850 * 1000 * 1000);

      // Pausing falls back strictly to retained bytes on disk (0 here).
      when(() => hook.isPaused('mv-live')).thenReturn(true);
      await logic.refresh();
      entry = logic.statusFor('mv-live')!;
      expect(entry.status, PhoneDownloadStatus.paused);
      expect(entry.progress, 0);
      expect(logic.usedBytes, 0);
    },
  );

  test(
    '4b: non-segmented physical disk shortfall records shortfallBytes and Chinese error without path',
    () async {
      final work = await Directory.current.createTemp('.r4-4b-space-');
      addTearDown(() => work.delete(recursive: true));
      await prefs.set(UserPreferences.downloadStorageLimitMb, 0);

      final hugeBytes = 100 * 1024 * 1024 * 1024 * 1024; // 100 TB
      final raw = {
        'Id': 'mv-huge',
        'Name': '超大影片',
        'Type': 'Movie',
        'MediaSources': [
          {'Id': 'src-1', 'Size': hugeBytes, 'Container': 'mkv'},
        ],
      };
      when(
        () => items.getItem('mv-huge', fields: any(named: 'fields')),
      ).thenAnswer((_) async => raw);

      final hook = _Transfer();
      when(
        () => hook.prepare(any(), any()),
      ).thenAnswer((_) async => null);

      GetIt.instance.registerSingleton<StoragePathService>(_Storage(work));
      GetIt.instance.registerSingleton<OfflineRepository>(repo);
      addTearDown(() async {
        await GetIt.instance.unregister<StoragePathService>();
        await GetIt.instance.unregister<OfflineRepository>();
      });

      final service = DownloadService(
        client,
        _Notifications(),
        deferPhoneRecovery: true,
      );
      addTearDown(service.dispose);
      service.installPhoneTransfer(repo, hook);

      await service.downloadItem(
        AggregatedItem(id: 'mv-huge', serverId: 's', rawData: raw),
      );

      final shortfall = service.phoneStorageShortfalls['mv-huge'];
      expect(shortfall, isNotNull);
      expect(shortfall!, greaterThan(0));
      final progress = service.activeDownloads['mv-huge'];
      expect(progress?.error, isNotNull);
      expect(progress!.error!, startsWith('空间不足 · 差 '));
      expect(progress.error!, endsWith(' GB'));
      expect(progress.error!, isNot(contains(work.path)));
      expect(progress.error!, isNot(contains('Not enough')));
    },
  );
}
