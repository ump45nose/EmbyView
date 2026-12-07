import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/offline/connectivity_aware_media_server_client.dart';
import 'package:moonfin/data/offline/offline_catalog.dart';
import 'package:moonfin/data/repositories/offline_repository.dart';
import 'package:moonfin/data/services/pending_rating_store.dart';
import 'package:moonfin/data/services/storage_path_service.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:server_core/server_core.dart';

class _Client extends Mock implements MediaServerClient {}

class _Ratings extends Mock implements PendingRatingStore {}

class _Images extends Mock implements ImageApi {}

class _Items extends Mock implements ItemsApi {}

void main() {
  late OfflineDatabase db;
  late OfflineRepository device;
  late _Client online;
  late String activeUser;
  final catalogs = <OfflineCatalog>[];

  setUp(() {
    db = OfflineDatabase(NativeDatabase.memory());
    device = OfflineRepository(db);
    online = _Client();
    activeUser = 'alice';
    when(() => online.userId).thenAnswer((_) => activeUser);
    when(() => online.imageApi).thenReturn(_Images());
    when(() => online.itemsApi).thenReturn(_Items());
  });

  tearDown(() async {
    for (final catalog in catalogs) {
      catalog.dispose();
    }
    catalogs.clear();
    await db.close();
  });

  Future<void> legacy(String id, int ticks, {String server = 'a'}) =>
      device.upsertItem(
        DownloadedItemsCompanion(
          itemId: Value(id),
          serverId: Value(server),
          type: const Value('Movie'),
          name: Value(id),
          metadataJson: Value(
            jsonEncode({
              'Id': id,
              'Name': id,
              'Type': 'Movie',
              'RunTimeTicks': 1000000000,
              'UserData': {'Played': false, 'PlaybackPositionTicks': 10000},
            }),
          ),
          downloadStatus: const Value(2),
          playbackPositionTicks: Value(ticks),
          progressSynced: const Value(false),
        ),
      );

  Future<
    ({
      OfflineCatalog catalog,
      PhoneOfflineRepository repo,
      ConnectivityAwareMediaServerClient client,
    })
  >
  session(String user) async {
    activeUser = user;
    final repo = PhoneOfflineRepository(db, 'a', userId: user);
    final catalog = OfflineCatalog(repo);
    catalogs.add(catalog);
    await catalog.warm();
    return (
      catalog: catalog,
      repo: repo,
      client: ConnectivityAwareMediaServerClient(
        online,
        useOffline: () => true,
        catalog: catalog,
        storagePath: StoragePathService(),
        pendingRatings: _Ratings(),
        offlineRepo: repo,
        offlineUserId: user,
      ),
    );
  }

  test('claim legacy partial and completed records in offline item and resume queries', () async {
    await legacy('partial', 250000000);
    await legacy('watched', 0);
    await legacy('foreign', 500000000, server: 'b');
    final a = await session('alice');
    final partial = await a.client.itemsApi.getItem('partial');
    expect(
      partial['UserData'],
      containsPair('PlaybackPositionTicks', 250000000),
    );
    expect(partial['UserData'], containsPair('Played', false));
    final watched = await a.client.userLibraryApi.getItem('watched');
    expect(watched['UserData'], containsPair('Played', true));
    expect(watched['UserData'], containsPair('PlaybackPositionTicks', 0));
    final resume = await a.client.itemsApi.getResumeItems();
    expect((resume['Items'] as List).map((e) => e['Id']), ['partial']);
    expect(a.catalog.byId('foreign'), isNull);
    expect((await device.getItem('partial'))!.playbackPositionTicks, 0);
  });

  test(
    'switch between users on same server without exposing old catalog',
    () async {
      await legacy('movie', 250000000);
      final a = await session('alice');
      expect(
        (await a.client.itemsApi.getItem(
          'movie',
        ))['UserData']['PlaybackPositionTicks'],
        250000000,
      );
      // The raw credentials may change before the new catalog finishes warming.
      activeUser = 'bob';
      expect(a.client.itemsApi, same(online.itemsApi));
      a.catalog.dispose();
      final b = await session('bob');
      expect(b.catalog.byId('movie')!.isPlayed, false);
      expect(b.catalog.byId('movie')!.row.playbackPositionTicks, 0);
      await b.repo.recordUserPosition('movie', 0, true, '2026-12-08T01:00:00Z');
      b.catalog.dispose();
      final again = await session('alice');
      expect(again.catalog.byId('movie')!.row.playbackPositionTicks, 250000000);
      expect(again.catalog.byId('movie')!.isPlayed, false);
      expect(a.catalog.entries, isEmpty);
      again.catalog.dispose();
      final bobAgain = await session('bob');
      expect(bobAgain.catalog.byId('movie')!.isPlayed, true);
      expect(bobAgain.catalog.byId('movie')!.row.playbackPositionTicks, 0);
    },
  );

  test('user-only update refreshes offline catalog and leaves device row unchanged', () async {
    await legacy('movie', 250000000);
    final a = await session('alice');
    final deviceBefore = await device.getItem('movie');
    final refreshed = a.catalog.changes.first;
    await a.client.userLibraryApi.updatePlayedPosition(
      'movie',
      positionTicks: 430000000,
    );
    await refreshed.timeout(const Duration(seconds: 5));
    expect(
      (await a.client.itemsApi.getItem(
        'movie',
      ))['UserData']['PlaybackPositionTicks'],
      430000000,
    );
    expect(await device.getItem('movie'), deviceBefore);
    final pending = (await a.repo.getUnsyncedProgress()).single;
    expect(pending.playbackPositionTicks, 430000000);
    expect(pending.progressSynced, false);
    final watched = a.catalog.changes.first;
    await a.repo.recordUserPosition('movie', 0, true, '2026-12-08T02:00:00Z');
    await watched.timeout(const Duration(seconds: 5));
    expect(a.catalog.byId('movie')!.isPlayed, true);
    expect((await a.client.itemsApi.getResumeItems())['Items'], isEmpty);
  });
}
