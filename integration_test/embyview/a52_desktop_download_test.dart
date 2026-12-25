import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:integration_test/integration_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/services/background_download_coordinator.dart';
import 'package:moonfin/data/services/download_notification_service.dart';
import 'package:moonfin/data/services/download_service.dart';
import 'package:moonfin/data/services/pending_rating_store.dart';
import 'package:moonfin/data/services/storage_path_service.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/downloads/download_platform.dart';
import 'package:moonfin/embyview/downloads/download_source.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/playback/mac_clip_capturer.dart';
import 'package:moonfin/embyview/playback/moonfin_playback.dart';
import 'package:moonfin/embyview/playback/phone_local_playback.dart';
import 'package:moonfin/embyview/subtitles/subtitle_service.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/playback/aether_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:playback_core/playback_core.dart' show PlaybackManager;
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

// The isolated acceptance account has no NAS credentials. A missing sidecar
// is optional in production too; the original media pipeline stays real.
class _NoNas implements AccountSubtitles {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError("No NAS in isolated acceptance");
}

class _Network implements PhoneNetworkMonitor {
  PhoneNetworkKind kind = PhoneNetworkKind.other;
  final changes = StreamController<PhoneNetworkKind>.broadcast();
  @override
  Future<PhoneNetworkKind> currentNetwork() async => kind;
  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => changes.stream;
  void set(PhoneNetworkKind value) {
    kind = value;
    changes.add(value);
  }
}

