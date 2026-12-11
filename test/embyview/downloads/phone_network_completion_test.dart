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
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/repositories/offline_repository.dart';
import 'package:moonfin/data/services/background_download_coordinator.dart';
import 'package:moonfin/data/services/download_notification_service.dart';
import 'package:moonfin/data/services/download_service.dart';
import 'package:moonfin/data/services/storage_path_service.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends Mock implements MediaServerClient {}

class _Items extends Mock implements ItemsApi {}

class _Hook extends Mock implements PhoneTransferHook {}

class _Sync extends Mock implements SyncService {}

class _Network implements PhoneNetworkMonitor {
  final events = StreamController<PhoneNetworkKind>.broadcast(sync: true);
  @override
  Future<PhoneNetworkKind> currentNetwork() async => PhoneNetworkKind.wifi;
  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => events.stream;
}

class _Notifications extends Mock implements DownloadNotificationService {
  final finished = Completer<void>();
  @override
  Future<void> requestPermissionIfNeeded() async {}
  @override
  Future<void> dismiss() async {}
  @override
  Future<void> showComplete({
    required String itemName,
    int batchTotal = 0,
    String? batchSeries,
  }) async {
    if (!finished.isCompleted) finished.complete();
  }
}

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

class _Coordinator extends BackgroundDownloadCoordinator {
  _Coordinator(UserPreferences prefs) : super(prefs);
  late void Function(bgd.TaskStatusUpdate) status;
  late void Function(bgd.TaskProgressUpdate) progress;
  @override
  Future<void> ensureInitialized() async {}
  @override
  Future<void> configureMaximumConcurrentDownloads() async {}
  @override
  void attach({
    required void Function(bgd.TaskStatusUpdate) statusHandler,
    required void Function(bgd.TaskProgressUpdate) progressHandler,
  }) {
    status = statusHandler;
    progress = progressHandler;
  }
}

// Exercise the real plugin Dart API and native method calls without a device
// or persistent plugin files outside the test workspace.
class _PluginStorage extends Mock implements bgd.PersistentStorage {
  final records = <String, bgd.TaskRecord>{};
  bgd.ResumeData? resumeData;
  @override
  Future<void> initialize() async {}
  @override
  Future<List<bgd.TaskRecord>> retrieveAllTaskRecords() async =>
      records.values.toList();
  @override
  Future<bgd.TaskRecord?> retrieveTaskRecord(String id) async => records[id];
  @override
  Future<void> storeTaskRecord(bgd.TaskRecord record) async {
    records[record.task.taskId] = record;
  }

  @override
  Future<void> removeTaskRecord(String? id) async {
    records.remove(id);
  }

  @override
  Future<List<bgd.Task>> retrieveAllPausedTasks() async => [];
  @override
  Future<bgd.Task?> retrievePausedTask(String id) async => null;
  @override
  Future<void> removePausedTask(String? id) async {}
  @override
  Future<bgd.ResumeData?> retrieveResumeData(String id) async => resumeData;
}

