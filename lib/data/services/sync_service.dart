import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;

import 'package:drift/drift.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';

import '../../util/server_url.dart';
import '../database/offline_database.dart';
import '../offline/connectivity_aware_media_server_client.dart';
import '../../embyview/downloads/scoped_offline_repository.dart';
import '../models/aggregated_item.dart';
import '../offline/offline_media_segments.dart';
import '../repositories/offline_repository.dart';
import 'pending_rating_store.dart';

enum SyncState { idle, syncing, done, error }

class SyncResult {
  final int synced;
  final int failed;
  const SyncResult({required this.synced, required this.failed});
}

// EmbyView: remove-watched can also push a phone record independently of
// SyncService's reconnect pass. Account release drains both sources.
class _PhoneWriteGate {
  bool closed = false;
  final active = <Future<void>>{};
  final token = CancelToken();
  Timer? deadline;
  final expired = Completer<void>();
  final drainClock = Stopwatch();
  PhoneOfflineRepository? repository;
  Future<bool> Function(AggregatedItem, int)? deleteDownload;
}

class SyncService extends ChangeNotifier {
  final OfflineRepository _offlineRepo;
  final PendingRatingStore _pendingRatings;

  SyncState _state = SyncState.idle;
  SyncState get state => _state;

  Timer? _doneResetTimer;

  SyncService(this._offlineRepo, this._pendingRatings);

  // EmbyView: only records written by phone local playback use timestamps.
  static const phoneRecordedAtKey = 'EmbyViewOfflineRecordedAt';
  static const phonePlayedKey = 'EmbyViewOfflinePlayed';
  static final _phoneWrites = Expando<_PhoneWriteGate>();

  static final _phoneZone = Object();

  static MediaServerClient phoneOnlineClient(MediaServerClient client) =>
      client is ConnectivityAwareMediaServerClient
      ? phoneOnlineClient(client.onlineClient)
      : client;

  static _PhoneWriteGate _gate(MediaServerClient client) {
    final known = _phoneWrites[client];
    if (known != null) return known;
    final raw = phoneOnlineClient(client);
    final gate = _phoneWrites[raw] ??= _PhoneWriteGate();
    _phoneWrites[client] = gate;
    return gate;
  }

  static bool hasPhoneWrites(MediaServerClient client) =>
      _phoneWrites[client] != null ||
      _phoneWrites[phoneOnlineClient(client)] != null;

  static void openPhoneWrites(
    MediaServerClient client, {
    MediaServerClient? wrapper,
    PhoneOfflineRepository? repository,
  }) {
    final online = phoneOnlineClient(client);
    final old = _phoneWrites[online];
    if (old == null || old.closed) _phoneWrites[online] = _PhoneWriteGate();
    if (wrapper != null) _phoneWrites[wrapper] = _phoneWrites[online];
    if (repository != null) _phoneWrites[online]!.repository = repository;
  }

  static _PhoneWriteGate? _sessionGate(MediaServerClient client) =>
      (Zone.current[_phoneZone] as _PhoneWriteGate?) ??
      _phoneWrites[client] ??
      _phoneWrites[phoneOnlineClient(client)];
  static PhoneOfflineRepository? phoneRepositoryFor(MediaServerClient client) =>
      _sessionGate(client)?.repository;
  static Future<bool> Function(AggregatedItem, int)? phoneDeleteFor(
    MediaServerClient client,
  ) => _sessionGate(client)?.deleteDownload;
  static void bindPhoneDelete(
    MediaServerClient client,
    Future<bool> Function(AggregatedItem, int) deleteDownload,
  ) {
    _gate(client).deleteDownload = deleteDownload;
  }

