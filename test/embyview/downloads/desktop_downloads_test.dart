import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/services/download_service.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/host.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/downloads/download_platform.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/verified_publication.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_page.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends Mock implements EmbyViewAccounts {}

class _Preferences extends Mock implements EmbyViewPreferences {}

class _Client extends Mock implements MediaServerClient {}

class _Service extends Mock implements DownloadService {
  @override
  Future<int?> deviceFreeBytes() async => null;
}

class _Transfer extends Mock implements PhoneTransferHook {}

class _Sync extends Mock implements SyncService {}

class _Network implements PhoneNetworkMonitor {
  @override
  Future<PhoneNetworkKind> currentNetwork() async => PhoneNetworkKind.cellular;
  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(
    () => registerFallbackValue(
      AggregatedItem(id: "fallback", serverId: "s", rawData: {}),
    ),
  );

  test(
    'desktop root, staging and artwork stay under application support',
    () async {
      final work = await Directory.current.createTemp('.a52-storage-');
      addTearDown(() => work.delete(recursive: true));
      final storage = DesktopDownloadStorage(
        applicationSupport: () async => work,
      );
      final root = await storage.getOfflineRoot();
      expect(root.path, '${work.path}/EmbyView/Downloads');
      expect((await storage.getStagingDir()).path, '${root.path}/.incoming');
      expect((await storage.getImageCacheDir()).path, '${root.path}/images');
      expect(await root.exists(), true);
    },
  );

  test(
    'exclusive publication never replaces an existing verified file',
    () async {
      final work = await Directory.current.createTemp('.a52-publish-');
      addTearDown(() => work.delete(recursive: true));
      final target = File('${work.path}/媒体.mp4');
      final first = File('${work.path}/first')..writeAsBytesSync([1, 2, 3]);
      expect(publishVerifiedDownload(first, target, 3), true);
      final second = File('${work.path}/second')..writeAsBytesSync([4, 5, 6]);
      expect(publishVerifiedDownload(second, target, 3), false);
      expect(target.readAsBytesSync(), [1, 2, 3]);
      expect(second.existsSync(), true);
      expect(
        () => publishVerifiedDownload(second, target, 2),
        throwsA(isA<HttpException>()),
      );
    },
  );

