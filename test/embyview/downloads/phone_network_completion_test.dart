import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride, TargetPlatform;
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
import 'package:moonfin/embyview/downloads/mac_original_migration.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/emby_file_version.dart';
import 'package:moonfin/embyview/downloads/download_source.dart';
import 'package:moonfin/embyview/subtitles/store/media_directory_paths.dart';
import 'package:moonfin/embyview/subtitles/subtitle_service.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/downloads/segmented_transfer.dart';
import 'package:playback_core/playback_core.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/logic/downloads/retained_download_bytes.dart';
import 'package:moonfin/embyview/mac_background.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Let the 115 range probe reach the local fixture inside the widget binding.
class _ProbeHttp extends HttpOverrides {}

class _Client extends Mock implements MediaServerClient {}

class _Items extends Mock implements ItemsApi {}

class _Hook extends Mock implements PhoneTransferHook {}

class _Resolver extends Mock implements PhoneDownloadSourceResolver {}

class _Subtitles extends Mock implements AccountSubtitles {}

class _FallbackHook extends PhoneTransferHook {
  _FallbackHook(
    PhoneDownloadSourceResolver resolver,
    AccountSubtitles subtitles,
  ) : super(resolver: resolver, subtitles: subtitles, isAnime: (_) => false);
  final waiting = Completer<void>();
  @override
  Future<void> waitForNetwork(String id, CancelToken token) {
    if (isTransferPaused(id) && !waiting.isCompleted) waiting.complete();
    return super.waitForNetwork(id, token);
  }
}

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
  Future<void> showProgress({
    required String itemName,
    required double progress,
    int batchTotal = 0,
    int batchCompleted = 0,
  }) async {}
  @override
  Future<void> showError({
    required String itemName,
    required String error,
    bool transfersRemain = false,
  }) async {}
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
  bool failReads = false;
  @override
  Future<void> initialize() async {}
  @override
  Future<List<bgd.TaskRecord>> retrieveAllTaskRecords() async =>
      records.values.toList();
  @override
  Future<bgd.TaskRecord?> retrieveTaskRecord(String id) async {
    if (failReads) throw StateError('native database temporarily unavailable');
    return records[id];
  }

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
  Future<List<bgd.ResumeData>> retrieveAllResumeData() async => [?resumeData];
  @override
  Future<bgd.ResumeData?> retrieveResumeData(String id) async => resumeData;
  @override
  Future<void> storeResumeData(bgd.ResumeData data) async {
    resumeData = data;
  }

  @override
  Future<void> removeResumeData(String? id) async {
    resumeData = null;
  }

  @override
  Future<void> storePausedTask(bgd.Task task) async {}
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
  int failedPauses = 0;
  bool throwPause = false;
  String? cancelFailure;
  var lookupFails = false;
  var listFails = false;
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
    when(() => hook.isTransferPaused(any())).thenReturn(false);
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
    pluginStorage.failReads = false;
    failedPauses = 0;
    throwPause = false;
    cancelFailure = null;
    lookupFails = false;
    listFails = false;
    bgd.FileDownloader().isConnected = true;
    bgd.FileDownloader().isWiFi = true;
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
          if (lookupFails) throw PlatformException(code: 'lookup-unavailable');
          final task = tasks[call.arguments];
          return task == null ? null : jsonEncode(task.toJson());
        case 'allTasks':
          if (listFails &&
              call.arguments == BackgroundDownloadCoordinator.mediaGroup) {
            throw PlatformException(code: 'list-unavailable');
          }
          return tasks.values
              .where((t) => call.arguments == null || t.group == call.arguments)
              .map((t) => jsonEncode(t.toJson()))
              .toList();
        case 'pause':
          if (failedPauses > 0) {
            failedPauses--;
            if (throwPause) throw PlatformException(code: 'pause-unavailable');
            return false;
          }
          if (pauseEntered?.isCompleted == false) pauseEntered!.complete();
          await allowPause?.future;
          return true;
        case 'cancelTasksWithIds':
          if ((call.arguments as List).contains('70119::old')) {
            if (cancelFailure == 'throws') {
              throw PlatformException(
                code: 'cancel-unavailable',
                message: 'HTTP 500 /legacy/temp',
              );
            }
            if (cancelFailure == 'false') return false;
            tasks.remove('70119::old');
          }
          return true;
      }
      return null;
    });
    notifications = _Notifications();
    service = DownloadService(client, notifications)
      ..installPhoneTransfer(repo, hook);
    bgd.FileDownloader().unregisterCallbacks(
      group: BackgroundDownloadCoordinator.mediaGroup,
    );
    bgd.FileDownloader().registerCallbacks(
      group: BackgroundDownloadCoordinator.mediaGroup,
      taskStatusCallback: coordinator.status,
      taskProgressCallback: coordinator.progress,
    );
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

  Future<void> emitNative(
    String method,
    bgd.Task task,
    List<Object?> data,
  ) async {
    final reply = Completer<void>();
    await messenger.handlePlatformMessage(
      'com.bbflight.background_downloader.background',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, [jsonEncode(task.toJson()), ...data]),
      ),
      (result) {
        try {
          const StandardMethodCodec().decodeEnvelope(result!);
          reply.complete();
        } catch (error, stack) {
          reply.completeError(error, stack);
        }
      },
    );
    await reply.future;
  }

  Future<void> emitStatus(
    bgd.Task task,
    bgd.TaskStatus status, {
    int start = 0,
  }) => emitNative('statusUpdate', task, [
    status.index,
    null,
    {'content-range': 'bytes $start-4095/4096'},
    206,
    null,
    null,
  ]);
  Future<void> publishNative(bgd.Task task, List<int> bytes) async {
    final file = File(await task.filePath());
    await file.parent.create(recursive: true);
    final staged = File('${file.path}.writer');
    await staged.writeAsBytes(bytes);
    staged.renameSync(file.path);
  }

  Future<void> finish(bgd.Task task, {void Function()? beforeCallback}) async {
    await publishNative(task, mediaBytes);
    beforeCallback?.call();
    await emitStatus(task, bgd.TaskStatus.complete);
  }

  Future<void> pumpEvents() =>
      Future<void>.delayed(const Duration(milliseconds: 40));
  List<MethodCall> mutations() => calls
      .where((c) => ['pause', 'cancelTasksWithIds'].contains(c.method))
      .toList();

  for (final mixed in [true, false]) {
    test(
      'Emby original uses and retains selected local version (mixed: $mixed)',
      () async {
        final items = client.itemsApi;
        when(() => items.getItem('ep', fields: any(named: 'fields')))
            .thenAnswer(
              (_) async => {
                ...raw,
                'Path': '/media/title.strm',
                'MediaSources': [
                  if (mixed)
                    {
                      'Id': 'cloud',
                      'Protocol': 'Http',
                      'Container': 'mp4',
                      'Size': 9,
                    },
                  {
                    'Id': 'local',
                    'ItemId': 'local-item',
                    'Protocol': 'File',
                    'Container': 'mkv',
                    'Size': 4,
                  },
                ],
              },
            );
        final run = service.downloadItem(
          AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
          mediaSourceId: 'local',
        );
        final task = await enqueued.future;
        final url = Uri.parse(task.url);
        await finish(task);
        await run;
        expect(url.origin, 'https://fixture.test');
        expect(url.path, '/Items/local-item/Download');
        expect(url.queryParameters['MediaSourceId'], 'local');
        expect(task.filename, endsWith('.mkv'));
        final row = (await repo.getItem('ep'))!;
        expect(row.downloadStatus, 2);
        final metadata = repo.rowToRawData(row);
        expect(metadata[evDownloadMediaSourceKey], 'local');
        expect(metadata['MediaSources'].first['Id'], 'local');
        expect(metadata[evSegmentedDownloadKey], isNot(true));
      },
    );
  }

  test(
    'a resumed 115 download cannot switch to the Emby file engine',
    () async {
      await service.downloadItem(
        AggregatedItem(
          id: 'ep',
          serverId: 's',
          rawData: {
            ...raw,
            evSegmentedDownloadKey: true,
            evDownloadMediaSourceKey: 'source',
          },
        ),
        mediaSourceId: 'source',
      );
      expect(enqueued.isCompleted, isFalse);
      expect(service.activeDownloads['ep']?.error, contains('115 原画直连'));
    },
  );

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
            'EmbyViewJobServerId': 's',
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
      // Recovery finishes metadata writes asynchronously, without an active download.
      await notifications.finished.future.timeout(const Duration(seconds: 3));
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

  test(
    'watchdog reconciles native success before the delayed Dart callback',
    () async {
      final run = service.downloadItem(
        AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
      );
      final task = await enqueued.future;
      final file = File(await task.filePath());
      await file.parent.create(recursive: true);
      await file.writeAsBytes(mediaBytes);
      service.setPhoneNetworkBlocked('ep', true);
      // Deliberately deliver neither running nor complete; the real 20s
      // watchdog must discover the native worker's already published file.
      await run.timeout(const Duration(seconds: 25));
      expect((await repo.getItem('ep'))!.downloadStatus, 2);
      coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.complete));
      await pumpEvents();
      expect(await file.readAsBytes(), mediaBytes);
      expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
      expect(calls.where((c) => c.method == 'enqueue').length, 1);
    },
    timeout: const Timeout(Duration(seconds: 35)),
  );

  test('positive native progress disarms the start watchdog without status callbacks', () async {
    final run = service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    final task = await enqueued.future;
    await emitNative('progressUpdate', task, [0.999, 4, 1.0, 10]);
    await Future<void>.delayed(const Duration(seconds: 21));
    expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
    await finish(task);
    await run;
  }, timeout: const Timeout(Duration(seconds: 35)));

  const address = StreamResolutionResult(
    streamUrl: 'https://fixture.test/range',
    mediaSourceId: 'source',
    playMethod: StreamPlayMethod.directPlay,
  );

  for (final beforeMove in [true, false]) {
    test(
      'native 0.999 then offline before move=$beforeMove then late success retains the final segment',
      () async {
        final events = StreamController<void>.broadcast(sync: true);
        addTearDown(events.close);
        var blocked = false;
        final file = File('${root.path}/segmented.mkv');
        final run = SegmentedTransfer(partBytes: 4096).transfer(
          destination: file,
          total: 4096,
          mediaSourceId: 'source',
          freshAddress: () async => address,
          cancelToken: CancelToken(),
          wifiOnly: true,
          pauseEvents: events.stream,
          isPaused: () => blocked,
          waitUntilResumed: () async {},
          waitUntilAssemblyAllowed: () async {},
          onProgress: (_, _, {bytesPerSecond}) {},
        );
        final task = await enqueued.future;
        await emitStatus(task, bgd.TaskStatus.running);
        await emitNative('progressUpdate', task, [0.999, 4096, 1.0, 10]);
        final staged = File(
          beforeMove ? '${root.path}/native-finalizing' : await task.filePath(),
        );
        await staged.writeAsBytes(List.filled(4096, 7));
        blocked = true;
        events.add(null);
        await pumpEvents();
        if (beforeMove) staged.renameSync(await task.filePath());
        await emitStatus(task, bgd.TaskStatus.complete);
        await run;
        expect(await file.readAsBytes(), List.filled(4096, 7));
        expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
        expect(
          calls.where((c) => c.method == 'pause').length,
          beforeMove ? 1 : 0,
        );
      },
    );
  }

  test(
    'native partial range pauses in place and resumes from stored bytes',
    () async {
      final events = StreamController<void>.broadcast(sync: true);
      addTearDown(events.close);
      var blocked = false;
      final resumed = Completer<void>();
      final file = File('${root.path}/segmented.mkv');
      final staging = File('${root.path}/native-staging');
      final run = SegmentedTransfer(partBytes: 4096).transfer(
        destination: file,
        total: 4096,
        mediaSourceId: 'source',
        freshAddress: () async => address,
        cancelToken: CancelToken(),
        wifiOnly: true,
        pauseEvents: events.stream,
        isPaused: () => blocked,
        waitUntilResumed: () async {
          if (blocked) await resumed.future;
        },
        waitUntilAssemblyAllowed: () async {},
        onProgress: (_, _, {bytesPerSecond}) {},
      );
      final task = await enqueued.future;
      expect(task.allowPause, true);
      await emitStatus(task, bgd.TaskStatus.running);
      await staging.writeAsBytes(List.filled(2048, 7));
      await emitNative('progressUpdate', task, [0.5, 4096, 1.0, 10]);
      pauseEntered = Completer<void>();
      blocked = true;
      events.add(null);
      await pauseEntered!.future;
      await emitNative('resumeData', task, [staging.path, 2048, 'etag']);
      await emitStatus(task, bgd.TaskStatus.paused);
      expect(await staging.length(), 2048);
      blocked = false;
      resumed.complete();
      await pumpEvents();
      final resumes = calls.where((c) => c.method == 'enqueue').toList();
      expect(resumes.length, 2);
      expect((resumes.last.arguments as List)[3], 2048);
      await staging.writeAsBytes(
        List.filled(2048, 9),
        mode: FileMode.append,
        flush: true,
      );
      staging.renameSync(await task.filePath());
      await emitStatus(task, bgd.TaskStatus.complete, start: 2048);
      await run;
      expect(await file.readAsBytes(), [
        ...List.filled(2048, 7),
        ...List.filled(2048, 9),
      ]);
      expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
    },
  );

  test('recovery never claims or cancels another server with the same item and generation', () async {
    final foreign = PhoneOfflineRepository(db, 'other');
    await foreign.beginJob('ep');
    final file = File('${root.path}/other.mkv');
    await file.writeAsBytes(mediaBytes);
    await foreign.upsertItem(
      DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('other'),
        type: const Value('Movie'),
        name: const Value('Other'),
        metadataJson: Value(jsonEncode(raw)),
        localFilePath: Value(file.path),
        downloadStatus: const Value(1),
        fileSizeBytes: const Value(4),
      ),
    );
    await repo.beginJob('ep');
    await repo.upsertItem(
      DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('Current'),
        metadataJson: Value(jsonEncode(raw)),
        downloadStatus: const Value(1),
      ),
    );
    final task = bgd.DownloadTask(
      taskId: 'other::ep',
      url: 'https://fixture.test/file',
      baseDirectory: bgd.BaseDirectory.root,
      directory: root.path.substring(1),
      filename: 'other.mkv',
      group: BackgroundDownloadCoordinator.mediaGroup,
      metaData: jsonEncode({
        'itemId': 'ep',
        'EmbyViewJobGeneration': 1,
        'EmbyViewJobServerId': 'other',
      }),
    );
    tasks[task.taskId] = task;
    pluginStorage.records[task.taskId] = bgd.TaskRecord(
      task,
      bgd.TaskStatus.complete,
      1,
      4,
    );
    final running = task.copyWith(taskId: 'other-running');
    tasks[running.taskId] = running;
    pluginStorage.records[running.taskId] = bgd.TaskRecord(
      running,
      bgd.TaskStatus.running,
      0.5,
      4,
    );
    await service.recoverPhoneSegmentTasks();
    coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.failed));
    await pumpEvents();
    expect((await repo.getItem('ep'))!.downloadStatus, 1);
    expect((await repo.getItem('ep'))!.localFilePath, null);
    expect((await foreign.getItem('ep'))!.downloadStatus, 1);
    expect(await file.readAsBytes(), mediaBytes);
    expect(pluginStorage.records.containsKey(task.taskId), true);
    expect(pluginStorage.records.containsKey(running.taskId), true);
    expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
  });

  test('Mac original ignores completed records for other owners and generations', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await repo.beginJob('ep');
    await repo.upsertItem(DownloadedItemsCompanion(
      itemId: const Value('ep'),
      serverId: const Value('s'),
      type: const Value('Movie'),
      name: const Value('Fixture'),
      downloadStatus: const Value(1),
      metadataJson: Value(jsonEncode(raw)),
    ));
    for (final (server, user, generation) in [('other', null, 1), ('s', 'other', 1), ('s', null, 2)]) {
      final file = File('${root.path}/$server-$user-$generation.mkv')..writeAsBytesSync(mediaBytes);
      final task = bgd.DownloadTask(
        taskId: 'ep::$server-$user-$generation',
        url: '${client.baseUrl}/file',
        filename: file.uri.pathSegments.last,
        group: BackgroundDownloadCoordinator.mediaGroup,
        metaData: jsonEncode({
          'itemId': 'ep', 'quality': 'original', 'savePath': file.path,
          'EmbyViewJobServerId': server, 'EmbyViewJobUserId': user,
          'EmbyViewJobGeneration': generation,
        }),
      );
      pluginStorage.records[task.taskId] =
          bgd.TaskRecord(task, bgd.TaskStatus.complete, 1, mediaBytes.length);
    }
    await service.recoverIncompleteDownloads();
    expect((await repo.getItem('ep'))!.localFilePath, isNull);
    expect(pluginStorage.records, hasLength(3));
    expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
  });

  for (final scenario in [
    'truncated file',
    'bad file header',
    'bad file header under a 254-byte Chinese filename',
    'truncated file with only plugin size',
    'truncated file after worker stop failure',
    'truncated file with only source size',
    'truncated file without any known size',
  ]) {
    test('Mac original retry quarantines $scenario and downloads again', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      when(() => client.baseUrl).thenReturn('http://127.0.0.1:${server.port}');
      final bytes = [...mediaBytes, ...List.filled(8188, 7)];
      final requests = <String?>[];
      server.listen((request) async {
        requests.add(request.headers.value('range'));
        request.response.headers.contentType = ContentType.binary;
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });
      final longName = scenario.endsWith('Chinese filename');
      final title = longName ? '影片${'a' * 244}' : 'Fixture';
      final name = longName ? '$title.mkv' : 'original.mkv';
      if (longName) expect(utf8.encode(name), hasLength(254));
      final item = {
        ...raw,
        'Name': title,
        'MediaSources': [
          {'Id': 'source', 'Container': 'mkv', 'Size': bytes.length},
        ],
      };
      final api = client.itemsApi;
      when(() => api.getItem('ep', fields: any(named: 'fields')))
          .thenAnswer((_) async => Map.of(item));
      final resolver = _Resolver();
      when(() => resolver.resolve(any(), mediaSourceId: any(named: 'mediaSourceId')))
          .thenAnswer((_) async => null);
      final hook = _FallbackHook(resolver, _Subtitles());
      addTearDown(hook.dispose);
      service.installPhoneTransfer(repo, hook, storage: _Storage(root));
      final job = (await repo.beginJob('ep'))!;
      final dir = await job.directory(root).create(recursive: true);
      final bad = scenario.startsWith('bad file header')
          ? List.filled(bytes.length, 0)
          : bytes.sublist(0, 128);
      final file = File('${dir.path}/$name')..writeAsBytesSync(bad);
      final stopFails = scenario.endsWith('worker stop failure');
      final plugin = scenario.endsWith('plugin size') || stopFails;
      final unknown = scenario.endsWith('any known size');
      await repo.upsertItem(DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('Fixture'),
        downloadStatus: const Value(1),
        localFilePath: Value(plugin ? null : file.path),
        fileSizeBytes: Value(scenario.contains('with') ? 0 : bytes.length),
        metadataJson: Value(jsonEncode({
          ...item,
          if (!scenario.endsWith('source size')) 'MediaSources': [],
          evDownloadMediaSourceKey: 'source',
          if (!plugin) evMacNativeOriginalKey: true,
          'EmbyViewDownloadQueued': true,
        })),
      ));
      if (plugin) {
        final task = bgd.DownloadTask(
          taskId: stopFails ? '70119::old' : 'ep::complete',
          url: '${client.baseUrl}/file',
          filename: 'original.mkv',
          group: BackgroundDownloadCoordinator.mediaGroup,
          metaData: jsonEncode({
            'itemId': 'ep', 'quality': 'original', 'savePath': file.path,
            'EmbyViewJobServerId': 's', 'EmbyViewJobGeneration': job.generation,
          }),
        );
        if (stopFails) {
          cancelFailure = 'false';
          tasks[task.taskId] = task;
        }
        pluginStorage.records[task.taskId] = bgd.TaskRecord(
          task, stopFails ? bgd.TaskStatus.running : bgd.TaskStatus.complete,
          1, bytes.length,
        );
      }
      final network = _Network(), sync = _Sync();
      when(() => sync.syncPhoneProgress(client, serverId: 's'))
          .thenAnswer((_) async => const SyncResult(synced: 0, failed: 0));
      final logic = DownloadsLogic(
        client: client, repository: repo, service: service, transfer: hook,
        prefs: prefs, sync: sync, isAnime: (_) => false, network: network,
      );
      addTearDown(() async {
        logic.dispose();
        await network.events.close();
      });
      await service.recoverIncompleteDownloads();
      await logic.start();
      expect(logic.statusFor('ep')?.status, PhoneDownloadStatus.failed);
      if (stopFails) {
        await logic.retry('ep');
        expect(logic.statusFor('ep')?.error, contains('没能停止'));
        cancelFailure = null;
      } else {
        expect(logic.statusFor('ep')?.error, contains(unknown ? '无法确认文件完整' : '文件校验失败'));
      }
      expect(file.readAsBytesSync(), bad);
      expect(requests, isEmpty);
      await logic.retry('ep');
      expect(repo.pendingMacMigrations, isEmpty, reason: logic.statusFor('ep')?.error);
      await notifications.finished.future.timeout(const Duration(seconds: 10));
      await logic.refresh();
      expect(repo.pendingMacMigrations, isEmpty);
      expect(requests, [null]);
      expect(file.existsSync(), false);
      final isolated = dir.listSync().whereType<File>()
          .singleWhere((entry) => entry.path.endsWith('.quarantine'));
      expect(isolated.uri.pathSegments.last, matches(RegExp(r'^invalid-[0-9]+[.]quarantine$')));
      expect(isolated.readAsBytesSync(), bad);
      final done = (await repo.getItem('ep'))!;
      expect(done.downloadStatus, 2);
      expect(File(done.localFilePath!).readAsBytesSync(), bytes);
    });
  }

  for (final scoped in [false, true]) {
    test('Mac original recovers missing database path from complete plugin savePath (scoped: $scoped)', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final owner = scoped ? PhoneOfflineRepository(db, 's', userId: 'b') : repo;
      service.installPhoneTransfer(owner, service.phoneTransferHook!);
      final job = (await owner.beginJob('ep'))!;
      final dir = await job.directory(root).create(recursive: true);
      final file = File('${dir.path}/published.mkv')
        ..writeAsBytesSync(mediaBytes);
      await owner.upsertItem(DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('Fixture'),
        downloadStatus: const Value(1),
        metadataJson: Value(jsonEncode({...raw, 'EmbyViewDownloadQueued': true})),
      ));
      final task = bgd.DownloadTask(
        taskId: 'ep::complete',
        url: '${client.baseUrl}/file',
        baseDirectory: bgd.BaseDirectory.root,
        directory: dir.path.substring(1),
        filename: 'published.mkv',
        group: BackgroundDownloadCoordinator.mediaGroup,
        metaData: jsonEncode({
          'itemId': 'ep', 'quality': 'original', 'savePath': file.path,
          'EmbyViewJobServerId': 's', 'EmbyViewJobGeneration': job.generation,
          if (scoped) 'EmbyViewJobUserId': 'b',
        }),
      );
      pluginStorage.records[task.taskId] =
          bgd.TaskRecord(task, bgd.TaskStatus.complete, 1, mediaBytes.length);
      await service.recoverIncompleteDownloads();
      final recovered = (await owner.getItem('ep'))!;
      expect(recovered.downloadStatus, 2);
      expect(recovered.localFilePath, file.path);
      expect(recovered.fileSizeBytes, mediaBytes.length);
      expect(recovered.parsedMetadata[evMacNativeOriginalKey], true);
      expect(recovered.parsedMetadata['EmbyViewDownloadQueued'], isNot(true));
      expect(recovered.jobGeneration, job.generation);
      expect(file.readAsBytesSync(), mediaBytes);
      expect(pluginStorage.records, isEmpty);
      expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
      expect(enqueued.isCompleted, false);
    });
  }

  for (final evidence in [
    'foreign plugin',
    'foreign plugin without a database path',
    'foreign plugin added before retry',
    'foreign database row on another server',
    'foreign row through a linked folder',
    'foreign row in another Unicode form',
    'unclaimed directory',
  ]) {
    for (final corrupt in [false, true]) {
      final lateClaim = evidence.endsWith('before retry');
      if (lateClaim && !corrupt) continue;
      final unicode = evidence.endsWith('Unicode form');
      test('Mac original leaves ${corrupt ? 'bad' : 'complete'} file untouched: $evidence', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final current = PhoneOfflineRepository(db, 's', userId: 'b');
        final otherServer = evidence.startsWith('foreign database') || evidence.startsWith('foreign row');
        final other = PhoneOfflineRepository(db, otherServer ? 'other' : 's', userId: 'a');
        final job = (await current.beginJob('ep'))!;
        final dir = await job.directory(root).create(recursive: true);
        final original = corrupt ? [0, 1, 2, 3] : mediaBytes;
        final file = File('${dir.path}/${unicode ? 'Caf\u00e9' : 'Fixture'}.mkv')..writeAsBytesSync(original);
        final linked = Link('${root.path}/linked');
        if (evidence.endsWith('linked folder')) linked.createSync(dir.path);
        final spelling = unicode ? '${dir.path}/Cafe\u0301.mkv'
            : linked.existsSync() ? '${linked.path}/Fixture.mkv' : file.path;
        final occupied = await PhoneDownloadJob('s', 'ep', job.generation + 1, null)
            .directory(root).create(recursive: true);
        final adjacent = File('${occupied.path}/Fixture.mkv')..writeAsBytesSync(original);
        DownloadedItemsCompanion row(String server, String? path) => DownloadedItemsCompanion(
          itemId: const Value('ep'),
          serverId: Value(server),
          type: const Value('Movie'),
          name: const Value('Fixture'),
          downloadStatus: const Value(1),
          localFilePath: Value(path),
          metadataJson: Value(jsonEncode({...raw, if (server == 's') 'UserData': {}, 'EmbyViewDownloadQueued': true})),
        );
        if (otherServer) await other.upsertItem(row(other.serverId, spelling));
        final foreignRows = await db.select(db.phonePlaybackRecords).get();
        final foreignDevice = otherServer ? await other.getItem('ep') : null;
        // The current row may itself claim the same file. A different owner's
        // snapshot or task must take priority even over that explicit path.
        final pathMissing = evidence == 'unclaimed directory' || evidence.contains('without a database path');
        await current.upsertItem(row('s', pathMissing ? null : file.path));
        void addForeignPlugin() {
          final task = bgd.DownloadTask(
            taskId: 'a::ep', url: '${client.baseUrl}/file',
            baseDirectory: bgd.BaseDirectory.root,
            directory: dir.path.substring(1), filename: 'Fixture.mkv',
            group: BackgroundDownloadCoordinator.mediaGroup,
            metaData: jsonEncode({
              'itemId': 'ep', 'quality': 'original', 'savePath': file.path,
              'EmbyViewJobServerId': 's', 'EmbyViewJobUserId': 'a',
              'EmbyViewJobGeneration': job.generation,
            }),
          );
          pluginStorage.records[task.taskId] =
              bgd.TaskRecord(task, bgd.TaskStatus.complete, 1, mediaBytes.length);
        }
        if (evidence.startsWith('foreign plugin') && !lateClaim) addForeignPlugin();
        final foreignTasks = Map.of(pluginStorage.records);
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        when(() => client.baseUrl).thenReturn('http://127.0.0.1:${server.port}');
        when(() => client.userId).thenReturn('b');
        final requests = <String?>[];
        server.listen((request) async {
          requests.add(request.headers.value('range'));
          request.response.headers.contentType = ContentType.binary;
          request.response.contentLength = mediaBytes.length;
          request.response.add(mediaBytes);
          await request.response.close();
        });
        final resolver = _Resolver();
        when(() => resolver.resolve(any(), mediaSourceId: any(named: 'mediaSourceId')))
            .thenAnswer((_) async => null);
        final hook = _FallbackHook(resolver, _Subtitles());
        addTearDown(hook.dispose);
        service.installPhoneTransfer(current, hook, storage: _Storage(root));
        await service.recoverIncompleteDownloads();
        if (lateClaim) {
          expect(current.pendingMacMigrations, contains('ep'));
          addForeignPlugin();
          foreignTasks.addAll(pluginStorage.records);
          expect(await service.retryMacOriginalMigration('ep'), isTrue);
        }
        final queued = (await current.getItem('ep'))!;
        expect(current.pendingMacMigrations, isEmpty);
        expect(queued.downloadStatus, 0);
        expect(queued.localFilePath, isNull);
        expect(queued.parsedMetadata['EmbyViewDownloadQueued'], true);
        await service.downloadItem(AggregatedItem.fromOffline(queued));
        final done = (await current.getItem('ep'))!;
        expect(done.downloadStatus, 2);
        expect(done.jobGeneration, greaterThan(job.generation + 1));
        expect(adjacent.readAsBytesSync(), original);
        expect(done.localFilePath, isNot(file.path));
        expect(requests, [null]);
        expect(file.readAsBytesSync(), original);
        expect(dir.listSync().map((f) => f.path), [file.path]);
        expect(pluginStorage.records, foreignTasks);
        expect((await db.select(db.phonePlaybackRecords).get()).where((r) => r.userId == 'a'), foreignRows);
        if (otherServer) expect(await other.getItem('ep'), foreignDevice);
      }, skip: unicode && !Platform.isMacOS
          // The code asks the filesystem, and only APFS and HFS+ answer that
          // both spellings are one file. Elsewhere they are two files, so the
          // foreign row claims nothing and there is no conflict to test.
          ? 'only a Mac filesystem treats both Unicode forms as one file' : null);
    }
  }

  for (final scenario in [
    'plugin',
    'plugin after saving path',
    'marked engine',
    'unmarked engine',
    'unmarked engine without plugin record',
    'unmarked engine after scan failure without plugin record',
    'plugin after saving path without plugin record',
  ]) {
    test('Mac original preserves published file: $scenario', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const id = '70119';
      final marked = scenario == 'marked engine';
      final scoped = scenario != 'plugin';
      final hasRecord = !scenario.endsWith('without plugin record');
      final file = File('${root.path}/published.mkv')..writeAsBytesSync(mediaBytes);
      if (scoped) await repo.beginJob(id);
      await repo.upsertItem(DownloadedItemsCompanion(
        itemId: const Value(id),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('Original'),
        qualityPreset: const Value('original'),
        downloadStatus: const Value(1),
        localFilePath: Value(file.path),
        fileSizeBytes: Value(scenario.contains('engine') ? 0 : mediaBytes.length),
        metadataJson: Value(jsonEncode({
          if (scoped) evDownloadMediaSourceKey: 'source',
          if (scenario.contains('engine')) 'MediaSources': raw['MediaSources'],
          if (marked) evMacNativeOriginalKey: true,
        })),
      ));
      if (hasRecord) {
        final task = bgd.DownloadTask(
          taskId: '70119::old',
          url: '${client.baseUrl}/file',
          baseDirectory: bgd.BaseDirectory.root,
          directory: root.path.substring(1),
          filename: 'published.mkv',
          group: BackgroundDownloadCoordinator.mediaGroup,
          metaData: jsonEncode({
            'itemId': id, 'quality': 'original',
            if (scoped) ...{
              'EmbyViewJobServerId': 's',
              'EmbyViewJobGeneration': 1,
            },
          }),
        );
        pluginStorage.records[task.taskId] =
            bgd.TaskRecord(task, bgd.TaskStatus.running, 1, mediaBytes.length);
      }
      if (scenario.contains('scan failure')) {
        listFails = true;
        await service.recoverIncompleteDownloads();
        expect(repo.pendingMacMigrations, contains(id));
        expect(file.readAsBytesSync(), mediaBytes);
        listFails = false;
        expect(await service.retryMacOriginalMigration(id), isTrue);
      }
      for (var pass = 0; pass < 2; pass++) {
        await service.recoverIncompleteDownloads();
        final row = (await repo.getItem(id))!;
        expect(row.downloadStatus, 2);
        expect(row.localFilePath, file.path);
        expect(row.fileSizeBytes, mediaBytes.length);
        expect(row.parsedMetadata[evMacNativeOriginalKey], true);
        expect(file.readAsBytesSync(), mediaBytes);
        expect(repo.pendingMacMigrations, isEmpty);
        expect(pluginStorage.records.containsKey('70119::old'), marked);
        expect(calls.where((c) => c.method == 'cancelTasksWithIds'),
            hasRecord && !marked ? hasLength(1) : isEmpty);
      }
    });
  }

  // Builds up to 30000207 stored neither an owner nor always a playback
  // snapshot, and accounts on one Mac share the row of an item. The unfinished
  // file belongs to this very job in every combination.
  for (final (paused, snapshot, marked, startedBy) in [
    for (final paused in [true, false])
      for (final snapshot in [true, false])
        for (final marked in [true, false])
          for (final startedBy in ['a', 'b']) (paused, snapshot, marked, startedBy),
  ]) {
    test('Mac original resumes its draft (${paused ? 'paused' : 'interrupted'}, '
        'snapshot: $snapshot, marked: $marked, started by: $startedBy)', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const version = EmbyFileVersion('source', '2026-11-11T08:29:18.0000000Z', 8192);
      final bytes = [...mediaBytes, ...List.filled(8188, 7)];
      final item = {
        ...raw,
        'DateModified': version.modified,
        'MediaSources': [
          {'Id': 'source', 'Container': 'mkv', 'Size': 8192},
        ],
      };
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      when(() => client.baseUrl).thenReturn('http://127.0.0.1:${server.port}');
      when(() => client.userId).thenReturn('b');
      final api = client.itemsApi;
      when(() => api.getItem('ep', fields: any(named: 'fields')))
          .thenAnswer((_) async => Map.of(item));
      final ranges = <String?>[];
      server.listen((request) async {
        final range = request.headers.value('range');
        ranges.add(range);
        if (range != null) {
          request.response.statusCode = 206;
          request.response.headers.set('content-range', 'bytes 2048-8191/8192');
        }
        request.response.headers.contentType = ContentType.binary;
        request.response.contentLength = range == null ? 8192 : 6144;
        request.response.add(bytes.sublist(range == null ? 0 : 2048));
        await request.response.close();
      });
      final owner = PhoneOfflineRepository(db, 's', userId: 'b');
      final resolver = _Resolver();
      when(() => resolver.resolve(any(), mediaSourceId: any(named: 'mediaSourceId')))
          .thenAnswer((_) async => null);
      final hook = _FallbackHook(resolver, _Subtitles());
      addTearDown(hook.dispose);
      service.installPhoneTransfer(owner, hook, storage: _Storage(root));
      final job = (await owner.beginJob('ep'))!;
      final dir = await job.directory(root).create(recursive: true);
      final path = '${dir.path}/Fixture.mkv';
      final draft = File('$path.partial')..writeAsBytesSync(bytes.sublist(0, 2048));
      final checkpoint = File('$path.partial.resume.json')..writeAsStringSync(
        jsonEncode({'total': 8192, 'emby': version.checkpoint(8192)}),
      );
      DownloadedItemsCompanion row({required bool snapshot}) => DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('Fixture'),
        downloadStatus: const Value(1),
        localFilePath: Value(path),
        metadataJson: Value(jsonEncode({
          ...item,
          if (snapshot) 'UserData': {},
          evDownloadMediaSourceKey: 'source',
          if (marked) evMacNativeOriginalKey: true,
          'EmbyViewDownloadQueued': true,
          if (paused) 'EmbyViewDownloadPaused': true,
        })),
      );
      await PhoneOfflineRepository(db, 's', userId: startedBy).upsertItem(row(snapshot: snapshot));
      final users = [
        for (final record in await db.select(db.phonePlaybackRecords).get()) record.userId,
      ];
      expect(users, [if (snapshot) startedBy]);

      final network = _Network(), sync = _Sync();
      when(() => sync.syncPhoneProgress(client, serverId: 's'))
          .thenAnswer((_) async => const SyncResult(synced: 0, failed: 0));
      final logic = DownloadsLogic(
        client: client, repository: owner, service: service, transfer: hook,
        prefs: prefs, sync: sync, isAnime: (_) => false, network: network,
      );
      addTearDown(() async {
        logic.dispose();
        await network.events.close();
      });
      await service.recoverIncompleteDownloads();
      expect((await owner.getItem('ep'))!.localFilePath, path);
      await logic.start();
      if (paused) {
        expect(ranges, isEmpty);
        await logic.retry('ep');
      }
      await notifications.finished.future.timeout(const Duration(seconds: 10));
      expect(ranges, ['bytes=2048-']);
      final done = (await owner.getItem('ep'))!;
      expect(done.downloadStatus, 2);
      expect(File(done.localFilePath!).readAsBytesSync(), bytes);
      expect(draft.existsSync(), false);
      expect(checkpoint.existsSync(), false);
    });
  }

  test('Mac original finished under another account is recovered after switching users', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final current = PhoneOfflineRepository(db, 's', userId: 'b');
    final job = (await current.beginJob('ep'))!;
    final dir = await job.directory(root).create(recursive: true);
    final file = File('${dir.path}/Fixture.mkv')..writeAsBytesSync(mediaBytes);
    await PhoneOfflineRepository(db, 's', userId: 'a').upsertItem(DownloadedItemsCompanion(
      itemId: const Value('ep'),
      serverId: const Value('s'),
      type: const Value('Movie'),
      name: const Value('Fixture'),
      downloadStatus: const Value(1),
      localFilePath: Value(file.path),
      metadataJson: Value(jsonEncode({...raw, 'UserData': {}, 'EmbyViewDownloadQueued': true})),
    ));
    service.installPhoneTransfer(current, service.phoneTransferHook!);
    await service.recoverIncompleteDownloads();
    final done = (await current.getItem('ep'))!;
    expect(done.downloadStatus, 2);
    expect(done.localFilePath, file.path);
    expect(file.readAsBytesSync(), mediaBytes);
  });

  for (final (outage, known) in [
    for (final outage in [
      'folder missing', 'folder unreadable', 'folder lists names only', 'download folder missing',
    ])
      for (final known in ['plugin record', 'database row', 'draft']) (outage, known),
  ]) {
    test('Mac original survives a temporary outage: $outage ($known)', () async {
      final pluginOnly = known == 'plugin record', draft = known == 'draft';
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final downloads = await Directory('${root.path}/disk').create();
      service.installPhoneTransfer(repo, service.phoneTransferHook!, storage: _Storage(downloads));
      final job = (await repo.beginJob('ep'))!;
      final dir = await job.directory(downloads).create(recursive: true);
      final file = File('${dir.path}/Fixture.mkv');
      final stored = File('${file.path}${draft ? '.partial' : ''}')..writeAsBytesSync(mediaBytes);
      await repo.upsertItem(DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('Fixture'),
        downloadStatus: const Value(1),
        localFilePath: Value(pluginOnly ? null : file.path),
        fileSizeBytes: Value(known == 'database row' ? mediaBytes.length : 0),
        metadataJson: Value(jsonEncode({...raw, 'MediaSources': [], 'EmbyViewDownloadQueued': true})),
      ));
      if (pluginOnly) {
        final task = bgd.DownloadTask(
          taskId: 'ep::complete', url: '${client.baseUrl}/file', filename: 'Fixture.mkv',
          group: BackgroundDownloadCoordinator.mediaGroup,
          metaData: jsonEncode({
            'itemId': 'ep', 'quality': 'original', 'savePath': file.path,
            'EmbyViewJobServerId': 's', 'EmbyViewJobGeneration': job.generation,
          }),
        );
        pluginStorage.records[task.taskId] =
            bgd.TaskRecord(task, bgd.TaskStatus.complete, 1, mediaBytes.length);
      }
      final before = (await repo.getItem('ep'))!;
      final target = outage.startsWith('download') ? downloads : dir;
      final away = '${root.path}/away';
      void lose() => outage.endsWith('missing')
          ? target.renameSync(away)
          : Process.runSync('chmod', [outage.endsWith('names only') ? '444' : '000', dir.path]);
      void restore() => outage.endsWith('missing')
          ? Directory(away).renameSync(target.path)
          : Process.runSync('chmod', ['755', dir.path]);
      lose();
      addTearDown(() {
        if (!outage.endsWith('missing') && dir.existsSync()) restore();
      });
      await service.recoverIncompleteDownloads();
      if (!outage.startsWith('folder missing')) {
        // Neither can a manual retry decide while nothing can be read.
        expect(await service.retryMacOriginalMigration('ep'), false);
      }
      final held = (await repo.getItem('ep'))!;
      expect(await retainedDownloadBytes(held), (storageBytes: 0, mediaBytes: 0));
      expect(repo.pendingMacMigrations, contains('ep'));
      expect((held.localFilePath, held.fileSizeBytes, held.downloadStatus),
          (before.localFilePath, before.fileSizeBytes, before.downloadStatus));
      expect(pluginStorage.records, hasLength(pluginOnly ? 1 : 0));

      restore();
      repo.macMigrations.clear(); // The next launch starts from storage only.
      await service.recoverIncompleteDownloads();
      final done = (await repo.getItem('ep'))!;
      expect(done.downloadStatus, draft ? 0 : 2);
      expect(done.localFilePath, file.path);
      expect(done.fileSizeBytes, draft ? 0 : mediaBytes.length);
      expect(stored.readAsBytesSync(), mediaBytes);
      expect(repo.pendingMacMigrations, isEmpty);
    });
  }

  test('Mac original retry starts over once its folder is really gone', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await repo.beginJob('ep');
    await repo.upsertItem(DownloadedItemsCompanion(
      itemId: const Value('ep'),
      serverId: const Value('s'),
      type: const Value('Movie'),
      name: const Value('Fixture'),
      downloadStatus: const Value(1),
      localFilePath: Value('${root.path}/deleted/Fixture.mkv'),
      fileSizeBytes: Value(mediaBytes.length),
      metadataJson: Value(jsonEncode({...raw, 'EmbyViewDownloadQueued': true})),
    ));
    await service.recoverIncompleteDownloads();
    expect(repo.pendingMacMigrations, contains('ep'));
    expect(await service.retryMacOriginalMigration('ep'), true);
    expect(repo.pendingMacMigrations, isEmpty);
    expect((await repo.getItem('ep'))!.downloadStatus, 0);
  });

  for (final scenario in [
    'upgrade with native worker',
    'upgrade with plugin record only',
    'upgrade with no resume mapping',
    'upgrade with no resume mapping and concurrent worker',
    'upgrade with scoped generation',
    'upgrade cancel false',
    'upgrade cancel throws',
    'upgrade manual retry',
    'upgrade manual resume',
    'upgrade manual list failure',
    'upgrade manual list failure with scoped generation',
    'upgrade manual force stopped',
    'upgrade manual force running',
    'upgrade manual force unknown',
    'new job with zero-size strm',
    'new job preserves published original in previous generation',
    'new job direct download during list failure',
    'new job during list failure alongside old plugin job',
    'new job retry after list failure',
    'version lookup offline until network returns',
  ]) {
    test('Mac original recovery: $scenario', () async {
      final upgrade = scenario.startsWith('upgrade');
      final concurrent = scenario.endsWith('concurrent worker');
      final manual = scenario.startsWith('upgrade manual');
      listFails = scenario.contains('list failure');
      final retryOwned = scenario == 'new job retry after list failure';
      final mixed = scenario.endsWith('alongside old plugin job');
      if (manual && !listFails) {
        cancelFailure = scenario.endsWith('retry') ? 'false' : 'throws';
      }
      if (scenario.startsWith('upgrade cancel')) {
        cancelFailure = scenario.split(' ').last;
      }
      var outage = scenario.startsWith('version');
      var queries = 0;
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const id = '70119', source = 'mediasource_70119';
      const version = EmbyFileVersion(
        source,
        '2026-11-11T08:29:18.0000000Z',
        0,
      );
      final item = {
        'Id': id,
        'Name': '走向共和结尾',
        'Type': 'Episode',
        'MediaType': 'Video',
        'DateModified': version.modified,
        'MediaSources': [
          {'Id': source, 'Container': 'strm', 'Size': 0},
        ],
      };
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      when(() => client.baseUrl).thenReturn(base);
      final api = client.itemsApi;
      when(() => api.getItem(id, fields: any(named: 'fields')))
          .thenAnswer((call) async {
            if (call.namedArguments[#fields] == 'MediaSources,DateModified') {
              queries++;
              if (outage) throw const SocketException('offline');
            }
            return Map.of(item);
          });
      when(() => api.getMediaSegments(id)).thenAnswer((_) async => []);
      final resolver = _Resolver();
      when(
        () =>
            resolver.resolve(any(), mediaSourceId: any(named: 'mediaSourceId')),
      ).thenAnswer((_) async => null);
      final hook = _FallbackHook(resolver, _Subtitles());
      addTearDown(hook.dispose);
      final owned = await Directory('${root.path}/EmbyView/Downloads')
          .create(recursive: true);
      service.installPhoneTransfer(repo, hook, storage: _Storage(owned));
      final old = '${owned.path}/old.mkv';
      final bytes = [...mediaBytes, ...List.filled(8188, 7)];
      final scoped =
          scenario.endsWith('generation') || cancelFailure == 'throws';
      final hasRecord = !listFails || scoped;
      if (upgrade) {
        if (scoped) await repo.beginJob(id);
        final staging = await GetIt.instance<StoragePathService>()
            .getStagingDir();
        final task = bgd.DownloadTask(
          taskId: '70119::old',
          creationTime: DateTime.now().subtract(const Duration(minutes: 5)),
          url: '$base/Items/70119/Download',
          baseDirectory: bgd.BaseDirectory.root,
          directory: owned.path.substring(1),
          filename: 'old.mkv',
          group: BackgroundDownloadCoordinator.mediaGroup,
          metaData: jsonEncode({
            'itemId': id,
            'quality': 'original',
            'savePath': old,
            if (scoped) ...{
              'EmbyViewJobGeneration': 1,
              'EmbyViewJobServerId': 's',
            },
          }),
        );
        if (scenario.endsWith('native worker') ||
            cancelFailure != null ||
            listFails) {
          tasks[task.taskId] = task;
        }
        // A live worker need not have a corresponding database entry.
        if (hasRecord) {
          pluginStorage.records[task.taskId] = bgd.TaskRecord(
            task,
            bgd.TaskStatus.running,
            .25,
            8192,
          );
        }
        final file = File(
          '${staging.path}/com.bbflight.background_downloader70119',
        )..writeAsBytesSync(bytes.sublist(0, 2048));
        if (!scenario.contains('no resume mapping')) {
          pluginStorage.resumeData = bgd.ResumeData(task, file.path, 2048);
        } else if (concurrent) {
          final other = bgd.DownloadTask(
            taskId: '70118::active',
            creationTime: DateTime.now().subtract(const Duration(minutes: 1)),
            url: '$base/Items/70118/Download',
            filename: '70118.mkv',
            group: BackgroundDownloadCoordinator.mediaGroup,
            metaData: jsonEncode({'itemId': '70118', 'quality': 'p720'}),
          );
          tasks[other.taskId] = other;
          pluginStorage.records[other.taskId] = bgd.TaskRecord(
            other,
            bgd.TaskStatus.running,
            .5,
            2,
          );
          File('${staging.path}/com.bbflight.background_downloader70119.bak')
              .writeAsBytesSync(bytes.sublist(0, 2048));
        }
        File('${staging.path}/com.bbflight.background_downloader70118')
            .writeAsBytesSync([1]);
      } else {
        await repo.beginJob(id);
        File('$old.partial').writeAsBytesSync(bytes.sublist(0, 2048));
        File('$old.partial.resume.json').writeAsStringSync(
          jsonEncode({'total': 8192, 'emby': version.checkpoint(8192)}),
        );
      }
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value(id),
          serverId: const Value('s'),
          type: const Value('Episode'),
          name: const Value('走向共和结尾'),
          downloadStatus: const Value(1),
          localFilePath: Value(upgrade ? null : old),
          qualityPreset: const Value('original'),
          metadataJson: Value(
            jsonEncode({
              ...item,
              if (cancelFailure == 'throws' || listFails && scoped)
                'EmbyViewDownloadQueued': true,
              if (!upgrade) ...{
                if (listFails) evMacNativeOriginalKey: true,
                evDownloadMediaSourceKey: source,
                'EmbyViewDownloadQueued': true,
                if (retryOwned) 'EmbyViewDownloadPaused': true,
              },
            }),
          ),
        ),
      );
      if (mixed) {
        // The old plugin also recorded generation, queue and source, but
        // kept the unfinished file in its private staging directory.
        const other = '70118';
        await repo.beginJob(other);
        await repo.upsertItem(
          DownloadedItemsCompanion(
            itemId: const Value(other),
            serverId: const Value('s'),
            type: const Value('Episode'),
            name: const Value('旧版下载'),
            downloadStatus: const Value(1),
            metadataJson: Value(jsonEncode({
              ...item,
              'Id': other,
              evDownloadMediaSourceKey: 'mediasource_70118',
              'EmbyViewDownloadQueued': true,
            })),
          ),
        );
        final task = bgd.DownloadTask(
          taskId: '70118::old',
          url: '$base/Items/70118/Download',
          filename: '70118.mkv',
          group: BackgroundDownloadCoordinator.mediaGroup,
          metaData: jsonEncode({
            'itemId': other,
            'quality': 'original',
            'EmbyViewJobGeneration': 1,
            'EmbyViewJobServerId': 's',
          }),
        );
        tasks[task.taskId] = task;
        pluginStorage.records[task.taskId] =
            bgd.TaskRecord(task, bgd.TaskStatus.running, .25, 8192);
      }
      File? previous;
      if (scenario.endsWith('previous generation')) {
        final dir = await PhoneDownloadJob('s', id, 1, null)
            .directory(owned).create(recursive: true);
        previous = File('${dir.path}/published.mkv')..writeAsBytesSync(bytes);
      }
      final ranges = <String?>[];
      server.listen((request) async {
        final range = request.headers.value('range');
        ranges.add(range);
        if (range != null) {
          request.response.statusCode = 206;
          request.response.headers.set('content-range', 'bytes 2048-8191/8192');
        }
        request.response.headers.contentType = ContentType.binary;
        request.response.contentLength = range == null ? 8192 : 6144;
        request.response.add(bytes.sublist(range == null ? 0 : 2048));
        await request.response.close();
      });
      await service.recoverIncompleteDownloads();
      if (!upgrade && listFails) {
        expect(repo.pendingMacMigrations, mixed ? ['70118'] : isEmpty);
        expect((await repo.getItem(id))!.localFilePath, old);
      }
      if (upgrade && (cancelFailure != null || listFails)) {
        final pending = (await repo.getItem(id))!;
        expect(pending.downloadStatus, 1);
        expect(repo.pendingMacMigrations, contains(id));
        expect(tasks, contains('70119::old'));
        expect(File(pluginStorage.resumeData!.tempFilepath).existsSync(), true);
        final network = _Network();
        final logic = DownloadsLogic(
          client: client,
          repository: repo,
          service: service,
          transfer: hook,
          prefs: prefs,
          sync: _Sync(),
          isAnime: (_) => false,
          network: network,
        );
        const menu = MethodChannel(EvMenuChannel.channelName);
        final counts = <int>[];
        messenger.setMockMethodCallHandler(menu, (call) async {
          if (call.method == 'updateActiveDownloads') {
            counts.add(call.arguments as int);
          }
          return null;
        });
        final unbind = bindMacDownloads(logic);
        addTearDown(() {
          unbind();
          messenger.setMockMethodCallHandler(menu, null);
        });
        await logic.start();
        int attempts() => calls
            .where(
              (c) =>
                  c.method == 'cancelTasksWithIds' &&
                  (c.arguments as List).contains('70119::old'),
            )
            .length;
        void expectBlocked(String reason) {
          final entry = logic.statusFor(id)!;
          expect(entry.status, PhoneDownloadStatus.failed);
          expect(entry.migrationFailed, isTrue);
          expect(entry.error, contains(reason));
          expect(entry.error, matches(RegExp(r'^[\u4e00-\u9fff，。]+$')));
          expect(counts, [0], reason: '⌘Q excludes failed migrations');
          expect(ranges, isEmpty);
          expect(repo.pendingMacMigrations, contains(id));
          expect(pluginStorage.records.containsKey('70119::old'), hasRecord);
          expect(
            File(pluginStorage.resumeData!.tempFilepath).existsSync(),
            true,
          );
        }

        expectBlocked(listFails ? '无法确认' : '没能停止');
        expect(attempts(), listFails ? 0 : 1);
        await service.downloadItem(AggregatedItem.fromOffline(pending));
        expect(service.inFlightItemIds, isEmpty);
        expect(ranges, isEmpty);
        expect(notifications.finished.isCompleted, false);
        if (manual) {
          addTearDown(() async {
            logic.dispose();
            await network.events.close();
          });
          final staging = File(pluginStorage.resumeData!.tempFilepath);
          if (listFails) {
            if (hasRecord) {
              for (var i = 0; i < 3; i++) {
                await logic.retry(id);
                expectBlocked('无法确认');
                expect(attempts(), 0);
              }
            }
            listFails = false;
            await logic.retry(id);
            expect(attempts(), 1);
            expect(tasks, isNot(contains('70119::old')));
          } else if (scenario.contains('force')) {
            if (!scenario.endsWith('running')) tasks.remove('70119::old');
            await logic.retry(id);
            expect(attempts(), 2);
            expectBlocked('没能停止');
            await logic.resume(id);
            expect(attempts(), 3);
            expectBlocked('没能停止');
            lookupFails = scenario.endsWith('unknown');
            await logic.retry(id);
            expect(attempts(), 4);
            if (lookupFails || scenario.endsWith('running')) {
              expectBlocked(lookupFails ? '无法确认' : '仍在进行');
              await service.downloadItem(AggregatedItem.fromOffline(pending));
              expect(service.inFlightItemIds, isEmpty);
              expect(ranges, isEmpty);
              // A previous refusal must not strand the item once the old
              // writer has gone and its absence can be confirmed.
              lookupFails = false;
              tasks.remove('70119::old');
              await logic.retry(id);
              expect(attempts(), 5);
            }
          } else {
            cancelFailure = null;
            if (scenario.endsWith('resume')) {
              await logic.resume(id);
            } else {
              await logic.retry(id);
            }
            expect(attempts(), 2);
          }
          await notifications.finished.future.timeout(
            const Duration(seconds: 10),
          );
          await logic.refresh();
          expect(repo.pendingMacMigrations, isEmpty);
          expect(pluginStorage.records, isEmpty);
          expect(staging.existsSync(), isFalse);
          expect(
            staging.parent.listSync().single.path,
            endsWith('background_downloader70118'),
          );
          expect(ranges, [null], reason: 'new writer starts at byte zero');
          final done = (await repo.getItem(id))!;
          expect(done.downloadStatus, 2);
          expect(logic.statusFor(id)?.migrationFailed, false);
          expect(File(done.localFilePath!).readAsBytesSync(), bytes);
          return;
        }
        logic.dispose();
        await network.events.close();

        // The following startup can retry the exact same plugin record.
        cancelFailure = null;
        service.dispose();
        service = DownloadService(
          client,
          notifications,
          deferPhoneRecovery: true,
        )..installPhoneTransfer(repo, hook, storage: _Storage(owned));
        await service.recoverIncompleteDownloads();
        expect(repo.pendingMacMigrations, isEmpty);
        expect(tasks, isNot(contains('70119::old')));
      }
      final row = (await repo.getItem(id))!;
      if (upgrade) {
        expect(
          calls
              .where((c) => c.method == 'cancelTasksWithIds')
              .any((c) => (c.arguments as List).contains('70119::old')),
          true,
        );
        expect(
          pluginStorage.records.keys,
          concurrent ? ['70118::active'] : isEmpty,
        );
        if (concurrent) {
          expect(tasks, contains('70118::active'));
          expect(
            File(
              '${root.path}/.incoming/com.bbflight.background_downloader70119.bak',
            ).lengthSync(),
            2048,
          );
        }
        expect(
          File('${root.path}/.incoming/com.bbflight.background_downloader70119')
              .existsSync(),
          false,
        );
        expect(
          File('${root.path}/.incoming/com.bbflight.background_downloader70118')
              .existsSync(),
          true,
        );
        expect(row.parsedMetadata['EmbyViewDownloadQueued'], true);
      }
      if (outage || mixed || retryOwned) {
        final sync = _Sync(), network = _Network();
        when(() => sync.syncPhoneProgress(client, serverId: 's'))
            .thenAnswer((_) async => const SyncResult(synced: 0, failed: 0));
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
        final paused = Completer<void>();
        logic.addListener(() {
          if (!paused.isCompleted &&
              logic.statusFor(id)?.status == PhoneDownloadStatus.paused) {
            paused.complete();
          }
        });
        await logic.start();
        expect(logic.statusFor(id)?.migrationFailed, false);
        if (mixed) {
          expect(logic.statusFor('70118')?.migrationFailed, true);
          expect(logic.statusFor('70118')?.error, contains('无法确认'));
        } else if (retryOwned) {
          expect(ranges, isEmpty);
          listFails = false;
          await service.recoverIncompleteDownloads();
          expect((await repo.getItem(id))!.localFilePath, old);
          await logic.retry(id);
        } else {
          await paused.future.timeout(const Duration(seconds: 10));
          expect(service.inFlightItemIds, isEmpty);
          expect(queries, 3);
          expect(ranges, isEmpty);
          outage = false;
          network.events.add(PhoneNetworkKind.offline);
          network.events.add(PhoneNetworkKind.wifi);
        }
        await notifications.finished.future.timeout(
          const Duration(seconds: 10),
        );
      } else {
        await service.downloadItem(
          AggregatedItem.fromOffline(row),
          mediaSourceId: source,
        );
      }
      if (previous != null) expect(previous.readAsBytesSync(), bytes);
      expect(ranges, [upgrade ? null : 'bytes=2048-']);
      expect((await repo.getItem(id))!.parsedMetadata[evMacNativeOriginalKey], true);
      expect(enqueued.isCompleted, false);
      final done = (await repo.getItem(id))!;
      expect(done.downloadStatus, 2);
      expect(File(done.localFilePath!).readAsBytesSync(), bytes);
    });
  }

  for (final fallback in [
    'Mac original without validator',
    'TLS rejection',
    'native start timeout',
    'stale running record',
    'native record read failure',
  ]) {
    test(
      '$fallback uses the resumable phone fallback without deleting partial bytes',
      () async {
        final mac = fallback == 'Mac original without validator';
        if (mac) {
          debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
        }
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final firstDone = Completer<void>();
        addTearDown(() async {
          if (!firstDone.isCompleted) firstDone.complete();
          await server.close(force: true);
        });
        when(() => client.baseUrl)
            .thenReturn('http://127.0.0.1:${server.port}');
        final resolver = _Resolver();
        when(
          () => resolver.resolve(
            any(),
            mediaSourceId: any(named: 'mediaSourceId'),
          ),
        ).thenAnswer((_) async => null);
        final hook = _FallbackHook(resolver, _Subtitles());
        addTearDown(hook.dispose);
        service.installPhoneTransfer(repo, hook);
        final fixtureItems = client.itemsApi;
        when(() => fixtureItems.getItem('ep', fields: any(named: 'fields')))
            .thenAnswer(
              (_) async => {
                ...raw,
                'DateModified': '2026-12-10T12:00:00Z',
                'MediaSources': [
                  {'Id': 'source', 'Container': 'mkv', 'Size': 8192},
                ],
              },
            );
        final data = [...mediaBytes, ...List.filled(8192 - 4, 7)];
        final ranges = <String?>[];
        server.listen((request) async {
          final range = request.headers.value('range');
          ranges.add(range);
          final start = range == null
              ? 0
              : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
          request.response.bufferOutput = false;
          request.response.headers.contentType = ContentType.binary;
          request.response.contentLength = data.length - start;
          if (!mac) request.response.headers.set('etag', '"fixture"');
          if (start > 0) {
            request.response.statusCode = 206;
            request.response.headers.set(
              'content-range',
              'bytes $start-8191/8192',
            );
          }
          try {
            if (ranges.length == 1) {
              request.response.add(data.sublist(0, 2048));
              await request.response.flush();
              await firstDone.future;
            } else {
              request.response.add(data.sublist(start));
            }
            await request.response.close();
          } catch (_) {}
        });
        var paused = false;
        service.addListener(() {
          if (!paused &&
              (service.activeDownloads['ep']?.bytesReceived ?? 0) >= 2048) {
            paused = true;
            hook.setWifiPolicy('ep', needsWifi: true, blocked: true);
          }
        });
        final run = service.downloadItem(
          AggregatedItem(
            id: 'ep',
            serverId: 's',
            rawData: {
              ...raw,
              'MediaSources': [
                {'Id': 'source', 'Container': 'mkv', 'Size': 8192},
              ],
            },
          ),
        );
        if (mac) {
          await hook.waiting.future.timeout(const Duration(seconds: 8));
          expect(enqueued.isCompleted,false);
          hook.setWifiPolicy('ep', needsWifi:true, blocked:false);
          await run.timeout(const Duration(seconds: 8));
          expect(ranges,[null,'bytes=2048-']);
          expect((await repo.getItem('ep'))!.downloadStatus,2);
          return;
        }
        final task = await enqueued.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            throw StateError(
              'No native task: ${service.activeDownloads['ep']?.error}',
            );
          },
        );
        if (fallback == 'TLS rejection') {
          coordinator.status(
            bgd.TaskStatusUpdate(
              task,
              bgd.TaskStatus.failed,
              bgd.TaskFileSystemException(
                'SSLHandshakeException: Trust anchor for certification path not found',
              ),
            ),
          );
        }
        Timer? restoreReads;
        if (fallback == 'stale running record') {
          tasks.remove(task.taskId);
          pluginStorage.records[task.taskId] = bgd.TaskRecord(
            task,
            bgd.TaskStatus.running,
            0,
            8192,
          );
        } else if (fallback == 'native record read failure') {
          pluginStorage.failReads = true;
          restoreReads = Timer(const Duration(seconds: 23), () {
            pluginStorage.failReads = false;
          });
        }
        addTearDown(() => restoreReads?.cancel());
        await hook.waiting.future.timeout(const Duration(seconds: 48));
        final path = File(await task.filePath());
        expect(
          await File('${path.path}.partial').readAsBytes(),
          data.sublist(0, 2048),
        );
        expect(await path.exists(), false);
        expect((await repo.getItem('ep'))!.downloadStatus, 1);
        hook.setWifiPolicy('ep', needsWifi: true, blocked: false);
        await run.timeout(const Duration(seconds: 6));
        expect(ranges, [null, 'bytes=2048-']);
        expect((await repo.getItem('ep'))!.downloadStatus, 2);
        expect(await path.readAsBytes(), data);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  }

  test('native publication completes offline even when the final status callback never arrives', () async {
    final run = service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    final task = await enqueued.future;
    await emitNative('progressUpdate', task, [0.999, 4, 1.0, 10]);
    await publishNative(task, mediaBytes);
    service.setPhoneNetworkBlocked('ep', true);
    await run.timeout(const Duration(seconds: 3));
    expect((await repo.getItem('ep'))!.downloadStatus, 2);
    expect(await File(await task.filePath()).readAsBytes(), mediaBytes);
    expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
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

  for (final throws in [false, true]) {
    for (final segment in [false, true]) {
      test(
        'failed pause throws=$throws segment=$segment retries while blocked and waits for late paused status',
        () async {
          failedPauses = 1;
          throwPause = throws;
          pauseEntered = Completer<void>();
          final events = StreamController<void>.broadcast(sync: true);
          addTearDown(events.close);
          var blocked = false;
          final allowed = Completer<void>();
          final file = File('${root.path}/pause-segment.mkv');
          final run = segment
              ? SegmentedTransfer(partBytes: 4096).transfer(
                  destination: file,
                  total: 4096,
                  mediaSourceId: 'source',
                  freshAddress: () async => address,
                  cancelToken: CancelToken(),
                  wifiOnly: true,
                  pauseEvents: events.stream,
                  isPaused: () => blocked,
                  waitUntilResumed: () async {
                    if (blocked) await allowed.future;
                  },
                  waitUntilAssemblyAllowed: () async {},
                  onProgress: (_, _, {bytesPerSecond}) {},
                )
              : service.downloadItem(
                  AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
                );
          final task = await enqueued.future;
          await emitStatus(task, bgd.TaskStatus.running);
          blocked = true;
          if (segment) {
            events.add(null);
          } else {
            service.setPhoneNetworkBlocked('ep', true);
          }
          await pauseEntered!.future.timeout(const Duration(seconds: 6));
          expect(
            calls.where((c) => c.method == 'pause').length,
            greaterThanOrEqualTo(2),
          );
          blocked = false;
          allowed.complete();
          if (!segment) service.setPhoneNetworkBlocked('ep', false);
          await pumpEvents();
          expect(calls.where((c) => c.method == 'enqueue').length, 1);
          final staging = File('${root.path}/retained-prefix');
          await staging.writeAsBytes(List.filled(segment ? 2048 : 2, 7));
          await emitNative('resumeData', task, [
            staging.path,
            segment ? 2048 : 2,
            'etag',
          ]);
          await emitStatus(task, bgd.TaskStatus.paused);
          await pumpEvents();
          expect(calls.where((c) => c.method == 'enqueue').length, 2);
          if (segment) {
            await staging.writeAsBytes(
              List.filled(2048, 9),
              mode: FileMode.append,
            );
            staging.renameSync(await task.filePath());
            await emitStatus(task, bgd.TaskStatus.complete, start: 2048);
          } else {
            await finish(task);
          }
          await run;
          expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
        },
      );
    }
  }

  test(
    'segment .999 publication with no final callback is reconciled offline',
    () async {
      final file = File('${root.path}/no-callback.mkv');
      final run = SegmentedTransfer(partBytes: 4096).transfer(
        destination: file,
        total: 4096,
        mediaSourceId: 'source',
        freshAddress: () async => address,
        cancelToken: CancelToken(),
        wifiOnly: true,
        onProgress: (_, _, {bytesPerSecond}) {},
      );
      final task = await enqueued.future;
      await emitStatus(task, bgd.TaskStatus.running);
      await emitNative('progressUpdate', task, [0.999, 4096, 1.0, 10]);
      bgd.FileDownloader().isConnected = false;
      await publishNative(task, List.filled(4096, 9));
      await run.timeout(const Duration(seconds: 6));
      expect(await file.readAsBytes(), List.filled(4096, 9));
      expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
      // A delayed final callback has no owner and cannot change the checkpoint.
      await emitStatus(task, bgd.TaskStatus.complete);
      expect(await file.length(), 4096);
    },
  );

  test('completed .pending segment after process death is never registered as a movie', () async {
    final lease = (await repo.beginJob('ep'))!;
    final dir = await lease.directory(root).create(recursive: true);
    final finalPath = '${dir.path}/media.mkv';
    final parts = await SegmentedTransfer.partsFor(finalPath).create();
    final pending = File('${parts.path}/0.evpart-1-1.pending');
    await pending.writeAsBytes(List.filled(4096, 7));
    await File('${parts.path}/manifest.json').writeAsString(
      jsonEncode({'size': 4096, 'partBytes': 4096, 'source': 'source'}),
    );
    await repo.upsertItem(
      DownloadedItemsCompanion(
        itemId: const Value('ep'),
        serverId: const Value('s'),
        type: const Value('Movie'),
        name: const Value('Fixture'),
        metadataJson: Value(jsonEncode({...raw, evSegmentedDownloadKey: true})),
        localFilePath: Value(finalPath),
        downloadStatus: const Value(1),
      ),
    );
    final task = bgd.DownloadTask(
      taskId: 'evpart-1-1',
      url: address.streamUrl,
      directory: parts.path.substring(1),
      baseDirectory: bgd.BaseDirectory.root,
      filename: '0.evpart-1-1.pending',
      group: SegmentedTransfer.group,
      metaData: jsonEncode({
        'itemId': 'ep',
        'EmbyViewJobServerId': 's',
        'EmbyViewJobGeneration': lease.generation,
      }),
    );
    tasks[task.taskId] = task;
    pluginStorage.records[task.taskId] = bgd.TaskRecord(
      task,
      bgd.TaskStatus.complete,
      1,
      4096,
    );
    await service.recoverPhoneSegmentTasks();
    final row = (await repo.getItem('ep'))!;
    expect(row.downloadStatus, 1);
    expect(row.localFilePath, finalPath);
    expect(await File(finalPath).exists(), false);
    // Restart downloads the uncommitted segment, rather than adopting pending.
    final fetched = <int>[];
    await SegmentedTransfer(
      partBytes: 4096,
      downloadPart: (_, path, start, end, total, token, wifi, report) async {
        fetched.add(start);
        await path.writeAsBytes(List.filled(4096, 9));
      },
    ).transfer(
      destination: File(finalPath),
      total: 4096,
      mediaSourceId: 'source',
      freshAddress: () async => address,
      cancelToken: CancelToken(),
      wifiOnly: false,
      onProgress: (_, _, {bytesPerSecond}) {},
    );
    expect(fetched, [0]);
    expect(await File(finalPath).readAsBytes(), List.filled(4096, 9));
  });

  test(
    'same server user switch ignores old user completion failure and recovery',
    () async {
      final old = PhoneOfflineRepository(db, 's', userId: 'a');
      final next = PhoneOfflineRepository(db, 's', userId: 'b');
      final lease = (await old.beginJob('ep'))!;
      final file = File('${root.path}/old-user.mkv');
      await file.writeAsBytes(mediaBytes);
      await old.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('ep'),
          serverId: const Value('s'),
          name: const Value('Fixture'),
          type: const Value('Movie'),
          metadataJson: Value(jsonEncode(raw)),
          localFilePath: Value(file.path),
          fileSizeBytes: const Value(4),
          downloadStatus: const Value(1),
        ),
      );
      final task = bgd.DownloadTask(
        taskId: 'user-a',
        url: address.streamUrl,
        filename: 'old-user.mkv',
        directory: root.path.substring(1),
        baseDirectory: bgd.BaseDirectory.root,
        group: BackgroundDownloadCoordinator.mediaGroup,
        metaData: jsonEncode({
          'itemId': 'ep',
          'EmbyViewJobServerId': 's',
          'EmbyViewJobUserId': 'a',
          'EmbyViewJobGeneration': lease.generation,
        }),
      );
      tasks[task.taskId] = task;
      pluginStorage.records[task.taskId] = bgd.TaskRecord(
        task,
        bgd.TaskStatus.complete,
        1,
        4,
      );
      final oldParts = await Directory(
        '${root.path}/EmbyViewPhone/s/ep/job-1/media.mkv.embyview-parts',
      ).create(recursive: true);
      final oldPending = File('${oldParts.path}/0.evpart-8-1.pending');
      await oldPending.writeAsBytes([7, 7]);
      final oldSegment = task.copyWith(
        taskId: 'old-segment',
        group: SegmentedTransfer.group,
        directory: oldParts.path.substring(1),
        filename: '0.evpart-8-1.pending',
      );
      tasks[oldSegment.taskId] = oldSegment;
      pluginStorage.records[oldSegment.taskId] = bgd.TaskRecord(
        oldSegment,
        bgd.TaskStatus.running,
        .5,
        4,
      );
      service.installPhoneTransfer(next, service.phoneTransferHook!);
      await service.recoverPhoneSegmentTasks();
      coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.complete));
      coordinator.status(bgd.TaskStatusUpdate(task, bgd.TaskStatus.failed));
      coordinator.progress(bgd.TaskProgressUpdate(task, .9, 4));
      await pumpEvents();
      expect((await next.getItem('ep'))!.downloadStatus, 1);
      expect(await file.readAsBytes(), mediaBytes);
      expect(pluginStorage.records.containsKey(task.taskId), true);
      expect(pluginStorage.records.containsKey(oldSegment.taskId), true);
      expect(await oldPending.readAsBytes(), [7, 7]);
      expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
    },
  );

  for (final failure in [
    bgd.TaskHttpException('Not found', 404),
    bgd.TaskFileSystemException('No space left on device'),
    bgd.TaskFileSystemException(
      'SSLHandshakeException: certificate verification failed',
    ),
  ]) {
    test(
      'native segment preserves ${failure.exceptionType} when offline arrives with its error',
      () async {
        final events = StreamController<void>.broadcast(sync: true);
        addTearDown(events.close);
        var blocked = false;
        final run = SegmentedTransfer(partBytes: 4096).transfer(
          destination: File('${root.path}/hard-error.mkv'),
          total: 4096,
          mediaSourceId: 'source',
          freshAddress: () async => address,
          cancelToken: CancelToken(),
          wifiOnly: false,
          pauseEvents: events.stream,
          isPaused: () => blocked,
          waitUntilResumed: () async {
            if (blocked) await Completer<void>().future;
          },
          onProgress: (_, _, {bytesPerSecond}) {},
        );
        final caught = expectLater(
          run,
          throwsA(
            failure is bgd.TaskHttpException
                ? isA<DioException>()
                : failure.description.contains('SSL')
                ? isA<HandshakeException>()
                : isA<FileSystemException>(),
          ),
        );
        final task = await enqueued.future;
        await emitStatus(task, bgd.TaskStatus.running);
        blocked = true;
        bgd.FileDownloader().isConnected = false;
        events.add(null);
        await emitNative('statusUpdate', task, [
          bgd.TaskStatus.failed.index,
          failure.exceptionType,
          failure.description,
          failure is bgd.TaskHttpException ? failure.httpResponseCode : -1,
          null,
        ]);
        if (failure.description.contains('No space')) {
          // The result must arrive in memory even when its disk receipt cannot
          // be published. No real device disk is filled by this unit test.
          await Directory('${await task.filePath()}.native-state.json')
              .create();
        }
        // Android's finish callback retains the original failure even though
        // the Dart plugin consumed the status and emitted waitingToRetry.
        await task.options!.onTaskFinishedCallBack!(
          bgd.TaskStatusUpdate(task, bgd.TaskStatus.failed, failure),
        );
        await caught.timeout(const Duration(seconds: 6));
        expect(calls.where((c) => c.method == 'enqueue').length, 1);
      },
    );
  }

  test('download page retains known HTTP disk and TLS failure reasons while offline and paused', () async {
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
    addTearDown(() async {
      logic.dispose();
      await network.events.close();
    });
    await logic.start();
    network.events.add(PhoneNetworkKind.offline);
    for (final reason in ['HTTP 404', '存储空间不足', '证书校验失败']) {
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: Value(reason),
          serverId: const Value('s'),
          name: Value(reason),
          type: const Value('Movie'),
          metadataJson: const Value('{}'),
          downloadStatus: const Value(3),
          errorMessage: Value(reason),
        ),
      );
      when(() => service.phoneTransferHook!.isPaused(reason)).thenReturn(true);
    }
    await logic.refresh();
    for (final entry in logic.active) {
      expect(entry.status, PhoneDownloadStatus.failed);
      expect(entry.error, entry.title);
    }
    expect(logic.active.length, 3);
  });

  for (final change in [
    'none',
    'finish',
    'pause',
    '403',
    'etag',
    'date',
    'total',
  ]) {
    test('115 shared version across native parts: $change', () async {
      const id = '70119', source = 'mediasource_70119';
      const part = 4096, size = part * 3;
      final tag = change == 'etag' || change == 'date';
      final old = [...mediaBytes, ...List.filled(size - 4, 1)];
      final updated = [...mediaBytes, ...List.filled(size - 4, 2)];
      var changed = false, versionReads = 0, resolutions = 0;
      Map<String, dynamic> item() => {
        'Id': id,
        'Name': '走向共和结尾',
        'Type': 'Episode',
        'MediaType': 'Video',
        'DateModified': changed && !tag && change != 'total'
            ? '2026-11-11T08:29:19.0000000Z'
            : '2026-11-11T08:29:18.0000000Z',
        'MediaSources': [
          {'Id': source, 'Container': 'strm', 'Size': 0},
        ],
      };
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(request.headers.value('range'), 'bytes=0-0');
        request.response.statusCode = 206;
        request.response.headers.set('content-range', 'bytes 0-0/$size');
        request.response.add([0]);
        await request.response.close();
      });
      final api = client.itemsApi;
      when(() => api.getItem(id, fields: any(named: 'fields')))
          .thenAnswer((call) async {
            if (call.namedArguments[#fields] == 'MediaSources,DateModified') {
              versionReads++;
            }
            return item();
          });
      when(() => api.getMediaSegments(id)).thenAnswer((_) async => []);
      final resolver = _Resolver(), subtitles = _Subtitles();
      when(() => subtitles.library).thenThrow(folderUnavailable);
      when(() => resolver.resolve(any(), mediaSourceId: source))
          .thenAnswer((_) async {
            resolutions++;
            return StreamResolutionResult(
              streamUrl: 'http://127.0.0.1:${server.port}/media',
              mediaSourceId: source,
              playMethod: StreamPlayMethod.directPlay,
            );
          });
      final hook = PhoneTransferHook(
        resolver: resolver,
        subtitles: subtitles,
        isAnime: (_) => false,
        segmentedTransfer: SegmentedTransfer(partBytes: part),
      );
      addTearDown(hook.dispose);
      service.installPhoneTransfer(repo, hook);
      final run = HttpOverrides.runWithHttpOverrides(
        () => service.downloadItem(
          AggregatedItem(id: id, serverId: 's', rawData: item()),
          mediaSourceId: source,
        ),
        _ProbeHttp(),
      );
      Future<bgd.Task> next(int start) async {
        final task = await enqueued.future.timeout(const Duration(seconds: 5));
        enqueued = Completer<bgd.Task>();
        expect(task.headers['Range'], 'bytes=$start-${start + part - 1}');
        return task;
      }

      Future<void> deliver(
        bgd.Task task,
        int start, {
        bool wrongTotal = false,
      }) async {
        final end = start + part;
        await publishNative(
          task,
          (changed ? updated : old).sublist(start, end),
        );
        await emitNative('statusUpdate', task, [
          bgd.TaskStatus.complete.index,
          null,
          {
            'content-range':
                'bytes $start-${end - 1}/${wrongTotal ? size + 1 : size}',
            if (tag) ...{
              'ETag': changed && change == 'etag' ? '"new"' : '"old"',
              'Last-Modified': changed && change == 'date'
                  ? 'Wed, 11 Nov 2026 08:29:19 GMT'
                  : 'Wed, 11 Nov 2026 08:29:18 GMT',
            },
          },
          206,
          null,
          null,
        ]);
      }

      await deliver(await next(0), 0);
      final second = await next(part);
      expect(versionReads, 0);
      expect(resolutions, 1);
      if (tag) expect(second.headers['If-Range'], '"old"');
      changed = change != 'none';
      if (change == 'pause') {
        hook.pause(id);
        await Future<void>.delayed(Duration.zero);
        hook.resume(id);
      } else if (change == '403') {
        final failure = bgd.TaskHttpException('expired', 403);
        await emitNative('statusUpdate', second, [
          bgd.TaskStatus.failed.index,
          failure.exceptionType,
          failure.description,
          403,
          null,
        ]);
      } else {
        await deliver(second, part, wrongTotal: change == 'total');
        if (!changed || change == 'finish') {
          await deliver(await next(2 * part), 2 * part);
        }
      }
      if (changed) {
        final restarted = await next(0);
        expect(versionReads, 1);
        expect((await repo.getItem(id))!.downloadStatus, 1);
        expect(notifications.finished.isCompleted, false);
        final directory = File(await restarted.filePath()).parent;
        expect(
          directory.listSync().where((e) => e.path.endsWith('.part')),
          isEmpty,
        );
        await deliver(restarted, 0);
        await deliver(await next(part), part);
        await deliver(await next(2 * part), 2 * part);
      }
      await run;
      expect(versionReads, changed ? 2 : 1);
      if (!changed) expect(resolutions, 1);
      final row = (await repo.getItem(id))!;
      expect(row.downloadStatus, 2);
      expect(
        File(row.localFilePath!).readAsBytesSync(),
        changed ? updated : old,
      );
    });
  }

  for (final status in ['valid', '200', 'wrong total']) {
    test('verified plugin segment checks response before publication $status', () async {
      final target = File('${root.path}/movie.mkv');
      final run = SegmentedTransfer(partBytes: 4096).transfer(
        destination: target,
        total: 4096,
        mediaSourceId: 'source',
        freshAddress: () async => address,
        cancelToken: CancelToken(),
        wifiOnly: false,
        proof: const SegmentProof(4096, '"v1"', null),
        onProgress: (_, _, {bytesPerSecond}) {},
      );
      final result = status == 'valid'
          ? run
          : expectLater(run, throwsA(isA<RestartSegments>()));
      final task = await enqueued.future;
      expect(task.headers['If-Range'], '"v1"');
      expect(task.allowPause, false);
      expect(task.retries, 0);
      await publishNative(task, List.filled(4096, 1));
      await emitNative('statusUpdate', task, [
        bgd.TaskStatus.complete.index, null,
        {'content-range': status == 'wrong total' ? 'bytes 0-4095/8192' : 'bytes 0-4095/4096'},
        status == '200' ? 200 : 206, null, null,
      ]);
      await result;
      expect(target.existsSync(), status == 'valid');
    });
  }

  for (final bad in [
    'unretained prefix',
    'end',
    'total',
    'content-length',
    'written length',
  ]) {
    test('native completed segment rejects inconsistent $bad', () async {
      final pending = File('${root.path}/0.evpart-2-1.pending');
      final run = SegmentedTransfer.nativeDownloadPart(
        address,
        pending,
        0,
        4095,
        8192,
        CancelToken(),
        false,
        (_, _) {},
      );
      final caught = expectLater(run, throwsA(isA<HttpException>()));
      final task = await enqueued.future;
      await emitStatus(task, bgd.TaskStatus.running);
      await publishNative(
        task,
        List.filled(bad == 'written length' ? 4095 : 4096, 7),
      );
      await emitNative('statusUpdate', task, [
        bgd.TaskStatus.complete.index,
        null,
        {
          'content-range':
              'bytes ${bad == 'unretained prefix' ? 2048 : 0}-${bad == 'end' ? 4094 : 4095}/${bad == 'total' ? 16384 : 8192}',
          'content-length': bad == 'content-length' ? '2048' : '4096',
        },
        206,
        null,
        null,
      ]);
      await caught;
    });
  }

  test('positive .999 progress with broken file watcher still polls the native publication', () async {
    service.phoneFileEvents = (_) =>
        throw const FileSystemException('watch unavailable');
    final run = service.downloadItem(
      AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
    );
    final task = await enqueued.future;
    await emitNative('progressUpdate', task, [0.999, 4, 1.0, 10]);
    await publishNative(task, mediaBytes);
    service.setPhoneNetworkBlocked('ep', true);
    await run.timeout(const Duration(seconds: 6));
    expect((await repo.getItem('ep'))!.downloadStatus, 2);
    expect(calls.where((c) => c.method == 'cancelTasksWithIds'), isEmpty);
  });

  for (final failure in [
    bgd.TaskHttpException('Not found', 404),
    bgd.TaskFileSystemException('No space left on device'),
  ]) {
    test(
      'whole phone task retains ${failure.description} while offline instead of trying more endpoints',
      () async {
        final run = service.downloadItem(
          AggregatedItem(id: 'ep', serverId: 's', rawData: raw),
        );
        final task = await enqueued.future;
        await emitStatus(task, bgd.TaskStatus.running);
        service.setPhoneNetworkBlocked('ep', true);
        bgd.FileDownloader().isConnected = false;
        await emitNative('statusUpdate', task, [
          bgd.TaskStatus.failed.index,
          failure.exceptionType,
          failure.description,
          failure is bgd.TaskHttpException ? failure.httpResponseCode : -1,
          null,
        ]);
        await task.options!.onTaskFinishedCallBack!(
          bgd.TaskStatusUpdate(task, bgd.TaskStatus.failed, failure),
        );
        await run.timeout(const Duration(seconds: 6));
        final row = (await repo.getItem('ep'))!;
        expect(row.downloadStatus, 3);
        expect(
          row.errorMessage,
          contains(failure is bgd.TaskHttpException ? '服务器出错，请稍后重试' : '存储空间不足'),
        );
        expect(calls.where((c) => c.method == 'enqueue').length, 1);
      },
    );
  }
}