  // Seal synchronously, including operations using the offline wrapper. The
  // deadline covers fetch, write, readback and the final drain as one unit.
  static void beginPhoneClose(MediaServerClient client) {
    final gate = _gate(client);
    if (gate.closed) return;
    gate.closed = true;
    gate.drainClock.start();
    debugPrint('[EmbyView:sync] account drain start');
    // Reserve the tail of the 15-second budget for cancellation/disposal
    // and the release continuation itself.
    gate.deadline = Timer(const Duration(milliseconds: 14800), () {
      debugPrint('[EmbyView:sync] account drain deadline; cancelling requests');
      gate.token.cancel('phone account changed');
      if (!gate.expired.isCompleted) gate.expired.complete();
    });
  }

  static Future<T> runPhoneOperation<T>(
    MediaServerClient client,
    T refused,
    Future<T> Function() work,
  ) {
    final gate = _gate(client);
    final inherited = Zone.current[_phoneZone];
    final nested = identical(inherited, gate);
    if (inherited != null && !nested) return Future.value(refused);
    if (gate.token.isCancelled || (gate.closed && !nested))
      return Future.value(refused);
    if (nested) return work();
    final result = runZoned(work, zoneValues: {_phoneZone: gate});
    late final Future<void> settled;
    settled = result
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .whenComplete(() => gate.active.remove(settled));
    gate.active.add(settled);
    return result;
  }

  static Future<void> closePhoneWrites(
    MediaServerClient client, {
    Future<void> Function()? finalFlush,
  }) async {
    beginPhoneClose(client);
    final gate = _gate(client);
    Future<void> drain() async {
      while (!gate.token.isCancelled && gate.active.isNotEmpty) {
        await Future.wait(gate.active.toList());
      }
      if (!gate.token.isCancelled && finalFlush != null) {
        await runZoned(finalFlush, zoneValues: {_phoneZone: gate});
      }
    }

    try {
      // The deadline is an upper bound, not just a cancellation signal.
      // Late work remains in the old, sealed zone and cannot start requests
      // or commit an unverified record for the next authenticated session.
      await Future.any<void>([drain(), gate.expired.future]);
    } finally {
      gate.deadline?.cancel();
      gate.token.cancel('phone session closed');
      if (!gate.expired.isCompleted) gate.expired.complete();
      debugPrint(
        '[EmbyView:sync] account drain released elapsedMs=${gate.drainClock.elapsedMilliseconds}',
      );
    }
  }

  static bool get phoneOperationCancelled =>
      _phoneCancelToken?.isCancelled == true;

  static CancelToken? get _phoneCancelToken =>
      (Zone.current[_phoneZone] as _PhoneWriteGate?)?.token;

  static Future<Map<String, dynamic>> readPhoneItem(
    MediaServerClient client,
    String itemId,
  ) async {
    final api = phoneOnlineClient(client).itemsApi;
    final token = _phoneCancelToken;
    if (token?.isCancelled == true) throw token!.cancelError!;
    if (api is EmbyItemsApi) {
      return api.getItem(
        itemId,
        fields: 'UserData,UserDataLastPlayedDate',
        cancelToken: token,
      );
    }
    return api.getItem(itemId, fields: 'UserData,UserDataLastPlayedDate');
  }