Future<void> _wait(
  WidgetTester tester,
  bool Function() done,
  String label, {
  Duration timeout = const Duration(seconds: 90),
}) async {
  final watch = Stopwatch()..start();
  while (!done() && watch.elapsed < timeout) {
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), true, reason: label);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'A5-2 original download, unreachable server, native local play and restored UserData',
    (tester) async {
      expect(Platform.isMacOS, true, reason: 'Run on the actual macOS host');
      const base = String.fromEnvironment('EMBY_DEV_URL');
      const username = String.fromEnvironment('EMBY_DEV_USERNAME');
      const password = String.fromEnvironment('EMBY_DEV_PASSWORD');
      expect(
        base.isNotEmpty && username.isNotEmpty && password.isNotEmpty,
        true,
        reason: 'Inject the configured acceptance account with secrets run',
      );
      await windowManager.ensureInitialized();
      final output = debugPrint;
      // Never let the native/backend diagnostics print a signed remote URL.
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null &&
            !message.contains('http') &&
            !message.contains(base) &&
            !message.contains(password))
          output(message, wrapWidth: wrapWidth);
      };
      ServerLog.sink = null;
      final work = await Directory.current.createTemp('.a52-real-host-');
      final db = OfflineDatabase(NativeDatabase.memory());
      final network = _Network();
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      final storage = DesktopDownloadStorage(
        applicationSupport: () async => work,
      );
      final di = GetIt.instance;
      di.registerSingleton<UserPreferences>(prefs);
      di.registerSingleton<StoragePathService>(storage);
      final coordinator = BackgroundDownloadCoordinator(prefs);
      di.registerSingleton<BackgroundDownloadCoordinator>(coordinator);
      var offlineRequests = 0;
      final offlinePaths = <String>[];
      var unreachable = false;
      final client = EmbyMediaServerClient(
        baseUrl: base,
        deviceInfo: const DeviceInfo(
          id: 'embyview-a52-test',
          name: 'EmbyView A52',
          appName: 'EmbyViewTest',
          appVersion: '1',
        ),
        interceptors: [
          InterceptorsWrapper(
            onRequest: (o, h) {
              if (unreachable) {
                offlineRequests++;
                offlinePaths.add(o.uri.path);
              }
              h.next(o);
            },
          ),
        ],
      );
      DownloadsLogic? logic;
      DownloadService? service;
      MoonfinPlaybackAdapter? playback;
      MacClipNativePlayback? native;
      AetherBackend? backend;
      PlaybackManager? manager;
      String? selected;
      Map<String, dynamic>? backup;
      final restore = Dio(BaseOptions(baseUrl: base));
      try {
        final auth = await client.authApi.authenticateByName(
          username,
          password,
        );
        final user = Map<String, dynamic>.from(auth['User'] as Map);
        expect((user['Name'] as String).toLowerCase(), 'sfw');
        client.userId = user['Id'] as String;
        client.accessToken = auth['AccessToken'] as String;
        restore.options.headers['X-Emby-Token'] = client.accessToken;
        final serverId = auth['ServerId'] as String;
        final repo = DownloadPlatform.desktop.repository(
          db,
          serverId,
          client.userId!,
        )!;
        final result = await client.itemsApi.getItems(
          includeItemTypes: ['Episode'],
          recursive: true,
          sortBy: 'Runtime',
          sortOrder: 'Ascending',
          limit: 12000,
          fields: 'MediaSources,Path,RunTimeTicks,UserData',
          enableUserData: true,
        );
        final candidates = (result['Items'] as List)
            .whereType<Map>()
            .where(
              (row) =>
                  (row['RunTimeTicks'] as num? ?? 0) > 100000000 &&
                  (row['MediaSources'] as List? ?? []).whereType<Map>().any(
                    (s) =>
                        (s['Size'] as num? ?? 0) > 0 &&
                        (s['Size'] as num) <= 50000000,
                  ),
            )
            .toList();
        expect(
          candidates,
          isNotEmpty,
          reason: 'A real episode of at most 50 MB is required',
        );
        final raw = await client.itemsApi.getItem(
          candidates.first['Id'] as String,
        );
        selected = raw['Id'] as String;
        backup = Map<String, dynamic>.from(raw['UserData'] as Map);
        final source = (raw['MediaSources'] as List)
            .whereType<Map>()
            .firstWhere(
              (s) =>
                  (s['Size'] as num? ?? 0) > 0 &&
                  (s['Size'] as num) <= 50000000,
            );
        final sourceId = source['Id'] as String;
        output('A52 selected item=$selected bytes=${source['Size']}');
        final transfer = PhoneTransferHook(
          resolver: PhoneDownloadSourceResolver(client),
          subtitles: _NoNas(),
          isAnime: (_) => false,
        );
        final downloadService = service =
            DownloadService(
              client,
              DownloadNotificationService(),
              deferPhoneRecovery: true,
            )..installPhoneTransfer(
              repo,
              transfer,
              storage: storage,
              supportsWifiOnly: false,
            );
        final sync = SyncService(repo, PendingRatingStore(store));
        final downloads = logic = DownloadsLogic(
          client: client,
          repository: repo,
          service: downloadService,
          transfer: transfer,
          prefs: prefs,
          sync: sync,
          isAnime: (_) => false,
          supportsWifiOnly: false,
          network: network,
        );
        SyncService.openPhoneWrites(client, repository: repo);
        SyncService.bindPhoneDelete(
          client,
          (item, generation) => downloadService.deletePhoneJob(
            item.id,
            expectedGeneration: generation,
            requireSession: true,
          ),
        );
        await downloads.start();
        expect(downloads.limitMb, 40960);
        expect(downloads.removeWatchedHours, 24);
        final queued = await downloads.download(
          PlayTarget(itemId: selected, mediaSourceId: sourceId),
        );
        expect(queued.status, DownloadResultStatus.queued);
        expect(queued.message, '已加入下载');
        await _wait(
          tester,
          () =>
              downloads.statusFor(selected!)?.status ==
                  PhoneDownloadStatus.complete ||
              downloads.statusFor(selected)?.status ==
                  PhoneDownloadStatus.failed,
          'download reached terminal state',
        );
        expect(
          downloads.statusFor(selected)?.status,
          PhoneDownloadStatus.complete,
          reason: downloads.statusFor(selected)?.error,
        );
        final downloaded = (await repo.getItem(selected))!;
        expect(downloaded.qualityPreset, 'original');
        final path = downloaded.localFilePath!;
        expect(await File(path).length(), source['Size']);
        output(
          'A52 download complete original bytes=${await File(path).length()}',
        );
        // Use the real local metadata + source resolver and the real Aether host.
        network.set(PhoneNetworkKind.offline);
        unreachable = true;
        client.baseUrl = 'http://127.0.0.1:1';
        var connectionRefused = false;
        try {
          await client.itemsApi.getItem(selected);
        } catch (_) {
          connectionRefused = true;
        }
        expect(
          connectionRefused,
          true,
          reason: 'Emby must actually be unreachable',
        );
        final local = PhoneLocalPlayback(
          repo,
          onStopped: downloads.localPlaybackStopped,
        );
        final resolution = await PhoneLocalStreamResolver(
          client,
          local,
        ).resolve(raw, mediaSourceId: sourceId);
        expect(resolution.isLocalMedia, true);
        expect(resolution.streamUrl, File(path).uri.toString());
        backend = AetherBackend(prefs);
        native = MacClipNativePlayback(backend);
        manager = PlaybackManager()..setBackend(backend);
        final player = playback = MoonfinPlaybackAdapter(
          manager: manager,
          client: client,
          native: native,
          serverId: serverId,
          phoneLocalPlayback: local,
          prefetch115: false,
          autoNext: false,
          supportsLocalAsr: false,
          userPreferences: prefs,
        );
        final target = (await downloads.openDownloaded(selected))!;
        final session = player.open(
          PlayTarget(
            itemId: target.itemId,
            mediaSourceId: target.mediaSourceId,
            startAt: Duration.zero,
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox.expand(child: session.videoSurface()),
          ),
        );
        await _wait(
          tester,
          () =>
              session.snapshot.position >= const Duration(seconds: 4) ||
              session.snapshot.failure != null,
          'Aether advances offline',
          timeout: const Duration(seconds: 45),
        );
        expect(session.snapshot.failure, isNull);
        expect(
          session.snapshot.position,
          greaterThanOrEqualTo(const Duration(seconds: 4)),
        );
        expect(
          native.snapshot.firstFrame,
          true,
          reason: 'Aether rendered a real video frame',
        );
        await session.close();
        final pending = (await repo.getItem(selected))!;
        expect(pending.progressSynced, false);
        expect(pending.playbackPositionTicks, greaterThanOrEqualTo(30000000));
        // Optional chapter/thumbnail lookups may fail in the background.
        // The source itself is a local file and already rendered above.
        output(
          'A52 offline native positionTicks=${pending.playbackPositionTicks}; unreachable server attempts=$offlineRequests paths=${offlinePaths.map((p) => p.replaceAll(client.userId!, '<user>')).toSet().join(',')}',
        );
        client.baseUrl = base;
        unreachable = false;
        network.set(PhoneNetworkKind.other);
        await downloads.localPlaybackStopped();
        final updated = await client.itemsApi.getItem(selected);
        final actual = updated['UserData'] as Map;
        expect(actual['PlaybackPositionTicks'], pending.playbackPositionTicks);
        expect((await repo.getItem(selected))!.progressSynced, true);
        output(
          'A52 UserData readback matched local ticks=${pending.playbackPositionTicks}',
        );
        await downloads.delete(selected);
        expect(await File(path).exists(), false);
        expect(await repo.getItem(selected), isNull);
        output('A52 local media and download row deleted');
      } finally {
        client.baseUrl = base;
        unreachable = false;
        try {
          await playback?.dispose();
          if (selected != null) await logic?.delete(selected);
          await logic?.close();
        } finally {
          try {
            // Always restore the one selected item, including when an assertion fails.
            if (selected != null && backup != null) {
              // Emby ignores null LastPlayedDate in UserData POST. Its
              // unplayed endpoint clears it before the full backup is restored.
              if (backup['LastPlayedDate'] == null) {
                await client.userLibraryApi.unmarkPlayed(selected);
              }
              await restore.post(
                '/Users/${client.userId}/Items/$selected/UserData',
                data: backup,
              );
              final restored =
                  (await client.itemsApi.getItem(selected))['UserData'] as Map;
              for (final key in [
                'PlaybackPositionTicks',
                'Played',
                'PlayCount',
                'LastPlayedDate',
                'IsFavorite',
                'Rating',
              ]) {
                expect(
                  restored[key],
                  backup[key],
                  reason: 'Restore original UserData.$key',
                );
              }
              output('A52 original UserData restored and verified');
            }
          } finally {
            service?.dispose();
            manager?.dispose();
            await native?.dispose();
            if (manager == null) backend?.dispose();
            await network.changes.close();
            await tester.pumpWidget(const SizedBox.shrink());
            await db.close();
            await di.reset();
            client.dispose();
            restore.close();
            await work.delete(recursive: true);
            debugPrint = output;
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