  testWidgets('settings refresh the mounted downloads limit for the active account', (tester) async {
    SharedPreferences.setMockInitialValues({
      'pref_last_server_id': 'server',
      'pref_last_user_id': 'user',
    });
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
    final db = OfflineDatabase(NativeDatabase.memory());
    final service = _Service(), client = _Client();
    when(() => service.activeDownloads).thenReturn({});
    when(() => service.phoneStorageShortfalls).thenReturn({});
    when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
    final downloads = DownloadsLogic(
      client: client,
      repository: DownloadPlatform.desktop.repository(db, 'server', 'user')!,
      service: service,
      transfer: _Transfer(),
      prefs: prefs,
      sync: _Sync(),
      isAnime: (_) => false,
      supportsWifiOnly: false,
      network: _Network(),
    );
    DownloadsLogic.current = downloads;
    addTearDown(() async {
      downloads.dispose();
      await SyncService.closePhoneWrites(client);
      await db.close();
      await GetIt.instance.unregister<UserPreferences>();
    });
    await tester.runAsync(downloads.start);
    final accounts = _Accounts(), preferences = _Preferences();
    when(() => accounts.snapshot).thenReturn(const AccountSnapshot(phase: AccountPhase.signedIn));
    when(() => accounts.changes).thenAnswer((_) => const Stream.empty());
    when(() => preferences.current).thenReturn(const LocalPreferences());
    when(() => preferences.changes).thenAnswer((_) => const Stream.empty());
    final settings = SettingsLogic(
      services: EmbyViewServices(accounts: accounts, preferences: preferences),
    );
    addTearDown(settings.dispose);
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(size: Size(1440, 900)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: EvThemeScope(
          themeMode: ThemeMode.cinema,
          child: EvScaleScope(sizeClass: EvSizeClass.desk, child: EvDownloadsPage()),
        ),
      ),
    ));
    expect(find.text('/ 40 GB'), findsOneWidget);
    await tester.runAsync(() async {
      final refreshed = Completer<void>();
      void onChanged() {
        if (downloads.limitMb == 20 * 1024 && !refreshed.isCompleted) refreshed.complete();
      }
      downloads.addListener(onChanged);
      await settings.setDownloadLimitMb(20 * 1024);
      await refreshed.future.timeout(const Duration(seconds: 3));
      downloads.removeListener(onChanged);
    });
    await tester.pump();
    expect(find.text('/ 20 GB'), findsOneWidget);
    expect(find.text('/ 40 GB'), findsNothing);
    await settings.refreshDownloadPrefs();
    expect(settings.state.downloadLimitMb, 20 * 1024);
  });

  for (final platform in [
    DownloadPlatform.desktop,
    DownloadPlatform.androidPhone,
    DownloadPlatform.unsupported,
  ]) {
    test(
      'platform $platform creates only supported logic and preserves defaults',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = PreferenceStore();
        await store.init();
        final prefs = UserPreferences(store);
        final db = OfflineDatabase(NativeDatabase.memory());
        GetIt.instance.registerSingleton<UserPreferences>(prefs);
        addTearDown(() async {
          await GetIt.instance.unregister<UserPreferences>();
          await db.close();
        });
        final repo = platform.repository(db, 'server', 'user');
        if (!platform.supportsDownloads) {
          expect(repo, isNull);
          return;
        }
        final service = _Service(), transfer = _Transfer(), sync = _Sync();
        final client = _Client();
        when(() => client.userId).thenReturn('user');
        when(() => client.accessToken).thenReturn('token');
        when(() => client.baseUrl).thenReturn('https://fixture.invalid');
        when(() => service.activeDownloads).thenReturn({});
        when(() => service.phoneStorageShortfalls).thenReturn({});
        when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
        when(() => sync.syncPhoneProgress(client, serverId: 'server'))
            .thenAnswer((_) async => const SyncResult(synced: 0, failed: 0));
        await prefs.set(UserPreferences.downloadWifiOnly, true);
        final logic = DownloadsLogic(
          client: client,
          repository: repo!,
          service: service,
          transfer: transfer,
          prefs: prefs,
          sync: sync,
          isAnime: (_) => false,
          supportsWifiOnly: platform.supportsWifiOnly,
          network: _Network(),
        );
        await logic.start();
        expect(repo.serverId, 'server');
        expect(repo.userId, 'user');
        expect(logic.limitMb, platform == DownloadPlatform.desktop ? 40960 : 0);
        expect(
          logic.removeWatchedHours,
          platform == DownloadPlatform.desktop ? 24 : -1,
        );
        expect(logic.wifiOnly, platform.supportsWifiOnly);
        logic.dispose();
        // Explicit unlimited and disabled settings survive a second session.
        await prefs.set(UserPreferences.downloadStorageLimitMb, 0);
        await prefs.setRemoveWatchedAfterHours(-1);
        final next = DownloadsLogic(
          client: client,
          repository: repo,
          service: service,
          transfer: transfer,
          prefs: prefs,
          sync: sync,
          isAnime: (_) => false,
          supportsWifiOnly: platform.supportsWifiOnly,
          network: _Network(),
        );
        await next.start();
        expect(next.limitMb, 0);
        expect(next.removeWatchedHours, -1);
        next.dispose();
        await SyncService.closePhoneWrites(client);
      },
    );
  }

  test('Android TV is disabled; Windows stays enabled with big-screen registration', () {
    DownloadPlatform resolve({
      bool android = false,
      bool tv = false,
      bool phone = false,
      bool mac = false,
      bool windows = false,
    }) => DownloadPlatform.resolve(
      isAndroid: android,
      isPhone: phone,
      isTv: tv,
      isMacOS: mac,
      isWindows: windows,
    );
    expect(resolve(android: true, tv: true).supportsDownloads, false);
    expect(resolve(windows: true, tv: true), DownloadPlatform.desktop);
    expect(resolve(mac: true), DownloadPlatform.desktop);
    expect(resolve(android: true, phone: true), DownloadPlatform.androidPhone);
    expect(resolve(), DownloadPlatform.unsupported);
    const tv = EmbyViewHostSnapshot(supportsDownloads: false);
    expect(tv.copyWith(gamepadConnected: true).supportsDownloads, false);
    expect(tv, isNot(const EmbyViewHostSnapshot()));
  });

  test('clear watched on desktop wakes capacity failures without waiting for Wi-Fi', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    final db = OfflineDatabase(NativeDatabase.memory());
    final repo = DownloadPlatform.desktop.repository(db, 's', 'u')!;
    final service = _Service(),
        transfer = _Transfer(),
        sync = _Sync(),
        client = _Client();
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
    addTearDown(() async {
      await GetIt.instance.unregister<UserPreferences>();
      await db.close();
    });
    when(() => client.userId).thenReturn('u');
    when(() => client.accessToken).thenReturn('token');
    when(() => client.baseUrl).thenReturn('https://fixture.invalid');
    when(() => service.activeDownloads).thenReturn({});
    when(() => service.phoneStorageShortfalls).thenReturn({});
    when(() => service.phoneWifiRequired).thenReturn(<String>{});
    when(() => service.recoverPhoneSegmentTasks()).thenAnswer((_) async {});
    when(() => transfer.isPaused(any())).thenReturn(false);
    when(() => service.deletePhoneJob('watched')).thenAnswer((_) async {
      await repo.deleteItem('watched');
      return true;
    });
    final started = Completer<void>();
    when(
      () => service.downloadItem(
        any(),
        mediaSourceId: any(named: 'mediaSourceId'),
      ),
    ).thenAnswer((_) async {
      started.complete();
      await repo.updateDownloadStatus('waiting', 2);
    });
    await prefs.set(UserPreferences.downloadWifiOnly, true);
    for (final id in ['watched', 'waiting']) {
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: Value(id),
          serverId: const Value('s'),
          type: const Value('Movie'),
          name: Value(id),
          downloadStatus: Value(id == 'watched' ? 2 : 3),
          metadataJson: Value(
            jsonEncode({
              'Id': id,
              'Type': 'Movie',
              'UserData': {'Played': id == 'watched'},
              if (id == 'waiting') ...{
                'EmbyViewDownloadShortfall': 100,
                'EmbyViewDownloadWifi': true,
              },
            }),
          ),
        ),
      );
    }
    final logic = DownloadsLogic(
      client: client,
      repository: repo,
      service: service,
      transfer: transfer,
      prefs: prefs,
      sync: sync,
      isAnime: (_) => false,
      supportsWifiOnly: false,
      network: _Network(),
    );
    await logic.start();
    expect(await logic.clearWatched(), 1);
    await started.future.timeout(const Duration(seconds: 3));
    expect(await repo.getItem('watched'), isNull);
    expect((await repo.getItem('waiting'))!.downloadStatus, 2);
    verify(
      () => transfer.setWifiPolicy('waiting', needsWifi: false, blocked: false),
    ).called(greaterThanOrEqualTo(1));
    logic.dispose();
    await SyncService.closePhoneWrites(client);
  });
}