  // Emby emits UTC timestamps even when the suffix is omitted.
  static DateTime? phoneUtcDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null || parsed.year <= 1) return null;
    if (parsed.isUtc) return parsed;
    // Parse the original wall-clock digits as UTC, not a local time that
    // could have been normalized through a daylight-saving gap.
    final utc = DateTime.tryParse(
      value.contains('T') || value.contains(' ')
          ? '${value.trim()}Z'
          : '${value.trim()}T00:00:00Z',
    );
    return utc?.toUtc();
  }

  static DateTime? phoneRecordedAt(DownloadedItem row) {
    try {
      return phoneUtcDate(
        (jsonDecode(row.metadataJson) as Map)[phoneRecordedAtKey],
      );
    } catch (_) {
      return null;
    }
  }

  /// Close timestamps take the offline position (phone clock uncertainty).
  static bool? phoneLocalWins(DateTime local, Map<String, dynamic> serverData) {
    final value = serverData['LastPlayedDate'];
    final serverTime = phoneUtcDate(value);
    if (serverTime == null) {
      if (value is String &&
          value.isNotEmpty &&
          (DateTime.tryParse(value)?.year ?? 2) > 1)
        return null;
      return true;
    }
    final difference = local.toUtc().difference(serverTime);
    if (difference.abs() <= const Duration(minutes: 2)) return true;
    return difference > Duration.zero;
  }

  /// Resolve and commit one timestamped phone record. A failed push never
  /// marks it synced. A new position written while the network request was
  /// in flight must remain pending for the next pass.
  static Future<bool> syncPhoneRecord(
    OfflineRepository repo,
    MediaServerClient client,
    DownloadedItem row,
    Map<String, dynamic> serverData,
  ) {
    return runPhoneOperation(
      client,
      false,
      () => _syncPhoneRecord(
        phoneRepositoryFor(client) ?? repo,
        phoneOnlineClient(client),
        row,
        serverData,
      ),
    );
  }

  // Fetch is part of the same tracked operation, not a preflight outside it.
  static Future<bool> syncPhoneRecordFromServer(
    OfflineRepository repo,
    MediaServerClient client,
    DownloadedItem row,
  ) => runPhoneOperation(client, false, () async {
    final item = await readPhoneItem(client, row.itemId);
    final data = (item['UserData'] as Map?)?.cast<String, dynamic>();
    if (data == null || _phoneCancelToken?.isCancelled == true) return false;
    return _syncPhoneRecord(
      phoneRepositoryFor(client) ?? repo,
      phoneOnlineClient(client),
      row,
      data,
    );
  });

  Future<SyncResult> syncPhoneProgress(
    MediaServerClient client, {
    required String serverId,
  }) => runPhoneOperation(
    client,
    const SyncResult(synced: 0, failed: 0),
    () async {
      var synced = 0, failed = 0;
      final repo = phoneRepositoryFor(client) ?? _offlineRepo;
      final rows = await repo.getUnsyncedProgress();
      for (final row in rows.where(
        (r) => _isFromServer(r, phoneOnlineClient(client), serverId),
      )) {
        if (_phoneCancelToken?.isCancelled == true) break;
        try {
          final ok = phoneRecordedAt(row) != null
              ? await syncPhoneRecordFromServer(repo, client, row)
              : await _syncLegacyPhoneRecord(repo, client, row);
          if (ok) {
            synced++;
          } else {
            failed++;
          }
        } catch (_) {
          failed++;
        }
      }
      return SyncResult(synced: synced, failed: failed);
    },
  );

  // Moonfin's legacy rule (played wins; otherwise furthest position wins)
  // also runs inside the phone account gate. No item-id-only local writes.
  Future<bool> _syncLegacyPhoneRecord(
    OfflineRepository repo,
    MediaServerClient client,
    DownloadedItem row,
  ) async {
    final item = await readPhoneItem(client, row.itemId);
    final serverData = (item['UserData'] as Map?)?.cast<String, dynamic>();
    if (phoneOperationCancelled || serverData == null) return false;
    final serverPlayed = serverData['Played'] == true;
    final serverTicks =
        (serverData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
    final played = row.playbackPositionTicks == 0;
    final ticks = row.playbackPositionTicks;
    if (serverPlayed || (!played && serverTicks > ticks)) {
      return repo.commitPhoneProgress(
        row,
        serverPlayed ? 0 : serverTicks,
        mergeServerUserData(row.metadataJson, serverData),
      );
    }
    final raw = phoneOnlineClient(client);
    final library = raw.userLibraryApi;
    if (phoneOperationCancelled) return false;
    if (library is EmbyUserLibraryApi) {
      await library.writePhonePlaybackPosition(
        row.itemId,
        positionTicks: ticks,
        played: played,
        recordedAt: DateTime.now().toUtc(),
        cancelToken: _phoneCancelToken,
      );
    } else if (played) {
      await library.markPlayed(row.itemId);
    } else {
      await library.updatePlayedPosition(row.itemId, positionTicks: ticks);
    }
    if (phoneOperationCancelled) return false;
    final verified = await readPhoneItem(client, row.itemId);
    final actual = (verified['UserData'] as Map?)?.cast<String, dynamic>();
    if (phoneOperationCancelled ||
        actual == null ||
        actual['Played'] != played ||
        (actual['PlaybackPositionTicks'] as num?)?.toInt() != ticks)
      return false;
    return repo.commitPhoneProgress(
      row,
      ticks,
      mergeServerUserData(row.metadataJson, actual),
    );
  }

  static Future<bool> _syncPhoneRecord(
    OfflineRepository repo,
    MediaServerClient client,
    DownloadedItem row,
    Map<String, dynamic> serverData,
  ) async {
    final recordedAt = phoneRecordedAt(row);
    if (recordedAt == null) return false;
    final raw = jsonDecode(row.metadataJson) as Map<String, dynamic>;
    final localWins = phoneLocalWins(recordedAt, serverData);
    if (localWins == null) return false;
    final played = raw[phonePlayedKey] == true;
    final int ticks;
    Map<String, dynamic> resolvedData;
    if (localWins) {
      ticks = row.playbackPositionTicks;
      final library = client.userLibraryApi;
      // EmbyView: Emby accepts standalone stop reports without saving the
      // position. Write the user record itself, then verify the persisted data.
      if (library is EmbyUserLibraryApi) {
        await library.writePhonePlaybackPosition(
          row.itemId,
          positionTicks: ticks,
          played: played,
          recordedAt: recordedAt,
          cancelToken: _phoneCancelToken,
        );
      } else if (played) {
        await library.markPlayed(row.itemId);
      } else {
        if (serverData['Played'] == true || ticks == 0) {
          await library.unmarkPlayed(row.itemId);
        }
        await library.updatePlayedPosition(row.itemId, positionTicks: ticks);
      }
      final item = await readPhoneItem(client, row.itemId);
      final actual = (item['UserData'] as Map?)?.cast<String, dynamic>();
      if (actual == null ||
          (actual['PlaybackPositionTicks'] as num?)?.toInt() != ticks ||
          actual['Played'] != played) {
        debugPrint(
          '[EmbyView:sync] playback write readback mismatch; kept pending',
        );
        return false;
      }
      resolvedData = actual;
      debugPrint(
        '[EmbyView:sync] verified playback ticks=$ticks played=$played',
      );
    } else {
      ticks = serverData['Played'] == true
          ? 0
          : (serverData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
      resolvedData = serverData;
    }
    if (_phoneCancelToken?.isCancelled == true) return false;
    return repo.commitPhoneProgress(
      row,
      ticks,
      mergeServerUserData(row.metadataJson, resolvedData),
    );
  }

  /// Pushes ratings queued while offline through [client]. Item ids are only
  /// unique within one server, so [serverId] scopes the replay to the server
  /// the client talks to and everything else waits for its own reconnect.
  ///
  /// Runs before the metadata refresh on reconnect, so the refreshed items
  /// come back carrying the rating that was just pushed.
  Future<SyncResult> syncPendingRatings(
    MediaServerClient client, {
    required String? serverId,
  }) async {
    if (serverId == null) return const SyncResult(synced: 0, failed: 0);

    final phone = phoneRepositoryFor(client);
    if (hasPhoneWrites(client)) {
      final userId = phone?.userId;
      if (phone == null || userId == null || phone.serverId != serverId) {
        return const SyncResult(synced: 0, failed: 0);
      }
      return runPhoneOperation(client, const SyncResult(synced: 0, failed: 0),
          () => _replayRatings(phoneOnlineClient(client), serverId, userId));
    }
    return _replayRatings(client, serverId, null);
  }

  Future<SyncResult> _replayRatings(
    MediaServerClient client, String serverId, String? userId,
  ) async {
    var synced = 0, failed = 0;
    for (final entry in _pendingRatings.all) {
      if (entry.serverId != serverId || entry.userId != userId) continue;
      if (userId != null &&
          (phoneOperationCancelled || client.userId != userId)) break;
      try {
        if (entry.clear) {
          await client.userLibraryApi.deleteUserRating(entry.itemId);
        } else if (entry.rating != null) {
          await client.userLibraryApi.updateNumericUserRating(
            entry.itemId,
            rating: entry.rating!,
          );
        } else if (entry.likes != null) {
          await client.userLibraryApi.updateUserRating(
            entry.itemId,
            likes: entry.likes!,
          );
        }
        if (userId != null &&
            (phoneOperationCancelled || client.userId != userId)) break;
        await _pendingRatings.remove(entry.serverId, entry.itemId, userId: userId);
        synced++;
      } catch (e) {
        debugPrint('[Sync] Failed to push rating for ${entry.itemId}: $e');
        failed++;
      }
    }
    return SyncResult(synced: synced, failed: failed);
  }

  /// Whether [row] was downloaded from the server [client] talks to, whose
  /// app server id is [serverId]. Most writers store that id, a few store the
  /// server's base URL instead, so a URL-shaped id is matched the way
  /// MediaServerClientFactory.getClientIfExists resolves one.
  static bool _isFromServer(
    DownloadedItem row,
    MediaServerClient client,
    String serverId,
  ) =>
      isStoredServer(row.serverId, serverId: serverId, baseUrl: client.baseUrl);

  /// Pushes progress recorded offline through [client], furthest progress
  /// winning. Only rows from [serverId] are touched: a server answers a stop
  /// report for an item it does not have with success, so another server's
  /// row would be marked synced without its own server ever hearing of it.
  Future<SyncResult> syncPlaybackProgress(
    MediaServerClient client, {
    required String? serverId,
  }) async {
    if (serverId == null) return const SyncResult(synced: 0, failed: 0);
    // The entire phone pass, including legacy records, uses the sealed gate.
    // Non-phone sessions retain Moonfin's existing path.
    if (hasPhoneWrites(client))
      return syncPhoneProgress(client, serverId: serverId);
    if (_state == SyncState.syncing) {
      return const SyncResult(synced: 0, failed: 0);
    }

    _setState(SyncState.syncing);
    try {
      final unsynced = (await _offlineRepo.getUnsyncedProgress())
          .where((row) => _isFromServer(row, client, serverId))
          .toList();
      if (unsynced.isEmpty) {
        _setState(SyncState.done);
        _scheduleDoneReset();
        return const SyncResult(synced: 0, failed: 0);
      }

      int synced = 0, failed = 0;

      // A server that takes offline progress in one request (Silo) gets the
      // pushes together after the loop, instead of one call per item.
      final userLibrary = client.userLibraryApi;
      final bulk = userLibrary is OfflineProgressSyncApi
          ? userLibrary as OfflineProgressSyncApi
          : null;
      final bulkPushes = <(DownloadedItem, OfflineProgressEntry)>[];

      // Batch-fetch server progress for every unsynced item in one request
      // instead of a round-trip per item on reconnect.
      final serverUserData = await _fetchServerUserData(
        client,
        unsynced
            .where((i) => phoneRecordedAt(i) == null)
            .map((i) => i.itemId)
            .toList(),
      );

      for (final item in unsynced) {
        try {
          final userData = serverUserData[item.itemId];
          // EmbyView: don't guess when server user data couldn't be retrieved.
          if (phoneRecordedAt(item) != null) {
            if (await syncPhoneRecordFromServer(_offlineRepo, client, item)) {
              synced++;
            } else {
              failed++;
            }
            continue;
          }
          if (userData != null) {
            final serverPlayed = userData['Played'] as bool? ?? false;
            final serverTicks = userData['PlaybackPositionTicks'] as int? ?? 0;
            final localPlayed = item.playbackPositionTicks == 0;

            if (serverPlayed) {
              // A played item is the furthest possible progress, so a server
              // completion wins even over a newer partial offline position.
              // Adopt the played state locally.
              await _offlineRepo.setSyncedPlaybackPosition(
                item.itemId,
                0,
                metadataJson: mergeServerUserData(item.metadataJson, userData),
              );
              synced++;
              continue;
            }

            // Otherwise furthest progress wins, but a local completion outranks
            // any partial server position, so leave it to be pushed below.
            if (!localPlayed && serverTicks > item.playbackPositionTicks) {
              await _offlineRepo.setSyncedPlaybackPosition(
                item.itemId,
                serverTicks,
                metadataJson: mergeServerUserData(item.metadataJson, userData),
              );
              synced++;
              continue;
            }
          }

          final entry = bulk == null ? null : _offlineProgressEntry(item);
          if (entry != null) {
            bulkPushes.add((item, entry));
            continue;
          }
          if (item.playbackPositionTicks == 0) {
            await client.userLibraryApi.markPlayed(item.itemId);
          } else {
            final report = PlaybackStopReport(
              itemId: item.itemId,
              mediaSourceId: item.itemId,
              positionTicks: item.playbackPositionTicks,
              runTimeTicks: _runTimeTicks(item.metadataJson),
            );
            await client.playbackApi.reportPlaybackStopped(report.toJson());
          }
          await _offlineRepo.markProgressSynced(item.itemId);
          synced++;
        } catch (e) {
          debugPrint('[Sync] Failed to sync progress for ${item.itemId}: $e');
          failed++;
        }
      }

      if (bulk != null && bulkPushes.isNotEmpty) {
        final limit = bulk.offlineProgressBatchLimit;
        for (var start = 0; start < bulkPushes.length; start += limit) {
          final batch = bulkPushes.sublist(
            start,
            min(start + limit, bulkPushes.length),
          );
          try {
            final taken = await bulk.syncOfflineProgress([
              for (final (_, entry) in batch) entry,
            ]);
            for (final (i, (item, _)) in batch.indexed) {
              if (i < taken.length && taken[i]) {
                await _offlineRepo.markProgressSynced(item.itemId);
                synced++;
              } else {
                debugPrint('[Sync] Server refused progress for ${item.itemId}');
                failed++;
              }
            }
          } catch (e) {
            debugPrint('[Sync] Failed to sync a batch of progress: $e');
            failed += batch.length;
          }
        }
      }

      _setState(failed > 0 && synced == 0 ? SyncState.error : SyncState.done);
      _scheduleDoneReset();
      return SyncResult(synced: synced, failed: failed);
    } finally {
      // EmbyView account teardown waits for real sync completion, not a
      // timeout that leaves a request writing with the old account.
      if (_state == SyncState.syncing) _setState(SyncState.error);
    }
  }

  static int? _runTimeTicks(String metadataJson) {
    try {
      return (jsonDecode(metadataJson) as Map)['RunTimeTicks'] as int?;
    } catch (_) {
      return null;
    }
  }

  /// [item]'s offline progress for a bulk sync, or null when it can't be
  /// expressed there: a played item needs its runtime (it is sent as having
  /// reached the end), so one without falls back to marking it played.
  ///
  /// The store keeps no time for offline progress, so it is stamped now. The
  /// server's own newer progress was already preferred above.
  OfflineProgressEntry? _offlineProgressEntry(DownloadedItem item) {
    var runtimeTicks = 0;
    try {
      final metadata = jsonDecode(item.metadataJson) as Map<String, dynamic>;
      runtimeTicks = (metadata['RunTimeTicks'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    final played = item.playbackPositionTicks == 0;
    if (played && runtimeTicks <= 0) return null;
    return OfflineProgressEntry(
      itemId: item.itemId,
      position: Duration(microseconds: item.playbackPositionTicks ~/ 10),
      runtime: Duration(microseconds: runtimeTicks ~/ 10),
      played: played,
      recordedAt: DateTime.now(),
    );
  }

  /// Returns [metadataJson] with its `UserData` replaced by the server's, so
  /// the offline UI (which reads played/position from metadata) reflects the
  /// adopted progress immediately rather than waiting for a metadata refresh.
  static String mergeServerUserData(
    String metadataJson,
    Map<String, dynamic> userData,
  ) {
    try {
      final decoded = jsonDecode(metadataJson) as Map<String, dynamic>;
      decoded['UserData'] = userData;
      return jsonEncode(decoded);
    } catch (_) {
      return metadataJson;
    }
  }

  /// Fetches the server's `UserData` for [itemIds] in a single query, keyed by
  /// item id. Returns an empty map on failure so callers fall back to pushing
  /// local progress. Ids are stringified because Emby returns them numerically.
  Future<Map<String, Map<String, dynamic>>> _fetchServerUserData(
    MediaServerClient client,
    List<String> itemIds,
  ) async {
    final result = <String, Map<String, dynamic>>{};
    if (itemIds.isEmpty) return result;
    try {
      final response = await client.itemsApi.getItems(
        ids: itemIds,
        fields: 'UserData',
      );
      final items = response['Items'] as List<dynamic>?;
      if (items != null) {
        for (final raw in items) {
          final map = raw as Map<String, dynamic>;
          final id = map['Id']?.toString();
          final userData = map['UserData'] as Map<String, dynamic>?;
          if (id != null && userData != null) {
            result[id] = userData;
          }
        }
      }
    } catch (_) {}
    return result;
  }

  /// Refreshes the metadata of [serverId]'s completed downloads from
  /// [client], media segments included, and pulls newer server progress into
  /// rows with nothing left to push. Other servers' rows wait for their own
  /// server.
  Future<void> refreshMetadata(
    MediaServerClient client, {
    required String? serverId,
  }) async {
    if (serverId == null) return;
    final sessionRepo = phoneRepositoryFor(client) ?? _offlineRepo;
    final items = await sessionRepo.getItems(onlyCompleted: true);
    for (final item in items.where((i) => _isFromServer(i, client, serverId))) {
      try {
        final phoneRow =
            item.metadataJson.contains('"EmbyViewSegmentedDownload":true') ||
            item.metadataJson.contains('"EmbyViewDownloadQueued":true') ||
            phoneRecordedAt(item) != null;
        if (hasPhoneWrites(client)) {
          await runPhoneOperation(client, false, () async {
            final server = await readPhoneItem(client, item.itemId);
            final data = (server['UserData'] as Map?)?.cast<String, dynamic>();
            if (data == null ||
                _phoneCancelToken?.isCancelled == true ||
                !item.progressSynced)
              return false;
            final ticks = data['Played'] == true
                ? 0
                : (data['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
            return sessionRepo.refreshPhoneMetadata(
              item,
              mergeServerUserData(item.metadataJson, data),
              ticks,
            );
          });
          continue;
        }
        final serverData = await withMediaSegments(
          client.itemsApi,
          item.itemId,
          await client.itemsApi.getItem(item.itemId),
          fallback: () => storedMediaSegmentsJson(item.metadataJson),
        );
        final userData = serverData['UserData'] as Map<String, dynamic>?;
        int? serverTicks;
        if (userData != null) {
          final serverPlayed = userData['Played'] as bool? ?? false;
          serverTicks = serverPlayed
              ? 0
              : (userData['PlaybackPositionTicks'] as int? ?? 0);
        }

        // EmbyView: phone download metadata and pending timestamp survive
        // refresh; another server may use the same Emby item id.
        final localItem = phoneRow
            ? (await _offlineRepo.getItemsWithId(item.itemId))
                  .where((r) => r.serverId == item.serverId)
                  .firstOrNull
            : await _offlineRepo.getItem(item.itemId);
        if (localItem == null) continue;
        if (phoneRow) {
          final stored =
              jsonDecode(localItem.metadataJson) as Map<String, dynamic>;
          for (final key in stored.keys.where(
            (k) => k.startsWith('EmbyView'),
          )) {
            serverData[key] = stored[key];
          }
          if (!localItem.progressSynced)
            serverData['UserData'] = stored['UserData'];
          final streams = [...(serverData['MediaStreams'] as List? ?? [])];
          final indices = streams
              .whereType<Map>()
              .map((s) => s['Index'])
              .toSet();
          streams.addAll(
            (stored['MediaStreams'] as List? ?? []).whereType<Map>().where(
              (s) => s['Type'] == 'Subtitle' && !indices.contains(s['Index']),
            ),
          );
          serverData['MediaStreams'] = streams;
        }
        final shouldUpdateTicks =
            localItem.progressSynced && serverTicks != null;
        if (phoneRow) {
          await _offlineRepo.refreshPhoneMetadata(
            localItem,
            jsonEncode(serverData),
            shouldUpdateTicks ? serverTicks : null,
          );
          continue;
        }

        await _offlineRepo.upsertItem(
          DownloadedItemsCompanion(
            itemId: Value(localItem.itemId),
            serverId: Value(localItem.serverId),
            type: Value(localItem.type),
            name: Value(localItem.name),
            metadataJson: Value(jsonEncode(serverData)),
            downloadStatus: Value(localItem.downloadStatus),
            localFilePath: Value(localItem.localFilePath),
            posterPath: Value(localItem.posterPath),
            backdropPath: Value(localItem.backdropPath),
            logoPath: Value(localItem.logoPath),
            thumbPath: Value(localItem.thumbPath),
            downloadProgress: Value(localItem.downloadProgress),
            errorMessage: Value(localItem.errorMessage),
            fileSizeBytes: Value(localItem.fileSizeBytes),
            downloadedAt: Value(localItem.downloadedAt),
            qualityPreset: Value(localItem.qualityPreset),
            downloadSource: Value(localItem.downloadSource),
            seriesId: Value(localItem.seriesId),
            seasonId: Value(localItem.seasonId),
            seriesName: Value(localItem.seriesName),
            seasonName: Value(localItem.seasonName),
            indexNumber: Value(localItem.indexNumber),
            parentIndexNumber: Value(localItem.parentIndexNumber),
            progressSynced: Value(localItem.progressSynced),
            playbackPositionTicks: shouldUpdateTicks
                ? Value(serverTicks)
                : Value(localItem.playbackPositionTicks),
          ),
        );
        // Silo's item doesn't list the subtitles saved beside its download,
        // so their streams are carried over.
        final stored =
            jsonDecode(localItem.metadataJson) as Map<String, dynamic>;
        await _offlineRepo.addMediaStreams(localItem.itemId, [
          for (final s in stored['MediaStreams'] as List? ?? const [])
            if (s is Map<String, dynamic> && s['Type'] == 'Subtitle') s,
        ]);
      } catch (e) {
        debugPrint('[Sync] Failed to refresh metadata for ${item.itemId}: $e');
      }
    }
  }

  void _setState(SyncState newState) {
    _state = newState;
    notifyListeners();
  }

  void _scheduleDoneReset() {
    _doneResetTimer?.cancel();
    _doneResetTimer = Timer(const Duration(seconds: 5), () {
      if (_state == SyncState.done) {
        _setState(SyncState.idle);
      }
    });
  }

  @override
  void dispose() {
    _doneResetTimer?.cancel();
    super.dispose();
  }
}