class _Repository extends PhoneOfflineRepository {
  _Repository(super.db, super.serverId);
  Completer<void>? registering, allowRegistration;
  @override
  Future<void> setLocalFilePath(String id, String path, {int? fileSize}) async {
    if (fileSize != null && fileSize > 0 && registering != null) {
      registering!.complete();
      await allowRegistration!.future;
    }
    await super.setLocalFilePath(id, path, fileSize: fileSize);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('com.bbflight.background_downloader');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final pluginStorage = _PluginStorage();
  final calls = <MethodCall>[];
  final tasks = <String, bgd.Task>{};
  const mediaBytes = [0x1a, 0x45, 0xdf, 0xa3];
  late Directory root;
  late OfflineDatabase db;
  late _Repository repo;
  late DownloadService service;
  late _Coordinator coordinator;
  late _Notifications notifications;
  late _Client client;
  late UserPreferences prefs;
  late Completer<bgd.Task> enqueued;
  Completer<void>? pauseEntered, allowPause;
  const raw = {
    'Id': 'ep',
    'Type': 'Movie',
    'MediaType': 'Video',
    'Name': 'Fixture',
    'MediaSources': [
      {'Id': 'source', 'Container': 'mkv', 'Size': 4},
    ],
  };

  setUpAll(() async {
    registerFallbackValue(
      AggregatedItem(id: 'fallback', serverId: 's', rawData: {}),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (_) async => ['wifi'],
    );
    bgd.FileDownloader(persistentStorage: pluginStorage);
    await bgd.FileDownloader().ready;
  });

  setUp(() async {
    root = await Directory.current.createTemp('.phone-network-');
    db = OfflineDatabase(NativeDatabase.memory());
    repo = _Repository(db, 's');
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    await prefs.set(UserPreferences.downloadWifiOnly, false);
    client = _Client();
    final items = _Items(), hook = _Hook();
    when(() => client.itemsApi).thenReturn(items);
    when(() => client.serverType).thenReturn(ServerType.emby);
    when(() => client.baseUrl).thenReturn('https://fixture.test');
    when(() => client.accessToken).thenReturn('fixture');
    when(() => items.getItem('ep', fields: any(named: 'fields')))
        .thenAnswer((_) async => Map.of(raw));
    when(() => items.getMediaSegments('ep')).thenAnswer((_) async => []);
    when(() => hook.prepare(any(), any())).thenAnswer((_) async => null);
    when(() => hook.isPaused(any())).thenReturn(false);
    coordinator = _Coordinator(prefs);
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
    GetIt.instance.registerSingleton<OfflineRepository>(repo);
    GetIt.instance.registerSingleton<StoragePathService>(_Storage(root));
    GetIt.instance.registerSingleton<BackgroundDownloadCoordinator>(
      coordinator,
    );
    enqueued = Completer<bgd.Task>();
    pauseEntered = allowPause = null;
    calls.clear();
    tasks.clear();
    pluginStorage.records.clear();
    pluginStorage.resumeData = null;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    messenger.setMockMethodCallHandler(native, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'enqueue':
          final task = bgd.Task.createFromJsonString(
            (call.arguments as List).first as String,
          );
          tasks[task.taskId] = task;
          if (!enqueued.isCompleted) enqueued.complete(task);
          return true;
        case 'taskForId':
          final task = tasks[call.arguments];
          return task == null ? null : jsonEncode(task.toJson());
        case 'allTasks':
          return tasks.values
              .where((t) => call.arguments == null || t.group == call.arguments)
              .map((t) => jsonEncode(t.toJson()))
              .toList();
        case 'pause':
          pauseEntered?.complete();
          await allowPause?.future;
          return true;
        case 'cancelTasksWithIds':
          return true;
      }
      return null;
    });
    notifications = _Notifications();
    service = DownloadService(client, notifications)
      ..installPhoneTransfer(repo, hook);
  });

  tearDown(() async {
    if (service.activeDownloads.values.any((p) => p.isComplete)) {
      await notifications.finished.future.timeout(const Duration(seconds: 3));
    }
    service.dispose();
    await Future<void>.delayed(Duration.zero);
    await GetIt.instance.reset();
    await db.close();
    await root.delete(recursive: true);
  });

  Future<void> finish(bgd.Task task, {void Function()? beforeCallback}) async {
    final file = File(await task.filePath());
    await file.parent.create(recursive: true);
    await file.writeAsBytes(mediaBytes);
    beforeCallback?.call();
    coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.complete));
  }

  Future<void> pumpEvents() =>
      Future<void>.delayed(const Duration(milliseconds: 40));
  List<MethodCall> mutations() => calls
      .where((c) => ['pause', 'cancelTasksWithIds'].contains(c.method))
      .toList();

  for (final timing in [
    'before callback',
    'after callback',
    'registering file',
    'after complete',
  ]) {
    test('disconnect $timing keeps complete native file and row', () async {
      if (timing == 'registering file') {
        repo.registering = Completer<void>();
        repo.allowRegistration = Completer<void>();
      }
      final run = service.downloadItem(
        AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
      );
      final task = await enqueued.future;
      coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.running));
      calls.clear();
      await finish(
        task,
        beforeCallback: timing == 'before callback'
            ? () => service.setPhoneNetworkBlocked('ep', true)
            : null,
      );
      if (timing == 'after callback')
        service.setPhoneNetworkBlocked('ep', true);
      if (timing == 'registering file') {
        await repo.registering!.future;
        service.setPhoneNetworkBlocked('ep', true);
        repo.allowRegistration!.complete();
      }
      await run;
      if (timing == 'after complete')
        service.setPhoneNetworkBlocked('ep', true);
      await pumpEvents();
      final row = (await repo.getItem('ep'))!;
      expect(row.downloadStatus, 2);
      expect(await File(row.localFilePath!).readAsBytes(), mediaBytes);
      expect(mutations(), isEmpty);
    });
  }

  test(
    'reconnect during pending native pause resumes only after paused callback',
    () async {
      final run = service.downloadItem(
        AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
      );
      final task = await enqueued.future;
      coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.running));
      pauseEntered = Completer<void>();
      allowPause = Completer<void>();
      service.setPhoneNetworkBlocked('ep', true);
      await pauseEntered!.future;
      service.setPhoneNetworkBlocked('ep', false);
      allowPause!.complete();
      await pumpEvents();
      expect(calls.where((c) => c.method == 'enqueue').length, 1);
      pluginStorage.resumeData = bgd.ResumeData(
        task,
        'partial-fixture',
        2,
        'etag',
      );
      coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.paused));
      await pumpEvents();
      final resumed = calls.where((c) => c.method == 'enqueue').toList();
      expect(resumed.length, 2);
      expect((resumed.last.arguments as List)[3], 2);
      expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
      await finish(task);
      await run;
    },
  );

  test(
    'recovery never cancels completed or validated finalizing native workers',
    () async {
      for (final status in [1, 2]) {
        final file = File('${root.path}/$status.mkv');
        await file.writeAsBytes(mediaBytes);
        final task = bgd.DownloadTask(
          taskId: 'done-$status',
          url: 'https://fixture.test/file',
          baseDirectory: bgd.BaseDirectory.root,
          directory: root.path.substring(1),
          filename: '$status.mkv',
          group: BackgroundDownloadCoordinator.mediaGroup,
          metaData: jsonEncode({
            'itemId': 'done-$status',
            'EmbyViewJobGeneration': 1,
          }),
        );
        tasks[task.taskId] = task;
        pluginStorage.records[task.taskId] = bgd.TaskRecord(
          task,
          status == 2 ? bgd.TaskStatus.complete : bgd.TaskStatus.running,
          1,
          4,
        );
        await repo.beginJob(task.taskId);
        await repo.upsertItem(
          DownloadedItemsCompanion(
            itemId: Value(task.taskId),
            serverId: const Value('s'),
            type: const Value('Movie'),
            name: const Value('Fixture'),
            metadataJson: Value(jsonEncode({...raw, 'Id': task.taskId})),
            jobGeneration: const Value(1),
            localFilePath: Value(file.path),
            fileSizeBytes: const Value(4),
            downloadStatus: Value(status),
          ),
        );
        expect(await task.filePath(), file.path);
        expect((await repo.getItem(task.taskId))!.localFilePath, file.path);
      }
      await service.recoverPhoneSegmentTasks();
      await pumpEvents();
      expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
      expect(await File('${root.path}/1.mkv').length(), 4);
      expect(await File('${root.path}/2.mkv').length(), 4);
      expect((await repo.getItem('done-1'))!.downloadStatus, 2);
    },
  );

  test('late progress and failure cannot downgrade or delete a completed phone row', () async {
    final run = service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    final task = await enqueued.future;
    await finish(task);
    await run;
    final row = (await repo.getItem('ep'))!;
    await repo.updateDownloadStatus('ep', 1, progress: 0.99);
    coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.failed));
    await pumpEvents();
    expect((await repo.getItem('ep'))!.downloadStatus, 2);
    expect(await File(row.localFilePath!).exists(), true);
  });

  test('native cancellation after publishing bytes still validates and commits the file', () async {
    final run = service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    final task = await enqueued.future;
    final file = File(await task.filePath());
    await file.parent.create(recursive: true);
    await file.writeAsBytes(mediaBytes);
    service.setPhoneNetworkBlocked('ep', true);
    coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.canceled));
    await run;
    expect((await repo.getItem('ep'))!.downloadStatus, 2);
    expect(await file.readAsBytes(), mediaBytes);
  });

  test(
    'late failure of a pre-upgrade task cannot delete a completed phone file',
    () async {
      final file = File('${root.path}/legacy.mkv');
      await file.writeAsBytes(mediaBytes);
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('legacy'),
          serverId: const Value('s'),
          type: const Value('Movie'),
          name: const Value('Fixture'),
          metadataJson: const Value('{}'),
          localFilePath: Value(file.path),
          fileSizeBytes: const Value(4),
          downloadStatus: const Value(2),
        ),
      );
      final task = bgd.DownloadTask(
        url: 'https://fixture.test/file',
        metaData: jsonEncode({'itemId': 'legacy', 'savePath': file.path}),
      );
      coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.failed));
      await pumpEvents();
      expect((await repo.getItem('legacy'))!.downloadStatus, 2);
      expect(await file.readAsBytes(), mediaBytes);
    },
  );

  test('recovery cannot cancel a transfer owned by this service', () async {
    final run = service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    final task = await enqueued.future;
    calls.clear();
    await service.recoverPhoneSegmentTasks();
    await pumpEvents();
    expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
    await finish(task);
    await run;
  });

  test('restoring the network does not undo a manual pause', () async {
    final run = service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    final task = await enqueued.future;
    when(() => service.phoneTransferHook!.isPaused('ep')).thenReturn(true);
    await service.setPhonePaused('ep', true);
    pluginStorage.resumeData = bgd.ResumeData(
      task,
      'partial-fixture',
      2,
      'etag',
    );
    coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.paused));
    service.setPhoneNetworkBlocked('ep', true);
    service.setPhoneNetworkBlocked('ep', false);
    await pumpEvents();
    expect(calls.where((c) => c.method == 'enqueue').length, 1);
    when(() => service.phoneTransferHook!.isPaused('ep')).thenReturn(false);
    await service.setPhonePaused('ep', false);
    expect(calls.where((c) => c.method == 'enqueue').length, 2);
    await finish(task);
    await run;
  });

  for (final wifiOnly in [false, true]) {
    test(
      'page logic pauses native transfer and resumes saved offset, Wi-Fi only=$wifiOnly',
      () async {
        await prefs.set(UserPreferences.downloadWifiOnly, wifiOnly);
        final sync = _Sync(), network = _Network();
        when(() => sync.syncPhoneProgress(client, serverId: 's'))
            .thenAnswer((_) async => const SyncResult(synced: 0, failed: 0));
        final logic = DownloadsLogic(
          client: client,
          repository: repo,
          service: service,
          transfer: service.phoneTransferHook!,
          prefs: prefs,
          sync: sync,
          isAnime: (_) => false,
          network: network,
        );
        await logic.start();
        addTearDown(() async {
          logic.dispose();
          await network.events.close();
        });
        final run = service.downloadItem(
          AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
        );
        final task = await enqueued.future;
        coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.running));
        pauseEntered = Completer<void>();
        network.events.add(
          wifiOnly ? PhoneNetworkKind.cellular : PhoneNetworkKind.offline,
        );
        await pauseEntered!.future;
        pluginStorage.resumeData = bgd.ResumeData(
          task,
          'partial-fixture',
          2,
          'etag',
        );
        coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.paused));
        await pumpEvents();
        expect(calls.where((c) => c.method == 'enqueue').length, 1);
        expect(await repo.getItem('ep'), isNotNull);
        network.events.add(PhoneNetworkKind.wifi);
        await pumpEvents();
        final resumed = calls.where((c) => c.method == 'enqueue').toList();
        expect(resumed.length, 2);
        expect((resumed.last.arguments as List)[3], 2);
        expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
        await finish(task);
        await run;
      },
    );
  }
}
